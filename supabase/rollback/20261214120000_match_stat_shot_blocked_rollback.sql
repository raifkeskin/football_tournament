-- Geri alma: engellenen şut. Önce o türdeki pozisyonlar silinir.
begin;
delete from public.match_stat_events where kind = 'shot_blocked';
delete from public.match_stats where stat = 'shots_blocked';
alter table public.match_stat_events drop constraint if exists match_stat_events_kind_check;
alter table public.match_stat_events add constraint match_stat_events_kind_check
  check (kind in ('goal', 'shot_on', 'shot_off', 'woodwork', 'big_chance'));
commit;
