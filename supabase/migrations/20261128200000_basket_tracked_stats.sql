-- Basketbol: sezonda tutulan istatistikler (hepsi varsayılan açık). Kapalı
-- olan istatistik canlı girişte düğme olarak, maç detayında ve oyuncu
-- ekranında görünmez; girilmiş veri silinmez. Eski sürümler sütunları okumaz.
-- Geri dönüş: alter table public.basket_season_rules drop column track_misses,
--   drop column track_rebounds, drop column track_reb_split, drop column track_assists,
--   drop column track_steals, drop column track_blocks, drop column track_turnovers;

alter table public.basket_season_rules
  add column if not exists track_misses boolean not null default true,
  add column if not exists track_rebounds boolean not null default true,
  add column if not exists track_reb_split boolean not null default true,
  add column if not exists track_assists boolean not null default true,
  add column if not exists track_steals boolean not null default true,
  add column if not exists track_blocks boolean not null default true,
  add column if not exists track_turnovers boolean not null default true;

notify pgrst, 'reload schema';
