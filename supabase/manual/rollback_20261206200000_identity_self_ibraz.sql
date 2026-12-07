begin;
drop function if exists public.identity_self_ibraz(text, date);
drop function if exists public.my_identity_state();
delete from public.app_settings where key = 'identity_media_lock_enabled';
commit;
