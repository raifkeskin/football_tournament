-- Telegram kuyruğu video da gönderebilsin (admin önizleme videoları).
-- Geri alma: aynı kısıtı sendVideo olmadan yeniden kur.
alter table public.telegram_outbox drop constraint if exists telegram_outbox_method_check;
alter table public.telegram_outbox add constraint telegram_outbox_method_check
  check (method = any (array['sendMessage', 'sendPhoto', 'sendVideo']));
