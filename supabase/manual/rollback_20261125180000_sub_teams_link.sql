-- GERİ ALMA: 20261125180000_sub_teams_link.sql (bağlantı verisi kalır).
begin;
drop function if exists public.team_parent_set(uuid, uuid, text);
drop function if exists public.team_parent_remove(uuid);
drop function if exists public.can_link_team(uuid);
drop function if exists public.youth_demo_rules();
commit;
