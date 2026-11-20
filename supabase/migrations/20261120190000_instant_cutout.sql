-- Anlık dekupe (2026-11-20): turnuva fotoğrafı çekilir çekilmez telefonda
-- dekupe (arka planı silinmiş 192×240 PNG) üretilir; kontrol ekranında
-- uygunsa fotoğrafla birlikte kaydedilir.
-- * set_player_league_photo: isteğe bağlı p_cutout_url. Dekupe yalnız bizim
--   depomuzdaki players/ altından kabul edilir; player_photo_cutouts'a asıl
--   fotoğrafın adresiyle yazılır (dizilişte hemen görünür), varsa "üretilemedi"
--   kaydı silinir. Eski sürümler 4 parametreyle çağırmaya devam eder.
-- * Bölge sorumlusu da players/ klasörüne yükleyebilir (kadroda fotoğraf çek
--   yetkisi vardı, dosya yükleme izni eksikti).
-- * Futbolcu kendi turnuva fotoğrafını (self_guided_photo_enabled açıkken)
--   players/self/<uid>/ altına yükler.

create or replace function public.can_upload_media(p_folder text)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select
    (p_folder = 'posters' and (public.is_admin() or public.is_any_league_owner()))
    or (
      p_folder in ('leagues', 'teams', 'players', 'news', 'matches', 'sponsors')
      and (
        public.is_admin()
        or public.is_any_league_owner()
        or (
          p_folder = 'players'
          and (exists (select 1 from public.team_managers where user_id = auth.uid())
               or public.is_any_region_owner())
        )
        or (p_folder = 'news' and public.is_any_region_owner())
      )
    )
$function$;

drop policy if exists "media insert own league photo" on storage.objects;
create policy "media insert own league photo" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'media'
    and (storage.foldername(name))[1] = 'players'
    and (storage.foldername(name))[2] = 'self'
    and (storage.foldername(name))[3] = (auth.uid())::text
    and public.self_guided_photo_on()
  );

drop function if exists public.set_player_league_photo(uuid, uuid, uuid, text);

create function public.set_player_league_photo(
  p_player_id uuid,
  p_season_id uuid,
  p_team_id uuid,
  p_photo_url text,
  p_cutout_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_league uuid;
  v_url text := nullif(trim(coalesce(p_photo_url, '')), '');
  v_cut text := nullif(trim(coalesce(p_cutout_url, '')), '');
  v_prefix text;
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

  -- Dekupe yalnız fotoğrafla aynı depodan, players/ altından bir PNG.
  if v_cut is not null then
    v_prefix := split_part(v_url, '/storage/v1/object/public/', 1)
                || '/storage/v1/object/public/media/players/';
    if position('/storage/v1/object/public/' in v_url) = 0
       or left(v_cut, length(v_prefix)) <> v_prefix
       or right(lower(v_cut), 4) <> '.png' then
      v_cut := null;
    end if;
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

  -- Dekupe asıl fotoğrafın adresine bağlanır (izin gelince de geçerli).
  if v_cut is not null then
    insert into public.player_photo_cutouts (photo_url, cutout_url)
    values (v_url, v_cut)
    on conflict (photo_url) do update
      set cutout_url = excluded.cutout_url,
          created_at = now();
    delete from public.player_photo_cutout_skips where photo_url = v_url;
  end if;

  return jsonb_build_object(
    'visible', coalesce(v_visible, false),
    'cutout', v_cut is not null
  );
end;
$function$;

revoke all on function public.set_player_league_photo(uuid, uuid, uuid, text, text)
  from public, anon;
grant execute on function public.set_player_league_photo(uuid, uuid, uuid, text, text)
  to authenticated;

notify pgrst, 'reload schema';
