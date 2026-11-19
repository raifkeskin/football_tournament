-- Telefon bildirimi kademeleri (2026-11-19).
--
-- Uygulama içi Bildirimler listesi eskisi gibi geniş kitleye yazılır;
-- TELEFONA yalnız kişinin seçtikleri gider:
--   * Maçlar için kademe: 0 Kapalı · 1 Yalnız sonuç · 2 Tüm detaylar
--     (maç başladı, goller, ilk yarı, sonuç). Kişinin kendi takımı
--     (lvl_my_team, varsayılan 2), grubundaki diğer maçlar (lvl_group, 0),
--     turnuvanın tüm maçları (lvl_league; sahip/bölge sorumlusu 2, diğerleri
--     0), takip edilen takım ve turnuva (push_level, varsayılan 0).
--   * Takip edilen oyuncu (user_follows.kind='player', push_level>0): o
--     oyuncunun golü, asisti, kartı, maçın oyuncusu.
--   * Anket (k_poll) ve haberler (k_news): futbolcu/sorumluda açık,
--     taraftarda kapalı başlar.
--   * Kendiliğinden (ana anahtar açıksa): maç saati değişti (iki takım),
--     katılım sorusu, golünün videosu (golcü + asist), Haftanın Enleri'ne
--     seçildin, cezan onaylandı, esame / onaylar.
-- Mevcut kullanıcıların davranışı korunur: eski ayarlardan kademe çıkarılır;
-- takiplerde telefon yalnız futbolcu/sorumlu ya da bildirim davetini kabul
-- etmiş kişide açık kalır. Yeni takipler kapalı başlar.

-- ---------------------------------------------------------------------------
-- Sütunlar
-- ---------------------------------------------------------------------------
alter table public.notification_prefs
  add column if not exists lvl_my_team smallint
    check (lvl_my_team between 0 and 2),
  add column if not exists lvl_group smallint
    check (lvl_group between 0 and 2),
  add column if not exists lvl_league smallint
    check (lvl_league between 0 and 2),
  add column if not exists k_poll boolean;
-- Haberler: boşsa role göre (futbolcu/sorumlu açık, taraftar kapalı).
alter table public.notification_prefs alter column k_news drop default;

alter table public.user_follows
  add column if not exists push_level smallint not null default 0
    check (push_level between 0 and 2);
alter table public.followed_teams
  add column if not exists push_level smallint not null default 0
    check (push_level between 0 and 2);
alter table public.followed_leagues
  add column if not exists push_level smallint not null default 0
    check (push_level between 0 and 2);
alter table public.league_followers
  add column if not exists push_level smallint not null default 0
    check (push_level between 0 and 2);

-- ---------------------------------------------------------------------------
-- Mevcut ayarların aktarımı
-- ---------------------------------------------------------------------------
-- Eski tür anahtarlarından kademe: canlı ya da gol açık → 2, yalnız sonuç → 1.
create or replace function public._push_lvl_from_old(p public.notification_prefs)
returns smallint
language sql
immutable
set search_path to ''
as $$
  select case
    when coalesce(p.k_live, true) or coalesce(p.k_goal, true) then 2
    when coalesce(p.k_result, true) then 1
    else 0
  end::smallint
$$;

update public.notification_prefs p set
  lvl_my_team = case when coalesce(p.scope_my_team, true)
                     then public._push_lvl_from_old(p) else 0 end,
  lvl_group = case when coalesce(p.scope_group, false)
                   then public._push_lvl_from_old(p) else 0 end,
  lvl_league = case when coalesce(p.scope_league, false)
                    then public._push_lvl_from_old(p) else null end
where p.lvl_my_team is null;

-- Telefona bugün de giden takipçiler: futbolcu/sorumlu/yönetici ya da
-- bildirim davetini kabul eden.
create or replace function public._push_is_member(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (select 1 from public.season_team_players stp
                   join public.players p on p.id = stp.player_id
                  where stp.is_active and p.auth_uid = p_uid)
      or exists (select 1 from public.team_managers t where t.user_id = p_uid)
      or exists (select 1 from public.league_owners o where o.user_id = p_uid)
      or exists (select 1 from public.region_owners r where r.user_id = p_uid)
      or exists (select 1 from public.admins a where a.user_id = p_uid)
$$;

with keep as (
  select u.id as uid,
         case when coalesce(np.scope_followed, true)
              then coalesce(public._push_lvl_from_old(np), 2) else 0 end as lvl
    from auth.users u
    left join public.notification_prefs np on np.user_id = u.id
   where public._push_is_member(u.id) or np.opted_in_at is not null
)
update public.user_follows f set push_level =
  case when f.kind = 'player' then least(keep.lvl, 2) else keep.lvl end
  from keep where keep.uid = f.user_id and f.push_level = 0;

with keep as (
  select u.id as uid,
         case when coalesce(np.scope_followed, true)
              then coalesce(public._push_lvl_from_old(np), 2) else 0 end as lvl
    from auth.users u
    left join public.notification_prefs np on np.user_id = u.id
   where public._push_is_member(u.id) or np.opted_in_at is not null
)
update public.followed_teams f set push_level = keep.lvl
  from keep where keep.uid = f.user_id and f.push_level = 0;

with keep as (
  select u.id as uid, coalesce(public._push_lvl_from_old(np), 2) as lvl
    from auth.users u
    left join public.notification_prefs np on np.user_id = u.id
   where np.opted_in_at is not null
)
update public.followed_leagues f set push_level = keep.lvl
  from keep where keep.uid = f.user_id and f.push_level = 0;

-- ---------------------------------------------------------------------------
-- Yardımcılar
-- ---------------------------------------------------------------------------

-- Uygulama içi listeye herkes, telefona yalnız [p_push] (ana anahtarı açık
-- olanlar). Demo / pasif turnuvada hiçbir şey yazılmaz.
create or replace function public.push_send_split(
  p_inapp uuid[],
  p_push uuid[],
  p_title text,
  p_body text,
  p_url text default '/',
  p_tag text default null
)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_kind text := nullif(split_part(coalesce(p_tag, ''), '-', 1), '');
  v_ref text := nullif(substr(coalesce(p_tag, ''), length(coalesce(v_kind, '')) + 2), '');
  v_push uuid[] := coalesce(p_push, '{}');
begin
  if public.push_ref_is_demo(v_kind, v_ref) then
    return;
  end if;
  begin
    insert into public.notifications (user_id, title, body, kind, ref_id)
    select distinct u, p_title, p_body, v_kind,
           case when v_ref ~* '^[0-9a-f-]{36}$' then v_ref::uuid end
      from unnest(coalesce(p_inapp, '{}')) u
     where u is not null
       and not (u = any (v_push))
       and exists (select 1 from auth.users au where au.id = u);
  exception when others then
    raise warning 'push_send_split notifications: %', sqlerrm;
  end;
  if cardinality(v_push) > 0 then
    perform public.push_send(v_push, p_title, p_body, coalesce(p_url, '/'), p_tag, true);
  end if;
end;
$$;

revoke all on function public.push_send_split(uuid[], uuid[], text, text, text, text)
  from public, anon, authenticated;

-- Maçın iki takımının sezondaki futbolcuları (hesaplı) ve takım sorumluları.
create or replace function public.match_team_members(p_match_id uuid)
returns uuid[]
language sql
stable
security definer
set search_path to ''
as $$
  with m as (select season_id, home_team_id, away_team_id
               from public.matches where id = p_match_id)
  select coalesce(array_agg(distinct uid), '{}') from (
    select p.auth_uid as uid
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
      join m on stp.season_id = m.season_id
     where stp.is_active and stp.team_id in (m.home_team_id, m.away_team_id)
    union
    select tm.user_id from public.team_managers tm
      join m on tm.season_id = m.season_id
     where tm.team_id in (m.home_team_id, m.away_team_id)
  ) x where uid is not null
$$;

-- Maç bildiriminin TELEFON alıcıları: kademesi [p_min] ya da üstü olanlar
-- (1 = sonuç, 2 = tüm detaylar).
create or replace function public.push_match_targets(p_match_id uuid, p_min int)
returns uuid[]
language sql
stable
security definer
set search_path to ''
as $$
  with m as (
    select mt.season_id, coalesce(mt.league_id, s.league_id) as league_id,
           mt.group_id, mt.home_team_id, mt.away_team_id, g.region_id
      from public.matches mt
      left join public.seasons s on s.id = mt.season_id
      left join public.groups g on g.id = mt.group_id
     where mt.id = p_match_id
  ),
  members as (
    select p.auth_uid as uid, stp.team_id
      from public.season_team_players stp
      join public.players p on p.id = stp.player_id
      join m on stp.season_id = m.season_id
     where stp.is_active
    union
    select tm.user_id, tm.team_id
      from public.team_managers tm join m on tm.season_id = m.season_id
  ),
  mg as (
    select mb.uid, mb.team_id, st.group_id
      from members mb join m on true
      left join public.season_teams st
        on st.season_id = m.season_id and st.team_id = mb.team_id
  ),
  ids as (
    -- Takımımın maçları
    select mg.uid from mg join m on mg.team_id in (m.home_team_id, m.away_team_id)
      left join public.notification_prefs np on np.user_id = mg.uid
     where coalesce(np.lvl_my_team, 2) >= p_min
    union
    -- Grubumdaki diğer maçlar
    select mg.uid from mg join m on mg.group_id = m.group_id
      left join public.notification_prefs np on np.user_id = mg.uid
     where coalesce(np.lvl_group, 0) >= p_min
    union
    -- Turnuvanın tüm maçları
    select mg.uid from mg
      left join public.notification_prefs np on np.user_id = mg.uid
     where coalesce(np.lvl_league, 0) >= p_min
    union
    -- Turnuva sahibi ve bölge sorumlusu (varsayılan tüm detaylar)
    select o.user_id from public.league_owners o join m on o.league_id = m.league_id
      left join public.notification_prefs np on np.user_id = o.user_id
     where coalesce(np.lvl_league, 2) >= p_min
    union
    select ro.user_id from public.region_owners ro join m on ro.region_id = m.region_id
      left join public.notification_prefs np on np.user_id = ro.user_id
     where coalesce(np.lvl_league, 2) >= p_min
    union
    -- Takip ettiğim takımlar
    select uf.user_id from public.user_follows uf join m
        on uf.kind = 'team' and uf.target_id in (m.home_team_id, m.away_team_id)
     where uf.push_level >= p_min
    union
    select f.user_id from public.followed_teams f join m
        on f.team_id in (m.home_team_id, m.away_team_id)
     where f.push_level >= p_min
    union
    -- Takip ettiğim turnuvalar
    select fl.user_id from public.followed_leagues fl join m on fl.league_id = m.league_id
     where fl.push_level >= p_min
    union
    select lf.user_id from public.league_followers lf join m on lf.league_id = m.league_id
     where lf.push_level >= p_min
  )
  select coalesce(array_agg(distinct uid), '{}') from ids where uid is not null
$$;

-- Bir oyuncuyu telefon bildirimiyle takip edenler.
create or replace function public.player_push_followers(p_player_ids uuid[])
returns uuid[]
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(array_agg(distinct uf.user_id), '{}')
    from public.user_follows uf
   where uf.kind = 'player' and uf.push_level > 0
     and uf.target_id = any (p_player_ids)
$$;

revoke all on function public.match_team_members(uuid) from public, anon, authenticated;
revoke all on function public.push_match_targets(uuid, int) from public, anon, authenticated;
revoke all on function public.player_push_followers(uuid[]) from public, anon, authenticated;
CREATE OR REPLACE FUNCTION public.push_ref_is_demo(p_kind text, p_ref text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v_league uuid;
begin
  -- Etiketsiz Instagram gönderisi: approval-ig<news id>.
  if p_kind = 'approval' and p_ref ~* '^ig[0-9a-f-]{36}$' then
    select s.league_id into v_league
      from public.news n join public.seasons s on s.id = n.season_id
     where n.id = substr(p_ref, 3)::uuid;
    return public.league_push_muted(v_league);
  end if;
  -- Yayın linki uyuşmazlığı: yt-conflict-<id>.
  if p_kind = 'yt' and p_ref ~* '^conflict-[0-9a-f-]{36}$' then
    select c.league_id into v_league
      from public.youtube_link_conflicts c
     where c.id = substr(p_ref, 10)::uuid;
    return public.league_push_muted(v_league);
  end if;

  -- Gol videosu hazır: clip-<match_highlights id>.
  if p_kind = 'clip' and p_ref ~* '^[0-9a-f-]{36}$' then
    select coalesce(m.league_id, s.league_id) into v_league
      from public.match_highlights h
      join public.matches m on m.id = h.match_id
      left join public.seasons s on s.id = m.season_id
     where h.id = p_ref::uuid;
    return public.league_push_muted(v_league);
  end if;

  if p_ref is null or p_ref !~* '^[0-9a-f-]{36}$' then
    return false;
  end if;
  v_id := p_ref::uuid;
  if p_kind in ('reminder', 'schedule', 'live', 'goal', 'result', 'attend', 'esame') then
    select coalesce(m.league_id, s.league_id) into v_league
      from public.matches m left join public.seasons s on s.id = m.season_id
     where m.id = v_id;
  elsif p_kind = 'news' then
    select s.league_id into v_league
      from public.news n join public.seasons s on s.id = n.season_id
     where n.id = v_id;
  elsif p_kind in ('penalty', 'penaltyok') then
    select coalesce(m.league_id, s.league_id) into v_league
      from public.player_penalties pp
      left join public.matches m on m.id = pp.match_id
      left join public.seasons s on s.id = pp.season_id
     where pp.id = v_id;
  elsif p_kind in ('approval', 'roster') then
    select coalesce(pa.league_id, s.league_id) into v_league
      from public.pending_actions pa left join public.seasons s on s.id = pa.season_id
     where pa.id = v_id;
  end if;
  return public.league_push_muted(v_league);
exception when others then
  return false;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.matches_push_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  -- Sonuç
  if tg_op = 'UPDATE' and new.status = 'finished'
     and old.status is distinct from 'finished' then
    -- Her maça bir kez: bitir → düzelt → yeniden bitir tekrar göndermez.
    if not public.match_push_once(new.id, 'result') then
      return new;
    end if;
    perform public.push_send_split(
      public.match_audience(new.id, true),
      public.push_match_targets(new.id, 1),
      'Maç sonucu',
      public.match_score_text(new.id, coalesce(new.home_score, 0), coalesce(new.away_score, 0)),
      '/',
      'result-' || new.id
    );
    return new;
  end if;

  -- Maç başladı
  if tg_op = 'UPDATE' and new.status = 'live'
     and old.status = 'notStarted' then
    if not public.match_push_once(new.id, 'live') then
      return new;
    end if;
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_match_targets(new.id, 2),
      'Maç başladı',
      public.match_title(new.id),
      '/',
      'live-' || new.id
    );
    return new;
  end if;

  -- İlk yarı sonucu
  if tg_op = 'UPDATE' and new.status = 'halftime'
     and old.status is distinct from 'halftime' then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_match_targets(new.id, 2),
      'İlk yarı sonucu',
      public.match_score_text(new.id, coalesce(new.home_score, 0), coalesce(new.away_score, 0)),
      '/',
      'live-' || new.id
    );
    return new;
  end if;

  -- Tarih / saat belirlendi ya da değişti (yalnızca oynanmamış maç).
  -- Yeni eklenen maçta yalnızca 7 gün içindekiler bildirilir (toplu
  -- fikstür girişinde onlarca bildirim gitmesin).
  if new.status = 'notStarted' and new.match_date is not null
     and coalesce(new.match_time, '') <> ''
     and (
       (tg_op = 'INSERT' and new.match_date <= current_date + 7)
       or (tg_op = 'UPDATE' and (
         new.match_date is distinct from old.match_date
         or new.match_time is distinct from old.match_time))
     ) then
    -- Saat değişti: iki takımın futbolcu ve sorumlularına telefon (sessiz
    -- saat dışında); planlandı: yalnız uygulama içi.
    perform public.push_send_split(
      public.match_audience(new.id, false),
      case
        when tg_op = 'UPDATE' and old.match_date is not null
             and not public.push_quiet_now()
          then public.match_team_members(new.id)
        else '{}'::uuid[]
      end,
      case
        when tg_op = 'UPDATE' and old.match_date is not null
          then 'Maç saati değişti'
        else 'Maç planlandı'
      end,
      public.match_title(new.id) || E'\n' ||
        public.tr_match_when(new.match_date, new.match_time),
      '/',
      'schedule-' || new.id
    );
  end if;
  return new;
end;
$function$

;

CREATE OR REPLACE FUNCTION public.match_events_goal_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_m record;
  v_home int;
  v_away int;
  v_scorer text;
  v_assist text;
  v_body text;
  v_to uuid[];
  v_push uuid[];
begin
  if new.event_type <> 'goal' then
    return new;
  end if;
  select id, status, home_team_id, away_team_id into v_m
    from public.matches where id = new.match_id;
  if v_m.id is null or v_m.status not in ('live', 'halftime') then
    return new;
  end if;

  select
    count(*) filter (where (e.team_id = v_m.home_team_id and not coalesce(e.is_own_goal, false))
                        or (e.team_id = v_m.away_team_id and coalesce(e.is_own_goal, false))),
    count(*) filter (where (e.team_id = v_m.away_team_id and not coalesce(e.is_own_goal, false))
                        or (e.team_id = v_m.home_team_id and coalesce(e.is_own_goal, false)))
    into v_home, v_away
    from public.match_events e
   where e.match_id = new.match_id and e.event_type = 'goal';

  select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) into v_scorer
    from public.players where id = new.player_id;
  select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) into v_assist
    from public.players where id = new.assist_player_id;

  v_body := public.match_score_text(new.match_id, v_home, v_away)
    || E'\n'
    || coalesce(public.minute_label(new.minute, new.added_minute) || ' ', '')
    || coalesce(nullif(v_scorer, ''), 'Gol')
    || case when coalesce(new.is_own_goal, false) then ' (K.K.)'
            when coalesce(new.is_penalty, false) then ' (P)' else '' end
    || case when nullif(v_assist, '') is not null
            then ' (Asist: ' || v_assist || ')' else '' end;

  v_to := public.match_audience(new.match_id, false);
  v_push := public.push_match_targets(new.match_id, 2);
  if new.player_id is not null and not coalesce(new.is_own_goal, false) then
    v_to := v_to || coalesce((
      select array_agg(uf.user_id) from public.user_follows uf
       where uf.kind = 'player'
         and uf.target_id in (new.player_id, new.assist_player_id)), '{}');
    -- Oyuncu takibi: golü atan ve asist yapanı takip edenler.
    v_push := v_push || public.player_push_followers(
      array_remove(array[new.player_id, new.assist_player_id], null));
    perform set_config('push.scorer', new.player_id::text, true);
    perform set_config('push.players',
      concat_ws(',', new.player_id::text, new.assist_player_id::text), true);
  end if;

  perform public.push_send_split(v_to, v_push, 'GOL!', v_body, '/', 'goal-' || new.match_id);
  perform set_config('push.scorer', '', true);
  perform set_config('push.players', '', true);
  return new;
end;
$function$

;

-- Takip edilen oyuncunun kartı ve maçın oyuncusu seçilmesi (yalnız onu
-- telefon bildirimiyle takip edenlere).
create or replace function public.match_events_follow_push()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_m record;
  v_name text;
  v_to uuid[];
  v_title text;
begin
  if new.player_id is null
     or new.event_type not in ('yellow_card', 'red_card', 'man_of_the_match') then
    return new;
  end if;
  select id, status, match_date into v_m from public.matches where id = new.match_id;
  if v_m.id is null then
    return new;
  end if;
  -- Kart canlı maçta; maçın oyuncusu maç günü ya da ertesi gün.
  if new.event_type <> 'man_of_the_match' and v_m.status not in ('live', 'halftime') then
    return new;
  end if;
  if new.event_type = 'man_of_the_match'
     and (v_m.match_date is null or v_m.match_date < current_date - 1) then
    return new;
  end if;
  v_to := public.player_push_followers(array[new.player_id]);
  if cardinality(v_to) = 0 then
    return new;
  end if;
  select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) into v_name
    from public.players where id = new.player_id;
  v_title := case new.event_type
    when 'yellow_card' then '🟨 Sarı kart'
    when 'red_card' then '🟥 Kırmızı kart'
    else '⭐ Maçın oyuncusu'
  end;
  perform public.push_send_split(
    v_to, v_to, v_title,
    coalesce(nullif(v_name, ''), 'Oyuncu') || ' · ' || public.match_title(new.match_id),
    '/', 'live-' || new.match_id);
  return new;
exception when others then
  raise warning 'match_events_follow_push: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists match_events_follow_push on public.match_events;
create trigger match_events_follow_push
  after insert on public.match_events
  for each row execute function public.match_events_follow_push();

-- Gol videosu hazır: telefona golü atan ve asist yapan; uygulama içine
-- onları takip edenler de. Dokununca videonun sayfası açılır (clip-<id>).
create or replace function public.match_highlights_clip_ready_push()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_ev record;
  v_m record;
  v_scorer text;
  v_push uuid[];
  v_to uuid[];
  v_pid uuid;
begin
  if new.kind <> 'goal' or new.status <> 'approved'
     or new.story_url is null or old.story_url is not null
     or new.clip_notified_at is not null then
    return new;
  end if;
  select m.id, m.match_date, th.name as hn, ta.name as an into v_m
    from public.matches m
    join public.teams th on th.id = m.home_team_id
    join public.teams ta on ta.id = m.away_team_id
   where m.id = new.match_id;
  if v_m.id is null or v_m.match_date < now() - interval '4 days' then
    return new;
  end if;

  select e.player_id, e.assist_player_id, e.is_own_goal into v_ev
    from public.match_events e where e.id = new.match_event_id;
  v_pid := coalesce(new.player_id, v_ev.player_id);
  if v_pid is null then
    return new;
  end if;

  select trim(coalesce(name, '') || ' ' || coalesce(surname, '')) into v_scorer
    from public.players where id = v_pid;

  v_push := coalesce((
    select array_agg(distinct pl.auth_uid) from public.players pl
     where pl.auth_uid is not null
       and pl.id in (v_pid, v_ev.assist_player_id)), '{}');
  v_to := v_push || coalesce((
    select array_agg(uf.user_id) from public.user_follows uf
     where uf.kind = 'player'
       and uf.target_id in (v_pid, v_ev.assist_player_id)), '{}');
  if cardinality(v_to) = 0 then
    update public.match_highlights set clip_notified_at = now() where id = new.id;
    return new;
  end if;

  perform public.push_send_split(
    v_to, v_push, 'Gol videon hazır 🎬',
    coalesce(nullif(v_scorer, ''), 'Gol') || ' · '
      || coalesce(new.minute::text || E'\' ', '') || v_m.hn || ' – ' || v_m.an
      || E'\nInstagram ya da WhatsApp''ta paylaş',
    '/', 'clip-' || new.id);
  update public.match_highlights set clip_notified_at = now() where id = new.id;
  return new;
exception when others then
  raise warning 'clip_ready_push: %', sqlerrm;
  return new;
end;
$function$;

-- Elle yazılan haber: uygulama içine turnuva üyeleri ve takipçiler; telefona
-- haberleri açık olanlar (futbolcu/sorumluda varsayılan açık, takipçide
-- kapalı). Sessiz saatte telefona gitmez.
create or replace function public.news_push_notify()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_ids uuid[];
  v_push uuid[];
  v_league uuid;
  v_name text;
begin
  if new.auto_kind is not null then
    return new;
  end if;
  if not coalesce(new.is_published, false) then
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(old.is_published, false) then
    return new;
  end if;
  select s.league_id, l.name into v_league, v_name
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = new.season_id;
  if v_league is null then
    return new;
  end if;

  with members as (
    select p.auth_uid as uid, g.region_id
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    left join public.season_teams st
      on st.season_id = stp.season_id and st.team_id = stp.team_id
    left join public.groups g on g.id = st.group_id
    where stp.season_id = new.season_id and stp.is_active
    union
    select tm.user_id, g.region_id
    from public.team_managers tm
    left join public.season_teams st
      on st.season_id = tm.season_id and st.team_id = tm.team_id
    left join public.groups g on g.id = st.group_id
    where tm.season_id = new.season_id
  ),
  staff as (
    select o.user_id as uid from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
    join public.season_regions r on r.id = ro.region_id
    where r.season_id = new.season_id
      and (new.region_id is null or r.id = new.region_id)
  ),
  fans as (
    select f.user_id as uid from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
    union
    select uf.user_id from public.user_follows uf where uf.league_id = v_league
  ),
  mem_ok as (
    select mb.uid from members mb
    left join public.notification_prefs np on np.user_id = mb.uid
    where new.region_id is null
       or mb.region_id = new.region_id
       or coalesce(np.k_news, 'region') = 'league'
  ),
  inapp as (
    select uid from mem_ok union select uid from staff union select uid from fans
  ),
  push as (
    select x.uid from (select uid from mem_ok union select uid from staff) x
    left join public.notification_prefs np on np.user_id = x.uid
    where coalesce(np.k_news, 'region') <> 'off'
    union
    select fa.uid from fans fa
    join public.notification_prefs np on np.user_id = fa.uid
    where coalesce(np.k_news, 'off') <> 'off'
  )
  select (select array_agg(distinct uid) from inapp where uid is not null),
         (select array_agg(distinct uid) from push where uid is not null)
    into v_ids, v_push;

  if public.push_quiet_now() then
    v_push := '{}';
  end if;

  perform public.push_send_split(
    v_ids,
    v_push,
    coalesce(v_name, 'Turnuva') || ' · ' || coalesce(nullif(btrim(new.headline), ''), 'Yeni haber'),
    left(regexp_replace(case
         when nullif(btrim(new.headline), '') is null then coalesce(new.content, '')
         else coalesce(nullif(regexp_replace(coalesce(new.content, ''), '^[^\n]*\n+', ''), ''), new.content, '')
       end, '\s+', ' ', 'g'), 120),
    '/',
    'news-' || new.id
  );
  return new;
end;
$function$;

-- Anket açıldı: uygulama içine turnuva üyeleri ve takipçiler; telefona
-- anketleri açık olanlar (futbolcu/sorumluda varsayılan açık, takipçide
-- kapalı). Sessiz saatte telefona gitmez.
create or replace function public._poll_push(p_news_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  n public.news%rowtype;
  v_ids uuid[];
  v_push uuid[];
  v_league uuid;
  v_name text;
begin
  select * into n from public.news where id = p_news_id;
  if n.id is null then
    return;
  end if;
  select s.league_id, l.name into v_league, v_name
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = n.season_id;
  if v_league is null then
    return;
  end if;

  with members as (
    select p.auth_uid as uid, g.region_id
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    left join public.season_teams st
      on st.season_id = stp.season_id and st.team_id = stp.team_id
    left join public.groups g on g.id = st.group_id
    where stp.season_id = n.season_id and stp.is_active
    union
    select tm.user_id, g.region_id
    from public.team_managers tm
    left join public.season_teams st
      on st.season_id = tm.season_id and st.team_id = tm.team_id
    left join public.groups g on g.id = st.group_id
    where tm.season_id = n.season_id
  ),
  inside as (
    select mb.uid from members mb
     where n.region_id is null or mb.region_id = n.region_id
    union
    select o.user_id from public.league_owners o where o.league_id = v_league
    union
    select ro.user_id from public.region_owners ro
    join public.season_regions r on r.id = ro.region_id
    where r.season_id = n.season_id
      and (n.region_id is null or r.id = n.region_id)
  ),
  fans as (
    select f.user_id as uid from public.league_followers f where f.league_id = v_league
    union
    select fl.user_id from public.followed_leagues fl where fl.league_id = v_league
    union
    select ft.user_id from public.followed_teams ft where ft.league_id = v_league
    union
    select uf.user_id from public.user_follows uf where uf.league_id = v_league
  ),
  inapp as (select uid from inside union select uid from fans),
  push as (
    select i.uid from inside i
    left join public.notification_prefs np on np.user_id = i.uid
    where coalesce(np.k_poll, true)
    union
    select fa.uid from fans fa
    join public.notification_prefs np on np.user_id = fa.uid
    where coalesce(np.k_poll, false)
  )
  select (select array_agg(distinct uid) from inapp where uid is not null),
         (select array_agg(distinct uid) from push where uid is not null)
    into v_ids, v_push;

  if public.push_quiet_now() then
    v_push := '{}';
  end if;

  perform public.push_send_split(
    v_ids, v_push,
    coalesce(v_name, 'Turnuva') || ' · Anket',
    left(btrim(n.auto_data ->> 'question'), 120) || ' Oyunu ver.',
    '/',
    'news-' || n.id
  );
exception when others then
  raise warning '_poll_push: %', sqlerrm;
end;
$$;

revoke all on function public._poll_push(uuid) from public, anon, authenticated;

-- Haftanın Enleri'ne seçilenler: kişisel ödüller ve Haftanın 11'indeki
-- oyuncular; takım ödülünde takımın futbolcu ve sorumluları. Her kişiye
-- bülten başına bir kez (yeniden yayında yalnız yeni eklenenlere).
create table if not exists public.week_award_push_log (
  news_id uuid not null references public.news (id) on delete cascade,
  user_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (news_id, user_id)
);
alter table public.week_award_push_log enable row level security;
revoke all on public.week_award_push_log from anon, authenticated;

create or replace function public.news_week_awards_push()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_new uuid[];
  v_league text;
begin
  if new.auto_kind is distinct from 'week_awards'
     or not coalesce(new.is_published, false) or new.auto_data is null
     -- Eski bültenler geriye dönük bildirim göndermez.
     or new.created_at < now() - interval '7 days' then
    return new;
  end if;
  with pids as (
    select (a #>> '{player,id}')::uuid as pid
      from jsonb_array_elements(coalesce(new.auto_data -> 'awards', '[]')) a
     where a ->> 'kind' <> 'team' and (a #>> '{player,id}') ~* '^[0-9a-f-]{36}$'
    union
    select (e #>> '{player,id}')::uuid
      from jsonb_array_elements(coalesce(new.auto_data -> 'eleven', '[]')) e
     where (e #>> '{player,id}') ~* '^[0-9a-f-]{36}$'
  ),
  tids as (
    select (a #>> '{team,id}')::uuid as tid
      from jsonb_array_elements(coalesce(new.auto_data -> 'awards', '[]')) a
     where a ->> 'kind' = 'team' and (a #>> '{team,id}') ~* '^[0-9a-f-]{36}$'
  ),
  uids as (
    select p.auth_uid as uid from public.players p join pids on pids.pid = p.id
    union
    select p.auth_uid from public.season_team_players stp
      join public.players p on p.id = stp.player_id
      join tids on tids.tid = stp.team_id
     where stp.season_id = new.season_id and stp.is_active
    union
    select tm.user_id from public.team_managers tm
      join tids on tids.tid = tm.team_id
     where tm.season_id = new.season_id
  ),
  fresh as (
    insert into public.week_award_push_log (news_id, user_id)
    select new.id, uid from uids where uid is not null
    on conflict do nothing
    returning user_id
  )
  select array_agg(user_id) into v_new from fresh;
  if coalesce(cardinality(v_new), 0) = 0 then
    return new;
  end if;
  select l.name into v_league
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = new.season_id;
  perform public.push_send_split(
    v_new,
    case when public.push_quiet_now() then '{}'::uuid[] else v_new end,
    'Haftanın Enleri''ne seçildin! 🏅',
    coalesce(v_league || ' · ', '') || coalesce(new.week::text || '. hafta bülteninde sen de varsın.', 'Bültende sen de varsın.'),
    '/',
    'news-' || new.id
  );
  return new;
exception when others then
  raise warning 'news_week_awards_push: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists news_week_awards_push on public.news;
create trigger news_week_awards_push
  after insert or update of auto_data, is_published on public.news
  for each row execute function public.news_week_awards_push();

-- Ana sayfa bildirim daveti ("Tüm maçların başlama, gol ve sonucu"):
-- kabul edince takip edilen turnuvalar Tüm detaylar olur.
create or replace function public.notif_opt_in()
returns void
language sql
security definer
set search_path to ''
as $function$
  insert into public.notification_prefs (user_id, opted_in_at, push_enabled)
  values (auth.uid(), now(), true)
  on conflict (user_id) do update
    set opted_in_at = coalesce(public.notification_prefs.opted_in_at, now()),
        push_enabled = true;
  update public.followed_leagues set push_level = 2
   where user_id = auth.uid() and push_level = 0;
$function$;
