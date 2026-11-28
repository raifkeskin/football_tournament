-- Günün maçları toplu ön haberi: spor editörü yazar (news-editor, üç üslup
-- sırayla); akışta tek maç haberlerinin üstünde durur.
-- Geri dönüş: 20261128180000_day_preview_editor_rollback.sql (önceki tanımlar).

CREATE OR REPLACE FUNCTION public.refresh_day_preview_news(p_season_id uuid, p_region_id uuid, p_date date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_enabled boolean;
  v_items jsonb;
  v_pending int;
  v_due timestamptz;
  v_last timestamptz;
  v_week int;
  v_data jsonb;
  v_content text;
  v_id uuid;
  v_published boolean;
begin
  if p_season_id is null or p_date is null then
    return;
  end if;
  select l.auto_preview_news into v_enabled
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = p_season_id;

  with dm as (
    select m.* from public.matches m
    left join public.groups g on g.id = m.group_id
    where m.season_id = p_season_id and m.match_date = p_date
      and m.deleted_at is null
      and m.status not in ('postponed', 'cancelled')
      and m.home_team_id is not null and m.away_team_id is not null
      and g.region_id is not distinct from p_region_id
  )
  select jsonb_agg(jsonb_build_object(
           'match_id', id, 'time', match_time, 'status', status,
           'home', (select jsonb_build_object('id', t.id, 'name', t.name,
                      'short', t.short_name, 'logo', t.logo_url, 'color', t.first_color)
                    from public.teams t where t.id = home_team_id),
           'away', (select jsonb_build_object('id', t.id, 'name', t.name,
                      'short', t.short_name, 'logo', t.logo_url, 'color', t.first_color)
                    from public.teams t where t.id = away_team_id),
           'pitch', (select p.name from public.pitches p where p.id = pitch_id))
           order by public.match_kickoff_ts(match_date, match_time), created_at),
         count(*) filter (where status in ('notStarted', 'live', 'halftime')),
         min(public.match_preview_due_at(match_date, match_time)),
         max(public.match_kickoff_ts(match_date, match_time)),
         min(week)
    into v_items, v_pending, v_due, v_last, v_week
    from dm;

  select id, is_published into v_id, v_published
    from public.news
   where auto_kind = 'day_preview' and season_id = p_season_id
     and region_id is not distinct from p_region_id
     and auto_data->>'date' = p_date::text;

  if coalesce(jsonb_array_length(v_items), 0) < 2 or coalesce(v_pending, 0) = 0
     or now() < v_due or now() > v_last + interval '6 hours' then
    if v_id is not null and v_published then
      update public.news set is_published = false, auto_hidden = true
       where id = v_id;
    end if;
    return;
  end if;

  v_data := jsonb_build_object('date', p_date::text, 'week', v_week, 'matches', v_items);
  v_content := 'Bugünün Maçları' || E'\n\n' ||
    (select string_agg(concat_ws(' · ', nullif(x->>'time', ''),
                         (x->'home'->>'name') || ' – ' || (x->'away'->>'name'),
                         nullif(x->>'pitch', '')), E'\n' order by o)
       from jsonb_array_elements(v_items) with ordinality as a(x, o));

  if v_id is null then
    if not coalesce(v_enabled, true) then
      return;
    end if;
    -- Tek maç haberleriyle aynı anda oluşur; akışta onların üstünde dursun
    -- diye bir saniye sonrası yazılır.
    insert into public.news (season_id, region_id, content, is_published,
                             auto_kind, week, auto_data, created_at)
    values (p_season_id, p_region_id, v_content, true, 'day_preview', v_week, v_data,
            now() + interval '1 second');
  else
    update public.news
       set content = v_content,
           auto_data = v_data,
           week = v_week,
           is_published = case when auto_hidden then true else is_published end,
           auto_hidden = false
     where id = v_id
       and (auto_data is distinct from v_data or auto_hidden);
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.news_editor_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_mode text;
  v_secret text;
begin
  -- Günün maçları (day_preview) maçsızdır; diğerleri maça bağlı.
  if new.auto_kind = 'day_preview' then
    null;
  elsif new.match_id is null or new.auto_kind not in ('match_result', 'match_preview') then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.auto_data is not distinct from old.auto_data then
    return new;
  end if;
  -- Maç sonrası: 7 saat dolmadan çağrılmaz (zamanlayıcı yapar).
  if new.auto_kind = 'match_result' and new.created_at > now() - interval '7 hours' then
    return new;
  end if;
  select value into v_mode from public.app_private_settings
   where key = case new.auto_kind when 'match_result' then 'ai_news_post_mode'
                                  else 'ai_news_pre_mode' end;
  if coalesce(v_mode, 'off') not in ('flash', 'pro') then
    return new;
  end if;
  select value into v_secret from public.app_private_settings where key = 'push_secret';
  if coalesce(v_secret, '') = '' then
    return new;
  end if;
  perform net.http_post(
    url := 'https://qxdjebzszikeslobrozf.supabase.co/functions/v1/news-editor',
    body := jsonb_build_object('news_id', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret)
  );
  return new;
exception when others then
  raise warning 'news_editor_notify: %', sqlerrm;
  return new;
end $function$;

-- Bugünün haberi: tek maç haberlerinin üstüne.
update public.news set created_at = created_at + interval '1 second'
 where auto_kind = 'day_preview' and auto_data->>'date' = '2026-11-28';
