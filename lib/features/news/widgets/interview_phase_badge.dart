import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_accent.dart';
import '../../tournament/models/league_extras.dart';

/// Röportaj haberinin köşe rozeti: MAÇ ÖNCESİ / MAÇ ANI / MAÇ SONRASI,
/// turnuvanın ikinci renginde. Röportaj olmayan haberde boş.
class InterviewPhaseBadge extends StatelessWidget {
  const InterviewPhaseBadge(this.item, {super.key, this.small = false});

  final NewsItem item;
  final bool small;

  static String? labelOf(NewsItem n) {
    if (n.autoKind != 'interviews') return null;
    return switch (n.autoData?['kind']) {
      'pre' => 'MAÇ ÖNCESİ',
      'live' => 'MAÇ ANI',
      'post' => 'MAÇ SONRASI',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final label = labelOf(item);
    if (label == null) return const SizedBox.shrink();
    return ValueListenableBuilder<TournamentTheme?>(
      valueListenable: ActiveTournament.theme,
      builder: (context, t, _) {
        final bg = t?.secondary ?? AppAccent.color.value;
        final ink = bg.computeLuminance() > 0.45
            ? const Color(0xFF0B1220)
            : Colors.white;
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: small ? 6 : 8,
            vertical: small ? 2 : 3,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'BarlowCondensed',
              fontSize: small ? 10.5 : 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              height: 1.1,
              color: ink,
            ),
          ),
        );
      },
    );
  }
}
