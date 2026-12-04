-- Profesyonel Paket (API-Football Pro) anahtarı: app_settings pro_plan_enabled
-- (admin panelinde, varsayılan kapalı). Açıkken sürüm gerekmeden:
-- * günlük istek sınırı pro_daily_budget_pro (varsayılan 7000),
-- * maç takvimi dün + 6 gün sonrası,
-- * pro_api_standings liglerinin puan durumu API-Football'dan (Süper Lig,
--   1. Lig, Avrupa Ligi, Konferans Ligi), hesaplanan tablo durur.
-- Paket satın alınmadan açılırsa istekler reddedilir; ücretsiz düzen sürer.

insert into public.app_settings (key, value) values
  ('pro_plan_enabled', 'false'::jsonb),
  ('pro_daily_budget_pro', '7000'::jsonb),
  ('pro_api_standings', '[203, 204, 3, 848]'::jsonb)
on conflict (key) do nothing;

alter table public.pro_sync_requests add column if not exists league_id int;

create or replace function public.pro_plan()
returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'pro_plan_enabled'), false);
$$;

create or replace function public.pro_budget()
returns int language sql stable security definer set search_path to '' as $$
  select case when public.pro_plan()
    then coalesce((select (value #>> '{}')::int from public.app_settings
                    where key = 'pro_daily_budget_pro'), 7000)
    else coalesce((select (value #>> '{}')::int from public.app_settings
                    where key = 'pro_daily_budget'), 85) end;
$$;

-- Sezon yılı (API-Football): Temmuz'dan itibaren o yıl, öncesinde bir önceki.
create or replace function public.pro_season_year()
returns int language sql stable set search_path to '' as $$
  select case when extract(month from now() at time zone 'Europe/Istanbul') >= 7
              then extract(year from now() at time zone 'Europe/Istanbul')::int
              else extract(year from now() at time zone 'Europe/Istanbul')::int - 1 end;
$$;

-- API-Football /standings yanıtını pro_standings'e yazar (ilk tablo; lig
-- aşaması tek tablo). Renk: pro_team_colors (aynı takım id'leri).
create or replace function public.pro_standings_store_af(p_league int, p_json jsonb)
returns void language plpgsql security definer set search_path to '' as $$
declare
  v_table jsonb := p_json #> '{response,0,league,standings,0}';
begin
  if v_table is null or jsonb_typeof(v_table) <> 'array' or jsonb_array_length(v_table) = 0 then
    return;
  end if;
  delete from public.pro_standings where league_id = p_league;
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw,
    lost, gf, ga, gd, points, form, c1, c2, updated_at)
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
         c.c1, c.c2, now()
    from jsonb_array_elements(v_table) x
    left join public.pro_team_colors c on c.team_id = (x #>> '{team,id}')::int
   where x #>> '{team,id}' is not null;
end;
$$;
revoke all on function public.pro_standings_store_af(int, jsonb) from public, anon, authenticated;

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
  v_day_league int;
  r record;
begin
  v_start := v_today::timestamp at time zone 'Europe/Istanbul';
  v_leagues := coalesce((select array(select jsonb_array_elements_text(value)::int)
                           from public.app_settings where key = 'pro_leagues'), array[203]);

  -- 1) Gelen yanıtlar.
  for r in
    select q.id, q.kind, q.league_id, resp.status_code, resp.content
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
    elsif r.kind = 'standings' then
      perform public.pro_standings_store_af(r.league_id, v_json);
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
  v_budget := public.pro_budget();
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

  -- 2a') Günün isteğinden sonra dün (gece biten maçların sonucu) ve yarın;
  -- ücretsiz paket tarih isteğinde yalnız dün–yarın arasına izin verir.
  if (now() at time zone 'Europe/Istanbul')::time >= time '06:00'
     and exists (select 1 from public.pro_sync_requests
                  where kind = 'day' and created_at >= v_start) then
    select d::date into v_day
      from generate_series(v_today - 1, v_today + case when public.pro_plan() then 6 else 1 end, interval '1 day') d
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

  -- 2a'') Pro paket: API-Football puan durumu (ücretsizde bu sezon yok).
  -- Lig başına 3 saatte bir; ligde 30 dk içinde maç bittiyse 20 dakikada bir.
  if public.pro_plan() then
    select l into v_day_league
      from (select jsonb_array_elements_text(value)::int as l from public.app_settings
             where key = 'pro_api_standings') x
     where not exists (select 1 from public.pro_sync_requests q
                        where q.kind = 'standings' and q.league_id = x.l
                          and q.created_at > now() - interval '20 minutes')
       and (not exists (select 1 from public.pro_sync_requests q
                         where q.kind = 'standings' and q.league_id = x.l
                           and q.created_at > now() - interval '3 hours')
            or exists (select 1 from public.pro_matches m
                        where m.league_id = x.l and m.status = any(c_final)
                          and m.updated_at > now() - interval '30 minutes'))
     limit 1;
    if v_day_league is not null then
      select net.http_get(
        url := 'https://v3.football.api-sports.io/standings?league=' || v_day_league
               || '&season=' || public.pro_season_year(),
        headers := jsonb_build_object('x-apisports-key', v_key),
        timeout_milliseconds := 30000) into v_new;
      insert into public.pro_sync_requests (id, kind, league_id)
      values (v_new, 'standings', v_day_league);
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

CREATE OR REPLACE FUNCTION public.pro_match_detail(p_fixture_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c_live constant text[] := array['1H','2H','HT','ET','BT','P','LIVE','SUSP','INT'];
  v_m public.pro_matches;
  v_d public.pro_match_details;
  v_key text;
  v_budget int;
  v_calls int;
  v_live_min int;
  v_start timestamptz := ((now() at time zone 'Europe/Istanbul')::date)::timestamp
                         at time zone 'Europe/Istanbul';
  v_need boolean := false;
  v_new bigint;
  v_json jsonb;
  v_inflight boolean;
  r record;
begin
  -- Bu maçın gelmiş ama tick'i beklemeyen detay yanıtı hemen işlenir
  -- (bitmiş maç açılınca eski, canlıdaki kayıt dakikalarca kalmasın).
  for r in
    select q.id, resp.status_code, resp.content
      from public.pro_sync_requests q
      join net._http_response resp on resp.id = q.id
     where q.kind = 'detail' and q.fixture_id = p_fixture_id and not q.processed
  loop
    update public.pro_sync_requests set processed = true where id = r.id;
    continue when r.status_code is distinct from 200;
    begin
      v_json := r.content::jsonb;
    exception when others then
      continue;
    end;
    continue when jsonb_typeof(v_json -> 'errors') = 'object'
                  and v_json -> 'errors' <> '{}'::jsonb;
    if jsonb_array_length(coalesce(v_json -> 'response', '[]'::jsonb)) > 0 then
      insert into public.pro_match_details (fixture_id, data, fetched_at)
      values (p_fixture_id, public.pro_fill_stats(v_json -> 'response' -> 0), now())
      on conflict (fixture_id) do update
        set data = excluded.data, fetched_at = excluded.fetched_at;
      perform public.pro_upsert_fixtures(v_json -> 'response', true,
        array[(v_json #>> '{response,0,league,id}')::int]);
    end if;
  end loop;

  select * into v_m from public.pro_matches where fixture_id = p_fixture_id;
  if not found then
    return null;
  end if;
  select * into v_d from public.pro_match_details where fixture_id = p_fixture_id;
  v_live_min := greatest(1, coalesce((select (value #>> '{}')::int from public.app_settings
                                       where key = 'pro_detail_live_min'), 5));
  if v_m.status = any(c_live) then
    v_need := v_d.fixture_id is null or v_d.fetched_at < now() - make_interval(mins => v_live_min);
  elsif v_m.status in ('FT', 'AET', 'PEN') then
    -- Bitmiş maç: bitişten sonra bir kez yeterli.
    v_need := v_d.fixture_id is null or v_d.fetched_at < v_m.updated_at - interval '1 minute';
  elsif v_m.kickoff < now() + interval '75 minutes' and v_m.kickoff > now() - interval '3 hours' then
    -- Kadrolar maçtan yaklaşık 1 saat önce açıklanır.
    v_need := v_d.fixture_id is null or v_d.fetched_at < now() - interval '15 minutes';
  end if;
  -- Yolda olan istek: yenisi açılmaz ama ekran beklediğini bilir.
  v_inflight := exists (select 1 from public.pro_sync_requests
                         where kind = 'detail' and fixture_id = p_fixture_id
                           and not processed
                           and created_at > now() - interval '90 seconds');
  if v_need and (v_inflight or exists (select 1 from public.pro_sync_requests
                         where kind = 'detail' and fixture_id = p_fixture_id
                           and created_at > now() - interval '90 seconds')) then
    v_need := false;
  end if;
  if v_need then
    select value into v_key from public.app_private_settings where key = 'apifootball_key';
    v_budget := public.pro_budget();
    select count(*) into v_calls from public.pro_sync_requests where created_at >= v_start;
    -- Canlı skor ve bitiş skorları için 12 istek ayrılır.
    if coalesce(v_key, '') <> '' and v_calls < v_budget - 12 then
      select net.http_get(
        url := 'https://v3.football.api-sports.io/fixtures?id=' || p_fixture_id,
        headers := jsonb_build_object('x-apisports-key', v_key),
        timeout_milliseconds := 20000) into v_new;
      insert into public.pro_sync_requests (id, kind, fixture_id)
      values (v_new, 'detail', p_fixture_id);
    else
      v_need := false;
    end if;
  end if;
  return jsonb_build_object(
    'data', v_d.data,
    'fetched_at', v_d.fetched_at,
    'pending', v_need or v_inflight);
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
  -- Pro pakette resmî tablo API'den gelir, hesaplama durur.
  for r in select jsonb_array_elements_text(value)::int as league_id
             from public.app_settings where key = 'pro_calc_standings'
              and not public.pro_plan()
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
