-- Geri alma: geçici oyuncu. Eklenmiş geçici oyuncular (players satırları)
-- kalır; istenirse önce provisional_players'tan açık olanlar silinmeli.
begin;
drop function if exists public.provisional_player_remove(uuid);
drop function if exists public.provisional_player_complete(uuid, text, text, date, text);
drop function if exists public.provisional_player_merge(uuid, uuid);
drop function if exists public.provisional_candidates(uuid, text);
drop function if exists public.provisional_players_list(uuid);
drop function if exists public.provisional_player_add(uuid, uuid, text, text, integer);
drop function if exists public.provisional_can_manage(uuid);
drop table if exists public.provisional_players;
CREATE OR REPLACE FUNCTION public.guard_roster_add_window()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
commit;
