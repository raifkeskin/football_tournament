-- Haberlerde sponsorlu içerik (not 45) + elle haber izin düzeltmesi.
--
-- * news.sponsor_id: sponsorlu haber (sponsor aynı turnuvanın olmalı).
--   Sponsorlu habere bildirim gitmez (news_push_notify).
-- * news_sponsor_pin(): sponsorlu haberi en üste sabitler; aynı turnuvada
--   önceki sabit sponsorlu haberin sabitlemesi kalkar (en çok 1).
-- * news_sponsor_stats + news_sponsor_track(): günlük görüntülenme / tıklama;
--   news_sponsor_totals(): yetkiliye toplam.
-- * İzin düzeltmesi: 2026-11-13'ten beri authenticated'ın news.headline /
--   kicker yazma izni yoktu (elle haber ekleme/düzenleme hata veriyordu).
-- Geri alma: supabase/manual/rollback_20261203200000_news_sponsor.sql

begin;

alter table public.news
  add column if not exists sponsor_id uuid
    references public.sponsors (id) on delete set null;

grant insert (headline, kicker, sponsor_id) on public.news to authenticated;
grant update (kicker, sponsor_id) on public.news to authenticated;

-- Sponsor haberin turnuvasına ait olmalı.
create or replace function public.news_sponsor_guard()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if new.sponsor_id is null then
    return new;
  end if;
  if not exists (
    select 1 from public.sponsors sp
      join public.seasons s on s.league_id = sp.league_id
     where sp.id = new.sponsor_id and s.id = new.season_id
  ) then
    raise exception 'Sponsor bu turnuvaya ait değil.';
  end if;
  return new;
end;
$function$;

drop trigger if exists news_sponsor_guard on public.news;
create trigger news_sponsor_guard
  before insert or update of sponsor_id, season_id on public.news
  for each row execute function public.news_sponsor_guard();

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

create or replace function public.news_sponsor_pin(p_news uuid, p_pinned boolean)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  n record;
  v_league uuid;
begin
  select id, season_id, region_id, sponsor_id into n
    from public.news where id = p_news;
  if n.id is null then return; end if;
  if not (public.owns_news(n.season_id, n.region_id)
          or public.can_manage_season_media(n.season_id)) then
    raise exception 'Yetkiniz yok.';
  end if;
  if not coalesce(p_pinned, false) or n.sponsor_id is null then
    update public.news set pinned_at = null where id = p_news;
    return;
  end if;
  select league_id into v_league from public.seasons where id = n.season_id;
  update public.news x set pinned_at = null
    from public.seasons s
   where s.id = x.season_id and s.league_id = v_league
     and x.sponsor_id is not null and x.pinned_at is not null
     and x.id <> p_news;
  update public.news set pinned_at = now() where id = p_news;
end;
$function$;

create table if not exists public.news_sponsor_stats (
  news_id uuid not null references public.news (id) on delete cascade,
  day date not null default current_date,
  views int not null default 0,
  clicks int not null default 0,
  primary key (news_id, day)
);
alter table public.news_sponsor_stats enable row level security;
revoke all on public.news_sponsor_stats from anon, authenticated;

create or replace function public.news_sponsor_track(p_news uuid, p_click boolean)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if not exists (select 1 from public.news
                  where id = p_news and sponsor_id is not null) then
    return;
  end if;
  insert into public.news_sponsor_stats as t (news_id, day, views, clicks)
  values (p_news, (now() at time zone 'Europe/Istanbul')::date,
          case when p_click then 0 else 1 end,
          case when p_click then 1 else 0 end)
  on conflict (news_id, day) do update
    set views = t.views + excluded.views,
        clicks = t.clicks + excluded.clicks;
end;
$function$;

create or replace function public.news_sponsor_totals(p_news uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  n record;
begin
  select season_id, region_id into n from public.news where id = p_news;
  if not (public.owns_news(n.season_id, n.region_id)
          or public.can_manage_season_media(n.season_id)) then
    raise exception 'Yetkiniz yok.';
  end if;
  return (select jsonb_build_object(
            'views', coalesce(sum(views), 0),
            'clicks', coalesce(sum(clicks), 0))
            from public.news_sponsor_stats where news_id = p_news);
end;
$function$;

grant execute on function public.news_sponsor_pin(uuid, boolean) to authenticated;
grant execute on function public.news_sponsor_track(uuid, boolean) to anon, authenticated;
grant execute on function public.news_sponsor_totals(uuid) to authenticated;

commit;
