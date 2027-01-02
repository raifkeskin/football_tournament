-- demo_masa_tablet_20270102.sql geri alma: maç 7. hafta yerine
-- (2026-10-31 22:00, oynanmamış, esamesiz), denemede girilen olay/an ve
-- 01-02'den sonra oluşan haberler silinir, eklenen 8 oyuncu +40 kadrosundan çıkar, haber editörü açılır.
-- Yalnız demo maç. psql -1 -v ON_ERROR_STOP=1 -f ile çalıştır.

set local app.playoff_sync = '1';

delete from public.news
 where match_id = '138762af-adc4-46fa-bfe5-099589b441e5'
   and auto_kind in ('match_preview', 'match_result')
   and created_at >= '2027-01-02';  -- 10-31'den kalan maç önü haberi kalır
delete from public.news n
 where n.auto_kind = 'day_preview'
   and n.season_id = 'adb691d4-3aed-45b7-b895-22d458375986'
   and n.auto_data->>'date' = '2027-01-02';
delete from public.key_moments where match_id = '138762af-adc4-46fa-bfe5-099589b441e5';
delete from public.match_events where match_id = '138762af-adc4-46fa-bfe5-099589b441e5';
delete from public.match_rosters where match_id = '138762af-adc4-46fa-bfe5-099589b441e5';

update public.matches
   set match_date = '2026-10-31', match_time = '22:00', status = 'notStarted',
       home_score = null, away_score = null, is_completed = false,
       home_formation = null, away_formation = null,
       kickoff_at = null, second_half_at = null, extra_time_at = null,
       phase_at = null, observer_id = null
 where id = '138762af-adc4-46fa-bfe5-099589b441e5';

delete from public.season_team_players stp
 using public.season_team_players src
 where stp.season_id = 'adb691d4-3aed-45b7-b895-22d458375986'
   and src.season_id = 'c32e5bfc-b8ef-410a-80a1-12e6fad30730'
   and src.player_id = stp.player_id and src.team_id = stp.team_id
   and src.jersey_number between 61 and 64
   and stp.team_id in ('f872090d-fc4f-44cd-a422-b30f07ddc075',
                       '27e29327-336d-4b9f-9b40-6bcb42096c49')
   and not exists (select 1 from public.match_rosters r
                    join public.matches m on m.id = r.match_id
                   where r.player_id = stp.player_id
                     and m.season_id = stp.season_id);

update public.season_ai_settings
   set overrides = overrides - 'news', updated_at = now()
 where season_id = 'adb691d4-3aed-45b7-b895-22d458375986';
delete from public.season_ai_settings
 where season_id = 'adb691d4-3aed-45b7-b895-22d458375986'
   and overrides = '{}'::jsonb and package_id is null and monthly_usd is null;
