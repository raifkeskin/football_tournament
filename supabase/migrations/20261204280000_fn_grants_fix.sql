-- Uygulama hatası düzeltmesi (2026-12-04):
-- 1) my_week (çağıranın yetkisiyle çalışır, RLS'e dayanır) içinden
--    standings_sort çağrılıyor; 20261129160000 göçü authenticated'dan
--    yetkiyi almıştı → "permission denied for function standings_sort".
--    standings_sort yalnız verilen takım kimliklerini sıralar (puan durumu
--    zaten herkese açık), girişli kullanıcıya açmak güvenli.
-- 2) poster_blocked_photos misafirde (anon) de çağrılıyor (afiş açılınca).
grant execute on function public.standings_sort(uuid[], text[], uuid) to authenticated;
grant execute on function public.poster_blocked_photos() to anon;
