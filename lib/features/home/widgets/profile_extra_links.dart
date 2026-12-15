import 'package:flutter/material.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/league_access.dart';
import '../../../core/services/menu_v2.dart';
import 'feedback_dialog.dart';
import '../../../core/services/app_style.dart';

/// Yeni menüde (menu_v2_enabled) menüden kalkan "Sorun Bildir" ve gizli
/// turnuva için "Turnuva Kodu Gir": Profil'in altında. Bildirim ayarları
/// zaten profilde / zil ekranında. Eski menüde (kapı kapalı) görünmez.
class ProfileExtraLinks extends StatelessWidget {
  const ProfileExtraLinks({
    super.key,
    this.padding = EdgeInsets.zero,
    this.bar = false,
  });

  final EdgeInsets padding;

  /// Misafir (giriş ekranı): altta ince, ortalı iki bağlantı.
  final bool bar;

  @override
  Widget build(BuildContext context) {
    final s = AppSession.of(context).value;
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettings.menuV2Enabled,
        AppSettings.privateLeaguesEnabled,
      ]),
      builder: (context, _) {
        if (!MenuV2.on(isAdmin: s.isAdmin)) return const SizedBox.shrink();
        final loggedIn = s.user != null && !s.user!.isAnonymous;
        final items = [
          (
            Icons.chat_bubble_outline_rounded,
            'Sorun Bildir',
            () => showFeedbackDialog(context, role: loggedIn ? s.role : null),
          ),
          if (AppSettings.privateLeaguesEnabled.value)
            (
              Icons.key_rounded,
              'Turnuva Kodu Gir',
              () => showLeagueCodeDialog(context),
            ),
        ];
        final accent = AppAccent.light;
        if (bar) {
          return Padding(
            padding: padding,
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                for (final (icon, label, onTap) in items)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: accent),
                    onPressed: onTap,
                    icon: Icon(icon, size: 18),
                    label: Text(
                      label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          );
        }
        return Padding(
          padding: padding,
          child: Material(
            color: AppStyle.c(0xFF1E293B),
            borderRadius: AppStyle.r(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, (icon, label, onTap)) in items.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(icon, color: accent, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white38,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
