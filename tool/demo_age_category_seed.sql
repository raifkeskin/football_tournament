-- Demo: MASTERLAR LİGİ'nde aynı anda iki aktif sezon (+40 ve +47).
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from public.admins where user_id is not null limit 1), 'role','authenticated')::text, true);
select set_config('roster.source', 'demo +47 kurulumu', true);
do $$
declare
  s40 constant uuid := 'adb691d4-3aed-45b7-b895-22d458375986';
  s47 uuid;
  g47 uuid;
  lg uuid;
  pitch constant uuid := '415c9143-c7d0-4539-a276-e413ecf25c23';
  teams uuid[] := array[
    '27e29327-336d-4b9f-9b40-6bcb42096c49', -- Kartal Veteranlar
    'f872090d-fc4f-44cd-a422-b30f07ddc075', -- Pendik Denizciler
    'df92d318-d6a9-447d-aa34-0879bbf1291e', -- Maltepe Sahil
    '539f5c7c-f275-4d02-bb80-667ebd0dc2bd', -- Galata Veteranlar
    '83817a47-075e-4104-bacb-55ff913c90fc', -- Beylikdüzü Masterlar
    'ef612ec2-cd7a-4c22-b9ba-3702605ba1f4'  -- Üsküdar Dostlar
  ]::uuid[];
  first_names text[] := array['Hüseyin','Nevzat','Cengiz','Recai','Şenol','Tanju','Metin','Erdal','Yılmaz','Sadettin','Halil','Turan','Kemalettin','Rasim','Zeki','Bülent','Hikmet','Nihat','Sabri','Feridun','Orhan','Muammer','Ertan','Güngör'];
  last_names text[] := array['Kocabaş','Uysal','Demirel','Ağaoğlu','Tekin','Bozkurt','Aksoy','Sezer','Erkan','Gündoğdu','Akın','Ceylan','Önal','Kırbaş','Toprak','Yüce','Altıntaş','Sarıkaya','Çevik','Durmaz','Ilgaz','Keskiner','Özbay','Tunca'];
  t uuid;
  i int;
  k int := 0;
  pid uuid;
  m uuid;
  pairs int[][] := array[[1,2],[3,4],[5,6],[1,3],[2,5],[4,6]];
  scores int[][] := array[[2,1],[0,0],[3,2]];
begin
  select league_id into lg from public.seasons where id = s40;
  update public.seasons
     set subtitle = '+40',
         age_rules = '{"player_max_year": 1986, "gk_max_year": 1986, "quotas": []}'::jsonb
   where id = s40;

  insert into public.seasons (name, subtitle, start_date, end_date, league_id, is_active, is_default,
         number_of_player_changes, starting_player_count, sub_player_count, match_period_duration,
         city, country, track_goal_minutes, age_rules)
  select '2026 +47', '+47', start_date, end_date, league_id, true, false,
         number_of_player_changes, starting_player_count, sub_player_count, match_period_duration,
         city, country, track_goal_minutes,
         '{"player_max_year": 1979, "gk_max_year": 1979, "quotas": []}'::jsonb
    from public.seasons where id = s40
  returning id into s47;

  insert into public.groups (season_id, name) values (s47, 'A Grubu') returning id into g47;

  foreach t in array teams loop
    insert into public.season_teams (team_id, season_id, group_id) values (t, s47, g47);
    -- 1979 ve öncesi doğumlu mevcut oyuncular +47'de de oynar.
    insert into public.season_team_players (player_id, team_id, season_id, jersey_number, is_active)
    select stp.player_id, t, s47, stp.jersey_number, true
      from public.season_team_players stp join public.players p on p.id = stp.player_id
     where stp.season_id = s40 and stp.team_id = t and stp.is_active
       and extract(year from p.birth_date) <= 1979;
    -- Yalnız +47'de oynayan 4 yeni oyuncu.
    for i in 1..4 loop
      k := k + 1;
      insert into public.players (name, surname, birth_date, main_position)
      values (first_names[k], last_names[k],
              make_date(1968 + (k % 11), 1 + (k % 12), 1 + (k % 27)),
              (array['GK','DEF','MID','FWD'])[i])
      returning id into pid;
      insert into public.season_team_players (player_id, team_id, season_id, jersey_number, is_active)
      values (pid, t, s47, 60 + i, true);
    end loop;
  end loop;

  -- 1. hafta oynandı, 2. hafta oynanacak.
  for i in 1..6 loop
    insert into public.matches (season_id, league_id, group_id, home_team_id, away_team_id, pitch_id,
                                week, match_date, match_time, status, is_completed, home_score, away_score)
    values (s47, lg, g47, teams[pairs[i][1]], teams[pairs[i][2]], pitch,
            case when i <= 3 then 1 else 2 end,
            case when i <= 3 then date '2026-11-15' else date '2026-11-29' end,
            (array['18:00','19:00','20:00'])[1 + (i - 1) % 3],
            (case when i <= 3 then 'finished' else 'notStarted' end)::public.match_status,
            i <= 3,
            case when i <= 3 then scores[i][1] end,
            case when i <= 3 then scores[i][2] end)
    returning id into m;
    if i <= 3 then
      -- Skorla tutarlı goller (ev / deplasman kadrosundan) + birer sarı kart.
      insert into public.match_events (match_id, team_id, player_id, event_type, minute, season_id)
      select m, x.team, x.player, 'goal', 5 + n * 9, s47
        from (
          select teams[pairs[i][1]] team, row_number() over () n,
                 (select stp.player_id from public.season_team_players stp
                   where stp.season_id = s47 and stp.team_id = teams[pairs[i][1]]
                   order by stp.jersey_number desc nulls last offset (g % 3) limit 1) player
            from generate_series(1, scores[i][1]) g
          union all
          select teams[pairs[i][2]], row_number() over () + 10,
                 (select stp.player_id from public.season_team_players stp
                   where stp.season_id = s47 and stp.team_id = teams[pairs[i][2]]
                   order by stp.jersey_number desc nulls last offset (g % 3) limit 1)
            from generate_series(1, scores[i][2]) g
        ) x;
      insert into public.match_events (match_id, team_id, player_id, event_type, minute, season_id)
      select m, teams[pairs[i][1]], stp.player_id, 'yellow_card', 33, s47
        from public.season_team_players stp
       where stp.season_id = s47 and stp.team_id = teams[pairs[i][1]]
       order by stp.jersey_number limit 1;
    end if;
  end loop;
  raise notice 'yeni sezon: %', s47;
end $$;
select s.name, s.is_active, (select count(*) from public.season_teams st where st.season_id=s.id) takim,
       (select count(*) from public.season_team_players p where p.season_id=s.id and p.is_active) oyuncu,
       (select count(*) from public.matches m where m.season_id=s.id) mac,
       (select count(*) from public.match_events e where e.season_id=s.id) olay
  from public.seasons s join public.leagues l on l.id=s.league_id where l.name='MASTERLAR LİGİ' and s.deleted_at is null;
select count(distinct p.player_id) iki_kategoride from public.season_team_players p
 where p.season_id in (select s.id from public.seasons s join public.leagues l on l.id=s.league_id where l.name='MASTERLAR LİGİ' and s.subtitle='+47')
   and exists (select 1 from public.season_team_players q where q.player_id=p.player_id and q.season_id='adb691d4-3aed-45b7-b895-22d458375986' and q.is_active);
