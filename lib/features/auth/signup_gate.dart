import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/widgets/admin_form.dart' show kAdminMuted;
import '../../core/widgets/admin_page.dart';
import 'screens/login_screen.dart';

/// Giriş yapmamış (misafir) kullanıcı mı? Anonim oturum da misafir sayılır
/// (AppSession'da `user` null).
bool isGuest(BuildContext context) {
  try {
    return AppSession.of(context).value.user == null;
  } catch (_) {
    return true;
  }
}

/// Afiş paylaşım düğmesinin durumu.
/// - share: paylaşabilir.
/// - signup: misafir; düğme görünür, basınca kayıt penceresi.
/// - hidden: girişli ama yetkisiz (ör. taraftar); düğme yok.
enum PosterAccess { share, signup, hidden }

/// Futbolcu / takım sorumlusu afişleri: misafir kayda yönlenir; yetkililer
/// (admin, kurucu, turnuvada bölgesi olan sorumlu) her zaman paylaşır.
/// [teamIds] verilirse yalnız o takımların futbolcusu ve sorumlusu; verilmezse
/// herhangi bir futbolcu ya da takım sorumlusu. Taraftar paylaşamaz.
PosterAccess memberPosterAccess(
  BuildContext context, {
  required String? leagueId,
  Iterable<String?>? teamIds,
}) {
  if (isGuest(context)) return PosterAccess.signup;
  final s = AppSession.of(context).value;
  if (s.canSharePosters(leagueId)) return PosterAccess.share;
  final ok = teamIds == null
      ? (s.playerId != null || s.managedTeams.isNotEmpty)
      : teamIds.any(
          (t) =>
              t != null &&
              (t == s.teamId || s.managedTeams.any((m) => m.teamId == t)),
        );
  return ok ? PosterAccess.share : PosterAccess.hidden;
}

/// Girişli herkesin (taraftar dahil) paylaşabildiği afişler: misafir kayda
/// yönlenir.
PosterAccess loggedInPosterAccess(BuildContext context) =>
    isGuest(context) ? PosterAccess.signup : PosterAccess.share;

/// Misafir bir takımın sayfasını açmak isteyince: kayıt penceresi. Kayıtlı
/// kullanıcıda `false` (sayfa açılır); misafirde `true` (açılmaz).
Future<bool> teamSignupGate(BuildContext context) => signupGate(
  context,
  title: 'Takımı görmek için kayıt ol',
  message:
      'Takımların kadrosu, fikstürü ve istatistikleri kayıtlı kullanıcılara '
      'açık. Ücretsiz kayıt ol, takımını takip et.',
);

/// Misafir paylaş / beğen / yorum gibi bir düğmeye bastığında açılan kayıt
/// penceresi. "Kayıt ol" ve "Giriş yap" giriş ekranını açar (misafir modu
/// kapanır). Kayıtlı kullanıcıda hiçbir şey yapmadan `false` döner; böylece
/// çağıran `if (await signupGate(...)) return;` ile kullanır.
Future<bool> signupGate(
  BuildContext context, {
  String title = 'Paylaşmak için kayıt ol',
  String message =
      'Afişleri ve gol videolarını Instagram ve WhatsApp\'ta paylaş, '
      'beğen ve yorum yaz.',
}) async {
  if (!isGuest(context)) return false;
  final go = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    backgroundColor: const Color(0xFF141E31),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _GateSheet(title: title, message: message),
  );
  if (go == true && context.mounted) {
    await GuestMode.set(false);
    if (!context.mounted) return true;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'LoginScreen'),
        builder: (_) => const LoginScreen(gate: true),
      ),
      (route) => false,
    );
  }
  return true;
}

/// Kilitli düğme rozeti: misafirde simgenin köşesine küçük kilit.
class LockBadge extends StatelessWidget {
  const LockBadge({super.key, required this.child, required this.locked});

  final Widget child;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    if (!locked) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            width: 16,
            height: 16,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFF2C14E),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF0B1220), width: 1.5),
            ),
            child: const Icon(
              Icons.lock_rounded,
              size: 9,
              color: Color(0xFF111111),
            ),
          ),
        ),
      ],
    );
  }
}

class _GateSheet extends StatelessWidget {
  const _GateSheet({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    Widget perk(String t) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(Icons.check_rounded, size: 18, color: kAdminAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0x33F2C14E),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock_open_rounded,
                    color: Color(0xFFF2C14E),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              message,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 6),
            perk('Kendi gollerin ve maçların profilinde'),
            perk('Takımının maç bildirimleri'),
            perk('Gollere beğeni ve yorum'),
            const SizedBox(height: 18),
            SizedBox(
              height: 50,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  foregroundColor: kAdminOnAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'KAYIT OL · 1 dk',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 46,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Zaten hesabım var · Giriş yap'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
