-- Maç özeti kullanıcıya: yalnız onaylanmış VE YouTube'a yüklenmiş özet
-- görünür (onaysız / yüklenmemiş özet hiç dönmez). Maçı göremeyen göremez.
create or replace function public.match_summaries_public(p_match_ids uuid[])
returns table (match_id uuid, youtube_id text, duration_sec numeric)
language sql
stable
security definer
set search_path = ''
as $$
  select s.match_id, s.youtube_id, s.duration_sec
  from public.match_summaries s
  where s.match_id = any (p_match_ids)
    and s.status = 'approved'
    and coalesce(s.youtube_id, '') <> ''
    and public.can_view_match(s.match_id);
$$;

revoke all on function public.match_summaries_public(uuid[]) from public;
grant execute on function public.match_summaries_public(uuid[])
  to anon, authenticated;

-- Mac: onaylanıp YouTube'a yüklenen özetin video kimliği (yalnız servis).
create or replace function public.match_summary_set_youtube(
  p_match uuid,
  p_youtube_id text
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.match_summaries
     set youtube_id = p_youtube_id, error = null, updated_at = now()
   where match_id = p_match and status = 'approved';
$$;

revoke all on function public.match_summary_set_youtube(uuid, text)
  from public, anon, authenticated;
