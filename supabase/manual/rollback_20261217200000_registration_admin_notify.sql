-- Geri alma: yeni kayıt bildirimi.
begin;
drop trigger if exists identity_events_registration_notify on public.identity_events;
drop trigger if exists fan_members_registration_notify on public.fan_members;
drop function if exists public.identity_events_registration_notify();
drop function if exists public.fan_members_registration_notify();
CREATE OR REPLACE FUNCTION public.register_organizer(p_phone text, p_code text, p_password text, p_first text, p_last text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $f$
declare
  v_raw text := public.phone_raw10(p_phone);
  v_name text := btrim(concat_ws(' ', btrim(p_first), btrim(p_last)));
  v_res text;
begin
  if not public.self_registration_enabled() then
    return 'disabled';
  end if;
  if v_raw is null or v_raw !~ '^5[0-9]{9}$' then
    return 'invalid_phone';
  end if;
  if length(btrim(coalesce(p_first, ''))) < 2
     or length(btrim(coalesce(p_last, ''))) < 2 or length(v_name) > 80 then
    return 'invalid_name';
  end if;
  if p_password is null or length(p_password) not between 6 and 10
     or p_password !~ '[^A-Za-z]' then
    return 'weak_password';
  end if;
  if exists (select 1 from auth.users where email = v_raw || '@masterclass.com') then
    return 'has_account';
  end if;

  v_res := public._otp_consume(v_raw, p_code);
  if v_res <> 'ok' then
    return v_res;
  end if;

  perform public.set_phone_account_password(v_raw, p_password, false, v_name);
  return 'ok';
end;
$f$;
drop function if exists public._notify_registration(text, text, uuid, boolean);
drop function if exists public._registration_teams(uuid);
commit;
