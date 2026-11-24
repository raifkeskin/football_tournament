-- GERİ ALMA: 20261125110000_basketball_demo.sql
-- Demo basketbol ligini, takımlarını ve oyuncularını siler; fonksiyonu kaldırır.
-- Futbol demolarına dokunmaz.

begin;

do $$
declare
  c_league constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  v_teams uuid[];
  v_players uuid[];
begin
  select coalesce(array_agg(distinct st.team_id), '{}') into v_teams
    from public.season_teams st join public.seasons s on s.id = st.season_id
   where s.league_id = c_league;
  select coalesce(array_agg(distinct stp.player_id), '{}') into v_players
    from public.season_team_players stp join public.seasons s on s.id = stp.season_id
   where s.league_id = c_league;
  delete from public.matches where league_id = c_league;
  delete from public.seasons where league_id = c_league;
  delete from public.teams where id = any(v_teams);
  delete from public.players where id = any(v_players) and auth_uid is null;
  delete from public.leagues where id = c_league;
end $$;

drop function if exists public.basket_demo_reset();

commit;
