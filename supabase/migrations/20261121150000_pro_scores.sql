-- Profesyonel lig skorları (API-Football, ücretsiz paket: günün maçları ve
-- canlı olaylar; puan durumu ücretli pakette, sonraya).
-- Sunucu her dakika pro_sync_tick: önce gelen yanıtları işler, sonra
-- gerekiyorsa tek istek atar (pg_net). Günlük istek sınırı app_settings
-- pro_daily_budget (ücretsiz paket 100; Pro'ya geçince yükseltilir, sürüm
-- gerekmez). İstekler:
--   * günün fikstürü (fixtures?date=bugün): sabah 06:00'dan sonra bir kez;
--     başlama + 125 dk geçip hâlâ bitmemiş görünen maç varsa en çok
--     20 dakikada bir (bitiş skoru);
--   * canlı (fixtures?live=203-...): öncelikli takımların (4 büyükler;
--     pro_priority_teams) maç pencerelerinde, o gün öncelikli maç yoksa
--     ligdeki tüm maçlarda. Aralık kalan istek hakkına göre ayarlanır
--     (en az pro_min_interval dk, varsayılan 2).
-- Uygulama pro_matches ve pro_team_colors'ı okur (herkese açık veri).
-- Logo kullanılmaz; takım rengi pro_team_colors (adından varsayılan renk).

create table if not exists public.pro_matches (
  fixture_id bigint primary key,
  league_id int not null,
  league_name text not null default '',
  kickoff timestamptz not null,
  status text not null default 'NS',
  elapsed int,
  home_id int,
  home_name text not null default '',
  away_id int,
  away_name text not null default '',
  home_goals int,
  away_goals int,
  events jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);
create index if not exists pro_matches_kickoff_idx on public.pro_matches (kickoff);
alter table public.pro_matches enable row level security;
drop policy if exists pro_matches_read on public.pro_matches;
create policy pro_matches_read on public.pro_matches
  for select to anon, authenticated using (true);
grant select on public.pro_matches to anon, authenticated;

create table if not exists public.pro_team_colors (
  team_id int primary key,
  name text not null default '',
  c1 text,
  c2 text
);
alter table public.pro_team_colors enable row level security;
drop policy if exists pro_team_colors_read on public.pro_team_colors;
create policy pro_team_colors_read on public.pro_team_colors
  for select to anon, authenticated using (true);
grant select on public.pro_team_colors to anon, authenticated;

create table if not exists public.pro_sync_requests (
  id bigint primary key,
  kind text not null,
  created_at timestamptz not null default now(),
  processed boolean not null default false
);
alter table public.pro_sync_requests enable row level security;
revoke all on public.pro_sync_requests from anon, authenticated;

insert into public.app_settings (key, value) values
  ('pro_leagues', '[203]'::jsonb),
  ('pro_priority_teams', '[645, 611, 549, 998]'::jsonb),
  ('pro_daily_budget', '85'::jsonb),
  ('pro_min_interval', '2'::jsonb)
on conflict (key) do nothing;

-- Takım adından varsayılan iki renk (bilinmeyende null: uygulama gri çizer).
create or replace function public.pro_default_colors(p_name text, out c1 text, out c2 text)
language sql
immutable
set search_path to ''
as $$
  select x.a, x.b
    from (values
      (1, 'galatasaray', '#A90432', '#FDB912'),
      (2, 'fenerbah', '#0A1F5C', '#FFED00'),
      (3, 'beşiktaş', '#111111', '#FFFFFF'),
      (3, 'besiktas', '#111111', '#FFFFFF'),
      (4, 'trabzon', '#6A0F2B', '#48A9DF'),
      (5, 'başakşehir', '#E7631A', '#0F2B4F'),
      (5, 'basaksehir', '#E7631A', '#0F2B4F'),
      (6, 'samsun', '#D7141A', '#FFFFFF'),
      (6, 'göztepe', '#FFD200', '#D7141A'),
      (6, 'goztepe', '#FFD200', '#D7141A'),
      (6, 'kasımpaşa', '#1A3A8F', '#FFFFFF'),
      (6, 'kasimpasa', '#1A3A8F', '#FFFFFF'),
      (6, 'nçlerbirli', '#D7141A', '#111111'),
      (6, 'genclerbirligi', '#D7141A', '#111111'),
      (6, 'gaziantep', '#D7141A', '#111111'),
      (6, 'amed', '#00843D', '#D7141A'),
      (6, 'rize', '#00843D', '#1A3A8F'),
      (6, 'kocaeli', '#00843D', '#111111'),
      (6, 'konya', '#00843D', '#FFFFFF'),
      (6, 'antalya', '#D7141A', '#FFFFFF'),
      (6, 'alanya', '#FF8200', '#00843D'),
      (6, 'kayseri', '#D7141A', '#FFD200'),
      (6, 'eyüp', '#7B2D8E', '#FFD200'),
      (6, 'eyup', '#7B2D8E', '#FFD200'),
      (6, 'sivas', '#D7141A', '#FFFFFF'),
      (6, 'hatay', '#8B0000', '#FFFFFF'),
      (6, 'bodrum', '#00843D', '#FFFFFF'),
      (6, 'karagümrük', '#D7141A', '#111111'),
      (6, 'karagumruk', '#D7141A', '#111111'),
      (6, 'adana demir', '#1A3A8F', '#48A9DF'),
      (6, 'ankarag', '#1A3A8F', '#FFD200'),
      (6, 'bandırma', '#D7141A', '#FFFFFF'),
      (6, 'bandirma', '#D7141A', '#FFFFFF'),
      (6, 'bolu', '#D7141A', '#FFFFFF'),
      (6, 'sarıyer', '#1A3A8F', '#FFFFFF'),
      (6, 'sariyer', '#1A3A8F', '#FFFFFF'),
      (6, 'stanbulspor', '#FFD200', '#111111'),
      (6, 'manisa', '#111111', '#FFFFFF'),
      (6, 'erzurum', '#1A3A8F', '#FFFFFF'),
      (6, 'pendik', '#D7141A', '#FFFFFF'),
      (6, 'çorum', '#D7141A', '#111111'),
      (6, 'corum', '#D7141A', '#111111'),
      (6, 'sakarya', '#00843D', '#111111'),
      (6, 'ümraniye', '#D7141A', '#1A3A8F'),
      (6, 'umraniye', '#D7141A', '#1A3A8F')
    ) x(o, k, a, b)
   where lower(coalesce(p_name, '')) like '%' || x.k || '%'
   order by x.o
   limit 1
$$;

-- API yanıtındaki maçları yazar (yalnız seçili ligler). Canlı yanıtta
-- olaylar da yazılır (kısaltılmış: m dakika, x uzatma, t takım, type,
-- d ayrıntı, p oyuncu, a asist / giren oyuncu).
create or replace function public.pro_upsert_fixtures(p_list jsonb, p_with_events boolean, p_leagues int[])
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  insert into public.pro_matches as pm (
    fixture_id, league_id, league_name, kickoff, status, elapsed,
    home_id, home_name, away_id, away_name, home_goals, away_goals,
    events, updated_at)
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
$$;
revoke all on function public.pro_upsert_fixtures(jsonb, boolean, int[]) from public, anon, authenticated;

create or replace function public.pro_sync_tick()
returns void
language plpgsql
security definer
set search_path to ''
as $$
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
    perform public.pro_upsert_fixtures(v_json -> 'response', r.kind = 'live', v_leagues);
  end loop;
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
    url := 'https://v3.football.api-sports.io/fixtures?live='
           || array_to_string(v_leagues, '-'),
    headers := jsonb_build_object('x-apisports-key', v_key),
    timeout_milliseconds := 20000) into v_new;
  insert into public.pro_sync_requests (id, kind) values (v_new, 'live');
exception when others then
  raise warning 'pro_sync_tick: %', sqlerrm;
end;
$$;
revoke all on function public.pro_sync_tick() from public, anon, authenticated;

select cron.schedule('pro-sync', '* * * * *', 'select public.pro_sync_tick()');
