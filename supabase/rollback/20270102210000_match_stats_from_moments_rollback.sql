-- Geri alma: 20270102210000_match_stats_from_moments.sql
-- Tetikleyiciler ve fonksiyonlar kalkar, bu göçün yazdığı ('local') satırlar silinir.
-- Elle girilmiş (manual) ve demo satırlara dokunulmaz.

drop trigger if exists match_stats_local on public.match_clips;
drop trigger if exists match_stats_local on public.match_events;
drop function if exists public.match_stats_local_clip_trg();
drop function if exists public.match_stats_local_event_trg();
drop function if exists public.match_stats_refresh_local(uuid);

delete from public.match_stat_events where source = 'local';
delete from public.match_stats where source = 'local';
