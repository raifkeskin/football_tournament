import 'dart:math' as math;

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// Afiş ailesinin görünüşü
//
// Aile (Dalga, Çapraz…) yalnız görünüşü belirler: her afiş kendi yerleşimini
// korur, aileden yazı tipi, vurgu rengi, koyu bant rengi ve zemin süsü
// (Dalga'da alt dalgalar, Çapraz'da köşe şeritleri) alır. Görünüş yoksa
// (Klasik aile ya da seçilmemiş) afiş bugünkü gibi çizilir.
//
// Renkler turnuvanın renklerinden ailenin kuralıyla hesaplanır
// (`posterLookFor`, standings_poster_designs.dart).
// ---------------------------------------------------------------------------

/// Ailenin görünüşü.
@immutable
class PosterLook {
  const PosterLook({
    required this.style,
    required this.base,
    required this.l1,
    required this.l2,
    required this.l3,
    required this.navy,
    required this.deep,
    required this.accent,
    required this.soft,
    required this.gradient,
    required this.stripes,
    required TextStyle Function(String text, double size, Color color) font,
    this.fontScale = 1,
    TextStyle Function(TextStyle s)? body,
    this.bodyScale = 1,
  }) : _font = font,
       _body = body;

  /// Ailenin anahtarı (`poster_templates.spec.style`): dalga, capraz…
  final String style;

  /// Zemin (turnuvanın ana rengi, ailenin kuralıyla).
  final Color base;

  /// Zeminden açık tonlar (süs katmanları).
  final Color l1, l2, l3;

  /// Koyu bant ve en koyu ton.
  final Color navy, deep;

  /// Vurgu (çizgiler, VS, hafta yazısı).
  final Color accent;

  /// Zemin üstünde soluk yazı.
  final Color soft;

  /// Düz zeminli afişlerde arka plan renkleri (yukarıdan aşağı / çapraz).
  final List<Color> gradient;

  /// Çapraz şerit renkleri (açıktan koyuya 4 ton).
  final List<Color> stripes;

  final TextStyle Function(String text, double size, Color color) _font;

  /// Yazı tipinin göze aynı büyüklükte görünmesi için çarpan (Anton dar,
  /// Orbitron geniş).
  final double fontScale;

  final TextStyle Function(TextStyle s)? _body;

  /// Gövde yazı tipinin çarpanı (Barlow Condensed ile aynı göze görünsün).
  final double bodyScale;

  /// Bu büyüklükten (mantıksal piksel; afiş 360 genişlik) iri yazılar
  /// gövde değil başlık yazı tipiyle çizilir.
  static const double displayFrom = 26;

  bool get isDalga => style == 'dalga';
  bool get isCross => style == 'capraz';

  /// Başlık yazısı (MAÇ GÜNÜ, VS, saat…) ailenin yazı tipiyle.
  TextStyle display(
    String text,
    double size, {
    Color color = Colors.white,
    List<Shadow>? shadows,
    double? spacing,
    double height = 1,
  }) {
    final s = _font(text, size * fontScale, color);
    return s.copyWith(
      shadows: shadows,
      letterSpacing: spacing ?? s.letterSpacing,
      height: height,
      debugLabel: _mark,
    );
  }

  /// Gövde yazısı (takım adı, tarih, saha…): ailenin ikinci yazı tipi;
  /// boyut, renk, kalınlık ve gölge [s]'den kalır.
  TextStyle body(TextStyle s) {
    if (_done(s)) return s;
    final size = s.fontSize ?? 14;
    // İri yazı (başlık, skor, saat) ailenin başlık yazı tipiyle.
    if (size >= displayFrom) {
      // Çapraz'ın başlık yazı tipi geniş: yerine sığsın diye biraz küçük.
      final k = fontScale * (isCross ? 0.9 : 1);
      final d = _font('', size * k, s.color ?? Colors.white);
      return s.copyWith(
        fontFamily: d.fontFamily,
        fontFamilyFallback: d.fontFamilyFallback,
        fontWeight: d.fontWeight,
        fontStyle: FontStyle.normal,
        fontSize: size * k,
        debugLabel: _mark,
      );
    }
    final f = _body;
    if (f == null) return s;
    return f(
      s.copyWith(
        fontSize: (s.fontSize ?? 14) * bodyScale,
        fontStyle: FontStyle.normal,
      ),
    ).copyWith(debugLabel: _mark);
  }

  /// Ailenin yazı tipine çevrilmiş biçimin işareti (ikinci kez çevrilmez).
  static const _mark = 'posterLook';

  static bool _done(TextStyle s) => s.debugLabel?.contains(_mark) ?? false;

  /// Altın tonları (afişlerin bugünkü vurgusu) ailenin vurgu rengine döner.
  Color? _accentFor(Color? c) {
    if (c == null) return null;
    final h = HSVColor.fromColor(c);
    final gold =
        h.hue >= 32 && h.hue <= 58 && h.saturation >= 0.42 && h.value >= 0.6;
    return gold ? accent.withValues(alpha: c.a) : c;
  }

  /// [PosterText] için: henüz çevrilmemiş biçimi ailenin yazı tipine ve
  /// vurgu rengine çevirir.
  TextStyle restyle(TextStyle s) {
    if (_done(s)) return s;
    return body(s.copyWith(color: _accentFor(s.color)));
  }

  /// Ağaçta ailenin görünüşü varsa yazı ailenin yazı tipiyle (iri yazı
  /// başlık, küçük yazı gövde), yoksa [s] olduğu gibi.
  static TextStyle bodyOf(BuildContext context, TextStyle s) =>
      bodyOr(of(context), s);

  /// Ağaçta ailenin görünüşü varsa ailenin vurgu rengi, yoksa [c].
  static Color accentOf(BuildContext context, Color c) =>
      of(context)?.accent ?? c;

  /// [look] varsa gövde yazısı ailenin yazı tipiyle, yoksa [s] olduğu gibi.
  static TextStyle bodyOr(PosterLook? look, TextStyle s) =>
      look == null ? s : look.body(s);

  /// Küçük etiket (hafta…) ailenin rozetiyle: Dalga'da yuvarlak hap,
  /// Çapraz'da eğik kutu; yazı koyu bant renginde.
  Widget chip(String text, TextStyle s) {
    final t = Text(
      text,
      maxLines: 1,
      style: body(s).copyWith(color: navy, shadows: const []),
    );
    final pad = EdgeInsets.symmetric(
      horizontal: (s.fontSize ?? 12) * 0.7,
      vertical: (s.fontSize ?? 12) * 0.22,
    );
    if (isCross) {
      return Transform(
        transform: Matrix4.skewX(-0.32),
        alignment: Alignment.center,
        child: Container(
          padding: pad,
          color: accent,
          child: Transform(
            transform: Matrix4.skewX(0.32),
            alignment: Alignment.center,
            child: t,
          ),
        ),
      );
    }
    return Container(
      padding: pad,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: t,
    );
  }

  /// Etiket / bilgi kutusu ailenin biçimiyle: Dalga'da vurgu çerçeveli
  /// yuvarlak kapsül, Çapraz'da solunda vurgu şeridi olan eğik kutu.
  Widget box({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.symmetric(
      horizontal: 10,
      vertical: 5,
    ),
    double alpha = 0.78,
  }) {
    if (isCross) {
      return Transform(
        transform: Matrix4.skewX(-0.28),
        alignment: Alignment.center,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: navy.withValues(alpha: alpha),
            border: Border(left: BorderSide(color: accent, width: 3.5)),
          ),
          child: Transform(
            transform: Matrix4.skewX(0.28),
            alignment: Alignment.center,
            child: child,
          ),
        ),
      );
    }
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: navy.withValues(alpha: alpha),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.9), width: 1.2),
      ),
      child: child,
    );
  }

  /// [look] varsa [child] ailenin kutusunda, yoksa olduğu gibi.
  static Widget boxOr(PosterLook? look, Widget child, {EdgeInsets? padding}) =>
      look == null
      ? child
      : padding == null
      ? look.box(child: child)
      : look.box(child: child, padding: padding);

  /// Çok satırlı bilgi paneli: Dalga'da iri yuvarlak köşe, Çapraz'da kesik
  /// köşe; ikisinde de vurgu renginde çerçeve.
  ShapeDecoration panel({double alpha = 0.55}) => ShapeDecoration(
    color: navy.withValues(alpha: alpha),
    shape: isCross
        ? BeveledRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: accent.withValues(alpha: 0.85), width: 1.3),
          )
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: BorderSide(color: accent.withValues(alpha: 0.85), width: 1.3),
          ),
  );

  /// Düz zeminli afişin arka planı.
  Widget backdrop() => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: isCross ? const Alignment(-0.85, -1) : Alignment.topCenter,
        end: isCross ? const Alignment(0.85, 1) : Alignment.bottomCenter,
        colors: gradient,
      ),
    ),
  );

  /// Ağaçtaki görünüş (yoksa null: afiş bugünkü gibi).
  static PosterLook? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PosterLookScope>()?.look;

  /// Alttaki Lig Masası işaretinin üstüne eklenen boşluk: Dalga'da alt
  /// dalganın vurgu çizgisi yazıyla işaret arasından geçer.
  static double footGap(BuildContext context) =>
      of(context)?.isDalga == true ? 12 : 0;
}

/// Alt ağaçtaki afişlere ailenin görünüşünü verir.
class PosterLookScope extends InheritedWidget {
  const PosterLookScope({super.key, required this.look, required super.child});

  final PosterLook? look;

  @override
  bool updateShouldNotify(PosterLookScope old) => old.look != look;
}

/// Ailenin zemin süsü. [top] / [bottom]: üst ve alt süsler (Dalga'da üst
/// kıvrımlar ve alt dalgalar, Çapraz'da sağ üst ve sol alt şeritler).
/// [band]: yatay bant içi (Üst / Alt afişinin saat bandı).
class PosterLookDecor extends StatelessWidget {
  const PosterLookDecor({
    super.key,
    required this.look,
    this.top = true,
    this.bottom = true,
    this.band = false,
    this.opacity = 1,
    this.scale = 0.5,
  });

  final PosterLook look;
  final bool top;
  final bool bottom;
  final bool band;
  final double opacity;

  /// Süslerin ailenin kendi afişine göre büyüklüğü: kodla çizilen afişlerde
  /// yazılar alta kadar indiği için süs köşeye / alt kenara sıkışır.
  final double scale;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Opacity(
      opacity: opacity,
      child: CustomPaint(
        size: Size.infinite,
        painter: _DecorPainter(
          look,
          top: top,
          bottom: bottom,
          band: band,
          scale: scale,
        ),
      ),
    ),
  );
}

class _DecorPainter extends CustomPainter {
  _DecorPainter(
    this.look, {
    required this.top,
    required this.bottom,
    required this.band,
    required this.scale,
  });

  final PosterLook look;
  final bool top;
  final bool bottom;
  final bool band;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    if (look.isDalga) {
      if (band) {
        _dalgaBand(canvas, size);
      } else if (scale < 1) {
        _dalgaCompact(canvas, size);
      } else {
        _dalga(canvas, size);
      }
    } else if (look.isCross) {
      band ? _crossBand(canvas, size) : _cross(canvas, size);
    }
  }

  // Dalga: Dalga ailesinin zemin süsleri (template_styled.dart `_dalga`)
  // aynı ölçüyle; 540 genişlikli tuvalin pikseli.
  void _dalga(Canvas canvas, Size size) {
    final u = size.width / 540;
    final h = size.height;
    final k = scale;
    // Üst kıvrımlar sağ üst köşeye, alt dalgalar alt kenara doğru küçülür.
    Offset tp(double x, double y) =>
        Offset(size.width - (540 - x) * u * k, y * u * k);
    Offset bt(double x, double y) => Offset(x * u, h - (675 - y) * u * k);
    Path curve(
      Offset Function(double, double) p,
      List<double> pts, {
      bool closeTop = false,
      bool closeBottom = false,
    }) {
      final path = Path()..moveTo(p(pts[0], pts[1]).dx, p(pts[0], pts[1]).dy);
      for (var i = 2; i + 5 < pts.length; i += 6) {
        final a = p(pts[i], pts[i + 1]);
        final b = p(pts[i + 2], pts[i + 3]);
        final c = p(pts[i + 4], pts[i + 5]);
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
      }
      if (closeTop) {
        final e = p(540, 0);
        path
          ..lineTo(e.dx, e.dy)
          ..close();
      }
      if (closeBottom) {
        path
          ..lineTo(540 * u, h)
          ..lineTo(0, h)
          ..close();
      }
      return path;
    }

    if (top) {
      canvas.drawPath(
        curve(tp, [240, 0, 320, 90, 430, 40, 540, 130], closeTop: true),
        Paint()..color = look.l2,
      );
      canvas.drawPath(
        curve(tp, [350, 0, 415, 55, 480, 28, 540, 76], closeTop: true),
        Paint()..color = look.l3,
      );
    }
    if (!bottom) return;
    canvas.drawPath(
      curve(bt, [
        0, 540, 130, 488, 270, 585, 410, 528, //
        470, 505, 515, 514, 540, 500,
      ], closeBottom: true),
      Paint()..color = look.navy,
    );
    canvas.drawPath(
      curve(bt, [0, 605, 150, 563, 310, 643, 540, 583], closeBottom: true),
      Paint()..color = look.deep,
    );
    canvas.drawPath(
      curve(bt, [0, 573, 150, 520, 300, 618, 540, 546]),
      Paint()
        ..color = look.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * u * math.max(k, 0.6),
    );
    canvas.drawPath(
      curve(bt, [0, 591, 150, 538, 300, 636, 540, 564]),
      Paint()
        ..color = look.accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * u * math.max(k, 0.6),
    );
  }

  // Kodla çizilen afişlerde: alt kenarda ince dalga şeridi (Lig Masası
  // işareti koyu dalganın üstünde, vurgu çizgisi yazıyla işaret arasında),
  // sağ üstte küçük kıvrımlar. Ölçüler genişliğe göre (gönderi ve hikâyede
  // aynı piksel).
  void _dalgaCompact(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (top) {
      final u = w / 540 * scale;
      Offset tp(double x, double y) => Offset(w - (540 - x) * u, y * u);
      Path cap(List<double> p) {
        final a = tp(p[0], p[1]);
        return Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(
            tp(p[2], p[3]).dx,
            tp(p[2], p[3]).dy,
            tp(p[4], p[5]).dx,
            tp(p[4], p[5]).dy,
            tp(p[6], p[7]).dx,
            tp(p[6], p[7]).dy,
          )
          ..lineTo(w, 0)
          ..close();
      }

      canvas.drawPath(
        cap([240, 0, 320, 90, 430, 40, 540, 130]),
        Paint()..color = look.l2,
      );
      canvas.drawPath(
        cap([350, 0, 415, 55, 480, 28, 540, 76]),
        Paint()..color = look.l3,
      );
    }
    if (!bottom) return;
    // y: alt kenardan yukarı (genişliğin oranı).
    Offset p(double x, double y) => Offset(x * w, h - y * w);
    Path wave(double y0, double y1, double y2, double y3) => Path()
      ..moveTo(p(0, y0).dx, p(0, y0).dy)
      ..cubicTo(
        p(0.28, y1).dx,
        p(0.28, y1).dy,
        p(0.56, y2).dx,
        p(0.56, y2).dy,
        p(1, y3).dx,
        p(1, y3).dy,
      );
    Path filled(Path top) => top
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      filled(wave(0.096, 0.13, 0.085, 0.118)),
      Paint()..color = look.navy,
    );
    canvas.drawPath(
      filled(wave(0.058, 0.082, 0.045, 0.07)),
      Paint()..color = look.deep,
    );
    canvas.drawPath(
      wave(0.1, 0.134, 0.089, 0.122),
      Paint()
        ..color = look.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.0075,
    );
    canvas.drawPath(
      wave(0.083, 0.117, 0.072, 0.105),
      Paint()
        ..color = look.accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.003,
    );
  }

  // Bant içi: sağda açık tonda dalga.
  void _dalgaBand(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final fill = Path()
      ..moveTo(w * 0.42, h)
      ..cubicTo(w * 0.58, h * 0.35, w * 0.74, h * 1.05, w * 0.86, h * 0.42)
      ..cubicTo(w * 0.92, h * 0.12, w * 0.97, h * 0.2, w, h * 0.05)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(fill, Paint()..color = look.l2);
  }

  // Çapraz: çerçevedeki şeritler (standings_poster_designs.dart
  // `_crossShell`) aynı oranlarla.
  void _cross(Canvas canvas, Size size) {
    final st = look.stripes;
    void stripe({
      double? top,
      double? left,
      double? bottom,
      double? right,
      required double w,
      required double h,
      required Color color,
    }) {
      final rw = size.width * w, rh = size.height * h;
      final x = left != null
          ? size.width * left
          : size.width - size.width * right! - rw;
      final y = top != null
          ? size.height * top
          : size.height - size.height * bottom! - rh;
      final c = Offset(x + rw / 2, y + rh / 2);
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(math.pi / 4)
        ..drawRect(
          Rect.fromCenter(center: Offset.zero, width: rw, height: rh),
          Paint()..color = color,
        )
        ..restore();
    }

    // Şeritler köşeye doğru küçülür ([scale]).
    void around(Offset corner, VoidCallback draw) {
      canvas
        ..save()
        ..translate(corner.dx, corner.dy)
        ..scale(scale)
        ..translate(-corner.dx, -corner.dy);
      draw();
      canvas.restore();
    }

    if (top) {
      around(Offset(size.width, 0), () {
        stripe(top: -0.14, right: -0.34, w: 0.92, h: 0.13, color: st[0]);
        stripe(top: 0.02, right: -0.46, w: 0.92, h: 0.07, color: st[1]);
        stripe(top: 0.10, right: -0.12, w: 0.60, h: 0.09, color: st[2]);
      });
    }
    if (bottom) {
      around(Offset(0, size.height), () {
        stripe(bottom: -0.06, left: -0.40, w: 0.88, h: 0.12, color: st[0]);
        stripe(bottom: 0.12, left: -0.30, w: 0.70, h: 0.06, color: st[1]);
        stripe(bottom: 0.04, left: -0.56, w: 0.88, h: 0.08, color: st[3]);
      });
    }
  }

  // Bant içi: sağ uçta üç çapraz şerit.
  void _crossBand(Canvas canvas, Size s) {
    final st = look.stripes;
    final h = s.height;
    void slant(double x, double width, Color c) {
      canvas.drawPath(
        Path()
          ..moveTo(x, h)
          ..lineTo(x + h, 0)
          ..lineTo(x + h + width, 0)
          ..lineTo(x + width, h)
          ..close(),
        Paint()..color = c,
      );
    }

    final right = s.width;
    slant(right - h * 2.1, h * 0.34, st[1].withValues(alpha: 0.85));
    slant(right - h * 1.62, h * 0.62, st[0].withValues(alpha: 0.9));
    slant(right - h * 0.86, h * 0.9, st[2]);
  }

  @override
  bool shouldRepaint(_DecorPainter old) =>
      old.look != look ||
      old.top != top ||
      old.bottom != bottom ||
      old.band != band ||
      old.scale != scale;
}

/// Afişlerde [Text] yerine: ağaçta ailenin görünüşü varsa yazı ailenin
/// yazı tipiyle (iri yazı başlık, küçük yazı gövde) ve altın renkler
/// ailenin vurgusuyla çizilir; yoksa [Text] ile aynı.
class PosterText extends StatelessWidget {
  const PosterText(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  });

  final String data;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final s = style;
    return Text(
      data,
      style: look == null || s == null ? s : look.restyle(s),
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}
