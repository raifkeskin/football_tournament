-- Geri alma: 20261213130000_player_add_staff
begin;
CREATE OR REPLACE FUNCTION public.staff_create_player(p_name text, p_surname text, p_birth date, p_phone text DEFAULT NULL::text, p_main text DEFAULT NULL::text, p_foot text DEFAULT NULL::text, p_height integer DEFAULT NULL::integer, p_weight integer DEFAULT NULL::integer, p_sub text DEFAULT NULL::text, p_photo text DEFAULT NULL::text)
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
  -- Oyuncu ekleme kuralı players_insert ile aynı (takım sorumlusu kadro
  -- talebiyle ekler).
  if v_uid is null or not (
       public.is_admin()
    or public.is_any_league_owner()
    or public.is_any_region_owner()) then
    raise exception 'Oyuncu ekleme yetkiniz yok.';
  end if;
  if not public.manual_player_create_allowed() then
    raise exception 'Yeni futbolcu ekleme kapalı. Futbolcu uygulamadan kayıt olsun; sonra listeden seçin.';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null then
    raise exception 'Ad gerekli.';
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

  -- Tüm bilgiler tek seferde: kadroya eklenmemiş oyuncuyu kurucu başkan
  -- sonradan güncelleyemez (owns_player).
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
$function$
;
CREATE OR REPLACE FUNCTION public.tc_pending_check(p_tc text, p_player_id uuid DEFAULT NULL::uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
  v_name text;
begin
  if not public.is_admin() then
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

  select p.name || ' ' || p.surname into v_name
    from public.player_verifications v
    join public.players p on p.id = v.player_id
   where v.tc_hash = v_hash
     and v.player_id is distinct from p_player_id;
  if v_name is not null then
    return 'Bu TC kimlikle doğrulanmış başka bir futbolcuya ait: ' || v_name || '.';
  end if;

  select p.name || ' ' || p.surname into v_name
    from public.player_tc_pending d
    join public.players p on p.id = d.player_id
   where d.tc_hash = v_hash
     and d.player_id is distinct from p_player_id;
  if v_name is not null then
    return 'Bu TC başka bir futbolcuya girilmiş: ' || v_name || '.';
  end if;
  return null;
end;
$function$
;
alter policy players_insert on public.players with check ((public.is_admin() or public.is_any_league_owner() or public.is_any_region_owner()) and public.manual_player_create_allowed());
drop function if exists public.player_add_targets();
drop function if exists public.player_add_allowed();
drop function if exists public.player_add_required(text);
delete from public.app_settings where key in ('player_add_staff_enabled', 'player_add_required');
commit;
