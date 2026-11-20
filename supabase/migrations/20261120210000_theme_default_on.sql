-- Turnuva Teması varsayılan açık (2026-11-20): menüdeki "Turnuva Teması"
-- anahtarına hiç dokunmamış kullanıcıda tema açık gelir; isteyen kapatır
-- (seçimi cihazda saklanır, her zaman önce gelir). Admin panelindeki
-- "Turnuva Teması varsayılan açık" anahtarıyla sürümsüz değiştirilir.
-- Eski sürümler bu anahtarı okumaz (onlarda varsayılan kapalı kalır).
insert into public.app_settings (key, value)
values ('tournament_theme_default_on', 'true'::jsonb)
on conflict (key) do nothing;
