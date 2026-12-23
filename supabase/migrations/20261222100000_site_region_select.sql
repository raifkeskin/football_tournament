-- Site sol paneli: yıl → sezon → bölge seçimi. public_site ve public_news
-- bölge (p_region) alır; sezon listesinde yıl, sezonda bölge listesi döner.

drop function if exists public.public_site(text, uuid);
drop function if exists public.public_news(text, uuid, timestamp with time zone);

CREATE OR REPLACE FUNCTION public.public_site(p_slug text, p_season uuid DEFAULT NULL::uuid, p_region uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
  v_groups jsonb := '[]'::jsonb;
  v_rule text[];
  v_order uuid[];
  v_region uuid;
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

  -- Bölge seçimi: yalnız bu sezonun pasif olmayan bölgesi geçerli.
  select r.id into v_region from public.season_regions r
   where r.id = p_region and r.season_id = v_season.id
     and r.id not in (select public.passive_region_ids());

  -- Gruplar (pasif bölgedekiler hariç) ve her birinin puan tablosu.
  for g in
    select gr.id, gr.name, r.name as region
      from public.groups gr
      left join public.season_regions r on r.id = gr.region_id
     where gr.season_id = v_season.id
       and gr.deleted_at is null
       and gr.id not in (select public.passive_group_ids())
       and (v_region is null or gr.region_id = v_region)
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
          -- Çift hükmen: iki takım da 0–3 mağlup (karşı taraf boş kimlik).
          union all
          select x.home_team_id, '00000000-0000-0000-0000-000000000000'::uuid, 0, 3, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
          union all
          select '00000000-0000-0000-0000-000000000000'::uuid, x.away_team_id, 3, 0, x.match_date, x.match_time, x.week
            from public.matches x
           where x.group_id = g.id and x.tiebreak is null and x.deleted_at is null
             and x.abandon_decision = 'cift_hukmen'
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
         and (v_region is null or x.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
    ),
    vt as (
      select distinct t.id, t.name, t.short_name, t.logo_url, t.first_color
        from public.teams t
       where t.id in (select st.team_id from public.season_teams st where st.season_id = v_season.id
                        and (st.group_id is null or st.group_id not in (select public.passive_group_ids()))
                        and (v_region is null or st.group_id in (select gr.id from public.groups gr where gr.region_id = v_region))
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
         and vm.abandon_decision is distinct from 'hukmen'
       where e.player_id is not null
      union all
      select 'assists', e.assist_player_id, e.team_id
        from public.match_events e
        join vm on vm.id = e.match_id and coalesce(vm.status::text, '') <> 'cancelled'
         and vm.abandon_decision is distinct from 'hukmen'
       where e.event_type = 'goal' and e.is_own_goal is not true
         and e.assist_player_id is not null
    ),
    agg0 as (
      select ev.k, ev.player_id, count(*) as n, (array_agg(ev.team_id))[1] as et
        from ev
       where ev.k is not null
       group by ev.k, ev.player_id
    ),
    done as (
      select * from vm
       where (vm.status::text = 'finished' or vm.is_completed is true)
         and coalesce(vm.status::text, '') not in ('cancelled', 'postponed')
    ),
    -- Oynadığı maç: ilk 11, oyuna giren ya da olayı olan; ilk 11'i girilmemiş
    -- takımda kadrodaki herkes. Hükmen maç sayılmaz.
    apps as (
      select u.player_id, count(distinct u.match_id) as n from (
        select r.player_id, r.match_id from public.match_rosters r
         where r.match_id in (select id from done)
           and (r.is_starting or not exists (select 1 from public.match_rosters r2
                 where r2.match_id = r.match_id and r2.team_id = r.team_id and r2.is_starting))
        union select e.player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.player_id is not null
        union select e.sub_in_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.sub_in_player_id is not null
        union select e.assist_player_id, e.match_id from public.match_events e
         where e.match_id in (select id from done) and e.assist_player_id is not null
      ) u
      join done on done.id = u.match_id and done.abandon_decision is distinct from 'hukmen'
      where u.player_id in (select agg0.player_id from agg0)
      group by u.player_id
    ),
    -- Takımın puan tablosundaki sırası (eşitlik bozmak için).
    tpos as (
      select (r.x->>'team')::uuid as t, min(r.i) as pos
        from jsonb_array_elements(v_groups) gg(j),
             jsonb_array_elements(gg.j->'rows') with ordinality r(x, i)
       group by 1
    ),
    agg1 as (
      select agg0.*,
             -- Futbolcu turnuvadaki aktif takımıyla görünür.
             coalesce((select stp.team_id from public.season_team_players stp
                        where stp.season_id = v_season.id and stp.player_id = agg0.player_id
                          and stp.is_active is not false
                        order by stp.updated_at desc nulls last limit 1), agg0.et) as team_id
        from agg0
    ),
    -- Uygulamadaki İstatistik ekranıyla aynı sıra (tek 1.): değer → (sarı
    -- kartta kırmızısı çok olan) → az maçta yapan → takımı puan tablosunda
    -- üstte olan → ad.
    top as (
      select * from (
        select agg1.*,
               row_number() over (partition by agg1.k order by agg1.n desc,
                 case when agg1.k = 'yellow' then (select count(*) from ev e2
                   where e2.k = 'red' and e2.player_id = agg1.player_id) end desc nulls last,
                 coalesce(ap.n, 0),
                 coalesce(tp.pos, 999),
                 trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')) collate "C",
                 agg1.player_id) as rn
          from agg1
          left join apps ap on ap.player_id = agg1.player_id
          left join tpos tp on tp.t = agg1.team_id
          left join public.players p on p.id = agg1.player_id
      ) z
       where z.rn <= 20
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
        'motm', coalesce(v_season.motm_tracked, false),
        'y', extract(year from coalesce(v_season.start_date, v_season.created_at::date))::int),
      'region', v_region,
      'regions', coalesce((
        select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name,
                 'n', (select count(*) from public.matches m join public.groups gr on gr.id = m.group_id
                        where gr.region_id = r.id and m.season_id = v_season.id and m.deleted_at is null
                          and m.billing_hold is not true and coalesce(m.status::text, '') <> 'cancelled'))
                 order by r.sort_order nulls last, r.name)
          from public.season_regions r
         where r.season_id = v_season.id
           and r.id not in (select public.passive_region_ids())), '[]'::jsonb),
      'seasons', coalesce((
        select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name,
                           'y', extract(year from coalesce(s.start_date, s.created_at::date))::int)
                         order by s.start_date desc nulls last, s.created_at desc)
          from public.seasons s
         where s.league_id = v_league.id and s.deleted_at is null and s.is_active is not false
           and exists (select 1 from public.season_teams st where st.season_id = s.id)), '[]'::jsonb),
      'stats', jsonb_build_object(
        'teams', (select count(*) from vt),
        'players', (select count(distinct stp.player_id) from public.season_team_players stp
                     where stp.season_id = v_season.id and stp.is_active is not false
                       and stp.team_id in (select vt.id from vt)),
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
          'ab', vm.abandoned_minute, 'abr', vm.abandon_reason,
          'dec', vm.abandon_decision, 'win', vm.abandon_winner_id, 'abn', vm.abandon_note,
          'fh', vm.abandon_field_home, 'fa', vm.abandon_field_away, 'rp', vm.abandon_replay_id)
          order by vm.match_date nulls last, vm.match_time nulls last, vm.week) from vm), '[]'::jsonb),
      'boards', coalesce((select jsonb_object_agg(b.k, b.list) from (
          select top.k, jsonb_agg(jsonb_build_object(
                   'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                   'team', top.team_id, 'n', top.n,
                   'm', (select apps.n from apps where apps.player_id = top.player_id),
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
                 and vm.abandon_decision is distinct from 'hukmen'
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
             and vm.abandon_decision is distinct from 'hukmen'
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
           and (v_region is null or n.region_id is null or n.region_id = v_region)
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
           and (v_region is null or n.region_id is null or n.region_id = v_region)
           order by n.created_at desc
           limit 4) x), '[]'::jsonb),
      -- Röportajlar (maç önü / sonu videoları), en yeniden.
      'interviews', case when public.video_news_visible('interviews', v_season.id) then coalesce((
          select jsonb_agg(x.j order by x.created_at desc) from (
            select v.created_at, jsonb_build_object(
                     'id', v.id, 'code', v.code, 'url', v.url, 'cover', v.cover_url,
                     'kind', v.kind, 'title', v.title, 'at', v.created_at,
                     'm', v.match_id, 'h', vm.home_team_id, 'a', vm.away_team_id,
                     'team', v.team_id,
                     'ppl', (select jsonb_agg(trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')))
                               from public.video_players vp join public.players p on p.id = vp.player_id
                              where vp.video_id = v.id)) as j
              from public.videos v
              join vm on vm.id = v.match_id
             where v.season_id = v_season.id and v.kind in ('pre', 'post')
               and nullif(trim(coalesce(v.code, '')), '') is not null
             order by v.created_at desc
             limit 12) x), '[]'::jsonb) else '[]'::jsonb end
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.public_news(p_slug text, p_season uuid DEFAULT NULL::uuid, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_region uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_league public.leagues%rowtype;
  v_season public.seasons%rowtype;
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
    return '[]'::jsonb;
  end if;

  return coalesce((select jsonb_agg(x.j order by x.created_at desc) from (
      select n.created_at, jsonb_build_object(
               'id', n.id,
               'title', coalesce(nullif(trim(n.headline), ''),
                                 split_part(trim(coalesce(n.article, n.content, '')), E'\n', 1)),
               'sum', left(regexp_replace(trim(case when nullif(trim(n.headline), '') is null
                         then substr(trim(coalesce(n.article, n.content, '')), length(split_part(trim(coalesce(n.article, n.content, '')), E'\n', 1)) + 1)
                         else coalesce(n.article, n.content, '') end), '\s+', ' ', 'g'), 220),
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
         and (n.region_id is null or n.region_id not in (select public.passive_region_ids()))
         and (p_region is null or n.region_id is null or n.region_id = p_region)
         and (p_before is null or n.created_at < p_before)
       order by n.created_at desc
       limit 24) x), '[]'::jsonb);
end;
$function$;

revoke all on function public.public_site(text, uuid, uuid) from public;
revoke all on function public.public_news(text, uuid, timestamp with time zone, uuid) from public;
grant execute on function public.public_site(text, uuid, uuid) to anon, authenticated;
grant execute on function public.public_news(text, uuid, timestamp with time zone, uuid) to anon, authenticated;
