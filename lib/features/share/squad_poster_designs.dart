import 'poster_look.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import 'poster_share.dart';
import 'squad_poster.dart';

/// Kadro afişinin tasarımları (afiş penceresinde "Tasarım" satırı).
enum SquadPosterDesign {
  jerseys('Forma Duvarı', 'Her oyuncu kendi formasında'),
  speed('Hız Çizgileri', 'Çapraz şeritler, eğik numaralar'),
  bulletin('Kulüp Bülteni', 'Açık zemin, takım rengi blok'),
  classic('Klasik', 'Koyu zemin, iki sütun');

  const SquadPosterDesign(this.label, this.subtitle);

  final String label;
  final String subtitle;

  static SquadPosterDesign of(String? name) => values.firstWhere(
    (d) => d.name == name,
    orElse: () => SquadPosterDesign.jerseys,
  );
}

/// Kadro afişinin verisi. [groups]: mevki başlığı → oyuncular; boş başlık
/// = başlıksız tek liste (forma numarasına göre).
class SquadPosterInfo {
  const SquadPosterInfo({
    required this.teamName,
    required this.teamLogo,
    required this.leagueName,
    required this.leagueLogo,
    required this.seasonName,
    required this.first,
    required this.second,
    required this.jerseyStyle,
    required this.groups,
  });

  final String teamName;
  final String teamLogo;
  final String leagueName;
  final String leagueLogo;
  final String seasonName;

  /// Takımın ana ve ikinci rengi (girilmemişse armadan).
  final Color first;
  final Color second;

  /// `teams.jersey_style`: stripes | half | plain (null = düz).
  final String? jerseyStyle;
  final Map<String, List<PosterPlayer>> groups;

  /// Herkes forma numarasına göre (numarasızlar sonda, ada göre).
  List<PosterPlayer> get byNumber {
    final all = [for (final g in groups.values) ...g];
    int no(PosterPlayer p) => int.tryParse((p.number ?? '').trim()) ?? 9999;
    all.sort((a, b) {
      final c = no(a).compareTo(no(b));
      return c != 0 ? c : a.firstName.compareTo(b.firstName);
    });
    return all;
  }
}

/// Seçilen tasarımın afişi (hikâye boyutu 360×640; küçük önizlemede
/// sığacak kadar küçülür).
Widget buildSquadPoster(SquadPosterDesign d, SquadPosterInfo info) {
  final Widget poster = switch (d) {
    SquadPosterDesign.jerseys => _JerseyWallPoster(info: info),
    SquadPosterDesign.speed => _SpeedPoster(info: info),
    SquadPosterDesign.bulletin => _BulletinPoster(info: info),
    SquadPosterDesign.classic => SquadPoster(
      teamName: info.teamName,
      teamLogo: info.teamLogo,
      leagueName: info.leagueName,
      leagueLogo: info.leagueLogo,
      seasonName: info.seasonName,
      palette: _classicPalette(info),
      groups: info.groups,
    ),
  };
  if (d == SquadPosterDesign.classic) return poster;
  return FittedBox(
    fit: BoxFit.contain,
    child: SizedBox(width: 360, height: 640, child: ClipRect(child: poster)),
  );
}

// ---------------------------------------------------------------- renkler

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

bool _gray(Color c) => HSLColor.fromColor(c).saturation < 0.18;

/// Beyaz ya da sarı gibi açık renk.
bool _light(Color c) {
  final h = HSLColor.fromColor(c);
  return h.lightness > 0.72 ||
      (h.hue >= 40 && h.hue <= 75 && h.saturation > 0.5 && h.lightness > 0.4);
}

Color _setL(Color c, double l, [double sat = 1]) {
  final h = HSLColor.fromColor(c);
  return h
      .withLightness(l.clamp(0.0, 1.0))
      .withSaturation((h.saturation * sat).clamp(0.0, 1.0))
      .toColor();
}

const _kDarkInk = Color(0xFF0B1220);
const _kPaper = Color(0xFFF5F3EF);

Color _onOf(Color c) => _contrast(c, _kDarkInk) >= _contrast(c, Colors.white)
    ? _kDarkInk
    : Colors.white;

/// Takımın iki renginden afiş renkleri: koyu zemin her zaman okunur; açık
/// (beyaz / sarı) ya da gri ana renkte zemin ikinci renkten türetilir.
class _Pal {
  _Pal._(
    this.c1,
    this.c2,
    this.deep,
    this.deeper,
    this.mid,
    this.accent,
    this.onAccent,
    this.on1,
    this.ink,
  );

  final Color c1, c2, deep, deeper, mid, accent, onAccent, on1;

  /// Açık zeminde ([_kPaper]) en az 4.5:1 okunan takım rengi.
  final Color ink;

  factory _Pal.of(Color c1, Color c2) {
    var base = c1;
    if (_light(c1) || _gray(c1)) {
      base = !_light(c2) && !_gray(c2) ? c2 : const Color(0xFF1E293B);
    }
    final l0 = HSLColor.fromColor(base).lightness;
    final deep = _setL(base, math.min(l0, 0.17), 0.9);
    final deeper = _setL(base, 0.075, 0.7);
    final mid = _setL(base, math.min(l0 + 0.06, 0.3), 0.95);
    Color accent;
    if (!_gray(c1) && _contrast(c1, deep) >= 3) {
      accent = c1;
    } else if (!_gray(c1) && !_light(c1)) {
      accent = _setL(c1, 0.68);
    } else if (!_gray(c2) && _contrast(c2, deep) >= 3) {
      accent = c2;
    } else {
      accent = Colors.white;
    }
    Color? ink;
    for (final c in [c1, c2]) {
      if (!_gray(c) && _contrast(c, _kPaper) >= 4.5) {
        ink = c;
        break;
      }
    }
    if (ink == null) {
      var c = !_gray(c1) && !_light(c1) ? c1 : (!_gray(c2) ? c2 : c1);
      var h = HSLColor.fromColor(c);
      for (var i = 0; i < 60 && _contrast(c, _kPaper) < 4.5; i++) {
        h = h.withLightness(math.max(0, h.lightness - 0.02));
        c = h.toColor();
      }
      ink = c;
    }
    return _Pal._(
      c1,
      c2,
      deep,
      deeper,
      mid,
      accent,
      _onOf(accent),
      _onOf(c1),
      ink,
    );
  }
}

/// Klasik tasarım eski paletiyle (armadan gelen renk de geçerli).
TeamPalette _classicPalette(SquadPosterInfo info) =>
    TeamPalette.of(colorToHex(info.first), colorToHex(info.second));

TextStyle _cond({
  double size = 12,
  FontWeight weight = FontWeight.w700,
  Color color = Colors.white,
  double spacing = 0,
  bool italic = false,
  double? height,
  Paint? foreground,
}) => GoogleFonts.barlowCondensed(
  fontSize: size,
  fontWeight: weight,
  color: foreground == null ? color : null,
  letterSpacing: spacing,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  height: height,
  foreground: foreground,
);

/// Metin [maxW] içinde [maxLines] satıra sığıyor mu.
bool _fits(String text, TextStyle style, double maxW, int maxLines) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
  )..layout(maxWidth: maxW);
  final ok = !tp.didExceedMaxLines && tp.width <= maxW + 0.5;
  tp.dispose();
  return ok;
}

int _lineCount(String text, TextStyle style, double maxW) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: maxW);
  final n = tp.computeLineMetrics().length;
  tp.dispose();
  return math.max(1, n);
}

String _initials(PosterPlayer p) {
  String f(String s) => s.trim().isEmpty ? '' : s.trim().characters.first;
  return '${f(p.firstName)}${f(p.lastName)}'.trUpper;
}

String _num(PosterPlayer p) => (p.number ?? '').trim();

class _LeagueRow extends StatelessWidget {
  const _LeagueRow({
    required this.logo,
    required this.text,
    required this.color,
    this.size = 10.5,
  });

  final String logo;
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (logo.trim().isNotEmpty) ...[
        PosterLogo(url: logo, name: text, size: 14),
        const SizedBox(width: 5),
      ],
      Flexible(
        child: PosterText(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PosterLook.bodyOf(
            context,
            _cond(
              size: size,
              weight: FontWeight.w600,
              color: color,
              spacing: 1,
            ),
          ),
        ),
      ),
    ],
  );
}

class _CaptainDot extends StatelessWidget {
  const _CaptainDot({required this.bg, required this.fg, this.ring});

  final Color bg;
  final Color fg;

  /// Verilirse içi boş halka (Hız Çizgileri).
  final Color? ring;

  @override
  Widget build(BuildContext context) => Container(
    width: 15,
    height: 15,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: ring == null ? bg : null,
      shape: BoxShape.circle,
      border: ring == null ? null : Border.all(color: ring!, width: 1.5),
    ),
    child: PosterText(
      'K',
      style: PosterLook.bodyOf(
        context,
        _cond(size: 9.5, weight: FontWeight.w900, color: ring ?? fg, height: 1),
      ),
    ),
  );
}

// ------------------------------------------------------------ 1 · Forma

/// Basit forma: V yaka, kısa kol. Desen düz / çizgili / parçalı.
class _ShirtPainter extends CustomPainter {
  _ShirtPainter({
    required this.c1,
    required this.c2,
    required this.style,
    required this.trim,
  });

  final Color c1, c2, trim;
  final String style;

  Path _shirt(Size s) {
    Offset p(double x, double y) => Offset(s.width * x, s.height * y);
    return Path()
      ..moveTo(p(.33, 0).dx, 0)
      ..lineTo(p(.5, .11).dx, p(.5, .11).dy)
      ..lineTo(p(.67, 0).dx, 0)
      ..lineTo(p(1, .18).dx, p(1, .18).dy)
      ..lineTo(p(.9, .42).dx, p(.9, .42).dy)
      ..lineTo(p(.79, .35).dx, p(.79, .35).dy)
      ..lineTo(p(.79, 1).dx, p(.79, 1).dy)
      ..lineTo(p(.21, 1).dx, p(.21, 1).dy)
      ..lineTo(p(.21, .35).dx, p(.21, .35).dy)
      ..lineTo(p(.1, .42).dx, p(.1, .42).dy)
      ..lineTo(0, p(0, .18).dy)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shirt = _shirt(size);
    canvas.drawShadow(shirt, Colors.black, 3, false);
    canvas.save();
    canvas.clipPath(shirt);
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = c1);
    if (style == 'stripes') {
      final w = math.max(3.0, (size.width / 8).roundToDouble());
      final paint = Paint()..color = c2;
      for (var x = w; x < size.width; x += 2 * w) {
        canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), paint);
      }
    } else if (style == 'half') {
      canvas.drawRect(
        Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height),
        Paint()..color = c2,
      );
    }
    // Hafif hacim: üst açık, alt koyu.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x38FFFFFF), Color(0x00FFFFFF), Color(0x47000000)],
          stops: [0, .45, 1],
        ).createShader(rect),
    );
    // V yaka.
    final collar = Path()
      ..moveTo(size.width * .33, 0)
      ..lineTo(size.width * .5, size.height * .11)
      ..lineTo(size.width * .67, 0)
      ..lineTo(size.width * .61, 0)
      ..lineTo(size.width * .5, size.height * .06)
      ..lineTo(size.width * .39, 0)
      ..close();
    canvas.drawPath(collar, Paint()..color = trim);
    canvas.restore();
    canvas.drawPath(
      shirt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = Colors.white.withValues(alpha: .85),
    );
  }

  @override
  bool shouldRepaint(_ShirtPainter old) =>
      old.c1 != c1 || old.c2 != c2 || old.style != style || old.trim != trim;
}

class _JerseyWallPoster extends StatelessWidget {
  const _JerseyWallPoster({required this.info});

  final SquadPosterInfo info;

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final p = _Pal.of(info.first, info.second);
    final style = info.jerseyStyle ?? 'plain';
    final busy = style == 'stripes' || style == 'half';
    final numColor = busy
        ? Colors.white
        : (_contrast(p.c2, p.c1) >= 2.4 ? p.c2 : p.on1);
    final trim = _contrast(p.c2, p.c1) >= 1.3 ? p.c2 : p.on1;
    final name = info.teamName.trUpper;
    final titleSize =
        _fits(
          name,
          PosterLook.bodyOr(look, _cond(size: 28, weight: FontWeight.w900)),
          330,
          1,
        )
        ? 28.0
        : 24.0;
    final players = info.byNumber;
    final season = info.seasonName.trim().isEmpty
        ? 'TAKIM KADROSU'
        : '${info.seasonName.trUpper} KADROSU';

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.topCenter,
                radius: 1.35,
                colors: [p.mid, p.deep, p.deeper],
                stops: const [0, .52, 1],
              ),
            ),
          ),
        ),
        const Positioned.fill(child: CustomPaint(painter: _PinStripes())),
        Positioned(
          left: 40,
          right: 40,
          top: -110,
          height: 250,
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.accent.withValues(alpha: .22),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 24, 14, 14),
          child: Column(
            children: [
              PosterLogo(
                url: info.teamLogo,
                name: info.teamName,
                size: 62,
                badgeColor: p.c1,
                badgeTextColor: p.on1,
                shadow: true,
              ),
              const SizedBox(height: 8),
              PosterText(
                season,
                style: PosterLook.bodyOr(
                  look,
                  _cond(size: 11, color: p.accent, spacing: 3),
                ),
              ),
              const SizedBox(height: 3),
              PosterText(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: PosterLook.bodyOr(
                  look,
                  _cond(
                    size: titleSize,
                    weight: FontWeight.w900,
                    height: .95,
                    spacing: .3,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              _LeagueRow(
                logo: info.leagueLogo,
                text: info.leagueName.trUpper,
                color: Colors.white.withValues(alpha: .72),
              ),
              const SizedBox(height: 10),
              Container(
                width: 44,
                height: 3,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, cons) {
                    final n = math.max(1, players.length);
                    final cols = n > 30 ? 6 : 5;
                    final rows = (n / cols).ceil();
                    final cellW = ((cons.maxWidth - (cols - 1) * 6) / cols)
                        .floorToDouble();
                    final cellH = math.min(
                      80.0,
                      ((cons.maxHeight - (rows - 1) * 6) / rows)
                          .floorToDouble(),
                    );
                    final jh = (cellH - 26).clamp(18.0, 52.0);
                    final jw = math.min(cellW - 4, (jh * 1.08).roundToDouble());
                    final firstSize = cols > 5 ? 10.0 : 10.5;
                    return Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final pl in players)
                            SizedBox(
                              width: cellW,
                              height: cellH,
                              child: Column(
                                children: [
                                  SizedBox(
                                    width: jw,
                                    height: jh,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                                          child: CustomPaint(
                                            painter: _ShirtPainter(
                                              c1: p.c1,
                                              c2: p.c2,
                                              style: style,
                                              trim: trim,
                                            ),
                                          ),
                                        ),
                                        Positioned.fill(
                                          top: jh * .14,
                                          child: Center(
                                            child: PosterText(
                                              _num(pl).isEmpty
                                                  ? _initials(pl)
                                                  : _num(pl),
                                              maxLines: 1,
                                              style:
                                                  PosterLook.bodyOr(
                                                    look,
                                                    _cond(
                                                      size:
                                                          jh *
                                                          (_num(pl).isEmpty
                                                              ? .32
                                                              : (_num(
                                                                          pl,
                                                                        ).length >
                                                                        2
                                                                    ? .34
                                                                    : (_num(pl).length >
                                                                              1
                                                                          ? .42
                                                                          : .46))),
                                                      weight: FontWeight.w800,
                                                      color: numColor,
                                                      height: 1,
                                                    ),
                                                  ).copyWith(
                                                    shadows: busy
                                                        ? const [
                                                            Shadow(
                                                              color: Color(
                                                                0x99000000,
                                                              ),
                                                              offset: Offset(
                                                                0,
                                                                1,
                                                              ),
                                                            ),
                                                            Shadow(
                                                              color: Color(
                                                                0xA6000000,
                                                              ),
                                                              blurRadius: 4,
                                                            ),
                                                          ]
                                                        : const [
                                                            Shadow(
                                                              color: Color(
                                                                0x38000000,
                                                              ),
                                                              offset: Offset(
                                                                0,
                                                                1,
                                                              ),
                                                              blurRadius: 1,
                                                            ),
                                                          ],
                                                  ),
                                            ),
                                          ),
                                        ),
                                        if (pl.isCaptain)
                                          Positioned(
                                            right: -5,
                                            top: -3,
                                            child: _CaptainDot(
                                              bg: p.accent,
                                              fg: p.onAccent,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  PosterText(
                                    pl.firstName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PosterLook.bodyOr(
                                      look,
                                      _cond(
                                        size: firstSize,
                                        weight: FontWeight.w800,
                                        height: 1.05,
                                        spacing: .2,
                                      ),
                                    ),
                                  ),
                                  PosterText(
                                    pl.lastName.trUpper,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PosterLook.bodyOr(
                                      look,
                                      _cond(
                                        size: 9.5,
                                        weight: FontWeight.w500,
                                        color: Colors.white.withValues(
                                          alpha: .72,
                                        ),
                                        height: 1.15,
                                        spacing: .3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              const PosterAppMark(),
            ],
          ),
        ),
      ],
    );
  }
}

/// Soyunma odası havası: ince dikey çizgiler.
class _PinStripes extends CustomPainter {
  const _PinStripes();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.white.withValues(alpha: .035);
    for (var x = 0.0; x < size.width; x += 22) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_PinStripes old) => false;
}

// ---------------------------------------------------- mevkili iki sütun

/// Mevki grupları iki sütunda; satır yüksekliği kalan alana göre.
class _GroupedList extends StatelessWidget {
  const _GroupedList({
    required this.groups,
    required this.header,
    required this.row,
    required this.maxRow,
    required this.gap,
    this.headerH = 22,
  });

  final Map<String, List<PosterPlayer>> groups;
  final Widget Function(String title, int count) header;
  final Widget Function(PosterPlayer p, double rowH, double fs) row;
  final double maxRow;
  final double gap;
  final double headerH;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, cons) {
      final gs = [
        for (final e in groups.entries)
          if (e.value.isNotEmpty) e,
      ];
      final titled = gs.where((e) => e.key.isNotEmpty).length;
      final rows = math.max(
        1,
        gs.fold<int>(0, (s, e) => s + (e.value.length / 2).ceil()),
      );
      final rowH = math.min(
        maxRow,
        ((cons.maxHeight - titled * headerH - (gs.length - 1) * 6) / rows)
            .floorToDouble(),
      );
      final fs = (rowH * .5 + 1).roundToDouble().clamp(10.0, 14.0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var gi = 0; gi < gs.length; gi++) ...[
            if (gi > 0) const SizedBox(height: 6),
            if (gs[gi].key.isNotEmpty)
              SizedBox(
                height: headerH,
                child: header(gs[gi].key.trUpper, gs[gi].value.length),
              ),
            for (var i = 0; i < gs[gi].value.length; i += 2)
              SizedBox(
                height: rowH,
                child: Row(
                  children: [
                    Expanded(child: row(gs[gi].value[i], rowH, fs)),
                    SizedBox(width: gap),
                    Expanded(
                      child: i + 1 < gs[gi].value.length
                          ? row(gs[gi].value[i + 1], rowH, fs)
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}

/// Ad kalın, soyad ince (her zaman ad önce).
Widget _nameLine(
  PosterPlayer p, {
  required double size,
  required Color firstColor,
  required Color lastColor,
  bool italic = false,
}) => Text.rich(
  TextSpan(
    children: [
      TextSpan(
        text: p.firstName,
        style: TextStyle(fontWeight: FontWeight.w800, color: firstColor),
      ),
      TextSpan(text: p.lastName.isEmpty ? '' : ' ${p.lastName.trUpper}'),
    ],
  ),
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  style: _cond(
    size: size,
    weight: FontWeight.w500,
    color: lastColor,
    italic: italic,
    height: 1.1,
  ),
);

// ----------------------------------------------------- 2 · Hız Çizgileri

class _SpeedPoster extends StatelessWidget {
  const _SpeedPoster({required this.info});

  final SquadPosterInfo info;

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final p = _Pal.of(info.first, info.second);
    final other = p.accent == p.c1 ? p.c2 : p.c1;
    final bandC = _contrast(other, p.deep) >= 1.4
        ? other.withValues(alpha: .5)
        : p.accent.withValues(alpha: .3);
    const bandB = Color(0xEBFFFFFF);
    final name = info.teamName.trUpper;
    final big = PosterLook.bodyOr(
      look,
      _cond(size: 32, weight: FontWeight.w900, italic: true),
    );
    final titleSize = _fits(name, big, 206, 2) ? 32.0 : 26.0;
    final league = [
      info.leagueName.trUpper,
      info.seasonName.trim().replaceAll(RegExp(r'\s*Sezonu$'), ''),
    ].where((e) => e.isNotEmpty).join(' · ');
    const skew = -0.349; // -20°
    Widget band(double left, double width, Color color) => Positioned(
      top: 0,
      left: left,
      width: width,
      height: 260,
      child: Transform(
        alignment: Alignment.topLeft,
        transform: Matrix4.skewX(skew),
        child: ColoredBox(color: color),
      ),
    );
    Widget slant(Widget child, Color color, EdgeInsets pad) => Transform(
      alignment: Alignment.center,
      transform: Matrix4.skewX(-0.244),
      child: Container(
        color: color,
        padding: pad,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.skewX(0.244),
          child: child,
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: const Alignment(-.5, -1),
                end: const Alignment(.5, 1),
                colors: [p.mid, p.deep, p.deeper],
                stops: const [0, .4, 1],
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 180,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, .55, 1],
            ).createShader(r),
            child: ClipRect(
              child: Stack(
                children: [
                  band(322, 120, bandC),
                  band(268, 28, p.accent),
                  band(304, 8, bandB),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 2,
          child: PosterText(
            'KADRO',
            style: PosterLook.bodyOr(
              look,
              _cond(
                size: 104,
                weight: FontWeight.w900,
                italic: true,
                height: 1,
                spacing: -1,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.2
                  ..color = Colors.white.withValues(alpha: .10),
              ),
            ),
          ),
        ),
        Positioned(
          right: 18,
          top: 38,
          child: PosterLogo(
            url: info.teamLogo,
            name: info.teamName,
            size: 96,
            badgeColor: p.c1,
            badgeTextColor: p.on1,
            shadow: true,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 40, 18, 50),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 112),
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 210,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          slant(
                            PosterText(
                              'TAKIM KADROSU',
                              style: PosterLook.bodyOr(
                                look,
                                _cond(
                                  size: 11,
                                  weight: FontWeight.w800,
                                  color: p.onAccent,
                                  spacing: 2.5,
                                  height: 14 / 11,
                                ),
                              ),
                            ),
                            p.accent,
                            const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: 206,
                            child: PosterText(
                              name,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  PosterLook.bodyOr(
                                    look,
                                    _cond(
                                      size: titleSize,
                                      weight: FontWeight.w900,
                                      italic: true,
                                      height: .92,
                                    ),
                                  ).copyWith(
                                    shadows: const [
                                      Shadow(
                                        color: Color(0x59000000),
                                        offset: Offset(0, 2),
                                        blurRadius: 14,
                                      ),
                                    ],
                                  ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          _LeagueRow(
                            logo: info.leagueLogo,
                            text: league,
                            size: 10,
                            color: Colors.white.withValues(alpha: .75),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: _GroupedList(
                  groups: info.groups,
                  maxRow: 28,
                  gap: 12,
                  header: (title, count) => Row(
                    children: [
                      slant(
                        PosterText(
                          title,
                          style: PosterLook.bodyOr(
                            look,
                            _cond(
                              size: 10.5,
                              weight: FontWeight.w800,
                              color: p.deep,
                              spacing: 2,
                              height: 14 / 10.5,
                            ),
                          ),
                        ),
                        const Color(0xEBFFFFFF),
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          height: 1,
                          color: Colors.white.withValues(alpha: .2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PosterText(
                        '$count',
                        style: PosterLook.bodyOr(
                          look,
                          _cond(
                            size: 10.5,
                            color: Colors.white.withValues(alpha: .62),
                          ),
                        ),
                      ),
                    ],
                  ),
                  row: (pl, rowH, fs) {
                    final badgeH = math.min(21.0, rowH - 6);
                    return Row(
                      children: [
                        SizedBox(
                          width: 30,
                          height: badgeH,
                          child: slant(
                            Center(
                              child: PosterText(
                                _num(pl).isEmpty ? '–' : _num(pl),
                                maxLines: 1,
                                style: PosterLook.bodyOr(
                                  look,
                                  _cond(
                                    size: math.min(
                                      13.0,
                                      (badgeH * .68).roundToDouble(),
                                    ),
                                    weight: FontWeight.w800,
                                    color: p.onAccent,
                                    height: 1,
                                  ),
                                ),
                              ),
                            ),
                            p.accent,
                            EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _nameLine(
                            pl,
                            size: fs,
                            italic: true,
                            firstColor: Colors.white,
                            lastColor: Colors.white.withValues(alpha: .8),
                          ),
                        ),
                        if (pl.isCaptain) ...[
                          const SizedBox(width: 6),
                          _CaptainDot(
                            bg: p.accent,
                            fg: p.onAccent,
                            ring: p.accent,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 20,
          bottom: 19,
          child: Row(
            children: [
              for (final b in [(18.0, p.accent), (6.0, bandB), (30.0, bandC)])
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.skewX(skew),
                    child: Container(width: b.$1, height: 13, color: b.$2),
                  ),
                ),
            ],
          ),
        ),
        const Positioned(right: 18, bottom: 15, child: PosterAppMark()),
      ],
    );
  }
}

// ---------------------------------------------------- 3 · Kulüp Bülteni

/// Alt kenarı eğik blok (sol alt köşe aşağıda).
class _SlantClipper extends CustomClipper<Path> {
  const _SlantClipper();

  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height * .8)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(_SlantClipper old) => false;
}

class _BulletinPoster extends StatelessWidget {
  const _BulletinPoster({required this.info});

  final SquadPosterInfo info;

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final p = _Pal.of(info.first, info.second);
    final name = info.teamName.trUpper;
    final titleStyle28 = PosterLook.bodyOr(
      look,
      _cond(size: 28, weight: FontWeight.w900, height: .95),
    );
    const titleW = 360.0 - 44 - 86 - 14;
    final titleSize = _fits(name, titleStyle28, titleW, 2) ? 28.0 : 24.0;
    final titleStyle = titleStyle28.copyWith(fontSize: titleSize);
    final titleH =
        17 + _lineCount(name, titleStyle, titleW).clamp(1, 3) * titleSize * .95;
    final blockH = (56 + math.max(86.0, titleH) + 44).roundToDouble();
    final listTop = blockH + 14;
    final onBlock = p.on1;
    final onBlockSoft = onBlock == Colors.white
        ? Colors.white.withValues(alpha: .8)
        : _kDarkInk.withValues(alpha: .72);
    final c2Visible = _contrast(p.c2, p.c1) >= 1.5 ? p.c2 : p.ink;
    final stripe = _contrast(p.c2, _kPaper) >= 1.4
        ? p.c2
        : p.c1.withValues(alpha: .35);
    final bar = _light(p.c1) ? c2Visible : p.c1;
    final skew = -math.atan(blockH * .2 / 360);

    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: _kPaper)),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: blockH,
          child: ClipPath(
            clipper: const _SlantClipper(),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.c1,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(const Color(0x24FFFFFF), p.c1),
                    p.c1,
                  ],
                  stops: const [0, .45],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: blockH + 3,
          height: 7,
          child: Transform(
            alignment: Alignment.topLeft,
            transform: Matrix4.skewY(skew),
            child: ColoredBox(color: stripe),
          ),
        ),
        Positioned(
          left: 22,
          right: 22,
          top: 20,
          child: Row(
            children: [
              if (info.leagueLogo.trim().isNotEmpty) ...[
                PosterLogo(
                  url: info.leagueLogo,
                  name: info.leagueName,
                  size: 18,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: PosterText(
                  info.leagueName.trUpper,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PosterLook.bodyOr(
                    look,
                    _cond(size: 10.5, color: onBlockSoft, spacing: 1.5),
                  ),
                ),
              ),
              if (info.seasonName.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: onBlock == Colors.white
                        ? Colors.white.withValues(alpha: .16)
                        : _kDarkInk.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: PosterText(
                    info.seasonName.trUpper,
                    style: PosterLook.bodyOr(
                      look,
                      _cond(
                        size: 10.5,
                        weight: FontWeight.w800,
                        color: onBlock,
                        spacing: 1.5,
                        height: 14 / 10.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          left: 22,
          right: 22,
          top: 56,
          child: Row(
            children: [
              Container(
                width: 86,
                height: 86,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x38000000),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: PosterLogo(
                  url: info.teamLogo,
                  name: info.teamName,
                  size: 70,
                  badgeColor: p.c1,
                  badgeTextColor: p.on1,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PosterText(
                      'TAKIM KADROSU',
                      style: PosterLook.bodyOr(
                        look,
                        _cond(
                          size: 11,
                          weight: FontWeight.w800,
                          color: onBlockSoft,
                          spacing: 3.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    PosterText(
                      name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle.copyWith(color: onBlock),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 22,
          right: 22,
          top: listTop,
          bottom: 62,
          child: _GroupedList(
            groups: info.groups,
            maxRow: 27,
            gap: 16,
            headerH: 20,
            header: (title, count) => Row(
              children: [
                Container(
                  width: 14,
                  height: 4,
                  decoration: BoxDecoration(
                    color: bar,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 7),
                PosterText(
                  title,
                  style: PosterLook.bodyOr(
                    look,
                    _cond(
                      size: 11,
                      weight: FontWeight.w800,
                      color: p.ink,
                      spacing: 2.5,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Container(height: 1, color: const Color(0xFFDCD8CF)),
                ),
                const SizedBox(width: 7),
                PosterText(
                  '$count',
                  style: PosterLook.bodyOr(
                    look,
                    _cond(size: 10.5, color: const Color(0xFF64748B)),
                  ),
                ),
              ],
            ),
            row: (pl, rowH, fs) => Container(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFE2DED5))),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: PosterText(
                      _num(pl).isEmpty ? '–' : _num(pl),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      style: PosterLook.bodyOr(
                        look,
                        _cond(
                          size: math.min(16, fs + 2),
                          weight: FontWeight.w900,
                          color: p.ink,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _nameLine(
                      pl,
                      size: fs,
                      firstColor: const Color(0xFF0F172A),
                      lastColor: const Color(0xFF334155),
                    ),
                  ),
                  if (pl.isCaptain) ...[
                    const SizedBox(width: 6),
                    Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.ink,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: PosterText(
                        'K',
                        style: PosterLook.bodyOr(
                          look,
                          _cond(size: 9.5, weight: FontWeight.w900, height: 1),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 30,
          child: PosterAppMark(color: Color(0xFF334155)),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 16,
          child: Column(
            children: [
              Container(height: 5, color: c2Visible),
              Expanded(child: ColoredBox(color: p.c1)),
            ],
          ),
        ),
      ],
    );
  }
}
