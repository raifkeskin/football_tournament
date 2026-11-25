-- GERİ ALMA: 20261125160000_teams_menu.sql
begin;
delete from public.app_settings where key = 'teams_menu_enabled';
commit;
