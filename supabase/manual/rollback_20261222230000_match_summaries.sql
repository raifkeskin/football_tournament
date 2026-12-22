-- Geri alma: 20261222230000_match_summaries.sql (maç özeti onayı).
-- Önce Mac'teki com.ligmasasi.mac-ozeti görevini kaldırın (launchctl unload).
begin;
drop function if exists public.match_summary_notify(uuid);
drop function if exists public.match_summary_regenerate(uuid, uuid[]);
drop function if exists public.match_summary_approve(uuid);
drop function if exists public.match_summaries_pending(uuid);
drop function if exists public.match_summary_can_review(uuid);
drop table if exists public.match_summaries;
commit;

-- 20261222233000_match_summaries_public
drop function if exists public.match_summaries_public(uuid[]);
drop function if exists public.match_summary_set_youtube(uuid, text);
