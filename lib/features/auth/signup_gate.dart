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

/// Kayıt penceresinin bağlamı: üst görsel, küçük başlık, başlık ve öne
/// çıkan fayda buna göre değişir; pencerenin geri kalanı her yerde aynı.
enum GateKind {
  share,
  poster,
  goals,
  video,
  player,
  team,
  social,
  profile,
  news,
  media,
}

class _GateText {
  const _GateText(this.eyebrow, this.title, this.focus);
  final String eyebrow;
  final String title;

  /// Öne çıkan (ilk, vurgulu) fayda etiketinin sırası [_perks] içinde.
  final int focus;
}

const _texts = <GateKind, _GateText>{
  GateKind.share: _GateText('PAYLAŞ', 'Paylaşmak için kayıt ol', 1),
  GateKind.poster: _GateText(
    'AFİŞİN HAZIR',
    'Afişi Instagram ve WhatsApp\'ta paylaş',
    1,
  ),
  GateKind.goals: _GateText(
    'HAFTANIN GOLLERİ',
    'Bu haftanın gollerini kaçırma',
    0,
  ),
  GateKind.video: _GateText('GOL VİDEOSU', 'Golü izlemek için kayıt ol', 0),
  GateKind.player: _GateText(
    'OYUNCU KARTI',
    'Oyuncu kartları kayıtlı üyelere açık',
    2,
  ),
  GateKind.team: _GateText(
    'TAKIM SAYFASI',
    'Kadro ve maçlar kayıtlı üyelere açık',
    4,
  ),
  GateKind.social: _GateText(
    'BEĞEN · YORUM',
    'Beğenmek ve yorum yazmak için kayıt ol',
    3,
  ),
  GateKind.profile: _GateText('PROFİLİN', 'Profilini sahiplen', 2),
  GateKind.news: _GateText(
    'HABERLER',
    'Haberin devamı kayıtlı üyelere açık',
    3,
  ),
  GateKind.media: _GateText(
    'MAÇ MEDYASI',
    'Fotoğraf, röportaj ve canlı yayın kayıtlı üyelere açık',
    0,
  ),
};

const _perks = <(IconData, String)>[
  (Icons.play_arrow_rounded, 'Golleri izle'),
  (Icons.ios_share_rounded, 'Afiş paylaş'),
  (Icons.badge_outlined, 'Oyuncu kartları'),
  (Icons.favorite_rounded, 'Beğen · yorum'),
  (Icons.notifications_rounded, 'Takım bildirimi'),
];

/// Misafir bir şeye bastığında (paylaş, gol videosu, oyuncu kartı, beğeni…)
/// alttan açılan ortak kayıt penceresi. "Kayıt ol" ve "Giriş yap" giriş
/// ekranını açar (misafir modu kapanır). Kayıtlı kullanıcıda hiçbir şey
/// yapmadan `false` döner; çağıran `if (await signupGate(...)) return;` ile
/// kullanır. [title] / [message] / [hero] verilmezse [kind]'ın varsayılanı.
Future<bool> signupGate(
  BuildContext context, {
  GateKind kind = GateKind.share,
  String? title,
  String? message,
  Widget? hero,
}) async {
  if (!isGuest(context)) return false;
  final go = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SignupGateBody(
      kind: kind,
      title: title,
      message: message,
      hero: hero,
      onAnswer: (v) => Navigator.pop(ctx, v),
    ),
  );
  if (go == true && context.mounted) await _goSignup(context);
  return true;
}

Future<void> _goSignup(BuildContext context) async {
  await GuestMode.set(false);
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'LoginScreen'),
      builder: (_) => const LoginScreen(gate: true),
    ),
    (route) => false,
  );
}

/// Haftanın Golleri penceresinin üst görseli: gol sayısı, hafta, golcülerin
/// baş harfleri.
class GateGoalsHero extends StatelessWidget {
  const GateGoalsHero({
    super.key,
    required this.count,
    this.week,
    this.names = const [],
  });

  final int count;
  final int? week;
  final List<String> names;

  static String _initials(String n) {
    final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    return p.take(2).map((e) => e.characters.first).join().toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    const faceColors = [
      Color(0xFFF59E0B),
      Color(0xFF38BDF8),
      Color(0xFFA3E635),
    ];
    final shown = names.take(3).toList();
    final more = names.length - shown.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
            fontFamily: 'BarlowCondensed',
            fontSize: 76,
            height: 0.95,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
          ),
        ),
        _Eyebrow(week == null ? 'GOL' : 'GOL · $week. HAFTA'),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < shown.length + (more > 0 ? 1 : 0); i++)
                Align(
                  widthFactor: 0.78,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < shown.length
                          ? faceColors[i % faceColors.length]
                          : const Color(0xFF334155),
                      border: Border.all(
                        color: const Color(0xFF10302C),
                        width: 2.5,
                      ),
                    ),
                    child: Text(
                      i < shown.length ? _initials(shown[i]) : '+$more',
                      style: TextStyle(
                        color: i < shown.length
                            ? const Color(0xFF1C1917)
                            : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(
        color: kAdminAccent,
        fontFamily: 'BarlowCondensed',
        fontSize: 15,
        letterSpacing: 2,
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
      ),
    ),
  );
}

/// Bağlamın varsayılan üst görseli.
Widget _defaultHero(GateKind kind) {
  Widget circle(IconData icon, {Color? bg, Color? fg}) => Container(
    width: 76,
    height: 76,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: bg ?? Colors.white.withValues(alpha: 0.08),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Icon(icon, size: 38, color: fg ?? Colors.white),
  );
  final eyebrow = _Eyebrow(_texts[kind]!.eyebrow);
  final Widget art = switch (kind) {
    GateKind.poster || GateKind.share => Transform.rotate(
      angle: -0.07,
      child: Container(
        width: 92,
        height: 114,
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.85),
            width: 2,
          ),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          children: [
            const Text(
              'LİG MASASI',
              style: TextStyle(
                color: Color(0xFFFBBF24),
                fontSize: 9,
                letterSpacing: 1,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 8),
            const Icon(
              Icons.sports_soccer_rounded,
              color: Colors.white,
              size: 32,
            ),
            const Spacer(),
            for (final w in [1.0, 0.7]) ...[
              FractionallySizedBox(
                widthFactor: w,
                child: Container(
                  height: 6,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
    GateKind.goals || GateKind.video => circle(
      Icons.play_arrow_rounded,
      bg: Colors.white,
      fg: kAdminAccent,
    ),
    GateKind.player || GateKind.profile => circle(Icons.badge_rounded),
    GateKind.team => circle(Icons.groups_rounded),
    GateKind.news => circle(Icons.article_rounded),
    GateKind.media => circle(Icons.photo_library_rounded),
    GateKind.social => circle(
      Icons.favorite_rounded,
      fg: const Color(0xFFF87171),
    ),
  };
  return Column(mainAxisSize: MainAxisSize.min, children: [art, eyebrow]);
}

/// Ortak kayıt penceresinin içeriği. Alttan açılan pencerede ve oyuncu
/// kartının üstündeki ortalanmış kartta ([card]) kullanılır.
class SignupGateBody extends StatelessWidget {
  const SignupGateBody({
    super.key,
    this.kind = GateKind.share,
    this.title,
    this.message,
    this.hero,
    this.card = false,
    this.onAnswer,
  });

  final GateKind kind;
  final String? title;
  final String? message;
  final Widget? hero;

  /// true: köşeleri yuvarlak, ortada duran kart (tutamak yok).
  final bool card;

  /// true: kayıt / giriş. Verilmezse doğrudan giriş ekranına gider.
  final ValueChanged<bool>? onAnswer;

  @override
  Widget build(BuildContext context) {
    final t = _texts[kind]!;
    final focus = _perks[t.focus];
    final perks = [focus, ..._perks.where((p) => p != focus)];
    void answer() => onAnswer != null ? onAnswer!(true) : _goSignup(context);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!card)
          Center(
            child: Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        Center(child: hero ?? _defaultHero(kind)),
        const SizedBox(height: 14),
        Text(
          title ?? t.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        if ((message ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            message!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in perks)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: p == focus
                      ? kAdminAccent.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: p == focus
                        ? kAdminAccent.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      p.$1,
                      size: 14,
                      color: p == focus ? kAdminAccent : Colors.white70,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      p.$2,
                      style: TextStyle(
                        color: p == focus ? Colors.white : Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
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
            onPressed: answer,
            child: const Text(
              'ÜCRETSİZ KAYIT OL',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
            ),
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: answer,
          child: const Text.rich(
            TextSpan(
              text: 'Hesabın var mı? ',
              style: TextStyle(color: kAdminMuted, fontSize: 13),
              children: [
                TextSpan(
                  text: 'Giriş yap',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final deco = BoxDecoration(
      color: const Color(0xFF141E31),
      gradient: const RadialGradient(
        center: Alignment(0, -1.1),
        radius: 1.1,
        colors: [Color(0xFF065F46), Color(0xFF141E31)],
        stops: [0, 0.62],
      ),
      borderRadius: card
          ? BorderRadius.circular(22)
          : const BorderRadius.vertical(top: Radius.circular(26)),
      boxShadow: card
          ? const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 40,
                offset: Offset(0, 18),
              ),
            ]
          : null,
    );
    if (card) {
      return Container(
        decoration: deco,
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 8),
        child: body,
      );
    }
    return Container(
      decoration: deco,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: SafeArea(top: false, child: body),
    );
  }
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
