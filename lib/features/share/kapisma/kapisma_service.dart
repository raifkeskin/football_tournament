import 'dart:convert';
import '../../../core/services/poster_consent.dart';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/image_upload_service.dart';
import '../../team/photos/cutout_maker_stub.dart'
    if (dart.library.io) '../../team/photos/cutout_maker_io.dart';
import 'kapisma_compose.dart';

/// Kişinin afiş görseli yönü: sağa / sola bakan kafa kafaya görseli ya da
/// önden dekupe.
enum KapismaFacing {
  right('right'),
  left('left'),
  front('front');

  const KapismaFacing(this.key);

  final String key;
}

/// Saklanan bir görsel: saydam PNG ve hizası.
@immutable
class KapismaPortrait {
  const KapismaPortrait({
    required this.url,
    required this.anchor,
    this.source = '',
    this.canRedo = false,
  });

  static KapismaPortrait? fromJson(Object? v) {
    if (v is! Map) return null;
    final url = (v['url'] ?? '').toString().trim();
    final anchor = KapismaAnchor.fromJson(v['anchor']);
    if (url.isEmpty || anchor == null) return null;
    return KapismaPortrait(
      url: url,
      anchor: anchor,
      source: (v['source'] ?? '').toString().trim(),
      canRedo: v['can_redo'] == true,
    );
  }

  final String url;
  final KapismaAnchor anchor;

  /// Üretildiği fotoğraf (önden dekupe fotoğraf değişince yenilenir).
  final String source;

  /// Yeniden üretilebilir (admin dışı yön başına en çok 2 üretim).
  final bool canRedo;
}

/// Afişe seçilebilecek kişi (takım sorumlusu ya da fotoğraflı oyuncu) ve
/// hazır görselleri.
@immutable
class KapismaPerson {
  const KapismaPerson({
    required this.playerId,
    required this.teamId,
    required this.name,
    required this.photoUrl,
    this.manager = false,
    this.portraits = const {},
  });

  factory KapismaPerson.fromJson(Map r) {
    final raw = r['portraits'];
    final portraits = <KapismaFacing, KapismaPortrait>{};
    if (raw is Map) {
      for (final f in KapismaFacing.values) {
        final p = KapismaPortrait.fromJson(raw[f.key]);
        if (p != null) portraits[f] = p;
      }
    }
    // Sosyal medya ve tanıtım izni yoksa fotoğraf da üretilmiş kafa kafaya
    // görsel de kullanılmaz.
    final photo = (r['photo_url'] ?? '').toString().trim();
    if (!PosterConsent.ok(photo)) portraits.clear();
    return KapismaPerson(
      playerId: (r['player_id'] ?? '').toString(),
      teamId: (r['team_id'] ?? '').toString(),
      name: (r['name'] ?? '').toString().trim(),
      photoUrl: PosterConsent.of(photo),
      manager: r['manager'] == true,
      portraits: portraits,
    );
  }

  final String playerId;
  final String teamId;
  final String name;
  final String photoUrl;
  final bool manager;
  final Map<KapismaFacing, KapismaPortrait> portraits;

  /// Yönün görseli; önden dekupe kişinin fotoğrafı değiştiyse yok sayılır.
  KapismaPortrait? portrait(KapismaFacing f) {
    final p = portraits[f];
    if (p == null) return null;
    if (f == KapismaFacing.front &&
        p.source.isNotEmpty &&
        p.source != photoUrl) {
      return null;
    }
    return p;
  }

  KapismaPerson withPortrait(KapismaFacing f, KapismaPortrait p) =>
      KapismaPerson(
        playerId: playerId,
        teamId: teamId,
        name: name,
        photoUrl: photoUrl,
        manager: manager,
        portraits: {...portraits, f: p},
      );
}

/// Maçın kişileri: ev sahibi ve deplasman listeleri (sorumlu başta).
@immutable
class KapismaData {
  const KapismaData({
    required this.matchId,
    required this.canMake,
    required this.home,
    required this.away,
    this.aiOn = true,
  });

  final String matchId;

  /// Kafa kafaya görseli bu sezonda hazırlanabilir (paket / sezon ayarı;
  /// kapalıysa yalnız hazır görseller ve Dekupe).
  final bool aiOn;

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
    required String seasonId,
    required String homeTeamId,
    required String awayTeamId,
  }) async {
    await PosterConsent.ensureLoaded();
    try {
      final db = Supabase.instance.client;
      final results = await Future.wait([
        db.rpc('h2h_people', params: {'p_match_id': matchId}),
        db
            .rpc('season_ai_features', params: {'p_season_id': seasonId})
            .then<Object?>((v) => v)
            .catchError((_) => null),
      ]);
      final res = results[0];
      final features = results[1];
      if (res is! Map) return null;
      final people = [
        for (final r in (res['people'] as List? ?? const []))
          if (r is Map) KapismaPerson.fromJson(r),
      ];
      return KapismaData(
        matchId: matchId,
        canMake: res['can_make'] == true,
        aiOn: features is! Map || features['h2h'] != false,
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
      debugPrint('Afiş kişileri okunamadı: $e');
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

  static Future<Uint8List> _download(String url) async {
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 40));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
    } catch (_) {}
    throw const KapismaError('Görsel indirilemedi; tekrar deneyin.');
  }

  /// Görseli telefonda keser (arka plan silinir), hizayı çıkarır ve kaydeder.
  static Future<KapismaPortrait> _cutAndSave({
    required String matchId,
    required KapismaPerson p,
    required KapismaFacing facing,
    required Uint8List bytes,
    List<double>? face,
    void Function(String status)? onStatus,
  }) async {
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
        mirror: facing == KapismaFacing.left,
        frontal: facing == KapismaFacing.front,
        face: face,
      ),
    );
    final png = cut.png, anchor = cut.anchor;
    if (png == null || anchor == null) {
      throw KapismaError(cut.fail ?? kapismaNoPerson);
    }
    final saved = await _call({
      'action': 'cutout',
      'match_id': matchId,
      'player_id': p.playerId,
      'facing': facing.key,
      'png_base64': base64Encode(png),
      'anchor': anchor.toJson(),
    });
    final url = (saved['cutout_url'] ?? '').toString();
    if (url.isEmpty) {
      throw KapismaError((saved['error'] ?? 'Kaydedilemedi.').toString());
    }
    return KapismaPortrait(
      url: url,
      anchor: KapismaAnchor.fromJson(saved['anchor']) ?? anchor,
      source: p.photoUrl,
      canRedo: saved['can_redo'] == true,
    );
  }

  /// Kafa kafaya görseli (sağa ya da sola bakan): yoksa sunucuda üretilir
  /// (yenilemede [redo]), arka planı telefonda silinir ve kaydedilir.
  static Future<KapismaPerson> prepare(
    String matchId,
    KapismaPerson p,
    KapismaFacing facing, {
    bool redo = false,
    void Function(String status)? onStatus,
  }) async {
    if (!cutoutSupported) {
      throw const KapismaError('Görsel telefondaki uygulamadan hazırlanır.');
    }
    onStatus?.call('Hazırlanıyor…');
    final made = await _call({
      'action': 'make',
      'match_id': matchId,
      'player_id': p.playerId,
      'facing': facing.key,
      'redo': redo,
    });
    final raw = (made['raw_url'] ?? '').toString();
    if (raw.isEmpty) {
      throw KapismaError((made['error'] ?? 'Görsel hazırlanamadı.').toString());
    }
    final portrait = await _cutAndSave(
      matchId: matchId,
      p: p,
      facing: facing,
      bytes: await _download(raw),
      onStatus: onStatus,
    );
    return p.withPortrait(facing, portrait);
  }

  /// Önden dekupe: kişinin kendi fotoğrafı, arka planı telefonda silinir;
  /// yapay zekâya gitmez, ücretsiz.
  static Future<KapismaPerson> prepareFront(
    String matchId,
    KapismaPerson p, {
    void Function(String status)? onStatus,
  }) async {
    if (!cutoutSupported) {
      throw const KapismaError('Dekupe telefondaki uygulamadan hazırlanır.');
    }
    onStatus?.call('Hazırlanıyor…');
    final bytes = await _download(
      SupabaseImageUploadService.hdUrl(p.photoUrl),
    ).catchError((_) => _download(p.photoUrl));
    final face = await largestFaceBox(bytes);
    final portrait = await _cutAndSave(
      matchId: matchId,
      p: p,
      facing: KapismaFacing.front,
      bytes: bytes,
      face: face,
      onStatus: onStatus,
    );
    return p.withPortrait(KapismaFacing.front, portrait);
  }
}
