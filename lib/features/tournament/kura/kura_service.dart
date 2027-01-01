import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'kura_models.dart';

/// Play-Off canlı kurası sunucu çağrıları
/// (20261228200000_playoff_live_draw.sql, 20261228210000_playoff_kura_v2.sql).
class KuraService {
  KuraService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static Map<String, dynamic>? _map(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  static List<Map<String, dynamic>> _list(Object? v) => [
    for (final x in (v is List ? v : const []))
      if (x is Map) Map<String, dynamic>.from(x),
  ];

  /// Kuranın o anki hali (görünüm dahil); göremeyene null.
  static Future<Map<String, dynamic>?> get(String id) async =>
      _map(await _db.rpc('playoff_kura_get', params: {'p_id': id}));

  /// Kurayı başlatır (sonuç sunucuda kilitlenir). mode: prova | real.
  static Future<Map<String, dynamic>> start(
    String bracketId,
    String mode,
  ) async => _map(
    await _db.rpc(
      'playoff_kura_start',
      params: {'p_bracket': bracketId, 'p_mode': mode},
    ),
  )!;

  /// Gerçek kurayı saate planlar (varsa saati değiştirir; duyuru haberi).
  static Future<Map<String, dynamic>> schedule(
    String bracketId,
    DateTime at,
  ) async => _map(
    await _db.rpc(
      'playoff_kura_schedule',
      params: {'p_bracket': bracketId, 'p_at': at.toUtc().toIso8601String()},
    ),
  )!;

  /// 'begin' | 'fill' | 'draw' | 'cancel'. [seq]: ekranın gördüğü sürüm.
  static Future<Map<String, dynamic>> act(
    String id,
    String action,
    int? seq,
  ) async => _map(
    await _db.rpc(
      'playoff_kura_act',
      params: {'p_id': id, 'p_action': action, 'p_seq': seq},
    ),
  )!;

  /// Sezonda süren kuralar (görebildikleri).
  static Future<List<Map<String, dynamic>>> live(String seasonId) async {
    try {
      return _list(
        await _db.rpc('playoff_kura_live_all', params: {'p_season': seasonId}),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Turnuvada planlı / süren kuralar (ana sayfa bandı).
  static Future<List<Map<String, dynamic>>> upcoming(String leagueId) async {
    try {
      return _list(
        await _db.rpc(
          'playoff_kura_upcoming_all',
          params: {'p_league': leagueId},
        ),
      );
    } catch (_) {
      return const [];
    }
  }

  /// Fikstür kurası: sezonun uygunluğu, grupları ve açık kurası.
  static Future<Map<String, dynamic>> fixtureInfo(String seasonId) async =>
      _map(await _db.rpc('fixture_kura_info', params: {'p_season': seasonId}))!;

  /// Fikstür kurasını saate planlar (varsa saati / ayarları değiştirir).
  static Future<Map<String, dynamic>> fixtureSchedule(
    String seasonId,
    DateTime at, {
    required bool doubleRound,
    required bool auto,
  }) async => _map(
    await _db.rpc(
      'fixture_kura_schedule',
      params: {
        'p_season': seasonId,
        'p_at': at.toUtc().toIso8601String(),
        'p_double': doubleRound,
        'p_auto': auto,
      },
    ),
  )!;

  /// Fikstür kurası provası: hemen başlar, yalnız yetkililer görür.
  static Future<Map<String, dynamic>> fixtureProva(
    String seasonId, {
    required bool doubleRound,
    required bool auto,
  }) async => _map(
    await _db.rpc(
      'fixture_kura_prova',
      params: {'p_season': seasonId, 'p_double': doubleRound, 'p_auto': auto},
    ),
  )!;

  /// Kura yönetimi (tek kişi): kimde, devir isteği. Yalnız yetkililere.
  static Future<Map<String, dynamic>?> controlState(String id) async =>
      _map(await _db.rpc('kura_control_state', params: {'p_id': id}));

  /// take | request | approve | deny | release
  static Future<Map<String, dynamic>?> control(
    String id,
    String action,
  ) async => _map(
    await _db.rpc('kura_control', params: {'p_id': id, 'p_action': action}),
  );

  /// Yetkilinin kura çekilebilen ağaçları.
  static Future<List<Map<String, dynamic>>> brackets() async =>
      _list(await _db.rpc('playoff_kura_brackets'));

  /// Başka ekrandan ilerletildi / sıra dışı adım (ekran yenilenir).
  static bool isStale(Object e) => e is PostgrestException && e.code == 'P0409';

  static String message(Object e) {
    if (e is PostgrestException) return e.message;
    return 'Bağlantı hatası. Tekrar deneyin.';
  }

  /// Kuranın canlı durumu: `kura:<id>` Broadcast konusu (özel kanal).
  /// Yeniden bağlanınca `null` gelir (dinleyen taraf durumu yeniden okur).
  /// İzleyen her cihaz Presence ile kendini bildirir ("app" / "web");
  /// sayılar [onViewers] ile gelir.
  static Stream<Map<String, dynamic>?> watch(
    String id, {
    ValueChanged<KuraViewers>? onViewers,
  }) {
    late StreamController<Map<String, dynamic>?> out;
    RealtimeChannel? channel;
    Timer? retry;
    var closed = false;

    void open() {
      if (closed) return;
      final c = _db.channel(
        'kura:$id',
        opts: const RealtimeChannelConfig(private: true, enabled: true),
      );
      channel = c;
      c
          .onPresenceSync((_) {
            if (out.isClosed || onViewers == null) return;
            var app = 0, web = 0;
            for (final st in c.presenceState()) {
              final p = st.presences.isEmpty
                  ? null
                  : st.presences.first.payload['p'];
              if (p == 'web') {
                web++;
              } else {
                app++;
              }
            }
            onViewers(KuraViewers(app: app, web: web));
          })
          .onBroadcast(
            event: 'state',
            callback: (m) {
              if (out.isClosed) return;
              final inner = m['payload'];
              final p = inner is Map && inner.containsKey('seq')
                  ? Map<String, dynamic>.from(inner)
                  : Map<String, dynamic>.from(m);
              out.add(p);
            },
          )
          .subscribe((status, error) async {
            if (out.isClosed) return;
            if (status == RealtimeSubscribeStatus.subscribed) {
              out.add(null);
              unawaited(
                c
                    .track({'p': kIsWeb ? 'web' : 'app'})
                    .then((_) {}, onError: (_) {}),
              );
            } else if (status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) {
              // Kanal düştü: kısa süre sonra yeniden katıl.
              final old = channel;
              channel = null;
              if (old != null) await _db.removeChannel(old);
              retry?.cancel();
              retry = Timer(const Duration(seconds: 3), open);
            }
          });
    }

    out = StreamController<Map<String, dynamic>?>(
      onListen: open,
      onCancel: () async {
        closed = true;
        retry?.cancel();
        final c = channel;
        channel = null;
        if (c != null) await _db.removeChannel(c);
      },
    );
    return out.stream;
  }
}
