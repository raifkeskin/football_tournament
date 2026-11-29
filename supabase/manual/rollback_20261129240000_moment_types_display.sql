-- Geri alma: tür listesi eski hâline; key_moments_json / match_summary
-- 20261129220000 ve 20261129230000 göçlerindeki tanımlarıyla yeniden kurulur
-- (o iki dosyadaki create or replace bloklarını çalıştır; display alanı yok sayılır).
update public.app_settings set value = '[{"key": "save", "icon": "glove", "color": "#38BDF8", "label": "Kurtarış"}, {"key": "post", "icon": "post", "color": "#F59E0B", "label": "Direk"}, {"key": "miss", "icon": "miss", "color": "#A78BFA", "label": "Kıl Payı"}]'::jsonb where key = 'moment_types';
