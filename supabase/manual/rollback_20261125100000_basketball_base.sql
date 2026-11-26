-- GERİ ALMA: 20261125100000_basketball_base.sql
--
-- Basketbol temelini tamamen kaldırır. Futbol verisine dokunmaz.
-- Önce basketbol demo/turnuva verisini (varsa) silmek gerekir: sport
-- sütunu düşmeden basketbol ligleri silinir, yoksa futbol gibi görünürler.
--
-- Çalıştırma: psql "$(cat ~/.config/football_tournament/db.env)" -f <bu dosya>

begin;

-- 1) Basketbol ligleri ve onlara bağlı her şey (sezon, maç, kadro, olay
--    cascade ile). Demo verisinin takım/oyuncuları ayrıca:
--    supabase/manual/rollback_basketball_demo.sql
delete from public.leagues where sport = 'basketball';

-- 2) Yeni nesneler
drop view if exists public.basket_player_season_stats;
drop table if exists public.basket_match_events;
drop table if exists public.basket_match_meta;
drop table if exists public.basket_season_rules;
drop function if exists public.basket_sync_score();
drop function if exists public.basket_fill_season();

-- 3) leagues.sport
alter table public.leagues drop constraint if exists leagues_sport_check;
alter table public.leagues drop column if exists sport;

-- 4) Kapı
drop function if exists public.basketball_on();
delete from public.app_settings where key in ('basketball_enabled', 'basketball_users');

commit;
