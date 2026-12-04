-- Takım daveti (2026-12-04): takım sorumlusu uygulamada olmayan bir oyuncuyu
-- telefon numarasıyla kadrosuna davet eder; kişi uygulamadan futbolcu olarak
-- kaydolunca (ya da numara zaten bir oyuncudaysa hemen) kadroya katılır.
--
-- Kurallar (kullanıcı kararları):
-- * Sezon başlamadıysa kadroya doğrudan eklenir (takım sorumlusunun daveti
--   onay sayılır); kurucu başkan ve bölge sorumlusuna bilgi bildirimi gider.
-- * Sezon başladıysa kadro talebi (pending_actions roster_add) açılır; kurucu
--   başkan / bölge sorumlusu onaylar. Onayda transfer dönemi kuralı aynen
--   geçerli (guard_roster_add_window, onaylayanın yetkisiyle).
-- * Davet numaraya bağlı, tek kullanımlık, 7 gün geçerli, geri çekilebilir.
-- * Eşleşme sürümden bağımsız: uygulama accept_team_invites() çağırır; ayrıca
--   2 dakikada bir process_team_invites() (cron) kayıtlı numaraları işler.
--
-- Yalnız ekleme; tek değişen mevcut fonksiyon guard_roster_add_window
-- (davet talebi için yerel bayrak). Geri alma:
-- supabase/manual/rollback_20261204400000_team_invites.sql

create table if not exists public.team_invites (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  league_id uuid not null references public.leagues(id) on delete cascade,
  season_id uuid not null references public.seasons(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  phone text not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  -- pending | joined | awaiting | blocked | revoked | expired
  status text not null default 'pending',
  player_id uuid references public.players(id) on delete set null,
  pending_action_id uuid,
  note text,
  resolved_at timestamptz,
  constraint team_invites_phone_chk check (phone ~ '^5[0-9]{9}$'),
  constraint team_invites_status_chk check (
    status in ('pending', 'joined', 'awaiting', 'blocked', 'revoked', 'expired'))
);

create index if not exists team_invites_phone_pending_idx
  on public.team_invites (phone) where status = 'pending';
create index if not exists team_invites_team_idx
  on public.team_invites (season_id, team_id, created_at desc);

alter table public.team_invites enable row level security;

drop policy if exists team_invites_read on public.team_invites;
create policy team_invites_read on public.team_invites
  for select to authenticated
  using (
    created_by = auth.uid()
    or public.manages_team(season_id, team_id)
    or public.owns_season_team(season_id, team_id)
    or public.owns_league(league_id)
  );

revoke all on public.team_invites from anon;
grant select on public.team_invites to authenticated;

-- Kadro eklemesini yalnız transfer dönemiyle sınırlayan kural davet talebini
-- (sezon başladıysa onaya giden istek) engellemesin: işlem içinde yerel
-- bayrak app.team_invite = 'on' iken pending_actions eklemesi serbest.
-- Onayda kadro eklemesi yine bu kuralla denetlenir.
create or replace function public.guard_roster_add_window()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_player uuid;
  v_new_position text;
  v_gk boolean;
begin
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

-- Kurucu başkan(lar) ve takımın bölge sorumluları (bilgi bildirimi için).
create or replace function public.team_invite_staff(p_season_id uuid, p_team_id uuid)
 returns uuid[]
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select coalesce(array_agg(distinct uid), '{}')
    from (
      select lo.user_id as uid
        from public.league_owners lo
        join public.seasons s on s.league_id = lo.league_id
       where s.id = p_season_id
      union
      select ro.user_id
        from public.season_teams st
        join public.groups g on g.id = st.group_id
        join public.region_owners ro on ro.region_id = g.region_id
       where st.season_id = p_season_id and st.team_id = p_team_id
    ) x
   where uid is not null
$function$;

-- Daveti verilen oyuncuyla sonuçlandırır (tek yer: oluşturma, kabul, cron).
-- Dönüş: joined | awaiting | blocked | already.
create or replace function public.team_invite_resolve(p_invite_id uuid, p_player_id uuid)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  inv public.team_invites;
  v_cur public.season_team_players;
  v_started boolean;
  v_team text;
  v_player text;
  v_pa uuid;
  v_result text;
  v_staff uuid[];
begin
  select * into inv from public.team_invites where id = p_invite_id for update;
  if not found or inv.status <> 'pending' then
    return coalesce(inv.status, 'missing');
  end if;

  select t.name into v_team from public.teams t where t.id = inv.team_id;
  select trim(concat_ws(' ', p.name, p.surname)) into v_player
    from public.players p where p.id = p_player_id;

  select * into v_cur from public.season_team_players
   where season_id = inv.season_id and player_id = p_player_id;

  if found and v_cur.is_active and v_cur.team_id = inv.team_id then
    v_result := 'already';
  elsif found and v_cur.is_active then
    v_result := 'blocked';
  else
    select s.start_date is not null
           and (now() at time zone 'Europe/Istanbul')::date >= s.start_date
      into v_started
      from public.seasons s where s.id = inv.season_id;

    if not coalesce(v_started, false) then
      if v_cur.id is not null then
        update public.season_team_players
           set team_id = inv.team_id, is_active = true
         where id = v_cur.id;
      else
        insert into public.season_team_players (season_id, team_id, player_id, is_active)
        values (inv.season_id, inv.team_id, p_player_id, true);
      end if;
      v_result := 'joined';
    else
      -- Açık talebi varsa yenisi açılmaz (tek açık talep kuralı).
      select pa.id into v_pa from public.pending_actions pa
       where pa.status = 'pending' and pa.action_type = 'roster_add'
         and pa.season_id = inv.season_id
         and pa.payload ->> 'player_id' = p_player_id::text
       limit 1;
      if v_pa is null then
        perform set_config('app.team_invite', 'on', true);
        insert into public.pending_actions (action_type, season_id, team_id, payload)
        values ('roster_add', inv.season_id, inv.team_id,
                jsonb_build_object('player_id', p_player_id,
                                   'invite_id', inv.id,
                                   'source', 'invite'))
        returning id into v_pa;
        perform set_config('app.team_invite', '', true);
      end if;
      v_result := 'awaiting';
    end if;
  end if;

  update public.team_invites
     set status = case v_result when 'already' then 'joined' else v_result end,
         player_id = p_player_id,
         pending_action_id = v_pa,
         note = case v_result
                  when 'blocked' then 'Oyuncu bu sezon başka bir takımda kayıtlı.'
                  else null end,
         resolved_at = now()
   where id = inv.id;

  -- Bildirimler (hata akışı bozmasın).
  begin
    if v_result = 'joined' then
      v_staff := public.team_invite_staff(inv.season_id, inv.team_id);
      perform public.push_send(
        v_staff,
        'Kadroya yeni oyuncu',
        coalesce(v_player, 'Bir oyuncu') || ', ' || coalesce(v_team, 'takım')
          || ' kadrosuna davetle katıldı.',
        '/', 'teaminv-' || inv.id);
      perform public.push_send(
        array[inv.created_by],
        'Davetin kabul edildi',
        coalesce(v_player, 'Oyuncu') || ' ' || coalesce(v_team, 'takımın')
          || ' kadrosuna eklendi.',
        '/', 'teaminv-' || inv.id);
    elsif v_result = 'awaiting' then
      perform public.push_send(
        array[inv.created_by],
        'Davet onay bekliyor',
        coalesce(v_player, 'Oyuncu') || ' kaydoldu; lig başladığı için kadroya '
          || 'ekleme turnuva sorumlusunun onayını bekliyor.',
        '/', 'teaminv-' || inv.id);
    elsif v_result = 'blocked' then
      perform public.push_send(
        array[inv.created_by],
        'Davet tamamlanamadı',
        coalesce(v_player, 'Oyuncu') || ' bu sezon başka bir takımda kayıtlı.',
        '/', 'teaminv-' || inv.id);
    end if;
  exception when others then
    raise warning 'team_invite_resolve push: %', sqlerrm;
  end;

  return v_result;
end;
$function$;

-- Takım sorumlusu (ya da kurucu / bölge sorumlusu / admin) davet oluşturur.
-- Numara zaten bir oyuncudaysa davet hemen sonuçlanır.
create or replace function public.create_team_invite(
  p_season_id uuid, p_team_id uuid, p_phone text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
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

create or replace function public.revoke_team_invite(p_id uuid)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  inv public.team_invites;
begin
  select * into inv from public.team_invites where id = p_id for update;
  if not found then
    raise exception 'Davet bulunamadı.';
  end if;
  if not (inv.created_by = auth.uid()
          or public.manages_team(inv.season_id, inv.team_id)
          or public.owns_season_team(inv.season_id, inv.team_id)
          or public.is_admin()) then
    raise exception 'Bu daveti geri çekme yetkiniz yok.';
  end if;
  if inv.status <> 'pending' then
    raise exception 'Davet zaten sonuçlanmış.';
  end if;
  update public.team_invites
     set status = 'revoked', resolved_at = now()
   where id = p_id;
end;
$function$;

-- Takımın davetleri (davet penceresindeki liste): en yeni 30.
create or replace function public.team_invites_list(p_season_id uuid, p_team_id uuid)
 returns table (
   id uuid, code text, phone text, status text, created_at timestamptz,
   expires_at timestamptz, player_name text, note text)
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select i.id, i.code, i.phone,
         case when i.status = 'pending' and i.expires_at <= now()
              then 'expired' else i.status end,
         i.created_at, i.expires_at,
         nullif(trim(concat_ws(' ', p.name, p.surname)), ''),
         i.note
    from public.team_invites i
    left join public.players p on p.id = i.player_id
   where i.season_id = p_season_id and i.team_id = p_team_id
     and (public.manages_team(p_season_id, p_team_id)
          or public.owns_season_team(p_season_id, p_team_id)
          or public.is_admin())
   order by i.created_at desc
   limit 30
$function$;

-- Davet bilgisi (davet sayfası ve kayıt ekranındaki bant): numara dönmez.
create or replace function public.team_invite_info(p_code text)
 returns jsonb
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select jsonb_build_object(
           'team_name', t.name,
           'team_logo', t.logo_url,
           'league_name', l.name,
           'league_logo', l.logo_url,
           'season_name', s.name,
           'season_subtitle', s.subtitle,
           'status', case when i.status = 'pending' and i.expires_at <= now()
                          then 'expired' else i.status end)
    from public.team_invites i
    join public.teams t on t.id = i.team_id
    join public.seasons s on s.id = i.season_id
    join public.leagues l on l.id = i.league_id
   where i.code = upper(trim(p_code))
$function$;

-- Giriş yapmış futbolcu: numarasına açık davetler sonuçlanır (kayıttan hemen
-- sonra ya da davet linkine dokununca). Dönüş: her davet için sonuç.
create or replace function public.accept_team_invites()
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_player uuid;
  v_phone text;
  r record;
  v_out jsonb := '[]'::jsonb;
  v_res text;
begin
  if auth.uid() is null then
    return v_out;
  end if;
  select p.id, public.phone_raw10(p.phone) into v_player, v_phone
    from public.players p where p.auth_uid = auth.uid()
   limit 1;
  if v_player is null or v_phone is null then
    return v_out;
  end if;
  for r in
    select i.id, t.name as team_name, t.logo_url as team_logo,
           s.name as season_name, s.subtitle as season_subtitle
      from public.team_invites i
      join public.teams t on t.id = i.team_id
      join public.seasons s on s.id = i.season_id
     where i.phone = v_phone and i.status = 'pending' and i.expires_at > now()
     order by i.created_at
  loop
    v_res := public.team_invite_resolve(r.id, v_player);
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'result', v_res,
      'team_name', r.team_name,
      'team_logo', r.team_logo,
      'season_name', r.season_name,
      'season_subtitle', r.season_subtitle));
  end loop;
  return v_out;
end;
$function$;

-- Zamanlanmış: kayıtlı numaralara açık davetleri sonuçlandırır (eski
-- sürümle kaydolanlar dahil); süresi dolanları kapatır.
create or replace function public.process_team_invites()
 returns integer
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r record;
  n integer := 0;
begin
  update public.team_invites
     set status = 'expired', resolved_at = now()
   where status = 'pending' and expires_at <= now();

  for r in
    select distinct on (i.id) i.id, p.id as player_id, p.auth_uid
      from public.team_invites i
      join public.players p on public.phone_raw10(p.phone) = i.phone
     where i.status = 'pending' and i.expires_at > now()
       and p.auth_uid is not null
     order by i.id, p.created_at desc nulls last
  loop
    begin
      -- Oyuncunun kendi kabulü gibi işlenir: talep sahibi oyuncu olur (onay
      -- sonucu bildirimi ona gider), kadro kuralları onun yetkisiyle çalışır.
      perform set_config('request.jwt.claims',
        jsonb_build_object('sub', r.auth_uid, 'role', 'authenticated')::text,
        true);
      perform public.team_invite_resolve(r.id, r.player_id);
      n := n + 1;
    exception when others then
      raise warning 'process_team_invites %: %', r.id, sqlerrm;
    end;
    perform set_config('request.jwt.claims', '', true);
  end loop;
  return n;
end;
$function$;


-- Onaya giden davet talebi sonuçlanınca davet de güncellenir.
create or replace function public.team_invite_sync_action()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if new.status is distinct from old.status
     and old.status = 'pending'
     and new.payload ? 'invite_id' then
    update public.team_invites
       set status = case new.status when 'approved' then 'joined'
                                    else 'blocked' end,
           note = case when new.status = 'approved' then null
                       else coalesce(nullif(trim(new.review_note), ''),
                                     'Kadro talebi reddedildi.') end,
           resolved_at = now()
     where id = nullif(new.payload ->> 'invite_id', '')::uuid
       and status = 'awaiting';
  end if;
  return new;
exception when others then
  raise warning 'team_invite_sync_action: %', sqlerrm;
  return new;
end;
$function$;

drop trigger if exists team_invite_sync_action on public.pending_actions;
create trigger team_invite_sync_action
  after update on public.pending_actions
  for each row execute function public.team_invite_sync_action();

revoke all on function public.team_invite_staff(uuid, uuid) from public, anon, authenticated;
revoke all on function public.team_invite_resolve(uuid, uuid) from public, anon, authenticated;
revoke all on function public.process_team_invites() from public, anon, authenticated;
revoke all on function public.team_invite_sync_action() from public, anon, authenticated;
revoke all on function public.create_team_invite(uuid, uuid, text) from public, anon;
revoke all on function public.revoke_team_invite(uuid) from public, anon;
revoke all on function public.team_invites_list(uuid, uuid) from public, anon;
revoke all on function public.accept_team_invites() from public, anon;
grant execute on function public.create_team_invite(uuid, uuid, text) to authenticated;
grant execute on function public.revoke_team_invite(uuid) to authenticated;
grant execute on function public.team_invites_list(uuid, uuid) to authenticated;
grant execute on function public.accept_team_invites() to authenticated;
grant execute on function public.team_invite_info(text) to anon, authenticated;

select cron.unschedule('team-invites')
 where exists (select 1 from cron.job where jobname = 'team-invites');
select cron.schedule('team-invites', '*/2 * * * *',
  $$select public.process_team_invites()$$);
