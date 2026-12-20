CREATE OR REPLACE FUNCTION public.player_add_targets()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with latest as (
    select distinct on (s.league_id) s.id, s.league_id, s.season_year
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
     order by s.league_id, s.season_year desc, s.start_date desc nulls last
  ), mine as (
    select st.season_id, st.team_id
      from public.season_teams st
      join latest x on x.id = st.season_id
     where auth.uid() is not null
       and public.player_add_allowed()
       and public.owns_season_team(st.season_id, st.team_id)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', m.season_id,
           'team_id', m.team_id,
           'team_name', t.name,
           'logo_url', t.logo_url,
           'first_color', t.first_color,
           'second_color', t.second_color,
           'league_name', l.name,
           'season_year', x.season_year,
           'roster_count', (select count(*) from public.season_team_players p
                             where p.season_id = m.season_id
                               and p.team_id = m.team_id and p.is_active),
           'add_open', public.roster_add_allowed(m.season_id)
         ) order by l.name, t.name), '[]'::jsonb)
    from mine m
    join latest x on x.id = m.season_id
    join public.leagues l on l.id = x.league_id
    join public.teams t on t.id = m.team_id
$function$;

CREATE OR REPLACE FUNCTION public.my_roster_add_targets()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with latest as (
    select distinct on (s.league_id) s.id, s.league_id, s.season_year
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
     order by s.league_id, s.season_year desc, s.start_date desc nulls last
  ), mine as (
    select st.season_id, st.team_id
      from public.season_teams st
      join latest x on x.id = st.season_id
     where auth.uid() is not null
       and (public.is_admin()
            or public.manages_team(st.season_id, st.team_id)
            or public.attendance_is_manager(st.season_id, st.team_id))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', m.season_id,
           'team_id', m.team_id,
           'team_name', t.name,
           'logo_url', t.logo_url,
           'first_color', t.first_color,
           'second_color', t.second_color,
           'league_name', l.name,
           'season_year', x.season_year,
           'roster_count', (select count(*) from public.season_team_players p
                             where p.season_id = m.season_id
                               and p.team_id = m.team_id and p.is_active),
           'add_open', public.roster_add_allowed(m.season_id)
         ) order by l.name, t.name), '[]'::jsonb)
    from mine m
    join latest x on x.id = m.season_id
    join public.leagues l on l.id = x.league_id
    join public.teams t on t.id = m.team_id
$function$;
