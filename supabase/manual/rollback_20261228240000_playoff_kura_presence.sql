-- Geri alma: 20261228240000_playoff_kura_presence (izleyici sayısı).
begin;
drop policy if exists kura_presence_read on realtime.messages;
drop policy if exists kura_presence_track on realtime.messages;
commit;
