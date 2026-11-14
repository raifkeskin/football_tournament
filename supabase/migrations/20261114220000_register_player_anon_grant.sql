-- Kayıt girişten önce (anon) yapılır. 20261111180000_cipsiz_kimlik
-- register_player'ı yeniden oluştururken anon iznini geri almıştı; kimlik
-- çipiyle yeni kayıt "İşlem tamamlanamadı" hatası veriyordu.
grant execute on function public.register_player(text, text, text, text, text,
  date, text, text, text, text, integer, integer, boolean) to anon;
