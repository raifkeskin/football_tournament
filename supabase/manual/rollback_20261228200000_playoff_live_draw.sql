-- Geri alma: 20261228200000_playoff_live_draw.sql
-- Play-Off canlı kurası tablosu, fonksiyonları ve Broadcast konusu kaldırılır.
-- playoff_brackets ve maçlar etkilenmez (gerçek kura ağaca yazdıysa o kura
-- ağaçta kalır; gerekirse playoff_reset_draw ile sıfırlanır).

drop policy if exists kura_topics_read on realtime.messages;

drop function if exists public.playoff_kura_brackets();
drop function if exists public.playoff_kura_live(uuid);
drop function if exists public.playoff_kura_get(uuid);
drop function if exists public.playoff_kura_act(uuid, text, int);
drop function if exists public.playoff_kura_start(uuid, text);
drop function if exists public.playoff_kura__send(public.playoff_live_draws);
drop function if exists public.playoff_kura__state(public.playoff_live_draws, boolean);
drop function if exists public.playoff_kura_can_view(uuid);
drop function if exists public.playoff_kura__config(public.playoff_brackets);

drop table if exists public.playoff_live_draws;
