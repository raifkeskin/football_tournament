import 'package:supabase_flutter/supabase_flutter.dart';

// Transfer (not 37): aday listesi, tek adım transfer, sezonun transferleri.
// Kayıt sunucuda kadro tetikleyicisiyle (roster_transfer_log) tutulur; haber
// transferi yapanın seçimiyle çıkar.

/// Transferde bir takım (ad, arma, renk).
class TransferTeam {
  const TransferTeam({
    required this.id,
    required this.name,
    this.logo = '',
    this.color,
  });

  final String id;
  final String name;
  final String logo;
  final String? color;

  static TransferTeam? fromJson(Object? v) {
    if (v is! Map) return null;
    return TransferTeam(
      id: (v['id'] ?? '').toString(),
      name: (v['name'] ?? '').toString(),
      logo: (v['logo'] ?? '').toString(),
      color: v['color']?.toString(),
    );
  }
}

/// Başka takımdaki futbolcu (transfer adayı).
class TransferCandidate {
  const TransferCandidate(this.raw);

  final Map<String, dynamic> raw;

  String get id => '${raw['id']}';
  String get name =>
      '${raw['name'] ?? ''} ${raw['surname'] ?? ''}'.trim();
  String get photo => (raw['photo_url'] ?? '').toString();
  String get position => (raw['main_position'] ?? '').toString().trim();
  TransferTeam get team => TransferTeam(
    id: '${raw['team_id']}',
    name: (raw['team_name'] ?? '').toString(),
    logo: (raw['team_logo'] ?? '').toString(),
    color: raw['team_color']?.toString(),
  );
}

/// Sezonun transfer listesindeki satır: transfer ya da kadrodan çıkış.
class TransferEntry {
  const TransferEntry(this.raw);

  final Map<String, dynamic> raw;

  bool get isOut => raw['kind'] == 'out';
  String get playerId => (raw['player_id'] ?? '').toString();
  String get playerName => (raw['player_name'] ?? '').toString();
  String get photo => (raw['photo_url'] ?? '').toString();
  String? get newsId {
    final v = (raw['news_id'] ?? '').toString();
    return v.isEmpty ? null : v;
  }

  DateTime? get at =>
      DateTime.tryParse((raw['at'] ?? '').toString())?.toLocal();
  TransferTeam? get from => TransferTeam.fromJson(raw['from']);
  TransferTeam? get to => TransferTeam.fromJson(raw['to']);
}

class TransferService {
  TransferService._();

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Sezon başına liste (aynı oturumda Transferler bağlantısı ve ekranı
  /// aynı sonucu kullanır).
  static final Map<String, List<TransferEntry>> _cache = {};

  /// Aynı sezonda başka takımdaki futbolcular ve doğrudan transfer yetkisi
  /// (false: talep gönderilir).
  static Future<({bool direct, List<TransferCandidate> rows})> candidates({
    required String seasonId,
    required String teamId,
    String? q,
  }) async {
    final r = await _sb.rpc(
      'roster_transfer_candidates',
      params: {
        'p_season_id': seasonId,
        'p_team_id': teamId,
        'p_q': (q ?? '').trim().isEmpty ? null : q!.trim(),
      },
    );
    final m = r is Map ? r : const {};
    return (
      direct: m['direct'] == true,
      rows: [
        for (final x in (m['rows'] as List? ?? const []))
          if (x is Map) TransferCandidate(Map<String, dynamic>.from(x)),
      ],
    );
  }

  /// Tek adım transfer (admin, kurucu, hedef takımın bölge sorumlusu).
  static Future<void> transfer({
    required String seasonId,
    required String playerId,
    required String toTeamId,
    int? jersey,
    required bool publishNews,
  }) async {
    await _sb.rpc(
      'transfer_player',
      params: {
        'p_season_id': seasonId,
        'p_player_id': playerId,
        'p_to_team_id': toTeamId,
        'p_jersey': jersey,
        'p_publish_news': publishNews,
      },
    );
    _cache.remove(seasonId);
  }

  static List<TransferEntry>? cached(String seasonId) => _cache[seasonId];

  static Future<List<TransferEntry>> seasonTransfers(
    String seasonId, {
    bool force = false,
  }) async {
    final hit = _cache[seasonId];
    if (hit != null && !force) return hit;
    final r = await _sb.rpc(
      'season_transfers',
      params: {'p_season_id': seasonId},
    );
    final list = [
      for (final x in (r as List? ?? const []))
        if (x is Map) TransferEntry(Map<String, dynamic>.from(x)),
    ];
    _cache[seasonId] = list;
    return list;
  }
}
