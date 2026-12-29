-- Turnuva bazlı profil fotoğrafı (2026-12-29).
-- Kural: bir turnuvanın ekranlarında yalnız o turnuvanın fotoğrafı
-- (player_league_photos); yoksa kişinin KENDİ yüklediği fotoğraf; o da
-- yoksa fotoğraf yok. Başka turnuvada çekilen fotoğraf kullanılmaz.
-- * players.photo_url eski uygulama sürümleri için olduğu gibi kalır; yeni
--   sütun photo_league_id bu fotoğrafın hangi turnuvanın fotoğrafı olduğunu
--   işaretler (null = kişinin kendi / eski fotoğrafı). Tetikleyici her
--   photo_url değişiminde kendisi doldurur.
-- * player_photo_in(oyuncu, turnuva): kuralı uygulayan tek fonksiyon;
--   turnuva bağlamındaki RPC'ler fotoğrafı bununla verir.
-- * Turnuva fotoğrafını yalnız yetkililer ekler (admin, kurucu, bölge,
--   takım sorumlusu); futbolcunun kendi turnuva fotoğrafı yolu kapandı.
-- * Turnuva fotoğrafı kişinin kendi fotoğrafını ezmez.
-- * Maç sonu haberi / Bugün kartı: yedek takım fotoğrafı yalnız aynı turnuvadan.
-- Performans: her oyuncu satırına 1-2 birincil anahtar araması (turnuva
-- fotoğrafı + gerekirse izin satırı); 400 satırlık listede ~1-3 ms.

-- 1) Genel fotoğrafın kaynağı ----------------------------------------------
alter table public.players add column if not exists photo_league_id uuid;
comment on column public.players.photo_league_id is
  'photo_url bir turnuva fotoğrafıysa o turnuva (player_league_photos); null = kişinin kendi fotoğrafı.';
-- Sütun izinleri sütun sütun verildi: yeni sütun okunabilir olmalı
-- (select * yapan istemciler bozulmasın). Yazma yok, tetikleyici doldurur.
grant select (photo_league_id) on public.players to anon, authenticated;

create or replace function public.players_photo_league_mark()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if tg_op = 'INSERT' or new.photo_url is distinct from old.photo_url then
    new.photo_league_id := (
      select lp.league_id from public.player_league_photos lp
       where lp.player_id = new.id
         and lp.photo_url = nullif(trim(coalesce(new.photo_url, '')), '')
       order by lp.updated_at desc
       limit 1);
  end if;
  return new;
end;
$function$;

-- İzin tetikleyicisinden (players_photo_consent_guard) sonra çalışır (ad sırası).
drop trigger if exists players_photo_league_mark on public.players;
create trigger players_photo_league_mark
  before insert or update of photo_url on public.players
  for each row execute function public.players_photo_league_mark();

-- Mevcut genel fotoğraflar: turnuva fotoğrafıysa işaretlenir.
update public.players p
   set photo_league_id = (
     select lp.league_id from public.player_league_photos lp
      where lp.player_id = p.id
        and lp.photo_url = nullif(trim(coalesce(p.photo_url, '')), '')
      order by lp.updated_at desc limit 1)
 where exists (
     select 1 from public.player_league_photos lp
      where lp.player_id = p.id
        and lp.photo_url = nullif(trim(coalesce(p.photo_url, '')), ''));

-- 2) Turnuva fotoğrafının görünürlüğü (izin tetikleyicisiyle aynı kural):
-- fotoğraf izni var ya da admin ekledi ve izin açıkça geri alınmadı.
create or replace function public.league_photo_visible(
  p_player_id uuid,
  p_created_by uuid
)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select public.player_photo_ok(p_player_id)
      or (exists (select 1 from public.admins a where a.user_id = p_created_by)
          and coalesce((
            select c.granted from public.player_consents c
             where c.player_id = p_player_id
               and c.consent_type = 'photo_publish'
             order by c.created_at desc
             limit 1), true))
$function$;

-- 3) Kural: turnuvanın fotoğrafı > kişinin kendi fotoğrafı > yok.
-- p_league_id null ise (turnuva seçili değil) yalnız kendi fotoğrafı.
create or replace function public.player_photo_in(
  p_player_id uuid,
  p_league_id uuid
)
returns text
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce(
    (select nullif(trim(lp.photo_url), '')
       from public.player_league_photos lp
      where p_league_id is not null
        and lp.player_id = p_player_id
        and lp.league_id = p_league_id
        and public.league_photo_visible(lp.player_id, lp.created_by)),
    (select nullif(trim(coalesce(p.photo_url, '')), '')
       from public.players p
      where p.id = p_player_id
        and (p.photo_league_id is null
             or p.photo_league_id = p_league_id)))
$function$;

-- 4) Uygulama için turnuvanın fotoğraf haritası {oyuncu: adres}; uygulama
-- önbelleğe alır (data_versions 'player_league_photos').
create or replace function public.league_player_photos(p_league_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce(jsonb_object_agg(lp.player_id, lp.photo_url), '{}'::jsonb)
    from public.player_league_photos lp
   where lp.league_id = p_league_id
     and public.can_view_league(p_league_id)
     and public.league_photo_visible(lp.player_id, lp.created_by)
$function$;

create index if not exists player_league_photos_league_idx
  on public.player_league_photos (league_id);

drop trigger if exists data_version on public.player_league_photos;
create trigger data_version
  after insert or delete or update on public.player_league_photos
  for each row execute function public.bump_data_version('season');

revoke all on function public.players_photo_league_mark() from public, anon, authenticated;
revoke all on function public.league_photo_visible(uuid, uuid) from public;
revoke all on function public.player_photo_in(uuid, uuid) from public;
revoke all on function public.league_player_photos(uuid) from public;
grant execute on function public.league_photo_visible(uuid, uuid) to anon, authenticated;
grant execute on function public.player_photo_in(uuid, uuid) to anon, authenticated;
grant execute on function public.league_player_photos(uuid) to anon, authenticated;

-- 5) Turnuva fotoğrafı yetkisi (kendi turnuva fotoğrafı yolu kapandı) ve
-- kişinin kendi fotoğrafını ezmeme.
CREATE OR REPLACE FUNCTION public.photo_targets(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          or public.attendance_is_manager(stp.season_id, stp.team_id))
$function$;

CREATE OR REPLACE FUNCTION public.player_league_photo_list(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
             or public.attendance_is_manager(stp.season_id, stp.team_id)) as can_edit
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

CREATE OR REPLACE FUNCTION public.set_player_league_photo(p_player_id uuid, p_season_id uuid, p_team_id uuid, p_photo_url text, p_cutout_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          or public.attendance_is_manager(p_season_id, p_team_id)) then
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

  -- Genel fotoğraf (eski sürümler ve turnuva dışı yerler): kişinin kendi
  -- fotoğrafı varsa ona dokunulmaz; yoksa son turnuva fotoğrafı olur ve
  -- players_photo_league_mark hangi turnuvadan geldiğini işaretler.
  -- Fotoğraf izni yoksa mevcut tetikleyici bekletir; bekleyen kendi
  -- fotoğrafının yerine de geçmez.
  update public.players p set photo_url = v_url
   where p.id = p_player_id
     and (coalesce(trim(p.photo_url), '') = '' or p.photo_league_id is not null)
     and not exists (
       select 1 from public.player_photo_hold h
        where h.player_id = p.id
          and not exists (select 1 from public.player_league_photos o
                           where o.player_id = h.player_id
                             and o.photo_url = h.photo_url));
  v_visible := public.league_photo_visible(p_player_id, auth.uid());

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

-- 6) Turnuva bağlamındaki ekranlar: fotoğraf player_photo_in ile (maç detayı,
-- web sitesi, maç özeti, gol/rekor listeleri, yayın kağıdı, katılım, videolar,
-- Dev Randevu, transferler, Maç Masası, arama: seçili turnuvaya göre).
-- Haber / Bugün kartı: yedek takım fotoğrafı yalnız aynı turnuvadan.
-- Kullanımdaki turnuva fotoğrafının dosyası depodan silinemez (media_file_in_use).
CREATE OR REPLACE FUNCTION public.match_detail_bundle(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with m as (
    select x.* from public.matches x where x.id = p_match_id
  ),
  sides as (
    select t.team_id
      from m, lateral (values (m.home_team_id), (m.away_team_id)) t(team_id)
     where t.team_id is not null
  ),
  names as (
    select p.id,
           nullif(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), '')), '') as full_name
      from public.players p
     where p.id in (select e.player_id from public.match_events e where e.match_id = p_match_id
                    union select e.assist_player_id from public.match_events e where e.match_id = p_match_id
                    union select e.sub_in_player_id from public.match_events e where e.match_id = p_match_id)
  )
  select case when not exists (select 1 from m) then null else jsonb_build_object(
    'match', (select to_jsonb(m) from m),
    'events', coalesce((
      select jsonb_agg(
               to_jsonb(e) || jsonb_strip_nulls(jsonb_build_object(
                 'player_name', (select n.full_name from names n where n.id = e.player_id),
                 'assist_player_name', (select n.full_name from names n where n.id = e.assist_player_id),
                 'sub_in_player_name', (select n.full_name from names n where n.id = e.sub_in_player_id)))
               order by e.minute)
        from public.match_events e
       where e.match_id = p_match_id), '[]'::jsonb),
    'rosters', coalesce((
      select jsonb_agg(to_jsonb(r))
        from public.match_rosters r
       where r.match_id = p_match_id), '[]'::jsonb),
    'media', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.created_at desc)
        from public.match_media x
       where x.match_id = p_match_id), '[]'::jsonb),
    'highlights', coalesce((
      select jsonb_agg(to_jsonb(h) order by h.start_sec)
        from public.match_highlights h
       where h.match_id = p_match_id and h.status <> 'rejected'), '[]'::jsonb),
    'moments', public.key_moments_json(p_match_id),
    'settings', (
      select jsonb_build_object(
               'match_period_duration', s.match_period_duration,
               'track_goal_minutes', s.track_goal_minutes,
               'ai_esame_enabled', s.ai_esame_enabled,
               'ai_clips_enabled', s.ai_clips_enabled,
               'assistant_referees_enabled', s.assistant_referees_enabled,
               'rolling_subs', s.rolling_subs,
               'referees_tracked', s.referees_tracked)
        from public.seasons s
       where s.id = (select m.season_id from m)),
    -- Takım başına: sezon kadrosu (aktif) ve maçın esamesindeki oyuncular
    -- (sonradan takımdan ayrılan da görünsün). Satır biçimi uygulamadaki
    -- `jersey_number, players!inner(...)` sorgusuyla aynı.
    'players', coalesce((
      select jsonb_object_agg(sd.team_id, jsonb_build_object(
        'squad', coalesce((
          select jsonb_agg(jsonb_build_object(
                   'jersey_number', stp.jersey_number,
                   'players', (select to_jsonb(q) from (
                      select p.id, p.name, p.surname, p.birth_year,
                             p.preferred_foot, p.main_position, p.sub_position,
                             public.player_photo_in(p.id, (select m.league_id from m)) as photo_url, p.height, p.weight, p.auth_uid,
                             p.created_at, p.updated_at) q)))
            from public.season_team_players stp
            join public.players p on p.id = stp.player_id
           where stp.team_id = sd.team_id
             and stp.season_id = (select m.season_id from m)
             and stp.is_active), '[]'::jsonb),
        'played', coalesce((
          select jsonb_agg(jsonb_build_object(
                   'jersey_number', r.jersey_number,
                   'players', (select to_jsonb(q) from (
                      select p.id, p.name, p.surname, p.birth_year,
                             p.preferred_foot, p.main_position, p.sub_position,
                             public.player_photo_in(p.id, (select m.league_id from m)) as photo_url, p.height, p.weight, p.auth_uid,
                             p.created_at, p.updated_at) q)))
            from public.match_rosters r
            join public.players p on p.id = r.player_id
           where r.match_id = p_match_id
             and r.team_id = sd.team_id), '[]'::jsonb)))
        from sides sd), '{}'::jsonb)
  ) end;
$function$;

CREATE OR REPLACE FUNCTION public.public_match(p_slug text, p_match uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_m public.matches%rowtype;
  v_per int;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;
  select x.* into v_m from public.matches x
    join public.seasons s on s.id = x.season_id
   where x.id = p_match
     and s.league_id = v_league.id
     and s.deleted_at is null
     and x.deleted_at is null
     and x.billing_hold is not true
     and (x.group_id is null or x.group_id not in (select public.passive_group_ids()));
  if not found then
    return null;
  end if;
  select s.match_period_duration into v_per from public.seasons s where s.id = v_m.season_id;

  return jsonb_build_object(
    'period', v_per,
    'ab', v_m.abandoned_minute, 'abr', v_m.abandon_reason,
    'dec', v_m.abandon_decision, 'abn', v_m.abandon_note,
    'youtube', nullif(trim(coalesce(v_m.youtube_url, '')), ''),
    'hf', v_m.home_formation, 'af', v_m.away_formation,
    'events', coalesce((select jsonb_agg(jsonb_build_object(
        'type', e.event_type, 'min', e.minute, 'add', e.added_minute, 'team', e.team_id,
        'own', coalesce(e.is_own_goal, false), 'pen', coalesce(e.is_penalty, false),
        'p', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'x', nullif(trim(coalesce(x.name, '') || ' ' || coalesce(x.surname, '')), ''),
        'in', nullif(trim(coalesce(i.name, '') || ' ' || coalesce(i.surname, '')), ''),
        'pid', e.player_id, 'xid', e.assist_player_id, 'iid', e.sub_in_player_id)
        order by e.minute nulls last, e.added_minute nulls first, e.created_at)
        from public.match_events e
        left join public.players p on p.id = e.player_id
        left join public.players x on x.id = e.assist_player_id
        left join public.players i on i.id = e.sub_in_player_id
       where e.match_id = v_m.id
         and e.event_type in ('goal', 'yellow_card', 'red_card', 'substitution')), '[]'::jsonb),
    'rosters', coalesce((select jsonb_agg(jsonb_build_object(
        'id', r.player_id, 'team', r.team_id, 'xi', coalesce(r.is_starting, false),
        'no', r.jersey_number, 'cap', coalesce(r.is_captain, false), 'slot', r.pos_x,
        'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'pos', concat_ws(' ', p.main_position, p.sub_position),
        'photo', ph.url,
        'cut', pc.cutout_url)
        order by r.list_order nulls last, r.created_at)
        from public.match_rosters r
        join public.players p on p.id = r.player_id
        cross join lateral (select public.player_photo_in(p.id, v_league.id) as url) ph
          left join public.player_photo_cutouts pc on pc.photo_url = ph.url
       where r.match_id = v_m.id), '[]'::jsonb),
    'stats', coalesce((select jsonb_object_agg(ms.stat, jsonb_build_array(ms.home, ms.away))
        from public.match_stats ms where ms.match_id = v_m.id and ms.period = 'full'), '{}'::jsonb),
    'clips', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', c.kind, 'min', c.minute, 'team', c.team_id,
        'p', nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
        'video', c.clip_url, 'story', c.story_url)
        order by c.minute nulls last, c.created_at)
        from public.match_clips c
        left join public.players p on p.id = c.player_id
       where c.match_id = v_m.id and c.status = 'approved' and c.clip_url is not null), '[]'::jsonb),
    'photos', coalesce((select jsonb_agg(mm.url order by mm.created_at)
        from public.match_media mm
       where mm.match_id = v_m.id and mm.media_type in ('Önemli An', 'Takım Fotosu')
         and mm.url ~* '^https://'), '[]'::jsonb)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.public_team(p_slug text, p_team uuid, p_season uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;
  select * into v_season from public.seasons s
   where s.league_id = v_league.id
     and s.deleted_at is null
     and (case when p_season is null then s.is_active is not false else s.id = p_season end)
   order by s.is_default desc nulls last,
            (exists (select 1 from public.matches m
                      where m.season_id = s.id and m.deleted_at is null)) desc,
            s.start_date desc nulls last,
            s.created_at desc
   limit 1;
  if not found then
    return null;
  end if;

  return (
    with vm as (
      select x.* from public.matches x
       where x.season_id = v_season.id
         and x.deleted_at is null
         and x.billing_hold is not true
         and (x.group_id is null or x.group_id not in (select public.passive_group_ids()))
         and p_team in (x.home_team_id, x.away_team_id)
    ),
    done as (
      select * from vm
       where (vm.status::text = 'finished' or vm.is_completed is true)
         and coalesce(vm.status::text, '') not in ('cancelled', 'postponed')
         and vm.abandon_decision is distinct from 'hukmen'
    ),
    sq as (
      select distinct on (stp.player_id) stp.player_id, stp.jersey_number
        from public.season_team_players stp
       where stp.season_id = v_season.id and stp.team_id = p_team and stp.is_active is not false
       order by stp.player_id, stp.updated_at desc nulls last
    ),
    ap as (
      select u.player_id, count(distinct u.match_id) as n from (
        select r.player_id, r.match_id from public.match_rosters r
         where r.match_id in (select id from done) and r.team_id = p_team
           and (r.is_starting or not exists (select 1 from public.match_rosters r2
                 where r2.match_id = r.match_id and r2.team_id = r.team_id and r2.is_starting))
        union select e.player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.team_id = p_team and e.player_id is not null
        union select e.sub_in_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.team_id = p_team and e.sub_in_player_id is not null
        union select e.assist_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.team_id = p_team and e.assist_player_id is not null
      ) u group by u.player_id
    ),
    ev as (
      select e.player_id,
             count(*) filter (where e.event_type = 'goal' and e.is_own_goal is not true) as g,
             count(*) filter (where e.event_type = 'yellow_card') as y,
             count(*) filter (where e.event_type = 'red_card') as r,
             count(*) filter (where e.event_type = 'man_of_the_match') as mm
        from public.match_events e
       where e.match_id in (select id from done) and e.team_id = p_team and e.player_id is not null
       group by e.player_id
    ),
    asi as (
      select e.assist_player_id as player_id, count(*) as n
        from public.match_events e
       where e.match_id in (select id from done) and e.team_id = p_team
         and e.event_type = 'goal' and e.is_own_goal is not true and e.assist_player_id is not null
       group by e.assist_player_id
    ),
    ids as (
      select sq.player_id from sq union select ap.player_id from ap
    )
    select jsonb_build_object(
      'id', p_team,
      'season', v_season.id,
      'motm', coalesce(v_season.motm_tracked, false),
      'players', coalesce((select jsonb_agg(jsonb_build_object(
          'id', p.id,
          'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
          'no', sq.jersey_number,
          'pos', concat_ws(' ', p.main_position, p.sub_position),
          'photo', ph.url,
          'cut', pc.cutout_url,
          'cur', sq.player_id is not null,
          'm', coalesce(ap.n, 0), 'g', coalesce(ev.g, 0), 'a', coalesce(asi.n, 0),
          'y', coalesce(ev.y, 0), 'r', coalesce(ev.r, 0),
          'mm', case when v_season.motm_tracked then coalesce(ev.mm, 0) end)
          order by sq.jersey_number nulls last, p.name)
          from ids
          join public.players p on p.id = ids.player_id
          left join sq on sq.player_id = ids.player_id
          left join ap on ap.player_id = ids.player_id
          left join ev on ev.player_id = ids.player_id
          left join asi on asi.player_id = ids.player_id
          cross join lateral (select public.player_photo_in(p.id, v_league.id) as url) ph
          left join public.player_photo_cutouts pc on pc.photo_url = ph.url), '[]'::jsonb),
      'videos', case when public.video_news_visible('interviews', v_season.id) then coalesce((
          select jsonb_agg(jsonb_build_object(
                   'id', v.id, 'code', v.code, 'url', v.url, 'cover', v.cover_url,
                   'kind', v.kind, 'title', v.title, 'at', v.created_at,
                   'm', v.match_id, 'h', vm.home_team_id, 'a', vm.away_team_id, 'team', v.team_id,
                   'ppl', (select jsonb_agg(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')))
                             from public.video_players vp join public.players p on p.id = vp.player_id
                            where vp.video_id = v.id))
                   order by v.created_at desc)
            from public.videos v
            join vm on vm.id = v.match_id
           where v.season_id = v_season.id and v.kind in ('pre', 'post')
             and nullif(trim(coalesce(v.code, '')), '') is not null
             and (v.team_id is null or v.team_id = p_team)), '[]'::jsonb) else '[]'::jsonb end,
      'photos', coalesce((select jsonb_agg(jsonb_build_object('url', x.url, 'm', x.match_id) order by x.created_at desc)
          from (select mm.url, mm.match_id, mm.created_at
                  from public.match_media mm
                 where mm.match_id in (select id from vm)
                   and mm.media_type in ('Önemli An', 'Takım Fotosu')
                   and mm.url ~* '^https://'
                 order by mm.created_at desc
                 limit 48) x), '[]'::jsonb)
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.public_site(p_slug text, p_season uuid DEFAULT NULL::uuid, p_region uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
  v_groups jsonb := '[]'::jsonb;
  v_rule text[];
  v_order uuid[];
  v_region uuid;
  g record;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;

  select * into v_season from public.seasons s
   where s.league_id = v_league.id
     and s.deleted_at is null
     and (case when p_season is null then s.is_active is not false else s.id = p_season end)
   order by s.is_default desc nulls last,
            (exists (select 1 from public.matches m
                      where m.season_id = s.id and m.deleted_at is null)) desc,
            s.start_date desc nulls last,
            s.created_at desc
   limit 1;
  if not found then
    return jsonb_build_object('league', jsonb_build_object(
      'name', v_league.name, 'short_name', v_league.short_name,
      'logo_url', v_league.logo_url, 'color', v_league.theme_primary));
  end if;

  v_rule := array['p'] || public.season_standings_rule(v_season.id);

  -- Bölge seçimi: yalnız bu sezonun pasif olmayan bölgesi geçerli.
  select r.id into v_region from public.season_regions r
   where r.id = p_region and r.season_id = v_season.id
     and r.id not in (select public.passive_region_ids());

  -- Gruplar (pasif bölgedekiler hariç) ve her birinin puan tablosu.
  for g in
    select gr.id, gr.name, r.name as region
      from public.groups gr
      left join public.season_regions r on r.id = gr.region_id
     where gr.season_id = v_season.id
       and gr.deleted_at is null
       and gr.id not in (select public.passive_group_ids())
       and (v_region is null or gr.region_id = v_region)
     order by r.sort_order nulls first, r.name nulls first, gr.name
  loop
    with gm as (
      select x.home_team_id as h, x.away_team_id as a
        from public.matches x
       where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
    )
    select public.standings_sort(array(
             select t from (
               select gm.h as t from gm union select gm.a from gm
               union select st.team_id from public.season_teams st where st.group_id = g.id
             ) u where t is not null),
           v_rule, g.id)
      into v_order;

    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'id', g.id,
      'name', g.name,
      'region', g.region,
      'rows', coalesce((
        with done as (
          select x.home_team_id as h, x.away_team_id as a,
                 coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws,
                 x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and (x.status::text = 'finished' or x.is_completed is true)
             and coalesce(x.status::text, '') not in ('cancelled', 'postponed')
          -- Çift hükmen: iki takım da 0–3 mağlup (karşı taraf boş kimlik).
          union all
          select x.home_team_id, '00000000-0000-0000-0000-000000000000'::uuid, 0, 3, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
          union all
          select '00000000-0000-0000-0000-000000000000'::uuid, x.away_team_id, 3, 0, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
        ),
        per as (
          select o.t, o.pos, d.*,
                 case when (d.h = o.t and d.hs > d.aws) or (d.a = o.t and d.aws > d.hs) then 'G'
                      when d.hs = d.aws then 'B' else 'M' end as res,
                 row_number() over (partition by o.t
                   order by d.match_date desc nulls last, d.match_time desc nulls last, d.week desc nulls last) as rn
            from unnest(v_order) with ordinality o(t, pos)
            join done d on o.t in (d.h, d.a)
        )
        select jsonb_agg(jsonb_build_object(
                 'team', o.t,
                 'o', (select count(*) from per where per.t = o.t),
                 'g', (select count(*) from per where per.t = o.t and per.res = 'G'),
                 'b', (select count(*) from per where per.t = o.t and per.res = 'B'),
                 'm', (select count(*) from per where per.t = o.t and per.res = 'M'),
                 'ag', (select coalesce(sum(case when per.h = o.t then per.hs else per.aws end), 0) from per where per.t = o.t),
                 'yg', (select coalesce(sum(case when per.h = o.t then per.aws else per.hs end), 0) from per where per.t = o.t),
                 'p', (select coalesce(sum(case per.res when 'G' then 3 when 'B' then 1 else 0 end), 0) from per where per.t = o.t),
                 'form', (select coalesce(string_agg(per.res, '' order by per.rn desc), '') from per where per.t = o.t and per.rn <= 5)
               ) order by o.pos)
          from unnest(v_order) with ordinality o(t, pos)
      ), '[]'::jsonb)
    ));
  end loop;

  return (
    with vm as (
      -- Görünen maçlar: silinmemiş, ödeme bekletmesinde olmayan, pasif
      -- bölgede olmayan.
      select x.*
        from public.matches x
       where x.season_id = v_season.id
         and x.deleted_at is null
         and x.billing_hold is not true
         and (x.group_id is null or x.group_id not in (select public.passive_group_ids()))
         and (v_region is null or x.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
    ),
    vt as (
      select distinct t.id, t.name, t.short_name, t.logo_url, t.first_color
        from public.teams t
       where t.id in (select st.team_id from public.season_teams st where st.season_id = v_season.id
                        and (st.group_id is null or st.group_id not in (select public.passive_group_ids()))
                        and (v_region is null or st.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
                      union select vm.home_team_id from vm union select vm.away_team_id from vm)
    ),
    ev as (
      select case
               when e.event_type = 'goal' and e.is_own_goal is not true then 'goals'
               when e.event_type = 'man_of_the_match' and v_season.motm_tracked then 'motm'
               when e.event_type = 'yellow_card' then 'yellow'
               when e.event_type = 'red_card' then 'red'
             end as k,
             e.player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
         and vm.abandon_decision is distinct from 'hukmen'
       where e.player_id is not null
      union all
      select 'assists', e.assist_player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
         and vm.abandon_decision is distinct from 'hukmen'
       where e.event_type = 'goal' and e.is_own_goal is not true
         and e.assist_player_id is not null
    ),
    agg0 as (
      select ev.k, ev.player_id, count(*) as n, (array_agg(ev.team_id))[1] as et
        from ev
       where ev.k is not null
       group by ev.k, ev.player_id
    ),
    done as (
      select * from vm
       where (vm.status::text = 'finished' or vm.is_completed is true)
         and coalesce(vm.status::text, '') not in ('cancelled', 'postponed')
    ),
    -- Oynadığı maç: ilk 11, oyuna giren ya da olayı olan; ilk 11'i girilmemiş
    -- takımda kadrodaki herkes. Hükmen maç sayılmaz.
    apps as (
      select u.player_id, count(distinct u.match_id) as n from (
        select r.player_id, r.match_id from public.match_rosters r
         where r.match_id in (select id from done)
           and (r.is_starting or not exists (select 1 from public.match_rosters r2
                 where r2.match_id = r.match_id and r2.team_id = r.team_id and r2.is_starting))
        union select e.player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.player_id is not null
        union select e.sub_in_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.sub_in_player_id is not null
        union select e.assist_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.assist_player_id is not null
      ) u
      join done on done.id = u.match_id and done.abandon_decision is distinct from 'hukmen'
      where u.player_id in (select agg0.player_id from agg0)
      group by u.player_id
    ),
    -- Takımın puan tablosundaki sırası (eşitlik bozmak için).
    tpos as (
      select (r.x->>'team')::uuid as t, min(r.i) as pos
        from jsonb_array_elements(v_groups) gg(j),
             jsonb_array_elements(gg.j->'rows') with ordinality r(x, i)
       group by 1
    ),
    agg1 as (
      select agg0.*,
             -- Futbolcu turnuvadaki aktif takımıyla görünür.
             coalesce((select stp.team_id from public.season_team_players stp
                        where stp.season_id = v_season.id and stp.player_id = agg0.player_id
                          and stp.is_active is not false
                        order by stp.updated_at desc nulls last limit 1), agg0.et) as team_id
        from agg0
    ),
    -- Uygulamadaki İstatistik ekranıyla aynı sıra (tek 1.): değer → (sarı
    -- kartta kırmızısı çok olan) → az maçta yapan → takımı puan tablosunda
    -- üstte olan → ad.
    top as (
      select * from (
        select agg1.*,
               row_number() over (partition by agg1.k order by agg1.n desc,
                 case when agg1.k = 'yellow' then (select count(*) from ev e2
                   where e2.k = 'red' and e2.player_id = agg1.player_id) end desc nulls last,
                 coalesce(ap.n, 0),
                 coalesce(tp.pos, 999),
                 trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) collate "C",
                 agg1.player_id) as rn
          from agg1
          left join apps ap on ap.player_id = agg1.player_id
          left join tpos tp on tp.t = agg1.team_id
          left join public.players p on p.id = agg1.player_id
      ) z
       where z.rn <= 20
    )
    select jsonb_build_object(
      'league', jsonb_build_object(
        'name', v_league.name,
        'short_name', v_league.short_name,
        'logo_url', v_league.logo_url,
        'color', v_league.theme_primary,
        'color2', v_league.theme_secondary,
        'instagram', v_league.instagram_url,
        'facebook', v_league.facebook_url,
        'youtube', v_league.youtube_url,
        'website', v_league.website_url,
        'private', coalesce(v_league.is_private, false)),
      'season', jsonb_build_object(
        'id', v_season.id,
        'name', v_season.name,
        'subtitle', v_season.subtitle,
        'city', v_season.city,
        'start', v_season.start_date,
        'end', v_season.end_date,
        'period', v_season.match_period_duration,
        'format', v_season.league_format,
        'rule', to_jsonb(v_rule[2:]),
        'motm', coalesce(v_season.motm_tracked, false),
        'y', extract(year from coalesce(v_season.start_date, v_season.created_at::date))::int),
      'region', v_region,
      'regions', coalesce((
        select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name,
                 'n', (select count(*) from public.matches m join public.groups gr on gr.id = m.group_id
                        where gr.region_id = r.id and m.season_id = v_season.id and m.deleted_at is null
                          and m.billing_hold is not true and coalesce(m.status::text, '') <> 'cancelled'))
                 order by r.sort_order nulls last, r.name)
          from public.season_regions r
         where r.season_id = v_season.id
           and r.id not in (select public.passive_region_ids())), '[]'::jsonb),
      'seasons', coalesce((
        select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
                           'y', extract(year from coalesce(s.start_date, s.created_at::date))::int)
                         order by s.start_date desc nulls last, s.created_at desc)
          from public.seasons s
         where s.league_id = v_league.id and s.deleted_at is null and s.is_active is not false
           and exists (select 1 from public.season_teams st where st.season_id = s.id)), '[]'::jsonb),
      'stats', jsonb_build_object(
        'teams', (select count(*) from vt),
        'players', (select count(distinct stp.player_id) from public.season_team_players stp
                     where stp.season_id = v_season.id and stp.is_active is not false
                       and stp.team_id in (select vt.id from vt)),
        'matches', (select count(*) from vm where coalesce(vm.status::text, '') <> 'cancelled'),
        'played', (select count(*) from done),
        'goals', (select coalesce(sum(coalesce(done.home_score, 0) + coalesce(done.away_score, 0)), 0) from done)),
      'teams', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vt.id, 'name', vt.name, 'short', vt.short_name,
          'logo', vt.logo_url, 'color', vt.first_color) order by lower(vt.name)) from vt), '[]'::jsonb),
      'groups', v_groups,
      'matches', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vm.id, 'w', vm.week, 'd', vm.match_date, 't', vm.match_time,
          's', vm.status, 'done', (vm.status::text = 'finished' or vm.is_completed is true),
          'h', vm.home_team_id, 'a', vm.away_team_id,
          'hs', vm.home_score, 'as', vm.away_score,
          'hp', vm.home_pens, 'ap', vm.away_pens,
          'g', vm.group_id, 'cup', vm.cup_name, 'round', vm.cup_round,
          'pitch', (select p.name from public.pitches p where p.id = vm.pitch_id),
          'ko', vm.kickoff_at, 'sh', vm.second_half_at, 'et', vm.extra_time_at,
          'tb', public.is_shootout_tiebreak(vm.tiebreak),
          'ab', vm.abandoned_minute, 'abr', vm.abandon_reason,
          'dec', vm.abandon_decision, 'win', vm.abandon_winner_id, 'abn', vm.abandon_note,
          'fh', vm.abandon_field_home, 'fa', vm.abandon_field_away, 'rp', vm.abandon_replay_id)
          order by vm.match_date nulls last, vm.match_time nulls last, vm.week) from vm), '[]'::jsonb),
      'boards', coalesce((select jsonb_object_agg(b.k, b.list) from (
          select top.k, jsonb_agg(jsonb_build_object(
                   'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                   'team', top.team_id, 'n', top.n,
                   'm', (select apps.n from apps where apps.player_id = top.player_id),
                   'photo', ph.url,
                   'cut', pc.cutout_url) order by top.rn) as list
            from top join public.players p on p.id = top.player_id
            cross join lateral (select public.player_photo_in(p.id, v_league.id) as url) ph
          left join public.player_photo_cutouts pc on pc.photo_url = ph.url
           group by top.k) b), '{}'::jsonb),
      'cards', coalesce((select jsonb_agg(jsonb_build_object('team', c.team_id, 'y', c.y, 'r', c.r))
          from (select e.team_id,
                       count(*) filter (where e.event_type = 'yellow_card') as y,
                       count(*) filter (where e.event_type = 'red_card') as r
                  from public.match_events e join vm on vm.id = e.match_id
                 and coalesce(vm.status::text, '') <> 'cancelled'
                 and vm.abandon_decision is distinct from 'hukmen'
                 where e.event_type in ('yellow_card', 'red_card') and e.team_id is not null
                 group by e.team_id) c), '[]'::jsonb),
      'sponsors', coalesce((select jsonb_agg(jsonb_build_object(
          'name', sp.name, 'logo', sp.logo_url, 'link', sp.link_url, 'tier', sp.tier,
          'dark', sp.logo_dark_bg) order by sp.tier, sp.sort_order nulls last, sp.name)
          from public.sponsors sp
         where sp.league_id = v_league.id and sp.is_active is not false
           and nullif(trim(coalesce(sp.logo_url, '')), '') is not null), '[]'::jsonb),
      'week_goals', coalesce((
        with gc as (
          select c.*, vm.week as w
            from public.match_clips c
            join vm on vm.id = c.match_id
           where c.kind = 'goal' and c.status = 'approved'
             and coalesce(c.story_url, c.clip_url) is not null
             and coalesce(vm.status::text, '') <> 'cancelled'
             and vm.abandon_decision is distinct from 'hukmen'
        ), lw as (select max(gc.w) as w from gc)
        select jsonb_build_object('week', lw.w, 'list', jsonb_agg(jsonb_build_object(
                 'm', gc.match_id, 'min', gc.minute, 'team', gc.team_id,
                 'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                 'photo', ph.url,
                 'cut', pc.cutout_url,
                 'video', coalesce(gc.clip_url, gc.story_url))   -- sitede yatay kesit (geniş ekran)
                 order by gc.minute nulls last))
          from (select gx.* from gc gx where gx.w = (select max(gy.w) from gc gy)) gc cross join lw
          left join public.players p on p.id = gc.player_id
          cross join lateral (select public.player_photo_in(p.id, v_league.id) as url) ph
          left join public.player_photo_cutouts pc on pc.photo_url = ph.url
         where gc.w = lw.w
         group by lw.w), 'null'::jsonb),
      'awards', (
        select jsonb_build_object('id', n.id, 'week', n.auto_data->'week', 'list', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'kind', a->>'kind',
                          'name', a#>>'{player,name}',
                          'team', a#>>'{team,name}', 'logo', a#>>'{team,logo}',
                          'photo', coalesce(nullif(a->>'photo', ''), nullif(a#>>'{player,photo}', '')),
                          'stats', a->'stats',
                          -- Haftanın Golü: sitede kartına basınca gol videosu.
                          'video', coalesce(nullif(a#>>'{clip,clip_url}', ''), nullif(a#>>'{clip,story_url}', '')))), '[]'::jsonb)
                   from jsonb_array_elements(n.auto_data->'awards') a))
          from public.news n
         where n.season_id = v_season.id and n.auto_kind = 'week_awards'
           and n.is_published and n.auto_hidden is not true
           and (n.publish_until is null or n.publish_until > now())
           and (n.pending_until is null or n.pending_until <= now())
           and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
           and (v_region is null or n.region_id is null or n.region_id = v_region)
         order by n.created_at desc limit 1),
      'news', coalesce((select jsonb_agg(x.j order by x.created_at desc) from (
          select n.created_at, jsonb_build_object(
                   'id', n.id,
                   'title', coalesce(nullif(trim(n.headline), ''),
                                     split_part(trim(coalesce(n.article, n.content, '')), E'\n', 1)),
                   'img', n.image_urls[1],
                   'at', n.created_at,
                   'kind', n.auto_kind) as j
            from public.news n
           where n.season_id = v_season.id
             and n.is_published
             and (n.publish_until is null or n.publish_until > now())
             and (n.pending_until is null or n.pending_until <= now())
             and n.auto_hidden is not true
             and coalesce(n.auto_kind, '') not in ('poll', 'interviews', 'video')
             and coalesce(cardinality(n.image_urls), 0) > 0
             and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
           and (v_region is null or n.region_id is null or n.region_id = v_region)
           order by n.created_at desc
           limit 4) x), '[]'::jsonb),
      -- Röportajlar (maç önü / sonu videoları), en yeniden.
      'interviews', case when public.video_news_visible('interviews', v_season.id) then coalesce((
          select jsonb_agg(x.j order by x.created_at desc) from (
            select v.created_at, jsonb_build_object(
                     'id', v.id, 'code', v.code, 'url', v.url, 'cover', v.cover_url,
                     'kind', v.kind, 'title', v.title, 'at', v.created_at,
                     'm', v.match_id, 'h', vm.home_team_id, 'a', vm.away_team_id,
                     'team', v.team_id,
                     'ppl', (select jsonb_agg(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')))
                               from public.video_players vp join public.players p on p.id = vp.player_id
                              where vp.video_id = v.id)) as j
              from public.videos v
              join vm on vm.id = v.match_id
             where v.season_id = v_season.id and v.kind in ('pre', 'post')
               and nullif(trim(coalesce(v.code, '')), '') is not null
             order by v.created_at desc
             limit 12) x), '[]'::jsonb) else '[]'::jsonb end
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.match_summary(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with m as (
    select x.* from public.matches x where x.id = p_match_id and x.deleted_at is null
  ),
  ev as (
    select e.id, e.team_id, e.minute, e.is_own_goal,
           row_number() over (order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n
      from public.match_events e
     where e.match_id = p_match_id and e.event_type = 'goal'
  ),
  items as (
    select h.id, 'goal' as kind, h.minute, h.added_minute, h.start_sec,
           h.story_url, h.clip_url, coalesce(h.player_id, e.player_id) as pid, h.team_id,
           coalesce(e.is_own_goal, false) as own_goal, coalesce(e.is_penalty, false) as penalty,
           h.like_count as likes, h.comment_count as comments,
           exists (select 1 from public.goal_likes gl
                    where gl.highlight_id = h.id and gl.user_id = auth.uid()) as liked,
           null::text as m_label, null::text as m_color, null::text as m_icon,
           coalesce((select ev.n from ev where ev.id = h.match_event_id),
                    (select max(ev.n) from ev where ev.minute <= coalesce(h.minute, -1)),
                    0) as upto
      from public.match_highlights h
      left join public.match_events e on e.id = h.match_event_id
     where h.match_id = p_match_id and h.kind = 'goal' and h.status = 'approved'
       and (coalesce(h.story_url, '') <> '' or coalesce(h.clip_url, '') <> '')
    union all
    select k.id, 'moment', k.minute, k.added_minute, k.start_sec,
           k.story_url, k.clip_url, k.player_id, k.team_id, false, false,
           k.like_count, k.comment_count,
           exists (select 1 from public.goal_likes gl
                    where gl.highlight_id = k.id and gl.user_id = auth.uid()),
           coalesce(t->>'display', t->>'label', 'Önemli An'), t->>'color', coalesce(t->>'icon', 'star'),
           null
      from public.match_clips k
      left join lateral (
        select t from public.app_settings a, jsonb_array_elements(a.value) t
         where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
           and t->>'key' = k.kind limit 1) ty on true
     where k.match_id = p_match_id and k.kind <> 'goal' and k.status = 'approved'
       and (coalesce(k.story_url, '') <> '' or coalesce(k.clip_url, '') <> '')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'kind', i.kind, 'match_id', m.id, 'week', m.week,
           'story_url', i.story_url, 'clip_url', i.clip_url,
           'minute', i.minute, 'added', i.added_minute,
           'player_id', i.pid,
           'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           'photo', public.player_photo_in(p.id, m.league_id),
           'cutout', (select c.cutout_url from public.player_photo_cutouts c
                       where c.photo_url = public.player_photo_in(p.id, m.league_id) limit 1),
           'own_goal', i.own_goal, 'penalty', i.penalty,
           'team_id', i.team_id, 'team', st.name, 'team_logo', st.logo_url,
           'team_color', st.first_color, 'team_color2', st.second_color,
           'home_id', m.home_team_id, 'away_id', m.away_team_id,
           'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
           'hs', m.home_score, 'as', m.away_score,
           'rh', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.home_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'ra', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.away_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'likes', i.likes, 'comments', i.comments, 'liked', i.liked,
           'moment_label', i.m_label, 'moment_color', i.m_color, 'moment_icon', i.m_icon)
           -- Aynı pozisyon (ör. aynı anda iki kırmızı) şeritte tek kart olur.
           || jsonb_build_object('start_sec', i.start_sec)
         order by (i.minute is null), i.minute, coalesce(i.added_minute, 0), i.start_sec), '[]'::jsonb)
    from items i
    cross join m
    left join public.players p on p.id = i.pid
    left join public.teams st on st.id = i.team_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
$function$;

CREATE OR REPLACE FUNCTION public.week_goals(p_league_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(x.j order by x.d desc, x.t desc, x.mid, x.s), '[]'::jsonb)
  from (
    select m.match_date as d, coalesce(m.match_time::text, '') as t, m.id as mid, h.start_sec as s,
      jsonb_build_object(
        'id', h.id, 'match_id', m.id, 'group_id', m.group_id, 'week', m.week, 'date', m.match_date,
        'story_url', h.story_url, 'clip_url', h.clip_url,
        'minute', h.minute, 'added', h.added_minute,
        'player_id', coalesce(h.player_id, e.player_id),
        'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
        'photo', public.player_photo_in(p.id, p_league_id),
        'cutout', (select c.cutout_url from public.player_photo_cutouts c
                    where c.photo_url = public.player_photo_in(p.id, p_league_id) limit 1),
        'own_goal', coalesce(e.is_own_goal, false),
        'penalty', coalesce(e.is_penalty, false),
        'team_id', h.team_id, 'team', st.name, 'team_logo', st.logo_url,
        'team_color', st.first_color, 'team_color2', st.second_color,
        'home_id', m.home_team_id, 'away_id', m.away_team_id,
        'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
        'hs', m.home_score, 'as', m.away_score,
        'likes', h.like_count, 'comments', h.comment_count,
        'liked', exists (select 1 from public.goal_likes gl
                          where gl.highlight_id = h.id and gl.user_id = auth.uid())) as j
      from public.match_highlights h
      join public.matches m on m.id = h.match_id
      left join public.match_events e on e.id = h.match_event_id
      left join public.players p on p.id = coalesce(h.player_id, e.player_id)
      left join public.teams st on st.id = h.team_id
      left join public.teams th on th.id = m.home_team_id
      left join public.teams ta on ta.id = m.away_team_id
     where public.week_goals_on()
       and public.can_view_league(p_league_id)
       and m.league_id = p_league_id
       and m.deleted_at is null
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
       and m.status = 'finished'
       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date - 7
       and h.kind = 'goal' and h.status = 'approved'
       and coalesce(h.story_url, '') <> ''
     limit 120
  ) x
$function$;

CREATE OR REPLACE FUNCTION public.broadcast_sheet(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches%rowtype;
  v jsonb;
begin
  select * into m from public.matches
   where id = p_match_id and deleted_at is null;
  if m.id is null then
    raise exception 'Maç bulunamadı.';
  end if;
  if auth.uid() is null
     or not (public.owns_league(m.league_id)
             or public.is_region_owner_of_league(m.league_id)) then
    raise exception 'Yayın kağıdını yalnız turnuva yetkilileri görebilir.'
      using errcode = '42501';
  end if;

  with
  -- Bu maçın oyuncuları: esame; esamesi girilmemiş takımda sezon kadrosu.
  ro as (
    select mr.player_id, mr.team_id,
           coalesce(mr.is_starting, false) as starter,
           coalesce(mr.jersey_number, stp.jersey_number) as no,
           coalesce(mr.is_captain, false) as cap,
           coalesce(mr.list_order, 999) as ord,
           true as esame
      from public.match_rosters mr
      left join public.season_team_players stp
        on stp.season_id = m.season_id and stp.team_id = mr.team_id
       and stp.player_id = mr.player_id
     where mr.match_id = m.id
       and mr.team_id in (m.home_team_id, m.away_team_id)
    union all
    select stp.player_id, stp.team_id, false, stp.jersey_number,
           coalesce(stp.captain = 1, false), 999, false
      from public.season_team_players stp
     where stp.season_id = m.season_id
       and stp.team_id in (m.home_team_id, m.away_team_id)
       and stp.is_active
       and stp.player_id is not null
       and not exists (select 1 from public.match_rosters r2
                        where r2.match_id = m.id and r2.team_id = stp.team_id)
  ),
  -- Sezonun bu maç dışındaki bitmiş maçları.
  sm as (
    select x.id, x.home_team_id, x.away_team_id,
           coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws,
           row_number() over (order by x.match_date desc nulls last,
                                       x.match_time desc nulls last,
                                       x.kickoff_at desc nulls last) as recent
      from public.matches x
     where x.season_id = m.season_id
       and x.status = 'finished'
       and x.deleted_at is null
       and x.id <> m.id
  ),
  ev as (
    select e.match_id, e.player_id, e.assist_player_id, e.event_type,
           coalesce(e.is_own_goal, false) as og, e.sub_in_player_id
      from public.match_events e
      join sm on sm.id = e.match_id
  ),
  -- Oynadığı maçlar: ilk 11'de başlayan ya da maçta olayı olan (gol, asist,
  -- kart, giren/çıkan). Esamesi girilmemiş maçlar da olaydan sayılır.
  pl as (
    select distinct x.player_id, x.match_id
      from (
        select r.player_id, r.match_id
          from public.match_rosters r
          join sm on sm.id = r.match_id
         where coalesce(r.is_starting, false)
        union all
        select unnest(array[ev.player_id, ev.assist_player_id, ev.sub_in_player_id]),
               ev.match_id
          from ev
      ) x
     where x.player_id in (select player_id from ro)
  ),
  gl as (
    select match_id, player_id, count(*)::int as g
      from ev
     where event_type = 'goal' and not og and player_id is not null
     group by 1, 2
  ),
  sg as (
    select player_id, sum(g)::int as g,
           dense_rank() over (order by sum(g) desc)::int as rk
      from gl group by 1
  ),
  -- Üst üste gol: takımının en son maçlarından geriye, gol attığı maç
  -- sayısı (esamesi eksik maçlarda da doğru; oynamadığı maç seriyi bozar).
  seq as (
    select ro.player_id, coalesce(gl.g, 0) as g,
           row_number() over (partition by ro.player_id order by sm.recent) as rn
      from ro
      join sm on ro.team_id in (sm.home_team_id, sm.away_team_id)
      left join gl on gl.match_id = sm.id and gl.player_id = ro.player_id
  ),
  streak as (
    select player_id,
           coalesce(min(rn) filter (where g = 0) - 1, count(*))::int as n
      from seq group by 1
  ),
  cnt as (
    select p.player_id,
           count(*) filter (where ev.event_type = 'goal' and not ev.og
                                  and ev.assist_player_id = p.player_id)::int as assists,
           count(*) filter (where ev.event_type = 'yellow_card'
                                  and ev.player_id = p.player_id)::int as yellows,
           count(*) filter (where ev.event_type = 'red_card'
                                  and ev.player_id = p.player_id)::int as reds
      from (select distinct player_id from ro) p
      join ev on ev.player_id = p.player_id or ev.assist_player_id = p.player_id
     group by 1
  ),
  -- Sahadaki kaleci: ilk 11'de kaleci mevkili ilk oyuncu (puanlamadaki
  -- kural; kaleci mevkili oyuncu yoksa o maç sayılmaz).
  gk as (
    select distinct on (r.match_id, r.team_id) r.match_id, r.team_id, r.player_id
      from public.match_rosters r
      join sm on sm.id = r.match_id
      join public.players p on p.id = r.player_id
     where coalesce(r.is_starting, false)
       and public._position_line(p.main_position, p.sub_position) = 0
     order by r.match_id, r.team_id, coalesce(r.list_order, 999), r.created_at
  ),
  gks as (
    select gk.player_id, count(*)::int as n,
           count(*) filter (where case when gk.team_id = sm.home_team_id
                                       then sm.aws else sm.hs end = 0)::int as cs,
           sum(case when gk.team_id = sm.home_team_id
                    then sm.aws else sm.hs end)::int as conceded
      from gk join sm on sm.id = gk.match_id
     where gk.player_id in (select player_id from ro)
     group by 1
  )
  select jsonb_build_object(
           'match_id', m.id,
           'season_id', m.season_id,
           'esame_home', exists (select 1 from ro where ro.team_id = m.home_team_id and ro.esame),
           'esame_away', exists (select 1 from ro where ro.team_id = m.away_team_id and ro.esame),
           'players', coalesce(jsonb_agg(jsonb_build_object(
             'id', p.id,
             'team_id', ro.team_id,
             'starter', ro.starter,
             'no', ro.no,
             'cap', ro.cap,
             'ord', ro.ord,
             'name', p.name,
             'surname', p.surname,
             'nickname', p.nickname,
             'photo', public.player_photo_in(p.id, m.league_id),
             'main_position', p.main_position,
             'sub_position', p.sub_position,
             'age', case when p.birth_date is not null
                         then date_part('year', age(p.birth_date))::int end,
             'mp', (select count(*) from pl where pl.player_id = p.id)::int,
             'goals', coalesce(sg.g, 0),
             'rank', sg.rk,
             'streak', coalesce(st.n, 0),
             'assists', coalesce(c.assists, 0),
             'yellows', coalesce(c.yellows, 0),
             'reds', coalesce(c.reds, 0),
             'gk_n', coalesce(k.n, 0),
             'gk_cs', coalesce(k.cs, 0),
             'gk_conceded', coalesce(k.conceded, 0)
           ) order by ro.team_id <> m.home_team_id, not ro.starter, ro.ord, ro.no nulls last, p.surname),
           '[]'::jsonb))
    into v
    from ro
    join public.players p on p.id = ro.player_id
    left join sg on sg.player_id = p.id
    left join streak st on st.player_id = p.id
    left join cnt c on c.player_id = p.id
    left join gks k on k.player_id = p.id;

  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.tournament_records(p_season_id uuid, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league uuid;
  v jsonb;
begin
  select league_id into v_league from public.seasons where id = p_season_id and deleted_at is null;
  if v_league is null or not public.week_goals_on() or not public.can_view_league(v_league) then
    return null;
  end if;

  with ms as (
    select m.* from public.matches m
     left join public.groups g on g.id = m.group_id
     where m.season_id = p_season_id and m.deleted_at is null
       and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
       and (p_region_id is null or g.region_id = p_region_id)
  ), st_all as (
    select distinct st.team_id from public.season_teams st
      left join public.groups g on g.id = st.group_id
     where st.season_id = p_season_id
       and (st.group_id is null or st.group_id not in (select public.passive_group_ids()))
       and (p_region_id is null or g.region_id = p_region_id)
  ), fin as (select * from ms where status = 'finished' and abandon_decision is distinct from 'hukmen'),
  ev as (
    select e.*, m.home_team_id, m.away_team_id
      from public.match_events e join fin m on m.id = e.match_id
  ), roster as (
    select distinct stp.player_id, stp.team_id from public.season_team_players stp
     where stp.season_id = p_season_id and stp.is_active is not false
       and stp.team_id in (select team_id from st_all)
  ), pl as (
    select p.id, btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as name,
           p.photo_url, p.birth_date
      from public.players p where p.id in (select player_id from roster)
  ), cur_team as (
    select distinct on (r.player_id) r.player_id, t.id as team_id, t.name, t.logo_url
      from roster r join public.teams t on t.id = r.team_id
     order by r.player_id
  ), board as (
    select kind, player_id, n from (
      select 'goals' as kind, e.player_id, count(*) as n from ev e
       where e.event_type = 'goal' and not e.is_own_goal and e.player_id is not null group by 2
      union all
      select 'assists', e.assist_player_id, count(*) from ev e
       where e.event_type = 'goal' and e.assist_player_id is not null group by 2
      union all
      select 'motm', e.player_id, count(*) from ev e
       where e.event_type = 'man_of_the_match' and e.player_id is not null group by 2
    ) b
  ), board_ranked as (
    select b.kind, b.n, pl.id, pl.name, pl.photo_url, ct.name as team, ct.logo_url as team_logo,
           row_number() over (partition by b.kind order by b.n desc, pl.name) as rn
      from board b join pl on pl.id = b.player_id left join cur_team ct on ct.player_id = pl.id
  ), teams_stats as (
    select t.id, t.name, t.logo_url,
           count(m.id) as played,
           coalesce(sum(case when m.home_team_id = t.id then m.home_score else m.away_score end), 0) as gf,
           coalesce(sum(case when m.home_team_id = t.id then m.away_score else m.home_score end), 0) as ga,
           (select count(*) from ev e where e.team_id = t.id and e.event_type = 'yellow_card') as yc,
           (select count(*) from ev e where e.team_id = t.id and e.event_type = 'red_card') as rc
      from public.teams t
      join st_all st on st.team_id = t.id
      left join fin m on t.id in (m.home_team_id, m.away_team_id)
     group by t.id, t.name, t.logo_url
  ), hattricks as (
    select e.player_id, e.match_id, count(*) as n from ev e
     where e.event_type = 'goal' and not e.is_own_goal and e.player_id is not null
     group by 1, 2 having count(*) >= 3
  )
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'teams', (select count(*) from teams_stats),
      'players', (select count(*) from pl),
      'played', (select count(*) from fin),
      'total', (select count(*) from ms),
      'goals', (select coalesce(sum(home_score + away_score), 0) from fin),
      'clips', (select count(*) from public.match_highlights h join fin m on m.id = h.match_id
                 where h.kind = 'goal' and h.status = 'approved'),
      'streams', (select count(distinct mm.match_id) from public.match_media mm join ms m on m.id = mm.match_id
                   where mm.media_type = 'Maç Yayın Linki'),
      'photos', (select count(*) from public.match_media mm join ms m on m.id = mm.match_id
                  where mm.media_type in ('Önemli An', 'Takım Fotosu')),
      'cards', (select count(*) from ev where event_type in ('yellow_card', 'red_card')),
      'avg_age', (select round(avg(extract(year from age(birth_date))))::int from pl where birth_date is not null),
      'oldest', (select max(extract(year from age(birth_date)))::int from pl where birth_date is not null)),
    'next_match', (select jsonb_build_object('date', m.match_date, 'time', m.match_time)
                     from ms m where m.status = 'notStarted' and m.match_date is not null
                       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date
                     order by m.match_date, m.match_time limit 1),
    'boards', (select coalesce(jsonb_object_agg(kind, rows), '{}'::jsonb) from (
       select kind, jsonb_agg(jsonb_build_object('id', id, 'name', name, 'photo', public.player_photo_in(id, v_league),
                'team', team, 'team_logo', team_logo, 'n', n) order by rn) as rows
         from board_ranked where rn <= 10 group by kind) z),
    'teams', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'logo', logo_url,
                'played', played, 'gf', gf, 'ga', ga, 'yc', yc, 'rc', rc)), '[]'::jsonb) from teams_stats),
    'biggest', (select jsonb_build_object('match_id', m.id, 'home', th.name, 'away', ta.name,
                  'hs', m.home_score, 'as', m.away_score)
                  from fin m join public.teams th on th.id = m.home_team_id
                  join public.teams ta on ta.id = m.away_team_id
                 order by abs(m.home_score - m.away_score) desc, m.home_score + m.away_score desc limit 1),
    'most_goals', (select jsonb_build_object('match_id', m.id, 'home', th.name, 'away', ta.name,
                  'hs', m.home_score, 'as', m.away_score)
                  from fin m join public.teams th on th.id = m.home_team_id
                  join public.teams ta on ta.id = m.away_team_id
                 order by m.home_score + m.away_score desc, m.match_date limit 1),
    'fastest', (select jsonb_build_object('minute', e.minute, 'name', pl.name, 'match_id', e.match_id)
                  from ev e join pl on pl.id = e.player_id
                 where e.event_type = 'goal' and not e.is_own_goal and e.minute is not null
                 order by e.minute, e.created_at limit 1),
    'hattricks', (select coalesce(jsonb_agg(jsonb_build_object('id', pl.id, 'name', pl.name, 'n', h.n,
                    'match_id', h.match_id) order by h.n desc, pl.name), '[]'::jsonb)
                    from hattricks h join pl on pl.id = h.player_id),
    'oldest_scorer', (select jsonb_build_object('id', pl.id, 'name', pl.name,
                        'age', extract(year from age(pl.birth_date))::int)
                        from pl where pl.birth_date is not null
                          and pl.id in (select player_id from ev where event_type = 'goal' and not is_own_goal)
                        order by pl.birth_date limit 1)
  ) into v;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.season_goal_search(p_season_id uuid, p_q text DEFAULT ''::text, p_week integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare q text := public.norm_person_name(coalesce(p_q, ''));
begin
  if not public.is_admin() then raise exception 'Yetkiniz yok.'; end if;
  return coalesce((
    select jsonb_agg(r order by (r ->> 'week')::int, (r ->> 'minute')::int)
    from (
      select jsonb_build_object(
               'event_id', e.id, 'match_id', m.id, 'week', m.week, 'minute', e.minute,
               'player', jsonb_build_object('id', p.id, 'name', trim(p.name || ' ' || coalesce(p.surname, '')), 'photo', coalesce(public.player_photo_in(p.id, m.league_id), '')),
               'team', jsonb_build_object('id', t.id, 'name', t.name, 'logo', coalesce(t.logo_url, '')),
               'match', jsonb_build_object('id', m.id, 'hs', m.home_score, 'as', m.away_score,
                          'home', (select jsonb_build_object('id', h.id, 'name', h.name) from public.teams h where h.id = m.home_team_id),
                          'away', (select jsonb_build_object('id', w.id, 'name', w.name) from public.teams w where w.id = m.away_team_id)),
               'instagram_url', (select (a.x ->> 'instagram_url')
                                 from public.news n
                                 cross join lateral jsonb_array_elements(coalesce(n.auto_data -> 'awards', '[]'::jsonb)) a(x)
                                 where n.season_id = p_season_id and n.auto_kind = 'week_awards'
                                   and a.x ->> 'kind' = 'goal'
                                   and a.x #>> '{player,id}' = p.id::text
                                   and a.x #>> '{match,id}' = m.id::text
                                 limit 1)
             ) as r
      from public.match_events e
      join public.matches m on m.id = e.match_id
      join public.players p on p.id = e.player_id
      join public.teams t on t.id = e.team_id
      where e.event_type = 'goal' and coalesce(e.is_own_goal, false) = false
        and m.season_id = p_season_id and m.deleted_at is null and (case when m.abandon_decision in ('hukmen', 'cift_hukmen') then m.abandon_goals_valid is true else m.status <> 'cancelled' end)
        and (m.group_id is null or m.group_id not in (select public.passive_group_ids()))
        and (p_week is null or m.week = p_week)
        and (q = '' or public.norm_person_name(p.name || ' ' || coalesce(p.surname, '')) like '%' || q || '%'
             or public.norm_person_name(t.name) like '%' || q || '%')
      limit 60
    ) s
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.attendance_summary(p_match_id uuid, p_team_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  p public.attendance_polls;
  v_manager boolean;
  v_me uuid;
begin
  select * into m from public.matches where id = p_match_id and deleted_at is null;
  if not found or p_team_id not in (m.home_team_id, m.away_team_id) then
    return null;
  end if;
  v_manager := public.attendance_is_manager(m.season_id, p_team_id);
  select pl.id into v_me
    from public.players pl
    join public.season_team_players s on s.player_id = pl.id
   where pl.auth_uid = auth.uid() and s.season_id = m.season_id
     and s.team_id = p_team_id and coalesce(s.is_active, true)
   limit 1;
  if not (v_manager or v_me is not null or public.is_admin()
          or public.owns_league(m.league_id)) then
    return null;
  end if;

  select * into p from public.attendance_polls
   where match_id = p_match_id and team_id = p_team_id;

  return jsonb_build_object(
    'poll_id', p.id,
    'closed', p.closed_at is not null,
    'match_open', public.attendance_match_open(p_match_id),
    'can_manage', v_manager,
    'me', v_me,
    'players', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', pl.id,
          'name', trim(coalesce(pl.name, '') || ' ' || coalesce(pl.surname, '')),
          'photo', public.player_photo_in(pl.id, m.league_id),
          'number', s.jersey_number,
          'has_account', pl.auth_uid is not null,
          'phone', case when v_manager and pl.phone ~ '^5[0-9]{9}$' then pl.phone end,
          'status', a.status,
          'via', a.via
        ) order by s.jersey_number nulls last, pl.name)
        from public.season_team_players s
        join public.players pl on pl.id = s.player_id
        left join public.attendance_answers a on a.poll_id = p.id and a.player_id = pl.id
       where s.season_id = m.season_id and s.team_id = p_team_id
         and coalesce(s.is_active, true)
    ), '[]'::jsonb)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.video_tag_candidates(p_match uuid)
 RETURNS TABLE(player_id uuid, name text, team_id uuid, team_name text, photo_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id,
         trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
         t.id, t.name,
         case when public.player_photos_public(p.id) then public.player_photo_in(p.id, m.league_id) end
    from public.matches m
    join public.season_team_players stp
      on stp.season_id = m.season_id
     and stp.team_id in (m.home_team_id, m.away_team_id)
     and coalesce(stp.is_active, true)
    join public.players p on p.id = stp.player_id
    join public.teams t on t.id = stp.team_id
   where m.id = p_match
     and public.can_manage_season_media(m.season_id)
   order by t.name, p.name, p.surname
$function$;

CREATE OR REPLACE FUNCTION public._video_json(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
           'id', v.id, 'url', v.url, 'code', v.code, 'title', v.title,
           'cover', v.cover_url,
           'team_id', v.team_id, 'team', t.name, 'team_logo', t.logo_url,
           'players', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', p.id,
                      'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                      'photo', case when public.player_photos_public(p.id) then public.player_photo_in(p.id, (select s.league_id from public.seasons s where s.id = v.season_id)) end,
                      'cutout', case when public.player_photos_public(p.id) then
                        (select c.cutout_url from public.player_photo_cutouts c
                          where c.photo_url = public.player_photo_in(p.id, (select s.league_id from public.seasons s where s.id = v.season_id)) limit 1) end,
                      'team_id', (select s.team_id
                                    from public.matches mt
                                    join public.season_team_players s
                                      on s.season_id = mt.season_id and s.player_id = p.id
                                   where mt.id = v.match_id
                                     and s.team_id in (mt.home_team_id, mt.away_team_id)
                                   limit 1))
                    order by vp.created_at)
               from public.video_players vp
               join public.players p on p.id = vp.player_id
              where vp.video_id = v.id), '[]'::jsonb))
    from public.videos v
    left join public.teams t on t.id = v.team_id
   where v.id = p_id
$function$;

CREATE OR REPLACE FUNCTION public.match_poster_managers(p_season_id uuid, p_team_ids uuid[])
 RETURNS TABLE(team_id uuid, name text, photo_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select distinct on (tm.team_id)
    tm.team_id,
    trim(concat_ws(' ', p.name, p.surname))::text,
    public.player_photo_in(p.id, (select s.league_id from public.seasons s where s.id = p_season_id))
  from public.team_managers tm
  join public.players p on p.auth_uid = tm.user_id
  left join public.teams t on t.id = tm.team_id
  left join public.players pm on pm.id = t.manager_id
  left join public.team_manager_contacts c on c.team_id = tm.team_id
  where tm.season_id = p_season_id
    and tm.team_id = any (p_team_ids)
  order by tm.team_id,
    (tm.user_id is distinct from
       coalesce(pm.auth_uid, public.account_uid_for_phone(c.phone_raw10))),
    (public.player_photo_in(p.id, (select s.league_id from public.seasons s where s.id = p_season_id)) is null),
    tm.created_at;
$function$;

CREATE OR REPLACE FUNCTION public.h2h_people(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m       public.matches;
  v_admin boolean := public.is_admin();
  v_rows  jsonb;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or not public.h2h_can_make(p_match_id) then
    return jsonb_build_object('can_make', false, 'people', '[]'::jsonb);
  end if;

  with mgr as (
    select tm.team_id, p.id as player_id, min(tm.created_at) as since
    from public.team_managers tm
    join public.players p on p.auth_uid = tm.user_id
    where tm.season_id = m.season_id
      and tm.team_id in (m.home_team_id, m.away_team_id)
    group by tm.team_id, p.id
  ), roster as (
    select stp.team_id, stp.player_id
    from public.season_team_players stp
    where stp.season_id = m.season_id
      and stp.is_active
      and stp.team_id in (m.home_team_id, m.away_team_id)
  ), ppl as (
    select coalesce(r.team_id, g.team_id) as team_id,
           coalesce(r.player_id, g.player_id) as player_id,
           (g.player_id is not null) as is_manager,
           g.since
    from roster r
    full join mgr g on g.team_id = r.team_id and g.player_id = r.player_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'team_id', x.team_id,
           'player_id', x.player_id,
           'name', trim(concat_ws(' ', p.name, p.surname)),
           'photo_url', public.player_photo_in(p.id, m.league_id),
           'manager', x.is_manager,
           'portraits', coalesce((
             select jsonb_object_agg(h.facing, jsonb_build_object(
               'url', h.cutout_url,
               'anchor', h.anchor,
               'source', h.source_url,
               'can_redo', v_admin or h.attempts < 2
             ))
             from public.player_h2h_portraits h
             where h.player_id = x.player_id and h.cutout_url is not null
           ), '{}'::jsonb)
         ) order by x.is_manager desc, x.since nulls last, p.name, p.surname),
         '[]'::jsonb)
    into v_rows
  from ppl x
  join public.players p on p.id = x.player_id
  where public.player_photo_in(p.id, m.league_id) is not null;

  return jsonb_build_object('can_make', true, 'people', v_rows);
end;
$function$;

CREATE OR REPLACE FUNCTION public.h2h_make_check(p_match_id uuid, p_player_id uuid, p_facing text DEFAULT 'right'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m       public.matches;
  v_team  uuid;
  v_photo text;
  h       public.player_h2h_portraits;
begin
  if p_facing not in ('right', 'left', 'front') then
    raise exception 'Geçersiz yön.';
  end if;
  select * into m from public.matches where id = p_match_id;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;
  if not public.h2h_can_make(p_match_id) then
    raise exception 'Bu maç için afiş görseli hazırlama yetkiniz yok.'
      using errcode = '42501';
  end if;

  select stp.team_id into v_team
  from public.season_team_players stp
  where stp.season_id = m.season_id
    and stp.player_id = p_player_id
    and stp.is_active
    and stp.team_id in (m.home_team_id, m.away_team_id)
  limit 1;
  if v_team is null then
    select tm.team_id into v_team
    from public.team_managers tm
    join public.players p on p.auth_uid = tm.user_id
    where tm.season_id = m.season_id
      and p.id = p_player_id
      and tm.team_id in (m.home_team_id, m.away_team_id)
    limit 1;
  end if;
  if v_team is null then
    raise exception 'Kişi bu maçın takımlarında değil.';
  end if;

  v_photo := public.player_photo_in(p_player_id, m.league_id);
  if v_photo is null then
    raise exception 'Kişinin fotoğrafı yok ya da fotoğraf izni verilmemiş.';
  end if;

  select * into h from public.player_h2h_portraits
  where player_id = p_player_id and facing = p_facing;
  return jsonb_build_object(
    'season_id', m.season_id,
    'team_id', v_team,
    'photo_url', v_photo,
    'is_admin', public.is_admin(),
    'attempts', coalesce(h.attempts, 0),
    'raw_url', h.raw_url,
    'cutout_url', h.cutout_url
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.season_transfers(p_season_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league uuid;
  v_start date;
begin
  select league_id, start_date into v_league, v_start
    from public.seasons where id = p_season_id;
  if v_league is null or not public.can_view_league(v_league) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(x order by (x->>'at') desc)
    from (
      select jsonb_build_object(
        'kind', 'transfer', 'id', pt.id, 'at', pt.created_at,
        'player_id', p.id,
        'player_name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'photo_url', public.player_photo_in(p.id, v_league), 'news_id', pt.news_id,
        'from', case when f.id is null then null else jsonb_build_object(
          'id', f.id, 'name', f.name, 'logo', f.logo_url, 'color', f.first_color) end,
        'to', jsonb_build_object(
          'id', tt.id, 'name', tt.name, 'logo', tt.logo_url, 'color', tt.first_color)
      ) as x
      from public.player_transfers pt
      join public.players p on p.id = pt.player_id
      join public.teams tt on tt.id = pt.to_team_id
      left join public.teams f on f.id = pt.from_team_id
     where pt.season_id = p_season_id
      union all
      select jsonb_build_object(
        'kind', 'out', 'id', rh.id, 'at', rh.at,
        'player_id', p.id,
        'player_name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'photo_url', public.player_photo_in(p.id, v_league), 'news_id', null,
        'from', jsonb_build_object(
          'id', f.id, 'name', f.name, 'logo', f.logo_url, 'color', f.first_color),
        'to', null)
      from public.roster_history rh
      join public.players p on p.id = rh.player_id
      join public.teams f on f.id = rh.team_id
     where rh.season_id = p_season_id and rh.action = 'removed'
       and public.in_transfer_window(rh.season_id, rh.at)
       -- Transferle çıkanlar ayrıca "kadrodan çıktı" yazılmaz.
       and not exists (select 1 from public.player_transfers pt2
                        where pt2.season_id = rh.season_id
                          and pt2.player_id = rh.player_id
                          and pt2.from_team_id = rh.team_id
                          and abs(extract(epoch from pt2.created_at - rh.at)) < 120)
     limit 400
    ) q
  ), '[]'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.transfer_publish_news(p_transfer_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  t public.player_transfers;
  v_name text;
  v_photo text;
  v_cutout text;
  v_pos text;
  v_from jsonb;
  v_to jsonb;
  v_from_name text;
  v_to_name text;
  v_head text;
  v_news uuid;
begin
  select * into t from public.player_transfers where id = p_transfer_id;
  if t.id is null or t.news_id is not null then
    return t.news_id;
  end if;
  select trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
         public.player_photo_in(p.id, (select s.league_id from public.seasons s where s.id = t.season_id)), nullif(p.main_position, '')
    into v_name, v_photo, v_pos
    from public.players p where p.id = t.player_id;
  if v_photo is not null then
    select c.cutout_url into v_cutout
      from public.player_photo_cutouts c where c.photo_url = v_photo limit 1;
  end if;
  select jsonb_build_object('id', x.id, 'name', x.name, 'logo', x.logo_url,
                            'color', x.first_color, 'color2', x.second_color),
         x.name
    into v_from, v_from_name
    from public.teams x where x.id = t.from_team_id;
  select jsonb_build_object('id', x.id, 'name', x.name, 'logo', x.logo_url,
                            'color', x.first_color, 'color2', x.second_color),
         x.name
    into v_to, v_to_name
    from public.teams x where x.id = t.to_team_id;
  v_head := case
    when v_from_name is not null then
      v_name || ', ' || v_from_name || public.tr_ek(v_from_name, 'den') || ' '
        || v_to_name || public.tr_ek(v_to_name, 'e') || ' transfer oldu'
    else v_name || ', ' || v_to_name || public.tr_ek(v_to_name, 'e') || ' katıldı'
  end;
  insert into public.news (
    season_id, content, headline, is_published, auto_kind, auto_data, image_urls
  ) values (
    t.season_id,
    v_head || '.' || E'\n\n' || 'Transfer tarihi: '
      || to_char(t.created_at at time zone 'Europe/Istanbul', 'DD.MM.YYYY') || '.',
    v_head,
    true,
    'transfer',
    jsonb_build_object(
      'transfer_id', t.id, 'player_id', t.player_id, 'name', v_name,
      'photo', v_photo, 'cutout', v_cutout, 'position', v_pos,
      'from', v_from, 'to', v_to),
    case when v_photo is null then '{}'::text[] else array[v_photo] end
  )
  returning id into v_news;
  update public.player_transfers set news_id = v_news where id = t.id;
  return v_news;
end;
$function$;

CREATE OR REPLACE FUNCTION public.desk_season(p_league_id uuid, p_season_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_season uuid;
  r jsonb;
begin
  if not (public.is_admin() or public.owns_league(p_league_id) or exists (
    select 1 from public.region_owners ro
      join public.season_regions sr on sr.id = ro.region_id
      join public.seasons s on s.id = sr.season_id
     where s.league_id = p_league_id and ro.user_id = auth.uid())) then
    raise exception 'Bu turnuvayı yönetme yetkiniz yok.' using errcode = '42501';
  end if;

  -- Seçilmediyse: varsayılan, yoksa aktif, yoksa en yeni sezon.
  select s.id into v_season
    from public.seasons s
   where s.league_id = p_league_id and s.deleted_at is null
     and (p_season_id is null or s.id = p_season_id)
   order by (s.id = p_season_id) desc nulls last, s.is_default desc nulls last,
            s.is_active desc nulls last, s.created_at desc
   limit 1;

  select jsonb_build_object(
    'season_id', v_season,
    'seasons', coalesce((
      select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'active', s.is_active)
                       order by s.created_at desc)
      from public.seasons s where s.league_id = p_league_id and s.deleted_at is null
    ), '[]'::jsonb),
    'groups', coalesce((
      select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
      from public.groups g where g.season_id = v_season and g.deleted_at is null
    ), '[]'::jsonb),
    'teams', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', t.id, 'name', t.name, 'logo', t.logo_url, 'group_id', st.group_id,
        'managers', coalesce(nullif(t.manager_name, ''),
                     (select string_agg(coalesce(nullif(u.display_name, ''), u.name), ', ')
                        from public.team_managers tm
                        left join public.app_users u on u.auth_uid = tm.user_id::text
                       where tm.season_id = v_season and tm.team_id = t.id))
      ) order by t.name)
      from public.season_teams st join public.teams t on t.id = st.team_id
      where st.season_id = v_season
    ), '[]'::jsonb),
    'players', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'team_id', stp.team_id,
        'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'no', stp.jersey_number, 'birth_year', p.birth_year,
        'pos', p.main_position, 'photo', public.player_photo_in(p.id, p_league_id)
      ) order by p.name, p.surname)
      from public.season_team_players stp
      join public.players_public p on p.id = stp.player_id
      where stp.season_id = v_season and coalesce(stp.is_active, true)
    ), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'week', m.week, 'group_id', m.group_id, 'date', m.match_date,
        'time', m.match_time, 'pitch_id', m.pitch_id, 'status', m.status,
        'hs', m.home_score, 'as', m.away_score, 'knockout', public.is_shootout_tiebreak(m.tiebreak),
        'cup_round', m.cup_round, 'home_id', m.home_team_id, 'away_id', m.away_team_id
      ) order by m.week nulls last, m.match_date nulls last, m.match_time)
      from public.matches m
      where m.season_id = v_season and m.deleted_at is null
    ), '[]'::jsonb),
    'pitches', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name) order by p.name)
      from public.pitches p
    ), '[]'::jsonb),
    'penalties', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pe.id, 'player', trim(coalesce(pl.name, '') || ' ' || coalesce(pl.surname, '')),
        'player_id', pe.player_id, 'kind', pe.kind, 'status', pe.status,
        'match_count', pe.match_count, 'remaining', pe.remaining_matches,
        'active', pe.is_active, 'reason', pe.penalty_reason, 'created_at', pe.created_at,
        'match_id', pe.match_id
      ) order by pe.created_at desc)
      from public.player_penalties pe
      left join public.players_public pl on pl.id = pe.player_id
      where pe.season_id = v_season
    ), '[]'::jsonb),
    'sponsors', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', sp.id, 'name', sp.name, 'logo', sp.logo_url, 'tier', sp.tier,
        'link', sp.link_url, 'active', sp.is_active, 'sort', sp.sort_order,
        'style', sp.name_style
      ) order by sp.tier, sp.sort_order nulls last, sp.name)
      from public.sponsors sp where sp.league_id = p_league_id
    ), '[]'::jsonb),
    'news', coalesce((
      select jsonb_agg(x order by (x->>'created_at') desc) from (
        select jsonb_build_object(
          'id', n.id, 'content', n.content, 'image', n.image_url,
          'published', n.is_published, 'created_at', n.created_at, 'auto', n.auto_kind
        ) x
        from public.news n
        join public.seasons s on s.id = n.season_id
        where s.league_id = p_league_id and coalesce(n.auto_hidden, false) = false
        order by n.created_at desc limit 60
      ) q
    ), '[]'::jsonb)
  ) into r;
  return r;
end;
$function$;

CREATE OR REPLACE FUNCTION public._fan_invite_text(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'title', coalesce(t.name || public.tr_ek(t.name, 'de')
                        || ' oynuyor musun?', 'Futbolcu profilin olabilir'),
    'body', coalesce(l.name || public.tr_ek(l.name, 'de') || ' ', '')
      || btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, ''))
      || ' adına bir futbolcu profili var. Senin profilinse kimliğini okut; '
      || 'maç videolarını, gol ve istatistiklerini, afişlerini uygulamada gör.',
    'player_name', btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
    'photo_url', public.player_photo_in(p.id, cur.league_id),
    'team_name', t.name, 'team_logo', t.logo_url,
    'league_name', l.name,
    'fan_name', f.first_name || ' ' || f.last_name)
  from public.fan_player_matches m
  join public.players p on p.id = m.player_id
  join public.fan_members f on f.user_id = m.fan_user_id
  left join lateral (
    select s.team_id, se.league_id
      from public.season_team_players s
      join public.seasons se on se.id = s.season_id
     where s.player_id = p.id
     order by s.is_active desc, s.created_at desc nulls last
     limit 1) cur on true
  left join public.teams t on t.id = cur.team_id
  left join public.leagues l on l.id = cur.league_id
 where m.id = p_id
$function$;

CREATE OR REPLACE FUNCTION public.search_entities(p_q text, p_league uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with q as (
    select public._id_fold(trim(coalesce(p_q, ''))) as k
  ),
  seasons as (
    select s.id, s.league_id, l.name as league_name, s.created_at
    from public.seasons s
    join public.leagues l on l.id = s.league_id
    where s.deleted_at is null
      and public.can_view_league(l.id)
  ),
  league_hits as (
    select l.id, l.name, l.logo_url,
      not public.can_view_league(l.id) as locked,
      position(q.k in public._id_fold(l.name)) = 1 as starts
    from public.leagues l
    join q on length(q.k) >= 2
    where (public.can_view_league(l.id)
        or (coalesce(l.status, '') <> 'passive' and l.is_active is not false
            and not coalesce(l.is_demo, false)))
      and (public._id_fold(l.name) like '%' || q.k || '%'
        or public._id_fold(coalesce(l.short_name, '')) like '%' || q.k || '%')
  ),
  team_hits as (
    select distinct on (t.id)
      t.id, t.name, t.logo_url, st.season_id, se.league_id, se.league_name,
      position(q.k in public._id_fold(t.name)) = 1 as starts
    from public.teams t
    join public.season_teams st on st.team_id = t.id
    join seasons se on se.id = st.season_id
    join q on length(q.k) >= 2
    where public._id_fold(t.name) like '%' || q.k || '%'
    order by t.id, se.created_at desc
  ),
  player_match as (
    select p.id, p.name, p.surname, p.photo_url,
      position(q.k in public._id_fold(p.name || ' ' || coalesce(p.surname, ''))) = 1
        or position(q.k in public._id_fold(coalesce(p.surname, ''))) = 1 as starts
    from public.players p
    join q on length(q.k) >= 2
    where public._id_fold(p.name || ' ' || coalesce(p.surname, '')) like '%' || q.k || '%'
      -- Yalnız görülebilen turnuvanın kadrosundaki futbolcu (demo / gizli
      -- turnuva oyuncusu misafire ve futbolcuya çıkmaz); admin hepsini görür.
      and (public.is_admin() or exists (
        select 1 from public.season_team_players stp
        join seasons se on se.id = stp.season_id
        where stp.player_id = p.id
      ))
    order by 5 desc, p.name, p.surname
    limit 40
  ),
  player_hits as (
    select pm.id, pm.name, pm.surname,
      -- Seçili turnuva gelmezse (eski sürüm) genel fotoğraf.
      case when p_league is null then pm.photo_url
           else public.player_photo_in(pm.id, p_league) end as photo_url,
      pm.starts,
      r.jersey_number, r.team_id, r.team_name, r.season_id,
      r.league_name
    from player_match pm
    left join lateral (
      select stp.jersey_number, t.id as team_id, t.name as team_name,
        stp.season_id, se.league_name
      from public.season_team_players stp
      join public.teams t on t.id = stp.team_id
      join seasons se on se.id = stp.season_id
      where stp.player_id = pm.id and stp.is_active
      order by se.created_at desc
      limit 1
    ) r on true
  )
  select jsonb_build_object(
    'leagues', coalesce((
      select jsonb_agg(to_jsonb(x) - 'starts' order by x.starts desc, x.name)
      from (select * from league_hits order by starts desc, name limit 10) x
    ), '[]'::jsonb),
    'teams', coalesce((
      select jsonb_agg(to_jsonb(x) - 'starts' order by x.starts desc, x.name)
      from (select * from team_hits order by starts desc, name limit 20) x
    ), '[]'::jsonb),
    'players', coalesce((
      select jsonb_agg(to_jsonb(x) - 'starts' order by x.starts desc, x.name, x.surname)
      from player_hits x
    ), '[]'::jsonb)
  )
$function$;

CREATE OR REPLACE FUNCTION public.media_file_in_use(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with k as (
    select '%/media/' || regexp_replace(p_name, '(\.(sd|hd))?\.[A-Za-z0-9]+$', '') as pat
  )
  select exists (
           select 1 from public.match_media mm, k
            where mm.url like k.pat || '.%')
      or exists (
           select 1 from public.news n, k
            where n.image_url like k.pat || '.%'
               or exists (select 1 from unnest(n.image_urls) u
                           where u like k.pat || '.%'))
      -- Turnuva fotoğrafı (kişinin genel fotoğrafı değişince dosyası silinmesin).
      or exists (
           select 1 from public.player_league_photos lp, k
            where lp.photo_url like k.pat || '.%');
$function$;

CREATE OR REPLACE FUNCTION public.result_news_photos(p_match_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with m as (
    select id, league_id, home_team_id, away_team_id,
           coalesce(home_score, 0) hs, coalesce(away_score, 0) aws,
           coalesce(kickoff_at, match_date::timestamptz, created_at) at
      from public.matches where id = p_match_id
  ), teams as (
    select m.home_team_id as team_id from m
    union select m.away_team_id from m
  ), photos as (
    select t.team_id,
           coalesce(
             (select mm.url from public.match_media mm
               where mm.match_id = p_match_id
                 and mm.media_type = 'Takım Fotosu'
                 and mm.team_id = t.team_id
                 and coalesce(trim(mm.url), '') <> ''
               order by mm.created_at desc limit 1),
             (select mm.url from public.match_media mm
                join public.matches pm on pm.id = mm.match_id
               where mm.media_type = 'Takım Fotosu'
                 and mm.team_id = t.team_id
                 and pm.id <> p_match_id
                 -- Yalnız aynı turnuvanın maçlarından (başka turnuvanın formasıyla çekilmiş fotoğraf gelmesin).
                 and pm.league_id = (select m.league_id from m)
                 and pm.deleted_at is null
                 and coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at)
                     < (select at from m)
                 and coalesce(trim(mm.url), '') <> ''
               order by coalesce(pm.kickoff_at, pm.match_date::timestamptz, pm.created_at) desc,
                        mm.created_at desc
               limit 1)) as url
      from teams t
  )
  select coalesce(array_agg(p.url order by
           case
             when m.aws > m.hs then (p.team_id = m.away_team_id)::int
             else (p.team_id = m.home_team_id)::int
           end desc), '{}')
    from photos p cross join m
   where p.url is not null
$function$;

CREATE OR REPLACE FUNCTION public.my_today(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with mine as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.status, x.home_score, x.away_score,
           x.home_team_id, x.away_team_id, x.pitch_id, stp.team_id as my_team,
           stp.jersey_number
      from public.matches x
      join public.season_team_players stp
        on stp.player_id = p_player_id
       and stp.season_id = x.season_id
       and stp.team_id in (x.home_team_id, x.away_team_id)
       and coalesce(stp.is_active, true)
     where x.deleted_at is null
       and x.status in ('notStarted', 'live', 'halftime')
       and x.match_date = (now() at time zone 'Europe/Istanbul')::date
     order by x.id
  ),
  fin as (
    select f.season_id, f.home_team_id, f.away_team_id, f.home_score,
           f.away_score, f.match_date, f.match_time
      from public.matches f
     where f.season_id in (select mine.season_id from mine)
       and f.status = 'finished'
       and f.deleted_at is null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'status', m.status,
    'home_score', m.home_score,
    'away_score', m.away_score,
    'league_id', m.league_id,
    'league_name', l.name,
    'league_logo', l.logo_url,
    'week', m.week,
    'match_time', m.match_time,
    'match_date', m.match_date,
    'pitch', p.name,
    'home', jsonb_build_object('id', ht.id, 'name', ht.name, 'logo_url', ht.logo_url),
    'away', jsonb_build_object('id', at.id, 'name', at.name, 'logo_url', at.logo_url),
    'my_team', m.my_team,
    'my_team_color', mt.first_color,
    'jersey', m.jersey_number,
    'poll', public.my_attendance_poll(m.id, m.my_team, p_player_id),
    'form', coalesce((
      select jsonb_agg(r.res order by r.d)
        from (select case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 'G'
                       when f.home_score = f.away_score then 'B' else 'M' end as res,
                     (f.match_date::text || ' ' || coalesce(f.match_time, '')) as d
                from fin f
               where f.season_id = m.season_id
                 and m.my_team in (f.home_team_id, f.away_team_id)
               order by d desc limit 5) r), '[]'::jsonb),
    'team_played', (select count(*) from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'team_points', (select coalesce(sum(case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 3
                       when f.home_score = f.away_score then 1 else 0 end), 0)
                      from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'season', jsonb_build_object(
      'played', (select count(*) from public.match_rosters r
                   join public.matches x on x.id = r.match_id
                  where r.player_id = p_player_id and x.season_id = m.season_id
                    and x.status = 'finished' and x.deleted_at is null),
      'goals', (select count(*) from public.match_events e
                  join public.matches x on x.id = e.match_id
                 where e.event_type = 'goal' and e.player_id = p_player_id
                   and not coalesce(e.is_own_goal, false)
                   and x.season_id = m.season_id and x.status = 'finished'
                   and x.deleted_at is null),
      'assists', (select count(*) from public.match_events e
                    join public.matches x on x.id = e.match_id
                   where e.event_type = 'goal' and e.assist_player_id = p_player_id
                     and x.season_id = m.season_id and x.status = 'finished'
                     and x.deleted_at is null)),
    'team_photo', (select med.url from public.match_media med
                    where med.team_id = m.my_team and med.media_type = 'Takım Fotosu'
                      and exists (select 1 from public.matches mx
                                   where mx.id = med.match_id and mx.league_id = m.league_id)
                    order by med.created_at desc limit 1)
  ) order by m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$function$;

CREATE OR REPLACE FUNCTION public.my_week_matches(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with mine0 as (
    select distinct on (x.id)
           x.id, x.league_id, x.season_id, x.week, x.match_time, x.match_date,
           x.status, x.home_score, x.away_score,
           x.home_team_id, x.away_team_id, x.pitch_id, stp.team_id as my_team,
           stp.jersey_number
      from public.matches x
      join public.season_team_players stp
        on stp.player_id = p_player_id
       and stp.season_id = x.season_id
       and stp.team_id in (x.home_team_id, x.away_team_id)
       and coalesce(stp.is_active, true)
     where x.deleted_at is null
       and x.status in ('notStarted', 'live', 'halftime')
       and x.match_date >= (now() at time zone 'Europe/Istanbul')::date
     order by x.id
  ),
  -- Önümüzdeki 7 gün + her turnuvanın sıradaki maçı (uzaktaysa da).
  mine as (
    select z.* from (
      select mine0.*, row_number() over (
               partition by mine0.league_id
               order by mine0.match_date, mine0.match_time nulls last) as rn
        from mine0) z
     where z.match_date <= (now() at time zone 'Europe/Istanbul')::date + 6
        or z.rn = 1
  ),
  fin as (
    select f.season_id, f.home_team_id, f.away_team_id, f.home_score,
           f.away_score, f.match_date, f.match_time
      from public.matches f
     where f.season_id in (select mine.season_id from mine)
       and f.status = 'finished'
       and f.deleted_at is null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id,
    'status', m.status,
    'home_score', m.home_score,
    'away_score', m.away_score,
    'league_id', m.league_id,
    'league_name', l.name,
    'league_logo', l.logo_url,
    'week', m.week,
    'match_time', m.match_time,
    'match_date', m.match_date,
    'pitch', p.name,
    'home', jsonb_build_object('id', ht.id, 'name', ht.name, 'logo_url', ht.logo_url, 'short_name', nullif(trim(ht.short_name), '')),
    'away', jsonb_build_object('id', at.id, 'name', at.name, 'logo_url', at.logo_url, 'short_name', nullif(trim(at.short_name), '')),
    'my_team', m.my_team,
    'my_team_color', mt.first_color,
    'jersey', m.jersey_number,
    'poll', public.my_attendance_poll(m.id, m.my_team, p_player_id),
    'form', coalesce((
      select jsonb_agg(r.res order by r.d)
        from (select case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 'G'
                       when f.home_score = f.away_score then 'B' else 'M' end as res,
                     (f.match_date::text || ' ' || coalesce(f.match_time, '')) as d
                from fin f
               where f.season_id = m.season_id
                 and m.my_team in (f.home_team_id, f.away_team_id)
               order by d desc limit 5) r), '[]'::jsonb),
    'team_played', (select count(*) from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'team_points', (select coalesce(sum(case
                       when (f.home_team_id = m.my_team and f.home_score > f.away_score)
                         or (f.away_team_id = m.my_team and f.away_score > f.home_score) then 3
                       when f.home_score = f.away_score then 1 else 0 end), 0)
                      from fin f
                     where f.season_id = m.season_id
                       and m.my_team in (f.home_team_id, f.away_team_id)),
    'season', jsonb_build_object(
      'played', (select count(*) from public.match_rosters r
                   join public.matches x on x.id = r.match_id
                  where r.player_id = p_player_id and x.season_id = m.season_id
                    and x.status = 'finished' and x.deleted_at is null),
      'goals', (select count(*) from public.match_events e
                  join public.matches x on x.id = e.match_id
                 where e.event_type = 'goal' and e.player_id = p_player_id
                   and not coalesce(e.is_own_goal, false)
                   and x.season_id = m.season_id and x.status = 'finished'
                   and x.deleted_at is null),
      'assists', (select count(*) from public.match_events e
                    join public.matches x on x.id = e.match_id
                   where e.event_type = 'goal' and e.assist_player_id = p_player_id
                     and x.season_id = m.season_id and x.status = 'finished'
                     and x.deleted_at is null)),
    'team_photo', (select med.url from public.match_media med
                    where med.team_id = m.my_team and med.media_type = 'Takım Fotosu'
                      and exists (select 1 from public.matches mx
                                   where mx.id = med.match_id and mx.league_id = m.league_id)
                    order by med.created_at desc limit 1)
  ) order by m.match_date, m.match_time nulls last), '[]'::jsonb)
    from mine m
    left join public.leagues l on l.id = m.league_id
    left join public.pitches p on p.id = m.pitch_id
    left join public.teams ht on ht.id = m.home_team_id
    left join public.teams at on at.id = m.away_team_id
    left join public.teams mt on mt.id = m.my_team;
$function$;

-- 7) Mevcut maç sonu haberleri: başka turnuvadan gelmiş yedek takım
-- fotoğrafı düzelir (elle seçilmiş fotoğraflara dokunulmaz).
update public.news n
   set image_urls = public.result_news_photos(n.match_id)
 where n.auto_kind = 'match_result'
   and n.match_id is not null
   and not coalesce(n.photos_manual, false)
   and n.image_urls is distinct from public.result_news_photos(n.match_id);
