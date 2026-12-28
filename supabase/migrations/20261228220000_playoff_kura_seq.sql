-- Play-Off canlı kurası: Kart Torbası kaldırıldı (kullanıcı kararı 12-28).
-- Önce 1. Torba'nın tamamı çekilir, takımlar kartlara sırayla yerleşir
-- (P1, P2, P3, P4); sonra 2. Torba aynı şekilde. Ç ve YF kartları da sırayla.
-- Geri alma: supabase/manual/rollback_20261228220000_playoff_kura_seq.sql
-- (v2'deki Kart Torbası sürümüne döner).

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
      -- Takımlar kartlara sırayla yerleşir (P1, P2, ...); kart kurası yok.
      'card', 'seq',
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
    'v', 2,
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

create or replace function public.playoff_kura__plan(p_cfg jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_steps jsonb := '[]'::jsonb;
  v_plan jsonb := '[]'::jsonb;
  v_mem int[];
  v_slot jsonb[];
  pv jsonb;
  i int;
begin
  for pv in
    select p from jsonb_array_elements(p_cfg -> 'pools') p
     order by (p ->> 'stage')::int, (p ->> 'no')::int
  loop
    select array_agg((m ->> 'idx')::int order by random())
      into v_mem
      from jsonb_array_elements(pv -> 'members') m;
    -- Kartlar sırayla: kart adına göre (P1, P2, ... / Ç1, Ç2, ...).
    select array_agg(s order by length(coalesce(l.label, '')), l.label, (s ->> 'pos')::int)
      into v_slot
      from jsonb_array_elements(pv -> 'slots') s
      left join lateral (
        select t ->> 'label' as label from jsonb_array_elements(p_cfg -> 'ties') t
         where t ->> 'code' = s ->> 'tie' limit 1) l on true;
    if coalesce(cardinality(v_slot), 0) <> coalesce(cardinality(v_mem), 0)
       or coalesce(cardinality(v_mem), 0) = 0 then
      raise exception 'Torba % ile kart sayısı tutmuyor.', pv ->> 'code';
    end if;
    for i in 1..cardinality(v_mem) loop
      v_steps := v_steps || jsonb_build_array(jsonb_build_object(
        'pool', pv ->> 'code',
        'tie', v_slot[i] ->> 'tie',
        'side', v_slot[i] ->> 'side'));
      v_plan := v_plan || jsonb_build_array(jsonb_build_object(
        'idx', v_mem[i],
        'tie', v_slot[i] ->> 'tie',
        'side', v_slot[i] ->> 'side',
        'pos', (v_slot[i] ->> 'pos')::int));
    end loop;
  end loop;
  return jsonb_build_object('steps', v_steps, 'plan', v_plan);
end;
$$;
