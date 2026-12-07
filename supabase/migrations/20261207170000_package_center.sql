-- Paket Merkezi (faz 1): kalem kataloğu + paket kopyası + Kendin Oluştur.
--
-- * package_items: satılabilir kalemler (kurucu / kullanıcı). Ad, açıklama,
--   birim fiyat ve durum sürümsüz değişir. Kalemin uygulamadaki karşılığı
--   anahtarıdır (key); yeni bir özellik kodlanınca anahtarı buraya eklenir.
-- * ai_packages: audience (tournament/user) + badge (Önerilen).
-- * season_ai_settings.package_snapshot: sezona verilen paketin o anki
--   içeriği. Paket sonradan değişirse mevcut sezonlar etkilenmez;
--   ai_package_apply_existing ile istenirse hepsine uygulanır.
-- * Kendin Oluştur: tournament_pricing.custom {enabled, base_fee,
--   bundle_min, bundle_pct}; fiyat sunucuda hesaplanır.
--
-- Geri alma: supabase/manual/rollback_20261207170000_package_center.sql

-- ───────────── Kalem kataloğu ─────────────
create table if not exists public.package_items (
  key text primary key check (key ~ '^[a-z][a-z0-9_]{1,30}$'),
  audience text not null check (audience in ('tournament', 'user')),
  name text not null check (length(btrim(name)) between 1 and 40),
  description text check (description is null or length(description) <= 120),
  icon text,
  unit_price numeric(10, 2) check (unit_price is null or unit_price >= 0),
  status text not null default 'active' check (status in ('active', 'soon', 'hidden')),
  cost_purposes text[] not null default '{}',
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.package_items enable row level security;
revoke all on public.package_items from anon, authenticated;

insert into public.package_items
  (key, audience, name, description, icon, unit_price, status, cost_purposes, sort_order)
values
  ('esame', 'tournament', 'Esame okuma', 'Kâğıttan fotoğrafla kadro girişi', 'scan', 75, 'active', '{esame}', 1),
  ('news', 'tournament', 'Maç haberleri', 'Maç önü, maç sonucu ve günün haberi', 'news', 75, 'active', '{news_pre,news_post,news_day}', 2),
  ('clips', 'tournament', 'Gol videoları', 'Her golün videosu ve hikâye videosu', 'movie', 250, 'active', '{goals,kickoff,clock,second_half,full}', 3),
  ('moments', 'tournament', 'Önemli anlar', 'Kurtarış, direk, kaçan pozisyon videoları', 'moment', 200, 'active', '{moments}', 4),
  ('h2h', 'tournament', 'Dev Randevu afişi', 'İki takımın karşılaşma afişi', 'face', 75, 'active', '{h2h}', 5),
  ('stats', 'tournament', 'Maç istatistiği', 'Şut, korner, topla oynama', 'stats', 150, 'soon', '{}', 6),
  ('goal_videos', 'user', 'Gol videolarını izle', 'Turnuvada gol videosu varsa', 'movie', null, 'active', '{}', 11),
  ('key_moments', 'user', 'Önemli anları izle', 'Kaçan pozisyonlar dahil', 'moment', null, 'active', '{}', 12),
  ('goal_video_share', 'user', 'Gol videolarını paylaş', 'Hikâye olarak paylaş', 'share', null, 'active', '{}', 13),
  ('posters', 'user', 'Afişleri paylaş', 'Maç, gol ve sezon afişleri', 'poster', null, 'active', '{}', 14),
  ('detailed_stats', 'user', 'Detaylı istatistikler', 'Maç maç kişisel istatistik', 'stats', null, 'soon', '{}', 15)
on conflict (key) do nothing;

-- ───────────── Paketler: hedef + rozet ─────────────
alter table public.ai_packages
  add column if not exists audience text not null default 'tournament',
  add column if not exists badge text;
do $$ begin
  alter table public.ai_packages
    add constraint ai_packages_audience_chk check (audience in ('tournament', 'user'));
exception when duplicate_object then null;
end $$;

-- ───────────── Sezona verilen paketin kopyası ─────────────
alter table public.season_ai_settings
  add column if not exists package_snapshot jsonb;

create or replace function public.ai_package_snapshot(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_build_object('name', p.name, 'features', to_jsonb(p.features),
                            'fee', p.fee_per_match, 'at', now())
    from public.ai_packages p where p.id = p_id
$$;
revoke all on function public.ai_package_snapshot(uuid) from public, anon, authenticated;

-- Bugünkü atamalar: kopyası alınır (davranış değişmez).
update public.season_ai_settings st
   set package_snapshot = public.ai_package_snapshot(st.package_id)
 where st.package_id is not null and st.package_snapshot is null;

-- Sezonun paket kalemleri: kopya → paket → null (paket yok).
create or replace function public.season_package_features(p_season_id uuid)
returns text[]
language sql
stable
security definer
set search_path to ''
as $$
  select case
    when st.package_snapshot is not null then
      array(select jsonb_array_elements_text(coalesce(st.package_snapshot -> 'features', '[]'::jsonb)))
    when st.package_id is not null then
      (select p.features from public.ai_packages p where p.id = st.package_id)
    else null
  end
  from public.season_ai_settings st
  where st.season_id = p_season_id
$$;
revoke all on function public.season_package_features(uuid) from public, anon;
grant execute on function public.season_package_features(uuid) to authenticated;

-- ───────────── İşlem kararı: kopyaya göre ─────────────
create or replace function public.season_ai_check(p_season_id uuid, p_feature text, p_cost numeric default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  st       public.season_ai_settings;
  v_over   text;
  v_feats  text[];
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
  v_feats := public.season_package_features(p_season_id);
  if v_over = 'on' then
    v_reason := 'on';
  elsif v_feats is null then
    if p_feature = 'moments' then
      return jsonb_build_object('ok', false, 'reason', 'default_off',
        'message', 'Paket yokken kapalı; Açık seçilince çalışır.');
    end if;
    v_reason := 'no_package';
  else
    if not (p_feature = any (v_feats)) then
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
$function$;

-- Sezonun bütün kurucu kalemleri (yapay zekâ dışı yeni kalemler dahil):
-- {key: true/false}. Uygulama yeni kalemleri bununla kontrol eder.
create or replace function public.season_features(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_feats text[] := public.season_package_features(p_season_id);
  v_over jsonb := coalesce((select overrides from public.season_ai_settings
                             where season_id = p_season_id), '{}'::jsonb);
begin
  return coalesce((
    select jsonb_object_agg(i.key,
      case
        when i.key = any (public.ai_feature_keys()) then
          (public.season_ai_check(p_season_id, i.key, 0) ->> 'ok')::boolean
        when v_over ->> i.key = 'off' then false
        when v_over ->> i.key = 'on' then true
        -- Paket yokken yeni (yapay zekâ dışı) kalemler kapalı.
        else v_feats is not null and i.key = any (v_feats)
      end)
      from public.package_items i
     where i.audience = 'tournament' and i.status <> 'hidden'
  ), '{}'::jsonb);
end $$;
revoke all on function public.season_features(uuid) from public, anon;
grant execute on function public.season_features(uuid) to authenticated;

-- ───────────── Sezona paket verme: kopya alınır ─────────────
create or replace function public.ai_season_set_package(p_season_id uuid, p_package_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  insert into public.season_ai_settings (season_id, package_id, package_snapshot, updated_at, updated_by)
  values (p_season_id, p_package_id, public.ai_package_snapshot(p_package_id), now(), auth.uid())
  on conflict (season_id) do update
    set package_id = excluded.package_id,
        package_snapshot = excluded.package_snapshot,
        updated_at = now(), updated_by = auth.uid();
  perform public.ai_sync_season_flags(p_season_id);
end;
$function$;

-- Paketin güncel içeriğini onu kullanan bütün sezonlara uygular.
create or replace function public.ai_package_apply_existing(p_id uuid)
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  n integer;
  v_snap jsonb := public.ai_package_snapshot(p_id);
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if v_snap is null then
    raise exception 'Paket bulunamadı.';
  end if;
  update public.season_ai_settings
     set package_snapshot = v_snap, updated_at = now(), updated_by = auth.uid()
   where package_id = p_id;
  get diagnostics n = row_count;
  perform public.ai_sync_season_flags(st.season_id)
     from public.season_ai_settings st where st.package_id = p_id;
  return n;
end $$;
revoke all on function public.ai_package_apply_existing(uuid) from public, anon;
grant execute on function public.ai_package_apply_existing(uuid) to authenticated;

create or replace function public.ai_season_state(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  st  public.season_ai_settings;
  pkg public.ai_packages;
  v_feats text[] := public.season_package_features(p_season_id);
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
    'package_name', coalesce(pkg.name, st.package_snapshot ->> 'name'),
    -- Paket sonradan değişti, bu sezon eski içerikte.
    'package_stale', pkg.id is not null and st.package_snapshot is not null
                     and (st.package_snapshot -> 'features') is distinct from to_jsonb(pkg.features),
    'monthly_usd', st.monthly_usd,
    'spent_usd', public.season_ai_spent(p_season_id),
    'finished', public.season_ai_finished(p_season_id),
    'features', (
      select jsonb_agg(jsonb_build_object(
               'key', k,
               'override', coalesce(st.overrides ->> k, 'package'),
               'in_package', v_feats is null or k = any (v_feats),
               'check', public.season_ai_check(p_season_id, k, 0),
               'spent_usd', public.season_ai_spent(p_season_id, k)
             ) order by array_position(public.ai_feature_keys(), k))
      from unnest(public.ai_feature_keys()) as k
    )
  );
end;
$function$;

-- ───────────── Katalog (admin) ─────────────
create or replace function public.package_items_list()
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
             'key', i.key, 'audience', i.audience, 'name', i.name,
             'desc', i.description, 'icon', i.icon, 'price', i.unit_price,
             'status', i.status,
             -- Son 90 gün: maç başı bizim maliyet (işlem günü kuruyla TL).
             'cost_tl', (
               select round(sum(l.cost_try) / nullif(count(distinct l.match_id), 0), 2)
                 from public.ai_usage_log l
                where l.purpose = any (i.cost_purposes)
                  and l.created_at > now() - interval '90 days'),
             'packages', (select count(*) from public.ai_packages p where i.key = any (p.features))
           ) order by i.audience, i.sort_order, i.name)
      from public.package_items i
  ), '[]'::jsonb);
end $$;
revoke all on function public.package_items_list() from public, anon;
grant execute on function public.package_items_list() to authenticated;

create or replace function public.package_item_save(p_item jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_key text := lower(btrim(coalesce(p_item ->> 'key', '')));
  v_name text := btrim(coalesce(p_item ->> 'name', ''));
  v_aud text := coalesce(p_item ->> 'audience', 'tournament');
  v_status text := coalesce(p_item ->> 'status', 'active');
  v_price numeric := nullif(p_item ->> 'price', '')::numeric;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if v_key !~ '^[a-z][a-z0-9_]{1,30}$' then
    raise exception 'Kalem anahtarı geçersiz (küçük harf, rakam, alt çizgi).';
  end if;
  if v_name = '' then
    raise exception 'Kalem adı boş olamaz.';
  end if;
  if v_price is not null and v_price < 0 then
    raise exception 'Fiyat eksi olamaz.';
  end if;
  insert into public.package_items (key, audience, name, description, icon, unit_price, status, sort_order)
  values (v_key, v_aud, left(v_name, 40), nullif(left(btrim(coalesce(p_item ->> 'desc', '')), 120), ''),
          nullif(p_item ->> 'icon', ''), v_price, v_status,
          coalesce((select max(sort_order) + 1 from public.package_items), 1))
  on conflict (key) do update
    set name = excluded.name,
        description = excluded.description,
        icon = coalesce(excluded.icon, public.package_items.icon),
        unit_price = excluded.unit_price,
        status = excluded.status,
        updated_at = now();
end $$;
revoke all on function public.package_item_save(jsonb) from public, anon;
grant execute on function public.package_item_save(jsonb) to authenticated;

create or replace function public.package_item_delete(p_key text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  n integer;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if p_key = any (public.ai_feature_keys())
     or p_key in ('goal_videos', 'key_moments', 'goal_video_share', 'posters', 'detailed_stats') then
    raise exception 'Uygulamada karşılığı olan kalem silinemez; Gizli yapabilirsiniz.';
  end if;
  select count(*) into n from public.ai_packages where p_key = any (features);
  if n > 0 then
    raise exception '% pakette kullanılıyor; önce paketlerden çıkarın.', n;
  end if;
  delete from public.package_items where key = p_key;
end $$;
revoke all on function public.package_item_delete(text) from public, anon;
grant execute on function public.package_item_delete(text) to authenticated;

-- ───────────── Paket listesi / kaydı (admin) ─────────────
create or replace function public.ai_packages_list()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id,
             'name', p.name,
             'audience', p.audience,
             'badge', p.badge,
             'features', to_jsonb(p.features),
             'fee', p.fee_per_match,
             'show', p.show_in_request,
             'desc', p.short_desc,
             'seasons', (select count(*) from public.season_ai_settings st
                          where st.package_id = p.id),
             -- Paket sonradan değişti, eski içerikte kalan sezonlar.
             'stale', (select count(*) from public.season_ai_settings st
                        where st.package_id = p.id
                          and (st.package_snapshot -> 'features') is distinct from to_jsonb(p.features))
           ) order by p.sort_order, p.created_at)
    from public.ai_packages p
  ), '[]'::jsonb);
end $function$;

create or replace function public.ai_packages_save(p_items jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  it   jsonb;
  i    integer := 0;
  v_id uuid;
  v_name text;
  v_aud text;
  v_features text[];
  v_fee numeric;
  v_show boolean;
  v_desc text;
  v_badge text;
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
    v_id := nullif(it ->> 'id', '')::uuid;
    v_aud := coalesce(it ->> 'audience',
                      (select audience from public.ai_packages where id = v_id),
                      'tournament');
    -- Kalemler katalogdan, paketin hedefine göre (gizliler hariç).
    select coalesce(array_agg(pi.key order by pi.sort_order), '{}')
      into v_features
      from public.package_items pi
     where pi.audience = v_aud and pi.status <> 'hidden'
       and pi.key in (select jsonb_array_elements_text(coalesce(it -> 'features', '[]'::jsonb)));
    v_fee := nullif(it ->> 'fee', '')::numeric;
    if v_fee is not null and v_fee < 0 then
      raise exception 'Maç başı ücret eksi olamaz.';
    end if;
    v_show := coalesce((it ->> 'show')::boolean, false);
    v_desc := nullif(left(btrim(coalesce(it ->> 'desc', '')), 80), '');
    v_badge := nullif(left(btrim(coalesce(it ->> 'badge', '')), 20), '');
    if v_id is null then
      insert into public.ai_packages (name, audience, features, sort_order, fee_per_match,
                                      show_in_request, short_desc, badge)
      values (v_name, v_aud, v_features, i, v_fee, v_show, v_desc, v_badge);
    else
      update public.ai_packages
         set name = v_name, features = v_features, sort_order = i, updated_at = now(),
             audience = v_aud,
             fee_per_match = case when it ? 'fee' then v_fee else fee_per_match end,
             show_in_request = case when it ? 'show' then v_show else show_in_request end,
             short_desc = case when it ? 'desc' then v_desc else short_desc end,
             badge = case when it ? 'badge' then v_badge else badge end
       where id = v_id;
    end if;
  end loop;
  -- Kopyası olmayan (eski) atamalar pakete göre eşitlenir; kopyalılar
  -- değişmez (Mevcut Turnuvalara Uygula ile güncellenir).
  perform public.ai_sync_season_flags(st.season_id)
     from public.season_ai_settings st
    where st.package_id is not null and st.package_snapshot is null;
exception
  when unique_violation then
    raise exception 'Aynı adla iki paket olamaz.';
end $function$;

-- ───────────── Kendin Oluştur ayarı (admin) ─────────────
create or replace function public.admin_set_custom_package(p_cfg jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v jsonb;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  v := jsonb_build_object(
    'enabled', coalesce((p_cfg ->> 'enabled')::boolean, false),
    'base_fee', greatest(coalesce((p_cfg ->> 'base_fee')::numeric, 0), 0),
    'bundle_min', greatest(coalesce((p_cfg ->> 'bundle_min')::int, 0), 0),
    'bundle_pct', least(greatest(coalesce((p_cfg ->> 'bundle_pct')::numeric, 0), 0), 90));
  update public.app_settings
     set value = jsonb_set(coalesce(value, '{}'::jsonb), '{custom}', v)
   where key = 'tournament_pricing';
end $$;
revoke all on function public.admin_set_custom_package(jsonb) from public, anon;
grant execute on function public.admin_set_custom_package(jsonb) to authenticated;

update public.app_settings
   set value = value || jsonb_build_object('custom',
         jsonb_build_object('enabled', false, 'base_fee', 500, 'bundle_min', 3, 'bundle_pct', 10))
 where key = 'tournament_pricing' and not (value ? 'custom');

-- ───────────── Turnuva Oluştur fiyatları ─────────────
create or replace function public.tournament_pricing()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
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
               'fee', p.fee_per_match, 'desc', p.short_desc, 'badge', p.badge,
               'items', (select coalesce(jsonb_agg(jsonb_build_object(
                                  'key', i.key, 'name', i.name, 'soon', i.status = 'soon')
                                  order by i.sort_order), '[]'::jsonb)
                           from public.package_items i
                          where i.key = any (p.features) and i.status <> 'hidden'))
             order by p.fee_per_match, p.sort_order)
        from public.ai_packages p
       where p.audience = 'tournament'
         and p.show_in_request and p.fee_per_match is not null and p.fee_per_match > 0
    ), '[]'::jsonb),
    'custom', case when coalesce((cfg -> 'custom' ->> 'enabled')::boolean, false) then
      (cfg -> 'custom') || jsonb_build_object('items', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'key', i.key, 'name', i.name, 'desc', i.description, 'icon', i.icon,
                 'price', i.unit_price, 'soon', i.status = 'soon')
               order by i.sort_order)
          from public.package_items i
         where i.audience = 'tournament' and i.status <> 'hidden' and i.unit_price is not null
      ), '[]'::jsonb))
    end
  );
end $function$;

-- Kendin Oluştur fiyatı (sunucu ve uygulama aynı kural).
create or replace function public.custom_package_fee(p_features text[])
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  c jsonb := coalesce((select value -> 'custom' from public.app_settings where key = 'tournament_pricing'), '{}');
  v_keys text[];
  v_sum numeric;
  v_raw numeric;
  v_disc numeric := 0;
begin
  select coalesce(array_agg(i.key order by i.sort_order), '{}'), coalesce(sum(i.unit_price), 0)
    into v_keys, v_sum
    from public.package_items i
   where i.audience = 'tournament' and i.status = 'active' and i.unit_price is not null
     and i.key = any (coalesce(p_features, '{}'));
  v_raw := coalesce((c ->> 'base_fee')::numeric, 0) + v_sum;
  if coalesce((c ->> 'bundle_min')::int, 0) > 0
     and cardinality(v_keys) >= (c ->> 'bundle_min')::int then
    v_disc := round(v_raw * coalesce((c ->> 'bundle_pct')::numeric, 0) / 100);
  end if;
  return jsonb_build_object('features', to_jsonb(v_keys), 'raw', v_raw,
                            'bundle_discount', v_disc, 'fee', v_raw - v_disc);
end $$;
revoke all on function public.custom_package_fee(text[]) from public, anon, authenticated;

-- ───────────── Ödeme: paket ya da Kendin Oluştur ─────────────
drop function if exists public.tournament_request_checkout(text, uuid);
create or replace function public.tournament_request_checkout(
  p_code text,
  p_package_id uuid default null,
  p_features text[] default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  r public.tournament_requests;
  pk public.ai_packages;
  pr jsonb;
  v_custom jsonb;
  v_name text;
  v_list numeric;
  v_feats jsonb;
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
  -- Ödeme başladıysa paket ve tutar değişmez.
  if r.paid_amount > 0 and r.quote is not null then
    v_quote := r.quote;
  else
    if p_package_id is not null then
      select * into pk from public.ai_packages
       where id = p_package_id and audience = 'tournament'
         and show_in_request and fee_per_match > 0;
      if not found then
        raise exception 'Paket bulunamadı.';
      end if;
      v_name := pk.name;
      v_list := pk.fee_per_match;
      v_feats := to_jsonb(pk.features);
    else
      if pr -> 'custom' is null or jsonb_typeof(pr -> 'custom') <> 'object' then
        raise exception 'Paket seçin.';
      end if;
      v_custom := public.custom_package_fee(p_features);
      v_name := 'Kendin Oluştur';
      v_list := (v_custom ->> 'fee')::numeric;
      v_feats := v_custom -> 'features';
      if v_list <= 0 then
        raise exception 'Paket tutarı hesaplanamadı.';
      end if;
    end if;
    v_matches := public.tr_estimate_matches(r.team_count, r.group_count, r.double_round,
                                            r.ko_teams, r.ko_double, r.third_place);
    if v_matches <= 0 then
      raise exception 'Maç sayısı hesaplanamadı.';
    end if;
    v_disc := coalesce((pr ->> 'discount_pct')::numeric, 0);
    v_fee := round(v_list * (100 - v_disc) / 100);
    v_total := v_fee * v_matches;
    v_parts := public.billing_parts(v_total);
    v_quote := jsonb_build_object(
      'package_id', pk.id, 'package', v_name, 'features', v_feats,
      'custom', p_package_id is null,
      'matches', v_matches, 'list_fee', v_list,
      'discount_pct', v_disc, 'fee', v_fee, 'total', v_total,
      'payable', (v_parts ->> 'payable')::numeric, 'unit', (v_parts ->> 'unit')::int,
      'qty', (v_parts ->> 'qty')::int, 'product', v_parts ->> 'product');
    if v_custom is not null then
      v_quote := v_quote || jsonb_build_object('bundle_discount', v_custom -> 'bundle_discount');
    end if;
    update public.tournament_requests
       set package_id = pk.id, quote = v_quote, updated_at = now()
     where id = r.id;
  end if;
  return v_quote || jsonb_build_object(
    'request_id', r.id, 'code', r.code, 'converted', false,
    'paid_amount', r.paid_amount,
    'due', greatest((v_quote ->> 'payable')::numeric - r.paid_amount, 0),
    'parts', public.billing_parts(greatest((v_quote ->> 'payable')::numeric - r.paid_amount, 0)));
end $function$;
revoke all on function public.tournament_request_checkout(text, uuid, text[]) from public, anon;
grant execute on function public.tournament_request_checkout(text, uuid, text[]) to authenticated;

-- ───────────── Ödeme tamamlanınca: sezona paket kopyası ─────────────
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
  -- Kopya teklifteki kalemlerden (Kendin Oluştur'da paket yok).
  if r.package_id is not null or jsonb_typeof(r.quote -> 'features') = 'array' then
    insert into public.season_ai_settings (season_id, package_id, package_snapshot)
    values (v_season, r.package_id,
            case when jsonb_typeof(r.quote -> 'features') = 'array' then
                   jsonb_build_object('name', r.quote ->> 'package', 'features', r.quote -> 'features',
                                      'fee', r.quote -> 'list_fee', 'at', now())
                 else public.ai_package_snapshot(r.package_id) end)
    on conflict (season_id) do update
      set package_id = excluded.package_id, package_snapshot = excluded.package_snapshot;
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
end $function$;
