-- Play-Off haberleri (2027-01-02 kullanıcı onayı):
--  * match_result_data: eleme maçında 'cup', 'cup_round' ve penaltı skoru
--    ('hp', 'ap'); lig maçında kart verisi değişmez.
--  * result_text: penaltıyla biten maçta "(pen. 4-3)".
--  * refresh_week_results_news: Play-Off maçları "N. Hafta Sonuçları"
--    özetine girmez.
-- Geri alma: supabase/manual/rollback_20270102190000_playoff_news.sql

CREATE OR REPLACE FUNCTION public.match_result_data(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with m as (
    select mm.*,
           2 * coalesce(se.match_period_duration, 30) as full_time
    from public.matches mm
    left join public.seasons se on se.id = mm.season_id
    where mm.id = p_match_id
  ),
  g as (
    -- Kendi kalesine gol rakip tarafa yazılır (team_id oyuncunun takımı).
    select
      case when e.is_own_goal
           then case when e.team_id = m.home_team_id then 'away' else 'home' end
           else case when e.team_id = m.home_team_id then 'home' else 'away' end
      end as side,
      coalesce(
        nullif(trim(concat_ws(' ', p.name, p.surname)), ''),
        nullif(trim(e.event_name), ''),
        'Gol'
      ) as name,
      e.player_id,
      coalesce(e.is_own_goal, false) as og,
      coalesce(e.is_penalty, false) as pen,
      e.minute,
      e.added_minute,
      case when e.added_minute is null and e.minute > m.full_time
           then public.minute_label(m.full_time, e.minute - m.full_time)
           else public.minute_label(e.minute, e.added_minute)
      end as label,
      e.created_at
    from public.match_events e
    cross join m
    left join public.players p on p.id = e.player_id
    where e.match_id = p_match_id and e.event_type = 'goal'
  ),
  s as (
    select side, name, og,
           count(*)::int as n,
           count(*) filter (where pen)::int as pen,
           coalesce(jsonb_agg(minute order by minute, added_minute nulls first)
                    filter (where minute is not null), '[]'::jsonb) as minutes,
           coalesce(jsonb_agg(label order by minute, added_minute nulls first)
                    filter (where minute is not null), '[]'::jsonb) as labels,
           min(coalesce(minute, 999)) as first_min,
           min(created_at) as first_at
    from g
    group by side, name, og, player_id
  ),
  t as (
    select id, name, short_name, logo_url, first_color from public.teams
  )
  select jsonb_build_object(
    'match_id', m.id,
    'week', m.week,
    'date', m.match_date,
    'home', jsonb_build_object('id', m.home_team_id, 'name', th.name,
                               'short', th.short_name, 'logo', th.logo_url, 'color', th.first_color),
    'away', jsonb_build_object('id', m.away_team_id, 'name', ta.name,
                               'short', ta.short_name, 'logo', ta.logo_url, 'color', ta.first_color),
    'hs', coalesce(m.home_score, 0),
    'as', coalesce(m.away_score, 0),
    'scorers', jsonb_build_object(
      'home', coalesce((select jsonb_agg(jsonb_build_object(
                  'name', name, 'n', n, 'pen', pen, 'og', og, 'minutes', minutes,
                  'labels', labels)
                  order by first_min, first_at)
                from s where side = 'home'), '[]'::jsonb),
      'away', coalesce((select jsonb_agg(jsonb_build_object(
                  'name', name, 'n', n, 'pen', pen, 'og', og, 'minutes', minutes,
                  'labels', labels)
                  order by first_min, first_at)
                from s where side = 'away'), '[]'::jsonb)
    )
  )
  -- Eleme (Play-Off) maçı: kupa ve tur adı, penaltıyla bittiyse penaltı skoru.
  -- Lig maçında anahtar eklenmez (kart verisi aynı kalır).
  || case when nullif(m.cup_round, '') is not null then jsonb_build_object(
       'cup', concat_ws(' · ', nullif(m.cup_name, ''), m.cup_round),
       'cup_round', m.cup_round) else '{}'::jsonb end
  || case when m.home_pens is not null and m.away_pens is not null
          then jsonb_build_object('hp', m.home_pens, 'ap', m.away_pens)
          else '{}'::jsonb end
  from m
  left join t th on th.id = m.home_team_id
  left join t ta on ta.id = m.away_team_id
$function$;

CREATE OR REPLACE FUNCTION public.result_text(p jsonb)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select concat_ws(E'\n',
    (p->'home'->>'name') || ' ' || (p->>'hs') || '-' || (p->>'as') || ' '
      || (p->'away'->>'name')
      || case when p ? 'hp' then ' (pen. ' || (p->>'hp') || '-' || (p->>'ap') || ')' else '' end,
    case when jsonb_array_length(p->'scorers'->'home') + jsonb_array_length(p->'scorers'->'away') > 0
         then 'Goller: ' || concat_ws(' · ',
                coalesce(public.result_scorers_text(p->'scorers'->'home'), '-'),
                coalesce(public.result_scorers_text(p->'scorers'->'away'), '-'))
    end)
$function$;

CREATE OR REPLACE FUNCTION public.refresh_week_results_news(p_season_id uuid, p_region_id uuid, p_week integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_enabled boolean;
  v_pending int;
  v_items jsonb;
  v_content text;
  v_id uuid;
  v_hidden boolean;
  v_published boolean;
begin
  if p_season_id is null or p_week is null then
    return;
  end if;
  select l.auto_result_news into v_enabled
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;

  -- Bekleyen maç: başlamamış / oynanıyor / devre arası. Ertelenen ve iptal
  -- edilen maçlar özeti bekletmez (ertelenen sonradan biterse özete eklenir).
  with wm as (
    select m.* from public.matches m
    left join public.groups g on g.id = m.group_id
    where m.season_id = p_season_id and m.week = p_week
      and m.deleted_at is null
      and m.playoff_bracket_id is null  -- Play-Off maçı hafta özetine girmez
      and g.region_id is not distinct from p_region_id
  )
  select count(*) filter (where status in ('notStarted', 'live', 'halftime')),
         jsonb_agg(public.match_result_data(id)
                   order by match_date nulls last, match_time nulls last, created_at)
           filter (where status = 'finished')
    into v_pending, v_items
    from wm;

  select id, auto_hidden, is_published into v_id, v_hidden, v_published
    from public.news
   where auto_kind = 'week_results' and season_id = p_season_id
     and region_id is not distinct from p_region_id and week = p_week;

  -- Tek maçlık haftada özet açılmaz (maç kartıyla aynı olurdu).
  if coalesce(v_pending, 0) > 0 or coalesce(jsonb_array_length(v_items), 0) < 2 then
    -- Hafta yeniden açıldı (ör. maç geri alındı): özet gizlenir.
    if v_id is not null and v_published then
      update public.news set is_published = false, auto_hidden = true
       where id = v_id;
    end if;
    return;
  end if;

  v_content := p_week || '. Hafta Sonuçları' || E'\n\n' ||
    (select string_agg(public.result_text(x), E'\n\n' order by o)
       from jsonb_array_elements(v_items) with ordinality as a(x, o));

  if v_id is null then
    if not coalesce(v_enabled, true) then
      return;
    end if;
    insert into public.news (season_id, region_id, content, is_published,
                             auto_kind, week, auto_data)
    values (p_season_id, p_region_id, v_content, true, 'week_results', p_week,
            jsonb_build_object('week', p_week, 'matches', v_items));
  else
    update public.news
       set content = v_content,
           -- Sonuç değiştiyse kayıtlı afiş resmi geçersiz: yeniden çizilir.
           image_urls = case
             when auto_data is distinct from jsonb_build_object('week', p_week, 'matches', v_items)
             then '{}'::text[] else image_urls end,
           card_image_url = case
             when auto_data is distinct from jsonb_build_object('week', p_week, 'matches', v_items)
             then null else card_image_url end,
           auto_data = jsonb_build_object('week', p_week, 'matches', v_items),
           is_published = case when auto_hidden then true else is_published end,
           auto_hidden = false
     where id = v_id;
  end if;
end;
$function$;
