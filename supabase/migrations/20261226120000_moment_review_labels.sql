-- 2026-12-26 (kullanıcı): önemli an onay ekranında modelin puanı (yüzde) her zaman görünür;
-- "Belirsiz" seçeneği (yayına girmez, özete girmez, 24 saatte düşmez; modele yarım etiket);
-- "Sil" derken neden (hazır seçenek) + isteğe bağlı not → modelin eğitimi.
-- Eski uygulama sürümleri etkilenmez (yeni sütunlar boş olabilir; durum değerleri aynı).
-- Geri dönüş: ~/Library/Application Support/LigMasasi/rollback/an-etiket-2026-12-26/geri_al.sql

alter table public.match_clips
  add column if not exists ai_score smallint check (ai_score between 0 and 100),
  add column if not exists review_label text check (review_label in ('unsure')),
  add column if not exists reject_reason text
    check (reject_reason in ('not_shot', 'blocked', 'far', 'offside_foul', 'set_piece', 'goal', 'wrong_clip', 'other')),
  add column if not exists review_note text check (char_length(review_note) <= 300);

comment on column public.match_clips.ai_score is
  'Önemli an modelinin puanı 0-100 (onaylanma olasılığı tahmini); tarama yazar.';
comment on column public.match_clips.review_label is
  'unsure = Belirsiz (durum pending kalır; yayına / özete girmez, 24 saatte düşmez).';
comment on column public.match_clips.reject_reason is
  'Sil nedeni (modelin eğitimi): not_shot, blocked, far, offside_foul, set_piece, goal, wrong_clip, other.';

create or replace view public.key_moments with (security_invoker = true, check_option = local) as
 select id, match_id, kind as moment_type, team_id, player_id, minute, added_minute, video_id,
        start_sec, end_sec, description, confidence, status, source, reviewed_by, reviewed_at,
        clip_url, story_url, created_at, clip_tries, clip_error,
        ai_score, review_label, reject_reason, review_note
   from public.match_clips
  where kind <> 'goal';

create or replace function public.key_moments_json(p_match_id uuid)
 returns jsonb
 language sql
 stable
 set search_path to ''
as $function$
  with types as (
    select t from public.app_settings a, jsonb_array_elements(a.value) t
     where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', k.id, 'match_id', k.match_id, 'type', k.moment_type,
           'type_label', coalesce(ty.t->>'display', ty.t->>'label', 'Önemli An'),
           'type_detail', coalesce(ty.t->>'label', 'Önemli An'),
           'type_icon', coalesce(ty.t->>'icon', 'star'),
           'type_color', ty.t->>'color',
           'team_id', k.team_id, 'team_name', tm.name, 'player_id', k.player_id,
           'player_name', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           'jersey', coalesce(
              (select r.jersey_number from public.match_rosters r
                where r.match_id = k.match_id and r.player_id = k.player_id limit 1),
              (select stp.jersey_number from public.season_team_players stp
                 join public.matches m on m.id = k.match_id
                where stp.season_id = m.season_id and stp.player_id = k.player_id
                  and stp.team_id = k.team_id limit 1)),
           'minute', k.minute, 'added_minute', k.added_minute,
           'video_id', k.video_id, 'start_sec', k.start_sec, 'end_sec', k.end_sec,
           'description', k.description, 'confidence', k.confidence,
           'status', k.status, 'source', k.source,
           'clip_url', k.clip_url, 'story_url', k.story_url,
           -- Not 44: kartta "MP4 hazırlanamadı" (üretici 3 denemede bırakır).
           'clip_failed', (k.clip_url is null and k.clip_tries >= 3),
           -- 2026-12-20: düzenleme sonrası yeniden hazırlanıyor.
           'regenerating', (coalesce(k.clip_error, '') like 'yeniden%' and k.clip_tries < 3),
           'approve_after_clip', coalesce(mc.approve_after_clip, false),
           -- 2026-12-26: onay ekranı (puan yüzdesi, Belirsiz)
           'ai_score', k.ai_score, 'review_label', k.review_label,
           'reviewed_at', k.reviewed_at, 'created_at', k.created_at)
         order by coalesce(k.minute, 999), coalesce(k.added_minute, 0), k.start_sec), '[]'::jsonb)
    from public.key_moments k
    left join public.match_clips mc on mc.id = k.id
    left join types ty on ty.t->>'key' = k.moment_type
    left join public.players p on p.id = k.player_id
    left join public.teams tm on tm.id = k.team_id
   where k.match_id = p_match_id and k.status <> 'rejected'
$function$;
