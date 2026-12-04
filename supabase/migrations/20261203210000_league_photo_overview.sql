-- Turnuva fotoğrafları: kişi ve turnuva görünümü (not 46).
--
-- * player_league_photo_list(player): oyuncunun aktif kadrosu olan her
--   turnuva (son sezon) için fotoğraf, dekupe durumu ve düzenleme yetkisi.
--   Görür: admin, oyuncunun kendisi, o turnuvada fotoğraf ekleyebilen.
-- * league_photo_status(season): takım takım kadro / fotoğraflı / dekupe
--   bekleyen sayıları. Görür: admin, kurucu (tamamı), bölge sorumlusu
--   (kendi bölgeleri).
-- Geri alma: supabase/manual/rollback_20261203210000_league_photo_overview.sql

begin;

create or replace function public.player_league_photo_list(p_player_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with latest as (
    select distinct on (s.league_id) s.id, s.league_id, s.name
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and coalesce(s.is_active, true)
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
     order by s.league_id, s.season_year desc, s.start_date desc nulls last
  ), rows as (
    select x.league_id, x.id as season_id, x.name as season_name,
           stp.team_id, l.name as league_name, t.name as team_name,
           lp.photo_url, lp.updated_at,
           lp.team_id is distinct from stp.team_id
             and lp.photo_url is not null as team_changed,
           exists (select 1 from public.player_photo_cutouts c
                    where c.photo_url = lp.photo_url) as has_cutout,
           exists (select 1 from public.player_photo_cutout_skips k
                    where k.photo_url = lp.photo_url) as cutout_skipped,
           (public.is_admin()
             or public.owns_season_team(stp.season_id, stp.team_id)
             or public.manages_team(stp.season_id, stp.team_id)
             or public.attendance_is_manager(stp.season_id, stp.team_id)
             or (public.self_guided_photo_on()
                 and p_player_id = public.my_player_id())) as can_edit
      from latest x
      join public.season_team_players stp
        on stp.season_id = x.id and stp.player_id = p_player_id
       and coalesce(stp.is_active, true)
      join public.leagues l on l.id = x.league_id
      join public.teams t on t.id = stp.team_id
      left join public.player_league_photos lp
        on lp.player_id = p_player_id and lp.league_id = x.league_id
     where auth.uid() is not null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'league_id', league_id, 'league_name', league_name,
           'season_id', season_id, 'season_name', season_name,
           'team_id', team_id, 'team_name', team_name,
           'photo_url', photo_url, 'updated_at', updated_at,
           'team_changed', team_changed, 'has_cutout', has_cutout,
           'cutout_skipped', cutout_skipped, 'can_edit', can_edit
         ) order by league_name), '[]'::jsonb)
    from rows
   where public.is_admin()
      or p_player_id = public.my_player_id()
      or can_edit;
$function$;

create or replace function public.league_photo_status(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_league uuid;
  v_all boolean;
begin
  select league_id into v_league from public.seasons where id = p_season_id;
  if v_league is null then
    return '[]'::jsonb;
  end if;
  v_all := public.owns_season(p_season_id);
  if not v_all and not public.is_region_owner_of_league(v_league) then
    raise exception 'Yetkiniz yok.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(x order by (x->>'missing')::int desc, x->>'team_name')
    from (
      select jsonb_build_object(
        'team_id', t.id,
        'team_name', t.name,
        'logo_url', t.logo_url,
        'region_name', r.name,
        'total', count(stp.player_id),
        'with_photo', count(lp.photo_url),
        'missing', count(stp.player_id) - count(lp.photo_url),
        'pending_cutout', count(lp.photo_url) filter (
          where not exists (select 1 from public.player_photo_cutouts c
                             where c.photo_url = lp.photo_url)
            and not exists (select 1 from public.player_photo_cutout_skips k
                             where k.photo_url = lp.photo_url))
      ) as x
      from public.season_teams st
      join public.teams t on t.id = st.team_id
      left join public.groups g on g.id = st.group_id
      left join public.season_regions r on r.id = g.region_id
      left join public.season_team_players stp
        on stp.season_id = st.season_id and stp.team_id = st.team_id
       and coalesce(stp.is_active, true)
      left join public.player_league_photos lp
        on lp.player_id = stp.player_id and lp.league_id = v_league
     where st.season_id = p_season_id
       and (v_all or (g.region_id is not null and public.owns_region(g.region_id)))
     group by t.id, t.name, t.logo_url, r.name
    ) q
  ), '[]'::jsonb);
end;
$function$;

grant execute on function public.player_league_photo_list(uuid) to authenticated;
grant execute on function public.league_photo_status(uuid) to authenticated;

commit;
