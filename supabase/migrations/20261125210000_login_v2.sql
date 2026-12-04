-- Yeni giriş ekranı kapısı (saha zemini, spor anahtarı, rol seçimi kayıtta).
-- Girişten önce okunur; açıkken bu kodu taşıyan sürümde herkes görür.
-- Eski sürümler anahtarı okumaz (etkilenmez).
-- Test için AÇIK kuruldu (yalnız App Tester derlemesinde kod var).
-- Geri alma: supabase/manual/rollback_20261125210000_login_v2.sql
insert into public.app_settings (key, value)
values ('login_v2_enabled', 'true'::jsonb)
on conflict (key) do update set value = excluded.value;
