-- Büyüyen veride tam tablo taramasını önleyen indeksler (2026-12-05).
-- CONCURRENTLY: yazmaları kilitlemez; transaction dışında çalıştırılır
-- (psql -f, -1 olmadan). Uygulama ve eski sürümler etkilenmez.

-- Arama (search_entities): _id_fold(ad soyad) like '%k%' için trigram.
create extension if not exists pg_trgm with schema extensions;
create index concurrently if not exists players_name_fold_trgm_idx
  on public.players using gin (public._id_fold(name || ' ' || coalesce(surname, '')) extensions.gin_trgm_ops);
create index concurrently if not exists teams_name_fold_trgm_idx
  on public.teams using gin (public._id_fold(name) extensions.gin_trgm_ops);

-- Ana sayfa tarih akışı / yayın rehberi: matches.match_date aralığı.
create index concurrently if not exists matches_match_date_idx
  on public.matches (match_date);

-- "Bu hafta sen" ve oyuncu istatistiği: player_id OR assist_player_id.
create index concurrently if not exists match_events_assist_player_idx
  on public.match_events (assist_player_id) where assist_player_id is not null;
create index concurrently if not exists match_events_sub_in_player_idx
  on public.match_events (sub_in_player_id) where sub_in_player_id is not null;

-- Afiş takım fotoğrafları: team_id in (...) and media_type = 'Takım Fotosu'.
create index concurrently if not exists match_media_team_type_idx
  on public.match_media (team_id, media_type) where team_id is not null;

-- Basketbol olayları (en büyük tablo): oyuncu / takım.
create index concurrently if not exists basket_match_events_player_idx
  on public.basket_match_events (player_id);
create index concurrently if not exists basket_match_events_team_idx
  on public.basket_match_events (team_id);

-- Gol kesitleri: olay / oyuncu (olay ya da oyuncu silinirken de taranıyordu).
create index concurrently if not exists match_highlights_event_idx
  on public.match_highlights (match_event_id) where match_event_id is not null;
create index concurrently if not exists match_highlights_player_idx
  on public.match_highlights (player_id) where player_id is not null;
