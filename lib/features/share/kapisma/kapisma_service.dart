import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../team/photos/cutout_maker_stub.dart'
    if (dart.library.io) '../../team/photos/cutout_maker_io.dart';
import 'kapisma_compose.dart';

/// Kapışma afişine seçilebilecek kişi (takım sorumlusu ya da fotoğraflı
/// oyuncu) ve hazır kafa kafaya görseli.
@immutable
class KapismaPerson {
  const KapismaPerson({
    required this.playerId,
    required this.teamId,
    required this.name,
    required this.photoUrl,
    this.manager = false,
    this.cutoutUrl = '',
    this.rawUrl = '',
    this.anchor,
    this.canRedo = false,
  });

  factory KapismaPerson.fromJson(Map r) => KapismaPerson(
    playerId: (r['player_id'] ?? '').toString(),
    teamId: (r['team_id'] ?? '').toString(),
    name: (r['name'] ?? '').toString().trim(),
    photoUrl: (r['photo_url'] ?? '').toString().trim(),
    manager: r['manager'] == true,
    cutoutUrl: (r['cutout_url'] ?? '').toString().trim(),
    rawUrl: (r['raw_url'] ?? '').toString().trim(),
    anchor: KapismaAnchor.fromJson(r['anchor']),
    canRedo: r['can_redo'] == true,
  );

  final String playerId;
  final String teamId;
  final String name;
  final String photoUrl;
  final bool manager;

  /// Arka planı silinmiş kafa kafaya görseli (saydam PNG, sağa bakar).
  final String cutoutUrl;
  final String rawUrl;
  final KapismaAnchor? anchor;

  /// Görsel yenilenebilir mi (admin dışı kişi başına en çok 2 üretim).
  final bool canRedo;

  /// Kafa kafaya görseli hazır.
  bool get ready => cutoutUrl.isNotEmpty && anchor != null;

  /// "Ahmet Yılmaz" → "AHMET YILMAZ" yerine afişte olduğu gibi kullanılır.
  String get shortName {
    final w = name.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (w.length <= 2) return name;
    return '${w.first} ${w.last}';
  }

  KapismaPerson withPortrait({
    required String cutoutUrl,
    required String rawUrl,
    required KapismaAnchor anchor,
    required bool canRedo,
  }) => KapismaPerson(
    playerId: playerId,
    teamId: teamId,
    name: name,
    photoUrl: photoUrl,
    manager: manager,
    cutoutUrl: cutoutUrl,
    rawUrl: rawUrl,
    anchor: anchor,
    canRedo: canRedo,
  );
}

/// Maçın kapışma kişileri: ev sahibi ve deplasman listeleri (sorumlu başta).
@immutable
class KapismaData {
  const KapismaData({
    required this.matchId,
    required this.canMake,
    required this.home,
    required this.away,
  });

  final String matchId;

  /// Çağıran görsel hazırlayabilir (admin, turnuva sahibi, bölge sorumlusu,
  /// iki takımın sorumluları).
  final bool canMake;
  final List<KapismaPerson> home;
  final List<KapismaPerson> away;

  bool get isEmpty => home.isEmpty && away.isEmpty;
}

/// Kullanıcıya gösterilecek hata.
class KapismaError implements Exception {
  const KapismaError(this.message);

  final String message;

  @override
  String toString() => message;
}

class KapismaService {
  KapismaService._();

  /// Telefonda arka plan silinebiliyor mu (web'de görsel hazırlanmaz).
  static bool get canCut => cutoutSupported;

  static Future<KapismaData?> load({
    required String matchId,
    required String homeTeamId,
    required String awayTeamId,
  }) async {
    try {
      final res = await Supabase.instance.client.rpc(
        'h2h_people',
        params: {'p_match_id': matchId},
      );
      if (res is! Map) return null;
      final people = [
        for (final r in (res['people'] as List? ?? const []))
          if (r is Map) KapismaPerson.fromJson(r),
      ];
      return KapismaData(
        matchId: matchId,
        canMake: res['can_make'] == true,
        home: [
          for (final p in people)
            if (p.teamId == homeTeamId) p,
        ],
        away: [
          for (final p in people)
            if (p.teamId == awayTeamId) p,
        ],
      );
    } catch (e) {
      debugPrint('Kapışma kişileri okunamadı: $e');
      return null;
    }
  }

  static Future<Map> _call(Map<String, dynamic> body) async {
    try {
      final res = await Supabase.instance.client.functions.invoke(
        'h2h-portrait',
        body: body,
      );
      final d = res.data;
      if (d is Map) return d;
      if (d is String && d.isNotEmpty) {
        final j = jsonDecode(d);
        if (j is Map) return j;
      }
      throw const KapismaError('Görsel hazırlanamadı.');
    } on FunctionException catch (e) {
      final d = e.details;
      throw KapismaError(
        d is Map && d['error'] != null
            ? d['error'].toString()
            : 'Görsel hazırlanamadı (${e.status}).',
      );
    }
  }

  /// Kişinin kafa kafaya görselini hazırlar: yoksa sunucuda üretilir
  /// (yenilemede [redo]), arka planı telefonda silinir ve kaydedilir.
  static Future<KapismaPerson> prepare(
    String matchId,
    KapismaPerson p, {
    bool redo = false,
    void Function(String status)? onStatus,
  }) async {
    if (!cutoutSupported) {
      throw const KapismaError(
        'Kafa kafaya görsel telefondaki uygulamadan hazırlanır.',
      );
    }
    onStatus?.call('Görsel hazırlanıyor (~15 sn)…');
    final made = await _call({
      'action': 'make',
      'match_id': matchId,
      'player_id': p.playerId,
      'redo': redo,
    });
    final raw = (made['raw_url'] ?? '').toString();
    if (raw.isEmpty) {
      throw KapismaError((made['error'] ?? 'Görsel hazırlanamadı.').toString());
    }

    onStatus?.call('Arka plan siliniyor…');
    final http.Response res;
    try {
      res = await http.get(Uri.parse(raw)).timeout(const Duration(seconds: 40));
    } catch (_) {
      throw const KapismaError('Görsel indirilemedi; tekrar deneyin.');
    }
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw const KapismaError('Görsel indirilemedi; tekrar deneyin.');
    }
    final bytes = res.bodyBytes;
    final head = img.findDecoderForData(bytes)?.startDecode(bytes);
    final w = head?.width ?? 0, h = head?.height ?? 0;
    if (w <= 0 || h <= 0) throw const KapismaError('Görsel açılamadı.');
    final mask = await personMask(bytes, w, h, onStatus: onStatus);
    if (mask == null) {
      throw const KapismaError('Arka plan bu telefonda silinemedi.');
    }
    final cut = await compute(
      composeKapisma,
      KapismaCutInput(
        image: bytes,
        mask: mask.$1,
        maskW: mask.$2,
        maskH: mask.$3,
      ),
    );
    final png = cut.png, anchor = cut.anchor;
    if (png == null || anchor == null) {
      throw KapismaError(cut.fail ?? kapismaNoPerson);
    }

    onStatus?.call('Kaydediliyor…');
    final saved = await _call({
      'action': 'cutout',
      'match_id': matchId,
      'player_id': p.playerId,
      'png_base64': base64Encode(png),
      'anchor': anchor.toJson(),
    });
    final url = (saved['cutout_url'] ?? '').toString();
    if (url.isEmpty) {
      throw KapismaError((saved['error'] ?? 'Kaydedilemedi.').toString());
    }
    return p.withPortrait(
      cutoutUrl: url,
      rawUrl: raw,
      anchor: KapismaAnchor.fromJson(saved['anchor']) ?? anchor,
      canRedo: saved['can_redo'] == true,
    );
  }
}
