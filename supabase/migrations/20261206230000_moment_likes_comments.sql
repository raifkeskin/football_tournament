-- Önemli anlara beğeni / yorum / paylaşım (gol gibi). Beğeni ve yorum
-- tabloları (goal_likes, goal_comments) zaten match_clips'e bağlı; işlevler
-- artık gol görünümü (match_highlights) yerine ortak tabloyu okur.
-- match_summary: an satırları beğeni / yorum sayısı ve 'beğendim' bilgisiyle.
-- Eski sürümler anlarda düğme göstermez; gollerde davranış aynı.
-- Bu dosyada begin/commit yok: psql -1 -v ON_ERROR_STOP=1 -f ile uygulanır.
-- Geri alma: supabase/rollback/20261206230000_moment_likes_comments_rollback.sql

CREATE OR REPLACE FUNCTION public.goal_like_toggle(p_highlight_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_liked boolean;
  v_count int;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Beğenmek için giriş yapın.';
  end if;
  if not public.week_goals_on() then
    raise exception 'Bu özellik henüz açık değil.';
  end if;
  if not exists (select 1 from public.match_clips
                  where id = p_highlight_id and status = 'approved') then
    raise exception 'Video bulunamadı.';
  end if;
  delete from public.goal_likes where highlight_id = p_highlight_id and user_id = v_uid;
  if found then
    v_liked := false;
  else
    insert into public.goal_likes (highlight_id, user_id) values (p_highlight_id, v_uid);
    v_liked := true;
  end if;
  update public.match_clips
     set like_count = (select count(*) from public.goal_likes where highlight_id = p_highlight_id)
   where id = p_highlight_id
  returning like_count into v_count;
  return jsonb_build_object('liked', v_liked, 'count', v_count);
end;
$function$;

CREATE OR REPLACE FUNCTION public.goal_comment_add(p_highlight_id uuid, p_body text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_body text := btrim(regexp_replace(coalesce(p_body, ''), '\s+\n', E'\n', 'g'));
  v_season uuid;
  v_player uuid;
  v_name text;
  v_team text;
  v_mod text;
  v_status text := 'published';
  v_reason text;
begin
  if v_uid is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'Yorum yazmak için giriş yapın.';
  end if;
  if not public.week_goals_on() then
    raise exception 'Bu özellik henüz açık değil.';
  end if;
  if exists (select 1 from public.news_comment_bans where user_id = v_uid) then
    raise exception 'Yorum yazma izniniz kaldırıldı.';
  end if;
  if char_length(v_body) = 0 then
    raise exception 'Yorum boş olamaz.';
  end if;
  if char_length(v_body) > 500 then
    raise exception 'Yorum en fazla 500 karakter olabilir.';
  end if;
  select m.season_id into v_season
    from public.match_clips h join public.matches m on m.id = h.match_id
   where h.id = p_highlight_id and h.status = 'approved';
  if v_season is null then
    raise exception 'Video bulunamadı.';
  end if;

  v_mod := public.comment_moderate(v_body);
  if v_mod = 'blocked' then
    raise exception 'Bu yorum kurallara uymuyor; küfür ve hakaret içeren yorumlar yayınlanmaz.';
  end if;
  if v_mod like 'pending:%' then
    v_status := 'pending';
    v_reason := substr(v_mod, 9);
  elsif (select count(*) from public.goal_comments
          where user_id = v_uid and created_at > now() - interval '10 minutes') >= 5 then
    v_status := 'pending';
    v_reason := 'Kısa sürede çok yorum';
  end if;

  v_player := public.my_player_id();
  select nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), '')
    into v_name from public.players p where p.id = v_player;
  v_name := coalesce(v_name, public.person_display_name(v_uid));
  if v_player is not null then
    select t.name into v_team
      from public.season_team_players stp join public.teams t on t.id = stp.team_id
     where stp.player_id = v_player and stp.season_id = v_season
       and stp.is_active is not false
     limit 1;
  end if;

  insert into public.goal_comments
    (highlight_id, user_id, author_name, author_team, body, status, flag_reason)
  values (p_highlight_id, v_uid, v_name, v_team, v_body, v_status, v_reason);
  return v_status;
end;
$function$;

CREATE OR REPLACE FUNCTION public.goal_comment_delete(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  delete from public.goal_comments c
   where c.id = p_id
     and (c.user_id = auth.uid() or exists (
       select 1 from public.match_clips h
        where h.id = c.highlight_id and public.owns_match(h.match_id)));
  if not found then
    raise exception 'Yorum silinemedi.';
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.goal_comments_sync_count()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid := coalesce(new.highlight_id, old.highlight_id);
begin
  update public.match_clips
     set comment_count = (select count(*) from public.goal_comments
                           where highlight_id = v_id and status = 'published')
   where id = v_id;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.match_summary(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with m as (
    select x.* from public.matches x where x.id = p_match_id and x.deleted_at is null
  ),
  ev as (
    select e.id, e.team_id, e.minute, e.is_own_goal,
           row_number() over (order by e.minute, coalesce(e.added_minute, 0), e.created_at) as n
      from public.match_events e
     where e.match_id = p_match_id and e.event_type = 'goal'
  ),
  items as (
    select h.id, 'goal' as kind, h.minute, h.added_minute, h.start_sec,
           h.story_url, h.clip_url, coalesce(h.player_id, e.player_id) as pid, h.team_id,
           coalesce(e.is_own_goal, false) as own_goal, coalesce(e.is_penalty, false) as penalty,
           h.like_count as likes, h.comment_count as comments,
           exists (select 1 from public.goal_likes gl
                    where gl.highlight_id = h.id and gl.user_id = auth.uid()) as liked,
           null::text as m_label, null::text as m_color, null::text as m_icon,
           coalesce((select ev.n from ev where ev.id = h.match_event_id),
                    (select max(ev.n) from ev where ev.minute <= coalesce(h.minute, -1)),
                    0) as upto
      from public.match_highlights h
      left join public.match_events e on e.id = h.match_event_id
     where h.match_id = p_match_id and h.kind = 'goal' and h.status = 'approved'
       and (coalesce(h.story_url, '') <> '' or coalesce(h.clip_url, '') <> '')
    union all
    select k.id, 'moment', k.minute, k.added_minute, k.start_sec,
           k.story_url, k.clip_url, k.player_id, k.team_id, false, false,
           k.like_count, k.comment_count,
           exists (select 1 from public.goal_likes gl
                    where gl.highlight_id = k.id and gl.user_id = auth.uid()),
           coalesce(t->>'display', t->>'label', 'Önemli An'), t->>'color', coalesce(t->>'icon', 'star'),
           null
      from public.match_clips k
      left join lateral (
        select t from public.app_settings a, jsonb_array_elements(a.value) t
         where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
           and t->>'key' = k.kind limit 1) ty on true
     where k.match_id = p_match_id and k.kind <> 'goal' and k.status = 'approved'
       and (coalesce(k.story_url, '') <> '' or coalesce(k.clip_url, '') <> '')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'kind', i.kind, 'match_id', m.id, 'week', m.week,
           'story_url', i.story_url, 'clip_url', i.clip_url,
           'minute', i.minute, 'added', i.added_minute,
           'player_id', i.pid,
           'scorer', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           'photo', nullif(btrim(coalesce(p.photo_url, '')), ''),
           'cutout', (select c.cutout_url from public.player_photo_cutouts c
                       where c.photo_url = p.photo_url limit 1),
           'own_goal', i.own_goal, 'penalty', i.penalty,
           'team_id', i.team_id, 'team', st.name, 'team_logo', st.logo_url,
           'team_color', st.first_color, 'team_color2', st.second_color,
           'home_id', m.home_team_id, 'away_id', m.away_team_id,
           'home', th.name, 'away', ta.name, 'home_logo', th.logo_url, 'away_logo', ta.logo_url,
           'hs', m.home_score, 'as', m.away_score,
           'rh', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.home_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'ra', case when i.kind = 'goal' then (select count(*) from ev where ev.n <= i.upto
                  and ((ev.team_id = m.away_team_id) <> coalesce(ev.is_own_goal, false))) end,
           'likes', i.likes, 'comments', i.comments, 'liked', i.liked,
           'moment_label', i.m_label, 'moment_color', i.m_color, 'moment_icon', i.m_icon)
         order by (i.minute is null), i.minute, coalesce(i.added_minute, 0), i.start_sec), '[]'::jsonb)
    from items i
    cross join m
    left join public.players p on p.id = i.pid
    left join public.teams st on st.id = i.team_id
    left join public.teams th on th.id = m.home_team_id
    left join public.teams ta on ta.id = m.away_team_id
$function$;

notify pgrst, 'reload schema';
