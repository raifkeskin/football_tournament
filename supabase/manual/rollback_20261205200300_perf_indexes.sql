drop index concurrently if exists public.players_name_fold_trgm_idx;
drop index concurrently if exists public.teams_name_fold_trgm_idx;
drop index concurrently if exists public.matches_match_date_idx;
drop index concurrently if exists public.match_events_assist_player_idx;
drop index concurrently if exists public.match_events_sub_in_player_idx;
drop index concurrently if exists public.match_media_team_type_idx;
drop index concurrently if exists public.basket_match_events_player_idx;
drop index concurrently if exists public.basket_match_events_team_idx;
drop index concurrently if exists public.match_highlights_event_idx;
drop index concurrently if exists public.match_highlights_player_idx;
-- pg_trgm uzantısı bırakılabilir (başka kullanan yoksa: drop extension pg_trgm;)
