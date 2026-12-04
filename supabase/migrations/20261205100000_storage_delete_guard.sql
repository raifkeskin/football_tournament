-- Depo (storage) silme kaydı + kullanımdaki fotoğrafın silinmesini engelleme
-- (2026-12-05). Sebep: haber silinince / haberden fotoğraf çıkarılınca eski
-- uygulama maç fotoğrafından seçilmiş dosyayı da siliyordu; match_media
-- kaydı kalıp afişte / galeride boş kutu çıkıyordu. Kimin sildiği de
-- bilinmiyordu.

-- 1) Silme kaydı: depodan her silinen dosya (kim, ne zaman).
create table if not exists public.storage_delete_log (
  id bigserial primary key,
  bucket_id text not null,
  name text not null,
  deleted_by uuid,
  db_role text,
  deleted_at timestamptz not null default now()
);
create index if not exists storage_delete_log_name_idx
  on public.storage_delete_log (name);
alter table public.storage_delete_log enable row level security;
drop policy if exists storage_delete_log_admin_read on public.storage_delete_log;
create policy storage_delete_log_admin_read on public.storage_delete_log
  for select to authenticated using (public.is_admin());
revoke all on public.storage_delete_log from anon;
grant select on public.storage_delete_log to authenticated;

create or replace function public.log_storage_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.storage_delete_log (bucket_id, name, deleted_by, db_role)
  values (old.bucket_id, old.name, auth.uid(),
          coalesce(auth.role(), current_setting('role', true)));
  return old;
end;
$$;
revoke all on function public.log_storage_delete() from public, anon, authenticated;

drop trigger if exists log_storage_delete on storage.objects;
create trigger log_storage_delete
  after delete on storage.objects
  for each row execute function public.log_storage_delete();

-- 2) Kullanımdaki dosya: maç fotoğrafı (match_media) ya da haber
--    (image_url / image_urls) bu dosyayı (ya da .sd/.hd eşini) gösteriyor.
create or replace function public.media_file_in_use(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with k as (
    select '%/media/' || regexp_replace(p_name, '(\.(sd|hd))?\.[A-Za-z0-9]+$', '') as pat
  )
  select exists (
           select 1 from public.match_media mm, k
            where mm.url like k.pat || '.%')
      or exists (
           select 1 from public.news n, k
            where n.image_url like k.pat || '.%'
               or exists (select 1 from unnest(n.image_urls) u
                           where u like k.pat || '.%'));
$$;
revoke all on function public.media_file_in_use(text) from public, anon;
grant execute on function public.media_file_in_use(text) to authenticated;

-- Kısıtlayıcı kural: uygulama (girişli kullanıcı) kullanımdaki dosyayı
-- silemez; istek hata vermez, dosya yerinde kalır. Önce kayıt silinirse
-- (haber silme, fotoğraf değiştirme) dosya serbest kalır ve silinir.
-- Sunucu betikleri (service_role) etkilenmez.
drop policy if exists "media delete not in use" on storage.objects;
create policy "media delete not in use" on storage.objects
  as restrictive
  for delete to authenticated
  using (bucket_id <> 'media' or not public.media_file_in_use(name));
