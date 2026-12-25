-- Ligden çekilme: admin + kurucu başkan + takımın bölge sorumlusu (owns_season_team;
-- hükmen kararındaki owns_match ile aynı kişiler).

CREATE OR REPLACE FUNCTION public.team_withdraw_preview(p_season uuid, p_team uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when not public.owns_season_team(p_season, p_team) then null else jsonb_build_object(
    'remaining', (select count(*) from public.matches x
                   where x.season_id = p_season and x.deleted_at is null
                     and p_team in (x.home_team_id, x.away_team_id)
                     and x.status in ('notStarted', 'postponed')),
    'played', (select count(*) from public.matches x
                where x.season_id = p_season and x.deleted_at is null
                  and p_team in (x.home_team_id, x.away_team_id)
                  and x.status = 'finished'),
    'roster', (select count(*) from public.season_team_players s
                where s.season_id = p_season and s.team_id = p_team and s.is_active),
    'withdrawn_at', (select st.withdrawn_at from public.season_teams st
                      where st.season_id = p_season and st.team_id = p_team limit 1),
    'mode', (select st.withdraw_mode from public.season_teams st
              where st.season_id = p_season and st.team_id = p_team limit 1)) end
$function$

;

CREATE OR REPLACE FUNCTION public.team_withdraw(p_season uuid, p_team uuid, p_mode text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_snap jsonb;
  v_roster integer[];
  v_ids uuid[];
  v_rem int := 0;
  v_ann int := 0;
  r record;
begin
  if not public.owns_season_team(p_season, p_team) then
    raise exception 'Bu takım için yetkiniz yok.' using errcode = '42501';
  end if;
  if p_mode not in ('keep', 'annul') then
    raise exception 'Geçersiz seçim.';
  end if;
  if char_length(coalesce(v_note, '')) > 200 then
    raise exception 'Not en çok 200 karakter.';
  end if;
  if not exists (select 1 from public.season_teams st where st.season_id = p_season and st.team_id = p_team) then
    raise exception 'Takım bu sezonda yok.';
  end if;
  if exists (select 1 from public.season_teams st where st.season_id = p_season and st.team_id = p_team
               and st.withdrawn_at is not null) then
    raise exception 'Takım zaten ligden çekilmiş.';
  end if;
  if exists (select 1 from public.matches x where x.season_id = p_season and x.deleted_at is null
               and p_team in (x.home_team_id, x.away_team_id) and x.status in ('live', 'halftime')) then
    raise exception 'Takımın süren bir maçı var; maç bitince yapın.';
  end if;

  -- Değişecek maçlar: kalanlar (her iki seçimde) + annul'da oynanmışlar.
  select coalesce(array_agg(x.id), '{}'),
         coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'status', x.status, 'is_completed', x.is_completed,
           'hs', x.home_score, 'as', x.away_score, 'decision', x.abandon_decision,
           'winner', x.abandon_winner_id, 'note', x.abandon_note, 'at', x.abandon_decided_at,
           'by', x.abandon_decided_by, 'valid', x.abandon_goals_valid)), '[]'::jsonb)
    into v_ids, v_snap
    from public.matches x
   where x.season_id = p_season and x.deleted_at is null
     and p_team in (x.home_team_id, x.away_team_id)
     and (x.status in ('notStarted', 'postponed')
          or (p_mode = 'annul' and x.status = 'finished'));

  -- Toplu sonuçta "maç bitti" bildirimi gitmez.
  for r in select unnest(v_ids) as id loop
    perform public.match_push_once(r.id, 'result');
  end loop;

  if p_mode = 'keep' then
    update public.matches x set
      status = 'finished',
      is_completed = true,
      home_score = case when x.home_team_id = p_team then 0 else 3 end,
      away_score = case when x.away_team_id = p_team then 0 else 3 end,
      abandon_decision = 'hukmen',
      abandon_winner_id = case when x.home_team_id = p_team then x.away_team_id else x.home_team_id end,
      abandon_goals_valid = null,
      abandon_note = 'Takım ligden çekildi' || coalesce(': ' || v_note, ''),
      abandon_decided_at = now(),
      abandon_decided_by = auth.uid()
     where x.id = any(v_ids);
    get diagnostics v_rem = row_count;
  else
    update public.matches x set
      status = 'cancelled',
      is_completed = false,
      abandon_note = 'Takım ligden çekildi; maç iptal' || coalesce(': ' || v_note, '')
     where x.id = any(v_ids);
    get diagnostics v_ann = row_count;
  end if;

  -- Kadro serbest kalır (başka takıma geçebilir); geri almada yeniden etkin.
  with u as (
    update public.season_team_players s set is_active = false
     where s.season_id = p_season and s.team_id = p_team and s.is_active
    returning s.id)
  select coalesce(array_agg(u.id), '{}') into v_roster from u;

  update public.season_teams st
     set withdrawn_at = now(), withdraw_mode = p_mode, withdraw_note = v_note
   where st.season_id = p_season and st.team_id = p_team;

  insert into public.team_withdrawals (season_id, team_id, mode, note, matches, roster, created_by)
  values (p_season, p_team, p_mode, v_note, v_snap, v_roster, auth.uid());

  return jsonb_build_object('hukmen', v_rem, 'iptal', v_ann, 'kadro', coalesce(cardinality(v_roster), 0));
end
$function$

;

CREATE OR REPLACE FUNCTION public.team_withdraw_undo(p_season uuid, p_team uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  w public.team_withdrawals%rowtype;
  e jsonb;
  v_matches int := 0;
  v_roster int := 0;
  v_skip int := 0;
  v_id integer;
begin
  if not public.owns_season_team(p_season, p_team) then
    raise exception 'Bu takım için yetkiniz yok.' using errcode = '42501';
  end if;
  select * into w from public.team_withdrawals
   where season_id = p_season and team_id = p_team and undone_at is null
   order by created_at desc limit 1;
  if not found then
    raise exception 'Geri alınacak çekilme kaydı yok.';
  end if;

  for e in select * from jsonb_array_elements(w.matches) loop
    perform public.match_push_once((e->>'id')::uuid, 'result');
    update public.matches x set
      status = (e->>'status')::public.match_status,
      is_completed = coalesce((e->>'is_completed')::boolean, false),
      home_score = (e->>'hs')::int,
      away_score = (e->>'as')::int,
      abandon_decision = e->>'decision',
      abandon_winner_id = (e->>'winner')::uuid,
      abandon_goals_valid = (e->>'valid')::boolean,
      abandon_note = e->>'note',
      abandon_decided_at = (e->>'at')::timestamptz,
      abandon_decided_by = (e->>'by')::uuid
     where x.id = (e->>'id')::uuid and x.deleted_at is null;
    v_matches := v_matches + 1;
  end loop;

  -- Kadro: oyuncu bu arada başka takıma geçtiyse atlanır.
  foreach v_id in array w.roster loop
    begin
      update public.season_team_players s set is_active = true
       where s.id = v_id
         and not exists (select 1 from public.season_team_players o
                          where o.season_id = s.season_id and o.player_id = s.player_id
                            and o.is_active and o.id <> s.id);
      if found then v_roster := v_roster + 1; else v_skip := v_skip + 1; end if;
    exception when others then
      v_skip := v_skip + 1;
    end;
  end loop;

  update public.season_teams st
     set withdrawn_at = null, withdraw_mode = null, withdraw_note = null
   where st.season_id = p_season and st.team_id = p_team;
  update public.team_withdrawals set undone_at = now() where id = w.id;

  return jsonb_build_object('mac', v_matches, 'kadro', v_roster, 'atlanan', v_skip);
end
$function$

;

