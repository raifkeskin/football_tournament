-- Oyuncu kartı tek paket: önceden 11 ayrı sorgu sırayla gidiyordu (mobilde
-- 1,5–2,5 sn). Aynı satırlar tek çağrıda döner; hesap uygulamada aynı kalır.
-- SECURITY INVOKER: RLS çağıranın yetkisiyle uygulanır (eski sorgularla aynı).
create or replace function public.player_card_bundle(p_player_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with ev as (
    select e.match_id, e.event_type, e.player_id, e.assist_player_id,
           e.sub_in_player_id, e.is_own_goal, e.minute
      from public.match_events e
     where e.player_id = p_player_id
        or e.assist_player_id = p_player_id
        or e.sub_in_player_id = p_player_id
  ), ro as (
    select r.match_id, r.team_id, r.is_starting
      from public.match_rosters r
     where r.player_id = p_player_id
  ), mids as (
    select match_id from ev union select match_id from ro
  ), ma as (
    select m.id, m.season_id, m.status, m.match_date, m.week,
           m.home_score, m.away_score, m.home_team_id, m.away_team_id,
           (select jsonb_build_object('name', t.name, 'short_name', t.short_name,
                                      'logo_url', t.logo_url)
              from public.teams t where t.id = m.home_team_id) as home,
           (select jsonb_build_object('name', t.name, 'short_name', t.short_name,
                                      'logo_url', t.logo_url)
              from public.teams t where t.id = m.away_team_id) as away
      from public.matches m
     where m.id in (select match_id from mids)
  ), stp as (
    select s.season_id, s.team_id, s.is_active
      from public.season_team_players s
     where s.player_id = p_player_id
  ), pss as (
    select to_jsonb(x) as j, x.season_id
      from public.player_season_stats x
     where x.player_id = p_player_id
  ), sids as (
    select season_id from ma union select season_id from stp
    union select season_id from pss
  ), se as (
    select s.id, s.name, s.league_id, s.start_date, s.is_active, s.deleted_at,
           s.season_year, s.match_period_duration
      from public.seasons s
     where s.id in (select season_id from sids)
  )
  select jsonb_build_object(
    'events',  coalesce((select jsonb_agg(to_jsonb(ev)) from ev), '[]'),
    'rosters', coalesce((select jsonb_agg(to_jsonb(ro)) from ro), '[]'),
    'matches', coalesce((select jsonb_agg(to_jsonb(ma)) from ma), '[]'),
    'links',   coalesce((select jsonb_agg(to_jsonb(stp)) from stp), '[]'),
    'teams',   coalesce((select jsonb_agg(jsonb_build_object(
                  'id', t.id, 'name', t.name, 'short_name', t.short_name,
                  'logo_url', t.logo_url))
                  from public.teams t
                 where t.id in (select team_id from stp)), '[]'),
    'season_stats', coalesce((select jsonb_agg(j) from pss), '[]'),
    'seasons', coalesce((select jsonb_agg(to_jsonb(se)) from se), '[]'),
    'leagues', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', l.id, 'name', l.name, 'logo_url', l.logo_url))
                  from public.leagues l
                 where l.id in (select league_id from se)), '[]'),
    'foot', (select p.preferred_foot from public.players p where p.id = p_player_id)
  )
$$;
revoke all on function public.player_card_bundle(uuid) from public;
grant execute on function public.player_card_bundle(uuid) to anon, authenticated;
