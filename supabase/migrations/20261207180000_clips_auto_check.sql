-- Kesitler otomatik kontrol edildi: maçın gol kesitleri ve önemli anlarının
-- hepsi onaylıysa (onay bekleyen yok) son onaydan 1 saat sonra işaretlenir;
-- Yönetim Panelindeki "Kontrol Ettim" satırı kalkar, bilgisayar tam yayını
-- (bekleyen MP4 kalmadıysa) siler.
create or replace function public.clips_auto_check()
returns integer
language sql security definer set search_path to ''
as $$
  with done as (
    update public.match_highlight_jobs j
       set checked_at = now()
     where j.checked_at is null
       and j.stream_deleted_at is null
       and j.status = 'done'
       and j.finished_at < now() - interval '1 hour'
       and exists (select 1 from public.match_clips c
                    where c.match_id = j.match_id and c.status = 'approved')
       and not exists (select 1 from public.match_clips c
                        where c.match_id = j.match_id and c.status = 'pending')
       and (select max(coalesce(c.reviewed_at, c.created_at)) from public.match_clips c
             where c.match_id = j.match_id) < now() - interval '1 hour'
    returning 1)
  select count(*)::int from done;
$$;
revoke all on function public.clips_auto_check() from public, anon, authenticated;

select cron.schedule('clips-auto-check', '9-59/10 * * * *', 'select public.clips_auto_check()');

-- Geri alma: select cron.unschedule('clips-auto-check'); drop function public.clips_auto_check();
