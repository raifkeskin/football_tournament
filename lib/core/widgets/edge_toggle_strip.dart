import 'package:flutter/material.dart';

/// Yan bölmeyi açıp kapatan boydan boya ince sütun: oku altta, neresine
/// dokunulursa dokunulsun bölme açılır / kapanır. Kapalıyken dikey [label]
/// yazar. [left]: bölme ekranın solunda (açıkken ok sola, kapalıyken sağa).
class EdgeToggleStrip extends StatelessWidget {
  const EdgeToggleStrip({
    super.key,
    required this.open,
    required this.left,
    required this.onTap,
    this.label,
    this.tooltip,
    this.color = const Color(0xFF94A3B8),
    this.background = const Color(0x0DFFFFFF),
    this.width = 24,
  });

  final bool open;
  final bool left;
  final VoidCallback onTap;
  final String? label;
  final String? tooltip;
  final Color color;
  final Color background;
  final double width;

  @override
  Widget build(BuildContext context) {
    final icon = (open == left)
        ? Icons.chevron_left_rounded
        : Icons.chevron_right_rounded;
    Widget strip = Material(
      color: background,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              Expanded(
                child: !open && (label ?? '').isNotEmpty
                    ? RotatedBox(
                        quarterTurns: left ? 3 : 1,
                        child: Center(
                          child: Text(
                            label!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
    if ((tooltip ?? '').isNotEmpty) {
      strip = Tooltip(message: tooltip!, child: strip);
    }
    return strip;
  }
}
