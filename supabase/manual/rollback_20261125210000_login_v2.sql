-- GERİ ALMA: 20261125210000_login_v2.sql — eski giriş ekranına dönmek için
-- yalnız kapatmak yeter: update app_settings set value='false' where key='login_v2_enabled';
begin;
delete from public.app_settings where key = 'login_v2_enabled';
commit;
