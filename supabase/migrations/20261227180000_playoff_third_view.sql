-- Play-Off: 3.lük maçı + sade ağaç görünümü (2026-12-27).
--
-- * answers.third = true → son turda finalin altına 3.lük eşleşmesi:
--   taraflar {t:'lose', tie} (finale gelen eşleşmelerin mağlupları);
--   maç adı '3.lük Maçı'; şampiyon yalnız finalden.
-- * Görünüm: kart başlığı (M kodu) yok (yalnız 3.lük kartında '3.lük Maçı'),
--   sütunda 'Tek maç' alt yazısı yok; bekleyen taraf kaynak takımlarla
--   ("Yıldız / Aras galibi") ya da tur adıyla ("Yarı Final 1 galibi");
--   hükmen kaybeden taraf 'out' (soluk); overrides.<kod>.tags.<h|a> → 'tag'.
-- Eski sürümler: başlık satırı boş kalır, 'tag' ve 'third' okunmaz.
-- Geri alma: ~/Library/Application Support/LigMasasi/rollback/playoff-ucunculuk-2026-12-27/geri_al.sql

CREATE OR REPLACE FUNCTION public.playoff_build(p_answers jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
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
  v_third boolean := coalesce((p_answers ->> 'third')::boolean, false);
  fin jsonb;
  fy numeric;
  v_rows int;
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

  -- 3.lük maçı: finalin iki kaynağının mağlupları (son tur, finalin altı).
  v_rows := (res ->> 'slot')::int;
  if v_third then
    select q.x into fin from jsonb_array_elements(out_ties) q(x)
     where (q.x ->> 'stage')::int = k;
    if fin -> 'h' ->> 't' = 'win' and fin -> 'a' ->> 't' = 'win' then
      fy := (fin ->> 'y')::numeric + 1.25;
      out_ties := out_ties || jsonb_build_array(jsonb_build_object(
        'code', 'M' || (jsonb_array_length(out_ties) + 1),
        'stage', k,
        'y', fy,
        'third', true,
        'h', jsonb_build_object('t', 'lose', 'tie', fin -> 'h' ->> 'tie'),
        'a', jsonb_build_object('t', 'lose', 'tie', fin -> 'a' ->> 'tie')));
      v_rows := greatest(v_rows, ceil(fy + 1)::int);
    end if;
  end if;

  return jsonb_build_object(
    'v', 1,
    'teams', v_t,
    'ranked', v_ranked,
    'rows', v_rows,
    'stages', stages,
    'ties', out_ties,
    'pools', pools);
end;
$function$;

CREATE OR REPLACE FUNCTION public.playoff__resolve(b playoff_brackets, st jsonb, s jsonb, pick jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
  v_pool jsonb;
  v_order jsonb;
  v_mem jsonb;
  v_w jsonb;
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
  elsif s ->> 't' = 'lose' then
    v_w := st -> (s ->> 'tie');
    if coalesce((v_w ->> 'void')::boolean, false) or v_w ->> 'how' = 'bye' then
      return jsonb_build_object('team', null, 'void', true);
    end if;
    if v_w ->> 'winner' is null then
      return jsonb_build_object('team', null, 'void', false);
    end if;
    return jsonb_build_object('team',
      case when v_w ->> 'winner' = v_w ->> 'h' then v_w -> 'a' else v_w -> 'h' end,
      'void', false);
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
$function$;

CREATE OR REPLACE FUNCTION public.playoff__hint(p_def jsonb, s jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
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
  elsif s ->> 't' = 'lose' then
    return (s ->> 'tie') || ' mağlubu';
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
$function$;

CREATE OR REPLACE FUNCTION public.playoff__downstream(p_def jsonb, p_codes text[])
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  acc text[] := p_codes;
  nxt text[];
begin
  loop
    select coalesce(array_agg(distinct t ->> 'code'), '{}')
      into nxt
      from jsonb_array_elements(p_def -> 'ties') t
     where ((t -> 'h' ->> 't' in ('win', 'lose') and t -> 'h' ->> 'tie' = any (acc))
         or (t -> 'a' ->> 't' in ('win', 'lose') and t -> 'a' ->> 'tie' = any (acc)))
       and not (t ->> 'code' = any (acc));
    exit when cardinality(nxt) = 0;
    acc := acc || nxt;
  end loop;
  return acc;
end;
$function$;

CREATE OR REPLACE FUNCTION public.playoff_sync(p_id uuid, p_force boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      rnd := case when coalesce((t ->> 'third')::boolean, false) then '3.lük Maçı'
                  else stg ->> 'name' end || case when legs = 2 then ' · ' || l || '. Ayak' else '' end;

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
    if not coalesce(p_force, false) then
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
$function$;

CREATE OR REPLACE FUNCTION public.playoff_render(b playoff_brackets, st jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  v_hint text;
  v_src text;
  sx jsonb;
  v_out boolean;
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
      -- Bekleyen taraf: kaynak eşleşmenin takımları ("Yıldız / Aras galibi")
      -- ya da tur adı ("Yarı Final 1 galibi").
      v_hint := null;
      if team is null then
        if (x ->> (side || 'v'))::boolean then
          v_hint := 'Rakip yok';
        elsif t -> side ->> 't' in ('win', 'lose') then
          v_src := t -> side ->> 'tie';
          sx := st -> v_src;
          if sx ->> 'h' is not null and sx ->> 'a' is not null then
            v_hint := coalesce(tm -> (sx ->> 'h') ->> 'short', split_part(tm -> (sx ->> 'h') ->> 'name', ' ', 1))
                      || ' / '
                      || coalesce(tm -> (sx ->> 'a') ->> 'short', split_part(tm -> (sx ->> 'a') ->> 'name', ' ', 1));
          else
            select z.nm into v_hint from (
              select q.x ->> 'code' c,
                     (def -> 'stages' -> ((q.x ->> 'stage')::int - 1) ->> 'name')
                     || case when count(*) over () > 1
                             then ' ' || row_number() over (order by (q.x ->> 'y')::numeric)
                             else '' end nm
                from jsonb_array_elements(def -> 'ties') q(x)
               where not coalesce((q.x ->> 'third')::boolean, false)
                 and q.x ->> 'stage' = (select q2.x ->> 'stage'
                                          from jsonb_array_elements(def -> 'ties') q2(x)
                                         where q2.x ->> 'code' = v_src)) z
             where z.c = v_src;
          end if;
          v_hint := coalesce(v_hint, v_src)
                    || case when t -> side ->> 't' = 'win' then ' galibi' else ' mağlubu' end;
        else
          v_hint := public.playoff__hint(def, t -> side);
        end if;
      end if;
      -- Hükmen kaybeden (çekilen) ve iki takımın elendiği eşleşme: soluk.
      v_out := coalesce((x ->> 'void')::boolean, false)
               or (x ->> 'how' = 'walkover' and team is not null and team is distinct from win);
      sides := sides || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'team_id', team,
        'name', tm -> team ->> 'name',
        'short', tm -> team ->> 'short',
        'logo', tm -> team ->> 'logo',
        'hint', v_hint,
        'tag', b.overrides -> code -> 'tags' ->> side,
        'sub', case
                 when team is null or not ranked then null
                 when t -> side ->> 't' = 'seed' then (t -> side ->> 'seed') || '. sıra'
                 when t -> side ->> 't' = 'pool' and x ? (side || 'seed')
                   then (x ->> (side || 'seed')) || '. sıra' end,
        'score', case when side = 'h' then x -> 'sh' else x -> 'sa' end,
        'pens', case when side = 'h' then x -> 'ph' else x -> 'pa' end,
        'win', case when win is not null and team is not null then team = win end,
        'out', case when v_out then true end)));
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
      'title', case when coalesce((t ->> 'third')::boolean, false) then '3.lük Maçı' end,
      'third', case when coalesce((t ->> 'third')::boolean, false) then true end,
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

    if (t ->> 'stage')::int = k and win is not null
       and not coalesce((t ->> 'third')::boolean, false) then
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
$function$;
