-- Geri alma: 20261128120000_iap_foundation.sql
-- DİKKAT: gerçek satın alma kaydı varsa önce yedekle (iap_purchases,
-- premium_subscriptions); bu betik tabloları siler.
begin;
drop function if exists public.admin_season_credit(uuid, integer, text);
drop function if exists public.season_billing(uuid);
drop function if exists public.has_premium(uuid);
drop table if exists public.premium_subscriptions;
drop table if exists public.iap_purchases;
alter table public.seasons drop column if exists fee_per_match;
delete from public.app_settings where key in (
  'iap_tournament_enabled', 'iap_premium_enabled', 'iap_billing_lock_enabled',
  'iap_preview_users', 'iap_products'
);
commit;
