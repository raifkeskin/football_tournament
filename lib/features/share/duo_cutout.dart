import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../../core/services/image_upload_service.dart';
import '../team/photos/cutout_maker_stub.dart'
    if (dart.library.io) '../team/photos/cutout_maker_io.dart';
import 'kapisma/kapisma_compose.dart';

// ---------------------------------------------------------------------------
// Karşı Karşıya afişinin dekupesi: seçilen fotoğrafın arka planı telefonda
// silinir (Dev Randevu'nun önden dekupesiyle aynı yol), yüz bulunur; afiş
// iki kafayı bu hizayla aynı boya ve aynı yüksekliğe getirir. Sonuç yalnız
// bellekte tutulur (kaydedilmez). Web'de dekupe yok → null.
// ---------------------------------------------------------------------------

/// Arka planı silinmiş görsel ve hizası.
@immutable
class DuoCut {
  const DuoCut(this.image, this.anchor);

  final MemoryImage image;
  final KapismaAnchor anchor;
}

/// Bu cihazda dekupe yapılabilir mi.
bool get duoCutSupported => debugDuoCut != null || cutoutSupported;

/// Test / önizleme: dekupe yerine bu kullanılır.
@visibleForTesting
Future<DuoCut?> Function(ImageProvider photo, String url)? debugDuoCut;

final Map<Object, Future<DuoCut?>> _cache = {};

/// [photo] fotoğrafının dekupesi (aynı fotoğraf bir kez işlenir). [url]
/// hazır fotoğrafın adresi; telefondan seçilende boş ([photo] bellekte).
Future<DuoCut?> duoCutOf(ImageProvider photo, String url) {
  final debug = debugDuoCut;
  if (debug != null) return debug(photo, url);
  if (!cutoutSupported) return Future.value();
  final Object key = url.isNotEmpty ? url : photo;
  return _cache.putIfAbsent(key, () async {
    try {
      final bytes = await _bytes(photo, url);
      if (bytes == null) return null;
      return await _cut(bytes);
    } catch (e) {
      debugPrint('Karşı Karşıya dekupesi yapılamadı: $e');
      return null;
    }
  });
}

Future<Uint8List?> _bytes(ImageProvider photo, String url) async {
  if (photo is MemoryImage) return photo.bytes;
  Future<Uint8List?> get(String u) async {
    try {
      final r = await http
          .get(Uri.parse(u))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) return r.bodyBytes;
    } catch (_) {}
    return null;
  }

  if (url.isEmpty) return null;
  final hd = SupabaseImageUploadService.hdUrl(url);
  return (hd != url ? await get(hd) : null) ?? await get(url);
}

/// Çalışma kopyası: uzun kenar en çok bu kadar (hız; afişte yeterli).
const _side = 1280;

({Uint8List jpeg, int w, int h})? _shrink(Uint8List bytes) {
  final d = img.decodeImage(bytes);
  if (d == null) return null;
  var im = img.bakeOrientation(d);
  final long = math.max(im.width, im.height);
  if (long > _side) {
    im = img.copyResize(
      im,
      width: im.width >= im.height ? _side : null,
      height: im.height > im.width ? _side : null,
      interpolation: img.Interpolation.average,
    );
  }
  return (
    jpeg: Uint8List.fromList(img.encodeJpg(im, quality: 92)),
    w: im.width,
    h: im.height,
  );
}

Future<DuoCut?> _cut(Uint8List bytes) async {
  final s = await compute(_shrink, bytes);
  if (s == null) return null;
  final face = await largestFaceBox(s.jpeg);
  final mask = await personMask(s.jpeg, s.w, s.h);
  if (mask == null) return null;
  final out = await compute(
    composeKapisma,
    KapismaCutInput(
      image: s.jpeg,
      mask: mask.$1,
      maskW: mask.$2,
      maskH: mask.$3,
      frontal: true,
      face: face,
    ),
  );
  final png = out.png, anchor = out.anchor;
  if (png == null || anchor == null) return null;
  return DuoCut(MemoryImage(png), anchor);
}
