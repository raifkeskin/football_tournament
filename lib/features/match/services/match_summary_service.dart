import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Kullanıcıya açık maç özeti: onaylanmış ve Lig Masası YouTube kanalına
/// (liste dışı) yüklenmiş. Onaysız / yüklenmemiş özet sunucudan hiç dönmez.
class MatchSummary {
  const MatchSummary({
    required this.youtubeId,
    required this.durationSec,
    this.matchId = '',
  });

  final String youtubeId;
  final String matchId;
  final double durationSec;

  String get url => 'https://youtu.be/$youtubeId';

  /// "2:35"
  String get durationText {
    final s = durationSec.round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

/// Maç özetlerini toplu sorar (aynı karede istenen maçlar tek istekte) ve
/// önbellekte tutar; yalnız bitmiş maçlar için çağrılır.
class MatchSummaryService {
  MatchSummaryService._();

  static const _ttl = Duration(minutes: 10);
  static final Map<String, (MatchSummary?, DateTime)> _cache = {};
  static final Map<String, Completer<MatchSummary?>> _waiting = {};
  static Timer? _batch;

  /// Önbellekteki sonuç (bilinmiyorsa null; [load] ile sorulur).
  static MatchSummary? cached(String matchId) => _cache[matchId]?.$1;

  static Future<MatchSummary?> load(String matchId) {
    final c = _cache[matchId];
    if (c != null && DateTime.now().difference(c.$2) < _ttl) {
      return Future.value(c.$1);
    }
    final w = _waiting[matchId];
    if (w != null) return w.future;
    final done = Completer<MatchSummary?>();
    _waiting[matchId] = done;
    _batch ??= Timer(const Duration(milliseconds: 60), _flush);
    return done.future;
  }

  static Future<void> _flush() async {
    _batch = null;
    final ids = _waiting.keys.toList();
    final waiting = Map.of(_waiting);
    _waiting.clear();
    final found = <String, MatchSummary>{};
    try {
      final rows = await Supabase.instance.client.rpc(
        'match_summaries_public',
        params: {'p_match_ids': ids},
      );
      for (final r in (rows as List? ?? const [])) {
        final m = Map<String, dynamic>.from(r as Map);
        final yt = (m['youtube_id'] ?? '').toString();
        if (yt.isEmpty) continue;
        found[m['match_id'].toString()] = MatchSummary(
          youtubeId: yt,
          matchId: m['match_id'].toString(),
          durationSec: (m['duration_sec'] as num?)?.toDouble() ?? 0,
        );
      }
    } catch (e) {
      // Ağ hatası: özet yok sayılır, önbelleğe yazılmaz (sonra yeniden).
      debugPrint('match_summaries_public: $e');
      for (final c in waiting.values) {
        c.complete(null);
      }
      return;
    }
    final now = DateTime.now();
    for (final id in ids) {
      _cache[id] = (found[id], now);
      waiting[id]!.complete(found[id]);
    }
  }
}
