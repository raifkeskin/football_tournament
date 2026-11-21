-- Kadronun uygulamaya katılımı.
-- 1) team_app_adoption: takım sayfasındaki "Uygulamada 7 / 18" şeridi ve
--    kayıtlı / kayıtlı değil listesi. Admin her zaman; kurucu, bölge
--    sorumlusu ve takım sorumlusu app_settings team_adoption_enabled açılınca.
--    Yetkisi olmayana null döner (uygulama şeridi göstermez).
-- 2) admin_league_adoption: admin İstatistikler'de turnuva bazında kadroda,
--    telefonu kayıtlı ve uygulamaya kayıtlı futbolcu sayıları.
-- "Kayıtlı" = futbolcu profili bir hesaba bağlı (players.auth_uid).
-- Telefon numarası hiçbir yerde dönmez; yalnız var / yok.

create or replace function public.team_app_adoption(p_season_id uuid, p_team_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if auth.uid() is null then
    return null;
  end if;
  if not (
    public.is_admin()
    or (
      coalesce((select (value #>> '{}')::boolean from public.app_settings
                 where key = 'team_adoption_enabled'), false)
      and (public.owns_season_team(p_season_id, p_team_id)
           or public.attendance_is_manager(p_season_id, p_team_id))
    )
  ) then
    return null;
  end if;
  return (
    with r as (
      select p.id,
             trim(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), ''))) as name,
             p.auth_uid is not null as registered,
             nullif(trim(coalesce(p.phone, '')), '') is not null as has_phone
        from public.players p
       where p.id in (
         select stp.player_id from public.season_team_players stp
          where stp.season_id = p_season_id
            and stp.team_id = p_team_id
            and stp.is_active)
    )
    select jsonb_build_object(
      'total', (select count(*) from r),
      'registered', (select count(*) from r where registered),
      'with_phone', (select count(*) from r where has_phone),
      'players', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', id, 'name', name,
                 'registered', registered, 'has_phone', has_phone)
               order by registered, has_phone desc, name)
          from r), '[]'::jsonb)
    )
  );
end;
$$;

revoke all on function public.team_app_adoption(uuid, uuid) from public, anon;
grant execute on function public.team_app_adoption(uuid, uuid) to authenticated;

create or replace function public.admin_league_adoption()
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Yalnız admin.';
  end if;
  return coalesce((
    with r as (
      select l.id as league_id, p.id as player_id,
             bool_or(p.auth_uid is not null) as registered,
             bool_or(nullif(trim(coalesce(p.phone, '')), '') is not null) as has_phone
        from public.season_team_players stp
        join public.seasons s on s.id = stp.season_id
        join public.leagues l on l.id = s.league_id
        join public.players p on p.id = stp.player_id
       where stp.is_active and s.is_active and s.deleted_at is null
         and not coalesce(l.is_demo, false)
       group by l.id, p.id
    ), agg as (
      select l.id, l.name,
             (l.status = 'passive' or not coalesce(l.is_active, true)) as passive,
             count(*) as total,
             count(*) filter (where r.has_phone) as with_phone,
             count(*) filter (where r.registered) as registered,
             count(*) filter (where r.has_phone and not r.registered) as phone_unregistered
        from r join public.leagues l on l.id = r.league_id
       group by l.id, l.name, l.status, l.is_active
    )
    select jsonb_agg(jsonb_build_object(
             'id', id, 'name', name, 'passive', passive, 'total', total,
             'with_phone', with_phone, 'registered', registered,
             'phone_unregistered', phone_unregistered)
           order by passive, total desc)
      from agg
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.admin_league_adoption() from public, anon;
grant execute on function public.admin_league_adoption() to authenticated;
