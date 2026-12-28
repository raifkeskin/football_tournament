-- Turnuva bazında takım sorumlusu kadro yetkisi + Kadro Taşı (faz 1).
-- leagues.team_roster_mode: 'off' (yalnız turnuva yetkilileri), 'approval'
-- (bugünkü gibi talep → bölge sorumlusu onayı), 'direct' (talep eklenirken
-- sunucu işler). Lig başladıktan sonra takım sorumlusu ekleme/çıkarmayı
-- yalnız transfer döneminde yapabilir. Kadro Taşı: önceki sezon kadrosundan
-- seçerek; maç oynamış dolu kadroya dönem dışında taşınamaz.

alter table public.leagues
  add column if not exists team_roster_mode text not null default 'approval';
alter table public.leagues drop constraint if exists leagues_team_roster_mode_check;
alter table public.leagues add constraint leagues_team_roster_mode_check
  check (team_roster_mode in ('off', 'approval', 'direct'));
grant select (team_roster_mode), insert (team_roster_mode), update (team_roster_mode)
  on public.leagues to anon, authenticated;

alter table public.pending_actions drop constraint pending_actions_action_type_check;
alter table public.pending_actions add constraint pending_actions_action_type_check
  check (action_type = any (array['roster_add'::text, 'roster_remove'::text,
                                  'jersey_change'::text, 'roster_carry'::text]));

create or replace function public.team_roster_mode(p_season_id uuid)
returns text
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((
    select l.team_roster_mode from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.id = p_season_id), 'approval')
$function$;
grant execute on function public.team_roster_mode(uuid) to anon, authenticated;

-- Hedef kadronun taşımaya uygunluğu: boş kadro her zaman; dolu kadro maç
-- oynamadıysa ya da transfer dönemindeyse.
create or replace function public._roster_carry_state(p_season_id uuid, p_team_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with x as (
    select
      not exists (select 1 from public.season_team_players p
                   where p.season_id = p_season_id and p.team_id = p_team_id
                     and p.is_active) as empty,
      exists (select 1 from public.matches m
               where m.season_id = p_season_id
                 and p_team_id in (m.home_team_id, m.away_team_id)
                 and m.deleted_at is null
                 and m.status in ('finished', 'live', 'halftime')) as played,
      public.in_transfer_window(p_season_id, now()) as in_window
  )
  select jsonb_build_object(
    'empty', empty, 'played', played, 'in_window', in_window,
    'allowed', empty or not played or in_window,
    'reason', case when empty or not played or in_window then null
      else 'Bu takım sezonda maç oynadı ve transfer dönemi dışında; dolu kadroya taşıma yapılamaz.' end)
  from x
$function$;
revoke all on function public._roster_carry_state(uuid, uuid) from public, anon, authenticated;

-- Kaynak kadrodaki futbolcular ve hedef sezonda taşınabilirlik durumu.
-- Yaş kuralı Dart AgeRules.check ile aynı (yalnız doğum yılı).
create or replace function public._roster_carry_rows(p_season_id uuid, p_team_id uuid, p_source_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with r as (
    select coalesce(s.age_rules, '{}'::jsonb) as ar
      from public.seasons s where s.id = p_season_id
  ), src as (
    select distinct on (sp.player_id) sp.player_id, sp.jersey_number,
           coalesce(sp.is_active, true) as is_active,
           sp.captain
      from public.season_team_players sp
     where sp.season_id = p_source_id and sp.team_id = p_team_id
     order by sp.player_id, sp.is_active desc, sp.updated_at desc nulls last
  ), base as (
    select src.*, p.name, p.surname, p.main_position,
           extract(year from p.birth_date)::int as by,
           coalesce(p.main_position, '') = 'Kaleci' as gk,
           (select t.name from public.season_team_players o
              join public.teams t on t.id = o.team_id
             where o.season_id = p_season_id and o.player_id = src.player_id
               and o.is_active and o.team_id <> p_team_id limit 1) as other_team,
           exists (select 1 from public.season_team_players o
                    where o.season_id = p_season_id and o.player_id = src.player_id
                      and o.is_active and o.team_id = p_team_id) as already,
           (src.jersey_number is not null and exists (
              select 1 from public.season_team_players o
               where o.season_id = p_season_id and o.team_id = p_team_id
                 and o.is_active and o.jersey_number = src.jersey_number
                 and o.player_id <> src.player_id)) as jersey_taken,
           (select ar from r) as ar
      from src join public.players p on p.id = src.player_id
  ), aged as (
    select b.*,
      case
        when b.by is null then 'ok'
        when not ((b.ar ->> 'player_min_year') is not null
                  and b.by < (b.ar ->> 'player_min_year')::int)
             and (coalesce(case when b.gk then b.ar ->> 'gk_max_year' end,
                           b.ar ->> 'player_max_year') is null
                  or b.by <= coalesce(case when b.gk then b.ar ->> 'gk_max_year' end,
                                      b.ar ->> 'player_max_year')::int) then 'ok'
        when exists (
          select 1 from jsonb_array_elements(coalesce(b.ar -> 'quotas', '[]'::jsonb)) q
           where coalesce((q ->> 'gk')::boolean, false) = b.gk
             and exists (select 1 from jsonb_array_elements_text(coalesce(q -> 'years', '[]'::jsonb)) y
                          where y.value = b.by::text)) then 'quota'
        else 'violation'
      end as age
      from base b
  ), st as (
    select a.*,
      case
        when a.already then 'already'
        when a.other_team is not null then 'other_team'
        when not a.is_active then 'removed'
        when a.age = 'violation' then 'age'
        when public.identity_roster_check(p_season_id, a.player_id) = 'block' then 'kimlik'
        when a.age = 'quota' then 'quota'
        else 'ok'
      end as status
      from aged a
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'player_id', s.player_id, 'name', s.name, 'surname', s.surname,
      'position', s.main_position, 'jersey', s.jersey_number,
      'jersey_taken', s.jersey_taken, 'captain', s.captain, 'status', s.status,
      'note', case s.status
        when 'already' then 'Zaten kadroda'
        when 'other_team' then s.other_team || ' kadrosunda'
        when 'removed' then 'Kadrodan çıkarılmış'
        when 'age' then 'Yaş kuralına uymuyor'
        when 'kimlik' then 'Kimliği onaylı değil'
        when 'quota' then 'Kontenjan oyuncusu'
      end)
    order by s.jersey_number nulls last, s.name, s.surname), '[]'::jsonb)
  from st s
$function$;
revoke all on function public._roster_carry_rows(uuid, uuid, uuid) from public, anon, authenticated;

create or replace function public._roster_carry_apply(
  p_season_id uuid, p_team_id uuid, p_source_id uuid, p_ids uuid[], p_keep boolean)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_admin boolean := public.is_admin();
  v_state jsonb;
  r jsonb;
  v_pid uuid;
  v_cur public.season_team_players;
  v_jersey smallint;
  v_caps jsonb := '[]'::jsonb;
  c jsonb;
  v_added int := 0;
  v_numberless int := 0;
  v_skipped text[] := '{}';
begin
  if p_source_id is null or p_source_id = p_season_id then
    raise exception 'Kaynak sezon geçersiz.';
  end if;
  v_state := public._roster_carry_state(p_season_id, p_team_id);
  if not (v_state ->> 'allowed')::boolean and not v_admin then
    raise exception '%', v_state ->> 'reason' using errcode = '42501';
  end if;
  perform set_config('app.roster_carry', 'on', true);
  perform set_config('roster.source', 'kadro taşıma', true);
  for r in select value from jsonb_array_elements(
             public._roster_carry_rows(p_season_id, p_team_id, p_source_id)) loop
    v_pid := (r ->> 'player_id')::uuid;
    continue when not (v_pid = any (coalesce(p_ids, '{}')));
    if not (r ->> 'status' in ('ok', 'quota')
            or (v_admin and r ->> 'status' in ('age', 'kimlik'))) then
      v_skipped := v_skipped || (trim(coalesce(r ->> 'name', '') || ' '
                   || coalesce(r ->> 'surname', '')) || ': '
                   || coalesce(r ->> 'note', 'taşınamaz'));
      continue;
    end if;
    v_jersey := case when coalesce(p_keep, true) then nullif(r ->> 'jersey', '')::smallint end;
    if v_jersey is not null and exists (
         select 1 from public.season_team_players o
          where o.season_id = p_season_id and o.team_id = p_team_id
            and o.is_active and o.jersey_number = v_jersey and o.player_id <> v_pid) then
      v_jersey := null;
      v_numberless := v_numberless + 1;
    end if;
    select * into v_cur from public.season_team_players
     where season_id = p_season_id and player_id = v_pid
     order by is_active desc limit 1;
    if found then
      update public.season_team_players
         set team_id = p_team_id, is_active = true, jersey_number = v_jersey
       where id = v_cur.id;
    else
      insert into public.season_team_players (season_id, team_id, player_id, jersey_number, is_active)
      values (p_season_id, p_team_id, v_pid, v_jersey, true);
    end if;
    v_added := v_added + 1;
    if nullif(r ->> 'captain', '') is not null then
      v_caps := v_caps || jsonb_build_array(jsonb_build_object('pid', v_pid, 'c', (r ->> 'captain')::smallint));
    end if;
  end loop;
  -- Kaptan (1) / yardımcı kaptan (2): hedefte o görevde kimse yoksa gelir.
  for c in select value from jsonb_array_elements(v_caps) loop
    if not exists (select 1 from public.season_team_players
                    where season_id = p_season_id and team_id = p_team_id
                      and is_active and captain = (c ->> 'c')::smallint) then
      update public.season_team_players set captain = (c ->> 'c')::smallint
       where season_id = p_season_id and team_id = p_team_id
         and player_id = (c ->> 'pid')::uuid;
    end if;
  end loop;
  perform set_config('app.roster_carry', '', true);
  perform set_config('roster.source', '', true);
  return jsonb_build_object('added', v_added, 'numberless', v_numberless,
                            'skipped', to_jsonb(v_skipped));
end;
$function$;
revoke all on function public._roster_carry_apply(uuid, uuid, uuid, uuid[], boolean) from public, anon, authenticated;

-- Takımın önceki kadroları (bu sezon hariç, aktif futbolcusu olan).
create or replace function public.roster_carry_sources(p_season_id uuid, p_team_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with c as (
    select s.id, l.name as league_name,
           coalesce(nullif(trim(s.name), ''), s.season_year::text) as season_name,
           coalesce(s.start_date, make_date(coalesce(s.season_year, 2000), 1, 1)) as sort_d,
           count(*) filter (where sp.is_active) as active_n
      from public.season_team_players sp
      join public.seasons s on s.id = sp.season_id and s.deleted_at is null
      join public.leagues l on l.id = s.league_id
     where sp.team_id = p_team_id and sp.season_id <> p_season_id
       and (public.owns_season_team(p_season_id, p_team_id)
            or public.manages_team(p_season_id, p_team_id))
     group by s.id, l.name, s.name, s.season_year, s.start_date
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', id, 'league_name', league_name,
           'season_name', season_name, 'count', active_n)
         order by sort_d desc), '[]'::jsonb)
    from c where active_n > 0
$function$;
grant execute on function public.roster_carry_sources(uuid, uuid) to authenticated;

create or replace function public.roster_carry_preview(p_season_id uuid, p_team_id uuid, p_source_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_staff boolean := public.owns_season_team(p_season_id, p_team_id);
  v_mode text := public.team_roster_mode(p_season_id);
begin
  if auth.uid() is null then
    raise exception 'Oturum açmalısınız.';
  end if;
  if not v_staff and not public.manages_team(p_season_id, p_team_id) then
    raise exception 'Bu takımın kadrosunu taşıma yetkin yok.' using errcode = '42501';
  end if;
  if not v_staff and v_mode = 'off' then
    raise exception 'Bu turnuvada kadro değişikliğini yalnız turnuva yetkilileri yapabilir.'
      using errcode = '42501';
  end if;
  return public._roster_carry_state(p_season_id, p_team_id) || jsonb_build_object(
    'mode', v_mode,
    'direct', v_staff or v_mode = 'direct',
    'admin', public.is_admin(),
    'pending', exists (select 1 from public.pending_actions a
                        where a.season_id = p_season_id and a.team_id = p_team_id
                          and a.action_type = 'roster_carry' and a.status = 'pending'),
    'rows', case when p_source_id is null then '[]'::jsonb
                 else public._roster_carry_rows(p_season_id, p_team_id, p_source_id) end);
end;
$function$;
grant execute on function public.roster_carry_preview(uuid, uuid, uuid) to authenticated;

create or replace function public.roster_carry(
  p_season_id uuid, p_team_id uuid, p_source_id uuid, p_player_ids uuid[],
  p_keep_numbers boolean default true)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_mode text := public.team_roster_mode(p_season_id);
  v_state jsonb;
  v_label text;
  v_names jsonb;
  v_a public.pending_actions;
begin
  if auth.uid() is null then
    raise exception 'Oturum açmalısınız.';
  end if;
  if coalesce(array_length(p_player_ids, 1), 0) = 0 then
    raise exception 'Taşınacak futbolcu seçilmedi.';
  end if;
  if public.owns_season_team(p_season_id, p_team_id) then
    return jsonb_build_object('status', 'applied')
      || public._roster_carry_apply(p_season_id, p_team_id, p_source_id,
                                    p_player_ids, coalesce(p_keep_numbers, true));
  end if;
  if not public.manages_team(p_season_id, p_team_id) then
    raise exception 'Bu takımın kadrosunu taşıma yetkin yok.' using errcode = '42501';
  end if;
  if v_mode = 'off' then
    raise exception 'Bu turnuvada kadro değişikliğini yalnız turnuva yetkilileri yapabilir.'
      using errcode = '42501';
  end if;
  v_state := public._roster_carry_state(p_season_id, p_team_id);
  if not (v_state ->> 'allowed')::boolean then
    raise exception '%', v_state ->> 'reason' using errcode = '42501';
  end if;
  if exists (select 1 from public.pending_actions a
              where a.season_id = p_season_id and a.team_id = p_team_id
                and a.action_type = 'roster_carry' and a.status = 'pending') then
    raise exception 'Bu takımın onay bekleyen bir kadro taşıma talebi var.';
  end if;
  select l.name || ' · ' || coalesce(nullif(trim(s.name), ''), s.season_year::text)
    into v_label
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_source_id;
  select coalesce(jsonb_agg(trim(p.name || ' ' || p.surname) order by p.name, p.surname), '[]'::jsonb)
    into v_names
    from public.players p where p.id = any (p_player_ids);
  insert into public.pending_actions (action_type, season_id, team_id, payload)
  values ('roster_carry', p_season_id, p_team_id, jsonb_build_object(
    'source_season_id', p_source_id,
    'player_ids', to_jsonb(p_player_ids),
    'keep_numbers', coalesce(p_keep_numbers, true),
    'count', array_length(p_player_ids, 1),
    'source_label', v_label,
    'player_names', v_names,
    'player_name', array_length(p_player_ids, 1) || ' futbolcu (' || coalesce(v_label, 'önceki sezon') || ')'))
  returning * into v_a;
  return jsonb_build_object('status', case when v_a.status = 'approved' then 'applied' else 'pending' end)
    || coalesce(v_a.payload -> 'result', '{}'::jsonb);
end;
$function$;
grant execute on function public.roster_carry(uuid, uuid, uuid, uuid[], boolean) to authenticated;

-- Takım sorumlusunun talepleri: Kapalı → red; çıkarma da dönem kuralına
-- bağlı; Onaysız → talep eklenirken işlenir (transfer talepleri hariç).
create or replace function public.pending_actions_team_mode()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_mode text;
  v_res jsonb;
  v_pid uuid;
begin
  if new.action_type not in ('roster_add', 'roster_remove', 'roster_carry') then
    return new;
  end if;
  if coalesce(current_setting('app.team_invite', true), '') = 'on' then
    return new;
  end if;
  if coalesce(auth.role(), '') not in ('authenticated', 'anon') then
    return new;
  end if;
  if public.owns_season_team(new.season_id, new.team_id) then
    return new;
  end if;
  v_mode := public.team_roster_mode(new.season_id);
  if v_mode = 'off' then
    raise exception 'Bu turnuvada kadro değişikliğini yalnız turnuva yetkilileri yapabilir.'
      using errcode = '42501';
  end if;
  if new.action_type = 'roster_remove' and not public.roster_add_open(new.season_id) then
    raise exception 'Lig başladığı için kadrodan çıkarma yalnızca transfer döneminde yapılabilir.'
      using errcode = '42501';
  end if;
  if v_mode = 'direct'
     and not coalesce((new.payload ->> 'transfer')::boolean, false) then
    if new.action_type = 'roster_carry' then
      v_res := public._roster_carry_apply(
        new.season_id, new.team_id,
        nullif(new.payload ->> 'source_season_id', '')::uuid,
        array(select jsonb_array_elements_text(coalesce(new.payload -> 'player_ids', '[]'::jsonb))::uuid),
        coalesce((new.payload ->> 'keep_numbers')::boolean, true));
      new.payload := new.payload || jsonb_build_object('result', v_res);
    else
      v_pid := public._pending_action_apply(new);
      if new.action_type = 'roster_add' and v_pid is not null then
        new.payload := new.payload || jsonb_build_object('player_id', v_pid);
      end if;
    end if;
    new.status := 'approved';
    new.reviewed_at := now();
    new.review_note := 'Onaysız turnuva: doğrudan işlendi';
  end if;
  return new;
end;
$function$;
drop trigger if exists pending_actions_zz_team_mode on public.pending_actions;
create trigger pending_actions_zz_team_mode
  before insert on public.pending_actions
  for each row execute function public.pending_actions_team_mode();

-- Mevcut fonksiyonlara eklemeler
CREATE OR REPLACE FUNCTION public.create_team_invite(p_season_id uuid, p_team_id uuid, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_phone text := public.phone_raw10(p_phone);
  v_league uuid;
  v_inv public.team_invites;
  v_player uuid;
  v_code text;
  v_result text;
  v_alpha constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  i int;
begin
  if auth.uid() is null then
    raise exception 'Oturum açmalısınız.';
  end if;
  if not (public.manages_team(p_season_id, p_team_id)
          or public.owns_season_team(p_season_id, p_team_id)
          or public.is_admin()) then
    raise exception 'Bu takıma davet gönderme yetkiniz yok.';
  end if;
  -- Turnuva ayarı Kapalı: takım sorumlusu kadroya oyuncu getiremez (davet de).
  if not (public.owns_season_team(p_season_id, p_team_id) or public.is_admin())
     and public.team_roster_mode(p_season_id) = 'off' then
    raise exception 'Bu turnuvada kadro değişikliğini yalnız turnuva yetkilileri yapabilir.';
  end if;
  if v_phone is null or v_phone !~ '^5[0-9]{9}$' then
    raise exception 'Geçerli bir cep telefonu numarası girin.';
  end if;
  select s.league_id into v_league from public.seasons s where s.id = p_season_id;
  if v_league is null then
    raise exception 'Sezon bulunamadı.';
  end if;
  if not exists (select 1 from public.season_teams st
                  where st.season_id = p_season_id and st.team_id = p_team_id) then
    raise exception 'Takım bu sezona kayıtlı değil.';
  end if;
  if (select count(*) from public.team_invites
       where season_id = p_season_id and team_id = p_team_id
         and status = 'pending' and expires_at > now()) >= 40 then
    raise exception 'Bu takımın bekleyen daveti çok fazla. Önce eskileri geri çekin.';
  end if;

  -- Aynı numaraya açık davet varsa süresi uzatılıp o döner.
  select * into v_inv from public.team_invites
   where season_id = p_season_id and team_id = p_team_id
     and phone = v_phone and status = 'pending'
   order by created_at desc limit 1;
  if found then
    update public.team_invites
       set expires_at = now() + interval '7 days'
     where id = v_inv.id
     returning * into v_inv;
  else
    for i in 1..10 loop
      v_code := (
        select string_agg(substr(v_alpha, 1 + floor(random() * 32)::int, 1), '')
          from generate_series(1, 6));
      exit when not exists (select 1 from public.team_invites where code = v_code);
    end loop;
    insert into public.team_invites (code, league_id, season_id, team_id, phone, created_by)
    values (v_code, v_league, p_season_id, p_team_id, v_phone, auth.uid())
    returning * into v_inv;
  end if;

  -- Numara bir oyuncuya kayıtlıysa hemen sonuçlanır.
  select p.id into v_player from public.players p
   where public.phone_raw10(p.phone) = v_phone
   order by (p.auth_uid is not null) desc
   limit 1;
  if v_player is not null then
    v_result := public.team_invite_resolve(v_inv.id, v_player);
  end if;

  select * into v_inv from public.team_invites where id = v_inv.id;
  return jsonb_build_object(
    'id', v_inv.id,
    'code', v_inv.code,
    'status', v_inv.status,
    'expires_at', v_inv.expires_at,
    'note', v_inv.note,
    'existing', v_player is not null);
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_roster_add_targets()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- 2026-12-20: yalnız "son sezon" değil; takımı olan ve bitmemiş (ya da
  -- 90 günden yeni bitmiş) tüm sezonlar + her turnuvanın takımlı son sezonu.
  -- (Yeni açılan boş sezon eskisini listeden düşürüyordu; yaş kategorileri.)
  with cand as (
    select s.id, s.league_id, s.season_year, s.name, s.start_date, s.end_date
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
       and exists (select 1 from public.season_teams st0
                    where st0.season_id = s.id)
  ), latest as (
    select c.id, c.league_id, c.season_year, c.name
      from cand c
     where c.end_date is null or c.end_date >= current_date - 90
    union
    select z.id, z.league_id, z.season_year, z.name from (
      select distinct on (c.league_id) c.id, c.league_id, c.season_year, c.name
        from cand c
       order by c.league_id, c.season_year desc, c.start_date desc nulls last) z
  ), mine as (
    select st.season_id, st.team_id
      from public.season_teams st
      join latest x on x.id = st.season_id
     where auth.uid() is not null
       and (public.is_admin()
            or public.manages_team(st.season_id, st.team_id)
            or public.attendance_is_manager(st.season_id, st.team_id))
       and (public.is_admin()
            or public.owns_season_team(st.season_id, st.team_id)
            or public.team_roster_mode(st.season_id) <> 'off')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', m.season_id,
           'team_id', m.team_id,
           'team_name', t.name,
           'logo_url', t.logo_url,
           'first_color', t.first_color,
           'second_color', t.second_color,
           'league_name', l.name,
           'season_year', x.season_year,
           'season_name', x.name,
           'roster_count', (select count(*) from public.season_team_players p
                             where p.season_id = m.season_id
                               and p.team_id = m.team_id and p.is_active),
           'add_open', public.roster_add_allowed(m.season_id)
         ) order by l.name, t.name), '[]'::jsonb)
    from mine m
    join latest x on x.id = m.season_id
    join public.leagues l on l.id = x.league_id
    join public.teams t on t.id = m.team_id
$function$;

CREATE OR REPLACE FUNCTION public.pending_actions_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
begin
  if tg_op = 'INSERT' and new.status <> 'pending' then
    -- Onaysız turnuva: talep eklenirken işlendi; onaycıya bildirim gitmez.
    return new;
  elsif tg_op = 'INSERT' then
    with ids as (
      select lo.user_id as uid from public.league_owners lo
       where lo.league_id = new.league_id
      union
      select ro.user_id from public.season_teams st
        join public.groups g on g.id = st.group_id
        join public.region_owners ro on ro.region_id = g.region_id
       where st.season_id = new.season_id and st.team_id = new.team_id
    )
    select array_agg(distinct uid) into v_ids
      from ids where uid is not null and uid <> new.submitted_by;
    perform public.push_send(
      v_ids,
      'Onay bekleyen kadro talebi',
      public.pending_action_text(new)
        || coalesce(' · Talep eden: ' || new.submitter_label, ''),
      '/',
      'approval-' || new.id
    );
  elsif new.status in ('approved', 'rejected') and old.status = 'pending' then
    perform public.push_send(
      array[new.submitted_by],
      case new.status when 'approved' then 'Talebiniz onaylandı'
                      else 'Talebiniz reddedildi' end,
      public.pending_action_text(new)
        || coalesce(' · ' || nullif(trim(new.review_note), ''), ''),
      '/',
      'roster-' || new.id
    );
  end if;
  return new;
exception when others then
  raise warning 'pending_actions_push: %', sqlerrm;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_roster_add_window()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_player uuid;
  v_new_position text;
  v_gk boolean;
begin
  -- Geçici oyuncu (esamede kağıttan, maç günü): dönem kuralı uygulanmaz.
  if coalesce(current_setting('app.provisional', true), '') = 'on' then
    return new;
  end if;
  -- Kadro taşıma kendi kuralını uygular (boş kadro / oynamamış / dönem içi).
  if coalesce(current_setting('app.roster_carry', true), '') = 'on' then
    return new;
  end if;
  -- Yalnız uygulama kullanıcıları; cron / servis / SQL işlemleri serbest.
  if coalesce(auth.role(), '') not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_table_name = 'pending_actions' then
    if new.action_type <> 'roster_add' then
      return new;
    end if;
    -- Takım daveti: sezon başladıysa açılan onay talebi (bkz. team_invites).
    if coalesce(current_setting('app.team_invite', true), '') = 'on' then
      return new;
    end if;
    v_player := nullif(new.payload ->> 'player_id', '')::uuid;
    v_new_position := nullif(trim(new.payload -> 'player' ->> 'main_position'), '');
  elsif tg_op = 'UPDATE' then
    -- Pasif → aktif, takım ya da oyuncu değişimi ekleme sayılır.
    if not (new.is_active and (not coalesce(old.is_active, false)
                               or new.team_id is distinct from old.team_id
                               or new.player_id is distinct from old.player_id
                               or new.season_id is distinct from old.season_id)) then
      return new;
    end if;
    v_player := new.player_id;
  elsif not coalesce(new.is_active, true) then
    return new;
  else
    v_player := new.player_id;
  end if;

  if not public.roster_add_allowed(new.season_id, v_player, v_new_position) then
    select coalesce(s.goalkeeper_add_anytime, false) into v_gk
      from public.seasons s where s.id = new.season_id;
    raise exception '%',
      'Lig başladığı için kadroya ekleme yalnızca transfer döneminde yapılabilir.'
      || case when v_gk then ' Bu dönemde yalnızca kaleci eklenebilir.' else '' end
      || ' Dönem dışında yalnızca admin ve kurucu başkan ekleyebilir.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

create or replace function public._pending_action_apply(a public.pending_actions)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_player  uuid;
  v_jersey  smallint;
  v_p       jsonb;
  v_current public.season_team_players;
begin
    v_player := nullif(a.payload ->> 'player_id', '')::uuid;
    v_jersey := nullif(a.payload ->> 'jersey_number', '')::smallint;

    if a.action_type = 'roster_add' then
      if v_player is null then
        v_p := a.payload -> 'player';
        if v_p is null
           or coalesce(trim(v_p ->> 'name'), '') = ''
           or coalesce(trim(v_p ->> 'surname'), '') = ''
           or nullif(v_p ->> 'birth_date', '') is null then
          raise exception 'Yeni oyuncu için ad, soyad ve doğum tarihi gerekli.';
        end if;
        if not public.manual_player_create_allowed() then
          raise exception 'Yeni futbolcu ekleme kapalı. Futbolcu uygulamadan kayıt olsun; sonra listeden seçin.';
        end if;
        insert into public.players (
          name, surname, birth_date, phone, main_position, preferred_foot
        ) values (
          trim(v_p ->> 'name'),
          trim(v_p ->> 'surname'),
          (v_p ->> 'birth_date')::date,
          public.phone_raw10(v_p ->> 'phone'),
          nullif(trim(v_p ->> 'main_position'), ''),
          nullif(trim(v_p ->> 'preferred_foot'), '')
        )
        returning id into v_player;
      end if;

      select * into v_current from public.season_team_players
      where season_id = a.season_id and player_id = v_player;

      if found and v_current.is_active and v_current.team_id <> a.team_id
         and coalesce((a.payload ->> 'transfer')::boolean, false) is not true then
        raise exception 'Oyuncu bu sezon başka bir takımda kayıtlı.';
      end if;

      -- Transfer talebi (not 37): haber seçimi ve talep kimliği kadro
      -- tetikleyicisine (roster_transfer_log) iletilir.
      if coalesce((a.payload ->> 'transfer')::boolean, false) then
        perform set_config('app.transfer_news',
          case when coalesce((a.payload ->> 'publish_news')::boolean, false)
               then 'true' else 'false' end, true);
        perform set_config('app.transfer_request', a.id::text, true);
      end if;

      if found then
        update public.season_team_players
        set team_id = a.team_id,
            is_active = true,
            jersey_number = coalesce(v_jersey, jersey_number)
        where id = v_current.id;
      else
        insert into public.season_team_players (
          season_id, team_id, player_id, jersey_number, is_active
        ) values (a.season_id, a.team_id, v_player, v_jersey, true);
      end if;
      perform set_config('app.transfer_news', '', true);
      perform set_config('app.transfer_request', '', true);

      -- Esameden (kimlikle) gelen talep: oyuncu o maçın esamesine de yazılır
      -- (maç başlamış ya da bitmiş olsa da; yedek olarak, listenin sonuna).
      if nullif(a.payload ->> 'match_id', '') is not null then
        insert into public.match_rosters (
          match_id, league_id, season_id, team_id, player_id, is_home,
          is_starting, jersey_number, list_order
        )
        select m.id, m.league_id, m.season_id, a.team_id, v_player,
               (m.home_team_id = a.team_id)::text, false,
               coalesce(v_jersey, (select stp.jersey_number
                                     from public.season_team_players stp
                                    where stp.season_id = a.season_id
                                      and stp.player_id = v_player
                                      and stp.is_active limit 1)),
               (select coalesce(max(mr.list_order) + 1, 0)
                  from public.match_rosters mr
                 where mr.match_id = m.id and mr.team_id = a.team_id)
          from public.matches m
         where m.id = (a.payload ->> 'match_id')::uuid
           and a.team_id in (m.home_team_id, m.away_team_id)
           and not exists (select 1 from public.match_rosters mr
                            where mr.match_id = m.id and mr.player_id = v_player);
      end if;

    elsif a.action_type = 'roster_remove' then
      update public.season_team_players
      set is_active = false
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player;
      if not found then
        raise exception 'Oyuncu bu takımın kadrosunda değil.';
      end if;

    elsif a.action_type = 'roster_carry' then
      perform public._roster_carry_apply(
        a.season_id, a.team_id,
        nullif(a.payload ->> 'source_season_id', '')::uuid,
        array(select jsonb_array_elements_text(coalesce(a.payload -> 'player_ids', '[]'::jsonb))::uuid),
        coalesce((a.payload ->> 'keep_numbers')::boolean, true));

    elsif a.action_type = 'jersey_change' then
      if v_jersey is not null and exists (
        select 1 from public.season_team_players
        where season_id = a.season_id and team_id = a.team_id
          and jersey_number = v_jersey and is_active
          and player_id <> v_player
      ) then
        raise exception 'Bu forma numarası takımda kullanılıyor.';
      end if;
      update public.season_team_players
      set jersey_number = v_jersey
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player
        and is_active;
      if not found then
        raise exception 'Oyuncu bu takımın aktif kadrosunda değil.';
      end if;
    end if;
    return v_player;
end;
$function$;
revoke all on function public._pending_action_apply(public.pending_actions) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.review_pending_action(p_action_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a         public.pending_actions;
  v_player  uuid;
  v_jersey  smallint;
  v_p       jsonb;
  v_current public.season_team_players;
begin
  select * into a from public.pending_actions
  where id = p_action_id
  for update;

  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  if not (public.owns_league(a.league_id)
          or public.owns_season_team(a.season_id, a.team_id)) then
    raise exception 'Bu talebi inceleme yetkiniz yok.';
  end if;
  if a.status <> 'pending' then
    raise exception 'Talep zaten sonuçlanmış (%).', a.status;
  end if;

  if p_approve then
    v_player := public._pending_action_apply(a);
  end if;

  update public.pending_actions
  set status = case when p_approve then 'approved' else 'rejected' end,
      review_note = p_note,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      payload = case
        when p_approve and a.action_type = 'roster_add' and v_player is not null
          then payload || jsonb_build_object('player_id', v_player)
        else payload
      end
  where id = a.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pending_action_text(a pending_actions)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case when a.action_type = 'roster_carry' then concat_ws(' · ',
    (select t.name from public.teams t where t.id = a.team_id),
    coalesce(a.payload ->> 'count', '?') || ' futbolcu kadro taşıma',
    nullif(a.payload ->> 'source_label', ''))
  else concat_ws(' · ',
    (select t.name from public.teams t where t.id = a.team_id),
    coalesce(
      (select nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), '')
         from public.players p
        where p.id = nullif(a.payload ->> 'player_id', '')::uuid),
      nullif(trim(coalesce(a.payload -> 'player' ->> 'name', '') || ' '
                  || coalesce(a.payload -> 'player' ->> 'surname', '')), ''),
      'Futbolcu'
    ),
    case a.action_type
      when 'roster_add' then
        case when coalesce((a.payload ->> 'transfer')::boolean, false)
          then coalesce((
            select t.name || public.tr_ek(t.name, 'den') || ' transfer'
              from public.season_team_players o
              join public.teams t on t.id = o.team_id
             where o.season_id = a.season_id
               and o.player_id = nullif(a.payload ->> 'player_id', '')::uuid
               and o.is_active and o.team_id <> a.team_id
             limit 1), 'transfer')
          else 'kadroya ekleme' end
      when 'roster_remove' then 'kadrodan çıkarma'
      when 'jersey_change' then 'forma numarası'
      else a.action_type
    end
  ) end
$function$;
