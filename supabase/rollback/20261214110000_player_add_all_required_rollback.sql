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
commit;
