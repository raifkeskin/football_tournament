-- Sorumlu Kaydı (2026-12-27): turnuva talebi kapalıyken "Kulübe /
-- Turnuva Sorumlusuyum" seçeneği bu kayda gider. Yalnız admin'in
-- eklediği numara (turnuva sahibi / bölge sorumlusu daveti ya da takım
-- sorumlusu telefonu) kayıt olabilir; yetkiyi auth.users tetikleyicileri
-- bağlar. Eklenmemiş numara: 'not_invited', kod gönderilmez.
-- Geri dönüş: drop function public.register_staff(text,text,text,text,text,text,boolean),
--   public.staff_register_otp_send(text,text), public.staff_invited(text);

create or replace function public.staff_invited(p_raw10 text)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (select 1 from public.league_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.region_owner_invites where phone_raw10 = p_raw10)
      or exists (select 1 from public.team_manager_contacts where phone_raw10 = p_raw10)
$$;
revoke all on function public.staff_invited(text) from public, anon, authenticated;

create or replace function public.staff_register_otp_send(p_phone text, p_name text)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_name text := btrim(coalesce(p_name, ''));
begin
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if length(v_name) < 3 or length(v_name) > 80 then
    return 'invalid_name';
  end if;
  if exists (select 1 from auth.users where email = v_raw || '@masterclass.com') then
    return 'has_account';
  end if;
  if not public.staff_invited(v_raw) then
    return 'not_invited';
  end if;
  return public._otp_issue(v_raw, 'register', 'Lig Masası sorumlu kaydı · ' || v_name);
end;
$$;

create or replace function public.register_staff(
  p_phone text, p_code text, p_password text, p_first text, p_last text,
  p_terms_version text, p_terms_accepted boolean
)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_first text := btrim(coalesce(p_first, ''));
  v_last text := btrim(coalesce(p_last, ''));
  v_otp text;
begin
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if length(v_first) < 2 or length(v_last) < 2
     or length(v_first) > 40 or length(v_last) > 40 then
    return 'invalid_name';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if not coalesce(p_terms_accepted, false)
     or coalesce(p_terms_version, '') not in ('2026-11-v1', '2026-12-v2') then
    return 'terms_required';
  end if;
  if exists (select 1 from auth.users where email = v_raw || '@masterclass.com') then
    return 'has_account';
  end if;
  if not public.staff_invited(v_raw) then
    return 'not_invited';
  end if;
  v_otp := public._otp_consume(v_raw, p_code);
  if v_otp <> 'ok' then
    return v_otp;
  end if;
  -- Hesap açılınca tetikleyiciler sahip / bölge / takım sorumluluğunu bağlar.
  perform public.set_phone_account_password(v_raw, p_password, false, v_first || ' ' || v_last);
  return 'ok';
end;
$$;

grant execute on function public.staff_register_otp_send(text, text) to anon, authenticated;
grant execute on function public.register_staff(text, text, text, text, text, text, boolean) to anon, authenticated;
