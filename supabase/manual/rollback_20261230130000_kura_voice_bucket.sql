-- Geri alma: 20261230130000_kura_voice_bucket
-- Önce dosyaları silin (Supabase panelinden "kura" alanını boşaltın ya da
-- tools/kura_voice ile), sonra bu betik politikaları ve alanı kaldırır.
begin;
drop policy if exists kura_admin_select on storage.objects;
drop policy if exists kura_admin_insert on storage.objects;
drop policy if exists kura_admin_update on storage.objects;
drop policy if exists kura_admin_delete on storage.objects;
delete from storage.buckets where id = 'kura'
  and not exists (select 1 from storage.objects where bucket_id = 'kura');
commit;
