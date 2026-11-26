-- Basketbol: canlı yayın + oyuncunun kendi basketbol mevkisi.
-- Yalnız basketbol tablolarına ekleme; mevcut broadcast_match_change
-- fonksiyonu DEĞİŞMEZ, yalnız yeni tablolara bağlanır (konu match:<id>).
-- Geri alma: supabase/manual/rollback_20261125140000_basketball_live_self.sql
-- Dosyada begin/commit yok.

drop trigger if exists broadcast_change on public.basket_match_events;
create trigger broadcast_change after insert or update or delete on public.basket_match_events
  for each row execute function public.broadcast_match_change();

drop trigger if exists broadcast_change on public.basket_match_meta;
create trigger broadcast_change after insert or update or delete on public.basket_match_meta
  for each row execute function public.broadcast_match_change();

-- Oyuncu kendi basketbol mevkisini profilinden değiştirebilir.
drop policy if exists basket_player_info_self on public.basket_player_info;
create policy basket_player_info_self on public.basket_player_info
  for all to authenticated
  using (exists (select 1 from public.players p
                  where p.id = player_id and p.auth_uid = (select auth.uid())))
  with check (exists (select 1 from public.players p
                       where p.id = player_id and p.auth_uid = (select auth.uid())));
