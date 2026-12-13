-- Geri alma: 20261212200000_team_manager_roster_link.sql
-- (yalnız yeni fonksiyonlar; set_team_manager değişmedi)
begin;
drop function if exists public.team_manager_assign(uuid, text, text, uuid, boolean, boolean);
drop function if exists public.team_manager_roster(uuid);
drop function if exists public.person_name_key(text);
notify pgrst, 'reload schema';
commit;
