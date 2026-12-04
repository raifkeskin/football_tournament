-- Geri alma: 20261203200000_news_sponsor (izin düzeltmesi KALIR).
begin;
drop function if exists public.news_sponsor_track(uuid, boolean);
drop function if exists public.news_sponsor_totals(uuid);
drop function if exists public.news_sponsor_pin(uuid, boolean);
drop table if exists public.news_sponsor_stats;
drop trigger if exists news_sponsor_guard on public.news;
drop function if exists public.news_sponsor_guard();
CREATE OR REPLACE FUNCTION public.news_push_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_push uuid[];
  v_league uuid;
  v_name text;
begin
  if new.auto_kind is not null then
    return new;
  end if;
  if not coalesce(new.is_published, false) then
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(old.is_published, false) then
    return new;
  end if;
  select s.league_id, l.name into v_league, v_name
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = new.season_id;
  if v_league is null then
    return new;
  end if;

  with members as (
    select p.auth_uid as uid, g.region_id
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    left join public.season_teams st
      on st.season_id = stp.season_id and st.team_id = stp.team_id
    left join public.groups g on g.id = st.group_id
    where stp.season_id = new.season_id and stp.is_active
    union
    select tm.user_id, g.region_id
    from public.team_managers tm
    left join public.season_teams st
      on st.season_id = tm.season_id and st.team_id = tm.team_id
    left join public.groups g on g.id = st.group_id
    where tm.season_id = new.season_id
  ),
  staff as (
    select o.user_id as uid from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
    join public.season_regions r on r.id = ro.region_id
    where r.season_id = new.season_id
      and (new.region_id is null or r.id = new.region_id)
  ),
  fans as (
    select f.user_id as uid from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
    union
    select uf.user_id from public.user_follows uf where uf.league_id = v_league
  ),
  mem_ok as (
    select mb.uid from members mb
    left join public.notification_prefs np on np.user_id = mb.uid
    where new.region_id is null
       or mb.region_id = new.region_id
       or coalesce(np.k_news, 'region') = 'league'
  ),
  inapp as (
    select uid from mem_ok union select uid from staff union select uid from fans
  ),
  push as (
    select x.uid from (select uid from mem_ok union select uid from staff) x
    left join public.notification_prefs np on np.user_id = x.uid
    where coalesce(np.k_news, 'region') <> 'off'
    union
    select fa.uid from fans fa
    join public.notification_prefs np on np.user_id = fa.uid
    where coalesce(np.k_news, 'off') <> 'off'
  )
  select (select array_agg(distinct uid) from inapp where uid is not null),
         (select array_agg(distinct uid) from push where uid is not null)
    into v_ids, v_push;

  if public.push_quiet_now() then
    v_push := '{}';
  end if;

  perform public.push_send_split(
    v_ids,
    v_push,
    coalesce(v_name, 'Turnuva') || ' · ' || coalesce(nullif(btrim(new.headline), ''), 'Yeni haber'),
    left(regexp_replace(case
         when nullif(btrim(new.headline), '') is null then coalesce(new.content, '')
         else coalesce(nullif(regexp_replace(coalesce(new.content, ''), '^[^\n]*\n+', ''), ''), new.content, '')
       end, '\s+', ' ', 'g'), 120),
    '/',
    'news-' || new.id
  );
  return new;
end;
$function$;
alter table public.news drop column if exists sponsor_id;
commit;
