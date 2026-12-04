-- Futbolcu kaydında Üyelik Sözleşmesi kabulü: hangi sürüm ne zaman kabul
-- edildi (taraftarda fan_members.terms_*). Kayıt fonksiyonlarına isteğe bağlı
-- p_terms_version eklenir; eski APK parametresiz çağırır, aynen çalışır.
-- Geri alma: fonksiyonları önceki göçteki tanımla yeniden oluştur
--   (p_terms_version'sız), drop table public.terms_acceptances.

create table if not exists public.terms_acceptances (
  user_id uuid not null,
  doc text not null,
  version text not null,
  accepted_at timestamptz not null default now(),
  primary key (user_id, doc, version)
);
alter table public.terms_acceptances enable row level security;
revoke all on public.terms_acceptances from anon, authenticated;

drop function if exists public.register_player(p_phone text, p_code text, p_password text, p_first text, p_last text, p_birth date, p_tc text, p_main text, p_sub text, p_foot text, p_height integer, p_weight integer, p_chipless boolean);

CREATE OR REPLACE FUNCTION public.register_player(p_phone text, p_code text, p_password text, p_first text, p_last text, p_birth date, p_tc text, p_main text, p_sub text, p_foot text, p_height integer, p_weight integer, p_chipless boolean DEFAULT false, p_terms_version text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_first text := coalesce(public.tr_name_fix(p_first), '');
  v_last text := coalesce(public.tr_name_fix(p_last), '');
  v_hash text;
  v_player uuid;
  v_auth uuid;
  v_count int;
  v_uid uuid;
  v_res text;
  v_phone_owner uuid;
  v_new_first text;
  v_new_last text;
  v_new_birth date;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or p_birth is null or p_birth < date '1940-01-01'
     or p_birth > (current_date - interval '10 years')::date
     or coalesce(p_main, '') not in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet')
     or (p_sub is not null and p_sub not in ('Stoper', 'Sol Bek', 'Sağ Bek',
         'Defansif', 'Merkez', 'Ofansif', 'Sol Kanat', 'Sağ Kanat', 'Santrfor',
         'Sol Kanat Forvet', 'Sağ Kanat Forvet'))
     or (p_foot is not null and p_foot not in ('Sağ', 'Sol', 'Her İkisi'))
     or (p_height is not null and p_height not between 120 and 230)
     or (p_weight is not null and p_weight not between 35 and 200) then
    return 'invalid_data';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if exists (select 1 from auth.users where email = v_raw || '@masterclass.com') then
    return 'has_account';
  end if;

  v_hash := public._identity_hash(p_tc);

  -- Aynı kişi: önce TC onayı, sonra numarası (kodla doğrulanır) kayıtlı
  -- profil, yoksa ad + soyad + doğum tarihi tutan onaysız profil.
  select v.player_id, p.auth_uid into v_player, v_auth
    from public.player_verifications v
    join public.players p on p.id = v.player_id
   where v.tc_hash = v_hash;
  -- Lisans Yönetimi'nde bu TC girilmiş (henüz kimlikle doğrulanmamış)
  -- profil: aynı kişi (20261113200000_tc_pending).
  if v_player is null then
    select d.player_id, p.auth_uid into v_player, v_auth
      from public.player_tc_pending d
      join public.players p on p.id = d.player_id
     where d.tc_hash = v_hash
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = d.player_id);
  end if;
  if v_player is null then
    select p.id into v_phone_owner from public.players p where p.phone = v_raw;
    if v_phone_owner is not null then
      -- Başka bir kimlikle onaylı ya da hesabı olan profil: numara başkasının.
      if exists (select 1 from public.player_verifications v
                  where v.player_id = v_phone_owner)
         or exists (select 1 from public.players p
                     where p.id = v_phone_owner and p.auth_uid is not null) then
        return 'phone_taken';
      end if;
      v_player := v_phone_owner;
    end if;
  end if;
  if v_player is null then
    select count(*), min(p.id::text)::uuid into v_count, v_player
      from public.players p
     where (p.birth_date = p_birth
            -- Yalnız yılı bilinen profil (01.01): aynı yıl yeter.
            or (to_char(p.birth_date, 'MM-DD') = '01-01'
                and extract(year from p.birth_date) = extract(year from p_birth)))
       and (' ' || public._id_fold(v_last) || ' ' like '% ' || public._id_fold(p.surname) || ' %'
            or ' ' || public._id_fold(p.surname) || ' ' like '% ' || public._id_fold(v_last) || ' %')
       and (' ' || public._id_fold(v_first) || ' ' like '% ' || public._id_fold(p.name) || ' %'
            or ' ' || public._id_fold(p.name) || ' ' like '% ' || public._id_fold(v_first) || ' %')
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = p.id);
    if v_count > 1 then
      return 'ambiguous';
    end if;
    if v_player is not null then
      select auth_uid into v_auth from public.players where id = v_player;
    end if;
  end if;
  if v_auth is not null then
    return 'profile_has_account';
  end if;

  -- Kimlikle bulunan profil başka, numara başka bir profilde: numara
  -- başkasının.
  select p.id into v_phone_owner from public.players p where p.phone = v_raw;
  if v_phone_owner is not null and v_phone_owner is distinct from v_player then
    return 'phone_taken';
  end if;

  v_res := public._otp_consume(v_raw, p_code);
  if v_res <> 'ok' then
    return v_res;
  end if;

  -- Aynı ad + soyad + doğum tarihinde (kimliği onaylı) başka bir profil
  -- var: yeni profil açılamaz (players_identity_uq). Kişiye sorumlusuna
  -- başvurması söylenir, adminlere Telegram'dan haber verilir.
  if v_player is null and exists (
       select 1 from public.players o
        where public.norm_person_name(o.name::text) = public.norm_person_name(v_first)
          and public.norm_person_name(o.surname) = public.norm_person_name(v_last)
          and o.birth_date = p_birth) then
    perform public._register_identity_conflict(v_raw, v_first, v_last, p_birth);
    return 'ambiguous';
  end if;

  if v_player is null then
    insert into public.players (
      name, surname, birth_date, phone, main_position, sub_position,
      preferred_foot, height, weight
    ) values (
      v_first, v_last, p_birth, v_raw, p_main, p_sub, p_foot, p_height, p_weight
    ) returning id into v_player;
  else
    -- Mevcut profil: kişinin kendi girdikleri ve kimlikteki bilgiler yazılır.
    -- Ad, soyad ve doğum tarihi kimlik çipindekiyle güncellenir. Ad yalnız
    -- gerçekten farklıysa değişir (Aktaş ↔ AKTAS gibi harf farkı değil).
    -- Aynı ad soyad ve tarihte başka profil varsa (players_identity_uq)
    -- profildeki kimlik bilgileri olduğu gibi kalır.
    select case when public._id_fold(p.name) = public._id_fold(v_first)
                then p.name else v_first end,
           case when public._id_fold(p.surname) = public._id_fold(v_last)
                then p.surname else v_last end
      into v_new_first, v_new_last
      from public.players p where p.id = v_player;
    if exists (select 1 from public.players o
                where o.id <> v_player
                  and public.norm_person_name(o.name::text)
                      = public.norm_person_name(v_new_first)
                  and public.norm_person_name(o.surname)
                      = public.norm_person_name(v_new_last)
                  and o.birth_date = p_birth) then
      select p.name, p.surname, p.birth_date into v_new_first, v_new_last, v_new_birth
        from public.players p where p.id = v_player;
    else
      v_new_birth := p_birth;
    end if;
    update public.players
       set phone = v_raw,
           name = v_new_first,
           surname = v_new_last,
           birth_date = v_new_birth,
           main_position = p_main,
           sub_position = case when p_main = 'Kaleci' then null
                               else coalesce(p_sub, sub_position) end,
           preferred_foot = coalesce(p_foot, preferred_foot),
           height = coalesce(p_height, height),
           weight = coalesce(p_weight, weight)
     where id = v_player;
  end if;

  v_uid := public.set_phone_account_password(
    v_raw, p_password, false, v_first || ' ' || v_last);

  -- Hesap açılırken aynı numaralı başka bir kayıt bağlandıysa düzeltilir.
  update public.players set auth_uid = null
   where auth_uid = v_uid and id <> v_player;
  update public.players set auth_uid = v_uid where id = v_player;

  insert into public.player_verifications (player_id, tc_hash, method, verified_by)
  values (v_player, v_hash, case when p_chipless then 'ibraz' else 'nfc' end, v_uid)
  on conflict (player_id) do update
     set method = excluded.method, verified_at = now(), verified_by = excluded.verified_by
   where public.player_verifications.method = 'ibraz' and excluded.method = 'nfc';
  insert into public.identity_events (player_id, action, user_id)
  values (v_player, 'register', v_uid);

  if coalesce(p_terms_version, '') <> '' then
    insert into public.terms_acceptances (user_id, doc, version)
    values (v_uid, 'player_membership', p_terms_version)
    on conflict do nothing;
  end if;
  return 'ok';
end;
$function$;

revoke all on function public.register_player from public;
grant execute on function public.register_player to anon, authenticated, service_role;

drop function if exists public.register_player_manual(p_phone text, p_code text, p_password text, p_first text, p_last text, p_birth date, p_tc text, p_main text, p_sub text, p_foot text, p_height integer, p_weight integer);

CREATE OR REPLACE FUNCTION public.register_player_manual(p_phone text, p_code text, p_password text, p_first text, p_last text, p_birth date, p_tc text, p_main text, p_sub text, p_foot text, p_height integer, p_weight integer, p_terms_version text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_first text := coalesce(public.tr_name_fix(p_first), '');
  v_last text := coalesce(public.tr_name_fix(p_last), '');
  v_hash text;
  v_player uuid;
  v_auth uuid;
  v_count int;
  v_uid uuid;
  v_res text;
  v_phone_owner uuid;
  v_new_first text;
  v_new_last text;
  v_new_birth date;
begin
  if not public.self_registration_enabled() or not public.ibraz_flag('ibraz_enabled') then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if not public.tc_valid(p_tc) then
    return 'invalid_tc';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or p_birth is null or p_birth < date '1940-01-01'
     or p_birth > (current_date - interval '10 years')::date
     or coalesce(p_main, '') not in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet')
     or (p_sub is not null and p_sub not in ('Stoper', 'Sol Bek', 'Sağ Bek',
         'Defansif', 'Merkez', 'Ofansif', 'Sol Kanat', 'Sağ Kanat', 'Santrfor',
         'Sol Kanat Forvet', 'Sağ Kanat Forvet'))
     or (p_foot is not null and p_foot not in ('Sağ', 'Sol', 'Her İkisi'))
     or (p_height is not null and p_height not between 120 and 230)
     or (p_weight is not null and p_weight not between 35 and 200) then
    return 'invalid_data';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if exists (select 1 from auth.users where email = v_raw || '@masterclass.com') then
    return 'has_account';
  end if;

  v_hash := public._identity_hash(p_tc);
  -- Bu TC zaten onaylı bir profilde: okutarak (çip) kayıt olmalı.
  if exists (select 1 from public.player_verifications v where v.tc_hash = v_hash) then
    return 'tc_taken';
  end if;

  if exists (select 1 from public.identity_pending ip where ip.tc_plain = p_tc) then
    return 'tc_pending';
  end if;
  -- Aynı kişi: önce TC onayı, sonra numarası (kodla doğrulanır) kayıtlı
  -- profil, yoksa ad + soyad + doğum tarihi tutan onaysız profil.
  if v_player is null then
    select p.id into v_phone_owner from public.players p where p.phone = v_raw;
    if v_phone_owner is not null then
      -- Başka bir kimlikle onaylı ya da hesabı olan profil: numara başkasının.
      if exists (select 1 from public.player_verifications v
                  where v.player_id = v_phone_owner)
         or exists (select 1 from public.players p
                     where p.id = v_phone_owner and p.auth_uid is not null) then
        return 'phone_taken';
      end if;
      v_player := v_phone_owner;
    end if;
  end if;
  if v_player is null then
    select count(*), min(p.id::text)::uuid into v_count, v_player
      from public.players p
     where (p.birth_date = p_birth
            -- Yalnız yılı bilinen profil (01.01): aynı yıl yeter.
            or (to_char(p.birth_date, 'MM-DD') = '01-01'
                and extract(year from p.birth_date) = extract(year from p_birth)))
       and (' ' || public._id_fold(v_last) || ' ' like '% ' || public._id_fold(p.surname) || ' %'
            or ' ' || public._id_fold(p.surname) || ' ' like '% ' || public._id_fold(v_last) || ' %')
       and (' ' || public._id_fold(v_first) || ' ' like '% ' || public._id_fold(p.name) || ' %'
            or ' ' || public._id_fold(p.name) || ' ' like '% ' || public._id_fold(v_first) || ' %')
       and not exists (select 1 from public.player_verifications v
                        where v.player_id = p.id);
    if v_count > 1 then
      return 'ambiguous';
    end if;
    if v_player is not null then
      select auth_uid into v_auth from public.players where id = v_player;
    end if;
  end if;
  if v_auth is not null then
    return 'profile_has_account';
  end if;

  -- Kimlikle bulunan profil başka, numara başka bir profilde: numara
  -- başkasının.
  select p.id into v_phone_owner from public.players p where p.phone = v_raw;
  if v_phone_owner is not null and v_phone_owner is distinct from v_player then
    return 'phone_taken';
  end if;

  v_res := public._otp_consume(v_raw, p_code);
  if v_res <> 'ok' then
    return v_res;
  end if;

  -- Aynı ad + soyad + doğum tarihinde (kimliği onaylı) başka bir profil
  -- var: yeni profil açılamaz (players_identity_uq). Kişiye sorumlusuna
  -- başvurması söylenir, adminlere Telegram'dan haber verilir.
  if v_player is null and exists (
       select 1 from public.players o
        where public.norm_person_name(o.name::text) = public.norm_person_name(v_first)
          and public.norm_person_name(o.surname) = public.norm_person_name(v_last)
          and o.birth_date = p_birth) then
    perform public._register_identity_conflict(v_raw, v_first, v_last, p_birth);
    return 'ambiguous';
  end if;

  if v_player is null then
    insert into public.players (
      name, surname, birth_date, phone, main_position, sub_position,
      preferred_foot, height, weight
    ) values (
      v_first, v_last, p_birth, v_raw, p_main, p_sub, p_foot, p_height, p_weight
    ) returning id into v_player;
  else
    -- Mevcut (onaysız) profil: ad, soyad, doğum tarihi olduğu gibi kalır;
    -- onay sırasında yetkili kimlikle karşılaştırıp düzeltir.
    update public.players
       set phone = v_raw,
           main_position = p_main,
           sub_position = case when p_main = 'Kaleci' then null
                               else coalesce(p_sub, sub_position) end,
           preferred_foot = coalesce(p_foot, preferred_foot),
           height = coalesce(p_height, height),
           weight = coalesce(p_weight, weight)
     where id = v_player;
  end if;

  v_uid := public.set_phone_account_password(
    v_raw, p_password, false, v_first || ' ' || v_last);

  -- Hesap açılırken aynı numaralı başka bir kayıt bağlandıysa düzeltilir.
  update public.players set auth_uid = null
   where auth_uid = v_uid and id <> v_player;
  update public.players set auth_uid = v_uid where id = v_player;

  -- Onaysız: TC yalnız onay bekleme süresince açık tutulur (onay/ret'te silinir).
  insert into public.identity_pending (player_id, tc_plain)
  values (v_player, p_tc)
  on conflict (player_id) do update set tc_plain = excluded.tc_plain, requested_at = now();
  insert into public.identity_events (player_id, action, user_id)
  values (v_player, 'register_ibraz', v_uid);

  if coalesce(p_terms_version, '') <> '' then
    insert into public.terms_acceptances (user_id, doc, version)
    values (v_uid, 'player_membership', p_terms_version)
    on conflict do nothing;
  end if;
  return 'ok';
end;
$function$;

revoke all on function public.register_player_manual from public;
grant execute on function public.register_player_manual to anon, authenticated, service_role;
notify pgrst, 'reload schema';
