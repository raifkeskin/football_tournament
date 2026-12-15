-- Geri alma: 20261215140000_league_style_family.sql
alter table public.leagues drop constraint if exists leagues_style_family_chk;
alter table public.leagues drop column if exists style_family;
alter table public.leagues drop column if exists style_watermark;
delete from public.app_settings where key = 'style_families_enabled';
