-- Habere tepki bildirimi: yorumlar gibi tepkiler de haber başına toplanıp
-- her 5 dakikada (publish_due_news → news_comment_digest) haber yetkililerine
-- (news_staff_ids; news_staff_tools_all = false iken yalnız admin) tek
-- bildirim olarak gider. Tepkiyi veren hariç; sessiz saatte bekler.
-- Eski tepkiler bildirilmiş sayılır (yalnız son 3 saatteki bekler).

alter table public.news_reactions
  add column if not exists notified_at timestamptz;

update public.news_reactions
   set notified_at = now()
 where notified_at is null
   and created_at < now() - interval '3 hours';

create index if not exists news_reactions_unnotified_idx
  on public.news_reactions (news_id) where notified_at is null;

create or replace function public.news_comment_digest()
 returns integer
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  r record;
  v_ids uuid[];
  v_name text;
  v_league uuid;
  v_title text;
  v_body text;
  v_sent int := 0;
begin
  -- Yorumlar.
  for r in
    select c.news_id,
           count(*) as n,
           array_agg(distinct c.user_id) as writers,
           (array_agg(c.author_name || ': ' || left(c.body, 80)
                      order by c.created_at desc))[1] as last_line,
           string_agg(distinct split_part(c.author_name, ' ', 1), ', ') as names
      from public.news_comments c
     where c.notified_at is null and c.status = 'published'
     group by c.news_id
  loop
    update public.news_comments set notified_at = now()
     where news_id = r.news_id and notified_at is null and status = 'published';

    select s.league_id, l.name,
           coalesce(nullif(btrim(n.headline), ''),
                    split_part(coalesce(n.content, ''), E'\n', 1))
      into v_league, v_name, v_title
      from public.news n
      left join public.seasons s on s.id = n.season_id
      left join public.leagues l on l.id = s.league_id
     where n.id = r.news_id;
    if v_league is not null and public.league_push_muted(v_league) then
      continue;
    end if;

    select array_agg(u) into v_ids
      from unnest(coalesce(public.news_staff_ids(r.news_id), '{}')) u
     where not (u = any(r.writers));
    if v_ids is null or cardinality(v_ids) = 0 then
      continue;
    end if;

    v_body := case when r.n = 1
      then r.last_line
      else r.n || ' yeni yorum · ' || r.names end;
    perform public.push_send(
      v_ids,
      coalesce(v_name, 'Turnuva') || ' · Habere yorum: '
        || left(coalesce(v_title, ''), 60),
      v_body,
      '/',
      'news-' || r.news_id
    );
    v_sent := v_sent + 1;
  end loop;

  -- Tepkiler.
  for r in
    select x.news_id,
           count(*) as n,
           array_agg(x.user_id) as writers,
           (array_agg(x.who order by x.created_at desc))[1] as last_who,
           string_agg(distinct split_part(x.who, ' ', 1), ', ') as names
      from (
        select nr.news_id, nr.user_id, nr.created_at,
               coalesce(nullif(btrim(public.person_display_name(nr.user_id)), ''),
                        'Bir kullanıcı') as who
          from public.news_reactions nr
         where nr.notified_at is null
      ) x
     group by x.news_id
  loop
    update public.news_reactions set notified_at = now()
     where news_id = r.news_id and notified_at is null;

    select s.league_id, l.name,
           coalesce(nullif(btrim(n.headline), ''),
                    split_part(coalesce(n.content, ''), E'\n', 1))
      into v_league, v_name, v_title
      from public.news n
      left join public.seasons s on s.id = n.season_id
      left join public.leagues l on l.id = s.league_id
     where n.id = r.news_id;
    if v_league is not null and public.league_push_muted(v_league) then
      continue;
    end if;

    select array_agg(u) into v_ids
      from unnest(coalesce(public.news_staff_ids(r.news_id), '{}')) u
     where not (u = any(r.writers));
    if v_ids is null or cardinality(v_ids) = 0 then
      continue;
    end if;

    v_body := case when r.n = 1
      then r.last_who || ' tepki verdi'
      else r.n || ' yeni tepki · ' || r.names end;
    perform public.push_send(
      v_ids,
      coalesce(v_name, 'Turnuva') || ' · Habere tepki: '
        || left(coalesce(v_title, ''), 60),
      v_body,
      '/',
      'newsreact-' || r.news_id
    );
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end;
$function$;
