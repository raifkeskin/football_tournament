-- İstatistik > Kaleci sekmesi: sezonun kaleci tablosu (kurallar
-- 20261226200000_keeper_stats ile aynı: match_keeper_at / save_keeper).
-- Satır: oyuncu, son kalede oynadığı takım, kalede maç, gol yemeden,
-- kurtarış. 'moments': sezonda onaylı önemli an var mı (kurtarış sayılır mı).
-- Geri alma: drop function public.season_keeper_table(uuid);
create or replace function public.season_keeper_table(p_season_id uuid)
returns jsonb
language sql
stable
security definer
set search_path to ''
as $$
  with fm as (
    select m.id, m.home_team_id, m.away_team_id, m.home_score, m.away_score,
           m.abandon_decision, m.match_date, m.week
      from public.matches m
     where m.season_id = p_season_id
       and m.status = 'finished'
       and m.deleted_at is null
  ), gk as (
    select fm.*, s.team_id,
           public.match_keeper_at(fm.id, s.team_id, null) as keeper
      from fm
     cross join lateral (values (fm.home_team_id), (fm.away_team_id)) s(team_id)
  ), gk2 as (
    select * from gk where keeper is not null
  ), sv as (
    select public.save_keeper(k.match_id, k.player_id, k.minute) as keeper,
           k.match_id
      from public.key_moments k
      join fm on fm.id = k.match_id
     where k.moment_type = 'save'
       and k.status = 'approved'
  ), ids as (
    select keeper from gk2 union select keeper from sv where keeper is not null
  ), team_of as (
    -- Son kalede oynadığı takım; kalede oynamadıysa kurtarışın maçındaki
    -- kadro takımı.
    select i.keeper,
           coalesce(
             (select g.team_id from gk2 g where g.keeper = i.keeper
               order by g.match_date desc nulls last, g.week desc nulls last
               limit 1),
             (select r.team_id from public.match_rosters r
                join sv on sv.match_id = r.match_id and sv.keeper = i.keeper
               where r.player_id = i.keeper limit 1)) as team_id
      from ids i
  )
  select jsonb_build_object(
    'moments', exists (
      select 1 from public.key_moments k join fm on fm.id = k.match_id
       where k.status = 'approved'),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'player_id', t.keeper,
        'team_id', t.team_id,
        'matches', (select count(*) from gk2 g where g.keeper = t.keeper),
        'clean_sheets', (
          select count(*) from gk2 g
           where g.keeper = t.keeper
             and coalesce(g.abandon_decision, '') not in ('hukmen', 'cift_hukmen')
             and (case when g.team_id = g.home_team_id then g.away_score
                       else g.home_score end) = 0),
        'saves', (select count(*) from sv where sv.keeper = t.keeper)))
        from team_of t), '[]'::jsonb)
  );
$$;
revoke all on function public.season_keeper_table(uuid) from public;
grant execute on function public.season_keeper_table(uuid) to anon, authenticated;
