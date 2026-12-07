-- Geri alma: 20261206220000_match_clips_unify.sql
-- match_clips → match_highlights (yalnız goller) + key_moments tablosu geri.
-- Göçten sonra eklenen / değişen anlar yedek tabloya işlenir, silinenler
-- silinir; sonra anlar ortak tablodan çıkarılır. (Anlara verilmiş beğeni /
-- yorum varsa ortak tablodan silinirken onlar da silinir.)
--
-- Bu dosyada begin/commit yok: psql -1 -v ON_ERROR_STOP=1 -f ile uygulanır.

drop view public.key_moments;
drop view public.match_highlights;

insert into public.key_moments_old_20261206 (
  id, match_id, moment_type, team_id, player_id, minute, added_minute,
  video_id, start_sec, end_sec, description, confidence, status, source,
  reviewed_by, reviewed_at, clip_url, story_url, created_at, clip_tries,
  clip_error
)
select
  id, match_id, kind, team_id, player_id, minute, added_minute,
  video_id, start_sec, end_sec, description, confidence, status, source,
  reviewed_by, reviewed_at, clip_url, story_url, created_at, clip_tries,
  clip_error
from public.match_clips
where kind <> 'goal'
on conflict (id) do update set
  match_id = excluded.match_id,
  moment_type = excluded.moment_type,
  team_id = excluded.team_id,
  player_id = excluded.player_id,
  minute = excluded.minute,
  added_minute = excluded.added_minute,
  video_id = excluded.video_id,
  start_sec = excluded.start_sec,
  end_sec = excluded.end_sec,
  description = excluded.description,
  confidence = excluded.confidence,
  status = excluded.status,
  source = excluded.source,
  reviewed_by = excluded.reviewed_by,
  reviewed_at = excluded.reviewed_at,
  clip_url = excluded.clip_url,
  story_url = excluded.story_url,
  created_at = excluded.created_at,
  clip_tries = excluded.clip_tries,
  clip_error = excluded.clip_error;

delete from public.key_moments_old_20261206 o
 where not exists (
   select 1 from public.match_clips c where c.id = o.id and c.kind <> 'goal'
 );

delete from public.match_clips where kind <> 'goal';

alter table public.key_moments_old_20261206 rename to key_moments;
grant select, insert, update, delete on public.key_moments to anon, authenticated;

drop policy match_clips_select on public.match_clips;
create policy match_highlights_select on public.match_clips
  for select to anon, authenticated
  using (
    ((status = 'approved')
      and ((match_id is null)
        or (match_id in (select public.rls_visible_match_ids()))))
    or public.owns_match(match_id)
  );

drop index if exists public.match_clips_team_idx;

drop trigger match_highlights_link on public.match_clips;
create trigger match_highlights_link
  after insert on public.match_clips
  for each row execute function public.match_highlights_link();

drop trigger match_highlights_clip_ready on public.match_clips;
create trigger match_highlights_clip_ready
  after update of story_url on public.match_clips
  for each row execute function public.match_highlights_clip_ready_push();

alter table public.match_clips drop constraint match_clips_kind_check;
alter table public.match_clips add constraint match_highlights_kind_check
  check (kind in ('goal', 'chance', 'save', 'card'));
comment on table public.match_clips is null;
alter table public.match_clips rename to match_highlights;

create or replace function public.broadcast_match_change()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r record;
  v_match uuid;
  v_season uuid;
  v_league uuid;
  v_topics text[] := '{}';
  t text;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;

  if tg_table_name = 'matches' then
    v_match := r.id;
    v_season := r.season_id;
    v_league := coalesce(
      r.league_id,
      (select s.league_id from public.seasons s where s.id = r.season_id)
    );
  elsif tg_table_name = 'match_events' then
    v_match := r.match_id;
    v_season := r.season_id;
  else
    v_match := r.match_id;
  end if;

  if v_match is not null then v_topics := v_topics || ('match:' || v_match); end if;
  if v_season is not null then v_topics := v_topics || ('season:' || v_season); end if;
  if v_league is not null then v_topics := v_topics || ('league:' || v_league); end if;

  foreach t in array v_topics loop
    -- Yayın hatası asıl kaydı (skor, olay) asla bozmasın.
    begin
      perform realtime.broadcast_changes(
        t, tg_table_name, tg_op, tg_table_name, tg_table_schema, new, old
      );
    exception when others then
      raise warning 'broadcast %: %', t, sqlerrm;
    end;
  end loop;
  return null;
end;
$function$;

notify pgrst, 'reload schema';
