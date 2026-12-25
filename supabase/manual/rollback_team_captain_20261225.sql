-- Geri alma: 20261225140000_team_captain.sql
-- Kadrodaki kaptan bilgileri silinir (maçların esamedeki kaptanı kalır).
-- Yeni sürüm sütun yoksa kaptanı okumaz; esamede elle seçime döner.

drop function if exists public.set_team_captain(uuid, uuid, uuid, int);
drop trigger if exists season_team_players_captain_clear on public.season_team_players;
drop function if exists public.season_team_players_captain_clear();
drop index if exists public.season_team_players_captain_uq;
alter table public.season_team_players drop column if exists captain;
