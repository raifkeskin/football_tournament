-- GERİ ALMA: 20261125150000_basketball_full_stats.sql (yalnız basketbol tabloları).
begin;

-- Yeni türler: ribaundlar eski 'rebound'a döner, diğerleri silinir.
update public.basket_match_events set event_type = 'rebound'
 where event_type in ('oreb', 'dreb');
delete from public.basket_match_events
 where event_type in ('miss1', 'miss2', 'miss3', 'turnover', 'steal', 'block');

alter table public.basket_match_events drop constraint if exists basket_match_events_event_type_check;
alter table public.basket_match_events add constraint basket_match_events_event_type_check
  check (event_type in ('pt1', 'pt2', 'pt3', 'rebound', 'assist', 'foul', 'timeout'));

alter table public.basket_match_meta drop column if exists home_on_court;
alter table public.basket_match_meta drop column if exists away_on_court;

drop view if exists public.basket_player_season_stats;
create view public.basket_player_season_stats
with (security_invoker = true) as
select
  e.season_id, e.player_id, e.team_id,
  count(distinct e.match_id) as games,
  sum(case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end) as points,
  count(*) filter (where e.event_type = 'pt3') as threes,
  count(*) filter (where e.event_type = 'pt1') as free_throws,
  count(*) filter (where e.event_type = 'rebound') as rebounds,
  count(*) filter (where e.event_type = 'assist') as assists,
  count(*) filter (where e.event_type = 'foul') as fouls
from public.basket_match_events e
where e.player_id is not null
group by e.season_id, e.player_id, e.team_id;
grant select on public.basket_player_season_stats to anon, authenticated;

drop function if exists public.basket_demo_enrich();

commit;
