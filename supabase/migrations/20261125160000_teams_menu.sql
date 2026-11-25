-- Menüde Takımlar ekranı kapısı (kapalı: yalnız admin görür).
-- Yalnız yeni bir app_settings satırı; mevcut veri/eski sürüm etkilenmez.
-- Geri alma: supabase/manual/rollback_20261125160000_teams_menu.sql
insert into public.app_settings (key, value)
values ('teams_menu_enabled', 'false'::jsonb)
on conflict (key) do nothing;
