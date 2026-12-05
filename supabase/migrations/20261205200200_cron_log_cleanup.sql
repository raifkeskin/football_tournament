-- pg_cron çalışma günlüğü (cron.job_run_details) 7 gün saklanır
-- (2026-12-05). Hiçbir özellik okumuyor; yalnız arıza ararken bakılır.
-- Öncesinde 632 bin satır / 114 MB idi (DB'nin yarısı), günde ~18 bin artıyordu.
delete from cron.job_run_details where start_time < now() - interval '7 days';

select cron.unschedule(jobid) from cron.job where jobname = 'cron-log-cleanup';
select cron.schedule(
  'cron-log-cleanup',
  '41 4 * * *',
  $$delete from cron.job_run_details where start_time < now() - interval '7 days'$$
);
