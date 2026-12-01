import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_settings.dart';
import '../basketball_gate.dart';

/// Yan menünün en üstündeki Futbol | Basketbol seçimi: kenardan kenara iki
/// eşit sekme, seçilinin altı turuncu çizgili (tasarım A). Seçilen spordaki
/// turnuvaya geçer; ekranlar o turnuvanın sporuna göre açılır. Basketbol
/// kapısı (basketball_enabled) kapalıyken, admin panelinden gizlenince
/// (basketball_visible) ya da tek spor kaldıysa hiç görünmez.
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
        AppSettings.basketballVisible,
        ActiveTournament.theme,
        ActiveTournament.sportsAvailable,
      ]),
      builder: (context, _) {
        // Kapı kapalı / basketbol gizli ya da seçilebilecek tek spor varsa
        // (yalnız futbol) seçim çizilmez.
        if (!BasketballGate.on ||
            ActiveTournament.sportsAvailable.value.length < 2) {
          return const SizedBox.shrink();
        }
        final current = ActiveTournament.currentSport;
        Widget tab(String s, String emoji) {
          final on = current == s;
          return Expanded(
            child: Semantics(
              button: true,
              selected: on,
              label: Sport.label(s),
              child: InkWell(
                onTap: () => _pick(context, s),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: on ? accent : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$emoji  ${Sport.label(s).toUpperCase()}',
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'BarlowCondensed',
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        letterSpacing: 1,
                        color: on ? Colors.white : Colors.white54,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Material(
          type: MaterialType.transparency,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
            ),
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  tab(Sport.football, '⚽'),
                  tab(Sport.basketball, '🏀'),
                ],
              ),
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
    // Menü açık kalır (yeni sporun turnuvası menüde görünür); arkada Ana
    // Sayfa'ya dönülür. Navigator.pop kullanılmaz ("Uygulamadan Çık").
    onSwitched?.call();
    await ActiveTournament.chooseSport(sport);
  }
}
