-- Açık renkli (beyaz) sponsor logoları: şeritte arkasına koyu kutu konur
-- ("Koyu Zemin" seçeneği). Yalnız ekleme: eski sürümler kolonu okumaz.
alter table public.sponsors
  add column if not exists logo_dark_bg boolean not null default false;
