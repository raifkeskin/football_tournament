-- Geri alma: 20261207170000_package_center (Paket Merkezi faz 1).
-- Eski fonksiyon tanımları göçten önce canlıdan alındı.
begin;
CREATE OR REPLACE FUNCTION public.season_ai_check(p_season_id uuid, p_feature text, p_cost numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  st       public.season_ai_settings;
  v_over   text;
  v_pkg    public.ai_packages;
  v_reason text;
  v_sport  text;
  v_stream boolean;
begin
  if not (p_feature = any (public.ai_feature_keys())) then
    return jsonb_build_object('ok', true, 'reason', 'unknown');
  end if;
  if public.season_ai_finished(p_season_id) then
    return jsonb_build_object('ok', false, 'reason', 'finished',
      'message', 'Sezon tamamlandığı için kapalı.');
  end if;
  select l.sport, s.live_stream_enabled into v_sport, v_stream
    from public.seasons s
    join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;
  if v_sport = 'basketball' and p_feature <> 'news' then
    return jsonb_build_object('ok', false, 'reason', 'sport',
      'message', 'Basketbol turnuvasında yok.');
  end if;
  if p_feature in ('clips', 'moments') and v_stream = false then
    return jsonb_build_object('ok', false, 'reason', 'no_stream',
      'message', 'Sezonda canlı yayın yok.');
  end if;
  select * into st from public.season_ai_settings where season_id = p_season_id;
  v_over := st.overrides ->> p_feature;
  if v_over = 'off' then
    return jsonb_build_object('ok', false, 'reason', 'off',
      'message', 'Bu turnuvada kapalı.');
  end if;
  if v_over = 'on' then
    v_reason := 'on';
  elsif st.package_id is null then
    if p_feature = 'moments' then
      return jsonb_build_object('ok', false, 'reason', 'default_off',
        'message', 'Paket yokken kapalı; Açık seçilince çalışır.');
    end if;
    v_reason := 'no_package';
  else
    select * into v_pkg from public.ai_packages where id = st.package_id;
    if not found or not (p_feature = any (v_pkg.features)) then
      return jsonb_build_object('ok', false, 'reason', 'not_in_package',
        'message', 'Bu işlem turnuvanın paketinde yok.');
    end if;
    v_reason := 'package';
  end if;
  if st.monthly_usd is not null
     and public.season_ai_spent(p_season_id) + coalesce(p_cost, 0) > st.monthly_usd then
    return jsonb_build_object('ok', false, 'reason', 'budget',
      'message', 'Bu sezonun aylık sınırı doldu.');
  end if;
  return jsonb_build_object('ok', true, 'reason', v_reason);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.ai_season_set_package(p_season_id uuid, p_package_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  insert into public.season_ai_settings (season_id, package_id, updated_at, updated_by)
  values (p_season_id, p_package_id, now(), auth.uid())
  on conflict (season_id) do update
    set package_id = excluded.package_id, updated_at = now(), updated_by = auth.uid();
  perform public.ai_sync_season_flags(p_season_id);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.ai_season_state(p_season_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  st  public.season_ai_settings;
  pkg public.ai_packages;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select * into st from public.season_ai_settings where season_id = p_season_id;
  if st.package_id is not null then
    select * into pkg from public.ai_packages where id = st.package_id;
  end if;
  return jsonb_build_object(
    'package_id', st.package_id,
    'package_name', pkg.name,
    'monthly_usd', st.monthly_usd,
    'spent_usd', public.season_ai_spent(p_season_id),
    'finished', public.season_ai_finished(p_season_id),
    'features', (
      select jsonb_agg(jsonb_build_object(
               'key', k,
               'override', coalesce(st.overrides ->> k, 'package'),
               'in_package', pkg.id is null or k = any (pkg.features),
               'check', public.season_ai_check(p_season_id, k, 0),
               'spent_usd', public.season_ai_spent(p_season_id, k)
             ) order by array_position(public.ai_feature_keys(), k))
      from unnest(public.ai_feature_keys()) as k
    )
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.ai_packages_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.ai_packages_save(p_items jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.tournament_pricing()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;

CREATE OR REPLACE FUNCTION public.iap_apply_request_payment(p_request uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;

drop function if exists public.tournament_request_checkout(text, uuid, text[]);
CREATE OR REPLACE FUNCTION public.tournament_request_checkout(p_code text, p_package_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
;
revoke all on function public.tournament_request_checkout(text, uuid) from public, anon;
grant execute on function public.tournament_request_checkout(text, uuid) to authenticated;

drop function if exists public.season_features(uuid);
drop function if exists public.season_package_features(uuid);
drop function if exists public.ai_package_apply_existing(uuid);
drop function if exists public.ai_package_snapshot(uuid);
drop function if exists public.package_items_list();
drop function if exists public.package_item_save(jsonb);
drop function if exists public.package_item_delete(text);
drop function if exists public.admin_set_custom_package(jsonb);
drop function if exists public.custom_package_fee(text[]);
alter table public.season_ai_settings drop column if exists package_snapshot;
alter table public.ai_packages drop constraint if exists ai_packages_audience_chk;
alter table public.ai_packages drop column if exists badge;
alter table public.ai_packages drop column if exists audience;
update public.app_settings set value = value - 'custom' where key = 'tournament_pricing';
drop table if exists public.package_items;
commit;
