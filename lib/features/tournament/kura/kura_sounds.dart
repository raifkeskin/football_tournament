import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kura sesleri (assets/sounds/kura_*.mp3): küre karışırken hava + top
/// tıkırtısı, top çıkışı, davul, açılış (patlama + çan + alkış), kart.
///
/// Web'de tarayıcı ilk dokunuştan önce ses çalmaya izin vermez: izleyici
/// "Sesi Aç" der (ya da yetkili ilk düğmeye basar).
class KuraSounds {
  KuraSounds._();

  static final instance = KuraSounds._();

  static const _files = {
    'mix': 'sounds/kura_mix.mp3',
    'tick': 'sounds/kura_tick.mp3',
    'drop': 'sounds/kura_drop.mp3',
    'whoosh': 'sounds/kura_whoosh.mp3',
    'fly': 'sounds/kura_fly.mp3',
    'roll': 'sounds/kura_roll.mp3',
    'reveal': 'sounds/kura_reveal.mp3',
    'thud': 'sounds/kura_thud.mp3',
    'finale': 'sounds/kura_finale.mp3',
  };

  static const _volume = {
    'mix': 0.55,
    'tick': 0.45,
    'drop': 0.5,
    'whoosh': 0.5,
    'fly': 0.45,
    'roll': 0.6,
    'reveal': 0.9,
    'thud': 0.7,
    'finale': 0.9,
  };

  static const _prefKey = 'kura_sound_on';

  /// Ses açık mı (kullanıcı tercihi; web'de varsayılan kapalı).
  final ValueNotifier<bool> on = ValueNotifier(!kIsWeb);

  final Map<String, List<AudioPlayer>> _players = {};
  final Map<String, int> _next = {};
  AudioPlayer? _mix;
  bool _loaded = false;

  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_prefKey);
      // Web: kayıtlı tercih olsa da tarayıcı ilk dokunuşu bekler.
      if (saved != null && !kIsWeb) on.value = saved;
    } catch (_) {}
    try {
      await AudioCache.instance.loadAll(_files.values.toList());
    } catch (_) {}
  }

  /// Kullanıcı sesi kendisi açtı / kapattı (otomatik açılmaz).
  bool chosen = false;

  Future<void> setOn(bool v, {bool byUser = true}) async {
    if (byUser) chosen = true;
    on.value = v;
    if (!v) await stopMix();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, v);
    } catch (_) {}
    // Web: dokunuşla sesi aç (tarayıcı kilidi açılır).
    if (v) unawaited(play('tick', volume: 0.2));
  }

  Future<AudioPlayer> _player(String name) async {
    final list = _players.putIfAbsent(name, () => []);
    // Aynı ses üst üste çalabilsin (tıkırtı): en çok 3 oynatıcı.
    final cap = name == 'tick' || name == 'drop' ? 3 : 1;
    if (list.length < cap) {
      final p = AudioPlayer();
      try {
        await p.setReleaseMode(ReleaseMode.stop);
        if (!kIsWeb && (name == 'tick' || name == 'drop')) {
          await p.setPlayerMode(PlayerMode.lowLatency);
        }
      } catch (_) {}
      list.add(p);
      return p;
    }
    final i = (_next[name] ?? 0) % list.length;
    _next[name] = i + 1;
    return list[i];
  }

  Future<void> play(String name, {double volume = 1}) async {
    if (!on.value) return;
    final file = _files[name];
    if (file == null) return;
    try {
      final p = await _player(name);
      await p.stop();
      await p.play(
        AssetSource(file),
        volume: (volume * (_volume[name] ?? 1)).clamp(0.0, 1.0),
      );
    } catch (_) {
      // Tarayıcı izin vermedi / dosya yüklenemedi: sessiz devam.
    }
  }

  /// Küre karışırken (hava + top tıkırtısı).
  Future<void> startMix() async {
    if (!on.value) return;
    try {
      final p = _mix ??= AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(AssetSource(_files['mix']!), volume: _volume['mix']!);
    } catch (_) {}
  }

  Future<void> stopMix() async {
    final p = _mix;
    if (p == null) return;
    try {
      // Kısa kısılma (ani kesilme çıt sesi yapmasın).
      for (final v in const [0.35, 0.18, 0.06]) {
        await p.setVolume(v);
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }
      await p.stop();
    } catch (_) {}
  }

  Future<void> stopAll() async {
    await stopMix();
    for (final list in _players.values) {
      for (final p in list) {
        try {
          await p.stop();
        } catch (_) {}
      }
    }
  }
}
