-- GERİ ALMA: 20261125170000_sub_teams.sql
-- Altyapı demosu silinir (Demo Kulüp Ligi + Demo Basketbol Ligi'nin U19
-- sezonu), team_parents ve kapı kaldırılır, sezon adı eski kurala döner.
begin;

select public.youth_demo_clear();

drop function if exists public.youth_demo_reset();
drop function if exists public.youth_demo_clear();
drop function if exists public.demo_rr_pairs(int);
drop table if exists public.team_parents;
drop function if exists public.sub_teams_on();
delete from public.app_settings where key = 'sub_teams_enabled';

create or replace function public.seasons_standard_name()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  new.name := extract(year from new.start_date)::integer || ' Sezonu'
    || case when trim(coalesce(new.subtitle, '')) ~ '^\+[0-9]+'
            then ' ' || trim(new.subtitle) else '' end;
  return new;
end;
$function$;

commit;
