import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Hacimli (3B görünümlü) ikonlar: renk geçişi, üstte parlama, altta gölge,
/// koyu dış çizgi. Çizimle üretilir (görsel dosyası yok); her boyutta net.
enum Icon3DKind {
  ball,
  assist,
  star,
  cards,
  ban,
  yellowCard,
  redCard,
  // Turnuva sekmeleri
  podium,
  trophy,
  calendar,
  bars,
  news,
}

class Icon3D extends StatelessWidget {
  const Icon3D(this.kind, {super.key, this.size = 24, this.tint});

  final Icon3DKind kind;
  final double size;

  /// Turnuva rengi: verilirse asist oku ve yıldız bu rengin açık → koyu
  /// geçişiyle çizilir. Top ve kartlar anlamları gereği kendi renginde kalır.
  final Color? tint;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _Icon3DPainter(kind, tint)),
  );
}

// Renk geçişleri (üst → orta → alt).
const _gold = [Color(0xFFFDE68A), Color(0xFFF59E0B), Color(0xFFB45309)];
const _blue = [Color(0xFF93C5FD), Color(0xFF2563EB), Color(0xFF1E3A8A)];
const _red = [Color(0xFFFCA5A5), Color(0xFFEF4444), Color(0xFF991B1B)];
const _yel = [Color(0xFFFEF08A), Color(0xFFFACC15), Color(0xFFA16207)];
const _paper = [Color(0xFFFFFFFF), Color(0xFFE2E8F0), Color(0xFF94A3B8)];
const _silver = [Color(0xFFF8FAFC), Color(0xFFCBD5E1), Color(0xFF64748B)];
const _bronze = [Color(0xFFFED7AA), Color(0xFFF97316), Color(0xFF9A3412)];
const _green = [Color(0xFFBBF7D0), Color(0xFF22C55E), Color(0xFF166534)];

class _Icon3DPainter extends CustomPainter {
  const _Icon3DPainter(this.kind, [this.tint]);

  final Icon3DKind kind;
  final Color? tint;

  /// [tint] verilmişse onun geçişi (üst açık, orta kendisi, alt koyu) ve kenar
  /// rengi; yoksa varsayılan.
  List<Color> _tinted(List<Color> fallback) {
    final t = tint;
    if (t == null) return fallback;
    return [
      Color.lerp(t, Colors.white, .55)!,
      t,
      Color.lerp(t, Colors.black, .45)!,
    ];
  }

  Color _tintEdge(Color fallback) {
    final t = tint;
    return t == null ? fallback : Color.lerp(t, Colors.black, .6)!;
  }

  Paint _fill(
    List<Color> c,
    Rect r, {
    List<double> stops = const [0, .55, 1],
  }) => Paint()
    ..isAntiAlias = true
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: c,
      stops: c.length == 3 ? (c == _paper ? const [0, .7, 1] : stops) : null,
    ).createShader(r);

  Paint _stroke(Color c, double w) => Paint()
    ..isAntiAlias = true
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..color = c;

  Paint _gloss(Rect r, double opacity) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: .9 * opacity),
        Colors.white.withValues(alpha: 0),
      ],
    ).createShader(r);

  void _shadow(Canvas c, double cx, double cy, double rx, double ry) =>
      c.drawOval(
        Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2),
        Paint()..color = Colors.black.withValues(alpha: .3),
      );

  Path _poly(List<double> xy) {
    final p = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    return p..close();
  }

  void _ballBody(Canvas c, Offset o, double r, {bool seams = true}) {
    final rect = Rect.fromCircle(center: o, radius: r);
    c.drawCircle(
      o,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.3, -.4),
          radius: .8,
          colors: [Color(0xFFFFFFFF), Color(0xFFE5E7EB), Color(0xFF9CA3AF)],
          stops: [0, .6, 1],
        ).createShader(rect),
    );
    final black = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-.3, -.4),
        radius: .8,
        colors: [Color(0xFF4B5563), Color(0xFF0B0F19)],
      ).createShader(rect);
    // 48'lik ızgaradan topun merkezine/ölçeğine göre.
    final s = r / 19;
    Offset t(double x, double y) =>
        Offset(o.dx + (x - 24) * s, o.dy + (y - 23) * s);
    Path poly(List<double> xy) {
      final p = Path()..moveTo(t(xy[0], xy[1]).dx, t(xy[0], xy[1]).dy);
      for (var i = 2; i < xy.length; i += 2) {
        final q = t(xy[i], xy[i + 1]);
        p.lineTo(q.dx, q.dy);
      }
      return p..close();
    }

    c.save();
    c.clipPath(Path()..addOval(rect));
    c.drawPath(poly([24, 15, 31, 20, 28.5, 28, 19.5, 28, 17, 20]), black);
    if (seams) {
      for (final xy in const <List<double>>[
        [6.5, 17, 11, 15, 12.5, 22, 7, 25, 4.5, 21],
        [41.5, 17, 37, 15, 35.5, 22, 41, 25, 43.5, 21],
        [14, 38, 19, 34.5, 23, 38.5, 21, 42.5, 16, 41.5],
        [34, 38, 29, 34.5, 25, 38.5, 27, 42.5, 32, 41.5],
        [18, 5, 24, 8.5, 30, 5, 27, 3, 21, 3],
      ]) {
        c.drawPath(poly(xy), black);
      }
      final seam = _stroke(const Color(0xFF374151), 1 * s);
      for (final l in const <List<double>>[
        [24, 15, 24, 8.5],
        [31, 20, 37, 15],
        [28.5, 28, 29, 34.5],
        [19.5, 28, 19, 34.5],
        [17, 20, 11, 15],
      ]) {
        c.drawLine(t(l[0], l[1]), t(l[2], l[3]), seam);
      }
    }
    c.restore();
    c.drawCircle(o, r, _stroke(const Color(0xFF1F2937), 1.3 * s));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    switch (kind) {
      case Icon3DKind.ball:
        _shadow(canvas, 24, 44, 14, 2.5);
        _ballBody(canvas, const Offset(24, 23), 19);
        final g = Rect.fromCenter(
          center: const Offset(18, 12.5),
          width: 18,
          height: 11,
        );
        canvas.drawOval(g, _gloss(g, .8));
      case Icon3DKind.assist:
        _shadow(canvas, 26, 44.5, 17, 2.2);
        final arrow = Path()
          ..moveTo(14, 33)
          ..cubicTo(14, 18, 27, 10, 37, 15)
          ..lineTo(39, 10)
          ..lineTo(45, 23)
          ..lineTo(31, 25)
          ..lineTo(34, 20)
          ..cubicTo(27, 16.5, 19, 21, 19, 33)
          ..close();
        canvas.drawPath(arrow, _fill(_tinted(_blue), arrow.getBounds()));
        canvas.drawPath(
          arrow,
          _stroke(_tintEdge(const Color(0xFF1E3A8A)), 1.2),
        );
        canvas.drawPath(
          Path()
            ..moveTo(16.5, 29)
            ..cubicTo(17, 20, 25, 14, 33, 15.5),
          _stroke(Colors.white.withValues(alpha: .6), 2.2)
            ..strokeCap = StrokeCap.round,
        );
        _ballBody(canvas, const Offset(10, 37), 6, seams: false);
      case Icon3DKind.star:
        _shadow(canvas, 24, 44.5, 13, 2.3);
        final star = _poly([
          24, 3.5, 29.6, 15.6, 42.8, 17, 32.9, 25.9, 35.7, 39, //
          24, 32.3, 12.3, 39, 15.1, 25.9, 5.2, 17, 18.4, 15.6,
        ]);
        canvas.drawPath(star, _fill(_tinted(_gold), star.getBounds()));
        canvas.drawPath(
          _poly([24, 3.5, 24, 32.3, 12.3, 39, 15.1, 25.9, 5.2, 17, 18.4, 15.6]),
          Paint()..color = Colors.white.withValues(alpha: .18),
        );
        canvas.drawPath(star, _stroke(_tintEdge(const Color(0xFF78350F)), 1.3));
        final g = Rect.fromCenter(
          center: const Offset(22, 14),
          width: 16,
          height: 8,
        );
        canvas.drawOval(g, _gloss(g, .7));
      case Icon3DKind.cards:
        _shadow(canvas, 24, 44.5, 14, 2.3);
        _card(
          canvas,
          const Rect.fromLTWH(8, 8, 20, 30),
          -14,
          _yel,
          const Color(0xFF713F12),
        );
        _card(
          canvas,
          const Rect.fromLTWH(20, 9, 20, 30),
          10,
          _red,
          const Color(0xFF7F1D1D),
          gloss: true,
        );
      case Icon3DKind.yellowCard:
        _shadow(canvas, 24, 45, 11, 2);
        _card(
          canvas,
          const Rect.fromLTWH(12, 5, 24, 36),
          0,
          _yel,
          const Color(0xFF713F12),
          gloss: true,
        );
      case Icon3DKind.redCard:
        _shadow(canvas, 24, 45, 11, 2);
        _card(
          canvas,
          const Rect.fromLTWH(12, 5, 24, 36),
          0,
          _red,
          const Color(0xFF7F1D1D),
          gloss: true,
        );
      case Icon3DKind.ban:
        _shadow(canvas, 24, 44.5, 14, 2.3);
        const o = Offset(24, 23);
        final outer = Rect.fromCircle(center: o, radius: 18);
        canvas.drawCircle(o, 18, _fill(_red, outer));
        canvas.drawCircle(o, 18, _stroke(const Color(0xFF7F1D1D), 1.2));
        canvas.drawCircle(
          o,
          12,
          _fill(_paper, Rect.fromCircle(center: o, radius: 12)),
        );
        canvas.drawLine(
          const Offset(15.5, 14.5),
          const Offset(32.5, 31.5),
          _stroke(const Color(0xFFDC2626), 6)..strokeCap = StrokeCap.round,
        );
        final g = Rect.fromCenter(
          center: const Offset(20, 11),
          width: 18,
          height: 8,
        );
        canvas.drawOval(g, _gloss(g, .6));
      case Icon3DKind.podium:
        _shadow(canvas, 24, 44, 20, 2.5);
        _block(
          canvas,
          const Rect.fromLTWH(4, 26, 13, 16),
          _silver,
          const Color(0xFF334155),
          const Color(0xFFF8FAFC),
        );
        _block(
          canvas,
          const Rect.fromLTWH(31, 30, 13, 12),
          _bronze,
          const Color(0xFF7C2D12),
          const Color(0xFFFED7AA),
        );
        _block(
          canvas,
          const Rect.fromLTWH(17, 18, 14, 24),
          _gold,
          const Color(0xFF78350F),
          const Color(0xFFFEF3C7),
        );
        _text(canvas, '1', 24, 34, 11, const Color(0xFF78350F));
      case Icon3DKind.trophy:
        _shadow(canvas, 24, 45, 12, 2.2);
        final handle = _stroke(const Color(0xFFD97706), 3.5);
        canvas.drawPath(
          Path()
            ..moveTo(13, 9)
            ..cubicTo(5, 9, 5, 22, 15, 23),
          handle,
        );
        canvas.drawPath(
          Path()
            ..moveTo(35, 9)
            ..cubicTo(43, 9, 43, 22, 33, 23),
          handle,
        );
        final cup = Path()
          ..moveTo(12, 6)
          ..lineTo(36, 6)
          ..cubicTo(36, 20, 31, 27, 24, 27)
          ..cubicTo(17, 27, 12, 20, 12, 6)
          ..close();
        canvas.drawPath(cup, _fill(_gold, cup.getBounds()));
        canvas.drawPath(cup, _stroke(const Color(0xFF78350F), 1.2));
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(24, 6.5), width: 24, height: 4),
          Paint()..color = const Color(0xFFFEF3C7),
        );
        canvas.drawRect(
          const Rect.fromLTWH(21.5, 27, 5, 7),
          Paint()..color = const Color(0xFFD97706),
        );
        final base = RRect.fromRectAndRadius(
          const Rect.fromLTWH(14, 34, 20, 8),
          const Radius.circular(2),
        );
        canvas.drawRRect(base, _fill(_gold, base.outerRect));
        canvas.drawRRect(base, _stroke(const Color(0xFF78350F), 1));
        canvas.drawPath(
          Path()
            ..moveTo(15.5, 9)
            ..cubicTo(15.5, 16, 18, 21, 21, 23),
          _stroke(Colors.white.withValues(alpha: .65), 2.5)
            ..strokeCap = StrokeCap.round,
        );
      case Icon3DKind.calendar:
        _shadow(canvas, 24, 45, 17, 2.2);
        final page = RRect.fromRectAndRadius(
          const Rect.fromLTWH(6, 9, 36, 33),
          const Radius.circular(5),
        );
        canvas.drawRRect(page, _fill(_paper, page.outerRect));
        final head = RRect.fromRectAndCorners(
          const Rect.fromLTWH(6, 9, 36, 10),
          topLeft: const Radius.circular(5),
          topRight: const Radius.circular(5),
        );
        canvas.drawRRect(head, _fill(_red, head.outerRect));
        canvas.drawRRect(page, _stroke(const Color(0xFF334155), 1.2));
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 10.5, 30, 3.5),
            const Radius.circular(1.75),
          ),
          Paint()..color = Colors.white.withValues(alpha: .4),
        );
        for (final x in const [14.0, 30.0]) {
          final ring = RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 5, 4, 9),
            const Radius.circular(2),
          );
          canvas.drawRRect(ring, _fill(_silver, ring.outerRect));
          canvas.drawRRect(ring, _stroke(const Color(0xFF334155), .8));
        }
        _text(canvas, '12', 24, 36.5, 16, const Color(0xFF0F172A));
      case Icon3DKind.bars:
        _shadow(canvas, 24, 44.5, 19, 2.3);
        _bar(
          canvas,
          const Rect.fromLTWH(7, 24, 9, 18),
          _blue,
          const Color(0xFF1E3A8A),
        );
        _bar(
          canvas,
          const Rect.fromLTWH(19.5, 14, 9, 28),
          _green,
          const Color(0xFF14532D),
        );
        _bar(
          canvas,
          const Rect.fromLTWH(32, 6, 9, 36),
          _gold,
          const Color(0xFF78350F),
        );
      case Icon3DKind.news:
        _shadow(canvas, 24, 45, 17, 2.2);
        canvas.save();
        canvas.translate(26, 22);
        canvas.rotate(6 * math.pi / 180);
        canvas.translate(-26, -22);
        final back = RRect.fromRectAndRadius(
          const Rect.fromLTWH(11, 5, 31, 34),
          const Radius.circular(3),
        );
        canvas.drawRRect(back, _fill(_silver, back.outerRect));
        canvas.drawRRect(back, _stroke(const Color(0xFF334155), 1));
        canvas.restore();
        final front = RRect.fromRectAndRadius(
          const Rect.fromLTWH(6, 8, 32, 34),
          const Radius.circular(3),
        );
        canvas.drawRRect(front, _fill(_paper, front.outerRect));
        canvas.drawRRect(front, _stroke(const Color(0xFF334155), 1.2));
        void rr(double x, double y, double w, double h, Paint p) =>
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x, y, w, h),
                Radius.circular(math.min(w, h) / 2.5),
              ),
              p,
            );
        rr(10, 12, 24, 5, Paint()..color = const Color(0xFF0F172A));
        rr(10, 20, 11, 9, _fill(_blue, const Rect.fromLTWH(10, 20, 11, 9)));
        final line = Paint()..color = const Color(0xFF64748B);
        rr(23, 20, 11, 2, line);
        rr(23, 24, 11, 2, line);
        rr(23, 28, 8, 2, line);
        rr(10, 33, 24, 2, line);
        rr(10, 37, 18, 2, line);
    }
  }

  /// Podyum basamağı: ön yüz renk geçişli, üstte açık renkli eğik yüz.
  void _block(Canvas c, Rect r, List<Color> colors, Color edge, Color top) {
    c.drawRect(r, _fill(colors, r));
    c.drawRect(r, _stroke(edge, 1));
    c.drawPath(
      _poly([
        r.left, r.top, r.left + 3, r.top - 3, //
        r.right + 3, r.top - 3, r.right, r.top,
      ]),
      Paint()..color = top,
    );
  }

  /// Sütun: renk geçişi, koyu çizgi, solda parlama şeridi.
  void _bar(Canvas c, Rect r, List<Color> colors, Color edge) {
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(2));
    c.drawRRect(rr, _fill(colors, r));
    c.drawRRect(rr, _stroke(edge, 1));
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(r.left + 1.6, r.top + 1.5, 2.2, r.height - 3),
        const Radius.circular(1.1),
      ),
      Paint()..color = Colors.white.withValues(alpha: .5),
    );
  }

  /// Ortalı kalın yazı; [baseline] yazının alt çizgisi.
  void _text(
    Canvas c,
    String t,
    double cx,
    double baseline,
    double size,
    Color color,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          fontFamily: 'BarlowCondensed',
          fontWeight: FontWeight.w900,
          fontSize: size,
          color: color,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final b = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(c, Offset(cx - tp.width / 2, baseline - b));
  }

  void _card(
    Canvas c,
    Rect r,
    double deg,
    List<Color> colors,
    Color edge, {
    bool gloss = false,
  }) {
    c.save();
    c.translate(r.center.dx, r.center.dy);
    c.rotate(deg * math.pi / 180);
    c.translate(-r.center.dx, -r.center.dy);
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(3.5));
    c.drawRRect(rr, _fill(colors, r));
    c.drawRRect(rr, _stroke(edge, 1));
    if (gloss) {
      final g = Rect.fromLTWH(r.left + 2, r.top + 2, r.width - 4, r.height / 3);
      c.drawRRect(
        RRect.fromRectAndRadius(g, const Radius.circular(3)),
        _gloss(g, .6),
      );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _Icon3DPainter old) =>
      old.kind != kind || old.tint != tint;
}
