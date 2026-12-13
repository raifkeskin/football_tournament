import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import 'iap_gate.dart';
import 'iap_service.dart';
import 'premium_screen.dart';

/// Premium'a bağlanabilecek özellikler. Hangisinin premium olduğu
/// `iap_products.premium_features` listesinden okunur (sürüm gerekmez);
/// listede olmayan özellik herkese açıktır.
abstract final class PremiumFeature {
  static const goalVideoShare = 'goal_video_share';
  static const posters = 'posters';
  static const goalVideos = 'goal_videos';
  static const keyMoments = 'key_moments';
  static const detailedStats = 'detailed_stats';
  static const userClips = 'user_clips';

  static const labels = <String, String>{
    goalVideos: 'Gol videolarını izle',
    keyMoments: 'Önemli anları izle (kaçan pozisyonlar dahil)',
    goalVideoShare: 'Gol videolarını paylaş',
    posters: 'Tüm afişleri paylaş',
    detailedStats: 'Detaylı istatistikler',
    userClips: 'Maçtan kesit al (maç başına 2 hak)',
  };
}

/// Premium kilidinden muaf roller (`iap_products.premium_exempt_roles`,
/// sürümsüz değişir). Anahtarlar: owner (kurucu), region (bölge sorumlusu),
/// manager (takım sorumlusu), player (futbolcu), user (taraftar).
bool premiumExempt(AppSessionState s) {
  final roles = AppSettings.iapPremiumExemptRoles.value;
  return (roles.contains('owner') && s.isLeagueOwner) ||
      (roles.contains('region') && s.isRegionOwner) ||
      (roles.contains('manager') && s.isManager) ||
      (roles.contains('player') && s.role == 'player') ||
      (roles.contains('user') && s.role == 'user');
}

/// Özellik bu kullanıcı için premium kilidinde mi? (admin hiç kilitlenmez;
/// premium kapısı kapalıyken deneme listesi dışında kimse kilitlenmez.)
bool premiumLocked(AppSessionState s, String feature) =>
    !s.isAdmin &&
    !premiumExempt(s) &&
    IapGate.premiumOn(s) &&
    AppSettings.iapPremiumFeatures.value.contains(feature);

/// Kilitliyse ve kullanıcı premium değilse Premium ekranını açar.
/// true dönerse işlem yapılmaz (kullanıcı premium almadı).
Future<bool> premiumGate(BuildContext context, String feature) async {
  final s = AppSession.of(context).value;
  if (!premiumLocked(s, feature)) return false;
  final iap = IapService.instance;
  if (await iap.hasPremium()) return false;
  if (!context.mounted) return true;
  await PremiumScreen.open(context, feature: feature);
  return !(await iap.hasPremium());
}
