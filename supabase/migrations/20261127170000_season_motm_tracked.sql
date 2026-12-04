-- Sezon bazında "Maçın Adamı tutuluyor mu" (motm_tracked). Kapalıysa
-- istatistik ekranlarında (İstatistikler sekmesi, Turnuvanın Enleri) maçın
-- adamı gösterilmez. Varsayılan açık: mevcut sezonlar ve eski sürümler
-- etkilenmez (yeni sütun, sabit varsayılan; tablo yeniden yazılmaz).
-- Geri alma: alter table public.seasons drop column if exists motm_tracked;
alter table public.seasons
  add column if not exists motm_tracked boolean not null default true;
