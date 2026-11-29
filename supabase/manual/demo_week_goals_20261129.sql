-- Demo Halısaha Ligi: son haftanın gol olaylarına hazır gol videosu (Autur kesitleri),
-- gol atan 5 vitrin dışı oyuncuya da dekupeli fotoğraf. Geri alma: rollback_demo_reorg_20261129.sql
-- + delete from match_highlights where description = 'DEMO: vitrin golü'.
select set_config('request.jwt.claims',
  json_build_object('sub', (select user_id from public.admins where user_id is not null limit 1),
                    'role', 'authenticated')::text, true);

create temp table _ev as
select row_number() over (order by e.minute, e.id) as k, e.id, e.match_id, e.team_id, e.minute, e.player_id
  from public.match_events e join public.matches m on m.id = e.match_id
 where m.league_id = 'd0000000-0000-4000-8000-000000000003' and m.status = 'finished'
   and m.match_date >= current_date - 7 and e.event_type = 'goal' and m.deleted_at is null
   and not exists (select 1 from public.match_highlights h where h.match_event_id = e.id);

create temp table _src as
select row_number() over (order by h.created_at desc) as k, h.*
  from public.match_highlights h
 where h.team_id = '8862604f-3192-459c-8344-9e4b5b1aadb1' and h.story_url is not null
   and h.clip_url is not null;

insert into public.match_highlights
  (match_id, kind, match_event_id, team_id, minute, video_id, start_sec, end_sec,
   description, status, source, player_id, clip_url, story_url, clip_released_at)
select e.match_id, 'goal', e.id, e.team_id, e.minute, s.video_id, s.start_sec, s.end_sec,
       'DEMO: vitrin golü', 'approved', 'manual', e.player_id, s.clip_url, s.story_url, now()
  from _ev e join _src s on s.k = 1 + (e.k - 1) % (select count(*) from _src);

-- Fotoğrafsız gol atanlara dekupeli Autur fotoğrafı (A sezonundaki ilk 8 sıradan).
create temp table _need as
select row_number() over (order by p.id) as k, p.id
  from public.players p
 where p.id in (select player_id from _ev)
   and not exists (select 1 from public.player_photo_cutouts c where c.photo_url = p.photo_url);
insert into public.zz_demo_reorg_20261129
select 'player', p.id, jsonb_build_object('photo_url', p.photo_url)
  from public.players p where p.id in (select id from _need)
on conflict do nothing;
update public.players p set photo_url = ph.photo_url
  from _need n
  join (select row_number() over (order by p2.name, p2.surname) as k, p2.photo_url
          from public.players p2
         where p2.id in (select player_id from public.season_team_players
                          where team_id = '8862604f-3192-459c-8344-9e4b5b1aadb1')
           and exists (select 1 from public.player_photo_cutouts c where c.photo_url = p2.photo_url)) ph
    on ph.k = n.k
 where p.id = n.id;

select count(*) as goller,
       count(*) filter (where exists (select 1 from public.player_photo_cutouts c
                                       join public.players p on p.photo_url = c.photo_url
                                      where p.id = h.player_id)) as dekupeli
  from public.match_highlights h where h.description = 'DEMO: vitrin golü';
