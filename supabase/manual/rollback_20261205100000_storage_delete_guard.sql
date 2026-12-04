drop policy if exists "media delete not in use" on storage.objects;
drop function if exists public.media_file_in_use(text);
drop trigger if exists log_storage_delete on storage.objects;
drop function if exists public.log_storage_delete();
-- Kayıt tablosu bilerek bırakılabilir; tamamen geri almak için:
-- drop table if exists public.storage_delete_log;
