-- Maç Özeti şeridi: bir maçın MP4'ü hazır onaylı golleri + onaylı önemli
-- anları, maçtaki sırasıyla (dakika; dakikasız sezonda videodaki an).
-- Biçim week_goals ile aynı (aynı hikâye oynatıcısı açar) + şerit için
-- fotoğraf/dekupe, takım renkleri, golden sonraki skor (rh/ra), an türü.
-- Çağıranın yetkisiyle çalışır (RLS: onaylı kesit / an, görünür maç,
-- anlar için sezon ai_moments_enabled). Eski sürümler çağırmaz: etkisi yok.
-- Geri alma: drop function public.match_summary(uuid);

create or replace function public.match_summary(p_match_id uuid)
returns jsonb
language sql
stable
set search_path to ''
as $$
  with m as (
    select x.* from public.matches x where x.id = p_match_id and x.deleted_at is null
  ),
  ev as (
    select e.id, e.team_id, e.minute, e.is_own_goal,
           row_number() over (order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n
      from public.match_events e
     where e.match_id = p_match_id and e.event_type = 'goal'
  ),
  items as (
    select h.id, 'goal' as kind, h.minute, h.added_minute, h.start_sec,
           h.story_url, h.clip_url, coalesce(h.player_id, e.player_id) as pid, h.team_id,
           coalesce(e.is_own_goal, false) as own_goal, coalesce(e.is_penalty, false) as penalty,
           h.like_count as likes, h.comment_count as comments,
           exists (select 1 from public.goal_likes gl
                    where gl.highlight_id = h.id and gl.user_id = auth.uid()) as liked,
           null::text as m_label, null::text as m_color, null::text as m_icon,
           coalesce((select ev.n from ev where ev.id = h.match_event_id),
                    (select max(ev.n) from ev where ev.minute <= coalesce(h.minute, -1)),
                    0) as upto
      from public.match_highlights h
      left join public.match_events e on e.id = h.match_event_id
     where h.match_id = p_match_id and h.kind = 'goal' and h.status = 'approved'
       and (coalesce(h.story_url, '') <> '' or coalesce(h.clip_url, '') <> '')
    union all
    select k.id, 'moment', k.minute, k.added_minute, k.start_sec,
           k.story_url, k.clip_url, k.player_id, k.team_id, false, false, 0, 0, false,
           coalesce(t->>'display', t->>'label', 'Önemli An'), t->>'color', coalesce(t->>'icon', 'star'),
           null
      from public.key_moments k
      left join lateral (
        select t from public.app_settings a, jsonb_array_elements(a.value) t
         where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
           and t->>'key' = k.moment_type limit 1) ty on true
     where k.match_id = p_match_id and k.status = 'approved'
       and (coalesce(k.story_url, '') <> '' or coalesce(k.clip_url, '') <> '')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'kind', i.kind, 'match_id', m.id, 'week', m.week,
           'story_url', i.story_url, 'clip_url', i.clip_url,
           'minute', i.minute, 'added', i.added_minute,
           'player_id', i.pid,
           'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           'photo', nullif(btrim(coalesce(p.photo_url, '')), ''),
           'cutout', (select c.cutout_url from public.player_photo_cutouts c
                       where c.photo_url = p.photo_url limit 1),
           'own_goal', i.own_goal, 'penalty', i.penalty,
           'team_id', i.team_id, 'team', st.name, 'team_logo', st.logo_url,
           'team_color', st.first_color, 'team_color2', st.second_color,
           'home_id', m.home_team_id, 'away_id', m.away_team_id,
           'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
           'hs', m.home_score, 'as', m.away_score,
           'rh', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.home_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'ra', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.away_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'likes', i.likes, 'comments', i.comments, 'liked', i.liked,
           'moment_label', i.m_label, 'moment_color', i.m_color, 'moment_icon', i.m_icon)
         order by (i.minute is null), i.minute, coalesce(i.added_minute, 0), i.start_sec), '[]'::jsonb)
    from items i
    cross join m
    left join public.players p on p.id = i.pid
    left join public.teams st on st.id = i.team_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
$$;
revoke all on function public.match_summary(uuid) from public;
grant execute on function public.match_summary(uuid) to anon, authenticated;
