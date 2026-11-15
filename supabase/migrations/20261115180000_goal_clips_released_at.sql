-- Gol MP4'lerinin yayına açıldığı an (maç başına hazırlanma süresini ölçmek için).
alter table public.match_highlights
  add column if not exists clip_released_at timestamptz;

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
         staged_story_url = null,
         clip_released_at = now()
    from ready
   where h.match_id = ready.match_id
     and h.staged_story_url is not null;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

