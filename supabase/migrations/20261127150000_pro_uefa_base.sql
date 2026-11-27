-- Avrupa Ligi (3) ve Konferans Ligi (848): ücretsiz pakette bu sezonun
-- puan durumu yok. Başlangıç tablosu mackolik (2026-11-27: UEL 5. hafta,
-- UECL 4. hafta sonu); sonrası biten lig aşaması maçlarıyla hesaplanır.
-- Hesaplama başlangıç tablosundan sonra 'League Stage' maçlarını da sayar.
-- Geri alma: delete from pro_standings_base where league_id in (3,848);
--   pro_calc_standings'ten 3 ve 848'i çıkar; delete from pro_standings where league_id in (3,848).

insert into public.pro_standings_base
  (league_id, team_id, team_name, position, played, won, draw, lost, gf, ga, points, base_until)
select v.*, timestamptz '2026-11-27 06:00+03' from (values
  (3, 35, 'Bournemouth', 1, 5, 5, 0, 0, 13, 3, 15),
  (3, 496, 'Juventus', 2, 5, 4, 1, 0, 15, 5, 13),
  (3, 651, 'Ferencvarosi TC', 3, 5, 4, 1, 0, 11, 3, 13),
  (3, 168, 'Bayer Leverkusen', 4, 5, 4, 0, 1, 10, 1, 12),
  (3, 211, 'Benfica', 5, 5, 4, 0, 1, 13, 7, 12),
  (3, 1393, 'Union St. Gilloise', 6, 5, 3, 2, 0, 12, 4, 11),
  (3, 549, 'Beşiktaş', 7, 5, 3, 1, 1, 13, 9, 10),
  (3, 413, 'NEC Nijmegen', 8, 5, 3, 1, 1, 11, 10, 10),
  (3, 553, 'Olympiakos Piraeus', 9, 5, 3, 1, 1, 6, 5, 10),
  (3, 201, 'AZ Alkmaar', 10, 5, 3, 0, 2, 11, 6, 9),
  (3, 554, 'Anderlecht', 11, 5, 3, 0, 2, 9, 4, 9),
  (3, 52, 'Crystal Palace', 12, 5, 2, 2, 1, 11, 7, 8),
  (3, 746, 'Sunderland', 13, 5, 2, 2, 1, 5, 5, 8),
  (3, 80, 'Lyon', 14, 5, 2, 2, 1, 6, 7, 8),
  (3, 167, '1899 Hoffenheim', 15, 5, 2, 1, 2, 9, 7, 7),
  (3, 646, 'Levski Sofia', 16, 5, 2, 1, 2, 4, 4, 7),
  (3, 620, 'Dinamo Zagreb', 17, 5, 2, 1, 2, 5, 6, 7),
  (3, 571, 'Red Bull Salzburg', 18, 5, 2, 1, 2, 5, 8, 7),
  (3, 567, 'Plzen', 19, 5, 2, 0, 3, 7, 7, 6),
  (3, 489, 'AC Milan', 20, 5, 2, 0, 3, 8, 9, 6),
  (3, 1124, 'OFI', 21, 5, 2, 0, 3, 6, 7, 6),
  (3, 94, 'Rennes', 22, 5, 1, 3, 1, 5, 6, 6),
  (3, 4799, 'Torreense', 23, 5, 2, 0, 3, 8, 11, 6),
  (3, 81, 'Marseille', 24, 5, 2, 0, 3, 3, 6, 6),
  (3, 247, 'Celtic', 25, 5, 2, 0, 3, 8, 12, 6),
  (3, 3402, 'Omonia Nicosia', 26, 5, 2, 0, 3, 7, 11, 6),
  (3, 548, 'Real Sociedad', 27, 5, 1, 2, 2, 10, 6, 5),
  (3, 4360, 'Celje', 28, 5, 1, 2, 2, 5, 9, 5),
  (3, 628, 'Sparta Praha', 29, 5, 1, 1, 3, 8, 10, 4),
  (3, 336, 'Jagiellonia', 30, 5, 1, 1, 3, 5, 8, 4),
  (3, 637, 'Sturm Graz', 31, 5, 1, 1, 3, 4, 9, 4),
  (3, 538, 'Celta Vigo', 32, 5, 1, 0, 4, 5, 8, 3),
  (3, 321, 'Lillestrom', 33, 5, 0, 2, 3, 2, 10, 2),
  (3, 347, 'Lech Poznan', 34, 5, 0, 2, 3, 4, 14, 2),
  (3, 563, 'Hapoel Beer Sheva', 35, 5, 0, 1, 4, 2, 10, 1),
  (3, 3683, 'Ararat-Armenia', 36, 5, 0, 0, 5, 4, 16, 0),
  (848, 91, 'Monaco', 1, 4, 4, 0, 0, 10, 3, 12),
  (848, 51, 'Brighton', 2, 4, 3, 1, 0, 9, 0, 10),
  (848, 735, 'St. Truiden', 3, 4, 3, 1, 0, 6, 1, 10),
  (848, 194, 'Ajax', 4, 4, 3, 0, 1, 13, 3, 9),
  (848, 617, 'Panathinaikos', 5, 4, 3, 0, 1, 11, 6, 9),
  (848, 606, 'FC Lugano', 6, 4, 3, 0, 1, 11, 6, 9),
  (848, 415, 'Twente', 7, 4, 3, 0, 1, 9, 4, 9),
  (848, 998, 'Trabzonspor', 8, 4, 3, 0, 1, 8, 4, 9),
  (848, 160, 'SC Freiburg', 9, 4, 3, 0, 1, 6, 6, 9),
  (848, 217, 'SC Braga', 10, 4, 2, 1, 1, 6, 3, 7),
  (848, 2240, 'Mjallby AIF', 11, 4, 2, 1, 1, 5, 2, 7),
  (848, 400, 'FC Copenhagen', 12, 4, 2, 1, 1, 7, 5, 7),
  (848, 319, 'Brann', 13, 4, 2, 1, 1, 8, 7, 7),
  (848, 499, 'Atalanta', 14, 4, 2, 1, 1, 7, 6, 7),
  (848, 632, 'Universitatea Craiova', 15, 4, 2, 1, 1, 6, 6, 7),
  (848, 608, 'HNK Hajduk Split', 16, 4, 2, 0, 2, 3, 4, 6),
  (848, 406, 'Aarhus', 17, 4, 1, 2, 1, 5, 3, 5),
  (848, 1122, 'FK Jablonec', 18, 4, 1, 2, 1, 5, 4, 5),
  (848, 598, 'FK Crvena Zvezda', 19, 4, 1, 2, 1, 7, 7, 5),
  (848, 398, 'FC Nordsjaelland', 20, 4, 1, 2, 1, 6, 7, 5),
  (848, 3327, 'Egnatia Rrogozhinë', 21, 4, 1, 2, 1, 4, 5, 5),
  (848, 631, 'Gent', 22, 4, 1, 2, 1, 2, 3, 5),
  (848, 664, 'Kairat Almaty', 23, 4, 1, 2, 1, 4, 7, 5),
  (848, 3502, 'FC Iberia 1999', 24, 4, 1, 1, 2, 3, 5, 4),
  (848, 397, 'FC Midtjylland', 25, 4, 1, 1, 2, 4, 8, 4),
  (848, 3364, 'Borac Banja Luka', 26, 4, 1, 0, 3, 5, 7, 3),
  (848, 10124, 'Riga', 27, 4, 0, 3, 1, 3, 5, 3),
  (848, 3342, 'Inter Club d''Escaldes', 28, 4, 1, 0, 3, 4, 7, 3),
  (848, 667, 'Lincoln Red Imps FC', 29, 4, 1, 0, 3, 4, 8, 3),
  (848, 1012, 'FC Thun', 30, 4, 1, 0, 3, 3, 7, 3),
  (848, 3872, 'Kauno Žalgiris', 31, 4, 1, 0, 3, 3, 11, 3),
  (848, 853, 'CSKA Sofia', 32, 4, 0, 1, 3, 5, 8, 1),
  (848, 254, 'Heart Of Midlothian', 33, 4, 0, 1, 3, 4, 9, 1),
  (848, 546, 'Getafe', 34, 4, 0, 1, 3, 3, 8, 1),
  (848, 3403, 'Pafos', 35, 4, 0, 1, 3, 3, 9, 1),
  (848, 1165, 'KuPS', 36, 4, 0, 1, 3, 2, 10, 1)
) v(league_id, team_id, team_name, position, played, won, draw, lost, gf, ga, points)
on conflict (league_id, team_name) do update
  set team_id = excluded.team_id, position = excluded.position, played = excluded.played,
      won = excluded.won, draw = excluded.draw, lost = excluded.lost, gf = excluded.gf,
      ga = excluded.ga, points = excluded.points, base_until = excluded.base_until;

update public.app_settings
   set value = (select jsonb_agg(distinct x::int order by x::int)
                  from (select jsonb_array_elements_text(value) x
                        union select '3' union select '848') s)
 where key = 'pro_calc_standings';

-- Başlangıç tablosu olan lig: sonrasında lig aşaması maçları da sayılır.
CREATE OR REPLACE FUNCTION public.pro_standings_calc(p_league integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_until timestamptz;
begin
  -- Numarası bilinmeyen başlangıç takımı: ligin maçlarında adından bulunur.
  update public.pro_standings_base b
     set team_id = t.id
    from (select distinct on (k) k, id from (
            select public.pro_name_key(home_name) k, home_id id, kickoff from public.pro_matches where league_id = p_league
            union all
            select public.pro_name_key(away_name), away_id, kickoff from public.pro_matches where league_id = p_league) z
          order by k, kickoff desc) t
   where b.league_id = p_league and b.team_id is null
     and t.k = public.pro_name_key(b.team_name);

  select max(base_until) into v_until from public.pro_standings_base where league_id = p_league;

  delete from public.pro_standings where league_id = p_league;
  with m as (
    select * from public.pro_matches
     where league_id = p_league
       and status in ('FT', 'AET', 'PEN')
       and home_goals is not null and away_goals is not null
       and (case when v_until is null
                 then coalesce(round, '') ilike 'League Stage%'
                 else kickoff > v_until
                      and (coalesce(round, '') ilike 'Regular Season%'
                           or coalesce(round, '') ilike 'League Stage%') end)
  ), x as (
    select home_id as tid, home_name as nm, home_goals as gf, away_goals as ga,
           0 as agf, 0 as aw, kickoff from m
    union all
    select away_id, away_name, away_goals, home_goals, away_goals,
           (away_goals > home_goals)::int, kickoff from m
  ), live as (
    select tid, max(nm) as nm, count(*)::int as p,
           count(*) filter (where gf > ga)::int as w,
           count(*) filter (where gf = ga)::int as d,
           count(*) filter (where gf < ga)::int as l,
           sum(gf)::int as gf, sum(ga)::int as ga, sum(agf)::int as agf, sum(aw)::int as aw,
           (array_agg(case when gf > ga then 'W' when gf = ga then 'D' else 'L' end
                      order by kickoff desc))[1:5] as f
      from x where tid is not null
     group by tid
  ), base as (
    select coalesce(b.team_id, -b.position) as tid, b.team_name as nm, b.position as bpos,
           b.played p, b.won w, b.draw d, b.lost l, b.gf, b.ga, b.points pts
      from public.pro_standings_base b where b.league_id = p_league
  ), a as (
    select coalesce(b.tid, lv.tid) as tid,
           coalesce(b.nm, lv.nm) as nm,
           coalesce(b.p, 0) + coalesce(lv.p, 0) as p,
           coalesce(b.w, 0) + coalesce(lv.w, 0) as w,
           coalesce(b.d, 0) + coalesce(lv.d, 0) as d,
           coalesce(b.l, 0) + coalesce(lv.l, 0) as l,
           coalesce(b.gf, 0) + coalesce(lv.gf, 0) as gf,
           coalesce(b.ga, 0) + coalesce(lv.ga, 0) as ga,
           coalesce(b.pts, 0) + 3 * coalesce(lv.w, 0) + coalesce(lv.d, 0) as pts,
           coalesce(lv.agf, 0) as agf, coalesce(lv.aw, 0) as aw, lv.f, b.bpos
      from base b full join live lv on lv.tid = b.tid
  )
  insert into public.pro_standings (
    league_id, team_id, position, team_name, short_name, played, won, draw, lost,
    gf, ga, gd, points, form, c1, c2, logo, updated_at)
  select p_league, a.tid,
         row_number() over (order by a.pts desc, a.gf - a.ga desc, a.gf desc,
                                     a.agf desc, a.w desc, a.aw desc,
                                     a.bpos nulls last, a.nm)::int,
         a.nm, a.nm, a.p, a.w, a.d, a.l, a.gf, a.ga, a.gf - a.ga, a.pts,
         array_to_string(a.f, ','), c.c1, c.c2,
         case when a.tid > 0 then 'https://media.api-sports.io/football/teams/' || a.tid || '.png' end,
         now()
    from a
    left join public.pro_team_colors c on c.team_id = a.tid;
end;
$function$;
revoke all on function public.pro_standings_calc(int) from public, anon, authenticated;

select public.pro_standings_calc(3);
select public.pro_standings_calc(848);
