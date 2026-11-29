-- Önemli an MP4'ü (bilgisayardaki goal_clips işi) için deneme sayısı ve hata.
-- Eski sürüm etkisi yok. Geri alma: alter table public.key_moments drop column clip_tries, drop column clip_error;
alter table public.key_moments
  add column if not exists clip_tries smallint not null default 0,
  add column if not exists clip_error text;
