-- Not 26: Drive'dan gelen maç fotoğrafının orijinalini indirme.
-- * match_media.drive_file_id: fotoğraf Drive'dan geldiyse dosya kimliği
--   (drive-sync yazar; eskiler drive_media_seen'den doldurulur).
-- * match_media.drive_shared_at: dosya "bağlantıya sahip herkes" yapıldı
--   (drive-original işlevi, ilk indirme isteğinde).
-- Eski sürümler sütunları görmez, etkilenmez.
-- Geri alma: supabase/manual/rollback_20261204140000_media_drive_original.sql
begin;
alter table public.match_media
  add column if not exists drive_file_id text,
  add column if not exists drive_shared_at timestamptz;
update public.match_media mm
   set drive_file_id = s.file_id
  from public.drive_media_seen s
 where s.media_id = mm.id and mm.drive_file_id is null;
-- Eski kayıtlar: dosya kimliği adreste (matches/drive/<maç>/<dosya>.<uzantı>).
update public.match_media
   set drive_file_id = substring(url from 'matches/drive/[^/]+/([^/.]+)\.[A-Za-z0-9]+$')
 where drive_file_id is null and url like '%/matches/drive/%';
commit;
