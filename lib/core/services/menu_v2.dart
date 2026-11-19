import 'package:flutter/widgets.dart';

import 'app_settings.dart';

/// Yeni menü + ana sayfa (menu_v2_enabled): turnuva seçimi ve turnuva özeti
/// (hafta / takım / maç / gol) yan menüde, Yönetim Paneli menüde düğme;
/// Ana Sayfa bandında turnuva adı yalnız bilgi (▾ yok). Kapalıyken yalnız
/// admin görür.
class MenuV2 {
  MenuV2._();

  static bool on({required bool isAdmin}) =>
      isAdmin || AppSettings.menuV2Enabled.value;
}

/// Ana sayfanın hesapladığı turnuva özeti; yan menü gösterir (ayrı sorgu
/// yok).
typedef HomeSummaryData = ({
  String leagueId,
  String season,
  int? week,
  int teams,
  int matches,
  int goals,
  int live,
});

class HomeSummary {
  HomeSummary._();

  static final current = ValueNotifier<HomeSummaryData?>(null);

  /// Çizim sırasında çağrılır: değer değiştiyse çerçeve bitince yazılır.
  static void publish(HomeSummaryData data) {
    if (current.value == data) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current.value != data) current.value = data;
    });
  }
}
