import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/match_detail_bundle.dart';

/// Önemli an türü (app_settings.moment_types; sürüm gerektirmeden değişir).
class KeyMomentType {
  const KeyMomentType({
    required this.key,
    required this.label,
    required this.icon,
    this.color,
  });

  final String key;
  final String label;

  /// Uygulamadaki çizim anahtarı (glove, post, miss …; bkz. KeyMomentIcon).
  final String icon;

  /// '#RRGGBB'; yoksa varsayılan renk.
  final String? color;

  static KeyMomentType? fromMap(Object? v) {
    if (v is! Map) return null;
    final key = (v['key'] ?? '').toString().trim();
    if (key.isEmpty) return null;
    return KeyMomentType(
      key: key,
      label: (v['label'] ?? key).toString(),
      icon: (v['icon'] ?? 'star').toString(),
      color: v['color']?.toString(),
    );
  }
}

/// Maçın önemli anı (kurtarış, direk, kıl payı …). Gol kesitlerinden ayrı
/// tabloda (key_moments): onaysız an yalnız maçı yönetene görünür.
class KeyMoment {
  const KeyMoment({
    required this.id,
    required this.matchId,
    required this.type,
    required this.typeLabel,
    this.typeDetail = '',
    required this.typeIcon,
    this.typeColor,
    this.teamId,
    this.teamName,
    this.playerId,
    this.playerName,
    this.jersey,
    this.minute,
    this.addedMinute,
    required this.videoId,
    required this.startSec,
    required this.endSec,
    this.description,
    this.confidence,
    required this.status,
    this.clipUrl,
    this.clipFailed = false,
    this.regenerating = false,
    this.approveAfterClip = false,
    this.storyUrl,
    this.reviewedAt,
    this.createdAt,
    this.aiScore,
    this.reviewLabel,
    this.shooterId,
    this.shooterName,
    this.shooterJersey,
  });

  /// Kurtarışta şutu çeken (rakip) oyuncu; [playerId] kaleci (2027-01-02).
  final String? shooterId;
  final String? shooterName;
  final int? shooterJersey;

  final String id;
  final String matchId;
  final String type;

  /// Kullanıcıya görünen ad (ör. "Önemli An", "Kırmızı Kart").
  final String typeLabel;

  /// Asıl tür adı (admin onay sayfası; ör. "Kurtarış").
  final String typeDetail;
  final String typeIcon;

  /// Maçta olay olarak da girilen türler: akışta o olay satırına bağlanır.
  bool get isEventType => type == 'red' || type == 'penalty';
  final String? typeColor;
  final String? teamId;
  final String? teamName;
  final String? playerId;
  final String? playerName;
  final int? jersey;
  final int? minute;
  final int? addedMinute;
  final String videoId;
  final int startSec;
  final int endSec;
  final String? description;
  final String? confidence;
  final String status;
  final String? clipUrl;

  /// MP4 üç denemede hazırlanamadı (not 44: kartta durum).
  final bool clipFailed;

  /// Düzenleme sonrası video yeniden hazırlanıyor; [approveAfterClip] ise
  /// hazır olunca kendiliğinden onaylanır ("Üret ve Onayla").
  final bool regenerating;
  final bool approveAfterClip;
  final String? storyUrl;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  /// Modelin puanı 0-100 (onaylanma olasılığı tahmini; 2026-12-26). Elle
  /// eklenen anda yok.
  final int? aiScore;

  /// 'unsure' = Belirsiz: bekleyen kalır, yayına / özete girmez, 24 saatte
  /// düşmez; model yarım etiket olarak öğrenir.
  final String? reviewLabel;
  bool get isUnsure => reviewLabel == 'unsure';

  /// Aynı an, yeni durumla (onay / geri al / sil / belirsiz anında kartta).
  KeyMoment withStatus(String s, {String? label}) => KeyMoment(
    id: id,
    matchId: matchId,
    type: type,
    typeLabel: typeLabel,
    typeDetail: typeDetail,
    typeIcon: typeIcon,
    typeColor: typeColor,
    teamId: teamId,
    teamName: teamName,
    playerId: playerId,
    playerName: playerName,
    jersey: jersey,
    minute: minute,
    addedMinute: addedMinute,
    videoId: videoId,
    startSec: startSec,
    endSec: endSec,
    description: description,
    confidence: confidence,
    status: s,
    clipUrl: clipUrl,
    clipFailed: clipFailed,
    regenerating: regenerating,
    approveAfterClip: approveAfterClip,
    storyUrl: storyUrl,
    reviewedAt: s == 'pending' && label == null ? null : DateTime.now(),
    createdAt: createdAt,
    aiScore: aiScore,
    reviewLabel: label,
    shooterId: shooterId,
    shooterName: shooterName,
    shooterJersey: shooterJersey,
  );

  bool get isApproved => status == 'approved';
  bool get isPending => status == 'pending';

  static int? _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  static String? _str(Object? v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  factory KeyMoment.fromMap(Map<String, dynamic> m) => KeyMoment(
    id: '${m['id']}',
    matchId: '${m['match_id']}',
    type: _str(m['type']) ?? '',
    typeLabel: _str(m['type_label']) ?? 'Önemli An',
    typeDetail: _str(m['type_detail']) ?? _str(m['type_label']) ?? 'Önemli An',
    typeIcon: _str(m['type_icon']) ?? 'star',
    typeColor: _str(m['type_color']),
    teamId: _str(m['team_id']),
    teamName: _str(m['team_name']),
    playerId: _str(m['player_id']),
    playerName: _str(m['player_name']),
    jersey: _int(m['jersey']),
    minute: _int(m['minute']),
    addedMinute: _int(m['added_minute']),
    videoId: _str(m['video_id']) ?? '',
    startSec: _int(m['start_sec']) ?? 0,
    endSec: _int(m['end_sec']) ?? 0,
    description: _str(m['description']),
    confidence: _str(m['confidence']),
    status: _str(m['status']) ?? 'pending',
    clipUrl: _str(m['clip_url']),
    clipFailed: m['clip_failed'] == true,
    regenerating: m['regenerating'] == true,
    approveAfterClip: m['approve_after_clip'] == true,
    storyUrl: _str(m['story_url']),
    reviewedAt: DateTime.tryParse('${m['reviewed_at'] ?? ''}')?.toLocal(),
    createdAt: DateTime.tryParse('${m['created_at'] ?? ''}')?.toLocal(),
    aiScore: _int(m['ai_score']),
    reviewLabel: _str(m['review_label']),
    shooterId: _str(m['shooter_id']),
    shooterName: _str(m['shooter_name']),
    shooterJersey: _int(m['shooter_jersey']),
  );
}

class KeyMomentService {
  KeyMomentService._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// Bir maçın anları değişti (onay, silme, tür / oyuncu değişikliği).
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static final Map<String, List<KeyMoment>> _cache = {};
  static final Map<String, Future<List<KeyMoment>>> _loading = {};

  /// Bellekteki son liste (yoksa null).
  static List<KeyMoment>? cached(String matchId) => _cache[matchId];

  /// Maçın görünen anları: kullanıcıya onaylılar, maçı yönetene bekleyenler de.
  /// İlk okuma maç paketinden.
  static Future<List<KeyMoment>> fetch(String matchId, {bool force = false}) {
    if (!force) {
      final running = _loading[matchId];
      if (running != null) return running;
    }
    final f = _fetch(matchId).whenComplete(() => _loading.remove(matchId));
    _loading[matchId] = f;
    return f;
  }

  static Future<List<KeyMoment>> _fetch(String matchId) async {
    final seed = await MatchDetailBundle.take(matchId, 'moments');
    final raw = seed is List
        ? seed
        : await _db.rpc('key_moments_json', params: {'p_match_id': matchId});
    final list = [
      if (raw is List)
        for (final r in raw)
          if (r is Map) KeyMoment.fromMap(Map<String, dynamic>.from(r)),
    ];
    final prev = _cache[matchId];
    _cache[matchId] = list;
    if (prev == null || !_same(prev, list)) changes.value++;
    return list;
  }

  static bool _same(List<KeyMoment> a, List<KeyMoment> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.id != y.id ||
          x.status != y.status ||
          x.reviewLabel != y.reviewLabel ||
          x.aiScore != y.aiScore ||
          x.type != y.type ||
          x.playerId != y.playerId ||
          x.clipUrl != y.clipUrl) {
        return false;
      }
    }
    return true;
  }

  static List<KeyMomentType>? _types;

  /// Tür listesi (onay ekranındaki tür seçimi için).
  static Future<List<KeyMomentType>> types() async {
    final t = _types;
    if (t != null) return t;
    final row = await _db
        .from('app_settings')
        .select('value')
        .eq('key', 'moment_types')
        .maybeSingle();
    final v = row?['value'];
    final list = <KeyMomentType>[
      if (v is List)
        for (final x in v) ?KeyMomentType.fromMap(x),
    ];
    return _types = list;
  }

  /// 2026-12-01: kayıt yazılınca kart hemen güncellenir; liste arkadan
  /// tazelenir (yavaş bağlantıda Onayla'dan sonra kart dönüp kalıyordu).
  static Future<void> _patch(KeyMoment m, Map<String, dynamic> patch) async {
    await _db
        .from('key_moments')
        .update(patch)
        .eq('id', m.id)
        .timeout(const Duration(seconds: 20));
    MatchDetailBundle.forget(m.matchId);
    final st =
        patch['status'] ??
        (patch.containsKey('review_label') ? m.status : null);
    final list = _cache[m.matchId];
    if (st is String && list != null) {
      final label = patch.containsKey('review_label')
          ? patch['review_label'] as String?
          : m.reviewLabel;
      _cache[m.matchId] = [
        for (final x in list) x.id == m.id ? x.withStatus(st, label: label) : x,
      ];
      changes.value++;
    }
    unawaited(
      fetch(
        m.matchId,
        force: true,
      ).catchError((Object _) => _cache[m.matchId] ?? const <KeyMoment>[]),
    );
  }

  static Future<void> approve(KeyMoment m) => _patch(m, {
    'status': 'approved',
    'review_label': null,
    'reviewed_by': _db.auth.currentUser?.id,
    'reviewed_at': DateTime.now().toUtc().toIso8601String(),
  });

  /// Onayı geri al: yeniden bekleyen.
  static Future<void> unapprove(KeyMoment m) => _patch(m, {
    'status': 'pending',
    'review_label': null,
    'reviewed_by': null,
    'reviewed_at': null,
  });

  /// Belirsiz (2026-12-26): bekleyen kalır; yayına / özete girmez, 24 saatte
  /// düşmez; model yarım etiket olarak öğrenir.
  static Future<void> unsure(KeyMoment m) => _patch(m, {
    'review_label': 'unsure',
    'reviewed_by': _db.auth.currentUser?.id,
    'reviewed_at': DateTime.now().toUtc().toIso8601String(),
  });

  /// Sil nedenleri (match_clips.reject_reason): modelin eğitimi için.
  static const rejectReasons = <(String, String)>[
    ('not_shot', 'Şut değil'),
    ('blocked', 'Defans engelledi'),
    ('far', 'Kaleden uzak'),
    ('offside_foul', 'Ofsayt / faul'),
    ('set_piece', 'Duran top'),
    ('goal', 'Gol pozisyonu'),
    ('wrong_clip', 'Kesit yanlış yerde'),
    ('other', 'Diğer'),
  ];

  /// Sil: kayıt "reddedildi" olur (tarama aynı anı yeniden önermez).
  /// [reason] / [note]: neden ve isteğe bağlı not (modelin eğitimi).
  static Future<void> reject(KeyMoment m, {String? reason, String? note}) =>
      _patch(m, {
        'status': 'rejected',
        'review_label': null,
        'reject_reason': ?reason,
        if ((note ?? '').trim().isNotEmpty) 'review_note': note!.trim(),
        'reviewed_by': _db.auth.currentUser?.id,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      });

  /// "Üret ve Onayla": video yeniden hazırlanıyorsa hazır olunca onaylanır,
  /// hazırlanmıyorsa hemen onaylanır.
  static Future<void> approveAfterClip(KeyMoment m) async {
    await _db
        .rpc('key_moment_approve_after_clip', params: {'p_id': m.id})
        .timeout(const Duration(seconds: 20));
    MatchDetailBundle.forget(m.matchId);
    await fetch(m.matchId, force: true);
    changes.value++;
  }

  static Future<void> setType(KeyMoment m, String type) =>
      _patch(m, {'moment_type': type});

  static Future<void> setPlayer(
    KeyMoment m, {
    required String? playerId,
    required String? teamId,
  }) => _patch(m, {'player_id': playerId, 'team_id': ?teamId});

  static Future<void> setDescription(KeyMoment m, String text) =>
      _patch(m, {'description': text.trim().isEmpty ? null : text.trim()});

  /// Düzenle penceresi: tür, takım, oyuncu (null = bilinmiyor; takım adı
  /// görünür) ve açıklama tek seferde.
  static Future<void> edit(
    KeyMoment m, {
    required String type,
    required String? teamId,
    required String? playerId,
    required String description,
    int shift = 0,
    int? minute,
    String? shooterId,
  }) => _patch(m, {
    'moment_type': type,
    // Şutu çeken yalnız kurtarışta; tür değişince silinir. Video bandı
    // değişmez, yeniden hazırlanmaz.
    if (type == 'save' || m.shooterId != null)
      'shooter_id': type == 'save' ? shooterId : null,
    'minute': ?minute,
    'team_id': teamId,
    'player_id': playerId,
    'description': description.trim().isEmpty ? null : description.trim(),
    // Kesit kaydırıldı (not 44): MP4 sıfırlanır, bir sonraki çalışmada
    // aynı adla yeniden hazırlanır (eskisinin üzerine yazılır).
    if (shift != 0) ...{
      'start_sec': (m.startSec + shift).clamp(0, 1 << 20),
      'end_sec': (m.endSec + shift).clamp(0, 1 << 20),
    },
    // Kesit, dakika, tür ya da oyuncu değişince video yeniden hazırlanır;
    // eski video yenisi hazır olana kadar yayında kalır ('yeniden' işareti).
    if (shift != 0 ||
        minute != null ||
        type != m.type ||
        teamId != m.teamId ||
        playerId != m.playerId) ...{
      'clip_tries': 0,
      'clip_error': 'yeniden',
    },
  });
}
