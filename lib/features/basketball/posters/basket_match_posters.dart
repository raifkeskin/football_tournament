import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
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
