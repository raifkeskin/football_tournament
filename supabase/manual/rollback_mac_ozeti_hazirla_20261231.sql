-- Geri alma: 20261231160000_mac_ozeti_hazirla.sql
-- Mac tarafı (mac_ozeti / fast_scan) bu tablo yoksa eski davranışa düşer; önce kodu geri al
-- (uretime_al.sh --geri), sonra bunu çalıştır.
begin;
drop function if exists public.match_summary_prepare_anyway(uuid);
drop function if exists public.match_summary_find_missing(uuid);
drop function if exists public.match_summary_waiting(uuid);
drop function if exists public.match_summary_state(uuid);
drop table if exists public.match_summary_requests;

drop view if exists public.match_highlights;
create view public.match_highlights
with (security_invoker = true) as
 select id, match_id, kind, match_event_id, team_id, minute, video_id, start_sec, end_sec,
        description, confidence, status, source, reviewed_by, reviewed_at, created_at, player_id,
        added_minute, clip_url, story_url, clip_tries, clip_error, clip_notified_at, clip_alerted_at,
        staged_clip_url, staged_story_url, clip_released_at, like_count, comment_count, review_label
   from public.match_clips
  where kind = 'goal'::text
   with local check option;
grant select, insert, update, delete on public.match_highlights to anon, authenticated;
grant all on public.match_highlights to service_role;

alter table public.match_clips drop column if exists review_clip_url;
commit;
