-- GERİ ALMA: 20261125200000_youth_demo_stats.sql (yalnız Demo Kulüp Ligi).
begin;
delete from public.match_events e using public.matches m
 where m.id = e.match_id and m.league_id = 'd0000000-0000-4000-8000-0000000000c1';
delete from public.match_rosters
 where league_id = 'd0000000-0000-4000-8000-0000000000c1';
update public.matches
   set status = 'notStarted', is_completed = false,
       home_score = null, away_score = null
 where league_id = 'd0000000-0000-4000-8000-0000000000c1' and week = 2;
drop function if exists public.youth_demo_stats();
commit;
