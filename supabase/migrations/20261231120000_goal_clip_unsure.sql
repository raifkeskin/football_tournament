-- 2026-12-31 (kullanıcı): gol kesiti onayı Reels tipi tam ekran; ONAYLA / BELİRSİZ / SİL.
-- Gol kesitinde de "Belirsiz" (match_clips.review_label = 'unsure', önemli anlarla aynı sütun):
-- kesit bekleyen kalır, sıradan çıkar, admin karar verir. Gol özeti yine bekler (golü eksik özet olmasın).
-- Eski uygulama sürümleri etkilenmez: görünüme sütun SONA eklenir; goal_clips_pending'de 'pending'
-- alanı aynı adla kalır (Belirsiz hariç sayar), 'unsure' yeni alan.
-- Geri dönüş: ~/Library/Application Support/LigMasasi/rollback/gol-belirsiz-2026-12-31/geri_al.sql

create or replace view public.match_highlights with (security_invoker = true, check_option = local) as
 select id, match_id, kind, match_event_id, team_id, minute, video_id, start_sec, end_sec,
        description, confidence, status, source, reviewed_by, reviewed_at, created_at, player_id,
        added_minute, clip_url, story_url, clip_tries, clip_error, clip_notified_at, clip_alerted_at,
        staged_clip_url, staged_story_url, clip_released_at, like_count, comment_count,
        review_label
   from public.match_clips
  where kind = 'goal';

create or replace function public.goal_clips_pending(p_league uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to ''
as $function$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.match_date desc nulls last, x.home), '[]'::jsonb)
    from (
      select m.id as match_id, m.match_date, m.home_score, m.away_score,
             coalesce(nullif(th.short_name, ''), th.name) as home,
             coalesce(nullif(ta.short_name, ''), ta.name) as away,
             th.logo_url as home_logo, ta.logo_url as away_logo,
             count(*) filter (where c.review_label is distinct from 'unsure') as pending,
             count(*) filter (where c.review_label = 'unsure') as unsure
        from public.match_clips c
        join public.matches m on m.id = c.match_id
        join public.teams th on th.id = m.home_team_id
        join public.teams ta on ta.id = m.away_team_id
       where m.league_id = p_league
         and m.deleted_at is null
         and c.kind = 'goal'
         and c.status = 'pending'
         and public.owns_match(m.id)
       group by m.id, m.match_date, m.home_score, m.away_score,
                th.short_name, th.name, ta.short_name, ta.name, th.logo_url, ta.logo_url
      -- Yalnız Belirsiz kalan maç: yetkilinin listesinden düşer, admin görmeye devam eder.
      having count(*) filter (where c.review_label is distinct from 'unsure') > 0
          or public.is_admin()
    ) x
$function$;
