-- GERİ ALMA: 20261125120000_basketball_starters.sql (yalnız basketbol tablosu).
begin;
alter table public.basket_match_meta drop constraint if exists basket_match_meta_starters_check;
alter table public.basket_match_meta drop column if exists home_starters;
alter table public.basket_match_meta drop column if exists away_starters;
commit;
