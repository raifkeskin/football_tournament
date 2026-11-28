-- Gol Kesitleri: admin için kesit zamanları (golün bulunduğu an, elle onay,
-- MP4 dosyasının oluştuğu an, yayına çıkış, deneme sayısı, hata). MP4 anı
-- storage'daki dosyanın oluşma zamanıdır (clips kovası). Yalnız admin.
-- Yeni fonksiyon; eski sürümleri etkilemez.
-- Geri alma: drop function public.admin_highlight_times(uuid);

create or replace function public.admin_highlight_times(p_match_id uuid)
returns table (
  highlight_id uuid,
  found_at timestamptz,
  approved_at timestamptz,
  mp4_at timestamptz,
  released_at timestamptz,
  tries integer,
  error text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return query
  select h.id, h.created_at, h.reviewed_at,
         (select o.created_at
            from storage.objects o
           where o.bucket_id = 'clips'
             and o.name = regexp_replace(
                   coalesce(nullif(h.story_url, ''), nullif(h.staged_story_url, ''),
                            nullif(h.clip_url, ''), h.staged_clip_url),
                   '^.*/object/public/clips/', '')
           limit 1),
         h.clip_released_at, coalesce(h.clip_tries, 0)::integer, h.clip_error
    from public.match_highlights h
   where h.match_id = p_match_id;
end;
$$;

revoke all on function public.admin_highlight_times(uuid) from public, anon;
grant execute on function public.admin_highlight_times(uuid) to authenticated;
