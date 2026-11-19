-- Maç afişi anahtarları:
-- * match_poster_managers_enabled: "Sorumlular" tasarımı (kapalıyken admin
--   dahil kimse görmez).
-- * match_poster_sponsors_enabled: sponsor bandı ve seçimi (kapalıyken
--   yalnız admin).
-- Açmak: update app_settings set value = 'true' where key = '<anahtar>';
-- Eski sürümler bu anahtarları okumaz (onlarda Sorumlular yalnız admine
-- görünür, sponsor bandı yoktur).

insert into public.app_settings (key, value)
values
  ('match_poster_managers_enabled', 'false'::jsonb),
  ('match_poster_sponsors_enabled', 'false'::jsonb)
on conflict (key) do nothing;
