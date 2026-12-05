-- Profesyonel ligler (2026-12-05, kullanıcı): İtalya, Almanya, Fransa ve
-- 1. Lig yeniden açık. Skorları ek istek harcamaz (live=all ve günlük
-- fikstür tüm ligleri getirir); planlı kadro / istatistik isteği yine yalnız
-- pro_detail_leagues (Süper Lig, İngiltere, İspanya) + Türk takımlarının
-- kupa maçlarında. Diğer liglerin detayı açılınca, kota kalırsa çekilir.
-- Geri alma: pro_leagues = [2, 3, 39, 140, 203, 848]
update public.app_settings
   set value = '[2, 3, 39, 61, 78, 135, 140, 203, 204, 848]'::jsonb
 where key = 'pro_leagues';
