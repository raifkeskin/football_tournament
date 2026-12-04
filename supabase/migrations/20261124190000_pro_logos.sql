-- Profesyonel ligler takım amblemi: pro_standings.logo (football-data crest,
-- API-Football logo; hesaplanan tabloda API takım numarasından). Maçlarda
-- uygulama amblemi takım numarasından kurar. Kapı pro_logos_enabled
-- (kapalı; admin görür) — şikâyette sürümsüz kapatılır.

alter table public.pro_standings add column if not exists logo text;

insert into public.app_settings (key, value) values ('pro_logos_enabled', 'false'::jsonb)
on conflict (key) do nothing;

CREATE OR REPLACE FUNCTION public.pro_standings_store(p_league integer, p_json jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_table jsonb;
begin
  select s -> 'table' into v_table
    from jsonb_array_elements(coalesce(p_json -> 'standings', '[]'::jsonb)) s
   where s ->> 'type' = 'TOTAL'
   limit 1;
  if v_table is null or jsonb_array_length(v_table) = 0 then
    return;
  end if;
  delete from public.pro_standings where league_id = p_league;
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw,
    lost, gf, ga, gd, points, form, c1, c2, logo, updated_at)
  select p_league,
         (x #>> '{team,id}')::int,
         (x ->> 'position')::int,
         coalesce(x #>> '{team,name}', ''),
         coalesce(nullif(x #>> '{team,shortName}', ''), x #>> '{team,name}', ''),
         coalesce((x ->> 'playedGames')::int, 0),
         coalesce((x ->> 'won')::int, 0),
         coalesce((x ->> 'draw')::int, 0),
         coalesce((x ->> 'lost')::int, 0),
         coalesce((x ->> 'goalsFor')::int, 0),
         coalesce((x ->> 'goalsAgainst')::int, 0),
         coalesce((x ->> 'goalDifference')::int, 0),
         coalesce((x ->> 'points')::int, 0),
         nullif(x ->> 'form', ''),
         c.c1, c.c2,
         nullif(x #>> '{team,crest}', ''),
         now()
    from jsonb_array_elements(v_table) x
    cross join lateral public.pro_standing_colors(x #>> '{team,name}', x #>> '{team,shortName}') c
   where x #>> '{team,id}' is not null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pro_standings_store_af(p_league integer, p_json jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_table jsonb := p_json #> '{response,0,league,standings,0}';
begin
  if v_table is null or jsonb_typeof(v_table) <> 'array' or jsonb_array_length(v_table) = 0 then
    return;
  end if;
  delete from public.pro_standings where league_id = p_league;
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw,
    lost, gf, ga, gd, points, form, c1, c2, logo, updated_at)
  select p_league,
         (x #>> '{team,id}')::int,
         (x ->> 'rank')::int,
         coalesce(x #>> '{team,name}', ''),
         coalesce(x #>> '{team,name}', ''),
         coalesce((x #>> '{all,played}')::int, 0),
         coalesce((x #>> '{all,win}')::int, 0),
         coalesce((x #>> '{all,draw}')::int, 0),
         coalesce((x #>> '{all,lose}')::int, 0),
         coalesce((x #>> '{all,goals,for}')::int, 0),
         coalesce((x #>> '{all,goals,against}')::int, 0),
         coalesce((x ->> 'goalsDiff')::int, 0),
         coalesce((x ->> 'points')::int, 0),
         nullif(array_to_string(regexp_split_to_array(coalesce(x ->> 'form', ''), ''), ','), ''),
         c.c1, c.c2, nullif(x #>> '{team,logo}', ''), now()
    from jsonb_array_elements(v_table) x
    left join public.pro_team_colors c on c.team_id = (x #>> '{team,id}')::int
   where x #>> '{team,id}' is not null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pro_standings_calc(p_league integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_until timestamptz;
begin
  -- Numarası bilinmeyen başlangıç takımı: ligin maçlarında adından bulunur.
  update public.pro_standings_base b
     set team_id = t.id
    from (select distinct on (k) k, id from (
            select public.pro_name_key(home_name) k, home_id id, kickoff from public.pro_matches where league_id = p_league
            union all
            select public.pro_name_key(away_name), away_id, kickoff from public.pro_matches where league_id = p_league) z
          order by k, kickoff desc) t
   where b.league_id = p_league and b.team_id is null
     and t.k = public.pro_name_key(b.team_name);

  select max(base_until) into v_until from public.pro_standings_base where league_id = p_league;

  delete from public.pro_standings where league_id = p_league;
  with m as (
    select * from public.pro_matches
     where league_id = p_league
       and status in ('FT', 'AET', 'PEN')
       and home_goals is not null and away_goals is not null
       and (case when v_until is null
                 then coalesce(round, '') ilike 'League Stage%'
                 else kickoff > v_until
                      and coalesce(round, '') ilike 'Regular Season%' end)
  ), x as (
    select home_id as tid, home_name as nm, home_goals as gf, away_goals as ga,
           0 as agf, 0 as aw, kickoff from m
    union all
    select away_id, away_name, away_goals, home_goals, away_goals,
           (away_goals > home_goals)::int, kickoff from m
  ), live as (
    select tid, max(nm) as nm, count(*)::int as p,
           count(*) filter (where gf > ga)::int as w,
           count(*) filter (where gf = ga)::int as d,
           count(*) filter (where gf < ga)::int as l,
           sum(gf)::int as gf, sum(ga)::int as ga, sum(agf)::int as agf, sum(aw)::int as aw,
           (array_agg(case when gf > ga then 'W' when gf = ga then 'D' else 'L' end
                      order by kickoff desc))[1:5] as f
      from x where tid is not null
     group by tid
  ), base as (
    select coalesce(b.team_id, -b.position) as tid, b.team_name as nm, b.position as bpos,
           b.played p, b.won w, b.draw d, b.lost l, b.gf, b.ga, b.points pts
      from public.pro_standings_base b where b.league_id = p_league
  ), a as (
    select coalesce(b.tid, lv.tid) as tid,
           coalesce(b.nm, lv.nm) as nm,
           coalesce(b.p, 0) + coalesce(lv.p, 0) as p,
           coalesce(b.w, 0) + coalesce(lv.w, 0) as w,
           coalesce(b.d, 0) + coalesce(lv.d, 0) as d,
           coalesce(b.l, 0) + coalesce(lv.l, 0) as l,
           coalesce(b.gf, 0) + coalesce(lv.gf, 0) as gf,
           coalesce(b.ga, 0) + coalesce(lv.ga, 0) as ga,
           coalesce(b.pts, 0) + 3 * coalesce(lv.w, 0) + coalesce(lv.d, 0) as pts,
           coalesce(lv.agf, 0) as agf, coalesce(lv.aw, 0) as aw, lv.f, b.bpos
      from base b full join live lv on lv.tid = b.tid
  )
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw, lost,
    gf, ga, gd, points, form, c1, c2, logo, updated_at)
  select p_league, a.tid,
         row_number() over (order by a.pts desc, a.gf - a.ga desc, a.gf desc,
                                     a.agf desc, a.w desc, a.aw desc,
                                     a.bpos nulls last, a.nm)::int,
         a.nm, a.nm, a.p, a.w, a.d, a.l, a.gf, a.ga, a.gf - a.ga, a.pts,
         array_to_string(a.f, ','), c.c1, c.c2,
         case when a.tid > 0 then 'https://media.api-sports.io/football/teams/' || a.tid || '.png' end,
         now()
    from a
    left join public.pro_team_colors c on c.team_id = a.tid;
end;
$function$;
