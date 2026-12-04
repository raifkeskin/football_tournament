import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

// ---------------------------------------------------------------------------
// Kapışma görselinin saf Dart kısmı (ayrı iş parçacığında): üretilen yan
// profil görseli + kişi maskesi → kişinin çevresinden kırpılmış saydam PNG
// ve afişte hizalama için ölçüler. Görselde kişi SAĞA bakar.
// ---------------------------------------------------------------------------

/// Afişte hizalama (saydam PNG'ye göre 0..1): saçın üstü ([top], y), yüzün
/// ön kenarı ([front], x) ve baş yüksekliği ([len]: saçın üstünden boyun
/// girintisine, PNG yüksekliğine oranı). Kafalar bu ölçülerle aynı boya ve
/// aynı göz hizasına getirilir.
class KapismaAnchor {
  const KapismaAnchor({
    required this.top,
    required this.front,
    required this.len,
    required this.ar,
  });

  final double top;
  final double front;
  final double len;

  /// PNG'nin en / boy oranı.
  final double ar;

  static KapismaAnchor? fromJson(Object? v) {
    if (v is! Map) return null;
    double? d(Object? x) => x is num ? x.toDouble() : double.tryParse('$x');
    final t = d(v['top']), f = d(v['front']), l = d(v['len']), a = d(v['ar']);
    if (t == null || f == null || l == null || a == null) return null;
    if (l <= 0 || a <= 0) return null;
    return KapismaAnchor(top: t, front: f, len: l, ar: a);
  }

  Map<String, double> toJson() => {
    'top': top,
    'front': front,
    'len': len,
    'ar': ar,
  };
}

class KapismaCutInput {
  const KapismaCutInput({
    required this.image,
    required this.mask,
    required this.maskW,
    required this.maskH,
    this.mirror = false,
    this.frontal = false,
    this.face,
  });

  /// Önden dekupe (yüz bulunamazsa hiza kişinin ortasından).
  final bool frontal;

  /// Sola bakan görsel: işlemeden önce aynalanır (kayıt hep sağa bakar;
  /// afiş deplasman tarafında geri çevirir, yazılar düz kalır).
  final bool mirror;

  /// Önden dekupe: yüz kutusu [sol, üst, genişlik, yükseklik] (piksel);
  /// verilirse hiza yüze göre (front = yüz ortası, len = saç üstü → çene).
  final List<double>? face;

  /// Üretilen görsel (JPEG / PNG).
  final Uint8List image;

  /// 0–255 kişi maskesi, satır satır (maskW × maskH; görselden farklı
  /// boyutta olabilir).
  final Uint8List mask;
  final int maskW, maskH;
}

class KapismaCutOutput {
  const KapismaCutOutput({this.png, this.anchor, this.fail});

  final Uint8List? png;
  final KapismaAnchor? anchor;

  /// Kullanılamama nedeni (kullanıcıya gösterilir).
  final String? fail;
}

const kapismaNoPerson =
    'Kişi arka plandan ayrılamadı; görseli yeniden hazırlayın.';

KapismaCutOutput composeKapisma(KapismaCutInput i) {
  final decoded = img.decodeImage(i.image);
  if (decoded == null) {
    return const KapismaCutOutput(fail: 'Görsel açılamadı.');
  }
  var src = decoded.convert(numChannels: 4);
  if (i.mirror) src = img.flipHorizontal(src);
  final w = src.width, h = src.height;
  if (i.maskW <= 0 || i.maskH <= 0 || i.mask.length < i.maskW * i.maskH) {
    return const KapismaCutOutput(fail: kapismaNoPerson);
  }

  // Maske görsel boyutuna (çift doğrusal) örneklenir; kenarlar hafifçe
  // sıkılaştırılır (gri zeminden kalan hale azalır).
  final alpha = Uint8List(w * h);
  final mw = i.maskW, mh = i.maskH;
  final sx = mw / w, sy = mh / h;
  for (var y = 0; y < h; y++) {
    final fy = ((y + 0.5) * sy - 0.5).clamp(0.0, mh - 1.0);
    final y0 = fy.floor(), y1 = math.min(y0 + 1, mh - 1);
    final ty = fy - y0;
    for (var x = 0; x < w; x++) {
      final fx = ((x + 0.5) * sx - 0.5).clamp(0.0, mw - 1.0);
      final x0 = fx.floor(), x1 = math.min(x0 + 1, mw - 1);
      final tx = fx - x0;
      // Aynalanmış görselde maske de aynalı okunur.
      final ax0 = i.mirror ? mw - 1 - x0 : x0;
      final ax1 = i.mirror ? mw - 1 - x1 : x1;
      final a =
          (i.mask[y0 * mw + ax0] * (1 - tx) + i.mask[y0 * mw + ax1] * tx) *
              (1 - ty) +
          (i.mask[y1 * mw + ax0] * (1 - tx) + i.mask[y1 * mw + ax1] * tx) * ty;
      final v = ((a - 30) * 1.15).round();
      alpha[y * w + x] = v < 0 ? 0 : (v > 255 ? 255 : v);
    }
  }

  // Satır ölçüleri (dolu = alfa ≥ 128) ve kırpım kutusu (alfa ≥ 24).
  final rowMax = List<int>.filled(h, -1);
  final rowCount = List<int>.filled(h, 0);
  var total = 0;
  var bx0 = w, by0 = h, bx1 = -1, by1 = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final a = alpha[row + x];
      if (a >= 24) {
        if (x < bx0) bx0 = x;
        if (x > bx1) bx1 = x;
        if (y < by0) by0 = y;
        if (y > by1) by1 = y;
      }
      if (a >= 128) {
        rowCount[y]++;
        rowMax[y] = x;
        total++;
      }
    }
  }
  if (total < w * h * 0.03 || bx1 < 0) {
    return const KapismaCutOutput(fail: kapismaNoPerson);
  }

  // Saçın üstü: yeterince dolu ilk satır.
  final minRun = math.max(3, (w * 0.01).round());
  var top = -1;
  for (var y = 0; y < h; y++) {
    if (rowCount[y] >= minRun) {
      top = y;
      break;
    }
  }
  if (top < 0) return const KapismaCutOutput(fail: kapismaNoPerson);

  // Önden dekupe: hiza yüz kutusundan (yüz ortası, saç üstü → çene); yüz
  // bulunamadıysa kişinin ortası ve kişi boyunun 0,42'si.
  final face = i.face;
  if (i.frontal && (face == null || face.length != 4)) {
    final pad = (w * 0.01).round();
    final cx0 = math.max(0, bx0 - pad), cy0 = math.max(0, by0 - pad);
    final cx1 = math.min(w - 1, bx1 + pad), cy1 = math.min(h - 1, by1 + pad);
    final cw = cx1 - cx0 + 1, ch = cy1 - cy0 + 1;
    return KapismaCutOutput(
      png: _png(src, alpha, w, cx0, cy0, cw, ch),
      anchor: KapismaAnchor(
        top: (top - cy0) / ch,
        front: ((bx0 + bx1) / 2 - cx0) / cw,
        len: 0.42,
        ar: cw / ch,
      ),
    );
  }
  if (face != null && face.length == 4) {
    final pad = (w * 0.01).round();
    final cx0 = math.max(0, bx0 - pad), cy0 = math.max(0, by0 - pad);
    final cx1 = math.min(w - 1, bx1 + pad), cy1 = math.min(h - 1, by1 + pad);
    final cw = cx1 - cx0 + 1, ch = cy1 - cy0 + 1;
    final chin = face[1] + face[3];
    final headH = chin - top;
    if (headH <= ch * 0.08) {
      return const KapismaCutOutput(fail: kapismaNoPerson);
    }
    return KapismaCutOutput(
      png: _png(src, alpha, w, cx0, cy0, cw, ch),
      anchor: KapismaAnchor(
        top: (top - cy0) / ch,
        front: (face[0] + face[2] / 2 - cx0) / cw,
        len: headH / ch,
        ar: cw / ch,
      ),
    );
  }

  // Yüzün ön kenarı: üstten 0,32 boy içinde en sağdaki nokta (burun / alın).
  final zoneEnd = math.min(h - 1, top + (h * 0.32).round());
  var front = -1, frontY = top;
  for (var y = top; y <= zoneEnd; y++) {
    if (rowMax[y] > front) {
      front = rowMax[y];
      frontY = y;
    }
  }
  if (front < 0) return const KapismaCutOutput(fail: kapismaNoPerson);

  // Baş yüksekliği: ön kenardan aşağı, ön kenarın en geride kaldığı satır
  // (çene altı / boyun girintisi; aşağıda göğüs yeniden öne çıkar).
  // Bulunamazsa ya da olağan dışıysa görselin 0,45'i.
  final neckEnd = math.min(h - 1, top + (h * 0.60).round());
  var neckY = -1, neckX = 1 << 30;
  for (var y = frontY; y <= neckEnd; y++) {
    if (rowCount[y] > 0 && rowMax[y] < neckX) {
      neckX = rowMax[y];
      neckY = y;
    }
  }
  var headH = neckY - top;
  final atEdge = neckY >= neckEnd - (h * 0.02).round();
  if (neckY < 0 || atEdge || headH < h * 0.25 || headH > h * 0.65) {
    headH = (h * 0.45).round();
  }

  // Kırpım: kişinin çevresi + az pay.
  final pad = (w * 0.01).round();
  final cx0 = math.max(0, bx0 - pad), cy0 = math.max(0, by0 - pad);
  final cx1 = math.min(w - 1, bx1 + pad), cy1 = math.min(h - 1, by1 + pad);
  final cw = cx1 - cx0 + 1, ch = cy1 - cy0 + 1;
  final png = _png(src, alpha, w, cx0, cy0, cw, ch);
  return KapismaCutOutput(
    png: png,
    anchor: KapismaAnchor(
      top: (top - cy0) / ch,
      front: (front - cx0) / cw,
      len: headH / ch,
      ar: cw / ch,
    ),
  );
}

/// Görselin [cx0, cy0, cw, ch] kutusu, maskeyle saydam PNG.
Uint8List _png(
  img.Image src,
  Uint8List alpha,
  int w,
  int cx0,
  int cy0,
  int cw,
  int ch,
) {
  final rgba = src.getBytes(order: img.ChannelOrder.rgba);
  final out = Uint8List(cw * ch * 4);
  for (var y = 0; y < ch; y++) {
    final sRow = (cy0 + y) * w;
    for (var x = 0; x < cw; x++) {
      final si = sRow + cx0 + x;
      final o = (y * cw + x) * 4;
      out[o] = rgba[si * 4];
      out[o + 1] = rgba[si * 4 + 1];
      out[o + 2] = rgba[si * 4 + 2];
      out[o + 3] = alpha[si];
    }
  }
  return img.encodePng(
    img.Image.fromBytes(
      width: cw,
      height: ch,
      bytes: out.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    ),
    level: 6,
  );
}
