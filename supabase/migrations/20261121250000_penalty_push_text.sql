-- Onay bekleyen ceza bildiriminde maç sayısı yazılmaz (ceza henüz onaylı değil);
-- ikinci sarıdan ihraç '2. sarıdan kırmızı kart' diye yazılır.
CREATE OR REPLACE FUNCTION public.match_events_card_penalty()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_kind text;
  v_count int;
  v_season uuid;
  v_league uuid;
  v_name text;
  v_id uuid;
  v_owners uuid[];
begin
  if new.player_id is null then
    return new;
  end if;
  if new.event_type = 'red_card' then
    v_kind := 'red_card';
    v_count := 2;
  elsif new.event_type = 'yellow_card' and exists (
    select 1 from public.match_events e
    where e.match_id = new.match_id
      and e.player_id = new.player_id
      and e.event_type = 'yellow_card'
      and e.id <> new.id
  ) then
    v_kind := 'second_yellow';
    v_count := 1;
  else
    return new;
  end if;

  select season_id, league_id into v_season, v_league
  from public.matches where id = new.match_id;
  if v_season is null then
    return new;
  end if;

  insert into public.player_penalties
    (player_id, season_id, match_count, penalty_reason, is_active, status,
     kind, match_id, source_event_id)
  values
    (new.player_id, v_season, v_count,
     case v_kind when 'red_card' then 'Kırmızı kart' else 'İkinci sarı kart' end,
     false, 'pending', v_kind, new.match_id, new.id)
  on conflict do nothing
  returning id into v_id;

  if v_id is not null then
    select trim(coalesce(name, '') || ' ' || coalesce(surname, ''))
      into v_name from public.players where id = new.player_id;
    -- Kurucu başkanlar + maçın bölge sorumluları.
    select array_agg(distinct uid) into v_owners from (
      select user_id as uid from public.league_owners where league_id = v_league
      union
      select ro.user_id from public.matches m
      join public.groups g on g.id = m.group_id
      join public.region_owners ro on ro.region_id = g.region_id
      where m.id = new.match_id
    ) x;
    perform public.push_send(
      v_owners,
      'Onay bekleyen ceza',
      coalesce(v_name, 'Oyuncu') || ' · ' ||
        -- Ceza onaylanmadan maç sayısı yazılmaz.
        case v_kind when 'red_card' then 'Kırmızı kart'
                    else '2. sarıdan kırmızı kart' end,
      '/',
      'penalty-' || v_id
    );
  end if;
  return new;
exception when others then
  raise warning 'card penalty: %', sqlerrm;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.player_penalties_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_name text;
  v_reason text;
begin
  if new.status <> 'approved'
     or (tg_op = 'UPDATE' and old.status = 'approved') then
    return new;
  end if;

  select trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) into v_name
    from public.players p where p.id = new.player_id;

  with ids as (
    select p.auth_uid as uid from public.players p where p.id = new.player_id
    union
    select tm.user_id from public.team_managers tm
    join public.season_team_players stp
      on stp.season_id = tm.season_id and stp.team_id = tm.team_id
    where stp.season_id = new.season_id and stp.player_id = new.player_id
  )
  select array_agg(distinct uid) into v_ids from ids where uid is not null;

  v_reason := case new.kind
    when 'red_card' then 'Kırmızı kart'
    when 'second_yellow' then '2. sarıdan kırmızı kart'
    else coalesce(nullif(trim(new.penalty_reason), ''), 'Disiplin cezası')
  end;

  perform public.push_send(
    v_ids,
    'Ceza onaylandı',
    coalesce(nullif(v_name, ''), 'Oyuncu') || ' · ' || v_reason || ' · '
      || coalesce(new.match_count, 1) || ' maç ceza',
    '/',
    'penaltyok-' || new.id
  );
  return new;
end;
$function$;
