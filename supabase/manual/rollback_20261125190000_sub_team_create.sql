-- GERİ ALMA: 20261125190000_sub_team_create.sql (oluşturulan takımlar kalır).
begin;
drop function if exists public.team_sub_create(uuid, text, uuid);
commit;
