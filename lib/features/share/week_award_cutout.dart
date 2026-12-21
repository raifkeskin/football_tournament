import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../../core/services/image_upload_service.dart';
import '../team/photos/cutout_maker_stub.dart'
    if (dart.library.io) '../team/photos/cutout_maker_io.dart';

/// Haftanın Enleri afişinin büyük dekupesi: seçilen fotoğrafın arka planı
/// telefonda silinir (Android ML Kit / iOS Vision; ücretsiz, fotoğraf
/// cihazdan çıkmaz). Kırpım yüze göre baş-omuz-gövde (genişlik yüzün 4
/// katı, yükseklik genişliğin 1,25 katı), en çok 840 px genişlik. Web'de
/// yok: afiş fotoğrafın kendisiyle çizilir.
class WeekAwardCutout {
  WeekAwardCutout._();

  static bool get supported => cutoutSupported;

  static final Map<String, Future<Uint8List?>> _jobs = {};

  /// [url] fotoğrafının dekupesi (PNG); üretilemezse null. Aynı fotoğraf
  /// bir kez işlenir.
  static Future<Uint8List?> make(String url) {
    final u = url.trim();
    if (!cutoutSupported || u.isEmpty) return Future.value(null);
    return _jobs[u] ??= _make(u);
  }

  static Future<Uint8List?> _make(String url) async {
    try {
      Uint8List? bytes;
      for (final src in {SupabaseImageUploadService.hdUrl(url), url}) {
        try {
          final r = await http.get(Uri.parse(src));
          if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
            bytes = r.bodyBytes;
            break;
          }
        } catch (_) {}
      }
      if (bytes == null) return null;
      final prep = await compute(_prepare, bytes);
      if (prep == null) return null;
      final (jpeg, w, h) = prep;
      final face = await largestFaceBox(jpeg);
      final mask = await personMask(jpeg, w, h);
      if (mask == null) return null;
      return await compute(
        composePosterCutout,
        PosterCutInput(
          jpeg: jpeg,
          mask: mask.$1,
          maskW: mask.$2,
          maskH: mask.$3,
          face: face,
        ),
      );
    } catch (e) {
      debugPrint('Afiş dekupesi yapılamadı: $e');
      return null;
    }
  }
}

/// Fotoğrafı düz (EXIF yönü uygulanmış) en çok 1400 px JPEG'e çevirir.
(Uint8List, int, int)? _prepare(Uint8List bytes) {
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final long = math.max(im.width, im.height);
  if (long > 1400) {
    im = img.copyResize(
      im,
      width: im.width >= im.height ? 1400 : null,
      height: im.height > im.width ? 1400 : null,
      interpolation: img.Interpolation.average,
    );
  }
  if (im.numChannels != 3) im = im.convert(numChannels: 3);
  return (img.encodeJpg(im, quality: 92), im.width, im.height);
}

class PosterCutInput {
  const PosterCutInput({
    required this.jpeg,
    required this.mask,
    required this.maskW,
    required this.maskH,
    this.face,
  });

  final Uint8List jpeg;

  /// 0–255 kişi maskesi (maskW × maskH; fotoğraftan farklı boyutta olabilir).
  final Uint8List mask;
  final int maskW, maskH;

  /// En büyük yüz [sol, üst, genişlik, yükseklik]; yoksa kişinin kutusu.
  final List<double>? face;
}

const _maxW = 840;

/// Saydam PNG; kişi ayrılamazsa null. Kırpım fotoğrafa sığmazsa dekupe
/// alt-ortaya oturur (gövde afişte alttan kesilmiş görünür, ortada
/// kalmaz).
Uint8List? composePosterCutout(PosterCutInput i) {
  final im = img.decodeJpg(i.jpeg);
  if (im == null || i.maskW <= 0 || i.maskH <= 0) return null;
  if (i.mask.length < i.maskW * i.maskH) return null;
  final w = im.width, h = im.height;

  // Maske fotoğraf boyutuna (çift doğrusal).
  final alpha = img.Image(width: w, height: h, numChannels: 1);
  final mw = i.maskW, mh = i.maskH;
  final sx = mw / w, sy = mh / h;
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y++) {
    final fy = ((y + 0.5) * sy - 0.5).clamp(0.0, mh - 1.0);
    final y0 = fy.floor(), y1 = math.min(y0 + 1, mh - 1);
    final ty = fy - y0;
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) * sx - 0.5).clamp(0.0, mw - 1.0);
      final x0 = fx.floor(), x1 = math.min(x0 + 1, mw - 1);
      final tx = fx - x0;
      final a =
          (i.mask[y0 * mw + x0] * (1 - tx) + i.mask[y0 * mw + x1] * tx) *
              (1 - ty) +
          (i.mask[y1 * mw + x0] * (1 - tx) + i.mask[y1 * mw + x1] * tx) * ty;
      final v = a.round().clamp(0, 255);
      if (v == 0) continue;
      alpha.setPixelR(x, y, v);
      if (v >= 128) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;

  // Kırpım: yüz maskede ise yüze göre, değilse kişinin kutusuna göre.
  double cw, left, top;
  final f = i.face;
  final faceIn =
      f != null &&
      alpha
              .getPixel(
                (f[0] + f[2] / 2).round().clamp(0, w - 1),
                (f[1] + f[3] / 2).round().clamp(0, h - 1),
              )
              .r >=
          128;
  if (faceIn) {
    cw = f[2] * 4.0;
    left = f[0] + f[2] / 2 - cw / 2;
    top = f[1] - f[3] * 0.8;
  } else {
    final bw = (maxX - minX + 1).toDouble();
    cw = bw * 1.1;
    left = (minX + maxX) / 2 - cw / 2;
    top = minY - cw * 0.05;
  }
  final ch = cw * 1.25;
  final l = left.clamp(0, w - 1).floor();
  final t = top.clamp(0, h - 1).floor();
  final r = (left + cw).clamp(1, w).ceil();
  final b = (top + ch).clamp(1, h).ceil();
  final cropW = r - l, cropH = b - t;
  if (cropW < 40 || cropH < 40) return null;

  // Kişi kırpımın en az %8'i olmalı.
  var sum = 0;
  for (var y = t; y < b; y += 2) {
    for (var x = l; x < r; x += 2) {
      sum += alpha.getPixel(x, y).r.toInt();
    }
  }
  final samples = ((cropW + 1) ~/ 2) * ((cropH + 1) ~/ 2);
  if (samples == 0 || sum / (255 * samples) < 0.08) return null;

  final s = math.min(1.0, _maxW / cw);
  final outW = (cw * s).round(), outH = (ch * s).round();
  final dw = (cropW * s).round().clamp(1, outW);
  final dh = (cropH * s).round().clamp(1, outH);
  final how = s < 1 ? img.Interpolation.average : img.Interpolation.linear;
  final color = img.copyResize(
    img.copyCrop(im, x: l, y: t, width: cropW, height: cropH),
    width: dw,
    height: dh,
    interpolation: how,
  );
  final a = img.copyResize(
    img.copyCrop(alpha, x: l, y: t, width: cropW, height: cropH),
    width: dw,
    height: dh,
    interpolation: how,
  );
  // Yatayda kırpımdaki yerinde; dikeyde alta oturur.
  final xOff = ((l - left) * s).round().clamp(0, outW - dw);
  final yOff = outH - dh;
  final out = img.Image(width: outW, height: outH, numChannels: 4);
  for (var y = 0; y < dh; y++) {
    for (var x = 0; x < dw; x++) {
      final av = a.getPixel(x, y).r.toInt();
      if (av == 0) continue;
      final c = color.getPixel(x, y);
      out.setPixelRgba(xOff + x, yOff + y, c.r, c.g, c.b, av);
    }
  }
  return img.encodePng(out, level: 6);
}
