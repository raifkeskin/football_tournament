-- Kişiye özel davet linki: ligmasasi.com/p/<kod>.
-- Takım sorumlusu / admin, "Uygulama katılımı" listesinden kayıtsız futbolcuya
-- WhatsApp'tan gönderir. Numara sistemde yoksa da gönderilir (WhatsApp'ta
-- kişi seçilir). Futbolcunun onaylı gol videosu varsa mesaj ve sayfa en son
-- golünü öne çıkarır.
-- Kod futbolcu + takım + sezon başına bir tanedir; tekrar davette aynı kod.
-- Sayfa (web/p.html) kodu anon `invite_page` ile okur: ad, takım, sezon
-- istatistiği, gol videoları. Telefon, doğum tarihi ve fotoğraf yok.
-- Eski sürümler: team_app_adoption ve team_invite_player yalnız alan ekler;
-- eski derleme davet düğmesini yine yalnız numarası geçerli olana gösterir.
-- Geri alma: supabase/manual/rollback_20261204200000_invite_links.sql

create table if not exists public.invite_links (
  code text primary key,
  player_id uuid not null references public.players(id) on delete cascade,
  season_id uuid not null references public.seasons(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  open_count integer not null default 0,
  last_opened_at timestamptz,
  unique (player_id, season_id, team_id)
);
alter table public.invite_links enable row level security;
-- Doğrudan okuma/yazma yok; yalnız aşağıdaki fonksiyonlar.
revoke all on public.invite_links from anon, authenticated;

-- 8 karakterlik kod (karışan I, O, 0, 1 yok); 32 harfli alfabe, tahmin edilemez.
create or replace function public._invite_code()
returns text
language sql
volatile
set search_path to ''
as $$
  select string_agg(
           substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (get_byte(s.b, i) % 32) + 1, 1),
           '' order by i)
    from (select pg_catalog.uuid_send(pg_catalog.gen_random_uuid()) as b) s,
         pg_catalog.generate_series(0, 7) as i
$$;
revoke all on function public._invite_code() from public, anon, authenticated;

-- Video futbolcunun kendi golü mü: olaysız (dakikasız) video ya da olayı bu
-- futbolcunun kendi kalesine olmayan golü (rakibin kendi kalesine attığı
-- gol sayılmaz).
create or replace function public._invite_own_goal(p_event_id uuid, p_player_id uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select p_event_id is null or exists (
    select 1 from public.match_events e
     where e.id = p_event_id
       and e.event_type = 'goal'
       and e.player_id = p_player_id
       and not coalesce(e.is_own_goal, false))
$$;
revoke all on function public._invite_own_goal(uuid, uuid) from public, anon, authenticated;

-- Futbolcunun bu sezondaki onaylı gol videoları: sayı ve en son golü.
create or replace function public._invite_goal_info(p_player_id uuid, p_season_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  with g as (
    select h.id, h.minute, h.added_minute, m.week, m.home_score, m.away_score,
           m.match_date, m.match_time,
           ht.name as home, ht.logo_url as home_logo,
           aw.name as away, aw.logo_url as away_logo
      from public.match_highlights h
      join public.matches m on m.id = h.match_id
      join public.teams ht on ht.id = m.home_team_id
      join public.teams aw on aw.id = m.away_team_id
     where h.player_id = p_player_id
       and h.kind = 'goal'
       and h.status = 'approved'
       and coalesce(h.video_id, '') <> ''
       and m.season_id = p_season_id
       and m.deleted_at is null
       and public._invite_own_goal(h.match_event_id, h.player_id)
  )
  select jsonb_build_object(
    'videos', (select count(*) from g),
    'goal', (select jsonb_build_object(
                      'highlight_id', g.id, 'minute', g.minute,
                      'added', g.added_minute, 'week', g.week,
                      'home', g.home, 'away', g.away,
                      'home_logo', g.home_logo, 'away_logo', g.away_logo,
                      'hs', g.home_score, 'as', g.away_score)
               from g
              order by g.match_date desc nulls last, g.match_time desc nulls last,
                       g.minute desc nulls last
              limit 1))
$$;
revoke all on function public._invite_goal_info(uuid, uuid) from public, anon, authenticated;

-- Katılım listesi: her kayıtsız futbolcu paylaşılabilir (can_share) ve gol
-- videosu sayısı (videos) eklendi; videosu olan kayıtsızlar üstte.
create or replace function public.team_app_adoption(p_season_id uuid, p_team_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    return null;
  end if;
  return (
    with r as (
      select p.id,
             trim(concat_ws(' ', nullif(trim(p.name), ''),
                                 nullif(trim(p.surname), ''))) as name,
             p.auth_uid is not null as registered,
             nullif(trim(coalesce(p.phone, '')), '') is not null as has_phone,
             p.auth_uid is null and coalesce(p.phone, '') ~ '^5[0-9]{9}$' as can_invite,
             p.auth_uid is null as can_share,
             (select count(*) from public.match_highlights h
                join public.matches m on m.id = h.match_id
               where h.player_id = p.id
                 and h.kind = 'goal'
                 and h.status = 'approved'
                 and coalesce(h.video_id, '') <> ''
                 and m.season_id = p_season_id
                 and m.deleted_at is null
                 and public._invite_own_goal(h.match_event_id, h.player_id)) as videos,
             (select max(i.created_at) from public.player_invites i
               where i.player_id = p.id) as invited_at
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
                 'registered', registered, 'has_phone', has_phone,
                 'can_invite', can_invite, 'can_share', can_share,
                 'videos', videos, 'invited_at', invited_at)
               order by registered, videos desc, can_invite desc, has_phone desc, name)
          from r), '[]'::jsonb)
    )
  );
end;
$$;

-- Davet: yetki + kadro + kayıtsızlık. Numara artık şart değil (yoksa ya da
-- geçersizse phone boş döner, WhatsApp'ta kişi seçilir). Kişiye özel kodu
-- oluşturur (varsa aynısı), daveti yazar; mesaj için ad, turnuva, kod ve
-- en son gol videosunu döner.
create or replace function public.team_invite_player(
  p_season_id uuid, p_team_id uuid, p_player_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v_phone text;
  v_name text;
  v_league text;
  v_code text;
  v_goal jsonb;
begin
  if not public.team_adoption_allowed(p_season_id, p_team_id) then
    raise exception 'Bu takımın futbolcularını davet edemezsiniz.';
  end if;
  select p.phone, trim(coalesce(p.name, ''))
    into v_phone, v_name
    from public.players p
   where p.id = p_player_id
     and p.auth_uid is null
     and exists (
       select 1 from public.season_team_players stp
        where stp.season_id = p_season_id and stp.team_id = p_team_id
          and stp.player_id = p.id and stp.is_active);
  if not found then
    raise exception 'Futbolcu bu kadroda değil ya da zaten uygulamada.';
  end if;
  select l.name into v_league
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;

  select il.code into v_code
    from public.invite_links il
   where il.player_id = p_player_id and il.season_id = p_season_id
     and il.team_id = p_team_id;
  while v_code is null loop
    begin
      insert into public.invite_links (code, player_id, season_id, team_id, created_by)
      values (public._invite_code(), p_player_id, p_season_id, p_team_id, auth.uid())
      returning code into v_code;
    exception when unique_violation then
      -- Aynı anda başka davet kodu yazdıysa onunki; kod çakıştıysa yeniden.
      select il.code into v_code
        from public.invite_links il
       where il.player_id = p_player_id and il.season_id = p_season_id
         and il.team_id = p_team_id;
    end;
  end loop;

  v_goal := public._invite_goal_info(p_player_id, p_season_id);

  insert into public.player_invites (player_id, season_id, team_id, invited_by)
  values (p_player_id, p_season_id, p_team_id, auth.uid());
  return jsonb_build_object(
    'phone', case when coalesce(v_phone, '') ~ '^5[0-9]{9}$' then v_phone else '' end,
    'name', v_name,
    'league', coalesce(v_league, ''),
    'code', v_code,
    'url', 'https://ligmasasi.com/p/' || v_code,
    'videos', coalesce((v_goal ->> 'videos')::int, 0),
    'goal', v_goal -> 'goal');
end;
$$;

-- Davet sayfası (anon): kodun futbolcusu, takımı, sezon istatistiği ve gol
-- videoları. Açılma sayısını artırır. Kod yoksa null.
create or replace function public.invite_page(p_code text)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $$
declare
  v public.invite_links%rowtype;
  v_goal jsonb;
begin
  select * into v from public.invite_links
   where code = upper(trim(coalesce(p_code, '')));
  if not found then
    return null;
  end if;
  update public.invite_links
     set open_count = open_count + 1, last_opened_at = now()
   where code = v.code;
  v_goal := public._invite_goal_info(v.player_id, v.season_id);
  return (
    select jsonb_build_object(
      'player_id', p.id,
      'name', trim(concat_ws(' ', nullif(trim(p.name), ''), nullif(trim(p.surname), ''))),
      'position', case when p.main_position in ('Kaleci', 'Defans', 'Orta Saha', 'Forvet')
                       then p.main_position end,
      'registered', p.auth_uid is not null,
      'team', jsonb_build_object('name', t.name, 'logo', t.logo_url, 'color', t.first_color),
      'league', jsonb_build_object('name', l.name, 'logo', l.logo_url),
      'season', s.name,
      'stats', jsonb_build_object(
        'matches', (select count(distinct mr.match_id)
                      from public.match_rosters mr
                      join public.matches m on m.id = mr.match_id
                     where mr.player_id = p.id and m.season_id = v.season_id
                       and m.status = 'finished' and m.deleted_at is null),
        'goals', (select count(*)
                    from public.match_events e
                    join public.matches m on m.id = e.match_id
                   where e.player_id = p.id and e.event_type = 'goal'
                     and not coalesce(e.is_own_goal, false)
                     and m.season_id = v.season_id and m.deleted_at is null),
        'assists', (select count(*)
                      from public.match_events e
                      join public.matches m on m.id = e.match_id
                     where e.assist_player_id = p.id and e.event_type = 'goal'
                       and m.season_id = v.season_id and m.deleted_at is null),
        'motm', (select count(*)
                   from public.match_events e
                   join public.matches m on m.id = e.match_id
                  where e.player_id = p.id and e.event_type = 'man_of_the_match'
                    and m.season_id = v.season_id and m.deleted_at is null)),
      'videos', coalesce((v_goal ->> 'videos')::int, 0),
      'goal', v_goal -> 'goal')
      from public.players p
      join public.teams t on t.id = v.team_id
      join public.seasons s on s.id = v.season_id
      join public.leagues l on l.id = s.league_id
     where p.id = v.player_id
       and s.deleted_at is null
  );
end;
$$;
revoke all on function public.invite_page(text) from public;
grant execute on function public.invite_page(text) to anon, authenticated;
