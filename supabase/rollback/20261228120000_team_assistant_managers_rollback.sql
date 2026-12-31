-- Geri alma: 20261228120000_team_assistant_managers (çoklu takım sorumlusu).
-- Yardımcı sorumlular silinir; Ana Sorumlular olduğu gibi kalır.
begin;
drop function if exists public.team_manager_assistant_list(uuid);
drop function if exists public.team_manager_add(uuid, text, text, uuid, boolean, boolean);
drop function if exists public.team_manager_remove(uuid, text);
drop function if exists public.team_manager_make_primary(uuid, text);

CREATE OR REPLACE FUNCTION public.team_manager_assign(p_team_id uuid, p_phone text, p_full_name text DEFAULT NULL::text, p_player_id uuid DEFAULT NULL::uuid, p_confirm boolean DEFAULT false, p_skip_link boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(nullif(trim(coalesce(p_phone, '')), ''));
  v_pid uuid;
  v_cnt int;
  v_pl public.players;
  v_old text;
  v_locked boolean;
  v_other text;
  v_uid uuid;
  v_name text;
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  -- Kadrodan seçilen futbolcunun kayıtlı numarası (uygulama numarayı görmez).
  if v_raw is null and p_player_id is not null then
    select public.phone_raw10(p.phone) into v_raw from public.players p
     where p.id = p_player_id;
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    raise exception 'Geçerli bir cep telefonu girin (5XX XXX XX XX).';
  end if;

  if p_player_id is not null then
    if not exists (select 1 from public.season_team_players s
                    where s.team_id = p_team_id and s.player_id = p_player_id) then
      raise exception 'Seçilen futbolcu bu takımın kadrosunda değil.';
    end if;
    v_pid := p_player_id;
  elsif not p_skip_link and nullif(trim(coalesce(p_full_name, '')), '') is not null then
    select count(*), min(p.id::text)::uuid into v_cnt, v_pid
      from public.players p
     where p.id in (select s.player_id from public.season_team_players s
                     where s.team_id = p_team_id)
       and public.person_name_key(p.name || ' ' || coalesce(p.surname, ''))
           = public.person_name_key(p_full_name);
    if v_cnt <> 1 then v_pid := null; end if;
  end if;

  if v_pid is not null then
    select * into v_pl from public.players where id = v_pid;
    v_old := public.phone_raw10(v_pl.phone);
    v_locked := v_pl.auth_uid is not null
      or exists (select 1 from public.player_verifications v where v.player_id = v_pid);
    if v_old is not null and v_old <> v_raw then
      if not p_confirm then
        return jsonb_build_object(
          'status', 'confirm',
          'player_id', v_pid,
          'player_name', trim(v_pl.name || ' ' || coalesce(v_pl.surname, '')),
          'phone_tail', right(v_old, 2));
      end if;
      if v_locked then
        raise exception 'Bu futbolcunun numarası doğrulanmış, değiştirilemez. Sorumluyu futbolcunun kayıtlı numarasıyla ekleyin.';
      end if;
    end if;
    -- Aynı numara iki kişide olmaz.
    select trim(p.name || ' ' || coalesce(p.surname, '')) into v_other
      from public.players p
     where p.id <> v_pid and public.phone_raw10(p.phone) = v_raw
     limit 1;
    if v_other is not null then
      raise exception 'Bu numara başka bir futbolcuda kayıtlı (%).', v_other;
    end if;
    if v_old is distinct from v_raw then
      update public.players set phone = v_raw where id = v_pid;
    end if;
    -- Hesap varsa (telefon ya da giriş adresi numarası) ve başka kayda
    -- bağlı değilse futbolcu kaydına bağlanır.
    if v_pl.auth_uid is null then
      select u.id into v_uid
        from auth.users u
       where coalesce(public.phone_raw10(u.phone), split_part(u.email, '@', 1)) = v_raw
         and not exists (select 1 from public.players p where p.auth_uid = u.id)
       limit 1;
      if v_uid is not null then
        update public.players set auth_uid = v_uid where id = v_pid and auth_uid is null;
      end if;
    end if;
    v_name := trim(v_pl.name || ' ' || coalesce(v_pl.surname, ''));
  end if;

  v_name := public.set_team_manager(p_team_id, v_raw, coalesce(v_name, p_full_name));
  return jsonb_build_object(
    'status', 'ok',
    'name', v_name,
    'player_id', v_pid,
    'player_name', case when v_pid is null then null
                        else trim(v_pl.name || ' ' || coalesce(v_pl.surname, '')) end);
end $function$

;

CREATE OR REPLACE FUNCTION public.set_team_manager(p_team_id uuid, p_phone text, p_full_name text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(nullif(trim(coalesce(p_phone, '')), ''));
  v_pid uuid;
  v_name text;
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  perform set_config('app.team_manager_rpc', '1', true);

  if v_raw is null then
    delete from public.team_manager_contacts where team_id = p_team_id;
    update public.teams set manager_id = null, manager_name = null
    where id = p_team_id;
    perform public.sync_team_managers(p_team_id);
    perform set_config('app.team_manager_rpc', '', true);
    return null;
  end if;

  if v_raw !~ '^5[0-9]{9}$' then
    raise exception 'Geçerli bir cep telefonu girin (5XX XXX XX XX).';
  end if;

  -- Mevcut futbolcu bu telefondaysa korunur (aynı telefonda birden çok
  -- kayıt olabilir); değilse telefonla eşleşen futbolcu aranır.
  select t.manager_id into v_pid
  from public.teams t
  join public.players p on p.id = t.manager_id
  where t.id = p_team_id and public.phone_raw10(p.phone) = v_raw;
  if v_pid is null then
    select p.id into v_pid from public.players p
    where public.phone_raw10(p.phone) = v_raw
    order by (p.auth_uid is null), p.id limit 1;
  end if;

  select full_name into v_name from public.person_name_for_phone(v_raw);
  v_name := left(coalesce(v_name, nullif(trim(coalesce(p_full_name, '')), '')), 80);
  if v_name is null then
    raise exception 'Takım sorumlusunun ad soyadını girin.';
  end if;

  insert into public.team_manager_contacts (team_id, phone_raw10)
  values (p_team_id, v_raw)
  on conflict (team_id) do update set phone_raw10 = excluded.phone_raw10, updated_at = now();
  update public.teams set manager_id = v_pid, manager_name = v_name
  where id = p_team_id;
  perform public.sync_team_managers(p_team_id);
  perform set_config('app.team_manager_rpc', '', true);
  return v_name;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.trg_players_manager_sync()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r record;
begin
  for r in select id from public.teams where manager_id = new.id loop
    perform public.sync_team_managers(r.id);
  end loop;
  return new;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.staff_invited(p_raw10 text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (select 1 from public.league_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.region_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.team_manager_contacts where phone_raw10 = p_raw10)
$function$

;

CREATE OR REPLACE FUNCTION public.match_poster_managers(p_season_id uuid, p_team_ids uuid[])
 RETURNS TABLE(team_id uuid, name text, photo_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select distinct on (tm.team_id)
    tm.team_id,
    trim(concat_ws(' ', p.name, p.surname))::text,
    nullif(trim(p.photo_url), '')
  from public.team_managers tm
  join public.players p on p.auth_uid = tm.user_id
  where tm.season_id = p_season_id
    and tm.team_id = any (p_team_ids)
  order by tm.team_id,
    (nullif(trim(p.photo_url), '') is null),
    tm.created_at;
$function$

;

CREATE OR REPLACE FUNCTION public.person_name_by_phone(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_uid uuid;
  v_name text;
begin
  if not (public.is_admin() or public.is_any_league_owner()) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return null;
  end if;

  select id into v_uid from auth.users
   where email = v_raw || '@masterclass.com';

  -- Hesaba bağlı futbolcu profili, hesap adı, numarası kayıtlı futbolcu,
  -- sonra davet / takım sorumlusu kayıtları.
  select nullif(trim(concat_ws(' ', p.name, p.surname)), '') into v_name
    from public.players p
   where v_uid is not null and p.auth_uid = v_uid
   limit 1;
  if v_name is null and v_uid is not null then
    select nullif(trim(u.raw_user_meta_data ->> 'name'), '') into v_name
      from auth.users u where u.id = v_uid;
  end if;
  if v_name is null then
    select nullif(trim(concat_ws(' ', p.name, p.surname)), '') into v_name
      from public.players p
     where public.phone_raw10(p.phone) = v_raw
     order by p.created_at
     limit 1;
  end if;
  if v_name is null then
    select nullif(trim(full_name), '') into v_name from (
      select full_name, created_at from public.league_owner_invites
       where phone_raw10 = v_raw
      union all
      select full_name, created_at from public.region_owner_invites
       where phone_raw10 = v_raw
      union all
      select t.manager_name, c.updated_at from public.team_manager_contacts c
        join public.teams t on t.id = c.team_id
       where c.phone_raw10 = v_raw
    ) i
    where nullif(trim(full_name), '') is not null
    order by created_at limit 1;
  end if;

  if v_name is null and v_uid is null then
    return null;
  end if;
  return jsonb_build_object('name', v_name, 'has_account', v_uid is not null);
end;
$function$

;

CREATE OR REPLACE FUNCTION public.request_account_password(p_phone text, p_full_name text DEFAULT NULL::text, p_reset boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_name text := nullif(trim(coalesce(p_full_name, '')), '');
  v_has_account boolean;
  v_kind text;
begin
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;

  select exists (
    select 1 from auth.users where email = v_raw || '@masterclass.com'
  ) into v_has_account;

  if p_reset and not v_has_account and not exists (
    select 1 from public.players p where public.phone_raw10(p.phone) = v_raw
  ) then
    return 'not_registered';
  end if;

  if not v_has_account
     and not exists (
       select 1 from public.players p where public.phone_raw10(p.phone) = v_raw
     )
     and not exists (
       select 1 from public.league_owner_invites i where i.phone_raw10 = v_raw
     )
     and not exists (
       select 1 from public.region_owner_invites i where i.phone_raw10 = v_raw
     )
     and not exists (
       select 1 from public.team_manager_contacts c where c.phone_raw10 = v_raw
     )
     and not exists (
       select 1 from public.referee_contacts c where c.phone_raw10 = v_raw
     ) then
    return 'unknown_phone';
  end if;

  -- Davetli sahibin / sorumlunun / hakemin adı talepte görünsün.
  if v_name is null then
    select full_name into v_name from (
      select full_name, created_at from public.league_owner_invites
      where phone_raw10 = v_raw
      union all
      select full_name, created_at from public.region_owner_invites
      where phone_raw10 = v_raw
      union all
      select t.manager_name, c.updated_at from public.team_manager_contacts c
      join public.teams t on t.id = c.team_id
      where c.phone_raw10 = v_raw
      union all
      select r.name, r.created_at from public.referee_contacts c
      join public.referees r on r.id = c.referee_id
      where c.phone_raw10 = v_raw
    ) i order by created_at limit 1;
  end if;

  v_kind := case when v_has_account then 'reset' else 'register' end;

  update public.account_requests
  set kind = v_kind,
      full_name = coalesce(v_name, full_name)
  where phone_raw10 = v_raw and status = 'pending';
  if found then
    return 'already_pending';
  end if;

  insert into public.account_requests (phone_raw10, kind, full_name)
  values (v_raw, v_kind, left(v_name, 80));

  return case when v_has_account then 'reset_requested' else 'requested' end;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.on_auth_user_created_link_team_manager()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := split_part(coalesce(new.email, ''), '@', 1);
  v_name text;
  r record;
begin
  if v_raw !~ '^5[0-9]{9}$' then
    return new;
  end if;
  for r in
    select t.id, t.manager_name from public.team_manager_contacts c
    join public.teams t on t.id = c.team_id
    where c.phone_raw10 = v_raw
  loop
    perform public.sync_team_managers(r.id);
    v_name := coalesce(v_name, r.manager_name);
  end loop;
  if v_name is not null then
    insert into public.app_users (phone, name, auth_uid, role)
    values (v_raw, v_name, new.id::text, 'player')
    on conflict (phone) do update
      set auth_uid = excluded.auth_uid,
          name = coalesce(public.app_users.name, excluded.name);
  end if;
  return new;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.sync_team_managers(p_team_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid;
  v_phone text;
begin
  select p.auth_uid into v_uid
  from public.teams t
  join public.players p on p.id = t.manager_id
  where t.id = p_team_id;

  if v_uid is null then
    select c.phone_raw10 into v_phone
    from public.team_manager_contacts c where c.team_id = p_team_id;
    if v_phone is not null then
      v_uid := public.account_uid_for_phone(v_phone);
    end if;
  end if;

  -- Sorumlu değiştiyse / kaldırıldıysa eski hesapların yetkisi düşer.
  delete from public.team_managers tm
  where tm.team_id = p_team_id
    and (v_uid is null or tm.user_id <> v_uid);

  if v_uid is not null then
    insert into public.team_managers (season_id, team_id, user_id)
    select st.season_id, p_team_id, v_uid
    from public.season_teams st
    where st.team_id = p_team_id
    on conflict do nothing;
  end if;
end;
$function$

;

drop function if exists public.team_manager_resolve(uuid, text, text, uuid, boolean, boolean);
drop table if exists public.team_manager_assistants;
-- Yetkileri Ana Sorumlu'ya göre yeniden kur.
select public.sync_team_managers(id) from public.teams;
commit;
