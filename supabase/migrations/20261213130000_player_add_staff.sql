-- Menüden "Futbolcu Ekle" (2026-12-13): kurucu başkan ve bölge sorumlusu
-- elle futbolcu ekleme genel anahtarı (manual_player_create_enabled) kapalı
-- olsa da yeni futbolcu açabilir; anahtar player_add_staff_enabled.
-- Zorunlu alanlar sunucudan: player_add_required (ad + soyad her zaman;
-- liste: birth_date, phone, tc). Eski sürümler etkilenmez: eski uygulamada
-- yönetici olmayana futbolcu ekleme düğmesi zaten yok.

insert into public.app_settings (key, value)
values ('player_add_staff_enabled', 'true'::jsonb),
       ('player_add_required', '["birth_date", "phone"]'::jsonb)
on conflict (key) do nothing;

create or replace function public.player_add_required(p_field text)
returns boolean
language sql
stable security definer
set search_path to ''
as $$
  select coalesce((select value ? p_field from public.app_settings
                    where key = 'player_add_required'
                      and jsonb_typeof(value) = 'array'), false);
$$;

-- Yeni futbolcu açabilir mi: admin; genel anahtar açıksa kurucu / bölge
-- sorumlusu; anahtar kapalıysa da player_add_staff_enabled ile onlar.
create or replace function public.player_add_allowed()
returns boolean
language sql
stable security definer
set search_path to ''
as $$
  select public.is_admin()
      or ((public.is_any_league_owner() or public.is_any_region_owner())
          and (public.manual_player_create_allowed()
               or coalesce((select value = 'true'::jsonb from public.app_settings
                             where key = 'player_add_staff_enabled'), false)));
$$;

create or replace function public.staff_create_player(p_name text, p_surname text, p_birth date, p_phone text DEFAULT NULL::text, p_main text DEFAULT NULL::text, p_foot text DEFAULT NULL::text, p_height integer DEFAULT NULL::integer, p_weight integer DEFAULT NULL::integer, p_sub text DEFAULT NULL::text, p_photo text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_raw text := public.phone_raw10(p_phone);
  v_id uuid;
begin
  if v_uid is null or not (
       public.is_admin()
    or public.is_any_league_owner()
    or public.is_any_region_owner()) then
    raise exception 'Oyuncu ekleme yetkiniz yok.';
  end if;
  if not public.player_add_allowed() then
    raise exception 'Yeni futbolcu ekleme kapalı. Futbolcu uygulamadan kayıt olsun; sonra listeden seçin.';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null then
    raise exception 'Ad gerekli.';
  end if;
  -- Zorunlu alanlar (admin hariç; eski admin sürümü etkilenmesin).
  if not public.is_admin() then
    if nullif(trim(coalesce(p_surname, '')), '') is null then
      raise exception 'Soyad gerekli.';
    end if;
    if public.player_add_required('birth_date') and p_birth is null then
      raise exception 'Doğum tarihi gerekli.';
    end if;
    if public.player_add_required('phone') and v_raw is null then
      raise exception 'Telefon gerekli.';
    end if;
  end if;
  if v_raw is not null and v_raw !~ '^5[0-9]{9}$' then
    raise exception 'Telefon no geçersiz.';
  end if;
  if v_raw is not null then
    select id into v_id from public.players
     where public.phone_raw10(phone) = v_raw limit 1;
    if found then
      return v_id;
    end if;
  end if;

  insert into public.players (
    name, surname, birth_date, phone, main_position, sub_position,
    preferred_foot, height, weight, photo_url
  ) values (
    trim(p_name), nullif(trim(coalesce(p_surname, '')), ''), p_birth, v_raw,
    nullif(trim(coalesce(p_main, '')), ''), nullif(trim(coalesce(p_sub, '')), ''),
    nullif(trim(coalesce(p_foot, '')), ''), p_height, p_weight,
    nullif(trim(coalesce(p_photo, '')), '')
  ) returning id into v_id;
  return v_id;
end;
$function$;

alter policy players_insert on public.players
  with check (public.player_add_allowed());

-- TC girişi: admin her zaman; TC zorunluysa futbolcu açabilen yetkili de
-- (yalnız henüz TC'si / kimliği olmayan futbolcuya; başka kişinin adı
-- söylenmez).
create or replace function public.tc_pending_check(p_tc text, p_player_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
  v_name text;
  v_admin boolean := public.is_admin();
begin
  if not v_admin and not (public.player_add_required('tc') and public.player_add_allowed()) then
    raise exception 'Bu işlem için yetkiniz yok.';
  end if;
  if not public.tc_valid(p_tc) then
    return 'TC Kimlik No geçersiz. 11 haneyi kontrol edin.';
  end if;
  v_hash := public._identity_hash(p_tc);

  if p_player_id is not null and exists (
    select 1 from public.player_verifications
     where player_id = p_player_id) then
    if exists (select 1 from public.player_verifications
                where player_id = p_player_id and tc_hash = v_hash) then
      return 'Bu futbolcu zaten bu kimlikle doğrulanmış.';
    end if;
    return 'Bu futbolcu başka bir kimlikle doğrulanmış.';
  end if;
  if not v_admin and p_player_id is not null and exists (
    select 1 from public.player_tc_pending where player_id = p_player_id) then
    return 'Bu futbolcuya TC zaten girilmiş.';
  end if;

  select p.name || ' ' || p.surname into v_name
    from public.player_verifications v
    join public.players p on p.id = v.player_id
   where v.tc_hash = v_hash
     and v.player_id is distinct from p_player_id;
  if v_name is not null then
    return case when v_admin
      then 'Bu TC kimlikle doğrulanmış başka bir futbolcuya ait: ' || v_name || '.'
      else 'Bu TC başka bir futbolcuya ait.' end;
  end if;

  select p.name || ' ' || p.surname into v_name
    from public.player_tc_pending d
    join public.players p on p.id = d.player_id
   where d.tc_hash = v_hash
     and d.player_id is distinct from p_player_id;
  if v_name is not null then
    return case when v_admin
      then 'Bu TC başka bir futbolcuya girilmiş: ' || v_name || '.'
      else 'Bu TC başka bir futbolcuya girilmiş.' end;
  end if;
  return null;
end;
$function$;

-- Yetkili seçebileceği kadrolar: admin her turnuvanın, kurucu kendi
-- turnuvasının, bölge sorumlusu kendi bölgesinin takımları (her turnuvanın
-- son sezonu; my_roster_add_targets ile aynı biçim).
create or replace function public.player_add_targets()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with latest as (
    select distinct on (s.league_id) s.id, s.league_id, s.season_year
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
     order by s.league_id, s.season_year desc, s.start_date desc nulls last
  ), mine as (
    select st.season_id, st.team_id
      from public.season_teams st
      join latest x on x.id = st.season_id
     where auth.uid() is not null
       and public.player_add_allowed()
       and public.owns_season_team(st.season_id, st.team_id)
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

grant execute on function public.player_add_targets() to authenticated;
grant execute on function public.player_add_allowed() to authenticated;
grant execute on function public.player_add_required(text) to authenticated;
