-- Play-Off canlı kurası: izleyici sayısı (Realtime Presence, kura:<id>).
-- Kurayı görebilen her cihaz kendini bildirir ("app" / "web"); sayıyı
-- yine yalnız kurayı görebilenler alır (playoff_kura_can_view).
-- Geri alma: supabase/manual/rollback_20261228240000_playoff_kura_presence.sql

drop policy if exists kura_presence_read on realtime.messages;
create policy kura_presence_read on realtime.messages
  for select to anon, authenticated
  using (
    extension = 'presence'
    and realtime.topic() ~ '^kura:[0-9a-f-]{36}$'
    and public.playoff_kura_can_view(substr(realtime.topic(), 6)::uuid)
  );

drop policy if exists kura_presence_track on realtime.messages;
create policy kura_presence_track on realtime.messages
  for insert to anon, authenticated
  with check (
    extension = 'presence'
    and realtime.topic() ~ '^kura:[0-9a-f-]{36}$'
    and public.playoff_kura_can_view(substr(realtime.topic(), 6)::uuid)
  );
