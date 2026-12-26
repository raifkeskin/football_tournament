-- Geri alma: Sezon Özeti fonksiyonunu kaldırır (başka hiçbir şeye dokunmaz).
drop function if exists public.season_status_summary(uuid, uuid);
