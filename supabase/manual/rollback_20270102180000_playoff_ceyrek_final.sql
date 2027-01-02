-- 20270102180000_playoff_ceyrek_final geri alma: eski playoff_build.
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
$function$

;
-- Champions ağacı adı geri: 1. Tur (tek işlemde: psql -1)
set local app.playoff_sync = '1';
update public.playoff_brackets set definition = jsonb_set(definition, '{stages,0,name}', '"1. Tur"') where id = '05ca408b-ae4b-4349-b716-78f83a73335b';
update public.matches set cup_round = '1. Tur' where playoff_bracket_id = '05ca408b-ae4b-4349-b716-78f83a73335b' and cup_round = 'Çeyrek Final';
update public.news set auto_data = jsonb_set(auto_data, '{cup}', '"Şampiyonluk Kupası · 1. Tur"') where id = 'b6d4b7bc-99fd-4a5c-b8e4-17d3799538ed';
