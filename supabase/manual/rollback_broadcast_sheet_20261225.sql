-- Geri alma: 20261225220000_broadcast_sheet.sql (yayın kağıdı + lakap).
-- Girilmiş lakaplar silinir (sütun kalkar). Eski sürümler etkilenmez.
begin;

drop function if exists public.broadcast_sheet(uuid);
drop function if exists public.set_my_nickname(text);
drop trigger if exists players_guard_nickname on public.players;
drop function if exists public.players_guard_nickname();
alter table public.players drop column if exists nickname;

commit;
