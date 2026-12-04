-- Ücretli yapay zekâ işlemleri pakete ve sezona bağlanır (2026-12-04).
--
-- İşlemler: esame (esame okuma), news (maç haberleri), clips (gol ve önemli
-- an kesitleri), h2h (kafa kafaya görsel; önden dekupe ücretsiz, dahil değil).
--
-- Karar (season_ai_check), sırayla:
--  1. Biten sezon kapalı: turnuva pasif / sezon silinmiş ya da oynanmamış maçı
--     kalmamış ve bitiş (sezon sonu ya da son maç) üzerinden 7 gün geçmiş.
--  2. Sezon ayarı: Açık / Kapalı (admin elle).
--  3. "Pakete göre": sezona paket verildiyse paketteki işlemler açık; paket
--     yoksa hepsi açık (bugünkü davranış değişmez).
--  4. Sezonun aylık sınırı (varsa) aşılmasın.
-- Paketler (ad + içerik) Paketler ekranından, sürüm gerekmeden düzenlenir.
--
-- Eski sürümler: seasons.ai_esame_enabled / ai_clips_enabled uygulamada esame
-- okuma ve gol videosu tarama düğmelerini gösterir; bu sütunlar artık kararın
-- aynası (ai_sync_season_flags, ayar değişince ve her gece). Böylece eski
-- sürümler de düğmeyi doğru gösterir / gizler.
--
-- Geri alma: supabase/manual/rollback_20261204180000_ai_packages_season_permissions.sql

create table if not exists public.ai_packages (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(trim(name)) between 1 and 40),
  features   text[] not null default '{}',
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists ai_packages_name_key on public.ai_packages (lower(trim(name)));

create table if not exists public.season_ai_settings (
  season_id   uuid primary key references public.seasons(id) on delete cascade,
  package_id  uuid references public.ai_packages(id) on delete restrict,
  -- {"esame": "on" | "off", ...}; yazılmayan işlem "Pakete göre".
  overrides   jsonb not null default '{}'::jsonb,
  -- Sezonun aylık yapay zekâ sınırı ($); null = sınırsız.
  monthly_usd numeric(8,2) check (monthly_usd is null or monthly_usd >= 0),
  updated_at  timestamptz not null default now(),
  updated_by  uuid
);

alter table public.ai_packages enable row level security;
alter table public.season_ai_settings enable row level security;
revoke all on public.ai_packages from anon, authenticated;
revoke all on public.season_ai_settings from anon, authenticated;

create or replace function public.ai_feature_keys()
returns text[] language sql immutable set search_path = ''
as $$ select array['esame', 'news', 'clips', 'h2h']::text[] $$;

-- ai_usage_log.purpose → işlem.
create or replace function public.ai_purpose_feature(p text)
returns text language sql immutable set search_path = ''
as $$
  select case
    when p = 'esame' then 'esame'
    when p like 'news%' then 'news'
    when p = 'h2h' then 'h2h'
    else 'clips'
  end
$$;

-- Sezon bitti mi (ücretli işlemler kendiliğinden kapanır).
create or replace function public.season_ai_finished(p_season_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select s.deleted_at is not null
        or l.status = 'passive'
        or l.is_active = false
        or (
          not exists (
            select 1 from public.matches m
            where m.season_id = s.id
              and m.status in ('notStarted', 'live', 'halftime', 'postponed')
          )
          and coalesce(
            greatest(
              s.end_date,
              (select max(m.match_date) from public.matches m where m.season_id = s.id)
            ),
            current_date
          ) < current_date - 7
        )
    from public.seasons s
    join public.leagues l on l.id = s.league_id
    where s.id = p_season_id
  ), true)
$$;

-- Sezonun bu ayki yapay zekâ harcaması ($), isteğe bağlı tek işlem için.
create or replace function public.season_ai_spent(p_season_id uuid, p_feature text default null)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(u.cost_usd), 0)
  from public.ai_usage_log u
  join public.matches m on m.id = u.match_id
  where m.season_id = p_season_id
    and u.created_at >= date_trunc('month', now())
    and (p_feature is null or public.ai_purpose_feature(u.purpose) = p_feature)
$$;

-- Tek işlemin durumu: {ok, reason, message}. reason: finished | off | on |
-- package | not_in_package | budget | no_package.
create or replace function public.season_ai_check(
  p_season_id uuid,
  p_feature text,
  p_cost numeric default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  st     public.season_ai_settings;
  v_over text;
  v_pkg  public.ai_packages;
  v_reason text;
begin
  if not (p_feature = any (public.ai_feature_keys())) then
    return jsonb_build_object('ok', true, 'reason', 'unknown');
  end if;
  if public.season_ai_finished(p_season_id) then
    return jsonb_build_object('ok', false, 'reason', 'finished',
      'message', 'Sezon tamamlandığı için kapalı.');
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
$$;

-- Uygulama için: sezonda hangi işlemler açık ({esame: true, ...}).
create or replace function public.season_ai_features(p_season_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_object_agg(k, (public.season_ai_check(p_season_id, k, 0) ->> 'ok')::boolean)
  from unnest(public.ai_feature_keys()) as k
$$;

-- Eski sütunları karara eşitler (eski sürümler düğmeyi bunlarla gösterir).
-- Yalnız değişen sezonlar güncellenir; döner: güncellenen sezon sayısı.
create or replace function public.ai_sync_season_flags(p_season_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  with x as (
    select s.id,
           (public.season_ai_check(s.id, 'esame', 0) ->> 'ok')::boolean as esame,
           (public.season_ai_check(s.id, 'clips', 0) ->> 'ok')::boolean as clips
    from public.seasons s
    where (p_season_id is null or s.id = p_season_id)
  )
  update public.seasons s
     set ai_esame_enabled = x.esame,
         ai_clips_enabled = x.clips
    from x
   where s.id = x.id
     and (s.ai_esame_enabled is distinct from x.esame
          or s.ai_clips_enabled is distinct from x.clips);
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ------------------------------------------------------------ admin

-- Devam eden sezonu olan turnuvalar (Yapay Zekâ Yönetimi seçimi).
create or replace function public.ai_admin_leagues()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'logo_url', l.logo_url)
                     order by l.name)
    from public.leagues l
    where exists (
      select 1 from public.seasons s
      where s.league_id = l.id and s.deleted_at is null
        and not public.season_ai_finished(s.id)
    )
  ), '[]'::jsonb);
end;
$$;

-- Turnuvanın devam eden sezonları ve sezon davranış ayarları.
create or replace function public.ai_admin_seasons(p_league_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', s.id,
             'name', s.name,
             'is_default', s.is_default,
             'auto_publish', s.ai_clips_auto_publish,
             'moments', s.ai_moments_enabled,
             'commentary', s.has_commentary
           ) order by s.start_date desc nulls last)
    from public.seasons s
    where s.league_id = p_league_id and s.deleted_at is null
      and not public.season_ai_finished(s.id)
  ), '[]'::jsonb);
end;
$$;

-- Sezonun paketi, ayarları, işlemlerin durumu ve bu ayki harcama.
create or replace function public.ai_season_state(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
$$;

create or replace function public.ai_season_set_package(p_season_id uuid, p_package_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

-- p_state: package (Pakete göre) | on (Açık) | off (Kapalı).
create or replace function public.ai_season_set_override(
  p_season_id uuid,
  p_feature text,
  p_state text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if not (p_feature = any (public.ai_feature_keys())) then
    raise exception 'Geçersiz işlem.';
  end if;
  if p_state not in ('package', 'on', 'off') then
    raise exception 'Geçersiz seçim.';
  end if;
  insert into public.season_ai_settings (season_id, overrides, updated_at, updated_by)
  values (
    p_season_id,
    case when p_state = 'package' then '{}'::jsonb
         else jsonb_build_object(p_feature, p_state) end,
    now(), auth.uid()
  )
  on conflict (season_id) do update
    set overrides = case
          when p_state = 'package' then public.season_ai_settings.overrides - p_feature
          else public.season_ai_settings.overrides || jsonb_build_object(p_feature, p_state)
        end,
        updated_at = now(),
        updated_by = auth.uid();
  perform public.ai_sync_season_flags(p_season_id);
end;
$$;

create or replace function public.ai_season_set_limit(p_season_id uuid, p_usd numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  insert into public.season_ai_settings (season_id, monthly_usd, updated_at, updated_by)
  values (p_season_id, p_usd, now(), auth.uid())
  on conflict (season_id) do update
    set monthly_usd = excluded.monthly_usd, updated_at = now(), updated_by = auth.uid();
end;
$$;

create or replace function public.ai_packages_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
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
             'seasons', (select count(*) from public.season_ai_settings st
                          where st.package_id = p.id)
           ) order by p.sort_order, p.created_at)
    from public.ai_packages p
  ), '[]'::jsonb);
end;
$$;

-- Paketlerin hepsi tek seferde: [{id|null, name, features}] (sıra = dizideki
-- sıra). Silme ayrı (ai_package_delete).
create or replace function public.ai_packages_save(p_items jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  it   jsonb;
  i    integer := 0;
  v_id uuid;
  v_name text;
  v_features text[];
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
    v_id := nullif(it ->> 'id', '')::uuid;
    if v_id is null then
      insert into public.ai_packages (name, features, sort_order)
      values (v_name, v_features, i);
    else
      update public.ai_packages
         set name = v_name, features = v_features, sort_order = i, updated_at = now()
       where id = v_id;
    end if;
  end loop;
  -- İçerik değişince paketli sezonların eski sütunları güncellenir.
  perform public.ai_sync_season_flags(st.season_id)
     from public.season_ai_settings st where st.package_id is not null;
exception
  when unique_violation then
    raise exception 'Aynı adla iki paket olamaz.';
end;
$$;

create or replace function public.ai_package_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select count(*) into n from public.season_ai_settings where package_id = p_id;
  if n > 0 then
    raise exception '% sezonda kullanılıyor; önce o sezonlardan kaldırın.', n;
  end if;
  delete from public.ai_packages where id = p_id;
end;
$$;

revoke execute on function public.season_ai_finished(uuid) from public, anon;
revoke execute on function public.season_ai_spent(uuid, text) from public, anon;
revoke execute on function public.season_ai_check(uuid, text, numeric) from public, anon;
revoke execute on function public.season_ai_features(uuid) from public, anon;
revoke execute on function public.ai_sync_season_flags(uuid) from public, anon, authenticated;
revoke execute on function public.ai_admin_leagues() from public, anon;
revoke execute on function public.ai_admin_seasons(uuid) from public, anon;
revoke execute on function public.ai_season_state(uuid) from public, anon;
revoke execute on function public.ai_season_set_package(uuid, uuid) from public, anon;
revoke execute on function public.ai_season_set_override(uuid, text, text) from public, anon;
revoke execute on function public.ai_season_set_limit(uuid, numeric) from public, anon;
revoke execute on function public.ai_packages_list() from public, anon;
revoke execute on function public.ai_packages_save(jsonb) from public, anon;
revoke execute on function public.ai_package_delete(uuid) from public, anon;
grant execute on function public.season_ai_check(uuid, text, numeric) to authenticated, service_role;
grant execute on function public.season_ai_features(uuid) to authenticated, service_role;
grant execute on function public.ai_sync_season_flags(uuid) to service_role;
grant execute on function public.ai_admin_leagues() to authenticated;
grant execute on function public.ai_admin_seasons(uuid) to authenticated;
grant execute on function public.ai_season_state(uuid) to authenticated;
grant execute on function public.ai_season_set_package(uuid, uuid) to authenticated;
grant execute on function public.ai_season_set_override(uuid, text, text) to authenticated;
grant execute on function public.ai_season_set_limit(uuid, numeric) to authenticated;
grant execute on function public.ai_packages_list() to authenticated;
grant execute on function public.ai_packages_save(jsonb) to authenticated;
grant execute on function public.ai_package_delete(uuid) to authenticated;

-- Eski sezon anahtarları (kapalı olanlar) sezon ayarına taşınır.
insert into public.season_ai_settings (season_id, overrides)
select s.id,
       jsonb_strip_nulls(jsonb_build_object(
         'esame', case when s.ai_esame_enabled = false then 'off' end,
         'clips', case when s.ai_clips_enabled = false then 'off' end))
from public.seasons s
where s.deleted_at is null
  and (s.ai_esame_enabled = false or s.ai_clips_enabled = false)
on conflict (season_id) do nothing;

-- İlk eşitleme (biten sezonlarda eski sütunlar kapanır).
select public.ai_sync_season_flags();

-- Her gece biten sezonlar için eşitleme (03:20 TSİ).
select cron.unschedule('ai-sync-season-flags')
 where exists (select 1 from cron.job where jobname = 'ai-sync-season-flags');
select cron.schedule('ai-sync-season-flags', '20 0 * * *',
                     $$select public.ai_sync_season_flags()$$);

notify pgrst, 'reload schema';
