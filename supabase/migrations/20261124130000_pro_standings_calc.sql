-- Avrupa Ligi ve Konferans Ligi puan durumu: ücretsiz kaynakta bu sezonun
-- tablosu yok; lig aşaması maçlarından hesaplanır (pro_standings_calc,
-- pro_standings_tick her turda). Lig aşaması maçları sezon boyunca saklanır.
-- Eşitlikte UEFA'nın ilk ölçütleri: averaj, atılan gol, deplasman golü,
-- galibiyet, deplasman galibiyeti (rakiplerin puanı vb. yok).

insert into public.app_settings (key, value) values ('pro_calc_standings', '[3, 848]'::jsonb)
on conflict (key) do nothing;

-- Lig aşaması tablosu biten maçlardan: puan, averaj, atılan gol,
-- deplasmanda atılan gol, galibiyet (UEFA sırasının ilk ölçütleri).
create or replace function public.pro_standings_calc(p_league int)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  delete from public.pro_standings where league_id = p_league;
  with m as (
    select * from public.pro_matches
     where league_id = p_league
       and coalesce(round, '') ilike 'League Stage%'
       and status in ('FT', 'AET', 'PEN')
       and home_goals is not null and away_goals is not null
  ), x as (
    select home_id as tid, home_name as nm, home_goals as gf, away_goals as ga,
           0 as agf, 0 as aw, kickoff from m
    union all
    select away_id, away_name, away_goals, home_goals, away_goals,
           (away_goals > home_goals)::int, kickoff from m
  ), a as (
    select tid, max(nm) as nm, count(*)::int as p,
           count(*) filter (where gf > ga)::int as w,
           count(*) filter (where gf = ga)::int as d,
           count(*) filter (where gf < ga)::int as l,
           sum(gf)::int as gf, sum(ga)::int as ga, sum(agf)::int as agf, sum(aw)::int as aw,
           (array_agg(case when gf > ga then 'W' when gf = ga then 'D' else 'L' end
                      order by kickoff desc))[1:5] as f
      from x where tid is not null
     group by tid
  )
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw, lost,
    gf, ga, gd, points, form, c1, c2, updated_at)
  select p_league, a.tid,
         row_number() over (order by 3 * a.w + a.d desc, a.gf - a.ga desc, a.gf desc,
                                     a.agf desc, a.w desc, a.aw desc, a.nm)::int,
         a.nm, a.nm, a.p, a.w, a.d, a.l, a.gf, a.ga, a.gf - a.ga, 3 * a.w + a.d,
         array_to_string(a.f, ','), c.c1, c.c2, now()
    from a
    left join public.pro_team_colors c on c.team_id = a.tid;
end;
$$;
revoke all on function public.pro_standings_calc(int) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.pro_sync_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_final constant text[] := array['FT','AET','PEN','PST','CANC','ABD','AWD','WO'];
  v_key text;
  v_leagues int[];
  v_settle int[];
  v_prio int[];
  v_budget int;
  v_min int;
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_start timestamptz;
  v_calls int;
  v_new bigint;
  v_json jsonb;
  v_left numeric;
  v_remaining numeric;
  v_in_window boolean;
  v_interval numeric;
  v_last timestamptz;
  v_day date;
  r record;
begin
  v_start := v_today::timestamp at time zone 'Europe/Istanbul';
  v_leagues := coalesce((select array(select jsonb_array_elements_text(value)::int)
                           from public.app_settings where key = 'pro_leagues'), array[203]);

  -- 1) Gelen yanıtlar.
  for r in
    select q.id, q.kind, resp.status_code, resp.content
      from public.pro_sync_requests q
      join net._http_response resp on resp.id = q.id
     where not q.processed
  loop
    update public.pro_sync_requests set processed = true where id = r.id;
    if r.status_code is distinct from 200 then
      continue;
    end if;
    begin
      v_json := r.content::jsonb;
    exception when others then
      continue;
    end;
    if jsonb_typeof(v_json -> 'errors') = 'object' and v_json -> 'errors' <> '{}'::jsonb then
      raise warning 'pro_sync: %', v_json -> 'errors';
      continue;
    end if;
    if r.kind = 'detail' then
      -- Tek maçın tam detayı (olaylar, kadro, istatistik, oyuncular).
      if jsonb_array_length(coalesce(v_json -> 'response', '[]'::jsonb)) > 0 then
        insert into public.pro_match_details (fixture_id, data, fetched_at)
        values ((v_json #>> '{response,0,fixture,id}')::bigint,
                public.pro_fill_stats(v_json -> 'response' -> 0), now())
        on conflict (fixture_id) do update
          set data = excluded.data, fetched_at = excluded.fetched_at;
        perform public.pro_upsert_fixtures(v_json -> 'response', true,
          array[(v_json #>> '{response,0,league,id}')::int]);
      end if;
    else
      perform public.pro_upsert_fixtures(v_json -> 'response', r.kind = 'live', v_leagues);
    end if;
  end loop;
  delete from public.pro_match_details where fetched_at < now() - interval '9 days';
  update public.pro_sync_requests set processed = true
   where not processed and created_at < now() - interval '10 minutes';
  delete from public.pro_sync_requests where created_at < now() - interval '3 days';
  -- Haftalık fikstür: geçen haftanın sonuçları da durur.
  -- Puan durumu sonuçlardan hesaplanan liglerin lig aşaması maçları
  -- sezon boyunca kalır (pro_standings_calc).
  delete from public.pro_matches
   where kickoff < now() - interval '8 days'
     and not (league_id = any(coalesce((select array(select jsonb_array_elements_text(value)::int)
                                          from public.app_settings
                                         where key = 'pro_calc_standings'), array[]::int[]))
              and coalesce(round, '') ilike 'League Stage%'
              and kickoff > now() - interval '300 days');

  -- 2) Yeni istek gerekiyor mu (günde en çok pro_daily_budget).
  select value into v_key from public.app_private_settings where key = 'apifootball_key';
  if coalesce(v_key, '') = '' then
    return;
  end if;
  -- Bitiş skoru için ek istek yalnız bu liglerde (varsayılan Türkiye).
  v_settle := coalesce((select array(select jsonb_array_elements_text(value)::int)
                          from public.app_settings where key = 'pro_settle_leagues'), array[203, 204]);
  v_prio := coalesce((select array(select jsonb_array_elements_text(value)::int)
                        from public.app_settings where key = 'pro_priority_teams'), array[]::int[]);
  v_budget := coalesce((select (value #>> '{}')::int from public.app_settings
                         where key = 'pro_daily_budget'), 85);
  v_min := greatest(1, coalesce((select (value #>> '{}')::int from public.app_settings
                                  where key = 'pro_min_interval'), 2));
  select count(*) into v_calls from public.pro_sync_requests where created_at >= v_start;
  if v_calls >= v_budget then
    return;
  end if;

  -- 2a) Günün fikstürü.
  if ((now() at time zone 'Europe/Istanbul')::time >= time '06:00'
      and not exists (select 1 from public.pro_sync_requests
                       where kind = 'day' and created_at >= v_start))
     -- Yabancı liglerin bitiş skorları gece tek istekle (23:40 sonrası).
     or ((now() at time zone 'Europe/Istanbul')::time >= time '23:40'
         and not exists (select 1 from public.pro_sync_requests
                          where kind = 'day'
                            and created_at >= v_start + interval '23 hours 40 minutes'))
     or (exists (select 1 from public.pro_matches m
                  where m.league_id = any(v_settle)
                    and m.kickoff >= v_start and m.kickoff < v_start + interval '1 day'
                    and now() >= m.kickoff + interval '125 minutes'
                    and m.status <> all(c_final))
         and not exists (select 1 from public.pro_sync_requests
                          where kind = 'day' and created_at > now() - interval '20 minutes')) then
    select net.http_get(
      url := 'https://v3.football.api-sports.io/fixtures?date='
             || to_char(v_today, 'YYYY-MM-DD') || '&timezone=Europe/Istanbul',
      headers := jsonb_build_object('x-apisports-key', v_key),
      timeout_milliseconds := 30000) into v_new;
    insert into public.pro_sync_requests (id, kind) values (v_new, 'day');
    return;
  end if;

  -- 2a') Haftalık fikstür: günün isteğinden sonra dün (gece biten maçların
  -- sonucu) ve önümüzdeki 6 gün; günde bir kez, her tick'te tek istek.
  if (now() at time zone 'Europe/Istanbul')::time >= time '06:00'
     and exists (select 1 from public.pro_sync_requests
                  where kind = 'day' and created_at >= v_start) then
    select d::date into v_day
      from generate_series(v_today - 1, v_today + 6, interval '1 day') d
     where d::date <> v_today
       and not exists (select 1 from public.pro_sync_requests q
                        where q.kind = 'ahead' and q.for_date = d::date
                          and q.created_at >= v_start)
     order by d
     limit 1;
    if v_day is not null then
      select net.http_get(
        url := 'https://v3.football.api-sports.io/fixtures?date='
               || to_char(v_day, 'YYYY-MM-DD') || '&timezone=Europe/Istanbul',
        headers := jsonb_build_object('x-apisports-key', v_key),
        timeout_milliseconds := 30000) into v_new;
      insert into public.pro_sync_requests (id, kind, for_date) values (v_new, 'ahead', v_day);
      return;
    end if;
  end if;

  -- 2b) Canlı: öncelikli maç pencereleri (yoksa tüm maçlar).
  with today as (
    select * from public.pro_matches
     where league_id = any(v_leagues)
       and kickoff >= v_start and kickoff < v_start + interval '1 day'
       and status <> all(array['PST','CANC','ABD','AWD','WO'])
  ), prio as (
    select * from today where home_id = any(v_prio) or away_id = any(v_prio)
  ), pick as (
    select * from prio
    union all
    select * from today where not exists (select 1 from prio)
  ), win as (
    select kickoff - interval '2 minutes' as s, kickoff + interval '125 minutes' as e, status
      from pick
  )
  select coalesce(sum(extract(epoch from (e - greatest(s, now()))) / 60)
                    filter (where e > now()), 0),
         coalesce(bool_or(now() between s and e and status <> all(c_final)), false)
    into v_remaining, v_in_window
    from win;
  if not v_in_window then
    return;
  end if;
  -- Bitiş skorları için ayrılan istekler + 2 yedek.
  v_left := v_budget - v_calls - 2 - (
    select count(distinct kickoff) from public.pro_matches
     where league_id = any(v_settle)
       and kickoff >= v_start and kickoff < v_start + interval '1 day'
       and kickoff + interval '125 minutes' > now());
  if v_left < 1 then
    return;
  end if;
  v_interval := greatest(v_min, ceil(v_remaining / v_left));
  select max(created_at) into v_last from public.pro_sync_requests where kind = 'live';
  if v_last is not null and now() - v_last < make_interval(secs => v_interval * 60 - 15) then
    return;
  end if;
  select net.http_get(
    -- Tek lig numarası (live=203) API'de geçersiz: tüm canlı maçlar istenir,
    -- yalnız seçili ligler yazılır (pro_upsert_fixtures).
    url := 'https://v3.football.api-sports.io/fixtures?live=all',
    headers := jsonb_build_object('x-apisports-key', v_key),
    timeout_milliseconds := 20000) into v_new;
  insert into public.pro_sync_requests (id, kind) values (v_new, 'live');
exception when others then
  raise warning 'pro_sync_tick: %', sqlerrm;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pro_standings_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_final constant text[] := array['FT','AET','PEN'];
  v_key text;
  v_leagues jsonb;
  v_json jsonb;
  v_last timestamptz;
  v_new bigint;
  r record;
begin
  -- 1) Gelen yanıtlar.
  for r in
    select q.id, q.league_id, resp.status_code, resp.content
      from public.pro_standings_requests q
      join net._http_response resp on resp.id = q.id
     where not q.processed
  loop
    update public.pro_standings_requests set processed = true where id = r.id;
    if r.status_code is distinct from 200 then
      raise warning 'pro_standings: lig % durum %', r.league_id, r.status_code;
      continue;
    end if;
    begin
      v_json := r.content::jsonb;
    exception when others then
      continue;
    end;
    perform public.pro_standings_store(r.league_id, v_json);
  end loop;
  update public.pro_standings_requests set processed = true
   where not processed and created_at < now() - interval '10 minutes';
  delete from public.pro_standings_requests where created_at < now() - interval '7 days';

  -- 1b) Sonuçlardan hesaplanan ligler (ücretsiz kaynakta tablosu yok).
  for r in select jsonb_array_elements_text(value)::int as league_id
             from public.app_settings where key = 'pro_calc_standings'
  loop
    perform public.pro_standings_calc(r.league_id);
  end loop;

  -- 2) Yeni istekler.
  select value into v_key from public.app_private_settings where key = 'footballdata_key';
  if coalesce(v_key, '') = '' then
    return;
  end if;
  select value into v_leagues from public.app_settings where key = 'pro_standings_leagues';
  if v_leagues is null or jsonb_typeof(v_leagues) <> 'object' then
    return;
  end if;
  for r in select k::int as league_id, v as code from jsonb_each_text(v_leagues) e(k, v)
  loop
    select max(created_at) into v_last
      from public.pro_standings_requests where league_id = r.league_id;
    if v_last is null
       or v_last < now() - interval '24 hours'
       or not exists (select 1 from public.pro_standings where league_id = r.league_id)
          and v_last < now() - interval '10 minutes'
       or (v_last < now() - interval '30 minutes'
           and exists (select 1 from public.pro_matches m
                        where m.league_id = r.league_id
                          and m.status = any(c_final)
                          and m.kickoff + interval '110 minutes' > now() - interval '3 hours'
                          and m.kickoff + interval '100 minutes' < now())) then
      select net.http_get(
        url := 'https://api.football-data.org/v4/competitions/' || r.code || '/standings',
        headers := jsonb_build_object('X-Auth-Token', v_key),
        timeout_milliseconds := 20000) into v_new;
      insert into public.pro_standings_requests (id, league_id) values (v_new, r.league_id);
    end if;
  end loop;
exception when others then
  raise warning 'pro_standings_tick: %', sqlerrm;
end;
$function$;
