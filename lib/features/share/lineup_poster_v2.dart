part of 'lineup_poster.dart';

// Kadro afişinin iki yeni tek takım tasarımı (2026-12-22, kullanıcının örnek
// görsellerine göre): takımın ana renginin çok koyu tonu + stadyum fotoğrafı
// zemin, altın vurgular.
//  • [LineupSplitPoster]: solda ilk 11 listesi, sağda perspektif sahada
//    diziliş (forma, numara, ad soyad).
//  • [LineupBigListPoster]: büyük satırlı ilk 11 listesi.
// Oyuncu fotoğrafı ve mevki başlığı yok; sıra esamedeki gibi.

const _kGold = Color(0xFFDDBA66);
const _kGoldLight = Color(0xFFF8EBB8);
const _kGoldDeep = Color(0xFF9C7829);

const _kGoldLinear = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [_kGoldLight, _kGold, _kGoldDeep],
);

const _kTextShadow = [
  Shadow(color: Color(0xB3000000), blurRadius: 6, offset: Offset(0, 2)),
];

const _kGrayscale = ColorFilter.matrix([
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0,
]);

/// Oyuncu adları: yarı dar, uygulamayla birlikte gelen yazı tipi.
TextStyle _saira({
  Color color = Colors.white,
  required double fontSize,
  FontWeight fontWeight = FontWeight.w600,
  double? height,
  List<Shadow>? shadows,
}) => TextStyle(
  fontFamily: 'SairaSemiCondensed',
  color: color,
  fontSize: fontSize,
  fontWeight: fontWeight,
  height: height,
  shadows: shadows,
);

typedef _Tones = ({Color top, Color mid, Color bottom});

/// Zemin tonları: takımın ana renginin tonunda, çok koyu (örnekteki koyu
/// yeşil gibi). Renksiz takımda (beyaz / gri / siyah) nötr koyu.
_Tones _deepTones(TeamPalette p) {
  final h = HSLColor.fromColor(p.primary);
  final s = h.saturation < 0.12
      ? 0.0
      : (h.saturation * 0.85).clamp(0.35, 0.7).toDouble();
  Color t(double l) => h.withSaturation(s).withLightness(l).toColor();
  return (top: t(0.14), mid: t(0.105), bottom: t(0.05));
}

/// Ortası parlak, uçlarda kaybolan altın çizgi.
Widget _goldRule(double height) => Container(
  height: height,
  decoration: BoxDecoration(
    gradient: LinearGradient(
      colors: [
        _kGold.withValues(alpha: 0),
        _kGold,
        _kGold,
        _kGold.withValues(alpha: 0),
      ],
      stops: const [0, 0.22, 0.78, 1],
    ),
    boxShadow: [
      BoxShadow(color: _kGold.withValues(alpha: 0.45), blurRadius: 6),
    ],
  ),
);

/// "MAÇ KADROSU": beyaz dolgu, alt kısmı altına döner; altın kontur ve gölge.
Widget _goldTitle(String text, double size, {double goldFrom = 0.5}) {
  final base = _cond(
    fontSize: size,
    height: 1.05,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.4,
  );
  return FittedBox(
    fit: BoxFit.scaleDown,
    child: Stack(
      children: [
        PosterText(
          text,
          maxLines: 1,
          style: base.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = size * 0.07
              ..strokeJoin = StrokeJoin.round
              ..color = _kGoldDeep,
            shadows: const [
              Shadow(
                color: Color(0xCC000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
        ),
        ShaderMask(
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Colors.white, Colors.white, _kGoldLight, _kGold],
            stops: [0, goldFrom, (goldFrom + 1) / 2, 1],
          ).createShader(r),
          child: PosterText(
            text,
            maxLines: 1,
            style: base.copyWith(color: Colors.white),
          ),
        ),
      ],
    ),
  );
}

/// "TURNUVA · 14. HAFTA" (isteğe bağlı turnuva logosuyla).
Widget _leagueCaps(
  LineupPosterData d, {
  required double size,
  required Color color,
  bool logo = true,
}) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    if (logo && d.leagueLogo.isNotEmpty) ...[
      PosterLogo(url: d.leagueLogo, name: d.leagueName, size: size + 3),
      const SizedBox(width: 6),
    ],
    Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: PosterText(
          [
            d.leagueName,
            d.weekLabel,
          ].where((e) => e.isNotEmpty).join(' · ').trUpper,
          maxLines: 1,
          style: _cond(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
          ).copyWith(shadows: _kTextShadow),
        ),
      ),
    ),
  ],
);

String _dateText(LineupPosterData d) => [
  posterDate(d.matchDate),
  d.timeText,
].where((e) => e.trim().isNotEmpty).join(' · ');

/// Altın ya da gümüş zeminli küçük harf rozeti (K, GK).
Widget _letterBadge(
  String s, {
  required bool gold,
  double size = 13,
}) => Container(
  padding: EdgeInsets.symmetric(horizontal: size * 0.32, vertical: size * 0.04),
  decoration: BoxDecoration(
    gradient: gold
        ? _kGoldLinear
        : const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF2F3F5), Color(0xFFA6ABB2)],
          ),
    borderRadius: BorderRadius.circular(size * 0.28),
    boxShadow: const [
      BoxShadow(color: Color(0x80000000), blurRadius: 3, offset: Offset(0, 1)),
    ],
  ),
  child: PosterText(
    s,
    style: _cond(
      color: const Color(0xFF17191C),
      fontSize: size,
      height: 1.1,
      fontWeight: FontWeight.w800,
    ),
  ),
);

/// İki yeni tasarımın zemini: stadyum fotoğrafı (turnuvanınki ya da
/// varsayılan) gri tonda, üstünde takımın koyu tonu; isteğe göre stadyum
/// ışıkları ve altın ışık çizgileri.
class _StadiumFrame extends StatelessWidget {
  const _StadiumFrame({
    required this.data,
    required this.child,
    this.floodlights = false,
    this.streaks = false,
  });

  final LineupPosterData data;
  final Widget child;
  final bool floodlights;
  final bool streaks;

  @override
  Widget build(BuildContext context) {
    final t = _deepTones(data.palette);
    final plain = PosterOptions.of(context).plain;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: t.bottom),
          if (!plain)
            Opacity(
              opacity: 0.5,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 1.6, sigmaY: 1.6),
                child: ColorFiltered(
                  colorFilter: _kGrayscale,
                  child: Image(
                    image: PosterBackground.photoOf(context),
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.3),
                  ),
                ),
              ),
            ),
          // Takım rengi örtüsü: üstte stadyum seçilir, aşağı doğru koyulaşır.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  t.top.withValues(alpha: 0.66),
                  t.mid.withValues(alpha: 0.82),
                  t.bottom.withValues(alpha: 0.94),
                ],
                stops: const [0, 0.42, 1],
              ),
            ),
          ),
          // Kenar karartması.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.2),
                radius: 1.05,
                colors: [Color(0x00000000), Color(0x8C000000)],
                stops: [0.55, 1],
              ),
            ),
          ),
          if (streaks) const CustomPaint(painter: _GoldStreaksPainter()),
          if (floodlights) const CustomPaint(painter: _FloodlightsPainter()),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: child),
                const SizedBox(height: 6),
                const PosterAppMark(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tasarım 1: başlık, takım kartı, solda ilk 11 listesi, sağda perspektif
/// sahada diziliş (forma + numara + ad soyad).
class LineupSplitPoster extends StatelessWidget {
  const LineupSplitPoster({super.key, required this.data});

  final LineupPosterData data;

  /// Liste ve saha yüksekliği.
  static const _bodyH = 330.0;
  static const _rowGap = 4.6;
  static const _pitchW = 164.0;

  /// Saha listenin alt yarısında (örnekteki gibi), üstünde takım logosu.
  static const _pitchTop = 110.0;
  static const _pitchH = 186.0;

  Widget _teamCard(_Tones t) {
    final d = data;
    return Container(
      height: 96,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(t.top, Colors.white, 0.08)!.withValues(alpha: 0.88),
            t.bottom.withValues(alpha: 0.88),
          ],
        ),
        border: Border.all(
          color: Color.lerp(t.top, Colors.white, 0.3)!.withValues(alpha: 0.75),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x80000000),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(top: 0, left: 50, right: 50, child: _goldRule(1.6)),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PosterLogo(
                    url: d.teamLogo,
                    name: d.teamName,
                    size: 70,
                    badgeColor: d.palette.primary,
                    badgeTextColor: Colors.white,
                    shadow: true,
                  ),
                  const SizedBox(width: 14),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 196),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: PosterText(
                            d.teamName.trUpper,
                            maxLines: 1,
                            style: _cond(
                              color: Colors.white,
                              fontSize: 34,
                              height: 1,
                              fontWeight: FontWeight.w800,
                            ).copyWith(shadows: _kTextShadow),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PosterText(
                              'Rakip:',
                              style: _saira(
                                color: Colors.white60,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 6),
                            PosterLogo(
                              url: d.opponentLogo,
                              name: d.opponentName,
                              size: 17,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: PosterText(
                                d.opponentName.trUpper,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _cond(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _datePill(_Tones t) {
    final text = _dateText(data);
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 3, 14, 3),
      decoration: BoxDecoration(
        color: t.bottom,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: _kGold, width: 1.3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.calendar_today_outlined, size: 13, color: _kGold),
          const SizedBox(width: 7),
          PosterText(text, style: _saira(fontSize: 13)),
        ],
      ),
    );
  }

  Widget _row(PosterPlayer pl, _Tones t, double h) => Container(
    height: h,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(6),
      gradient: LinearGradient(
        colors: [
          Color.lerp(t.top, Colors.white, 0.1)!.withValues(alpha: 0.78),
          t.bottom.withValues(alpha: 0.78),
        ],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.13),
        width: 0.8,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x59000000),
          blurRadius: 5,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: h + 3,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.mid,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _kGold, width: 1.2),
          ),
          child: PosterText(
            (pl.number ?? '').isEmpty ? '–' : pl.number!,
            style: _cond(
              color: Colors.white,
              fontSize: h * 0.6,
              height: 1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  if (pl.lastName.isNotEmpty)
                    TextSpan(
                      text: '${pl.firstName} ',
                      style: _saira(fontSize: 12.5),
                    ),
                  TextSpan(
                    text: (pl.lastName.isEmpty ? pl.firstName : pl.lastName)
                        .trUpper,
                    style: _saira(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              maxLines: 1,
            ),
          ),
        ),
        if (pl.isCaptain) ...[
          const SizedBox(width: 6),
          _letterBadge('K', gold: true, size: 12.5),
        ],
        const SizedBox(width: 6),
      ],
    ),
  );

  /// Sahada bir oyuncu: küçük forma ve numara (isim yok; isimler listede).
  Widget _pitchPlayer(
    PosterPlayer pl, {
    required double jerseyW,
    JerseyKit? kit,
    bool keeper = false,
  }) {
    // Kaleci: düz, iki takımdan ayrı renkte forma.
    final color = keeper ? data.keeperColor : data.palette.primary;
    final k = keeper ? null : kit;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        JerseyShape(
          width: jerseyW,
          color: color,
          borderColor: keeper ? keeperBorderColor(color) : Colors.white,
          kit: k,
          child: PosterText(
            (pl.number ?? '').isEmpty ? '–' : pl.number!,
            style:
                _cond(
                  color: color.computeLuminance() > 0.5
                      ? const Color(0xFF0B1220)
                      : Colors.white,
                  fontSize: jerseyW * 0.44,
                  height: 1,
                  fontWeight: FontWeight.w800,
                ).copyWith(
                  // Parçalı / çizgili formada numara ikinci renkte kaybolmasın.
                  shadows: k == null
                      ? null
                      : const [Shadow(color: Colors.black, blurRadius: 2.5)],
                ),
          ),
        ),
        if (pl.isCaptain)
          Positioned(
            right: -5,
            top: -4,
            child: _letterBadge('K', gold: true, size: 7.5),
          ),
      ],
    );
  }

  /// Perspektif saha: kaleci altta, hücum üstte; üst kenar daha dar. Üç ve
  /// daha kalabalık hatlarda kenardakiler (bek, kanat) bir kademe önde.
  Widget _pitch(_Tones t, double w, double h) {
    final d = data;
    final p = d.palette;
    const inset = _PerspectivePitchPainter.defaultInset;
    const jerseyW = 20.0;
    const jerseyH = jerseyW * 0.88;
    final lines = d.lines.where((l) => l.isNotEmpty).toList();
    final kit =
        d.jerseyPattern == JerseyPattern.plain ||
            p.secondary.toARGB32() == p.primary.toARGB32()
        ? null
        : (stripe: p.secondary, pattern: d.jerseyPattern);
    final tokens = <Widget>[];
    for (var i = 0; i < lines.length; i++) {
      // Kaleci %87'de; diğer hatlar %70 → %10 arasında eşit aralıklı.
      final lineV = i == 0
          ? 0.87
          : lines.length == 2
          ? 0.45
          : 0.70 - (i - 1) * (0.6 / (lines.length - 2));
      final row = lines[i];
      final n = row.length;
      for (var j = 0; j < n; j++) {
        // Kenardakiler öne: ortadan uzaklığın karesiyle %5,5'e kadar.
        final e = n < 3 ? 0.0 : ((j - (n - 1) / 2) / ((n - 1) / 2)).abs();
        final v = lineV - (i == 0 ? 0 : 0.055 * e * e);
        final rowW = w - 2 * inset * (1 - v);
        const margin = 0.04;
        final u = margin + (1 - 2 * margin) * (j + 0.5) / n;
        final x = inset * (1 - v) + u * rowW;
        tokens.add(
          Positioned(
            left: x - jerseyW / 2,
            top: v * h - jerseyH / 2,
            child: _pitchPlayer(
              row[j],
              jerseyW: jerseyW,
              kit: kit,
              keeper: i == 0,
            ),
          ),
        );
      }
    }
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _PerspectivePitchPainter(
                grass: Color.lerp(const Color(0xFF2C6B39), t.mid, 0.25)!,
              ),
            ),
          ),
          ...tokens,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final t = _deepTones(d.palette);
    final starters = d.starters;
    final n = math.max(starters.length, 1);
    final rowH = ((_bodyH - (n - 1) * _rowGap) / n).clamp(18.0, 30.0);
    return _StadiumFrame(
      data: d,
      floodlights: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: kPosterSize.width - 32,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              _goldTitle('MAÇ KADROSU', 42),
              const SizedBox(height: 5),
              _leagueCaps(d, size: 14.5, color: const Color(0xFFE6DFCB)),
              const SizedBox(height: 12),
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 11),
                    child: _teamCard(t),
                  ),
                  _datePill(t),
                ],
              ),
              const SizedBox(height: 12),
              PosterText(
                'İLK 11',
                textAlign: TextAlign.center,
                style: PosterLook.bodyOf(
                  context,
                  _cond(
                    color: Colors.white,
                    fontSize: 24,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ).copyWith(shadows: _kTextShadow),
              ),
              const SizedBox(height: 7),
              _goldRule(1.3),
              const SizedBox(height: 10),
              SizedBox(
                height: _bodyH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          for (var i = 0; i < starters.length; i++) ...[
                            if (i > 0) const SizedBox(height: _rowGap),
                            _row(starters[i], t, rowH),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: _pitchW,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Sahanın üstünde soluk, büyük takım logosu.
                          if (d.teamLogo.isNotEmpty)
                            Positioned(
                              right: -46,
                              top: -6,
                              child: Opacity(
                                opacity: 0.2,
                                child: PosterLogo(
                                  url: d.teamLogo,
                                  name: d.teamName,
                                  size: 196,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            right: 0,
                            top: _pitchTop,
                            child: _pitch(t, _pitchW, _pitchH),
                          ),
                        ],
                      ),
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
}

/// Tasarım 2: büyük başlık, iki takım bandı, büyük satırlı ilk 11.
class LineupBigListPoster extends StatelessWidget {
  const LineupBigListPoster({super.key, required this.data});

  final LineupPosterData data;

  Widget _band() {
    final d = data;
    final p = d.palette;
    const bandL = 34.0;
    const bandTop = 17.0;
    const bandH = 40.0;
    const split = 152.0;
    const skew = 12.0;
    final bandW = kPosterSize.width - 32 - bandL - 2;
    // Bant rengi takımın ana rengi; çok açık / koyuysa okunur tona çekilir.
    final hsl = HSLColor.fromColor(p.primary);
    final bandColor = hsl
        .withLightness(hsl.lightness.clamp(0.2, 0.36).toDouble())
        .toColor();
    Widget name(String s, Alignment align) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: align,
      child: PosterText(
        s.trUpper,
        maxLines: 1,
        style: _cond(
          color: Colors.white,
          fontSize: 25,
          height: 1,
          fontWeight: FontWeight.w800,
        ).copyWith(shadows: _kTextShadow),
      ),
    );
    return SizedBox(
      height: 80,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: bandL,
            top: bandTop,
            width: bandW,
            height: bandH,
            child: CustomPaint(
              painter: _VsBandPainter(
                left: bandColor,
                split: split,
                skew: skew,
              ),
            ),
          ),
          Positioned(
            left: bandL + 42,
            top: bandTop,
            width: split - 42 - 14,
            height: bandH,
            child: Center(child: name(d.teamName, Alignment.center)),
          ),
          Positioned(
            left: bandL + split + 12,
            top: bandTop,
            width: bandW - split - 12 - skew - 6,
            height: bandH,
            child: Row(
              children: [
                PosterLogo(url: d.opponentLogo, name: d.opponentName, size: 28),
                const SizedBox(width: 6),
                Expanded(child: name(d.opponentName, Alignment.centerLeft)),
              ],
            ),
          ),
          Positioned(
            left: 0,
            top: bandTop + bandH / 2 - 38,
            child: PosterLogo(
              url: d.teamLogo,
              name: d.teamName,
              size: 76,
              badgeColor: p.primary,
              badgeTextColor: Colors.white,
              shadow: true,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: bandTop + bandH - 0.5,
            child: Center(child: _datePlate()),
          ),
        ],
      ),
    );
  }

  /// Bandın altında, alta doğru daralan koyu tarih plakası.
  Widget _datePlate() {
    final text = _dateText(data);
    if (text.isEmpty) return const SizedBox.shrink();
    return CustomPaint(
      painter: const _TrapezoidPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 2.5, 20, 3.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 12,
              color: Colors.white70,
            ),
            const SizedBox(width: 6),
            PosterText(text, style: _saira(fontSize: 12.5)),
          ],
        ),
      ),
    );
  }

  Widget _row(
    PosterPlayer pl, {
    required bool keeper,
    required bool last,
    required double h,
  }) {
    final name = Text.rich(
      TextSpan(
        children: [
          if (pl.lastName.isNotEmpty)
            TextSpan(
              text: '${pl.firstName} ',
              style: _saira(
                fontSize: 23,
                fontWeight: FontWeight.w500,
                height: 1.1,
                shadows: _kTextShadow,
              ),
            ),
          TextSpan(
            text: (pl.lastName.isEmpty ? pl.firstName : pl.lastName).trUpper,
            style: _saira(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              height: 1.1,
              shadows: _kTextShadow,
            ),
          ),
        ],
      ),
      maxLines: 1,
    );
    return SizedBox(
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Satır arası ince çizgi (ucunda yazı yok).
          if (!last)
            Positioned(
              left: 46,
              width: 200,
              bottom: 0,
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: 0.24),
                      _kGold.withValues(alpha: 0.3),
                      _kGold.withValues(alpha: 0),
                    ],
                    stops: const [0, 0.25, 0.7, 1],
                  ),
                ),
              ),
            ),
          Row(
            children: [
              SizedBox(
                width: 72,
                child: PosterText(
                  (pl.number ?? '').isEmpty ? '–' : pl.number!,
                  textAlign: TextAlign.right,
                  style: _cond(
                    color: _kGold,
                    fontSize: 27,
                    height: 1,
                    fontWeight: FontWeight.w800,
                  ).copyWith(shadows: _kTextShadow),
                ),
              ),
              const SizedBox(width: 13),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: name,
                ),
              ),
              if (keeper) ...[
                const SizedBox(width: 8),
                _letterBadge('GK', gold: false, size: 15),
              ],
              if (pl.isCaptain) ...[
                const SizedBox(width: 8),
                _letterBadge('K', gold: true, size: 15),
              ],
              const SizedBox(width: 10),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final keepers = d.lines.isEmpty ? const <PosterPlayer>[] : d.lines.first;
    final starters = d.starters;
    final rowH = starters.length <= 11 ? 30.0 : 330 / starters.length;
    return _StadiumFrame(
      data: d,
      streaks: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: kPosterSize.width - 32,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),
              _goldTitle('MAÇ KADROSU', 60, goldFrom: 0.72),
              const SizedBox(height: 4),
              _leagueCaps(
                d,
                size: 15.5,
                color: const Color(0xFFD8D8D8),
                logo: false,
              ),
              const SizedBox(height: 14),
              _band(),
              const SizedBox(height: 8),
              Center(
                child: Stack(
                  children: [
                    PosterText(
                      'İLK 11',
                      style: PosterLook.bodyOf(
                        context,
                        _cond(
                          color: Colors.transparent,
                          fontSize: 44,
                          height: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ).copyWith(shadows: _kTextShadow),
                    ),
                    ShaderMask(
                      shaderCallback: (r) => _kGoldLinear.createShader(r),
                      child: PosterText(
                        'İLK 11',
                        style: PosterLook.bodyOf(
                          context,
                          _cond(
                            color: Colors.white,
                            fontSize: 44,
                            height: 1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < starters.length; i++)
                _row(
                  starters[i],
                  keeper: keepers.contains(starters[i]),
                  last: i == starters.length - 1,
                  h: rowH,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Perspektif saha çizimi (dikey): üst kenar her yandan [inset] kadar dar;
/// çim şeritleri, kenar çizgileri, orta çember, iki ceza sahası ve yayları.
class _PerspectivePitchPainter extends CustomPainter {
  const _PerspectivePitchPainter({required this.grass});

  static const defaultInset = 20.0;

  final Color grass;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const inset = defaultInset;
    Offset at(double u, double v) {
      final i = inset * (1 - v);
      return Offset(i + u * (w - 2 * i), v * h);
    }

    Path quad(double u0, double v0, double u1, double v1) =>
        Path()
          ..addPolygon([at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)], true);

    final field = quad(0, 0, 1, 1);
    canvas.drawShadow(field, Colors.black, 10, false);
    canvas.drawPath(
      field,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(grass, Colors.black, 0.3)!.withValues(alpha: 0.92),
            grass.withValues(alpha: 0.95),
          ],
        ).createShader(Offset.zero & size),
    );
    // Çim şeritleri.
    const bands = 12;
    final stripe = Paint()..color = Colors.white.withValues(alpha: 0.045);
    for (var b = 0; b < bands; b += 2) {
      canvas.drawPath(quad(0, b / bands, 1, (b + 1) / bands), stripe);
    }
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round;
    const mu = 0.045;
    const top = 0.025;
    const bot = 0.975;
    canvas.drawPath(quad(mu, top, 1 - mu, bot), line);
    canvas.drawLine(at(mu, 0.5), at(1 - mu, 0.5), line);
    Path curve(Offset Function(double a) f, double from, double to) {
      final path = Path();
      for (var k = 0; k <= 36; k++) {
        final o = f(from + (to - from) * k / 36);
        if (k == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      return path;
    }

    // Orta çember ve nokta.
    canvas.drawPath(
      curve(
        (a) => at(0.5 + 0.17 * math.cos(a), 0.5 + 0.085 * math.sin(a)),
        0,
        2 * math.pi,
      ),
      line,
    );
    canvas.drawCircle(
      at(0.5, 0.5),
      1.6,
      Paint()..color = Colors.white.withValues(alpha: 0.7),
    );
    // Ceza sahaları, kale alanları, ceza yayları.
    canvas.drawPath(quad(0.22, top, 0.78, top + 0.15), line);
    canvas.drawPath(quad(0.37, top, 0.63, top + 0.055), line);
    canvas.drawPath(quad(0.22, bot - 0.15, 0.78, bot), line);
    canvas.drawPath(quad(0.37, bot - 0.055, 0.63, bot), line);
    canvas.drawPath(
      curve(
        (a) => at(0.5 + 0.1 * math.cos(a), top + 0.15 + 0.035 * math.sin(a)),
        0.2 * math.pi,
        0.8 * math.pi,
      ),
      line,
    );
    canvas.drawPath(
      curve(
        (a) => at(0.5 + 0.1 * math.cos(a), bot - 0.15 - 0.035 * math.sin(a)),
        0.2 * math.pi,
        0.8 * math.pi,
      ),
      line,
    );
    // Dış kenar: ince, açık çerçeve.
    canvas.drawPath(
      field,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.3),
    );
  }

  @override
  bool shouldRepaint(covariant _PerspectivePitchPainter old) =>
      old.grass != grass;
}

/// Tasarım 2 takım bandı: solda takım renginde, sağda koyu gri iki eğik
/// parça; altın ve gümüş kenar.
class _VsBandPainter extends CustomPainter {
  const _VsBandPainter({
    required this.left,
    required this.split,
    required this.skew,
  });

  final Color left;
  final double split;
  final double skew;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final l = Path()
      ..moveTo(0, 0)
      ..lineTo(split + skew / 2, 0)
      ..lineTo(split - skew / 2, h)
      ..lineTo(0, h)
      ..close();
    final r = Path()
      ..moveTo(split + skew / 2 + 3, 0)
      ..lineTo(w, 0)
      ..lineTo(w - skew, h)
      ..lineTo(split - skew / 2 + 3, h)
      ..close();
    canvas.drawShadow(l, Colors.black, 8, false);
    canvas.drawShadow(r, Colors.black, 8, false);
    canvas.drawPath(
      l,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(left, Colors.white, 0.14)!,
            Color.lerp(left, Colors.black, 0.3)!,
          ],
        ).createShader(rect),
    );
    canvas.drawPath(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF474B51), Color(0xFF191B1E)],
        ).createShader(rect),
    );
    canvas.drawPath(
      l,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = _kGoldLinear.createShader(rect),
    );
    canvas.drawPath(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFE8EAED), Color(0xFF878D94)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _VsBandPainter old) =>
      old.left != left || old.split != split || old.skew != skew;
}

/// Alta doğru daralan koyu plaka (tarih).
class _TrapezoidPainter extends CustomPainter {
  const _TrapezoidPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w - 9, h)
      ..lineTo(9, h)
      ..close();
    canvas.drawShadow(path, Colors.black, 6, false);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF34383D), Color(0xFF15171A)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xCC9AA0A7),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tasarım 1'in üst köşelerinde stadyum ışıkları.
class _FloodlightsPainter extends CustomPainter {
  const _FloodlightsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    for (final left in [true, false]) {
      final c = Offset(
        left ? size.width * 0.095 : size.width * 0.905,
        size.height * 0.07,
      );
      // Geniş ışık halesi.
      canvas.drawCircle(
        c,
        110,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.34),
              Colors.white.withValues(alpha: 0.1),
              Colors.white.withValues(alpha: 0),
            ],
            stops: const [0, 0.35, 1],
          ).createShader(Rect.fromCircle(center: c, radius: 110)),
      );
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(left ? -0.3 : 0.3);
      const cols = 6;
      const rows = 4;
      const gap = 6.0;
      final glow = Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5);
      final dot = Paint()..color = Colors.white;
      for (var i = 0; i < cols; i++) {
        for (var j = 0; j < rows; j++) {
          // Panel hafif kavisli: kenardaki lambalar biraz aşağıda.
          final x = (i - (cols - 1) / 2) * gap;
          final o = Offset(x, (j - (rows - 1) / 2) * gap + x * x * 0.008);
          canvas.drawCircle(o, 3.2, glow);
          canvas.drawCircle(o, 1.7, dot);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tasarım 2'nin kenarlarında çapraz, soluk altın ışık çizgileri.
class _GoldStreaksPainter extends CustomPainter {
  const _GoldStreaksPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    void streak(
      Offset a,
      Offset b,
      double width,
      double alpha, {
      double blur = 0,
    }) {
      final paint = Paint()
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            _kGold.withValues(alpha: 0),
            _kGold.withValues(alpha: alpha),
            _kGold.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromPoints(a, b));
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawLine(a, b, paint);
    }

    // Geniş, yumuşak ışık bantları.
    streak(Offset(-30, h * 0.9), Offset(w * 0.45, h * 0.5), 26, 0.07, blur: 14);
    streak(
      Offset(w + 30, h * 0.1),
      Offset(w * 0.55, h * 0.42),
      26,
      0.07,
      blur: 14,
    );
    // İnce çizgiler.
    streak(Offset(-10, h * 0.88), Offset(w * 0.17, h * 0.66), 1.4, 0.55);
    streak(Offset(-10, h * 0.62), Offset(w * 0.11, h * 0.48), 0.9, 0.4);
    streak(Offset(w + 10, h * 0.3), Offset(w * 0.85, h * 0.42), 1.3, 0.5);
    streak(Offset(w + 10, h * 0.7), Offset(w * 0.8, h * 0.88), 1.0, 0.4);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
