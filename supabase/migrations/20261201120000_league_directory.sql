-- Turnuva seçici (100 turnuva tasarımı A): kişinin görebildiği aktif
-- turnuvalar için sıralama bilgisi. Yeni fonksiyon; eski sürümler
-- kullanmaz, mevcut fonksiyonlar değişmez.
--   rank: 1 yönettiği (kurucu / bölge / takım sorumlusu), 2 oynadığı,
--         3 takip ettiği, 4 diğer
--   team_name: yönettiği / oynadığı takım (en yeni aktif sezon)
--   active_users: son 7 günde uygulamayı açan oyuncu / sorumlu / takipçi
--   active_seasons: aktif sezon (kategori) sayısı
create or replace function public.my_league_directory()
returns table (
  league_id uuid,
  rank int,
  team_name text,
  active_users int,
  active_seasons int
)
language sql
stable
security definer
set search_path to ''
as $$
  with me as (
    select auth.uid() as uid,
           split_part(coalesce(auth.jwt() ->> 'email', ''), '@', 1) as raw
  ),
  vis as (
    select l.id
    from public.leagues l
    where l.status = 'active'
      and coalesce(l.is_active, true)
      and (public.is_admin() or public.can_view_league(l.id))
  ),
  act as (
    select s.id, s.league_id, s.start_date
    from public.seasons s
    join vis on vis.id = s.league_id
    where s.is_active and s.deleted_at is null
  ),
  managed as (
    select a.league_id, t.name as team, a.start_date
    from public.team_managers tm
    join act a on a.id = tm.season_id
    join public.teams t on t.id = tm.team_id
    cross join me where tm.user_id = me.uid
    union all
    select a.league_id, t.name, a.start_date
    from public.teams t
    join public.season_teams st on st.team_id = t.id
    join act a on a.id = st.season_id
    cross join me where t.manager_id = me.uid
    union all
    select o.league_id, null, null
    from public.league_owners o
    join vis on vis.id = o.league_id
    cross join me where o.user_id = me.uid
    union all
    select a.league_id, null, a.start_date
    from public.region_owners ro
    join public.season_regions r on r.id = ro.region_id
    join act a on a.id = r.season_id
    cross join me where ro.user_id = me.uid
  ),
  played as (
    select a.league_id, t.name as team, a.start_date
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    join act a on a.id = stp.season_id
    left join public.teams t on t.id = stp.team_id
    cross join me
    where coalesce(stp.is_active, true)
      and (p.auth_uid = me.uid
           or (me.raw ~ '^5[0-9]{9}$' and public.phone_raw10(p.phone) = me.raw))
  ),
  followed as (
    select f.league_id
    from public.followed_leagues f, me
    where f.user_id = me.uid
  ),
  -- Son 7 günde uygulamayı açanlar (oyuncu, sorumlu, takipçi).
  recent as (
    select distinct c.user_id
    from public.app_clients c
    where c.last_seen > now() - interval '7 days' and c.user_id is not null
  ),
  members as (
    select a.league_id, p.auth_uid as uid
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    join act a on a.id = stp.season_id
    where p.auth_uid is not null
    union
    select a.league_id, tm.user_id
    from public.team_managers tm
    join act a on a.id = tm.season_id
    union
    select f.league_id, f.user_id
    from public.followed_leagues f
    join vis on vis.id = f.league_id
  ),
  pop as (
    select m.league_id, count(distinct m.uid)::int as n
    from members m
    join recent r on r.user_id = m.uid
    group by m.league_id
  )
  select
    v.id,
    case
      when exists (select 1 from managed x where x.league_id = v.id) then 1
      when exists (select 1 from played x where x.league_id = v.id) then 2
      when exists (select 1 from followed x where x.league_id = v.id) then 3
      else 4
    end,
    coalesce(
      (select x.team from managed x
        where x.league_id = v.id and x.team is not null
        order by x.start_date desc nulls last limit 1),
      (select x.team from played x
        where x.league_id = v.id and x.team is not null
        order by x.start_date desc nulls last limit 1)
    ),
    coalesce((select n from pop where pop.league_id = v.id), 0),
    (select count(*)::int from act where act.league_id = v.id)
  from vis v
$$;

grant execute on function public.my_league_directory() to anon, authenticated;
