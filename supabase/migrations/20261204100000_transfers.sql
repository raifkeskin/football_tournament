-- Transfer (not 37): kayıt, haber, doğrudan transfer, adaylar, liste.
--
-- * tr_ek(ad, 'den' | 'e'): Türkçe ek (Galata City'den, Yeşil FK'ya, 1907'ye).
-- * player_transfers: her transfer (takımdan takıma her zaman; serbest
--   futbolcunun eklenmesi yalnız transfer dönemi içinde; toplu yükleme ve ilk
--   kadro girişi transfer sayılmaz). Kaynağı kadro tetikleyicisi roster_transfer_log; doğrudan
--   erişim yok, liste season_transfers() ile.
-- * Haber (auto_kind 'transfer'): transferi yapan "haber yayınlansın" dediyse
--   (app.transfer_news); eski takımın sorumlularına ve futbolcuya bildirim.
-- * transfer_player(): admin / kurucu / hedef takımın bölge sorumlusu için
--   tek adım transfer. Takım sorumlusu mevcut kadro talebiyle (roster_add,
--   transfer: true, publish_news) gönderir; onaylanınca aynı tetikleyici.
-- * roster_transfer_candidates(): aynı sezonda başka takımdaki futbolcular
--   (ekleme açıkken, yetkiliye).
-- * season_transfers(): sezonun transferleri + transfer döneminde kadrodan
--   çıkanlar (roster_history). Geriye dönük doldurma yok (toplu yüklemeler
--   transfer sanılırdı); liste bu göçten sonra başlar.
-- * review_pending_action / pending_action_text: transfer talebi.
-- Geri alma: supabase/manual/rollback_20261204100000_transfers.sql

begin;

alter table public.news drop constraint if exists news_auto_kind_check;
alter table public.news add constraint news_auto_kind_check CHECK ((auto_kind = ANY (ARRAY['match_result'::text, 'week_results'::text, 'instagram'::text, 'match_preview'::text, 'day_preview'::text, 'goal_of_week'::text, 'player_of_week'::text, 'team_of_week'::text, 'week_awards'::text, 'interviews'::text, 'video'::text, 'poll'::text, 'transfer'::text])));

create or replace function public.tr_ek(p_name text, p_kind text)
returns text
language plpgsql
immutable
set search_path to ''
as $function$
declare
  raw text := regexp_replace(btrim(coalesce(p_name, '')), '^.*\s', '');
  w text;
  s text;
  n bigint;
  last_v text;
  back boolean;
  ends_v boolean;
  hard boolean;
  letters constant jsonb := '{"a":"a","b":"be","c":"ce","ç":"çe","d":"de",
    "e":"e","f":"fe","g":"ge","ğ":"ge","h":"he","ı":"ı","i":"i","j":"je",
    "k":"ka","l":"le","m":"me","n":"ne","o":"o","ö":"ö","p":"pe","q":"kü",
    "r":"re","s":"se","ş":"şe","t":"te","u":"u","ü":"ü","v":"ve","w":"ve",
    "x":"iks","y":"ye","z":"ze"}';
  ones constant text[] := array['bir','iki','üç','dört','beş','altı','yedi','sekiz','dokuz'];
  tens constant text[] := array['on','yirmi','otuz','kırk','elli','altmış','yetmiş','seksen','doksan'];
begin
  raw := regexp_replace(raw, '[^[:alnum:]çğıöşüÇĞİÖŞÜ]+$', '');
  if raw = '' then
    return '';
  end if;
  w := lower(translate(raw, 'İIÇŞĞÜÖ', 'iıçşğüö'));
  if raw ~ '[0-9]+$' then
    -- Sonu sayı: okunuşuna göre (1907 → yedi, U15 → beş, 2010 → on).
    n := substring(raw from '([0-9]+)$')::bigint;
    s := case
      when n % 10 <> 0 then ones[(n % 10)::int]
      when n % 100 <> 0 then tens[((n % 100) / 10)::int]
      when n % 1000 <> 0 then 'yüz'
      else 'bin' end;
  elsif raw = upper(raw) and raw !~ '[0-9]' and char_length(raw) <= 5 then
    -- Kısaltma harf harf okunur: FK → "ka", GOP → "pe".
    s := coalesce(letters ->> right(w, 1), w);
  elsif w ~ '[^aeıioöuü]y$' then
    -- City, Derby: sondaki y "i" okunur.
    s := left(w, -1) || 'i';
  else
    s := w;
  end if;
  last_v := substring(s from '([aeıioöuü])[^aeıioöuü]*$');
  back := coalesce(last_v, 'e') in ('a', 'ı', 'o', 'u');
  ends_v := right(s, 1) in ('a', 'e', 'ı', 'i', 'o', 'ö', 'u', 'ü');
  hard := right(s, 1) in ('f', 's', 't', 'k', 'ç', 'ş', 'h', 'p');
  if p_kind = 'den' then
    return '''' || (case when hard then 't' else 'd' end)
                || (case when back then 'an' else 'en' end);
  end if;
  return '''' || (case when ends_v then 'y' else '' end)
              || (case when back then 'a' else 'e' end);
end;
$function$;

-- Transfer dönemi içinde mi (lig transfer_enabled + sezonun iki tarihi).
create or replace function public.in_transfer_window(p_season_id uuid, p_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select coalesce((
    select l.transfer_enabled
       and s.transfer_start_date is not null
       and s.transfer_end_date is not null
       and (p_at at time zone 'Europe/Istanbul')::date
           between (s.transfer_start_date at time zone 'Europe/Istanbul')::date
               and (s.transfer_end_date at time zone 'Europe/Istanbul')::date
      from public.seasons s
      join public.leagues l on l.id = s.league_id
     where s.id = p_season_id
  ), false)
$function$;

create table if not exists public.player_transfers (
  id uuid primary key default gen_random_uuid(),
  league_id uuid not null references public.leagues (id) on delete cascade,
  season_id uuid not null references public.seasons (id) on delete cascade,
  player_id uuid not null references public.players (id) on delete cascade,
  from_team_id uuid references public.teams (id) on delete set null,
  to_team_id uuid not null references public.teams (id) on delete cascade,
  created_at timestamptz not null default now(),
  actor uuid references auth.users (id) on delete set null,
  actor_role text,
  news_id uuid references public.news (id) on delete set null,
  request_id uuid references public.pending_actions (id) on delete set null
);
create index if not exists player_transfers_season_idx
  on public.player_transfers (season_id, created_at desc);
alter table public.player_transfers enable row level security;
revoke all on public.player_transfers from anon, authenticated;

-- Transfer haberi: dekupe / fotoğraf, iki takımın adı, arması, rengi.
create or replace function public.transfer_publish_news(p_transfer_id uuid)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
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
         nullif(p.photo_url, ''), nullif(p.main_position, '')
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
revoke all on function public.transfer_publish_news(uuid) from public;

-- Kadro tetikleyicisi: transferi kaydeder, isteniyorsa haber, bildirim.
create or replace function public.roster_transfer_log()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_start date;
  v_league uuid;
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_from uuid;
  v_forced uuid := nullif(current_setting('app.transfer_from', true), '')::uuid;
  v_id uuid;
  v_player text;
  v_to_name text;
  v_push uuid[];
  v_uid uuid;
begin
  if not coalesce(new.is_active, false) then
    return new;
  end if;
  begin
    select s.start_date, s.league_id into v_start, v_league
      from public.seasons s where s.id = new.season_id;
    if tg_op = 'UPDATE' and old.team_id is distinct from new.team_id
       and coalesce(old.is_active, false) then
      v_from := old.team_id;                        -- takımdan takıma
    elsif tg_op = 'UPDATE' and coalesce(old.is_active, false)
          and old.team_id is not distinct from new.team_id then
      return new;                                   -- değişiklik yok
    else
      -- Yeni kayıt ya da yeniden aktif: önceki takım verildiyse oradan;
      -- yoksa yalnız transfer döneminde serbestten (ilk kadro / toplu yükleme
      -- transfer değil).
      v_from := v_forced;
      if v_from is null and not public.in_transfer_window(new.season_id, now()) then
        return new;
      end if;
    end if;
    if v_from = new.team_id then
      return new;
    end if;

    insert into public.player_transfers (
      league_id, season_id, player_id, from_team_id, to_team_id, actor,
      actor_role, request_id
    ) values (
      v_league, new.season_id, new.player_id, v_from, new.team_id, auth.uid(),
      public.roster_actor_role(new.season_id, new.team_id),
      nullif(current_setting('app.transfer_request', true), '')::uuid
    ) returning id into v_id;

    if current_setting('app.transfer_news', true) = 'true' then
      begin
        perform public.transfer_publish_news(v_id);
      exception when others then
        raise warning 'transfer haberi: %', sqlerrm;
      end;
    end if;

    -- Bildirim: eski takımın sorumluları ve futbolcu (sessiz saatte yalnız
    -- uygulama içi).
    if v_from is not null then
      select trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), p.auth_uid
        into v_player, v_uid
        from public.players p where p.id = new.player_id;
      select x.name into v_to_name from public.teams x where x.id = new.team_id;
      select array_agg(distinct u) into v_push from (
        select tm.user_id as u from public.team_managers tm
         where tm.season_id = new.season_id and tm.team_id = v_from
           and tm.user_id is not null
        union
        select v_uid where v_uid is not null
      ) q;
      if v_push is not null then
        begin
        perform public.push_send_split(
          v_push,
          case when public.push_quiet_now() then '{}'::uuid[] else v_push end,
          'Transfer',
          v_player || ', ' || v_to_name || public.tr_ek(v_to_name, 'e')
            || ' transfer oldu.',
          '/',
          'transfer-' || v_id
        );
        exception when others then
          raise warning 'transfer bildirimi: %', sqlerrm;
        end;
      end if;
    end if;
  exception when others then
    -- Transfer kaydı yazılamasa da kadro işlemi engellenmez.
    raise warning 'roster_transfer_log: %', sqlerrm;
  end;
  return new;
end;
$function$;

drop trigger if exists roster_transfer_log on public.season_team_players;
create trigger roster_transfer_log
  after insert or update of team_id, is_active on public.season_team_players
  for each row execute function public.roster_transfer_log();

-- Tek adım transfer (admin, kurucu, hedef takımın bölge sorumlusu).
create or replace function public.transfer_player(
  p_season_id uuid,
  p_player_id uuid,
  p_to_team_id uuid,
  p_jersey integer default null,
  p_publish_news boolean default true
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_from public.season_team_players;
  v_dest public.season_team_players;
  v_id uuid;
begin
  if not (public.is_admin() or public.owns_season(p_season_id)
          or public.owns_season_team(p_season_id, p_to_team_id)) then
    raise exception 'Bu transferi doğrudan yapma yetkiniz yok; talep gönderin.'
      using errcode = '42501';
  end if;
  if not exists (select 1 from public.season_teams st
                  where st.season_id = p_season_id and st.team_id = p_to_team_id) then
    raise exception 'Takım bu sezona kayıtlı değil.';
  end if;
  select * into v_from from public.season_team_players
   where season_id = p_season_id and player_id = p_player_id
     and is_active and team_id <> p_to_team_id
   limit 1;
  if v_from.id is null then
    raise exception 'Futbolcu bu sezonda başka bir takımın kadrosunda değil.';
  end if;
  if p_jersey is not null and exists (
    select 1 from public.season_team_players
     where season_id = p_season_id and team_id = p_to_team_id
       and jersey_number = p_jersey and is_active and player_id <> p_player_id
  ) then
    raise exception 'Bu forma numarası takımda kullanılıyor.';
  end if;

  perform set_config('app.transfer_news',
    case when coalesce(p_publish_news, false) then 'true' else 'false' end, true);
  perform set_config('roster.source', 'transfer', true);
  select * into v_dest from public.season_team_players
   where season_id = p_season_id and team_id = p_to_team_id
     and player_id = p_player_id;
  if v_dest.id is not null then
    -- Hedef takımda eski (pasif) kaydı var: önce eski takım, sonra hedef.
    perform set_config('app.transfer_from', v_from.team_id::text, true);
    update public.season_team_players set is_active = false where id = v_from.id;
    update public.season_team_players
       set is_active = true, jersey_number = p_jersey::smallint
     where id = v_dest.id;
  else
    update public.season_team_players
       set team_id = p_to_team_id, jersey_number = p_jersey::smallint
     where id = v_from.id;
  end if;
  perform set_config('app.transfer_news', '', true);
  perform set_config('app.transfer_from', '', true);
  perform set_config('roster.source', '', true);

  select id into v_id from public.player_transfers
   where season_id = p_season_id and player_id = p_player_id
   order by created_at desc limit 1;
  return v_id;
end;
$function$;

-- Aynı sezonda başka takımdaki futbolcular (ekleme açıkken, yetkiliye).
create or replace function public.roster_transfer_candidates(
  p_season_id uuid,
  p_team_id uuid,
  p_q text default null,
  p_limit integer default 60
)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_q text := nullif(lower(translate(btrim(coalesce(p_q, '')), 'İIÇŞĞÜÖ', 'iıçşğüö')), '');
begin
  if not (public.is_admin()
          or public.owns_season_team(p_season_id, p_team_id)
          or public.manages_team(p_season_id, p_team_id))
     or not public.roster_add_allowed(p_season_id) then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(x order by x->>'name', x->>'surname')
    from (
      select jsonb_build_object(
        'id', p.id, 'name', p.name, 'surname', p.surname,
        'photo_url', p.photo_url, 'main_position', p.main_position,
        'birth_date', p.birth_date, 'jersey_number', stp.jersey_number,
        'team_id', t.id, 'team_name', t.name, 'team_logo', t.logo_url,
        'team_color', t.first_color) as x
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
      join public.teams t on t.id = stp.team_id
     where stp.season_id = p_season_id and stp.is_active
       and stp.team_id <> p_team_id
       and not exists (select 1 from public.season_team_players me
                        where me.season_id = p_season_id and me.team_id = p_team_id
                          and me.player_id = p.id and me.is_active)
       and (v_q is null or lower(translate(coalesce(p.name, '') || ' ' || coalesce(p.surname, ''),
                                           'İIÇŞĞÜÖ', 'iıçşğüö')) like '%' || v_q || '%')
     limit greatest(1, least(coalesce(p_limit, 60), 200))
    ) q
  ), '[]'::jsonb);
end;
$function$;

-- Sezonun transferleri + sezon başladıktan sonra kadrodan çıkanlar.
create or replace function public.season_transfers(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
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
        'photo_url', p.photo_url, 'news_id', pt.news_id,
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
        'photo_url', p.photo_url, 'news_id', null,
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

grant execute on function public.tr_ek(text, text) to anon, authenticated;
grant execute on function public.transfer_player(uuid, uuid, uuid, integer, boolean) to authenticated;
grant execute on function public.roster_transfer_candidates(uuid, uuid, text, integer) to authenticated;
grant execute on function public.season_transfers(uuid) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.review_pending_action(p_action_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a         public.pending_actions;
  v_player  uuid;
  v_jersey  smallint;
  v_p       jsonb;
  v_current public.season_team_players;
begin
  select * into a from public.pending_actions
  where id = p_action_id
  for update;

  if not found then
    raise exception 'Talep bulunamadı.';
  end if;
  if not (public.owns_league(a.league_id)
          or public.owns_season_team(a.season_id, a.team_id)) then
    raise exception 'Bu talebi inceleme yetkiniz yok.';
  end if;
  if a.status <> 'pending' then
    raise exception 'Talep zaten sonuçlanmış (%).', a.status;
  end if;

  if p_approve then
    v_player := nullif(a.payload ->> 'player_id', '')::uuid;
    v_jersey := nullif(a.payload ->> 'jersey_number', '')::smallint;

    if a.action_type = 'roster_add' then
      if v_player is null then
        v_p := a.payload -> 'player';
        if v_p is null
           or coalesce(trim(v_p ->> 'name'), '') = ''
           or coalesce(trim(v_p ->> 'surname'), '') = ''
           or nullif(v_p ->> 'birth_date', '') is null then
          raise exception 'Yeni oyuncu için ad, soyad ve doğum tarihi gerekli.';
        end if;
        if not public.manual_player_create_allowed() then
          raise exception 'Yeni futbolcu ekleme kapalı. Futbolcu uygulamadan kayıt olsun; sonra listeden seçin.';
        end if;
        insert into public.players (
          name, surname, birth_date, phone, main_position, preferred_foot
        ) values (
          trim(v_p ->> 'name'),
          trim(v_p ->> 'surname'),
          (v_p ->> 'birth_date')::date,
          public.phone_raw10(v_p ->> 'phone'),
          nullif(trim(v_p ->> 'main_position'), ''),
          nullif(trim(v_p ->> 'preferred_foot'), '')
        )
        returning id into v_player;
      end if;

      select * into v_current from public.season_team_players
      where season_id = a.season_id and player_id = v_player;

      if found and v_current.is_active and v_current.team_id <> a.team_id
         and coalesce((a.payload ->> 'transfer')::boolean, false) is not true then
        raise exception 'Oyuncu bu sezon başka bir takımda kayıtlı.';
      end if;

      -- Transfer talebi (not 37): haber seçimi ve talep kimliği kadro
      -- tetikleyicisine (roster_transfer_log) iletilir.
      if coalesce((a.payload ->> 'transfer')::boolean, false) then
        perform set_config('app.transfer_news',
          case when coalesce((a.payload ->> 'publish_news')::boolean, false)
               then 'true' else 'false' end, true);
        perform set_config('app.transfer_request', a.id::text, true);
      end if;

      if found then
        update public.season_team_players
        set team_id = a.team_id,
            is_active = true,
            jersey_number = coalesce(v_jersey, jersey_number)
        where id = v_current.id;
      else
        insert into public.season_team_players (
          season_id, team_id, player_id, jersey_number, is_active
        ) values (a.season_id, a.team_id, v_player, v_jersey, true);
      end if;
      perform set_config('app.transfer_news', '', true);
      perform set_config('app.transfer_request', '', true);

      -- Esameden (kimlikle) gelen talep: oyuncu o maçın esamesine de yazılır
      -- (maç başlamış ya da bitmiş olsa da; yedek olarak, listenin sonuna).
      if nullif(a.payload ->> 'match_id', '') is not null then
        insert into public.match_rosters (
          match_id, league_id, season_id, team_id, player_id, is_home,
          is_starting, jersey_number, list_order
        )
        select m.id, m.league_id, m.season_id, a.team_id, v_player,
               (m.home_team_id = a.team_id)::text, false,
               coalesce(v_jersey, (select stp.jersey_number
                                     from public.season_team_players stp
                                    where stp.season_id = a.season_id
                                      and stp.player_id = v_player
                                      and stp.is_active limit 1)),
               (select coalesce(max(mr.list_order) + 1, 0)
                  from public.match_rosters mr
                 where mr.match_id = m.id and mr.team_id = a.team_id)
          from public.matches m
         where m.id = (a.payload ->> 'match_id')::uuid
           and a.team_id in (m.home_team_id, m.away_team_id)
           and not exists (select 1 from public.match_rosters mr
                            where mr.match_id = m.id and mr.player_id = v_player);
      end if;

    elsif a.action_type = 'roster_remove' then
      update public.season_team_players
      set is_active = false
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player;
      if not found then
        raise exception 'Oyuncu bu takımın kadrosunda değil.';
      end if;

    elsif a.action_type = 'jersey_change' then
      if v_jersey is not null and exists (
        select 1 from public.season_team_players
        where season_id = a.season_id and team_id = a.team_id
          and jersey_number = v_jersey and is_active
          and player_id <> v_player
      ) then
        raise exception 'Bu forma numarası takımda kullanılıyor.';
      end if;
      update public.season_team_players
      set jersey_number = v_jersey
      where season_id = a.season_id
        and team_id = a.team_id
        and player_id = v_player
        and is_active;
      if not found then
        raise exception 'Oyuncu bu takımın aktif kadrosunda değil.';
      end if;
    end if;
  end if;

  update public.pending_actions
  set status = case when p_approve then 'approved' else 'rejected' end,
      review_note = p_note,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      payload = case
        when p_approve and a.action_type = 'roster_add' and v_player is not null
          then payload || jsonb_build_object('player_id', v_player)
        else payload
      end
  where id = a.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.pending_action_text(a pending_actions)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select concat_ws(' · ',
    (select t.name from public.teams t where t.id = a.team_id),
    coalesce(
      (select nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), '')
         from public.players p
        where p.id = nullif(a.payload ->> 'player_id', '')::uuid),
      nullif(trim(coalesce(a.payload -> 'player' ->> 'name', '') || ' '
                  || coalesce(a.payload -> 'player' ->> 'surname', '')), ''),
      'Futbolcu'
    ),
    case a.action_type
      when 'roster_add' then
        case when coalesce((a.payload ->> 'transfer')::boolean, false)
          then coalesce((
            select t.name || public.tr_ek(t.name, 'den') || ' transfer'
              from public.season_team_players o
              join public.teams t on t.id = o.team_id
             where o.season_id = a.season_id
               and o.player_id = nullif(a.payload ->> 'player_id', '')::uuid
               and o.is_active and o.team_id <> a.team_id
             limit 1), 'transfer')
          else 'kadroya ekleme' end
      when 'roster_remove' then 'kadrodan çıkarma'
      when 'jersey_change' then 'forma numarası'
      else a.action_type
    end
  )
$function$;

commit;
