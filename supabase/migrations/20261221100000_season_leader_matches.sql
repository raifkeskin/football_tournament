-- Krallık eşitliği: gol/asist yapan oyuncuların sezonda oynadığı maç sayısı.
-- Ana sayfa kartı eşitlikte az maç oynayanı öne alır (İstatistik ekranıyla
-- aynı kural: oynanmış maçın esamesi + olay kaydı olan maç).
create or replace function public.season_leader_matches(p_season uuid)
returns table (player_id uuid, matches int)
language sql
stable
security invoker
set search_path = public
as $$
  with m as (
    select id, status from matches where season_id = p_season
  ),
  leaders as (
    select e.player_id as pid from match_events e
      where e.season_id = p_season and e.event_type = 'goal' and e.player_id is not null
    union
    select e.assist_player_id from match_events e
      where e.season_id = p_season and e.event_type = 'goal' and e.assist_player_id is not null
  ),
  apps as (
    select r.player_id as pid, r.match_id from match_rosters r
      join m on m.id = r.match_id and m.status in ('live', 'halftime', 'finished')
      where r.season_id = p_season and r.player_id in (select pid from leaders)
    union
    select x.pid, e.match_id from match_events e
      join m on m.id = e.match_id and m.status not in ('cancelled', 'postponed')
      cross join lateral (values (e.player_id), (e.assist_player_id)) x(pid)
      where e.season_id = p_season and x.pid in (select pid from leaders)
  )
  select pid, count(distinct match_id)::int from apps group by pid;
$$;

grant execute on function public.season_leader_matches(uuid) to anon, authenticated;
