-- Gol kesitleri ve önemli anlar tek tabloda: public.match_clips (tür: kind).
-- Gol bir an türüdür (goal); diğerleri save / miss / post / penalty / red ...
--
-- Eski adlar görünüm olarak kalır, eski sürümler aynı veriyi görür:
--   match_highlights = yalnız goller (önceki tablonun birebir sütunları)
--   key_moments      = yalnız anlar (kind → moment_type)
-- Görünümler security_invoker: satır kuralları (RLS) match_clips'ten gelir.
-- Gole özel işlevler (gol bildirimi, krallık, Haftanın Golleri ...) adla
-- match_highlights'ı okuduğu için yalnız golleri görmeye devam eder.
-- Beğeni / yorum (goal_likes, goal_comments) match_clips'e bağlı kalır;
-- anlara açılması uygulama aşamasında.
--
-- Bu dosyada begin/commit yok: psql -1 -v ON_ERROR_STOP=1 -f ile uygulanır.
-- Geri alma: supabase/rollback/20261206220000_match_clips_unify_rollback.sql

-- 1) Gol tablosu ortak tablo olur; an türleri izinli.
alter table public.match_highlights rename to match_clips;
alter table public.match_clips drop constraint match_highlights_kind_check;
alter table public.match_clips add constraint match_clips_kind_check
  check (kind in ('goal', 'chance', 'save', 'card', 'miss', 'penalty', 'post', 'red'));
comment on table public.match_clips is
  'Maç video kesitleri: gol (kind=goal) ve önemli anlar (save, miss, post, penalty, red...). Eski adlar görünüm: match_highlights (goller), key_moments (anlar).';

-- 2) Gole özel tetikleyiciler yalnız gol satırında çalışır.
drop trigger match_highlights_link on public.match_clips;
create trigger match_highlights_link
  after insert on public.match_clips
  for each row when (new.kind = 'goal')
  execute function public.match_highlights_link();

drop trigger match_highlights_clip_ready on public.match_clips;
create trigger match_highlights_clip_ready
  after update of story_url on public.match_clips
  for each row when (new.kind = 'goal')
  execute function public.match_highlights_clip_ready_push();

-- 3) Canlı yayın: eski sürümler gol kesitlerini 'match_highlights' adıyla
-- dinler; anlar önceden yayınlanmıyordu, yine yayınlanmaz.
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
  v_name text := tg_table_name;
  t text;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;

  if tg_table_name = 'match_clips' then
    if r.kind <> 'goal' then return null; end if;
    v_name := 'match_highlights';
  end if;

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
        t, v_name, tg_op, v_name, tg_table_schema, new, old
      );
    exception when others then
      raise warning 'broadcast %: %', t, sqlerrm;
    end;
  end loop;
  return null;
end;
$function$;

-- 4) Önemli anlar taşınır (aynı numara: video dosya yolları ve bağlantılar
-- değişmez). Eski tablo yedek olarak kalır, uygulamaya kapalı.
alter table public.key_moments rename to key_moments_old_20261206;
revoke all on public.key_moments_old_20261206 from anon, authenticated;

insert into public.match_clips (
  id, match_id, kind, team_id, player_id, minute, added_minute, video_id,
  start_sec, end_sec, description, confidence, status, source, reviewed_by,
  reviewed_at, clip_url, story_url, created_at, clip_tries, clip_error
)
select
  id, match_id, moment_type, team_id, player_id, minute, added_minute, video_id,
  start_sec, end_sec, description, confidence, status, source, reviewed_by,
  reviewed_at, clip_url, story_url, created_at, clip_tries, clip_error
from public.key_moments_old_20261206;

create index if not exists match_clips_team_idx
  on public.match_clips (team_id) where team_id is not null;

-- 5) Okuma kuralı: gol satırı eskisi gibi; an satırı ayrıca sezonun an
-- ayarına bağlı (key_moments_on). Yazma kuralları (owns_match) ikisinde aynı.
drop policy match_highlights_select on public.match_clips;
create policy match_clips_select on public.match_clips
  for select to anon, authenticated
  using (
    public.owns_match(match_id)
    or (
      status = 'approved'
      and case
        when kind = 'goal' then
          match_id is null
          or match_id in (select public.rls_visible_match_ids())
        else
          match_id in (select public.rls_visible_match_ids())
          and public.key_moments_on(match_id)
      end
    )
  );

-- 6) Eski adlar: görünüm (otomatik güncellenebilir; ekle / güncelle / sil
-- eski sürümlerde ve araçlarda aynen çalışır).
create view public.match_highlights
  with (security_invoker = true) as
  select
    id, match_id, kind, match_event_id, team_id, minute, video_id, start_sec,
    end_sec, description, confidence, status, source, reviewed_by, reviewed_at,
    created_at, player_id, added_minute, clip_url, story_url, clip_tries,
    clip_error, clip_notified_at, clip_alerted_at, staged_clip_url,
    staged_story_url, clip_released_at, like_count, comment_count
  from public.match_clips
  where kind = 'goal'
  with local check option;
comment on view public.match_highlights is
  'Uyumluluk: match_clips içindeki gol kesitleri (eski tablo adı).';

create view public.key_moments
  with (security_invoker = true) as
  select
    id, match_id, kind as moment_type, team_id, player_id, minute,
    added_minute, video_id, start_sec, end_sec, description, confidence,
    status, source, reviewed_by, reviewed_at, clip_url, story_url, created_at,
    clip_tries, clip_error
  from public.match_clips
  where kind <> 'goal'
  with local check option;
comment on view public.key_moments is
  'Uyumluluk: match_clips içindeki önemli anlar (eski tablo adı; kind = moment_type).';

grant select, insert, update, delete on public.match_highlights to anon, authenticated;
grant select, insert, update, delete on public.key_moments to anon, authenticated;
grant all on public.match_highlights to service_role;
grant all on public.key_moments to service_role;

notify pgrst, 'reload schema';
