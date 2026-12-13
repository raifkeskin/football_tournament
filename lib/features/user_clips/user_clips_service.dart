import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Maçtan Kesit Al: kullanıcının maçtan kendi seçtiği aralığın MP4'ü.
/// Kesim bilgisayarda (tools/goal_clips/user_clips.py); burada istek,
/// durum ve liste. Maç başına 2 hak, maç bitince 2 gün açık.
class UserClipStatus {
  const UserClipStatus({
    required this.ok,
    this.reason = '',
    this.left = 0,
    this.used = 0,
    this.until,
    this.videoId = '',
    this.clock = const ClockMap([]),
    this.maxSec = 60,
  });

  factory UserClipStatus.fromJson(Map<String, dynamic> j) => UserClipStatus(
    ok: j['ok'] == true,
    reason: (j['reason'] ?? '').toString(),
    left: (j['left'] as num?)?.toInt() ?? 0,
    used: (j['used'] as num?)?.toInt() ?? 0,
    until: DateTime.tryParse((j['until'] ?? '').toString())?.toLocal(),
    videoId: (j['video'] ?? '').toString(),
    clock: ClockMap.fromJson(j['clock']),
    maxSec: (j['max'] as num?)?.toInt() ?? 60,
  );

  static const none = UserClipStatus(ok: false);

  final bool ok;
  final String reason;
  final int left;
  final int used;
  final DateTime? until;
  final String videoId;
  final ClockMap clock;

  /// En uzun kesit (sn; sunucu ayarı user_clip_max_sec).
  final int maxSec;

  /// "1 dk" / "90 sn".
  String get maxText => maxSec % 60 == 0 ? '${maxSec ~/ 60} dk' : '$maxSec sn';

  /// Admin için sınırsız (sunucu 99 döner).
  bool get unlimited => left >= 99;

  /// "1 gün 20 sa kaldı" / "5 sa kaldı" / "40 dk kaldı".
  String get leftText {
    final u = until;
    if (u == null) return '';
    final d = u.difference(DateTime.now());
    if (d.isNegative) return 'Süre doldu';
    if (d.inDays >= 1) {
      final h = d.inHours - d.inDays * 24;
      return h > 0 ? '${d.inDays} gün $h sa kaldı' : '${d.inDays} gün kaldı';
    }
    if (d.inHours >= 1) return '${d.inHours} sa kaldı';
    return '${d.inMinutes.clamp(1, 59)} dk kaldı';
  }
}

/// Skorbord saati ↔ yayın saniyesi. Noktalar [yayın sn, saat sn]; bilgisayar
/// dakikada bir kareyi okuyarak çıkarır. Nokta yoksa saat = yayın süresi.
class ClockMap {
  const ClockMap(this.points);

  factory ClockMap.fromJson(Object? raw) {
    final out = <(int, int)>[];
    if (raw is List) {
      for (final p in raw) {
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
          out.add(((p[0] as num).toInt(), (p[1] as num).toInt()));
        }
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return ClockMap(out);
  }

  final List<(int, int)> points;

  bool get has => points.length >= 2;

  /// Yayın saniyesindeki skorbord saati.
  int toClock(int video) {
    if (!has) return video;
    var p = points.first;
    for (final x in points) {
      if (x.$1 > video) break;
      p = x;
    }
    return (video - (p.$1 - p.$2)).clamp(0, 1 << 20);
  }

  /// Skorbord saatinin yayın saniyesi. Aynı saat iki yerde olabilir (ilk
  /// yarının uzatması ile ikinci yarının başı): [near]'a (oynatıcının
  /// şu anki yeri) en yakın olan seçilir.
  int toVideo(int clock, {int near = 0}) {
    if (!has) return clock;
    const pad = 90;
    final cands = <int>[];
    for (var i = 0; i < points.length; i++) {
      final (v, c) = points[i];
      final d = v - c;
      final prevSame =
          i > 0 && ((points[i - 1].$1 - points[i - 1].$2) - d).abs() <= 4;
      final nextSame =
          i + 1 < points.length &&
          ((points[i + 1].$1 - points[i + 1].$2) - d).abs() <= 4;
      final from = prevSame ? c : c - pad;
      final to = nextSame ? points[i + 1].$2 : c + pad;
      if (clock >= from && clock <= to) cands.add(clock + d);
    }
    if (cands.isEmpty) {
      var best = points.first;
      for (final x in points) {
        if ((x.$2 - clock).abs() < (best.$2 - clock).abs()) best = x;
      }
      return (clock + best.$1 - best.$2).clamp(0, 1 << 20);
    }
    cands.sort((a, b) => (a - near).abs().compareTo((b - near).abs()));
    return cands.first.clamp(0, 1 << 20);
  }
}

/// "58:45" (dakika 60'ı geçebilir: "61:23").
String clockLabel(int sec) {
  final s = sec < 0 ? 0 : sec;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// "58:45" → 3525; geçersizse null. Saniyesiz "58" → 58:00.
int? parseClock(String text) {
  final t = text.trim().replaceAll('.', ':');
  if (t.isEmpty) return null;
  final parts = t.split(':');
  if (parts.length > 2) return null;
  final m = int.tryParse(parts[0]);
  final s = parts.length == 2 ? int.tryParse(parts[1]) : 0;
  if (m == null || s == null || s >= 60 || m < 0 || m > 200) return null;
  return m * 60 + s;
}

class UserClip {
  const UserClip({
    required this.id,
    required this.matchId,
    required this.status,
    required this.startSec,
    required this.endSec,
    required this.startLabel,
    required this.endLabel,
    required this.createdAt,
    this.url,
    this.restoreUntil,
    this.home = '',
    this.away = '',
    this.matchDate,
  });

  factory UserClip.fromJson(Map<String, dynamic> j) {
    final m = j['matches'] as Map<String, dynamic>?;
    String team(String k) =>
        ((m?[k] as Map<String, dynamic>?)?['name'] ?? '').toString();
    return UserClip(
      id: j['id'].toString(),
      matchId: j['match_id'].toString(),
      status: (j['status'] ?? '').toString(),
      startSec: (j['start_sec'] as num).toInt(),
      endSec: (j['end_sec'] as num).toInt(),
      startLabel: (j['start_label'] ?? '').toString(),
      endLabel: (j['end_label'] ?? '').toString(),
      createdAt:
          DateTime.tryParse(j['created_at'].toString())?.toLocal() ??
          DateTime.now(),
      url: j['clip_url'] as String?,
      restoreUntil: DateTime.tryParse(
        (j['restore_until'] ?? '').toString(),
      )?.toLocal(),
      home: team('home'),
      away: team('away'),
      matchDate: DateTime.tryParse((m?['match_date'] ?? '').toString()),
    );
  }

  final String id;
  final String matchId;
  final String status;
  final int startSec;
  final int endSec;
  final String startLabel;
  final String endLabel;
  final DateTime createdAt;
  final String? url;
  final DateTime? restoreUntil;
  final String home;
  final String away;
  final DateTime? matchDate;

  int get seconds => endSec - startSec;
  String get range => startLabel.isNotEmpty && endLabel.isNotEmpty
      ? '$startLabel – $endLabel'
      : '$seconds sn';
  bool get ready => status == 'ready' && (url ?? '').isNotEmpty;
  bool get working => status == 'queued' || status == 'running';
}

class UserClips {
  UserClips._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// Maç başına son durum (Sana Özel satırı yeniden çizilince beklemesin).
  static final _cache = <String, (DateTime, UserClipStatus)>{};

  /// Kesit istendi / geri getirildi: satırlar ve Kesitlerim yenilensin.
  static final changed = ValueNotifier<int>(0);

  static UserClipStatus? cached(String matchId) => _cache[matchId]?.$2;

  static Future<UserClipStatus> status(
    String matchId, {
    bool fresh = false,
  }) async {
    final c = _cache[matchId];
    if (!fresh &&
        c != null &&
        DateTime.now().difference(c.$1) < const Duration(minutes: 2)) {
      return c.$2;
    }
    if (_db.auth.currentUser == null) return UserClipStatus.none;
    try {
      final r = await _db.rpc(
        'user_clip_status',
        params: {'p_match': matchId},
      );
      final s = r is Map<String, dynamic>
          ? UserClipStatus.fromJson(r)
          : UserClipStatus.none;
      _cache[matchId] = (DateTime.now(), s);
      return s;
    } catch (_) {
      // Eski sunucu / ağ hatası: satır görünmez.
      return c?.$2 ?? UserClipStatus.none;
    }
  }

  static Future<String> request({
    required String matchId,
    required int startSec,
    required int endSec,
    required String startLabel,
    required String endLabel,
    required bool showBrand,
  }) async {
    final id = await _db.rpc(
      'request_user_clip',
      params: {
        'p_match': matchId,
        'p_start': startSec,
        'p_end': endSec,
        'p_start_label': startLabel,
        'p_end_label': endLabel,
        'p_show_brand': showBrand,
      },
    );
    _cache.remove(matchId);
    changed.value++;
    return id.toString();
  }

  static Future<void> restore(String id) async {
    await _db.rpc('restore_user_clip', params: {'p_id': id});
    changed.value++;
  }

  static Future<List<UserClip>> mine() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await _db
        .from('user_clips')
        .select(
          'id, match_id, status, start_sec, end_sec, start_label, end_label, '
          'created_at, clip_url, restore_until, '
          'matches(match_date, home:teams!matches_home_team_id_fkey(name), '
          'away:teams!matches_away_team_id_fkey(name))',
        )
        .eq('user_id', uid)
        .neq('status', 'error')
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) UserClip.fromJson(r)];
  }

  /// Menüde Kesitlerim: kesiti olan kullanıcıda.
  static final hasAny = ValueNotifier<bool>(false);
  static String? _checkedFor;

  static Future<void> checkHasAny() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null || _checkedFor == uid) return;
    _checkedFor = uid;
    try {
      final r = await _db
          .from('user_clips')
          .select('id')
          .eq('user_id', uid)
          .neq('status', 'error')
          .limit(1);
      hasAny.value = (r as List).isNotEmpty;
    } catch (_) {}
  }

  /// Sunucu hatasından kullanıcıya gösterilecek metin.
  static String errorText(Object e) {
    final s = e.toString();
    if (s.contains('no_rights')) return 'Bu maç için kesit hakkın kalmadı.';
    if (s.contains('closed')) return 'Bu maçta kesit alma süresi doldu.';
    if (s.contains('no_stream')) return 'Maçın yayını artık alınamıyor.';
    if (s.contains('bad_range')) {
      return 'Kesit süresi izin verilen sınırın dışında.';
    }
    if (s.contains('not_player')) {
      return 'Kesit hakkı yalnız bu maçın kadrosundaki futbolculara açık.';
    }
    return 'Kesit isteği gönderilemedi. Tekrar deneyin.';
  }
}
