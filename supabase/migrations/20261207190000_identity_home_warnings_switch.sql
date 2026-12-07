-- Ana sayfadaki kimlik uyarısı (mavi tik gerekli / oyuncunun mavi tiki yok) için sunucu anahtarı.
insert into public.app_settings (key, value) values ('identity_home_warnings', 'false'::jsonb)
  on conflict (key) do update set value = excluded.value;

CREATE OR REPLACE FUNCTION public.my_identity_warnings()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me jsonb; mgr jsonb;
begin
  -- Ana sayfa kimlik uyarı kartı sunucudan kapatılabilir
  -- (app_settings identity_home_warnings = false → kart çıkmaz).
  if auth.uid() is null or coalesce((select a.value = 'true'::jsonb from public.app_settings a
                                      where a.key = 'identity_home_warnings'), true) is false then
    return jsonb_build_object('player', '[]'::jsonb, 'teams', '[]'::jsonb);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', s.id, 'league', l.name, 'mode', s.verified_id_mode, 'roster', s.verified_id_roster)), '[]'::jsonb)
    into me
    from public.players p
    join public.season_team_players stp on stp.player_id = p.id and stp.is_active
    join public.seasons s on s.id = stp.season_id and s.deleted_at is null and s.verified_id_mode <> 'any'
    join public.leagues l on l.id = s.league_id
   where p.auth_uid = auth.uid()
     and not public.identity_ok_for_season(p.id, s.id);
  select coalesce(jsonb_agg(x), '[]'::jsonb) into mgr from (
    select jsonb_build_object(
             'season_id', s.id, 'team_id', t.id, 'team', t.name, 'league', l.name,
             'players', jsonb_agg(trim(p.name || ' ' || p.surname) order by p.name)) as x
      from public.season_teams st
      join public.seasons s on s.id = st.season_id and s.deleted_at is null and s.verified_id_mode <> 'any'
      join public.leagues l on l.id = s.league_id
      join public.teams t on t.id = st.team_id
      join public.season_team_players stp on stp.season_id = s.id and stp.team_id = t.id and stp.is_active
      join public.players p on p.id = stp.player_id
     where (public.manages_team(s.id, t.id) or public.attendance_is_manager(s.id, t.id))
       and not public.identity_ok_for_season(p.id, s.id)
     group by s.id, t.id, t.name, l.name
  ) q;
  return jsonb_build_object('player', me, 'teams', mgr);
end $function$;

-- Geri açma: update public.app_settings set value = 'true'::jsonb where key = 'identity_home_warnings';
