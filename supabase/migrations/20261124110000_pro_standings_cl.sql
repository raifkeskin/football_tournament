-- Profesyonel ligler puan durumu: Şampiyonlar Ligi (football-data 2001,
-- lig aşaması tek tablo). Avrupa / Konferans / Süper Lig ücretsiz kaynakta yok.
update public.app_settings
   set value = value || '{"2": "2001"}'::jsonb
 where key = 'pro_standings_leagues';
