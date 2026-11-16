-- Turnuva talebi kaldırma (pasif): kayıt silinmez, closed_at dolar.
-- Admin ekranında Açık / Tümü kaldırılanları göstermez; Kapalı sekmesi
-- yalnız bunları gösterir, oradan geri alınır (closed_at = null).
alter table public.tournament_requests
  add column if not exists closed_at timestamptz;
