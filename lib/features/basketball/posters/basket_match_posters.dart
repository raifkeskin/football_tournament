import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/photo_cutouts.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_page.dart';
import '../../match/models/match.dart';
import '../services/basketball_service.dart';
import '../../share/match_poster_designs.dart' show PosterSide;
import '../../share/poster_background.dart';
import '../../share/poster_share.dart';
import '../../share/standings_poster_designs.dart' show PosterSponsorBand;
import '../../share/standings_poster_picker.dart' show PosterSponsorField;
import '../../sponsors/sponsor.dart';

/// Basketbol maç afişlerinin varsayılan salon fotoğrafı (turnuvanın maç afişi
/// zemini yoksa). Kaynak: Wikimedia Commons, Capital One Arena (CC0);
/// logolar okunmasın diye dosyaya bulanık kaydedildi.
const kBasketPosterPhoto = AssetImage('assets/images/basket_salon.jpg');

/// Basketbol maç önü afişinin bilgisi. [accent] turnuvanın renginden gelir
/// (şerit, VS, top çerçevesi); takım zeminleri takımın kendi rengidir.
@immutable
class BasketPosterInfo {
  const BasketPosterInfo({
    required this.leagueName,
    required this.leagueLogo,
    required this.accent,
    required this.onAccent,
    required this.week,
    required this.home,
    required this.away,
    required this.venue,
    required this.category,
    required this.dateText,
    required this.timeText,
  });

  final String leagueName;
  final String leagueLogo;
  final Color accent;
  final Color onAccent;
  final int? week;
  final PosterSide home;
  final PosterSide away;

  /// Salon adı (boş olabilir).
  final String venue;

  /// Sezonun kategorisi ("U17", "A Takım"); yoksa sezon adı.
  final String category;

  /// "24 KASIM SALI"
  final String dateText;

  /// "18:00"
  final String timeText;

  String get weekText => (week ?? 0) <= 0 ? '' : '$week. HAFTA';

  /// "Sinan Erdem Spor Salonu · U17"
  String get venueLine =>
      [venue.trim(), category.trim()].where((e) => e.isNotEmpty).join(' · ');
}

/// Maç önü afiş tasarımları.
enum BasketPosterDesign {
  parke('Parke'),
  capraz('Çapraz'),
  takim('Takım');

  const BasketPosterDesign(this.label);

  final String label;
}

/// Afiş zemini: salon fotoğrafı ya da yalnız turnuva / takım renkleri.
enum BasketPosterBg {
  photo('Fotoğraflı'),
  plain('Sade');

  const BasketPosterBg(this.label);

  final String label;
}

// ------------------------------------------------------------------ ortak

const _navy = Color(0xFF111A2E);
const _cream = Color(0xFFFFF7EE);
const _ink = Color(0xFF1C2340);

const _shadow = [
  Shadow(color: Color(0xAA000000), blurRadius: 12, offset: Offset(0, 3)),
];

TextStyle _cond(
  double size, {
  Color color = Colors.white,
  double spacing = 0,
  double height = 1,
  List<Shadow>? shadows,
}) => GoogleFonts.barlowCondensed(
  fontSize: size,
  color: color,
  fontWeight: FontWeight.w800,
  letterSpacing: spacing,
  height: height,
  shadows: shadows,
);

TextStyle _body(double size, {Color color = Colors.white}) =>
    GoogleFonts.barlow(
      fontSize: size,
      color: color,
      fontWeight: FontWeight.w600,
      height: 1.2,
    );

Color _dark(Color c, double k) => Color.fromARGB(
  255,
  (c.r * 255 * k).round(),
  (c.g * 255 * k).round(),
  (c.b * 255 * k).round(),
);

/// Takım rengi zemin olarak: çok açık renk (beyaz vb.) beyaz yazıyı
/// okunmaz yapmasın diye koyulaştırılır.
Color _ground(Color c) => c.computeLuminance() > 0.45 ? _dark(c, 0.55) : c;

/// Salon fotoğrafı: turnuvanın maç afişi zemini, yoksa varsayılan salon.
class _PhotoLayer extends StatelessWidget {
  const _PhotoLayer();

  @override
  Widget build(BuildContext context) => Image(
    image: PosterBackground.of(context) ?? kBasketPosterPhoto,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
  );
}

/// En üstte turnuva logosu (varsa) ve adı.
class _TourHead extends StatelessWidget {
  _TourHead({required BasketPosterInfo info})
    : name = info.leagueName,
      logo = info.leagueLogo;

  const _TourHead.of({required this.name, required this.logo});

  final String name;
  final String logo;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (logo.trim().isNotEmpty) ...[
            PosterLogo(
              url: logo,
              name: name,
              size: st.pick(46, 34),
              shadow: true,
            ),
            SizedBox(height: st.pick(6, 4)),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              name.trim().trUpper,
              maxLines: 1,
              style: _cond(st.pick(15, 13), spacing: 2, shadows: _shadow),
            ),
          ),
        ],
      ),
    );
  }
}

/// Altta sponsor bandı (seçiliyse) ve Lig Masası imzası.
class _Foot extends StatelessWidget {
  const _Foot({required this.sponsors});

  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sponsors.isNotEmpty) ...[
          PosterSponsorBand(sponsors: sponsors),
          SizedBox(height: st.pick(8, 5)),
        ],
        const PosterAppMark(),
      ],
    );
  }

  /// Yerleşim hesabı için yaklaşık yükseklik.
  static double heightOf(PosterStyle st, List<Sponsor> sponsors) {
    final sp = PosterSponsorBand.heightOf(st, sponsors);
    return st.pick(26, 20) + (sp > 0 ? sp + st.pick(8, 5) : 0);
  }
}

/// Takım armasıyla adı alt alta (ya da [nameFirst] ise önce ad).
class _TeamBlock extends StatelessWidget {
  const _TeamBlock({
    required this.side,
    required this.crest,
    required this.nameSize,
    this.nameFirst = false,
    this.maxLines = 1,
  });

  final PosterSide side;
  final double crest;
  final double nameSize;
  final bool nameFirst;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      side.fullLabel,
      maxLines: maxLines,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: _cond(nameSize, height: 1.02, shadows: _shadow),
    );
    final logo = PosterLogo(
      url: side.logo,
      name: side.name,
      size: crest,
      shadow: true,
    );
    final named = maxLines == 1
        ? FittedBox(fit: BoxFit.scaleDown, child: name)
        : name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: nameFirst
          ? [named, const SizedBox(height: 8), logo]
          : [logo, const SizedBox(height: 8), named],
    );
  }
}

/// Saha çizgileri (Parke · Sade).
class _CourtPainter extends CustomPainter {
  const _CourtPainter();

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.14);
    final cx = s.width / 2, cy = s.height / 2;
    final keyW = s.width * 0.36, keyH = s.height * 0.25;
    final arcR = s.width * 0.415;
    // Üst ve alt pota alanı + üç sayı çizgisi.
    for (final top in [true, false]) {
      final y0 = top ? 0.0 : s.height;
      final dir = top ? 1.0 : -1.0;
      canvas.drawRect(
        Rect.fromLTRB(
          cx - keyW / 2,
          top ? -2 : s.height - keyH,
          cx + keyW / 2,
          top ? keyH : s.height + 2,
        ),
        p,
      );
      canvas.drawCircle(Offset(cx, y0 + dir * keyH), s.width * 0.145, p);
      final straight = s.height * 0.12;
      final path = Path()
        ..moveTo(cx - arcR, y0)
        ..lineTo(cx - arcR, y0 + dir * straight)
        ..arcToPoint(
          Offset(cx + arcR, y0 + dir * straight),
          radius: Radius.circular(arcR),
          clockwise: !top,
        )
        ..lineTo(cx + arcR, y0);
      canvas.drawPath(path, p);
    }
    canvas.drawLine(Offset(0, cy), Offset(s.width, cy), p);
    canvas.drawCircle(Offset(cx, cy), s.width * 0.12, p);
  }

  @override
  bool shouldRepaint(_CourtPainter old) => false;
}

/// Basketbol topu dikişleri (Takım · Sade zemini).
class _BallLinesPainter extends CustomPainter {
  const _BallLinesPainter();

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withValues(alpha: 0.15);
    final c = Offset(s.width / 2, s.height * 0.32);
    final r = s.width * 0.46;
    canvas.drawCircle(c, r, p);
    canvas.drawLine(c.translate(0, -r), c.translate(0, r), p);
    canvas.drawLine(c.translate(-r, 0), c.translate(r, 0), p);
    for (final side in [-1.0, 1.0]) {
      final x = c.dx + side * r * 0.7;
      canvas.drawPath(
        Path()
          ..moveTo(x, c.dy - r * 0.71)
          ..quadraticBezierTo(c.dx + side * r * 0.25, c.dy, x, c.dy + r * 0.71),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_BallLinesPainter old) => false;
}

/// Ortadaki basketbol topu; dış halkası turnuva renginde.
class _Ball extends StatelessWidget {
  const _Ball({required this.size, required this.ring});

  final double size;
  final Color ring;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 16)],
    ),
    child: CustomPaint(painter: _BallPainter(ring)),
  );
}

class _BallPainter extends CustomPainter {
  const _BallPainter(this.ring);

  final Color ring;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    final r = s.width / 2;
    final ringW = r * 0.11;
    canvas.drawCircle(c, r, Paint()..color = ring);
    canvas.drawCircle(c, r - ringW, Paint()..color = const Color(0xFFE8772E));
    canvas.drawCircle(
      c,
      r - ringW - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.85),
    );
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..color = const Color(0xFF1A1410);
    final ir = r - ringW;
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: ir)));
    canvas.drawLine(c.translate(0, -ir), c.translate(0, ir), seam);
    canvas.drawLine(c.translate(-ir, 0), c.translate(ir, 0), seam);
    for (final side in [-1.0, 1.0]) {
      final x = c.dx + side * ir * 0.72;
      canvas.drawPath(
        Path()
          ..moveTo(x, c.dy - ir * 0.72)
          ..quadraticBezierTo(
            c.dx + side * ir * 0.28,
            c.dy,
            x,
            c.dy + ir * 0.72,
          ),
        seam,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BallPainter old) => old.ring != ring;
}

// ------------------------------------------------------------------ A · Parke

/// Futboldaki Klasik afişin basketbol hâli: salon fotoğrafı (ya da turnuva
/// rengi parıltısı + saha çizgileri), hafta şeridi, iki arma, cam bilgi bandı.
class BasketParkePoster extends StatelessWidget {
  const BasketParkePoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketPosterInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final crest = st.pick(124.0, 84.0);
    final vsSize = st.pick(36.0, 28.0);
    Widget team(PosterSide s) => _TeamBlock(
      side: s,
      crest: crest,
      nameSize: st.pick(24, 19),
      maxLines: 2,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (plain) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.1),
                radius: 0.95,
                colors: [
                  Color.lerp(info.accent, _navy, 0.5)!,
                  _navy,
                  const Color(0xFF0A0F1C),
                ],
                stops: const [0, 0.62, 1],
              ),
            ),
          ),
          const CustomPaint(painter: _CourtPainter()),
        ] else ...[
          const _PhotoLayer(),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xD90A0E1A),
                  Color(0x590A0E1A),
                  Color(0x660A0E1A),
                  Color(0xEB0A0E1A),
                ],
                stops: [0, 0.38, 0.62, 1],
              ),
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(20, 12),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              _TourHead(info: info),
              SizedBox(height: st.pick(14, 8)),
              ClipPath(
                clipper: _RibbonClipper(),
                child: Container(
                  color: info.accent,
                  padding: EdgeInsets.symmetric(
                    horizontal: 26,
                    vertical: st.pick(6, 4),
                  ),
                  child: Text(
                    info.weekText.isEmpty
                        ? 'MAÇ GÜNÜ'
                        : '${info.weekText} MAÇI',
                    style: _cond(
                      st.pick(20, 16),
                      color: info.onAccent,
                      spacing: 2,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 328,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: team(info.home)),
                          Padding(
                            padding: EdgeInsets.only(
                              top: crest / 2 - vsSize / 2,
                              left: 4,
                              right: 4,
                            ),
                            child: Text(
                              'VS',
                              style: _cond(
                                vsSize,
                                color: info.accent,
                                shadows: _shadow,
                              ),
                            ),
                          ),
                          Expanded(child: team(info.away)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _GlassInfo(info: info),
              SizedBox(height: st.pick(14, 8)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

class _RibbonClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(s.width * 0.07, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width * 0.93, s.height)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(_RibbonClipper old) => false;
}

/// Cam bilgi bandı: tarih | saat, altında salon · kategori.
class _GlassInfo extends StatelessWidget {
  const _GlassInfo({required this.info});

  final BasketPosterInfo info;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    Widget cell(String label, String value) => Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: _body(
              st.pick(10.5, 9.5),
              color: Colors.white.withValues(alpha: 0.75),
            ).copyWith(letterSpacing: 1.5),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, maxLines: 1, style: _cond(st.pick(23, 19))),
          ),
        ],
      ),
    );
    final line = Colors.white.withValues(alpha: 0.35);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: st.pick(12, 8)),
      decoration: BoxDecoration(
        color: const Color(0x99111A2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.55)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IntrinsicHeight(
            child: Row(
              children: [
                cell(
                  'TARİH',
                  info.dateText.isEmpty ? 'BELİRLENMEDİ' : info.dateText,
                ),
                VerticalDivider(width: 1, thickness: 1, color: line),
                cell(
                  'BAŞLAMA',
                  info.timeText.isEmpty ? '--:--' : info.timeText,
                ),
              ],
            ),
          ),
          if (info.venueLine.isNotEmpty) ...[
            SizedBox(height: st.pick(8, 6)),
            Container(height: 1, color: line),
            SizedBox(height: st.pick(8, 6)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info.venueLine,
                maxLines: 1,
                style: _body(st.pick(14.5, 13)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ B · Çapraz

/// Zemin iki takım renginde çapraz bölünür; ortada top, takımlar topa eşit
/// uzaklıkta (üstte arma → ad, altta ad → arma).
class BasketCrossPoster extends StatelessWidget {
  const BasketCrossPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketPosterInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final when = [
      info.weekText,
      info.dateText,
      info.timeText,
    ].where((e) => e.trim().isNotEmpty).join(' · ');
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final cy = h / 2;
        final r = st.pick(40.0, 30.0);
        final gap = st.pick(22.0, 12.0);
        final topPad = st.pick(20.0, 12.0);
        final bottomPad = st.pick(14.0, 10.0);
        // Üst başlık ve alt bilgi yükseklikleri (yaklaşık).
        final headH =
            topPad +
            (info.leagueLogo.trim().isNotEmpty
                ? st.pick(46, 34) + st.pick(6, 4)
                : 0) +
            st.pick(15, 13) +
            st.pick(10, 6);
        final infoH =
            st.pick(20, 17) +
            (info.venueLine.isEmpty ? 0 : 4 + st.pick(16, 14)) +
            st.pick(12, 8);
        final bottomH = bottomPad + _Foot.heightOf(st, sponsors) + infoH;
        final nameSize = st.pick(28.0, 22.0);
        final nameH = nameSize * 1.02 + 8;
        final avail = math.min(
          cy - r - gap - headH,
          (h - bottomH) - (cy + r + gap),
        );
        final crest = (avail - nameH).clamp(36.0, st.pick(100.0, 76.0));
        final homeBg = _ground(info.home.first);
        final awayBg = _ground(info.away.first);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (!plain) const _PhotoLayer(),
            ColoredBox(color: awayBg.withValues(alpha: plain ? 1 : 0.82)),
            ClipPath(
              clipper: _DiagonalClipper(),
              child: ColoredBox(
                color: homeBg.withValues(alpha: plain ? 1 : 0.86),
              ),
            ),
            Positioned(
              top: topPad,
              left: 0,
              right: 0,
              child: _TourHead(info: info),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: h - (cy - r - gap),
              child: _TeamBlock(
                side: info.home,
                crest: crest,
                nameSize: nameSize,
              ),
            ),
            Center(
              child: _Ball(size: r * 2, ring: info.accent),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: cy + r + gap,
              child: _TeamBlock(
                side: info.away,
                crest: crest,
                nameSize: nameSize,
                nameFirst: true,
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomPad,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      when,
                      maxLines: 1,
                      style: _cond(st.pick(20, 17), shadows: _shadow),
                    ),
                  ),
                  if (info.venueLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        info.venueLine,
                        maxLines: 1,
                        style: _body(st.pick(14, 12.5)),
                      ),
                    ),
                  ],
                  SizedBox(height: st.pick(12, 8)),
                  _Foot(sponsors: sponsors),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Üst parça ev sahibinin rengi; çizgi tam ortadan geçer (top ortada).
class _DiagonalClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height * 0.38)
    ..lineTo(0, s.height * 0.62)
    ..close();

  @override
  bool shouldReclip(_DiagonalClipper old) => false;
}

// ------------------------------------------------------------------ C · Takım

/// Tek takımın kendi renginde taraftar afişi: büyük arma, "HAYDİ / FORZA"
/// + takım adı, altında VS, rakibin arması ve adı (VS'nin üst ve alt
/// boşluğu eşit).
class BasketTeamPoster extends StatelessWidget {
  const BasketTeamPoster({
    super.key,
    required this.info,
    required this.plain,
    required this.homeSide,
    required this.word,
    this.sponsors = const [],
  });

  final BasketPosterInfo info;
  final bool plain;
  final bool homeSide;

  /// "HAYDİ" ya da "FORZA".
  final String word;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final t = homeSide ? info.home : info.away;
    final o = homeSide ? info.away : info.home;
    final base = _ground(t.first);
    final light = Color.lerp(base, Colors.white, 0.18)!;
    final deep = _dark(base, 0.45);
    final chipInk = t.first.computeLuminance() > 0.4
        ? _ink
        : _dark(t.first, 0.55);
    final gap = st.pick(16.0, 10.0);
    final sub = [
      info.venueLine,
      if (info.week != null && info.week! > 0) '${info.week}. Hafta',
    ].where((e) => e.isNotEmpty).join(' · ');
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!plain) const _PhotoLayer(),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.4),
              radius: 1.0,
              colors: [
                light.withValues(alpha: plain ? 1 : 0.72),
                base.withValues(alpha: plain ? 1 : 0.84),
                deep.withValues(alpha: plain ? 1 : 0.95),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
        if (plain) const CustomPaint(painter: _BallLinesPainter()),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(20, 12),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              _TourHead(info: info),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 328,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PosterLogo(
                            url: t.logo,
                            name: t.name,
                            size: st.pick(140, 84),
                            shadow: true,
                          ),
                          SizedBox(height: st.pick(14, 8)),
                          Text(
                            word,
                            style:
                                _cond(
                                  st.pick(22, 17),
                                  spacing: 6,
                                  shadows: _shadow,
                                ).copyWith(
                                  color: Colors.white.withValues(alpha: 0.92),
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            t.fullLabel,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: _cond(
                              st.pick(46, 34),
                              height: 0.95,
                              shadows: _shadow,
                            ),
                          ),
                          SizedBox(height: gap),
                          Text(
                            'VS',
                            style: _cond(
                              st.pick(28, 22),
                              color: _cream,
                              shadows: _shadow,
                            ),
                          ),
                          SizedBox(height: gap),
                          PosterLogo(
                            url: o.logo,
                            name: o.name,
                            size: st.pick(50, 36),
                            shadow: true,
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              o.fullLabel,
                              maxLines: 1,
                              style: _cond(st.pick(18, 15), shadows: _shadow),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: st.pick(8, 6),
                ),
                decoration: BoxDecoration(
                  color: _cream,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      [
                        info.dateText,
                        info.timeText,
                      ].where((e) => e.isNotEmpty).join(' · '),
                      style: _cond(st.pick(19, 16), color: chipInk),
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body(st.pick(13, 12), color: chipInk),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: st.pick(14, 8)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ paylaşım

/// Penceredeki seçimler.
@immutable
class _Pick {
  const _Pick({
    required this.design,
    required this.bg,
    required this.homeSide,
    required this.word,
    required this.sponsors,
  });

  final BasketPosterDesign design;
  final BasketPosterBg bg;
  final bool homeSide;
  final String word;
  final Set<String> sponsors;

  _Pick copyWith({
    BasketPosterDesign? design,
    BasketPosterBg? bg,
    bool? homeSide,
    String? word,
    Set<String>? sponsors,
  }) => _Pick(
    design: design ?? this.design,
    bg: bg ?? this.bg,
    homeSide: homeSide ?? this.homeSide,
    word: word ?? this.word,
    sponsors: sponsors ?? this.sponsors,
  );
}

const _kPrefDesign = 'basket_match_poster_design';
const _kPrefBg = 'basket_match_poster_bg';
const _kWords = ['HAYDİ', 'FORZA'];

/// Afişi verilen seçimle çizer.
Widget _posterFor(BasketPosterInfo info, _Pick p, List<Sponsor> sponsors) {
  final plain = p.bg == BasketPosterBg.plain;
  final sp = [
    for (final s in sponsors)
      if (p.sponsors.contains(s.id)) s,
  ];
  return switch (p.design) {
    BasketPosterDesign.parke => BasketParkePoster(
      info: info,
      plain: plain,
      sponsors: sp,
    ),
    BasketPosterDesign.capraz => BasketCrossPoster(
      info: info,
      plain: plain,
      sponsors: sp,
    ),
    BasketPosterDesign.takim => BasketTeamPoster(
      info: info,
      plain: plain,
      homeSide: p.homeSide,
      word: p.word,
      sponsors: sp,
    ),
  };
}

/// Basketbol maç önü afişini hazırlayıp paylaşım penceresini açar: Tasarım
/// (Parke / Çapraz / Takım), Zemin (Fotoğraflı / Sade), Takım afişinde takım
/// ve slogan, sponsorlar. Tasarım ve zemin seçimi cihazda hatırlanır.
/// Afişlerin ortak bilgisi (turnuva, sezon, takımlar, salon, sponsorlar) ve
/// cihazda saklanan tasarım / zemin seçimi; bağlam kapandıysa null.
Future<
  ({
    BasketPosterInfo info,
    List<Sponsor> sponsors,
    String? design,
    BasketPosterBg bg,
  })?
>
_loadBase(
  BuildContext context,
  MatchModel m, {
  required String designKey,
  required String bgKey,
}) async {
  final sb = Supabase.instance.client;
  final session = AppSession.of(context).value;
  final sponsorsOn =
      session.isAdmin || AppSettings.matchPosterSponsorsEnabled.value;

  Map<String, dynamic>? league;
  Map<String, dynamic>? season;
  final teams = <String, Map<String, dynamic>>{};
  var pitchName = (m.pitchName ?? '').trim();
  var sponsors = const <Sponsor>[];
  String? design;
  var bg = BasketPosterBg.photo;

  await Future.wait<void>([
    () async {
      try {
        league = await sb
            .from('leagues')
            .select('name, logo_url, theme_primary, theme_secondary')
            .eq('id', m.leagueId)
            .maybeSingle();
      } catch (_) {}
    }(),
    () async {
      try {
        season = await sb
            .from('seasons')
            .select('name, subtitle')
            .eq('id', m.seasonId)
            .maybeSingle();
      } catch (_) {}
    }(),
    () async {
      try {
        final rows = await sb
            .from('teams')
            .select('id, name, logo_url, first_color, second_color')
            .inFilter('id', [m.homeTeamId, m.awayTeamId]);
        for (final r in rows) {
          teams['${r['id']}'] = Map<String, dynamic>.from(r);
        }
      } catch (_) {}
    }(),
    () async {
      final pid = (m.pitchId ?? '').trim();
      if (pitchName.isNotEmpty || pid.isEmpty) return;
      try {
        final r = await sb
            .from('pitches')
            .select('name')
            .eq('id', pid)
            .maybeSingle();
        pitchName = '${r?['name'] ?? ''}'.trim();
      } catch (_) {}
    }(),
    () async {
      if (!sponsorsOn) return;
      try {
        sponsors =
            (await SponsorFeed.cached(m.leagueId) ??
                    await SponsorFeed.fetch(m.leagueId))
                .sponsors;
      } catch (_) {}
    }(),
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        design = p.getString(designKey);
        bg =
            BasketPosterBg.values
                .where((e) => e.name == p.getString(bgKey))
                .firstOrNull ??
            bg;
      } catch (_) {}
    }(),
  ]);
  if (!context.mounted) return null;

  PosterSide side(String id) {
    final t = teams[id];
    return PosterSide.of(
      id: id,
      name: '${t?['name'] ?? ''}'.trim(),
      logo: '${t?['logo_url'] ?? ''}'.trim(),
      firstHex: t?['first_color']?.toString(),
      secondHex: t?['second_color']?.toString(),
    );
  }

  final primary =
      parseHexColor(league?['theme_primary']?.toString()) ??
      const Color(0xFF064E3B);
  final secondary =
      parseHexColor(league?['theme_secondary']?.toString()) ?? primary;
  final accent = AppAccent.fromTournament(primary, secondary);
  final sub = '${season?['subtitle'] ?? ''}'.trim();
  final date = DateTime.tryParse((m.matchDate ?? '').trim());
  final rawTime = (m.matchTime ?? '').trim();
  final info = BasketPosterInfo(
    leagueName: '${league?['name'] ?? ''}'.trim(),
    leagueLogo: '${league?['logo_url'] ?? ''}'.trim(),
    accent: accent,
    onAccent: AppAccent.onColorFor(accent),
    week: m.week,
    home: side(m.homeTeamId),
    away: side(m.awayTeamId),
    venue: pitchName,
    category: sub.isNotEmpty ? sub : '${season?['name'] ?? ''}'.trim(),
    dateText: date == null
        ? ''
        : DateFormat('d MMMM EEEE', 'tr_TR').format(date).trUpper,
    timeText: rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime,
  );

  // Varsayılan salon fotoğrafı PNG'ye çizilmeden önce hazır olsun.
  await precacheImage(kBasketPosterPhoto, context, onError: (_, _) {});
  if (!context.mounted) return null;
  return (info: info, sponsors: sponsors, design: design, bg: bg);
}

/// Basketbol maç önü afişi (bkz. [_loadBase]).
Future<void> shareBasketMatchPoster(BuildContext context, MatchModel m) async {
  final base = await _loadBase(
    context,
    m,
    designKey: _kPrefDesign,
    bgKey: _kPrefBg,
  );
  if (base == null || !context.mounted) return;
  final info = base.info;
  final sponsors = base.sponsors;
  final design =
      BasketPosterDesign.values
          .where((e) => e.name == base.design)
          .firstOrNull ??
      BasketPosterDesign.parke;
  final bg = base.bg;
  final pick = ValueNotifier(
    _Pick(
      design: design,
      bg: bg,
      homeSide: true,
      word: _kWords.first,
      sponsors: {for (final s in sponsors) s.id},
    ),
  );
  final slug = '${info.home.name}_${info.away.name}'.replaceAll(
    RegExp(r'\s+'),
    '_',
  );
  try {
    await showPosterPreview(
      context: context,
      title: 'Maç Afişini Paylaş',
      fileName: 'basket_mac_$slug',
      fileNameOf: () => 'basket_mac_${pick.value.design.name}_$slug',
      imageUrls: [
        info.leagueLogo,
        info.home.logo,
        info.away.logo,
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      ],
      leagueId: m.leagueId,
      kind: PosterKind.match,
      formats: const [PosterFormat.post, PosterFormat.story],
      controls: _BasketPosterControls(
        pick: pick,
        info: info,
        sponsors: sponsors,
      ),
      poster: ValueListenableBuilder<_Pick>(
        valueListenable: pick,
        builder: (_, p, _) => _posterFor(info, p, sponsors),
      ),
    );
  } finally {
    pick.dispose();
  }
}

/// Penceredeki seçim satırları.
class _BasketPosterControls extends StatelessWidget {
  const _BasketPosterControls({
    required this.pick,
    required this.info,
    required this.sponsors,
  });

  final ValueNotifier<_Pick> pick;
  final BasketPosterInfo info;
  final List<Sponsor> sponsors;

  void _save(String key, String value) {
    SharedPreferences.getInstance()
        .then((p) => p.setString(key, value))
        .catchError((_) => true);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<_Pick>(
      valueListenable: pick,
      builder: (context, p, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TabsRow<BasketPosterDesign>(
            label: 'Tasarım',
            values: BasketPosterDesign.values,
            current: p.design,
            labelOf: (d) => d.label,
            onSelect: (d) {
              pick.value = pick.value.copyWith(design: d);
              _save(_kPrefDesign, d.name);
            },
          ),
          _TabsRow<BasketPosterBg>(
            label: 'Zemin',
            values: BasketPosterBg.values,
            current: p.bg,
            labelOf: (b) => b.label,
            onSelect: (b) {
              pick.value = pick.value.copyWith(bg: b);
              _save(_kPrefBg, b.name);
            },
          ),
          if (p.design == BasketPosterDesign.takim) ...[
            _TabsRow<bool>(
              label: 'Takım',
              values: const [true, false],
              current: p.homeSide,
              labelOf: (home) => (home ? info.home : info.away).shortLabel,
              onSelect: (home) =>
                  pick.value = pick.value.copyWith(homeSide: home),
            ),
            _TabsRow<String>(
              label: 'Slogan',
              values: _kWords,
              current: p.word,
              labelOf: (w) => w,
              onSelect: (w) => pick.value = pick.value.copyWith(word: w),
            ),
          ],
          if (sponsors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PosterControlRow(
                label: 'Sponsorlar',
                child: PosterSponsorField(
                  selected: _SponsorSel(pick),
                  onChanged: (v) =>
                      pick.value = pick.value.copyWith(sponsors: v),
                  sponsors: sponsors,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [PosterSponsorField] için seçimin sponsor kısmı.
class _SponsorSel implements ValueListenable<Set<String>> {
  const _SponsorSel(this._pick);

  final ValueNotifier<_Pick> _pick;

  @override
  Set<String> get value => _pick.value.sponsors;

  @override
  void addListener(VoidCallback listener) => _pick.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _pick.removeListener(listener);
}

/// Etiketli sekme satırı (Afiş penceresindeki "Tasarım" satırı biçiminde).
class _TabsRow<T> extends StatelessWidget {
  const _TabsRow({
    required this.label,
    required this.values,
    required this.current,
    required this.labelOf,
    required this.onSelect,
  });

  final String label;
  final List<T> values;
  final T current;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelect;

  Widget _tab(T v) {
    final selected = v == current;
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: selected
              ? kAdminAccent.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? kAdminAccent
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onSelect(v),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Text(
              labelOf(v),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: PosterControlRow(
      label: label,
      child: Row(
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _tab(values[i])),
          ],
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ E · Fikstür

/// Fikstür afişinde bir maç: oynanmadıysa saat, bittiyse skor.
@immutable
class BasketFixtureMatch {
  const BasketFixtureMatch({
    required this.homeName,
    required this.homeLogo,
    required this.awayName,
    required this.awayLogo,
    required this.time,
    this.score,
  });

  final String homeName;
  final String homeLogo;
  final String awayName;
  final String awayLogo;
  final String time;
  final String? score;
}

/// Gün + salon başlığı altında maçlar.
@immutable
class BasketFixtureDay {
  const BasketFixtureDay({required this.label, required this.matches});

  /// "24 Kasım Salı · Sinan Erdem Spor Salonu"
  final String label;
  final List<BasketFixtureMatch> matches;
}

/// Haftalık fikstür afişinin bilgisi.
@immutable
class BasketFixtureInfo {
  const BasketFixtureInfo({
    required this.leagueName,
    required this.leagueLogo,
    required this.accent,
    required this.onAccent,
    required this.title,
    required this.subtitle,
    required this.days,
  });

  final String leagueName;
  final String leagueLogo;
  final Color accent;
  final Color onAccent;

  /// "3. HAFTA FİKSTÜRÜ" ya da "3. HAFTA SONUÇLARI".
  final String title;

  /// "U17 · Anadolu Yakası Grubu"
  final String subtitle;
  final List<BasketFixtureDay> days;
}

/// Haftanın maçları tek afişte; saat / skor hapları turnuva renginde.
/// Çok maçta liste birlikte küçülür.
class BasketFixturePoster extends StatelessWidget {
  const BasketFixturePoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketFixtureInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  Widget _row(BuildContext context, BasketFixtureMatch m) {
    final st = PosterOptions.of(context);
    final crest = st.pick(30.0, 26.0);
    Widget name(String n, TextAlign a) => Expanded(
      child: Text(
        posterName(n),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: a,
        style: _cond(st.pick(16, 15), height: 1.05),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          name(m.homeName, TextAlign.right),
          const SizedBox(width: 6),
          PosterLogo(url: m.homeLogo, name: m.homeName, size: crest),
          const SizedBox(width: 6),
          Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: m.score == null ? info.accent : _cream,
              borderRadius: BorderRadius.circular(7),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                m.score ?? m.time,
                maxLines: 1,
                style: _cond(
                  st.pick(17, 16),
                  color: m.score == null ? info.onAccent : _ink,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          PosterLogo(url: m.awayLogo, name: m.awayName, size: crest),
          const SizedBox(width: 6),
          name(m.awayName, TextAlign.left),
        ],
      ),
    );
  }

  /// Uzun takım adları satırı taşırmasın ("… Spor Kulübü" kısalır).
  static String posterName(String n) => posterTeamName(n);

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (plain)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_navy, Color.lerp(info.accent, _navy, 0.75)!],
              ),
            ),
          )
        else ...[
          const _PhotoLayer(),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xED111A2E),
                  Color(0xD1111A2E),
                  Color(0xF2111A2E),
                ],
                stops: [0, 0.55, 1],
              ),
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(20, 12),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              _TourHead.of(name: info.leagueName, logo: info.leagueLogo),
              SizedBox(height: st.pick(10, 6)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  info.title,
                  maxLines: 1,
                  style: _cond(st.pick(36, 28), shadows: _shadow),
                ),
              ),
              if (info.subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  info.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _body(st.pick(13, 12), color: info.accent),
                ),
              ],
              SizedBox(height: st.pick(14, 8)),
              Expanded(
                child: Align(
                  alignment: const Alignment(0, -0.35),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 328,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, d) in info.days.indexed) ...[
                            if (i > 0) const SizedBox(height: 10),
                            if (d.label.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  bottom: 6,
                                ),
                                child: Text(
                                  d.label.trUpper,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      _body(
                                        11.5,
                                        color: const Color(0xFFC3CBDA),
                                      ).copyWith(
                                        letterSpacing: 1.2,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                            for (final (j, m) in d.matches.indexed) ...[
                              if (j > 0) const SizedBox(height: 7),
                              _row(context, m),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: st.pick(10, 6)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

const _kPrefFixtureBg = 'basket_fixture_poster_bg';

/// Fikstür sekmesindeki haftanın basketbol afişi (Fotoğraflı / Sade).
/// Haftanın bütün maçları bittiyse "Sonuçları" olarak çıkar, skorlarla.
Future<void> shareBasketFixturePoster(
  BuildContext context, {
  required String leagueId,
  required String leagueName,
  required String leagueLogo,
  String? themePrimary,
  String? themeSecondary,
  required String seasonId,
  required String groupName,
  required int week,
  required List<MatchModel> matches,
  required Map<String, String> teamNameById,
  required Map<String, String> teamLogoById,
}) async {
  final sb = Supabase.instance.client;
  final session = AppSession.of(context).value;
  final sponsorsOn =
      session.isAdmin || AppSettings.matchPosterSponsorsEnabled.value;
  Map<String, dynamic>? season;
  final pitchName = <String, String>{};
  var sponsors = const <Sponsor>[];
  var bg = BasketPosterBg.photo;
  await Future.wait<void>([
    () async {
      try {
        season = await sb
            .from('seasons')
            .select('name, subtitle')
            .eq('id', seasonId)
            .maybeSingle();
      } catch (_) {}
    }(),
    () async {
      final ids = {
        for (final m in matches)
          if ((m.pitchId ?? '').isNotEmpty) m.pitchId!,
      };
      if (ids.isEmpty) return;
      try {
        final rows = await sb
            .from('pitches')
            .select('id, name')
            .inFilter('id', ids.toList());
        for (final r in rows) {
          pitchName['${r['id']}'] = '${r['name'] ?? ''}'.trim();
        }
      } catch (_) {}
    }(),
    () async {
      if (!sponsorsOn) return;
      try {
        sponsors =
            (await SponsorFeed.cached(leagueId) ??
                    await SponsorFeed.fetch(leagueId))
                .sponsors;
      } catch (_) {}
    }(),
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        bg =
            BasketPosterBg.values
                .where((e) => e.name == p.getString(_kPrefFixtureBg))
                .firstOrNull ??
            bg;
      } catch (_) {}
    }(),
  ]);
  if (!context.mounted) return;

  final primary = parseHexColor(themePrimary) ?? const Color(0xFF064E3B);
  final secondary = parseHexColor(themeSecondary) ?? primary;
  final accent = AppAccent.fromTournament(primary, secondary);
  final results =
      matches.isNotEmpty &&
      matches.every((m) => m.status == MatchStatus.finished);
  final sub = '${season?['subtitle'] ?? ''}'.trim();
  final category = sub.isNotEmpty ? sub : '${season?['name'] ?? ''}'.trim();

  // Gün + salon bazında (maç sırası korunur).
  final days = <String, List<MatchModel>>{};
  for (final m in matches) {
    (days['${m.matchDate ?? ''}|${m.pitchId ?? ''}'] ??= []).add(m);
  }
  String label(MatchModel m) {
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    final venue = (m.pitchName ?? '').trim().isNotEmpty
        ? m.pitchName!.trim()
        : pitchName[m.pitchId ?? ''] ?? '';
    return [
      if (d != null) DateFormat('d MMMM EEEE', 'tr_TR').format(d),
      venue,
    ].where((e) => e.isNotEmpty).join(' · ');
  }

  BasketFixtureMatch row(MatchModel m) {
    final t = (m.matchTime ?? '').trim();
    return BasketFixtureMatch(
      homeName: teamNameById[m.homeTeamId] ?? 'Ev Sahibi',
      homeLogo: (teamLogoById[m.homeTeamId] ?? '').trim(),
      awayName: teamNameById[m.awayTeamId] ?? 'Deplasman',
      awayLogo: (teamLogoById[m.awayTeamId] ?? '').trim(),
      time: m.status == MatchStatus.postponed
          ? 'ERTELENDİ'
          : t.isEmpty
          ? '--:--'
          : (t.length >= 5 ? t.substring(0, 5) : t),
      score: m.status == MatchStatus.finished
          ? '${m.homeScore} - ${m.awayScore}'
          : null,
    );
  }

  final info = BasketFixtureInfo(
    leagueName: leagueName,
    leagueLogo: leagueLogo,
    accent: accent,
    onAccent: AppAccent.onColorFor(accent),
    title: results ? '$week. HAFTA SONUÇLARI' : '$week. HAFTA FİKSTÜRÜ',
    subtitle: [
      category,
      groupName,
    ].where((e) => e.trim().isNotEmpty).join(' · '),
    days: [
      for (final e in days.values)
        BasketFixtureDay(
          label: label(e.first),
          matches: [for (final m in e) row(m)],
        ),
    ],
  );

  await precacheImage(kBasketPosterPhoto, context, onError: (_, _) {});
  if (!context.mounted) return;
  final pick = ValueNotifier(
    _Pick(
      design: BasketPosterDesign.parke,
      bg: bg,
      homeSide: true,
      word: _kWords.first,
      sponsors: {for (final s in sponsors) s.id},
    ),
  );
  try {
    await showPosterPreview(
      context: context,
      title: results ? 'Maç Sonuçlarını Paylaş' : 'Fikstürü Paylaş',
      fileName: results
          ? 'basket_sonuclar_${week}_hafta'
          : 'basket_fikstur_${week}_hafta',
      imageUrls: {
        leagueLogo,
        for (final d in info.days)
          for (final m in d.matches) ...[m.homeLogo, m.awayLogo],
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      }.where((u) => u.trim().isNotEmpty).toList(),
      leagueId: leagueId,
      kind: PosterKind.match,
      formats: const [PosterFormat.post, PosterFormat.story],
      controls: ValueListenableBuilder<_Pick>(
        valueListenable: pick,
        builder: (context, p, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TabsRow<BasketPosterBg>(
              label: 'Zemin',
              values: BasketPosterBg.values,
              current: p.bg,
              labelOf: (b) => b.label,
              onSelect: (b) {
                pick.value = pick.value.copyWith(bg: b);
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefFixtureBg, b.name))
                    .catchError((_) => true);
              },
            ),
            if (sponsors.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosterControlRow(
                  label: 'Sponsorlar',
                  child: PosterSponsorField(
                    selected: _SponsorSel(pick),
                    onChanged: (v) =>
                        pick.value = pick.value.copyWith(sponsors: v),
                    sponsors: sponsors,
                  ),
                ),
              ),
          ],
        ),
      ),
      poster: ValueListenableBuilder<_Pick>(
        valueListenable: pick,
        builder: (_, p, _) => BasketFixturePoster(
          info: info,
          plain: p.bg == BasketPosterBg.plain,
          sponsors: [
            for (final s in sponsors)
              if (p.sponsors.contains(s.id)) s,
          ],
        ),
      ),
    );
  } finally {
    pick.dispose();
  }
}

// ------------------------------------------------------------------ Sonuç

/// Sonuç afişinde bir oyuncunun maç istatistiği.
@immutable
class BasketResultPlayer {
  const BasketResultPlayer({
    required this.id,
    required this.home,
    required this.name,
    required this.photo,
    required this.cutout,
    required this.points,
    required this.rebounds,
    required this.assists,
  });

  final String id;

  /// Ev sahibi takımın oyuncusu mu.
  final bool home;

  /// Ad soyad.
  final String name;
  final String photo;

  /// Dekupe fotoğraf (yoksa boş).
  final String cutout;
  final int points;
  final int rebounds;
  final int assists;
}

/// Maç sonucu afişinin bilgisi.
@immutable
class BasketResultInfo {
  const BasketResultInfo({
    required this.base,
    required this.homeScore,
    required this.awayScore,
    required this.quarters,
    required this.players,
    required this.showRebounds,
    required this.showAssists,
  });

  final BasketPosterInfo base;
  final int homeScore;
  final int awayScore;

  /// (başlık, ev, deplasman): "1Ç" … "4Ç", uzatmalar "U" / "U1".
  final List<(String, int, int)> quarters;

  /// İstatistiği olan oyuncular, sayıya göre çoktan aza.
  final List<BasketResultPlayer> players;
  final bool showRebounds;
  final bool showAssists;

  BasketResultPlayer? bestOf(bool home) =>
      players.where((p) => p.home == home).firstOrNull;

  /// Maçın en çok sayı atanı.
  String? get starId => players.firstOrNull?.id;

  String statLine(BasketResultPlayer p) => [
    '${p.points} SAY',
    if (showRebounds) '${p.rebounds} RİB',
    if (showAssists) '${p.assists} AST',
  ].join(' · ');

  /// Kazanan beyaz, kaybeden soluk; berabere ikisi de beyaz.
  Color scoreColor(bool home) {
    final mine = home ? homeScore : awayScore;
    final other = home ? awayScore : homeScore;
    return mine < other ? Colors.white.withValues(alpha: 0.55) : Colors.white;
  }

  /// "17 KASIM SALI · Sinan Erdem Spor Salonu · U17"
  String get footLine =>
      [base.dateText, base.venueLine].where((e) => e.isNotEmpty).join(' · ');
}

/// Sonuç afişi tasarımları.
enum BasketResultDesign {
  board('Skor Tabelası'),
  capraz('Çapraz'),
  star('Oyuncu');

  const BasketResultDesign(this.label);

  final String label;
}

/// Parke zemini (maç önü ve sonuç afişleri).
List<Widget> _parkeGround(Color accent, bool plain) => plain
    ? [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.1),
              radius: 0.95,
              colors: [
                Color.lerp(accent, _navy, 0.5)!,
                _navy,
                const Color(0xFF0A0F1C),
              ],
              stops: const [0, 0.62, 1],
            ),
          ),
        ),
        const CustomPaint(painter: _CourtPainter()),
      ]
    : const [
        _PhotoLayer(),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xDB0A0E1A),
                Color(0x730A0E1A),
                Color(0x990A0E1A),
                Color(0xED0A0E1A),
              ],
              stops: [0, 0.4, 0.62, 1],
            ),
          ),
        ),
      ];

/// Turnuva renginde eğik şerit.
class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text, required this.accent, required this.ink});

  final String text;
  final Color accent;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    return ClipPath(
      clipper: _RibbonClipper(),
      child: Container(
        color: accent,
        padding: EdgeInsets.symmetric(horizontal: 26, vertical: st.pick(6, 4)),
        child: Text(
          text,
          maxLines: 1,
          style: _cond(st.pick(19, 16), color: ink, spacing: 2),
        ),
      ),
    );
  }
}

/// A · Skor Tabelası: armaların altında büyük skor, çeyrek tablosu ve iki
/// takımın en çok sayı atanı.
class BasketBoardPoster extends StatelessWidget {
  const BasketBoardPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketResultInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final b = info.base;
    Widget side(PosterSide s, bool home) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterLogo(
          url: s.logo,
          name: s.name,
          size: st.pick(92, 70),
          shadow: true,
        ),
        const SizedBox(height: 8),
        Text(
          s.fullLabel,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: _cond(st.pick(19, 17), height: 1.02, shadows: _shadow),
        ),
        const SizedBox(height: 4),
        Text(
          '${home ? info.homeScore : info.awayScore}',
          style: _cond(
            st.pick(68, 54),
            color: info.scoreColor(home),
            shadows: _shadow,
          ),
        ),
      ],
    );
    final best = [
      for (final home in [true, false])
        if (info.bestOf(home) case final p?) (home, p),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        ..._parkeGround(b.accent, plain),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(20, 12),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              _TourHead(info: b),
              SizedBox(height: st.pick(12, 6)),
              _Ribbon(
                text: b.weekText.isEmpty
                    ? 'MAÇ SONUCU'
                    : '${b.weekText} · MAÇ SONUCU',
                accent: b.accent,
                ink: b.onAccent,
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 328,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: side(b.home, true)),
                              const SizedBox(width: 18),
                              Expanded(child: side(b.away, false)),
                            ],
                          ),
                          if (info.quarters.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            _QuarterGlass(info: info),
                          ],
                          if (best.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            for (final (i, (home, p)) in best.indexed) ...[
                              if (i > 0) const SizedBox(height: 6),
                              _BestLine(
                                logo: (home ? b.home : b.away).logo,
                                team: (home ? b.home : b.away).name,
                                name: p.name,
                                stats: info.statLine(p),
                                accent: b.accent,
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (info.footLine.isNotEmpty) ...[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    info.footLine,
                    maxLines: 1,
                    style: _body(st.pick(13, 12)),
                  ),
                ),
                SizedBox(height: st.pick(10, 6)),
              ],
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

/// Cam zeminde çeyrek tablosu; çeyreği kazananın sayısı turnuva renginde.
class _QuarterGlass extends StatelessWidget {
  const _QuarterGlass({required this.info});

  final BasketResultInfo info;

  @override
  Widget build(BuildContext context) {
    final b = info.base;
    final line = Colors.white.withValues(alpha: 0.22);
    final head = _body(
      10,
      color: Colors.white.withValues(alpha: 0.7),
    ).copyWith(letterSpacing: 1.2, fontWeight: FontWeight.w700);
    Widget cell(String t, {TextStyle? style, double width = 34}) => SizedBox(
      width: width,
      child: Text(t, textAlign: TextAlign.center, style: style),
    );
    TableRow team(bool home) {
      final s = home ? b.home : b.away;
      final total = home ? info.homeScore : info.awayScore;
      final other = home ? info.awayScore : info.homeScore;
      return TableRow(
        decoration: home
            ? null
            : BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              s.shortLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _cond(14.5),
            ),
          ),
          for (final (_, h, a) in info.quarters)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: cell(
                '${home ? h : a}',
                style: _cond(
                  15,
                  color: (home ? h > a : a > h) ? b.accent : Colors.white,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: cell(
              '$total',
              width: 40,
              style: _cond(17, color: total > other ? b.accent : Colors.white),
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: const Color(0x8C111A2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.5)),
      ),
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: const {0: FlexColumnWidth()},
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: [
          TableRow(
            children: [
              const SizedBox(),
              for (final (label, _, _) in info.quarters)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: cell(label, style: head),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: cell('TOP.', width: 40, style: head),
              ),
            ],
          ),
          team(true),
          team(false),
        ],
      ),
    );
  }
}

/// "arma · Ad Soyad · 18 SAY · 3 RİB · 4 AST"
class _BestLine extends StatelessWidget {
  const _BestLine({
    required this.logo,
    required this.team,
    required this.name,
    required this.stats,
    required this.accent,
  });

  final String logo;
  final String team;
  final String name;
  final String stats;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        PosterLogo(url: logo, name: team, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _cond(16),
          ),
        ),
        const SizedBox(width: 8),
        Text(stats, maxLines: 1, style: _cond(15, color: accent)),
      ],
    ),
  );
}

/// B · Çapraz sonuç: takımlar topa eşit uzaklıkta, skorlar topa yakın.
class BasketCrossResultPoster extends StatelessWidget {
  const BasketCrossResultPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketResultInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final b = info.base;
    final head = [
      'MAÇ SONUCU',
      b.weekText,
    ].where((e) => e.isNotEmpty).join(' · ');
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final cy = h / 2;
        final r = st.pick(38.0, 28.0);
        final gap = st.pick(18.0, 10.0);
        final topPad = st.pick(20.0, 12.0);
        final bottomPad = st.pick(14.0, 10.0);
        final headH =
            topPad +
            (b.leagueLogo.trim().isNotEmpty
                ? st.pick(46, 34) + st.pick(6, 4)
                : 0) +
            st.pick(15, 13) +
            st.pick(8, 4);
        final infoH =
            st.pick(19, 16) +
            (info.footLine.isEmpty ? 0 : 4 + st.pick(16, 14)) +
            st.pick(12, 8);
        final bottomH = bottomPad + _Foot.heightOf(st, sponsors) + infoH;
        final nameSize = st.pick(24.0, 19.0);
        final scoreSize = st.pick(58.0, 42.0);
        final textH = nameSize * 1.02 + scoreSize + 8;
        final avail = math.min(
          cy - r - gap - headH,
          (h - bottomH) - (cy + r + gap),
        );
        final crest = (avail - textH).clamp(30.0, st.pick(76.0, 56.0));
        Widget block(bool home) {
          final s = home ? b.home : b.away;
          final logo = PosterLogo(
            url: s.logo,
            name: s.name,
            size: crest,
            shadow: true,
          );
          final name = FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              s.fullLabel,
              maxLines: 1,
              style: _cond(nameSize, height: 1.02, shadows: _shadow),
            ),
          );
          final score = Text(
            '${home ? info.homeScore : info.awayScore}',
            style: _cond(
              scoreSize,
              color: info.scoreColor(home),
              shadows: _shadow,
            ),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: home
                ? [
                    logo,
                    const SizedBox(height: 4),
                    name,
                    const SizedBox(height: 4),
                    score,
                  ]
                : [
                    score,
                    const SizedBox(height: 4),
                    name,
                    const SizedBox(height: 4),
                    logo,
                  ],
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            if (!plain) const _PhotoLayer(),
            ColoredBox(
              color: _ground(b.away.first).withValues(alpha: plain ? 1 : 0.82),
            ),
            ClipPath(
              clipper: _DiagonalClipper(),
              child: ColoredBox(
                color: _ground(
                  b.home.first,
                ).withValues(alpha: plain ? 1 : 0.86),
              ),
            ),
            Positioned(
              top: topPad,
              left: 0,
              right: 0,
              child: _TourHead(info: b),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: h - (cy - r - gap),
              child: block(true),
            ),
            Center(
              child: _Ball(size: r * 2, ring: b.accent),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: cy + r + gap,
              child: block(false),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: bottomPad,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    head,
                    maxLines: 1,
                    style: _cond(st.pick(19, 16), spacing: 1, shadows: _shadow),
                  ),
                  if (info.footLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        info.footLine,
                        maxLines: 1,
                        style: _body(st.pick(13.5, 12)),
                      ),
                    ),
                  ],
                  SizedBox(height: st.pick(12, 8)),
                  _Foot(sponsors: sponsors),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// C · Oyuncu: seçilen oyuncu (dekupe fotoğrafıyla) ve maç istatistiği;
/// maçın en çok sayı atanıysa "MAÇIN YILDIZI".
class BasketStarPoster extends StatelessWidget {
  const BasketStarPoster({
    super.key,
    required this.info,
    required this.plain,
    required this.player,
    this.sponsors = const [],
  });

  final BasketResultInfo info;
  final bool plain;
  final BasketResultPlayer player;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final b = info.base;
    final t = player.home ? b.home : b.away;
    final base = _ground(t.first);
    final light = Color.lerp(base, Colors.white, 0.18)!;
    final deep = _dark(base, 0.45);
    final crestFallback = Center(
      child: PosterLogo(
        url: t.logo,
        name: t.name,
        size: st.pick(170, 120),
        shadow: true,
      ),
    );
    final Widget photo;
    if (player.cutout.isNotEmpty) {
      photo = Image.network(
        player.cutout,
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => crestFallback,
      );
    } else if (player.photo.isNotEmpty) {
      final d = st.pick(190.0, 132.0);
      photo = Center(
        child: Container(
          width: d,
          height: d,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _cream, width: 4),
            boxShadow: const [
              BoxShadow(color: Color(0x88000000), blurRadius: 18),
            ],
          ),
          child: Image.network(
            player.photo,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => ColoredBox(color: deep),
          ),
        ),
      );
    } else {
      photo = crestFallback;
    }
    final stats = [
      ('SAYI', player.points),
      if (info.showRebounds) ('RİBAUND', player.rebounds),
      if (info.showAssists) ('ASİST', player.assists),
    ];
    Widget resTeam(PosterSide s) =>
        PosterLogo(url: s.logo, name: s.name, size: st.pick(26, 22));
    final resStyle = _body(
      12,
      color: _ink,
    ).copyWith(fontWeight: FontWeight.w700);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!plain) const _PhotoLayer(),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.35),
              radius: 1.0,
              colors: [
                light.withValues(alpha: plain ? 1 : 0.6),
                base.withValues(alpha: plain ? 1 : 0.84),
                deep.withValues(alpha: plain ? 1 : 0.96),
              ],
              stops: const [0, 0.45, 1],
            ),
          ),
        ),
        if (plain) const CustomPaint(painter: _BallLinesPainter()),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(20, 12),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              _TourHead(info: b),
              SizedBox(height: st.pick(12, 6)),
              _Ribbon(
                text: player.id == info.starId
                    ? 'MAÇIN YILDIZI'
                    : 'MAÇ PERFORMANSI',
                accent: b.accent,
                ink: b.onAccent,
              ),
              SizedBox(height: st.pick(8, 4)),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (player.cutout.isNotEmpty)
                      Center(
                        child: Opacity(
                          opacity: 0.2,
                          child: PosterLogo(
                            url: t.logo,
                            name: t.name,
                            size: st.pick(200, 140),
                          ),
                        ),
                      ),
                    photo,
                  ],
                ),
              ),
              SizedBox(height: st.pick(10, 6)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  player.name.trUpper,
                  maxLines: 1,
                  style: _cond(st.pick(36, 28), shadows: _shadow),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PosterLogo(url: t.logo, name: t.name, size: 22),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _body(st.pick(14, 13)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: st.pick(12, 8)),
              Row(
                children: [
                  for (final (i, (label, v)) in stats.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: EdgeInsets.symmetric(vertical: st.pick(6, 4)),
                        decoration: BoxDecoration(
                          color: const Color(0x73111A2E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text('$v', style: _cond(st.pick(30, 24))),
                            const SizedBox(height: 2),
                            Text(
                              label,
                              style: _body(10).copyWith(
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: st.pick(12, 8)),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _cream,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    resTeam(b.home),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          b.home.shortLabel,
                          maxLines: 1,
                          style: resStyle,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '${info.homeScore} – ${info.awayScore}',
                        style: _cond(st.pick(22, 19), color: _ink),
                      ),
                    ),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          b.away.shortLabel,
                          maxLines: 1,
                          style: resStyle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    resTeam(b.away),
                  ],
                ),
              ),
              SizedBox(height: st.pick(12, 8)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sonuç penceresindeki seçimler.
@immutable
class _RPick {
  const _RPick({
    required this.design,
    required this.bg,
    required this.playerId,
    required this.sponsors,
  });

  final BasketResultDesign design;
  final BasketPosterBg bg;
  final String? playerId;
  final Set<String> sponsors;

  _RPick copyWith({
    BasketResultDesign? design,
    BasketPosterBg? bg,
    String? playerId,
    Set<String>? sponsors,
  }) => _RPick(
    design: design ?? this.design,
    bg: bg ?? this.bg,
    playerId: playerId ?? this.playerId,
    sponsors: sponsors ?? this.sponsors,
  );
}

const _kPrefResultDesign = 'basket_result_poster_design';

/// Biten basketbol maçının sonuç afişi: Skor Tabelası / Çapraz / Oyuncu,
/// Fotoğraflı / Sade; Oyuncu tasarımında maçta istatistiği olan her oyuncu
/// seçilebilir (varsayılan maçın en çok sayı atanı).
Future<void> shareBasketResultPoster(
  BuildContext context, {
  required MatchModel match,
  required BasketResultInputs inputs,
}) async {
  final base = await _loadBase(
    context,
    match,
    designKey: _kPrefResultDesign,
    bgKey: _kPrefBg,
  );
  if (base == null || !context.mounted) return;
  await PhotoCutouts.ensureLoaded();
  if (!context.mounted) return;
  final cutouts = PhotoCutouts.visible(context)
      ? PhotoCutouts.map.value
      : const <String, String>{};
  final players =
      [
        for (final p in inputs.players)
          BasketResultPlayer(
            id: p.id,
            home: p.home,
            name: p.name,
            photo: p.photo,
            cutout: p.photo.isEmpty ? '' : (cutouts[p.photo] ?? ''),
            points: p.points,
            rebounds: p.rebounds,
            assists: p.assists,
          ),
      ]..sort((a, b) {
        final c = b.points.compareTo(a.points);
        if (c != 0) return c;
        return (b.rebounds + b.assists).compareTo(a.rebounds + a.assists);
      });
  final info = BasketResultInfo(
    base: base.info,
    homeScore: inputs.homeScore,
    awayScore: inputs.awayScore,
    quarters: inputs.quarters,
    players: players,
    showRebounds: inputs.showRebounds,
    showAssists: inputs.showAssists,
  );
  final sponsors = base.sponsors;
  final designs = [
    BasketResultDesign.board,
    BasketResultDesign.capraz,
    if (players.isNotEmpty) BasketResultDesign.star,
  ];
  final saved = designs.where((e) => e.name == base.design).firstOrNull;
  final pick = ValueNotifier(
    _RPick(
      design: saved ?? BasketResultDesign.board,
      bg: base.bg,
      playerId: info.starId,
      sponsors: {for (final s in sponsors) s.id},
    ),
  );
  final slug = '${info.base.home.name}_${info.base.away.name}'.replaceAll(
    RegExp(r'\s+'),
    '_',
  );
  BasketResultPlayer? selected(_RPick p) =>
      players.where((e) => e.id == p.playerId).firstOrNull ??
      players.firstOrNull;
  try {
    await showPosterPreview(
      context: context,
      title: 'Maç Sonucunu Paylaş',
      fileName: 'basket_sonuc_$slug',
      fileNameOf: () => 'basket_sonuc_${pick.value.design.name}_$slug',
      imageUrls: {
        info.base.leagueLogo,
        info.base.home.logo,
        info.base.away.logo,
        for (final p in players.take(3))
          p.cutout.isNotEmpty ? p.cutout : p.photo,
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      }.where((u) => u.trim().isNotEmpty).toList(),
      leagueId: match.leagueId,
      kind: PosterKind.match,
      formats: const [PosterFormat.post, PosterFormat.story],
      controls: ValueListenableBuilder<_RPick>(
        valueListenable: pick,
        builder: (context, p, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TabsRow<BasketResultDesign>(
              label: 'Tasarım',
              values: designs,
              current: p.design,
              labelOf: (d) => d.label,
              onSelect: (d) {
                pick.value = pick.value.copyWith(design: d);
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefResultDesign, d.name))
                    .catchError((_) => true);
              },
            ),
            _TabsRow<BasketPosterBg>(
              label: 'Zemin',
              values: BasketPosterBg.values,
              current: p.bg,
              labelOf: (b) => b.label,
              onSelect: (b) {
                pick.value = pick.value.copyWith(bg: b);
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefBg, b.name))
                    .catchError((_) => true);
              },
            ),
            if (p.design == BasketResultDesign.star)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosterControlRow(
                  label: 'Oyuncu',
                  child: _PlayerPicker(
                    players: players,
                    info: info,
                    value: selected(p)?.id,
                    onChanged: (id) =>
                        pick.value = pick.value.copyWith(playerId: id),
                  ),
                ),
              ),
            if (sponsors.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosterControlRow(
                  label: 'Sponsorlar',
                  child: PosterSponsorField(
                    selected: _RSponsorSel(pick),
                    onChanged: (v) =>
                        pick.value = pick.value.copyWith(sponsors: v),
                    sponsors: sponsors,
                  ),
                ),
              ),
          ],
        ),
      ),
      poster: ValueListenableBuilder<_RPick>(
        valueListenable: pick,
        builder: (_, p, _) {
          final plain = p.bg == BasketPosterBg.plain;
          final sp = [
            for (final s in sponsors)
              if (p.sponsors.contains(s.id)) s,
          ];
          final who = selected(p);
          return switch (p.design) {
            BasketResultDesign.board => BasketBoardPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
            BasketResultDesign.capraz => BasketCrossResultPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
            BasketResultDesign.star when who != null => BasketStarPoster(
              info: info,
              plain: plain,
              player: who,
              sponsors: sp,
            ),
            BasketResultDesign.star => BasketBoardPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
          };
        },
      ),
    );
  } finally {
    pick.dispose();
  }
}

/// Sonuç afişinin maç verisi (maç ekranı hazırlar).
@immutable
class BasketResultInputs {
  const BasketResultInputs({
    required this.homeScore,
    required this.awayScore,
    required this.quarters,
    required this.players,
    required this.showRebounds,
    required this.showAssists,
  });

  final int homeScore;
  final int awayScore;
  final List<(String, int, int)> quarters;
  final List<
    ({
      String id,
      bool home,
      String name,
      String photo,
      int points,
      int rebounds,
      int assists,
    })
  >
  players;
  final bool showRebounds;
  final bool showAssists;
}

class _RSponsorSel implements ValueListenable<Set<String>> {
  const _RSponsorSel(this._pick);

  final ValueNotifier<_RPick> _pick;

  @override
  Set<String> get value => _pick.value.sponsors;

  @override
  void addListener(VoidCallback listener) => _pick.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _pick.removeListener(listener);
}

/// Oyuncu seçimi: iki takımın istatistiği olan oyuncuları, sayıya göre.
class _PlayerPicker extends StatelessWidget {
  const _PlayerPicker({
    required this.players,
    required this.info,
    required this.value,
    required this.onChanged,
  });

  final List<BasketResultPlayer> players;
  final BasketResultInfo info;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E293B),
          iconEnabledColor: Colors.white70,
          menuMaxHeight: 360,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
          items: [
            for (final p in players)
              DropdownMenuItem(
                value: p.id,
                child: Row(
                  children: [
                    PosterLogo(
                      url: (p.home ? info.base.home : info.base.away).logo,
                      name: (p.home ? info.base.home : info.base.away).name,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${p.points} sayı',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: (id) {
            if (id != null) onChanged(id);
          },
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Puan durumu

/// Puan durumu afişinde bir takım satırı.
@immutable
class BasketStandingLine {
  const BasketStandingLine({
    required this.name,
    required this.logo,
    required this.played,
    required this.won,
    required this.lost,
    required this.diff,
    required this.points,
  });

  /// Afiş adı (büyük harf, "… Spor Kulübü" → "SK").
  final String name;
  final String logo;
  final int played;
  final int won;
  final int lost;
  final int diff;
  final int points;

  String get diffText => diff > 0
      ? '+$diff'
      : diff < 0
      ? '−${-diff}'
      : '0';
}

/// Puan durumu afişinin bilgisi.
@immutable
class BasketStandingsInfo {
  const BasketStandingsInfo({
    required this.leagueName,
    required this.leagueLogo,
    required this.accent,
    required this.onAccent,
    required this.week,
    required this.category,
    required this.groupName,
    required this.lines,
  });

  final String leagueName;
  final String leagueLogo;
  final Color accent;
  final Color onAccent;

  /// Son oynanan hafta (yoksa null).
  final int? week;
  final String category;

  /// Tek gruplu sezonda boş.
  final String groupName;
  final List<BasketStandingLine> lines;

  /// "2. Hafta Sonu · A Takım · Anadolu Yakası Grubu"
  String get subtitle => [
    if ((week ?? 0) > 0) '$week. Hafta Sonu',
    category,
    groupName,
  ].where((e) => e.trim().isNotEmpty).join(' · ');

  /// Açık zeminde okunur vurgu (B tasarımı).
  Color get accentOnLight {
    var h = HSLColor.fromColor(accent);
    var c = accent;
    double lum(Color x) => x.computeLuminance();
    const bg = Color(0xFFEFEEEA);
    double contrast(Color a) {
      final x = lum(a), y = lum(bg);
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    for (var i = 0; i < 40 && contrast(c) < 4.5; i++) {
      h = h.withLightness((h.lightness - 0.02).clamp(0.0, 1.0));
      c = h.toColor();
    }
    return c;
  }
}

/// Puan durumu afiş tasarımları.
enum BasketStandingsDesign {
  dark('Koyu Tablo'),
  light('Açık Tablo'),
  slant('Eğik Bant');

  const BasketStandingsDesign(this.label);

  final String label;
}

/// Sütun genişlikleri (360 genişlikli afişte): sıra, arma, MAÇ, G, M, AV, P.
const _wRank = 14.0;
const _wCrest = 26.0;
const _wPlayed = 20.0;
const _wWL = 16.0;
const _wDiff = 34.0;
const _wPts = 26.0;
const _colGap = 4.0;

/// Bütün adlar için tek punto: en uzun adın tek satıra sığdığı en büyük boy
/// (19 → 13); 13'te de sığmayan ad iki satıra iner.
double _fitNameSize(List<String> names, double width) {
  for (var size = 19.0; size >= 13; size -= 0.5) {
    final style = _cond(size);
    final ok = names.every((n) {
      final tp = TextPainter(
        text: TextSpan(text: n, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      return tp.width <= width;
    });
    if (ok) return size;
  }
  return 13;
}

/// Satırın sayı hücreleri (MAÇ, G, M, AV).
List<Widget> _numCells(BasketStandingLine l, Color color, double size) {
  Widget c(String t, double w) => SizedBox(
    width: w,
    child: Text(
      t,
      maxLines: 1,
      textAlign: TextAlign.center,
      style: _cond(size, color: color),
    ),
  );
  return [
    c('${l.played}', _wPlayed),
    const SizedBox(width: _colGap),
    c('${l.won}', _wWL),
    const SizedBox(width: _colGap),
    c('${l.lost}', _wWL),
    const SizedBox(width: _colGap),
    c(l.diffText, _wDiff),
  ];
}

/// Başlık satırı hücreleri (MAÇ, G, M, AV).
List<Widget> _headCells(TextStyle st) {
  Widget c(String t, double w) => SizedBox(
    width: w,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(t, maxLines: 1, style: st),
    ),
  );
  return [
    c('MAÇ', _wPlayed),
    const SizedBox(width: _colGap),
    c('G', _wWL),
    const SizedBox(width: _colGap),
    c('M', _wWL),
    const SizedBox(width: _colGap),
    c('AV', _wDiff),
  ];
}

/// Takım satırları sığmazsa birlikte küçülür; [fill] ise (A) satırlar
/// kutunun boyunu eşit paylaşır, değilse (B, C) aralık sabit, tablo üstte.
Widget _fitRows({
  required List<Widget> rows,
  required Widget header,
  required double rowH,
  required double gap,
  required bool fill,
}) {
  return LayoutBuilder(
    builder: (context, box) {
      final natural =
          rowH * rows.length + gap * math.max(0, rows.length - 1) + rowH * 0.7;
      if (fill && natural <= box.maxHeight) {
        return Column(
          children: [
            header,
            for (final r in rows) Expanded(child: Center(child: r)),
          ],
        );
      }
      final col = SizedBox(
        width: box.maxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            header,
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) SizedBox(height: gap),
              SizedBox(
                height: rowH,
                child: Center(child: r),
              ),
            ],
          ],
        ),
      );
      return Align(
        alignment: Alignment.topCenter,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: col,
        ),
      );
    },
  );
}

/// A · Koyu Tablo / B · Açık Tablo / C · Eğik Bant.
class BasketStandingsPoster extends StatelessWidget {
  const BasketStandingsPoster({
    super.key,
    required this.info,
    required this.design,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketStandingsInfo info;
  final BasketStandingsDesign design;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final light = design == BasketStandingsDesign.light;
    final slant = design == BasketStandingsDesign.slant;
    final ink = light ? const Color(0xFF15192A) : Colors.white;
    final deep = info.accentOnLight;
    final headStyle = _body(
      10,
      color: light ? deep : Colors.white.withValues(alpha: 0.7),
    ).copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.6);
    final rowH = st.pick(36.0, 30.0);
    final numSize = st.pick(16.0, 15.0);

    Widget crest(BasketStandingLine l) => SizedBox(
      width: _wCrest,
      child: PosterLogo(url: l.logo, name: l.name, size: _wCrest),
    );

    // Ad sütunu genişliği: afiş 360 − kenar boşlukları − sabit sütunlar.
    const sidePad = 10.0;
    final boxPad = design == BasketStandingsDesign.dark ? 8.0 : 0.0;
    final fixed = slant
        ? _wCrest +
              _wPts +
              2 * _colGap +
              16 +
              _wPlayed +
              2 * _wWL +
              _wDiff +
              4 * _colGap
        : _wRank + _wCrest + _wPlayed + 2 * _wWL + _wDiff + _wPts + 7 * _colGap;
    final nameW = 360 - 2 * sidePad - 2 * boxPad - fixed;
    final nameSize = _fitNameSize([for (final l in info.lines) l.name], nameW);

    Widget name(BasketStandingLine l, Color c) => Text(
      l.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: _cond(nameSize, color: c, height: 1),
    );

    Widget pts(BasketStandingLine l, bool lead) {
      final t = Text(
        '${l.points}',
        textAlign: TextAlign.center,
        style: _cond(
          st.pick(19, 17),
          color: slant
              ? info.accent
              : lead
              ? (light ? deep : info.onAccent)
              : ink,
        ),
      );
      return SizedBox(
        width: _wPts,
        child: lead && design == BasketStandingsDesign.dark
            ? Container(
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  color: info.accent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: t,
              )
            : t,
      );
    }

    Widget row(int i, BasketStandingLine l) {
      final lead = i == 0;
      if (slant) {
        return Row(
          children: [
            crest(l),
            const SizedBox(width: _colGap),
            Expanded(
              child: CustomPaint(
                painter: _SkewBoxPainter(
                  border: lead
                      ? info.accent
                      : Colors.white.withValues(alpha: 0.55),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(child: name(l, Colors.white)),
                      const SizedBox(width: _colGap),
                      ..._numCells(l, Colors.white, numSize),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: _colGap),
            pts(l, lead),
          ],
        );
      }
      return Row(
        children: [
          SizedBox(
            width: _wRank,
            child: Text(
              '${i + 1}',
              textAlign: TextAlign.center,
              style: _cond(15, color: ink),
            ),
          ),
          const SizedBox(width: _colGap),
          crest(l),
          const SizedBox(width: _colGap),
          Expanded(
            child: name(
              l,
              lead && design == BasketStandingsDesign.dark ? info.accent : ink,
            ),
          ),
          const SizedBox(width: _colGap),
          ..._numCells(l, ink, numSize),
          const SizedBox(width: _colGap),
          pts(l, lead),
        ],
      );
    }

    final header = Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: slant
          ? Row(
              children: [
                const SizedBox(width: _wCrest + _colGap + 8),
                const Spacer(),
                ..._headCells(headStyle),
                const SizedBox(width: 8 + _colGap),
                SizedBox(
                  width: _wPts,
                  child: Text(
                    'P',
                    textAlign: TextAlign.center,
                    style: headStyle,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                SizedBox(
                  width: _wRank,
                  child: Text(
                    light ? '' : '#',
                    textAlign: TextAlign.center,
                    style: headStyle,
                  ),
                ),
                const SizedBox(width: _colGap * 2 + _wCrest),
                Expanded(child: Text(light ? '' : 'TAKIM', style: headStyle)),
                const SizedBox(width: _colGap),
                ..._headCells(headStyle),
                const SizedBox(width: _colGap),
                SizedBox(
                  width: _wPts,
                  child: Text(
                    'P',
                    textAlign: TextAlign.center,
                    style: headStyle,
                  ),
                ),
              ],
            ),
    );

    final rows = [for (final (i, l) in info.lines.indexed) row(i, l)];
    // Ayırıcı çizgili satırlar (A ve B).
    final lineColor = light
        ? const Color(0x2415192A)
        : Colors.white.withValues(alpha: 0.14);
    final separated = [
      for (final (i, r) in rows.indexed)
        DecoratedBox(
          decoration: BoxDecoration(
            border: i == 0 || slant
                ? null
                : Border(top: BorderSide(color: lineColor)),
          ),
          child: r,
        ),
    ];

    final table = _fitRows(
      rows: separated,
      header: header,
      rowH: rowH,
      gap: slant ? 6 : 0,
      fill: design == BasketStandingsDesign.dark,
    );

    // Başlık
    final logo = info.leagueLogo.trim().isEmpty
        ? null
        : PosterLogo(
            url: info.leagueLogo,
            name: info.leagueName,
            size: st.pick(44, 32),
            shadow: !light,
          );
    final Widget head;
    if (slant) {
      head = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (logo != null) ...[logo, const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.leagueName.trUpper,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _cond(
                        13,
                        spacing: 1.6,
                      ).copyWith(color: Colors.white.withValues(alpha: 0.85)),
                    ),
                    const SizedBox(height: 3),
                    Text('PUAN DURUMU', style: _cond(st.pick(32, 26))),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: st.pick(10, 6)),
          Row(
            children: [
              if ((info.week ?? 0) > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: info.accent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${info.week}. HAFTA',
                    style: _cond(15, color: info.onAccent),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    [
                      info.category,
                      info.groupName,
                    ].where((e) => e.trim().isNotEmpty).join(' · ').trUpper,
                    maxLines: 1,
                    style: _cond(st.pick(19, 16)),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      head = Column(
        children: [
          ?logo,
          SizedBox(height: logo == null ? 0 : 4),
          if (light)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                [
                  info.leagueName,
                  info.subtitle,
                ].where((e) => e.trim().isNotEmpty).join(' · ').trUpper,
                maxLines: 1,
                style: _body(
                  11.5,
                  color: deep,
                ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
              ),
            )
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info.leagueName.trUpper,
                maxLines: 1,
                style: _cond(13, spacing: 2, shadows: _shadow),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'PUAN DURUMU',
            style: _cond(
              light ? st.pick(42, 34) : st.pick(34, 28),
              color: light ? const Color(0xFF111111) : Colors.white,
            ),
          ),
          if (!light && info.subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info.subtitle,
                maxLines: 1,
                style: _body(12.5, color: info.accent),
              ),
            ),
          ],
        ],
      );
    }

    final List<Widget> ground;
    switch (design) {
      case BasketStandingsDesign.light:
        ground = [
          if (!plain) ...[
            const ColorFiltered(
              colorFilter: ColorFilter.matrix(<double>[
                0.33, 0.33, 0.33, 0, 0, //
                0.33, 0.33, 0.33, 0, 0, //
                0.33, 0.33, 0.33, 0, 0, //
                0, 0, 0, 1, 0,
              ]),
              child: _PhotoLayer(),
            ),
            const ColoredBox(color: Color(0xDBF4F3EF)),
          ] else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -1),
                  radius: 1.2,
                  colors: [
                    Color(0xFFFFFFFF),
                    Color(0xFFEFEEEA),
                    Color(0xFFE4E2DC),
                  ],
                  stops: [0, 0.6, 1],
                ),
              ),
            ),
          const Opacity(
            opacity: 0.5,
            child: CustomPaint(painter: _CourtPainterDark()),
          ),
        ];
      case BasketStandingsDesign.dark:
      case BasketStandingsDesign.slant:
        ground = [
          if (!plain) ...[
            const _PhotoLayer(),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xE60A0E1A),
                    Color(0xC20A0E1A),
                    Color(0xED0A0E1A),
                  ],
                  stops: [0, 0.45, 1],
                ),
              ),
            ),
          ] else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: slant
                      ? const Alignment(1, -1)
                      : const Alignment(0, -0.7),
                  radius: slant ? 1.1 : 0.9,
                  colors: [
                    Color.lerp(info.accent, _navy, 0.6)!,
                    _navy,
                    const Color(0xFF0A0F1C),
                  ],
                  stops: const [0, 0.55, 1],
                ),
              ),
            ),
        ];
    }

    final body = design == BasketStandingsDesign.dark
        ? Container(
            padding: EdgeInsets.symmetric(horizontal: boxPad, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0x8C111A2E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: table,
          )
        : table;

    return Stack(
      fit: StackFit.expand,
      children: [
        ...ground,
        Padding(
          padding: EdgeInsets.fromLTRB(
            sidePad,
            st.pick(18, 12),
            sidePad,
            st.pick(12, 8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              SizedBox(height: st.pick(14, 8)),
              Expanded(child: body),
              SizedBox(height: st.pick(10, 6)),
              if (light && sponsors.isNotEmpty) ...[
                PosterSponsorBand(sponsors: sponsors),
                SizedBox(height: st.pick(8, 5)),
              ],
              if (light)
                // Açık zeminde imza koyu kapsül içinde (yazısı açık renk).
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF15192A),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const IntrinsicWidth(child: PosterAppMark()),
                  ),
                )
              else
                _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

/// Eğik çerçeve (C tasarımı satırı).
class _SkewBoxPainter extends CustomPainter {
  const _SkewBoxPainter({required this.border});

  final Color border;

  @override
  void paint(Canvas canvas, Size s) {
    const k = 6.0;
    final path = Path()
      ..moveTo(k, 0)
      ..lineTo(s.width, 0)
      ..lineTo(s.width - k, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0x80111A2E));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(_SkewBoxPainter old) => old.border != border;
}

/// Açık zeminde soluk saha çizgileri.
class _CourtPainterDark extends CustomPainter {
  const _CourtPainterDark();

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.black.withValues(alpha: 0.12);
    final cx = s.width / 2;
    final keyW = s.width * 0.36, keyH = s.height * 0.25;
    canvas.drawRect(Rect.fromLTRB(cx - keyW / 2, -2, cx + keyW / 2, keyH), p);
    canvas.drawCircle(Offset(cx, keyH), s.width * 0.145, p);
    canvas.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), p);
    canvas.drawCircle(Offset(cx, s.height / 2), s.width * 0.12, p);
  }

  @override
  bool shouldRepaint(_CourtPainterDark old) => false;
}

const _kPrefStandingsDesign = 'basket_standings_poster_design';

/// Turnuva ekranı › Puan Durumu: grubun basketbol puan durumu afişi.
Future<void> shareBasketStandingsPoster(
  BuildContext context, {
  required String leagueId,
  required String seasonId,
  required String groupId,
}) async {
  final sb = Supabase.instance.client;
  final session = AppSession.of(context).value;
  final sponsorsOn =
      session.isAdmin || AppSettings.matchPosterSponsorsEnabled.value;
  Map<String, dynamic>? league;
  Map<String, dynamic>? season;
  var groups = const <Map<String, dynamic>>[];
  var rows = const <BasketStandingRow>[];
  int? week;
  var sponsors = const <Sponsor>[];
  String? savedDesign;
  var bg = BasketPosterBg.photo;
  await Future.wait<void>([
    () async {
      try {
        league = await sb
            .from('leagues')
            .select('name, logo_url, theme_primary, theme_secondary')
            .eq('id', leagueId)
            .maybeSingle();
      } catch (_) {}
    }(),
    () async {
      try {
        season = await sb
            .from('seasons')
            .select('name, subtitle')
            .eq('id', seasonId)
            .maybeSingle();
      } catch (_) {}
    }(),
    () async {
      try {
        groups =
            (await sb
                    .from('groups')
                    .select('id, name')
                    .eq('season_id', seasonId)
                    .isFilter('deleted_at', null))
                .cast<Map<String, dynamic>>();
      } catch (_) {}
    }(),
    () async {
      try {
        rows = await BasketballService.standings(
          seasonId: seasonId,
          groupId: groupId,
        );
      } catch (_) {}
    }(),
    () async {
      try {
        final r = await sb
            .from('matches')
            .select('week')
            .eq('season_id', seasonId)
            .eq('group_id', groupId)
            .eq('status', 'finished')
            .isFilter('deleted_at', null)
            .order('week', ascending: false)
            .limit(1)
            .maybeSingle();
        week = (r?['week'] as num?)?.toInt();
      } catch (_) {}
    }(),
    () async {
      if (!sponsorsOn) return;
      try {
        sponsors =
            (await SponsorFeed.cached(leagueId) ??
                    await SponsorFeed.fetch(leagueId))
                .sponsors;
      } catch (_) {}
    }(),
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        savedDesign = p.getString(_kPrefStandingsDesign);
        bg =
            BasketPosterBg.values
                .where((e) => e.name == p.getString(_kPrefBg))
                .firstOrNull ??
            bg;
      } catch (_) {}
    }(),
  ]);
  if (!context.mounted) return;
  if (rows.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Puan durumu okunamadı.')));
    return;
  }
  final primary =
      parseHexColor(league?['theme_primary']?.toString()) ??
      const Color(0xFF064E3B);
  final secondary =
      parseHexColor(league?['theme_secondary']?.toString()) ?? primary;
  final accent = AppAccent.fromTournament(primary, secondary);
  final sub = '${season?['subtitle'] ?? ''}'.trim();
  final groupName = groups.length > 1
      ? '${groups.where((g) => '${g['id']}' == groupId).firstOrNull?['name'] ?? ''}'
            .trim()
      : '';
  final info = BasketStandingsInfo(
    leagueName: '${league?['name'] ?? ''}'.trim(),
    leagueLogo: '${league?['logo_url'] ?? ''}'.trim(),
    accent: accent,
    onAccent: AppAccent.onColorFor(accent),
    week: week,
    category: sub.isNotEmpty ? sub : '${season?['name'] ?? ''}'.trim(),
    groupName: groupName,
    lines: [
      for (final r in rows)
        BasketStandingLine(
          name: posterTeamName(r.team.name).trUpper,
          logo: r.team.logoUrl,
          played: r.played,
          won: r.won,
          lost: r.lost,
          diff: r.diff,
          points: r.points,
        ),
    ],
  );
  await precacheImage(kBasketPosterPhoto, context, onError: (_, _) {});
  if (!context.mounted) return;

  final design = ValueNotifier(
    BasketStandingsDesign.values
            .where((e) => e.name == savedDesign)
            .firstOrNull ??
        BasketStandingsDesign.dark,
  );
  final pick = ValueNotifier(
    _Pick(
      design: BasketPosterDesign.parke,
      bg: bg,
      homeSide: true,
      word: _kWords.first,
      sponsors: {for (final s in sponsors) s.id},
    ),
  );
  try {
    await showPosterPreview(
      context: context,
      title: 'Puan Durumunu Paylaş',
      fileName: 'basket_puan_durumu',
      fileNameOf: () => 'basket_puan_durumu_${design.value.name}',
      imageUrls: {
        info.leagueLogo,
        for (final l in info.lines) l.logo,
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      }.where((u) => u.trim().isNotEmpty).toList(),
      leagueId: leagueId,
      kind: PosterKind.match,
      formats: const [PosterFormat.story, PosterFormat.post],
      rememberFormat: false,
      controls: ListenableBuilder(
        listenable: Listenable.merge([design, pick]),
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TabsRow<BasketStandingsDesign>(
              label: 'Tasarım',
              values: BasketStandingsDesign.values,
              current: design.value,
              labelOf: (d) => d.label,
              onSelect: (d) {
                design.value = d;
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefStandingsDesign, d.name))
                    .catchError((_) => true);
              },
            ),
            _TabsRow<BasketPosterBg>(
              label: 'Zemin',
              values: BasketPosterBg.values,
              current: pick.value.bg,
              labelOf: (b) => b.label,
              onSelect: (b) {
                pick.value = pick.value.copyWith(bg: b);
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefBg, b.name))
                    .catchError((_) => true);
              },
            ),
            if (sponsors.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosterControlRow(
                  label: 'Sponsorlar',
                  child: PosterSponsorField(
                    selected: _SponsorSel(pick),
                    onChanged: (v) =>
                        pick.value = pick.value.copyWith(sponsors: v),
                    sponsors: sponsors,
                  ),
                ),
              ),
          ],
        ),
      ),
      poster: ListenableBuilder(
        listenable: Listenable.merge([design, pick]),
        builder: (_, _) => BasketStandingsPoster(
          info: info,
          design: design.value,
          plain: pick.value.bg == BasketPosterBg.plain,
          sponsors: [
            for (final s in sponsors)
              if (pick.value.sponsors.contains(s.id)) s,
          ],
        ),
      ),
    );
  } finally {
    design.dispose();
    pick.dispose();
  }
}

// ------------------------------------------------------------------ Oyuncu sezon

/// Oyuncu sezon afişinin bilgisi (bir sezonun toplamları ve lig sıraları).
@immutable
class BasketPlayerPosterInfo {
  const BasketPlayerPosterInfo({
    required this.leagueName,
    required this.leagueLogo,
    required this.accent,
    required this.onAccent,
    required this.seasonLabel,
    required this.name,
    required this.team,
    required this.photo,
    required this.cutout,
    required this.games,
    required this.points,
    required this.rebounds,
    required this.assists,
    required this.steals,
    required this.fg2,
    required this.fg3,
    required this.ft,
    required this.showRebounds,
    required this.showAssists,
    required this.showSteals,
    required this.showShots,
    required this.rankPoints,
    required this.rankRebounds,
    required this.rankAssists,
  });

  final String leagueName;
  final String leagueLogo;
  final Color accent;
  final Color onAccent;

  /// "2026 Sezonu · A Takım"
  final String seasonLabel;

  /// Ad soyad.
  final String name;
  final PosterSide team;
  final String photo;
  final String cutout;
  final int games;
  final int points;
  final int rebounds;
  final int assists;
  final int steals;

  /// (isabet, deneme): 2 sayı, 3 sayı, serbest atış.
  final (int, int) fg2;
  final (int, int) fg3;
  final (int, int) ft;
  final bool showRebounds;
  final bool showAssists;
  final bool showSteals;
  final bool showShots;

  /// Sezondaki tüm oyuncular arasında sıra (1 = en çok); null = yok.
  final int? rankPoints;
  final int? rankRebounds;
  final int? rankAssists;

  String avg(int total) =>
      games <= 0 ? '0.0' : (total / games).toStringAsFixed(1);

  /// En iyi sıralı istatistik: (başlık "ASİSTTE LİGDE", sıra); eşitlikte sayı.
  (String, int)? get best {
    final c = <(String, int?)>[
      ('SAYIDA LİGDE', rankPoints),
      if (showRebounds) ('RİBAUNDDA LİGDE', rankRebounds),
      if (showAssists) ('ASİSTTE LİGDE', rankAssists),
    ];
    (String, int)? out;
    for (final (label, r) in c) {
      if (r == null) continue;
      if (out == null || r < out.$2) out = (label, r);
    }
    return out;
  }
}

/// Oyuncu sezon afişi tasarımları.
enum BasketPlayerDesign {
  vitrin('Sezon Vitrini'),
  card('İstatistik'),
  rank('Lig Sırası');

  const BasketPlayerDesign(this.label);

  final String label;
}

/// Oyuncunun fotoğrafı: dekupe (alttan hizalı), yoksa yuvarlak fotoğraf, o
/// da yoksa takım arması.
Widget _playerPhoto(
  BasketPlayerPosterInfo info, {
  required double circle,
  bool ghostCrest = true,
}) {
  final t = info.team;
  final crest = Center(
    child: PosterLogo(url: t.logo, name: t.name, size: circle, shadow: true),
  );
  if (info.cutout.isNotEmpty) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ghostCrest)
          Center(
            child: Opacity(
              opacity: 0.2,
              child: PosterLogo(url: t.logo, name: t.name, size: circle * 1.1),
            ),
          ),
        Image.network(
          info.cutout,
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => crest,
        ),
      ],
    );
  }
  if (info.photo.isNotEmpty) {
    return Center(
      child: Container(
        width: circle,
        height: circle,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: _cream, width: 4),
          boxShadow: const [
            BoxShadow(color: Color(0x88000000), blurRadius: 18),
          ],
        ),
        child: Image.network(
          info.photo,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          errorBuilder: (_, _, _) => ColoredBox(color: _dark(t.first, 0.5)),
        ),
      ),
    );
  }
  return crest;
}

/// Takım rengi zemini (fotoğraflıda yarı saydam).
List<Widget> _teamGround(Color teamColor, bool plain) {
  final base = _ground(teamColor);
  final light = Color.lerp(base, Colors.white, 0.18)!;
  final deep = _dark(base, 0.45);
  return [
    if (!plain) const _PhotoLayer(),
    DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 1.0,
          colors: [
            light.withValues(alpha: plain ? 1 : 0.6),
            base.withValues(alpha: plain ? 1 : 0.84),
            deep.withValues(alpha: plain ? 1 : 0.96),
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
    ),
    if (plain) const CustomPaint(painter: _BallLinesPainter()),
  ];
}

/// Ad (tek satıra sığacak kadar küçülür) ve altında arma + takım adı.
Widget _nameTeam(BuildContext context, BasketPlayerPosterInfo info) {
  final st = PosterOptions.of(context);
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          info.name.trUpper,
          maxLines: 1,
          style: _cond(st.pick(36, 28), shadows: _shadow),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          PosterLogo(url: info.team.logo, name: info.team.name, size: 22),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              info.team.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _body(st.pick(14, 13)),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Kutu: büyük değer + küçük etiket (isteğe bağlı vurgu zemini).
Widget _tile(
  BuildContext context,
  String value,
  String label, {
  Color? fill,
  Color ink = Colors.white,
}) {
  final st = PosterOptions.of(context);
  return Container(
    padding: EdgeInsets.symmetric(vertical: st.pick(6, 4)),
    decoration: BoxDecoration(
      color: fill ?? const Color(0x7A111A2E),
      borderRadius: BorderRadius.circular(12),
      border: fill == null
          ? Border.all(color: Colors.white.withValues(alpha: 0.35))
          : null,
    ),
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: _cond(st.pick(28, 22), color: ink)),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: _body(
              9.5,
              color: ink,
            ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6),
          ),
        ),
      ],
    ),
  );
}

/// A · Sezon Vitrini.
class BasketPlayerVitrinPoster extends StatelessWidget {
  const BasketPlayerVitrinPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketPlayerPosterInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final avgs = [
      (info.avg(info.points), 'SAYI ORT.'),
      if (info.showRebounds) (info.avg(info.rebounds), 'RİBAUND ORT.'),
      if (info.showAssists) (info.avg(info.assists), 'ASİST ORT.'),
    ];
    final totals = [
      (info.points, 'SAYI'),
      if (info.showRebounds) (info.rebounds, 'RİBAUND'),
      if (info.showAssists) (info.assists, 'ASİST'),
    ];
    const gameFlex = 4, statFlex = 5;
    return Stack(
      fit: StackFit.expand,
      children: [
        ..._teamGround(info.team.first, plain),
        Padding(
          padding: EdgeInsets.fromLTRB(14, st.pick(18, 12), 14, st.pick(12, 8)),
          child: Column(
            children: [
              _TourHead.of(name: info.leagueName, logo: info.leagueLogo),
              SizedBox(height: st.pick(10, 6)),
              _Ribbon(
                text: info.seasonLabel.trUpper,
                accent: info.accent,
                ink: info.onAccent,
              ),
              SizedBox(height: st.pick(6, 4)),
              Expanded(child: _playerPhoto(info, circle: st.pick(190, 130))),
              SizedBox(height: st.pick(8, 4)),
              _nameTeam(context, info),
              SizedBox(height: st.pick(10, 6)),
              Row(
                children: [
                  Expanded(
                    flex: gameFlex,
                    child: _tile(
                      context,
                      '${info.games}',
                      'MAÇ',
                      fill: info.accent,
                      ink: info.onAccent,
                    ),
                  ),
                  for (final (v, l) in avgs) ...[
                    const SizedBox(width: 6),
                    Expanded(flex: statFlex, child: _tile(context, v, l)),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: gameFlex,
                    child: Text(
                      'TOPLAM',
                      textAlign: TextAlign.center,
                      style: _body(
                        9,
                      ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
                    ),
                  ),
                  for (final (v, l) in totals) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      flex: statFlex,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text('$v', style: _cond(18)),
                              const SizedBox(width: 4),
                              Text(
                                l,
                                style: _body(
                                  9,
                                ).copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: st.pick(10, 6)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

/// B · İstatistik Kartı (koyu).
class BasketPlayerCardPoster extends StatelessWidget {
  const BasketPlayerCardPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketPlayerPosterInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final circle = st.pick(112.0, 88.0);
    final line = Colors.white.withValues(alpha: 0.2);
    final big = [
      ('${info.games}', 'MAÇ'),
      (info.avg(info.points), 'SAYI ORT.'),
      if (info.showRebounds) (info.avg(info.rebounds), 'RİBAUND ORT.'),
      if (info.showAssists) (info.avg(info.assists), 'ASİST ORT.'),
    ];
    final rows = [
      ('Sayı', info.points),
      if (info.showRebounds) ('Ribaund', info.rebounds),
      if (info.showAssists) ('Asist', info.assists),
      if (info.showSteals) ('Top Çalma', info.steals),
    ];
    final shots = [
      ('2S', info.fg2),
      ('3S', info.fg3),
      ('SA', info.ft),
    ].where((e) => e.$2.$2 > 0).toList();
    final photo = info.cutout.isNotEmpty ? info.cutout : info.photo;
    final cell = _cond(st.pick(16, 14), height: 1);
    final head = _body(
      10,
      color: Colors.white.withValues(alpha: 0.6),
    ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (plain)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.6),
                radius: 0.95,
                colors: [
                  Color.lerp(info.accent, _navy, 0.62)!,
                  _navy,
                  const Color(0xFF0A0F1C),
                ],
                stops: const [0, 0.55, 1],
              ),
            ),
          )
        else ...const [
          _PhotoLayer(),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xDB0A0E1A),
                  Color(0xB30A0E1A),
                  Color(0xF00A0E1A),
                ],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(14, st.pick(18, 12), 14, st.pick(12, 8)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TourHead.of(name: info.leagueName, logo: info.leagueLogo),
              SizedBox(height: st.pick(14, 8)),
              Row(
                children: [
                  Container(
                    width: circle,
                    height: circle,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(_ground(info.team.first), _navy, 0.4),
                      border: Border.all(color: info.accent, width: 3),
                    ),
                    child: photo.isEmpty
                        ? Center(
                            child: PosterLogo(
                              url: info.team.logo,
                              name: info.team.name,
                              size: circle * 0.7,
                            ),
                          )
                        : Image.network(
                            photo,
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            errorBuilder: (_, _, _) => const SizedBox(),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.name.trUpper,
                          maxLines: 2,
                          style: _cond(st.pick(28, 23), height: 0.95),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            PosterLogo(
                              url: info.team.logo,
                              name: info.team.name,
                              size: 22,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                info.team.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _body(st.pick(13.5, 12.5)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          info.seasonLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _body(12, color: info.accent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: st.pick(14, 8)),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.symmetric(horizontal: BorderSide(color: line)),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      for (final (i, (v, l)) in big.indexed) ...[
                        if (i > 0) VerticalDivider(width: 1, color: line),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: st.pick(10, 6),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  v,
                                  style: _cond(
                                    st.pick(32, 26),
                                    color: info.accent,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    l,
                                    style: _body(10).copyWith(
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              SizedBox(height: st.pick(10, 4)),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 332,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Spacer(),
                            SizedBox(
                              width: 64,
                              child: Text(
                                'TOPLAM',
                                textAlign: TextAlign.center,
                                style: head,
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              child: Text(
                                'MAÇ BAŞI',
                                textAlign: TextAlign.center,
                                style: head,
                              ),
                            ),
                          ],
                        ),
                        for (final (l, v) in rows)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Text(l, style: cell)),
                                SizedBox(
                                  width: 64,
                                  child: Text(
                                    '$v',
                                    textAlign: TextAlign.center,
                                    style: cell,
                                  ),
                                ),
                                SizedBox(
                                  width: 72,
                                  child: Text(
                                    info.avg(v),
                                    textAlign: TextAlign.center,
                                    style: cell,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (info.showShots && shots.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          for (final (l, (made, att)) in shots)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 30,
                                    child: Text(l, style: _cond(14)),
                                  ),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(5),
                                      child: LinearProgressIndicator(
                                        value: att == 0 ? 0 : made / att,
                                        minHeight: 9,
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.14),
                                        valueColor: AlwaysStoppedAnimation(
                                          info.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 84,
                                    child: Text(
                                      '$made/$att · %${(made * 100 / att).round()}',
                                      textAlign: TextAlign.right,
                                      style: _cond(14).copyWith(
                                        color: Colors.white.withValues(
                                          alpha: 0.85,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

/// C · Lig Sıralaması.
class BasketPlayerRankPoster extends StatelessWidget {
  const BasketPlayerRankPoster({
    super.key,
    required this.info,
    required this.plain,
    this.sponsors = const [],
  });

  final BasketPlayerPosterInfo info;
  final bool plain;
  final List<Sponsor> sponsors;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final best = info.best;
    final boxes = [
      (
        'SAYI',
        info.rankPoints,
        '${info.points} Sayı / ${info.avg(info.points)} Ort.',
      ),
      if (info.showRebounds)
        (
          'RİBAUND',
          info.rankRebounds,
          '${info.rebounds} Rib. / ${info.avg(info.rebounds)} Ort.',
        ),
      if (info.showAssists)
        (
          'ASİST',
          info.rankAssists,
          '${info.assists} Ast. / ${info.avg(info.assists)} Ort.',
        ),
    ];
    final bestLabel = best == null
        ? ''
        : switch (best.$1) {
            'RİBAUNDDA LİGDE' => 'RİBAUND',
            'ASİSTTE LİGDE' => 'ASİST',
            _ => 'SAYI',
          };
    return Stack(
      fit: StackFit.expand,
      children: [
        ..._teamGround(info.team.first, plain),
        Padding(
          padding: EdgeInsets.fromLTRB(14, st.pick(18, 12), 14, st.pick(12, 8)),
          child: Column(
            children: [
              _TourHead.of(name: info.leagueName, logo: info.leagueLogo),
              SizedBox(height: st.pick(10, 6)),
              _Ribbon(
                text: 'SEZON PERFORMANSI',
                accent: info.accent,
                ink: info.onAccent,
              ),
              SizedBox(height: st.pick(6, 4)),
              Expanded(
                child: _playerPhoto(
                  info,
                  circle: st.pick(170, 110),
                  ghostCrest: false,
                ),
              ),
              SizedBox(height: st.pick(8, 4)),
              _nameTeam(context, info),
              const SizedBox(height: 4),
              Text(
                [
                  info.seasonLabel.split(' · ').first,
                  '${info.games} maç',
                ].where((e) => e.isNotEmpty).join(' · '),
                style: _body(12),
              ),
              if (best != null) ...[
                SizedBox(height: st.pick(8, 4)),
                Text(
                  best.$1,
                  style: _body(
                    12,
                  ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 2),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '${best.$2}.',
                      style: _cond(
                        st.pick(54, 40),
                        color: info.accent,
                        shadows: _shadow,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'SIRA',
                      style: _cond(st.pick(26, 20), shadows: _shadow),
                    ),
                  ],
                ),
              ],
              SizedBox(height: st.pick(10, 6)),
              Row(
                children: [
                  for (final (i, (label, rank, sub)) in boxes.indexed) ...[
                    if (i > 0) const SizedBox(width: 7),
                    Expanded(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          vertical: st.pick(6, 4),
                          horizontal: 4,
                        ),
                        decoration: BoxDecoration(
                          color: label == bestLabel
                              ? Color.alphaBlend(
                                  info.accent.withValues(alpha: 0.22),
                                  const Color(0x80111A2E),
                                )
                              : const Color(0x80111A2E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: label == bestLabel
                                ? info.accent
                                : Colors.white.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.only(bottom: 4),
                              margin: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.3),
                                  ),
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  label,
                                  style: _body(11).copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  rank == null ? '–' : '$rank.',
                                  style: _cond(st.pick(24, 20)),
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  'SIRA',
                                  style: _cond(12).copyWith(
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                sub,
                                maxLines: 1,
                                style: _body(9.5).copyWith(
                                  color: Colors.white.withValues(alpha: 0.8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: st.pick(10, 6)),
              _Foot(sponsors: sponsors),
            ],
          ),
        ),
      ],
    );
  }
}

const _kPrefPlayerDesign = 'basket_player_poster_design';

/// Basketbolcu kartından oyuncu sezon afişi. [seasons]: oyuncunun sezon
/// istatistik satırları (basket_player_season_stats); birden fazlaysa
/// pencerede sezon seçilir (varsayılan en çok maç oynanan).
Future<void> shareBasketPlayerPoster(
  BuildContext context, {
  required BasketPlayer player,
  required List<Map<String, dynamic>> seasons,
}) async {
  if (seasons.isEmpty) return;
  final sb = Supabase.instance.client;
  final session = AppSession.of(context).value;
  final sponsorsOn =
      session.isAdmin || AppSettings.matchPosterSponsorsEnabled.value;
  final sorted = [...seasons]
    ..sort(
      (a, b) =>
          ((b['games'] as num?) ?? 0).compareTo((a['games'] as num?) ?? 0),
    );
  final seasonIds = [for (final r in sorted) '${r['season_id']}'];
  final teamIds = {for (final r in sorted) '${r['team_id']}'}.toList();

  final seasonRows = <String, Map<String, dynamic>>{};
  final leagueRows = <String, Map<String, dynamic>>{};
  final teamRows = <String, Map<String, dynamic>>{};
  final rules = <String, BasketRules>{};
  final ranks = <String, (int?, int?, int?)>{};
  var sponsors = const <Sponsor>[];
  String? savedDesign;
  var bg = BasketPosterBg.photo;

  int? rankOf(List<Map<String, dynamic>> all, String key, num mine) {
    if (all.isEmpty) return null;
    return 1 + all.where((r) => ((r[key] as num?) ?? 0) > mine).length;
  }

  try {
    final rows = await sb
        .from('seasons')
        .select('id, name, subtitle, league_id')
        .inFilter('id', seasonIds);
    for (final r in rows) {
      seasonRows['${r['id']}'] = Map<String, dynamic>.from(r);
    }
  } catch (_) {}
  final leagueIds = {
    for (final s in seasonRows.values) '${s['league_id']}',
  }.toList();
  await Future.wait<void>([
    () async {
      try {
        final rows = await sb
            .from('leagues')
            .select('id, name, logo_url, theme_primary, theme_secondary')
            .inFilter('id', leagueIds);
        for (final r in rows) {
          leagueRows['${r['id']}'] = Map<String, dynamic>.from(r);
        }
      } catch (_) {}
    }(),
    () async {
      try {
        final rows = await sb
            .from('teams')
            .select('id, name, logo_url, first_color, second_color')
            .inFilter('id', teamIds);
        for (final r in rows) {
          teamRows['${r['id']}'] = Map<String, dynamic>.from(r);
        }
      } catch (_) {}
    }(),
    for (final sid in seasonIds)
      () async {
        try {
          rules[sid] = await BasketballService.rules(sid);
        } catch (_) {}
        try {
          final all =
              (await sb
                      .from('basket_player_season_stats')
                      .select('player_id, points, rebounds, assists')
                      .eq('season_id', sid))
                  .cast<Map<String, dynamic>>();
          final mine = sorted.firstWhere((r) => '${r['season_id']}' == sid);
          ranks[sid] = (
            rankOf(all, 'points', (mine['points'] as num?) ?? 0),
            rankOf(all, 'rebounds', (mine['rebounds'] as num?) ?? 0),
            rankOf(all, 'assists', (mine['assists'] as num?) ?? 0),
          );
        } catch (_) {}
      }(),
    () async {
      if (!sponsorsOn || leagueIds.isEmpty) return;
      try {
        sponsors =
            (await SponsorFeed.cached(leagueIds.first) ??
                    await SponsorFeed.fetch(leagueIds.first))
                .sponsors;
      } catch (_) {}
    }(),
    () async {
      try {
        final p = await SharedPreferences.getInstance();
        savedDesign = p.getString(_kPrefPlayerDesign);
        bg =
            BasketPosterBg.values
                .where((e) => e.name == p.getString(_kPrefBg))
                .firstOrNull ??
            bg;
      } catch (_) {}
    }(),
    PhotoCutouts.ensureLoaded(),
  ]);
  if (!context.mounted) return;
  final photo = (player.photoUrl ?? '').trim();
  final cutout = photo.isEmpty || !PhotoCutouts.visible(context)
      ? ''
      : (PhotoCutouts.map.value[photo] ?? '');

  BasketPlayerPosterInfo infoFor(Map<String, dynamic> r) {
    final sid = '${r['season_id']}';
    final s = seasonRows[sid];
    final l = leagueRows['${s?['league_id']}'];
    final t = teamRows['${r['team_id']}'];
    final rl = rules[sid] ?? const BasketRules();
    final primary =
        parseHexColor(l?['theme_primary']?.toString()) ??
        const Color(0xFF064E3B);
    final secondary =
        parseHexColor(l?['theme_secondary']?.toString()) ?? primary;
    final accent = AppAccent.fromTournament(primary, secondary);
    final sName = '${s?['name'] ?? ''}'.trim();
    final sSub = '${s?['subtitle'] ?? ''}'.trim();
    final seasonLabel = [
      if (sName.isNotEmpty)
        sSub.isNotEmpty && sName.endsWith(sSub)
            ? sName.substring(0, sName.length - sSub.length).trim()
            : sName,
      if (sSub.isNotEmpty) sSub,
    ].join(' · ');
    int n(String k) => ((r[k] as num?) ?? 0).toInt();
    final rk = ranks[sid];
    return BasketPlayerPosterInfo(
      leagueName: '${l?['name'] ?? ''}'.trim(),
      leagueLogo: '${l?['logo_url'] ?? ''}'.trim(),
      accent: accent,
      onAccent: AppAccent.onColorFor(accent),
      seasonLabel: seasonLabel,
      name: player.fullName,
      team: PosterSide.of(
        id: '${r['team_id']}',
        name: '${t?['name'] ?? ''}'.trim(),
        logo: '${t?['logo_url'] ?? ''}'.trim(),
        firstHex: t?['first_color']?.toString(),
        secondHex: t?['second_color']?.toString(),
      ),
      photo: photo,
      cutout: cutout,
      games: n('games'),
      points: n('points'),
      rebounds: n('rebounds'),
      assists: n('assists'),
      steals: n('steals'),
      fg2: (n('fg2_made'), n('fg2_att')),
      fg3: (n('threes'), n('fg3_att')),
      ft: (n('free_throws'), n('ft_att')),
      showRebounds: rl.trackRebounds,
      showAssists: rl.trackAssists,
      showSteals: rl.trackSteals,
      showShots: rl.trackMisses,
      rankPoints: rk?.$1,
      rankRebounds: rl.trackRebounds ? rk?.$2 : null,
      rankAssists: rl.trackAssists ? rk?.$3 : null,
    );
  }

  final infos = {for (final r in sorted) '${r['season_id']}': infoFor(r)};
  await precacheImage(kBasketPosterPhoto, context, onError: (_, _) {});
  if (!context.mounted) return;

  final design = ValueNotifier(
    BasketPlayerDesign.values.where((e) => e.name == savedDesign).firstOrNull ??
        BasketPlayerDesign.vitrin,
  );
  final season = ValueNotifier(seasonIds.first);
  final pick = ValueNotifier(
    _Pick(
      design: BasketPosterDesign.parke,
      bg: bg,
      homeSide: true,
      word: _kWords.first,
      sponsors: {for (final s in sponsors) s.id},
    ),
  );
  final slug = player.fullName.replaceAll(RegExp(r'\s+'), '_');
  try {
    await showPosterPreview(
      context: context,
      title: 'Sezon Afişini Paylaş',
      fileName: 'basket_oyuncu_$slug',
      fileNameOf: () => 'basket_oyuncu_${design.value.name}_$slug',
      imageUrls: {
        for (final i in infos.values) ...[i.leagueLogo, i.team.logo],
        if (cutout.isNotEmpty) cutout,
        if (photo.isNotEmpty) photo,
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      }.where((u) => u.trim().isNotEmpty).toList(),
      leagueId: leagueIds.firstOrNull,
      kind: PosterKind.match,
      formats: const [PosterFormat.story, PosterFormat.post],
      controls: ListenableBuilder(
        listenable: Listenable.merge([design, season, pick]),
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TabsRow<BasketPlayerDesign>(
              label: 'Tasarım',
              values: BasketPlayerDesign.values,
              current: design.value,
              labelOf: (d) => d.label,
              onSelect: (d) {
                design.value = d;
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefPlayerDesign, d.name))
                    .catchError((_) => true);
              },
            ),
            _TabsRow<BasketPosterBg>(
              label: 'Zemin',
              values: BasketPosterBg.values,
              current: pick.value.bg,
              labelOf: (b) => b.label,
              onSelect: (b) {
                pick.value = pick.value.copyWith(bg: b);
                SharedPreferences.getInstance()
                    .then((sp) => sp.setString(_kPrefBg, b.name))
                    .catchError((_) => true);
              },
            ),
            if (seasonIds.length > 1)
              _TabsRow<String>(
                label: 'Sezon',
                values: seasonIds.take(3).toList(),
                current: season.value,
                labelOf: (id) => infos[id]?.seasonLabel ?? '',
                onSelect: (id) => season.value = id,
              ),
            if (sponsors.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PosterControlRow(
                  label: 'Sponsorlar',
                  child: PosterSponsorField(
                    selected: _SponsorSel(pick),
                    onChanged: (v) =>
                        pick.value = pick.value.copyWith(sponsors: v),
                    sponsors: sponsors,
                  ),
                ),
              ),
          ],
        ),
      ),
      poster: ListenableBuilder(
        listenable: Listenable.merge([design, season, pick]),
        builder: (_, _) {
          final info = infos[season.value]!;
          final plain = pick.value.bg == BasketPosterBg.plain;
          final sp = [
            for (final s in sponsors)
              if (pick.value.sponsors.contains(s.id)) s,
          ];
          return switch (design.value) {
            BasketPlayerDesign.vitrin => BasketPlayerVitrinPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
            BasketPlayerDesign.card => BasketPlayerCardPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
            BasketPlayerDesign.rank => BasketPlayerRankPoster(
              info: info,
              plain: plain,
              sponsors: sp,
            ),
          };
        },
      ),
    );
  } finally {
    design.dispose();
    season.dispose();
    pick.dispose();
  }
}
