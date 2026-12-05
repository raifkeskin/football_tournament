import 'package:flutter/material.dart';

import '../../core/widgets/app_logo.dart';
import '../../core/widgets/app_name_band.dart';
import '../auth/screens/login_screen.dart';

/// yonetim.ligmasasi.com/masa girişi: bilgisayarda solda Maç Masası tanıtımı,
/// sağda giriş formu; tüm pencere. Girişten sonra masa doğrudan açılır
/// (NotificationRouter 'desk'). Dar pencerede yalnız giriş formu.
class DeskLoginScreen extends StatefulWidget {
  const DeskLoginScreen({super.key});

  @override
  State<DeskLoginScreen> createState() => _DeskLoginScreenState();
}

class _DeskLoginScreenState extends State<DeskLoginScreen> {
  ModalRoute<dynamic>? _route;

  static const _page = Color(0xFF0A1426);
  static const _green = Color(0xFF22C55E);
  static const _mut = Color(0xFF94A3B8);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _route = ModalRoute.of(context);
      LeagueSwitchScope.setBandHidden(_route, true);
      LeagueSwitchScope.setWebWide(_route, true);
    });
  }

  @override
  void dispose() {
    LeagueSwitchScope.setBandHidden(_route, false);
    LeagueSwitchScope.setWebWide(_route, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const form = LoginScreen(gate: true);
    return Scaffold(
      backgroundColor: _page,
      body: LayoutBuilder(
        builder: (context, k) {
          if (k.maxWidth < 900) return form;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _intro(k.maxWidth)),
              const SizedBox(width: 520, child: form),
            ],
          );
        },
      ),
    );
  }

  Widget _intro(double w) {
    final big = w >= 1300;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B3B2A), Color(0xFF0A1426)],
        ),
        border: Border(right: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: big ? 72 : 48, vertical: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                AppLogo(size: 44),
                SizedBox(width: 12),
                Text(
                  'LİG MASASI',
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    fontSize: 24,
                    letterSpacing: 1,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _pitch(big),
                  ),
                ),
              ),
            ),
            const Text(
              'Turnuva sahibi, bölge sorumlusu ve görevliler için.',
              style: TextStyle(color: _mut, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _pitch(bool big) => [
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Text(
        'TURNUVA YÖNETİMİ · WEB',
        style: TextStyle(
          color: _green,
          fontWeight: FontWeight.w800,
          fontSize: 12,
          letterSpacing: 1.2,
        ),
      ),
    ),
    const SizedBox(height: 14),
    Text(
      'Maç Masası',
      style: TextStyle(
        fontFamily: 'BarlowCondensed',
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w800,
        fontSize: big ? 72 : 56,
        height: 1,
        color: Colors.white,
      ),
    ),
    const SizedBox(height: 12),
    Text(
      'Canlı maç sahada, tek ekranda.',
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.86),
        fontSize: big ? 22 : 19,
        fontWeight: FontWeight.w600,
      ),
    ),
    const SizedBox(height: 36),
    _point(
      Icons.sports_soccer_rounded,
      'Olayı sahada gir',
      'Oyuncuya tıkla ya da klavyeden yaz: G 9 Enter = gol.',
    ),
    _point(
      Icons.today_rounded,
      'Günün maçları tek listede',
      'Esame ve hakem eksikleri maçtan önce görünür.',
    ),
    _point(
      Icons.bolt_rounded,
      'Gerisi kendiliğinden',
      'Gol bildirimi, canlı skor ve sonuç haberi otomatik.',
    ),
  ];

  Widget _point(IconData icon, String title, String sub) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: _green, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 2),
              Text(sub, style: const TextStyle(color: _mut, fontSize: 14.5)),
            ],
          ),
        ),
      ],
    ),
  );
}
