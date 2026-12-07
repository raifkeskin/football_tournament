-- Bilgisayardaki tam yayın silindi: kesit / an videosu yeniden hazırlanamaz;
-- uygulama düzenlemeyi kapatır, yalnız yayından kaldırma kalır.
alter table public.match_highlight_jobs
  add column if not exists stream_deleted_at timestamptz;

-- Geri alma: alter table public.match_highlight_jobs drop column stream_deleted_at;
