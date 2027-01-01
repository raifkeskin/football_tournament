import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../web_safe_image.dart';
import 'news_photo_faces_stub.dart'
    if (dart.library.io) 'news_photo_faces_io.dart';

/// Haber fotoğraf alanının standart en/boy oranı (kart ve akış). Bütün
/// tasarım ailelerinde aynı; dikey / yatay fotoğraf alanı değiştirmez.
const double kNewsPhotoAspect = 3 / 2;

/// Fotoğraftaki yüzlerin kapladığı bölge (fotoğrafın oranı olarak, 0–1).
class NewsPhotoFaces {
  const NewsPhotoFaces(this.top, this.bottom, this.left, this.right, this.face);

  /// Yüz bulunamadı (sabit kural uygulanır).
  static const none = NewsPhotoFaces(-1, -1, -1, -1, 0);

  final double top, bottom, left, right;

  /// Tipik (ortanca) yüz yüksekliği.
  final double face;

  bool get isNone => face <= 0;

  /// Arkadaki küçük yüzler (tribün, yoldan geçen) sayılmaz: ortanca
  /// yüzün %45'inden küçükler atılır.
  static NewsPhotoFaces fromBoxes(List<Rect> boxes, double w, double h) {
    final hs = [for (final b in boxes) b.height]..sort();
    final med = hs[hs.length ~/ 2];
    final keep = [
      for (final b in boxes)
        if (b.height >= med * 0.45) b,
    ];
    double mn(Iterable<double> v) => v.reduce(math.min);
    double mx(Iterable<double> v) => v.reduce(math.max);
    return NewsPhotoFaces(
      mn(keep.map((b) => b.top)) / h,
      mx(keep.map((b) => b.bottom)) / h,
      mn(keep.map((b) => b.left)) / w,
      mx(keep.map((b) => b.right)) / w,
      med / h,
    );
  }

  List<double> toJson() => [top, bottom, left, right, face];

  static NewsPhotoFaces? fromJson(Object? j) {
    if (j is! List || j.length != 5) return null;
    final v = [for (final x in j) (x as num).toDouble()];
    return NewsPhotoFaces(v[0], v[1], v[2], v[3], v[4]);
  }
}

/// Yüz bölgeleri: bellekte + telefonda (fotoğraf başına bir kez bulunur).
class _FaceStore {
  static const _key = 'news_photo_faces_v1';
  static const _max = 400;

  static final Map<String, NewsPhotoFaces> _mem = {};
  static final Map<String, Future<NewsPhotoFaces?>> _jobs = {};
  static final ValueNotifier<int> changed = ValueNotifier(0);
  static Future<void>? _loading;
  static Future<void> _queue = Future.value();

  static NewsPhotoFaces? cached(String url) => _mem[url];

  static Future<void> _load() => _loading ??= () async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((k, v) {
        final f = NewsPhotoFaces.fromJson(v);
        if (f != null) _mem.putIfAbsent(k, () => f);
      });
      changed.value++;
    } catch (_) {}
  }();

  static Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      // Son eklenenler kalır.
      final entries = _mem.entries.toList();
      final keep = entries.length > _max
          ? entries.sublist(entries.length - _max)
          : entries;
      await p.setString(
        _key,
        jsonEncode({for (final e in keep) e.key: e.value.toJson()}),
      );
    } catch (_) {}
  }

  /// Yüzleri bul (sırayla, aynı anda tek fotoğraf).
  static void ensure(String url) {
    if (_mem.containsKey(url) || _jobs.containsKey(url)) return;
    _jobs[url] = () async {
      await _load();
      if (_mem.containsKey(url)) return _mem[url];
      final done = Completer<NewsPhotoFaces?>();
      _queue = _queue.then((_) async {
        try {
          done.complete(await detectNewsPhotoFaces(url));
        } catch (_) {
          done.complete(null);
        }
      });
      final f = await done.future;
      if (f != null) {
        _mem[url] = f;
        changed.value++;
        unawaited(_save());
      }
      return f;
    }();
  }
}

/// Bütün haber fotoğrafları: alanı doldurur (kenarda boşluk yok), kırpmayı
/// yüzlere göre yapar; kafalar kesilmez, kadro sığmıyorsa önce ayaklar
/// kesilir. Yüz yoksa (ya da web'de) dikey fotoğraf çoğunlukla alttan,
/// yatay ortadan kırpılır.
class NewsPhoto extends StatefulWidget {
  const NewsPhoto({super.key, required this.url});

  final String url;

  @override
  State<NewsPhoto> createState() => _NewsPhotoState();
}

class _NewsPhotoState extends State<NewsPhoto> {
  String get _u => widget.url.trim();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant NewsPhoto old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _start();
  }

  void _start() {
    if (_u.isEmpty) return;
    if (webSafeImageAspectCached(_u) == null) {
      webSafeImageAspect(_u).then((_) {
        if (mounted) setState(() {});
      });
    }
    _FaceStore.ensure(_u);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _FaceStore.changed,
      builder: (context, _, _) => LayoutBuilder(
        builder: (context, c) {
          final a = newsPhotoAlignment(
            imageAspect: webSafeImageAspectCached(_u),
            boxW: c.maxWidth,
            boxH: c.maxHeight,
            faces: _FaceStore.cached(_u),
          );
          return WebSafeImage(url: _u, fit: BoxFit.cover, alignment: a);
        },
      ),
    );
  }
}

/// Kırpma hizası. Kutu içine "cover" sığan fotoğrafın görünen penceresi
/// yüzlere göre yerleşir: dikeyde kafaların üstünde saç payı, pencerenin
/// ~%12'si boşluk; altı (gövde, ayak) sığdığı kadar. Kafaların hepsi
/// sığmazsa yüzler ortalanır. Yatayda yüzler ortalanır.
Alignment newsPhotoAlignment({
  required double? imageAspect,
  required double boxW,
  required double boxH,
  NewsPhotoFaces? faces,
}) {
  final fallback = (imageAspect ?? 1.5) < 1
      ? const Alignment(0, -0.4)
      : Alignment.center;
  if (imageAspect == null ||
      faces == null ||
      faces.isNone ||
      !boxW.isFinite ||
      !boxH.isFinite ||
      boxW <= 0 ||
      boxH <= 0) {
    return fallback;
  }
  final boxAspect = boxW / boxH;
  // Görünen pencere (fotoğrafın oranı olarak).
  final vh = math.min(1.0, imageAspect / boxAspect);
  final vw = math.min(1.0, boxAspect / imageAspect);

  double y = 0;
  if (vh < 1) {
    final headTop = math.max(0.0, faces.top - faces.face * 0.6);
    final need = faces.bottom + faces.face * 0.15;
    double start;
    if (need - headTop > vh) {
      start = (headTop + need) / 2 - vh / 2;
    } else {
      start = headTop - vh * 0.12;
      if (start + vh < need) start = need - vh;
      if (start > headTop) start = headTop;
    }
    start = start.clamp(0.0, 1 - vh);
    y = start / (1 - vh) * 2 - 1;
  }
  double x = 0;
  if (vw < 1) {
    final mid = (faces.left + faces.right) / 2;
    final start = (mid - vw / 2).clamp(0.0, 1 - vw);
    x = start / (1 - vw) * 2 - 1;
  }
  return Alignment(x, y);
}
