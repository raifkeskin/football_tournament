-- Profesyonel ligler:
-- * Lig aç/kapa (admin paneli › Profesyonel Ligler, app_settings pro_leagues):
--   kapalı ligin isteği gitmez, maçları ve tablosu silinir (hesaplanan
--   liglerin maçları puan için saklanır), uygulamada görünmez.
-- * Süper Lig (12. hafta sonu) ve 1. Lig (15. hafta sonu) başlangıç tablosu
--   (mackolik, 2026-11-24); sonrası biten maçlarla hesaplanır. Vanspor'un
--   -2 puan cezası başlangıç puanında. Iğdır FK ve Ümraniyespor'un API
--   numarası ilk maçlarında adından eşleşir.

create or replace function public.pro_enabled_leagues()
returns int[] language sql stable security definer set search_path to '' as $$
  select coalesce((select array(select jsonb_array_elements_text(value)::int)
                     from public.app_settings where key = 'pro_leagues'), array[203]);
$$;

create or replace function public.pro_calc_leagues()
returns int[] language sql stable security definer set search_path to '' as $$
  select coalesce((select array(select jsonb_array_elements_text(value)::int)
                     from public.app_settings where key = 'pro_calc_standings'), array[]::int[]);
$$;

create table if not exists public.pro_standings_base (
  league_id int not null,
  team_id int,
  team_name text not null,
  position int not null,
  played int not null, won int not null, draw int not null, lost int not null,
  gf int not null, ga int not null, points int not null,
  base_until timestamptz not null,
  primary key (league_id, team_name)
);
alter table public.pro_standings_base enable row level security;
revoke all on public.pro_standings_base from anon, authenticated;

insert into public.pro_standings_base
  (league_id, team_id, team_name, position, played, won, draw, lost, gf, ga, points, base_until)
select v.*, timestamptz '2026-11-24 00:00+03' from (values
  (203, 645, 'Galatasaray', 1, 12, 10, 1, 1, 29, 16, 31),
  (203, 998, 'Trabzonspor', 2, 12, 9, 1, 2, 27, 8, 28),
  (203, 549, 'Beşiktaş', 3, 12, 8, 1, 3, 27, 14, 25),
  (203, 3579, 'Amed', 4, 12, 7, 2, 3, 28, 17, 23),
  (203, 1004, 'Kasımpaşa', 5, 12, 6, 5, 1, 19, 12, 23),
  (203, 611, 'Fenerbahçe', 6, 12, 6, 2, 4, 31, 12, 20),
  (203, 564, 'Başakşehir', 7, 12, 6, 2, 4, 23, 19, 20),
  (203, 7411, 'Kocaelispor', 8, 12, 6, 2, 4, 15, 11, 20),
  (203, 994, 'Göztepe', 9, 12, 5, 3, 4, 23, 19, 18),
  (203, 1007, 'Rizespor', 10, 12, 5, 2, 5, 15, 16, 17),
  (203, 6343, 'Çorum FK', 11, 12, 5, 1, 6, 23, 25, 16),
  (203, 997, 'Gençlerbirliği S.K.', 12, 12, 4, 2, 6, 13, 21, 14),
  (203, 1009, 'Erzurumspor FK', 13, 12, 4, 2, 6, 10, 18, 14),
  (203, 996, 'Alanyaspor', 14, 12, 3, 3, 6, 10, 20, 12),
  (203, 607, 'Konyaspor', 15, 12, 2, 2, 8, 8, 18, 8),
  (203, 3573, 'Gaziantep FK', 16, 12, 2, 2, 8, 9, 20, 8),
  (203, 3603, 'Samsunspor', 17, 12, 2, 1, 9, 12, 28, 7),
  (203, 3588, 'Eyüpspor', 18, 12, 1, 0, 11, 3, 31, 3),
  (204, 1003, 'Bursaspor', 1, 15, 11, 2, 2, 32, 12, 35),
  (204, 1001, 'Kayserispor', 2, 15, 10, 3, 2, 36, 12, 33),
  (204, null, 'Iğdır FK', 3, 15, 8, 5, 2, 21, 13, 29),
  (204, 7395, 'Batman Petrolspor', 4, 15, 8, 3, 4, 29, 24, 27),
  (204, 3595, 'Keçiörengücü', 5, 15, 7, 5, 3, 27, 18, 26),
  (204, 6533, 'Mardin 1969', 6, 15, 7, 4, 4, 20, 15, 25),
  (204, 3583, 'Bodrum FK', 7, 15, 6, 6, 3, 20, 14, 24),
  (204, 7402, 'Esenler Erokspor', 8, 15, 5, 6, 4, 22, 19, 21),
  (204, 3589, 'Fatih Karagümrük', 9, 15, 5, 5, 5, 20, 16, 20),
  (204, 1005, 'Antalyaspor', 10, 15, 6, 2, 7, 21, 23, 20),
  (204, null, 'Ümraniyespor', 11, 14, 4, 6, 4, 18, 14, 18),
  (204, 7414, 'Muğlaspor', 12, 15, 4, 6, 5, 18, 27, 18),
  (204, 3584, 'Bandırmaspor', 13, 15, 4, 5, 6, 19, 18, 17),
  (204, 3605, 'Sarıyer', 14, 15, 4, 5, 6, 16, 22, 17),
  (204, 3597, 'Manisa F.K.', 15, 15, 4, 4, 7, 23, 24, 16),
  (204, 6342, 'Vanspor FK', 16, 15, 5, 3, 7, 18, 25, 16),
  (204, 3601, 'Pendikspor', 17, 15, 3, 5, 7, 15, 27, 14),
  (204, 1002, 'Sivasspor', 18, 15, 2, 7, 6, 17, 25, 13),
  (204, 3578, 'İstanbulspor', 19, 15, 2, 2, 11, 12, 34, 8),
  (204, 3569, 'Boluspor', 20, 14, 1, 2, 11, 6, 28, 5)
) v(league_id, team_id, team_name, position, played, won, draw, lost, gf, ga, points)
on conflict (league_id, team_name) do nothing;

update public.app_settings
   set value = (select jsonb_agg(distinct x order by x)
                  from (select jsonb_array_elements(value) x
                        union select to_jsonb(v) from unnest(array[203, 204]) v) t)
 where key = 'pro_calc_standings';

-- Ad karşılaştırması (Türkçe harf, boşluk, FK/SK eki).
create or replace function public.pro_name_key(p text)
returns text language sql immutable set search_path to '' as $$
  select regexp_replace(
           regexp_replace(lower(translate(coalesce(p, ''), 'İIıĞğÜüŞşÖöÇçÂâ', 'iiigguussoocca')),
                          '\m(fk|sk|s\.k\.|f\.k\.|as|jk)\M', '', 'g'),
           '[^a-z0-9]', '', 'g');
$$;

-- Puan durumu: başlangıç tablosu (varsa) + sonrasında biten maçlar. Başlangıç
-- yoksa (Avrupa / Konferans) lig aşaması maçları. Eşitlikte averaj, atılan
-- gol, deplasman golü, galibiyet.
create or replace function public.pro_standings_calc(p_league int)
returns void
language plpgsql
security definer
set search_path to ''
as $$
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
    gf, ga, gd, points, form, c1, c2, updated_at)
  select p_league, a.tid,
         row_number() over (order by a.pts desc, a.gf - a.ga desc, a.gf desc,
                                     a.agf desc, a.w desc, a.aw desc,
                                     a.bpos nulls last, a.nm)::int,
         a.nm, a.nm, a.p, a.w, a.d, a.l, a.gf, a.ga, a.gf - a.ga, a.pts,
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
  -- Bitiş isteği (başlama saati başına 1) + 2 yedek ayrılır.
  v_left := v_budget - v_calls - 2 - (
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
  for r in select x as league_id from unnest(public.pro_calc_leagues()) x
            where not public.pro_plan() and x = any(public.pro_enabled_leagues())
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
  -- Kapatılan ligin tablosu kalkar, isteği gitmez.
  delete from public.pro_standings where league_id <> all(public.pro_enabled_leagues());
  for r in select k::int as league_id, v as code from jsonb_each_text(v_leagues) e(k, v)
            where k::int = any(public.pro_enabled_leagues())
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
