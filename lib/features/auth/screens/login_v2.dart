import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../core/services/app_settings.dart';
import '../../basketball/basketball_gate.dart';
import '../../tournament_request/tournament_request.dart';
import '../registration/register_fan_screen.dart';
import '../registration/register_player_screen.dart';
import 'online_registration_screen.dart';

/// Yeni giriş ekranı (login_v2_enabled): tam ekran saha zemini, spor
/// anahtarı; rol seçimi yalnız kayıtta. Kapalıyken eski ekran aynen.
class LoginV2 {
  LoginV2._();

  static bool get on => AppSettings.loginV2Enabled.value;

  static const football = Color(0xFF16A34A);
  static const basketball = Color(0xFFF97316);

  static Color accentOf(String sport) =>
      sport == Sport.basketball ? basketball : football;
}

/// Tam ekran saha zemini: futbolda çim, basketbolda parke; aşağı doğru
/// koyulaşır (yazılar okunsun).
class LoginCourtBackground extends StatelessWidget {
  const LoginCourtBackground({super.key, required this.sport});

  final String sport;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          // Boyut verilmezse CustomPaint sıfır boyutta kalır (görünmez).
          child: SizedBox.expand(
            key: ValueKey(sport),
            child: CustomPaint(
              painter: _CourtPainter(sport == Sport.basketball),
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.35, 0.65, 0.9],
              colors: [
                Color(0x20111827),
                Color(0x66111827),
                Color(0xB3111827),
                Color(0xEB111827),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CourtPainter extends CustomPainter {
  _CourtPainter(this.basket);

  final bool basket;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final base = Paint()
      ..color = basket ? const Color(0xFFC2410C) : const Color(0xFF15803D);
    canvas.drawRect(Offset.zero & size, base);
    // Çim şeritleri / parke tahtaları.
    final stripe = Paint()
      ..color = basket ? const Color(0x599A3412) : const Color(0xFF166534);
    if (basket) {
      for (var x = 0.0; x < w; x += 26) {
        canvas.drawRect(Rect.fromLTWH(x, 0, 13, h), stripe);
      }
    } else {
      for (var y = 0.0; y < h; y += 60) {
        canvas.drawRect(Rect.fromLTWH(0, y, w, 30), stripe);
      }
    }
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    const m = 14.0;
    canvas.drawRect(Rect.fromLTWH(m, m, w - 2 * m, h - 2 * m), line);
    canvas.drawLine(Offset(m, h / 2), Offset(w - m, h / 2), line);
    final cx = w / 2;
    if (basket) {
      canvas.drawCircle(Offset(cx, h / 2), w * 0.14, line);
      for (final top in [true, false]) {
        final y0 = top ? m : h - m;
        final dir = top ? 1.0 : -1.0;
        final keyW = w * 0.3;
        final keyH = h * 0.2;
        canvas.drawRect(
          Rect.fromLTWH(cx - keyW / 2, top ? y0 : y0 - keyH, keyW, keyH),
          line,
        );
        canvas.drawCircle(Offset(cx, y0 + dir * keyH), keyW / 2, line);
        // Üçlük çizgisi.
        final r = w * 0.38;
        final path = Path()
          ..moveTo(cx - r, y0)
          ..lineTo(cx - r, y0 + dir * h * 0.1)
          ..arcToPoint(
            Offset(cx + r, y0 + dir * h * 0.1),
            radius: Radius.circular(r),
            clockwise: !top,
          )
          ..lineTo(cx + r, y0);
        canvas.drawPath(path, line);
      }
    } else {
      canvas.drawCircle(Offset(cx, h / 2), w * 0.17, line);
      for (final top in [true, false]) {
        final y0 = top ? m : h - m;
        final boxW = w * 0.56;
        final boxH = h * 0.15;
        final smallW = w * 0.28;
        final smallH = h * 0.055;
        canvas.drawRect(
          Rect.fromLTWH(cx - boxW / 2, top ? y0 : y0 - boxH, boxW, boxH),
          line,
        );
        canvas.drawRect(
          Rect.fromLTWH(
            cx - smallW / 2,
            top ? y0 : y0 - smallH,
            smallW,
            smallH,
          ),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CourtPainter old) => old.basket != basket;
}

/// Spor seçimi (tasarım B): iki alçak kart, canlı ⚽ / 🏀. Seçili kart
/// sporun renginde dolu, diğeri koyu cam.
class LoginSportCards extends StatelessWidget {
  const LoginSportCards({
    super.key,
    required this.sport,
    required this.onChanged,
  });

  final String sport;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    Widget card(String s, String emoji, String title, List<Color> colors) {
      final on = sport == s;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: title,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 58,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: on
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors,
                    )
                  : null,
              color: on ? null : const Color(0xCC0F172A),
              border: on
                  ? null
                  : Border.all(color: Colors.white.withValues(alpha: 0.14)),
              boxShadow: on
                  ? const [
                      BoxShadow(
                        color: Color(0x73000000),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onChanged == null ? null : () => onChanged!(s),
                // Kartı doldurur; içerik dikey ve yatay ortada.
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Canlı, renkli top (sistem emojisi).
                          Text(
                            emoji,
                            style: const TextStyle(fontSize: 26, height: 1.1),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                title,
                                maxLines: 1,
                                style: TextStyle(
                                  color: on
                                      ? Colors.white
                                      : const Color(0xFFCBD5E1),
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (on)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 4,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        card(Sport.football, '⚽', 'FUTBOL', const [
          Color(0xFF22C55E),
          Color(0xFF0F6B35),
        ]),
        const SizedBox(width: 8),
        card(Sport.basketball, '🏀', 'BASKETBOL', const [
          Color(0xFFF97316),
          Color(0xFF9A3412),
        ]),
      ],
    );
  }
}

/// Telefon + şifre için tek buzlu cam kart (saha arkadan görünür).
class LoginGlassCard extends StatelessWidget {
  const LoginGlassCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: Colors.white.withValues(alpha: 0.13),
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Cam karttaki satır: ikon, küçük etiket, alan; yazılırken sol kenarda
/// sporun renginde çizgi ve hafif renk.
class LoginGlassField extends StatelessWidget {
  const LoginGlassField({
    super.key,
    required this.icon,
    required this.label,
    required this.focusNode,
    required this.accent,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final FocusNode focusNode;
  final Color accent;
  final Widget child;
  final Widget? trailing;

  static InputDecoration decoration({String? prefixText, String? hintText}) =>
      InputDecoration(
        isDense: true,
        // Temadaki dolgu kapalı: alanın arkasında ayrı kutu görünmesin.
        filled: false,
        fillColor: Colors.transparent,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: const EdgeInsets.only(top: 2, bottom: 2),
        prefixText: prefixText,
        prefixStyle: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w800,
        ),
        hintText: hintText,
        hintStyle: TextStyle(
          color: Colors.white.withValues(alpha: 0.45),
          fontWeight: FontWeight.w600,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: focusNode,
      builder: (context, _) {
        final on = focusNode.hasFocus;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: focusNode.requestFocus,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
            decoration: BoxDecoration(
              gradient: on
                  ? LinearGradient(
                      colors: [
                        accent.withValues(alpha: 0.28),
                        Colors.transparent,
                      ],
                      stops: const [0, 0.7],
                    )
                  : null,
              border: Border(
                left: BorderSide(
                  color: on ? accent : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: on ? Colors.white : Colors.white70),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child,
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Üstten basketbol sahası ikonu (Taraftar kartında, basketbolda).
class _CourtIcon extends StatelessWidget {
  const _CourtIcon();

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(30, 26), painter: _CourtIconPainter());
}

class _CourtIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, w - 2, h - 2),
      const Radius.circular(2),
    );
    canvas.drawRRect(r, p);
    canvas.drawLine(Offset(w / 2, 1), Offset(w / 2, h - 1), p);
    canvas.drawCircle(Offset(w / 2, h / 2), h * 0.16, p);
    final keyH = h * 0.42;
    canvas.drawRect(Rect.fromLTWH(1, (h - keyH) / 2, w * 0.16, keyH), p);
    canvas.drawRect(
      Rect.fromLTWH(w - 1 - w * 0.16, (h - keyH) / 2, w * 0.16, keyH),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Kayıt Ol (yeni giriş ekranından): "Nasıl katılıyorsun?" — Saha,
/// Kulübe, Taraftar. Seçince bugünkü kayıt adımları.
class RegisterRoleScreen extends StatelessWidget {
  const RegisterRoleScreen({super.key, required this.sport});

  final String sport;

  static Future<void> open(BuildContext context, String sport) {
    // Kendi kaydı kapalıyken eski kayıt talebi (rol sorulmaz).
    if (!AppSettings.selfRegistrationEnabled.value) {
      return Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'OnlineRegistrationScreen'),
          builder: (_) => const OnlineRegistrationScreen(),
        ),
      );
    }
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'RegisterRoleScreen'),
        builder: (_) => RegisterRoleScreen(sport: sport),
      ),
    );
  }

  void _push(BuildContext context, String name, Widget screen) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: name),
          builder: (_) => screen,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final basket = sport == Sport.basketball;
    final accent = LoginV2.accentOf(sport);
    final dark = basket ? const Color(0xFF7C2D12) : const Color(0xFF14532D);
    Widget role({
      required List<Color> colors,
      required Widget icon,
      required String title,
      required String subtitle,
      required String detail,
      required VoidCallback onTap,
    }) {
      return Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(child: icon),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          detail,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF111827),
      body: Stack(
        fit: StackFit.expand,
        children: [
          LoginCourtBackground(sport: sport),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.black.withValues(alpha: 0.4),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                    label: const Text(
                      'Girişe dön',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'NASIL KATILIYORSUN?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    shadows: [Shadow(blurRadius: 8, color: Colors.black54)],
                  ),
                ),
                const SizedBox(height: 16),
                role(
                  colors: [accent, dark],
                  icon: Icon(
                    basket
                        ? Icons.sports_basketball_rounded
                        : Icons.sports_soccer_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                  title: 'Saha',
                  subtitle: basket ? 'Basketbolcuyum' : 'Futbolcuyum',
                  detail: 'Takımımın kadrosundayım',
                  onTap: () => _push(
                    context,
                    'RegisterPlayerScreen',
                    const RegisterPlayerScreen(),
                  ),
                ),
                const SizedBox(height: 12),
                role(
                  colors: const [Color(0xFFF59E0B), Color(0xFF9A5B06)],
                  icon: const Icon(
                    Icons.assignment_ind_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                  title: 'Kulübe',
                  subtitle: 'Turnuva / Takım Sorumlusuyum',
                  detail: 'Takım ya da turnuva yönetiyorum',
                  // Turnuva sorumlusu turnuva talebi akışından gelir.
                  onTap: () => TournamentRequestAccess.open(context),
                ),
                const SizedBox(height: 12),
                role(
                  colors: const [Color(0xFF2563EB), Color(0xFF172554)],
                  icon: basket
                      ? const _CourtIcon()
                      : const Icon(
                          Icons.stadium_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                  title: 'Taraftar',
                  subtitle: 'Turnuvaları takip ediyorum',
                  detail: 'Skorlar, bildirimler, takip listesi',
                  onTap: () => _push(
                    context,
                    'RegisterFanScreen',
                    const RegisterFanScreen(),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Rolünü seç; telefonunla hesap açma adımları devam eder.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13,
                    shadows: const [
                      Shadow(blurRadius: 4, color: Colors.black54),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
