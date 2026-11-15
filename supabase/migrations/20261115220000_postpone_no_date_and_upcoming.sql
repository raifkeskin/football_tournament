-- Erteleme:
--  * Maç ertelenirken tarih/saat değişmediyse (pencere mevcut tarihi hazır
--    getirdiği için) "tarih belirlenmedi" sayılır: tarih ve saat silinir.
--    Eski uygulama sürümleri de aynı davranışı görür.
--  * Bugün ertelenen Feriköy – Fenerbahçe 1907 maçı tarihsize alınır.
--  * Yönetim Paneli "Sıradaki": en küçük hafta numarası yerine en yakın
--    tarihli maçın haftası; o haftanın son gününe kadar yeni tarih verilmiş
--    erteleme maçları da araya girer; tarihsiz ertelenenler en sonda.

create or replace function public.matches_postpone_clear_date()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'postponed' and old.status is distinct from 'postponed'
     and new.match_date is not distinct from old.match_date
     and new.match_time is not distinct from old.match_time then
    new.match_date := null;
    new.match_time := null;
  end if;
  return new;
end;
$$;

drop trigger if exists matches_postpone_clear_date on public.matches;
create trigger matches_postpone_clear_date
  before update of status on public.matches
  for each row execute function public.matches_postpone_clear_date();

-- Göç oturumunda kullanıcı yok; gözlemci korumasını bu işlem için geç.
select set_config('app.cup_advance', '1', true);
update public.matches
   set match_date = null, match_time = null
 where id::text like '110c3026%'
   and status = 'postponed'
   and match_date = date '2026-11-15';

create or replace function public.admin_panel_upcoming(p_league_id uuid, p_region_id uuid default null)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $function$
  with today as (
    select (now() at time zone 'Europe/Istanbul')::date as d
  ),
  cand as (
    select m.id, m.status, m.match_date, m.match_time, m.week, m.group_id,
           m.home_team_id, m.away_team_id, m.pitch_id, m.referee_id,
           m.referee_name, g.region_id, r.name as region_name
      from public.matches m
      join public.seasons s on s.id = m.season_id
      left join public.groups g on g.id = m.group_id
      left join public.season_regions r on r.id = g.region_id
      cross join today t
     where m.league_id = p_league_id
       and m.deleted_at is null
       and coalesce(s.is_active, true) and s.deleted_at is null
       and m.status in ('notStarted', 'postponed')
       and (m.match_date is null or m.match_date > t.d)
       and (p_region_id is null or g.region_id = p_region_id)
       and (public.owns_league(m.league_id) or exists (
             select 1 from public.region_owners ro
              where ro.region_id = g.region_id and ro.user_id = auth.uid()))
  ),
  -- Gruptaki en yakın tarihli maç ve onun haftası.
  first_day as (
    select c.group_id, min(c.match_date) as d0
      from cand c
     where c.match_date is not null and c.week is not null
     group by c.group_id
  ),
  next_week as (
    select c.group_id, min(c.week) as w
      from cand c
      join first_day f on f.group_id is not distinct from c.group_id
                      and c.match_date = f.d0
     where c.week is not null
     group by c.group_id
  ),
  week_end as (
    select c.group_id, max(c.match_date) as dmax
      from cand c
      join next_week nw on nw.group_id is not distinct from c.group_id
                       and c.week = nw.w
     group by c.group_id
  ),
  nxt as (
    select c.* from cand c
      left join next_week nw on nw.group_id is not distinct from c.group_id
      left join week_end we on we.group_id is not distinct from c.group_id
     where (c.status = 'postponed' and c.match_date is null)
        or c.week is null
        or (nw.w is null
            and c.week = (select min(x.week) from cand x
                           where x.group_id is not distinct from c.group_id
                             and x.week is not null
                             and x.status = 'notStarted'))
        or (nw.w is not null
            and (c.week = nw.w
                 or (c.match_date is not null and c.match_date <= we.dmax)))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', n.id,
      'status', n.status,
      'date', n.match_date,
      'time', n.match_time,
      'week', n.week,
      'region', n.region_name,
      'home', h.name, 'home_logo', h.logo_url,
      'away', a.name, 'away_logo', a.logo_url,
      'home_color', h.first_color, 'away_color', a.first_color,
      'pitch', pt.name,
      'referee', coalesce(nullif(trim(n.referee_name), ''), (
        select trim(rf.name) from public.referees rf where rf.id = n.referee_id))
    ) order by n.match_date nulls last, n.match_time, n.week), '[]'::jsonb)
  from nxt n
  join public.teams h on h.id = n.home_team_id
  join public.teams a on a.id = n.away_team_id
  left join public.pitches pt on pt.id = n.pitch_id
  where auth.uid() is not null
$function$;
