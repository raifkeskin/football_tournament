-- Demo basketbol ligi (yalnız admin görür: gizli + demo, sahibi yok).
--
-- Geri alma: supabase/manual/rollback_20261125110000_basketball_demo.sql
--   ya da yeniden kurmak için: select public.basket_demo_reset();
--
-- Etki: futbol demoları (d…001–003, demo_reset) ve demo hesabı
-- (Apple incelemesi) etkilenmez: demo hesabı bu ligin sahibi DEĞİL.
-- Push gitmez (demo lig), otomatik haber kapalı.
-- Dosyada begin/commit yok.

create or replace function public.basket_demo_reset()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  c_league constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  c_teams constant text[] := array[
    'Kadıköy Potası', 'Beşiktaş Çemberi', 'Bakırköy Smaç',
    'Ataşehir Ribaund', 'Sarıyer Turbo', 'Maltepe Asist'];
  c_colors constant text[] := array[
    '#EA580C', '#111827', '#1D4ED8', '#047857', '#7C3AED', '#BE123C'];
  c_names constant text[] := array[
    'Arda','Kerem','Mert','Emre','Burak','Can','Ozan','Deniz','Efe','Kaan',
    'Onur','Selim','Barış','Tolga','Yiğit','Alp','Berk','Doruk','Eren','Umut'];
  c_surnames constant text[] := array[
    'Yıldız','Kaya','Demir','Şahin','Çelik','Aydın','Öztürk','Arslan',
    'Doğan','Kılıç','Aslan','Koç','Kurt','Özdemir','Polat','Erdem'];
  c_pos constant text[] := array['PG','SG','SF','PF','C'];
  v_season uuid;
  v_group uuid;
  v_teams uuid[] := '{}';
  v_team uuid;
  v_player uuid;
  v_old_teams uuid[];
  v_old_players uuid[];
  v_first date;
  v_n int := 6;
  v_week int;
  v_i int;
  v_h int;
  v_a int;
  v_rot int[];
  v_match uuid;
  v_played boolean;
  v_k int;
  r record;
begin
  perform setseed(0.1125);

  -- 1) Eski demo verisi (yalnız bu ligde yer alan takım ve oyuncular).
  select coalesce(array_agg(distinct st.team_id), '{}') into v_old_teams
    from public.season_teams st
    join public.seasons s on s.id = st.season_id
   where s.league_id = c_league;
  select coalesce(array_agg(distinct stp.player_id), '{}') into v_old_players
    from public.season_team_players stp
    join public.seasons s on s.id = stp.season_id
   where s.league_id = c_league;
  delete from public.matches where league_id = c_league
     or season_id in (select id from public.seasons where league_id = c_league);
  delete from public.seasons where league_id = c_league;
  delete from public.teams t where t.id = any(v_old_teams)
     and not exists (select 1 from public.season_teams x
                      join public.seasons y on y.id = x.season_id
                     where x.team_id = t.id and y.league_id <> c_league);
  delete from public.players p where p.id = any(v_old_players)
     and p.auth_uid is null
     and not exists (select 1 from public.season_team_players x
                      join public.seasons y on y.id = x.season_id
                     where x.player_id = p.id and y.league_id <> c_league);
  delete from public.leagues where id = c_league;

  -- 2) Lig (gizli + demo; erişim kodu yok, sahibi yok → yalnız admin).
  insert into public.leagues (
    id, name, short_name, is_private, is_demo, is_active, status, sport,
    theme_primary, theme_secondary, auto_result_news, auto_preview_news)
  values (c_league, 'Demo Basketbol Ligi', 'Demo Basketbol', true, true, true,
          'active', 'basketball', '#9A3412', '#FDBA74', false, false);

  -- 3) Sezon + tek grup + kurallar.
  insert into public.seasons (
    league_id, name, is_active, starting_player_count,
    sub_player_count, match_period_duration, teams_per_group,
    number_of_groups, is_double_round, start_date, end_date,
    number_of_player_changes, rolling_subs)
  values (c_league, '2026-2027 Sezonu', true, 5, 7, 10, v_n, 1, false,
          current_date - 14, current_date + 60, 99, true)
  returning id into v_season;

  insert into public.groups (season_id, name)
  values (v_season, 'Lig') returning id into v_group;

  insert into public.basket_season_rules (season_id) values (v_season);

  -- 4) Takımlar ve oyuncular (10'ar; uydurma isimler, telefon/TC yok).
  for v_i in 1..v_n loop
    insert into public.teams (name, short_name, first_color, second_color)
    values (c_teams[v_i], upper(left(c_teams[v_i], 3)), c_colors[v_i], '#F8FAFC')
    returning id into v_team;
    v_teams := v_teams || v_team;
    insert into public.season_teams (season_id, team_id, group_id)
    values (v_season, v_team, v_group);
    for v_k in 1..10 loop
      insert into public.players (name, surname, main_position, height, birth_date)
      values (
        c_names[1 + ((v_i * 7 + v_k * 3) % array_length(c_names, 1))],
        c_surnames[1 + ((v_i * 5 + v_k * 11) % array_length(c_surnames, 1))],
        c_pos[1 + ((v_k - 1) % 5)],
        178 + ((v_k - 1) % 5) * 5 + (v_i % 3),
        make_date(1990 + ((v_i + v_k) % 12), 1 + ((v_i * v_k) % 12), 1 + ((v_i + v_k * 3) % 28)))
      returning id into v_player;
      insert into public.season_team_players (player_id, team_id, season_id, jersey_number, is_active)
      values (v_player, v_team, v_season, (array[4,5,6,7,8,9,10,11,12,14])[v_k], true);
    end loop;
  end loop;

  -- 5) Fikstür: tek devre (round robin), 5 hafta × 3 maç, cumartesi.
  --    1–2. hafta oynandı, 3. hafta bugün (canlı giriş denemesi), 4–5 ileride.
  v_first := current_date - 14;
  v_rot := array[1,2,3,4,5,6];
  alter table public.basket_match_events disable trigger basket_sync_score;
  for v_week in 1..(v_n - 1) loop
    for v_i in 1..(v_n / 2) loop
      v_h := v_rot[v_i];
      v_a := v_rot[v_n + 1 - v_i];
      if v_week % 2 = 0 then
        v_k := v_h; v_h := v_a; v_a := v_k;
      end if;
      v_played := v_week <= 2;
      insert into public.matches (
        season_id, league_id, group_id, week, home_team_id, away_team_id,
        match_date, match_time, status, is_completed, home_score, away_score)
      values (
        v_season, c_league, v_group, v_week, v_teams[v_h], v_teams[v_a],
        v_first + (v_week - 1) * 7,
        (array['18:00', '19:30', '21:00'])[v_i],
        'notStarted', false, case when v_played then 0 end,
        case when v_played then 0 end)
      returning id into v_match;

      if v_played then
        -- Oyuncu başına rastgele olaylar (çeyrek 1–4).
        for r in
          select stp.player_id, stp.team_id
            from public.season_team_players stp
           where stp.season_id = v_season
             and stp.team_id in (v_teams[v_h], v_teams[v_a])
        loop
          insert into public.basket_match_events
            (match_id, season_id, team_id, player_id, event_type, quarter, created_at)
          select v_match, v_season, r.team_id, r.player_id, t.kind,
                 1 + floor(random() * 4)::int,
                 now() - interval '1 day' + (random() * interval '40 minutes')
            from (
              select 'pt2'::text as kind, generate_series(1, floor(random() * 6)::int) as g
              union all select 'pt3', generate_series(1, floor(random() * 3)::int)
              union all select 'pt1', generate_series(1, floor(random() * 4)::int)
              union all select 'rebound', generate_series(1, floor(random() * 7)::int)
              union all select 'assist', generate_series(1, floor(random() * 5)::int)
              union all select 'foul', generate_series(1, floor(random() * 4)::int)
            ) t;
        end loop;
        insert into public.basket_match_meta (match_id, season_id, current_quarter)
        values (v_match, v_season, 4);
      end if;
    end loop;
    -- Döndür (1 sabit).
    v_rot := array[v_rot[1], v_rot[v_n]] || v_rot[2:v_n - 1];
  end loop;
  alter table public.basket_match_events enable trigger basket_sync_score;

  -- 6) Oynanan maçların skoru (olaylardan) ve bitişi.
  update public.matches m
     set home_score = s.h, away_score = s.a
    from (
      select e.match_id,
             sum(case when e.team_id = mm.home_team_id then
               case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
               else 0 end) as h,
             sum(case when e.team_id = mm.away_team_id then
               case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
               else 0 end) as a
        from public.basket_match_events e
        join public.matches mm on mm.id = e.match_id
       where mm.season_id = v_season
       group by e.match_id
    ) s
   where m.id = s.match_id;
  -- Beraberlik basketbolda yok: eşitse ev sahibine son saniye 1 sayı.
  for r in
    select m.id, m.home_team_id from public.matches m
     where m.season_id = v_season and m.home_score = m.away_score
  loop
    insert into public.basket_match_events
      (match_id, season_id, team_id, player_id, event_type, quarter)
    select r.id, v_season, r.home_team_id, stp.player_id, 'pt1', 4
      from public.season_team_players stp
     where stp.season_id = v_season and stp.team_id = r.home_team_id
     limit 1;
  end loop;
  update public.matches
     set status = 'finished', is_completed = true
   where season_id = v_season and week <= 2;

  return jsonb_build_object(
    'league', c_league, 'season', v_season,
    'teams', array_length(v_teams, 1),
    'matches', (select count(*) from public.matches where season_id = v_season),
    'events', (select count(*) from public.basket_match_events where season_id = v_season));
end;
$$;

revoke all on function public.basket_demo_reset() from public, anon, authenticated;

select public.basket_demo_reset();
