import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_settings.dart';
import '../basketball_gate.dart';
import 'sport_cards.dart';

/// Yan menünün üstündeki Futbol | Basketbol seçimi (iki kart). Seçilen spordaki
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
        // Girişteki kart diliyle iki kart (tasarım A).
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SportCards(
            sport: current,
            onChanged: (s) => _pick(context, s),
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
