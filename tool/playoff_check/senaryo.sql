-- Play-Off motoru senaryo testi (canlı DB, hepsi ROLLBACK).
-- Kullanım: psql "$(cat ~/.config/football_tournament/db.env)" -X -q -v mig=supabase/migrations/20261225220000_playoff_brackets.sql -f tool/playoff_check/senaryo.sql
-- Canlıya uygulandıktan sonra: -v mig=/dev/null
\set ON_ERROR_STOP 1
begin;
\i :mig
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\pset pager off
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from public.admins where user_id is not null limit 1), 'role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select user_id::text from public.admins where user_id is not null limit 1), true);
select auth.uid() is not null as has_uid, public.is_admin() as admin;
-- 14 takım (sezon takımlarından ilk 14, isim sırası)
create temp table rk as select array_agg(team_id order by t.name) r from (select st.team_id from public.season_teams st where st.season_id='dd215d84-9c9d-4555-b441-3b718cb41540' order by st.team_id limit 14) q join public.teams t on t.id=q.team_id;
\echo === 1 preview
select jsonb_array_length(v->'nodes') nodes, jsonb_array_length(v->'banners') banners, v->>'match_count' mc, v->'columns'->1->>'title' c2, v->'nodes'->0->'sides'->0->>'hint' hint0, v->'nodes'->10->'sides'->0->>'hint' hint10 from (select public.playoff_preview('{"teams":14,"source":"manual","skip":[2,0,4],"pairing":["draw"]}', (select r from rk)) v) q;
\echo === 2 create draft
select public.playoff_create('dd215d84-9c9d-4555-b441-3b718cb41540', null, 'Major League Play-Off', '{"teams":14,"source":"manual","skip":[2,0,4],"pairing":["draw"]}', (select r from rk)) as id \gset
select status, group_id is not null grp, base_week, (select count(*) from matches where playoff_bracket_id=:'id') m from playoff_brackets where id=:'id';
\echo === 3 publish + draws
select public.playoff_publish(:'id');
select count(*) after_publish from matches where playoff_bracket_id=:'id';
select public.playoff_draw(:'id', 'P1A');
select public.playoff_draw(:'id', 'P1B', array[3,2,1,0]);
select playoff_tie_code, playoff_leg, week, tiebreak, cup_round, status from matches where playoff_bracket_id=:'id' order by playoff_tie_code;
\echo === 3b invalid draw / redraw
select public.playoff_draw(:'id', 'P1B', array[0,0,1,2]);
select public.playoff_draw(:'id', 'P1A');
\echo === 4 finish M1 + draw P2M
update matches set status='finished', home_score=2, away_score=1, is_completed=true where playoff_bracket_id=:'id' and playoff_tie_code='M1';
select public.playoff_draw(:'id', 'P2M', array[0,1,2,3]);
select playoff_tie_code, playoff_leg, tiebreak, cup_round, (select name from teams where id=home_team_id) h, (select name from teams where id=away_team_id) a from matches where playoff_bracket_id=:'id' order by playoff_tie_code;
\echo === 5 set_ranking after draw -> error
select public.playoff_set_ranking(:'id', (select r from rk));
\echo === 6 stage 2 two legs
select public.playoff_set_stage(:'id', 2, null, 2, null);
select playoff_tie_code, playoff_leg, tiebreak, cup_round, (select name from teams where id=home_team_id) h, (select name from teams where id=away_team_id) a from matches where playoff_bracket_id=:'id' and playoff_tie_code='M5' order by playoff_leg;
\echo === 7 leg2 start gate -> error
update matches set status='live' where playoff_bracket_id=:'id' and playoff_tie_code='M5' and playoff_leg=2;
\echo === 8 leg1 finish 2-1, carry
update matches set status='finished', home_score=2, away_score=1 where playoff_bracket_id=:'id' and playoff_tie_code='M5' and playoff_leg=1;
select playoff_leg, home_score, away_score, playoff_carry_h, playoff_carry_a from matches where playoff_bracket_id=:'id' and playoff_tie_code='M5' order by playoff_leg;
select id as l2 from matches where playoff_bracket_id=:'id' and playoff_tie_code='M5' and playoff_leg=2 \gset
\echo === 9 advance_match_phase on leg2: start, 2nd half, score 1-0 (agg 2-2) finish -> error, shootout ok
select (public.advance_match_phase(:'l2','start')).status;
select (public.advance_match_phase(:'l2','end_first_half')).status;
select (public.advance_match_phase(:'l2','start_second_half')).status;
update matches set home_score=1, away_score=0 where id=:'l2';
select (public.advance_match_phase(:'l2','finish')).status;
update matches set home_score=0, away_score=0 where id=:'l2';
select (public.advance_match_phase(:'l2','start_shootout')).status;
update matches set home_score=2, away_score=0, shootout=null, home_pens=null, away_pens=null where id=:'l2';
select (public.advance_match_phase(:'l2','finish')).status;
select v->'nodes'->4->'sides' sides, v->'nodes'->4->>'foot' foot from (select public.playoff_view(:'id') v) q;
\echo === 10 correction block: change M1 result after M5 started -> error
update matches set home_score=0, away_score=3 where playoff_bracket_id=:'id' and playoff_tie_code='M1';
\echo === 10b force
select set_config('app.playoff_force','1',true);
update matches set home_score=0, away_score=3 where playoff_bracket_id=:'id' and playoff_tie_code='M1';
select set_config('app.playoff_force','',true);
select action, payload from playoff_draw_log where bracket_id=:'id' and action='force';
\echo === 11 host flip on M6 (unstarted)
select public.playoff_override(:'id', 'M2', 'host_flip', '{"on":true}');
select (select name from teams where id=home_team_id) h, (select name from teams where id=away_team_id) a from matches where playoff_bracket_id=:'id' and playoff_tie_code='M2';
\echo === 12 leg-1 double forfeit on M6 (2 legs): finish M2 first
update matches set status='finished', home_score=1, away_score=0 where playoff_bracket_id=:'id' and playoff_tie_code='M2';
select playoff_tie_code, playoff_leg, status from matches where playoff_bracket_id=:'id' and playoff_tie_code='M6' order by 2;
select id as m6l1 from matches where playoff_bracket_id=:'id' and playoff_tie_code='M6' and playoff_leg=1 \gset
select public.match_abandon_decide(:'m6l1', 'cift_hukmen');
select playoff_tie_code, playoff_leg, status, abandon_decision from matches where playoff_bracket_id=:'id' and playoff_tie_code in ('M6','M9') order by 1,2;
select v->'nodes'->5->>'foot' m6foot, v->'nodes'->8->'sides' m9 from (select public.playoff_view(:'id') v) q;
\echo === 13 replay: M3 abandoned -> tekrar, then revert
update matches set status='live', home_score=1, away_score=1, abandoned_minute=20 where playoff_bracket_id=:'id' and playoff_tie_code='M3';
select id as m3 from matches where playoff_bracket_id=:'id' and playoff_tie_code='M3' \gset
select public.match_abandon_decide(:'m3', 'tekrar', null, null, '2027-01-09', '20:00');
select id=:'m3' orig, status, playoff_bracket_id is not null pb, playoff_tie_code, deleted_at is not null del from matches where playoff_tie_code='M3' and (playoff_bracket_id=:'id' or id=:'m3') order by created_at;
select public.match_abandon_decide(:'m3', null);
select id=:'m3' orig, status, playoff_bracket_id is not null pb, deleted_at is not null del from matches where playoff_tie_code='M3' and season_id='dd215d84-9c9d-4555-b441-3b718cb41540' order by created_at;
\echo === 14 delete gating -> error
select public.playoff_delete(:'id');
\echo === 15 RLS: anon cannot see draft; published visible
select public.playoff_create('dd215d84-9c9d-4555-b441-3b718cb41540', null, 'Taslak', '{"teams":6,"skip":[2],"pairing":["rank","draw"]}', (select r[1:6] from rk)) as d2 \gset
select v->'nodes'->0->'sides'->0->>'name' ch_r1_h, v->'nodes'->0->'sides'->0->>'sub' sub, v->'nodes'->2->'sides'->0->>'hint' yf_hint, v->'banners'->0->>'text' banner from (select public.playoff_view(:'d2') v) q;
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select set_config('request.jwt.claim.sub', '', true);
select name, status from playoff_brackets where season_id='dd215d84-9c9d-4555-b441-3b718cb41540';
select public.playoff_view(:'d2') is null draft_hidden, public.playoff_view(:'id') is not null pub_visible;
select public.playoff_publish(:'id');
reset role;
\echo === 16 old cup regression
select count(*) cups from cup_brackets;
select public.cup_advance(id) from cup_brackets limit 3;
rollback;
