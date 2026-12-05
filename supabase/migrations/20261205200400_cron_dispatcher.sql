-- Arka plan işleri: bağlantı sınırı (60) dolmasın diye aynı anda başlayan
-- iş sayısı 18'den en çok 3'e iner (2026-12-05). Son 30 günde saat başı /
-- çeyreklerde 145 "connection failed" vardı. Uygulamanın anlık dinlemesine
-- (Realtime) dokunmaz; işlerin sıklığı aynı, yalnız başlama dakikası kayar.
--
-- 1) Dakikalık 5 iş tek bağlantıda, sırayla: cron_minute_tick(). Her iş
--    ayrı transaction'da (COMMIT) çalışır; biri hata verirse diğerleri
--    yine çalışır, hata cron günlüğüne düşer. Eski 5 iş silinmez, pasif.
--    (Prosedür COMMIT yapabilsin diye SECURITY DEFINER / SET yok; cron
--    postgres olarak çalıştırır, başka kimse çağıramaz.)
create or replace procedure public.cron_minute_tick()
language plpgsql
as $$
declare
  v_job text;
  v_errors text := '';
begin
  foreach v_job in array array[
    'telegram_outbox_release',
    'telegram_outbox_retry',
    'match_control_watch',
    'highlights_auto_tick',
    'pro_sync_tick'
  ] loop
    begin
      execute format('select public.%I()', v_job);
    exception when others then
      v_errors := v_errors || v_job || ': ' || sqlerrm || '; ';
    end;
    commit;
  end loop;
  if v_errors <> '' then
    raise exception 'cron_minute_tick: %', v_errors;
  end if;
end;
$$;
revoke all on procedure public.cron_minute_tick() from public, anon, authenticated;

select cron.alter_job(jobid, active := false)
  from cron.job
 where jobname in ('highlights-auto', 'match-control-watch', 'pro-sync',
                   'telegram-outbox-release', 'telegram-outbox-retry');
select cron.schedule('minute-tick', '* * * * *', 'call public.cron_minute_tick()');

-- 2) Diğerleri farklı dakikalara yayılır (sıklık aynı). Saat başında
--    kalanlar: news-auto-publish, push-match-reminders, news-editor-tick.
select cron.alter_job(j.jobid, schedule := s.schedule)
  from cron.job j
  join (values
    ('team-invites',          '1-59/2 * * * *'),
    ('news-ai-hold-release',  '2-59/5 * * * *'),
    ('push-esame-reminders',  '3-59/5 * * * *'),
    ('youtube-autolink',      '4-59/5 * * * *'),
    ('match-preview-news',    '1-59/15 * * * *'),
    ('clip-missing-alert',    '1-59/15 * * * *'),
    ('sms-balance',           '2-59/15 * * * *'),
    ('drive-sync',            '4-59/15 * * * *'),
    ('auto-motm',             '6-59/15 * * * *'),
    ('instagram-sync',        '11-59/15 * * * *'),
    ('live-draw-news-expiry', '6 * * * *'),
    ('match-weather',         '8 * * * *')
  ) as s(jobname, schedule) on s.jobname = j.jobname;
