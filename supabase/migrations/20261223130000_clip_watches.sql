-- Video izlenme kaydı: kim, hangi videoyu, kaç saniye izledi (gerçek oynama
-- süresi), en çok nereye kadar geldi, sonuna kadar izledi mi. Gol/an MP4,
-- YouTube kesiti, Haftanın Golleri, Haftanın Enleri kartı, Maç Özetleri.
-- Yalnız admin okur. Ayrıntılı kayıt 12 ay; sonra aylık toplam
-- (clip_watch_monthly) kalır, kişi bilgisi silinir.
-- Kapı: app_settings.clip_watch_enabled (false iken yalnız admin kaydedilir).
-- Eski sürüm etkisi: yok (yeni tablo ve fonksiyonlar; eski sürüm çağırmaz).
--
-- Geri alma:
--   select cron.unschedule('clip-watch-purge');
--   drop function if exists public.clip_watch_log(uuid, text, text, text, numeric, numeric, numeric, boolean, text, text);
--   drop function if exists public.clip_watch_purge();
--   drop function if exists public.admin_clip_watch_top(int, uuid);
--   drop function if exists public.admin_clip_watch_viewers(text);
--   drop function if exists public.admin_clip_watch_weeks(int);
--   drop table if exists public.clip_watch_monthly;
--   drop table if exists public.clip_watches;
--   delete from public.app_settings where key = 'clip_watch_enabled';

create table if not exists public.clip_watches (
  id uuid primary key,                 -- istemcinin oturum kimliği
  user_id uuid not null,
  ref text not null,                   -- MP4 adresi ya da 'yt:<id>:<başlangıç>'
  source text not null,                -- mp4 | youtube
  surface text not null,               -- clip | story | award | summary
  clip_id uuid,
  match_id uuid,
  league_id uuid,
  watched_sec numeric not null default 0,
  max_pos_sec numeric not null default 0,
  duration_sec numeric not null default 0,
  completed boolean not null default false,
  platform text,
  app_version text,
  started_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists clip_watches_ref_idx on public.clip_watches (ref);
create index if not exists clip_watches_started_idx on public.clip_watches (started_at);
create index if not exists clip_watches_clip_idx on public.clip_watches (clip_id);

alter table public.clip_watches enable row level security;
revoke all on public.clip_watches from public, anon, authenticated;

create table if not exists public.clip_watch_monthly (
  month date not null,
  ref text not null,
  surface text not null,
  clip_id uuid,
  match_id uuid,
  league_id uuid,
  views int not null,
  viewers int not null,
  watched_sec numeric not null,
  completed int not null,
  primary key (month, ref, surface)
);
alter table public.clip_watch_monthly enable row level security;
revoke all on public.clip_watch_monthly from public, anon, authenticated;

insert into public.app_settings (key, value)
values ('clip_watch_enabled', 'false'::jsonb)
on conflict (key) do nothing;

-- İstemci her durakta (kapanış, arka plan, sıradaki video) aynı oturum
-- kimliğiyle birikmiş değerleri yollar; sunucu büyük olanı tutar.
create or replace function public.clip_watch_log(
  p_id uuid, p_ref text, p_source text, p_surface text,
  p_watched numeric, p_max numeric, p_duration numeric, p_completed boolean,
  p_platform text default null, p_version text default null)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
  v_clip uuid;
  v_match uuid;
  v_yt text;
  v_start int;
begin
  if v_uid is null or p_id is null or coalesce(p_ref, '') = ''
     or coalesce(p_watched, 0) < 1 then
    return;
  end if;
  if not coalesce((select value = 'true'::jsonb from public.app_settings
                    where key = 'clip_watch_enabled'), false)
     and not public.is_admin() then
    return;
  end if;

  if exists (select 1 from public.clip_watches where id = p_id) then
    update public.clip_watches
       set watched_sec = greatest(watched_sec, least(p_watched, 10800)),
           max_pos_sec = greatest(max_pos_sec, least(coalesce(p_max, 0), 10800)),
           duration_sec = greatest(duration_sec, least(coalesce(p_duration, 0), 10800)),
           completed = completed or coalesce(p_completed, false),
           updated_at = now()
     where id = p_id and user_id = v_uid;
    return;
  end if;

  if p_ref like 'yt:%' then
    v_yt := split_part(p_ref, ':', 2);
    v_start := nullif(split_part(p_ref, ':', 3), '')::int;
    select id, match_id into v_clip, v_match from public.match_clips
     where video_id = v_yt and start_sec = v_start
     order by (kind = 'goal') desc limit 1;
    if v_match is null then
      select match_id into v_match from public.match_summaries
       where youtube_id = v_yt limit 1;
    end if;
  else
    select id, match_id into v_clip, v_match from public.match_clips
     where clip_url = p_ref or story_url = p_ref or video_id = p_ref
     limit 1;
  end if;

  insert into public.clip_watches (id, user_id, ref, source, surface, clip_id,
    match_id, league_id, watched_sec, max_pos_sec, duration_sec, completed,
    platform, app_version)
  values (p_id, v_uid, left(p_ref, 500), left(coalesce(p_source, ''), 20),
    left(coalesce(p_surface, ''), 20), v_clip, v_match,
    (select league_id from public.matches where id = v_match),
    least(p_watched, 10800), least(coalesce(p_max, 0), 10800),
    least(coalesce(p_duration, 0), 10800), coalesce(p_completed, false),
    left(p_platform, 20), left(p_version, 30))
  on conflict (id) do nothing;
end;
$function$;
revoke all on function public.clip_watch_log(uuid, text, text, text, numeric, numeric, numeric, boolean, text, text) from public, anon;
grant execute on function public.clip_watch_log(uuid, text, text, text, numeric, numeric, numeric, boolean, text, text) to authenticated;

-- 12 aydan eski ayrıntılı kayıtlar aylık toplama aktarılıp silinir.
create or replace function public.clip_watch_purge()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_cut timestamptz := date_trunc('month', now() - interval '12 months');
begin
  insert into public.clip_watch_monthly as t (month, ref, surface, clip_id,
    match_id, league_id, views, viewers, watched_sec, completed)
  select date_trunc('month', started_at)::date, ref, surface,
         (array_agg(clip_id) filter (where clip_id is not null))[1],
         (array_agg(match_id) filter (where match_id is not null))[1],
         (array_agg(league_id) filter (where league_id is not null))[1],
         count(*), count(distinct user_id), sum(watched_sec),
         count(*) filter (where completed)
    from public.clip_watches
   where started_at < v_cut
   group by 1, 2, 3
  on conflict (month, ref, surface) do update
    set views = t.views + excluded.views,
        viewers = t.viewers + excluded.viewers,
        watched_sec = t.watched_sec + excluded.watched_sec,
        completed = t.completed + excluded.completed;
  delete from public.clip_watches where started_at < v_cut;
end;
$function$;
revoke all on function public.clip_watch_purge() from public, anon, authenticated;

select cron.schedule('clip-watch-purge', '37 4 2 * *', 'select public.clip_watch_purge()');

-- Admin: en çok izlenen videolar (son p_days gün; p_league verilirse o turnuva).
create or replace function public.admin_clip_watch_top(p_days int default 7, p_league uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if not public.is_admin() then raise exception 'yetki yok'; end if;
  return coalesce((
    select jsonb_agg(x order by x.views desc, x.watched desc)
      from (
        select w.ref, w.surface,
               max(w.source) as source,
               count(*) as views,
               count(distinct w.user_id) as viewers,
               round(sum(w.watched_sec)) as watched,
               round(avg(least(1, w.max_pos_sec / nullif(w.duration_sec, 0))) * 100) as avg_pct,
               count(*) filter (where w.completed) as completed,
               max(w.started_at) as last_at,
               coalesce(
                 case when w.surface = 'summary' then 'Maç özeti' end,
                 (select case when c.kind = 'goal' then 'Gol' else 'An' end
                         || coalesce(' · ' || p.name, '')
                         || coalesce(' · ' || c.minute || '''', '')
                    from public.match_clips c
                    left join public.players p on p.id = c.player_id
                   where c.id = (array_agg(w.clip_id))[1]),
                 'Video') as title,
               (select th.name || ' – ' || ta.name
                  from public.matches m
                  join public.teams th on th.id = m.home_team_id
                  join public.teams ta on ta.id = m.away_team_id
                 where m.id = (array_agg(w.match_id) filter (where w.match_id is not null))[1]) as match,
               (select l.name from public.leagues l
                 where l.id = (array_agg(w.league_id) filter (where w.league_id is not null))[1]) as league
          from public.clip_watches w
         where w.started_at >= now() - make_interval(days => greatest(p_days, 1))
           and (p_league is null or w.league_id = p_league)
         group by w.ref, w.surface
         order by count(*) desc
         limit 100
      ) x), '[]'::jsonb);
end;
$function$;
revoke all on function public.admin_clip_watch_top(int, uuid) from public, anon;
grant execute on function public.admin_clip_watch_top(int, uuid) to authenticated;

-- Admin: bir videoyu kim, kaç kez, ne kadar izledi.
create or replace function public.admin_clip_watch_viewers(p_ref text)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if not public.is_admin() then raise exception 'yetki yok'; end if;
  return coalesce((
    select jsonb_agg(x order by x.last_at desc)
      from (
        select w.user_id,
               coalesce(
                 (select p.name from public.players p where p.auth_uid::text = w.user_id::text
                   order by p.created_at desc nulls last limit 1),
                 (select u.display_name from public.app_users u where u.auth_uid::text = w.user_id::text limit 1),
                 (select a.display_name from public.admins a where a.user_id = w.user_id),
                 'Kullanıcı') as name,
               count(*) as times,
               round(sum(w.watched_sec)) as watched,
               round(max(least(1, w.max_pos_sec / nullif(w.duration_sec, 0))) * 100) as max_pct,
               bool_or(w.completed) as completed,
               max(w.started_at) as last_at,
               max(w.platform) as platform
          from public.clip_watches w
         where w.ref = p_ref
         group by w.user_id
      ) x), '[]'::jsonb);
end;
$function$;
revoke all on function public.admin_clip_watch_viewers(text) from public, anon;
grant execute on function public.admin_clip_watch_viewers(text) to authenticated;

-- Admin: haftalık toplamlar (son p_weeks hafta).
create or replace function public.admin_clip_watch_weeks(p_weeks int default 8)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if not public.is_admin() then raise exception 'yetki yok'; end if;
  return coalesce((
    select jsonb_agg(x order by x.week desc)
      from (
        select date_trunc('week', started_at)::date as week,
               count(*) as views,
               count(distinct user_id) as viewers,
               round(sum(watched_sec) / 60) as minutes,
               count(*) filter (where source = 'mp4') as mp4,
               count(*) filter (where source = 'youtube') as youtube
          from public.clip_watches
         where started_at >= date_trunc('week', now()) - make_interval(weeks => greatest(p_weeks, 1) - 1)
         group by 1
      ) x), '[]'::jsonb);
end;
$function$;
revoke all on function public.admin_clip_watch_weeks(int) from public, anon;
grant execute on function public.admin_clip_watch_weeks(int) to authenticated;
