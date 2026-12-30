-- Canlı kura spiker sesleri için depolama alanı "kura": herkes dinler (genel
-- adres), yalnız admin yükler/siler. Sesler ağaç başına bir kez üretilir
-- (tools/kura_voice/ses_uret.py) ve <ağaç id>/manifest.json ile okunur.
-- Mevcut alanlara (media, clips) dokunmaz. Geri alma:
-- supabase/manual/rollback_20261230130000_kura_voice_bucket.sql

insert into storage.buckets (id, name, public, allowed_mime_types, file_size_limit)
values ('kura', 'kura', true, array['audio/mpeg', 'application/json'], 2097152)
on conflict (id) do nothing;

create policy kura_admin_select on storage.objects for select to authenticated
  using (bucket_id = 'kura' and public.is_admin());
create policy kura_admin_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'kura' and public.is_admin());
create policy kura_admin_update on storage.objects for update to authenticated
  using (bucket_id = 'kura' and public.is_admin())
  with check (bucket_id = 'kura' and public.is_admin());
create policy kura_admin_delete on storage.objects for delete to authenticated
  using (bucket_id = 'kura' and public.is_admin());
