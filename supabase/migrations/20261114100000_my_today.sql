-- "Bu hafta sen" kartındaki BUGÜN sekmesi: futbolcunun bugün (İstanbul)
-- oynayacağı, henüz başlamamış bütün maçları (her turnuvadan). Maç
-- başlayınca (status live) listeden düşer; sekme de kalkar.
--
-- Her maç için: turnuva, hafta, saat, saha, iki takım, futbolcunun takımı
-- ve forma numarası, katılım anketi (açıksa) ve futbolcunun cevabı,
-- takımın sezon formu (son 5) / puanı / golü, futbolcunun o sezondaki
-- maç-gol-asist sayıları, takımın son takım fotoğrafı.
-- Yeni özellik anahtarı: match_day_enabled (admin her zaman).

insert into public.app_settings (key, value)
values ('match_day_enabled', 'true'::jsonb)
on conflict (key) do nothing;

create or replace function public.my_today(p_player_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with mine as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.home_team_id, x.away_team_id, x.pitch_id, stp.team_id as my_team,
           stp.jersey_number
      from public.matches x
      join public.season_team_players stp
        on stp.player_id = p_player_id
       and stp.season_id = x.season_id
       and stp.team_id in (x.home_team_id, x.away_team_id)
       and coalesce(stp.is_active, true)
     where x.deleted_at is null
       and x.status = 'notStarted'
       and x.match_date = (now() at time zone 'Europe/Istanbul')::date
     order by x.id
  ),
  fin as (
    select f.season_id, f.home_team_id, f.away_team_id, f.home_score,
           f.away_score, f.match_date, f.match_time
      from public.matches f
     where f.season_id in (select mine.season_id from mine)
       and f.status = 'finished'
       and f.deleted_at is null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'league_id', m.league_id,
    'league_name', l.name,
    'league_logo', l.logo_url,
    'week', m.week,
    'match_time', m.match_time,
    'match_date', m.match_date,
    'pitch', p.name,
    'home', jsonb_build_object('id', ht.id, 'name', ht.name, 'logo_url', ht.logo_url),
    'away', jsonb_build_object('id', at.id, 'name', at.name, 'logo_url', at.logo_url),
    'my_team', m.my_team,
    'my_team_color', mt.first_color,
    'jersey', m.jersey_number,
    'poll', (select jsonb_build_object(
                'id', ap.id,
                'answer', (select aa.status from public.attendance_answers aa
                            where aa.poll_id = ap.id and aa.player_id = p_player_id))
               from public.attendance_polls ap
              where ap.match_id = m.id and ap.team_id = m.my_team
                and ap.closed_at is null
              order by ap.created_at desc limit 1),
    'form', coalesce((
      select jsonb_agg(r.res order by r.d)
        from (select case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 'G'
                       when f.home_score = f.away_score then 'B' else 'M' end as res,
                     (f.match_date::text || ' ' || coalesce(f.match_time, '')) as d
                from fin f
               where f.season_id = m.season_id
                 and m.my_team in (f.home_team_id, f.away_team_id)
               order by d desc limit 5) r), '[]'::jsonb),
    'team_played', (select count(*) from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'team_points', (select coalesce(sum(case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 3
                       when f.home_score = f.away_score then 1 else 0 end), 0)
                      from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'season', jsonb_build_object(
      'played', (select count(*) from public.match_rosters r
                   join public.matches x on x.id = r.match_id
                  where r.player_id = p_player_id and x.season_id = m.season_id
                    and x.status = 'finished' and x.deleted_at is null),
      'goals', (select count(*) from public.match_events e
                  join public.matches x on x.id = e.match_id
                 where e.event_type = 'goal' and e.player_id = p_player_id
                   and not coalesce(e.is_own_goal, false)
                   and x.season_id = m.season_id and x.status = 'finished'
                   and x.deleted_at is null),
      'assists', (select count(*) from public.match_events e
                    join public.matches x on x.id = e.match_id
                   where e.event_type = 'goal' and e.assist_player_id = p_player_id
                     and x.season_id = m.season_id and x.status = 'finished'
                     and x.deleted_at is null)),
    'team_photo', (select med.url from public.match_media med
                    where med.team_id = m.my_team and med.media_type = 'Takım Fotosu'
                    order by med.created_at desc limit 1)
  ) order by m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$$;

revoke all on function public.my_today(uuid) from public, anon;
grant execute on function public.my_today(uuid) to authenticated, service_role;
