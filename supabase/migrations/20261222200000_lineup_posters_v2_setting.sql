-- Yeni kadro afişleri (Kadro + Saha, Büyük Liste): yalnız admin görür, açılınca herkese.
insert into public.app_settings (key, value)
values ('lineup_posters_v2_enabled', 'false'::jsonb)
on conflict (key) do nothing;
