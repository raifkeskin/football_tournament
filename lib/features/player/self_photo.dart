import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';

/// Kişinin kendi profil fotoğrafını ekleyip ekleyemeyeceği. Sunucu aynı
/// kuralı self_photo_allowed() ile uygular (eski sürümler de korunur); bu
/// sınıf yalnız düğmeye basınca hata yerine açıklama göstermek içindir.
class SelfPhoto {
  SelfPhoto._();

  static bool allowed(AppSessionState s) =>
      AppSettings.selfPhotoUploadEnabled.value ||
      s.isAdmin ||
      s.isLeagueOwner ||
      s.isRegionOwner;

  /// İzin yoksa false döner ve "Fotoğrafını turnuva sorumlusu ekler" denir
  /// (turnuva fotoğrafını yalnız turnuva yetkilileri çeker).
  static Future<bool> ensure(
    BuildContext context, {
    VoidCallback? onSaved,
  }) async {
    final s = AppSession.of(context).value;
    if (allowed(s)) return true;
    if (!context.mounted) return false;
    await showAdminInfoDialog(
      context: context,
      title: 'Profil Fotoğrafı',
      message:
          'Fotoğrafını turnuva sorumlusu ekler. Turnuva fotoğrafları '
          'formayla ve standart kadrajda; takım sorumlusu ya da turnuva '
          'yetkilisi tarafından çekilir.',
      icon: Icons.photo_camera_front_rounded,
      iconColor: kAdminAccent,
    );
    return false;
  }
}
