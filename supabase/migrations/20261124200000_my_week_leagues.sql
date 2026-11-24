-- "Bu hafta sen" çoklu turnuva: futbolcunun son 7 günde bitmiş maçı olan
-- turnuvaları (my_week ile aynı kural: kadroda ya da gol/asistte). Pasif
-- turnuvalar sayılmaz. En yeni maç önce.
-- Kapı: my_week_multi_enabled (kapalıyken yalnız admin; istemci uygular).

create or replace function public.my_week_leagues(p_player_id uuid)
returns jsonb
language sql
stable
set search_path to ''
as $$
  with ro as (
    select r.match_id from public.match_rosters r
     where r.player_id = p_player_id
  ),
  ev as (
    select e.match_id from public.match_events e
     where e.event_type = 'goal'
       and (e.player_id = p_player_id or e.assist_player_id = p_player_id)
  ),
  m as (
    select x.league_id, max(x.match_date) as last_date
      from public.matches x
     where x.status = 'finished'
       and x.deleted_at is null
       and x.match_date >= current_date - 7
       and (x.id in (select ro.match_id from ro)
            or x.id in (select ev.match_id from ev))
     group by x.league_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'league_id', m.league_id,
           'name', l.name,
           'logo_url', l.logo_url
         ) order by m.last_date desc), '[]'::jsonb)
    from m
    join public.leagues l on l.id = m.league_id
   where coalesce(l.status, 'active') <> 'passive';
$$;

revoke all on function public.my_week_leagues(uuid) from public, anon;
grant execute on function public.my_week_leagues(uuid) to authenticated;

insert into public.app_settings (key, value)
values ('my_week_multi_enabled', 'false'::jsonb)
on conflict (key) do nothing;
