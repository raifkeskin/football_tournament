-- Geri alma: 20261214200000_engagement.sql
drop function if exists public.engagement_person(uuid, uuid, text);
drop function if exists public.engagement_summary(uuid, text);
drop function if exists public.engagement_person_label(uuid, uuid);
drop function if exists public.engagement_events(uuid, timestamptz);
drop function if exists public.engagement_since(uuid, text);
drop function if exists public.share_log_add(text, text, uuid, text, text);
drop table if exists public.share_events;
