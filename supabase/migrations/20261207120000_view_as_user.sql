-- Kullanıcı Gözünden Gör (yalnız admin, salt okunur).
--
-- Admin bir hesabı seçer; sunucu 30 dakikalık bir gözlem kaydı açar
-- (view_as_log: kim, kimi, ne zaman). Uygulama bu süre boyunca isteklerine
-- `x-view-as: <kayıt id>` başlığını ekler. PostgREST her istekten önce
-- pgrst_pre_request() çalıştırır: başlık yoksa hiçbir şey yapmaz (bütün
-- diğer kullanıcılar için davranış aynı kalır); başlık varsa
--   * kayıt bu admine ait, açık ve süresi dolmamış olmalı (yoksa istek
--     reddedilir),
--   * istek seçilen kişinin kimliğiyle çalışır (auth.uid(), auth.jwt(),
--     RLS ve fonksiyonlar onu görür),
--   * işlem salt okunurdur: hiçbir tablo değişmez (INSERT/UPDATE/DELETE
--     "read-only transaction" hatasıyla düşer; uygulamadaki düğmelere
--     güvenilmez).
-- Geri alma: supabase/rollback/20261207120000_view_as_user_rollback.sql

create table if not exists public.view_as_log (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null,
  target_id uuid not null,
  -- İsteklerde kullanılacak kimlik (seçilen kişinin JWT içeriği).
  claims jsonb not null,
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  ended_at timestamptz
);

create index if not exists view_as_log_admin_idx
  on public.view_as_log (admin_id, started_at desc);

alter table public.view_as_log enable row level security;
revoke all on table public.view_as_log from public, anon, authenticated;

-- Seçilebilir hesaplar (admin hariç, misafir hariç) ve son bakılma zamanı.
create or replace function public.view_as_users()
returns table (
  uid uuid,
  name text,
  phone text,
  photo_url text,
  roles text[],
  team_name text,
  league_name text,
  region_name text,
  goalkeeper boolean,
  last_viewed_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_admin uuid := auth.uid();
begin
  if v_admin is null
     or not exists (select 1 from public.admins a where a.user_id = v_admin) then
    raise exception 'Yetkiniz yok' using errcode = '42501';
  end if;

  return query
  select
    u.id,
    coalesce(
      nullif(btrim(ap.name), ''),
      nullif(btrim(concat_ws(' ', p.name, p.surname)), ''),
      nullif(btrim(ap.display_name), ''),
      nullif(btrim(u.raw_user_meta_data ->> 'name'), ''),
      split_part(coalesce(u.email, ''), '@', 1)
    )::text,
    coalesce(
      nullif(regexp_replace(split_part(coalesce(u.email, ''), '@', 1), '\D', '', 'g'), ''),
      nullif(regexp_replace(coalesce(u.phone, ''), '\D', '', 'g'), '')
    )::text,
    coalesce(nullif(btrim(p.photo_url), ''), nullif(btrim(ap.photo_url), ''))::text,
    array_remove(array[
      case when p.id is not null then 'player' end,
      case when mt.name is not null then 'manager' end,
      case when ol.name is not null then 'owner' end,
      case when rg.name is not null then 'region' end,
      case when p.id is null and lower(coalesce(ap.role, '')) = 'fan' then 'fan' end
    ], null)::text[],
    coalesce(pt.name, mt.name)::text,
    ol.name::text,
    rg.name::text,
    coalesce(p.main_position in ('Kaleci', 'GK'), false),
    lv.at
  from auth.users u
  left join lateral (
    select a.name, a.display_name, a.photo_url, a.role
      from public.app_users a
     where a.auth_uid = u.id::text
     order by a.updated_at desc nulls last
     limit 1
  ) ap on true
  left join lateral (
    select x.id, x.name, x.surname, x.photo_url, x.main_position
      from public.players x
     where x.auth_uid = u.id
     limit 1
  ) p on true
  left join lateral (
    select t.name
      from public.season_team_players stp
      join public.seasons s on s.id = stp.season_id and s.deleted_at is null
      join public.teams t on t.id = stp.team_id
     where stp.player_id = p.id and stp.is_active
     order by s.is_active desc nulls last, s.start_date desc nulls last,
              stp.created_at desc
     limit 1
  ) pt on true
  left join lateral (
    select t.name
      from public.team_managers tm
      join public.teams t on t.id = tm.team_id
      left join public.seasons s on s.id = tm.season_id
     where tm.user_id = u.id
     order by s.is_active desc nulls last, tm.created_at desc
     limit 1
  ) mt on true
  left join lateral (
    select l.name
      from public.league_owners lo
      join public.leagues l on l.id = lo.league_id and l.status = 'active'
     where lo.user_id = u.id
     order by lo.created_at desc
     limit 1
  ) ol on true
  left join lateral (
    select sr.name
      from public.region_owners ro
      join public.season_regions sr on sr.id = ro.region_id
      join public.seasons s on s.id = sr.season_id
      join public.leagues l on l.id = s.league_id
                           and coalesce(l.status, '') <> 'passive'
     where ro.user_id = u.id
     order by ro.created_at desc
     limit 1
  ) rg on true
  left join lateral (
    select max(v.started_at) as at
      from public.view_as_log v
     where v.admin_id = v_admin and v.target_id = u.id
  ) lv on true
  where not coalesce(u.is_anonymous, false)
    and u.deleted_at is null
    and not exists (select 1 from public.admins a where a.user_id = u.id);
end;
$$;

-- Gözlem kaydını açar (30 dk). Adminin açık kaydı varsa önce kapanır.
create or replace function public.view_as_start(p_target uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_admin uuid := auth.uid();
  v_user auth.users%rowtype;
  v_id uuid := gen_random_uuid();
  v_exp timestamptz := now() + interval '30 minutes';
  v_claims jsonb;
begin
  if v_admin is null
     or not exists (select 1 from public.admins a where a.user_id = v_admin) then
    raise exception 'Yetkiniz yok' using errcode = '42501';
  end if;

  select * into v_user from auth.users where id = p_target;
  if not found or coalesce(v_user.is_anonymous, false)
     or v_user.deleted_at is not null then
    raise exception 'Kullanıcı bulunamadı';
  end if;
  if exists (select 1 from public.admins a where a.user_id = p_target) then
    raise exception 'Admin hesabı seçilemez';
  end if;

  update public.view_as_log
     set ended_at = now()
   where admin_id = v_admin and ended_at is null;

  v_claims := jsonb_build_object(
    'sub', v_user.id,
    'role', 'authenticated',
    'aud', 'authenticated',
    'email', coalesce(v_user.email, ''),
    'phone', coalesce(v_user.phone, ''),
    'app_metadata', coalesce(v_user.raw_app_meta_data, '{}'::jsonb),
    'user_metadata', coalesce(v_user.raw_user_meta_data, '{}'::jsonb),
    'is_anonymous', false,
    'aal', 'aal1',
    'exp', extract(epoch from v_exp)::bigint,
    'view_as', jsonb_build_object('id', v_id, 'admin', v_admin)
  );

  insert into public.view_as_log (id, admin_id, target_id, claims, expires_at)
  values (v_id, v_admin, p_target, v_claims, v_exp);

  return jsonb_build_object(
    'id', v_id,
    'expires_at', v_exp,
    'user', jsonb_build_object(
      'id', v_user.id,
      'aud', 'authenticated',
      'role', 'authenticated',
      'email', v_user.email,
      'phone', v_user.phone,
      'created_at', v_user.created_at,
      'app_metadata', coalesce(v_user.raw_app_meta_data, '{}'::jsonb),
      'user_metadata', coalesce(v_user.raw_user_meta_data, '{}'::jsonb),
      'is_anonymous', false
    )
  );
end;
$$;

-- Gözlemden çıkış (Çık düğmesi; başlıksız çağrılır).
create or replace function public.view_as_stop(p_id uuid)
returns void
language sql
volatile
security definer
set search_path = ''
as $$
  update public.view_as_log
     set ended_at = now()
   where id = p_id and admin_id = auth.uid() and ended_at is null;
$$;

-- PostgREST'in her istekten önce çalıştırdığı fonksiyon. Başlık yoksa hemen
-- döner (normal kullanıcılar için tek iş: başlık metninde arama).
create or replace function public.pgrst_pre_request()
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_headers text := current_setting('request.headers', true);
  v_json jsonb;
  v_id uuid;
  v_sub uuid;
  v_claims jsonb;
begin
  if v_headers is null or strpos(v_headers, 'x-view-as') = 0 then
    return;
  end if;
  v_json := v_headers::jsonb;
  if not (v_json ? 'x-view-as') then
    return;
  end if;

  begin
    v_id := (v_json ->> 'x-view-as')::uuid;
    v_sub := (nullif(current_setting('request.jwt.claims', true), '')::jsonb
              ->> 'sub')::uuid;
  exception when others then
    v_id := null;
  end;

  if v_id is not null and v_sub is not null then
    select l.claims into v_claims
      from public.view_as_log l
     where l.id = v_id
       and l.admin_id = v_sub
       and l.ended_at is null
       and l.expires_at > now()
       and exists (select 1 from public.admins a where a.user_id = v_sub);
  end if;

  -- Geçersiz / süresi dolmuş gözlem: istek adminin kendi yetkisiyle de
  -- çalışmaz (yanlışlıkla admin olarak yazmasın).
  if v_claims is null then
    raise exception 'view_as_expired' using errcode = 'PT403';
  end if;

  perform set_config('request.jwt.claims', v_claims::text, true);
  perform set_config('request.jwt.claim.sub', v_claims ->> 'sub', true);
  perform set_config('transaction_read_only', 'on', true);
end;
$$;

revoke all on function public.view_as_users() from public, anon;
revoke all on function public.view_as_start(uuid) from public, anon;
revoke all on function public.view_as_stop(uuid) from public, anon;
grant execute on function public.view_as_users() to authenticated, service_role;
grant execute on function public.view_as_start(uuid) to authenticated, service_role;
grant execute on function public.view_as_stop(uuid) to authenticated, service_role;
-- Her istekte (misafir dahil) çalışır: yetkisi herkese açık olmalı.
grant execute on function public.pgrst_pre_request() to public, anon, authenticated, service_role;

alter role authenticator set pgrst.db_pre_request to 'public.pgrst_pre_request';
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
