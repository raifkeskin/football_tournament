-- Geri alma: 20270101120000_fixture_kura (fikstür kurası v2).
-- Fikstür kuraları (kind = 'fixture') silinir; kurayla yazılmış maçlar
-- SİLİNMEZ (gerekirse elle). Play-off fonksiyonları önceki haline döner.
begin;

drop function if exists public.fixture_kura_prova(uuid, boolean, boolean);
drop function if exists public.fixture_kura_schedule(uuid, timestamptz, boolean, boolean);
drop function if exists public.fixture_kura_info(uuid);
drop function if exists public.kura_control(uuid, text);
drop function if exists public.kura_control_state(uuid);
drop function if exists public.playoff_kura_live_all(uuid);
drop function if exists public.playoff_kura_upcoming_all(uuid);
drop function if exists public.fixture_kura__news(public.playoff_live_draws, text);
drop function if exists public.fixture_kura__finalize(public.playoff_live_draws);
drop function if exists public.fixture_kura__check(uuid);
drop function if exists public.fixture_kura__config(uuid, boolean);
drop function if exists public.fixture_kura__rounds(int);

-- Önceki tanımlar (2027-01-01 canlıdan alındı).
CREATE OR REPLACE FUNCTION public.playoff_kura__brief(d playoff_live_draws)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
    'bracket_id', d.bracket_id,
    'season_id', d.season_id,
    'name', d.config ->> 'name',
    'league', d.config -> 'league' ->> 'name',
    'league_logo', d.config -> 'league' ->> 'logo',
    'mode', d.mode,
    'status', d.status,
    'scheduled_at', d.scheduled_at,
    'step', d.step,
    'total', jsonb_array_length(d.config -> 'steps')));
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura__state(d playoff_live_draws, p_config boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', d.id,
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
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_can_view(p_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.playoff_live_draws d
     where d.id = p_id
       and (public.owns_season(d.season_id)
            or (d.audience = 'all' and public.can_view_season(d.season_id))));
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_get(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_live(p_season uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.created_at desc), '[]'::jsonb)
    from public.playoff_live_draws d
   where d.season_id = p_season
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_upcoming(p_league uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(public.playoff_kura__brief(d)
                            order by (d.status = 'live') desc, d.scheduled_at, d.created_at desc),
                  '[]'::jsonb)
    from public.playoff_live_draws d
    join public.seasons s on s.id = d.season_id and s.deleted_at is null
   where s.league_id = p_league
     and (d.status = 'live'
          or (d.status = 'scheduled' and d.scheduled_at > now() - interval '1 day'))
     and public.playoff_kura_can_view(d.id);
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_act(p_id uuid, p_action text, p_seq integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  d public.playoff_live_draws;
  b public.playoff_brackets;
  v_total int;
  v_pool text;
  v_cfg jsonb;
  v_p jsonb;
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
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (d.bracket_id, 'live_draw_cancel', jsonb_build_object('kura', d.id, 'step', d.step));
    perform public.playoff_kura__news(d, 'cancel');
    perform public.playoff_kura__send(d);
    return public.playoff_kura__state(d, false);
  end if;

  if p_action = 'begin' then
    if d.status <> 'scheduled' then
      raise exception 'Kura zaten başladı.' using errcode = 'P0409';
    end if;
    b := public.playoff__own(d.bracket_id);
    if jsonb_array_length(b.ranking) <> (b.definition ->> 'teams')::int then
      raise exception 'Sıralama eksik: önce takımları sıralayın.';
    end if;
    if d.mode = 'real' and b.draws <> '{}'::jsonb then
      raise exception 'Bu ağacın kurası çekildi; önce kurayı sıfırlayın.';
    end if;
    perform public.playoff_kura__close_provas(d.bracket_id);
    -- Sonuç şimdi (güncel sıralamayla) kilitlenir.
    v_cfg := public.playoff_kura__config(b);
    v_p := public.playoff_kura__plan(v_cfg);
    update public.playoff_live_draws
       set config = v_cfg || jsonb_build_object('steps', v_p -> 'steps'),
           plan = v_p -> 'plan', status = 'live', step = 0, filled = '[]'::jsonb,
           started_at = now(), seq = seq + 1, updated_at = now()
     where id = p_id
    returning * into d;
    insert into public.playoff_draw_log (bracket_id, action, payload)
    values (d.bracket_id, 'live_draw_start', jsonb_build_object('kura', d.id, 'mode', d.mode));
    perform public.playoff_kura__news(d, 'live');
    perform public.playoff_kura__push(d);
    perform public.playoff_kura__send(d);
    -- Görünüm (güncel sıralama) değişmiş olabilir: yetkiliye tam durum.
    return public.playoff_kura__state(d, true);
  end if;

  if d.status <> 'live' then
    raise exception 'Kura bitti.';
  end if;
  v_total := jsonb_array_length(d.config -> 'steps');
  if d.step >= v_total then
    raise exception 'Kura bitti.';
  end if;
  -- Sıradaki topun torbası (torbalar tek tek dolar).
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
      perform public.playoff_kura__news(d, 'done');
    end if;
  else
    raise exception 'Bilinmeyen kura adımı.';
  end if;

  perform public.playoff_kura__send(d);
  return public.playoff_kura__state(d, false);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  d public.playoff_live_draws;
  v_act text;
  n int := 0;
begin
  for d in
    select * from public.playoff_live_draws
     where auto
       and ((status = 'scheduled' and scheduled_at <= now())
            or (status = 'live'
                and updated_at <= now() - public.playoff_kura__pace(config, plan, step, filled)))
     order by created_at
  loop
    begin
      perform set_config('request.jwt.claim.sub', coalesce(d.created_by::text, ''), true);
      perform set_config('request.jwt.claims',
        json_build_object('sub', d.created_by, 'role', 'authenticated')::text, true);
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
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claims', '', true);
  return n;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.playoff_kura__push(d playoff_live_draws)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league uuid;
  v_lname text;
  v_ids uuid[];
  v_push uuid[];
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
    coalesce(d.config ->> 'name', 'Play-Off') || ' kurası şu an canlı. İzlemek için dokunun.',
    '/',
    'kura-' || d.id);
exception when others then
  raise warning 'playoff kura bildirimi: %', sqlerrm;
end;
$function$
;


drop function if exists public.fixture_kura__can_manage(uuid);
drop table if exists public.kura_control;

update public.news n set is_published = false, updated_at = now()
  from public.playoff_live_draws d
 where d.kind = 'fixture' and n.id = d.news_id;
delete from public.playoff_live_draws where kind = 'fixture';
alter table public.playoff_live_draws drop constraint if exists playoff_live_draws_bracket_kind_check;
alter table public.playoff_live_draws drop constraint if exists playoff_live_draws_kind_check;
drop index if exists public.playoff_live_draws_fixture_idx;
alter table public.playoff_live_draws drop column if exists kind;
alter table public.playoff_live_draws alter column bracket_id set not null;

commit;
