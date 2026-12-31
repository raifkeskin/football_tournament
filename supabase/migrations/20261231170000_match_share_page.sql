-- Maçı Paylaş: ligmasasi.com/mac/<maç> sayfası için herkese açık maç bilgisi.
-- summary_page ile aynı görünürlük kuralı (silinmemiş, pasif grupta değil,
-- can_view_match). Yalnız yeni fonksiyon; veri değişmez.
create or replace function public.match_share_page(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_build_object(
      'match_id', m.id,
      'status', m.status,
      'home', th.name, 'away', ta.name,
      'home_logo', th.logo_url, 'away_logo', ta.logo_url,
      'hs', m.home_score, 'as', m.away_score,
      'home_pens', m.home_pens, 'away_pens', m.away_pens,
      'week', m.week, 'match_date', m.match_date, 'match_time', m.match_time,
      'pitch', pi.name,
      'league', l.name, 'league_logo', l.logo_url,
      'has_summary', exists (
        select 1 from public.match_summaries s
         where s.match_id = m.id and s.status = 'approved'
           and coalesce(s.youtube_id, '') <> ''),
      'goals', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'minute', e.minute, 'added', e.added_minute,
                 'home', (e.team_id = m.home_team_id) <> coalesce(e.is_own_goal, false),
                 'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                 'own', coalesce(e.is_own_goal, false),
                 'pen', coalesce(e.is_penalty, false))
               order by e.minute nulls last, e.added_minute nulls first, e.created_at)
          from public.match_events e
          left join public.players p on p.id = e.player_id
         where e.match_id = m.id and e.event_type = 'goal'), '[]'::jsonb))
    from public.matches m
    left join public.seasons se on se.id = m.season_id
    left join public.leagues l on l.id = coalesce(m.league_id, se.league_id)
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
    left join public.pitches pi on pi.id = m.pitch_id
   where m.id = p_match_id
     and m.deleted_at is null
     and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
     and public.can_view_match(m.id)
$$;

revoke all on function public.match_share_page(uuid) from public;
grant execute on function public.match_share_page(uuid) to anon, authenticated;
