-- Geri alma: eski 5 dakikalık iş yeniden etkin, dağıtıcı kalkar, eski dakikalar.
select cron.unschedule(jobid) from cron.job where jobname = 'minute-tick';
select cron.alter_job(jobid, active := true)
  from cron.job
 where jobname in ('highlights-auto', 'match-control-watch', 'pro-sync',
                   'telegram-outbox-release', 'telegram-outbox-retry');
select cron.alter_job(j.jobid, schedule := s.schedule)
  from cron.job j
  join (values
    ('team-invites',          '*/2 * * * *'),
    ('news-ai-hold-release',  '*/5 * * * *'),
    ('push-esame-reminders',  '*/5 * * * *'),
    ('youtube-autolink',      '*/5 * * * *'),
    ('match-preview-news',    '*/15 * * * *'),
    ('clip-missing-alert',    '*/15 * * * *'),
    ('sms-balance',           '*/15 * * * *'),
    ('drive-sync',            '*/15 * * * *'),
    ('auto-motm',             '*/15 * * * *'),
    ('instagram-sync',        '*/15 * * * *'),
    ('live-draw-news-expiry', '7 * * * *'),
    ('match-weather',         '7 * * * *')
  ) as s(jobname, schedule) on s.jobname = j.jobname;
drop procedure if exists public.cron_minute_tick();
