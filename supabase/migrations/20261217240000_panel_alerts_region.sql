-- Yönetim Paneli ⚠ sekmesi seçili bölgeye göre süzülsün: uyarı RPC'leri maçın bölgesini
-- (region_id) de döndürür. Ek sütun eski sürümlerde yok sayılır.

begin;
drop function public.overdue_result_matches(uuid);
drop function public.unassigned_referee_matches(uuid);
drop function public.unscheduled_matches(uuid);

CREATE OR REPLACE FUNCTION public.overdue_result_matches(p_league_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, league_id uuid, season_id uuid, home_team_id uuid, away_team_id uuid, home_name text, away_name text, match_date date, match_time text, region_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select m.id, coalesce(m.league_id, s.league_id), m.season_id,
         m.home_team_id, m.away_team_id, ht.name::text, at.name::text,
         m.match_date, m.match_time::text, g.region_id
  from public.matches m
  join public.seasons s on s.id = m.season_id and s.deleted_at is null
  left join public.groups g on g.id = m.group_id
  left join public.teams ht on ht.id = m.home_team_id
  left join public.teams at on at.id = m.away_team_id
  where auth.uid() is not null
    and m.deleted_at is null
    and (g.id is null or g.deleted_at is null)
    and (p_league_id is null or coalesce(m.league_id, s.league_id) = p_league_id)
    and m.status in ('notStarted', 'live', 'halftime')
    and m.match_date between current_date - 60 and current_date
    and m.match_time ~ '^\d{1,2}:\d{2}'
    and ((m.match_date + left(m.match_time, 5)::time)
           at time zone 'Europe/Istanbul') < now() - interval '2 hours'
    and (
      public.owns_league(coalesce(m.league_id, s.league_id))
      or (g.region_id is not null and exists (
        select 1 from public.region_owners ro
        where ro.region_id = g.region_id and ro.user_id = auth.uid()
      ))
    )
  order by m.match_date, m.match_time;
$function$;

CREATE OR REPLACE FUNCTION public.unassigned_referee_matches(p_league_id uuid)
 RETURNS TABLE(id uuid, home_name text, away_name text, match_date date, match_time text, region_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select m.id, th.name, ta.name, m.match_date::date, m.match_time::text, g.region_id
    from public.matches m
    left join public.groups g on g.id = m.group_id
    left join public.seasons s on s.id = m.season_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
   where m.league_id = p_league_id
     and public.referees_feature_on()
     and public.owns_match(m.id)
     and m.deleted_at is null
     and m.status = 'notStarted'
     and coalesce(s.referees_tracked, true)
     and m.referee_id is null
     and coalesce(trim(m.referee_name), '') = ''
     and m.match_date is not null
     and m.match_date::date between (now() at time zone 'Europe/Istanbul')::date
                                and (now() at time zone 'Europe/Istanbul')::date + 5
     and not public.is_demo_league(m.league_id)
   order by m.match_date, m.match_time
$function$;

CREATE OR REPLACE FUNCTION public.unscheduled_matches(p_league_id uuid)
 RETURNS TABLE(id uuid, home_name text, away_name text, week integer, match_date date, match_time text, missing_date boolean, missing_pitch boolean, region_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with open_m as (
    select m.*
      from public.matches m
     where m.league_id = p_league_id
       and m.deleted_at is null
       and m.status = 'notStarted'
       and m.week is not null
       and not public.is_demo_league(m.league_id)
  ), next_week as (
    select coalesce(group_id::text, '') g, min(week) w from open_m group by 1
  )
  select m.id, th.name, ta.name, m.week, m.match_date::date, m.match_time::text,
         m.match_date is null, m.pitch_id is null, g.region_id
    from open_m m
    left join public.groups g on g.id = m.group_id
    join next_week n on n.g = coalesce(m.group_id::text, '') and n.w = m.week
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
   where (m.match_date is null or m.pitch_id is null)
     and public.owns_match(m.id)
   order by m.week, m.match_date nulls first, m.match_time
$function$;

CREATE OR REPLACE FUNCTION public.provisional_players_list(p_league_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'player_id', x.player_id,
    'name', trim(p.name || ' ' || case when p.surname = '-' then '' else p.surname end),
    'read_name', x.read_name,
    'jersey', x.jersey,
    'birth_year', nullif(p.birth_year, 1900),
    'team_id', x.team_id,
    'team_name', t.name,
    'season_id', x.season_id,
    'league_id', x.league_id,
    'match_id', x.match_id,
    'match_label', case when m.id is null then null else
      th.name || ' – ' || ta.name end,
    'match_date', m.match_date,
    'region_id', g.region_id,
    'events', (select count(*) from public.match_events e
                where x.player_id in (e.player_id, e.assist_player_id, e.sub_in_player_id)),
    'created_at', x.created_at,
    'created_by', public.person_display_name(x.created_by)
  ) order by x.created_at desc), '[]'::jsonb)
  from public.provisional_players x
  join public.players p on p.id = x.player_id
  join public.teams t on t.id = x.team_id
  left join public.matches m on m.id = x.match_id
  left join public.groups g on g.id = m.group_id
  left join public.teams th on th.id = m.home_team_id
  left join public.teams ta on ta.id = m.away_team_id
  where x.resolved_at is null
    and (p_league_id is null or x.league_id = p_league_id)
    and public.provisional_can_manage(x.league_id)
$function$;

revoke all on function public.overdue_result_matches(uuid) from public, anon;
grant execute on function public.overdue_result_matches(uuid) to authenticated, service_role;
grant execute on function public.unassigned_referee_matches(uuid) to public, anon, authenticated, service_role;
revoke all on function public.unscheduled_matches(uuid) from public;
grant execute on function public.unscheduled_matches(uuid) to anon, authenticated, service_role;
commit;
