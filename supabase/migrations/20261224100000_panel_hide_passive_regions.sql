-- Pasif (gizli) bölge maçları panel uyarılarında listelenmesin: maç tablosu
-- bunları gizlediği için dokununca 'Maç açılamadı' (PGRST116) çıkıyordu.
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
    and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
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
$function$
;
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
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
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
$function$
;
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
     and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
     and m.status = 'notStarted'
     and coalesce(s.referees_tracked, true)
     and m.referee_id is null
     and coalesce(trim(m.referee_name), '') = ''
     and m.match_date is not null
     and m.match_date::date between (now() at time zone 'Europe/Istanbul')::date
                                and (now() at time zone 'Europe/Istanbul')::date + 5
     and not public.is_demo_league(m.league_id)
   order by m.match_date, m.match_time
$function$
;
