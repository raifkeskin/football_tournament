-- 20261204160000_kapisma_portraits geri alma: fonksiyonlar ve önbellek
-- tablosu silinir (depodaki media/h2h/ dosyaları kalır, istenirse elle).
begin;
drop function if exists public.h2h_make_check(uuid, uuid);
drop function if exists public.h2h_people(uuid);
drop function if exists public.h2h_can_make(uuid);
drop table if exists public.player_h2h_portraits;
notify pgrst, 'reload schema';
commit;
