-- Sponsor şeridinde adın yazı boyutu: -5 … +5 (0 = standart, adım ≈ %6).
-- Yalnız ekleme: eski sürümler kolonu okumaz, standart boyutla gösterir.
alter table public.sponsors
  add column if not exists name_size smallint not null default 0
  check (name_size between -5 and 5);
