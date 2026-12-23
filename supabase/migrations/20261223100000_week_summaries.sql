-- Ana sayfa "Maç Özetleri" kartı: turnuvanın son 10 gündeki bitmiş
-- maçlarının onaylı, YouTube'a yüklenmiş özetleri (yeni → eski).
-- Geri alma: drop function public.week_summaries(uuid);
create or replace function public.week_summaries(p_league_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce(jsonb_agg(x.j order by x.d desc, x.t desc, x.mid), '[]'::jsonb)
  from (
    select m.match_date as d, coalesce(m.match_time::text, '') as t, m.id as mid,
      jsonb_build_object(
        'match_id', m.id, 'group_id', m.group_id, 'week', m.week,
        'youtube_id', s.youtube_id, 'duration_sec', s.duration_sec,
        'home', th.name, 'away', ta.name,
        'home_logo', th.logo_url, 'away_logo', ta.logo_url) as j
      from public.match_summaries s
      join public.matches m on m.id = s.match_id
      left join public.teams th on th.id = m.home_team_id
      left join public.teams ta on ta.id = m.away_team_id
     where public.can_view_league(p_league_id)
       and m.league_id = p_league_id
       and m.deleted_at is null
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
       and m.status = 'finished'
       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date - 10
       and s.status = 'approved'
       and coalesce(s.youtube_id, '') <> ''
     limit 60
  ) x
$function$;

revoke all on function public.week_summaries(uuid) from public;
grant execute on function public.week_summaries(uuid) to anon, authenticated;
