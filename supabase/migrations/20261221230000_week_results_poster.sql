-- Hafta sonuçları haberi: afiş bir kez çizilip resim olarak saklanır.
-- Yetkili telefonu afişi çizer, media/news/week_results/ altına yükler ve
-- set_week_results_poster ile habere bağlar (image_urls). Sonuçlar değişince
-- refresh_week_results_news resmi boşaltır; sonraki yetkili açılışında yeniden
-- çizilir. Eski sürümler hafta özetini çizmeye devam eder (resme bakmaz).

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
           auto_data = jsonb_build_object('week', p_week, 'matches', v_items),
           is_published = case when auto_hidden then true else is_published end,
           auto_hidden = false
     where id = v_id;
  end if;
end;
$function$;

create or replace function public.set_week_results_poster(
  p_news uuid, p_urls text[], p_data jsonb)
returns boolean
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_season uuid;
  v_kind text;
  v_data jsonb;
  v_imgs text[];
  u text;
begin
  select season_id, auto_kind, auto_data, image_urls
    into v_season, v_kind, v_data, v_imgs
    from public.news where id = p_news;
  if v_kind is distinct from 'week_results' then
    return false;
  end if;
  if not (public.is_admin() or public.can_manage_season_media(v_season)) then
    raise exception 'yetki yok';
  end if;
  if coalesce(cardinality(p_urls), 0) = 0 or cardinality(p_urls) > 5 then
    return false;
  end if;
  foreach u in array p_urls loop
    if u !~ '^https://[a-z0-9.-]+/storage/v1/object/public/media/news/week_results/' then
      return false;
    end if;
  end loop;
  -- Afiş çizilirken sonuç değiştiyse ya da başkası kaydettiyse dokunulmaz.
  if v_data is distinct from p_data or coalesce(cardinality(v_imgs), 0) > 0 then
    return false;
  end if;
  update public.news set image_urls = p_urls where id = p_news;
  return true;
end;
$$;

revoke all on function public.set_week_results_poster(uuid, text[], jsonb) from public, anon;
grant execute on function public.set_week_results_poster(uuid, text[], jsonb) to authenticated;
