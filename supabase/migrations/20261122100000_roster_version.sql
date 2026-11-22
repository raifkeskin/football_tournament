-- Esame / diziliş sürümü: yalnız match_rosters değişince artan 'roster:<maç>'
-- kapsamı. Maç başladıktan sonra uygulama esameyi sürekli okumaz; ekran
-- açılınca bu tek sayıya bakar, değiştiyse yeniden okur (yedeğe sonradan
-- eklenen oyuncu, değişen diziliş). 'match:<maç>' sürümü gol/kartla da
-- arttığı için ayrı kapsam. Eski sürümleri etkilemez (yalnız sayaç satırı).

create or replace function public.bump_roster_version()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  insert into public.data_versions (scope)
  select distinct 'roster:' || match_id from changed_rows where match_id is not null
  on conflict (scope) do update
    set version = public.data_versions.version + 1, updated_at = now();
  return null;
end;
$$;

drop trigger if exists roster_version_insert on public.match_rosters;
drop trigger if exists roster_version_update on public.match_rosters;
drop trigger if exists roster_version_delete on public.match_rosters;
create trigger roster_version_insert after insert on public.match_rosters
  referencing new table as changed_rows
  for each statement execute function public.bump_roster_version();
create trigger roster_version_update after update on public.match_rosters
  referencing new table as changed_rows
  for each statement execute function public.bump_roster_version();
create trigger roster_version_delete after delete on public.match_rosters
  referencing old table as changed_rows
  for each statement execute function public.bump_roster_version();
