-- Geri alma: 20261215120000_news_summary.sql
drop trigger if exists news_summary_stale on public.news;
drop function if exists public.news_summary_stale();
alter table public.news drop constraint if exists news_summary_len;
alter table public.news drop column if exists summary;
