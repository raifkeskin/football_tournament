-- Fikstür kurası v2 (Champions +45): play-off canlı kura motoru üzerinde
-- "fixture" türü. Her grup bir torba; kartlar 1. haftanın maçlarıdır. Çekilen
-- takım fikstür numarasına yerleşir; kura bitince bütün fikstür numaralardan
-- (çember yöntemi, ev sahibi dengeli) kurulur ve maçlar tarihsiz yazılır.
--
-- Kurallar:
--  * Yalnız hiç maçı olmayan (fikstürsüz) sezonda.
--  * Saat gelince kura kendiliğinden başlamaz: yetkili Başlat'a basar;
--    sonra otomatik (sunucu) ya da manuel (yetkili her topu çeker).
--  * Yönetim tek kişide (kura_control), maç yönetimi gibi devirli.
--    İzleyiciler yöneteni görmez (bilgi yalnız yetkililere dönen RPC'de).
--  * Eski uygulama sürümleri: playoff_kura_live / _upcoming yalnız play-off
--    döndürür (eski bant fikstür kurasını göstermez); yeni sürüm *_all.
--
-- Geri alma: supabase/manual/rollback_20270101120000_fixture_kura.sql

-- ------------------------------------------------------------------ tablo

alter table public.playoff_live_draws
  add column if not exists kind text not null default 'playoff';

do $$
begin
  if not exists (select 1 from pg_constraint
                  where conname = 'playoff_live_draws_kind_check') then
    alter table public.playoff_live_draws
      add constraint playoff_live_draws_kind_check
      check (kind in ('playoff', 'fixture'));
  end if;
  if not exists (select 1 from pg_constraint
                  where conname = 'playoff_live_draws_bracket_kind_check') then
    alter table public.playoff_live_draws
      add constraint playoff_live_draws_bracket_kind_check
      check (kind = 'fixture' or bracket_id is not null);
  end if;
end $$;

alter table public.playoff_live_draws alter column bracket_id drop not null;

create index if not exists playoff_live_draws_fixture_idx
  on public.playoff_live_draws (season_id, created_at desc) where kind = 'fixture';

-- Tek kişilik yönetim (maç yönetimi gibi).
create table if not exists public.kura_control (
  draw_id uuid primary key references public.playoff_live_draws(id) on delete cascade,
  user_id uuid not null,
  since timestamptz not null default now(),
  seen_at timestamptz not null default now(),
  req_user uuid,
  req_at timestamptz
);
alter table public.kura_control enable row level security;
revoke all on public.kura_control from public, anon, authenticated;

-- ------------------------------------------------------------ yardımcılar

-- Fikstür kurasını yönetebilir: admin, turnuva sahibi, sezonun bölge sorumlusu.
create or replace function public.fixture_kura__can_manage(p_season uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.owns_season(p_season) or exists (
    select 1 from public.region_owners ro
      join public.season_regions r on r.id = ro.region_id
     where r.season_id = p_season and ro.user_id = auth.uid());
$$;

-- Çember yöntemi şablonu (n çift; n sabit numara). Tur başına maçlar,
-- numaralarla. Ev sahibi kuralı en az "üst üste aynı yer" verir (n-2).
-- Tek sayıda takımda n numarası baydır (o turda rakibi bay geçer).
create or replace function public.fixture_kura__rounds(n int)
returns table (rnd int, ord int, home int, away int)
language plpgsql
immutable
set search_path to ''
as $$
declare
  m int := n - 1;
  r int;
  k int;
  x int;
  y int;
begin
  if n < 2 or n % 2 <> 0 then
    return;
  end if;
  for r in 0..m - 1 loop
    rnd := r + 1;
    ord := 1;
    if r % 2 = 0 then home := r + 1; away := n; else home := n; away := r + 1; end if;
    return next;
    for k in 1..(n / 2 - 1) loop
      x := (r + k) % m;
      y := ((r - k) % m + m) % m;
      ord := k + 1;
      if k % 2 = 1 then home := x + 1; away := y + 1; else home := y + 1; away := x + 1; end if;
      return next;
    end loop;
  end loop;
end;
$$;

-- Sezonun kura görünümü: gruplar (torbalar), 1. hafta kartları, takımlar.
create or replace function public.fixture_kura__config(p_season uuid, p_double boolean)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_palette text[] := array['#6bbf59', '#9b87e0', '#2ea8e0', '#e5393a',
                            '#f59e0b', '#ec4899', '#14b8a6', '#94a3b8'];
  s record;
  g record;
  v_groups jsonb := '[]'::jsonb;
  v_pools jsonb := '[]'::jsonb;
  v_ties jsonb := '[]'::jsonb;
  v_stages jsonb := '[]'::jsonb;
  v_teams jsonb;
  v_league jsonb;
  v_ids uuid[];
  v_count int;
  v_multi boolean;
  v_ungrouped int;
  n int;
  nn int;
  i int := 0;
  code text;
  stage_name text;
  v_slots jsonb;
  v_cards jsonb;
  v_rows int := 1;
  c record;
  k int;
begin
  select se.id, se.name, se.league_id into s
    from public.seasons se where se.id = p_season and se.deleted_at is null;
  if s.id is null then
    raise exception 'Sezon bulunamadı.';
  end if;

  select count(*) into v_count
    from public.groups gr
   where gr.season_id = p_season and gr.deleted_at is null
     and exists (select 1 from public.season_teams st
                  where st.group_id = gr.id and st.season_id = p_season
                    and st.withdrawn_at is null);
  select count(*) into v_ungrouped
    from public.season_teams st
   where st.season_id = p_season and st.withdrawn_at is null
     and (st.group_id is null
          or not exists (select 1 from public.groups gr
                          where gr.id = st.group_id and gr.deleted_at is null));
  if v_count > 0 and v_ungrouped > 0 then
    raise exception 'Gruba atanmamış % takım var; önce takımları gruplara ekleyin.', v_ungrouped;
  end if;
  v_multi := v_count > 1;

  for g in
    select gr.id, gr.name from public.groups gr
     where gr.season_id = p_season and gr.deleted_at is null
       and exists (select 1 from public.season_teams st
                    where st.group_id = gr.id and st.season_id = p_season
                      and st.withdrawn_at is null)
    union all
    select null::uuid, null::varchar where v_count = 0
    order by 2
  loop
    i := i + 1;
    code := 'G' || i;
    select array_agg(t.id order by t.name) into v_ids
      from public.season_teams st join public.teams t on t.id = st.team_id
     where st.season_id = p_season and st.withdrawn_at is null
       and (st.group_id = g.id or (g.id is null and st.group_id is null));
    n := coalesce(cardinality(v_ids), 0);
    if n < 2 then
      raise exception '% en az iki takım olmalı.',
        coalesce(nullif(trim(g.name), '') || ' grubunda', 'Sezonda');
    end if;
    nn := n + n % 2;
    stage_name := case
      when not v_multi then '1. Hafta'
      when g.name ilike '%grup%' then trim(g.name)
      else trim(g.name) || ' Grubu' end;
    v_stages := v_stages || jsonb_build_array(jsonb_build_object('no', i, 'name', stage_name));

    -- 1. hafta kartları: bay kartı (tek sayıda takımda) en sonda.
    v_cards := '[]'::jsonb;
    v_slots := '[]'::jsonb;
    k := 0;
    for c in
      select r.home, r.away, (n % 2 = 1 and (r.home = nn or r.away = nn)) as bye
        from public.fixture_kura__rounds(nn) r
       where r.rnd = 1
       order by (n % 2 = 1 and (r.home = nn or r.away = nn)), r.ord
    loop
      if c.bye then
        v_cards := v_cards || jsonb_build_array(jsonb_build_object(
          'code', code || '-B', 'label', 'Bay Geçen', 'stage', i, 'y', k,
          'h', jsonb_build_object('t', 'pool', 'pool', code,
                                  'pos', case when c.home = nn then c.away else c.home end),
          'a', jsonb_build_object('t', 'bye')));
        v_slots := v_slots || jsonb_build_array(jsonb_build_object(
          'tie', code || '-B', 'side', 'h',
          'pos', case when c.home = nn then c.away else c.home end, 'src', null));
      else
        k := k + 1;
        v_cards := v_cards || jsonb_build_array(jsonb_build_object(
          'code', code || '-M' || k, 'label', k || '. Maç', 'stage', i, 'y', k - 1,
          'h', jsonb_build_object('t', 'pool', 'pool', code, 'pos', c.home),
          'a', jsonb_build_object('t', 'pool', 'pool', code, 'pos', c.away)));
        v_slots := v_slots || jsonb_build_array(
          jsonb_build_object('tie', code || '-M' || k, 'side', 'h', 'pos', c.home, 'src', null),
          jsonb_build_object('tie', code || '-M' || k, 'side', 'a', 'pos', c.away, 'src', null));
      end if;
    end loop;
    v_rows := greatest(v_rows, jsonb_array_length(v_cards));
    v_ties := v_ties || v_cards;

    v_pools := v_pools || jsonb_build_array(jsonb_build_object(
      'code', code, 'stage', i, 'no', i,
      'name', case when v_multi then stage_name end,
      'color', v_palette[1 + (i - 1) % cardinality(v_palette)],
      'lo', 0, 'hi', 0, 'card', 'seq',
      'members', (select jsonb_agg(jsonb_build_object('idx', o - 1, 'seed', 0, 'team_id', x)
                                   order by o)
                    from unnest(v_ids) with ordinality q(x, o)),
      'slots', v_slots));
    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'code', code, 'group_id', g.id, 'name', stage_name, 'n', n));
  end loop;

  select coalesce(jsonb_object_agg(t.id, jsonb_strip_nulls(jsonb_build_object(
           'name', t.name,
           'short', nullif(trim(coalesce(t.short_name, '')), ''),
           'logo', nullif(trim(coalesce(t.logo_url, '')), '')))), '{}'::jsonb)
    into v_teams
    from public.season_teams st join public.teams t on t.id = st.team_id
   where st.season_id = p_season and st.withdrawn_at is null;

  select jsonb_strip_nulls(jsonb_build_object(
           'name', l.name, 'logo', nullif(trim(coalesce(l.logo_url, '')), '')))
    into v_league
    from public.leagues l where l.id = s.league_id;

  return jsonb_build_object(
    'v', 2,
    'kind', 'fixture',
    'name', 'Fikstür Kurası',
    'season', s.name,
    'league', v_league,
    'ranked', false,
    'rows', v_rows,
    'stages', v_stages,
    'ties', v_ties,
    'pools', v_pools,
    'ranking', '[]'::jsonb,
    'teams', v_teams,
    'fixture', jsonb_build_object('double', coalesce(p_double, false),
                                  'start_week', 1, 'groups', v_groups));
end;
$$;

-- Fikstüre uygun mu: hiç maçı olmayan sezon.
create or replace function public.fixture_kura__check(p_season uuid)
returns void
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if exists (select 1 from public.matches where season_id = p_season) then
    raise exception 'Bu sezonun fikstürü var; kura yalnız fikstürsüz sezonda çekilir.';
  end if;
end;
$$;

-- Kura bitti (gerçek): numaralardan fikstür, maçlar tarihsiz.
create or replace function public.fixture_kura__finalize(d public.playoff_live_draws)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_league uuid;
  v_double boolean := coalesce((d.config -> 'fixture' ->> 'double')::boolean, false);
  v_start int := coalesce((d.config -> 'fixture' ->> 'start_week')::int, 1);
  gr jsonb;
  pl jsonb;
  v_num jsonb;   -- numara → takım
  n int;
  nn int;
begin
  perform public.fixture_kura__check(d.season_id);
  select league_id into v_league from public.seasons where id = d.season_id;
  for gr in select x from jsonb_array_elements(d.config -> 'fixture' -> 'groups') x loop
    select p into pl from jsonb_array_elements(d.config -> 'pools') p
     where p ->> 'code' = gr ->> 'code';
    -- Açılan toplar: (idx, kart, taraf) → kartın o tarafındaki numara.
    select jsonb_object_agg(sl ->> 'pos', mm ->> 'team_id') into v_num
      from jsonb_array_elements(d.plan) with ordinality q(p, o)
      join jsonb_array_elements(pl -> 'slots') sl
        on sl ->> 'tie' = q.p ->> 'tie' and sl ->> 'side' = q.p ->> 'side'
      join jsonb_array_elements(pl -> 'members') mm
        on (mm ->> 'idx')::int = (q.p ->> 'idx')::int
     where d.config -> 'steps' -> (q.o::int - 1) ->> 'pool' = gr ->> 'code';
    n := (gr ->> 'n')::int;
    nn := n + n % 2;
    if (select count(*) from jsonb_object_keys(coalesce(v_num, '{}'::jsonb))) <> n then
      raise exception 'Fikstür numaraları eksik (%).', gr ->> 'code';
    end if;
    insert into public.matches (league_id, season_id, group_id, home_team_id, away_team_id,
                                home_score, away_score, week, status)
    select v_league, d.season_id, nullif(gr ->> 'group_id', '')::uuid,
           (v_num ->> (case when h then r.home else r.away end)::text)::uuid,
           (v_num ->> (case when h then r.away else r.home end)::text)::uuid,
           0, 0,
           v_start - 1 + r.rnd + case when h then 0 else nn - 1 end,
           'notStarted'
      from public.fixture_kura__rounds(nn) r
     cross join (select true as h union all select false where v_double) half
     where r.home <= n and r.away <= n
     order by 7, r.ord;
  end loop;
  update public.seasons set is_double_round = v_double
   where id = d.season_id and is_double_round is distinct from v_double;
end;
$$;

-- Fikstür kurası haberleri (yalnız gerçek kura).
create or replace function public.fixture_kura__news(d public.playoff_live_draws, p_kind text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_name text := coalesce(nullif(trim(d.config ->> 'season'), ''), 'Sezon');
  v_link text := 'https://yonetim.ligmasasi.com/kura/' || d.id;
  v_head text;
  v_body text;
  v_id uuid;
  v_lines text := '';
  v_stage int := 0;
  t jsonb;
  v_h text;
  v_a text;
  v_multi boolean := jsonb_array_length(d.config -> 'stages') > 1;
begin
  if d.mode <> 'real' then
    return;
  end if;
  if p_kind = 'schedule' then
    v_head := 'Canlı Kura: ' || v_name || ' Fikstürü';
    v_body := v_name || ' fikstür kurası canlı çekilecek.' || E'\n'
              || 'Kura saati: ' || public.playoff_kura__when(d.scheduled_at) || E'\n'
              || 'Kurayı uygulamadan ya da web''den canlı izleyebilirsiniz.';
    if d.news_id is not null
       and exists (select 1 from public.news where id = d.news_id) then
      update public.news
         set headline = v_head, content = v_head || E'\n' || v_body,
             is_published = true, link_url = v_link, updated_at = now()
       where id = d.news_id;
    else
      insert into public.news (season_id, headline, content, is_published,
                               auto_kind, link_url)
      values (d.season_id, v_head, v_head || E'\n' || v_body, true,
              'playoff_kura', v_link)
      returning id into v_id;
      update public.playoff_live_draws set news_id = v_id where id = d.id;
    end if;
  elsif p_kind = 'live' then
    if d.news_id is null then
      return;
    end if;
    v_head := 'Canlı Kura Başladı: ' || v_name || ' Fikstürü';
    update public.news
       set headline = v_head,
           content = v_head || E'\n' || v_name
                     || ' fikstür kurası şu an canlı. İzlemek için bağlantıyı açın.',
           updated_at = now()
     where id = d.news_id;
  elsif p_kind = 'cancel' then
    if d.news_id is not null then
      update public.news set is_published = false, updated_at = now()
       where id = d.news_id;
    end if;
  elsif p_kind = 'done' then
    for t in
      select x from jsonb_array_elements(d.config -> 'ties') x
       where x -> 'a' ->> 't' = 'pool'
       order by (x ->> 'stage')::int, (x ->> 'y')::numeric
    loop
      if v_multi and (t ->> 'stage')::int <> v_stage then
        v_stage := (t ->> 'stage')::int;
        v_lines := v_lines || E'\n' || upper(replace(replace(coalesce(
          (select s ->> 'name' from jsonb_array_elements(d.config -> 'stages') s
            where (s ->> 'no')::int = v_stage), ''), 'i', 'İ'), 'ı', 'I')) || E'\n';
      end if;
      select tm.name into v_h
        from jsonb_array_elements(d.plan) p
        join jsonb_array_elements(d.config -> 'pools') pl on pl ->> 'code' = t -> 'h' ->> 'pool'
        join jsonb_array_elements(pl -> 'members') mm on (mm ->> 'idx')::int = (p ->> 'idx')::int
        join public.teams tm on tm.id::text = mm ->> 'team_id'
       where p ->> 'tie' = t ->> 'code' and p ->> 'side' = 'h' limit 1;
      select tm.name into v_a
        from jsonb_array_elements(d.plan) p
        join jsonb_array_elements(d.config -> 'pools') pl on pl ->> 'code' = t -> 'a' ->> 'pool'
        join jsonb_array_elements(pl -> 'members') mm on (mm ->> 'idx')::int = (p ->> 'idx')::int
        join public.teams tm on tm.id::text = mm ->> 'team_id'
       where p ->> 'tie' = t ->> 'code' and p ->> 'side' = 'a' limit 1;
      v_lines := v_lines || coalesce(v_h, '?') || ' – ' || coalesce(v_a, '?') || E'\n';
    end loop;
    v_head := v_name || ' Fikstürü Belli Oldu';
    insert into public.news (season_id, headline, content, is_published,
                             auto_kind, link_url)
    values (d.season_id, v_head,
            v_head || E'\n' || 'Canlı kurada fikstür çekildi. 1. hafta maçları:' || E'\n'
              || rtrim(v_lines, E'\n'),
            true, 'playoff_kura', v_link);
    if d.news_id is not null then
      update public.news set is_published = false, updated_at = now()
       where id = d.news_id;
    end if;
  end if;
exception when others then
  raise warning 'fikstür kura haberi: %', sqlerrm;
end;
$$;

-- ------------------------------------------------------------- durum

create or replace function public.playoff_kura__brief(d public.playoff_live_draws)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'kind', d.kind,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'name', d.config ->> 'name',
    'season', d.config ->> 'season',
    'league', d.config -> 'league' ->> 'name',
    'league_logo', d.config -> 'league' ->> 'logo',
    'mode', d.mode,
    'status', d.status,
    'scheduled_at', d.scheduled_at,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps')));
$$;

create or replace function public.playoff_kura__state(d public.playoff_live_draws, p_config boolean)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'kind', d.kind,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'mode', d.mode,
    'status', d.status,
    'audience', d.audience,
    'auto', d.auto,
    'seq', d.seq,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps'),
    'filled', d.filled,
    'scheduled_at', d.scheduled_at,
    'started_at', d.started_at,
    'revealed', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'i', o - 1,
               'pool', d.config -> 'steps' -> (o::int - 1) ->> 'pool',
               'idx', (p ->> 'idx')::int,
               'tie', p ->> 'tie',
               'side', p ->> 'side') order by o), '[]'::jsonb)
        from jsonb_array_elements(d.plan) with ordinality q(p, o)
       where o <= d.step),
    'updated_at', d.updated_at,
    'config', case when p_config then d.config end));
$$;

create or replace function public.playoff_kura_can_view(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1 from public.playoff_live_draws d
     where d.id = p_id
       and (public.owns_season(d.season_id)
            or (d.kind = 'fixture' and public.fixture_kura__can_manage(d.season_id))
            or (d.audience = 'all' and public.can_view_season(d.season_id))));
$$;

create or replace function public.playoff_kura_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
begin
  select * into d from public.playoff_live_draws where id = p_id;
  if not found or not public.playoff_kura_can_view(p_id) then
    return null;
  end if;
  return public.playoff_kura__state(d, true)
         || jsonb_build_object('can_control',
              case when d.kind = 'fixture' then public.fixture_kura__can_manage(d.season_id)
                   else public.owns_season(d.season_id) end);
end;
$$;

-- Eski sürümler: yalnız play-off.
create or replace function public.playoff_kura_live(p_season uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.created_at desc), '[]'::jsonb)
    from public.playoff_live_draws d
   where d.season_id = p_season and d.kind = 'playoff'
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

create or replace function public.playoff_kura_upcoming(p_league uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.scheduled_at, d.created_at desc),
                  '[]'::jsonb)
    from public.playoff_live_draws d
    join public.seasons s on s.id = d.season_id and s.deleted_at is null
   where s.league_id = p_league and d.kind = 'playoff'
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

-- Yeni sürüm: bütün kura türleri.
create or replace function public.playoff_kura_live_all(p_season uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.created_at desc), '[]'::jsonb)
    from public.playoff_live_draws d
   where d.season_id = p_season
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

create or replace function public.playoff_kura_upcoming_all(p_league uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.scheduled_at, d.created_at desc),
                  '[]'::jsonb)
    from public.playoff_live_draws d
    join public.seasons s on s.id = d.season_id and s.deleted_at is null
   where s.league_id = p_league
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$$;

-- ---------------------------------------------------------- yönetim (tek kişi)

create or replace function public.kura_control_state(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  c public.kura_control;
  v_me uuid := auth.uid();
  v_season uuid;
  v_online boolean;
  v_req_expired boolean;
begin
  select season_id into v_season from public.playoff_live_draws where id = p_id;
  if v_season is null or not public.fixture_kura__can_manage(v_season) then
    raise exception 'Bu kurayı yönetme yetkiniz yok.' using errcode = '42501';
  end if;
  update public.kura_control set seen_at = now()
   where draw_id = p_id and user_id = v_me
  returning * into c;
  if c.draw_id is null then
    select * into c from public.kura_control where draw_id = p_id;
  end if;
  v_online := c.seen_at > now() - interval '2 minutes';
  v_req_expired := c.req_at is not null and c.req_at < now() - interval '30 seconds';
  return jsonb_build_object(
    'controller', c.user_id,
    'controller_name', case when c.user_id is not null then public.person_display_name(c.user_id) end,
    'online', coalesce(v_online, false),
    'mine', c.user_id = v_me,
    'req_name', case when c.req_user is not null and not coalesce(v_req_expired, false)
                     then public.person_display_name(c.req_user) end,
    'req_left', case when c.req_at is not null and not coalesce(v_req_expired, false)
                     then greatest(0, 30 - extract(epoch from now() - c.req_at)::int) end,
    'req_mine', coalesce(c.req_user = v_me, false) and not coalesce(v_req_expired, false),
    'can_force', coalesce(c.user_id is not null and c.user_id <> v_me
                 and (not coalesce(v_online, false)
                      or coalesce(c.req_user = v_me and v_req_expired, false)), false));
end;
$$;

-- take | request | approve | deny | release
create or replace function public.kura_control(p_id uuid, p_action text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  c public.kura_control;
  v_me uuid := auth.uid();
  v_season uuid;
begin
  select season_id into v_season from public.playoff_live_draws where id = p_id;
  if v_season is null or not public.fixture_kura__can_manage(v_season) then
    raise exception 'Bu kurayı yönetme yetkiniz yok.' using errcode = '42501';
  end if;
  select * into c from public.kura_control where draw_id = p_id for update;

  if p_action = 'request' and c.draw_id is not null and c.user_id <> v_me
     and c.seen_at > now() - interval '2 minutes' then
    if c.req_user is not null and c.req_user <> v_me
       and c.req_at > now() - interval '30 seconds' then
      raise exception '% devir istedi; biraz sonra tekrar deneyin.',
        public.person_display_name(c.req_user);
    end if;
    if not coalesce(c.req_user = v_me and c.req_at < now() - interval '30 seconds', false) then
      update public.kura_control set req_user = v_me, req_at = now() where draw_id = p_id;
      return public.kura_control_state(p_id);
    end if;
    p_action := 'take';  -- isteğe 30 sn cevap gelmedi: devralır
  end if;

  if p_action in ('take', 'request') then
    if c.draw_id is not null and c.user_id <> v_me
       and c.seen_at > now() - interval '2 minutes'
       and not coalesce(c.req_user = v_me and c.req_at < now() - interval '30 seconds', false) then
      raise exception 'Kurayı % yönetiyor; devir isteyin.', public.person_display_name(c.user_id);
    end if;
    insert into public.kura_control (draw_id, user_id, since, seen_at)
    values (p_id, v_me, now(), now())
    on conflict (draw_id) do update
      set user_id = v_me,
          since = case when public.kura_control.user_id = v_me
                       then public.kura_control.since else now() end,
          seen_at = now(), req_user = null, req_at = null;
  elsif p_action in ('approve', 'deny') then
    if c.draw_id is null or c.user_id <> v_me then
      raise exception 'Kurayı siz yönetmiyorsunuz.';
    end if;
    if p_action = 'approve' and c.req_user is not null then
      update public.kura_control
         set user_id = c.req_user, since = now(), seen_at = now(), req_user = null, req_at = null
       where draw_id = p_id;
    else
      update public.kura_control set req_user = null, req_at = null where draw_id = p_id;
    end if;
  elsif p_action = 'release' then
    delete from public.kura_control where draw_id = p_id and user_id = v_me;
  else
    raise exception 'Bilinmeyen işlem.';
  end if;
  return public.kura_control_state(p_id);
end;
$$;

-- ---------------------------------------------------------- planla / başlat

-- Yetkilinin fikstür kurası bilgisi (Kura Çek ekranı).
create or replace function public.fixture_kura_info(p_season uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_cfg jsonb;
  v_err text;
  v_double boolean;
begin
  if not public.fixture_kura__can_manage(p_season) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select coalesce(is_double_round, false) into v_double from public.seasons where id = p_season;
  begin
    perform public.fixture_kura__check(p_season);
    v_cfg := public.fixture_kura__config(p_season, v_double);
  exception when others then
    v_err := sqlerrm;
  end;
  return jsonb_strip_nulls(jsonb_build_object(
    'eligible', v_err is null,
    'reason', v_err,
    'double', v_double,
    'groups', v_cfg -> 'fixture' -> 'groups',
    'kura', (select jsonb_build_object('id', d.id, 'mode', d.mode, 'status', d.status,
                                       'auto', d.auto, 'scheduled_at', d.scheduled_at,
                                       'double', (d.config -> 'fixture' ->> 'double')::boolean)
               from public.playoff_live_draws d
              where d.season_id = p_season and d.kind = 'fixture'
                and d.status in ('scheduled', 'live')
              order by (d.mode = 'real') desc, d.created_at desc limit 1)));
end;
$$;

-- Gerçek kurayı planlar (varsa saati/ayarları günceller; link aynı kalır).
create or replace function public.fixture_kura_schedule(
  p_season uuid, p_at timestamptz, p_double boolean, p_auto boolean)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_cfg jsonb;
  d public.playoff_live_draws;
begin
  if not public.fixture_kura__can_manage(p_season) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if p_at is null or p_at < now() then
    raise exception 'Kura saati ileri bir zaman olmalı.';
  end if;
  perform public.fixture_kura__check(p_season);
  if exists (select 1 from public.playoff_live_draws
              where season_id = p_season and kind = 'fixture'
                and mode = 'real' and status = 'live') then
    raise exception 'Bu sezonun fikstür kurası sürüyor.';
  end if;
  v_cfg := public.fixture_kura__config(p_season, p_double);
  v_cfg := v_cfg || jsonb_build_object('steps', public.playoff_kura__plan(v_cfg) -> 'steps');

  select * into d from public.playoff_live_draws
   where season_id = p_season and kind = 'fixture' and status = 'scheduled' and mode = 'real'
   order by created_at desc limit 1
   for update;
  if found then
    update public.playoff_live_draws
       set scheduled_at = p_at, config = v_cfg, auto = coalesce(p_auto, false),
           seq = seq + 1, updated_at = now()
     where id = d.id
    returning * into d;
  else
    insert into public.playoff_live_draws (kind, bracket_id, season_id, mode, status,
                                           audience, config, plan, scheduled_at, auto)
    values ('fixture', null, p_season, 'real', 'scheduled', 'all',
            v_cfg, '[]'::jsonb, p_at, coalesce(p_auto, false))
    returning * into d;
    -- Planlayan yönetimi alır.
    insert into public.kura_control (draw_id, user_id) values (d.id, auth.uid())
    on conflict do nothing;
  end if;
  perform public.fixture_kura__news(d, 'schedule');
  select * into d from public.playoff_live_draws where id = d.id;
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true);
end;
$$;

-- Prova: hemen, yalnız yetkililere; sonuç kaydedilmez.
create or replace function public.fixture_kura_prova(p_season uuid, p_double boolean, p_auto boolean)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_cfg jsonb;
  v_p jsonb;
  d public.playoff_live_draws;
begin
  if not public.fixture_kura__can_manage(p_season) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  perform public.fixture_kura__check(p_season);
  update public.playoff_live_draws
     set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
   where season_id = p_season and kind = 'fixture' and mode = 'prova'
     and status in ('scheduled', 'live');
  v_cfg := public.fixture_kura__config(p_season, p_double);
  v_p := public.playoff_kura__plan(v_cfg);
  insert into public.playoff_live_draws (kind, bracket_id, season_id, mode, status, audience,
                                         config, plan, started_at, auto)
  values ('fixture', null, p_season, 'prova', 'live', 'staff',
          v_cfg || jsonb_build_object('steps', v_p -> 'steps'), v_p -> 'plan', now(),
          coalesce(p_auto, false))
  returning * into d;
  insert into public.kura_control (draw_id, user_id) values (d.id, auth.uid());
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true) || jsonb_build_object('can_control', true);
end;
$$;

-- ---------------------------------------------------------- adımlar

create or replace function public.playoff_kura_act(p_id uuid, p_action text, p_seq integer default null)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
  b public.playoff_brackets;
  v_total int;
  v_pool text;
  v_cfg jsonb;
  v_p jsonb;
  pv jsonb;
  v_order int[];
  v_fx boolean;
  v_tick boolean := coalesce(current_setting('kura.tick', true), '') = 'on';
begin
  select * into d from public.playoff_live_draws where id = p_id for update;
  if not found then
    raise exception 'Kura bulunamadı.';
  end if;
  v_fx := d.kind = 'fixture';
  if v_fx then
    if not v_tick and not public.fixture_kura__can_manage(d.season_id) then
      raise exception 'Kurayı yalnızca yetkililer yönetebilir.' using errcode = '42501';
    end if;
    -- Tek kişi: yönetim kimdeyse o ilerletir (sunucu otomatiği hariç).
    if not v_tick and not exists (select 1 from public.kura_control
                                   where draw_id = p_id and user_id = auth.uid()) then
      if exists (select 1 from public.kura_control
                  where draw_id = p_id and seen_at > now() - interval '2 minutes') then
        raise exception 'Kurayı başka bir yetkili yönetiyor; devir isteyin.'
          using errcode = '42501';
      end if;
      insert into public.kura_control (draw_id, user_id) values (p_id, auth.uid())
      on conflict (draw_id) do update
        set user_id = auth.uid(), since = now(), seen_at = now(), req_user = null, req_at = null;
    end if;
  elsif not public.owns_season(d.season_id) then
    raise exception 'Kurayı yalnızca admin veya turnuva sahibi yönetebilir.'
      using errcode = '42501';
  end if;
  if p_seq is not null and p_seq <> d.seq then
    raise exception 'Kura başka bir ekrandan ilerletildi; ekran güncellendi.'
      using errcode = 'P0409';
  end if;

  if p_action = 'cancel' then
    if d.status not in ('scheduled', 'live') then
      raise exception 'Kura bitti.';
    end if;
    update public.playoff_live_draws
       set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
     where id = p_id
    returning * into d;
    if v_fx then
      perform public.fixture_kura__news(d, 'cancel');
    else
      insert into public.playoff_draw_log (bracket_id, action, payload)
      values (d.bracket_id, 'live_draw_cancel', jsonb_build_object('kura', d.id, 'step', d.step));
      perform public.playoff_kura__news(d, 'cancel');
    end if;
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, false);
  end if;

  if p_action in ('auto_on', 'auto_off') then
    if not v_fx then
      raise exception 'Bilinmeyen kura adımı.';
    end if;
    if d.status not in ('scheduled', 'live') then
      raise exception 'Kura bitti.';
    end if;
    update public.playoff_live_draws
       set auto = (p_action = 'auto_on'), seq = seq + 1,
           -- Açılınca sıradaki adım hemen değil, normal arayla gelir.
           updated_at = now()
     where id = p_id
    returning * into d;
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, false);
  end if;

  if p_action = 'begin' then
    if d.status <> 'scheduled' then
      raise exception 'Kura zaten başladı.' using errcode = 'P0409';
    end if;
    if v_fx then
      if d.scheduled_at > now() + interval '1 minute' and not public.is_admin() then
        raise exception 'Kura saati henüz gelmedi (%).', public.playoff_kura__when(d.scheduled_at);
      end if;
      perform public.fixture_kura__check(d.season_id);
      update public.playoff_live_draws
         set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
       where season_id = d.season_id and kind = 'fixture' and mode = 'prova' and status = 'live';
      v_cfg := public.fixture_kura__config(d.season_id,
                 coalesce((d.config -> 'fixture' ->> 'double')::boolean, false));
    else
      b := public.playoff__own(d.bracket_id);
      if jsonb_array_length(b.ranking) <> (b.definition ->> 'teams')::int then
        raise exception 'Sıralama eksik: önce takımları sıralayın.';
      end if;
      if d.mode = 'real' and b.draws <> '{}'::jsonb then
        raise exception 'Bu ağacın kurası çekildi; önce kurayı sıfırlayın.';
      end if;
      perform public.playoff_kura__close_provas(d.bracket_id);
      v_cfg := public.playoff_kura__config(b);
    end if;
    -- Sonuç şimdi kilitlenir.
    v_p := public.playoff_kura__plan(v_cfg);
    update public.playoff_live_draws
       set config = v_cfg || jsonb_build_object('steps', v_p -> 'steps'),
           plan = v_p -> 'plan', status = 'live', step = 0, filled = '[]'::jsonb,
           started_at = now(), seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
    if v_fx then
      perform public.fixture_kura__news(d, 'live');
    else
      insert into public.playoff_draw_log (bracket_id, action, payload)
      values (d.bracket_id, 'live_draw_start', jsonb_build_object('kura', d.id, 'mode', d.mode));
      perform public.playoff_kura__news(d, 'live');
    end if;
    perform public.playoff_kura__push(d);
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, true);
  end if;

  if d.status <> 'live' then
    raise exception 'Kura bitti.';
  end if;
  v_total := jsonb_array_length(d.config -> 'steps');
  if d.step >= v_total then
    raise exception 'Kura bitti.';
  end if;
  v_pool := d.config -> 'steps' -> d.step ->> 'pool';

  if p_action = 'fill' then
    if d.filled ? v_pool then
      raise exception 'Torba zaten dolu.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set filled = filled || jsonb_build_array(v_pool),
           seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
  elsif p_action = 'draw' then
    if not d.filled ? v_pool then
      raise exception 'Önce torba doldurulmalı.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set step = step + 1, seq = seq + 1, updated_at = now(),
           status = case when step + 1 >= v_total then 'done' else status end,
           ended_at = case when step + 1 >= v_total then now() end
     where id = p_id
    returning * into d;
    if d.status = 'done' and d.mode = 'real' then
      if v_fx then
        perform public.fixture_kura__finalize(d);
        perform public.fixture_kura__news(d, 'done');
      else
        for pv in select p from jsonb_array_elements(d.config -> 'pools') p
                   order by (p ->> 'stage')::int, (p ->> 'no')::int loop
          select array_agg((q.p ->> 'idx')::int order by (q.p ->> 'pos')::int)
            into v_order
            from jsonb_array_elements(d.plan) with ordinality q(p, o)
           where d.config -> 'steps' -> (q.o::int - 1) ->> 'pool' = pv ->> 'code';
          perform public.playoff_draw(d.bracket_id, pv ->> 'code', v_order);
        end loop;
        insert into public.playoff_draw_log (bracket_id, action, payload)
        values (d.bracket_id, 'live_draw_done', jsonb_build_object('kura', d.id));
        perform public.playoff_kura__news(d, 'done');
      end if;
    end if;
  else
    raise exception 'Bilinmeyen kura adımı.';
  end if;

  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, false);
end;
$$;

-- Sunucu otomatiği: fikstür kurası saatinde kendiliğinden başlamaz
-- (yetkili Başlat'a basar); başladıktan sonra otomatikse ilerletir.
create or replace function public.playoff_kura_tick()
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
  v_act text;
  n int := 0;
begin
  for d in
    select * from public.playoff_live_draws
     where auto
       and ((status = 'scheduled' and kind = 'playoff' and scheduled_at <= now())
            or (status = 'live'
                and updated_at <= now() - public.playoff_kura__pace(config, plan, step, filled)))
     order by created_at
  loop
    begin
      perform set_config('request.jwt.claim.sub', coalesce(d.created_by::text, ''), true);
      perform set_config('request.jwt.claims',
        json_build_object('sub', d.created_by, 'role', 'authenticated')::text, true);
      perform set_config('kura.tick', 'on', true);
      v_act := case
        when d.status = 'scheduled' then 'begin'
        when not d.filled ? (d.config -> 'steps' -> d.step ->> 'pool') then 'fill'
        else 'draw' end;
      perform public.playoff_kura_act(d.id, v_act, null);
      n := n + 1;
    exception when others then
      raise warning 'playoff kura otomatik adım (%): %', d.id, sqlerrm;
      update public.playoff_live_draws set auto = false where id = d.id;
    end;
  end loop;
  perform set_config('kura.tick', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  return n;
end;
$$;

-- Bildirim: fikstür kurasında "<sezon> fikstür kurası".
create or replace function public.playoff_kura__push(d public.playoff_live_draws)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_league uuid;
  v_lname text;
  v_ids uuid[];
  v_push uuid[];
  v_what text := case when d.kind = 'fixture'
                      then coalesce(nullif(trim(d.config ->> 'season'), ''), 'Sezon') || ' fikstür kurası'
                      else coalesce(d.config ->> 'name', 'Play-Off') || ' kurası' end;
begin
  if d.mode <> 'real' then
    return;
  end if;
  select s.league_id, l.name into v_league, v_lname
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = d.season_id;
  if v_league is null or public.league_push_muted(v_league) then
    return;
  end if;
  with members as (
    select p.auth_uid as uid
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
     where stp.season_id = d.season_id and stp.is_active
    union
    select tm.user_id from public.team_managers tm where tm.season_id = d.season_id
  ),
  staff as (
    select o.user_id as uid from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
      join public.season_regions r on r.id = ro.region_id
     where r.season_id = d.season_id
  ),
  fans as (
    select f.user_id as uid from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
    union
    select uf.user_id from public.user_follows uf where uf.league_id = v_league
  ),
  inapp as (
    select uid from members union select uid from staff union select uid from fans
  ),
  push as (
    select x.uid from (select uid from members union select uid from staff) x
      left join public.notification_prefs np on np.user_id = x.uid
     where coalesce(np.k_news, 'region') <> 'off'
    union
    select fa.uid from fans fa
      join public.notification_prefs np on np.user_id = fa.uid
     where coalesce(np.k_news, 'off') <> 'off'
  )
  select (select array_agg(distinct uid) from inapp where uid is not null),
         (select array_agg(distinct uid) from push where uid is not null)
    into v_ids, v_push;
  v_push := public.push_quiet_keep(v_push, v_league);
  perform public.push_send_split(
    v_ids, v_push,
    coalesce(v_lname, 'Turnuva') || ' · Canlı kura başladı',
    v_what || ' şu an canlı. İzlemek için dokunun.',
    '/',
    'kura-' || d.id);
exception when others then
  raise warning 'playoff kura bildirimi: %', sqlerrm;
end;
$$;

-- ---------------------------------------------------------- izinler

revoke all on function public.fixture_kura__can_manage(uuid) from public, anon;
revoke all on function public.fixture_kura__rounds(int) from public, anon, authenticated;
revoke all on function public.fixture_kura__config(uuid, boolean) from public, anon, authenticated;
revoke all on function public.fixture_kura__check(uuid) from public, anon, authenticated;
revoke all on function public.fixture_kura__finalize(public.playoff_live_draws) from public, anon, authenticated;
revoke all on function public.fixture_kura__news(public.playoff_live_draws, text) from public, anon, authenticated;
revoke all on function public.kura_control_state(uuid) from public, anon;
revoke all on function public.kura_control(uuid, text) from public, anon;
revoke all on function public.fixture_kura_info(uuid) from public, anon;
revoke all on function public.fixture_kura_schedule(uuid, timestamptz, boolean, boolean) from public, anon;
revoke all on function public.fixture_kura_prova(uuid, boolean, boolean) from public, anon;
revoke all on function public.playoff_kura_live_all(uuid) from public;
revoke all on function public.playoff_kura_upcoming_all(uuid) from public;
grant execute on function public.fixture_kura__can_manage(uuid) to authenticated;
grant execute on function public.kura_control_state(uuid) to authenticated;
grant execute on function public.kura_control(uuid, text) to authenticated;
grant execute on function public.fixture_kura_info(uuid) to authenticated;
grant execute on function public.fixture_kura_schedule(uuid, timestamptz, boolean, boolean) to authenticated;
grant execute on function public.fixture_kura_prova(uuid, boolean, boolean) to authenticated;
grant execute on function public.playoff_kura_live_all(uuid) to anon, authenticated;
grant execute on function public.playoff_kura_upcoming_all(uuid) to anon, authenticated;
