import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_settings.dart';
import '../basketball_gate.dart';

/// Yan menünün üstündeki Futbol | Basketbol seçimi. Seçilen spordaki
/// turnuvaya geçer; ekranlar o turnuvanın sporuna göre açılır. Basketbol
/// kapısı (basketball_enabled) kapalıyken hiç görünmez.
class SportSwitch extends StatelessWidget {
  const SportSwitch({super.key, required this.accent, this.onSwitched});

  final Color accent;

  /// Spor değişince (ör. çekmeceyi kapatıp Ana Sayfa'ya dönmek için).
  final VoidCallback? onSwitched;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettings.basketballEnabled,
        AppSettings.basketballUsers,
        ActiveTournament.theme,
        ActiveTournament.sportsAvailable,
      ]),
      builder: (context, _) {
        if (!BasketballGate.on) return const SizedBox.shrink();
        final current = ActiveTournament.currentSport;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(
              children: [
                for (final (sport, icon) in const [
                  (Sport.football, Icons.sports_soccer_rounded),
                  (Sport.basketball, Icons.sports_basketball_rounded),
                ])
                  Expanded(
                    child: _Segment(
                      label: Sport.label(sport),
                      icon: icon,
                      selected: sport == current,
                      accent: accent,
                      onTap: () => _pick(context, sport),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pick(BuildContext context, String sport) async {
    if (sport == ActiveTournament.currentSport) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!ActiveTournament.sportsAvailable.value.contains(sport)) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Henüz ${Sport.label(sport).toLowerCase()} turnuvası yok.',
          ),
        ),
      );
      return;
    }
    // Menü hemen kapanır (turnuva arkada yüklenir). Navigator.pop
    // kullanılmaz: menü kapanmışsa ana sayfada "Uygulamadan Çık" açılıyordu.
    Scaffold.maybeOf(context)?.closeDrawer();
    onSwitched?.call();
    await ActiveTournament.chooseSport(sport);
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : Colors.white60;
    return Material(
      color: selected ? accent.withValues(alpha: 0.85) : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
