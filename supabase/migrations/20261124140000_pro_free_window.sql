-- Ücretsiz paket tarih isteğinde yalnız dün–yarın: haftalık çekim dün + yarın
-- ile sınırlandı (günde 2 istek). Avrupa / Konferans Ligi hesaplanan puan
-- durumu kapatıldı (ilk maç günleri alınamıyor): pro_calc_standings = [].

update public.app_settings set value = '[]'::jsonb where key = 'pro_calc_standings';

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

  -- 2a') Günün isteğinden sonra dün (gece biten maçların sonucu) ve yarın;
  -- ücretsiz paket tarih isteğinde yalnız dün–yarın arasına izin verir.
  if (now() at time zone 'Europe/Istanbul')::time >= time '06:00'
     and exists (select 1 from public.pro_sync_requests
                  where kind = 'day' and created_at >= v_start) then
    select d::date into v_day
      from generate_series(v_today - 1, v_today + 1, interval '1 day') d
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
