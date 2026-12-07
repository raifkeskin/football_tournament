import '../../core/services/app_settings.dart';
import '../../core/services/view_as.dart';

/// Turnuvanın sporu (leagues.sport).
abstract final class Sport {
  static const football = 'football';
  static const basketball = 'basketball';

  static String parse(dynamic v) => v == basketball ? basketball : football;

  static String label(String sport) =>
      sport == basketball ? 'Basketbol' : 'Futbol';
}

/// Basketbol kapısı (basketball_enabled): kapalıyken admin ve deneme listesi
/// (basketball_users). Sunucuda basketball_on() aynı kuralı uygular.
abstract final class BasketballGate {
  /// Admin bilgisi ActiveTournament'ın lig listesini yüklerken öğrenilir.
  static bool isAdmin = false;

  static bool get on {
    // Admin panelinden gizlendiyse admin dahil kimse görmez.
    if (!AppSettings.basketballVisible.value) return false;
    if (isAdmin || AppSettings.basketballEnabled.value) return true;
    final uid = Me.id;
    return uid != null && AppSettings.basketballUsers.value.contains(uid);
  }
}
