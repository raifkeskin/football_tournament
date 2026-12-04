-- GERİ ALMA: 20261125220000_basketball_clock.sql (yalnız basketbol).
begin;
drop function if exists public.basket_clock_set(uuid, integer, boolean);
drop function if exists public.basket_now();
alter table public.basket_match_meta drop column if exists clock_ms;
alter table public.basket_match_meta drop column if exists clock_running_since;
alter table public.basket_season_rules drop column if exists foul_stops_clock;
commit;
