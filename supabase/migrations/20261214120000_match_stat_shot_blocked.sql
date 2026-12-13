-- Maç İstatistiği: engellenen şut (savunmacıya çarpıp kesilen şut).
-- Toplam Şut = İsabetli + İsabetsiz + Engellenen.
-- * match_stats: yeni anahtar 'shots_blocked' (şema değişmez; anahtar serbest).
-- * match_stat_events.kind: 'shot_blocked' eklenir.
-- Eski sürümler: istatistik satırını bilmedikleri için göstermez; pozisyon
-- listesinde ham 'shot_blocked' yazısı çıkacağı için betikler yeni sürüm
-- yaygınlaşana kadar shot_blocked POZİSYONU yazmaz, yalnız sayı yazar.
-- Geri alma: supabase/rollback/20261214120000_match_stat_shot_blocked_rollback.sql

alter table public.match_stat_events drop constraint if exists match_stat_events_kind_check;
alter table public.match_stat_events add constraint match_stat_events_kind_check
  check (kind in ('goal', 'shot_on', 'shot_off', 'shot_blocked', 'woodwork', 'big_chance'));
