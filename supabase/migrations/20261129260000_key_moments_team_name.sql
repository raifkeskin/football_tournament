-- key_moments_json: takım adı (oyuncusu bilinmeyen anda takım adı yazılır). Eski sürüm etkisi yok.
-- Geri alma: 20261129240000 göçündeki key_moments_json tanımı.
create or replace function public.key_moments_json(p_match_id uuid)
returns jsonb
language sql
stable
set search_path to ''
as $$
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
           'reviewed_at', k.reviewed_at, 'created_at', k.created_at)
         order by coalesce(k.minute, 999), coalesce(k.added_minute, 0), k.start_sec), '[]'::jsonb)
    from public.key_moments k
    left join types ty on ty.t->>'key' = k.moment_type
    left join public.players p on p.id = k.player_id
    left join public.teams tm on tm.id = k.team_id
   where k.match_id = p_match_id and k.status <> 'rejected'
$$;
