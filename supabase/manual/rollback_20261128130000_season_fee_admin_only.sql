-- Geri alma: 20261128130000_season_fee_admin_only.sql
begin;
drop trigger if exists seasons_fee_admin_only on public.seasons;
drop function if exists public.seasons_fee_admin_only();
commit;
