-- Takım kısa adı (teams.short_name) my_week ve my_week_matches çıktısında:
-- "Bu hafta sen" satırlarında uzun adın yerine (varsa). Eski istemciler
-- yeni alanı yok sayar.

CREATE OR REPLACE FUNCTION public.my_week(p_league_id uuid, p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with ev as (
    select e.id, e.match_id, e.player_id, e.assist_player_id, e.minute,
           e.added_minute, e.is_own_goal
      from public.match_events e
     where e.event_type = 'goal'
       and (e.player_id = p_player_id or e.assist_player_id = p_player_id)
       -- kendi kalesine attığı gol sayılmaz
       and not (e.is_own_goal is true and e.player_id = p_player_id)
  ),
  ro as (
    select r.match_id, r.team_id
      from public.match_rosters r
     where r.player_id = p_player_id
  ),
  -- Futbolcunun sarı/kırmızı kartları.
  cd as (
    select e.match_id, e.event_type, e.minute, e.added_minute
      from public.match_events e
     where e.player_id = p_player_id
       and e.event_type in ('yellow_card', 'red_card')
  ),
  -- Son 7 günde bu turnuvada oynadığı en son bitmiş maç.
  m as (
    select x.id, x.week, x.season_id, x.home_team_id, x.away_team_id,
           x.home_score, x.away_score, x.group_id, x.tiebreak
      from public.matches x
     where x.league_id = p_league_id
       and x.status = 'finished'
       and x.deleted_at is null
       and x.match_date >= current_date - 7
       and (x.id in (select ro.match_id from ro)
            or x.id in (select ev.match_id from ev))
     order by x.match_date desc
     limit 1
  ),
  here as (select ev.* from ev where ev.match_id = (select m.id from m)),
  med as (
    select x.id, x.url, x.media_type, x.team_id, x.created_at
      from public.match_media x
     where x.match_id = (select m.id from m)
       and x.media_type in ('Önemli An', 'Takım Fotosu')
     order by x.created_at
     limit 24
  ),
  me as (
    select (select ro.team_id from ro where ro.match_id = (select m.id from m) limit 1) as tid
  ),
  -- Sezon toplamları: oynadığı bitmiş maçlar, galibiyetler, gol ve asist.
  sm as (
    select x.id, x.home_team_id, x.away_team_id, x.home_score, x.away_score, ro.team_id
      from public.matches x
      join ro on ro.match_id = x.id
     where x.season_id = (select m.season_id from m)
       and x.status = 'finished'
       and x.deleted_at is null
  ),
  sev as (
    select ev.player_id
      from ev
      join public.matches x on x.id = ev.match_id
     where x.season_id = (select m.season_id from m)
       and x.status = 'finished'
       and x.deleted_at is null
  ),
  scd as (
    select cd.event_type
      from cd
      join public.matches x on x.id = cd.match_id
     where x.season_id = (select m.season_id from m)
       and x.status = 'finished'
       and x.deleted_at is null
  ),
  -- Süren onaylı ceza (ana sayfadaki Cezalılar ile aynı kural) ve
  -- futbolcunun turnuvadaki aktif takımının sıradaki maçı.
  pen as (
    select coalesce(sum(greatest(coalesce(p.remaining_matches, p.match_count), 0)), 0) as left_n
      from public.player_penalties p
     where p.season_id = (select m.season_id from m)
       and p.player_id = p_player_id
       and p.status = 'approved'
       and p.is_active is true
  ),
  nx as (
    select n.week, th.name as home, ta.name as away
      from public.matches n
      left join public.teams th on th.id = n.home_team_id
      left join public.teams ta on ta.id = n.away_team_id
     where n.season_id = (select m.season_id from m)
       and n.deleted_at is null
       and n.status = 'notStarted'
       and coalesce(
             (select st.team_id from public.season_team_players st
               where st.season_id = (select m.season_id from m)
                 and st.player_id = p_player_id
                 and st.is_active is true
               limit 1),
             (select me.tid from me)) in (n.home_team_id, n.away_team_id)
     order by n.match_date nulls last, n.match_time nulls last
     limit 1
  ),
  -- Grup sırası: uygulamadaki puan tablosuyla aynı kural
  -- (lib/features/team/utils/standings.dart): puan, ikili averaj (puan,
  -- gol farkı), genel averaj, atılan gol, ad. Eleme maçında sıra yok.
  gm as (
    select x.id, x.home_team_id, x.away_team_id, x.home_score, x.away_score,
           ((x.status = 'finished' or x.is_completed is true)
             and x.status not in ('cancelled', 'postponed')) as done
      from public.matches x
     where x.group_id = (select m.group_id from m)
       and (select m.tiebreak from m) is null
       and x.tiebreak is null
       and x.deleted_at is null
  ),
  gt as (
    select gm.home_team_id as tid from gm where gm.home_team_id is not null
    union
    select gm.away_team_id from gm where gm.away_team_id is not null
    union
    select st.team_id from public.season_teams st
     where st.group_id = (select m.group_id from m)
       and (select m.tiebreak from m) is null
  ),
  tb as (
    select gt.tid, lower(coalesce(t.name, '')) as name,
           coalesce(sum(case
             when f.id is null then 0
             when (f.home_team_id = gt.tid and f.home_score > f.away_score)
               or (f.away_team_id = gt.tid and f.away_score > f.home_score) then 3
             when f.home_score = f.away_score then 1
             else 0 end), 0) as pts,
           coalesce(sum(case when f.home_team_id = gt.tid then f.home_score
                             else f.away_score end), 0) as gf,
           coalesce(sum(case when f.home_team_id = gt.tid then f.away_score
                             else f.home_score end), 0) as ga
      from gt
      left join public.teams t on t.id = gt.tid
      left join gm f on f.done and gt.tid in (f.home_team_id, f.away_team_id)
     group by gt.tid, t.name
  ),
  rk as (
    select 1 + count(*) filter (where
             y.pts > i.pts
             or (y.pts = i.pts and (
               h.yp > h.ip
               or (h.yp = h.ip and (
                 h.gd > 0
                 or (h.gd = 0 and (
                   y.gf - y.ga > i.gf - i.ga
                   or (y.gf - y.ga = i.gf - i.ga and (
                     y.gf > i.gf
                     or (y.gf = i.gf and y.name < i.name)))))))))) as pos
      from tb i
      left join tb y on y.tid <> i.tid
      left join lateral (
        select coalesce(sum(case
                 when (f.home_team_id = y.tid and f.home_score > f.away_score)
                   or (f.away_team_id = y.tid and f.away_score > f.home_score) then 3
                 when f.home_score = f.away_score then 1 else 0 end), 0) as yp,
               coalesce(sum(case
                 when (f.home_team_id = i.tid and f.home_score > f.away_score)
                   or (f.away_team_id = i.tid and f.away_score > f.home_score) then 3
                 when f.home_score = f.away_score then 1 else 0 end), 0) as ip,
               coalesce(sum(case when f.home_team_id = y.tid
                                 then f.home_score - f.away_score
                                 else f.away_score - f.home_score end), 0) as gd
          from gm f
         where f.done
           and ((f.home_team_id = y.tid and f.away_team_id = i.tid)
             or (f.home_team_id = i.tid and f.away_team_id = y.tid))
      ) h on true
     where i.tid = (select me.tid from me)
  )
  select case when not exists (select 1 from m) then null else jsonb_build_object(
    'match', (select to_jsonb(m) from m),
    'my_team', (select me.tid from me),
    'season', jsonb_build_object(
      'played', (select count(*) from sm),
      'wins', (select count(*) from sm
                where (sm.team_id = sm.home_team_id and sm.home_score > sm.away_score)
                   or (sm.team_id = sm.away_team_id and sm.away_score > sm.home_score)),
      'goals', (select count(*) from sev where sev.player_id = p_player_id),
      'assists', (select count(*) from sev where sev.player_id is distinct from p_player_id),
      'yellows', (select count(*) from scd where scd.event_type = 'yellow_card'),
      'reds', (select count(*) from scd where scd.event_type = 'red_card'),
      'rank', (select rk.pos from rk),
      'groups', (select count(distinct x.group_id) from public.matches x
                  where x.season_id = (select m.season_id from m)
                    and x.group_id is not null and x.deleted_at is null)),
    'events', coalesce((select jsonb_agg(to_jsonb(here)) from here), '[]'::jsonb),
    'cards', coalesce((
      select jsonb_agg(jsonb_build_object('type', cd.event_type,
               'minute', cd.minute, 'added_minute', cd.added_minute))
        from cd where cd.match_id = (select m.id from m)), '[]'::jsonb),
    'ban', (select case when pen.left_n > 0 then jsonb_build_object(
              'left', pen.left_n,
              'next', (select to_jsonb(nx) from nx)) end
              from pen),
    'teams', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'logo_url', t.logo_url, 'short_name', nullif(trim(t.short_name), '')))
        from public.teams t
       where t.id in ((select m.home_team_id from m), (select m.away_team_id from m))), '[]'::jsonb),
    'clips', coalesce((
      select jsonb_agg(jsonb_build_object(
               'match_event_id', h.match_event_id, 'video_id', h.video_id,
               'start_sec', h.start_sec, 'end_sec', h.end_sec,
               'clip_url', h.clip_url, 'story_url', h.story_url))
        from public.match_highlights h
       where h.match_id = (select m.id from m)
         and h.status = 'approved'
         and h.match_event_id in (select here.id from here)), '[]'::jsonb),
    'media', coalesce((
      select jsonb_agg(jsonb_build_object('id', med.id, 'url', med.url,
               'media_type', med.media_type, 'team_id', med.team_id)
               order by med.created_at)
        from med), '[]'::jsonb),
    -- Maçtaki tüm fotoğraf sayısı (kart ilk 5'i + "+N" gösterir; tamamı
    -- dokununca ayrıca okunur).
    'media_total', (
      select count(*)
        from public.match_media x
       where x.match_id = (select m.id from m)
         and x.media_type in ('Önemli An', 'Takım Fotosu')
         and coalesce(trim(x.url), '') <> ''),
    'news', coalesce((
      select jsonb_agg(jsonb_build_object('auto_data', n.auto_data))
        from public.news n
       where n.season_id = (select m.season_id from m)
         and n.auto_kind = 'week_awards'
         and n.week = (select m.week from m)
         and n.is_published), '[]'::jsonb),
    'starred', coalesce((
      select jsonb_agg(s.media_id)
        from public.player_photo_stars s
       where s.player_id = p_player_id
         and s.media_id in (select med.id from med)), '[]'::jsonb)
  ) end;
$function$;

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
  ) order by m.match_date, m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$function$;
