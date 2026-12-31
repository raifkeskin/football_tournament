import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'kura_sounds.dart';

/// Kura spikeri: ağaç başına bir kez üretilen kısa sesler
/// (`tools/kura_voice/ses_uret.py` → depo `kura/<ağaç>/manifest.json`).
///
/// Manifest yoksa hiçbir şey yapmaz (çoğu ağaç). Manifest silinirse ses,
/// uygulama güncellemesi olmadan kapanır.
///
/// Anahtarlar: `fill:<torba>`, `pool:<torba>`, `team:<takım>`, `card:<kart>`,
/// `pair:<ev>:<deplasman>`. Sesi olmayan anahtar sessizce atlanır.
class KuraVoice {
  KuraVoice(this.bracketId);

  final String bracketId;

  final Map<String, Uint8List> _clips = {};
  final List<_Line> _queue = [];
  AudioPlayer? _player;
  Completer<void>? _cur;
  bool _loading = false;
  bool _loaded = false;
  bool _closed = false;
  bool _running = false;
  int _gen = 0;

  bool has(String key) => _clips.containsKey(key);

  /// Sesler önceden indirilir (çalarken gecikme olmasın). Ses kapalıyken
  /// çağrılmaz: sessiz izleyici indirmez.
  Future<void> load() async {
    if (_loading || _loaded || _closed) return;
    _loading = true;
    try {
      final bucket = Supabase.instance.client.storage.from('kura');
      final root = bucket.getPublicUrl('');
      final minute = DateTime.now().millisecondsSinceEpoch ~/ 60000;
      final r = await http.get(
        Uri.parse(
          '${bucket.getPublicUrl('$bracketId/manifest.json')}?t=$minute',
        ),
      );
      // Yanıt geldi (manifest yoksa da): yeniden sorulmaz.
      _loaded = true;
      if (r.statusCode != 200) return;
      final m = jsonDecode(utf8.decode(r.bodyBytes));
      if (m is! Map) return;
      final base = m['base'];
      final clips = m['clips'];
      // Yalnız kendi depomuzdan ses çalınır.
      if (base is! String || !base.startsWith(root) || clips is! Map) return;
      final v = '${m['v'] ?? 1}';
      final list = [
        for (final e in clips.entries)
          if (e.value is String) MapEntry('${e.key}', e.value as String),
      ];
      // Sıra manifestteki gibi: önce torba sesleri, sonra takımlar, eşleşmeler.
      for (var i = 0; i < list.length && !_closed; i += 6) {
        await Future.wait([
          for (final e in list.skip(i).take(6))
            _fetch(e.key, '$base${e.value}?v=$v'),
        ]);
      }
    } catch (_) {
      // Ağ hatası: ses yok, kura sessiz sürer.
    } finally {
      _loading = false;
    }
  }

  Future<void> _fetch(String key, String url) async {
    try {
      final r = await http.get(Uri.parse(url));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
        _clips[key] = r.bodyBytes;
      }
    } catch (_) {}
  }

  /// [keys] sırayla söylenir ([delay] sonra). Önceki konuşma sürüyorsa
  /// arkasına eklenir; [within] içinde başlayamazsa (ekran geride) atlanır.
  void say(
    List<String> keys, {
    Duration delay = Duration.zero,
    Duration within = const Duration(seconds: 2),
  }) {
    if (_closed || !KuraSounds.instance.on.value) return;
    final ks = [
      for (final k in keys)
        if (_clips.containsKey(k)) k,
    ];
    if (ks.isEmpty) return;
    final at = DateTime.now().add(delay);
    _queue.add(_Line(ks, at, at.add(within)));
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    final gen = _gen;
    try {
      while (_queue.isNotEmpty && !_closed && gen == _gen) {
        final line = _queue.removeAt(0);
        final wait = line.at.difference(DateTime.now());
        if (wait > Duration.zero) await Future<void>.delayed(wait);
        if (gen != _gen || _closed) break;
        if (DateTime.now().isAfter(line.until)) continue;
        for (var i = 0; i < line.keys.length; i++) {
          if (gen != _gen || _closed || !KuraSounds.instance.on.value) break;
          if (i > 0) {
            await Future<void>.delayed(const Duration(milliseconds: 90));
          }
          await _play(_clips[line.keys[i]]!);
        }
      }
    } finally {
      _running = false;
      // Durdurulurken yeni satır geldiyse.
      if (_queue.isNotEmpty && !_closed) unawaited(_run());
    }
  }

  Future<AudioPlayer> _make() async {
    final p = AudioPlayer();
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        // Ses odağı istemez: efekt (alkış, uçuş) başlayınca spiker susmasın.
        await p.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              contentType: AndroidContentType.speech,
              audioFocus: AndroidAudioFocus.none,
            ),
          ),
        );
      }
    } catch (_) {}
    return p;
  }

  Future<void> _play(Uint8List bytes) async {
    final done = Completer<void>();
    _cur = done;
    StreamSubscription<void>? sub;
    try {
      final p = _player ??= await _make();
      sub = p.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      await p.play(BytesSource(bytes, mimeType: 'audio/mpeg'));
      await done.future.timeout(const Duration(seconds: 8));
    } catch (_) {
      // Çalınamadı (tarayıcı izni vb.): sıradakine geç.
    } finally {
      await sub?.cancel();
      if (identical(_cur, done)) _cur = null;
    }
  }

  /// Konuşmayı keser, sırayı boşaltır (ekran atladı / ses kapandı).
  void stop() {
    _gen++;
    _queue.clear();
    final c = _cur;
    if (c != null && !c.isCompleted) c.complete();
    final p = _player;
    if (p != null) unawaited(p.stop().catchError((_) {}));
  }

  void dispose() {
    stop();
    _closed = true;
    final p = _player;
    _player = null;
    if (p != null) unawaited(p.dispose().catchError((_) {}));
  }
}

class _Line {
  _Line(this.keys, this.at, this.until);

  final List<String> keys;
  final DateTime at;
  final DateTime until;
}
