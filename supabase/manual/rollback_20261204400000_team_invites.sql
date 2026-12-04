-- Geri alma: 20261204400000_team_invites.sql (takım daveti)
-- guard_roster_add_window göç öncesi hâline döner; tablo ve fonksiyonlar silinir.
begin;
select cron.unschedule('team-invites') where exists (select 1 from cron.job where jobname = 'team-invites');
drop trigger if exists team_invite_sync_action on public.pending_actions;
drop function if exists public.team_invite_sync_action();
drop function if exists public.process_team_invites();
drop function if exists public.accept_team_invites();
drop function if exists public.team_invite_info(text);
drop function if exists public.team_invites_list(uuid, uuid);
drop function if exists public.revoke_team_invite(uuid);
drop function if exists public.create_team_invite(uuid, uuid, text);
drop function if exists public.team_invite_resolve(uuid, uuid);
drop function if exists public.team_invite_staff(uuid, uuid);
drop table if exists public.team_invites;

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
