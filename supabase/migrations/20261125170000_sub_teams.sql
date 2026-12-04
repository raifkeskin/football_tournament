-- Alt yaş takımları (U19, U15 …): kulübün (ana takımın) bağlı takımları.
--   * team_parents: alt takım → ana takım + kategori. Yeni tablo; teams
--     tablosu değişmez. Kapı sub_teams_enabled (kapalı: yalnız admin okur).
--   * Sezon adı: "U19" ile başlayan alt başlık da ada eklenir
--     ("2026 Sezonu U19"); bugün böyle alt başlıklı sezon yok (etki yok).
--   * Demo: yalnız admin'in gördüğü gizli ligler (Demo Kulüp Ligi — yeni,
--     Demo Basketbol Ligi — U19 sezonu eklenir). Demo hesabı / mağaza
--     sürümü etkilenmez.
-- Geri alma: supabase/manual/rollback_20261125170000_sub_teams.sql
-- Dosyada begin/commit yok.

insert into public.app_settings (key, value)
values ('sub_teams_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create or replace function public.sub_teams_on()
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select public.is_admin()
      or coalesce((select (value)::text = 'true' from public.app_settings
                    where key = 'sub_teams_enabled'), false)
$$;

grant execute on function public.sub_teams_on() to anon, authenticated;

create table if not exists public.team_parents (
  team_id uuid primary key references public.teams(id) on delete cascade,
  parent_team_id uuid not null references public.teams(id) on delete cascade,
  category text not null check (length(trim(category)) between 1 and 20),
  created_at timestamptz not null default now(),
  check (team_id <> parent_team_id)
);

create index if not exists team_parents_parent_idx
  on public.team_parents (parent_team_id);

alter table public.team_parents enable row level security;

drop policy if exists team_parents_read on public.team_parents;
create policy team_parents_read on public.team_parents
  for select to anon, authenticated using (public.sub_teams_on());

drop policy if exists team_parents_admin on public.team_parents;
create policy team_parents_admin on public.team_parents
  for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

grant select on public.team_parents to anon, authenticated;
grant insert, update, delete on public.team_parents to authenticated;

-- Sezon adı: "+40" gibi "U19" de eklenir.
create or replace function public.seasons_standard_name()
returns trigger
language plpgsql
set search_path to ''
as $function$
begin
  new.name := extract(year from new.start_date)::integer || ' Sezonu'
    || case when trim(coalesce(new.subtitle, '')) ~ '^(\+[0-9]+|[Uu][0-9]+)'
            then ' ' || trim(new.subtitle) else '' end;
  return new;
end;
$function$;

-- Tek devre fikstür (çember yöntemi; tek sayıda takımda bay).
create or replace function public.demo_rr_pairs(p_n int)
returns table (week int, h int, a int)
language plpgsql
immutable
set search_path to ''
as $$
declare
  v_m int := p_n + (p_n % 2);
  v_rot int[];
  v_w int;
  v_i int;
  v_x int;
  v_y int;
begin
  v_rot := array(select generate_series(1, v_m));
  for v_w in 1..(v_m - 1) loop
    for v_i in 1..(v_m / 2) loop
      v_x := v_rot[v_i];
      v_y := v_rot[v_m + 1 - v_i];
      if v_x <= p_n and v_y <= p_n then
        week := v_w;
        if v_w % 2 = 0 then h := v_y; a := v_x; else h := v_x; a := v_y; end if;
        return next;
      end if;
    end loop;
    v_rot := array[v_rot[1], v_rot[v_m]] || v_rot[2:v_m - 1];
  end loop;
end;
$$;

revoke all on function public.demo_rr_pairs(int) from public, anon, authenticated;

-- Altyapı demosunu siler (tekrar kurulum ve geri alma için).
create or replace function public.youth_demo_clear()
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  c_fb constant uuid := 'd0000000-0000-4000-8000-0000000000c1';
  c_bb constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  v_seasons uuid[];
  v_teams uuid[];
  v_players uuid[];
begin
  select coalesce(array_agg(id), '{}') into v_seasons
    from public.seasons
   where league_id = c_fb
      or (league_id = c_bb and trim(coalesce(subtitle, '')) ~* '^u[0-9]+');
  select coalesce(array_agg(distinct team_id), '{}') into v_teams
    from public.season_teams where season_id = any(v_seasons);
  select coalesce(array_agg(distinct player_id), '{}') into v_players
    from public.season_team_players where season_id = any(v_seasons);

  delete from public.seasons where id = any(v_seasons);
  delete from public.teams t where t.id = any(v_teams)
     and not exists (select 1 from public.season_teams x where x.team_id = t.id);
  delete from public.players p where p.id = any(v_players)
     and p.auth_uid is null
     and not exists (
       select 1 from public.season_team_players x
         join public.seasons y on y.id = x.season_id
        where x.player_id = p.id and y.league_id not in (c_fb, c_bb));
  delete from public.leagues where id = c_fb;
  update public.seasons set subtitle = null
   where league_id = c_bb and subtitle = 'A Takım';
end;
$$;

revoke all on function public.youth_demo_clear() from public, anon, authenticated;

-- Altyapı demosu: futbolda Demo Kulüp Ligi (A Takım, U19, U15), basketbolda
-- Demo Basketbol Ligi'ne U19. Bazı gençler üst kategoride de oynar.
create or replace function public.youth_demo_reset()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  c_fb constant uuid := 'd0000000-0000-4000-8000-0000000000c1';
  c_bb constant uuid := 'd0000000-0000-4000-8000-0000000000b1';
  c_clubs constant text[] := array[
    'Yeşilköy Spor', 'Kartal Gücü', 'Moda FK',
    'Göztepe Yıldız', 'Beykoz Gençlik', 'Tuzla Akademi'];
  c_colors constant text[] := array[
    '#15803D', '#B91C1C', '#1D4ED8', '#CA8A04', '#7C3AED', '#0F766E'];
  c_names constant text[] := array[
    'Arda','Kerem','Mert','Emre','Burak','Can','Ozan','Deniz','Efe','Kaan',
    'Onur','Selim','Barış','Tolga','Yiğit','Alp','Berk','Doruk','Eren','Umut',
    'Ege','Kuzey','Aras','Poyraz','Çınar','Mira','Atlas','Rüzgar'];
  c_surnames constant text[] := array[
    'Yıldız','Kaya','Demir','Şahin','Çelik','Aydın','Öztürk','Arslan',
    'Doğan','Kılıç','Aslan','Koç','Kurt','Özdemir','Polat','Erdem'];
  c_fbpos constant text[] := array['Kaleci','Defans','Defans','Defans',
    'Orta Saha','Orta Saha','Orta Saha','Forvet','Forvet','Defans',
    'Orta Saha','Forvet'];
  c_bbpos constant text[] := array['PG','SG','SF','PF','C'];
  v_seed int := 0;
  v_cat record;
  v_season uuid;
  v_group uuid;
  v_a_season uuid;
  v_bb_a uuid;
  v_team uuid;
  v_player uuid;
  v_teams uuid[];
  v_parent uuid;
  v_club_team uuid[] := '{}';
  v_u19_team uuid[] := array[null, null, null, null, null, null]::uuid[];
  v_bb_parents uuid[];
  v_i int;
  v_k int;
  v_n int;
  v_match uuid;
  v_first date := current_date - 7;
  r record;
  m record;
begin
  perform setseed(0.3317);
  perform public.youth_demo_clear();

  ---------------------------------------------------------------- Futbol
  insert into public.leagues (
    id, name, short_name, is_private, is_demo, is_active, status, sport,
    theme_primary, theme_secondary, auto_result_news, auto_preview_news)
  values (c_fb, 'Demo Kulüp Ligi', 'Demo Kulüp', true, true, true,
          'active', 'football', '#14532D', '#BBF7D0', false, false);

  -- (alt başlık, kulüp sırası, doğum yılı aralığı, oyuncu sayısı)
  for v_cat in
    select * from (values
      ('A Takım', array[1,2,3,4,5,6], 1992, 2004, 12),
      ('U19',     array[1,2,3,4],     2008, 2010, 11),
      ('U15',     array[1,2,5],       2012, 2013, 10)
    ) as t(sub, clubs, y1, y2, cnt)
  loop
    insert into public.seasons (
      league_id, name, subtitle, is_active, starting_player_count,
      sub_player_count, match_period_duration, teams_per_group,
      number_of_groups, is_double_round, start_date, end_date,
      number_of_player_changes, rolling_subs, track_goal_minutes)
    values (c_fb, 'x', v_cat.sub, true, 7, 5, 25,
            array_length(v_cat.clubs, 1), 1, false,
            current_date - 10, current_date + 90, 99, true, false)
    returning id into v_season;
    if v_cat.sub = 'A Takım' then v_a_season := v_season; end if;
    insert into public.groups (season_id, name)
    values (v_season, 'Lig') returning id into v_group;

    v_teams := '{}';
    foreach v_i in array v_cat.clubs loop
      insert into public.teams (name, short_name, first_color, second_color)
      values (
        case when v_cat.sub = 'A Takım' then c_clubs[v_i]
             else c_clubs[v_i] || ' ' || v_cat.sub end,
        upper(left(c_clubs[v_i], 3)), c_colors[v_i], '#F8FAFC')
      returning id into v_team;
      v_teams := v_teams || v_team;
      if v_cat.sub = 'A Takım' then
        v_club_team := v_club_team || v_team;
      else
        insert into public.team_parents (team_id, parent_team_id, category)
        values (v_team, v_club_team[v_i], v_cat.sub);
        if v_cat.sub = 'U19' then v_u19_team[v_i] := v_team; end if;
      end if;
      insert into public.season_teams (season_id, team_id, group_id)
      values (v_season, v_team, v_group);

      for v_k in 1..v_cat.cnt loop
        v_seed := v_seed + 1;
        insert into public.players (name, surname, main_position, birth_date)
        values (
          c_names[1 + ((v_seed * 7 + v_k) % array_length(c_names, 1))],
          c_surnames[1 + ((v_seed * 5 + v_i) % array_length(c_surnames, 1))],
          c_fbpos[1 + ((v_k - 1) % 12)],
          make_date(v_cat.y1 + ((v_seed + v_k) % (v_cat.y2 - v_cat.y1 + 1)),
                    1 + (v_seed % 12), 1 + ((v_seed * 3) % 28)))
        returning id into v_player;
        insert into public.season_team_players
          (player_id, team_id, season_id, jersey_number, is_active)
        values (v_player, v_team, v_season, v_k + (case when v_k = 1 then 0 else 1 end), true);

        -- Üst kategoride de oynar: U19'un 2 forveti A takımda,
        -- U15'in 2 oyuncusu kulübün U19'unda.
        if v_cat.sub = 'U19' and v_k in (8, 9) then
          insert into public.season_team_players
            (player_id, team_id, season_id, jersey_number, is_active)
          values (v_player, v_club_team[v_i], v_a_season, 20 + v_k, true);
        elsif v_cat.sub = 'U15' and v_k in (6, 8) and v_u19_team[v_i] is not null then
          insert into public.season_team_players
            (player_id, team_id, season_id, jersey_number, is_active)
          values (v_player, v_u19_team[v_i],
                  (select season_id from public.season_teams
                    where team_id = v_u19_team[v_i] limit 1),
                  30 + v_k, true);
        end if;
      end loop;
    end loop;

    -- Fikstür: 1. hafta oynandı, sonrası ileride (cumartesi aralıklı).
    for m in select * from public.demo_rr_pairs(array_length(v_teams, 1)) loop
      insert into public.matches (
        season_id, league_id, group_id, week, home_team_id, away_team_id,
        match_date, match_time, status, is_completed, home_score, away_score)
      values (
        v_season, c_fb, v_group, m.week, v_teams[m.h], v_teams[m.a],
        v_first + (m.week - 1) * 7, '11:00',
        (case when m.week = 1 then 'finished' else 'notStarted' end)::public.match_status,
        m.week = 1,
        case when m.week = 1 then floor(random() * 4)::int end,
        case when m.week = 1 then floor(random() * 4)::int end);
    end loop;
  end loop;

  ------------------------------------------------------------ Basketbol
  select id into v_bb_a from public.seasons
   where league_id = c_bb and deleted_at is null
   order by start_date limit 1;
  if v_bb_a is not null then
    update public.seasons set subtitle = 'A Takım' where id = v_bb_a;
    select array_agg(st.team_id order by t.name) into v_bb_parents
      from public.season_teams st join public.teams t on t.id = st.team_id
     where st.season_id = v_bb_a;
    v_bb_parents := v_bb_parents[1:4];

    insert into public.seasons (
      league_id, name, subtitle, is_active, starting_player_count,
      sub_player_count, match_period_duration, teams_per_group,
      number_of_groups, is_double_round, start_date, end_date,
      number_of_player_changes, rolling_subs, track_goal_minutes)
    values (c_bb, 'x', 'U19', true, 5, 7, 10, 4, 1, false,
            current_date - 10, current_date + 90, 99, true, false)
    returning id into v_season;
    insert into public.groups (season_id, name)
    values (v_season, 'Lig') returning id into v_group;
    insert into public.basket_season_rules (season_id) values (v_season);

    v_teams := '{}';
    for v_i in 1..array_length(v_bb_parents, 1) loop
      v_parent := v_bb_parents[v_i];
      insert into public.teams (name, short_name, first_color, second_color, logo_url)
      select t.name || ' U19', t.short_name, t.first_color, t.second_color, t.logo_url
        from public.teams t where t.id = v_parent
      returning id into v_team;
      v_teams := v_teams || v_team;
      insert into public.team_parents (team_id, parent_team_id, category)
      values (v_team, v_parent, 'U19');
      insert into public.season_teams (season_id, team_id, group_id)
      values (v_season, v_team, v_group);
      for v_k in 1..8 loop
        v_seed := v_seed + 1;
        insert into public.players (name, surname, main_position, height, birth_date)
        values (
          c_names[1 + ((v_seed * 7 + v_k) % array_length(c_names, 1))],
          c_surnames[1 + ((v_seed * 5 + v_i) % array_length(c_surnames, 1))],
          c_bbpos[1 + ((v_k - 1) % 5)],
          172 + ((v_k - 1) % 5) * 5,
          make_date(2008 + (v_seed % 3), 1 + (v_seed % 12), 1 + ((v_seed * 3) % 28)))
        returning id into v_player;
        insert into public.basket_player_info (player_id, position)
        values (v_player, c_bbpos[1 + ((v_k - 1) % 5)]);
        insert into public.season_team_players
          (player_id, team_id, season_id, jersey_number, is_active)
        values (v_player, v_team, v_season, 3 + v_k, true);
        -- 17 yaşındaki iki oyuncu A takımda da.
        if v_k in (1, 3) then
          insert into public.season_team_players
            (player_id, team_id, season_id, jersey_number, is_active)
          values (v_player, v_parent, v_bb_a, 20 + v_k, true);
        end if;
      end loop;
    end loop;

    alter table public.basket_match_events disable trigger basket_sync_score;
    alter table public.basket_match_events disable trigger broadcast_change;
    for m in select * from public.demo_rr_pairs(4) loop
      insert into public.matches (
        season_id, league_id, group_id, week, home_team_id, away_team_id,
        match_date, match_time, status, is_completed, home_score, away_score)
      values (
        v_season, c_bb, v_group, m.week, v_teams[m.h], v_teams[m.a],
        v_first + (m.week - 1) * 7, '16:00', 'notStarted', false,
        case when m.week = 1 then 0 end, case when m.week = 1 then 0 end)
      returning id into v_match;
      if m.week = 1 then
        for r in
          select stp.player_id, stp.team_id from public.season_team_players stp
           where stp.season_id = v_season
             and stp.team_id in (v_teams[m.h], v_teams[m.a])
        loop
          insert into public.basket_match_events
            (match_id, season_id, team_id, player_id, event_type, quarter, created_at)
          select v_match, v_season, r.team_id, r.player_id, t.kind,
                 1 + floor(random() * 4)::int,
                 now() - interval '7 days' + (random() * interval '40 minutes')
            from (
              select 'pt2'::text as kind, generate_series(1, floor(random() * 5)::int) as g
              union all select 'miss2', generate_series(1, floor(random() * 5)::int)
              union all select 'pt3', generate_series(1, floor(random() * 2)::int)
              union all select 'miss3', generate_series(1, floor(random() * 4)::int)
              union all select 'pt1', generate_series(1, floor(random() * 3)::int)
              union all select 'miss1', generate_series(1, floor(random() * 2)::int)
              union all select 'dreb', generate_series(1, floor(random() * 5)::int)
              union all select 'oreb', generate_series(1, floor(random() * 2)::int)
              union all select 'assist', generate_series(1, floor(random() * 4)::int)
              union all select 'turnover', generate_series(1, floor(random() * 3)::int)
              union all select 'steal', generate_series(1, floor(random() * 2)::int)
              union all select 'foul', generate_series(1, floor(random() * 4)::int)
            ) t;
        end loop;
        insert into public.basket_match_meta (match_id, season_id, current_quarter)
        values (v_match, v_season, 4);
      end if;
    end loop;
    alter table public.basket_match_events enable trigger basket_sync_score;
    alter table public.basket_match_events enable trigger broadcast_change;

    -- Beraberlik yok: eşitse ev sahibine 1 serbest atış.
    for r in
      select mm.id, mm.home_team_id,
             sum(case when e.team_id = mm.home_team_id then
               case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
               else 0 end) as h,
             sum(case when e.team_id = mm.away_team_id then
               case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end
               else 0 end) as a
        from public.matches mm
        join public.basket_match_events e on e.match_id = mm.id
       where mm.season_id = v_season and mm.week = 1
       group by mm.id, mm.home_team_id
    loop
      if r.h = r.a then
        alter table public.basket_match_events disable trigger basket_sync_score;
        alter table public.basket_match_events disable trigger broadcast_change;
        insert into public.basket_match_events
          (match_id, season_id, team_id, player_id, event_type, quarter)
        select r.id, v_season, r.home_team_id, stp.player_id, 'pt1', 4
          from public.season_team_players stp
         where stp.season_id = v_season and stp.team_id = r.home_team_id
         limit 1;
        alter table public.basket_match_events enable trigger basket_sync_score;
        alter table public.basket_match_events enable trigger broadcast_change;
        r.h := r.h + 1;
      end if;
      update public.matches
         set home_score = r.h, away_score = r.a,
             status = 'finished', is_completed = true
       where id = r.id;
    end loop;
  end if;

  return jsonb_build_object(
    'football_seasons', (select count(*) from public.seasons where league_id = c_fb),
    'football_teams', (select count(*) from public.season_teams st
                         join public.seasons s on s.id = st.season_id
                        where s.league_id = c_fb),
    'sub_teams', (select count(*) from public.team_parents),
    'basket_u19_matches', (select count(*) from public.matches
                            where season_id = v_season and league_id = c_bb));
end;
$$;

revoke all on function public.youth_demo_reset() from public, anon, authenticated;

select public.youth_demo_reset();
