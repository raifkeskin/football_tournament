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

/// Yeni ana sayfa görünümü (home_v2_enabled): "Bu hafta sen" kartı
/// kişisel şeritli, kart varken selamlama sade, bölüm başlıkları şeritli.
/// Kapalıyken admin ve deneme listesi (home_v2_users) görür.
class HomeV2 {
  HomeV2._();

  static bool on({required bool isAdmin, String? uid}) =>
      isAdmin ||
      AppSettings.homeV2Enabled.value ||
      (uid != null && AppSettings.homeV2Users.value.contains(uid));
}

/// Yönetim Paneli'nden erteleme / iptal / tarih belirleme
/// (panel_postpone_enabled): kapalıyken yalnız admin.
class PanelPostpone {
  PanelPostpone._();

  static bool on({required bool isAdmin}) =>
      isAdmin || AppSettings.panelPostponeEnabled.value;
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
