import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Anlık dekupenin saf Dart kısmı (arka planda, ayrı iş parçacığında):
/// küçültülmüş portre + kişi maskesi + yüz kutusu → dizilişteki 192×240
/// saydam PNG. Kırpım Mac betiğiyle aynı (tool/cutout/cut.swift): genişlik
/// yüzün 2,9 katı, yükseklik genişliğin 1,25 katı, üst kenar yüzün üstünden
/// 0,55 yüz boyu yukarıda; fotoğrafa sığdırılır, alt-ortaya oturur.
class CutoutInput {
  const CutoutInput({
    required this.jpeg,
    required this.mask,
    required this.maskW,
    required this.maskH,
    required this.face,
    required this.srcScale,
  });

  /// Küçültülmüş portre (maske ve yüz kutusu bu boyuta göre).
  final Uint8List jpeg;

  /// 0–255 maske, satır satır yukarıdan aşağı (maskW × maskH).
  final Uint8List mask;
  final int maskW, maskH;

  /// En büyük yüzün kutusu: [sol, üst, genişlik, yükseklik] (piksel).
  final List<double> face;

  /// Asıl kırpımın küçültülmüş portreye oranı (kaynak çözünürlüğü için).
  final double srcScale;
}

class CutoutOutput {
  const CutoutOutput({
    this.png,
    this.fail,
    this.coverage = 0,
    this.srcPx = 0,
  });

  /// 192×240 saydam PNG; dekupe kullanılamıyorsa null.
  final Uint8List? png;

  /// Kullanılamama nedeni (kullanıcıya gösterilir).
  final String? fail;

  /// Kişinin fotoğrafı kaplama oranı (0–1).
  final double coverage;

  /// Kırpımın asıl fotoğraftaki genişliği (Mac betiğinde en az 80 px).
  final int srcPx;
}

const cutoutW = 192, cutoutH = 240;

/// Arka plan ayrılamayan fotoğraflar.
const cutoutNoPerson =
    'Kişi arka plandan ayrılamadı. Düz bir duvarın önünde, yüzü ışığa '
    'dönük tekrar çek.';
const cutoutNoBackground =
    'Arka plan ayrılamadı. Düz, sade bir zeminin önünde tekrar çek.';
const cutoutFaceMissing =
    'Dekupede yüz eksik kaldı. Yüzün gölgede olmasın; tekrar çek.';
const cutoutTooSmall = 'Fotoğraf çok küçük; yaklaşıp tekrar çek.';

CutoutOutput composeCutout(CutoutInput i) {
  final decoded = img.decodeJpg(i.jpeg);
  if (decoded == null || i.maskW <= 0 || i.maskH <= 0) {
    return const CutoutOutput(fail: cutoutNoPerson);
  }
  if (i.mask.length < i.maskW * i.maskH) {
    return const CutoutOutput(fail: cutoutNoPerson);
  }
  final im = decoded.numChannels == 3 ? decoded : decoded.convert(numChannels: 3);
  final w = im.width, h = im.height;

  // Kaplama: kişi fotoğrafın ne kadarında (çok az → ayrılamadı, neredeyse
  // tamamı → arka plan da kişi sanıldı).
  var sum = 0;
  final n = i.maskW * i.maskH;
  for (var k = 0; k < n; k++) {
    sum += i.mask[k];
  }
  final coverage = sum / (255 * n);
  if (coverage < 0.06) {
    return CutoutOutput(fail: cutoutNoPerson, coverage: coverage);
  }
  if (coverage > 0.97) {
    return CutoutOutput(fail: cutoutNoBackground, coverage: coverage);
  }

  // Maske fotoğrafın boyutuna getirilir.
  var m = img.Image.fromBytes(
    width: i.maskW,
    height: i.maskH,
    bytes: i.mask.buffer,
    bytesOffset: i.mask.offsetInBytes,
    numChannels: 1,
  );
  if (m.width != w || m.height != h) {
    m = img.copyResize(
      m,
      width: w,
      height: h,
      interpolation: img.Interpolation.linear,
    );
  }

  final fl = i.face[0], ft = i.face[1], fw = i.face[2], fh = i.face[3];
  // Yüzün ortası maskede olmalı (yüz gölgede kalıp silinmesin).
  var inside = 0, total = 0;
  for (var y = ft + fh * 0.3; y < ft + fh * 0.7; y += 2) {
    for (var x = fl + fw * 0.3; x < fl + fw * 0.7; x += 2) {
      final xi = x.round(), yi = y.round();
      if (xi < 0 || yi < 0 || xi >= w || yi >= h) continue;
      total++;
      if (m.getPixel(xi, yi).r >= 128) inside++;
    }
  }
  if (total == 0 || inside / total < 0.7) {
    return CutoutOutput(fail: cutoutFaceMissing, coverage: coverage);
  }

  // Mac betiğiyle aynı kırpım (yukarı-aşağı koordinatlarda).
  final cw0 = fw * 2.9, ch0 = cw0 * 1.25;
  final left0 = fl + fw / 2 - cw0 / 2, top0 = ft - fh * 0.55;
  final l = left0.clamp(0, w - 1).floor();
  final t = top0.clamp(0, h - 1).floor();
  final r = (left0 + cw0).clamp(1, w).ceil();
  final b = (top0 + ch0).clamp(1, h).ceil();
  final cw = r - l, ch = b - t;
  if (cw < 2 || ch < 2) {
    return CutoutOutput(fail: cutoutFaceMissing, coverage: coverage);
  }
  final srcPx = (cw * i.srcScale).round();
  if (srcPx < 80) {
    return CutoutOutput(fail: cutoutTooSmall, coverage: coverage, srcPx: srcPx);
  }

  final s = (cutoutW / cw) < (cutoutH / ch) ? cutoutW / cw : cutoutH / ch;
  final dw = (cw * s).round().clamp(1, cutoutW);
  final dh = (ch * s).round().clamp(1, cutoutH);
  final xOff = ((cutoutW - dw) / 2).round();
  final yOff = cutoutH - dh;
  // Küçültmede ortalama (kırpık kenar olmasın), büyütmede doğrusal.
  final how = s < 1 ? img.Interpolation.average : img.Interpolation.linear;
  final color = img.copyResize(
    img.copyCrop(im, x: l, y: t, width: cw, height: ch),
    width: dw,
    height: dh,
    interpolation: how,
  );
  final alpha = img.copyResize(
    img.copyCrop(m, x: l, y: t, width: cw, height: ch),
    width: dw,
    height: dh,
    interpolation: how,
  );
  final out = img.Image(width: cutoutW, height: cutoutH, numChannels: 4);
  for (var y = 0; y < dh; y++) {
    for (var x = 0; x < dw; x++) {
      final a = alpha.getPixel(x, y).r.toInt();
      if (a == 0) continue;
      final c = color.getPixel(x, y);
      out.setPixelRgba(xOff + x, yOff + y, c.r, c.g, c.b, a);
    }
  }
  return CutoutOutput(
    png: img.encodePng(out, level: 6),
    coverage: coverage,
    srcPx: srcPx,
  );
}

/// Kontrol ekranının sonucu: dekupe, kullanılamama nedeni ve standart
/// uyarıları.
class InstantCutout {
  const InstantCutout({
    this.png,
    this.fail,
    this.unavailable = false,
    this.issues = const [],
    this.blocks = false,
  });

  /// Dizilişteki dekupe (192×240 saydam PNG).
  final Uint8List? png;

  /// Fotoğraftan kaynaklanan sorun (tekrar çekilmeli).
  final String? fail;

  /// Denetim bu cihazda şu an yapılamadı (fotoğrafın suçu değil).
  final bool unavailable;

  /// Profil standardının uyarıları (kadraj, bakış, gözler).
  final List<String> issues;

  /// Yüz yok ya da birden çok kişi: fotoğraf kullanılamaz.
  final bool blocks;
}
