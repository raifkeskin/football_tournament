import 'package:flutter/material.dart';

import '../basketball_gate.dart';

/// Futbol | Basketbol seçimi (menüde): iki alçak kart, canlı ⚽ / 🏀.
/// Seçili kart sporun renginde dolu, diğeri koyu cam.
class SportCards extends StatelessWidget {
  const SportCards({super.key, required this.sport, required this.onChanged});

  final String sport;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    Widget card(String s, String emoji, String title, List<Color> colors) {
      final on = sport == s;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: title,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 58,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: on
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors,
                    )
                  : null,
              color: on ? null : const Color(0xCC0F172A),
              border: on
                  ? null
                  : Border.all(color: Colors.white.withValues(alpha: 0.14)),
              boxShadow: on
                  ? const [
                      BoxShadow(
                        color: Color(0x73000000),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onChanged == null ? null : () => onChanged!(s),
                // Kartı doldurur; içerik dikey ve yatay ortada.
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Canlı, renkli top (sistem emojisi).
                          Text(
                            emoji,
                            style: const TextStyle(fontSize: 26, height: 1.1),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                title,
                                maxLines: 1,
                                style: TextStyle(
                                  color: on
                                      ? Colors.white
                                      : const Color(0xFFCBD5E1),
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (on)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 4,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        card(Sport.football, '⚽', 'FUTBOL', const [
          Color(0xFF22C55E),
          Color(0xFF0F6B35),
        ]),
        const SizedBox(width: 8),
        card(Sport.basketball, '🏀', 'BASKETBOL', const [
          Color(0xFFF97316),
          Color(0xFF9A3412),
        ]),
      ],
    );
  }
}
