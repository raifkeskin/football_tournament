import 'package:flutter/material.dart';

/// Altın oynat dairesi (özet düğmelerinde ortak).
class SummaryPlayDot extends StatelessWidget {
  const SummaryPlayDot({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: Color(0xFFE2B845),
      shape: BoxShape.circle,
    ),
    child: Icon(
      Icons.play_arrow_rounded,
      color: const Color(0xFF0B1322),
      size: size * 0.74,
    ),
  );
}
