-- Hafta özeti haberinden Instagram çoklu gönderisi (2026-11-23).
-- Kapalıyken yalnız admin görür (yalnız arayüz kapısı).
insert into public.app_settings (key, value)
values ('week_carousel_enabled', 'false'::jsonb)
on conflict (key) do nothing;
