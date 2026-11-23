-- Profesyonel ligler puan durumu (büyük 5 lig) — football-data.org ücretsiz
-- paket (güncel sezon puan durumu; dakikada 10 istek). API-Football ücretsiz
-- pakette güncel sezon puan durumu yok.
-- Sunucu 10 dakikada bir pro_standings_tick: önce gelen yanıtları işler,
-- sonra gerekiyorsa lig başına tek istek atar (pg_net):
--   * hiç kayıt yoksa ya da son istek 24 saatten eskiyse;
--   * ligde son 3 saatte biten (pro_matches) maç varsa en çok 30 dakikada bir.
-- Anahtar app_private_settings footballdata_key; boşsa hiçbir şey yapılmaz.
-- Ligler app_settings pro_standings_leagues: {API-Football lig id: kod}.
-- Uygulama yalnız pro_standings tablosunu okur (herkese açık veri).
-- Logo yok: renk sunucuda hesaplanır (pro_team_colors adla, yoksa adından
-- varsayılan renk).

create table if not exists public.pro_standings (
  league_id int not null,
  team_id int not null,
  position int not null,
  team_name text not null default '',
  short_name text not null default '',
  played int not null default 0,
  won int not null default 0,
  draw int not null default 0,
  lost int not null default 0,
  gf int not null default 0,
  ga int not null default 0,
  gd int not null default 0,
  points int not null default 0,
  form text,
  c1 text,
  c2 text,
  updated_at timestamptz not null default now(),
  primary key (league_id, team_id)
);
alter table public.pro_standings enable row level security;
drop policy if exists pro_standings_read on public.pro_standings;
create policy pro_standings_read on public.pro_standings
  for select to anon, authenticated using (true);
grant select on public.pro_standings to anon, authenticated;

create table if not exists public.pro_standings_requests (
  id bigint primary key,
  league_id int not null,
  created_at timestamptz not null default now(),
  processed boolean not null default false
);
alter table public.pro_standings_requests enable row level security;
revoke all on public.pro_standings_requests from anon, authenticated;

insert into public.app_settings (key, value) values
  ('pro_standings_enabled', 'true'::jsonb),
  ('pro_standings_leagues',
   '{"39": "PL", "140": "PD", "135": "SA", "78": "BL1", "61": "FL1"}'::jsonb)
on conflict (key) do nothing;

-- Karşılaştırma için sade ad (küçük harf, aksansız, tire → boşluk).
create or replace function public.pro_norm_name(p text)
returns text
language sql
immutable
set search_path to ''
as $$
  select trim(translate(lower(coalesce(p, '')),
                        'öüäéèêëáàâíìîóòôúùûñçãõ-.',
                        'ouaeeeeaaaiiiooouuuncao  '))
$$;

-- Puan durumu satırının rengi: API-Football takım rengi (aynı adla),
-- yoksa adından varsayılan renk; ikisi de yoksa null (uygulama gri).
create or replace function public.pro_standing_colors(p_name text, p_short text, out c1 text, out c2 text)
language plpgsql
stable
set search_path to ''
as $$
begin
  select t.c1, t.c2 into c1, c2
    from public.pro_team_colors t
   where t.c1 is not null
     and public.pro_norm_name(t.name) in (public.pro_norm_name(p_short),
                                          public.pro_norm_name(p_name))
   limit 1;
  if c1 is not null then
    return;
  end if;
  select d.c1, d.c2 into c1, c2 from public.pro_default_colors(public.pro_norm_name(p_name)) d;
  if c1 is null then
    select d.c1, d.c2 into c1, c2 from public.pro_default_colors(p_name) d;
  end if;
end;
$$;

-- Bir ligin tablosunu yanıttan yazar (eskisinin yerine).
create or replace function public.pro_standings_store(p_league int, p_json jsonb)
returns void
language plpgsql
security definer
set search_path to ''
as $$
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
    lost, gf, ga, gd, points, form, c1, c2, updated_at)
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
         now()
    from jsonb_array_elements(v_table) x
    cross join lateral public.pro_standing_colors(x #>> '{team,name}', x #>> '{team,shortName}') c
   where x #>> '{team,id}' is not null;
end;
$$;
revoke all on function public.pro_standings_store(int, jsonb) from public, anon, authenticated;

create or replace function public.pro_standings_tick()
returns void
language plpgsql
security definer
set search_path to ''
as $$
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
          and v_last < now() - interval '1 hour'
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
$$;
revoke all on function public.pro_standings_tick() from public, anon, authenticated;

select cron.schedule('pro-standings', '3-59/10 * * * *', 'select public.pro_standings_tick()');
