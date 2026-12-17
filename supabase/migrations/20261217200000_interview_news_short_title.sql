-- Röportaj haberlerinin başlığı kısa: yalnız takım adları ("Kardeşler
-- Matbaa – Kuzeyin Aslanları"); "Master / Masterler / Masterlar" eki atılır
-- (uygulamadaki shortTeamName ile aynı kural; ad yalnız bu kelimeyse kalır). Maç öncesi /
-- sonrası bilgisi metnin ikinci satırında ve kartın üst etiketinde.
begin;

create or replace function public._short_team_name(p_name text)
returns text
language sql
immutable
set search_path to ''
as $$
  select coalesce(
    nullif(trim(regexp_replace(
      regexp_replace(p_name,
        '(^|[^[:alpha:]])master(ları|leri|lar|ler)?(?=$|[^[:alpha:]])',
        '\1', 'gi'),
      '\s+', ' ', 'g')), ''),
    trim(p_name))
$$;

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
         at.id as away_id, at.name as away, at.logo_url as away_logo,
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
              'videos', v_list),
            true)
    returning id into v_news;
  else
    update public.news set
      content = v_text,
      headline = v_title,
      link_url = v_first,
      auto_data = coalesce(auto_data, '{}'::jsonb)
                  || jsonb_build_object('videos', v_list, 'logo', m.league_logo)
     where id = v_news;
  end if;
  update public.videos set news_id = v_news
   where match_id = p_match and kind = p_kind
     and news_id is distinct from v_news;
end;
$function$;

-- Mevcut röportaj haberleri.
update public.news n set
  headline = format('%s – %s', public._short_team_name(n.auto_data ->> 'home'),
                    public._short_team_name(n.auto_data ->> 'away')),
  content = format('%s – %s', public._short_team_name(n.auto_data ->> 'home'),
                   public._short_team_name(n.auto_data ->> 'away'))
            || E'\n' || case n.auto_data ->> 'kind'
                           when 'pre' then 'Maç öncesi'
                           when 'live' then 'Maç anı'
                           else 'Maç sonrası' end || ' röportajları'
where n.auto_kind = 'interviews'
  and n.auto_data ? 'home' and n.auto_data ? 'away';

commit;
