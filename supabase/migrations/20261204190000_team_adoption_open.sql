-- Uygulama katılımı şeridi ve kayıtsız futbolcuya WhatsApp daveti (göç
-- 20261121100000 / 20261121110000) takım sorumlusu, kurucu başkan ve bölge
-- sorumlusuna açılır (bugüne kadar yalnız admin).
-- Eski sürümler etkilenmez: özellik mağazadaki 1.0.9'da yok, 1.0.10 ile gelir.
-- Geri alma: supabase/manual/rollback_20261204190000_team_adoption_open.sql

insert into public.app_settings (key, value, updated_at)
values ('team_adoption_enabled', 'true'::jsonb, now())
on conflict (key) do update
  set value = excluded.value, updated_at = excluded.updated_at;
