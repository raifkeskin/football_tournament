-- Gol kesiti otomatik taraması: biten canlı yayın kaydı YouTube'da Gemini'ye
-- birkaç saat sonra açılıyor (ilk saatlerde 403 "caller does not have
-- permission"). İlk deneme maç bitince 6 saat sonra, sonra saatte bir,
-- 48 saate / 48 denemeye kadar. Elle başlatılıp hata alan tarama da otomatik
-- tekrarı artık durdurmaz. Denemeler tükenince Telegram bildirimi aynı.

CREATE OR REPLACE FUNCTION public.highlights_auto_eligible(p_match_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
      from public.matches m
      join public.seasons s on s.id = m.season_id
     where m.id = p_match_id
       and m.status = 'finished'
       and m.deleted_at is null
       and m.updated_at > now() - interval '48 hours'
       and s.ai_clips_enabled is not false
       and not public.is_demo_league(m.league_id)
       and coalesce(m.home_score, 0) + coalesce(m.away_score, 0) > 0
       and exists (
         select 1 from public.match_media mm
          where mm.match_id = m.id and mm.media_type = 'Maç Yayın Linki'
            and mm.url ~* '(youtube\.com|youtu\.be)')
       and (select count(*) from public.match_events e
             where e.match_id = m.id and e.event_type = 'goal')
           = coalesce(m.home_score, 0) + coalesce(m.away_score, 0)
       and not exists (
         select 1 from public.match_events e
          where e.match_id = m.id and e.event_type = 'goal' and e.minute is null)
  )
$function$;

CREATE OR REPLACE FUNCTION public.highlights_auto_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_secret text;
  v_anon text;
  r record;
begin
  select value into v_secret from public.app_private_settings
   where key = 'highlights_sync_secret';
  select value into v_anon from public.app_private_settings
   where key = 'anon_key';
  if coalesce(v_secret, '') = '' or coalesce(v_anon, '') = '' then
    return;
  end if;

  for r in
    select m.id
      from public.matches m
      left join public.match_highlight_jobs j on j.match_id = m.id
      left join public.highlights_auto_attempts a on a.match_id = m.id
     where m.status = 'finished'
       and m.updated_at < now() - interval '6 hours'
       and m.updated_at > now() - interval '48 hours'
       -- Henüz analiz yok ya da analiz hata verdi (elle deneme de otomatik
       -- tekrarı durdurmaz).
       and (j.match_id is null or j.status = 'error')
       and coalesce(a.tries, 0) < 48
       and (a.match_id is null or a.called_at < now() - interval '60 minutes')
       and public.highlights_auto_eligible(m.id)
     order by m.updated_at
     limit 5
  loop
    insert into public.highlights_auto_attempts (match_id, tries, called_at)
    values (r.id, 0, now())
    on conflict (match_id) do update set called_at = now();
    perform net.http_post(
      url := 'https://qxdjebzszikeslobrozf.supabase.co/functions/v1/video-highlights',
      body := jsonb_build_object('match_id', r.id, 'auto', true),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'Authorization', 'Bearer ' || v_anon,
        'x-sync-secret', v_secret
      ),
      timeout_milliseconds := 30000
    );
  end loop;

  -- Denemeler tükendi (48 deneme ya da 48 saat) ve kesit yok: adminlere
  -- son hatayla bir kez haber.
  for r in
    select a.match_id,
           coalesce(th.name, '') || ' - ' || coalesce(ta.name, '') as title,
           a.tries,
           (select coalesce(l.stage || ': ', '') || coalesce(l.error, '')
              from public.highlight_attempt_log l
             where l.match_id = a.match_id
             order by l.at desc limit 1) as last_error
      from public.highlights_auto_attempts a
      join public.matches m on m.id = a.match_id
      left join public.teams th on th.id = m.home_team_id
      left join public.teams ta on ta.id = m.away_team_id
      left join public.match_highlight_jobs j on j.match_id = a.match_id
     where a.notified_at is null
       and (a.tries >= 48 or m.updated_at < now() - interval '48 hours')
       and m.updated_at > now() - interval '72 hours'
       and (j.match_id is null or j.status = 'error')
     limit 5
  loop
    update public.highlights_auto_attempts set notified_at = now()
     where match_id = r.match_id;
    begin
      perform public.telegram_notify(
        array(select user_id from public.admins where user_id is not null),
        '⚠️ Gol kesitleri otomatik alınamadı' || E'\n' || r.title
          || E'\n' || r.tries || ' deneme'
          || coalesce(E'\nSon hata: ' || left(r.last_error, 300), '')
          || E'\nMaç detayı › Medya''dan elle başlatabilirsin.'
      );
    exception when others then
      raise warning 'highlights_auto_tick telegram: %', sqlerrm;
    end;
  end loop;
end;
$function$;

CREATE OR REPLACE FUNCTION public.highlights_auto_status(p_match_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when j.status = 'running' then 'running'
    when (j.match_id is null or j.status = 'error')
         and coalesce(a.tries, 0) < 48
         and public.highlights_auto_eligible(p_match_id) then 'pending'
  end
  from (select p_match_id as id) x
  left join public.match_highlight_jobs j on j.match_id = x.id
  left join public.highlights_auto_attempts a on a.match_id = x.id
$function$;

CREATE OR REPLACE FUNCTION public.highlights_auto_status_v2(p_match_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when j.status = 'running' then 'running'
    when j.match_id is null
         and coalesce(a.tries, 0) < 48
         and public.highlights_auto_eligible(p_match_id) then 'pending'
    when j.status = 'error'
         and coalesce(a.tries, 0) < 48
         and public.highlights_auto_eligible(p_match_id) then 'retry'
    when j.status = 'error' then 'failed'
  end
  from (select p_match_id as id) x
  left join public.match_highlight_jobs j on j.match_id = x.id
  left join public.highlights_auto_attempts a on a.match_id = x.id
$function$;
