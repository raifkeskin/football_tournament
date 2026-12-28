-- Takım başına birden çok sorumlu (en çok 3): Ana Sorumlu + en çok 2 yardımcı.
--
-- * Ana Sorumlu bugünkü yapıda kalır (teams.manager_id / manager_name +
--   team_manager_contacts, takım başına tek satır). Eski uygulama sürümleri
--   yalnız Ana Sorumlu'yu görür ve değiştirir; davranışları aynı.
-- * Yardımcılar yeni tabloda: team_manager_assistants (telefon, ad, varsa
--   futbolcu kaydı). Yetkileri Ana Sorumlu ile aynı: sync_team_managers
--   hepsini team_managers'a yazar (manages_team, Takımım, esame...).
-- * Afiş / takım sayfası / kadro başlığı yalnız Ana Sorumlu'yu gösterir
--   (match_poster_managers Ana Sorumlu'yu öne alır).
-- * set_team_manager: Ana Sorumlu kaldırılınca en eski yardımcı Ana Sorumlu
--   olur; yardımcılardan biri Ana Sorumlu yapılırsa yardımcı listesinden düşer.
-- * Yeni RPC'ler (owns_team: admin / kurucu başkan / bölge sorumlusu):
--   team_manager_assistant_list, team_manager_add, team_manager_remove,
--   team_manager_make_primary.
--
-- Geri alma: supabase/rollback/20261228120000_team_assistant_managers_rollback.sql

create table if not exists public.team_manager_assistants (
  team_id uuid not null references public.teams(id) on delete cascade,
  phone_raw10 text not null check (phone_raw10 ~ '^5[0-9]{9}$'),
  full_name text not null check (length(trim(full_name)) between 2 and 80),
  player_id uuid references public.players(id) on delete set null,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  primary key (team_id, phone_raw10)
);
create index if not exists team_manager_assistants_phone_idx
  on public.team_manager_assistants (phone_raw10);
create index if not exists team_manager_assistants_player_idx
  on public.team_manager_assistants (player_id);

alter table public.team_manager_assistants enable row level security;
drop policy if exists team_manager_assistants_read on public.team_manager_assistants;
create policy team_manager_assistants_read on public.team_manager_assistants
  for select to authenticated using (public.owns_team(team_id));
revoke all on table public.team_manager_assistants from anon, authenticated;
grant select on table public.team_manager_assistants to authenticated;

-- Sorumlu yetkileri: Ana Sorumlu + yardımcılar → team_managers.
create or replace function public.sync_team_managers(p_team_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uids uuid[] := '{}';
  v_uid uuid;
  v_phone text;
  r record;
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
  if v_uid is not null then
    v_uids := v_uids || v_uid;
  end if;

  for r in
    select a.phone_raw10, p.auth_uid
    from public.team_manager_assistants a
    left join public.players p on p.id = a.player_id
    where a.team_id = p_team_id
  loop
    v_uid := coalesce(r.auth_uid, public.account_uid_for_phone(r.phone_raw10));
    if v_uid is not null then
      v_uids := v_uids || v_uid;
    end if;
  end loop;

  -- Sorumlu değiştiyse / kaldırıldıysa eski hesapların yetkisi düşer.
  delete from public.team_managers tm
  where tm.team_id = p_team_id
    and not (tm.user_id = any (v_uids));

  insert into public.team_managers (season_id, team_id, user_id)
  select st.season_id, p_team_id, u.uid
  from public.season_teams st
  cross join (select distinct unnest(v_uids) as uid) u
  where st.team_id = p_team_id
  on conflict do nothing;
end;
$function$;

-- Ana Sorumlu. Telefon boşsa Ana Sorumlu kalkar; yardımcı varsa en eskisi
-- Ana Sorumlu olur. Yardımcılardan biri Ana Sorumlu yapılırsa listeden düşer.
create or replace function public.set_team_manager(p_team_id uuid, p_phone text, p_full_name text default null::text)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(nullif(trim(coalesce(p_phone, '')), ''));
  v_pid uuid;
  v_name text;
  v_next public.team_manager_assistants;
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;

  if v_raw is null then
    select a.* into v_next from public.team_manager_assistants a
     where a.team_id = p_team_id
     order by a.created_at, a.phone_raw10
     limit 1;
    if found then
      delete from public.team_manager_assistants
       where team_id = p_team_id and phone_raw10 = v_next.phone_raw10;
      return public.set_team_manager(p_team_id, v_next.phone_raw10, v_next.full_name);
    end if;

    perform set_config('app.team_manager_rpc', '1', true);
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
  perform set_config('app.team_manager_rpc', '1', true);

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
  delete from public.team_manager_assistants
   where team_id = p_team_id and phone_raw10 = v_raw;
  perform public.sync_team_managers(p_team_id);
  perform set_config('app.team_manager_rpc', '', true);
  return v_name;
end;
$function$;

-- Telefon / kadro eşleşmesi (team_manager_assign'ın ilk yarısı): atama
-- yapmaz, sonucu döner. Yalnız diğer fonksiyonlar çağırır.
CREATE OR REPLACE FUNCTION public.team_manager_resolve(p_team_id uuid, p_phone text, p_full_name text DEFAULT NULL::text, p_player_id uuid DEFAULT NULL::uuid, p_confirm boolean DEFAULT false, p_skip_link boolean DEFAULT false)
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

  return jsonb_build_object(
    'status', 'ok',
    'raw', v_raw,
    'name', v_name,
    'player_id', v_pid,
    'player_name', case when v_pid is null then null
                        else trim(v_pl.name || ' ' || coalesce(v_pl.surname, '')) end);
end $function$;
revoke all on function public.team_manager_resolve(uuid, text, text, uuid, boolean, boolean) from public, anon, authenticated;

-- Ana Sorumlu atama (eski ve yeni uygulama); davranış aynı.
create or replace function public.team_manager_assign(p_team_id uuid, p_phone text, p_full_name text default null::text, p_player_id uuid default null::uuid, p_confirm boolean default false, p_skip_link boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v jsonb;
  v_name text;
begin
  v := public.team_manager_resolve(p_team_id, p_phone, p_full_name, p_player_id, p_confirm, p_skip_link);
  if v ->> 'status' = 'confirm' then
    return v;
  end if;
  v_name := public.set_team_manager(p_team_id, v ->> 'raw', coalesce(v ->> 'name', p_full_name));
  return jsonb_build_object(
    'status', 'ok',
    'name', v_name,
    'player_id', v -> 'player_id',
    'player_name', v -> 'player_name');
end $function$;

-- Yardımcı sorumlular (Ana Sorumlu hariç), eklenme sırasıyla.
create or replace function public.team_manager_assistant_list(p_team_id uuid)
returns table(phone_raw10 text, full_name text, player_id uuid, pending boolean)
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return query
  select a.phone_raw10, a.full_name, a.player_id,
         p.auth_uid is null and public.account_uid_for_phone(a.phone_raw10) is null
    from public.team_manager_assistants a
    left join public.players p on p.id = a.player_id
   where a.team_id = p_team_id
   order by a.created_at, a.phone_raw10;
end $function$;

-- Sorumlu ekle: Ana Sorumlu yoksa Ana Sorumlu olur, varsa yardımcı.
-- Takım başına en çok 3 sorumlu. Dönüş team_manager_assign ile aynı.
create or replace function public.team_manager_add(p_team_id uuid, p_phone text, p_full_name text default null::text, p_player_id uuid default null::uuid, p_confirm boolean default false, p_skip_link boolean default false)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v jsonb;
  v_raw text;
  v_pid uuid;
  v_name text;
  v_primary_phone text;
  v_primary_pid uuid;
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select c.phone_raw10 into v_primary_phone
    from public.team_manager_contacts c where c.team_id = p_team_id;
  select t.manager_id into v_primary_pid from public.teams t where t.id = p_team_id;
  if v_primary_phone is null and v_primary_pid is null then
    return public.team_manager_assign(p_team_id, p_phone, p_full_name, p_player_id, p_confirm, p_skip_link);
  end if;
  if (select count(*) from public.team_manager_assistants a where a.team_id = p_team_id) >= 2 then
    raise exception 'Bir takıma en çok 3 sorumlu eklenebilir.';
  end if;

  v := public.team_manager_resolve(p_team_id, p_phone, p_full_name, p_player_id, p_confirm, p_skip_link);
  if v ->> 'status' = 'confirm' then
    return v;
  end if;
  v_raw := v ->> 'raw';
  v_pid := nullif(v ->> 'player_id', '')::uuid;

  -- Kadro eşleşmesi yoksa telefonu bu numarada olan futbolcu.
  if v_pid is null then
    select p.id into v_pid from public.players p
     where public.phone_raw10(p.phone) = v_raw
     order by (p.auth_uid is null), p.id limit 1;
  end if;

  if v_raw = v_primary_phone
     or (v_pid is not null and v_pid = v_primary_pid)
     or exists (select 1 from public.team_manager_assistants a
                 where a.team_id = p_team_id
                   and (a.phone_raw10 = v_raw or a.player_id = v_pid)) then
    raise exception 'Bu kişi zaten bu takımın sorumlusu.';
  end if;

  select full_name into v_name from public.person_name_for_phone(v_raw);
  v_name := left(coalesce(v ->> 'name', v_name, nullif(trim(coalesce(p_full_name, '')), '')), 80);
  if v_name is null then
    raise exception 'Takım sorumlusunun ad soyadını girin.';
  end if;

  insert into public.team_manager_assistants (team_id, phone_raw10, full_name, player_id)
  values (p_team_id, v_raw, v_name, v_pid);
  perform public.sync_team_managers(p_team_id);
  return jsonb_build_object(
    'status', 'ok',
    'name', v_name,
    'player_id', v -> 'player_id',
    'player_name', v -> 'player_name');
end $function$;

-- Sorumlu çıkar. Ana Sorumlu çıkarılırsa en eski yardımcı Ana Sorumlu olur.
create or replace function public.team_manager_remove(p_team_id uuid, p_phone text)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  if exists (select 1 from public.team_manager_contacts c
              where c.team_id = p_team_id and c.phone_raw10 = v_raw) then
    perform public.set_team_manager(p_team_id, null, null);
    return;
  end if;
  delete from public.team_manager_assistants
   where team_id = p_team_id and phone_raw10 = v_raw;
  if not found then
    raise exception 'Sorumlu bulunamadı.';
  end if;
  perform public.sync_team_managers(p_team_id);
end $function$;

-- Yardımcıyı Ana Sorumlu yapar; eski Ana Sorumlu yardımcı olur.
create or replace function public.team_manager_make_primary(p_team_id uuid, p_phone text)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_a public.team_manager_assistants;
  v_old_phone text;
  v_old_name text;
  v_old_pid uuid;
  v_name text;
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  select a.* into v_a from public.team_manager_assistants a
   where a.team_id = p_team_id and a.phone_raw10 = v_raw;
  if not found then
    raise exception 'Sorumlu bulunamadı.';
  end if;
  select c.phone_raw10 into v_old_phone
    from public.team_manager_contacts c where c.team_id = p_team_id;
  select t.manager_name, t.manager_id into v_old_name, v_old_pid
    from public.teams t where t.id = p_team_id;

  delete from public.team_manager_assistants
   where team_id = p_team_id and phone_raw10 = v_raw;
  v_name := public.set_team_manager(p_team_id, v_a.phone_raw10, v_a.full_name);

  if v_old_phone is not null and v_old_phone <> v_raw then
    insert into public.team_manager_assistants (team_id, phone_raw10, full_name, player_id)
    values (p_team_id, v_old_phone,
            left(coalesce(nullif(trim(v_old_name), ''),
                          (select full_name from public.person_name_for_phone(v_old_phone)),
                          'Takım Sorumlusu'), 80),
            v_old_pid)
    on conflict do nothing;
    perform public.sync_team_managers(p_team_id);
  end if;
  return v_name;
end $function$;

revoke all on function public.team_manager_assistant_list(uuid) from public, anon;
grant execute on function public.team_manager_assistant_list(uuid) to authenticated;
revoke all on function public.team_manager_add(uuid, text, text, uuid, boolean, boolean) from public, anon;
grant execute on function public.team_manager_add(uuid, text, text, uuid, boolean, boolean) to authenticated;
revoke all on function public.team_manager_remove(uuid, text) from public, anon;
grant execute on function public.team_manager_remove(uuid, text) to authenticated;
revoke all on function public.team_manager_make_primary(uuid, text) from public, anon;
grant execute on function public.team_manager_make_primary(uuid, text) to authenticated;

-- Futbolcu hesabı bağlanınca yardımcı olduğu takımların yetkisi de güncellenir.
create or replace function public.trg_players_manager_sync()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  r record;
begin
  for r in
    select id from public.teams where manager_id = new.id
    union
    select team_id from public.team_manager_assistants where player_id = new.id
  loop
    perform public.sync_team_managers(r.id);
  end loop;
  return new;
end;
$function$;

-- Kayıt: yardımcı sorumlu telefonu da davetli sayılır.
create or replace function public.staff_invited(p_raw10 text)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (select 1 from public.league_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.region_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.team_manager_contacts where phone_raw10 = p_raw10)
      or exists (select 1 from public.team_manager_assistants where phone_raw10 = p_raw10)
$function$;

-- Afişte takım başına tek sorumlu: Ana Sorumlu önde.
create or replace function public.match_poster_managers(p_season_id uuid, p_team_ids uuid[])
returns table(team_id uuid, name text, photo_url text)
language sql
stable
security definer
set search_path to 'public'
as $function$
  select distinct on (tm.team_id)
    tm.team_id,
    trim(concat_ws(' ', p.name, p.surname))::text,
    nullif(trim(p.photo_url), '')
  from public.team_managers tm
  join public.players p on p.auth_uid = tm.user_id
  left join public.teams t on t.id = tm.team_id
  left join public.players pm on pm.id = t.manager_id
  left join public.team_manager_contacts c on c.team_id = tm.team_id
  where tm.season_id = p_season_id
    and tm.team_id = any (p_team_ids)
  order by tm.team_id,
    (tm.user_id is distinct from
       coalesce(pm.auth_uid, public.account_uid_for_phone(c.phone_raw10))),
    (nullif(trim(p.photo_url), '') is null),
    tm.created_at;
$function$;

-- Yardımcı sorumlu adları: kayıt talebinde ve telefon sorgusunda.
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
      union all
      select a.full_name, a.created_at from public.team_manager_assistants a
       where a.phone_raw10 = v_raw
    ) i
    where nullif(trim(full_name), '') is not null
    order by created_at limit 1;
  end if;

  if v_name is null and v_uid is null then
    return null;
  end if;
  return jsonb_build_object('name', v_name, 'has_account', v_uid is not null);
end;
$function$;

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
       select 1 from public.team_manager_assistants a where a.phone_raw10 = v_raw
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
      select a.full_name, a.created_at from public.team_manager_assistants a
      where a.phone_raw10 = v_raw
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
$function$;

-- Hesap açılınca yardımcı olduğu takımlara da bağlanır.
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
  for r in
    select a.team_id, a.full_name from public.team_manager_assistants a
    where a.phone_raw10 = v_raw
  loop
    perform public.sync_team_managers(r.team_id);
    v_name := coalesce(v_name, r.full_name);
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
$function$;
