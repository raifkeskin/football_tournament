-- Demo Masterlar +40: tablet Maç Masası denemesi için bugün oynanacak maç.
-- 7. hafta Pendik Denizciler – Kartal Veteranlar (esamesiz, oynanmamış)
-- 2027-01-02 14:00'e taşınır; iki takıma 4-4-2 ilk 11 + 7 yedek esame.
-- Yalnız demo lig (bildirim gitmez). Haber yazımı (ücretli) bu demo
-- sezonda kapatılır; kural metni haberleri sürer.
-- İşlem bloğu yok: psql -1 -v ON_ERROR_STOP=1 -f ile çalıştır.
-- Geri alma: rollback_demo_masa_tablet_20270102.sql

set local app.playoff_sync = '1';  -- maç tarihi koruması (sunucu betiği)

-- 1) Bu demo sezonda haber editörü kapalı (Gemini çağrılmaz).
insert into public.season_ai_settings (season_id, overrides)
values ('adb691d4-3aed-45b7-b895-22d458375986', '{"news": "off"}')
on conflict (season_id) do update
   set overrides = public.season_ai_settings.overrides || excluded.overrides,
       updated_at = now();

-- 2) +47 kadrosundaki 61-64 numaralar +40 kadrosuna (7 yedek olsun).
insert into public.season_team_players (season_id, team_id, player_id, jersey_number)
select 'adb691d4-3aed-45b7-b895-22d458375986', team_id, player_id, jersey_number
  from public.season_team_players
 where season_id = 'c32e5bfc-b8ef-410a-80a1-12e6fad30730'
   and team_id in ('f872090d-fc4f-44cd-a422-b30f07ddc075',
                   '27e29327-336d-4b9f-9b40-6bcb42096c49')
   and jersey_number between 61 and 64
on conflict (season_id, team_id, player_id) do nothing;

-- 3) Maç bugüne.
update public.matches
   set match_date = '2027-01-02', match_time = '14:00',
       home_formation = '4-4-2', away_formation = '4-4-2'
 where id = '138762af-adc4-46fa-bfe5-099589b441e5'
   and status = 'notStarted';

-- 4) Esame: kaleci + 4 defans + 4 orta + 2 forvet; kalanlar yedek.
with slots (team_id, no, slot) as (values
  ('f872090d-fc4f-44cd-a422-b30f07ddc075'::uuid, 1, 0), ('f872090d-fc4f-44cd-a422-b30f07ddc075', 2, 1),
  ('f872090d-fc4f-44cd-a422-b30f07ddc075', 3, 2), ('f872090d-fc4f-44cd-a422-b30f07ddc075', 4, 3),
  ('f872090d-fc4f-44cd-a422-b30f07ddc075', 5, 4), ('f872090d-fc4f-44cd-a422-b30f07ddc075', 6, 5),
  ('f872090d-fc4f-44cd-a422-b30f07ddc075', 8, 6), ('f872090d-fc4f-44cd-a422-b30f07ddc075', 7, 7),
  ('f872090d-fc4f-44cd-a422-b30f07ddc075', 10, 8), ('f872090d-fc4f-44cd-a422-b30f07ddc075', 9, 9),
  ('f872090d-fc4f-44cd-a422-b30f07ddc075', 11, 10),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 12, 0), ('27e29327-336d-4b9f-9b40-6bcb42096c49', 2, 1),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 3, 2), ('27e29327-336d-4b9f-9b40-6bcb42096c49', 4, 3),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 5, 4), ('27e29327-336d-4b9f-9b40-6bcb42096c49', 6, 5),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 8, 6), ('27e29327-336d-4b9f-9b40-6bcb42096c49', 7, 7),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 10, 8), ('27e29327-336d-4b9f-9b40-6bcb42096c49', 9, 9),
  ('27e29327-336d-4b9f-9b40-6bcb42096c49', 11, 10))
insert into public.match_rosters (match_id, team_id, player_id, is_starting,
       jersey_number, pos_x, season_id, is_home, league_id, is_captain)
select '138762af-adc4-46fa-bfe5-099589b441e5', stp.team_id, stp.player_id,
       s.slot is not null, stp.jersey_number, s.slot, stp.season_id,
       case when stp.team_id = 'f872090d-fc4f-44cd-a422-b30f07ddc075' then 'true' else 'false' end,
       'd0000000-0000-4000-8000-000000000001',
       coalesce(stp.captain = 1, false)
  from public.season_team_players stp
  left join slots s on s.team_id = stp.team_id and s.no = stp.jersey_number
 where stp.season_id = 'adb691d4-3aed-45b7-b895-22d458375986'
   and stp.team_id in ('f872090d-fc4f-44cd-a422-b30f07ddc075',
                       '27e29327-336d-4b9f-9b40-6bcb42096c49')
   and stp.is_active
on conflict (match_id, player_id) do nothing;
