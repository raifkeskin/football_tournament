-- Play-Off canlı kurası (playoff_live_draws).
--
-- Yetkili kurayı başlatınca (playoff_kura_start) sonuç sunucuda kilitlenir:
-- plan = her top için çekilen takım ve gittiği kart. İzleyici yalnız açılmış
-- topları görür (playoff_kura_get). Yetkili her tıklamada bir adım açar
-- (playoff_kura_act): 'fill' = sıradaki turun torbalarını doldur (takımlar
-- küreye), 'draw' = sıradaki top, 'cancel' = kurayı kapat.
-- Torba 1 / Torba 2 havuzlarında kart da kurayla belirlenir (önce 1. Torba'nın
-- tamamı, sonra 2. Torba); diğer havuzlar kartlara sırayla (Ç1, Ç2, ...).
-- Her değişiklik 'kura:<id>' Broadcast konusuna durum olarak gider (plan
-- gitmez). PROVA hiçbir yere yazmaz; GERÇEK kura son topta playoff_draw ile
-- ağaca yazılır.
-- Şimdilik yalnız yetkililer (owns_season) izler; audience = 'all' olunca
-- sezonu gören herkes izler.
-- Kart adları / tarihleri: playoff_brackets.answers -> labels / dates
-- ({"M1": "P1"}, {"M1": "2027-01-09T22:00"}); yoksa maç kodu.
--
-- Eski sürümler: yeni tablo ve fonksiyonları kullanmaz.

create table if not exists public.playoff_live_draws (
  id uuid primary key default gen_random_uuid(),
  bracket_id uuid not null references public.playoff_brackets(id) on delete cascade,
  season_id uuid not null references public.seasons(id) on delete cascade,
  mode text not null default 'prova' check (mode in ('prova', 'real')),
  status text not null default 'live' check (status in ('live', 'done', 'cancelled')),
  audience text not null default 'staff' check (audience in ('staff', 'all')),
  -- Görünüm: torbalar, kartlar, adım iskeleti (sonuç yok).
  config jsonb not null,
  -- Gizli sonuç: adım başına {idx, tie, side, pos}.
  plan jsonb not null,
  step int not null default 0,
  filled jsonb not null default '[]'::jsonb,
  seq int not null default 0,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  ended_at timestamptz
);

create index if not exists playoff_live_draws_bracket_idx
  on public.playoff_live_draws (bracket_id, created_at desc);
create index if not exists playoff_live_draws_season_live_idx
  on public.playoff_live_draws (season_id) where status = 'live';

-- Doğrudan okuma / yazma yok; yalnız aşağıdaki fonksiyonlar (plan gizli).
alter table public.playoff_live_draws enable row level security;
revoke all on public.playoff_live_draws from anon, authenticated;

-- ---------------------------------------------------------------------------
-- İç fonksiyonlar
-- ---------------------------------------------------------------------------

-- Kuranın görünümü (sonuçsuz): ağacın kartları, torbalar, takımlar.
create or replace function public.playoff_kura__config(b public.playoff_brackets)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  def jsonb := b.definition;
  v_labels jsonb := case when jsonb_typeof(b.answers -> 'labels') = 'object'
                         then b.answers -> 'labels' else '{}'::jsonb end;
  v_dates jsonb := case when jsonb_typeof(b.answers -> 'dates') = 'object'
                        then b.answers -> 'dates' else '{}'::jsonb end;
  v_palette text[] := array['#6bbf59', '#9b87e0', '#2ea8e0', '#e5393a',
                            '#f59e0b', '#ec4899', '#14b8a6', '#94a3b8'];
  v_teams jsonb;
  v_pools jsonb := '[]'::jsonb;
  v_ties jsonb;
  v_league jsonb;
  v_slots jsonb;
  n int := 0;
  pk text;
  pv jsonb;
  lo int;
  hi int;
begin
  select coalesce(jsonb_object_agg(t.id, jsonb_strip_nulls(jsonb_build_object(
           'name', t.name,
           'short', nullif(trim(coalesce(t.short_name, '')), ''),
           'logo', nullif(trim(coalesce(t.logo_url, '')), '')))), '{}'::jsonb)
    into v_teams
    from public.teams t
   where t.id::text in (select jsonb_array_elements_text(b.ranking));

  for pk, pv in
    select key, value from jsonb_each(def -> 'pools')
     where jsonb_array_length(value -> 'members') > 1
       and value ->> 'kind' in ('draw', 'blind')
     order by (value ->> 'stage')::int, key
  loop
    n := n + 1;
    select min((m ->> 'seed')::int), max((m ->> 'seed')::int) into lo, hi
      from jsonb_array_elements(pv -> 'members') m;
    select jsonb_agg(jsonb_build_object(
             'tie', x ->> 'code', 'side', sd, 'pos', (x -> sd ->> 'pos')::int,
             'src', x -> sd ->> 'label')
           order by (x -> sd ->> 'pos')::int)
      into v_slots
      from jsonb_array_elements(def -> 'ties') x, unnest(array['h', 'a']) sd
     where x -> sd ->> 'pool' = pk;
    v_pools := v_pools || jsonb_build_array(jsonb_build_object(
      'code', pk,
      'stage', (pv ->> 'stage')::int,
      'no', n,
      'color', v_palette[1 + (n - 1) % cardinality(v_palette)],
      'lo', lo,
      'hi', hi,
      -- Torba 1 / Torba 2: kart da kurayla; diğerleri kartlara sırayla.
      'card', case when not exists (
                     select 1 from jsonb_array_elements(v_slots) s
                      where coalesce(s ->> 'src', '') not in ('Torba 1', 'Torba 2'))
                   then 'random' else 'seq' end,
      'members', (select jsonb_agg(jsonb_build_object(
                           'idx', o - 1,
                           'seed', (m ->> 'seed')::int,
                           'team_id', b.ranking ->> ((m ->> 'seed')::int - 1))
                         order by o)
                    from jsonb_array_elements(pv -> 'members') with ordinality q(m, o)),
      'slots', coalesce(v_slots, '[]'::jsonb)));
  end loop;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'code', x ->> 'code',
           'label', coalesce(nullif(trim(v_labels ->> (x ->> 'code')), ''), x ->> 'code'),
           'stage', (x ->> 'stage')::int,
           'y', x -> 'y',
           'date', nullif(trim(v_dates ->> (x ->> 'code')), ''),
           'third', x -> 'third',
           'h', x -> 'h',
           'a', x -> 'a'))
         order by (x ->> 'stage')::int, (x ->> 'y')::numeric)
    into v_ties
    from jsonb_array_elements(def -> 'ties') x;

  select jsonb_strip_nulls(jsonb_build_object(
           'name', l.name, 'logo', nullif(trim(coalesce(l.logo_url, '')), '')))
    into v_league
    from public.leagues l where l.id = b.league_id;

  return jsonb_build_object(
    'v', 1,
    'name', b.name,
    'league', v_league,
    'ranked', coalesce((def ->> 'ranked')::boolean, true),
    'rows', def -> 'rows',
    'stages', def -> 'stages',
    'ties', coalesce(v_ties, '[]'::jsonb),
    'pools', v_pools,
    'ranking', b.ranking,
    'teams', v_teams);
end;
$$;

-- Bu kurayı görebilir mi (izleme + Broadcast konusu).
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
            or (d.audience = 'all' and public.can_view_season(d.season_id))));
$$;

-- İzleyiciye giden durum: açılan toplar (plan yalnız ilk `step` adımı).
create or replace function public.playoff_kura__state(
  d public.playoff_live_draws, p_config boolean
)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'mode', d.mode,
    'status', d.status,
    'audience', d.audience,
    'seq', d.seq,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps'),
    'filled', d.filled,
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

create or replace function public.playoff_kura__send(d public.playoff_live_draws)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform realtime.send(public.playoff_kura__state(d, false), 'state',
                        'kura:' || d.id, true);
exception when others then
  raise warning 'playoff kura broadcast: %', sqlerrm;
end;
$$;

revoke all on function public.playoff_kura__config(public.playoff_brackets) from public, anon, authenticated;
revoke all on function public.playoff_kura__state(public.playoff_live_draws, boolean) from public, anon, authenticated;
revoke all on function public.playoff_kura__send(public.playoff_live_draws) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Yetkili: başlat / ilerlet
-- ---------------------------------------------------------------------------

-- Kurayı başlatır; sonuç burada kilitlenir. Aynı ağacın süren provası
-- kapanır (yeni prova). Gerçek kura: ağaçta kura çekilmemiş olmalı.
create or replace function public.playoff_kura_start(p_bracket uuid, p_mode text default 'prova')
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_bracket);
  v_mode text := coalesce(nullif(p_mode, ''), 'prova');
  v_cfg jsonb;
  v_labels jsonb;
  v_steps jsonb := '[]'::jsonb;
  v_plan jsonb := '[]'::jsonb;
  v_mem int[];
  v_slot jsonb[];
  pv jsonb;
  i int;
  old public.playoff_live_draws;
  d public.playoff_live_draws;
begin
  if v_mode not in ('prova', 'real') then
    raise exception 'Kura türü hatalı.';
  end if;
  if jsonb_array_length(b.ranking) <> (b.definition ->> 'teams')::int then
    raise exception 'Sıralama eksik: önce takımları sıralayın.';
  end if;
  v_cfg := public.playoff_kura__config(b);
  if jsonb_array_length(v_cfg -> 'pools') = 0 then
    raise exception 'Bu ağaçta kura çekilecek torba yok.';
  end if;
  if v_mode = 'real' and b.draws <> '{}'::jsonb then
    raise exception 'Bu ağacın kurası çekildi; gerçek kura için önce kurayı sıfırlayın.';
  end if;

  for old in
    select * from public.playoff_live_draws
     where bracket_id = p_bracket and status = 'live' for update
  loop
    if old.mode = 'real' then
      raise exception 'Bu ağacın gerçek kurası sürüyor.';
    end if;
    update public.playoff_live_draws
       set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
     where id = old.id
    returning * into d;
    perform public.playoff_kura__send(d);
  end loop;

  v_labels := case when jsonb_typeof(b.answers -> 'labels') = 'object'
                   then b.answers -> 'labels' else '{}'::jsonb end;
  -- Torbalar tur sırasıyla; her torbada önce takımlar (rastgele), sonra
  -- kartlar: Torba 1 / 2'de rastgele, diğerlerinde kart adı sırasıyla.
  for pv in
    select p from jsonb_array_elements(v_cfg -> 'pools') p
     order by (p ->> 'stage')::int, (p ->> 'no')::int
  loop
    select array_agg((m ->> 'idx')::int order by random())
      into v_mem
      from jsonb_array_elements(pv -> 'members') m;
    if pv ->> 'card' = 'random' then
      select array_agg(s order by random()) into v_slot
        from jsonb_array_elements(pv -> 'slots') s;
    else
      select array_agg(s order by length(coalesce(v_labels ->> (s ->> 'tie'), '')),
                                  coalesce(v_labels ->> (s ->> 'tie'), ''),
                                  (s ->> 'pos')::int)
        into v_slot
        from jsonb_array_elements(pv -> 'slots') s;
    end if;
    if coalesce(cardinality(v_slot), 0) <> coalesce(cardinality(v_mem), 0)
       or coalesce(cardinality(v_mem), 0) = 0 then
      raise exception 'Torba % ile kart sayısı tutmuyor.', pv ->> 'code';
    end if;
    for i in 1..cardinality(v_mem) loop
      v_steps := v_steps || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'pool', pv ->> 'code',
        'tie', case when pv ->> 'card' = 'seq' then v_slot[i] ->> 'tie' end,
        'side', case when pv ->> 'card' = 'seq' then v_slot[i] ->> 'side' end)));
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'idx', v_mem[i],
        'tie', v_slot[i] ->> 'tie',
        'side', v_slot[i] ->> 'side',
        'pos', (v_slot[i] ->> 'pos')::int));
    end loop;
  end loop;

  insert into public.playoff_live_draws (bracket_id, season_id, mode, config, plan)
  values (b.id, b.season_id, v_mode, v_cfg || jsonb_build_object('steps', v_steps), v_plan)
  returning * into d;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (b.id, 'live_draw_start', jsonb_build_object('kura', d.id, 'mode', v_mode));
  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, true);
end;
$$;

-- Bir adım: 'fill' (sıradaki turun torbaları küreye), 'draw' (sıradaki top),
-- 'cancel'. p_seq: ekranın gördüğü sürüm (başka ekrandan ilerletildiyse hata).
create or replace function public.playoff_kura_act(p_id uuid, p_action text, p_seq int default null)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  d public.playoff_live_draws;
  v_total int;
  v_stage int;
  v_pools jsonb;
  v_ready boolean;
  pv jsonb;
  v_order int[];
begin
  select * into d from public.playoff_live_draws where id = p_id for update;
  if not found then
    raise exception 'Kura bulunamadı.';
  end if;
  if not public.owns_season(d.season_id) then
    raise exception 'Kurayı yalnızca admin veya turnuva sahibi yönetebilir.'
      using errcode = '42501';
  end if;
  if d.status <> 'live' then
    raise exception 'Kura bitti.';
  end if;
  if p_seq is not null and p_seq <> d.seq then
    raise exception 'Kura başka bir ekrandan ilerletildi; ekran güncellendi.'
      using errcode = 'P0409';
  end if;

  v_total := jsonb_array_length(d.config -> 'steps');

  if p_action = 'cancel' then
    update public.playoff_live_draws
       set status = 'cancelled', seq = seq + 1, updated_at = now(), ended_at = now()
     where id = p_id
    returning * into d;
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (d.bracket_id, 'live_draw_cancel', jsonb_build_object('kura', d.id, 'step', d.step));
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, false);
  end if;

  if d.step >= v_total then
    raise exception 'Kura bitti.';
  end if;
  -- Sıradaki adımın turu ve o turun torbaları.
  select (p ->> 'stage')::int into v_stage
    from jsonb_array_elements(d.config -> 'pools') p
   where p ->> 'code' = d.config -> 'steps' -> d.step ->> 'pool';
  select coalesce(jsonb_agg(p ->> 'code' order by (p ->> 'no')::int), '[]'::jsonb)
    into v_pools
    from jsonb_array_elements(d.config -> 'pools') p
   where (p ->> 'stage')::int = v_stage;
  v_ready := not exists (select 1 from jsonb_array_elements_text(v_pools) c
                          where not d.filled ? c);

  if p_action = 'fill' then
    if v_ready then
      raise exception 'Torbalar zaten dolu.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set filled = (select jsonb_agg(distinct x) from (
                       select jsonb_array_elements_text(d.filled) x
                       union select jsonb_array_elements_text(v_pools)) q),
           seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
  elsif p_action = 'draw' then
    if not v_ready then
      raise exception 'Önce torbalar doldurulmalı.' using errcode = 'P0409';
    end if;
    update public.playoff_live_draws
       set step = step + 1, seq = seq + 1, updated_at = now(),
           status = case when step + 1 >= v_total then 'done' else status end,
           ended_at = case when step + 1 >= v_total then now() end
     where id = p_id
    returning * into d;
    -- Gerçek kura: son topta tüm torbalar ağaca yazılır (aynı işlemde).
    if d.status = 'done' and d.mode = 'real' then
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
    end if;
  else
    raise exception 'Bilinmeyen kura adımı.';
  end if;

  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, false);
end;
$$;

-- ---------------------------------------------------------------------------
-- İzleyici
-- ---------------------------------------------------------------------------

-- Kuranın o anki hali (görünüm dahil). Göremeyene null.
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
         || jsonb_build_object('can_control', public.owns_season(d.season_id));
end;
$$;

-- Sezonda süren kuralar (Play-Off sekmesindeki CANLI KURA bandı).
create or replace function public.playoff_kura_live(p_season uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id,
           'bracket_id', d.bracket_id,
           'name', d.config ->> 'name',
           'mode', d.mode,
           'step', d.step,
           'total', jsonb_array_length(d.config -> 'steps'))
         order by d.created_at desc), '[]'::jsonb)
    from public.playoff_live_draws d
   where d.season_id = p_season and d.status = 'live'
     and public.playoff_kura_can_view(d.id);
$$;

-- Web kura merkezi: yetkilinin kura çekilebilen ağaçları ve son kuraları.
create or replace function public.playoff_kura_brackets()
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', b.id,
           'name', b.name,
           'status', b.status,
           'season_id', b.season_id,
           'season', s.name,
           'league', l.name,
           'league_logo', l.logo_url,
           'drawn', b.draws <> '{}'::jsonb,
           'ranked', jsonb_array_length(b.ranking) = (b.definition ->> 'teams')::int,
           'kura', (select jsonb_build_object(
                             'id', d.id, 'mode', d.mode, 'status', d.status,
                             'step', d.step,
                             'total', jsonb_array_length(d.config -> 'steps'),
                             'created_at', d.created_at)
                      from public.playoff_live_draws d
                     where d.bracket_id = b.id
                     order by d.created_at desc limit 1))
         order by b.created_at desc), '[]'::jsonb)
    from public.playoff_brackets b
    join public.seasons s on s.id = b.season_id
    left join public.leagues l on l.id = s.league_id
   where auth.uid() is not null
     and public.owns_season(b.season_id)
     and exists (select 1 from jsonb_each(b.definition -> 'pools') p
                  where jsonb_array_length(p.value -> 'members') > 1
                    and p.value ->> 'kind' in ('draw', 'blind'));
$$;

revoke all on function public.playoff_kura_start(uuid, text) from public, anon;
revoke all on function public.playoff_kura_act(uuid, text, int) from public, anon;
revoke all on function public.playoff_kura_brackets() from public, anon;
grant execute on function public.playoff_kura_start(uuid, text) to authenticated;
grant execute on function public.playoff_kura_act(uuid, text, int) to authenticated;
grant execute on function public.playoff_kura_brackets() to authenticated;
grant execute on function public.playoff_kura_get(uuid) to anon, authenticated;
grant execute on function public.playoff_kura_live(uuid) to anon, authenticated;
grant execute on function public.playoff_kura_can_view(uuid) to anon, authenticated;

-- Konuya katılma (dinleme): kurayı görebilen. İstemci mesaj gönderemez.
drop policy if exists kura_topics_read on realtime.messages;
create policy kura_topics_read on realtime.messages
  for select to anon, authenticated
  using (
    realtime.messages.extension = 'broadcast'
    and realtime.topic() ~ '^kura:[0-9a-f-]{36}$'
    and public.playoff_kura_can_view(substr(realtime.topic(), 6)::uuid)
  );
