-- Haftanın Golleri + Turnuvanın Enleri (2026-11-23).
--  * Ana sayfada son 7 günün gol videoları (MP4 hikâye kesiti hazır olanlar),
--    tam ekran hikâye akışı; beğeni ve yorum (yalnız girişli kullanıcı).
--  * Yorum kuralları haberlerle aynı: comment_moderate, yorum yasağı,
--    kısa sürede çok yorum → onay; 3 şikâyet → gizlenir.
--  * Turnuvanın Enleri: sezonun sayıları, krallıklar, rekorlar (tek RPC).
--  * Kapı: week_goals_enabled (kapalıyken yalnız admin).

insert into public.app_settings (key, value)
values ('week_goals_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create or replace function public.week_goals_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin() or coalesce((
    select value = 'true'::jsonb from public.app_settings
     where key = 'week_goals_enabled'), false)
$$;
grant execute on function public.week_goals_on() to anon, authenticated;

alter table public.match_highlights
  add column if not exists like_count integer not null default 0,
  add column if not exists comment_count integer not null default 0;

-- ── Beğeni ─────────────────────────────────────────────────────────────

create table if not exists public.goal_likes (
  highlight_id uuid not null references public.match_highlights(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (highlight_id, user_id)
);
create index if not exists goal_likes_user_idx on public.goal_likes (user_id);
alter table public.goal_likes enable row level security;
drop policy if exists goal_likes_read on public.goal_likes;
create policy goal_likes_read on public.goal_likes
  for select to authenticated using (user_id = auth.uid());

-- Beğen / geri al. Dönen: {liked, count}.
create or replace function public.goal_like_toggle(p_highlight_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_liked boolean;
  v_count int;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Beğenmek için giriş yapın.';
  end if;
  if not public.week_goals_on() then
    raise exception 'Bu özellik henüz açık değil.';
  end if;
  if not exists (select 1 from public.match_highlights
                  where id = p_highlight_id and status = 'approved') then
    raise exception 'Gol bulunamadı.';
  end if;
  delete from public.goal_likes where highlight_id = p_highlight_id and user_id = v_uid;
  if found then
    v_liked := false;
  else
    insert into public.goal_likes (highlight_id, user_id) values (p_highlight_id, v_uid);
    v_liked := true;
  end if;
  update public.match_highlights
     set like_count = (select count(*) from public.goal_likes where highlight_id = p_highlight_id)
   where id = p_highlight_id
  returning like_count into v_count;
  return jsonb_build_object('liked', v_liked, 'count', v_count);
end;
$$;
grant execute on function public.goal_like_toggle(uuid) to authenticated;

-- ── Yorum ──────────────────────────────────────────────────────────────

create table if not exists public.goal_comments (
  id uuid primary key default gen_random_uuid(),
  highlight_id uuid not null references public.match_highlights(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  author_name text not null,
  author_team text,
  body text not null check (char_length(body) between 1 and 500),
  status text not null default 'published'
    check (status in ('published', 'pending', 'rejected')),
  flag_reason text,
  report_count integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists goal_comments_hl_idx
  on public.goal_comments (highlight_id, created_at desc);
create index if not exists goal_comments_user_idx
  on public.goal_comments (user_id, created_at desc);
alter table public.goal_comments enable row level security;

-- Yayındaki yorum herkese; kendi yorumu yazana; tümü maçın sorumlusuna.
drop policy if exists goal_comments_read on public.goal_comments;
create policy goal_comments_read on public.goal_comments
  for select using (
    status = 'published'
    or user_id = auth.uid()
    or exists (select 1 from public.match_highlights h
                where h.id = highlight_id and public.owns_match(h.match_id))
  );

create table if not exists public.goal_comment_reports (
  comment_id uuid not null references public.goal_comments(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
alter table public.goal_comment_reports enable row level security;

create or replace function public.goal_comments_sync_count()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_id uuid := coalesce(new.highlight_id, old.highlight_id);
begin
  update public.match_highlights
     set comment_count = (select count(*) from public.goal_comments
                           where highlight_id = v_id and status = 'published')
   where id = v_id;
  return null;
end;
$$;
drop trigger if exists goal_comments_count on public.goal_comments;
create trigger goal_comments_count
  after insert or update of status or delete on public.goal_comments
  for each row execute function public.goal_comments_sync_count();

create or replace function public.goal_comment_add(p_highlight_id uuid, p_body text)
returns text
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_body text := btrim(regexp_replace(coalesce(p_body, ''), '\s+\n', E'\n', 'g'));
  v_season uuid;
  v_player uuid;
  v_name text;
  v_team text;
  v_mod text;
  v_status text := 'published';
  v_reason text;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Yorum yazmak için giriş yapın.';
  end if;
  if not public.week_goals_on() then
    raise exception 'Bu özellik henüz açık değil.';
  end if;
  if exists (select 1 from public.news_comment_bans where user_id = v_uid) then
    raise exception 'Yorum yazma izniniz kaldırıldı.';
  end if;
  if char_length(v_body) = 0 then
    raise exception 'Yorum boş olamaz.';
  end if;
  if char_length(v_body) > 500 then
    raise exception 'Yorum en fazla 500 karakter olabilir.';
  end if;
  select m.season_id into v_season
    from public.match_highlights h join public.matches m on m.id = h.match_id
   where h.id = p_highlight_id and h.status = 'approved';
  if v_season is null then
    raise exception 'Gol bulunamadı.';
  end if;

  v_mod := public.comment_moderate(v_body);
  if v_mod = 'blocked' then
    raise exception 'Bu yorum kurallara uymuyor; küfür ve hakaret içeren yorumlar yayınlanmaz.';
  end if;
  if v_mod like 'pending:%' then
    v_status := 'pending';
    v_reason := substr(v_mod, 9);
  elsif (select count(*) from public.goal_comments
          where user_id = v_uid and created_at > now() - interval '10 minutes') >= 5 then
    v_status := 'pending';
    v_reason := 'Kısa sürede çok yorum';
  end if;

  v_player := public.my_player_id();
  select nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), '')
    into v_name from public.players p where p.id = v_player;
  v_name := coalesce(v_name, public.person_display_name(v_uid));
  if v_player is not null then
    select t.name into v_team
      from public.season_team_players stp join public.teams t on t.id = stp.team_id
     where stp.player_id = v_player and stp.season_id = v_season
       and stp.is_active is not false
     limit 1;
  end if;

  insert into public.goal_comments
    (highlight_id, user_id, author_name, author_team, body, status, flag_reason)
  values (p_highlight_id, v_uid, v_name, v_team, v_body, v_status, v_reason);
  return v_status;
end;
$$;
grant execute on function public.goal_comment_add(uuid, text) to authenticated;

-- Silme: yazan ya da maçın sorumlusu.
create or replace function public.goal_comment_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  delete from public.goal_comments c
   where c.id = p_id
     and (c.user_id = auth.uid() or exists (
       select 1 from public.match_highlights h
        where h.id = c.highlight_id and public.owns_match(h.match_id)));
  if not found then
    raise exception 'Yorum silinemedi.';
  end if;
end;
$$;
grant execute on function public.goal_comment_delete(uuid) to authenticated;

-- Şikâyet: 3 şikâyet alan yorum yayından kalkar (sorumlu görür).
create or replace function public.goal_comment_report(p_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
  v_n int;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Şikâyet için giriş yapın.';
  end if;
  insert into public.goal_comment_reports (comment_id, user_id) values (p_id, v_uid)
  on conflict do nothing;
  select count(*) into v_n from public.goal_comment_reports where comment_id = p_id;
  update public.goal_comments
     set report_count = v_n,
         status = case when v_n >= 3 and status = 'published' then 'pending' else status end,
         flag_reason = case when v_n >= 3 and status = 'published' then '3 şikâyet' else flag_reason end
   where id = p_id;
end;
$$;
grant execute on function public.goal_comment_report(uuid) to authenticated;

-- ── Haftanın Golleri listesi ─────────────────────────────────────────────
-- Turnuvanın son 7 günde biten maçlarının MP4 hikâye kesiti hazır golleri;
-- en yeni maç önce, maç içinde dakika sırasıyla.
create or replace function public.week_goals(p_league_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  select coalesce(jsonb_agg(x.j order by x.d desc, x.t desc, x.mid, x.s), '[]'::jsonb)
  from (
    select m.match_date as d, coalesce(m.match_time::text, '') as t, m.id as mid, h.start_sec as s,
      jsonb_build_object(
        'id', h.id, 'match_id', m.id, 'week', m.week, 'date', m.match_date,
        'story_url', h.story_url, 'clip_url', h.clip_url,
        'minute', h.minute, 'added', h.added_minute,
        'player_id', coalesce(h.player_id, e.player_id),
        'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
        'own_goal', coalesce(e.is_own_goal, false),
        'penalty', coalesce(e.is_penalty, false),
        'team_id', h.team_id, 'team', st.name, 'team_logo', st.logo_url,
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
       and m.status = 'finished'
       and m.match_date::date >= (now() at time zone 'Europe/Istanbul')::date - 7
       and h.kind = 'goal' and h.status = 'approved'
       and coalesce(h.story_url, '') <> ''
     limit 120
  ) x
$$;
grant execute on function public.week_goals(uuid) to anon, authenticated;

-- ── Turnuvanın Enleri ─────────────────────────────────────────────────────
create or replace function public.tournament_records(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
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
     where m.season_id = p_season_id and m.deleted_at is null
  ), fin as (select * from ms where status = 'finished'),
  ev as (
    select e.*, m.home_team_id, m.away_team_id
      from public.match_events e join fin m on m.id = e.match_id
  ), roster as (
    select distinct stp.player_id, stp.team_id from public.season_team_players stp
     where stp.season_id = p_season_id and stp.is_active is not false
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
      join (select distinct team_id from public.season_teams where season_id = p_season_id) st on st.team_id = t.id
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
       select kind, jsonb_agg(jsonb_build_object('id', id, 'name', name, 'photo', photo_url,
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
$$;
grant execute on function public.tournament_records(uuid) to anon, authenticated;
