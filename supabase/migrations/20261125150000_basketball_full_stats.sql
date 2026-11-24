-- Basketbol tam istatistik + tam ekran giriş (yalnız basketbol tabloları).
--   * Yeni olay türleri: kaçan atışlar (miss1/2/3), hücum / savunma
--     ribaundu (oreb/dreb), top kaybı, top çalma, blok. Eski 'rebound'
--     (türü belirsiz ribaund) geçerli kalır.
--   * basket_match_meta.home_on_court / away_on_court: sahadaki 5 (sıra =
--     mevki yuvası PG, SG, SF, PF, C).
--   * basket_player_season_stats sonuna yeni sütunlar.
--   * Demo: biten demo maçlarına kaçan atış ve yeni türler (basket_demo_enrich).
-- Geri alma: supabase/manual/rollback_20261125150000_basketball_full_stats.sql
-- Dosyada begin/commit yok.

alter table public.basket_match_events drop constraint if exists basket_match_events_event_type_check;
alter table public.basket_match_events add constraint basket_match_events_event_type_check
  check (event_type in (
    'pt1', 'pt2', 'pt3', 'miss1', 'miss2', 'miss3',
    'rebound', 'oreb', 'dreb', 'assist', 'turnover', 'steal', 'block',
    'foul', 'timeout'));

alter table public.basket_match_meta
  add column if not exists home_on_court jsonb not null default '[]'::jsonb,
  add column if not exists away_on_court jsonb not null default '[]'::jsonb;

create or replace view public.basket_player_season_stats
with (security_invoker = true) as
select
  e.season_id,
  e.player_id,
  e.team_id,
  count(distinct e.match_id) as games,
  sum(case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end) as points,
  count(*) filter (where e.event_type = 'pt3') as threes,
  count(*) filter (where e.event_type = 'pt1') as free_throws,
  count(*) filter (where e.event_type in ('rebound', 'oreb', 'dreb')) as rebounds,
  count(*) filter (where e.event_type = 'assist') as assists,
  count(*) filter (where e.event_type = 'foul') as fouls,
  count(*) filter (where e.event_type = 'pt2') as fg2_made,
  count(*) filter (where e.event_type in ('pt2', 'miss2')) as fg2_att,
  count(*) filter (where e.event_type in ('pt3', 'miss3')) as fg3_att,
  count(*) filter (where e.event_type in ('pt1', 'miss1')) as ft_att,
  count(*) filter (where e.event_type = 'oreb') as oreb,
  count(*) filter (where e.event_type = 'dreb') as dreb,
  count(*) filter (where e.event_type = 'turnover') as turnovers,
  count(*) filter (where e.event_type = 'steal') as steals,
  count(*) filter (where e.event_type = 'block') as blocks
from public.basket_match_events e
where e.player_id is not null
group by e.season_id, e.player_id, e.team_id;

grant select on public.basket_player_season_stats to anon, authenticated;

-- Demo zenginleştirme: yalnız demo ligi, yalnız yeni tür içermeyen maçlar
-- (tekrar çalıştırılabilir). Skor değişmez (kaçan atış 0 sayı).
create or replace function public.basket_demo_enrich()
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
  c_league constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  v_n integer;
begin
  perform setseed(0.2511);
  alter table public.basket_match_events disable trigger broadcast_change;

  -- Belirsiz ribaundlar: ~%25 hücum, kalanı savunma.
  update public.basket_match_events e
     set event_type = case when random() < 0.25 then 'oreb' else 'dreb' end
    from public.matches m
   where m.id = e.match_id and m.league_id = c_league
     and e.event_type = 'rebound';

  with target as (
    select distinct e.match_id, e.season_id, e.team_id, e.player_id
      from public.basket_match_events e
      join public.matches m on m.id = e.match_id
     where m.league_id = c_league and m.status = 'finished'
       and e.player_id is not null
       and not exists (
         select 1 from public.basket_match_events x
          where x.match_id = e.match_id
            and x.event_type in ('miss1','miss2','miss3','turnover','steal','block'))
  ), made as (
    select t.*,
           (select count(*) from public.basket_match_events e
             where e.match_id = t.match_id and e.player_id = t.player_id and e.event_type = 'pt2') as m2,
           (select count(*) from public.basket_match_events e
             where e.match_id = t.match_id and e.player_id = t.player_id and e.event_type = 'pt3') as m3,
           (select count(*) from public.basket_match_events e
             where e.match_id = t.match_id and e.player_id = t.player_id and e.event_type = 'pt1') as m1
      from target t
  ), ins as (
    insert into public.basket_match_events
      (match_id, season_id, team_id, player_id, event_type, quarter, created_at)
    select md.match_id, md.season_id, md.team_id, md.player_id, k.kind,
           1 + floor(random() * 4)::int,
           now() - interval '1 day' + (random() * interval '40 minutes')
      from made md
      cross join lateral (
        -- %2: ~%50, %3: ~%33, SA: ~%75 isabet.
        select 'miss2'::text as kind, generate_series(1, (md.m2 + floor(random() * 2))::int) as g
        union all select 'miss3', generate_series(1, (md.m3 * 2 + floor(random() * 2))::int)
        union all select 'miss1', generate_series(1, (md.m1 / 3 + floor(random() * 2))::int)
        union all select 'turnover', generate_series(1, floor(random() * 3)::int)
        union all select 'steal', generate_series(1, floor(random() * 2.5)::int)
        union all select 'block', generate_series(1, floor(random() * 1.6)::int)
      ) k
    returning 1
  )
  select count(*) into v_n from ins;

  alter table public.basket_match_events enable trigger broadcast_change;
  return v_n;
end;
$$;

revoke all on function public.basket_demo_enrich() from public, anon, authenticated;

select public.basket_demo_enrich();
