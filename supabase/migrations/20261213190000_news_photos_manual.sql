-- Otomatik haberde fotoğraflar elle seçildiyse (photos_manual) maç
-- güncellemesi ve takım fotoğrafı eklenmesi onları değiştirmez.
begin;
alter table public.news add column if not exists photos_manual boolean not null default false;

CREATE OR REPLACE FUNCTION public.refresh_result_news(p_match_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m record;
  v_region uuid;
  v_enabled boolean;
  v_data jsonb;
  v_id uuid;
  v_published boolean;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or m.season_id is null then
    return;
  end if;
  select g.region_id into v_region from public.groups g where g.id = m.group_id;
  select l.auto_result_news into v_enabled
    from public.seasons s join public.leagues l on l.id = s.league_id
   where s.id = m.season_id;

  select id, is_published into v_id, v_published
    from public.news
   where auto_kind = 'match_result' and match_id = p_match_id;

  if m.status = 'finished' and m.deleted_at is null then
    v_data := public.match_result_data(p_match_id);
    if v_id is null then
      if coalesce(v_enabled, true) then
        insert into public.news (season_id, region_id, content, is_published,
                                 auto_kind, match_id, week, auto_data,
                                 image_urls)
        values (m.season_id, v_region, public.result_text(v_data), true,
                'match_result', p_match_id, m.week, v_data,
                public.result_news_photos(p_match_id));
      end if;
    else
      update public.news
         set content = public.result_text(v_data),
             auto_data = v_data,
             image_urls = case when photos_manual then image_urls
                               else public.result_news_photos(p_match_id) end,
             week = m.week,
             region_id = v_region,
             is_published = case when auto_hidden then true else is_published end,
             auto_hidden = false
       where id = v_id;
    end if;
  elsif v_id is not null and v_published then
    update public.news set is_published = false, auto_hidden = true
     where id = v_id;
  end if;

  perform public.refresh_week_results_news(m.season_id, v_region, m.week);
end;
$function$;

CREATE OR REPLACE FUNCTION public.match_media_result_news()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_match uuid := coalesce(new.match_id, old.match_id);
begin
  if coalesce(new.media_type, old.media_type) = 'Takım Fotosu' then
    begin
      update public.news
         set image_urls = public.result_news_photos(v_match)
       where auto_kind = 'match_result' and match_id = v_match
         and not photos_manual;
    exception when others then
      raise warning 'match_media_result_news: %', sqlerrm;
    end;
  end if;
  return null;
end;
$function$;
commit;

-- Yetkili düzenlemede işaretler (news sütun yetkileri tek tek verilir).
grant update (photos_manual) on public.news to authenticated;
