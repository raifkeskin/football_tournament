-- Esnek Play-Off ağacı (playoff_brackets).
--
-- Sihirbaz cevaplarından (answers) sunucu ağacı üretir (playoff_build):
--   definition = { v, teams, ranked, rows,
--     stages: [{no, name, teams, entrants:[seed], pairing, legs, tiebreak}],
--     ties:   [{code, stage, y, h:<kaynak>, a:<kaynak>}],
--     pools:  {kod: {stage, kind: draw|blind|manual, members:[<kaynak>]}} }
--   kaynak: {t:'seed', seed} | {t:'win', tie} | {t:'pool', pool, pos, label}
-- ranking: dondurulmuş sıra (takım id dizisi; seed n = ranking[n-1]).
-- draws:   {havuz: {order:[üye sırası], method, at, by}}
-- overrides: {eşleşme: {pick_h, pick_a, legs, host_flip, walkover, void}}
--
-- Maçlar: matches.playoff_bracket_id / playoff_tie_code / playoff_leg.
-- Kazanan maçlardan türetilir (toplam skor, eşitse 2. ayak penaltıları).
-- playoff_sync: idempotent; yalnız başlamamış maçlara dokunur; başlamış
-- maçı etkileyen değişikliği engeller (zorla = kayıtlı).
-- İki ayaklı eşleşmenin 1. ayağı tiebreak = 'agg_leg1' (berabere biter);
-- 2. ayak playoff_carry_h/a ile 1. ayak gollerini taşır.
-- Görünüm sunucu güdümlü: playoff_view(id) kutu / çizgi / yazıları hazır verir.
--
-- Eski sürümler: yeni tablo ve sütunları okumaz; maçları normal fikstürde
-- görür. Eski model bilinmeyen tiebreak'i null sayar (1. ayak normal maç).

-- ---------------------------------------------------------------------------
-- Tablolar
-- ---------------------------------------------------------------------------

create table if not exists public.playoff_brackets (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons(id) on delete cascade,
  league_id uuid,
  group_id uuid references public.groups(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  status text not null default 'draft' check (status in ('draft', 'published')),
  answers jsonb not null default '{}'::jsonb,
  definition jsonb not null,
  ranking jsonb not null default '[]'::jsonb,
  draws jsonb not null default '{}'::jsonb,
  overrides jsonb not null default '{}'::jsonb,
  version int not null default 1,
  base_week int not null default 0,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists playoff_brackets_season_idx
  on public.playoff_brackets (season_id);

alter table public.playoff_brackets enable row level security;

drop policy if exists playoff_brackets_select on public.playoff_brackets;
create policy playoff_brackets_select on public.playoff_brackets
  for select using (
    public.can_view_season(season_id)
    and (status = 'published' or public.owns_season(season_id))
  );

-- Yazma yalnız RPC ile (SECURITY DEFINER); tabloya doğrudan yazma yok.
revoke all on public.playoff_brackets from anon, authenticated;
grant select on public.playoff_brackets to anon, authenticated;

create table if not exists public.playoff_draw_log (
  id bigserial primary key,
  bracket_id uuid not null references public.playoff_brackets(id) on delete cascade,
  action text not null,
  pool text,
  tie text,
  payload jsonb,
  by_user uuid default auth.uid(),
  at timestamptz not null default now()
);

create index if not exists playoff_draw_log_bracket_idx
  on public.playoff_draw_log (bracket_id, at);

alter table public.playoff_draw_log enable row level security;

drop policy if exists playoff_draw_log_select on public.playoff_draw_log;
create policy playoff_draw_log_select on public.playoff_draw_log
  for select using (
    exists (select 1 from public.playoff_brackets b
             where b.id = bracket_id and public.owns_season(b.season_id))
  );

revoke all on public.playoff_draw_log from anon, authenticated;
grant select on public.playoff_draw_log to authenticated;

-- Önbellek sürümü (season:<id> kapsamı) ve canlı yayın (yalnız yayınlanmış).
drop trigger if exists data_version on public.playoff_brackets;
create trigger data_version after insert or update or delete on public.playoff_brackets
  for each row execute function public.bump_data_version('season');

create or replace function public.broadcast_playoff_change()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  r record;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  -- Taslak sezonu görenlere gitmesin.
  if r.status <> 'published'
     and (tg_op <> 'UPDATE' or old.status <> 'published') then
    return null;
  end if;
  begin
    perform realtime.broadcast_changes(
      'season:' || r.season_id, tg_table_name, tg_op, tg_table_name,
      tg_table_schema, new, old
    );
  exception when others then
    raise warning 'broadcast playoff: %', sqlerrm;
  end;
  return null;
end;
$$;

drop trigger if exists broadcast_change on public.playoff_brackets;
create trigger broadcast_change after insert or update or delete on public.playoff_brackets
  for each row execute function public.broadcast_playoff_change();

-- ---------------------------------------------------------------------------
-- Maç sütunları
-- ---------------------------------------------------------------------------

alter table public.matches
  add column if not exists playoff_bracket_id uuid
    references public.playoff_brackets(id) on delete set null,
  add column if not exists playoff_tie_code text,
  add column if not exists playoff_leg smallint,
  add column if not exists playoff_carry_h smallint,
  add column if not exists playoff_carry_a smallint;

alter table public.matches drop constraint if exists matches_playoff_leg_chk;
alter table public.matches add constraint matches_playoff_leg_chk
  check (playoff_leg is null or playoff_leg in (1, 2));

create unique index if not exists matches_playoff_tie_leg
  on public.matches (playoff_bracket_id, playoff_tie_code, playoff_leg)
  where playoff_bracket_id is not null and deleted_at is null;

alter table public.matches drop constraint if exists matches_tiebreak_check;
alter table public.matches add constraint matches_tiebreak_check
  check (tiebreak in ('pens', 'et_pens', 'agg_leg1'));

-- Uzatma / penaltı oynanabilen eleme maçı mı ('agg_leg1' değil).
create or replace function public.is_shootout_tiebreak(p text)
returns boolean
language sql
immutable
set search_path to ''
as $$
  select coalesce(p in ('pens', 'et_pens'), false)
$$;

-- ---------------------------------------------------------------------------
-- Üretici
-- ---------------------------------------------------------------------------

-- Turlara doğrudan giren takım sayıları (ilk turdan finale).
-- p_skip null: tur atlama yok (takım sayısı 2'nin kuvveti değilse üst
-- sıralar 2. turdan); dizi: [Yarı Finalden, bir önceki turdan, ...].
create or replace function public.playoff__entrants(p_teams int, p_skip int[])
returns int[]
language plpgsql
immutable
set search_path to ''
as $$
declare
  k int := 1;
  e int[];
  r1 int;
  back int[] := array[0];
  w int := 2;
  used int := 0;
  i int := 1;
  p int;
  rem int;
  x int;
begin
  if p_teams is null or p_teams < 2 then
    raise exception 'En az 2 takım gerekir.';
  end if;
  if p_teams > 64 then
    raise exception 'En fazla 64 takım olabilir.';
  end if;
  if p_skip is null then
    while (2 ^ k)::int < p_teams loop
      k := k + 1;
    end loop;
    e := array_fill(0, array[k]);
    r1 := 2 * (p_teams - (2 ^ (k - 1))::int);
    if r1 = p_teams then
      e[1] := p_teams;
    else
      e[1] := r1;
      e[2] := p_teams - r1;
    end if;
    return e;
  end if;
  loop
    p := 2 * w;
    rem := p_teams - used;
    if rem = p then
      back := back || rem;
      exit;
    end if;
    if rem < p then
      raise exception 'Kurulamaz: bir turda % takım gerekiyor ama % takım kaldı. Tur atlayan sayılarını değiştirin.', p, rem;
    end if;
    x := coalesce(p_skip[i], 0);
    i := i + 1;
    if x < 0 then
      raise exception 'Tur atlayan sayısı negatif olamaz.';
    end if;
    if x >= p then
      raise exception 'Kurulamaz: bu tura en fazla % takım doğrudan girebilir.', p - 1;
    end if;
    back := back || x;
    used := used + x;
    w := p - x;
    if array_length(back, 1) > 7 then
      raise exception 'Kurulamaz: tur sayısı çok arttı. Takım sayısını ya da tur atlayanları değiştirin.';
    end if;
  end loop;
  return (select array_agg(v order by o desc)
            from unnest(back) with ordinality u(v, o));
end;
$$;

-- Finalden geriye yerleşim: kaynağı olmayan eşleşme yeni satır, diğeri
-- kaynaklarının ortası. {ties, slot} döner.
create or replace function public.playoff__place(p_ties jsonb, p_id text, p_slot int)
returns jsonb
language plpgsql
immutable
set search_path to ''
as $$
declare
  t jsonb := p_ties -> p_id;
  ties jsonb := p_ties;
  slot int := p_slot;
  kids text[] := '{}';
  s text;
  ys numeric := 0;
  res jsonb;
begin
  if t -> 'h' ->> 't' = 'win' then kids := kids || (t -> 'h' ->> 'tie'); end if;
  if t -> 'a' ->> 't' = 'win' then kids := kids || (t -> 'a' ->> 'tie'); end if;
  if cardinality(kids) = 0 then
    ties := jsonb_set(ties, array[p_id, 'y'], to_jsonb(slot));
    slot := slot + 1;
  else
    foreach s in array kids loop
      res := public.playoff__place(ties, s, slot);
      ties := res -> 'ties';
      slot := (res ->> 'slot')::int;
      ys := ys + (ties -> s ->> 'y')::numeric;
    end loop;
    ties := jsonb_set(ties, array[p_id, 'y'],
                      to_jsonb(trim_scale(round(ys / cardinality(kids), 4))));
  end if;
  return jsonb_build_object('ties', ties, 'slot', slot);
end;
$$;

-- Sihirbaz cevaplarından ağaç tanımı.
-- answers: {teams, source: standings|manual|none, skip: int[]|null,
--   pairing: [rank|draw|manual, ...] (tur başına; son değer devam eder),
--   legs: {"<tur no>": 2}, tiebreak: pens|et_pens, names: {"<tur no>": ad}}
create or replace function public.playoff_build(p_answers jsonb)
returns jsonb
language plpgsql
immutable
set search_path to ''
as $$
declare
  v_t int := nullif(p_answers ->> 'teams', '')::int;
  v_ranked boolean := coalesce(p_answers ->> 'source', 'standings') <> 'none';
  v_pair jsonb := case when jsonb_typeof(p_answers -> 'pairing') = 'array'
                        and jsonb_array_length(p_answers -> 'pairing') > 0
                       then p_answers -> 'pairing' else '["rank"]'::jsonb end;
  v_tb text := case when p_answers ->> 'tiebreak' = 'et_pens' then 'et_pens' else 'pens' end;
  v_skip int[];
  e int[];
  k int;
  st int[];
  r int := 1;
  i int;
  j int;
  n int;
  w int;
  m int;
  h int;
  want text;
  mode text;
  ent int[];
  prev text[] := '{}';
  cur text[];
  parts jsonb;
  pairs jsonb;
  pr jsonb;
  ties jsonb := '{}'::jsonb;
  pools jsonb := '{}'::jsonb;
  stages jsonb := '[]'::jsonb;
  tid text;
  pc text;
  lbl text;
  v_legs int;
  v_name text;
  res jsonb;
  codes jsonb;
  out_ties jsonb;
begin
  if jsonb_typeof(p_answers -> 'skip') = 'array' then
    select coalesce(array_agg(x::int order by o), '{}')
      into v_skip
      from jsonb_array_elements_text(p_answers -> 'skip') with ordinality s(x, o);
  end if;
  e := public.playoff__entrants(v_t, v_skip);
  k := array_length(e, 1);

  -- Sıralar finalden geriye: en geç giren en iyi sıralar.
  st := array_fill(0, array[k]);
  for i in reverse k..1 loop
    st[i] := r;
    r := r + e[i];
  end loop;

  for i in 1..k loop
    ent := case when e[i] > 0
                then array(select generate_series(st[i], st[i] + e[i] - 1))
                else '{}'::int[] end;
    w := coalesce(cardinality(prev), 0);
    m := least(e[i], w);
    want := coalesce(v_pair ->> (i - 1),
                     v_pair ->> (jsonb_array_length(v_pair) - 1), 'rank');
    if want not in ('rank', 'draw', 'manual') then
      want := 'rank';
    end if;
    mode := case when e[i] = 0 then 'fixed'
                 when want = 'manual' then 'manual'
                 when v_ranked then want
                 else 'draw' end;
    pairs := '[]'::jsonb;

    if mode = 'rank' or (mode = 'fixed' and v_ranked and want = 'rank') then
      -- Sıralamaya göre: girenler ve beklenen tohumlu galipler, en iyi–en kötü.
      select jsonb_agg(x order by (x ->> 'seed')::int)
        into parts
        from (
          select jsonb_build_object('t', 'seed', 'seed', s) x from unnest(ent) s
          union all
          select jsonb_build_object('t', 'win', 'tie', p, 'seed', (ties -> p ->> 'vs')::int)
            from unnest(prev) p
        ) q;
      n := coalesce(jsonb_array_length(parts), 0);
      for j in 0..(n / 2 - 1) loop
        pairs := pairs || jsonb_build_array(jsonb_build_array(parts -> j, parts -> (n - 1 - j)));
      end loop;
    else
      h := (e[i] - m) / 2;
      if e[i] > 0 and (mode = 'manual' or not v_ranked) then
        -- Tek havuz: kura (sırasız) ya da elle yerleştirme.
        pc := 'P' || i;
        lbl := case when mode = 'manual' then 'Elle seçilir' else 'Kura' end;
        pools := pools || jsonb_build_object(pc, jsonb_build_object(
          'stage', i,
          'kind', case when mode = 'manual' then 'manual' else 'blind' end,
          'members', (select jsonb_agg(jsonb_build_object('t', 'seed', 'seed', s) order by s)
                        from unnest(ent) s)));
        for j in 0..(m - 1) loop
          pairs := pairs || jsonb_build_array(jsonb_build_array(
            jsonb_build_object('t', 'pool', 'pool', pc, 'pos', j, 'label', lbl, 'seed', ent[j + 1]),
            jsonb_build_object('t', 'win', 'tie', prev[j + 1], 'seed', (ties -> prev[j + 1] ->> 'vs')::int)));
        end loop;
        for j in 0..(h - 1) loop
          pairs := pairs || jsonb_build_array(jsonb_build_array(
            jsonb_build_object('t', 'pool', 'pool', pc, 'pos', m + 2 * j, 'label', lbl, 'seed', ent[m + 2 * j + 1]),
            jsonb_build_object('t', 'pool', 'pool', pc, 'pos', m + 2 * j + 1, 'label', lbl, 'seed', ent[m + 2 * j + 2])));
        end loop;
      else
        -- Sıralı kura: üst sıralar galiplerle (No n / X-Y kolu), kalanlar
        -- Torba 1 – Torba 2.
        if m > 0 then
          pc := 'P' || i || 'M';
          pools := pools || jsonb_build_object(pc, jsonb_build_object(
            'stage', i, 'kind', 'draw',
            'members', (select jsonb_agg(jsonb_build_object('t', 'seed', 'seed', s) order by s)
                          from unnest(ent[1:m]) s)));
          for j in 0..(m - 1) loop
            lbl := case when m = 2 and i = k - 1
                        then (array['X', 'Y'])[j + 1] || ' kolu'
                        else 'No ' || (j + 1) end;
            pairs := pairs || jsonb_build_array(jsonb_build_array(
              jsonb_build_object('t', 'pool', 'pool', pc, 'pos', j, 'label', lbl, 'seed', ent[j + 1]),
              jsonb_build_object('t', 'win', 'tie', prev[j + 1], 'seed', (ties -> prev[j + 1] ->> 'vs')::int)));
          end loop;
        end if;
        if h > 0 then
          pools := pools
            || jsonb_build_object('P' || i || 'A', jsonb_build_object(
                 'stage', i, 'kind', 'draw',
                 'members', (select jsonb_agg(jsonb_build_object('t', 'seed', 'seed', s) order by s)
                               from unnest(ent[m + 1:m + h]) s)))
            || jsonb_build_object('P' || i || 'B', jsonb_build_object(
                 'stage', i, 'kind', 'draw',
                 'members', (select jsonb_agg(jsonb_build_object('t', 'seed', 'seed', s) order by s)
                               from unnest(ent[m + h + 1:m + 2 * h]) s)));
          for j in 0..(h - 1) loop
            pairs := pairs || jsonb_build_array(jsonb_build_array(
              jsonb_build_object('t', 'pool', 'pool', 'P' || i || 'A', 'pos', j, 'label', 'Torba 1', 'seed', ent[m + j + 1]),
              jsonb_build_object('t', 'pool', 'pool', 'P' || i || 'B', 'pos', j, 'label', 'Torba 2', 'seed', ent[m + h + j + 1])));
          end loop;
        end if;
      end if;
      -- Kalan galipler komşusuyla.
      j := m;
      while j + 1 < w loop
        pairs := pairs || jsonb_build_array(jsonb_build_array(
          jsonb_build_object('t', 'win', 'tie', prev[j + 1], 'seed', (ties -> prev[j + 1] ->> 'vs')::int),
          jsonb_build_object('t', 'win', 'tie', prev[j + 2], 'seed', (ties -> prev[j + 2] ->> 'vs')::int)));
        j := j + 2;
      end loop;
    end if;

    cur := '{}';
    j := 0;
    for pr in select x from jsonb_array_elements(pairs) x loop
      tid := 's' || i || '_' || j;
      ties := ties || jsonb_build_object(tid, jsonb_build_object(
        'stage', i,
        'h', case when pr -> 0 ->> 't' = 'seed' then pr -> 0 else (pr -> 0) - 'seed' end,
        'a', case when pr -> 1 ->> 't' = 'seed' then pr -> 1 else (pr -> 1) - 'seed' end,
        'vs', least((pr -> 0 ->> 'seed')::int, (pr -> 1 ->> 'seed')::int)));
      cur := cur || tid;
      j := j + 1;
    end loop;

    v_legs := case when (p_answers -> 'legs' ->> i::text) = '2' then 2 else 1 end;
    v_name := nullif(trim(coalesce(p_answers -> 'names' ->> i::text, '')), '');
    stages := stages || jsonb_build_object(
      'no', i,
      'name', coalesce(v_name,
        case when i = k then 'Final'
             when i = k - 1 then 'Yarı Final'
             when i = k - 2 and e[i] + w = 8 then 'Çeyrek Final'
             else i || '. Tur' end),
      'teams', e[i] + w,
      'entrants', to_jsonb(ent),
      'pairing', mode,
      'legs', v_legs,
      'tiebreak', coalesce(p_answers -> 'tiebreaks' ->> i::text, v_tb));
    prev := cur;
  end loop;

  if cardinality(prev) <> 1 then
    raise exception 'Ağaç kurulamadı (final tek eşleşme değil).';
  end if;
  res := public.playoff__place(ties, prev[1], 0);
  ties := res -> 'ties';

  -- Kodlar: tur ve satır sırasıyla M1..Mn.
  select jsonb_object_agg(key, 'M' || rn)
    into codes
    from (select key, row_number() over (
                   order by (value ->> 'stage')::int, (value ->> 'y')::numeric) rn
            from jsonb_each(ties)) q;

  select jsonb_agg(jsonb_build_object(
           'code', codes ->> key,
           'stage', (value ->> 'stage')::int,
           'y', value -> 'y',
           'h', case when value -> 'h' ->> 't' = 'win'
                     then jsonb_set(value -> 'h', '{tie}', codes -> (value -> 'h' ->> 'tie'))
                     else value -> 'h' end,
           'a', case when value -> 'a' ->> 't' = 'win'
                     then jsonb_set(value -> 'a', '{tie}', codes -> (value -> 'a' ->> 'tie'))
                     else value -> 'a' end)
         order by (value ->> 'stage')::int, (value ->> 'y')::numeric)
    into out_ties
    from jsonb_each(ties);

  return jsonb_build_object(
    'v', 1,
    'teams', v_t,
    'ranked', v_ranked,
    'rows', (res ->> 'slot')::int,
    'stages', stages,
    'ties', out_ties,
    'pools', pools);
end;
$$;

-- ---------------------------------------------------------------------------
-- Durum: taraflar, kazananlar (yazmadan)
-- ---------------------------------------------------------------------------

-- Bir tarafın takımı: {team, void, pending}.
create or replace function public.playoff__resolve(
  b public.playoff_brackets, st jsonb, s jsonb, pick jsonb
)
returns jsonb
language plpgsql
stable
set search_path to ''
as $$
declare
  v_pool jsonb;
  v_order jsonb;
  v_mem jsonb;
begin
  if jsonb_typeof(pick) = 'string' then
    return jsonb_build_object('team', pick, 'void', false, 'picked', true);
  end if;
  if s ->> 't' = 'seed' then
    return jsonb_build_object('team', b.ranking -> ((s ->> 'seed')::int - 1), 'void', false);
  elsif s ->> 't' = 'win' then
    if coalesce((st -> (s ->> 'tie') ->> 'void')::boolean, false) then
      return jsonb_build_object('team', null, 'void', true);
    end if;
    return jsonb_build_object('team', st -> (s ->> 'tie') -> 'winner', 'void', false);
  elsif s ->> 't' = 'pool' then
    v_pool := b.definition -> 'pools' -> (s ->> 'pool');
    if jsonb_array_length(v_pool -> 'members') = 1 then
      v_mem := v_pool -> 'members' -> 0;
    else
      v_order := b.draws -> (s ->> 'pool') -> 'order';
      if v_order is null then
        return jsonb_build_object('team', null, 'void', false, 'pending', true);
      end if;
      v_mem := v_pool -> 'members' -> ((v_order ->> (s ->> 'pos')::int)::int);
    end if;
    return public.playoff__resolve(b, st, v_mem, null)
           || jsonb_build_object('seed', v_mem -> 'seed');
  end if;
  return jsonb_build_object('team', null, 'void', false);
end;
$$;

-- Bir takımın maçtaki golü / penaltısı (takım maçta değilse null).
create or replace function public.playoff__goals(m jsonb, p_team text, p_pens boolean default false)
returns int
language sql
immutable
set search_path to ''
as $$
  select case
    when m is null or p_team is null then null
    when m ->> 'home_team_id' = p_team
      then case when p_pens then (m ->> 'home_pens')::int else (m ->> 'home_score')::int end
    when m ->> 'away_team_id' = p_team
      then case when p_pens then (m ->> 'away_pens')::int else (m ->> 'away_score')::int end
  end
$$;

-- Ağacın anlık durumu: {kod: {h, a, hv, av, hp, ap, legs, flip, winner,
--   void, how, matches:[...], sh, sa, ph, pa}}. sh/sa: tarafların golü
--   (oynanan ayakların toplamı), ph/pa: penaltılar.
create or replace function public.playoff_state(b public.playoff_brackets)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  st jsonb := '{}'::jsonb;
  t jsonb;
  stg jsonb;
  ov jsonb;
  code text;
  hs jsonb;
  ax jsonb;
  th text;
  ta text;
  legs int;
  ms jsonb;
  m1 jsonb;
  m2 jsonb;
  w text;
  v boolean;
  how text;
  sh int;
  sa int;
  ph int;
  pa int;
  x jsonb;
  played boolean;
begin
  for t in
    select q.x from jsonb_array_elements(b.definition -> 'ties') q(x)
     order by (q.x ->> 'stage')::int, (q.x ->> 'y')::numeric
  loop
    code := t ->> 'code';
    ov := coalesce(b.overrides -> code, '{}'::jsonb);
    stg := b.definition -> 'stages' -> ((t ->> 'stage')::int - 1);
    hs := public.playoff__resolve(b, st, t -> 'h', ov -> 'pick_h');
    ax := public.playoff__resolve(b, st, t -> 'a', ov -> 'pick_a');
    th := hs ->> 'team';
    ta := ax ->> 'team';
    legs := coalesce((ov ->> 'legs')::int, (stg ->> 'legs')::int, 1);

    select coalesce(jsonb_agg(jsonb_build_object(
             'id', m.id, 'leg', m.playoff_leg, 'status', m.status,
             'home_team_id', m.home_team_id, 'away_team_id', m.away_team_id,
             'home_score', m.home_score, 'away_score', m.away_score,
             'home_pens', m.home_pens, 'away_pens', m.away_pens,
             'decision', m.abandon_decision, 'date', m.match_date,
             'time', m.match_time, 'kickoff_at', m.kickoff_at)
             order by m.playoff_leg), '[]'::jsonb)
      into ms
      from public.matches m
     where b.id is not null
       and m.playoff_bracket_id = b.id
       and m.playoff_tie_code = code
       and m.deleted_at is null;

    m1 := (select q.x from jsonb_array_elements(ms) q(x) where (q.x ->> 'leg')::int = 1);
    m2 := (select q.x from jsonb_array_elements(ms) q(x) where (q.x ->> 'leg')::int = 2);
    w := null;
    v := false;
    how := null;

    -- Tarafların golleri (oynanan ayaklar) ve penaltılar.
    sh := null; sa := null; ph := null; pa := null;
    for x in select q.x from jsonb_array_elements(ms) q(x) loop
      played := x ->> 'status' in ('live', 'halftime', 'finished');
      if played and (x ->> 'leg')::int <= legs then
        sh := coalesce(sh, 0) + coalesce(public.playoff__goals(x, th), 0);
        sa := coalesce(sa, 0) + coalesce(public.playoff__goals(x, ta), 0);
        if (x ->> 'leg')::int = legs and x ->> 'home_pens' is not null then
          ph := public.playoff__goals(x, th, true);
          pa := public.playoff__goals(x, ta, true);
        end if;
      end if;
    end loop;

    if coalesce((ov ->> 'void')::boolean, false) then
      v := true; how := 'void';
    elsif coalesce((hs ->> 'void')::boolean, false) and coalesce((ax ->> 'void')::boolean, false) then
      v := true; how := 'void';
    elsif coalesce((hs ->> 'void')::boolean, false) then
      if ta is not null then w := ta; how := 'bye'; end if;
    elsif coalesce((ax ->> 'void')::boolean, false) then
      if th is not null then w := th; how := 'bye'; end if;
    elsif ov ->> 'walkover' in ('h', 'a') then
      w := case when ov ->> 'walkover' = 'h' then th else ta end;
      how := 'walkover';
    elsif exists (select 1 from jsonb_array_elements(ms) q(x)
                   where (q.x ->> 'leg')::int <= legs
                     and q.x ->> 'status' = 'cancelled'
                     and q.x ->> 'decision' = 'cift_hukmen') then
      v := true; how := 'double_forfeit';
    elsif legs = 1 and m1 ->> 'status' = 'finished' then
      w := case
        when (m1 ->> 'home_score')::int > (m1 ->> 'away_score')::int then m1 ->> 'home_team_id'
        when (m1 ->> 'home_score')::int < (m1 ->> 'away_score')::int then m1 ->> 'away_team_id'
        when coalesce((m1 ->> 'home_pens')::int, 0) > coalesce((m1 ->> 'away_pens')::int, 0) then m1 ->> 'home_team_id'
        when coalesce((m1 ->> 'home_pens')::int, 0) < coalesce((m1 ->> 'away_pens')::int, 0) then m1 ->> 'away_team_id'
      end;
      if w is not null then how := 'match'; end if;
    elsif legs = 2 and m1 ->> 'status' = 'finished' and m2 ->> 'status' = 'finished' then
      -- Toplam skor (takım bazında); eşitse 2. ayak penaltıları.
      declare
        t1 text := m2 ->> 'home_team_id';
        t2 text := m2 ->> 'away_team_id';
        g1 int := (m2 ->> 'home_score')::int + coalesce(public.playoff__goals(m1, t1), 0);
        g2 int := (m2 ->> 'away_score')::int + coalesce(public.playoff__goals(m1, t2), 0);
      begin
        w := case
          when g1 > g2 then t1
          when g1 < g2 then t2
          when coalesce((m2 ->> 'home_pens')::int, 0) > coalesce((m2 ->> 'away_pens')::int, 0) then t1
          when coalesce((m2 ->> 'home_pens')::int, 0) < coalesce((m2 ->> 'away_pens')::int, 0) then t2
        end;
        if w is not null then how := 'match'; end if;
      end;
    end if;

    st := st || jsonb_build_object(code, jsonb_build_object(
      'h', th, 'a', ta,
      'hv', coalesce((hs ->> 'void')::boolean, false),
      'av', coalesce((ax ->> 'void')::boolean, false),
      'hp', coalesce((hs ->> 'pending')::boolean, false),
      'ap', coalesce((ax ->> 'pending')::boolean, false),
      'hseed', hs -> 'seed', 'aseed', ax -> 'seed',
      'legs', legs,
      'flip', coalesce((ov ->> 'host_flip')::boolean, false),
      'winner', w, 'void', v, 'how', how,
      'sh', sh, 'sa', sa, 'ph', ph, 'pa', pa,
      'matches', ms));
  end loop;
  return st;
end;
$$;

-- Eşleşme ve sonraki tüm eşleşmeler (kazananı akan).
create or replace function public.playoff__downstream(p_def jsonb, p_codes text[])
returns text[]
language plpgsql
immutable
set search_path to ''
as $$
declare
  acc text[] := p_codes;
  nxt text[];
begin
  loop
    select coalesce(array_agg(distinct t ->> 'code'), '{}')
      into nxt
      from jsonb_array_elements(p_def -> 'ties') t
     where ((t -> 'h' ->> 't' = 'win' and t -> 'h' ->> 'tie' = any (acc))
         or (t -> 'a' ->> 't' = 'win' and t -> 'a' ->> 'tie' = any (acc)))
       and not (t ->> 'code' = any (acc));
    exit when cardinality(nxt) = 0;
    acc := acc || nxt;
  end loop;
  return acc;
end;
$$;

-- Eşleşmelerde başlamış maç var mı (başlamış: oynanıyor / bitti / karar).
create or replace function public.playoff__started(p_bracket uuid, p_codes text[])
returns text[]
language sql
stable
set search_path to ''
as $$
  select coalesce(array_agg(distinct m.playoff_tie_code), '{}')
    from public.matches m
   where m.playoff_bracket_id = p_bracket
     and m.deleted_at is null
     and (p_codes is null or m.playoff_tie_code = any (p_codes))
     and m.status not in ('notStarted', 'postponed')
$$;

-- ---------------------------------------------------------------------------
-- Senkron: maçları ağaca uydurur (yalnız başlamamış maçlar değişir)
-- ---------------------------------------------------------------------------

create or replace function public.playoff_sync(p_id uuid, p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets;
  st jsonb;
  t jsonb;
  x jsonb;
  stg jsonb;
  code text;
  l int;
  legs int;
  th uuid;
  ta uuid;
  hm uuid;
  aw uuid;
  tmp uuid;
  tb text;
  rnd text;
  want boolean;
  known boolean;
  decided_out boolean;
  m public.matches;
  l1 public.matches;
  ch int;
  ca int;
  conflicts text[] := '{}';
  v_prev text := coalesce(current_setting('app.playoff_sync', true), '');
begin
  select * into b from public.playoff_brackets where id = p_id for update;
  if not found or b.status <> 'published' then
    return jsonb_build_object('conflicts', '[]'::jsonb);
  end if;
  perform set_config('app.playoff_sync', '1', true);
  st := public.playoff_state(b);

  for t in
    select q.x from jsonb_array_elements(b.definition -> 'ties') q(x)
     order by (q.x ->> 'stage')::int, (q.x ->> 'y')::numeric
  loop
    code := t ->> 'code';
    x := st -> code;
    stg := b.definition -> 'stages' -> ((t ->> 'stage')::int - 1);
    legs := (x ->> 'legs')::int;
    th := (x ->> 'h')::uuid;
    ta := (x ->> 'a')::uuid;
    known := th is not null and ta is not null;
    decided_out := coalesce(x ->> 'how' in ('void', 'walkover', 'bye'), false);

    for l in 1..2 loop
      select * into m from public.matches
       where playoff_bracket_id = b.id and playoff_tie_code = code
         and playoff_leg = l and deleted_at is null;
      want := known and not decided_out
              and not coalesce((x ->> 'void')::boolean, false)
              and l <= legs;
      if legs = 1 then
        hm := th; aw := ta;
      elsif l = 1 then
        hm := ta; aw := th;
      else
        hm := th; aw := ta;
      end if;
      if (x ->> 'flip')::boolean then
        tmp := hm; hm := aw; aw := tmp;
      end if;
      tb := case when legs = 2 and l = 1 then 'agg_leg1'
                 else coalesce(stg ->> 'tiebreak', 'pens') end;
      rnd := (stg ->> 'name') || case when legs = 2 then ' · ' || l || '. Ayak' else '' end;

      if found and m.status not in ('notStarted', 'postponed') then
        -- Başlamış maç: takımlar ağaçla uyuşmalı (karar verilmiş eşleşme hariç).
        if not decided_out and not (code = any (conflicts))
           and (l > legs or not known
                or not ((m.home_team_id = th and m.away_team_id = ta)
                        or (m.home_team_id = ta and m.away_team_id = th))) then
          conflicts := conflicts || code;
        end if;
        if (m.cup_round, m.cup_name) is distinct from (rnd, b.name) then
          update public.matches set cup_round = rnd, cup_name = b.name where id = m.id;
        end if;
      elsif found and not want then
        delete from public.matches where id = m.id;
      elsif found then
        if (m.home_team_id, m.away_team_id, m.tiebreak, m.cup_round, m.cup_name)
           is distinct from (hm, aw, tb, rnd, b.name) then
          update public.matches
             set home_team_id = hm, away_team_id = aw, tiebreak = tb,
                 cup_round = rnd, cup_name = b.name
           where id = m.id;
        end if;
      elsif want then
        insert into public.matches (
          season_id, league_id, group_id, home_team_id, away_team_id, week,
          status, tiebreak, cup_name, cup_round,
          playoff_bracket_id, playoff_tie_code, playoff_leg
        ) values (
          b.season_id, b.league_id, b.group_id, hm, aw,
          b.base_week + (t ->> 'stage')::int,
          'notStarted', tb, b.name, rnd,
          b.id, code, l
        );
      end if;
    end loop;

    -- Rövanş: 1. ayak gollerini 2. ayağa taşı (toplam skor hesabı için).
    select * into m from public.matches
     where playoff_bracket_id = b.id and playoff_tie_code = code
       and playoff_leg = 2 and deleted_at is null;
    if found then
      select * into l1 from public.matches
       where playoff_bracket_id = b.id and playoff_tie_code = code
         and playoff_leg = 1 and deleted_at is null;
      ch := null; ca := null;
      if found and l1.status = 'finished' then
        ch := case when l1.home_team_id = m.home_team_id then l1.home_score
                   when l1.away_team_id = m.home_team_id then l1.away_score end;
        ca := case when l1.home_team_id = m.away_team_id then l1.home_score
                   when l1.away_team_id = m.away_team_id then l1.away_score end;
      end if;
      if (m.playoff_carry_h, m.playoff_carry_a) is distinct from (ch, ca) then
        update public.matches set playoff_carry_h = ch, playoff_carry_a = ca where id = m.id;
      end if;
    end if;
  end loop;

  perform set_config('app.playoff_sync', v_prev, true);

  if cardinality(conflicts) > 0 then
    if not p_force then
      raise exception 'Bu değişiklik başlamış Play-Off maçlarını etkiliyor (%). Önce o maçları geri alın.',
        array_to_string(conflicts, ', ')
        using hint = 'playoff_conflict';
    end if;
    -- Zorla: oynanmış maç gerçektir; eşleşmenin takımları maça sabitlenir
    -- (sonraki senkronlar çakışma görmez).
    foreach code in array conflicts loop
      x := st -> code;
      select * into m from public.matches
       where playoff_bracket_id = b.id and playoff_tie_code = code
         and deleted_at is null and status not in ('notStarted', 'postponed')
         and playoff_leg <= (x ->> 'legs')::int
       order by playoff_leg limit 1;
      if found then
        -- Ev sahibi h tarafı mı (tek maç / 2. ayak düz, 1. ayak ters; çevirme tersler).
        if ((x ->> 'legs')::int = 1 or m.playoff_leg = 2) <> coalesce((x ->> 'flip')::boolean, false) then
          hm := m.home_team_id; aw := m.away_team_id;
        else
          hm := m.away_team_id; aw := m.home_team_id;
        end if;
        update public.playoff_brackets
           set overrides = overrides || jsonb_build_object(code,
                 coalesce(overrides -> code, '{}'::jsonb)
                 || jsonb_build_object('pick_h', hm, 'pick_a', aw)),
               version = version + 1, updated_at = now()
         where id = b.id;
      end if;
    end loop;
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (b.id, 'force', jsonb_build_object('conflicts', to_jsonb(conflicts)));
    return jsonb_build_object('conflicts', to_jsonb(conflicts))
           || jsonb_build_object('after', public.playoff_sync(p_id, false));
  end if;
  return jsonb_build_object('conflicts', to_jsonb(conflicts));
end;
$$;

-- Play-Off maçının durumu / sonucu / kararı değişince ağaç ilerler.
create or replace function public.matches_playoff_sync()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_b uuid;
begin
  if current_setting('app.playoff_sync', true) = '1' then
    return null;
  end if;
  if tg_op = 'DELETE' then
    v_b := old.playoff_bracket_id;
  else
    v_b := coalesce(new.playoff_bracket_id, old.playoff_bracket_id);
    if v_b is null then
      return null;
    end if;
    if new.status is not distinct from old.status
       and new.abandon_decision is not distinct from old.abandon_decision
       and new.deleted_at is not distinct from old.deleted_at
       and new.playoff_bracket_id is not distinct from old.playoff_bracket_id
       and new.home_team_id is not distinct from old.home_team_id
       and new.away_team_id is not distinct from old.away_team_id
       and (new.status not in ('finished', 'cancelled')
            or (new.home_score is not distinct from old.home_score
                and new.away_score is not distinct from old.away_score
                and new.home_pens is not distinct from old.home_pens
                and new.away_pens is not distinct from old.away_pens)) then
      return null;
    end if;
  end if;
  if v_b is not null then
    perform public.playoff_sync(v_b, current_setting('app.playoff_force', true) = '1');
  end if;
  return null;
end;
$$;

drop trigger if exists matches_playoff_sync on public.matches;
create trigger matches_playoff_sync
  after update or delete on public.matches
  for each row execute function public.matches_playoff_sync();

-- Rövanş maçı 1. ayak bitmeden başlamaz.
create or replace function public.matches_playoff_gate()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if new.playoff_leg = 2 and new.playoff_bracket_id is not null
     and old.status in ('notStarted', 'postponed')
     and new.status in ('live', 'halftime', 'finished')
     and not exists (
       select 1 from public.matches l
        where l.playoff_bracket_id = new.playoff_bracket_id
          and l.playoff_tie_code = new.playoff_tie_code
          and l.playoff_leg = 1 and l.deleted_at is null
          and l.status = 'finished') then
    raise exception 'Rövanş maçı başlamadan önce 1. ayak bitmeli.';
  end if;
  return new;
end;
$$;

drop trigger if exists matches_playoff_gate on public.matches;
create trigger matches_playoff_gate
  before update on public.matches
  for each row execute function public.matches_playoff_gate();

-- ---------------------------------------------------------------------------
-- Görünüm (sunucu güdümlü): kutular, çizgiler, yazılar hazır
-- ---------------------------------------------------------------------------

-- Bir tarafın yer tutucu yazısı ("7. sıra", "M1 galibi", "X kolu · 1.–2.").
create or replace function public.playoff__hint(p_def jsonb, s jsonb)
returns text
language plpgsql
immutable
set search_path to ''
as $$
declare
  v_pool jsonb;
  lo int;
  hi int;
begin
  if s ->> 't' = 'seed' then
    return case when coalesce((p_def ->> 'ranked')::boolean, true)
                then (s ->> 'seed') || '. sıra' else 'Kura' end;
  elsif s ->> 't' = 'win' then
    return (s ->> 'tie') || ' galibi';
  elsif s ->> 't' = 'pool' then
    v_pool := p_def -> 'pools' -> (s ->> 'pool');
    if v_pool ->> 'kind' = 'manual' then return 'Elle seçilir'; end if;
    if v_pool ->> 'kind' = 'blind' then return 'Kura'; end if;
    select min((mm ->> 'seed')::int), max((mm ->> 'seed')::int) into lo, hi
      from jsonb_array_elements(v_pool -> 'members') mm;
    return (s ->> 'label') || ' · '
           || case when lo = hi then lo || '.' else lo || '.–' || hi || '.' end;
  end if;
  return '';
end;
$$;

create or replace function public.playoff_render(b public.playoff_brackets, st jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  def jsonb := b.definition;
  tm jsonb;
  nodes jsonb := '[]'::jsonb;
  edges jsonb := '[]'::jsonb;
  cols jsonb := '[]'::jsonb;
  banners jsonb := '[]'::jsonb;
  pools jsonb := '[]'::jsonb;
  t jsonb;
  x jsonb;
  stg jsonb;
  code text;
  side text;
  team text;
  sides jsonb;
  badges jsonb;
  legs_out jsonb;
  foot text;
  mm jsonb;
  win text;
  ranked boolean := coalesce((def ->> 'ranked')::boolean, true);
  champ jsonb := null;
  k int := jsonb_array_length(def -> 'stages');
  pk text;
  pv jsonb;
  n_live int;
  v_legs_all int[];
begin
  -- Takım adları ve armaları (sıradaki + maçtaki takımlar).
  select coalesce(jsonb_object_agg(tt.id, jsonb_build_object(
           'name', tt.name, 'short', nullif(trim(coalesce(tt.short_name, '')), ''),
           'logo', tt.logo_url)), '{}'::jsonb)
    into tm
    from public.teams tt
   where tt.id::text in (
     select jsonb_array_elements_text(b.ranking)
     union
     select q.v ->> 'home_team_id' from jsonb_each(st) e,
            jsonb_array_elements(e.value -> 'matches') q(v)
     union
     select q.v ->> 'away_team_id' from jsonb_each(st) e,
            jsonb_array_elements(e.value -> 'matches') q(v));

  for t in
    select q.x from jsonb_array_elements(def -> 'ties') q(x)
     order by (q.x ->> 'stage')::int, (q.x ->> 'y')::numeric
  loop
    code := t ->> 'code';
    x := st -> code;
    win := x ->> 'winner';
    sides := '[]'::jsonb;
    foreach side in array array['h', 'a'] loop
      team := x ->> side;
      sides := sides || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'team_id', team,
        'name', tm -> team ->> 'name',
        'short', tm -> team ->> 'short',
        'logo', tm -> team ->> 'logo',
        'hint', case
                  when team is not null then null
                  when (x ->> (side || 'v'))::boolean then 'Rakip yok'
                  else public.playoff__hint(def, t -> side) end,
        'sub', case
                 when team is null or not ranked then null
                 when t -> side ->> 't' = 'seed' then (t -> side ->> 'seed') || '. sıra'
                 when t -> side ->> 't' = 'pool' and x ? (side || 'seed')
                   then (x ->> (side || 'seed')) || '. sıra' end,
        'score', case when side = 'h' then x -> 'sh' else x -> 'sa' end,
        'pens', case when side = 'h' then x -> 'ph' else x -> 'pa' end,
        'win', case when win is not null and team is not null then team = win end,
        'out', case when coalesce((x ->> 'void')::boolean, false) then true end)));
    end loop;

    badges := '[]'::jsonb;
    if (x ->> 'legs')::int = 2 then
      badges := badges || jsonb_build_array(jsonb_build_object('text', 'Rövanşlı', 'tone', 'info'));
    end if;
    if (x ->> 'hp')::boolean or (x ->> 'ap')::boolean then
      badges := badges || jsonb_build_array(jsonb_build_object(
        'text', case when exists (
                       select 1 from jsonb_each(def -> 'pools') p
                        where p.key in (t -> 'h' ->> 'pool', t -> 'a' ->> 'pool')
                          and p.value ->> 'kind' = 'manual')
                     then 'Elle seçilecek' else 'Kura bekleniyor' end,
        'tone', 'warn'));
    end if;
    select count(*) into n_live from jsonb_array_elements(x -> 'matches') q(v)
     where q.v ->> 'status' in ('live', 'halftime');
    if n_live > 0 then
      badges := badges || jsonb_build_array(jsonb_build_object('text', 'Canlı', 'tone', 'live'));
    end if;

    legs_out := '[]'::jsonb;
    for mm in select q.v from jsonb_array_elements(x -> 'matches') q(v) loop
      legs_out := legs_out || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'match_id', mm ->> 'id',
        'leg', (mm ->> 'leg')::int,
        'label', case when (x ->> 'legs')::int = 2 then (mm ->> 'leg') || '. Ayak' end,
        'status', mm ->> 'status',
        'home_team_id', mm ->> 'home_team_id',
        'away_team_id', mm ->> 'away_team_id',
        'score', case when mm ->> 'status' in ('live', 'halftime', 'finished')
                      then (mm ->> 'home_score') || '–' || (mm ->> 'away_score') end,
        'when', case when mm ->> 'date' is not null
                     then to_char((mm ->> 'date')::date, 'DD.MM')
                          || coalesce(' ' || nullif(mm ->> 'time', ''), '') end)));
    end loop;

    foot := case
      when x ->> 'how' = 'walkover' then 'Hükmen'
      when x ->> 'how' = 'bye' then 'Rakipsiz tur atladı'
      when x ->> 'how' in ('void', 'double_forfeit') then 'İki takım da elendi'
      when x ->> 'ph' is not null and win is not null
        then 'Pen. ' || (x ->> 'ph') || '–' || (x ->> 'pa')
      when (x ->> 'legs')::int = 2 and x ->> 'sh' is not null
        then 'Toplam ' || (x ->> 'sh') || '–' || (x ->> 'sa')
      when jsonb_array_length(x -> 'matches') > 0
           and x -> 'matches' -> 0 ->> 'status' in ('notStarted', 'postponed')
        then coalesce((select to_char((q.v ->> 'date')::date, 'DD.MM')
                              || coalesce(' ' || nullif(q.v ->> 'time', ''), '')
                         from jsonb_array_elements(x -> 'matches') q(v)
                        where q.v ->> 'date' is not null
                        order by (q.v ->> 'leg')::int limit 1), 'Tarih bekleniyor')
    end;

    nodes := nodes || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'id', code,
      'type', 'tie',
      'x', (t ->> 'stage')::int - 1,
      'y', t -> 'y',
      'stage', (t ->> 'stage')::int,
      'title', code,
      'sides', sides,
      'badges', badges,
      'legs', legs_out,
      'leg_count', (x ->> 'legs')::int,
      'flip', coalesce((x ->> 'flip')::boolean, false),
      'foot', foot,
      'match_id', x -> 'matches' -> 0 ->> 'id',
      'done', win is not null or coalesce((x ->> 'void')::boolean, false))));

    foreach side in array array['h', 'a'] loop
      if t -> side ->> 't' = 'win' then
        edges := edges || jsonb_build_array(jsonb_build_object(
          'from', t -> side ->> 'tie', 'to', code, 'side', side));
      end if;
    end loop;

    if (t ->> 'stage')::int = k and win is not null then
      champ := jsonb_strip_nulls(jsonb_build_object(
        'team_id', win, 'name', tm -> win ->> 'name',
        'short', tm -> win ->> 'short', 'logo', tm -> win ->> 'logo'));
    end if;
  end loop;

  for stg in select q.x from jsonb_array_elements(def -> 'stages') q(x) order by (q.x ->> 'no')::int loop
    select array_agg(distinct (st -> (q.x ->> 'code') ->> 'legs')::int)
      into v_legs_all
      from jsonb_array_elements(def -> 'ties') q(x)
     where (q.x ->> 'stage')::int = (stg ->> 'no')::int;
    cols := cols || jsonb_build_array(jsonb_build_object(
      'x', (stg ->> 'no')::int - 1,
      'stage', (stg ->> 'no')::int,
      'title', stg ->> 'name',
      'sub', case when v_legs_all = array[1] then 'Tek maç'
                  when v_legs_all = array[2] then 'Rövanşlı'
                  else 'Tek maç / Rövanşlı' end,
      'legs', (stg ->> 'legs')::int,
      'tiebreak', stg ->> 'tiebreak',
      'pairing', stg ->> 'pairing'));
  end loop;

  -- Havuzlar (kura / elle yerleştirme) ve bekleyen kura uyarıları.
  for pk, pv in select key, value from jsonb_each(def -> 'pools') order by (value ->> 'stage')::int, key loop
    pools := pools || jsonb_build_array(jsonb_build_object(
      'code', pk,
      'stage', (pv ->> 'stage')::int,
      'kind', pv ->> 'kind',
      'drawn', jsonb_array_length(pv -> 'members') = 1 or b.draws ? pk,
      'method', b.draws -> pk ->> 'method',
      'order', b.draws -> pk -> 'order',
      'members', (select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                    'idx', (o - 1)::int,
                    'seed', (mm2 ->> 'seed')::int,
                    'label', case when ranked then (mm2 ->> 'seed') || '. sıra' end,
                    'team_id', b.ranking ->> ((mm2 ->> 'seed')::int - 1),
                    'name', tm -> (b.ranking ->> ((mm2 ->> 'seed')::int - 1)) ->> 'name',
                    'short', tm -> (b.ranking ->> ((mm2 ->> 'seed')::int - 1)) ->> 'short')) order by o)
                    from jsonb_array_elements(pv -> 'members') with ordinality q(mm2, o)),
      'slots', (select jsonb_agg(jsonb_build_object(
                  'tie', q.x ->> 'code', 'side', sd, 'pos', (q.x -> sd ->> 'pos')::int,
                  'label', q.x -> sd ->> 'label') order by (q.x -> sd ->> 'pos')::int)
                  from jsonb_array_elements(def -> 'ties') q(x), unnest(array['h', 'a']) sd
                 where q.x -> sd ->> 'pool' = pk)));
    if jsonb_array_length(pv -> 'members') > 1 and not (b.draws ? pk) then
      banners := banners || jsonb_build_array(jsonb_build_object(
        'type', 'draw',
        'pool', pk,
        'tone', 'warn',
        'text', (def -> 'stages' -> ((pv ->> 'stage')::int - 1) ->> 'name')
                || case when pv ->> 'kind' = 'manual'
                        then ': eşleşmeler belirlenecek' else ' kurası bekliyor' end));
    end if;
  end loop;

  return jsonb_strip_nulls(jsonb_build_object(
    'v', 1,
    'kind', 'playoff',
    'id', b.id,
    'name', b.name,
    'status', b.status,
    'version', b.version,
    'rows', (def ->> 'rows')::int,
    'cols', k,
    'teams', (def ->> 'teams')::int,
    'ranked', ranked,
    'match_count', (select sum(coalesce((st -> (q.x ->> 'code') ->> 'legs')::int, 1))
                      from jsonb_array_elements(def -> 'ties') q(x)),
    'columns', cols,
    'nodes', nodes,
    'edges', edges,
    'banners', banners,
    'pools', pools,
    'champion', champ));
end;
$$;

-- Yayınlanmış (ya da yetkiliyse taslak) ağacın görünümü.
create or replace function public.playoff_view(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets;
begin
  select * into b from public.playoff_brackets where id = p_id;
  if not found or not public.can_view_season(b.season_id)
     or (b.status <> 'published' and not public.owns_season(b.season_id)) then
    return null;
  end if;
  return public.playoff_render(b, public.playoff_state(b));
end;
$$;

-- Sihirbaz önizlemesi: kaydetmeden ağaç görünümü.
create or replace function public.playoff_preview(p_answers jsonb, p_ranking uuid[] default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets;
begin
  if auth.uid() is null then
    raise exception 'Giriş gerekli.' using errcode = '42501';
  end if;
  b.definition := public.playoff_build(p_answers);
  b.ranking := coalesce(to_jsonb(p_ranking), '[]'::jsonb);
  b.draws := '{}'::jsonb;
  b.overrides := '{}'::jsonb;
  b.name := coalesce(nullif(trim(coalesce(p_answers ->> 'name', '')), ''), 'Play-Off');
  b.status := 'draft';
  b.version := 0;
  return public.playoff_render(b, public.playoff_state(b));
end;
$$;

-- ---------------------------------------------------------------------------
-- Yönetim RPC'leri (admin / turnuva sahibi)
-- ---------------------------------------------------------------------------

create or replace function public.playoff__own(p_id uuid)
returns public.playoff_brackets
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets;
begin
  select * into b from public.playoff_brackets where id = p_id for update;
  if not found then
    raise exception 'Play-Off ağacı bulunamadı.';
  end if;
  if not public.owns_season(b.season_id) then
    raise exception 'Play-Off ağacını yalnızca admin veya turnuva sahibi değiştirebilir.'
      using errcode = '42501';
  end if;
  return b;
end;
$$;

-- Sıralama: tekrarsız, sezonun takımları, sayı tanımla uyumlu.
create or replace function public.playoff__check_ranking(p_season uuid, p_def jsonb, p_ranking uuid[])
returns void
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if coalesce(cardinality(p_ranking), 0) <> (p_def ->> 'teams')::int then
    raise exception 'Takım sayısı tutmuyor: % takım seçilmeli.', p_def ->> 'teams';
  end if;
  if (select count(distinct x) from unnest(p_ranking) x) <> cardinality(p_ranking)
     or array_position(p_ranking, null) is not null then
    raise exception 'Bir takım iki kez seçilmiş.';
  end if;
  if exists (select 1 from unnest(p_ranking) x
              where not exists (select 1 from public.season_teams s
                                 where s.season_id = p_season and s.team_id = x)) then
    raise exception 'Seçilen takımlardan biri bu sezonda değil.';
  end if;
end;
$$;

-- Taslak oluşturur (maç açılmaz; yayınlanınca açılır).
create or replace function public.playoff_create(
  p_season uuid,
  p_group uuid,
  p_name text,
  p_answers jsonb,
  p_ranking uuid[]
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_def jsonb;
  v_group uuid := p_group;
  v_league uuid;
  v_week int;
  v_id uuid;
  v_name text := nullif(trim(coalesce(p_name, '')), '');
begin
  if not public.owns_season(p_season) then
    raise exception 'Play-Off ağacını yalnızca admin veya turnuva sahibi kurabilir.'
      using errcode = '42501';
  end if;
  if v_name is null then
    raise exception 'Play-Off adı gerekli.';
  end if;
  v_def := public.playoff_build(p_answers);
  perform public.playoff__check_ranking(p_season, v_def, p_ranking);
  if v_group is null then
    select g.id into v_group from public.groups g
     where g.season_id = p_season and g.deleted_at is null;
    if (select count(*) from public.groups g
         where g.season_id = p_season and g.deleted_at is null) <> 1 then
      v_group := null;
    end if;
  end if;
  if exists (select 1 from public.playoff_brackets
              where season_id = p_season and group_id is not distinct from v_group
                and name = v_name) then
    raise exception '"%" adında bir Play-Off zaten var.', v_name;
  end if;
  select league_id into v_league from public.seasons where id = p_season;
  select coalesce(max(week), 0) into v_week from public.matches
   where season_id = p_season and group_id is not distinct from v_group
     and tiebreak is null and playoff_bracket_id is null and deleted_at is null;

  insert into public.playoff_brackets (
    season_id, league_id, group_id, name, answers, definition, ranking, base_week
  ) values (
    p_season, v_league, v_group, v_name, coalesce(p_answers, '{}'::jsonb), v_def,
    to_jsonb(p_ranking), v_week
  )
  returning id into v_id;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (v_id, 'create', jsonb_build_object('answers', p_answers, 'ranking', to_jsonb(p_ranking)));
  return v_id;
end;
$$;

-- Taslağı yeniden kurar (sihirbazda geri dönüp değiştirme). Kura silinir.
create or replace function public.playoff_redefine(p_id uuid, p_name text, p_answers jsonb, p_ranking uuid[])
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_def jsonb;
begin
  if b.status <> 'draft' then
    raise exception 'Yayınlanmış ağacın yapısı değiştirilemez.';
  end if;
  v_def := public.playoff_build(p_answers);
  perform public.playoff__check_ranking(b.season_id, v_def, p_ranking);
  update public.playoff_brackets
     set name = coalesce(nullif(trim(coalesce(p_name, '')), ''), name),
         answers = coalesce(p_answers, '{}'::jsonb), definition = v_def,
         ranking = to_jsonb(p_ranking), draws = '{}'::jsonb, overrides = '{}'::jsonb,
         version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (p_id, 'redefine', jsonb_build_object('answers', p_answers, 'ranking', to_jsonb(p_ranking)));
end;
$$;

-- Yayınlar: herkes görür, taraflar belli maçlar fikstüre eklenir.
create or replace function public.playoff_publish(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
begin
  if b.status = 'published' then
    return public.playoff_sync(p_id, false);
  end if;
  update public.playoff_brackets
     set status = 'published', version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action) values (p_id, 'publish');
  return public.playoff_sync(p_id, false);
end;
$$;

-- Sıralamayı yeniler: yalnız hiçbir maç başlamadan ve kura çekilmeden.
create or replace function public.playoff_set_ranking(p_id uuid, p_ranking uuid[])
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
begin
  if cardinality(public.playoff__started(p_id, null)) > 0 then
    raise exception 'Play-Off maçı başladı; sıralama değiştirilemez.';
  end if;
  if b.draws <> '{}'::jsonb then
    raise exception 'Kura çekildi; sıralamayı değiştirmek için önce kurayı sıfırlayın.';
  end if;
  perform public.playoff__check_ranking(b.season_id, b.definition, p_ranking);
  update public.playoff_brackets
     set ranking = to_jsonb(p_ranking), version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (p_id, 'ranking', jsonb_build_object('old', b.ranking, 'new', to_jsonb(p_ranking)));
  return public.playoff_sync(p_id, false);
end;
$$;

-- Kura: p_order null → uygulama çeker (rastgele); dizi → salondaki sonuç
-- (p_order[konum] = üye sırası, 0'dan).
create or replace function public.playoff_draw(p_id uuid, p_pool text, p_order int[] default null)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_pool jsonb := b.definition -> 'pools' -> p_pool;
  n int;
  v_order int[] := p_order;
  v_codes text[];
begin
  if v_pool is null then
    raise exception 'Kura havuzu bulunamadı.';
  end if;
  if b.draws ? p_pool then
    raise exception 'Bu kura çekildi; yeniden çekmek için önce sıfırlayın.';
  end if;
  n := jsonb_array_length(v_pool -> 'members');
  if v_order is null then
    select array_agg(i order by random()) into v_order from generate_series(0, n - 1) i;
  end if;
  if cardinality(v_order) <> n
     or (select array_agg(x order by x) from unnest(v_order) x)
        is distinct from (select array_agg(i order by i) from generate_series(0, n - 1) i) then
    raise exception 'Kura sonucu eksik ya da hatalı: her takım bir kez yerleşmeli.';
  end if;
  select array_agg(distinct q.x ->> 'code') into v_codes
    from jsonb_array_elements(b.definition -> 'ties') q(x)
   where q.x -> 'h' ->> 'pool' = p_pool or q.x -> 'a' ->> 'pool' = p_pool;
  if cardinality(public.playoff__started(p_id, v_codes)) > 0 then
    raise exception 'Bu kuranın maçı başladı.';
  end if;
  update public.playoff_brackets
     set draws = draws || jsonb_build_object(p_pool, jsonb_build_object(
           'order', to_jsonb(v_order),
           'method', case when p_order is null then 'random' else 'manual' end,
           'at', now(), 'by', auth.uid())),
         version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, pool, payload)
  values (p_id, 'draw', p_pool, jsonb_build_object(
    'order', to_jsonb(v_order),
    'method', case when p_order is null then 'random' else 'manual' end));
  return public.playoff_sync(p_id, false);
end;
$$;

-- Kurayı sıfırlar: bu kuranın ve sonraki eşleşmelerin hiçbir maçı başlamamış olmalı.
create or replace function public.playoff_reset_draw(p_id uuid, p_pool text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_codes text[];
  v_started text[];
begin
  if not (b.draws ? p_pool) then
    return jsonb_build_object('conflicts', '[]'::jsonb);
  end if;
  select coalesce(array_agg(distinct q.x ->> 'code'), '{}') into v_codes
    from jsonb_array_elements(b.definition -> 'ties') q(x)
   where q.x -> 'h' ->> 'pool' = p_pool or q.x -> 'a' ->> 'pool' = p_pool;
  v_started := public.playoff__started(p_id, public.playoff__downstream(b.definition, v_codes));
  if cardinality(v_started) > 0 then
    raise exception 'Kura sıfırlanamaz: başlamış maç var (%).', array_to_string(v_started, ', ');
  end if;
  update public.playoff_brackets
     set draws = draws - p_pool, version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, pool, payload)
  values (p_id, 'reset_draw', p_pool, b.draws -> p_pool);
  return public.playoff_sync(p_id, false);
end;
$$;

-- Eşleşme düzeltmesi:
--   pick      {side: h|a, team: uuid|null}  takımı elle seç (null: kaldır)
--   legs      {legs: 1|2}                   tek maç / rövanşlı
--   host_flip {on: bool}                    ev sahipliğini çevir
--   walkover  {side: h|a|null}              hükmen galip (null: kaldır)
--   void      {on: bool}                    iki takım da elendi
-- p_force: başlamış maçları etkileyen düzeltmeyi kayıt düşerek uygular.
create or replace function public.playoff_override(
  p_id uuid, p_tie text, p_action text, p_value jsonb, p_force boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_old jsonb;
  v_new jsonb;
  v_started boolean;
  v_res jsonb;
begin
  if not exists (select 1 from jsonb_array_elements(b.definition -> 'ties') q(x)
                  where q.x ->> 'code' = p_tie) then
    raise exception 'Eşleşme bulunamadı: %', p_tie;
  end if;
  v_old := coalesce(b.overrides -> p_tie, '{}'::jsonb);
  v_new := v_old;
  v_started := cardinality(public.playoff__started(p_id, array[p_tie])) > 0;

  if p_action = 'pick' then
    if v_started then
      raise exception 'Maç başladı; takım değiştirilemez.';
    end if;
    if p_value ->> 'side' not in ('h', 'a') then
      raise exception 'Geçersiz taraf.';
    end if;
    if p_value ->> 'team' is null then
      v_new := v_new - ('pick_' || (p_value ->> 'side'));
    else
      if not exists (select 1 from public.season_teams s
                      where s.season_id = b.season_id
                        and s.team_id = (p_value ->> 'team')::uuid) then
        raise exception 'Takım bu sezonda değil.';
      end if;
      v_new := v_new || jsonb_build_object('pick_' || (p_value ->> 'side'), p_value -> 'team');
    end if;
  elsif p_action = 'legs' then
    if v_started then
      raise exception 'Maç başladı; maç sayısı değiştirilemez.';
    end if;
    if p_value ->> 'legs' not in ('1', '2') then
      raise exception 'Geçersiz maç sayısı.';
    end if;
    v_new := v_new || jsonb_build_object('legs', (p_value ->> 'legs')::int);
  elsif p_action = 'host_flip' then
    if v_started then
      raise exception 'Maç başladı; ev sahibi değiştirilemez.';
    end if;
    v_new := case when coalesce((p_value ->> 'on')::boolean, false)
                  then v_new || '{"host_flip": true}'::jsonb
                  else v_new - 'host_flip' end;
  elsif p_action = 'walkover' then
    if p_value ->> 'side' is null then
      v_new := v_new - 'walkover';
    elsif p_value ->> 'side' in ('h', 'a') then
      v_new := (v_new - 'void') || jsonb_build_object('walkover', p_value ->> 'side');
    else
      raise exception 'Geçersiz taraf.';
    end if;
  elsif p_action = 'void' then
    v_new := case when coalesce((p_value ->> 'on')::boolean, false)
                  then (v_new - 'walkover') || '{"void": true}'::jsonb
                  else v_new - 'void' end;
  else
    raise exception 'Bilinmeyen düzeltme: %', p_action;
  end if;

  update public.playoff_brackets
     set overrides = case when v_new = '{}'::jsonb then overrides - p_tie
                          else overrides || jsonb_build_object(p_tie, v_new) end,
         version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, tie, payload)
  values (p_id, 'override:' || p_action, p_tie,
          jsonb_build_object('old', v_old, 'new', v_new, 'force', p_force));
  if p_force then
    perform set_config('app.playoff_force', '1', true);
  end if;
  v_res := public.playoff_sync(p_id, p_force);
  perform set_config('app.playoff_force', '', true);
  return v_res;
end;
$$;

-- Tur ayarı: ad her zaman; maç sayısı / eşitlik kuralı yalnız başlamamış
-- eşleşmelere uygulanır (turda başlamış maç varsa değişmez).
create or replace function public.playoff_set_stage(
  p_id uuid, p_stage int, p_name text default null, p_legs int default null, p_tiebreak text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_stage jsonb := b.definition -> 'stages' -> (p_stage - 1);
  v_codes text[];
  v_name text := nullif(trim(coalesce(p_name, '')), '');
begin
  if v_stage is null then
    raise exception 'Tur bulunamadı.';
  end if;
  select coalesce(array_agg(q.x ->> 'code'), '{}') into v_codes
    from jsonb_array_elements(b.definition -> 'ties') q(x)
   where (q.x ->> 'stage')::int = p_stage;
  if (p_legs is not null and p_legs is distinct from (v_stage ->> 'legs')::int)
     or (p_tiebreak is not null and p_tiebreak is distinct from v_stage ->> 'tiebreak') then
    if cardinality(public.playoff__started(p_id, v_codes)) > 0 then
      raise exception 'Bu turda başlamış maç var; maç sayısı ve eşitlik kuralı değiştirilemez.';
    end if;
  end if;
  if p_legs is not null and p_legs not in (1, 2) then
    raise exception 'Geçersiz maç sayısı.';
  end if;
  if p_tiebreak is not null and p_tiebreak not in ('pens', 'et_pens') then
    raise exception 'Geçersiz eşitlik kuralı.';
  end if;
  if v_name is not null and char_length(v_name) > 30 then
    raise exception 'Tur adı en çok 30 karakter.';
  end if;
  v_stage := v_stage
    || case when v_name is not null then jsonb_build_object('name', v_name) else '{}'::jsonb end
    || case when p_legs is not null then jsonb_build_object('legs', p_legs) else '{}'::jsonb end
    || case when p_tiebreak is not null then jsonb_build_object('tiebreak', p_tiebreak) else '{}'::jsonb end;
  update public.playoff_brackets
     set definition = jsonb_set(definition, array['stages', (p_stage - 1)::text], v_stage),
         -- Tur ayarı eşleşmelerin ayrı maç sayısını sıfırlar.
         overrides = case when p_legs is null then overrides else (
           select coalesce(jsonb_object_agg(key,
                    case when key = any (v_codes) then value - 'legs' else value end), '{}'::jsonb)
             from jsonb_each(overrides)) end,
         version = version + 1, updated_at = now()
   where id = p_id;
  insert into public.playoff_draw_log (bracket_id, action, payload)
  values (p_id, 'stage', jsonb_build_object('stage', p_stage, 'old', b.definition -> 'stages' -> (p_stage - 1), 'new', v_stage));
  return public.playoff_sync(p_id, false);
end;
$$;

-- Ad değiştirir (maçların kupa adı da güncellenir).
create or replace function public.playoff_rename(p_id uuid, p_name text)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
  v_name text := nullif(trim(coalesce(p_name, '')), '');
begin
  if v_name is null or char_length(v_name) > 40 then
    raise exception 'Play-Off adı 1–40 karakter olmalı.';
  end if;
  update public.playoff_brackets
     set name = v_name, version = version + 1, updated_at = now()
   where id = p_id;
  perform public.playoff_sync(p_id, false);
end;
$$;

-- Siler: hiçbir maç başlamadıysa (başlamamış maçlar da silinir).
create or replace function public.playoff_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  b public.playoff_brackets := public.playoff__own(p_id);
begin
  if cardinality(public.playoff__started(p_id, null)) > 0 then
    raise exception 'Play-Off maçı başladı; ağaç silinemez.';
  end if;
  perform set_config('app.playoff_sync', '1', true);
  delete from public.matches
   where playoff_bracket_id = p_id and status in ('notStarted', 'postponed');
  delete from public.playoff_brackets where id = p_id;
  perform set_config('app.playoff_sync', '', true);
end;
$$;

-- Yetkiler: iç fonksiyonlar kapalı; yönetim RPC'leri girişli kullanıcıya
-- (yetki içeride owns_season ile), görünüm herkese.
revoke execute on function public.playoff__entrants(int, int[]) from public, anon, authenticated;
revoke execute on function public.playoff__place(jsonb, text, int) from public, anon, authenticated;
revoke execute on function public.playoff__resolve(public.playoff_brackets, jsonb, jsonb, jsonb) from public, anon, authenticated;
revoke execute on function public.playoff__goals(jsonb, text, boolean) from public, anon, authenticated;
revoke execute on function public.playoff__downstream(jsonb, text[]) from public, anon, authenticated;
revoke execute on function public.playoff__started(uuid, text[]) from public, anon, authenticated;
revoke execute on function public.playoff__hint(jsonb, jsonb) from public, anon, authenticated;
revoke execute on function public.playoff__own(uuid) from public, anon, authenticated;
revoke execute on function public.playoff__check_ranking(uuid, jsonb, uuid[]) from public, anon, authenticated;
revoke execute on function public.playoff_state(public.playoff_brackets) from public, anon, authenticated;
revoke execute on function public.playoff_render(public.playoff_brackets, jsonb) from public, anon, authenticated;
revoke execute on function public.playoff_sync(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.playoff_build(jsonb) from public, anon;
revoke execute on function public.playoff_preview(jsonb, uuid[]) from public, anon;
revoke execute on function public.playoff_create(uuid, uuid, text, jsonb, uuid[]) from public, anon;
revoke execute on function public.playoff_redefine(uuid, text, jsonb, uuid[]) from public, anon;
revoke execute on function public.playoff_publish(uuid) from public, anon;
revoke execute on function public.playoff_set_ranking(uuid, uuid[]) from public, anon;
revoke execute on function public.playoff_draw(uuid, text, int[]) from public, anon;
revoke execute on function public.playoff_reset_draw(uuid, text) from public, anon;
revoke execute on function public.playoff_override(uuid, text, text, jsonb, boolean) from public, anon;
revoke execute on function public.playoff_set_stage(uuid, int, text, int, text) from public, anon;
revoke execute on function public.playoff_rename(uuid, text) from public, anon;
revoke execute on function public.playoff_delete(uuid) from public, anon;
grant execute on function public.playoff_build(jsonb) to authenticated;
grant execute on function public.playoff_preview(jsonb, uuid[]) to authenticated;
grant execute on function public.playoff_create(uuid, uuid, text, jsonb, uuid[]) to authenticated;
grant execute on function public.playoff_redefine(uuid, text, jsonb, uuid[]) to authenticated;
grant execute on function public.playoff_publish(uuid) to authenticated;
grant execute on function public.playoff_set_ranking(uuid, uuid[]) to authenticated;
grant execute on function public.playoff_draw(uuid, text, int[]) to authenticated;
grant execute on function public.playoff_reset_draw(uuid, text) to authenticated;
grant execute on function public.playoff_override(uuid, text, text, jsonb, boolean) to authenticated;
grant execute on function public.playoff_set_stage(uuid, int, text, int, text) to authenticated;
grant execute on function public.playoff_rename(uuid, text) to authenticated;
grant execute on function public.playoff_delete(uuid) to authenticated;
grant execute on function public.playoff_view(uuid) to anon, authenticated;
grant execute on function public.is_shootout_tiebreak(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Değişen fonksiyonlar: 'agg_leg1' uzatma/penaltı değildir; rövanşta toplam
-- skor; tekrar maçı Play-Off bağını taşır; gözlemci Play-Off alanlarını değiştiremez.
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.advance_match_phase(p_match_id uuid, p_action text)
 RETURNS matches
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  dur int;
  v_ev uuid;
begin
  if not public.can_manage_match(p_match_id) then
    raise exception 'Bu maçı yönetme yetkiniz yok.' using errcode = '42501';
  end if;

  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;

  select coalesce(nullif(s.match_period_duration, 0), 30) into dur
  from public.seasons s where s.id = m.season_id;
  dur := coalesce(dur, 30);

  if p_action = 'start' then
    -- Ertelenen maç yeni tarihinde doğrudan başlatılabilir.
    if m.status not in ('notStarted', 'postponed') then
      raise exception 'Maç zaten başlamış.';
    end if;
    update public.matches
       set status = 'live', kickoff_at = now(), second_half_at = null,
           extra_time_at = null, shootout = null,
           home_pens = null, away_pens = null,
           is_completed = false
     where id = p_match_id;

  elsif p_action = 'end_first_half' then
    if m.status <> 'live' or m.second_half_at is not null then
      raise exception 'İlk yarı oynanmıyor.';
    end if;
    update public.matches set status = 'halftime' where id = p_match_id;

  elsif p_action = 'start_second_half' then
    if m.status <> 'halftime' then
      raise exception 'Maç devre arasında değil.';
    end if;
    update public.matches
       set status = 'live', second_half_at = now()
     where id = p_match_id;

  elsif p_action = 'start_extra_time' then
    if m.status <> 'live' or m.second_half_at is null
       or m.extra_time_at is not null or m.shootout is not null then
      raise exception 'Uzatmaya geçilemez.';
    end if;
    if m.tiebreak is distinct from 'et_pens' then
      raise exception 'Bu maçta uzatma oynanmaz.';
    end if;
    if m.home_score + coalesce(m.playoff_carry_h, 0) <> m.away_score + coalesce(m.playoff_carry_a, 0) then
      raise exception 'Skor eşit değil; maç bitirilebilir.';
    end if;
    update public.matches set extra_time_at = now() where id = p_match_id;

  elsif p_action = 'start_shootout' then
    if m.status <> 'live' or m.second_half_at is null
       or m.shootout is not null then
      raise exception 'Penaltılara geçilemez.';
    end if;
    if not public.is_shootout_tiebreak(m.tiebreak) then
      raise exception 'Bu maç eleme maçı değil.';
    end if;
    if m.home_score + coalesce(m.playoff_carry_h, 0) <> m.away_score + coalesce(m.playoff_carry_a, 0) then
      raise exception 'Skor eşit değil; maç bitirilebilir.';
    end if;
    update public.matches
       set shootout = '[]'::jsonb, home_pens = 0, away_pens = 0
     where id = p_match_id;

  elsif p_action = 'finish' then
    if m.status <> 'live' or m.second_half_at is null then
      raise exception 'İkinci yarı oynanmıyor.';
    end if;
    if public.is_shootout_tiebreak(m.tiebreak)
       and m.home_score + coalesce(m.playoff_carry_h, 0) = m.away_score + coalesce(m.playoff_carry_a, 0)
       and coalesce(m.home_pens, 0) = coalesce(m.away_pens, 0) then
      raise exception 'Eleme maçı berabere bitemez: önce uzatma veya penaltılar oynanmalı.';
    end if;
    update public.matches
       set status = 'finished', is_completed = true
     where id = p_match_id;

  elsif p_action = 'undo' then
    if not public.owns_match(p_match_id) then
      raise exception 'Geri alma yalnızca admin veya turnuva sahibine açık.'
        using errcode = '42501';
    end if;
    -- Son aşamadan sonra girilen olay varsa önce o geri alınır; saat ve
    -- maç durumu değişmez.
    select e.id into v_ev from public.match_events e
     where e.match_id = p_match_id and e.event_type <> 'status'
       and e.created_at > coalesce(m.phase_at, m.kickoff_at, '-infinity'::timestamptz)
     order by e.created_at desc limit 1;
    if v_ev is not null then
      perform public.desk_delete_event(v_ev);
      select * into m from public.matches where id = p_match_id;
      return m;
    end if;
    if m.status = 'finished' then
      update public.matches set status = 'live', is_completed = false
       where id = p_match_id;
    elsif m.status = 'live' and m.shootout is not null then
      update public.matches
         set shootout = null, home_pens = null, away_pens = null
       where id = p_match_id;
    elsif m.status = 'live' and m.extra_time_at is not null then
      update public.matches set extra_time_at = null where id = p_match_id;
    elsif m.status = 'live' and m.second_half_at is not null then
      update public.matches set status = 'halftime', second_half_at = null
       where id = p_match_id;
    elsif m.status = 'halftime' then
      update public.matches set status = 'live' where id = p_match_id;
    elsif m.status = 'live' then
      update public.matches set status = 'notStarted', kickoff_at = null
       where id = p_match_id;
    else
      raise exception 'Geri alınacak adım yok.';
    end if;

  else
    raise exception 'Bilinmeyen adım: %', p_action;
  end if;

  select * into m from public.matches where id = p_match_id;
  return m;
end;
$function$;

CREATE OR REPLACE FUNCTION public.matches_guard_observer_edit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if public.owns_match(old.id)
     or current_setting('app.cup_advance', true) = '1'
     or current_setting('app.playoff_sync', true) = '1' then
    return new;
  end if;
  if new.observer_id is distinct from old.observer_id
     or new.season_id is distinct from old.season_id
     or new.league_id is distinct from old.league_id
     or new.group_id is distinct from old.group_id
     or new.home_team_id is distinct from old.home_team_id
     or new.away_team_id is distinct from old.away_team_id
     or new.match_date is distinct from old.match_date
     or new.match_time is distinct from old.match_time
     or new.week is distinct from old.week
     or new.tiebreak is distinct from old.tiebreak
     or new.cup_name is distinct from old.cup_name
     or new.cup_round is distinct from old.cup_round
     or new.cup_bracket_id is distinct from old.cup_bracket_id
     or new.cup_stage is distinct from old.cup_stage
     or new.cup_slot is distinct from old.cup_slot
     or new.playoff_bracket_id is distinct from old.playoff_bracket_id
     or new.playoff_tie_code is distinct from old.playoff_tie_code
     or new.playoff_leg is distinct from old.playoff_leg
     or new.playoff_carry_h is distinct from old.playoff_carry_h
     or new.playoff_carry_a is distinct from old.playoff_carry_a then
    raise exception 'Bu alanları yalnızca admin veya turnuva sahibi değiştirebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.match_abandon_decide(p_match uuid, p_decision text, p_winner uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_date date DEFAULT NULL::date, p_time text DEFAULT NULL::text, p_goals_valid boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches%rowtype;
  v_fh int;
  v_fa int;
  v_hs int;
  v_as int;
  v_replay uuid;
  v_bracket uuid;
  v_pbracket uuid;
  v_label text;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_unplayed boolean;
begin
  if not public.owns_match(p_match) then
    raise exception 'Bu maç için karar verme yetkiniz yok.';
  end if;
  select * into m from public.matches where id = p_match and deleted_at is null for update;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;
  -- Oynanmamış maç: başlamamış / ertelenmiş ya da önceden oynanmadan hükmen verilmiş.
  v_unplayed := m.abandoned_minute is null;
  if v_unplayed and not (m.status in ('notStarted', 'postponed')
                         or m.abandon_decision in ('hukmen', 'cift_hukmen')) then
    raise exception 'Karar yalnız yarıda kalan ya da oynanmamış maça verilir.';
  end if;
  if p_decision is not null and p_decision not in ('tescil', 'hukmen', 'cift_hukmen', 'tekrar') then
    raise exception 'Geçersiz karar.';
  end if;
  if v_unplayed and p_decision in ('tescil', 'tekrar') then
    raise exception 'Oynanmamış maçta yalnız hükmen kararı verilir.';
  end if;
  if char_length(coalesce(v_note, '')) > 200 then
    raise exception 'Karar notu en çok 200 karakter.';
  end if;

  -- Play-Off ağacı karar bitince bir kez ilerler (ara adımlarda değil).
  perform set_config('app.playoff_sync', '1', true);

  -- Önceki kararın etkisi geri alınır.
  if v_unplayed then
    v_fh := 0;
    v_fa := 0;
  else
    v_fh := coalesce(m.abandon_field_home, m.home_score, 0);
    v_fa := coalesce(m.abandon_field_away, m.away_score, 0);
  end if;
  if m.abandon_replay_id is not null and p_decision is distinct from 'tekrar' then
    if exists (select 1 from public.matches r where r.id = m.abandon_replay_id
                 and r.deleted_at is null and r.status <> 'notStarted') then
      raise exception 'Yeniden oynanan maç başladı; karar değiştirilemez.';
    end if;
    -- Yeniden oynanacak maç kaldırılır; kupa bağı bu maça geri gelir.
    select r.cup_bracket_id, r.playoff_bracket_id into v_bracket, v_pbracket
      from public.matches r where r.id = m.abandon_replay_id;
    update public.matches r
       set deleted_at = now(), cup_bracket_id = null, playoff_bracket_id = null
     where r.id = m.abandon_replay_id and r.deleted_at is null;
  end if;

  -- Sonuç bildirimi bu maça zaten gitti / gitmesin; karar bildirimi aşağıda.
  perform public.match_push_once(p_match, 'result');

  v_hs := v_fh;
  v_as := v_fa;
  if p_decision = 'hukmen' then
    if p_winner is null or p_winner not in (m.home_team_id, m.away_team_id) then
      raise exception 'Hükmen galip takımı seçin.';
    end if;
    if p_winner = m.home_team_id then
      if v_fh - v_fa >= 3 then v_hs := v_fh; v_as := v_fa; else v_hs := 3; v_as := 0; end if;
    else
      if v_fa - v_fh >= 3 then v_hs := v_fh; v_as := v_fa; else v_hs := 0; v_as := 3; end if;
    end if;
  elsif p_decision = 'cift_hukmen' and p_goals_valid is false then
    -- Goller geçersiz: skor 0–0 (saha skoru abandon_field_* içinde kalır).
    v_hs := 0;
    v_as := 0;
  end if;

  if p_decision = 'tekrar' and m.abandon_replay_id is null then
    -- Play-Off bağı yeniden oynanan maça geçer (eşleşme+ayak tekil).
    if m.playoff_bracket_id is not null then
      update public.matches set playoff_bracket_id = null where id = p_match;
    end if;
    insert into public.matches (league_id, season_id, group_id, week, home_team_id, away_team_id,
                                pitch_id, match_date, match_time, status, home_score, away_score,
                                cup_name, cup_round, cup_stage, cup_slot, cup_bracket_id, tiebreak,
                                playoff_bracket_id, playoff_tie_code, playoff_leg,
                                playoff_carry_h, playoff_carry_a)
    values (m.league_id, m.season_id, m.group_id, m.week, m.home_team_id, m.away_team_id,
            m.pitch_id, p_date, nullif(trim(coalesce(p_time, '')), ''), 'notStarted', 0, 0,
            m.cup_name, m.cup_round, m.cup_stage, m.cup_slot, m.cup_bracket_id, m.tiebreak,
            m.playoff_bracket_id, m.playoff_tie_code, m.playoff_leg,
            m.playoff_carry_h, m.playoff_carry_a)
    returning id into v_replay;
  elsif p_decision = 'tekrar' then
    v_replay := m.abandon_replay_id;
    update public.matches r
       set match_date = coalesce(p_date, r.match_date),
           match_time = coalesce(nullif(trim(coalesce(p_time, '')), ''), r.match_time)
     where r.id = v_replay;
  end if;

  update public.matches x set
    status = case
      when p_decision in ('tescil', 'hukmen') then 'finished'::public.match_status
      -- Oynanmamış maçta karar kaldırılınca maç yeniden oynanacak hâle döner.
      when p_decision is null and v_unplayed then
        case when x.match_date is null then 'postponed'::public.match_status
             else 'notStarted'::public.match_status end
      else 'cancelled'::public.match_status end,
    is_completed = p_decision in ('tescil', 'hukmen'),
    home_score = v_hs,
    away_score = v_as,
    abandon_field_home = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed then v_fh end,
    abandon_field_away = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed then v_fa end,
    abandon_decision = p_decision,
    abandon_winner_id = case when p_decision = 'hukmen' then p_winner end,
    abandon_goals_valid = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed
                               then p_goals_valid end,
    abandon_note = case when p_decision is null then null else v_note end,
    abandon_decided_at = case when p_decision is null then null else now() end,
    abandon_decided_by = case when p_decision is null then null else auth.uid() end,
    abandon_replay_id = case when p_decision = 'tekrar' then v_replay end,
    -- Kupa bağı yeniden oynanan maça geçer; karar değişince geri gelir.
    cup_bracket_id = case
      when p_decision = 'tekrar' and m.abandon_replay_id is null then null
      when v_bracket is not null then v_bracket
      else x.cup_bracket_id end,
    playoff_bracket_id = case
      when p_decision = 'tekrar' and m.abandon_replay_id is null then null
      when v_pbracket is not null then v_pbracket
      else x.playoff_bracket_id end
   where x.id = p_match;

  perform set_config('app.playoff_sync', '', true);
  if coalesce(v_pbracket, m.playoff_bracket_id) is not null then
    perform public.playoff_sync(coalesce(v_pbracket, m.playoff_bracket_id), false);
  end if;

  -- İki takıma bildirim (sessiz saatte yalnız uygulama içi).
  if p_decision is not null then
    v_label := case p_decision
      when 'tescil' then 'Skor tescil edildi: ' || v_hs || '-' || v_as
      when 'hukmen' then (select t.name from public.teams t where t.id = p_winner) || ' hükmen galip (' || v_hs || '-' || v_as || ')'
      when 'cift_hukmen' then 'İki takım da hükmen mağlup sayıldı'
      when 'tekrar' then 'Maç yeniden oynanacak' || coalesce(': ' || public.tr_match_when(p_date, nullif(trim(coalesce(p_time, '')), '')), '')
    end;
    begin
      perform public.push_send_split(
        public.match_audience(p_match, false),
        public.push_quiet_keep(public.match_team_members(p_match),
          (select coalesce(m.league_id, s.league_id) from public.matches m
             left join public.seasons s on s.id = m.season_id where m.id = p_match)),
        case when v_unplayed then 'Maç kararı' else 'Yarıda kalan maç kararı' end,
        public.match_title(p_match) || E'\n' || v_label || coalesce(E'\n' || v_note, ''),
        '/',
        'decision-' || p_match);
    exception when others then
      raise warning 'decision push: %', sqlerrm;
    end;
  end if;

  return jsonb_build_object('decision', p_decision, 'replay', v_replay, 'hs', v_hs, 'as', v_as);
end
$function$;

CREATE OR REPLACE FUNCTION public.desk_matches(p_date date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with mine as (
    select m.*, coalesce(m.league_id, s.league_id) as lid, s.name as season_name,
           g.name as group_name
    from public.matches m
    join public.seasons s on s.id = m.season_id and s.deleted_at is null
    left join public.groups g on g.id = m.group_id
    where auth.uid() is not null
      and m.deleted_at is null
      and (g.id is null or g.deleted_at is null)
      and exists (select 1 from public.leagues l
                  where l.id = coalesce(m.league_id, s.league_id)
                    and coalesce(l.status, 'active') = 'active')
      and (
        public.is_admin()
        or public.owns_league(coalesce(m.league_id, s.league_id))
        or (g.region_id is not null and exists (
          select 1 from public.region_owners ro
          where ro.region_id = g.region_id and ro.user_id = auth.uid()
        ))
      )
      and (
        m.match_date = p_date
        or (m.status in ('notStarted', 'live', 'halftime')
            and m.match_date between current_date - 60 and current_date
            and m.match_time ~ '^\d{1,2}:\d{2}'
            and ((m.match_date + left(m.match_time, 5)::time)
                   at time zone 'Europe/Istanbul') < now() - interval '2 hours')
      )
  )
  select jsonb_build_object(
    'can', public.is_admin()
           or exists (select 1 from public.league_owners o where o.user_id = auth.uid())
           or exists (select 1 from public.region_owners r where r.user_id = auth.uid()),
    -- Kişinin yönettiği turnuvalar (üst banttaki seçici; renk ve logo).
    'leagues', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'name', l.name, 'logo', l.logo_url,
        'primary', l.theme_primary, 'secondary', l.theme_secondary
      ) order by l.is_demo, l.name)
      from public.leagues l
      where coalesce(l.status, 'active') = 'active'
        and (
          public.is_admin()
          or exists (select 1 from public.league_owners o
                     where o.league_id = l.id and o.user_id = auth.uid())
          or exists (select 1 from public.region_owners ro
                     join public.season_regions sr on sr.id = ro.region_id
                     join public.seasons s on s.id = sr.season_id
                     where s.league_id = l.id and ro.user_id = auth.uid())
        )
    ), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id,
        'league_id', m.lid,
        'league', l.name,
        'league_logo', l.logo_url,
        'season', m.season_name,
        'group', m.group_name,
        'week', m.week,
        'cup_round', m.cup_round,
        'date', m.match_date,
        'time', m.match_time,
        'status', m.status,
        'knockout', public.is_shootout_tiebreak(m.tiebreak),
        'home', ht.name, 'home_logo', ht.logo_url,
        'away', at.name, 'away_logo', at.logo_url,
        'hs', m.home_score, 'as', m.away_score,
        'hp', m.home_pens, 'ap', m.away_pens,
        'overdue', m.match_date <> p_date
      ) order by l.name, m.match_date, m.match_time, ht.name)
      from mine m
      left join public.leagues l on l.id = m.lid
      left join public.teams ht on ht.id = m.home_team_id
      left join public.teams at on at.id = m.away_team_id
    ), '[]'::jsonb)
  );
$function$;

CREATE OR REPLACE FUNCTION public.desk_season(p_league_id uuid, p_season_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_season uuid;
  r jsonb;
begin
  if not (public.is_admin() or public.owns_league(p_league_id) or exists (
    select 1 from public.region_owners ro
      join public.season_regions sr on sr.id = ro.region_id
      join public.seasons s on s.id = sr.season_id
     where s.league_id = p_league_id and ro.user_id = auth.uid())) then
    raise exception 'Bu turnuvayı yönetme yetkiniz yok.' using errcode = '42501';
  end if;

  -- Seçilmediyse: varsayılan, yoksa aktif, yoksa en yeni sezon.
  select s.id into v_season
    from public.seasons s
   where s.league_id = p_league_id and s.deleted_at is null
     and (p_season_id is null or s.id = p_season_id)
   order by (s.id = p_season_id) desc nulls last, s.is_default desc nulls last,
            s.is_active desc nulls last, s.created_at desc
   limit 1;

  select jsonb_build_object(
    'season_id', v_season,
    'seasons', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'active', s.is_active)
                       order by s.created_at desc)
      from public.seasons s where s.league_id = p_league_id and s.deleted_at is null
    ), '[]'::jsonb),
    'groups', coalesce((
      select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
      from public.groups g where g.season_id = v_season and g.deleted_at is null
    ), '[]'::jsonb),
    'teams', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'logo', t.logo_url, 'group_id', st.group_id,
        'managers', coalesce(nullif(t.manager_name, ''),
                     (select string_agg(coalesce(nullif(u.display_name, ''), u.name), ', ')
                        from public.team_managers tm
                        left join public.app_users u on u.auth_uid = tm.user_id::text
                       where tm.season_id = v_season and tm.team_id = t.id))
      ) order by t.name)
      from public.season_teams st join public.teams t on t.id = st.team_id
      where st.season_id = v_season
    ), '[]'::jsonb),
    'players', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'team_id', stp.team_id,
        'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'no', stp.jersey_number, 'birth_year', p.birth_year,
        'pos', p.main_position, 'photo', p.photo_url
      ) order by p.name, p.surname)
      from public.season_team_players stp
      join public.players_public p on p.id = stp.player_id
      where stp.season_id = v_season and coalesce(stp.is_active, true)
    ), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'week', m.week, 'group_id', m.group_id, 'date', m.match_date,
        'time', m.match_time, 'pitch_id', m.pitch_id, 'status', m.status,
        'hs', m.home_score, 'as', m.away_score, 'knockout', public.is_shootout_tiebreak(m.tiebreak),
        'cup_round', m.cup_round, 'home_id', m.home_team_id, 'away_id', m.away_team_id
      ) order by m.week nulls last, m.match_date nulls last, m.match_time)
      from public.matches m
      where m.season_id = v_season and m.deleted_at is null
    ), '[]'::jsonb),
    'pitches', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name)
      from public.pitches p
    ), '[]'::jsonb),
    'penalties', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pe.id, 'player', trim(coalesce(pl.name, '') || ' ' || coalesce(pl.surname, '')),
        'player_id', pe.player_id, 'kind', pe.kind, 'status', pe.status,
        'match_count', pe.match_count, 'remaining', pe.remaining_matches,
        'active', pe.is_active, 'reason', pe.penalty_reason, 'created_at', pe.created_at,
        'match_id', pe.match_id
      ) order by pe.created_at desc)
      from public.player_penalties pe
      left join public.players_public pl on pl.id = pe.player_id
      where pe.season_id = v_season
    ), '[]'::jsonb),
    'sponsors', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', sp.id, 'name', sp.name, 'logo', sp.logo_url, 'tier', sp.tier,
        'link', sp.link_url, 'active', sp.is_active, 'sort', sp.sort_order,
        'style', sp.name_style
      ) order by sp.tier, sp.sort_order nulls last, sp.name)
      from public.sponsors sp where sp.league_id = p_league_id
    ), '[]'::jsonb),
    'news', coalesce((
      select jsonb_agg(x order by (x->>'created_at') desc) from (
        select jsonb_build_object(
          'id', n.id, 'content', n.content, 'image', n.image_url,
          'published', n.is_published, 'created_at', n.created_at, 'auto', n.auto_kind
        ) x
        from public.news n
        join public.seasons s on s.id = n.season_id
        where s.league_id = p_league_id and coalesce(n.auto_hidden, false) = false
        order by n.created_at desc limit 60
      ) q
    ), '[]'::jsonb)
  ) into r;
  return r;
end;
$function$;

CREATE OR REPLACE FUNCTION public.public_site(p_slug text, p_season uuid DEFAULT NULL::uuid, p_region uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
  v_groups jsonb := '[]'::jsonb;
  v_rule text[];
  v_order uuid[];
  v_region uuid;
  g record;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;

  select * into v_season from public.seasons s
   where s.league_id = v_league.id
     and s.deleted_at is null
     and (case when p_season is null then s.is_active is not false else s.id = p_season end)
   order by s.is_default desc nulls last,
            (exists (select 1 from public.matches m
                      where m.season_id = s.id and m.deleted_at is null)) desc,
            s.start_date desc nulls last,
            s.created_at desc
   limit 1;
  if not found then
    return jsonb_build_object('league', jsonb_build_object(
      'name', v_league.name, 'short_name', v_league.short_name,
      'logo_url', v_league.logo_url, 'color', v_league.theme_primary));
  end if;

  v_rule := array['p'] || public.season_standings_rule(v_season.id);

  -- Bölge seçimi: yalnız bu sezonun pasif olmayan bölgesi geçerli.
  select r.id into v_region from public.season_regions r
   where r.id = p_region and r.season_id = v_season.id
     and r.id not in (select public.passive_region_ids());

  -- Gruplar (pasif bölgedekiler hariç) ve her birinin puan tablosu.
  for g in
    select gr.id, gr.name, r.name as region
      from public.groups gr
      left join public.season_regions r on r.id = gr.region_id
     where gr.season_id = v_season.id
       and gr.deleted_at is null
       and gr.id not in (select public.passive_group_ids())
       and (v_region is null or gr.region_id = v_region)
     order by r.sort_order nulls first, r.name nulls first, gr.name
  loop
    with gm as (
      select x.home_team_id as h, x.away_team_id as a
        from public.matches x
       where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
    )
    select public.standings_sort(array(
             select t from (
               select gm.h as t from gm union select gm.a from gm
               union select st.team_id from public.season_teams st where st.group_id = g.id
             ) u where t is not null),
           v_rule, g.id)
      into v_order;

    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'id', g.id,
      'name', g.name,
      'region', g.region,
      'rows', coalesce((
        with done as (
          select x.home_team_id as h, x.away_team_id as a,
                 coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws,
                 x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and (x.status::text = 'finished' or x.is_completed is true)
             and coalesce(x.status::text, '') not in ('cancelled', 'postponed')
          -- Çift hükmen: iki takım da 0–3 mağlup (karşı taraf boş kimlik).
          union all
          select x.home_team_id, '00000000-0000-0000-0000-000000000000'::uuid, 0, 3, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
          union all
          select '00000000-0000-0000-0000-000000000000'::uuid, x.away_team_id, 3, 0, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
        ),
        per as (
          select o.t, o.pos, d.*,
                 case when (d.h = o.t and d.hs > d.aws) or (d.a = o.t and d.aws > d.hs) then 'G'
                      when d.hs = d.aws then 'B' else 'M' end as res,
                 row_number() over (partition by o.t
                   order by d.match_date desc nulls last, d.match_time desc nulls last, d.week desc nulls last) as rn
            from unnest(v_order) with ordinality o(t, pos)
            join done d on o.t in (d.h, d.a)
        )
        select jsonb_agg(jsonb_build_object(
                 'team', o.t,
                 'o', (select count(*) from per where per.t = o.t),
                 'g', (select count(*) from per where per.t = o.t and per.res = 'G'),
                 'b', (select count(*) from per where per.t = o.t and per.res = 'B'),
                 'm', (select count(*) from per where per.t = o.t and per.res = 'M'),
                 'ag', (select coalesce(sum(case when per.h = o.t then per.hs else per.aws end), 0) from per where per.t = o.t),
                 'yg', (select coalesce(sum(case when per.h = o.t then per.aws else per.hs end), 0) from per where per.t = o.t),
                 'p', (select coalesce(sum(case per.res when 'G' then 3 when 'B' then 1 else 0 end), 0) from per where per.t = o.t),
                 'form', (select coalesce(string_agg(per.res, '' order by per.rn desc), '') from per where per.t = o.t and per.rn <= 5)
               ) order by o.pos)
          from unnest(v_order) with ordinality o(t, pos)
      ), '[]'::jsonb)
    ));
  end loop;

  return (
    with vm as (
      -- Görünen maçlar: silinmemiş, ödeme bekletmesinde olmayan, pasif
      -- bölgede olmayan.
      select x.*
        from public.matches x
       where x.season_id = v_season.id
         and x.deleted_at is null
         and x.billing_hold is not true
         and (x.group_id is null or x.group_id not in (select public.passive_group_ids()))
         and (v_region is null or x.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
    ),
    vt as (
      select distinct t.id, t.name, t.short_name, t.logo_url, t.first_color
        from public.teams t
       where t.id in (select st.team_id from public.season_teams st where st.season_id = v_season.id
                        and (st.group_id is null or st.group_id not in (select public.passive_group_ids()))
                        and (v_region is null or st.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
                      union select vm.home_team_id from vm union select vm.away_team_id from vm)
    ),
    ev as (
      select case
               when e.event_type = 'goal' and e.is_own_goal is not true then 'goals'
               when e.event_type = 'man_of_the_match' and v_season.motm_tracked then 'motm'
               when e.event_type = 'yellow_card' then 'yellow'
               when e.event_type = 'red_card' then 'red'
             end as k,
             e.player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
         and vm.abandon_decision is distinct from 'hukmen'
       where e.player_id is not null
      union all
      select 'assists', e.assist_player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
         and vm.abandon_decision is distinct from 'hukmen'
       where e.event_type = 'goal' and e.is_own_goal is not true
         and e.assist_player_id is not null
    ),
    agg0 as (
      select ev.k, ev.player_id, count(*) as n, (array_agg(ev.team_id))[1] as et
        from ev
       where ev.k is not null
       group by ev.k, ev.player_id
    ),
    done as (
      select * from vm
       where (vm.status::text = 'finished' or vm.is_completed is true)
         and coalesce(vm.status::text, '') not in ('cancelled', 'postponed')
    ),
    -- Oynadığı maç: ilk 11, oyuna giren ya da olayı olan; ilk 11'i girilmemiş
    -- takımda kadrodaki herkes. Hükmen maç sayılmaz.
    apps as (
      select u.player_id, count(distinct u.match_id) as n from (
        select r.player_id, r.match_id from public.match_rosters r
         where r.match_id in (select id from done)
           and (r.is_starting or not exists (select 1 from public.match_rosters r2
                 where r2.match_id = r.match_id and r2.team_id = r.team_id and r2.is_starting))
        union select e.player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.player_id is not null
        union select e.sub_in_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.sub_in_player_id is not null
        union select e.assist_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.assist_player_id is not null
      ) u
      join done on done.id = u.match_id and done.abandon_decision is distinct from 'hukmen'
      where u.player_id in (select agg0.player_id from agg0)
      group by u.player_id
    ),
    -- Takımın puan tablosundaki sırası (eşitlik bozmak için).
    tpos as (
      select (r.x->>'team')::uuid as t, min(r.i) as pos
        from jsonb_array_elements(v_groups) gg(j),
             jsonb_array_elements(gg.j->'rows') with ordinality r(x, i)
       group by 1
    ),
    agg1 as (
      select agg0.*,
             -- Futbolcu turnuvadaki aktif takımıyla görünür.
             coalesce((select stp.team_id from public.season_team_players stp
                        where stp.season_id = v_season.id and stp.player_id = agg0.player_id
                          and stp.is_active is not false
                        order by stp.updated_at desc nulls last limit 1), agg0.et) as team_id
        from agg0
    ),
    -- Uygulamadaki İstatistik ekranıyla aynı sıra (tek 1.): değer → (sarı
    -- kartta kırmızısı çok olan) → az maçta yapan → takımı puan tablosunda
    -- üstte olan → ad.
    top as (
      select * from (
        select agg1.*,
               row_number() over (partition by agg1.k order by agg1.n desc,
                 case when agg1.k = 'yellow' then (select count(*) from ev e2
                   where e2.k = 'red' and e2.player_id = agg1.player_id) end desc nulls last,
                 coalesce(ap.n, 0),
                 coalesce(tp.pos, 999),
                 trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) collate "C",
                 agg1.player_id) as rn
          from agg1
          left join apps ap on ap.player_id = agg1.player_id
          left join tpos tp on tp.t = agg1.team_id
          left join public.players p on p.id = agg1.player_id
      ) z
       where z.rn <= 20
    )
    select jsonb_build_object(
      'league', jsonb_build_object(
        'name', v_league.name,
        'short_name', v_league.short_name,
        'logo_url', v_league.logo_url,
        'color', v_league.theme_primary,
        'color2', v_league.theme_secondary,
        'instagram', v_league.instagram_url,
        'facebook', v_league.facebook_url,
        'youtube', v_league.youtube_url,
        'website', v_league.website_url,
        'private', coalesce(v_league.is_private, false)),
      'season', jsonb_build_object(
        'id', v_season.id,
        'name', v_season.name,
        'subtitle', v_season.subtitle,
        'city', v_season.city,
        'start', v_season.start_date,
        'end', v_season.end_date,
        'period', v_season.match_period_duration,
        'format', v_season.league_format,
        'rule', to_jsonb(v_rule[2:]),
        'motm', coalesce(v_season.motm_tracked, false),
        'y', extract(year from coalesce(v_season.start_date, v_season.created_at::date))::int),
      'region', v_region,
      'regions', coalesce((
        select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name,
                 'n', (select count(*) from public.matches m join public.groups gr on gr.id = m.group_id
                        where gr.region_id = r.id and m.season_id = v_season.id and m.deleted_at is null
                          and m.billing_hold is not true and coalesce(m.status::text, '') <> 'cancelled'))
                 order by r.sort_order nulls last, r.name)
          from public.season_regions r
         where r.season_id = v_season.id
           and r.id not in (select public.passive_region_ids())), '[]'::jsonb),
      'seasons', coalesce((
        select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
                           'y', extract(year from coalesce(s.start_date, s.created_at::date))::int)
                         order by s.start_date desc nulls last, s.created_at desc)
          from public.seasons s
         where s.league_id = v_league.id and s.deleted_at is null and s.is_active is not false
           and exists (select 1 from public.season_teams st where st.season_id = s.id)), '[]'::jsonb),
      'stats', jsonb_build_object(
        'teams', (select count(*) from vt),
        'players', (select count(distinct stp.player_id) from public.season_team_players stp
                     where stp.season_id = v_season.id and stp.is_active is not false
                       and stp.team_id in (select vt.id from vt)),
        'matches', (select count(*) from vm where coalesce(vm.status::text, '') <> 'cancelled'),
        'played', (select count(*) from done),
        'goals', (select coalesce(sum(coalesce(done.home_score, 0) + coalesce(done.away_score, 0)), 0) from done)),
      'teams', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vt.id, 'name', vt.name, 'short', vt.short_name,
          'logo', vt.logo_url, 'color', vt.first_color) order by lower(vt.name)) from vt), '[]'::jsonb),
      'groups', v_groups,
      'matches', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vm.id, 'w', vm.week, 'd', vm.match_date, 't', vm.match_time,
          's', vm.status, 'done', (vm.status::text = 'finished' or vm.is_completed is true),
          'h', vm.home_team_id, 'a', vm.away_team_id,
          'hs', vm.home_score, 'as', vm.away_score,
          'hp', vm.home_pens, 'ap', vm.away_pens,
          'g', vm.group_id, 'cup', vm.cup_name, 'round', vm.cup_round,
          'pitch', (select p.name from public.pitches p where p.id = vm.pitch_id),
          'ko', vm.kickoff_at, 'sh', vm.second_half_at, 'et', vm.extra_time_at,
          'tb', public.is_shootout_tiebreak(vm.tiebreak),
          'ab', vm.abandoned_minute, 'abr', vm.abandon_reason,
          'dec', vm.abandon_decision, 'win', vm.abandon_winner_id, 'abn', vm.abandon_note,
          'fh', vm.abandon_field_home, 'fa', vm.abandon_field_away, 'rp', vm.abandon_replay_id)
          order by vm.match_date nulls last, vm.match_time nulls last, vm.week) from vm), '[]'::jsonb),
      'boards', coalesce((select jsonb_object_agg(b.k, b.list) from (
          select top.k, jsonb_agg(jsonb_build_object(
                   'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                   'team', top.team_id, 'n', top.n,
                   'm', (select apps.n from apps where apps.player_id = top.player_id),
                   'photo', nullif(trim(coalesce(p.photo_url, '')), ''),
                   'cut', pc.cutout_url) order by top.rn) as list
            from top join public.players p on p.id = top.player_id
            left join public.player_photo_cutouts pc on pc.photo_url = p.photo_url
           group by top.k) b), '{}'::jsonb),
      'cards', coalesce((select jsonb_agg(jsonb_build_object('team', c.team_id, 'y', c.y, 'r', c.r))
          from (select e.team_id,
                       count(*) filter (where e.event_type = 'yellow_card') as y,
                       count(*) filter (where e.event_type = 'red_card') as r
                  from public.match_events e join vm on vm.id = e.match_id
                 and coalesce(vm.status::text, '') <> 'cancelled'
                 and vm.abandon_decision is distinct from 'hukmen'
                 where e.event_type in ('yellow_card', 'red_card') and e.team_id is not null
                 group by e.team_id) c), '[]'::jsonb),
      'sponsors', coalesce((select jsonb_agg(jsonb_build_object(
          'name', sp.name, 'logo', sp.logo_url, 'link', sp.link_url, 'tier', sp.tier,
          'dark', sp.logo_dark_bg) order by sp.tier, sp.sort_order nulls last, sp.name)
          from public.sponsors sp
         where sp.league_id = v_league.id and sp.is_active is not false
           and nullif(trim(coalesce(sp.logo_url, '')), '') is not null), '[]'::jsonb),
      'week_goals', coalesce((
        with gc as (
          select c.*, vm.week as w
            from public.match_clips c
            join vm on vm.id = c.match_id
           where c.kind = 'goal' and c.status = 'approved'
             and coalesce(c.story_url, c.clip_url) is not null
             and coalesce(vm.status::text, '') <> 'cancelled'
             and vm.abandon_decision is distinct from 'hukmen'
        ), lw as (select max(gc.w) as w from gc)
        select jsonb_build_object('week', lw.w, 'list', jsonb_agg(jsonb_build_object(
                 'm', gc.match_id, 'min', gc.minute, 'team', gc.team_id,
                 'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                 'photo', nullif(trim(coalesce(p.photo_url, '')), ''),
                 'cut', pc.cutout_url,
                 'video', coalesce(gc.clip_url, gc.story_url))   -- sitede yatay kesit (geniş ekran)
                 order by gc.minute nulls last))
          from gc cross join lw
          left join public.players p on p.id = gc.player_id
          left join public.player_photo_cutouts pc on pc.photo_url = p.photo_url
         where gc.w = lw.w
         group by lw.w), 'null'::jsonb),
      'awards', (
        select jsonb_build_object('id', n.id, 'week', n.auto_data->'week', 'list', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'kind', a->>'kind',
                          'name', a#>>'{player,name}',
                          'team', a#>>'{team,name}', 'logo', a#>>'{team,logo}',
                          'photo', coalesce(nullif(a->>'photo', ''), nullif(a#>>'{player,photo}', '')),
                          'stats', a->'stats',
                          -- Haftanın Golü: sitede kartına basınca gol videosu.
                          'video', coalesce(nullif(a#>>'{clip,clip_url}', ''), nullif(a#>>'{clip,story_url}', '')))), '[]'::jsonb)
                   from jsonb_array_elements(n.auto_data->'awards') a))
          from public.news n
         where n.season_id = v_season.id and n.auto_kind = 'week_awards'
           and n.is_published and n.auto_hidden is not true
           and (n.publish_until is null or n.publish_until > now())
           and (n.pending_until is null or n.pending_until <= now())
           and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
           and (v_region is null or n.region_id is null or n.region_id = v_region)
         order by n.created_at desc limit 1),
      'news', coalesce((select jsonb_agg(x.j order by x.created_at desc) from (
          select n.created_at, jsonb_build_object(
                   'id', n.id,
                   'title', coalesce(nullif(trim(n.headline), ''),
                                     split_part(trim(coalesce(n.article, n.content, '')), E'\n', 1)),
                   'img', n.image_urls[1],
                   'at', n.created_at,
                   'kind', n.auto_kind) as j
            from public.news n
           where n.season_id = v_season.id
             and n.is_published
             and (n.publish_until is null or n.publish_until > now())
             and (n.pending_until is null or n.pending_until <= now())
             and n.auto_hidden is not true
             and coalesce(n.auto_kind, '') not in ('poll', 'interviews', 'video')
             and coalesce(cardinality(n.image_urls), 0) > 0
             and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
           and (v_region is null or n.region_id is null or n.region_id = v_region)
           order by n.created_at desc
           limit 4) x), '[]'::jsonb),
      -- Röportajlar (maç önü / sonu videoları), en yeniden.
      'interviews', case when public.video_news_visible('interviews', v_season.id) then coalesce((
          select jsonb_agg(x.j order by x.created_at desc) from (
            select v.created_at, jsonb_build_object(
                     'id', v.id, 'code', v.code, 'url', v.url, 'cover', v.cover_url,
                     'kind', v.kind, 'title', v.title, 'at', v.created_at,
                     'm', v.match_id, 'h', vm.home_team_id, 'a', vm.away_team_id,
                     'team', v.team_id,
                     'ppl', (select jsonb_agg(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')))
                               from public.video_players vp join public.players p on p.id = vp.player_id
                              where vp.video_id = v.id)) as j
              from public.videos v
              join vm on vm.id = v.match_id
             where v.season_id = v_season.id and v.kind in ('pre', 'post')
               and nullif(trim(coalesce(v.code, '')), '') is not null
             order by v.created_at desc
             limit 12) x), '[]'::jsonb) else '[]'::jsonb end
    )
  );
end;
$function$;
