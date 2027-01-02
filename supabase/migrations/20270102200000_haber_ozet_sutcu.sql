-- 2027-01-02: (1) maç sonu haberi gol/an onayları bitip özet onaylanınca
-- yazılır (videolu maçta; en geç 24 sa, videosuzda 7 sa eskisi gibi);
-- (2) önemli anda şutu çeken oyuncu (kurtarışta an kaleciye yazılır, şutçu
-- ayrı). Ek niteliktedir; eski sürümler yeni alanı okumaz.
-- Geri alma: supabase/manual/rollback_20270102200000_haber_ozet_sutcu.sql

alter table public.match_clips
  add column if not exists shooter_id uuid references public.players(id) on delete set null;
comment on column public.match_clips.shooter_id is
  'Önemli anda (kurtarış) şutu çeken oyuncu; player_id kaleci.';

create or replace view public.key_moments with (security_invoker = true) as
  select id, match_id, kind AS moment_type, team_id, player_id, minute, added_minute, video_id,
    start_sec, end_sec, description, confidence, status, source, reviewed_by, reviewed_at,
    clip_url, story_url, created_at, clip_tries, clip_error, ai_score, review_label,
    reject_reason, review_note,
    shooter_id
    from public.match_clips
   where kind <> 'goal'::text
  with local check option;

create or replace function public.news_result_ready(p_match_id uuid, p_created timestamptz)
returns boolean
language sql
stable
set search_path to ''
as $$
  select p_created <= now() - interval '7 hours'
     and (p_created <= now() - interval '24 hours'
          or exists (select 1 from public.match_summaries s
                      where s.match_id = p_match_id and s.status = 'approved')
          -- Videosu olmayan maç (bağlı yayın, tarama, kesit yok): 7 sa.
          or not (exists (select 1 from public.youtube_video_links l where l.match_id = p_match_id)
                  or exists (select 1 from public.match_highlight_jobs j where j.match_id = p_match_id)
                  or exists (select 1 from public.match_clips c where c.match_id = p_match_id)))
$$;

CREATE OR REPLACE FUNCTION public.news_editor_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_mode text;
  v_secret text;
  r record;
begin
  select value into v_mode from public.app_private_settings where key = 'ai_news_post_mode';
  if coalesce(v_mode, 'off') not in ('flash', 'pro') then
    return;
  end if;
  select value into v_secret from public.app_private_settings where key = 'push_secret';
  if coalesce(v_secret, '') = '' then
    return;
  end if;
  for r in
    select n.id
      from public.news n
      join public.matches m on m.id = n.match_id
     where n.auto_kind = 'match_result'
       and n.editor_meta is null
       and not n.auto_hidden
       and m.status = 'finished' and m.deleted_at is null
       and public.news_result_ready(n.match_id, n.created_at)
       and n.created_at >= now() - interval '3 days'
     order by n.created_at
     limit 8
  loop
    perform net.http_post(
      url := 'https://qxdjebzszikeslobrozf.supabase.co/functions/v1/news-editor',
      body := jsonb_build_object('news_id', r.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret)
    );
  end loop;
exception when others then
  raise warning 'news_editor_tick: %', sqlerrm;
end $function$;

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
  -- Videolu maçta özet onayını (gol + an onayları) bekler, en geç 24 sa.
  if new.auto_kind = 'match_result'
     and not public.news_result_ready(new.match_id, new.created_at) then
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

CREATE OR REPLACE FUNCTION public.key_moments_json(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with types as (
    select t from public.app_settings a, jsonb_array_elements(a.value) t
     where a.key = 'moment_types' and jsonb_typeof(a.value) = 'array'
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', k.id, 'match_id', k.match_id, 'type', k.moment_type,
           'type_label', coalesce(ty.t->>'display', ty.t->>'label', 'Önemli An'),
           'type_detail', coalesce(ty.t->>'label', 'Önemli An'),
           'type_icon', coalesce(ty.t->>'icon', 'star'),
           'type_color', ty.t->>'color',
           'team_id', k.team_id, 'team_name', tm.name, 'player_id', k.player_id,
           'player_name', nullif(btrim(coalesce(p.name, '') || ' ' || coalesce(p.surname, '')), ''),
           -- 2027-01-02: kurtarışta şutu çeken (rakip) oyuncu.
           'shooter_id', k.shooter_id,
           'shooter_name', nullif(btrim(coalesce(sp.name, '') || ' ' || coalesce(sp.surname, '')), ''),
           'shooter_jersey', (select r.jersey_number from public.match_rosters r
                               where r.match_id = k.match_id and r.player_id = k.shooter_id limit 1),
           'jersey', coalesce(
              (select r.jersey_number from public.match_rosters r
                where r.match_id = k.match_id and r.player_id = k.player_id limit 1),
              (select stp.jersey_number from public.season_team_players stp
                 join public.matches m on m.id = k.match_id
                where stp.season_id = m.season_id and stp.player_id = k.player_id
                  and stp.team_id = k.team_id limit 1)),
           'minute', k.minute, 'added_minute', k.added_minute,
           'video_id', k.video_id, 'start_sec', k.start_sec, 'end_sec', k.end_sec,
           'description', k.description, 'confidence', k.confidence,
           'status', k.status, 'source', k.source,
           'clip_url', k.clip_url, 'story_url', k.story_url,
           -- Not 44: kartta "MP4 hazırlanamadı" (üretici 3 denemede bırakır).
           'clip_failed', (k.clip_url is null and k.clip_tries >= 3),
           -- 2026-12-20: düzenleme sonrası yeniden hazırlanıyor.
           'regenerating', (coalesce(k.clip_error, '') like 'yeniden%' and k.clip_tries < 3),
           'approve_after_clip', coalesce(mc.approve_after_clip, false),
           -- 2026-12-26: onay ekranı (puan yüzdesi, Belirsiz)
           'ai_score', k.ai_score, 'review_label', k.review_label,
           'reviewed_at', k.reviewed_at, 'created_at', k.created_at)
         order by coalesce(k.minute, 999), coalesce(k.added_minute, 0), k.start_sec), '[]'::jsonb)
    from public.key_moments k
    left join public.match_clips mc on mc.id = k.id
    left join types ty on ty.t->>'key' = k.moment_type
    left join public.players p on p.id = k.player_id
    left join public.players sp on sp.id = k.shooter_id
    left join public.teams tm on tm.id = k.team_id
   where k.match_id = p_match_id and k.status <> 'rejected'
$function$;
