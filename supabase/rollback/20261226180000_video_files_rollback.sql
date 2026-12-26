-- Geri alma: uygulama içi video çekimi (video_files).
-- Önce depodaki interviews/ dosyaları Storage API ile silinmeli (SQL silmeyi
-- protect_objects_delete engeller); tablo düşünce satırlar gider ama dosyalar
-- kalır. Yeni sürüm istemciler tablo yokken boş liste gösterir.
begin;

drop policy if exists clips_interviews_insert on storage.objects;
drop policy if exists clips_interviews_read on storage.objects;
drop policy if exists clips_interviews_delete on storage.objects;

drop function if exists public.video_file_set_cover(uuid, text);
drop function if exists public.video_file_set_kind(uuid, text);
drop function if exists public.video_file_delete(uuid);
drop function if exists public.video_file_add(
  uuid, uuid, uuid, text, uuid, text, text, text, integer, bigint, text
);
drop function if exists public.video_file_can_edit(uuid);

drop table if exists public.video_files;

drop function if exists public.video_file_folder_season(text);

commit;
