-- Olası çift kayıt uyarısı (Telegram + Bekleyen Onaylar önerisi) kimlik ibrazıyla
-- yapılan kayıtta da çalışsın (önceden yalnız 'register'). Örnek: Uğur Bostan 2026-12-17.

CREATE OR REPLACE FUNCTION public.identity_events_dup_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  n public.players%rowtype;
  c record;
  v_id uuid;
  v_teams text;
begin
  if new.action not in ('register', 'register_ibraz') then
    return new;
  end if;
  select * into n from public.players where id = new.player_id;
  if n.id is null
     or exists (select 1 from public.season_team_players s where s.player_id = n.id)
     or exists (select 1 from public.match_rosters r where r.player_id = n.id) then
    return new;
  end if;
  for c in
    select p.*
      from public.players p
     where p.id <> n.id
       and not exists (select 1 from public.player_verifications v where v.player_id = p.id)
       and p.auth_uid is null
       and (' ' || public._id_fold(n.surname) || ' ' like '% ' || public._id_fold(p.surname) || ' %'
            or ' ' || public._id_fold(p.surname) || ' ' like '% ' || public._id_fold(n.surname) || ' %')
       and (' ' || public._id_fold(n.name) || ' ' like '% ' || public._id_fold(p.name) || ' %'
            or ' ' || public._id_fold(p.name) || ' ' like '% ' || public._id_fold(n.name) || ' %')
     limit 3
  loop
    insert into public.player_merge_suggestions (keep_id, drop_id)
    values (c.id, n.id)
    on conflict (keep_id, drop_id) do nothing
    returning id into v_id;
    if v_id is null then
      continue;
    end if;
    select string_agg(distinct t.name, ', ') into v_teams
      from public.season_team_players s join public.teams t on t.id = s.team_id
     where s.player_id = c.id;
    perform public.telegram_notify(
      array(select user_id from public.admins where user_id is not null),
      '👥 Olası çift kayıt'
        || E'\nYeni (kendi kaydı, onaylı): ' || n.name || ' ' || n.surname
        || ' · ' || coalesce(to_char(n.birth_date, 'DD.MM.YYYY'), '?')
        || E'\nMevcut: ' || c.name || ' ' || c.surname
        || ' · ' || coalesce(to_char(c.birth_date, 'DD.MM.YYYY'), '?')
        || case when v_teams is null then '' else ' · ' || v_teams end
        || E'\nBirleştirilirse mevcut profil kalır; hesap, telefon ve kimlik onayı ona taşınır.',
      jsonb_build_array(jsonb_build_array(
        jsonb_build_object('text', '✅ Birleştir', 'callback_data', 'dup_ok:' || v_id),
        jsonb_build_object('text', '❌ Ayrı kişi', 'callback_data', 'dup_no:' || v_id)
      ))
    );
  end loop;
  return new;
exception when others then
  raise warning 'identity_events_dup_check: %', sqlerrm;
  return new;
end;
$function$;
