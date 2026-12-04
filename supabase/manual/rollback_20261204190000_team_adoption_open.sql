-- Geri alma: 20261204190000_team_adoption_open
-- Katılım şeridi ve davet yeniden yalnız admine (anahtar satırı yoksa kapalı).

delete from public.app_settings where key = 'team_adoption_enabled';
