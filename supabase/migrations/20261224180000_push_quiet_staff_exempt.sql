-- Sessiz saat (push_quiet_now) admin, turnuva sahibi ve bölge sorumlusuna
-- uygulanmaz: telefon bildirimi onlara sessiz saatte de gider; diğer
-- alıcılar eskisi gibi sessiz saatte yalnız uygulama içi görür.
create or replace function public.push_is_staff(p_user uuid, p_league uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  select exists (select 1 from public.admins a where a.user_id = p_user)
      or (p_league is not null and (
            exists (select 1 from public.league_owners o
                     where o.league_id = p_league and o.user_id = p_user)
         or exists (select 1 from public.region_owners ro
                      join public.season_regions r on r.id = ro.region_id
                      join public.seasons s on s.id = r.season_id
                     where s.league_id = p_league and ro.user_id = p_user)))
$function$;

-- Sessiz saatte yalnız yetkililer kalır; sessiz saat dışında herkes.
create or replace function public.push_quiet_keep(p_users uuid[], p_league uuid)
 returns uuid[]
 language sql
 stable security definer
 set search_path to ''
as $function$
  select case
    when p_users is null then '{}'::uuid[]
    when not public.push_quiet_now() then p_users
    else coalesce(array(select distinct u from unnest(p_users) u
                         where public.push_is_staff(u, p_league)), '{}'::uuid[])
  end
$function$;

CREATE OR REPLACE FUNCTION public.news_push_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_push uuid[];
  v_league uuid;
  v_name text;
begin
  if new.auto_kind is not null or new.sponsor_id is not null then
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

  v_push := public.push_quiet_keep(v_push, v_league);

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
$function$
;

CREATE OR REPLACE FUNCTION public._poll_push(p_news_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  v_push := public.push_quiet_keep(v_push, v_league);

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
$function$
;

CREATE OR REPLACE FUNCTION public.news_review_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.pending_until is null or coalesce(new.is_published, false) then
    return new;
  end if;
  -- Onay bildirimi yetkililere gider: sessiz saatte de hemen (2026-12-24).
  perform public._news_review_push(new.id);
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.match_abandon_decide(p_match uuid, p_decision text, p_winner uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_date date DEFAULT NULL::date, p_time text DEFAULT NULL::text, p_goals_valid boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches%rowtype;
  v_fh int;
  v_fa int;
  v_hs int;
  v_as int;
  v_replay uuid;
  v_bracket uuid;
  v_label text;
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_unplayed boolean;
begin
  if not public.owns_match(p_match) then
    raise exception 'Bu maç için karar verme yetkiniz yok.';
  end if;
  select * into m from public.matches where id = p_match and deleted_at is null for update;
  if not found then
    raise exception 'Maç bulunamadı.';
  end if;
  -- Oynanmamış maç: başlamamış / ertelenmiş ya da önceden oynanmadan hükmen verilmiş.
  v_unplayed := m.abandoned_minute is null;
  if v_unplayed and not (m.status in ('notStarted', 'postponed')
                         or m.abandon_decision in ('hukmen', 'cift_hukmen')) then
    raise exception 'Karar yalnız yarıda kalan ya da oynanmamış maça verilir.';
  end if;
  if p_decision is not null and p_decision not in ('tescil', 'hukmen', 'cift_hukmen', 'tekrar') then
    raise exception 'Geçersiz karar.';
  end if;
  if v_unplayed and p_decision in ('tescil', 'tekrar') then
    raise exception 'Oynanmamış maçta yalnız hükmen kararı verilir.';
  end if;
  if char_length(coalesce(v_note, '')) > 200 then
    raise exception 'Karar notu en çok 200 karakter.';
  end if;

  -- Önceki kararın etkisi geri alınır.
  if v_unplayed then
    v_fh := 0;
    v_fa := 0;
  else
    v_fh := coalesce(m.abandon_field_home, m.home_score, 0);
    v_fa := coalesce(m.abandon_field_away, m.away_score, 0);
  end if;
  if m.abandon_replay_id is not null and p_decision is distinct from 'tekrar' then
    if exists (select 1 from public.matches r where r.id = m.abandon_replay_id
                 and r.deleted_at is null and r.status <> 'notStarted') then
      raise exception 'Yeniden oynanan maç başladı; karar değiştirilemez.';
    end if;
    -- Yeniden oynanacak maç kaldırılır; kupa bağı bu maça geri gelir.
    select r.cup_bracket_id into v_bracket from public.matches r where r.id = m.abandon_replay_id;
    update public.matches r
       set deleted_at = now(), cup_bracket_id = null
     where r.id = m.abandon_replay_id and r.deleted_at is null;
  end if;

  -- Sonuç bildirimi bu maça zaten gitti / gitmesin; karar bildirimi aşağıda.
  perform public.match_push_once(p_match, 'result');

  v_hs := v_fh;
  v_as := v_fa;
  if p_decision = 'hukmen' then
    if p_winner is null or p_winner not in (m.home_team_id, m.away_team_id) then
      raise exception 'Hükmen galip takımı seçin.';
    end if;
    if p_winner = m.home_team_id then
      if v_fh - v_fa >= 3 then v_hs := v_fh; v_as := v_fa; else v_hs := 3; v_as := 0; end if;
    else
      if v_fa - v_fh >= 3 then v_hs := v_fh; v_as := v_fa; else v_hs := 0; v_as := 3; end if;
    end if;
  elsif p_decision = 'cift_hukmen' and p_goals_valid is false then
    -- Goller geçersiz: skor 0–0 (saha skoru abandon_field_* içinde kalır).
    v_hs := 0;
    v_as := 0;
  end if;

  if p_decision = 'tekrar' and m.abandon_replay_id is null then
    insert into public.matches (league_id, season_id, group_id, week, home_team_id, away_team_id,
                                pitch_id, match_date, match_time, status, home_score, away_score,
                                cup_name, cup_round, cup_stage, cup_slot, cup_bracket_id, tiebreak)
    values (m.league_id, m.season_id, m.group_id, m.week, m.home_team_id, m.away_team_id,
            m.pitch_id, p_date, nullif(trim(coalesce(p_time, '')), ''), 'notStarted', 0, 0,
            m.cup_name, m.cup_round, m.cup_stage, m.cup_slot, m.cup_bracket_id, m.tiebreak)
    returning id into v_replay;
  elsif p_decision = 'tekrar' then
    v_replay := m.abandon_replay_id;
    update public.matches r
       set match_date = coalesce(p_date, r.match_date),
           match_time = coalesce(nullif(trim(coalesce(p_time, '')), ''), r.match_time)
     where r.id = v_replay;
  end if;

  update public.matches x set
    status = case
      when p_decision in ('tescil', 'hukmen') then 'finished'::public.match_status
      -- Oynanmamış maçta karar kaldırılınca maç yeniden oynanacak hâle döner.
      when p_decision is null and v_unplayed then
        case when x.match_date is null then 'postponed'::public.match_status
             else 'notStarted'::public.match_status end
      else 'cancelled'::public.match_status end,
    is_completed = p_decision in ('tescil', 'hukmen'),
    home_score = v_hs,
    away_score = v_as,
    abandon_field_home = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed then v_fh end,
    abandon_field_away = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed then v_fa end,
    abandon_decision = p_decision,
    abandon_winner_id = case when p_decision = 'hukmen' then p_winner end,
    abandon_goals_valid = case when p_decision in ('hukmen', 'cift_hukmen') and not v_unplayed
                               then p_goals_valid end,
    abandon_note = case when p_decision is null then null else v_note end,
    abandon_decided_at = case when p_decision is null then null else now() end,
    abandon_decided_by = case when p_decision is null then null else auth.uid() end,
    abandon_replay_id = case when p_decision = 'tekrar' then v_replay end,
    -- Kupa bağı yeniden oynanan maça geçer; karar değişince geri gelir.
    cup_bracket_id = case
      when p_decision = 'tekrar' and m.abandon_replay_id is null then null
      when v_bracket is not null then v_bracket
      else x.cup_bracket_id end
   where x.id = p_match;

  -- İki takıma bildirim (sessiz saatte yalnız uygulama içi).
  if p_decision is not null then
    v_label := case p_decision
      when 'tescil' then 'Skor tescil edildi: ' || v_hs || '-' || v_as
      when 'hukmen' then (select t.name from public.teams t where t.id = p_winner) || ' hükmen galip (' || v_hs || '-' || v_as || ')'
      when 'cift_hukmen' then 'İki takım da hükmen mağlup sayıldı'
      when 'tekrar' then 'Maç yeniden oynanacak' || coalesce(': ' || public.tr_match_when(p_date, nullif(trim(coalesce(p_time, '')), '')), '')
    end;
    begin
      perform public.push_send_split(
        public.match_audience(p_match, false),
        public.push_quiet_keep(public.match_team_members(p_match),
          (select coalesce(m.league_id, s.league_id) from public.matches m
             left join public.seasons s on s.id = m.season_id where m.id = p_match)),
        case when v_unplayed then 'Maç kararı' else 'Yarıda kalan maç kararı' end,
        public.match_title(p_match) || E'\n' || v_label || coalesce(E'\n' || v_note, ''),
        '/',
        'decision-' || p_match);
    exception when others then
      raise warning 'decision push: %', sqlerrm;
    end;
  end if;

  return jsonb_build_object('decision', p_decision, 'replay', v_replay, 'hs', v_hs, 'as', v_as);
end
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
  -- Ertelendi: neden ve (varsa) yeni tarih; telefon iki takıma (sessiz
  -- saat dışında), uygulama içi izleyenlere.
  if tg_op = 'UPDATE' and new.status = 'postponed'
     and old.status is distinct from 'postponed' then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_quiet_keep(public.match_team_members(new.id), new.league_id),
      'Maç ertelendi',
      public.match_title(new.id)
        || coalesce(E'\nNeden: ' || public.postpone_reason_label(
             new.postpone_reason, new.postpone_note), '')
        || case
             when new.match_date is not null
               then E'\nYeni tarih: '
                 || public.tr_match_when(new.match_date, new.match_time)
             else E'\nYeni tarih daha sonra açıklanacak.'
           end,
      '/',
      'schedule-' || new.id
    );
    return new;
  end if;

  -- Ertelenen maça yeni tarih / saat verildi.
  if tg_op = 'UPDATE' and old.status = 'postponed'
     and new.status in ('postponed', 'notStarted')
     and new.match_date is not null
     and coalesce(new.match_time, '') <> ''
     and (new.match_date is distinct from old.match_date
          or new.match_time is distinct from old.match_time) then
    perform public.push_send_split(
      public.match_audience(new.id, false),
      public.push_quiet_keep(public.match_team_members(new.id), new.league_id),
      'Ertelenen maçın yeni tarihi',
      public.match_title(new.id) || E'\n' ||
        public.tr_match_when(new.match_date, new.match_time),
      '/',
      'schedule-' || new.id
    );
    return new;
  end if;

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
          then public.push_quiet_keep(public.match_team_members(new.id), new.league_id)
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

CREATE OR REPLACE FUNCTION public.news_week_awards_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    public.push_quiet_keep(v_new, (select s.league_id from public.seasons s where s.id = new.season_id)),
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
$function$
;

CREATE OR REPLACE FUNCTION public.roster_transfer_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          public.push_quiet_keep(v_push, v_league),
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
$function$
;
