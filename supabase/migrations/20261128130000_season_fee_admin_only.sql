-- seasons.fee_per_match yalnız admin tarafından yazılır. Sezon sahibi sezonu
-- düzenleyebildiği için ücreti kendisi sıfırlamasın: admin olmayanın
-- değişikliği sessizce eski değerde tutulur (hata vermez; eski sürümler bu
-- alanı hiç göndermez). Yalnız ekleme: yeni fonksiyon + yeni tetikleyici.
-- Geri alma: supabase/manual/rollback_20261128130000_season_fee_admin_only.sql

create or replace function public.seasons_fee_admin_only()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  -- service role / SQL (auth.uid() yok) serbest
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.fee_per_match := null;
  elsif new.fee_per_match is distinct from old.fee_per_match then
    new.fee_per_match := old.fee_per_match;
  end if;
  return new;
end $$;

drop trigger if exists seasons_fee_admin_only on public.seasons;
create trigger seasons_fee_admin_only
  before insert or update of fee_per_match on public.seasons
  for each row execute function public.seasons_fee_admin_only();
