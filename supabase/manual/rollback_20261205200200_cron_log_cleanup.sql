-- Silinen günlük satırları geri gelmez (yalnız arıza kaydı); temizlik işi durur.
select cron.unschedule(jobid) from cron.job where jobname = 'cron-log-cleanup';
