-- Basketbol ilk 5 (diziliş): basket_match_meta'ya iki sütun. Futbolun
-- match_rosters tablosuna dokunulmaz.
--
-- Biçim: [{"player_id": "...", "pos": "PG"}, ...] (en çok 5; pos PG/SG/SF/PF/C).
-- Geri alma: supabase/manual/rollback_20261125120000_basketball_starters.sql
-- Dosyada begin/commit yok.

alter table public.basket_match_meta
  add column if not exists home_starters jsonb not null default '[]'::jsonb,
  add column if not exists away_starters jsonb not null default '[]'::jsonb;

alter table public.basket_match_meta drop constraint if exists basket_match_meta_starters_check;
alter table public.basket_match_meta add constraint basket_match_meta_starters_check check (
  jsonb_typeof(home_starters) = 'array' and jsonb_array_length(home_starters) <= 5
  and jsonb_typeof(away_starters) = 'array' and jsonb_array_length(away_starters) <= 5
);

-- Demo: oynanmış maçlarda her takımın ilk 5'i (mevki başına forma sırasıyla
-- bir oyuncu).
with five as (
  select mm.match_id, stp.team_id,
         jsonb_agg(jsonb_build_object('player_id', p.id, 'pos', p.main_position)
                   order by array_position(array['PG','SG','SF','PF','C'], p.main_position)) as js
    from public.basket_match_meta mm
    join public.matches m on m.id = mm.match_id
    join lateral (
      select distinct on (stp2.team_id, p2.main_position) stp2.player_id, stp2.team_id
        from public.season_team_players stp2
        join public.players p2 on p2.id = stp2.player_id
       where stp2.season_id = m.season_id
         and stp2.team_id in (m.home_team_id, m.away_team_id)
         and p2.main_position in ('PG','SG','SF','PF','C')
       order by stp2.team_id, p2.main_position, stp2.jersey_number
    ) x on true
    join public.season_team_players stp on stp.player_id = x.player_id and stp.season_id = m.season_id
    join public.players p on p.id = x.player_id
   where m.league_id = 'd0000000-0000-4000-8000-0000000000b1'
   group by mm.match_id, stp.team_id
)
update public.basket_match_meta mm
   set home_starters = coalesce((select js from five f join public.matches m on m.id = f.match_id
                                  where f.match_id = mm.match_id and f.team_id = m.home_team_id), '[]'),
       away_starters = coalesce((select js from five f join public.matches m on m.id = f.match_id
                                  where f.match_id = mm.match_id and f.team_id = m.away_team_id), '[]')
 where mm.match_id in (select id from public.matches
                        where league_id = 'd0000000-0000-4000-8000-0000000000b1');
