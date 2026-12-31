import '../../../core/services/league_photos.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/app_navigator.dart';
import '../../../core/widgets/youtube_player_page.dart';
import 'match_detail_bundle.dart';

/// YZ'nin maç videosunda bulduğu an (şimdilik gol). Video kesilmez; YouTube
/// yayınının [startSec]–[endSec] aralığı oynatılır.
class MatchHighlight {
  final String id;
  final String matchId;
  final String kind;
  final String? matchEventId;
  final String? teamId;

  /// Golü atan (YZ eşleştirdi ya da yetkili seçti). Boşsa bağlı golün
  /// oyuncusu kullanılır.
  final String? playerId;
  final int? minute;

  /// Uzatma dakikası (30+2'); yoksa null.
  final int? addedMinute;
  final String videoId;
  final int startSec;
  final int endSec;
  final String? description;

  /// high | medium | low
  final String? confidence;

  /// pending | approved | rejected
  final String status;

  /// MP4 hâli (Mac'teki tools/goal_clips): yatay kesit ve Instagram
  /// hikâyesi (9:16). Henüz üretilmediyse null.
  final String? clipUrl;
  final String? storyUrl;

  /// MP4 üretim denemesi / hatası ('yeniden…' = düzeltme sonrası yeniden).
  final int clipTries;
  final String? clipError;
  final DateTime? createdAt;

  /// 2026-12-31: 'unsure' = Belirsiz (bekleyen kalır, onay sırasından çıkar;
  /// admin karar verir).
  final String? reviewLabel;

  /// 2026-12-31 (Eksik Golü Bul): onaydan önceki inceleme MP4'ü (yalnız onay
  /// ekranı; yayına açılmaz). Onaylanınca asıl MP4 ayrıca hazırlanır.
  final String? reviewClipUrl;

  const MatchHighlight({
    required this.id,
    required this.matchId,
    required this.kind,
    this.matchEventId,
    this.teamId,
    this.playerId,
    this.minute,
    this.addedMinute,
    required this.videoId,
    required this.startSec,
    required this.endSec,
    this.description,
    this.confidence,
    required this.status,
    this.clipUrl,
    this.storyUrl,
    this.clipTries = 0,
    this.clipError,
    this.createdAt,
    this.reviewLabel,
    this.reviewClipUrl,
  });

  bool get isApproved => status == 'approved';
  bool get isPending => status == 'pending';
  bool get isUnsure => isPending && reviewLabel == 'unsure';

  factory MatchHighlight.fromMap(Map<String, dynamic> m) {
    int? readInt(dynamic v) =>
        v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    String? readStr(dynamic v) {
      final s = (v ?? '').toString().trim();
      return s.isEmpty ? null : s;
    }

    return MatchHighlight(
      id: m['id'].toString(),
      matchId: m['match_id'].toString(),
      kind: readStr(m['kind']) ?? 'goal',
      matchEventId: readStr(m['match_event_id']),
      teamId: readStr(m['team_id']),
      playerId: readStr(m['player_id']),
      minute: readInt(m['minute']),
      addedMinute: readInt(m['added_minute']),
      videoId: m['video_id'].toString(),
      startSec: readInt(m['start_sec']) ?? 0,
      endSec: readInt(m['end_sec']) ?? 0,
      description: readStr(m['description']),
      confidence: readStr(m['confidence']),
      status: readStr(m['status']) ?? 'pending',
      clipUrl: readStr(m['clip_url']),
      storyUrl: readStr(m['story_url']),
      clipTries: readInt(m['clip_tries']) ?? 0,
      clipError: readStr(m['clip_error']),
      createdAt: DateTime.tryParse('${m['created_at'] ?? ''}'),
      reviewLabel: readStr(m['review_label']),
      reviewClipUrl: readStr(m['review_clip_url']),
    );
  }
}

/// Yetkiliye maç detayındaki gol satırında video durumu; null = gösterilmez
/// (kesit yok ya da video yayında).
String? goalClipStateLabel(MatchHighlight? h, {required bool scorerKnown}) {
  if (h == null || h.status == 'rejected') return null;
  if (h.isPending) {
    return scorerKnown
        ? 'Video onay bekliyor'
        : 'Atan oyuncu eksik · onay bekliyor';
  }
  // Üretici yalnız yerel yayından ve son 21 günün kesitlerini hazırlar.
  final c = h.createdAt;
  if (h.videoId.startsWith('http') ||
      c == null ||
      DateTime.now().difference(c).inDays > 21) {
    return null;
  }
  // Düzeltmede kaynak bulunamadı: eski video (eski bantla) yayında kaldı.
  if ((h.clipError ?? '').startsWith('bant güncellenemedi')) {
    return 'Bant güncellenemedi (yayın kaydı yok)';
  }
  if ((h.clipError ?? '').startsWith('yeniden') && h.clipTries < 3) {
    return 'Video yeniden hazırlanıyor';
  }
  if (h.storyUrl == null) {
    return h.clipTries >= 3 ? 'Video hazırlanamadı' : 'Video hazırlanıyor';
  }
  return null;
}

/// Kesitte gösterilen golü atan: forma no + ad.
typedef HighlightScorer = ({String playerId, String name, int? jersey});

/// Golü atan seçimi için esame (yoksa kadro) satırı.
typedef HighlightRosterPlayer = ({
  String playerId,
  String teamId,
  String name,
  int? jersey,
  String photoUrl,
  // Maçta süre aldı mı: ilk 11, oyuna giren ya da olayı olan. Esame yoksa
  // (sezon kadrosu) ya da esamede ilk 11 işaretlenmemişse hepsi true.
  bool played,
});

/// Maçın son YZ analiz işi.
class MatchHighlightJob {
  /// running | done | error
  final String status;
  final String? mode;
  final int? found;

  /// Maç raporunda olup yayında görüntüsü bulunamayan gol sayısı.
  final int? missing;

  /// Sistem emin olamadı (başlangıç tutmadı / gollerin azı bulundu).
  final bool needsReview;
  final String? error;
  final DateTime? startedAt;

  /// Bu analizin Gemini maliyeti (USD, token sayısından).
  final double? costUsd;

  /// Videoda maçın / 2. yarının başladığı an (girilen ya da YZ'nin bulduğu).
  final int? kickoffSec;
  final int? secondHalfSec;

  /// Bilgisayardaki tam yayın silindi: video yeniden hazırlanamaz,
  /// kesitler düzenlenemez (yalnız yayından kaldırılır).
  final bool sourceGone;

  const MatchHighlightJob({
    this.sourceGone = false,
    required this.status,
    this.mode,
    this.found,
    this.missing,
    this.needsReview = false,
    this.error,
    this.startedAt,
    this.costUsd,
    this.kickoffSec,
    this.secondHalfSec,
  });

  bool get isRunning =>
      status == 'running' &&
      startedAt != null &&
      DateTime.now().difference(startedAt!) < const Duration(minutes: 10);
}

/// `match_highlights` okuma/yazma ve `video-highlights` fonksiyonunu
/// tetikleme. Satırlar maç başına bellekte tutulur; değişiklik olunca
/// [changes] artar, açık ekranlar yeniden okur.
class MatchHighlightService {
  MatchHighlightService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static final ValueNotifier<int> changes = ValueNotifier<int>(0);
  static final Map<String, List<MatchHighlight>> _cache = {};

  static int _byMinute(MatchHighlight a, MatchHighlight b) {
    final am = a.minute, bm = b.minute;
    if (am != null && bm != null && am != bm) return am.compareTo(bm);
    if (am == null && bm != null) return 1;
    if (am != null && bm == null) return -1;
    return a.startSec.compareTo(b.startSec);
  }

  /// Bellekteki son liste (ekran ilk açılışta beklemeden çizsin).
  static List<MatchHighlight>? cached(String matchId) => _cache[matchId];

  /// RLS: herkes onaylıları, yetkili (owns_match) bekleyenleri de görür.
  static bool _bundleHooked = false;

  /// Cihazdaki maç kopyası eskiymiş, taze paket geldi: gösterilen kesitler
  /// yeniden okunur (ör. maçtan sonra onaylanan gol kesiti hemen görünsün).
  static void _hookBundle() {
    if (_bundleHooked) return;
    _bundleHooked = true;
    MatchDetailBundle.addRefreshListener((matchId, _) {
      if (!_cache.containsKey(matchId)) return;
      fetch(matchId)
          .then<void>((_) {
            changes.value++;
          })
          .catchError((Object _) {});
    });
  }

  static Future<List<MatchHighlight>> fetch(String matchId) async {
    _hookBundle();
    // İlk okuma maç detayı paketinden (aynı süzgeç ve sıra).
    final seed = await MatchDetailBundle.take(matchId, 'highlights');
    final rows = seed is List
        ? [for (final r in seed) Map<String, dynamic>.from(r as Map)]
        : await _db
              .from('match_highlights')
              .select()
              .eq('match_id', matchId)
              .neq('status', 'rejected')
              .order('start_sec');
    // Gol dakikasına göre; dakikası olmayan sona, kendi arasında videodaki
    // sırasıyla.
    final list = [
      for (final r in rows)
        MatchHighlight.fromMap(Map<String, dynamic>.from(r)),
    ]..sort(_byMinute);
    _cache[matchId] = list;
    return list;
  }

  /// Belirsiz (2026-12-31): kesit bekleyen kalır, onay sırasından çıkar;
  /// admin karar verir. Tarama bu kesite dokunmaz (reviewed_by dolu).
  static Future<void> unsure(MatchHighlight h) async {
    await _db
        .from('match_highlights')
        .update({
          'review_label': 'unsure',
          'reviewed_by': _db.auth.currentUser?.id,
          'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', h.id);
    MatchDetailBundle.forget(h.matchId);
    await fetch(h.matchId);
    changes.value++;
  }

  static Future<MatchHighlightJob?> job(String matchId) async {
    final r = await _db
        .from('match_highlight_jobs')
        .select(
          'status, mode, found, missing, needs_review, error, started_at, '
          'cost_usd, kickoff_sec, '
          'second_half_sec, stream_deleted_at',
        )
        .eq('match_id', matchId)
        .maybeSingle();
    if (r == null) return null;
    return MatchHighlightJob(
      sourceGone: r['stream_deleted_at'] != null,
      status: (r['status'] ?? '').toString(),
      mode: r['mode']?.toString(),
      found: r['found'] is num ? (r['found'] as num).toInt() : null,
      missing: r['missing'] is num ? (r['missing'] as num).toInt() : null,
      needsReview: r['needs_review'] == true,
      error: r['error']?.toString(),
      startedAt: DateTime.tryParse('${r['started_at'] ?? ''}'),
      costUsd: r['cost_usd'] is num
          ? (r['cost_usd'] as num).toDouble()
          : double.tryParse('${r['cost_usd'] ?? ''}'),
      kickoffSec: r['kickoff_sec'] is num
          ? (r['kickoff_sec'] as num).toInt()
          : null,
      secondHalfSec: r['second_half_sec'] is num
          ? (r['second_half_sec'] as num).toInt()
          : null,
    );
  }

  /// Maç detayındaki gol kaydı sayısı (kendi kalesine dahil). Analiz, gol
  /// kayıtları skorla eşitse başlatılır (yoksa boşa tarama yapılmaz).
  static Future<int> goalCount(String matchId) async {
    final rows = await _db
        .from('match_events')
        .select('id')
        .eq('match_id', matchId)
        .eq('event_type', 'goal');
    return (rows as List).length;
  }

  /// Maçın gol kayıtları (dakika sırasıyla): kesiti hangi gole bağlayacağını
  /// seçmek için.
  static Future<List<HighlightGoal>> goalEvents(String matchId) async {
    final rows = await _db
        .from('match_events')
        .select(
          'id, team_id, minute, added_minute, player_id, is_own_goal, '
          'created_at',
        )
        .eq('match_id', matchId)
        .eq('event_type', 'goal');
    final list = List<Map<String, dynamic>>.from(rows);
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    list.sort((a, b) {
      final c = n(a['minute']).compareTo(n(b['minute']));
      if (c != 0) return c;
      final d = n(a['added_minute']).compareTo(n(b['added_minute']));
      return d != 0
          ? d
          : (a['created_at'] ?? '').toString().compareTo(
              (b['created_at'] ?? '').toString(),
            );
    });
    final pids = {
      for (final r in list)
        if ((r['player_id'] ?? '').toString().isNotEmpty)
          r['player_id'].toString(),
    };
    final names = <String, String>{};
    if (pids.isNotEmpty) {
      final ps = await _db
          .from('players')
          .select('id, name, surname')
          .inFilter('id', pids.toList());
      for (final p in ps) {
        names[p['id'].toString()] = '${p['name'] ?? ''} ${p['surname'] ?? ''}'
            .trim();
      }
    }
    return [
      for (var i = 0; i < list.length; i++)
        HighlightGoal(
          id: list[i]['id'].toString(),
          order: i + 1,
          teamId: (list[i]['team_id'] ?? '').toString(),
          minute: n(list[i]['minute']),
          addedMinute: n(list[i]['added_minute']),
          playerId: (list[i]['player_id'] ?? '').toString().isEmpty
              ? null
              : list[i]['player_id'].toString(),
          playerName: names[(list[i]['player_id'] ?? '').toString()] ?? '',
          ownGoal: list[i]['is_own_goal'] == true,
        ),
    ];
  }

  /// Maç olayına bağlı gol kesitlerinde, gol kaydedildiği andaki skoru verir.
  static Future<Map<String, String>> goalScores({
    required String matchId,
    required String homeTeamId,
    required String awayTeamId,
  }) async {
    final rows = await _db
        .from('match_events')
        .select('id, team_id, minute, added_minute, is_own_goal, created_at')
        .eq('match_id', matchId)
        .eq('event_type', 'goal');
    final goals = List<Map<String, dynamic>>.from(rows);
    int? number(dynamic value) =>
        value is num ? value.toInt() : int.tryParse('$value');
    goals.sort((a, b) {
      final am = number(a['minute']);
      final bm = number(b['minute']);
      if (am != bm) {
        if (am == null) return 1;
        if (bm == null) return -1;
        return am.compareTo(bm);
      }
      final aa = number(a['added_minute']) ?? 0;
      final ba = number(b['added_minute']) ?? 0;
      if (aa != ba) return aa.compareTo(ba);
      return (a['created_at'] ?? '').toString().compareTo(
        (b['created_at'] ?? '').toString(),
      );
    });

    var home = 0;
    var away = 0;
    final scores = <String, String>{};
    for (final goal in goals) {
      final teamId = (goal['team_id'] ?? '').toString();
      final ownGoal = goal['is_own_goal'] == true;
      if (teamId == homeTeamId) {
        ownGoal ? away++ : home++;
      } else if (teamId == awayTeamId) {
        ownGoal ? home++ : away++;
      } else {
        continue;
      }
      scores[goal['id'].toString()] = '$home-$away';
    }
    return scores;
  }

  /// Maçın YouTube yayın linkinin video kimliği (yoksa null).
  static Future<String?> streamVideoId(String matchId) async {
    try {
      final rows = await _db
          .from('match_media')
          .select('url')
          .eq('match_id', matchId)
          .eq('media_type', 'Maç Yayın Linki');
      for (final r in rows as List) {
        final id = youtubeVideoId((r['url'] ?? '').toString());
        if (id != null) return id;
      }
    } catch (_) {}
    return null;
  }

  /// Otomatik tarama durumu: 'running' sürüyor, 'pending' yayın bitince /
  /// yeniden denenecek; null yok.
  static Future<String?> autoStatus(String matchId) async {
    try {
      // running / pending / retry / failed (v2); v2 yoksa eski sorgu.
      try {
        final v = await _db.rpc(
          'highlights_auto_status_v2',
          params: {'p_match_id': matchId},
        );
        return v?.toString();
      } on PostgrestException {
        final v = await _db.rpc(
          'highlights_auto_status',
          params: {'p_match_id': matchId},
        );
        return v?.toString();
      }
    } catch (_) {
      return null;
    }
  }

  /// Maçın tarama hakkı: kaç kez tarandı, sınır, admin mi (sınırsız).
  /// Okunamazsa null (sunucu yine de sınırı uygular).
  static Future<({int used, int limit, bool unlimited})?> scanQuota(
    String matchId,
  ) async {
    try {
      final v = await _db.rpc(
        'highlight_scan_quota',
        params: {'p_match_id': matchId},
      );
      if (v is! Map) return null;
      int readInt(dynamic x, int d) =>
          x is num ? x.toInt() : int.tryParse('${x ?? ''}') ?? d;
      return (
        used: readInt(v['used'], 0),
        limit: readInt(v['limit'], 3),
        unlimited: v['unlimited'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Analizi başlatır; iş arka planda sürer. Hata metnini döner (yoksa null).
  /// [replace]: kesiti olan maçta yeniden tarama onaylandı; tarama başarılı
  /// biterse maçın tüm eski kesitleri (elle düzeltilenler dahil) silinir.
  static Future<String?> analyze(
    String matchId, {
    int? kickoffSec,
    int? secondHalfSec,
    bool replace = false,
  }) async {
    try {
      await _db.functions.invoke(
        'video-highlights',
        body: {
          'match_id': matchId,
          'kickoff_sec': ?kickoffSec,
          'second_half_sec': ?secondHalfSec,
          if (replace) 'replace': true,
        },
      );
      return null;
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return 'Analiz başlatılamadı (${e.status}).';
    } catch (e) {
      return 'Analiz başlatılamadı: $e';
    }
  }

  static Future<void> update(
    MatchHighlight h, {
    int? startSec,
    int? endSec,
    String? status,
    String? description,
    String? playerId,
    String? matchEventId,
    int? minute,
    int? addedMinute,
    String? teamId,
    bool clearPlayer = false,
  }) async {
    final patch = <String, dynamic>{
      'match_event_id': ?matchEventId,
      'minute': ?minute,
      // 0 = uzatma yok → null (sütun 1-30 kabul eder).
      if (addedMinute != null)
        'added_minute': addedMinute > 0 ? addedMinute : null,
      'team_id': ?teamId,
      'start_sec': ?startSec,
      'end_sec': ?endSec,
      if (description != null)
        'description': description.trim().isEmpty ? null : description.trim(),
      if (playerId != null)
        'player_id': playerId
      else if (clearPlayer)
        'player_id': null,
      'status': ?status,
      // Onay / silme / geri alma Belirsiz etiketini kaldırır.
      if (status != null) 'review_label': null,
      // Sorumlunun dokunduğu kesit (onay, düzeltme, kaldırma) YZ yeniden
      // çalışınca silinmez.
      if (status != null ||
          startSec != null ||
          endSec != null ||
          matchEventId != null) ...{
        'reviewed_by': _db.auth.currentUser?.id,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
      },
    };
    if (patch.isEmpty) return;
    await _db.from('match_highlights').update(patch).eq('id', h.id);
    // Bu cihaz kesiti değiştirdi: maç paketi / cihazdaki kopya artık eski.
    MatchDetailBundle.forget(h.matchId);
    await fetch(h.matchId);
    changes.value++;
  }

  /// Admin: bulunamayan golü elle ekler. [goalSec] videodaki gol anı;
  /// kesit golden 12 sn önce başlar, 20 sn sürer (otomatik kesitlerle aynı).
  /// Onaylı eklenir; MP4 / hikâye videosu bilgisayardaki iş tarafından
  /// hazırlanır.
  static Future<void> addManual({
    required String matchId,
    required String videoId,
    required HighlightGoal goal,
    required String homeTeamId,
    required String awayTeamId,
    required int goalSec,
  }) async {
    final start = goalSec - 12 < 0 ? 0 : goalSec - 12;
    final scoring = goal.ownGoal
        ? (goal.teamId == homeTeamId ? awayTeamId : homeTeamId)
        : goal.teamId;
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.from('match_highlights').insert({
      'match_id': matchId,
      'kind': 'goal',
      'match_event_id': goal.id,
      'team_id': scoring,
      'player_id': goal.playerId,
      'minute': goal.minute,
      'added_minute': goal.addedMinute > 0 ? goal.addedMinute : null,
      'video_id': videoId,
      'start_sec': start,
      'end_sec': start + 20,
      'confidence': 'high',
      'status': 'approved',
      'source': 'manual',
      'reviewed_by': _db.auth.currentUser?.id,
      'reviewed_at': now,
    });
    MatchDetailBundle.forget(matchId);
    await fetch(matchId);
    changes.value++;
  }

  /// Videodaki maç / 2. yarı başlangıcını kaydeder (kesitler kaymaz).
  static Future<void> setStarts(
    String matchId, {
    int? kickoffSec,
    int? secondHalfSec,
  }) async {
    await _db.rpc(
      'set_highlight_starts',
      params: {
        'p_match_id': matchId,
        'p_kickoff_sec': kickoffSec,
        'p_second_half_sec': secondHalfSec,
      },
    );
    MatchDetailBundle.forget(matchId);
    changes.value++;
  }

  /// Onay bekleyen kesitleri gol dakikasından yeniden konumlar
  /// (başlangıç + dakika, 15 sn); yapay zekâ çalışmaz. Değişen kesit sayısı.
  static Future<int> applyStarts(String matchId) async {
    final n = await _db.rpc(
      'apply_highlight_starts',
      params: {'p_match_id': matchId},
    );
    MatchDetailBundle.forget(matchId);
    await fetch(matchId);
    changes.value++;
    return (n as num?)?.toInt() ?? 0;
  }

  /// Esame (yoksa sezon kadrosu) oyuncuları; golü atan seçimi ve gösterim
  /// için. Forma numarası esameden, yoksa kadrodan.
  static Future<List<HighlightRosterPlayer>> roster({
    required String matchId,
    required String seasonId,
    required List<String> teamIds,
  }) async {
    // Turnuva fotoğrafı: bu turnuvanın fotoğrafı, yoksa kişinin kendi
    // fotoğrafı (harita oyuncularla aynı anda).
    final leagueF = LeaguePhotos.ensureSeason(seasonId);
    String? leagueId;
    List<HighlightRosterPlayer> read(List rows, {Set<String>? playedIds}) => [
      for (final r in rows)
        if (r['player_id'] != null)
          (
            playerId: r['player_id'].toString(),
            teamId: (r['team_id'] ?? '').toString(),
            name: [
              (r['players']?['name'] ?? '').toString().trim(),
              (r['players']?['surname'] ?? '').toString().trim(),
            ].where((x) => x.isNotEmpty).join(' '),
            jersey: r['jersey_number'] is num
                ? (r['jersey_number'] as num).toInt()
                : null,
            photoUrl:
                LeaguePhotos.pick(
                  r['player_id'].toString(),
                  url: r['players']?['photo_url']?.toString(),
                  urlLeagueId: r['players']?['photo_league_id']?.toString(),
                  leagueId: leagueId,
                ) ??
                '',
            played:
                playedIds == null ||
                playedIds.contains(r['player_id'].toString()),
          ),
    ];
    const cols =
        'player_id, team_id, jersey_number, '
        'players(name, surname, photo_url, photo_league_id)';
    final r = await Future.wait([
      _db
          .from('match_rosters')
          .select('$cols, is_starting')
          .eq('match_id', matchId)
          .inFilter('team_id', teamIds),
      _db
          .from('match_events')
          .select('player_id, sub_in_player_id, assist_player_id')
          .eq('match_id', matchId),
    ]);
    final esameRows = r[0] as List;
    leagueId = await leagueF;
    // Süre alanlar: ilk 11 + oyuna girenler + olayı olanlar (gol, kart…).
    Set<String>? playedIds;
    if (esameRows.any((x) => x['is_starting'] == true)) {
      playedIds = {
        for (final x in esameRows)
          if (x['is_starting'] == true) x['player_id'].toString(),
        for (final e in r[1] as List)
          for (final k in const [
            'player_id',
            'sub_in_player_id',
            'assist_player_id',
          ])
            if (e[k] != null) e[k].toString(),
      };
    }
    final esame = read(esameRows, playedIds: playedIds);
    final list = esame.isNotEmpty
        ? esame
        : read(
            await _db
                .from('season_team_players')
                .select(cols)
                .eq('season_id', seasonId)
                .inFilter('team_id', teamIds),
          );
    list.sort((a, b) => (a.jersey ?? 999).compareTo(b.jersey ?? 999));
    return list;
  }

  static final Map<String, Map<String, HighlightScorer>> _scorers = {};

  /// Bellekteki golü atanlar (kesit id → oyuncu).
  static Map<String, HighlightScorer>? cachedScorers(String matchId) =>
      _scorers[matchId];

  /// Kesitlerin golü atanları: kesitteki oyuncu, yoksa bağlı golün oyuncusu.
  static Future<Map<String, HighlightScorer>> scorers({
    required String matchId,
    required String seasonId,
    required String homeTeamId,
    required String awayTeamId,
    required List<MatchHighlight> items,
  }) async {
    final byHighlight = <String, String>{
      for (final h in items)
        if (h.playerId != null) h.id: h.playerId!,
    };
    final eventIds = [
      for (final h in items)
        if (h.playerId == null && h.matchEventId != null) h.matchEventId!,
    ];
    if (eventIds.isNotEmpty) {
      final rows = await _db
          .from('match_events')
          .select('id, player_id')
          .inFilter('id', eventIds);
      final byEvent = {
        for (final r in rows)
          if (r['player_id'] != null)
            r['id'].toString(): r['player_id'].toString(),
      };
      for (final h in items) {
        final p = h.playerId == null ? byEvent[h.matchEventId] : null;
        if (p != null) byHighlight[h.id] = p;
      }
    }
    final result = <String, HighlightScorer>{};
    if (byHighlight.isNotEmpty) {
      final players = {
        for (final p in await roster(
          matchId: matchId,
          seasonId: seasonId,
          teamIds: [homeTeamId, awayTeamId],
        ))
          p.playerId: p,
      };
      // Esamede olmayan oyuncu (ör. sonradan eklenen) adıyla okunur.
      final missing = byHighlight.values
          .where((id) => !players.containsKey(id))
          .toSet()
          .toList();
      final extra = <String, String>{};
      if (missing.isNotEmpty) {
        final rows = await _db
            .from('players')
            .select('id, name, surname')
            .inFilter('id', missing);
        for (final r in rows) {
          extra[r['id'].toString()] = [
            (r['name'] ?? '').toString().trim(),
            (r['surname'] ?? '').toString().trim(),
          ].where((x) => x.isNotEmpty).join(' ');
        }
      }
      byHighlight.forEach((hid, pid) {
        final p = players[pid];
        final name = p?.name ?? extra[pid] ?? '';
        if (name.isEmpty) return;
        result[hid] = (playerId: pid, name: name, jersey: p?.jersey);
      });
    }
    _scorers[matchId] = result;
    return result;
  }

  // ---- Arka plan takibi ---------------------------------------------------
  // Analiz sunucuda sürer; takip ekrana değil buraya bağlıdır. Ekran kapansa
  // da iş bitince uygulamanın neresindeysen bildirim çıkar. Bağlantı koparsa
  // takip bırakılmaz, artan aralıklarla yeniden denenir.

  static final Map<String, Timer> _watchers = {};

  /// Bağlantı kopukken true (ekran "yeniden deneniyor" gösterir).
  static final ValueNotifier<bool> offline = ValueNotifier<bool>(false);

  /// Takip edilen maç mı (ekran kendi dönen göstergesini buna göre tutar).
  static bool isWatching(String matchId) => _watchers.containsKey(matchId);

  /// İş bitene kadar takip eder; [label] bildirimde maçın adı.
  static void watch(String matchId, {String? label}) {
    if (_watchers.containsKey(matchId)) return;
    _schedule(matchId, label, 0);
  }

  static void _schedule(String matchId, String? label, int failures) {
    // 6 sn; hata sürdükçe 12, 24, 48, en çok 60 sn. ~30 dk sonra bırakılır.
    if (failures > 30) {
      _watchers.remove(matchId);
      return;
    }
    final wait = math.min(6 << math.min(failures, 4), 60);
    _watchers[matchId] = Timer(Duration(seconds: wait), () async {
      try {
        final j = await job(matchId);
        offline.value = false;
        if (j != null && j.isRunning) {
          _schedule(matchId, label, 0);
          return;
        }
        _watchers.remove(matchId);
        try {
          await fetch(matchId);
        } catch (_) {}
        changes.value++;
        _notifyDone(j, label);
      } catch (_) {
        offline.value = true;
        _schedule(matchId, label, failures + 1);
      }
    });
  }

  /// Sunucudan dönen ham hata metnini kullanıcıya Türkçe bir açıklamaya
  /// çevirir; ham metin gösterilmez.
  static String friendlyError(String? raw) {
    final e = (raw ?? '').toLowerCase();
    if (e.isEmpty) return 'beklenmeyen bir hata oluştu.';
    if (e.contains('permission') || e.contains('403')) {
      return 'yayın analiz servisi tarafından okunamadı (erişim izni yok).';
    }
    if (e.contains('quota') || e.contains('429') || e.contains('limit')) {
      return 'analiz kotası doldu; biraz sonra tekrar denenecek.';
    }
    if (e.contains('timeout') ||
        e.contains('timed out') ||
        e.contains('deadline')) {
      return 'analiz zaman aşımına uğradı.';
    }
    if (e.contains('not found') || e.contains('404') || e.contains('private')) {
      return 'yayın videosuna ulaşılamadı (silinmiş ya da gizli olabilir).';
    }
    if (e.contains('budget') || e.contains('bütçe')) {
      return 'bu maç için analiz bütçesi doldu.';
    }
    return 'beklenmeyen bir hata oluştu.';
  }

  static void _notifyDone(MatchHighlightJob? j, String? label) {
    final ctx = appNavigatorKey.currentContext;
    if (ctx == null || j == null) return;
    final who = (label ?? '').trim().isEmpty ? '' : ' ($label)';
    final String msg;
    if (j.status == 'done') {
      final n = j.found ?? 0;
      msg = n > 0
          ? 'Gol analizi bitti$who: $n gol kesiti bulundu, onay bekliyor.'
          : 'Gol analizi bitti$who: gol kesiti bulunamadı.';
    } else if (j.status == 'error') {
      msg = 'Gol analizi tamamlanamadı$who: ${friendlyError(j.error)}';
    } else {
      return;
    }
    ScaffoldMessenger.maybeOf(ctx)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 6)),
      );
  }
}

/// Maçın bir gol kaydı (kesiti gole bağlarken seçilir).
class HighlightGoal {
  const HighlightGoal({
    required this.id,
    required this.order,
    required this.teamId,
    required this.minute,
    required this.addedMinute,
    required this.playerId,
    required this.playerName,
    required this.ownGoal,
  });

  final String id;

  /// Maçtaki kaçıncı gol (dakika sırasıyla).
  final int order;
  final String teamId;
  final int minute;
  final int addedMinute;
  final String? playerId;
  final String playerName;
  final bool ownGoal;
}
