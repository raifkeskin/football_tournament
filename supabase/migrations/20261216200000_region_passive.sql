-- Pasif bölge: season_regions.is_active = false olan bölge; bölgesi, grupları,
-- maçları (olaylar, kadrolar vb. rls_visible_match_ids ile), takım kayıtları,
-- oyuncu kayıtları, haberleri, anketleri ve kuraları admin ve turnuva sahibi
-- dışında kimseye görünmez. Tüm sürümlere sunucudan yansır.
-- Turnuvanın Enleri (tournament_records) isteğe bağlı p_region_id alır.
begin;

alter table public.season_regions
  add column if not exists is_active boolean not null default true;

-- Gizlenecek bölgeler (admin ve turnuva sahibi için boş).
create or replace function public.passive_region_ids()
 returns setof uuid language sql stable security definer set search_path to ''
as $$
  select r.id from public.season_regions r
   where r.is_active = false
     and not public.is_admin()
     and r.season_id not in (select public.rls_owned_season_ids())
$$;

create or replace function public.passive_group_ids()
 returns setof uuid language sql stable security definer set search_path to ''
as $$
  select g.id from public.groups g
   where g.region_id in (select public.passive_region_ids())
$$;

-- (sezon, takım) çiftleri: pasif gruptaki takımlar.
create or replace function public.passive_team_pairs()
 returns table(season_id uuid, team_id uuid) language sql stable security definer set search_path to ''
as $$
  select st.season_id, st.team_id from public.season_teams st
   where st.group_id in (select public.passive_group_ids())
$$;

grant execute on function public.passive_region_ids() to anon, authenticated;
grant execute on function public.passive_group_ids() to anon, authenticated;
grant execute on function public.passive_team_pairs() to anon, authenticated;

drop policy if exists region_passive_hide on public.season_regions;
create policy region_passive_hide on public.season_regions as restrictive for select
  using (id not in (select public.passive_region_ids()));

drop policy if exists region_passive_hide on public.groups;
create policy region_passive_hide on public.groups as restrictive for select
  using (region_id is null or region_id not in (select public.passive_region_ids()));

drop policy if exists region_passive_hide on public.matches;
create policy region_passive_hide on public.matches as restrictive for select
  using (group_id is null or group_id not in (select public.passive_group_ids()));

drop policy if exists region_passive_hide on public.news;
create policy region_passive_hide on public.news as restrictive for select
  using (region_id is null or region_id not in (select public.passive_region_ids()));

drop policy if exists region_passive_hide on public.season_teams;
create policy region_passive_hide on public.season_teams as restrictive for select
  using (group_id is null or group_id not in (select public.passive_group_ids()));

drop policy if exists region_passive_hide on public.season_team_players;
create policy region_passive_hide on public.season_team_players as restrictive for select
  using ((season_id, team_id) not in (select p.season_id, p.team_id from public.passive_team_pairs() p));

drop policy if exists region_passive_hide on public.player_season_stats;
create policy region_passive_hide on public.player_season_stats as restrictive for select
  using ((season_id, player_id) not in (
    select stp.season_id, stp.player_id from public.season_team_players stp
      join public.passive_team_pairs() p on p.season_id = stp.season_id and p.team_id = stp.team_id));

drop policy if exists region_passive_hide on public.season_award_polls;
create policy region_passive_hide on public.season_award_polls as restrictive for select
  using (region_id is null or region_id not in (select public.passive_region_ids()));

drop policy if exists region_passive_hide on public.live_draws;
create policy region_passive_hide on public.live_draws as restrictive for select
  using (group_id is null or group_id not in (select public.passive_group_ids()));

drop policy if exists region_passive_hide on public.cup_brackets;
create policy region_passive_hide on public.cup_brackets as restrictive for select
  using (group_id is null or group_id not in (select public.passive_group_ids()));

-- Maç kümesi (olaylar, kadrolar, medya, klipler bunu kullanır).
create or replace function public.rls_visible_match_ids()
 returns setof uuid language sql stable security definer set search_path to ''
as $function$
  select m.id from public.matches m
    left join public.seasons s on s.id = m.season_id
   where m.deleted_at is null
     and (coalesce(m.league_id, s.league_id) is null
          or coalesce(m.league_id, s.league_id)
             in (select public.rls_visible_league_ids()))
     and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
$function$;

drop function if exists public.tournament_records(uuid);
CREATE OR REPLACE FUNCTION public.tournament_records(p_season_id uuid, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league uuid;
  v jsonb;
begin
  select league_id into v_league from public.seasons where id = p_season_id and deleted_at is null;
  if v_league is null or not public.week_goals_on() or not public.can_view_league(v_league) then
    return null;
  end if;

  with ms as (
    select m.* from public.matches m
     left join public.groups g on g.id = m.group_id
     where m.season_id = p_season_id and m.deleted_at is null
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
       and (p_region_id is null or g.region_id = p_region_id)
  ), st_all as (
    select distinct st.team_id from public.season_teams st
      left join public.groups g on g.id = st.group_id
     where st.season_id = p_season_id
       and (st.group_id is null or st.group_id not in (select public.passive_group_ids()))
       and (p_region_id is null or g.region_id = p_region_id)
  ), fin as (select * from ms where status = 'finished'),
  ev as (
    select e.*, m.home_team_id, m.away_team_id
      from public.match_events e join fin m on m.id = e.match_id
  ), roster as (
    select distinct stp.player_id, stp.team_id from public.season_team_players stp
     where stp.season_id = p_season_id and stp.is_active is not false
       and stp.team_id in (select team_id from st_all)
  ), pl as (
    select p.id, btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as name,
           p.photo_url, p.birth_date
      from public.players p where p.id in (select player_id from roster)
  ), cur_team as (
    select distinct on (r.player_id) r.player_id, t.id as team_id, t.name, t.logo_url
      from roster r join public.teams t on t.id = r.team_id
     order by r.player_id
  ), board as (
    select kind, player_id, n from (
      select 'goals' as kind, e.player_id, count(*) as n from ev e
       where e.event_type = 'goal' and not e.is_own_goal and e.player_id is not null group by 2
      union all
      select 'assists', e.assist_player_id, count(*) from ev e
       where e.event_type = 'goal' and e.assist_player_id is not null group by 2
      union all
      select 'motm', e.player_id, count(*) from ev e
       where e.event_type = 'man_of_the_match' and e.player_id is not null group by 2
    ) b
  ), board_ranked as (
    select b.kind, b.n, pl.id, pl.name, pl.photo_url, ct.name as team, ct.logo_url as team_logo,
           row_number() over (partition by b.kind order by b.n desc, pl.name) as rn
      from board b join pl on pl.id = b.player_id left join cur_team ct on ct.player_id = pl.id
  ), teams_stats as (
    select t.id, t.name, t.logo_url,
           count(m.id) as played,
           coalesce(sum(case when m.home_team_id = t.id then m.home_score else m.away_score end), 0) as gf,
           coalesce(sum(case when m.home_team_id = t.id then m.away_score else m.home_score end), 0) as ga,
           (select count(*) from ev e where e.team_id = t.id and e.event_type = 'yellow_card') as yc,
           (select count(*) from ev e where e.team_id = t.id and e.event_type = 'red_card') as rc
      from public.teams t
      join st_all st on st.team_id = t.id
      left join fin m on t.id in (m.home_team_id, m.away_team_id)
     group by t.id, t.name, t.logo_url
  ), hattricks as (
    select e.player_id, e.match_id, count(*) as n from ev e
     where e.event_type = 'goal' and not e.is_own_goal and e.player_id is not null
     group by 1, 2 having count(*) >= 3
  )
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'teams', (select count(*) from teams_stats),
      'players', (select count(*) from pl),
      'played', (select count(*) from fin),
      'total', (select count(*) from ms),
      'goals', (select coalesce(sum(home_score + away_score), 0) from fin),
      'clips', (select count(*) from public.match_highlights h join fin m on m.id = h.match_id
                 where h.kind = 'goal' and h.status = 'approved'),
      'streams', (select count(distinct mm.match_id) from public.match_media mm join ms m on m.id = mm.match_id
                   where mm.media_type = 'Maç Yayın Linki'),
      'photos', (select count(*) from public.match_media mm join ms m on m.id = mm.match_id
                  where mm.media_type in ('Önemli An', 'Takım Fotosu')),
      'cards', (select count(*) from ev where event_type in ('yellow_card', 'red_card')),
      'avg_age', (select round(avg(extract(year from age(birth_date))))::int from pl where birth_date is not null),
      'oldest', (select max(extract(year from age(birth_date)))::int from pl where birth_date is not null)),
    'next_match', (select jsonb_build_object('date', m.match_date, 'time', m.match_time)
                     from ms m where m.status = 'notStarted' and m.match_date is not null
                       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date
                     order by m.match_date, m.match_time limit 1),
    'boards', (select coalesce(jsonb_object_agg(kind, rows), '{}'::jsonb) from (
       select kind, jsonb_agg(jsonb_build_object('id', id, 'name', name, 'photo', photo_url,
                'team', team, 'team_logo', team_logo, 'n', n) order by rn) as rows
         from board_ranked where rn <= 10 group by kind) z),
    'teams', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'logo', logo_url,
                'played', played, 'gf', gf, 'ga', ga, 'yc', yc, 'rc', rc)), '[]'::jsonb) from teams_stats),
    'biggest', (select jsonb_build_object('match_id', m.id, 'home', th.name, 'away', ta.name,
                  'hs', m.home_score, 'as', m.away_score)
                  from fin m join public.teams th on th.id = m.home_team_id
                  join public.teams ta on ta.id = m.away_team_id
                 order by abs(m.home_score - m.away_score) desc, m.home_score + m.away_score desc limit 1),
    'most_goals', (select jsonb_build_object('match_id', m.id, 'home', th.name, 'away', ta.name,
                  'hs', m.home_score, 'as', m.away_score)
                  from fin m join public.teams th on th.id = m.home_team_id
                  join public.teams ta on ta.id = m.away_team_id
                 order by m.home_score + m.away_score desc, m.match_date limit 1),
    'fastest', (select jsonb_build_object('minute', e.minute, 'name', pl.name, 'match_id', e.match_id)
                  from ev e join pl on pl.id = e.player_id
                 where e.event_type = 'goal' and not e.is_own_goal and e.minute is not null
                 order by e.minute, e.created_at limit 1),
    'hattricks', (select coalesce(jsonb_agg(jsonb_build_object('id', pl.id, 'name', pl.name, 'n', h.n,
                    'match_id', h.match_id) order by h.n desc, pl.name), '[]'::jsonb)
                    from hattricks h join pl on pl.id = h.player_id),
    'oldest_scorer', (select jsonb_build_object('id', pl.id, 'name', pl.name,
                        'age', extract(year from age(pl.birth_date))::int)
                        from pl where pl.birth_date is not null
                          and pl.id in (select player_id from ev where event_type = 'goal' and not is_own_goal)
                        order by pl.birth_date limit 1)
  ) into v;
  return v;
end;
$function$;

grant execute on function public.tournament_records(uuid, uuid) to anon, authenticated;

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
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
       and m.status = 'finished'
       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date - 7
       and h.kind = 'goal' and h.status = 'approved'
       and coalesce(h.story_url, '') <> ''
     limit 120
  ) x
$function$;

CREATE OR REPLACE FUNCTION public.season_goal_search(p_season_id uuid, p_q text DEFAULT ''::text, p_week integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q text := public.norm_person_name(coalesce(p_q, ''));
begin
  if not public.is_admin() then raise exception 'Yetkiniz yok.'; end if;
  return coalesce((
    select jsonb_agg(r order by (r ->> 'week')::int, (r ->> 'minute')::int)
    from (
      select jsonb_build_object(
               'event_id', e.id, 'match_id', m.id, 'week', m.week, 'minute', e.minute,
               'player', jsonb_build_object('id', p.id, 'name', trim(p.name || ' ' || coalesce(p.surname, '')), 'photo', coalesce(p.photo_url, '')),
               'team', jsonb_build_object('id', t.id, 'name', t.name, 'logo', coalesce(t.logo_url, '')),
               'match', jsonb_build_object('id', m.id, 'hs', m.home_score, 'as', m.away_score,
                          'home', (select jsonb_build_object('id', h.id, 'name', h.name) from public.teams h where h.id = m.home_team_id),
                          'away', (select jsonb_build_object('id', w.id, 'name', w.name) from public.teams w where w.id = m.away_team_id)),
               'instagram_url', (select (a.x ->> 'instagram_url')
                                 from public.news n
                                 cross join lateral jsonb_array_elements(coalesce(n.auto_data -> 'awards', '[]'::jsonb)) a(x)
                                 where n.season_id = p_season_id and n.auto_kind = 'week_awards'
                                   and a.x ->> 'kind' = 'goal'
                                   and a.x #>> '{player,id}' = p.id::text
                                   and a.x #>> '{match,id}' = m.id::text
                                 limit 1)
             ) as r
      from public.match_events e
      join public.matches m on m.id = e.match_id
      join public.players p on p.id = e.player_id
      join public.teams t on t.id = e.team_id
      where e.event_type = 'goal' and coalesce(e.is_own_goal, false) = false
        and m.season_id = p_season_id and m.deleted_at is null
        and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
        and (p_week is null or m.week = p_week)
        and (q = '' or public.norm_person_name(p.name || ' ' || coalesce(p.surname, '')) like '%' || q || '%'
             or public.norm_person_name(t.name) like '%' || q || '%')
      limit 60
    ) s
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.week_award_pool(p_season_id uuid, p_region_id uuid, p_week integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not (public.is_admin() or public.owns_news(p_season_id, p_region_id)) then
    raise exception 'Bu turnuvada bülten hazırlama yetkiniz yok.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'player_id', x.player_id, 'team_id', x.team_id, 'match_id', mt.id,
             'line', coalesce(
               case when x.starter then public._formation_line(
                 case when x.home then mt.home_formation else mt.away_formation end,
                 mr.pos_x::int) end,
               case when x.starter and mr.pos_x = 0 then 0 end,
               x.line),
             'starter', x.starter, 'mins', x.mins,
             'goals', x.goals, 'assists', x.assists, 'yellows', x.yellows,
             'reds', x.reds, 'conceded', x.conceded, 'rating', x.rating,
             'number', mr.jersey_number)
           order by x.rating desc, x.goals desc)
      from public.matches mt
      left join public.groups g on g.id = mt.group_id
      cross join lateral public.match_player_ratings(mt.id, true) x
      left join public.match_rosters mr
             on mr.match_id = mt.id and mr.player_id = x.player_id
     where mt.season_id = p_season_id
       and mt.week = p_week
       and mt.status = 'finished'
       and mt.deleted_at is null
       and (mt.group_id is null or mt.group_id not in (select public.passive_group_ids()))
       and (p_region_id is null or g.region_id = p_region_id)
  ), '[]'::jsonb);
end;
$function$;

commit;
