-- Gol MP4'leri maçın bütün golleri hazır olunca birlikte açılır.
-- Mac betiği (tools/goal_clips) her golü yükleyip adresleri önce staged_*
-- alanlarına yazar; release_goal_clips() maçta hazırlanmayı bekleyen gol
-- kalmadıysa hepsini clip_url / story_url'e taşır (uygulama yalnız bunları
-- okur; eski sürümler de etkilenir). 3 denemede hazırlanamayan gol maçı
-- bekletmez, YouTube kesitiyle kalır.

alter table public.match_highlights
  add column if not exists staged_clip_url text,
  add column if not exists staged_story_url text;

create or replace function public.release_goal_clips()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  with ready as (
    select distinct s.match_id
      from public.match_highlights s
     where s.staged_story_url is not null
       and not exists (
         select 1 from public.match_highlights h
          where h.match_id = s.match_id
            and h.kind = 'goal' and h.status = 'approved'
            and h.video_id !~ '^http'
            and h.story_url is null and h.staged_story_url is null
            and h.clip_tries < 3
            and h.created_at > now() - interval '21 days')
  )
  update public.match_highlights h
     set clip_url = h.staged_clip_url,
         story_url = h.staged_story_url,
         staged_clip_url = null,
         staged_story_url = null
    from ready
   where h.match_id = ready.match_id
     and h.staged_story_url is not null;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.release_goal_clips() from public, anon, authenticated;

-- Yayında olup maçı henüz tamamlanmamış MP4'ler bekleme alanına alınır
-- (bildirimleri zaten gitti; tekrar açılınca yeniden gitmez).
update public.match_highlights h
   set staged_clip_url = h.clip_url,
       staged_story_url = h.story_url,
       clip_url = null,
       story_url = null
 where h.kind = 'goal' and h.story_url is not null
   and exists (
     select 1 from public.match_highlights x
      where x.match_id = h.match_id
        and x.kind = 'goal' and x.status = 'approved'
        and x.video_id !~ '^http'
        and x.story_url is null
        and x.clip_tries < 3
        and x.created_at > now() - interval '21 days');
