-- Play-Off: zorla bayrağı boşken (yeni bağlantıda ayar tanımsız → NULL)
-- çakışma engellenmiyor, sessizce zorlanıyordu. NULL = zorlama yok.

CREATE OR REPLACE FUNCTION public.matches_playoff_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    perform public.playoff_sync(v_b, coalesce(current_setting('app.playoff_force', true), '') = '1');
  end if;
  return null;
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
