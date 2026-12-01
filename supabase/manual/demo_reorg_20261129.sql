-- Demo ligleri düzene sokma (2026-11-29, kullanıcı onaylı).
--  1) Demo Kulüp Ligi'nin U19 / U15 sezonları halısaha demo ligine (d…0003) taşınır;
--     alt takımlar halısaha takımlarına bağlanır ve adları ona göre değişir.
--  2) Demo Kulüp Ligi pasife alınır (veri silinmez).
--  3) Adlar: Demo Halısaha Ligi / Demo Masterlar Ligi / Demo Okul Kupası.
--  4) Demo ligler yalnız admin + demo hesabı: gizli, erişim kodu yok, demo hesabı sahip.
--  5) Vitrin oyuncularına (en çok gol / sayı) Gaziosmanpaşa Autur'un dekupeli fotoğrafları.
-- Eski değerler public.zz_demo_reorg_20261129 tablosunda; geri alma:
-- supabase/manual/rollback_demo_reorg_20261129.sql

create table if not exists public.zz_demo_reorg_20261129 (
  kind text not null, id uuid not null, old jsonb, primary key (kind, id));
alter table public.zz_demo_reorg_20261129 enable row level security;
revoke all on public.zz_demo_reorg_20261129 from anon, authenticated;

-- Fotoğraf izni kuralında admin yolu (demo oyuncuların izni yok, reddi de yok).
select set_config('request.jwt.claims',
  json_build_object('sub', (select user_id from public.admins where user_id is not null limit 1),
                    'role', 'authenticated')::text, true);

create temp table _ids as select
  'd0000000-0000-4000-8000-000000000003'::uuid as hs,   -- halısaha
  'd0000000-0000-4000-8000-0000000000c1'::uuid as kulup,
  'd0000000-0000-4000-8000-0000000000aa'::uuid as demo_uid;

---------------------------------------------------------------- yedek
insert into public.zz_demo_reorg_20261129
select 'league', l.id, jsonb_build_object('name', l.name, 'short_name', l.short_name,
       'access_code', l.access_code, 'is_private', l.is_private, 'status', l.status,
       'is_active', l.is_active)
  from public.leagues l where l.is_demo
on conflict do nothing;

create temp table _club_map(old_parent uuid, new_parent uuid);
insert into _club_map values
  ('47395846-50d8-419f-b1c1-38482a7c0b8c', 'ddc9e806-f3b1-435b-8ed3-aef63879b579'), -- Yeşilköy Spor → Rush FC
  ('0d6ed47b-d6bc-4e00-b13e-ee897a4b2c16', '6f90063b-1509-46c5-96ff-28b81cb71de9'), -- Kartal Gücü → Florya Kartalları
  ('806ba979-d7be-434c-9e75-023fee4125d6', 'd4593059-01f8-4fe5-ade1-16bac61d6432'), -- Moda FK → Boyz In Hood
  ('1691bcec-4cc7-49f0-91e8-b5b597113f92', 'ba638266-249c-4696-a0f4-8d9b935edea3'), -- Göztepe Yıldız → Mavi Yazılım
  ('124db860-be24-46d1-bd44-68d0b50efd79', '9dc245c8-701d-4e01-ba7d-644f1b85dda4'); -- Beykoz Gençlik → Atlas İnşaat

create temp table _moved_seasons as
select id from public.seasons
 where league_id = (select kulup from _ids) and deleted_at is null
   and subtitle in ('U19', 'U15');

insert into public.zz_demo_reorg_20261129
select 'season', s.id, jsonb_build_object('league_id', s.league_id)
  from public.seasons s where s.id in (select id from _moved_seasons)
on conflict do nothing;

insert into public.zz_demo_reorg_20261129
select 'team', t.id, jsonb_build_object('name', t.name, 'short_name', t.short_name,
       'logo_url', t.logo_url, 'first_color', t.first_color, 'second_color', t.second_color,
       'parent', tp.parent_team_id)
  from public.team_parents tp join public.teams t on t.id = tp.team_id
 where tp.parent_team_id in (select old_parent from _club_map)
on conflict do nothing;

---------------------------------------------------------- 1) taşıma
update public.teams t
   set name = np.name || ' ' || tp.category,
       short_name = np.short_name,
       logo_url = np.logo_url,
       first_color = np.first_color,
       second_color = np.second_color
  from public.team_parents tp
  join _club_map cm on cm.old_parent = tp.parent_team_id
  join public.teams np on np.id = cm.new_parent
 where t.id = tp.team_id;

update public.team_parents tp
   set parent_team_id = cm.new_parent
  from _club_map cm
 where tp.parent_team_id = cm.old_parent;

update public.seasons set league_id = (select hs from _ids)
 where id in (select id from _moved_seasons);
update public.matches set league_id = (select hs from _ids)
 where season_id in (select id from _moved_seasons);
update public.match_rosters r set league_id = (select hs from _ids)
  from public.matches m
 where m.id = r.match_id and m.season_id in (select id from _moved_seasons);

-- Önceki denemede Kulüp A maçlarına eklenen 5 sahte gol kesiti.
delete from public.match_highlights where description = 'DEMO: dekupe önizleme';

------------------------------------------------- 2) 3) 4) lig ayarları
update public.leagues set status = 'passive', is_active = false
 where id = (select kulup from _ids);

update public.leagues set name = 'Demo Halısaha Ligi', short_name = 'Demo Halısaha'
 where id = 'd0000000-0000-4000-8000-000000000003';
update public.leagues set name = 'Demo Masterlar Ligi', short_name = 'Demo Masterlar'
 where id = 'd0000000-0000-4000-8000-000000000001';
update public.leagues set name = 'Demo Okul Kupası', short_name = 'Demo Okul'
 where id = 'd0000000-0000-4000-8000-000000000002';

update public.leagues set is_private = true, access_code = null where is_demo;
insert into public.league_owners (league_id, user_id)
select l.id, (select demo_uid from _ids)
  from public.leagues l
 where l.is_demo and l.id <> (select kulup from _ids)
   and not exists (select 1 from public.league_owners o
                    where o.league_id = l.id and o.user_id = (select demo_uid from _ids));

------------------------------------------------- 5) vitrin fotoğrafları
create temp table _photos as
select row_number() over (order by p.name, p.surname) as k, p.photo_url
  from public.players p
 where p.id in (select stp.player_id from public.season_team_players stp
                 where stp.team_id = '8862604f-3192-459c-8344-9e4b5b1aadb1')
   and exists (select 1 from public.player_photo_cutouts c where c.photo_url = p.photo_url);

-- Sezon başına kaç vitrin oyuncusu (lig içinde fotoğraf tekrar etmez).
create temp table _quota(season_id uuid, n int, off int);
insert into _quota values
  ('e6b73fa2-4851-45c1-b9cd-fc3bba09f75e', 8, 0),  -- Halısaha A
  ('5dd84e8b-92a9-4151-9d30-36ea9090bee6', 3, 8),  -- Halısaha U19
  ('dfc5efb2-03cb-44dc-85d4-06af3e9d208f', 3, 11), -- Halısaha U15
  ('adb691d4-3aed-45b7-b895-22d458375986', 9, 0),  -- Masterlar +40
  ('c32e5bfc-b8ef-410a-80a1-12e6fad30730', 5, 9),  -- Masterlar +47
  ('022bc9f6-9711-49e5-8804-ca5614b05819', 14, 0), -- Okul
  ('9e607d9d-f0d8-4973-ae2f-2b93030355b3', 10, 0), -- Basketbol A
  ('ad6140d7-7566-49d4-8052-5155860f3b4b', 4, 10); -- Basketbol U19

-- Futbol: gol kesiti olanlar önce, sonra gol sayısı. Basketbol: sayı.
create temp table _score as
select m.season_id, e.player_id,
       count(*) filter (where exists (select 1 from public.match_highlights h
                                       where h.match_event_id = e.id)) * 100 + count(*) as score
  from public.match_events e join public.matches m on m.id = e.match_id
 where e.event_type = 'goal' and not coalesce(e.is_own_goal, false)
   and e.player_id is not null and m.deleted_at is null
   and m.season_id in (select season_id from _quota)
 group by 1, 2
union all
select m.season_id, e.player_id,
       sum(case e.event_type when 'pt1' then 1 when 'pt2' then 2 when 'pt3' then 3 else 0 end)
  from public.basket_match_events e join public.matches m on m.id = e.match_id
 where e.player_id is not null and m.deleted_at is null
   and m.season_id in (select season_id from _quota)
 group by 1, 2;

create temp table _pick as
select x.player_id, ph.photo_url
  from (
    select s.season_id, s.player_id, q.off,
           row_number() over (partition by s.season_id order by s.score desc, s.player_id) as rn,
           q.n
      from (select distinct on (season_id, player_id) * from _score
             order by season_id, player_id, score desc) s
      join _quota q on q.season_id = s.season_id
  ) x
  join _photos ph on ph.k = x.off + x.rn
 where x.rn <= x.n;

-- Bir oyuncu iki sezonda seçildiyse ilki.
delete from _pick a using _pick b
 where a.player_id = b.player_id and a.ctid > b.ctid;

insert into public.zz_demo_reorg_20261129
select 'player', p.id, jsonb_build_object('photo_url', p.photo_url)
  from public.players p where p.id in (select player_id from _pick)
on conflict do nothing;

update public.players p set photo_url = k.photo_url
  from _pick k where k.player_id = p.id;

---------------------------------------------------------------- özet
select l.name, l.status, l.is_private, l.access_code,
       (select count(*) from public.seasons s where s.league_id = l.id and s.deleted_at is null) as sezon,
       (select count(*) from public.league_owners o where o.league_id = l.id
          and o.user_id = (select demo_uid from _ids)) as demo_sahip
  from public.leagues l where l.is_demo order by l.name;
select count(*) as fotograf_verilen,
       count(*) filter (where p.photo_url is not null) as gorunen
  from _pick k join public.players p on p.id = k.player_id;
select string_agg(t.name, ', ' order by t.name) as alt_takimlar
  from public.team_parents tp join public.teams t on t.id = tp.team_id
 where tp.parent_team_id in (select new_parent from _club_map);
