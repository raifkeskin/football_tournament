-- Röportaj haberi görseli: oyuncu dekupesi (foto izni varsa) ve maçtaki takımı
-- videolarda; takım renkleri haber verisinde. Eski sürümler ek alanları yok sayar.

begin;

CREATE OR REPLACE FUNCTION public._video_json(p_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
           'id', v.id, 'url', v.url, 'code', v.code, 'title', v.title,
           'cover', v.cover_url,
           'team_id', v.team_id, 'team', t.name, 'team_logo', t.logo_url,
           'players', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id', p.id,
                      'name', trim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')),
                      'photo', case when public.player_photos_public(p.id) then p.photo_url end,
                      'cutout', case when public.player_photos_public(p.id) then
                        (select c.cutout_url from public.player_photo_cutouts c
                          where c.photo_url = p.photo_url limit 1) end,
                      'team_id', (select s.team_id
                                    from public.matches mt
                                    join public.season_team_players s
                                      on s.season_id = mt.season_id and s.player_id = p.id
                                   where mt.id = v.match_id
                                     and s.team_id in (mt.home_team_id, mt.away_team_id)
                                   limit 1))
                    order by vp.created_at)
               from public.video_players vp
               join public.players p on p.id = vp.player_id
              where vp.video_id = v.id), '[]'::jsonb))
    from public.videos v
    left join public.teams t on t.id = v.team_id
   where v.id = p_id
$function$;

CREATE OR REPLACE FUNCTION public._interview_news_sync(p_match uuid, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m record;
  v_list jsonb;
  v_first text;
  v_news uuid;
  v_label text := case p_kind when 'pre' then 'maç öncesi'
                              when 'live' then 'maç anı'
                              else 'maç sonrası' end;
  v_text text;
  v_title text;
begin
  select mt.id, mt.season_id, mt.week,
         ht.id as home_id, ht.name as home, ht.logo_url as home_logo,
         ht.first_color as home_color, ht.second_color as home_color2,
         at.id as away_id, at.name as away, at.logo_url as away_logo,
         at.first_color as away_color, at.second_color as away_color2,
         l.logo_url as league_logo
    into m
    from public.matches mt
    join public.teams ht on ht.id = mt.home_team_id
    join public.teams at on at.id = mt.away_team_id
    left join public.seasons s on s.id = mt.season_id
    left join public.leagues l on l.id = s.league_id
   where mt.id = p_match;
  if m.id is null then return; end if;

  select jsonb_agg(public._video_json(v.id) order by v.created_at),
         (array_agg(v.url order by v.created_at))[1]
    into v_list, v_first
    from public.videos v
   where v.match_id = p_match and v.kind = p_kind;

  select id into v_news from public.news
   where auto_kind = 'interviews' and match_id = p_match
     and auto_data ->> 'kind' = p_kind
   limit 1;

  if v_list is null then
    if v_news is not null then
      delete from public.news where id = v_news;
    end if;
    return;
  end if;

  -- Başlık yalnız takım adları ("Master" eki atılır); maç
  -- öncesi / sonrası bilgisi ikinci satırda ve kartın üst etiketinde.
  v_title := format('%s – %s', public._short_team_name(m.home),
                    public._short_team_name(m.away));
  v_text := v_title || E'\n' || upper(left(v_label, 1)) || substr(v_label, 2) || ' röportajları';
  if v_news is null then
    insert into public.news (season_id, week, match_id, auto_kind, content,
                             headline, link_url, auto_data, is_published)
    values (m.season_id, m.week, p_match, 'interviews', v_text, v_title,
            v_first,
            jsonb_build_object(
              'kind', p_kind, 'home', m.home, 'away', m.away,
              'home_id', m.home_id, 'away_id', m.away_id,
              'home_logo', m.home_logo, 'away_logo', m.away_logo,
              'logo', m.league_logo,
              'home_color', m.home_color, 'home_color2', m.home_color2,
              'away_color', m.away_color, 'away_color2', m.away_color2,
              'videos', v_list),
            true)
    returning id into v_news;
  else
    update public.news set
      content = v_text,
      headline = v_title,
      link_url = v_first,
      auto_data = coalesce(auto_data, '{}'::jsonb)
                  || jsonb_build_object('videos', v_list, 'logo', m.league_logo,
                                        'home_id', m.home_id, 'away_id', m.away_id,
                                        'home_logo', m.home_logo, 'away_logo', m.away_logo,
                                        'home_color', m.home_color, 'home_color2', m.home_color2,
                                        'away_color', m.away_color, 'away_color2', m.away_color2)
     where id = v_news;
  end if;
  update public.videos set news_id = v_news
   where match_id = p_match and kind = p_kind
     and news_id is distinct from v_news;
end;
$function$;

-- Mevcut röportaj haberleri yeni alanlarla (dekupe, oyuncunun takımı, takım renkleri).
select public._interview_news_sync(n.match_id, n.auto_data ->> 'kind')
  from public.news n
 where n.auto_kind = 'interviews' and n.match_id is not null
   and n.auto_data ? 'kind';

commit;
