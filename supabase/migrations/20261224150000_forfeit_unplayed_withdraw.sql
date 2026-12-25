-- Hükmen kararı genişletmesi (2026-12-24):
-- * Oynanmamış (başlamamış / ertelenmiş) maça da hükmen ya da çift hükmen kararı
--   (match_abandon_decide; yarıda kalma dakikası yazılmaz, eski sürümler maçı
--   normal 3–0 MS ya da İPT görür).
-- * abandon_goals_valid: hükmen / çift hükmende sahadaki goller istatistiğe
--   sayılsın mı (null = eski davranış: sayılmaz). Çift hükmende geçerliyse saha
--   skoru (ör. 1–1) görünür; geçersizse skor 0–0 yazılır.
-- * Ligden çekilen takım (yalnız admin): kalan maçları rakiplerine 3–0 hükmen
--   (keep) ya da tüm maçları iptal (annul); kadro pasife alınır; geri alınabilir.
-- Geri alma: 20261224150000_forfeit_unplayed_withdraw_rollback.sql (scratch).

alter table public.matches add column if not exists abandon_goals_valid boolean;

alter table public.season_teams
  add column if not exists withdrawn_at timestamptz,
  add column if not exists withdraw_mode text,
  add column if not exists withdraw_note text;
alter table public.season_teams drop constraint if exists season_teams_withdraw_mode_check;
alter table public.season_teams add constraint season_teams_withdraw_mode_check
  check (withdraw_mode is null or withdraw_mode in ('keep', 'annul'));

-- Çekilme kaydı: değiştirilen maçların önceki hâli + pasife alınan kadro (geri alma için).
create table if not exists public.team_withdrawals (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons(id) on delete cascade,
  team_id uuid not null references public.teams(id) on delete cascade,
  mode text not null check (mode in ('keep', 'annul')),
  note text,
  matches jsonb not null default '[]'::jsonb,
  roster integer[] not null default '{}',
  created_at timestamptz not null default now(),
  created_by uuid,
  undone_at timestamptz
);
alter table public.team_withdrawals enable row level security;   -- yalnız RPC
revoke all on public.team_withdrawals from anon, authenticated;

drop function if exists public.match_abandon_decide(uuid, text, uuid, text, date, text);

create or replace function public.match_abandon_decide(
  p_match uuid, p_decision text, p_winner uuid default null, p_note text default null,
  p_date date default null, p_time text default null, p_goals_valid boolean default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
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
        case when not public.push_quiet_now() then public.match_team_members(p_match) else '{}'::uuid[] end,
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
$function$;

revoke all on function public.match_abandon_decide(uuid, text, uuid, text, date, text, boolean) from public, anon;
grant execute on function public.match_abandon_decide(uuid, text, uuid, text, date, text, boolean) to authenticated, service_role;

-- Ön bilgi: çekilmede etkilenecek maç ve kadro sayıları.
create or replace function public.team_withdraw_preview(p_season uuid, p_team uuid)
 returns jsonb
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select case when not public.is_admin() then null else jsonb_build_object(
    'remaining', (select count(*) from public.matches x
                   where x.season_id = p_season and x.deleted_at is null
                     and p_team in (x.home_team_id, x.away_team_id)
                     and x.status in ('notStarted', 'postponed')),
    'played', (select count(*) from public.matches x
                where x.season_id = p_season and x.deleted_at is null
                  and p_team in (x.home_team_id, x.away_team_id)
                  and x.status = 'finished'),
    'roster', (select count(*) from public.season_team_players s
                where s.season_id = p_season and s.team_id = p_team and s.is_active),
    'withdrawn_at', (select st.withdrawn_at from public.season_teams st
                      where st.season_id = p_season and st.team_id = p_team limit 1),
    'mode', (select st.withdraw_mode from public.season_teams st
              where st.season_id = p_season and st.team_id = p_team limit 1)) end
$function$;

create or replace function public.team_withdraw(p_season uuid, p_team uuid, p_mode text, p_note text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_note text := nullif(trim(coalesce(p_note, '')), '');
  v_snap jsonb;
  v_roster integer[];
  v_ids uuid[];
  v_rem int := 0;
  v_ann int := 0;
  r record;
begin
  if not public.is_admin() then
    raise exception 'Bu işlemi yalnız admin yapabilir.' using errcode = '42501';
  end if;
  if p_mode not in ('keep', 'annul') then
    raise exception 'Geçersiz seçim.';
  end if;
  if char_length(coalesce(v_note, '')) > 200 then
    raise exception 'Not en çok 200 karakter.';
  end if;
  if not exists (select 1 from public.season_teams st where st.season_id = p_season and st.team_id = p_team) then
    raise exception 'Takım bu sezonda yok.';
  end if;
  if exists (select 1 from public.season_teams st where st.season_id = p_season and st.team_id = p_team
               and st.withdrawn_at is not null) then
    raise exception 'Takım zaten ligden çekilmiş.';
  end if;
  if exists (select 1 from public.matches x where x.season_id = p_season and x.deleted_at is null
               and p_team in (x.home_team_id, x.away_team_id) and x.status in ('live', 'halftime')) then
    raise exception 'Takımın süren bir maçı var; maç bitince yapın.';
  end if;

  -- Değişecek maçlar: kalanlar (her iki seçimde) + annul'da oynanmışlar.
  select coalesce(array_agg(x.id), '{}'),
         coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'status', x.status, 'is_completed', x.is_completed,
           'hs', x.home_score, 'as', x.away_score, 'decision', x.abandon_decision,
           'winner', x.abandon_winner_id, 'note', x.abandon_note, 'at', x.abandon_decided_at,
           'by', x.abandon_decided_by, 'valid', x.abandon_goals_valid)), '[]'::jsonb)
    into v_ids, v_snap
    from public.matches x
   where x.season_id = p_season and x.deleted_at is null
     and p_team in (x.home_team_id, x.away_team_id)
     and (x.status in ('notStarted', 'postponed')
          or (p_mode = 'annul' and x.status = 'finished'));

  -- Toplu sonuçta "maç bitti" bildirimi gitmez.
  for r in select unnest(v_ids) as id loop
    perform public.match_push_once(r.id, 'result');
  end loop;

  if p_mode = 'keep' then
    update public.matches x set
      status = 'finished',
      is_completed = true,
      home_score = case when x.home_team_id = p_team then 0 else 3 end,
      away_score = case when x.away_team_id = p_team then 0 else 3 end,
      abandon_decision = 'hukmen',
      abandon_winner_id = case when x.home_team_id = p_team then x.away_team_id else x.home_team_id end,
      abandon_goals_valid = null,
      abandon_note = 'Takım ligden çekildi' || coalesce(': ' || v_note, ''),
      abandon_decided_at = now(),
      abandon_decided_by = auth.uid()
     where x.id = any(v_ids);
    get diagnostics v_rem = row_count;
  else
    update public.matches x set
      status = 'cancelled',
      is_completed = false,
      abandon_note = 'Takım ligden çekildi; maç iptal' || coalesce(': ' || v_note, '')
     where x.id = any(v_ids);
    get diagnostics v_ann = row_count;
  end if;

  -- Kadro serbest kalır (başka takıma geçebilir); geri almada yeniden etkin.
  with u as (
    update public.season_team_players s set is_active = false
     where s.season_id = p_season and s.team_id = p_team and s.is_active
    returning s.id)
  select coalesce(array_agg(u.id), '{}') into v_roster from u;

  update public.season_teams st
     set withdrawn_at = now(), withdraw_mode = p_mode, withdraw_note = v_note
   where st.season_id = p_season and st.team_id = p_team;

  insert into public.team_withdrawals (season_id, team_id, mode, note, matches, roster, created_by)
  values (p_season, p_team, p_mode, v_note, v_snap, v_roster, auth.uid());

  return jsonb_build_object('hukmen', v_rem, 'iptal', v_ann, 'kadro', coalesce(cardinality(v_roster), 0));
end
$function$;

create or replace function public.team_withdraw_undo(p_season uuid, p_team uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  w public.team_withdrawals%rowtype;
  e jsonb;
  v_matches int := 0;
  v_roster int := 0;
  v_skip int := 0;
  v_id integer;
begin
  if not public.is_admin() then
    raise exception 'Bu işlemi yalnız admin yapabilir.' using errcode = '42501';
  end if;
  select * into w from public.team_withdrawals
   where season_id = p_season and team_id = p_team and undone_at is null
   order by created_at desc limit 1;
  if not found then
    raise exception 'Geri alınacak çekilme kaydı yok.';
  end if;

  for e in select * from jsonb_array_elements(w.matches) loop
    perform public.match_push_once((e->>'id')::uuid, 'result');
    update public.matches x set
      status = (e->>'status')::public.match_status,
      is_completed = coalesce((e->>'is_completed')::boolean, false),
      home_score = (e->>'hs')::int,
      away_score = (e->>'as')::int,
      abandon_decision = e->>'decision',
      abandon_winner_id = (e->>'winner')::uuid,
      abandon_goals_valid = (e->>'valid')::boolean,
      abandon_note = e->>'note',
      abandon_decided_at = (e->>'at')::timestamptz,
      abandon_decided_by = (e->>'by')::uuid
     where x.id = (e->>'id')::uuid and x.deleted_at is null;
    v_matches := v_matches + 1;
  end loop;

  -- Kadro: oyuncu bu arada başka takıma geçtiyse atlanır.
  foreach v_id in array w.roster loop
    begin
      update public.season_team_players s set is_active = true
       where s.id = v_id
         and not exists (select 1 from public.season_team_players o
                          where o.season_id = s.season_id and o.player_id = s.player_id
                            and o.is_active and o.id <> s.id);
      if found then v_roster := v_roster + 1; else v_skip := v_skip + 1; end if;
    exception when others then
      v_skip := v_skip + 1;
    end;
  end loop;

  update public.season_teams st
     set withdrawn_at = null, withdraw_mode = null, withdraw_note = null
   where st.season_id = p_season and st.team_id = p_team;
  update public.team_withdrawals set undone_at = now() where id = w.id;

  return jsonb_build_object('mac', v_matches, 'kadro', v_roster, 'atlanan', v_skip);
end
$function$;

revoke all on function public.team_withdraw_preview(uuid, uuid) from public, anon;
revoke all on function public.team_withdraw(uuid, uuid, text, text) from public, anon;
revoke all on function public.team_withdraw_undo(uuid, uuid) from public, anon;
grant execute on function public.team_withdraw_preview(uuid, uuid) to authenticated;
grant execute on function public.team_withdraw(uuid, uuid, text, text) to authenticated;
grant execute on function public.team_withdraw_undo(uuid, uuid) to authenticated;

-- Goller geçerli sayılan hükmen / çift hükmen maçları gol aramasında ve oyuncu kartında.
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
               'player', jsonb_build_object('id', p.id, 'name', trim(p.name || ' ' || coalesce(p.surname, '')), 'photo', coalesce(p.photo_url, '')),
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

CREATE OR REPLACE FUNCTION public.player_card_bundle(p_player_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with ev as (
    select e.match_id, e.event_type, e.player_id, e.assist_player_id,
           e.sub_in_player_id, e.is_own_goal, e.minute
      from public.match_events e
     where e.player_id = p_player_id
        or e.assist_player_id = p_player_id
        or e.sub_in_player_id = p_player_id
  ), ro as (
    select r.match_id, r.team_id, r.is_starting
      from public.match_rosters r
     where r.player_id = p_player_id
  ), mids as (
    select match_id from ev union select match_id from ro
  ), ma as (
    select m.id, m.season_id,
           case when m.abandon_decision = 'hukmen' and m.abandon_goals_valid is not true then 'cancelled'::public.match_status
                when m.abandon_decision = 'cift_hukmen' and m.abandon_goals_valid is true then 'finished'::public.match_status
                else m.status end as status, m.match_date, m.week,
           m.home_score, m.away_score, m.home_team_id, m.away_team_id,
           (select jsonb_build_object('name', t.name, 'short_name', t.short_name,
                                      'logo_url', t.logo_url)
              from public.teams t where t.id = m.home_team_id) as home,
           (select jsonb_build_object('name', t.name, 'short_name', t.short_name,
                                      'logo_url', t.logo_url)
              from public.teams t where t.id = m.away_team_id) as away
      from public.matches m
     where m.id in (select match_id from mids)
  ), stp as (
    select s.season_id, s.team_id, s.is_active
      from public.season_team_players s
     where s.player_id = p_player_id
  ), pss as (
    select to_jsonb(x) as j, x.season_id
      from public.player_season_stats x
     where x.player_id = p_player_id
  ), sids as (
    select season_id from ma union select season_id from stp
    union select season_id from pss
  ), se as (
    select s.id, s.name, s.league_id, s.start_date, s.is_active, s.deleted_at,
           s.season_year, s.match_period_duration
      from public.seasons s
     where s.id in (select season_id from sids)
  )
  select jsonb_build_object(
    'events',  coalesce((select jsonb_agg(to_jsonb(ev)) from ev), '[]'),
    'rosters', coalesce((select jsonb_agg(to_jsonb(ro)) from ro), '[]'),
    'matches', coalesce((select jsonb_agg(to_jsonb(ma)) from ma), '[]'),
    'links',   coalesce((select jsonb_agg(to_jsonb(stp)) from stp), '[]'),
    'teams',   coalesce((select jsonb_agg(jsonb_build_object(
                  'id', t.id, 'name', t.name, 'short_name', t.short_name,
                  'logo_url', t.logo_url))
                  from public.teams t
                 where t.id in (select team_id from stp)), '[]'),
    'season_stats', coalesce((select jsonb_agg(j) from pss), '[]'),
    'seasons', coalesce((select jsonb_agg(to_jsonb(se)) from se), '[]'),
    'leagues', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', l.id, 'name', l.name, 'logo_url', l.logo_url))
                  from public.leagues l
                 where l.id in (select league_id from se)), '[]'),
    'foot', (select p.preferred_foot from public.players p where p.id = p_player_id)
  )
$function$;
