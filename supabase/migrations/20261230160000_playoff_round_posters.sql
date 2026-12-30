-- Afişlerde hafta yerine Play-Off turu (2026-12-30): "Bu hafta sen"
-- kartının iki sorgusu maçın kupa ve tur adını da döndürür (my_today:
-- cup_name / cup_round; my_week: match.cup_name / match.cup_round).
-- Yalnız yeni alan; eski sürümler alanı okumaz.
--
-- Play-Off (kupa) adı en çok 24 karakter: afişlerde yazı taşmasın.
-- Geri alma: rollback/20261230160000_playoff_round_posters_geri_al.sql

CREATE OR REPLACE FUNCTION public.my_today(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with mine as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.status, x.home_score, x.away_score, x.cup_name, x.cup_round,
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
    'cup_name', nullif(trim(m.cup_name), ''),
    'cup_round', nullif(trim(m.cup_round), ''),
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
                      and exists (select 1 from public.matches mx
                                   where mx.id = med.match_id and mx.league_id = m.league_id)
                    order by med.created_at desc limit 1)
  ) order by m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$function$;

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
    select r.match_id, r.team_id, r.is_starting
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
           x.home_score, x.away_score, x.group_id, x.tiebreak,
           x.cup_name, x.cup_round
      from public.matches x
     where x.league_id = p_league_id
       and x.status = 'finished'
       and x.deleted_at is null
       and x.match_date >= current_date - coalesce((select (s.value #>> '{}')::int from public.app_settings s where s.key = 'my_week_days'), 7)
       and (x.id in (select ro.match_id from ro)
            or x.id in (select ev.match_id from ev)
            or x.id in (select k.match_id from public.key_moments k
                         where k.player_id = p_player_id
                           and k.moment_type = 'save'
                           and k.status = 'approved'
                           and exists (select 1 from public.players p
                                        where p.id = p_player_id
                                          and lower(trim(coalesce(p.main_position, ''))) in ('gk', 'kaleci'))))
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
    select x.id, x.home_team_id, x.away_team_id, x.home_score, x.away_score, ro.team_id,
           ro.is_starting, x.abandon_decision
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
  -- (lib/features/team/utils/standings.dart, standings_sort). Eleme
  -- maçında sıra yok.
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
  -- Sezonun sıralama kuralı (season_standings_rule): puan, sonra sezonda
  -- seçilen kriterler, en son ad; ikili kriterler eşit kalan takımların
  -- kendi aralarındaki maçlardan (mini tablo).
  rk as (
    select array_position(
             public.standings_sort(
               array(select gt.tid from gt),
               array['p'] || public.season_standings_rule((select m.season_id from m)),
               (select m.group_id from m)),
             (select me.tid from me)) as pos
     where (select m.tiebreak from m) is null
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
      -- Onaylı kurtarış anları: o dakikada kalede olan kaleciye yazılır
      -- (save_keeper; anı şutu çekene bağlıysa rakip kaleci).
      'saves', (select count(*) from public.key_moments k
                  join public.matches x on x.id = k.match_id
                 where (k.match_id in (select ro.match_id from ro)
                        or k.player_id = p_player_id)
                   and k.moment_type = 'save'
                   and k.status = 'approved'
                   and x.season_id = (select m.season_id from m)
                   and x.status = 'finished'
                   and x.deleted_at is null
                   and public.save_keeper(k.match_id, k.player_id, k.minute) = p_player_id),
      -- Kaleci olarak başlayıp takımının gol yemediği maçlar (hükmen hariç).
      'clean_sheets', (select count(*) from sm
                        where sm.is_starting is true
                          and coalesce(sm.abandon_decision, '') not in ('hukmen', 'cift_hukmen')
                          and (case when sm.team_id = sm.home_team_id then sm.away_score
                                    else sm.home_score end) = 0
                          and public.match_keeper_at(sm.id, sm.team_id, null) = p_player_id),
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
    -- Kaleci mi (ana mevki ya da bu sezon esamede kaleci olarak başladığı
    -- maç var): kartta kurtarışlar gol gibi öne çıkar.
    'keeper', exists (select 1 from public.players p
                       where p.id = p_player_id
                         and lower(trim(coalesce(p.main_position, ''))) in ('gk', 'kaleci'))
              or exists (select 1 from sm
                          where sm.is_starting is true
                            and public.match_keeper_at(sm.id, sm.team_id, null) = p_player_id),
    -- Bu maçtaki onaylı kurtarış anları (video ile).
    'saves', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', k.id, 'minute', k.minute, 'added_minute', k.added_minute,
               'video_id', k.video_id, 'start_sec', k.start_sec,
               'end_sec', k.end_sec, 'clip_url', k.clip_url,
               'story_url', k.story_url) order by k.minute nulls last)
        from public.key_moments k
       where k.match_id = (select m.id from m)
         and k.moment_type = 'save'
         and k.status = 'approved'
         and public.save_keeper(k.match_id, k.player_id, k.minute) = p_player_id), '[]'::jsonb),
    'starred', coalesce((
      select jsonb_agg(s.media_id)
        from public.player_photo_stars s
       where s.player_id = p_player_id
         and s.media_id in (select med.id from med)), '[]'::jsonb)
  ) end;
$function$;

-- Play-Off adı uzunluğu (yeni kayıt ve ad değişikliği; mevcut adlar ≤ 18).
create or replace function public.playoff_brackets_name_len()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if char_length(trim(coalesce(new.name, ''))) > 24 then
    raise exception 'Play-Off adı en çok 24 karakter olabilir.';
  end if;
  return new;
end;
$$;

drop trigger if exists playoff_brackets_name_len on public.playoff_brackets;
create trigger playoff_brackets_name_len
  before insert or update of name on public.playoff_brackets
  for each row execute function public.playoff_brackets_name_len();
