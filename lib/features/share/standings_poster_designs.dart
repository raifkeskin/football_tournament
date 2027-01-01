import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/poster_consent.dart';
import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import '../../core/utils/team_name.dart';
import '../../core/widgets/app_logo.dart';
import '../sponsors/sponsor.dart';
import '../team/utils/standings.dart';
import 'fixture_poster.dart';
import 'king_poster.dart' show KingPosterData, KingRow;
import 'match_result_poster.dart' show PosterScorer, posterScorerTail;
import 'poster_background.dart';
import 'poster_design_prefs.dart';
import 'poster_look.dart';
import 'poster_pitch_text.dart';
import 'poster_round.dart';
import 'poster_share.dart';

part 'fixture_poster_designs.dart';
part 'match_photo_posters.dart';
part 'playoff_poster.dart';
part 'template_more.dart';
part 'template_posters.dart';
part 'template_styled.dart';
part 'template_styled_more.dart';
part 'week_card.dart';

/// Puan durumu afişinin tasarımı. [classic] bugünkü afiş
/// ([StandingsPoster]); [cross] ve [pill] sponsorlu yeni tasarımlar.
enum StandingsDesign {
  /// Turnuvanın seçtiği afiş tasarımı (yalnız fikstür / sonuç afişinde).
  template('Turnuva'),
  classic('Klasik'),
  cross('Çapraz'),
  pill('Hap');

  const StandingsDesign(this.label);

  final String label;

  static StandingsDesign parse(String? v) =>
      values.firstWhere((e) => e.name == v, orElse: () => classic);
}

/// Yeni puan durumu afişlerinin verisi.
class StandingsPosterData {
  const StandingsPosterData({
    required this.leagueName,
    required this.leagueLogo,
    required this.subtitle,
    required this.rows,
    this.primary,
    this.secondary,
    this.sponsors = const [],
  });

  final String leagueName;
  final String leagueLogo;

  /// "2026 SEZONU · 4. HAFTA" (büyük harfe afiş çevirir).
  final String subtitle;
  final List<StandingEntry> rows;

  /// Turnuvanın renkleri (`leagues.theme_primary / theme_secondary`);
  /// Çapraz tasarımın renkleri bunlardan türetilir.
  final Color? primary;
  final Color? secondary;

  /// Afişte gösterilecek sponsorlar (ana önce; [Sponsor.compare]).
  final List<Sponsor> sponsors;
}

TextStyle _rubik(double size, Color color, FontWeight w, {double ls = 0}) =>
    GoogleFonts.rubik(
      fontSize: size,
      color: color,
      fontWeight: w,
      letterSpacing: ls,
      height: 1,
    );

/// Skor kutusundaki yazı; [tag] varsa (HÜKMEN / YARIDA KALDI) altında
/// küçük harflerle aynı renkte. Kutuya sığmazsa üstteki FittedBox küçültür.
Widget _scoreWithTag(Widget score, String? tag, TextStyle style) {
  if (tag == null || tag.isEmpty) return score;
  final size = style.fontSize ?? 14;
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      score,
      SizedBox(height: size * 0.14),
      Text(
        tag,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
        style: style.copyWith(
          fontSize: size * 0.42,
          letterSpacing: size * 0.05,
          height: 1,
        ),
      ),
    ],
  );
}

TextStyle _cond(
  double size,
  Color color, {
  FontWeight w = FontWeight.w800,
  bool italic = false,
  double ls = 0,
  double height = 1,
}) => GoogleFonts.barlowCondensed(
  fontSize: size,
  color: color,
  fontWeight: w,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  letterSpacing: ls,
  height: height,
);

/// Yeni tasarımların kullandığı yazı tiplerini indirmeye başlatır; afiş
/// penceresi açılırken bekler ([GoogleFonts.pendingFonts]) ki PNG'de eksik
/// yazı tipi kalmasın.
void warmStandingsPosterFonts() {
  GoogleFonts.orbitron(fontWeight: FontWeight.w900);
  GoogleFonts.orbitron(fontWeight: FontWeight.w700);
  for (final w in const [
    FontWeight.w500,
    FontWeight.w600,
    FontWeight.w700,
    FontWeight.w800,
  ]) {
    GoogleFonts.rubik(fontWeight: w);
  }
  GoogleFonts.bowlbyOneSc();
  GoogleFonts.russoOne();
  GoogleFonts.barlowCondensed(
    fontWeight: FontWeight.w800,
    fontStyle: FontStyle.italic,
  );
  GoogleFonts.barlowCondensed(fontWeight: FontWeight.w700);
}

// ---------------------------------------------------------------------------
// Ortak parçalar
// ---------------------------------------------------------------------------

/// Lig Masası imzası (afişin üstünde): uygulama logosu + LİG MASASI.
class _AppMark extends StatelessWidget {
  const _AppMark({required this.size, required this.fontSize});

  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    // Alt Lig Masası bandı olan afişte imza tekrar edilmez.
    if (context.dependOnInheritedWidgetOfExactType<_NoAppMark>() != null) {
      return const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppLogo(size: size),
        const SizedBox(width: 7),
        Text(
          'LİG MASASI',
          style: _cond(
            fontSize,
            Colors.white.withValues(alpha: 0.9),
            italic: true,
            ls: 2,
          ),
        ),
      ],
    );
  }
}

/// Turnuva adı iki satır (ilk kelime üstte, kalanı altta), ortalı.
String _twoLines(String name) {
  final w = name.trim().trUpper.split(RegExp(r'\s+'));
  if (w.length < 2) return w.join(' ');
  return '${w.first}\n${w.skip(1).join(' ')}';
}

/// Sponsor: logo ve altında adı. Logo kendi oranında, [height] yüksekliğinde.
class _SponsorItem extends StatelessWidget {
  const _SponsorItem({
    required this.sponsor,
    required this.height,
    required this.nameSize,
    required this.nameColor,
    required this.nameMaxWidth,
  });

  final Sponsor sponsor;
  final double height;
  final double nameSize;
  final Color nameColor;
  final double nameMaxWidth;

  @override
  Widget build(BuildContext context) {
    final aspect = (sponsor.logoAspect ?? 0) > 0 ? sponsor.logoAspect! : 1.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: height,
          width: height * aspect,
          child: sponsor.logoUrl.trim().isEmpty
              ? null
              : Image.network(
                  sponsor.logoUrl,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
        ),
        SizedBox(height: nameSize * 0.3),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: nameMaxWidth),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sponsor.name.trUpper,
              maxLines: 1,
              style: _cond(nameSize, nameColor, w: FontWeight.w700, ls: 0.4),
            ),
          ),
        ),
      ],
    );
  }
}

/// Sponsor bloğu ölçüleri: ana sponsorlar üst satırda büyük, diğerleri alt
/// satırda küçük. Tek tür varsa tek satır.
class _SponsorMetrics {
  _SponsorMetrics(PosterStyle st, List<Sponsor> list, {required bool pill})
    : main = list.where((s) => s.isMain).toList(),
      sub = list.where((s) => !s.isMain).toList(),
      nameSize = st.pick(10, 8),
      soloNameSize = st.pick(16, 12.5),
      headSize = st.pick(10, 8.5),
      headGap = st.pick(6, 4),
      pad = st.pick(6, 5),
      rowGap = st.pick(5, 4),
      _two = pill
          ? (st.pick(34, 24), st.pick(21, 16))
          : (st.pick(36, 26), st.pick(23, 17)),
      _one = (st.pick(34, 24), st.pick(25, 18));

  final List<Sponsor> main;
  final List<Sponsor> sub;
  final double nameSize;

  /// Satırda tek sponsor varsa logonun yanındaki adın puntosu.
  final double soloNameSize;

  /// "SPONSORLAR" başlığı ve altındaki boşluk.
  final double headSize;
  final double headGap;
  final double pad;
  final double rowGap;
  final (double, double) _two;
  final (double, double) _one;

  bool get isEmpty => main.isEmpty && sub.isEmpty;
  bool get twoRows => main.isNotEmpty && sub.isNotEmpty;

  /// İki satırda ana / diğer; tek türse hepsi tek satırda.
  List<List<Sponsor>> get rows => twoRows
      ? [main, sub]
      : [
          [...main, ...sub],
        ];

  double heightOf(int row) {
    if (!twoRows) {
      final list = rows.first;
      final h = list.any((s) => s.isMain) ? _one.$1 : _one.$2;
      return list.length == 1 ? h * 1.2 : h;
    }
    return row == 0 ? _two.$1 : _two.$2;
  }

  double _rowH(int row) {
    final list = rows[row];
    final h = heightOf(row);
    return list.length == 1 ? h : h + nameSize * 1.3;
  }

  String get title {
    final all = [...main, ...sub];
    if (all.length > 1) return 'SPONSORLAR';
    return all.first.isMain ? 'ANA SPONSOR' : 'SPONSOR';
  }

  double get _head => headSize + headGap;

  /// Başlık + bant (Çapraz) yüksekliği.
  double get bandHeight {
    if (isEmpty) return 0;
    if (!twoRows) return _head + pad * 2 + _rowH(0);
    return _head + pad * 2 + _rowH(0) + rowGap * 2 + 1 + _rowH(1);
  }
}

/// İnce sponsor başlığı: aralıklı harfler, iki yanında silikleşen çizgi.
class _SponsorTitle extends StatelessWidget {
  const _SponsorTitle({required this.m, required this.line});

  final _SponsorMetrics m;
  final Color line;

  @override
  Widget build(BuildContext context) {
    Widget rule(bool left) => Container(
      width: 56,
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: left
              ? [line.withValues(alpha: 0), line]
              : [line, line.withValues(alpha: 0)],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: m.headGap),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          rule(true),
          const SizedBox(width: 9),
          Text(
            m.title,
            style: _cond(
              m.headSize,
              Colors.white.withValues(alpha: 0.82),
              w: FontWeight.w600,
              ls: 3.2,
            ),
          ),
          const SizedBox(width: 9),
          rule(false),
        ],
      ),
    );
  }
}

/// Satırda tek sponsor: logo büyük, adı yanında.
class _SoloSponsor extends StatelessWidget {
  const _SoloSponsor({
    required this.sponsor,
    required this.height,
    required this.nameSize,
    required this.color,
  });

  final Sponsor sponsor;
  final double height;
  final double nameSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final aspect = (sponsor.logoAspect ?? 0) > 0 ? sponsor.logoAspect! : 1.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: height,
          width: height * aspect,
          child: sponsor.logoUrl.trim().isEmpty
              ? null
              : Image.network(
                  sponsor.logoUrl,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
        ),
        SizedBox(width: nameSize * 0.65),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: nameSize * 10.5),
          child: Text(
            sponsor.name.trUpper,
            maxLines: 2,
            style: _cond(nameSize, color, ls: 0.6, height: 1.05),
          ),
        ),
      ],
    );
  }
}

Widget _sponsorRow(_SponsorMetrics m, int row, Color ink, double gap) {
  final list = m.rows[row];
  final h = m.heightOf(row);
  if (list.length == 1) {
    return _SoloSponsor(
      sponsor: list.first,
      height: h,
      nameSize: m.soloNameSize,
      color: ink,
    );
  }
  return Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (var i = 0; i < list.length; i++) ...[
        if (i > 0) SizedBox(width: gap),
        _SponsorItem(
          sponsor: list[i],
          height: h,
          nameSize: m.nameSize,
          nameColor: ink,
          nameMaxWidth: list[i].isMain ? 120 : 76,
        ),
      ],
    ],
  );
}

// ---------------------------------------------------------------------------
// Tablo
// ---------------------------------------------------------------------------

/// Tablo ölçüleri. Takımlar sığmazsa genişlik ve sütunlar aynı kalır, her
/// satır alçalır (yazı ve logo satıra göre küçülür).
class _TableSpec {
  const _TableSpec({
    required this.headH,
    required this.rowH,
    required this.gap,
    required this.fontSize,
    required this.headSize,
    required this.logo,
    required this.rank,
    required this.end,
  });

  final double headH;
  final double rowH;
  final double gap;
  final double fontSize;
  final double headSize;
  final double logo;
  final double rank;
  final double end;

  double heightFor(int n) => headH + n * (rowH + gap);

  _TableSpec fitTo(double maxH, int n) {
    if (n == 0 || heightFor(n) <= maxH) return this;
    final slot = (maxH - headH - 1) / n;
    final g = (slot * 0.14).roundToDouble().clamp(1.0, gap);
    final h = math.max(10.0, (slot - g).floorToDouble());
    return _TableSpec(
      headH: headH,
      rowH: h,
      gap: g,
      fontSize: math.min(fontSize, math.max(8, h * 0.5)),
      headSize: headSize,
      logo: math.min(logo, h - 4),
      rank: rank,
      end: end,
    );
  }
}

const _kStat = 22.0;
const _kAv = 30.0;

/// Takım adları aynı punto ve kalınlıkta: en uzun adın sığdığı punto
/// hepsine uygulanır (ad kesilmez, puan sütununa binmez).
double _uniformNameSize(List<String> names, TextStyle style, double maxWidth) {
  var widest = 0.0;
  for (final n in names) {
    final tp = TextPainter(
      text: TextSpan(text: n, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    widest = math.max(widest, tp.width);
  }
  final base = style.fontSize ?? 12;
  if (widest <= maxWidth || widest == 0) return base;
  return math.max(7, base * maxWidth / widest);
}

String _av(int v) => v > 0 ? '+$v' : '$v';

// ---------------------------------------------------------------------------
// Çapraz (A)
// ---------------------------------------------------------------------------

/// Çapraz tasarımın renkleri. Orijinal kırmızının açıklık basamakları
/// korunur; ton ve doygunluk turnuvanın ana renginden alınır.
class _CrossPalette {
  const _CrossPalette({
    required this.g1,
    required this.g2,
    required this.g3,
    required this.g4,
    required this.s1,
    required this.s2,
    required this.s3,
    required this.s4,
    required this.head,
    required this.sub,
    required this.lead,
    required this.ink,
  });

  final Color g1, g2, g3, g4, s1, s2, s3, s4, head, sub, lead, ink;

  /// Turnuvanın rengi yoksa örneğin orijinal kırmızısı.
  static const original = _CrossPalette(
    g1: Color(0xFFD8261F),
    g2: Color(0xFFA3141A),
    g3: Color(0xFF5B0A10),
    g4: Color(0xFF240406),
    s1: Color(0xFFF05450),
    s2: Color(0xFFE3262A),
    s3: Color(0xFF6B0910),
    s4: Color(0xFF4A060B),
    head: Color(0xFF5C0710),
    sub: Color(0xFFFF8D86),
    lead: Color(0xFFF6C928),
    ink: Color(0xFF3D0B3A),
  );

  factory _CrossPalette.of(Color? primary, Color? secondary) {
    if (primary == null) return original;
    final p = HSLColor.fromColor(primary);
    final h = p.hue;
    final s0 = p.saturation;
    // Gri (doygunluğu düşük) renk gri kalır; diğerleri canlandırılır.
    final s = s0 < 0.15 ? s0 : (s0 + 0.2).clamp(0.55, 0.85);
    Color c(double l, [double? sat]) =>
        HSLColor.fromAHSL(1, h, sat ?? s, l).toColor();
    final sec = secondary == null ? null : HSLColor.fromColor(secondary);
    final secL = sec?.lightness ?? 0;
    return _CrossPalette(
      g1: c(0.46),
      g2: c(0.34),
      g3: c(0.19),
      g4: c(0.08),
      s1: c(0.60),
      s2: c(0.50),
      s3: c(0.22),
      s4: c(0.15),
      head: c(0.18),
      // İkinci renk koyuysa ana rengin açık tonu.
      sub: secondary != null && secL > 0.55
          ? secondary
          : c(0.78, math.min(1.0, s + 0.15)),
      // Beyaz kartta beyaz çizgi görünmez: ana rengin açık tonu.
      lead: secondary != null && secL <= 0.92 ? secondary : c(0.60),
      ink: c(0.16, math.min(s, 0.6)),
    );
  }
}

// Çapraz çerçevesi (puan durumu ve fikstür afişi ortak): üst bant daraltma
// basamakları [hikâye, gönderi] × seviye.
class _X {
  static const padTop = [
    [30.0, 20.0],
    [20.0, 13.0],
    [12.0, 8.0],
  ];
  static const padBottom = [
    [18.0, 12.0],
    [14.0, 10.0],
    [10.0, 8.0],
  ];
  static const markGap = [
    [14.0, 9.0],
    [9.0, 6.0],
    [6.0, 4.0],
  ];
  static const title = [
    [38.0, 30.0],
    [31.0, 25.0],
    [25.0, 20.0],
  ];
  static const subSize = [
    [14.0, 11.0],
    [12.0, 10.0],
    [11.0, 9.0],
  ];
  static const subGap = [
    [10.0, 7.0],
    [6.0, 5.0],
    [4.0, 3.0],
  ];
  static const logo = [
    [84.0, 58.0],
    [66.0, 46.0],
    [52.0, 38.0],
  ];
  static const logoCol = [
    [96.0, 82.0],
    [86.0, 74.0],
    [78.0, 68.0],
  ];
  static const nameSize = [
    [12.0, 10.0],
    [11.0, 9.0],
    [10.0, 8.5],
  ];
  static const tableGap = [
    [16.0, 10.0],
    [10.0, 7.0],
    [7.0, 5.0],
  ];
  static const footGap = [
    [14.0, 9.0],
    [10.0, 7.0],
    [8.0, 6.0],
  ];
}

double _xl(PosterStyle st, List<List<double>> v, int lv) =>
    st.pick(v[lv][0], v[lv][1]);

double _crossHeaderH(PosterStyle st, int lv, {double titleScale = 1}) {
  final left =
      _xl(st, _X.title, lv) * titleScale * 2 * 0.98 +
      _xl(st, _X.subGap, lv) +
      _xl(st, _X.subSize, lv);
  final right =
      _xl(st, _X.logo, lv) + (lv == 0 ? 4 : 2) + _xl(st, _X.nameSize, lv) * 2.1;
  return math.max(left, right);
}

/// İçeriğin (tablo / maçlar) normal ölçüde sığdığı en düşük daraltma
/// seviyesi (en çok 2). [need]: o seviyede içeriğin istediği yükseklik.
int _crossLevel(
  PosterStyle st,
  _SponsorMetrics sp,
  double Function(int lv) need, {
  double titleScale = 1,
}) {
  for (var lv = 0; lv < 2; lv++) {
    final used =
        _xl(st, _X.padTop, lv) +
        st.pick(24, 18) +
        _xl(st, _X.markGap, lv) +
        _crossHeaderH(st, lv, titleScale: titleScale) +
        _xl(st, _X.tableGap, lv) +
        (sp.isEmpty ? 0 : _xl(st, _X.footGap, lv) + sp.bandHeight) +
        _xl(st, _X.padBottom, lv);
    if (used + need(lv) <= st.format.size.height) return lv;
  }
  return 2;
}

/// Çapraz zemin: turnuva renginden çapraz şeritler; üstte Lig Masası,
/// başlık + arma, ortada [body], altta sponsorlar.
Widget _crossShell({
  required PosterStyle st,
  required _CrossPalette pal,
  required int lv,
  required Widget header,
  required Widget Function(BoxConstraints box) body,
  required _SponsorMetrics sp,
}) {
  final size = st.format.size;
  Widget stripe({
    double? top,
    double? left,
    double? bottom,
    double? right,
    required double w,
    required double h,
    required Color color,
  }) => Positioned(
    top: top == null ? null : size.height * top,
    left: left == null ? null : size.width * left,
    bottom: bottom == null ? null : size.height * bottom,
    right: right == null ? null : size.width * right,
    width: size.width * w,
    height: size.height * h,
    child: Transform.rotate(
      angle: math.pi / 4,
      child: ColoredBox(color: color),
    ),
  );

  return ClipRect(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-0.85, -1),
          end: const Alignment(0.85, 1),
          colors: [pal.g1, pal.g2, pal.g3, pal.g4],
          stops: const [0, 0.42, 0.78, 1],
        ),
      ),
      child: Stack(
        children: [
          stripe(top: -0.14, right: -0.34, w: 0.92, h: 0.13, color: pal.s1),
          stripe(top: 0.02, right: -0.46, w: 0.92, h: 0.07, color: pal.s2),
          stripe(top: 0.10, right: -0.12, w: 0.60, h: 0.09, color: pal.s3),
          stripe(bottom: -0.06, left: -0.40, w: 0.88, h: 0.12, color: pal.s1),
          stripe(bottom: 0.12, left: -0.30, w: 0.70, h: 0.06, color: pal.s2),
          stripe(bottom: 0.04, left: -0.56, w: 0.88, h: 0.08, color: pal.s4),
          Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              _xl(st, _X.padTop, lv),
              14,
              _xl(st, _X.padBottom, lv),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _AppMark(
                    size: st.pick(24, 18),
                    fontSize: st.pick(13, 11),
                  ),
                ),
                SizedBox(height: _xl(st, _X.markGap, lv)),
                header,
                SizedBox(height: _xl(st, _X.tableGap, lv)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) =>
                        Align(alignment: Alignment.center, child: body(box)),
                  ),
                ),
                if (!sp.isEmpty) ...[
                  SizedBox(height: _xl(st, _X.footGap, lv)),
                  Center(
                    child: _CrossSponsors(m: sp, ink: pal.ink),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Çapraz başlık: solda büyük başlık + alt başlık, sağda arma + turnuva adı.
Widget _crossHeader(
  PosterStyle st,
  _CrossPalette pal,
  int lv, {
  required String title,
  required TextStyle titleStyle,
  required String subtitle,
  required String leagueLogo,
  required String leagueName,
  double titleScale = 1,
  bool logoLift = false,
}) {
  final logo = _xl(st, _X.logo, lv);
  // Arma sütunu Lig Masası satırına kadar yukarı ve köşeye kayar (yalnız
  // çizimde; yerleşim değişmez).
  final lift = logoLift ? st.pick(24, 18) + _xl(st, _X.markGap, lv) : 0.0;
  return SizedBox(
    height: _crossHeaderH(st, lv, titleScale: titleScale),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: titleStyle.copyWith(
                  fontSize: _xl(st, _X.title, lv) * titleScale,
                ),
              ),
              SizedBox(height: _xl(st, _X.subGap, lv)),
              PosterSubtitleLines(
                subtitle: subtitle,
                align: CrossAxisAlignment.start,
                line: (t) => FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    t.trUpper,
                    maxLines: 1,
                    style: _rubik(
                      _xl(st, _X.subSize, lv),
                      pal.sub,
                      FontWeight.w800,
                      ls: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Transform.translate(
          offset: Offset(logoLift ? 6 : 0, -lift),
          child: SizedBox(
            width: _xl(st, _X.logoCol, lv),
            // Lig adı alana 1-2 px taşarsa (yazı tipi ölçüsü) biraz küçülür.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: _xl(st, _X.logoCol, lv),
                child: Column(
                  children: [
                    PosterLogo(url: leagueLogo, name: leagueName, size: logo),
                    SizedBox(height: lv == 0 ? 4 : 2),
                    Text(
                      _twoLines(leagueName),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: _cond(
                        _xl(st, _X.nameSize, lv),
                        Colors.white,
                        italic: true,
                        ls: 0.4,
                        height: 1.05,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Yeni puan durumu afişi: turnuva renginden çapraz şeritler, beyaz kart
/// satırlar, en altta ana / diğer sponsorlar. Takım sayısı artınca önce
/// üst bant daralır (en çok 2 basamak), yetmezse satırlar alçalır.
class StandingsCrossPoster extends StatelessWidget {
  const StandingsCrossPoster({super.key, required this.data});

  final StandingsPosterData data;

  _TableSpec _spec(PosterStyle st, int lv) => _TableSpec(
    headH: st.pick(28, 20),
    rowH: st.pick(36, 24),
    gap: [st.pick(7, 4), st.pick(5, 3), st.pick(4, 2)][lv],
    fontSize: st.pick(12.5, 10),
    headSize: st.pick(10, 8),
    logo: st.pick(20, 15),
    rank: 24,
    end: 30,
  );

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final pal = _CrossPalette.of(data.primary, data.secondary);
    final sp = _SponsorMetrics(st, data.sponsors, pill: false);
    final lv = _crossLevel(
      st,
      sp,
      (lv) => _spec(st, lv).heightFor(data.rows.length),
    );
    return _crossShell(
      st: st,
      pal: pal,
      lv: lv,
      sp: sp,
      header: _crossHeader(
        st,
        pal,
        lv,
        title: 'PUAN\nDURUMU',
        titleStyle: GoogleFonts.orbitron(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          letterSpacing: 2,
          height: 0.98,
        ),
        subtitle: data.subtitle,
        leagueLogo: data.leagueLogo,
        leagueName: data.leagueName,
      ),
      body: (box) => _CrossTable(
        rows: data.rows,
        spec: _spec(st, lv).fitTo(box.maxHeight, data.rows.length),
        pal: pal,
        width: box.maxWidth,
      ),
    );
  }
}

class _CrossTable extends StatelessWidget {
  const _CrossTable({
    required this.rows,
    required this.spec,
    required this.pal,
    required this.width,
  });

  final List<StandingEntry> rows;
  final _TableSpec spec;
  final _CrossPalette pal;
  final double width;

  static const _bar = 5.0;

  @override
  Widget build(BuildContext context) {
    final s = spec;
    // Satır: [çizgi 5][sıra][3][logo][5][ad ... 6][O G B M][AV][P][6]
    final nameMax =
        width -
        _bar -
        s.rank -
        3 -
        s.logo -
        5 -
        6 -
        _kStat * 4 -
        _kAv -
        s.end -
        6;
    final names = [for (final r in rows) posterTeamName(r.name).trUpper];
    final nameSize = _uniformNameSize(
      names,
      _rubik(s.fontSize, pal.ink, FontWeight.w600),
      nameMax,
    );
    final head = GoogleFonts.orbitron(
      fontSize: s.headSize,
      color: Colors.white,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      height: 1,
    );
    Widget cell(String t, double w, TextStyle style) => SizedBox(
      width: w,
      child: Text(t, textAlign: TextAlign.center, maxLines: 1, style: style),
    );

    final children = <Widget>[
      Container(
        height: s.headH,
        decoration: BoxDecoration(
          color: pal.head,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const SizedBox(width: _bar),
            cell('#', s.rank, head),
            SizedBox(width: 3 + s.logo + 5),
            Expanded(child: Text('TAKIM', style: head)),
            for (final h in const ['O', 'G', 'B', 'M']) cell(h, _kStat, head),
            cell('AV', _kAv, head),
            cell('P', s.end, head),
            const SizedBox(width: 6),
          ],
        ),
      ),
    ];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final num = _rubik(s.fontSize, pal.ink, FontWeight.w500);
      final bold = _rubik(s.fontSize, pal.ink, FontWeight.w800);
      children.add(
        Container(
          height: s.rowH,
          margin: EdgeInsets.only(top: s.gap),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(7),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              // Lider satırında turnuvanın ikinci renginde çizgi.
              Container(
                width: _bar,
                color: i == 0 && r.played > 0 ? pal.lead : Colors.white,
              ),
              cell('${i + 1}', s.rank, bold),
              const SizedBox(width: 3),
              PosterLogo(url: r.logo, name: r.name, size: s.logo),
              const SizedBox(width: 5),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      names[i],
                      maxLines: 1,
                      style: _rubik(nameSize, pal.ink, FontWeight.w600),
                    ),
                  ),
                ),
              ),
              cell('${r.played}', _kStat, num),
              cell('${r.won}', _kStat, num),
              cell('${r.drawn}', _kStat, num),
              cell('${r.lost}', _kStat, num),
              cell(_av(r.goalDiff), _kAv, num),
              cell('${r.points}', s.end, bold),
              const SizedBox(width: 6),
            ],
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _CrossSponsors extends StatelessWidget {
  const _CrossSponsors({required this.m, required this.ink});

  final _SponsorMetrics m;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final rows = <Widget>[
      for (var r = 0; r < m.rows.length; r++) ...[
        if (r > 0)
          Padding(
            padding: EdgeInsets.symmetric(vertical: m.rowGap),
            child: Container(
              height: 1,
              width: 260,
              color: const Color(0xFFE6E1E4),
            ),
          ),
        _sponsorRow(m, r, ink, st.pick(14, 10)),
      ],
    ];
    final band = Container(
      padding: EdgeInsets.symmetric(
        vertical: m.pad,
        horizontal: st.pick(10, 8),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SponsorTitle(m: m, line: Colors.white.withValues(alpha: 0.55)),
        band,
      ],
    );
  }
}

/// Klasik afişlerin sponsor bloğu (beyaz bant): ana sponsorlar üst
/// satırda büyük, diğerleri ince çizginin altında küçük; adlar logoların
/// altında. Tek sponsorda logo büyür, ad yanına geçer.
class PosterSponsorBand extends StatelessWidget {
  const PosterSponsorBand({super.key, required this.sponsors});

  final List<Sponsor> sponsors;

  static const _ink = Color(0xFF1C2340);

  /// Bandın yaklaşık yüksekliği (sabit yükseklikli alanlara yer açmak
  /// için); sponsor yoksa 0.
  static double heightOf(PosterStyle st, List<Sponsor> sponsors) {
    final m = _SponsorMetrics(st, sponsors, pill: false);
    if (m.isEmpty) return 0;
    return m.pad * 2 +
        m._rowH(0) +
        (m.twoRows ? m.rowGap * 2 + 1 + m._rowH(1) : 0);
  }

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final m = _SponsorMetrics(st, sponsors, pill: false);
    if (m.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: m.pad,
        horizontal: st.pick(12, 10),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(st.pick(12, 10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < m.rows.length; r++) ...[
              if (r > 0)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: m.rowGap),
                  child: Container(
                    height: 1,
                    width: 260,
                    color: const Color(0xFFE3E6EE),
                  ),
                ),
              _sponsorRow(m, r, _ink, st.pick(16, 12)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hap (C)
// ---------------------------------------------------------------------------

const _kNavy = Color(0xFF0C1640);
const _kCoral = Color(0xFFEF5B53);
const _kPlum = Color(0xFF3D0B3A);

/// Hap zemini (puan durumu ve fikstür afişi ortak): lacivert zemin
/// (turnuvanın afiş fotoğrafı), solda arma + ad, sağda Lig Masası ve
/// başlık; ortada [body], altta hap şeritlerde sponsorlar.
Widget _pillShell(
  BuildContext context, {
  required PosterStyle st,
  required String title,
  required String subtitle,
  required String leagueLogo,
  required String leagueName,
  required Widget Function(BoxConstraints box) body,
  required _SponsorMetrics sp,
  double titleSize = 38,
  double titleHeight = 0.98,
}) {
  final logo = st.pick(84, 62);
  Widget chevron(bool left) => Positioned(
    top: st.format.size.height * 0.48,
    left: left ? -st.format.size.width * 0.18 : null,
    right: left ? null : -st.format.size.width * 0.18,
    width: st.format.size.width * 0.7,
    height: 22,
    child: Transform.rotate(
      angle: (left ? -28 : 28) * math.pi / 180,
      child: ColoredBox(color: _kCoral.withValues(alpha: 0.10)),
    ),
  );

  return Container(
    decoration: BoxDecoration(
      color: _kNavy,
      gradient: st.plain ? kPlainPosterGradient : null,
      image: st.plain
          ? null
          : DecorationImage(
              image: PosterBackground.photoOf(context),
              fit: BoxFit.cover,
            ),
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _kNavy.withValues(alpha: 0.78),
            _kNavy.withValues(alpha: 0.86),
            const Color(0xFF080E2C).withValues(alpha: 0.96),
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: ClipRect(
        child: Stack(
          children: [
            chevron(true),
            chevron(false),
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                st.pick(18, 12),
                14,
                st.pick(18, 12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Row(
                      children: [
                        // Solda arma, altında ortalı iki satır turnuva adı.
                        SizedBox(
                          width: st.pick(96, 80),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PosterLogo(
                                url: leagueLogo,
                                name: leagueName,
                                size: logo,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _twoLines(leagueName),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: _cond(
                                  st.pick(12, 10),
                                  Colors.white,
                                  italic: true,
                                  ls: 0.4,
                                  height: 1.05,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: st.pick(14, 12)),
                        // Sağda Lig Masası, hemen altında başlık.
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _AppMark(
                                size: st.pick(20, 16),
                                fontSize: st.pick(12, 10),
                              ),
                              SizedBox(height: st.pick(8, 6)),
                              Text(
                                title,
                                style: GoogleFonts.bowlbyOneSc(
                                  fontSize: st.pick(
                                    titleSize,
                                    titleSize * 0.79,
                                  ),
                                  color: Colors.white,
                                  letterSpacing: 1,
                                  height: titleHeight,
                                ),
                              ),
                              SizedBox(height: st.pick(7, 5)),
                              PosterSubtitleLines(
                                subtitle: subtitle,
                                align: CrossAxisAlignment.start,
                                line: (t) => FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    t.trUpper,
                                    maxLines: 1,
                                    style: _rubik(
                                      st.pick(13, 10.5),
                                      Colors.white,
                                      FontWeight.w700,
                                      ls: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: st.pick(14, 9)),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) =>
                          Align(alignment: Alignment.center, child: body(box)),
                    ),
                  ),
                  if (!sp.isEmpty) ...[
                    SizedBox(height: st.pick(14, 9)),
                    _PillSponsors(m: sp),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Yeni puan durumu afişi: lacivert zemin (turnuvanın afiş fotoğrafı),
/// hap biçimli satırlar (AV ve P mercan uçta), sponsorlar hap şeritlerde.
class StandingsPillPoster extends StatelessWidget {
  const StandingsPillPoster({super.key, required this.data});

  final StandingsPosterData data;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final spec = _TableSpec(
      headH: st.pick(24, 18),
      rowH: st.pick(36, 24),
      gap: st.pick(7, 4),
      fontSize: st.pick(12.5, 10),
      headSize: st.pick(10.5, 8.5),
      logo: st.pick(20, 15),
      rank: st.pick(32, 28),
      end: st.pick(66, 58),
    );
    return _pillShell(
      context,
      st: st,
      title: 'PUAN\nDURUMU',
      subtitle: data.subtitle,
      leagueLogo: data.leagueLogo,
      leagueName: data.leagueName,
      sp: _SponsorMetrics(st, data.sponsors, pill: true),
      body: (box) => _PillTable(
        rows: data.rows,
        spec: spec.fitTo(box.maxHeight, data.rows.length),
        width: box.maxWidth,
      ),
    );
  }
}

class _PillTable extends StatelessWidget {
  const _PillTable({
    required this.rows,
    required this.spec,
    required this.width,
  });

  final List<StandingEntry> rows;
  final _TableSpec spec;
  final double width;

  /// M sütunu ile mercan uç arası: diğer sayı sütunlarıyla aynı aralık
  /// (AV, mercan ucun başında [_kStat] genişliğinde sütun).
  static const _endGap = 0.0;

  @override
  Widget build(BuildContext context) {
    final s = spec;
    final rankArea = s.rank + 12;
    // [sıra alanı][logo][5][ad ... 6][O G B M][boşluk][AV | P]
    final nameMax =
        width - rankArea - s.logo - 5 - 6 - _kStat * 4 - _endGap - s.end;
    final names = [for (final r in rows) posterTeamName(r.name).trUpper];
    final nameSize = _uniformNameSize(
      names,
      _rubik(s.fontSize, _kPlum, FontWeight.w600),
      nameMax,
    );
    final head = _rubik(s.headSize, Colors.white, FontWeight.w800, ls: 0.6);
    Widget cell(String t, double w, TextStyle style) => SizedBox(
      width: w,
      child: Text(t, textAlign: TextAlign.center, maxLines: 1, style: style),
    );
    Widget endCells(String av, String p, TextStyle a, TextStyle b) => SizedBox(
      width: s.end,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Row(
          children: [
            SizedBox(
              width: _kAv,
              child: Text(av, textAlign: TextAlign.center, style: a),
            ),
            Expanded(
              child: Text(p, textAlign: TextAlign.center, style: b),
            ),
          ],
        ),
      ),
    );

    final children = <Widget>[
      SizedBox(
        height: s.headH,
        child: Row(
          children: [
            cell('#', rankArea - 12, head),
            const SizedBox(width: 12),
            SizedBox(width: s.logo + 5),
            Expanded(child: Text('TAKIM', style: head)),
            for (final h in const ['O', 'G', 'B', 'M']) cell(h, _kStat, head),
            const SizedBox(width: _endGap),
            endCells('AV', 'P', head, head),
          ],
        ),
      ),
    ];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      final num = _rubik(s.fontSize, _kPlum, FontWeight.w500);
      children.add(
        Container(
          height: s.rowH,
          margin: EdgeInsets.only(top: s.gap),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Stack(
              children: [
                // Katmanlar: lavanta sıra alanı, beyaz gövde, mercan uç.
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFBABDD6), Color(0xFFE4E5EF)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: rankArea - 14,
                  top: 0,
                  bottom: 0,
                  right: 0,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(999),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: s.end,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: _kCoral,
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                    ),
                  ),
                ),
                // İçerik satırın tam yüksekliğinde: dikeyde ortalı.
                Positioned.fill(
                  child: Row(
                    children: [
                      cell(
                        '${i + 1}',
                        rankArea - 12,
                        _rubik(s.fontSize, _kPlum, FontWeight.w800),
                      ),
                      const SizedBox(width: 12),
                      PosterLogo(url: r.logo, name: r.name, size: s.logo),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              names[i],
                              maxLines: 1,
                              style: _rubik(nameSize, _kPlum, FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                      cell('${r.played}', _kStat, num),
                      cell('${r.won}', _kStat, num),
                      cell('${r.drawn}', _kStat, num),
                      cell('${r.lost}', _kStat, num),
                      const SizedBox(width: _endGap),
                      endCells(
                        _av(r.goalDiff),
                        '${r.points}',
                        _rubik(s.fontSize, Colors.white, FontWeight.w700),
                        _rubik(s.fontSize, Colors.white, FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _PillSponsors extends StatelessWidget {
  const _PillSponsors({required this.m});

  final _SponsorMetrics m;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    Widget pill(int row) => Container(
      padding: EdgeInsets.symmetric(
        vertical: m.pad,
        horizontal: st.pick(18, 15),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: _sponsorRow(m, row, _kPlum, st.pick(9, 7)),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SponsorTitle(m: m, line: _kCoral.withValues(alpha: 0.75)),
          for (var r = 0; r < m.rows.length; r++) ...[
            if (r > 0) SizedBox(height: m.rowGap),
            pill(r),
          ],
        ],
      ),
    );
  }
}
