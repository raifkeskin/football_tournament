-- Demo Masterlar +47: Kartal Veteranlar 2-1 Pendik Denizciler maçına örnek önemli anlar.
-- Silmek: delete from key_moments where match_id='151a04a5-ae28-4289-8aa7-5d3c429556da';
--         update seasons set ai_moments_enabled=false where id='c32e5bfc-b8ef-410a-80a1-12e6fad30730';
begin;
update public.seasons set ai_moments_enabled = true where id = 'c32e5bfc-b8ef-410a-80a1-12e6fad30730';
with m as (select * from public.matches where id = '151a04a5-ae28-4289-8aa7-5d3c429556da'),
src as (select row_number() over (order by h.created_at desc) k, h.video_id, h.start_sec, h.end_sec, h.clip_url, h.story_url
          from public.match_highlights h
         where h.team_id = '8862604f-3192-459c-8344-9e4b5b1aadb1' and h.clip_url is not null limit 4),
pl as (select stp.team_id, stp.player_id, row_number() over (partition by stp.team_id order by stp.jersey_number) rn
         from public.season_team_players stp, m
        where stp.season_id = m.season_id and stp.team_id in (m.home_team_id, m.away_team_id) and stp.is_active)
insert into public.key_moments (match_id, moment_type, team_id, player_id, minute, video_id, start_sec, end_sec,
                                description, confidence, status, source, clip_url, story_url, reviewed_at)
select m.id, v.t, v.team, (select player_id from pl where pl.team_id = v.team and pl.rn = v.rn),
       v.minute, s.video_id, s.start_sec, s.end_sec, v.d, v.c, v.st, 'manual', s.clip_url, s.story_url,
       case when v.st = 'approved' then now() end
  from m, (values
    ('save', (select away_team_id from public.matches where id='151a04a5-ae28-4289-8aa7-5d3c429556da'), 1, 18, 'DEMO: Köşeye giden şutu uzanarak çeliyor', 'high', 'approved', 1),
    ('post', (select home_team_id from public.matches where id='151a04a5-ae28-4289-8aa7-5d3c429556da'), 7, 29, 'DEMO: Frikik üst direkten dönüyor', 'high', 'approved', 2),
    ('miss', (select away_team_id from public.matches where id='151a04a5-ae28-4289-8aa7-5d3c429556da'), 9, 44, 'DEMO: Vole az farkla auta', 'medium', 'approved', 3),
    ('save', (select home_team_id from public.matches where id='151a04a5-ae28-4289-8aa7-5d3c429556da'), 1, 61, 'DEMO: Karşı karşıya pozisyonda kurtarış', 'medium', 'pending', 4)
  ) v(t, team, rn, minute, d, c, st, k)
  join src s on s.k = v.k;
select moment_type, minute, status, player_id is not null as oyuncu, clip_url is not null as mp4 from public.key_moments where match_id='151a04a5-ae28-4289-8aa7-5d3c429556da' order by minute;
commit;
