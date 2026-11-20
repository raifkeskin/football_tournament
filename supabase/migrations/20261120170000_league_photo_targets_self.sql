-- Turnuva fotoğrafı 2 (2026-11-20):
-- * photo_targets(oyuncu): oyuncu kartındaki "Turnuva fotoğrafı" için,
--   çağıranın fotoğraf ekleyebildiği turnuvalar (oyuncunun aktif kadroları;
--   her turnuvanın son aktif sezonu).
-- * self_guided_photo_enabled (app_settings, varsayılan kapalı): açıkken
--   futbolcu kendi turnuva fotoğrafını kılavuzlu kamerayla çekebilir
--   (sürüm gerektirmeden açılır / kapanır).

create or replace function public.self_guided_photo_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((select value from public.app_settings
                    where key = 'self_guided_photo_enabled'),
                  'false'::jsonb) = 'true'::jsonb
$function$;

create or replace function public.photo_targets(p_player_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with latest as (
    select distinct on (s.league_id) s.id, s.league_id
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.deleted_at is null
       and coalesce(s.is_active, true)
       and l.is_active is not false
       and coalesce(l.status, '') <> 'passive'
     order by s.league_id, s.season_year desc, s.start_date desc nulls last
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'season_id', stp.season_id,
           'team_id', stp.team_id,
           'league_id', x.league_id,
           'league_name', l.name,
           'team_name', t.name,
           'has_photo', lp.photo_url is not null,
           'team_changed', lp.photo_url is not null
                           and lp.team_id is distinct from stp.team_id
         ) order by l.name), '[]'::jsonb)
    from latest x
    join public.season_team_players stp
      on stp.season_id = x.id and stp.player_id = p_player_id
     and coalesce(stp.is_active, true)
    join public.leagues l on l.id = x.league_id
    join public.teams t on t.id = stp.team_id
    left join public.player_league_photos lp
      on lp.player_id = p_player_id and lp.league_id = x.league_id
   where auth.uid() is not null
     and (public.is_admin()
          or public.owns_season_team(stp.season_id, stp.team_id)
          or public.manages_team(stp.season_id, stp.team_id)
          or public.attendance_is_manager(stp.season_id, stp.team_id)
          or (public.self_guided_photo_on()
              and p_player_id = public.my_player_id()))
$function$;

-- Kayıt: sorumlular her zaman; futbolcu kendisi için yalnız anahtar açıkken.
create or replace function public.set_player_league_photo(
  p_player_id uuid,
  p_season_id uuid,
  p_team_id uuid,
  p_photo_url text
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_league uuid;
  v_url text := nullif(trim(coalesce(p_photo_url, '')), '');
  v_visible boolean;
begin
  if auth.uid() is null then
    raise exception 'Giriş yapmalısın.' using errcode = '42501';
  end if;
  if not (public.is_admin()
          or public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id)
          or public.attendance_is_manager(p_season_id, p_team_id)
          or (public.self_guided_photo_on()
              and p_player_id = public.my_player_id())) then
    raise exception 'Bu takımın fotoğraflarını ekleme yetkin yok.'
      using errcode = '42501';
  end if;
  if v_url is null then
    raise exception 'Fotoğraf yüklenemedi.';
  end if;
  select s.league_id into v_league
    from public.seasons s where s.id = p_season_id;
  if v_league is null then
    raise exception 'Sezon bulunamadı.';
  end if;
  if not exists (
    select 1 from public.season_team_players stp
     where stp.season_id = p_season_id
       and stp.team_id = p_team_id
       and stp.player_id = p_player_id
       and coalesce(stp.is_active, true)) then
    raise exception 'Futbolcu bu takımın kadrosunda değil.';
  end if;

  insert into public.player_league_photos
    (player_id, league_id, team_id, season_id, photo_url, created_by, updated_at)
  values
    (p_player_id, v_league, p_team_id, p_season_id, v_url, auth.uid(), now())
  on conflict (player_id, league_id) do update
    set team_id = excluded.team_id,
        season_id = excluded.season_id,
        photo_url = excluded.photo_url,
        created_by = excluded.created_by,
        updated_at = now();

  -- Genel profil fotoğrafı: fotoğraf izni yoksa tetikleyici bekletir.
  update public.players set photo_url = v_url where id = p_player_id;
  select coalesce(trim(p.photo_url), '') <> '' into v_visible
    from public.players p where p.id = p_player_id;
  return jsonb_build_object('visible', coalesce(v_visible, false));
end;
$function$;

revoke all on function public.self_guided_photo_on() from public, anon;
revoke all on function public.photo_targets(uuid) from public, anon;
grant execute on function public.self_guided_photo_on() to authenticated;
grant execute on function public.photo_targets(uuid) to authenticated;
