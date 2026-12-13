import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../../identity/identity_verify_screen.dart';
import '../../identity/my_identity.dart';
import '../../identity/verified_badge.dart';
import 'my_week_card.dart';
import 'season_health_card.dart';

/// Futbolcunun bekleyen işleri (Sana Özel "!" sekmesi): kimlik doğrulama /
/// ibraz ve sağlık beyanı. Açıkken bu uyarılar ana sayfada ayrıca
/// gösterilmez. Yeni özellik: admin her zaman, diğerleri
/// my_week_todo_enabled açıksa.
abstract final class MyTodo {
  static bool on(AppSessionState s) =>
      s.playerId != null &&
      MyWeekCard.enabledFor(s) &&
      (s.isAdmin || AppSettings.myWeekTodoEnabled.value);

  static Listenable get changes => Listenable.merge([
    MyIdentity.state,
    SeasonHealthCard.pending,
    IdentityService.changes,
    IdentityAccess.changes,
  ]);

  static String? _loadedFor;

  /// Verileri bir kez okur (kişi değişince yeniden).
  static void ensureLoaded(AppSessionState s) {
    final pid = s.playerId;
    if (pid == null || _loadedFor == pid) return;
    _loadedFor = pid;
    if (MyIdentity.state.value == null) MyIdentity.load();
    if (SeasonHealthCard.enabledFor(s)) SeasonHealthCard.refresh();
    if (_phone()) {
      IdentityService.isVerified(pid).then((_) {}, onError: (_) {});
    }
  }

  static bool _phone() =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Ana sayfadaki kimlik kartının gösterdiği durum (doğrula / ibraz onay
  /// bekliyor).
  static bool _identityCard() =>
      AppSettings.identityMediaLockEnabled.value &&
      AppSettings.identityHomeCardEnabled.value &&
      (MyIdentity.needsAction ||
          (MyIdentity.isPlayer &&
              MyIdentity.method == null &&
              MyIdentity.pending));

  /// Selamlamadaki "Profilini onayla" rozetinin durumu.
  static bool _verifyChip(AppSessionState s) {
    final pid = (s.playerId ?? '').trim();
    if (!_phone() || pid.isEmpty || !IdentityAccess.visible(s)) return false;
    return IdentityService.cached(pid) == false;
  }

  static bool _health(AppSessionState s) =>
      SeasonHealthCard.enabledFor(s) &&
      SeasonHealthCard.pending.value.isNotEmpty;

  static int count(AppSessionState s) {
    if (!on(s)) return 0;
    return ((_identityCard() || _verifyChip(s)) ? 1 : 0) + (_health(s) ? 1 : 0);
  }
}

/// "!" sekmesinin içi: bekleyen işler alt alta.
class MyTodoPage extends StatelessWidget {
  const MyTodoPage({super.key, required this.session});

  final AppSessionState session;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (MyTodo._identityCard())
          const HomeIdentityCard()
        else if (MyTodo._verifyChip(session))
          _VerifyTile(playerId: session.playerId!),
        if (MyTodo._health(session)) const SeasonHealthCard(),
      ],
    );
  }
}

class _VerifyTile extends StatelessWidget {
  const _VerifyTile({required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: kVerifiedBlue.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await IdentityVerifyScreen.open(context);
            await IdentityService.isVerified(playerId);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kVerifiedBlue.withValues(alpha: 0.5)),
            ),
            child: const Row(
              children: [
                Icon(Icons.verified_rounded, color: kVerifiedBlue, size: 26),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Profilini Onayla',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Kimliğini okut, profilin mavi tikli olsun.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: Colors.white54),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
