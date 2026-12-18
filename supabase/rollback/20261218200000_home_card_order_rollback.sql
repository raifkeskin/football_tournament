-- Geri alma: ana sayfa kart sırası.
drop table if exists public.user_home_prefs;
delete from public.app_settings where key = 'home_card_order';
