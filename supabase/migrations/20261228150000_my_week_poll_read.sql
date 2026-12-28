-- Sana Özel (my_week_matches / my_today) katılım anketini okuyamıyordu:
-- attendance_polls/answers RLS'te politika yok, iki fonksiyon SECURITY INVOKER
-- -> poll hep null. Anket artık yalnız kişinin kendi kaydı için SECURITY
-- DEFINER yardımcıyla okunur. Geri alma: supabase/rollback/20261228150000_my_week_poll_read_rollback.sql

create or replace function public.my_attendance_poll(p_match_id uuid, p_team_id uuid, p_player_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_build_object(
           'id', ap.id,
           'answer', (select aa.status from public.attendance_answers aa
                       where aa.poll_id = ap.id and aa.player_id = p_player_id))
    from public.attendance_polls ap
   where ap.match_id = p_match_id and ap.team_id = p_team_id
     and ap.closed_at is null
     and exists (select 1 from public.players pl
                  where pl.id = p_player_id and pl.auth_uid = auth.uid())
   order by ap.created_at desc limit 1
$$;
revoke all on function public.my_attendance_poll(uuid, uuid, uuid) from public, anon;
grant execute on function public.my_attendance_poll(uuid, uuid, uuid) to authenticated, service_role;

CREATE OR REPLACE FUNCTION public.my_week_matches(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with mine0 as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.status, x.home_score, x.away_score,
           x.home_team_id, x.away_team_id, x.pitch_id, stp.team_id as my_team,
           stp.jersey_number
      from public.matches x
      join public.season_team_players stp
        on stp.player_id = p_player_id
       and stp.season_id = x.season_id
       and stp.team_id in (x.home_team_id, x.away_team_id)
       and coalesce(stp.is_active, true)
     where x.deleted_at is null
       and x.status in ('notStarted', 'live', 'halftime')
       and x.match_date >= (now() at time zone 'Europe/Istanbul')::date
     order by x.id
  ),
  -- Önümüzdeki 7 gün + her turnuvanın sıradaki maçı (uzaktaysa da).
  mine as (
    select z.* from (
      select mine0.*, row_number() over (
               partition by mine0.league_id
               order by mine0.match_date, mine0.match_time nulls last) as rn
        from mine0) z
     where z.match_date <= (now() at time zone 'Europe/Istanbul')::date + 6
        or z.rn = 1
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
    'status', m.status,
    'home_score', m.home_score,
    'away_score', m.away_score,
    'league_id', m.league_id,
    'league_name', l.name,
    'league_logo', l.logo_url,
    'week', m.week,
    'match_time', m.match_time,
    'match_date', m.match_date,
    'pitch', p.name,
    'home', jsonb_build_object('id', ht.id, 'name', ht.name, 'logo_url', ht.logo_url, 'short_name', nullif(trim(ht.short_name), '')),
    'away', jsonb_build_object('id', at.id, 'name', at.name, 'logo_url', at.logo_url, 'short_name', nullif(trim(at.short_name), '')),
    'my_team', m.my_team,
    'my_team_color', mt.first_color,
    'jersey', m.jersey_number,
    'poll', public.my_attendance_poll(m.id, m.my_team, p_player_id),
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
  ) order by m.match_date, m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$function$;

CREATE OR REPLACE FUNCTION public.my_today(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with mine as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.status, x.home_score, x.away_score,
           x.home_team_id, x.away_team_id, x.pitch_id, stp.team_id as my_team,
           stp.jersey_number
      from public.matches x
      join public.season_team_players stp
        on stp.player_id = p_player_id
       and stp.season_id = x.season_id
       and stp.team_id in (x.home_team_id, x.away_team_id)
       and coalesce(stp.is_active, true)
     where x.deleted_at is null
       and x.status in ('notStarted', 'live', 'halftime')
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
    'status', m.status,
    'home_score', m.home_score,
    'away_score', m.away_score,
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
    'poll', public.my_attendance_poll(m.id, m.my_team, p_player_id),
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
$function$;

