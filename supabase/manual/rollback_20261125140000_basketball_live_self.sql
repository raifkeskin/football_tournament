-- GERİ ALMA: 20261125140000_basketball_live_self.sql (yalnız basketbol tabloları).
begin;
drop trigger if exists broadcast_change on public.basket_match_events;
drop trigger if exists broadcast_change on public.basket_match_meta;
drop policy if exists basket_player_info_self on public.basket_player_info;
commit;
