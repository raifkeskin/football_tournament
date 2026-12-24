-- Hafta sonuçları haberi kart görseli (2026-12-24): haber kartının oranında
-- ayrı çizilen resim (afiş kartta kırpılıyordu). Yetkili telefon afişle
-- birlikte bir kez çizip kaydeder. Sonuç / hükmen / iptal değişince afiş ve
-- kart resmi boşalır, yeniden çizilir. Eski sürümler yeni sütunu okumaz.

alter table public.news add column if not exists card_image_url text;
grant select (card_image_url) on public.news to anon, authenticated;

create or replace function public.set_week_results_card(p_news uuid, p_url text, p_data jsonb)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_season uuid;
  v_kind text;
  v_data jsonb;
  v_card text;
begin
  select season_id, auto_kind, auto_data, card_image_url
    into v_season, v_kind, v_data, v_card
    from public.news where id = p_news;
  if v_kind is distinct from 'week_results' then
    return false;
  end if;
  if not (public.is_admin() or public.can_manage_season_media(v_season)) then
    raise exception 'yetki yok';
  end if;
  if p_url is null
     or p_url !~ '^https://[a-z0-9.-]+/storage/v1/object/public/media/news/week_results/' then
    return false;
  end if;
  -- Çizilirken sonuç değiştiyse ya da başkası kaydettiyse dokunulmaz.
  if v_data is distinct from p_data or v_card is not null then
    return false;
  end if;
  update public.news set card_image_url = p_url where id = p_news;
  return true;
end;
$function$;
revoke all on function public.set_week_results_card(uuid, text, jsonb) from public, anon;
grant execute on function public.set_week_results_card(uuid, text, jsonb) to authenticated;

-- Maçın haftasındaki özetin kayıtlı resimlerini boşaltır (iç kullanım).
create or replace function public.week_results_news_invalidate(p_season uuid, p_group uuid, p_week integer)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if p_season is null or p_week is null then
    return;
  end if;
  update public.news n
     set image_urls = '{}'::text[], card_image_url = null
   where n.auto_kind = 'week_results'
     and n.season_id = p_season
     and n.week = p_week
     and n.region_id is not distinct from
         (select g.region_id from public.groups g where g.id = p_group)
     and (coalesce(cardinality(n.image_urls), 0) > 0 or n.card_image_url is not null);
end;
$function$;
revoke all on function public.week_results_news_invalidate(uuid, uuid, integer) from public, anon, authenticated;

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

CREATE OR REPLACE FUNCTION public.matches_result_news()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_region uuid;
begin
  if new.status is distinct from old.status
     or new.deleted_at is distinct from old.deleted_at
     or new.week is distinct from old.week
     or new.group_id is distinct from old.group_id
     or (new.status = 'finished'
         and (new.home_score is distinct from old.home_score
              or new.away_score is distinct from old.away_score
              or new.home_team_id is distinct from old.home_team_id
              or new.away_team_id is distinct from old.away_team_id)) then
    -- Haber hatası maç kaydını asla engellemez.
    begin
      perform public.refresh_result_news(new.id);
      -- Hafta/grup değiştiyse eski haftanın özeti de yenilenir.
      if old.week is distinct from new.week or old.group_id is distinct from new.group_id then
        select region_id into v_old_region from public.groups where id = old.group_id;
        perform public.refresh_week_results_news(old.season_id, v_old_region, old.week);
      end if;
    exception when others then
      raise warning 'result news: %', sqlerrm;
    end;
  end if;
  -- Hükmen / yarıda kalma kararı, iptal-erteleme durumu ya da iptal maçın
  -- skoru değişti: hafta özetinin kayıtlı afiş ve kart resmi yeniden çizilir
  -- (özet verisi yalnız biten maçları taşır, bu değişiklikleri görmez).
  if new.abandon_decision is distinct from old.abandon_decision
     or new.abandon_goals_valid is distinct from old.abandon_goals_valid
     or new.abandoned_minute is distinct from old.abandoned_minute
     or (new.status is distinct from old.status
         and (new.status in ('postponed', 'cancelled')
              or old.status in ('postponed', 'cancelled')))
     or (new.status = 'cancelled'
         and (new.home_score is distinct from old.home_score
              or new.away_score is distinct from old.away_score)) then
    begin
      perform public.week_results_news_invalidate(new.season_id, new.group_id, new.week);
    exception when others then
      raise warning 'week poster reset: %', sqlerrm;
    end;
  end if;
  return null;
end;
$function$;
