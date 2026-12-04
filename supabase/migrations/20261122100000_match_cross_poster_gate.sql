-- Tek maç afişinde Çapraz tasarım (maç günü + maç sonucu): kapalıyken
-- yalnız admin görür.
insert into public.app_settings (key, value)
values ('match_cross_poster_enabled', 'false'::jsonb)
on conflict (key) do nothing;
