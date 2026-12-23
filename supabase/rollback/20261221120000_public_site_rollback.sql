drop function if exists public.public_site(text, uuid);
drop index if exists public.leagues_site_slug_key;
alter table public.leagues drop constraint if exists leagues_site_slug_check;
alter table public.leagues drop column if exists site_enabled, drop column if exists site_slug;
