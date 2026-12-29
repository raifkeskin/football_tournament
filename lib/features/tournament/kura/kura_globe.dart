import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Kura küresi: toplar gerçekten zıplar, çarpışır; karıştırmada hava jeti.
/// Koordinatlar küre yarıçapına göre (-1..1); yerçekimi aşağı.
class GlobeSim extends ChangeNotifier {
  GlobeSim(this.color);

  final Color color;

  static const rb = 0.2;
  static const lim = 1 - rb - 0.035;

  final List<_Ball> _balls = [];
  final _rnd = math.Random();
  double mix = 0;
  double mixT = 0;
  double ang = 0;
  double spin = 0;

  /// Küre öne çıkarılmış (sıradaki top bu küreden).
  bool active = false;

  int get count => _balls.length;

  /// Toplar dipte, dinlenir halde. [labels]: kart topları ("P1").
  void rest(int n, {List<String>? labels}) {
    _balls.clear();
    _aimed = null;
    final count = labels?.length ?? n;
    for (var i = 0; i < count; i++) {
      final x = (i - (count - 1) / 2) * 0.42;
      _balls.add(
        _Ball(
          x,
          math.sqrt(math.max(0, lim * lim - x * x)) - 0.03,
          0,
          0,
          labels?[i],
        ),
      );
    }
    notifyListeners();
  }

  /// Boğazdan düşen top (torba doldurma).
  void drop({String? label}) {
    _balls.add(
      _Ball(
        (_rnd.nextDouble() - 0.5) * 0.12,
        -lim + 0.02,
        (_rnd.nextDouble() - 0.5) * 1.6,
        3.5,
        label,
      ),
    );
    notifyListeners();
  }

  int _pick(String? label) {
    var k = label == null ? -1 : _balls.indexWhere((b) => b.label == label);
    if (k < 0) {
      k = 0;
      for (var i = 1; i < _balls.length; i++) {
        if (_balls[i].y < _balls[k].y) k = i;
      }
    }
    return k;
  }

  _Ball? _aimed;

  /// Çekilecek top (ilk çağrıda en üstteki seçilir, sonra hep o): şu anki
  /// yeri. El ona uzanır; [take] bu topu çıkarır.
  Offset? aim() {
    if (_balls.isEmpty) return null;
    if (_aimed == null || !_balls.contains(_aimed)) {
      _aimed = _balls[_pick(null)];
    }
    return Offset(_aimed!.x, _aimed!.y);
  }

  /// Topu çıkarır (kart torbasında [label] etiketli top; [aim] ile seçilen;
  /// yoksa en üstteki); yerini (küre koordinatı) döner.
  Offset? take({String? label}) {
    if (_balls.isEmpty) return null;
    final a = _aimed;
    _aimed = null;
    final k = label == null && a != null && _balls.contains(a)
        ? _balls.indexOf(a)
        : _pick(label);
    final b = _balls.removeAt(k);
    notifyListeners();
    return Offset(b.x, b.y);
  }

  bool get moving =>
      mixT > 0 ||
      mix > 0.02 ||
      spin > 0.01 ||
      _balls.any((b) => b.vx.abs() + b.vy.abs() > 0.02);

  void tick(double dt) {
    for (var k = 0; k < 3; k++) {
      _step(dt / 3);
    }
    notifyListeners();
  }

  void _step(double dt) {
    mix += (mixT - mix) * math.min(1, dt * 5);
    spin +=
        ((mixT > 0 ? 6 : 0) - spin) * math.min(1, dt * (mixT > 0 ? 3 : 2.6));
    ang += spin * dt;
    final m = mix;
    for (final q in _balls) {
      var ax = 0.0, ay = 16.0;
      if (m > 0.02) {
        final d = math.max(1e-6, math.sqrt(q.x * q.x + q.y * q.y));
        if (q.y > -0.2) ay -= m * (30 + _rnd.nextDouble() * 34);
        ax += m * (_rnd.nextDouble() - 0.5) * 50 + m * (-q.y / d) * 16;
        ay += m * (q.x / d) * 16;
      }
      q.vx += ax * dt;
      q.vy += ay * dt;
      final dm = 1 - (m > 0.02 ? 0.3 : 1.6) * dt;
      q.vx *= dm;
      q.vy *= dm;
      final sp = math.sqrt(q.vx * q.vx + q.vy * q.vy);
      if (sp > 8) {
        q.vx *= 8 / sp;
        q.vy *= 8 / sp;
      }
      q.x += q.vx * dt;
      q.y += q.vy * dt;
    }
    for (var i = 0; i < _balls.length; i++) {
      for (var j = i + 1; j < _balls.length; j++) {
        final p = _balls[i], q = _balls[j];
        var dx = q.x - p.x, dy = q.y - p.y;
        var d = math.sqrt(dx * dx + dy * dy);
        if (d < 2 * rb) {
          if (d < 1e-4) {
            dx = _rnd.nextDouble() - 0.5;
            dy = _rnd.nextDouble() - 0.5;
            d = math.sqrt(dx * dx + dy * dy);
          }
          final nx = dx / d, ny = dy / d, o = (2 * rb - d) / 2;
          p.x -= nx * o;
          p.y -= ny * o;
          q.x += nx * o;
          q.y += ny * o;
          final rv = (q.vx - p.vx) * nx + (q.vy - p.vy) * ny;
          if (rv < 0) {
            final jj = -1.86 * rv / 2;
            p.vx -= jj * nx;
            p.vy -= jj * ny;
            q.vx += jj * nx;
            q.vy += jj * ny;
          }
        }
      }
    }
    for (final q in _balls) {
      final d = math.sqrt(q.x * q.x + q.y * q.y);
      if (d > lim) {
        final nx = q.x / d, ny = q.y / d;
        q.x = nx * lim;
        q.y = ny * lim;
        final vn = q.vx * nx + q.vy * ny;
        if (vn > 0) {
          q.vx -= 1.7 * vn * nx;
          q.vy -= 1.7 * vn * ny;
          q.vx *= 0.97;
          q.vy *= 0.97;
        }
      }
    }
  }
}

class _Ball {
  _Ball(this.x, this.y, this.vx, this.vy, [this.label]);

  double x;
  double y;
  double vx;
  double vy;
  final String? label;
}

/// Toplu cam küre + ayak + etiket.
class KuraGlobe extends StatelessWidget {
  const KuraGlobe({
    super.key,
    required this.sim,
    required this.size,
    required this.title,
    required this.sub,
    this.globeKey,
    this.cards = false,
    this.labels = true,
  });

  final GlobeSim sim;

  /// Kürenin altındaki ad / sayaç yazıları (yeni ekranda başlıkta yazar).
  final bool labels;
  final double size;
  final String title;
  final String sub;

  /// Kart Torbası: sayaç "kart" diye yazılır.
  final bool cards;

  /// Kürenin kendisi (top çıkış / düşüş noktası için).
  final Key? globeKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: math.max(size, 146),
      child: AnimatedBuilder(
        animation: sim,
        builder: (context, _) {
          final dim = !sim.active;
          return AnimatedOpacity(
            duration: const Duration(milliseconds: 350),
            opacity: dim ? 0.42 : 1,
            child: AnimatedScale(
              duration: const Duration(milliseconds: 350),
              scale: dim ? 0.92 : 1,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 14),
                  SizedBox(
                    key: globeKey,
                    width: size,
                    height: size,
                    child: CustomPaint(painter: _GlobePainter(sim)),
                  ),
                  CustomPaint(
                    size: const Size(52, 15),
                    painter: _StandPainter(),
                  ),
                  if (labels) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KuraBall(color: sim.color, size: 13),
                        const SizedBox(width: 6),
                        Text(
                          title,
                          style: const TextStyle(
                            fontFamily: 'BarlowCondensed',
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            height: 1.2,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          sim.count == 0
                              ? '· boş'
                              : '· ${sim.count} ${cards ? 'kart' : 'top'}',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      sub,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                        height: 1.25,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GlobePainter extends CustomPainter {
  _GlobePainter(this.sim) : super(repaint: sim);

  final GlobeSim sim;
  final _rnd = math.Random();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    var c = Offset(r, r);
    final spinning = sim.mixT > 0;
    if (spinning) {
      c += Offset(
        (_rnd.nextDouble() - 0.5) * 1.4,
        (_rnd.nextDouble() - 0.5) * 1.2,
      );
    }
    final rect = Rect.fromCircle(center: c, radius: r);

    // Parıltı (sıradaki küre / dönerken daha güçlü).
    if (sim.active) {
      final glow = spinning ? 0.5 : 0.28;
      canvas.drawCircle(
        c,
        r + 3,
        Paint()
          ..color = const Color(0xFFFBBF24).withValues(alpha: glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, spinning ? 22 : 14),
      );
      canvas.drawCircle(
        c,
        r + (spinning ? 4 : 3),
        Paint()
          ..color = const Color(
            0xFFFBBF24,
          ).withValues(alpha: spinning ? 0.32 : 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = spinning ? 5 : 4,
      );
    }

    // Boğaz.
    final neck = RRect.fromRectAndCorners(
      Rect.fromLTWH(c.dx - r * 0.34, c.dy - r - 11, r * 0.68, 15),
      topLeft: const Radius.circular(9),
      topRight: const Radius.circular(9),
    );
    canvas.drawRRect(
      neck,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.2),
            Colors.white.withValues(alpha: 0.04),
          ],
        ).createShader(neck.outerRect),
    );
    final neckPath = Path()
      ..moveTo(neck.left, neck.bottom)
      ..lineTo(neck.left, neck.top + 9)
      ..arcToPoint(
        Offset(neck.left + 9, neck.top),
        radius: const Radius.circular(9),
      )
      ..lineTo(neck.right - 9, neck.top)
      ..arcToPoint(
        Offset(neck.right, neck.top + 9),
        radius: const Radius.circular(9),
      )
      ..lineTo(neck.right, neck.bottom);
    canvas.drawPath(
      neckPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Cam: dipte torba rengi.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 1.3),
          radius: 0.62 * 2,
          colors: [
            sim.color.withValues(alpha: 0.34),
            sim.color.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.03),
            Colors.white.withValues(alpha: 0.03),
            Colors.white.withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.03),
          ],
          stops: const [0, 0.6, 0.71, 0.72],
        ).createShader(rect),
    );
    // İç gölge (alt).
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    canvas.drawCircle(
      c + Offset(0, r * 1.25),
      r * 0.9,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    // Meridyenler (küre dönerken).
    final mer = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final k = (r - 3) / 48;
    for (var i = 0; i < 3; i++) {
      final rx = 48 * (math.cos(sim.ang + i * math.pi / 3)).abs() * k;
      canvas.drawOval(
        Rect.fromCenter(center: c, width: rx * 2, height: 96 * k),
        mer,
      );
    }
    canvas.drawOval(
      Rect.fromCenter(center: c, width: 96 * k, height: 20 * k),
      mer,
    );

    // Toplar.
    final br = GlobeSim.rb * r;
    for (final b in sim._balls) {
      final p = c + Offset(b.x * r, b.y * r);
      paintBall(canvas, p, br, sim.color);
      if (b.label != null) paintBallLabel(canvas, p, br, b.label!);
    }
    canvas.restore();

    // Kenar ve parlama.
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(-r * 0.34, -r * 0.6),
        width: r * 0.72,
        height: r * 0.4,
      ),
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.5),
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(
              Rect.fromCenter(
                center: c + Offset(-r * 0.34, -r * 0.6),
                width: r * 0.72,
                height: r * 0.4,
              ),
            ),
    );
  }

  @override
  bool shouldRepaint(covariant _GlobePainter old) => old.sim != sim;
}

/// Parlak top (küredeki, uçan, kapsül).
void paintBall(Canvas canvas, Offset c, double r, Color color) {
  final rect = Rect.fromCircle(center: c, radius: r);
  canvas.drawCircle(c, r, Paint()..color = color);
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.28, 0.6),
        radius: 0.6,
        colors: [
          Colors.black.withValues(alpha: 0.35),
          Colors.black.withValues(alpha: 0),
        ],
      ).createShader(rect),
  );
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.48),
        radius: 0.42,
        colors: [
          Colors.white.withValues(alpha: 0.92),
          Colors.white.withValues(alpha: 0.3),
          Colors.white.withValues(alpha: 0),
        ],
        stops: const [0, 0.35, 1],
      ).createShader(rect),
  );
}

/// Kart topunun üstündeki yazı ("P3").
void paintBallLabel(Canvas canvas, Offset c, double r, String label) {
  final tp = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        fontFamily: 'BarlowCondensed',
        fontWeight: FontWeight.w800,
        fontSize: r * (label.length > 3 ? 0.72 : 0.95),
        height: 1,
        color: const Color(0xFF0B1220),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: r * 2.2);
  tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
}

/// Kart Torbası'nın top rengi.
const kuraCardBallColor = Color(0xFFF1F5F9);

/// Etiketli kart topu (uçan).
class KuraCardBall extends StatelessWidget {
  const KuraCardBall({super.key, required this.label, required this.size});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _CardBallPainter(label));
}

class _CardBallPainter extends CustomPainter {
  _CardBallPainter(this.label);

  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    paintBall(canvas, c, size.width / 2, kuraCardBallColor);
    paintBallLabel(canvas, c, size.width / 2, label);
  }

  @override
  bool shouldRepaint(covariant _CardBallPainter old) => old.label != label;
}

/// Küçük top (etiket, liste, ağaç).
class KuraBall extends StatelessWidget {
  const KuraBall({super.key, required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _BallPainter(color));
}

class _BallPainter extends CustomPainter {
  _BallPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      paintBall(canvas, size.center(Offset.zero), size.width / 2, color);

  @override
  bool shouldRepaint(covariant _BallPainter old) => old.color != color;
}

class _StandPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(w * 0.22, 0)
      ..lineTo(w * 0.78, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF475569), Color(0xFF1E293B)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
