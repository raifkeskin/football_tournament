-- Turnuva ödemesi (uygulama içi satın alma), 2026-12-06.
-- • Paketlere maç başı ücret (ai_packages.fee_per_match), talep formunda
--   gösterilme ve kısa açıklama.
-- • Fiyat ayarı app_settings.tournament_pricing (ilk turnuva indirimi, parça
--   ürünleri: parca_<tutar>, ₺100 aralıklı, en çok ₺11.000 — Google Play sınırı).
-- • Talep → teklif (tournament_request_checkout) → ödeme (iap-verify) → tutar
--   tamamlanınca talep kendiliğinden turnuvaya dönüşür (sezonda ödeme zorunlu).
-- • Sezon ücreti tutar üzerinden; fark ödenmeden eklenen maçlar gizlenir
--   (matches.billing_hold; yalnız admin ve turnuva sahibi görür, tarihi
--   held_match_date'te bekler).
-- Eski sürümler: yalnız yeni sütun/fonksiyon; mevcut sezonlarda
-- billing_enforced=false olduğu için hiçbir maç gizlenmez.
-- Geri alma: supabase/manual/rollback_20261206100000_tournament_payment.sql

-- 1) Paket ücretleri
alter table public.ai_packages
  add column if not exists fee_per_match numeric(10,2)
    check (fee_per_match is null or fee_per_match >= 0),
  add column if not exists show_in_request boolean not null default false,
  add column if not exists short_desc text;

-- 2) Fiyat ayarları (herkes okur)
insert into public.app_settings (key, value) values (
  'tournament_pricing',
  '{"first_discount_pct": 25, "part_step": 100, "part_max": 11000, "part_prefix": "parca_", "max_parts": 10}'::jsonb
) on conflict (key) do nothing;

-- 3) Talep: paket, teklif, ödenen
alter table public.tournament_requests
  add column if not exists package_id uuid references public.ai_packages(id) on delete set null,
  add column if not exists quote jsonb,
  add column if not exists paid_amount numeric(12,2) not null default 0,
  add column if not exists paid_at timestamptz;

-- 4) Satın alma: talebe bağlı, tutar ve adet
alter table public.iap_purchases
  add column if not exists request_id uuid references public.tournament_requests(id) on delete restrict,
  add column if not exists quantity integer check (quantity is null or quantity > 0),
  add column if not exists amount_try numeric(12,2) check (amount_try is null or amount_try >= 0);
alter table public.iap_purchases drop constraint if exists iap_purchases_check;
alter table public.iap_purchases add constraint iap_purchases_check check (
  kind <> 'tournament'
  or ((season_id is not null or request_id is not null)
      and (matches is not null or amount_try is not null))
);
create index if not exists iap_purchases_request_idx
  on public.iap_purchases (request_id) where request_id is not null;

-- 5) Sezon: ödeme zorunlu mu (yalnız admin / sunucu değiştirir)
alter table public.seasons
  add column if not exists billing_enforced boolean not null default false;

create or replace function public.seasons_fee_admin_only()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  -- service role / SQL (auth.uid() yok) serbest
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.fee_per_match := null;
    new.billing_enforced := false;
  else
    if new.fee_per_match is distinct from old.fee_per_match then
      new.fee_per_match := old.fee_per_match;
    end if;
    if new.billing_enforced is distinct from old.billing_enforced then
      new.billing_enforced := old.billing_enforced;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists seasons_fee_admin_only on public.seasons;
create trigger seasons_fee_admin_only
  before insert or update of fee_per_match, billing_enforced on public.seasons
  for each row execute function public.seasons_fee_admin_only();

-- 6) Maç: ödeme bekliyor
alter table public.matches
  add column if not exists billing_hold boolean not null default false,
  add column if not exists held_match_date date;

-- Bekleyen maçın tarihi held_match_date'te durur (bildirim, hava durumu,
-- maç önü haberi gibi tarihli işler bu maçları görmez).
create or replace function public.matches_billing_hold_date()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.billing_hold and new.match_date is not null then
    new.held_match_date := new.match_date;
    new.match_date := null;
  end if;
  return new;
end $$;

drop trigger if exists matches_billing_hold_date on public.matches;
create trigger matches_billing_hold_date
  before insert or update of billing_hold, match_date on public.matches
  for each row execute function public.matches_billing_hold_date();

-- Okuma: bekleyen maçı yalnız admin ve turnuva sahibi görür.
drop policy if exists matches_read on public.matches;
create policy matches_read on public.matches
  for select
  using (
    deleted_at is null
    and ((league_id in (select public.rls_visible_league_ids()))
         or (league_id is null and public.can_view_league(
               (select s.league_id from public.seasons s where s.id = matches.season_id))))
    and (not billing_hold
         or public.is_admin()
         or public.owns_league(coalesce(league_id,
              (select s.league_id from public.seasons s where s.id = matches.season_id))))
  );

-- 7) Sezonun ödenen tutarı (eski maç paketleri: maç × sezon ücreti)
create or replace function public._season_paid_amount(p_season uuid)
returns numeric
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(sum(coalesce(p.amount_try, p.matches * s.fee_per_match, 0)), 0)
    from public.iap_purchases p
    join public.seasons s on s.id = p.season_id
   where p.season_id = p_season and p.kind = 'tournament' and p.refunded_at is null
$$;
revoke all on function public._season_paid_amount(uuid) from public, anon, authenticated;

-- 8) Tutarı mağaza parçalarına böl: eşit parçalar, her biri ≤ part_max,
--    ₺part_step katı; tek onayda adet olarak alınır.
create or replace function public.billing_parts(p_amount numeric)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  cfg jsonb := coalesce((select value from public.app_settings where key = 'tournament_pricing'), '{}');
  v_step int := coalesce((cfg ->> 'part_step')::int, 100);
  v_max int := coalesce((cfg ->> 'part_max')::int, 11000);
  v_maxn int := coalesce((cfg ->> 'max_parts')::int, 10);
  v_pre text := coalesce(cfg ->> 'part_prefix', 'parca_');
  v_amt numeric := floor(greatest(coalesce(p_amount, 0), 0));
  n int;
  v_unit int;
begin
  if v_amt <= 0 then
    return null;
  end if;
  if v_amt <= v_step then
    return jsonb_build_object('unit', v_step, 'qty', 1, 'product', v_pre || v_step, 'payable', v_step);
  end if;
  for n in greatest(1, ceil(v_amt / v_max)::int) .. v_maxn loop
    if mod(v_amt, n * v_step) = 0 then
      v_unit := (v_amt / n)::int;
      return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                                'payable', v_unit * n);
    end if;
  end loop;
  -- Tam bölünmüyor: parça ₺step'e aşağı yuvarlanır (birkaç liralık küsurat alınmaz).
  n := greatest(1, ceil(v_amt / v_max)::int);
  if n > v_maxn then
    raise exception 'Tutar tek ödemede alınamayacak kadar büyük.';
  end if;
  v_unit := (floor(v_amt / n / v_step) * v_step)::int;
  return jsonb_build_object('unit', v_unit, 'qty', n, 'product', v_pre || v_unit,
                            'payable', v_unit * n);
end $$;
grant execute on function public.billing_parts(numeric) to authenticated;

-- 9) Bekleyen maçları uygula: ödenen tutarın karşıladığı maçlar (oluşturulma
--    sırasıyla) açık, kalan başlamamış maçlar gizli. Küsurat payı: bir parça adımı.
create or replace function public.billing_apply_holds(p_season uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_fee numeric;
  v_enf boolean;
  v_cover int;
  v_prev text;
  v_step int := coalesce((select (value ->> 'part_step')::int from public.app_settings
                           where key = 'tournament_pricing'), 100);
begin
  select fee_per_match, billing_enforced into v_fee, v_enf
    from public.seasons where id = p_season;
  if not coalesce(v_enf, false) or coalesce(v_fee, 0) <= 0 then
    perform set_config('app.cup_advance', '1', true);
    update public.matches
       set billing_hold = false,
           match_date = coalesce(match_date, held_match_date),
           held_match_date = null
     where season_id = p_season and billing_hold;
    perform set_config('app.cup_advance', '', true);
    return;
  end if;
  v_cover := floor((public._season_paid_amount(p_season) + v_step - 1) / v_fee);
  -- Sunucu güncellemesi: maç düzenleme korumasını (matches_guard_observer_edit)
  -- kupa ilerletmedeki gibi bu işlem boyunca geç.
  v_prev := current_setting('app.cup_advance', true);
  perform set_config('app.cup_advance', '1', true);
  with ordered as (
    select id, status::text as st,
           row_number() over (order by created_at, id) as rn
      from public.matches
     where season_id = p_season and deleted_at is null and status::text <> 'cancelled'
  ), want as (
    select id, (rn > v_cover and st in ('notStarted', 'postponed')) as hold from ordered
  )
  update public.matches m
     set billing_hold = w.hold,
         match_date = case when w.hold then m.match_date
                           else coalesce(m.match_date, m.held_match_date) end,
         held_match_date = case when w.hold then m.held_match_date else null end
    from want w
   where m.id = w.id and m.billing_hold is distinct from w.hold;
  perform set_config('app.cup_advance', coalesce(v_prev, ''), true);
end $$;
revoke all on function public.billing_apply_holds(uuid) from public, anon, authenticated;

create or replace function public.matches_billing_after()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if pg_trigger_depth() > 1 then
    return null;
  end if;
  if exists (select 1 from public.seasons s
              where s.id = coalesce(new.season_id, old.season_id) and s.billing_enforced) then
    perform public.billing_apply_holds(coalesce(new.season_id, old.season_id));
  end if;
  return null;
end $$;

drop trigger if exists matches_billing_after_ins on public.matches;
create trigger matches_billing_after_ins
  after insert on public.matches
  for each row execute function public.matches_billing_after();
drop trigger if exists matches_billing_after_upd on public.matches;
create trigger matches_billing_after_upd
  after update of deleted_at, status on public.matches
  for each row when (old.deleted_at is distinct from new.deleted_at
                     or old.status is distinct from new.status)
  execute function public.matches_billing_after();

-- 10) Sezon ücreti (tutar üzerinden). Dönüş türü değişti: önce kaldır.
drop function if exists public.season_billing(uuid);
create function public.season_billing(p_season uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  s record;
  v_total int;
  v_held int;
  v_paid numeric;
  v_due numeric;
  v_step int := coalesce((select (value ->> 'part_step')::int from public.app_settings
                           where key = 'tournament_pricing'), 100);
begin
  select id, fee_per_match, billing_enforced into s
    from public.seasons
   where id = p_season and deleted_at is null and public.owns_season(p_season);
  if not found then
    return null;
  end if;
  select count(*) filter (where true), count(*) filter (where billing_hold)
    into v_total, v_held
    from public.matches
   where season_id = p_season and deleted_at is null and status::text <> 'cancelled';
  v_paid := public._season_paid_amount(p_season);
  v_due := greatest(coalesce(s.fee_per_match, 0) * v_total - v_paid, 0);
  if v_due < v_step then
    v_due := 0;
  end if;
  return jsonb_build_object(
    'season_id', s.id,
    'fee_per_match', s.fee_per_match,
    'enforced', s.billing_enforced,
    'total_matches', v_total,
    'held_matches', v_held,
    'total_amount', coalesce(s.fee_per_match, 0) * v_total,
    'paid_amount', v_paid,
    'due_amount', v_due,
    'parts', public.billing_parts(v_due),
    'payments', coalesce((
      select jsonb_agg(jsonb_build_object(
               'at', coalesce(p.purchased_at, p.created_at),
               'platform', p.platform,
               'amount', coalesce(p.amount_try, p.matches * s.fee_per_match),
               'quantity', p.quantity)
             order by coalesce(p.purchased_at, p.created_at) desc)
        from public.iap_purchases p
       where p.season_id = p_season and p.kind = 'tournament' and p.refunded_at is null
    ), '[]'::jsonb)
  );
end $$;
revoke all on function public.season_billing(uuid) from public, anon;
grant execute on function public.season_billing(uuid) to authenticated;

-- 11) Talep formundaki maç sayısı (Dart estimateMatches ile aynı)
create or replace function public.tr_estimate_matches(
  p_teams int, p_groups int, p_double boolean,
  p_ko_teams int, p_ko_double boolean, p_third boolean)
returns int
language plpgsql
immutable
set search_path to ''
as $$
declare
  g int := greatest(least(coalesce(p_groups, 1), greatest(coalesce(p_teams, 0), 1)), 1);
  t int := greatest(coalesce(p_teams, 0), 0);
  v_league int := 0;
  v_ko int := 0;
  sz int;
  i int;
begin
  for i in 0 .. g - 1 loop
    sz := t / g + case when i < t % g then 1 else 0 end;
    v_league := v_league + sz * (sz - 1) / 2;
  end loop;
  if coalesce(p_double, false) then
    v_league := v_league * 2;
  end if;
  if coalesce(p_ko_teams, 0) >= 2 then
    v_ko := case when coalesce(p_ko_double, false)
                 then (p_ko_teams - 2) * 2 + 1 else p_ko_teams - 1 end;
    if coalesce(p_third, false) and p_ko_teams >= 4 then
      v_ko := v_ko + 1;
    end if;
  end if;
  return v_league + v_ko;
end $$;

-- 12) Fiyat listesi (talep formu): kapı açıksa ya da admin / deneme listesi.
create or replace function public.tournament_pricing()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  cfg jsonb := coalesce((select value from public.app_settings where key = 'tournament_pricing'), '{}');
  v_on boolean;
  v_first boolean := true;
  v_raw text;
begin
  v_on := coalesce((select value = 'true'::jsonb from public.app_settings
                     where key = 'iap_tournament_enabled'), false)
          or public.is_admin()
          or (v_uid is not null and coalesce((
                select value from public.app_settings where key = 'iap_preview_users'),
                '[]'::jsonb) ? v_uid::text);
  if not v_on then
    return jsonb_build_object('enabled', false);
  end if;
  if v_uid is not null then
    select public.phone_raw10(u.phone) into v_raw from auth.users u where u.id = v_uid;
    v_first := not exists (
      select 1 from public.tournament_requests r
       where r.league_id is not null
         and (r.user_id = v_uid or (v_raw is not null and r.phone_raw10 = v_raw)));
  end if;
  return jsonb_build_object(
    'enabled', true,
    'discount_pct', case when v_first then coalesce((cfg ->> 'first_discount_pct')::numeric, 0) else 0 end,
    'part_max', coalesce((cfg ->> 'part_max')::int, 11000),
    'packages', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'name', p.name, 'features', to_jsonb(p.features),
               'fee', p.fee_per_match, 'desc', p.short_desc)
             order by p.fee_per_match, p.sort_order)
        from public.ai_packages p
       where p.show_in_request and p.fee_per_match is not null and p.fee_per_match > 0
    ), '[]'::jsonb)
  );
end $$;
grant execute on function public.tournament_pricing() to anon, authenticated;

-- 13) Teklif + ödeme planı (girişli talep sahibi). Tekrar çağrılabilir.
create or replace function public.tournament_request_checkout(p_code text, p_package_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  r public.tournament_requests;
  pk public.ai_packages;
  pr jsonb;
  v_matches int;
  v_disc numeric;
  v_fee numeric;
  v_total numeric;
  v_parts jsonb;
  v_quote jsonb;
begin
  if v_uid is null then
    raise exception 'Ödeme için giriş yapın.' using errcode = '42501';
  end if;
  pr := public.tournament_pricing();
  if not coalesce((pr ->> 'enabled')::boolean, false) then
    raise exception 'Ödeme şu an kapalı.';
  end if;
  select * into r from public.tournament_requests
   where code = p_code and user_id = v_uid for update;
  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  if r.league_id is not null then
    return jsonb_build_object('request_id', r.id, 'code', r.code, 'converted', true,
                              'league_id', r.league_id);
  end if;
  select * into pk from public.ai_packages
   where id = p_package_id and show_in_request and fee_per_match > 0;
  if not found then
    raise exception 'Paket bulunamadı.';
  end if;
  -- Ödeme başladıysa paket ve tutar değişmez.
  if r.paid_amount > 0 and r.quote is not null then
    v_quote := r.quote;
  else
    v_matches := public.tr_estimate_matches(r.team_count, r.group_count, r.double_round,
                                            r.ko_teams, r.ko_double, r.third_place);
    if v_matches <= 0 then
      raise exception 'Maç sayısı hesaplanamadı.';
    end if;
    v_disc := coalesce((pr ->> 'discount_pct')::numeric, 0);
    v_fee := round(pk.fee_per_match * (100 - v_disc) / 100);
    v_total := v_fee * v_matches;
    v_parts := public.billing_parts(v_total);
    v_quote := jsonb_build_object(
      'package_id', pk.id, 'package', pk.name,
      'matches', v_matches, 'list_fee', pk.fee_per_match,
      'discount_pct', v_disc, 'fee', v_fee, 'total', v_total,
      'payable', (v_parts ->> 'payable')::numeric, 'unit', (v_parts ->> 'unit')::int,
      'qty', (v_parts ->> 'qty')::int, 'product', v_parts ->> 'product');
    update public.tournament_requests
       set package_id = pk.id, quote = v_quote, updated_at = now()
     where id = r.id;
  end if;
  return v_quote || jsonb_build_object(
    'request_id', r.id, 'code', r.code, 'converted', false,
    'paid_amount', r.paid_amount,
    'due', greatest((v_quote ->> 'payable')::numeric - r.paid_amount, 0),
    'parts', public.billing_parts(greatest((v_quote ->> 'payable')::numeric - r.paid_amount, 0)));
end $$;
revoke all on function public.tournament_request_checkout(text, uuid) from public, anon;
grant execute on function public.tournament_request_checkout(text, uuid) to authenticated;

-- 14) Ödenen talep → turnuva (sunucu; admin kontrolü yok). iap-verify çağırır.
create or replace function public.iap_apply_request_payment(p_request uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  r public.tournament_requests;
  v_paid numeric;
  v_name text;
  v_groups int;
  v_teams int;
  v_start int;
  v_league uuid;
  v_season uuid;
  v_sd date := current_date + ((6 - extract(isodow from current_date)::int + 7) % 7);
  v_uid uuid;
begin
  select * into r from public.tournament_requests where id = p_request for update;
  if not found then
    raise exception 'request_not_found';
  end if;
  select coalesce(sum(amount_try), 0) into v_paid
    from public.iap_purchases
   where request_id = p_request and kind = 'tournament' and refunded_at is null;
  update public.tournament_requests
     set paid_amount = v_paid,
         paid_at = case when v_paid > 0 then coalesce(paid_at, now()) else paid_at end
   where id = r.id;

  if r.league_id is not null then
    -- Zaten kurulmuş: sonraki ödemeler sezona işlenir.
    select s.id into v_season from public.seasons s
     where s.league_id = r.league_id and s.deleted_at is null
     order by s.created_at limit 1;
    update public.iap_purchases set season_id = v_season
     where request_id = p_request and season_id is null;
    if v_season is not null then
      perform public.billing_apply_holds(v_season);
    end if;
    return jsonb_build_object('converted', true, 'league_id', r.league_id, 'season_id', v_season,
                              'paid', v_paid);
  end if;
  if r.quote is null or v_paid < (r.quote ->> 'payable')::numeric then
    return jsonb_build_object('converted', false, 'paid', v_paid,
                              'due', greatest(coalesce((r.quote ->> 'payable')::numeric, 0) - v_paid, 0));
  end if;

  -- Turnuvayı kur (convert_tournament_request ile aynı düzen).
  v_name := left(btrim(coalesce(nullif(btrim(r.name), ''), r.contact_name || ' Turnuvası')), 80);
  v_groups := greatest(coalesce(r.group_count, 1), 1);
  v_teams := coalesce(r.team_count, 0);
  v_start := case
    when r.players_format ~ '^\d+\+1$' then split_part(r.players_format, '+', 1)::int + 1
    when r.players_format ~ '^\d+$' then r.players_format::int
    else 11
  end;
  if v_sd <= current_date then
    v_sd := v_sd + 7;
  end if;

  insert into public.leagues (name) values (v_name) returning id into v_league;
  insert into public.seasons (
    league_id, name, start_date, end_date, city, country,
    starting_player_count, sub_player_count, match_period_duration,
    number_of_player_changes, is_double_round, number_of_groups,
    teams_per_group, is_active, is_default, fee_per_match, billing_enforced
  ) values (
    v_league, extract(year from v_sd)::int || ' Sezonu',
    v_sd, v_sd + 120, nullif(left(btrim(coalesce(r.city, '')), 30), ''), 'Türkiye',
    v_start, 7, 25, 3, r.double_round, v_groups,
    case when v_teams > 0 then ceil(v_teams::numeric / v_groups)::int else 4 end,
    true, true, (r.quote ->> 'fee')::numeric, true
  ) returning id into v_season;

  if v_groups = 1 then
    insert into public.groups (season_id, name) values (v_season, v_name);
  else
    insert into public.groups (season_id, name)
    select v_season, chr(64 + g) || ' Grubu'
      from generate_series(1, least(v_groups, 26)) g;
  end if;

  -- Paket sezona (ücretli işlemler pakete göre).
  if r.package_id is not null then
    insert into public.season_ai_settings (season_id, package_id)
    values (v_season, r.package_id)
    on conflict (season_id) do update set package_id = excluded.package_id;
    perform public.ai_sync_season_flags(v_season);
  end if;

  -- Kurucu: talep sahibinin telefonu (hesabı varsa hemen bağlanır).
  insert into public.league_owner_invites (league_id, phone_raw10, full_name)
  values (v_league, r.phone_raw10, left(coalesce(nullif(btrim(r.contact_name), ''), 'Kurucu'), 80))
  on conflict (league_id, phone_raw10) do update set full_name = excluded.full_name;
  v_uid := public.account_uid_for_phone(r.phone_raw10);
  if v_uid is not null then
    perform public.link_league_owner_invites(r.phone_raw10, v_uid);
  end if;

  update public.tournament_requests
     set league_id = v_league, converted_at = now(), status = 'won'
   where id = r.id;
  update public.iap_purchases set season_id = v_season
   where request_id = p_request;

  begin
    perform public.telegram_notify(
      array(select user_id from public.admins where user_id is not null),
      '💳 Turnuva ödemesi alındı · ' || r.code || E'\n' || v_name
        || ' · ' || coalesce(r.quote ->> 'package', '') || ' · '
        || to_char(v_paid, 'FM999G999G990') || ' TL' || E'\nTurnuva kendiliğinden kuruldu.');
  exception when others then null;
  end;

  return jsonb_build_object('converted', true, 'league_id', v_league, 'season_id', v_season,
                            'paid', v_paid);
end $$;
revoke all on function public.iap_apply_request_payment(uuid) from public, anon, authenticated;

-- Sezona ödeme işlendikten sonra (iap-verify): bekleyen maçları aç.
create or replace function public.iap_apply_season_payment(p_season uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform public.billing_apply_holds(p_season);
end $$;
revoke all on function public.iap_apply_season_payment(uuid) from public, anon, authenticated;

-- 15) Paket listesi / kaydı: ücret, gösterim, kısa açıklama
create or replace function public.ai_packages_list()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id,
             'name', p.name,
             'features', to_jsonb(p.features),
             'fee', p.fee_per_match,
             'show', p.show_in_request,
             'desc', p.short_desc,
             'seasons', (select count(*) from public.season_ai_settings st
                          where st.package_id = p.id)
           ) order by p.sort_order, p.created_at)
    from public.ai_packages p
  ), '[]'::jsonb);
end $$;

create or replace function public.ai_packages_save(p_items jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  it   jsonb;
  i    integer := 0;
  v_id uuid;
  v_name text;
  v_features text[];
  v_fee numeric;
  v_show boolean;
  v_desc text;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    i := i + 1;
    v_name := trim(coalesce(it ->> 'name', ''));
    if v_name = '' then
      raise exception 'Paket adı boş olamaz.';
    end if;
    select coalesce(array_agg(f order by array_position(public.ai_feature_keys(), f)), '{}')
      into v_features
      from (select distinct jsonb_array_elements_text(coalesce(it -> 'features', '[]'::jsonb)) as f) x
     where f = any (public.ai_feature_keys());
    v_fee := nullif(it ->> 'fee', '')::numeric;
    if v_fee is not null and v_fee < 0 then
      raise exception 'Maç başı ücret eksi olamaz.';
    end if;
    v_show := coalesce((it ->> 'show')::boolean, false);
    v_desc := nullif(left(btrim(coalesce(it ->> 'desc', '')), 80), '');
    v_id := nullif(it ->> 'id', '')::uuid;
    if v_id is null then
      insert into public.ai_packages (name, features, sort_order, fee_per_match, show_in_request, short_desc)
      values (v_name, v_features, i, v_fee, v_show, v_desc);
    else
      update public.ai_packages
         set name = v_name, features = v_features, sort_order = i, updated_at = now(),
             fee_per_match = case when it ? 'fee' then v_fee else fee_per_match end,
             show_in_request = case when it ? 'show' then v_show else show_in_request end,
             short_desc = case when it ? 'desc' then v_desc else short_desc end
       where id = v_id;
    end if;
  end loop;
  perform public.ai_sync_season_flags(st.season_id)
     from public.season_ai_settings st where st.package_id is not null;
exception
  when unique_violation then
    raise exception 'Aynı adla iki paket olamaz.';
end $$;

-- İlk turnuva indirimi (admin): tournament_pricing.first_discount_pct
create or replace function public.admin_set_first_discount(p_pct numeric)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if p_pct is null or p_pct < 0 or p_pct > 90 then
    raise exception 'İndirim 0-90 arası olmalı.';
  end if;
  update public.app_settings
     set value = jsonb_set(value, '{first_discount_pct}', to_jsonb(p_pct))
   where key = 'tournament_pricing';
end $$;
revoke all on function public.admin_set_first_discount(numeric) from public, anon;
grant execute on function public.admin_set_first_discount(numeric) to authenticated;
