-- Etkileşimler: paylaşım kaydı + admin / turnuva sorumlusu için kişi bazlı
-- etkileşim listesi (paylaşım, beğeni, tepki, yorum, anket oyu, gol beğenisi).
-- * share_events: uygulama paylaşım tamamlandığında share_log_add ile yazar
--   (yalnız yeni sürüm; geçmiş paylaşım yok). Okuma yalnız RPC ile.
-- * engagement_summary(league, period): sayılar + kişi listesi.
-- * engagement_person(league, user, period): kişinin sayıları + son hareketleri.
-- Beğeni/tepki/yorum/anket/gol beğenisi mevcut tablolardan (geçmiş dahil).
-- Yetki: admin tüm turnuvalar (league null = hepsi), kurucu (owns_league) ve
-- bölge sorumlusu (is_region_owner_of_league) kendi turnuvası.
-- Eski sürümler etkilenmez (yeni tablo + yeni fonksiyonlar).
-- Geri alma: supabase/rollback/20261214200000_engagement_rollback.sql

create table if not exists public.share_events (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  league_id uuid references public.leagues(id) on delete set null,
  kind text not null,
  ref text,
  channel text,
  platform text,
  created_at timestamptz not null default now()
);
create index if not exists share_events_league_at on public.share_events (league_id, created_at desc);
create index if not exists share_events_user_at on public.share_events (user_id, created_at desc);
alter table public.share_events enable row level security;
revoke all on public.share_events from anon, authenticated;

create or replace function public.share_log_add(
  p_kind text, p_ref text default null, p_league_id uuid default null,
  p_channel text default null, p_platform text default null)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then return; end if;
  -- Kötüye kullanım sınırı: saatte en çok 60 kayıt.
  if (select count(*) from public.share_events
       where user_id = v_uid and created_at > now() - interval '1 hour') >= 60 then
    return;
  end if;
  insert into public.share_events (user_id, league_id, kind, ref, channel, platform)
  values (
    v_uid,
    (select id from public.leagues where id = p_league_id),
    left(coalesce(nullif(p_kind, ''), 'other'), 40),
    left(p_ref, 120),
    left(p_channel, 80),
    left(p_platform, 20));
end $$;
revoke all on function public.share_log_add(text, text, uuid, text, text) from public, anon;
grant execute on function public.share_log_add(text, text, uuid, text, text) to authenticated;

-- Dönemin başlangıcı: today / 7d / season (turnuvanın etkin sezonunun
-- başlangıcı; yoksa 1 yıl).
create or replace function public.engagement_since(p_league uuid, p_period text)
returns timestamptz
language sql stable security definer set search_path = ''
as $$
  select case p_period
    when 'today' then date_trunc('day', now() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul'
    when '7d' then now() - interval '7 days'
    else coalesce(
      (select min(s.start_date)::timestamptz from public.seasons s
        where p_league is not null and s.league_id = p_league
          and s.deleted_at is null and coalesce(s.is_active, true)),
      now() - interval '365 days')
  end
$$;
revoke all on function public.engagement_since(uuid, text) from public, anon, authenticated;

-- Tüm etkileşimler tek biçimde (kim, tür, ne zaman, turnuva, ne).
create or replace function public.engagement_events(p_league uuid, p_since timestamptz)
returns table (user_id uuid, kind text, at timestamptz, league_id uuid, what text, ref text)
language sql stable security definer set search_path = ''
as $$
  with nl as (
    select n.id, s.league_id,
           left(coalesce(nullif(n.headline, ''), split_part(n.content, E'\n', 1)), 90) as title
      from public.news n join public.seasons s on s.id = n.season_id
     where p_league is null or s.league_id = p_league
  ), cl as (
    select c.id, m.league_id,
           (coalesce(c.minute::text || ''' ', '') ||
            coalesce(nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''), 'Gol')
            || ' · ' || coalesce(ht.name, '') || ' – ' || coalesce(at.name, '')) as title,
           c.kind
      from public.match_clips c
      join public.matches m on m.id = c.match_id
      left join public.players p on p.id = c.player_id
      left join public.teams ht on ht.id = m.home_team_id
      left join public.teams at on at.id = m.away_team_id
     where p_league is null or m.league_id = p_league
  )
  select x.user_id, 'like', x.created_at, nl.league_id, nl.title, nl.id::text
    from public.news_likes x join nl on nl.id = x.news_id where x.created_at >= p_since
  union all
  select x.user_id, 'react', x.created_at, nl.league_id, nl.title, nl.id::text
    from public.news_reactions x join nl on nl.id = x.news_id where x.created_at >= p_since
  union all
  select x.user_id, 'comment', x.created_at, nl.league_id, '"' || left(x.body, 70) || '"', nl.id::text
    from public.news_comments x join nl on nl.id = x.news_id
   where x.created_at >= p_since and coalesce(x.status, '') <> 'deleted'
  union all
  select x.user_id, 'comment', x.created_at, cl.league_id, '"' || left(x.body, 70) || '"', cl.id::text
    from public.goal_comments x join cl on cl.id = x.highlight_id
   where x.created_at >= p_since and coalesce(x.status, '') <> 'deleted'
  union all
  select x.user_id, 'poll', x.created_at, nl.league_id, nl.title, nl.id::text
    from public.poll_votes x join nl on nl.id = x.news_id where x.created_at >= p_since
  union all
  select v.user_id, 'poll', min(v.created_at), s.league_id, 'Sezonun Enleri oylaması', ap.id::text
    from public.season_award_votes v
    join public.season_award_polls ap on ap.id = v.poll_id
    join public.seasons s on s.id = ap.season_id
   where v.created_at >= p_since and (p_league is null or s.league_id = p_league)
   group by v.user_id, s.league_id, ap.id
  union all
  select x.user_id, 'goal', x.created_at, cl.league_id,
         case when cl.kind = 'goal' then cl.title || ' golü' else cl.title || ' anı' end, cl.id::text
    from public.goal_likes x join cl on cl.id = x.highlight_id where x.created_at >= p_since
  union all
  select e.user_id, 'share', e.created_at, e.league_id,
         case e.kind
           when 'news' then 'Haber'
           when 'goal_video' then 'Gol videosu'
           when 'week_goal_video' then 'Haftanın Golü videosu'
           when 'poster' then 'Afiş'
           when 'match_result' then 'Maç sonucu afişi'
           when 'result_card' then 'Sonuç kartı'
           when 'week_results' then 'Hafta sonuçları'
           when 'week_awards' then 'Haftanın Enleri'
           when 'pre_match_video' then 'Maç önü videosu'
           when 'user_clip' then 'Maç kesiti'
           when 'attendance' then 'Katılım sorgusu'
           when 'regulations' then 'Talimatname'
           when 'invite' then 'Arkadaş daveti'
           when 'team_invite' then 'Takım daveti'
           when 'team_adoption' then 'Takım sahiplenme daveti'
           else 'Paylaşım'
         end || coalesce(' · ' || case
           when e.channel ilike '%whatsapp%' then 'WhatsApp'
           when e.channel ilike '%instagram%' then 'Instagram'
           when e.channel ilike '%facebook%' or e.channel ilike '%katana%' then 'Facebook'
           when e.channel ilike '%telegram%' then 'Telegram'
           when e.channel ilike '%twitter%' or e.channel ilike '%com.x.%' then 'X'
           else null end, ''),
         e.ref
    from public.share_events e
   where e.created_at >= p_since and (p_league is null or e.league_id = p_league)
$$;
revoke all on function public.engagement_events(uuid, timestamptz) from public, anon, authenticated;

-- Kişinin adı ve alt yazısı (turnuvadaki takımı / Taraftar).
create or replace function public.engagement_person_label(p_uid uuid, p_league uuid)
returns table (name text, sub text)
language sql stable security definer set search_path = ''
as $$
  with pl as (
    select p.id, trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) as nm
      from public.players p where p.auth_uid = p_uid limit 1
  ), fan as (
    select trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')) as nm
      from public.fan_members f where f.user_id = p_uid limit 1
  ), tm as (
    select t.name from pl
      join public.season_team_players stp on stp.player_id = pl.id and stp.is_active
      join public.seasons s on s.id = stp.season_id and s.deleted_at is null
      join public.teams t on t.id = stp.team_id
     where p_league is null or s.league_id = p_league
     order by s.start_date desc nulls last limit 1
  )
  select coalesce(nullif((select nm from pl), ''), nullif((select nm from fan), ''),
                  public.person_display_name(p_uid)),
         case
           when exists (select 1 from pl) then coalesce((select name from tm), 'Futbolcu')
           when exists (select 1 from fan) then 'Taraftar'
           else 'Kullanıcı'
         end
$$;
revoke all on function public.engagement_person_label(uuid, uuid) from public, anon, authenticated;

create or replace function public.engagement_summary(p_league_id uuid, p_period text default '7d')
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_since timestamptz;
  v jsonb;
begin
  if p_league_id is null then
    if not public.is_admin() then raise exception 'yetki yok'; end if;
  elsif not (public.owns_league(p_league_id) or public.is_region_owner_of_league(p_league_id)) then
    raise exception 'yetki yok';
  end if;
  v_since := public.engagement_since(p_league_id, p_period);
  with ev as (
    select * from public.engagement_events(p_league_id, v_since)
  ), per as (
    select ev.user_id,
           count(*) filter (where kind = 'share') as share,
           count(*) filter (where kind = 'like') as "like",
           count(*) filter (where kind = 'react') as react,
           count(*) filter (where kind = 'comment') as comment,
           count(*) filter (where kind = 'poll') as poll,
           count(*) filter (where kind = 'goal') as goal,
           count(*) as total
      from ev group by ev.user_id
  ), top as (
    select * from per order by total desc limit 300
  )
  select jsonb_build_object(
    'since', v_since,
    'people_count', (select count(*) from per),
    'counts', jsonb_build_object(
      'share', (select count(*) from ev where kind = 'share'),
      'like', (select count(*) from ev where kind = 'like'),
      'react', (select count(*) from ev where kind = 'react'),
      'comment', (select count(*) from ev where kind = 'comment'),
      'poll', (select count(*) from ev where kind = 'poll'),
      'goal', (select count(*) from ev where kind = 'goal')),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'user_id', top.user_id, 'name', l.name, 'sub', l.sub,
               'share', top.share, 'like', top."like", 'react', top.react,
               'comment', top.comment, 'poll', top.poll, 'goal', top.goal,
               'total', top.total) order by top.total desc)
        from top cross join lateral public.engagement_person_label(top.user_id, p_league_id) l
    ), '[]'::jsonb))
  into v;
  return v;
end $$;
revoke all on function public.engagement_summary(uuid, text) from public, anon;
grant execute on function public.engagement_summary(uuid, text) to authenticated;

create or replace function public.engagement_person(p_league_id uuid, p_user_id uuid, p_period text default '7d')
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_since timestamptz;
  v jsonb;
begin
  if p_league_id is null then
    if not public.is_admin() then raise exception 'yetki yok'; end if;
  elsif not (public.owns_league(p_league_id) or public.is_region_owner_of_league(p_league_id)) then
    raise exception 'yetki yok';
  end if;
  v_since := public.engagement_since(p_league_id, p_period);
  with ev as (
    select * from public.engagement_events(p_league_id, v_since) e where e.user_id = p_user_id
  )
  select jsonb_build_object(
    'name', l.name, 'sub', l.sub,
    'counts', jsonb_build_object(
      'share', (select count(*) from ev where kind = 'share'),
      'like', (select count(*) from ev where kind = 'like'),
      'react', (select count(*) from ev where kind = 'react'),
      'comment', (select count(*) from ev where kind = 'comment'),
      'poll', (select count(*) from ev where kind = 'poll'),
      'goal', (select count(*) from ev where kind = 'goal')),
    'total', (select count(*) from ev),
    'acts', coalesce((
      select jsonb_agg(jsonb_build_object('kind', a.kind, 'at', a.at, 'what', a.what) order by a.at desc)
        from (select * from ev order by at desc limit 60) a), '[]'::jsonb))
  into v
  from public.engagement_person_label(p_user_id, p_league_id) l;
  return v;
end $$;
revoke all on function public.engagement_person(uuid, uuid, text) from public, anon;
grant execute on function public.engagement_person(uuid, uuid, text) to authenticated;
