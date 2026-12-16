-- Pasif bölge yalnız admin'e görünür (turnuva sahibi/kurucu dahil gizli).
-- Aç/kapa da yalnız admin: sorumlu bölgeyi gizleyip kendisi kaybetmesin.
create or replace function public.passive_region_ids()
 returns setof uuid
 language sql
 stable security definer
 set search_path to ''
as $$
  select r.id from public.season_regions r
   where r.is_active = false
     and not public.is_admin()
$$;

create or replace function public.season_regions_active_admin_only()
 returns trigger
 language plpgsql
 set search_path to ''
as $$
begin
  -- Oturumsuz (sunucu/servis) güncellemeler serbest; anon zaten RLS'e takılır.
  if new.is_active is distinct from old.is_active
     and auth.uid() is not null
     and not public.is_admin() then
    raise exception 'Bölgeyi pasife alma / aktif etme yalnız admin yetkisindedir.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists season_regions_active_admin_only on public.season_regions;
create trigger season_regions_active_admin_only
  before update of is_active on public.season_regions
  for each row execute function public.season_regions_active_admin_only();

-- Cihaz önbellekleri (VersionedCache) yeni görünürlüğü alsın.
insert into public.data_versions (scope)
select s from unnest(array['groups', 'season_regions', 'season_teams', 'matches']
  || array(select 'season:' || id from public.seasons
           where id in (select season_id from public.season_regions where not is_active))) s
on conflict (scope) do update
  set version = public.data_versions.version + 1, updated_at = now();
