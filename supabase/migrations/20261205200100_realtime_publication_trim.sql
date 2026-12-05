-- Realtime (postgres_changes) yayınından, kullanımdaki hiçbir uygulama
-- sürümünün (1.0.7 → güncel) eski yöntemle dinlemediği tablolar çıkarılır
-- (2026-12-05). Tüm watchTableRows / realtimeRowChanges /
-- realtimeChangeSignal çağrıları sürüm sürüm çözüldü:
--   * match_rosters (yalnız match_id) ve match_events (match_id, season_id)
--     zaten Broadcast konularından dinleniyor (20261018190000).
--   * admins, app_users, player_season_stats, season_registrations,
--     season_team_players, sponsors, videos hiç dinlenmiyor.
-- matches kalır: yayın rehberi match_date ile eski yöntemi kullanıyor.
-- Broadcast tetikleyicileri yayından bağımsızdır, etkilenmez.
-- Kazanç: yayındaki yazmaların ~%80'i (match_rosters + match_events +
-- season_team_players) artık her izleyici için çözülmez.
alter publication supabase_realtime drop table
  public.match_rosters,
  public.match_events,
  public.season_team_players,
  public.app_users,
  public.sponsors,
  public.videos,
  public.player_season_stats,
  public.admins,
  public.season_registrations;
