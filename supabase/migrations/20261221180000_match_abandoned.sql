-- Yarıda kalan maç (2026-12-21): maç iptal durumuna alınır (puan durumu ve
-- istatistiklere sayılmaz; eski sürümler "İptal" görür), durduğu dakika ve
-- sebebi saklanır; yeni sürüm ve web "Yarıda kaldı · 58'" + skoru gösterir.
--   matches.abandoned_minute / abandon_reason   (yalnız status = cancelled)
--   public_site v4: iptal maçların olayları krallık/kart/gol videolarına
--                   sayılmaz; maç satırında ab/abr
--   public_match:   ab/abr
--   season_goal_search: iptal maçın golleri afiş aramasında çıkmaz
--   Feriköy–Triokablo (Champions 9. hafta): 58', saha içi kavga

alter table public.matches
  add column if not exists abandoned_minute smallint,
  add column if not exists abandon_reason text;

comment on column public.matches.abandoned_minute is
  'Yarıda kalan maçın durduğu dakika (status = cancelled ile birlikte).';
comment on column public.matches.abandon_reason is
  'Yarıda kalma sebebi (serbest metin).';

create or replace function public.public_site(p_slug text, p_season uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
  v_groups jsonb := '[]'::jsonb;
  v_rule text[];
  v_order uuid[];
  g record;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;

  select * into v_season from public.seasons s
   where s.league_id = v_league.id
     and s.deleted_at is null
     and (case when p_season is null then s.is_active is not false else s.id = p_season end)
   order by s.is_default desc nulls last,
            (exists (select 1 from public.matches m
                      where m.season_id = s.id and m.deleted_at is null)) desc,
            s.start_date desc nulls last,
            s.created_at desc
   limit 1;
  if not found then
    return jsonb_build_object('league', jsonb_build_object(
      'name', v_league.name, 'short_name', v_league.short_name,
      'logo_url', v_league.logo_url, 'color', v_league.theme_primary));
  end if;

  v_rule := array['p'] || public.season_standings_rule(v_season.id);

  -- Gruplar (pasif bölgedekiler hariç) ve her birinin puan tablosu.
  for g in
    select gr.id, gr.name, r.name as region
      from public.groups gr
      left join public.season_regions r on r.id = gr.region_id
     where gr.season_id = v_season.id
       and gr.deleted_at is null
       and gr.id not in (select public.passive_group_ids())
     order by r.sort_order nulls first, r.name nulls first, gr.name
  loop
    with gm as (
      select x.home_team_id as h, x.away_team_id as a
        from public.matches x
       where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
    )
    select public.standings_sort(array(
             select t from (
               select gm.h as t from gm union select gm.a from gm
               union select st.team_id from public.season_teams st where st.group_id = g.id
             ) u where t is not null),
           v_rule, g.id)
      into v_order;

    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'id', g.id,
      'name', g.name,
      'region', g.region,
      'rows', coalesce((
        with done as (
          select x.home_team_id as h, x.away_team_id as a,
                 coalesce(x.home_score, 0) as hs, coalesce(x.away_score, 0) as aws,
                 x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and (x.status::text = 'finished' or x.is_completed is true)
             and coalesce(x.status::text, '') not in ('cancelled', 'postponed')
        ),
        per as (
          select o.t, o.pos, d.*,
                 case when (d.h = o.t and d.hs > d.aws) or (d.a = o.t and d.aws > d.hs) then 'G'
                      when d.hs = d.aws then 'B' else 'M' end as res,
                 row_number() over (partition by o.t
                   order by d.match_date desc nulls last, d.match_time desc nulls last, d.week desc nulls last) as rn
            from unnest(v_order) with ordinality o(t, pos)
            join done d on o.t in (d.h, d.a)
        )
        select jsonb_agg(jsonb_build_object(
                 'team', o.t,
                 'o', (select count(*) from per where per.t = o.t),
                 'g', (select count(*) from per where per.t = o.t and per.res = 'G'),
                 'b', (select count(*) from per where per.t = o.t and per.res = 'B'),
                 'm', (select count(*) from per where per.t = o.t and per.res = 'M'),
                 'ag', (select coalesce(sum(case when per.h = o.t then per.hs else per.aws end), 0) from per where per.t = o.t),
                 'yg', (select coalesce(sum(case when per.h = o.t then per.aws else per.hs end), 0) from per where per.t = o.t),
                 'p', (select coalesce(sum(case per.res when 'G' then 3 when 'B' then 1 else 0 end), 0) from per where per.t = o.t),
                 'form', (select coalesce(string_agg(per.res, '' order by per.rn desc), '') from per where per.t = o.t and per.rn <= 5)
               ) order by o.pos)
          from unnest(v_order) with ordinality o(t, pos)
      ), '[]'::jsonb)
    ));
  end loop;

  return (
    with vm as (
      -- Görünen maçlar: silinmemiş, ödeme bekletmesinde olmayan, pasif
      -- bölgede olmayan.
      select x.*
        from public.matches x
       where x.season_id = v_season.id
         and x.deleted_at is null
         and x.billing_hold is not true
         and (x.group_id is null or x.group_id not in (select public.passive_group_ids()))
    ),
    vt as (
      select distinct t.id, t.name, t.short_name, t.logo_url, t.first_color
        from public.teams t
       where t.id in (select st.team_id from public.season_teams st where st.season_id = v_season.id
                      union select vm.home_team_id from vm union select vm.away_team_id from vm)
    ),
    ev as (
      select case
               when e.event_type = 'goal' and e.is_own_goal is not true then 'goals'
               when e.event_type = 'man_of_the_match' and v_season.motm_tracked then 'motm'
               when e.event_type = 'yellow_card' then 'yellow'
               when e.event_type = 'red_card' then 'red'
             end as k,
             e.player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
       where e.player_id is not null
      union all
      select 'assists', e.assist_player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
       where e.event_type = 'goal' and e.is_own_goal is not true
         and e.assist_player_id is not null
    ),
    agg as (
      select ev.k, ev.player_id, count(*) as n, (array_agg(ev.team_id))[1] as et,
             row_number() over (partition by ev.k order by count(*) desc, ev.player_id) as rn
        from ev
       where ev.k is not null
       group by ev.k, ev.player_id
    ),
    top as (
      select agg.*,
             -- Futbolcu turnuvadaki aktif takımıyla görünür.
             coalesce((select stp.team_id from public.season_team_players stp
                        where stp.season_id = v_season.id and stp.player_id = agg.player_id
                          and stp.is_active is not false
                        order by stp.updated_at desc nulls last limit 1), agg.et) as team_id
        from agg
       where agg.rn <= 20
    ),
    done as (
      select * from vm
       where (vm.status::text = 'finished' or vm.is_completed is true)
         and coalesce(vm.status::text, '') not in ('cancelled', 'postponed')
    )
    select jsonb_build_object(
      'league', jsonb_build_object(
        'name', v_league.name,
        'short_name', v_league.short_name,
        'logo_url', v_league.logo_url,
        'color', v_league.theme_primary,
        'color2', v_league.theme_secondary,
        'instagram', v_league.instagram_url,
        'facebook', v_league.facebook_url,
        'youtube', v_league.youtube_url,
        'website', v_league.website_url,
        'private', coalesce(v_league.is_private, false)),
      'season', jsonb_build_object(
        'id', v_season.id,
        'name', v_season.name,
        'subtitle', v_season.subtitle,
        'city', v_season.city,
        'start', v_season.start_date,
        'end', v_season.end_date,
        'period', v_season.match_period_duration,
        'format', v_season.league_format,
        'rule', to_jsonb(v_rule[2:]),
        'motm', coalesce(v_season.motm_tracked, false)),
      'seasons', coalesce((
        select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name)
                         order by s.start_date desc nulls last, s.created_at desc)
          from public.seasons s
         where s.league_id = v_league.id and s.deleted_at is null and s.is_active is not false
           and exists (select 1 from public.season_teams st where st.season_id = s.id)), '[]'::jsonb),
      'stats', jsonb_build_object(
        'teams', (select count(*) from public.season_teams st where st.season_id = v_season.id),
        'players', (select count(distinct stp.player_id) from public.season_team_players stp
                     where stp.season_id = v_season.id and stp.is_active is not false),
        'matches', (select count(*) from vm where coalesce(vm.status::text, '') <> 'cancelled'),
        'played', (select count(*) from done),
        'goals', (select coalesce(sum(coalesce(done.home_score, 0) + coalesce(done.away_score, 0)), 0) from done)),
      'teams', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vt.id, 'name', vt.name, 'short', vt.short_name,
          'logo', vt.logo_url, 'color', vt.first_color) order by lower(vt.name)) from vt), '[]'::jsonb),
      'groups', v_groups,
      'matches', coalesce((select jsonb_agg(jsonb_build_object(
          'id', vm.id, 'w', vm.week, 'd', vm.match_date, 't', vm.match_time,
          's', vm.status, 'done', (vm.status::text = 'finished' or vm.is_completed is true),
          'h', vm.home_team_id, 'a', vm.away_team_id,
          'hs', vm.home_score, 'as', vm.away_score,
          'hp', vm.home_pens, 'ap', vm.away_pens,
          'g', vm.group_id, 'cup', vm.cup_name, 'round', vm.cup_round,
          'pitch', (select p.name from public.pitches p where p.id = vm.pitch_id),
          'ko', vm.kickoff_at, 'sh', vm.second_half_at, 'et', vm.extra_time_at,
          'tb', vm.tiebreak is not null,
          'ab', vm.abandoned_minute, 'abr', vm.abandon_reason)
          order by vm.match_date nulls last, vm.match_time nulls last, vm.week) from vm), '[]'::jsonb),
      'boards', coalesce((select jsonb_object_agg(b.k, b.list) from (
          select top.k, jsonb_agg(jsonb_build_object(
                   'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                   'team', top.team_id, 'n', top.n,
                   'photo', nullif(trim(coalesce(p.photo_url, '')), ''),
                   'cut', pc.cutout_url) order by top.rn) as list
            from top join public.players p on p.id = top.player_id
            left join public.player_photo_cutouts pc on pc.photo_url = p.photo_url
           group by top.k) b), '{}'::jsonb),
      'cards', coalesce((select jsonb_agg(jsonb_build_object('team', c.team_id, 'y', c.y, 'r', c.r))
          from (select e.team_id,
                       count(*) filter (where e.event_type = 'yellow_card') as y,
                       count(*) filter (where e.event_type = 'red_card') as r
                  from public.match_events e join vm on vm.id = e.match_id
                 and coalesce(vm.status::text, '') <> 'cancelled'
                 where e.event_type in ('yellow_card', 'red_card') and e.team_id is not null
                 group by e.team_id) c), '[]'::jsonb),
      'sponsors', coalesce((select jsonb_agg(jsonb_build_object(
          'name', sp.name, 'logo', sp.logo_url, 'link', sp.link_url, 'tier', sp.tier,
          'dark', sp.logo_dark_bg) order by sp.tier, sp.sort_order nulls last, sp.name)
          from public.sponsors sp
         where sp.league_id = v_league.id and sp.is_active is not false
           and nullif(trim(coalesce(sp.logo_url, '')), '') is not null), '[]'::jsonb),
      'week_goals', coalesce((
        with gc as (
          select c.*, vm.week as w
            from public.match_clips c
            join vm on vm.id = c.match_id
           where c.kind = 'goal' and c.status = 'approved'
             and coalesce(c.story_url, c.clip_url) is not null
             and coalesce(vm.status::text, '') <> 'cancelled'
        ), lw as (select max(gc.w) as w from gc)
        select jsonb_build_object('week', lw.w, 'list', jsonb_agg(jsonb_build_object(
                 'm', gc.match_id, 'min', gc.minute, 'team', gc.team_id,
                 'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                 'photo', nullif(trim(coalesce(p.photo_url, '')), ''),
                 'cut', pc.cutout_url,
                 'video', coalesce(gc.story_url, gc.clip_url))
                 order by gc.minute nulls last))
          from gc cross join lw
          left join public.players p on p.id = gc.player_id
          left join public.player_photo_cutouts pc on pc.photo_url = p.photo_url
         where gc.w = lw.w
         group by lw.w), 'null'::jsonb),
      'awards', (
        select jsonb_build_object('id', n.id, 'week', n.auto_data->'week', 'list', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'kind', a->>'kind',
                          'name', a#>>'{player,name}',
                          'team', a#>>'{team,name}', 'logo', a#>>'{team,logo}',
                          'photo', coalesce(nullif(a->>'photo', ''), nullif(a#>>'{player,photo}', '')),
                          'stats', a->'stats')), '[]'::jsonb)
                   from jsonb_array_elements(n.auto_data->'awards') a))
          from public.news n
         where n.season_id = v_season.id and n.auto_kind = 'week_awards'
           and n.is_published and n.auto_hidden is not true
           and (n.publish_until is null or n.publish_until > now())
           and (n.pending_until is null or n.pending_until <= now())
           and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
         order by n.created_at desc limit 1),
      'news', coalesce((select jsonb_agg(x.j order by x.created_at desc) from (
          select n.created_at, jsonb_build_object(
                   'id', n.id,
                   'title', coalesce(nullif(trim(n.headline), ''),
                                     split_part(trim(coalesce(n.article, n.content, '')), E'\n', 1)),
                   'img', n.image_urls[1],
                   'at', n.created_at,
                   'kind', n.auto_kind) as j
            from public.news n
           where n.season_id = v_season.id
             and n.is_published
             and (n.publish_until is null or n.publish_until > now())
             and (n.pending_until is null or n.pending_until <= now())
             and n.auto_hidden is not true
             and coalesce(n.auto_kind, '') not in ('poll', 'interviews', 'video')
             and coalesce(cardinality(n.image_urls), 0) > 0
             and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
           order by n.created_at desc
           limit 4) x), '[]'::jsonb)
    )
  );
end;
$function$;

revoke all on function public.public_site(text, uuid) from public;
grant execute on function public.public_site(text, uuid) to anon, authenticated;

-- Maç detayı sayfası: maç sitesi açık turnuvanın görünen bir maçı olmalı.
create or replace function public.public_match(p_slug text, p_match uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare
  v_league public.leagues%rowtype;
  v_m public.matches%rowtype;
  v_per int;
begin
  select * into v_league from public.leagues l
   where l.site_slug = lower(trim(coalesce(p_slug, '')))
     and l.site_enabled
     and l.is_active is not false
     and coalesce(l.status, '') <> 'passive';
  if not found then
    return null;
  end if;
  select x.* into v_m from public.matches x
    join public.seasons s on s.id = x.season_id
   where x.id = p_match
     and s.league_id = v_league.id
     and s.deleted_at is null
     and x.deleted_at is null
     and x.billing_hold is not true
     and (x.group_id is null or x.group_id not in (select public.passive_group_ids()));
  if not found then
    return null;
  end if;
  select s.match_period_duration into v_per from public.seasons s where s.id = v_m.season_id;

  return jsonb_build_object(
    'period', v_per,
    'ab', v_m.abandoned_minute, 'abr', v_m.abandon_reason,
    'youtube', nullif(trim(coalesce(v_m.youtube_url, '')), ''),
    'hf', v_m.home_formation, 'af', v_m.away_formation,
    'events', coalesce((select jsonb_agg(jsonb_build_object(
        'type', e.event_type, 'min', e.minute, 'add', e.added_minute, 'team', e.team_id,
        'own', coalesce(e.is_own_goal, false), 'pen', coalesce(e.is_penalty, false),
        'p', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'x', nullif(trim(coalesce(x.name, '') || ' ' || coalesce(x.surname, '')), ''),
        'in', nullif(trim(coalesce(i.name, '') || ' ' || coalesce(i.surname, '')), ''),
        'pid', e.player_id, 'xid', e.assist_player_id, 'iid', e.sub_in_player_id)
        order by e.minute nulls last, e.added_minute nulls first, e.created_at)
        from public.match_events e
        left join public.players p on p.id = e.player_id
        left join public.players x on x.id = e.assist_player_id
        left join public.players i on i.id = e.sub_in_player_id
       where e.match_id = v_m.id
         and e.event_type in ('goal', 'yellow_card', 'red_card', 'substitution')), '[]'::jsonb),
    'rosters', coalesce((select jsonb_agg(jsonb_build_object(
        'id', r.player_id, 'team', r.team_id, 'xi', coalesce(r.is_starting, false),
        'no', r.jersey_number, 'cap', coalesce(r.is_captain, false), 'slot', r.pos_x,
        'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
        'pos', concat_ws(' ', p.main_position, p.sub_position),
        'photo', nullif(trim(coalesce(p.photo_url, '')), ''),
        'cut', pc.cutout_url)
        order by r.list_order nulls last, r.created_at)
        from public.match_rosters r
        join public.players p on p.id = r.player_id
        left join public.player_photo_cutouts pc on pc.photo_url = p.photo_url
       where r.match_id = v_m.id), '[]'::jsonb),
    'stats', coalesce((select jsonb_object_agg(ms.stat, jsonb_build_array(ms.home, ms.away))
        from public.match_stats ms where ms.match_id = v_m.id and ms.period = 'full'), '{}'::jsonb),
    'clips', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', c.kind, 'min', c.minute, 'team', c.team_id,
        'p', nullif(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
        'video', c.clip_url, 'story', c.story_url)
        order by c.minute nulls last, c.created_at)
        from public.match_clips c
        left join public.players p on p.id = c.player_id
       where c.match_id = v_m.id and c.status = 'approved' and c.clip_url is not null), '[]'::jsonb),
    'photos', coalesce((select jsonb_agg(mm.url order by mm.created_at)
        from public.match_media mm
       where mm.match_id = v_m.id and mm.media_type in ('Önemli An', 'Takım Fotosu')
         and mm.url ~* '^https://'), '[]'::jsonb)
  );
end;
$function$;

revoke all on function public.public_match(text, uuid) from public;
grant execute on function public.public_match(text, uuid) to anon, authenticated;

-- Afiş için gol araması: iptal / yarıda kalan maçın golleri çıkmaz.
do $do$
declare d text;
begin
  select pg_get_functiondef('public.season_goal_search(uuid, text, integer)'::regprocedure) into d;
  if position('m.status <> ''cancelled''' in d) = 0 then
    d := replace(d, 'and m.season_id = p_season_id and m.deleted_at is null',
                    'and m.season_id = p_season_id and m.deleted_at is null and m.status <> ''cancelled''');
    execute d;
  end if;
end $do$;

-- Feriköy–Triokablo: 58. dakikada saha içi kavga nedeniyle yarıda kaldı.
update public.matches
   set status = 'cancelled', is_completed = false,
       abandoned_minute = 58,
       abandon_reason = 'Saha içinde iki takım arasında çıkan kavga'
 where id = '62b01933-47ce-44c5-86b2-66e6612fd0bf';
