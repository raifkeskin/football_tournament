-- Profesyonel maç detayı: hakem, stadyum, şehir, hafta (pro_matches) ve
-- tek maçın tam detayı (pro_match_details: olaylar, kadro/diziliş, takım ve
-- oyuncu istatistikleri). Detay, maç açılınca pro_match_detail() ile istenir:
-- sunucu saklananı döner, eskiyse (canlıda pro_detail_live_min dakika,
-- varsayılan 5) ve günlük sınırda yer varsa tek istek kuyruğa koyar; aynı
-- maçı kaç kişi açarsa açsın birkaç dakikada en çok bir istek gider.
-- Yanıt bir sonraki dakikada pro_sync_tick ile yazılır.

alter table public.pro_matches add column if not exists referee text;
alter table public.pro_matches add column if not exists venue text;
alter table public.pro_matches add column if not exists city text;
alter table public.pro_matches add column if not exists round text;

create table if not exists public.pro_match_details (
  fixture_id bigint primary key,
  data jsonb not null,
  fetched_at timestamptz not null default now()
);
alter table public.pro_match_details enable row level security;
drop policy if exists pro_match_details_read on public.pro_match_details;
create policy pro_match_details_read on public.pro_match_details
  for select to anon, authenticated using (true);
grant select on public.pro_match_details to anon, authenticated;

alter table public.pro_sync_requests add column if not exists fixture_id bigint;

insert into public.app_settings (key, value) values ('pro_detail_live_min', '5'::jsonb)
on conflict (key) do nothing;

CREATE OR REPLACE FUNCTION public.pro_upsert_fixtures(p_list jsonb, p_with_events boolean, p_leagues integer[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  insert into public.pro_matches as pm (
    fixture_id, league_id, league_name, kickoff, status, elapsed,
    home_id, home_name, away_id, away_name, home_goals, away_goals,
    events, referee, venue, city, round, updated_at)
  select (x #>> '{fixture,id}')::bigint,
         (x #>> '{league,id}')::int,
         coalesce(x #>> '{league,name}', ''),
         to_timestamp((x #>> '{fixture,timestamp}')::bigint),
         coalesce(x #>> '{fixture,status,short}', 'NS'),
         (x #>> '{fixture,status,elapsed}')::int,
         (x #>> '{teams,home,id}')::int,
         coalesce(x #>> '{teams,home,name}', ''),
         (x #>> '{teams,away,id}')::int,
         coalesce(x #>> '{teams,away,name}', ''),
         (x #>> '{goals,home}')::int,
         (x #>> '{goals,away}')::int,
         case when p_with_events then (
           select coalesce(jsonb_agg(jsonb_build_object(
                    'm', (e #>> '{time,elapsed}')::int,
                    'x', (e #>> '{time,extra}')::int,
                    't', (e #>> '{team,id}')::int,
                    'type', e ->> 'type',
                    'd', e ->> 'detail',
                    'p', e #>> '{player,name}',
                    'a', e #>> '{assist,name}')), '[]'::jsonb)
             from jsonb_array_elements(coalesce(x -> 'events', '[]'::jsonb)) e)
         else '[]'::jsonb end,
         nullif(x #>> '{fixture,referee}', ''),
         nullif(x #>> '{fixture,venue,name}', ''),
         nullif(x #>> '{fixture,venue,city}', ''),
         nullif(x #>> '{league,round}', ''),
         now()
    from jsonb_array_elements(coalesce(p_list, '[]'::jsonb)) x
   where (x #>> '{league,id}')::int = any(p_leagues)
     and x #>> '{fixture,id}' is not null
     and x #>> '{fixture,timestamp}' is not null
  on conflict (fixture_id) do update set
    league_name = excluded.league_name,
    kickoff = excluded.kickoff,
    status = excluded.status,
    elapsed = excluded.elapsed,
    home_id = excluded.home_id,
    home_name = excluded.home_name,
    away_id = excluded.away_id,
    away_name = excluded.away_name,
    home_goals = excluded.home_goals,
    away_goals = excluded.away_goals,
    events = case when p_with_events then excluded.events else pm.events end,
    referee = coalesce(excluded.referee, pm.referee),
    venue = coalesce(excluded.venue, pm.venue),
    city = coalesce(excluded.city, pm.city),
    round = coalesce(excluded.round, pm.round),
    updated_at = now();

  insert into public.pro_team_colors (team_id, name, c1, c2)
  select t.id, t.name, (public.pro_default_colors(t.name)).c1,
         (public.pro_default_colors(t.name)).c2
    from (
      select distinct on (id) id, name from (
        select (x #>> '{teams,home,id}')::int id, x #>> '{teams,home,name}' name
          from jsonb_array_elements(coalesce(p_list, '[]'::jsonb)) x
         where (x #>> '{league,id}')::int = any(p_leagues)
        union all
        select (x #>> '{teams,away,id}')::int, x #>> '{teams,away,name}'
          from jsonb_array_elements(coalesce(p_list, '[]'::jsonb)) x
         where (x #>> '{league,id}')::int = any(p_leagues)
      ) u where id is not null
    ) t
  on conflict (team_id) do nothing;
end;
$function$;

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
        values ((v_json #>> '{response,0,fixture,id}')::bigint, v_json -> 'response' -> 0, now())
        on conflict (fixture_id) do update
          set data = excluded.data, fetched_at = excluded.fetched_at;
        perform public.pro_upsert_fixtures(v_json -> 'response', true,
          array[(v_json #>> '{response,0,league,id}')::int]);
      end if;
    else
      perform public.pro_upsert_fixtures(v_json -> 'response', r.kind = 'live', v_leagues);
    end if;
  end loop;
  delete from public.pro_match_details where fetched_at < now() - interval '3 days';
  update public.pro_sync_requests set processed = true
   where not processed and created_at < now() - interval '10 minutes';
  delete from public.pro_sync_requests where created_at < now() - interval '3 days';
  delete from public.pro_matches where kickoff < now() - interval '3 days';

  -- 2) Yeni istek gerekiyor mu (günde en çok pro_daily_budget).
  select value into v_key from public.app_private_settings where key = 'apifootball_key';
  if coalesce(v_key, '') = '' then
    return;
  end if;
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
     or (exists (select 1 from public.pro_matches m
                  where m.league_id = any(v_leagues)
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
     where league_id = any(v_leagues)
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

create or replace function public.pro_match_detail(p_fixture_id bigint)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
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
begin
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
  if v_need and exists (select 1 from public.pro_sync_requests
                         where kind = 'detail' and fixture_id = p_fixture_id
                           and created_at > now() - interval '90 seconds') then
    v_need := false;
  end if;
  if v_need then
    select value into v_key from public.app_private_settings where key = 'apifootball_key';
    v_budget := coalesce((select (value #>> '{}')::int from public.app_settings
                           where key = 'pro_daily_budget'), 85);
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
    'pending', v_need);
end;
$$;
revoke all on function public.pro_match_detail(bigint) from public;
grant execute on function public.pro_match_detail(bigint) to anon, authenticated;
