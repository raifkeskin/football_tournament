import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../team/photos/league_photo_flow.dart';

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

  /// İzin yoksa false döner: futbolcu kendi turnuva fotoğrafını kılavuzlu
  /// kamerayla çekebiliyorsa (self_guided_photo_enabled) o akış açılır
  /// ([onSaved] kayıttan sonra), değilse "Fotoğrafını turnuva sorumlusu
  /// ekler" denir.
  static Future<bool> ensure(
    BuildContext context, {
    VoidCallback? onSaved,
  }) async {
    final s = AppSession.of(context).value;
    if (allowed(s)) return true;
    final pid = (s.playerId ?? '').trim();
    if (pid.isNotEmpty && AppSettings.selfGuidedPhotoEnabled.value) {
      final ok = await LeaguePhotoFlow.start(
        context,
        playerId: pid,
        name: (s.displayName ?? '').trim(),
      );
      if (ok) onSaved?.call();
      return false;
    }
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
