-- Haftanın Golleri kartı (tasarım A): golü atanın fotoğrafı + dekupesi,
-- takım renkleri ve ev/deplasman takım kimlikleri eklenir. Fotoğraf
-- players.photo_url'den gelir; fotoğraf izni vermeyen oyuncunun adresi
-- zaten boştur (players_photo_consent_guard), kartta takım arması görünür.
-- Yalnız yeni alanlar; eski sürümler bilmedikleri alanları okumaz.
-- Geri alma: supabase/manual/rollback_20261129120000_week_goals_photo.sql

CREATE OR REPLACE FUNCTION public.week_goals(p_league_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(x.j order by x.d desc, x.t desc, x.mid, x.s), '[]'::jsonb)
  from (
    select m.match_date as d, coalesce(m.match_time::text, '') as t, m.id as mid, h.start_sec as s,
      jsonb_build_object(
        'id', h.id, 'match_id', m.id, 'week', m.week, 'date', m.match_date,
        'story_url', h.story_url, 'clip_url', h.clip_url,
        'minute', h.minute, 'added', h.added_minute,
        'player_id', coalesce(h.player_id, e.player_id),
        'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
        'photo', nullif(btrim(coalesce(p.photo_url, '')), ''),
        'cutout', (select c.cutout_url from public.player_photo_cutouts c
                    where c.photo_url = p.photo_url limit 1),
        'own_goal', coalesce(e.is_own_goal, false),
        'penalty', coalesce(e.is_penalty, false),
        'team_id', h.team_id, 'team', st.name, 'team_logo', st.logo_url,
        'team_color', st.first_color, 'team_color2', st.second_color,
        'home_id', m.home_team_id, 'away_id', m.away_team_id,
        'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
        'hs', m.home_score, 'as', m.away_score,
        'likes', h.like_count, 'comments', h.comment_count,
        'liked', exists (select 1 from public.goal_likes gl
                          where gl.highlight_id = h.id and gl.user_id = auth.uid())) as j
      from public.match_highlights h
      join public.matches m on m.id = h.match_id
      left join public.match_events e on e.id = h.match_event_id
      left join public.players p on p.id = coalesce(h.player_id, e.player_id)
      left join public.teams st on st.id = h.team_id
      left join public.teams th on th.id = m.home_team_id
      left join public.teams ta on ta.id = m.away_team_id
     where public.week_goals_on()
       and public.can_view_league(p_league_id)
       and m.league_id = p_league_id
       and m.deleted_at is null
       and m.status = 'finished'
       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date - 7
       and h.kind = 'goal' and h.status = 'approved'
       and coalesce(h.story_url, '') <> ''
     limit 120
  ) x
$function$;
