-- Sezon Özeti: kurucu başkan / bölge sorumlusu / admin için sezonun
-- takımlarında telefonu kayıtlı, uygulamada ve kimliği onaylı futbolcu
-- sayıları (yalnız sayı; numara, TC ya da isim dönmez).
--
-- Tanımlar Takım Durumu (team_app_adoption) ile aynı:
--   telefon  = geçerli cep numarası kayıtlı (5xxxxxxxxx)
--   uygulama = players.auth_uid dolu
--   davet    = uygulamada değil ve geçerli numarası var
--   kimlik   = player_verifications kaydı var
--
-- Yetki: admin her sezonu; kurucu başkan (league_owners) sezonun tüm
-- takımlarını; bölge sorumlusu yalnız kendi bölgesindeki grupların
-- takımlarını görür. Admin dışı için team_adoption_enabled açık olmalı
-- (Takım Durumu ile aynı kapı). Yetki yoksa null.
--
-- p_season_id null ise ligin en yeni aktif sezonu seçilir. seasons:
-- kullanıcının görebildiği aktif sezonlar (yaş kategorisi sezonları ayrı).
-- Eklemeli göç: mevcut hiçbir nesne değişmez; eski sürümler etkilenmez.

create or replace function public.season_status_summary(
  p_league_id uuid,
  p_season_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_admin boolean := public.is_admin();
  v_gate boolean;
  v_owner boolean;
  v_season uuid;
  v_seasons jsonb;
begin
  if v_uid is null or p_league_id is null then
    return null;
  end if;

  v_gate := coalesce((select (value #>> '{}')::boolean
                        from public.app_settings
                       where key = 'team_adoption_enabled'), false);
  if not v_admin and not v_gate then
    return null;
  end if;

  v_owner := v_admin or exists (
    select 1 from public.league_owners o
     where o.league_id = p_league_id and o.user_id = v_uid);

  -- Görülebilen aktif sezonlar (bölge sorumlusu: bölgesinde grubu olan).
  with s as (
    select s.id, s.name, s.created_at
      from public.seasons s
     where s.league_id = p_league_id
       and s.is_active
       and s.deleted_at is null
       and (v_owner or exists (
             select 1 from public.groups g
               join public.region_owners ro on ro.region_id = g.region_id
              where g.season_id = s.id
                and g.deleted_at is null
                and ro.user_id = v_uid))
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name)
                            order by created_at desc), '[]'::jsonb),
         coalesce((select id from s where id = p_season_id),
                  (select id from s order by created_at desc limit 1))
    into v_seasons, v_season
    from s;

  if v_season is null then
    return null;
  end if;

  return (
    with t as (
      select st.team_id
        from public.season_teams st
        left join public.groups g on g.id = st.group_id
       where st.season_id = v_season
         and st.withdrawn_at is null
         and (g.id is null or g.deleted_at is null)
         and (v_owner or exists (
               select 1 from public.region_owners ro
                where ro.region_id = g.region_id
                  and ro.user_id = v_uid))
    ),
    r as (
      select t.team_id,
             p.auth_uid is not null as registered,
             coalesce(public.phone_raw10(p.phone), '') ~ '^5[0-9]{9}$' as phone_ok,
             exists (select 1 from public.player_verifications v
                      where v.player_id = p.id) as verified
        from t
        join public.season_team_players stp
          on stp.season_id = v_season
         and stp.team_id = t.team_id
         and stp.is_active
        join public.players p on p.id = stp.player_id
    ),
    agg as (
      select t.team_id,
             count(r.team_id) as total,
             count(*) filter (where r.registered) as registered,
             count(*) filter (where r.phone_ok) as phone_ok,
             count(*) filter (where r.verified) as verified,
             count(*) filter (where not r.registered and r.phone_ok) as invite
        from t
        left join r on r.team_id = t.team_id
       group by t.team_id
    )
    select jsonb_build_object(
      'season_id', v_season,
      'season_name', (select s.name from public.seasons s where s.id = v_season),
      'league_name', (select l.name from public.leagues l where l.id = p_league_id),
      'seasons', v_seasons,
      'teams', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'team_id', a.team_id,
                 'name', tm.name,
                 'logo_url', coalesce(tm.logo_url, ''),
                 'total', a.total,
                 'registered', a.registered,
                 'phone_ok', a.phone_ok,
                 'verified', a.verified,
                 'invite', a.invite)
               order by tm.name)
          from agg a
          join public.teams tm on tm.id = a.team_id), '[]'::jsonb)
    )
  );
end;
$function$;

revoke all on function public.season_status_summary(uuid, uuid) from public, anon;
grant execute on function public.season_status_summary(uuid, uuid) to authenticated;
