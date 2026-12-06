import 'package:flutter/material.dart';

/// Yazısız bölüm ayracı: saha orta çizgisi gibi iki ucu silinen ince çizgi
/// ve ortasında santra yuvarlağı.
class PitchDivider extends StatelessWidget {
  const PitchDivider({super.key, this.color = Colors.white});

  /// Çizgilerin rengi; saydamlıklar bu renge uygulanır.
  final Color color;

  static const double _height = 18;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: _height,
        width: double.infinity,
        child: CustomPaint(painter: _PitchDividerPainter(color)),
      ),
    );
  }
}

class _PitchDividerPainter extends CustomPainter {
  const _PitchDividerPainter(this.color);

  final Color color;

  /// 18 px yuvarlak: yarıçap çizgi kalınlığının ortasına göre.
  static const double _circleRadius = 8.25;
  static const double _circleStroke = 1.5;
  static const double _spotRadius = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = color.withValues(alpha: 0.26);
    final fade = line.withValues(alpha: 0);

    canvas.drawLine(
      Offset(0, center.dy),
      Offset(size.width, center.dy),
      Paint()
        ..strokeWidth = 1
        ..shader = LinearGradient(
          colors: [fade, line, line, fade],
          stops: const [0, 0.25, 0.75, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(
      center,
      _circleRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _circleStroke
        ..color = color.withValues(alpha: 0.34),
    );
    canvas.drawCircle(
      center,
      _spotRadius,
      Paint()..color = color.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_PitchDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}
