-- Puan durumu sıralama kuralı (sezon bazlı, sürüm gerekmeden değişir).
-- seasons.standings_rule: puandan sonra bakılan kriterler, sırayla
--   gd    genel averaj          h2hp  ikili maç puanı (mini tablo)
--   h2hgd ikili averaj          gf    atılan gol
--   w     galibiyet sayısı      ga    az yenilen gol
-- null = varsayılan, sezonun fikstür tipinden: tek devre → gd, h2hp, gf;
-- çift devre → h2hp, h2hgd, gd, gf. Puan hep ilk, takım adı hep son.
-- Değiştiren: admin, kurucu başkan, o sezonda bölgesi olan bölge sorumlusu
-- (set_season_standings_rule). my_week sırası standings_sort'a bağlanır;
-- app_settings.standings_goal_diff_seasons artık sunucuda okunmaz (APK 373
-- uyumu için kalır). Eski sürümler cihazda eski kuralla sıralar.
-- Geri alma: supabase/manual/rollback_20261129160000_standings_rule.sql

alter table public.seasons add column if not exists standings_rule text[];
alter table public.seasons drop constraint if exists seasons_standings_rule_check;
alter table public.seasons add constraint seasons_standings_rule_check
  check (standings_rule is null
         or standings_rule <@ array['gd','h2hp','h2hgd','gf','w','ga']::text[]);

create or replace function public.season_standings_rule(p_season uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select s.standings_rule from public.seasons s where s.id = p_season),
    case when (select s.is_double_round from public.seasons s where s.id = p_season)
         then array['h2hp','h2hgd','gd','gf']::text[]
         else array['gd','h2hp','gf']::text[] end)
$$;

-- Takımları kriterlere göre sıralar (özyinelemeli): ilk kritere göre
-- gruplar, eşit kalan her grubu sonraki kriterlerle sıralar; ikili
-- kriterler o gruptaki takımların kendi aralarındaki maçlardan hesaplanır.
-- Kriter kalmazsa ada göre. Maçlar: grubun bitmiş, eleme dışı maçları.
create or replace function public.standings_sort(p_teams uuid[], p_crits text[], p_group uuid)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_c text;
  v_rest text[];
  v_out uuid[] := '{}';
  r record;
begin
  if coalesce(cardinality(p_teams), 0) <= 1 then
    return coalesce(p_teams, '{}');
  end if;
  if coalesce(cardinality(p_crits), 0) = 0 then
    return array(select t.id from unnest(p_teams) u(id)
                   join public.teams t on t.id = u.id
                  order by lower(t.name), t.id);
  end if;
  v_c := p_crits[1];
  v_rest := p_crits[2:];
  for r in
    with gm as (
      select x.home_team_id as h, x.away_team_id as a,
             coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws
        from public.matches x
       where x.group_id = p_group
         and x.tiebreak is null
         and x.deleted_at is null
         and (x.status = 'finished' or x.is_completed is true)
         and x.status not in ('cancelled', 'postponed')
    ),
    v as (
      select u.id,
        case v_c
          when 'p' then (select coalesce(sum(case
                  when (g.h = u.id and g.hs > g.aws) or (g.a = u.id and g.aws > g.hs) then 3
                  when g.hs = g.aws then 1 else 0 end), 0)
                from gm g where u.id in (g.h, g.a))
          when 'h2hp' then (select coalesce(sum(case
                  when (g.h = u.id and g.hs > g.aws) or (g.a = u.id and g.aws > g.hs) then 3
                  when g.hs = g.aws then 1 else 0 end), 0)
                from gm g where u.id in (g.h, g.a)
                  and g.h = any(p_teams) and g.a = any(p_teams))
          when 'h2hgd' then (select coalesce(sum(case when g.h = u.id
                  then g.hs - g.aws else g.aws - g.hs end), 0)
                from gm g where u.id in (g.h, g.a)
                  and g.h = any(p_teams) and g.a = any(p_teams))
          when 'gd' then (select coalesce(sum(case when g.h = u.id
                  then g.hs - g.aws else g.aws - g.hs end), 0)
                from gm g where u.id in (g.h, g.a))
          when 'gf' then (select coalesce(sum(case when g.h = u.id
                  then g.hs else g.aws end), 0)
                from gm g where u.id in (g.h, g.a))
          when 'w' then (select count(*)
                from gm g where (g.h = u.id and g.hs > g.aws) or (g.a = u.id and g.aws > g.hs))
          when 'ga' then -(select coalesce(sum(case when g.h = u.id
                  then g.aws else g.hs end), 0)
                from gm g where u.id in (g.h, g.a))
          else 0
        end::bigint as val
      from unnest(p_teams) u(id)
    )
    select v.val, array_agg(v.id) as ids from v group by v.val order by v.val desc
  loop
    v_out := v_out || public.standings_sort(r.ids, v_rest, p_group);
  end loop;
  return v_out;
end;
$$;

create or replace function public.set_season_standings_rule(p_season uuid, p_rule text[])
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not (public.owns_season(p_season) or exists (
            select 1 from public.region_owners ro
              join public.season_regions r on r.id = ro.region_id
             where r.season_id = p_season and ro.user_id = auth.uid())) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if p_rule is not null and (
       not (p_rule <@ array['gd','h2hp','h2hgd','gf','w','ga']::text[])
       or cardinality(p_rule) <> (select count(distinct x) from unnest(p_rule) x)) then
    raise exception 'Geçersiz sıralama kuralı.' using errcode = '22023';
  end if;
  update public.seasons set standings_rule = p_rule where id = p_season;
  return public.season_standings_rule(p_season);
end;
$$;

revoke all on function public.standings_sort(uuid[], text[], uuid) from public, anon, authenticated;
revoke all on function public.set_season_standings_rule(uuid, text[]) from public, anon;
grant execute on function public.set_season_standings_rule(uuid, text[]) to authenticated;
grant execute on function public.season_standings_rule(uuid) to anon, authenticated;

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
       and x.match_date >= current_date - coalesce((select (s.value #>> '{}')::int from public.app_settings s where s.key = 'my_week_days'), 7)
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
