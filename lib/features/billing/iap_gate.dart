import 'package:flutter/foundation.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';

/// Uygulama içi satın alma kapısı. Kapalıyken yalnız admin ve deneme listesi
/// (iap_preview_users) görür; sunucu (iap-verify) aynı kuralı uygular.
/// Web'de mağaza yok: satın alma yalnız iOS / Android uygulamasında.
abstract final class IapGate {
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  /// Deneme listesinde mi (iap_preview_users; Apple inceleme hesabı dahil).
  static bool preview(AppSessionState s) {
    final uid = s.user?.id;
    return uid != null && AppSettings.iapPreviewUsers.value.contains(uid);
  }

  /// Turnuva sezon ücreti (maç paketi).
  static bool tournamentOn(AppSessionState s) =>
      s.isAdmin || AppSettings.iapTournamentEnabled.value || preview(s);

  /// Premium abonelik.
  static bool premiumOn(AppSessionState s) =>
      s.isAdmin || AppSettings.iapPremiumEnabled.value || preview(s);
}
