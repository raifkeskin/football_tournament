-- Demo Kulüp Ligi (gizli, yalnız admin) oyuncu istatistiği: 2. hafta da
-- oynanır; oynanan maçlara esame (7 ilk + yedek) ve skora uygun gol / asist
-- / sarı kart olayları. Yalnız d…00c1 ligi; canlı ligler / eski sürüm
-- etkilenmez (demo lig: push yok, otomatik haber kapalı).
-- Geri alma: supabase/manual/rollback_20261125200000_youth_demo_stats.sql
-- Dosyada begin/commit yok.

create or replace function public.youth_demo_stats()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  c_fb constant uuid := 'd0000000-0000-4000-8000-0000000000c1';
  m record;
  side record;
  v_starters uuid[];
  v_field uuid[];
  v_scorer uuid;
  v_assist uuid;
  v_i int;
begin
  perform setseed(0.4421);

  -- 2. hafta da oynandı.
  update public.matches
     set status = 'finished', is_completed = true,
         home_score = floor(random() * 4)::int,
         away_score = floor(random() * 4)::int
   where league_id = c_fb and week = 2 and status <> 'finished';

  for m in
    select mm.* from public.matches mm
     where mm.league_id = c_fb and mm.status = 'finished'
       and not exists (select 1 from public.match_rosters r where r.match_id = mm.id)
  loop
    for side in
      select m.home_team_id as team_id, true as is_home, m.home_score as goals
      union all
      select m.away_team_id, false, m.away_score
    loop
      -- Esame: forma sırasıyla ilk 7 ilk on bir, sonraki 5 yedek.
      insert into public.match_rosters
        (match_id, team_id, player_id, is_starting, jersey_number,
         season_id, league_id, is_home, list_order)
      select m.id, side.team_id, x.player_id, x.rn <= 7,
             x.jersey_number, m.season_id, c_fb, side.is_home, x.rn
        from (
          select stp.player_id, stp.jersey_number,
                 row_number() over (order by stp.jersey_number, stp.id) as rn
            from public.season_team_players stp
           where stp.season_id = m.season_id and stp.team_id = side.team_id
             and stp.is_active
        ) x
       where x.rn <= 12;

      select array_agg(r.player_id order by r.list_order) into v_starters
        from public.match_rosters r
       where r.match_id = m.id and r.team_id = side.team_id and r.is_starting;
      -- Kaleci dışındakiler gol / asist yapar.
      select array_agg(r.player_id) into v_field
        from public.match_rosters r
        join public.players p on p.id = r.player_id
       where r.match_id = m.id and r.team_id = side.team_id and r.is_starting
         and coalesce(p.main_position, '') <> 'Kaleci';
      if v_field is null or array_length(v_field, 1) < 2 then
        v_field := v_starters;
      end if;

      for v_i in 1..coalesce(side.goals, 0) loop
        v_scorer := v_field[1 + floor(random() * array_length(v_field, 1))::int];
        v_assist := null;
        if random() < 0.6 then
          v_assist := v_field[1 + floor(random() * array_length(v_field, 1))::int];
          if v_assist = v_scorer then v_assist := null; end if;
        end if;
        insert into public.match_events
          (match_id, team_id, player_id, event_type, minute, season_id,
           assist_player_id, is_own_goal, is_penalty)
        values (m.id, side.team_id, v_scorer, 'goal',
                1 + floor(random() * 50)::int, m.season_id, v_assist,
                false, random() < 0.08);
      end loop;

      for v_i in 1..floor(random() * 2.4)::int loop
        insert into public.match_events
          (match_id, team_id, player_id, event_type, minute, season_id,
           is_own_goal, is_penalty)
        values (m.id, side.team_id,
                v_starters[1 + floor(random() * array_length(v_starters, 1))::int],
                'yellow_card', 1 + floor(random() * 50)::int, m.season_id,
                false, false);
      end loop;
    end loop;
  end loop;

  return jsonb_build_object(
    'finished', (select count(*) from public.matches
                  where league_id = c_fb and status = 'finished'),
    'goals', (select count(*) from public.match_events e
                join public.matches mm on mm.id = e.match_id
               where mm.league_id = c_fb and e.event_type = 'goal'),
    'rosters', (select count(*) from public.match_rosters where league_id = c_fb));
end;
$$;

revoke all on function public.youth_demo_stats() from public, anon, authenticated;

select public.youth_demo_stats();
