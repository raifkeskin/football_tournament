drop trigger if exists season_regions_active_admin_only on public.season_regions;
drop function if exists public.season_regions_active_admin_only();
create or replace function public.passive_region_ids()
 returns setof uuid
 language sql
 stable security definer
 set search_path to ''
as $$
  select r.id from public.season_regions r
   where r.is_active = false
     and not public.is_admin()
     and r.season_id not in (select public.rls_owned_season_ids())
$$;
