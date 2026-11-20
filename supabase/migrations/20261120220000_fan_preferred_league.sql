-- Taraftar için turnuva (2026-11-20): kendi turnuvası olmayan giriş yapmış
-- kişi (taraftar) yalnız bir açık turnuva görebiliyorken uygulama seçici
-- listesini boş sayıp hiç turnuva seçmiyordu: bant genel kimlikte kalıyor,
-- menüde turnuva kartı ve Turnuva Teması çıkmıyordu. my_preferred_league
-- artık kendi turnuvası yoksa görebildiği aktif turnuvalardan varsayılan
-- sezonun turnuvasını, o yoksa ada göre ilkini döner (uygulamanın birden çok
-- turnuvada yaptığı seçimle aynı). Admin için eskisi gibi boş: uygulama tüm
-- turnuvalardan varsayılanı seçer. Eski sürümler de hemen yararlanır.
create or replace function public.my_preferred_league()
returns uuid
language sql
stable
security definer
set search_path to ''
as $function$
  with mine as (
    select s.league_id, 1 as pri
    from public.season_team_players stp
    join public.players p on p.id = stp.player_id
    join public.seasons s on s.id = stp.season_id
    where p.auth_uid = auth.uid() and stp.is_active
    union all
    select s.league_id, 2
    from public.team_managers tm
    join public.seasons s on s.id = tm.season_id
    where tm.user_id = auth.uid()
    union all
    select o.league_id, 3 from public.league_owners o where o.user_id = auth.uid()
    union all
    select f.league_id, 4 from public.league_followers f where f.user_id = auth.uid()
  ),
  ranked as (
    select m.league_id,
           min(m.pri) as pri,
           (select min(x.match_date)
              from public.matches x
             where x.league_id = m.league_id
               and x.status = 'notStarted'
               and x.match_date >= current_date) as next_date
    from mine m
    join public.leagues l on l.id = m.league_id
    where m.league_id is not null
      and coalesce(l.status, '') <> 'passive'
      and l.is_active is not false
    group by m.league_id
  ),
  own as (
    select league_id from ranked
    order by next_date nulls last, pri
    limit 1
  ),
  fallback as (
    select l.id
      from public.leagues l
     where auth.uid() is not null
       and not public.is_admin()
       and l.id = any(public.my_league_ids())
       and l.status = 'active'
       and l.is_active is not false
     order by (l.id in (select s.league_id from public.seasons s
                         where s.is_default and s.deleted_at is null)) desc,
              l.name
     limit 1
  )
  select coalesce((select league_id from own), (select id from fallback))
$function$;
