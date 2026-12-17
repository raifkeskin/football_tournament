-- Yeni kayıtlar admine Telegram ile bildirilir (futbolcu, taraftar, kurucu).
-- Mevcut bir profille eşleştiyse turnuva / sezon / takım bilgisi eklenir.
-- Rollback: supabase/manual/rollback_20261217200000_registration_admin_notify.sql

create or replace function public._registration_teams(p_player uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select string_agg(distinct
           l.name || ' · ' || s.name || ' · ' || t.name, E'\n• ')
    from public.season_team_players sp
    join public.seasons s on s.id = sp.season_id and s.deleted_at is null
    join public.leagues l on l.id = s.league_id
    join public.teams t on t.id = sp.team_id
   where sp.player_id = p_player
     and coalesce(sp.is_active, true)
     and coalesce(s.is_active, true);
$$;

create or replace function public._notify_registration(
  p_kind text, p_name text, p_player uuid, p_matched boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_teams text;
  v_text text;
begin
  v_text := '🆕 Yeni kayıt · ' || p_kind || E'\n' || coalesce(p_name, '?');
  if p_player is not null then
    v_teams := public._registration_teams(p_player);
    if p_matched then
      v_text := v_text || E'\n🔗 Mevcut profille eşleşti';
    else
      v_text := v_text || E'\nYeni profil (eşleşme yok)';
    end if;
    if v_teams is not null then
      v_text := v_text || E'\n• ' || v_teams;
    elsif p_matched then
      v_text := v_text || E'\nAktif sezonda kadrosu yok';
    end if;
  end if;
  perform public.telegram_notify(
    array(select user_id from public.admins where user_id is not null),
    v_text, null::jsonb, null::text);
exception when others then
  raise warning '_notify_registration: %', sqlerrm;
end;
$$;

revoke all on function public._registration_teams(uuid) from public, anon, authenticated;
revoke all on function public._notify_registration(text, text, uuid, boolean) from public, anon, authenticated;

-- Futbolcu: kimlikli (register) veya ibrazlı (register_ibraz) kayıt.
create or replace function public.identity_events_registration_notify()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  p public.players%rowtype;
begin
  if new.action not in ('register', 'register_ibraz') then
    return new;
  end if;
  select * into p from public.players where id = new.player_id;
  perform public._notify_registration(
    case new.action when 'register' then 'Futbolcu (kimlik okutuldu)'
                    else 'Futbolcu (kimlik ibraz bekliyor)' end,
    p.name || ' ' || p.surname
      || coalesce(' · ' || nullif(p.main_position, ''), ''),
    new.player_id,
    p.created_at < now() - interval '1 minute');
  return new;
exception when others then
  raise warning 'identity_events_registration_notify: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists identity_events_registration_notify on public.identity_events;
create trigger identity_events_registration_notify
  after insert on public.identity_events
  for each row execute function public.identity_events_registration_notify();

-- Taraftar.
create or replace function public.fan_members_registration_notify()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._notify_registration(
    'Taraftar',
    new.first_name || ' ' || new.last_name,
    new.linked_player_id,
    new.linked_player_id is not null);
  return new;
exception when others then
  raise warning 'fan_members_registration_notify: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists fan_members_registration_notify on public.fan_members;
create trigger fan_members_registration_notify
  after insert on public.fan_members
  for each row execute function public.fan_members_registration_notify();

-- Kurucu / sorumlu.
CREATE OR REPLACE FUNCTION public.register_organizer(p_phone text, p_code text, p_password text, p_first text, p_last text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  perform public._notify_registration('Turnuva Kurucu / Sorumlu', v_name, null, false);
  return 'ok';
end;
$function$;
