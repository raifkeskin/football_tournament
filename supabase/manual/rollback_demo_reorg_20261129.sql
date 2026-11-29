-- demo_reorg_20261129.sql geri alma (zz_demo_reorg_20261129 yedeğinden).
begin;
select set_config('request.jwt.claims',
  json_build_object('sub', (select user_id from public.admins where user_id is not null limit 1),
                    'role', 'authenticated')::text, true);

update public.players p set photo_url = b.old->>'photo_url'
  from public.zz_demo_reorg_20261129 b where b.kind = 'player' and b.id = p.id;

update public.teams t
   set name = b.old->>'name', short_name = b.old->>'short_name', logo_url = b.old->>'logo_url',
       first_color = b.old->>'first_color', second_color = b.old->>'second_color'
  from public.zz_demo_reorg_20261129 b where b.kind = 'team' and b.id = t.id;
update public.team_parents tp set parent_team_id = (b.old->>'parent')::uuid
  from public.zz_demo_reorg_20261129 b where b.kind = 'team' and b.id = tp.team_id;

update public.seasons s set league_id = (b.old->>'league_id')::uuid
  from public.zz_demo_reorg_20261129 b where b.kind = 'season' and b.id = s.id;
update public.matches m set league_id = s.league_id
  from public.seasons s where s.id = m.season_id
   and s.id in (select id from public.zz_demo_reorg_20261129 where kind = 'season');
update public.match_rosters r set league_id = m.league_id
  from public.matches m where m.id = r.match_id
   and m.season_id in (select id from public.zz_demo_reorg_20261129 where kind = 'season');

update public.leagues l
   set name = b.old->>'name', short_name = b.old->>'short_name',
       access_code = b.old->>'access_code', is_private = (b.old->>'is_private')::boolean,
       status = b.old->>'status', is_active = (b.old->>'is_active')::boolean
  from public.zz_demo_reorg_20261129 b where b.kind = 'league' and b.id = l.id;
delete from public.league_owners
 where user_id = 'd0000000-0000-4000-8000-0000000000aa'
   and league_id = 'd0000000-0000-4000-8000-0000000000b1';

delete from public.match_highlights where description = 'DEMO: vitrin golü';

drop table public.zz_demo_reorg_20261129;
commit;
