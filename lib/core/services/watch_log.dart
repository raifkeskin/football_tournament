import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/app_activity.dart';

/// Bir videonun tek izlenmesi (admin İstatistikler › Video İzlenme).
///
/// Gerçekten oynadığı süre sayılır (duraklatma, yükleme, arka plan sayılmaz);
/// en çok nereye kadar gelindiği ve sonuna kadar izlenip izlenmediği tutulur.
/// Değerler oynatıcı kapanınca, uygulama arka plana geçince ve oynatıcı başka
/// videoya geçince ([close]) gönderilir; aynı oturum kimliğiyle tekrar
/// gönderim sunucuda birleşir. Hata sessizce yutulur.
///
/// Kullanım: oynatıcı her durum değişiminde [update]; video bitince
/// [complete]; dispose'da [close].
class WatchSession {
  WatchSession({
    required this.ref,
    required this.source,
    required this.surface,
    this.startSec = 0,
    this.endSec = 0,
  }) {
    AppActivity.foreground.addListener(_onForeground);
  }

  /// MP4 adresi ya da YouTube için [youtubeRef].
  final String ref;

  /// mp4 | youtube
  final String source;

  /// clip | story | award | summary
  final String surface;

  /// Kesit aralığı (kaynak videoda); bitiş 0 ise videonun süresi.
  final int startSec;
  final int endSec;

  static String youtubeRef(String videoId, int startSec) =>
      'yt:$videoId:$startSec';

  final String _id = _uuid();
  final Stopwatch _sw = Stopwatch();
  double _max = 0;
  double _duration = 0;
  bool _completed = false;
  bool _closed = false;
  double _sent = -1;

  /// Oynatıcı durumu: oynuyor mu, kaynak videodaki konum ve (biliniyorsa)
  /// videonun toplam süresi.
  void update({
    required bool playing,
    Duration? position,
    Duration? duration,
  }) {
    if (_closed) return;
    if (playing && AppActivity.foreground.value) {
      if (!_sw.isRunning) _sw.start();
    } else if (_sw.isRunning) {
      _sw.stop();
    }
    if (position != null) {
      final p = position.inMilliseconds / 1000 - startSec;
      if (p > _max) _max = p;
    }
    if (endSec > startSec) {
      _duration = (endSec - startSec).toDouble();
    } else if (duration != null && duration > Duration.zero) {
      _duration = duration.inMilliseconds / 1000 - startSec;
    }
    // Döngülü oynatıcıda bitiş olayı gelmez: sona yaklaşıldıysa bitti say.
    if (_duration > 0 && _max >= _duration - 0.5) _completed = true;
  }

  /// Video sonuna kadar izlendi.
  void complete() {
    if (_closed) return;
    _completed = true;
    if (_duration > 0 && _max < _duration) _max = _duration;
    if (_sw.isRunning) _sw.stop();
  }

  /// Gönderir ve kapatır (oynatıcı dispose'u ya da sıradaki videoya geçiş).
  void close() {
    if (_closed) return;
    _sw.stop();
    _send();
    _closed = true;
    AppActivity.foreground.removeListener(_onForeground);
  }

  void _onForeground() {
    if (_closed) return;
    if (!AppActivity.foreground.value) {
      _sw.stop();
      _send();
    }
  }

  static String? _version;

  Future<void> _send() async {
    final watched = _sw.elapsedMilliseconds / 1000;
    // Bir saniyeden az ya da son gönderimden bu yana değişmemişse yollanmaz.
    if (watched < 1 || watched == _sent) return;
    _sent = watched;
    try {
      if (Supabase.instance.client.auth.currentUser == null) return;
      if (_version == null && !kIsWeb) {
        final info = await PackageInfo.fromPlatform();
        _version = '${info.version}+${info.buildNumber}';
      }
      await Supabase.instance.client.rpc(
        'clip_watch_log',
        params: {
          'p_id': _id,
          'p_ref': ref,
          'p_source': source,
          'p_surface': surface,
          'p_watched': double.parse(watched.toStringAsFixed(1)),
          'p_max': double.parse(max(0.0, _max).toStringAsFixed(1)),
          'p_duration': double.parse(max(0.0, _duration).toStringAsFixed(1)),
          'p_completed': _completed,
          'p_platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
          'p_version': ?_version,
        },
      );
    } catch (e) {
      debugPrint('clip_watch_log: $e');
    }
  }

  static final _rnd = Random.secure();

  /// Rastgele UUID v4.
  static String _uuid() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }
}
