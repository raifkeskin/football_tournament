-- Takım sorumlusu atarken kadrodaki futbolcu kaydıyla bağlantı.
--
-- * team_manager_roster(team): takımın kadrosundaki futbolcular (ad, telefon
--   var mı, son iki hane, numara kilitli mi). Telefonun kendisi dönmez.
-- * team_manager_assign(team, phone, name, player, confirm, skip_link):
--   - player verilirse (Kadrodan Seç) o kayıt (telefon boşsa kaydınki); verilmezse kadroda ad soyadı
--     birebir aynı TEK kayıt aday olur.
--   - Kaydın telefonu yoksa / aynıysa: bağlanır (numara kayda yazılır).
--   - Farklıysa: confirm=false → {status:'confirm'} (uygulama "Bu kişi mi?"
--     sorar); confirm=true → numara değişir. Hesaba bağlı ya da kimliği
--     onaylı kaydın numarası değişmez (hata).
--   - skip_link=true: aday aranmaz (kullanıcı "Hayır" dedi).
--   - Numara başka bir futbolcuda kayıtlıysa yazılmaz (aynı numara iki kişide
--     olmaz).
--   - Sonra set_team_manager ile sorumlu atanır.
-- Eski uygulama set_team_manager'ı kullanmaya devam eder (değişmedi).
--
-- Geri alma: supabase/rollback/20261212200000_team_manager_roster_link_rollback.sql

create or replace function public.person_name_key(p text)
returns text
language sql
immutable
set search_path to ''
as $$
  select regexp_replace(
    translate(lower(replace(replace(coalesce(p, ''), 'I', 'ı'), 'İ', 'i')),
              'çğıöşüâîû', 'cgiosuaiu'),
    '[^a-z0-9]', '', 'g')
$$;

create or replace function public.team_manager_roster(p_team_id uuid)
returns table (
  player_id uuid,
  full_name text,
  has_phone boolean,
  phone_tail text,
  locked boolean
)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.owns_team(p_team_id) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return query
  select p.id,
         trim(p.name || ' ' || coalesce(p.surname, '')),
         public.phone_raw10(p.phone) is not null,
         right(public.phone_raw10(p.phone), 2),
         p.auth_uid is not null
           or exists (select 1 from public.player_verifications v where v.player_id = p.id)
    from public.players p
   where p.id in (select s.player_id from public.season_team_players s
                   where s.team_id = p_team_id)
   order by 2;
end $$;
revoke all on function public.team_manager_roster(uuid) from public, anon;
grant execute on function public.team_manager_roster(uuid) to authenticated;

create or replace function public.team_manager_assign(
  p_team_id uuid,
  p_phone text,
  p_full_name text default null,
  p_player_id uuid default null,
  p_confirm boolean default false,
  p_skip_link boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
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
end $$;
revoke all on function public.team_manager_assign(uuid, text, text, uuid, boolean, boolean) from public, anon;
grant execute on function public.team_manager_assign(uuid, text, text, uuid, boolean, boolean) to authenticated;

notify pgrst, 'reload schema';
