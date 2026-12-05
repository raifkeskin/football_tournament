-- Profesyonel ligler: kadro / diziliş / istatistik (2026-12-05, kullanıcı kararı).
-- Ücretsiz pakette (günde 100 istek) canlı yenileme kotayı bitirdiği için
-- maç detayı hiç çekilemiyordu. Şimdi:
-- * Ligler: Süper Lig, İngiltere, İspanya + Avrupa kupaları (İtalya,
--   Almanya, Fransa, 1. Lig kapandı; puan durumu ve takvimde de görünmez).
-- * Seçili maçlarda sunucu iki detay isteği atar: başlamadan ~5 dk sonra
--   (kadro, diziliş) ve bitince (son istatistik). Kupalarda yalnız Türk
--   takımlarının maçları. Bu istekler canlı skordan önce ayrılır.
-- * Diğer maçlar açılınca eskisi gibi, kota kalırsa çekilir.
-- Geri alma: supabase/manual/rollback_20261205120000_pro_detail_schedule.sql

update public.app_settings
   set value = '[2, 3, 39, 140, 203, 848]'::jsonb
 where key = 'pro_leagues';

insert into public.app_settings (key, value) values
  ('pro_detail_leagues', '[203, 39, 140]'::jsonb),
  ('pro_detail_tr_leagues', '[2, 3, 848]'::jsonb)
on conflict (key) do update set value = excluded.value;

-- Planlı detay alacak maç: pro_detail_leagues'in tüm maçları; kupalarda
-- (pro_detail_tr_leagues) yalnız Süper Lig takımlarından birinin maçı.
create or replace function public.pro_detail_eligible(m public.pro_matches)
 returns boolean
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select m.league_id = any(coalesce((select array(select jsonb_array_elements_text(value)::int)
                                        from public.app_settings where key = 'pro_detail_leagues'),
                                     array[203]))
      or (m.league_id = any(coalesce((select array(select jsonb_array_elements_text(value)::int)
                                         from public.app_settings where key = 'pro_detail_tr_leagues'),
                                      array[]::int[]))
          and exists (select 1 from public.pro_matches t
                       where t.league_id = 203
                         and (t.home_id in (m.home_id, m.away_id)
                              or t.away_id in (m.home_id, m.away_id))))
$function$;

-- Bugünün (API kota günü, UTC) planlı detay isteklerinden henüz atılmamış
-- olanların sayısı: canlı ve isteğe bağlı detay bunu harcamaz.
create or replace function public.pro_detail_reserve()
 returns integer
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select coalesce(sum(
           (case when not exists (select 1 from public.pro_sync_requests q
                                   where q.fixture_id = m.fixture_id
                                     and q.kind in ('detail_ko', 'detail_ft'))
                      and now() < m.kickoff + interval '150 minutes'
                 then 1 else 0 end)
         + (case when not exists (select 1 from public.pro_sync_requests q
                                   where q.fixture_id = m.fixture_id
                                     and q.kind = 'detail_ft')
                 then 1 else 0 end)), 0)::int
    from public.pro_matches m
   where public.pro_detail_eligible(m)
     and m.kickoff > now() - interval '1 day'
     and m.kickoff < (date_trunc('day', now() at time zone 'UTC') at time zone 'UTC') + interval '1 day'
     and m.status <> all(array['PST','CANC','ABD','AWD','WO'])
$function$;

revoke all on function public.pro_detail_eligible(public.pro_matches) from public, anon, authenticated;
revoke all on function public.pro_detail_reserve() from public, anon, authenticated;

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
  v_settle_day date;
  v_bstart timestamptz := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  v_in_prio boolean;
  v_mr_prio tstzmultirange;
  v_mr_all tstzmultirange;
  v_rp numeric;
  v_ro numeric;
  v_ip numeric;
  v_io numeric;
  v_lo numeric;
  v_day_league int;
  v_det record;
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
    if r.kind like 'detail%' then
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
  -- Puan durumu sonuçlardan hesaplanan liglerin maçları sezon boyunca kalır;
  -- kapatılan (pro_leagues dışı) diğer liglerin maçları silinir.
  delete from public.pro_matches
   where (kickoff < now() - interval '8 days' or league_id <> all(v_leagues))
     and not (league_id = any(public.pro_calc_leagues())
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
  -- Kota API'de UTC gün başında (03:00 TR) sıfırlanır.
  select count(*) into v_calls from public.pro_sync_requests where created_at >= v_bstart;
  if v_calls >= v_budget then
    return;
  end if;

  -- 2a) Günün fikstürü: sabah 06:00'dan sonra bir kez.
  if (now() at time zone 'Europe/Istanbul')::time >= time '06:00'
     and not exists (select 1 from public.pro_sync_requests
                      where kind = 'day' and created_at >= v_start) then
    select net.http_get(
      url := 'https://v3.football.api-sports.io/fixtures?date='
             || to_char(v_today, 'YYYY-MM-DD') || '&timezone=Europe/Istanbul',
      headers := jsonb_build_object('x-apisports-key', v_key),
      timeout_milliseconds := 30000) into v_new;
    insert into public.pro_sync_requests (id, kind) values (v_new, 'day');
    return;
  end if;

  -- 2a-b) Maç bitimi: başlamasından 125 dk geçmiş, sonucu gelmemiş maç (gece
  -- yarısını geçenler dahil, tüm seçili ligler) → o günün tarih isteği.
  -- 20 dakikada bir, aynı gün için en çok 6 kez (ertelenen / takılan maç).
  select (m.kickoff at time zone 'Europe/Istanbul')::date into v_settle_day
    from public.pro_matches m
   where m.league_id = any(v_leagues)
     and m.kickoff > now() - interval '18 hours'
     and now() >= m.kickoff + interval '125 minutes'
     and m.status <> all(c_final)
     and (select count(*) from public.pro_sync_requests q
           where q.kind = 'settle'
             and q.for_date = (m.kickoff at time zone 'Europe/Istanbul')::date) < 6
   order by m.kickoff
   limit 1;
  if v_settle_day is not null
     and not exists (select 1 from public.pro_sync_requests
                      where kind in ('day', 'settle')
                        and created_at > now() - interval '20 minutes') then
    select net.http_get(
      url := 'https://v3.football.api-sports.io/fixtures?date='
             || to_char(v_settle_day, 'YYYY-MM-DD') || '&timezone=Europe/Istanbul',
      headers := jsonb_build_object('x-apisports-key', v_key),
      timeout_milliseconds := 30000) into v_new;
    insert into public.pro_sync_requests (id, kind, for_date) values (v_new, 'settle', v_settle_day);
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
     where x.l = any(v_leagues)
       and not exists (select 1 from public.pro_sync_requests q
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

  -- 2a''') Kadro / istatistik (2026-12-05): seçili maçlarda sabit iki
  -- detay isteği, kimsenin açmasını beklemeden: başlamadan ~5 dk sonra
  -- (kadro, diziliş) ve bitince (son istatistik). Kota canlıdan önce ayrılır
  -- (pro_detail_reserve).
  select m.fixture_id,
         case when m.status = any(array['FT','AET','PEN'])
                   or now() >= m.kickoff + interval '150 minutes'
              then 'detail_ft' else 'detail_ko' end as kind
    into v_det
    from public.pro_matches m
   where public.pro_detail_eligible(m)
     and m.kickoff > now() - interval '1 day'
     and now() >= m.kickoff + interval '5 minutes'
     and m.status <> all(array['PST','CANC','ABD','AWD','WO'])
     and (
       -- bitiş isteği henüz yoksa
       ((m.status = any(array['FT','AET','PEN']) or now() >= m.kickoff + interval '150 minutes')
        and not exists (select 1 from public.pro_sync_requests q
                         where q.fixture_id = m.fixture_id and q.kind = 'detail_ft'))
       or
       -- başlama isteği henüz yoksa (maç sürerken)
       (m.status <> all(array['FT','AET','PEN'])
        and now() < m.kickoff + interval '150 minutes'
        and not exists (select 1 from public.pro_sync_requests q
                         where q.fixture_id = m.fixture_id
                           and q.kind in ('detail_ko', 'detail_ft')))
     )
   order by m.kickoff
   limit 1;
  if v_det.fixture_id is not null
     and not exists (select 1 from public.pro_sync_requests q
                      where q.fixture_id = v_det.fixture_id and q.kind like 'detail%'
                        and q.created_at > now() - interval '3 minutes') then
    select net.http_get(
      url := 'https://v3.football.api-sports.io/fixtures?id=' || v_det.fixture_id,
      headers := jsonb_build_object('x-apisports-key', v_key),
      timeout_milliseconds := 20000) into v_new;
    insert into public.pro_sync_requests (id, kind, fixture_id)
    values (v_new, v_det.kind, v_det.fixture_id);
    return;
  end if;

  -- 2b) Canlı: maç penceresi başlama −2 dk … +125 dk (gece yarısını geçenler
  -- dahil). Çakışan pencereler birleşir (tek istek bütün canlı maçları
  -- getirir). Öncelikli takımın penceresi kalan kotanın %75'iyle sık, diğer
  -- pencereler geri kalanla; her turda yeniden hesaplanır.
  with w as (
    select tstzrange(m.kickoff - interval '2 minutes', m.kickoff + interval '125 minutes') as wr,
           (m.home_id = any(v_prio) or m.away_id = any(v_prio)) as prio,
           m.status
      from public.pro_matches m
     where m.league_id = any(v_leagues)
       and m.kickoff > now() - interval '3 hours'
       and m.kickoff < v_bstart + interval '1 day'
       and m.status <> all(array['PST','CANC','ABD','AWD','WO'])
  )
  select coalesce(bool_or(now() <@ wr and status <> all(c_final)), false),
         coalesce(bool_or(now() <@ wr and prio and status <> all(c_final)), false),
         range_agg(wr * tstzrange(now(), null)) filter (where prio),
         range_agg(wr * tstzrange(now(), null))
    into v_in_window, v_in_prio, v_mr_prio, v_mr_all
    from w;
  if not v_in_window then
    return;
  end if;
  v_rp := coalesce((select sum(extract(epoch from upper(x) - lower(x))) / 60
                      from unnest(v_mr_prio) x), 0);
  v_ro := coalesce((select sum(extract(epoch from upper(x) - lower(x))) / 60
                      from unnest(v_mr_all) x), 0) - v_rp;
  -- Bitiş isteği (başlama saati başına 1) + 2 yedek + kadro / istatistik
  -- istekleri (pro_detail_reserve) ayrılır.
  v_left := v_budget - v_calls - 2 - public.pro_detail_reserve() - (
    select count(distinct kickoff) from public.pro_matches
     where league_id = any(v_leagues)
       and kickoff > now() - interval '3 hours'
       and kickoff < v_bstart + interval '1 day'
       and kickoff + interval '125 minutes' > now());
  if v_left < 1 then
    return;
  end if;
  if v_rp > 0 then
    v_ip := greatest(v_min, ceil(v_rp / greatest(1, v_left * 0.75)));
    v_lo := greatest(1, v_left - ceil(v_rp / v_ip));
  else
    v_ip := v_min;
    v_lo := v_left;
  end if;
  v_io := greatest(v_min, ceil(greatest(v_ro, 0) / v_lo));
  v_interval := case when v_in_prio then v_ip else v_io end;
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
                         where kind like 'detail%' and fixture_id = p_fixture_id
                           and not processed
                           and created_at > now() - interval '90 seconds');
  if v_need and (v_inflight or exists (select 1 from public.pro_sync_requests
                         where kind like 'detail%' and fixture_id = p_fixture_id
                           and created_at > now() - interval '90 seconds')) then
    v_need := false;
  end if;
  if v_need then
    select value into v_key from public.app_private_settings where key = 'apifootball_key';
    v_budget := public.pro_budget();
    select count(*) into v_calls from public.pro_sync_requests
     where created_at >= date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
    -- Canlı skor ve bitiş skorları için 12 istek ayrılır.
    -- Canlı skor / bitiş için 12 istek ve planlı kadro istekleri ayrılır.
    if coalesce(v_key, '') <> '' and v_calls < v_budget - 12 - public.pro_detail_reserve() then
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
