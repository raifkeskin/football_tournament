-- İstatistikler sekmeleri:
--  * app_clients.os_version: telefonun işletim sistemi sürümü (Android
--    "14", iOS "18.1"); client_ping yeni p_os parametresiyle yazar (eski
--    sürümler parametresiz çağırır, boş kalır).
--  * admin_app_stats: app_matrix (uygulama sürümü × Android/iOS, her kayıtlı
--    kişi bir kez, en son telefonu) ve os (işletim sistemi ana sürümü).

alter table public.app_clients add column if not exists os_version text;

drop function if exists public.client_ping(uuid, text, text);
create or replace function public.client_ping(
  p_client_id uuid, p_platform text, p_version text, p_os text default null)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_client_id is null or coalesce(p_platform, '') = ''
     or length(p_platform) > 20 or length(coalesce(p_version, '')) > 40
     or length(coalesce(p_os, '')) > 40 then
    return;
  end if;
  insert into public.app_clients (client_id, user_id, platform, app_version, os_version)
  values (p_client_id, auth.uid(), p_platform, nullif(p_version, ''), nullif(p_os, ''))
  on conflict (client_id) do update
     set user_id = coalesce(auth.uid(), public.app_clients.user_id),
         platform = excluded.platform,
         app_version = coalesce(excluded.app_version,
                                public.app_clients.app_version),
         os_version = coalesce(excluded.os_version,
                               public.app_clients.os_version),
         last_seen = now();
end;
$function$;
grant execute on function public.client_ping(uuid, text, text, text) to anon, authenticated;

create or replace function public.admin_app_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yalnız admin.';
  end if;
  return (
    with u as (
      select au.id, au.created_at,
             case
               when exists (select 1 from public.team_managers t where t.user_id = au.id)
                 or exists (select 1 from public.region_owners r where r.user_id = au.id)
                 or exists (select 1 from public.league_owners o where o.user_id = au.id)
                 then 'manager'
               when exists (select 1 from public.players p where p.auth_uid = au.id)
                 then 'player'
               when exists (select 1 from public.fan_members f where f.user_id = au.id)
                 then 'fan'
               when coalesce(au.is_anonymous, false) then 'guest'
               else 'other'
             end as role
        from auth.users au
    ), lastdev as (
      select distinct on (c.user_id) c.user_id, c.platform,
             coalesce(c.app_version, '?') as app_version, c.os_version
        from public.app_clients c
        join auth.users au on au.id = c.user_id
       where not coalesce(au.is_anonymous, false)
         and c.platform in ('android', 'ios')
       order by c.user_id, c.last_seen desc
    ), days as (
      select d::date as day
        from generate_series(
               (now() at time zone 'Europe/Istanbul')::date - 13,
               (now() at time zone 'Europe/Istanbul')::date,
               interval '1 day') d
    )
    select jsonb_build_object(
      'users', (select count(*) from auth.users),
      'users_24h', (select count(*) from auth.users
                     where last_sign_in_at > now() - interval '1 day'),
      'users_7d', (select count(*) from auth.users
                    where last_sign_in_at > now() - interval '7 days'),
      'users_new_7d', (select count(*) from auth.users
                        where created_at > now() - interval '7 days'),
      'players', (select count(*) from public.players),
      'players_linked', (select count(*) from public.players
                          where auth_uid is not null),
      'push_devices', (select count(distinct user_id)
                         from public.push_subscriptions),
      'clients_1d', (select count(*) from public.app_clients
                      where last_seen > now() - interval '1 day'),
      'clients_7d', (select count(*) from public.app_clients
                      where last_seen > now() - interval '7 days'),
      'clients_30d', (select count(*) from public.app_clients
                       where last_seen > now() - interval '30 days'),
      'tracking_since', (select min(first_seen) from public.app_clients),
      'roles', (select jsonb_build_object(
                  'manager', count(*) filter (where role = 'manager'),
                  'player', count(*) filter (where role = 'player'),
                  'fan', count(*) filter (where role = 'fan'),
                  'guest', count(*) filter (where role = 'guest'),
                  'other', count(*) filter (where role = 'other'))
                  from u),
      'daily_new', (select jsonb_agg(jsonb_build_object(
                      'day', days.day,
                      'manager', (select count(*) from u where u.role = 'manager'
                                   and (u.created_at at time zone 'Europe/Istanbul')::date = days.day),
                      'player', (select count(*) from u where u.role = 'player'
                                  and (u.created_at at time zone 'Europe/Istanbul')::date = days.day),
                      'fan', (select count(*) from u where u.role = 'fan'
                               and (u.created_at at time zone 'Europe/Istanbul')::date = days.day),
                      'guest', (select count(*) from u where u.role = 'guest'
                                 and (u.created_at at time zone 'Europe/Istanbul')::date = days.day),
                      'other', (select count(*) from u where u.role = 'other'
                                 and (u.created_at at time zone 'Europe/Istanbul')::date = days.day),
                      'devices', (select count(*) from public.app_clients c
                                   where (c.first_seen at time zone 'Europe/Istanbul')::date = days.day))
                    order by days.day desc)
                      from days),
      -- Kayıtlı kişi (misafir hariç) bir kez, en son kullandığı telefonla.
      'app_matrix', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'version', app_version, 'android', a, 'ios', i)
               order by coalesce(nullif(substring(app_version from '\+(\d+)$'), '')::int, 0) desc)
          from (select app_version,
                       count(*) filter (where platform = 'android') as a,
                       count(*) filter (where platform = 'ios') as i
                  from lastdev group by 1) x), '[]'::jsonb),
      'os', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'platform', platform, 'os', os, 'users', n)
               order by platform, coalesce(nullif(substring(os from '^(\d+)'), '')::int, 0) desc)
          from (select platform,
                       coalesce(split_part(os_version, '.', 1), '?') as os,
                       count(*) as n
                  from lastdev group by 1, 2) x), '[]'::jsonb),
      'versions', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'platform', platform, 'version', app_version,
                 'devices', n, 'users', us)
               order by coalesce(nullif(substring(app_version from '\+(\d+)$'), '')::int, 0) desc,
                        platform, n desc)
          from (select platform, coalesce(app_version, '?') as app_version,
                       count(*) as n, count(distinct user_id) as us
                  from public.app_clients
                 where last_seen > now() - interval '30 days'
                 group by 1, 2) v
         where us > 0 and platform <> 'web'), '[]'::jsonb)
    )
  );
end;
$$;
revoke all on function public.admin_app_stats() from public, anon;
grant execute on function public.admin_app_stats() to authenticated;
