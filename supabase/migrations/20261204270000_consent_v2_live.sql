-- 2026-11-v2 onay metinleri yürürlüğe alındı ve sezon bazlı sağlık beyanı
-- açıldı (kullanıcı kararı 2026-12-04). Bundan sonra açılan sezonlarda yeni
-- metne onay istenir; mevcut sezonlar eski onayla devam eder. Sağlık beyanı:
-- kadroya eklenen futbolcuya bildirim + ana sayfa kartı.
-- Geri alma (verilen v2 onayları kalır):
--   update public.consent_versions set effective_from = '2098-12-31 21:00:00+00' where version = '2026-11-v2';
--   update public.app_settings set value = 'false'::jsonb where key = 'season_health_enabled';
update public.consent_versions set effective_from = now() where version = '2026-11-v2';
update public.app_settings set value = 'true'::jsonb where key = 'season_health_enabled';
