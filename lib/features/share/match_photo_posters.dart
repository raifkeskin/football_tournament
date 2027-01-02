part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Fotoğraflı maç sonucu afişleri: maçtan bir fotoğraf tam ekran zemin.
// Skor Şeridi, Yan Panel, Skor Rozeti. Yazılar fotoğrafı az kapatır.
// ---------------------------------------------------------------------------

const _kPhotoGold = Color(0xFFF2C14E);
const _kPhotoNavy = Color(0xFF050C1E);
const _kPhotoShadow = [
  Shadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 2)),
];

/// Fotoğraf zemini (kadraj + yakınlaştırma); fotoğraf yoksa varsayılan
/// stadyum fotoğrafı.
Widget _photoLayer(ImageProvider? photo, PhotoFrame frame) => Positioned.fill(
  child: PosterZoomedPhoto(image: photo ?? kDefaultPosterPhoto, frame: frame),
);

/// Dikey karartma: [from] ile [to] arasında (0–1, afiş yüksekliği).
Widget _shade({
  required Alignment begin,
  required Alignment end,
  required List<Color> colors,
  List<double>? stops,
}) => Positioned.fill(
  child: IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: begin,
          end: end,
          colors: colors,
          stops: stops,
        ),
      ),
    ),
  ),
);

String _nbsp(String s) => s.replaceAll(' ', ' ');

/// Gol satırları: top simgesi, "Ad S." ve altın dakikalar; sığmazsa
/// dakikalar adın hizasından alt satıra iner.
class _PhotoGoals extends StatelessWidget {
  const _PhotoGoals(this.list, {required this.size});

  final List<PosterScorer> list;
  final double size;

  @override
  Widget build(BuildContext context) {
    final base = PosterLook.bodyOf(
      context,
      _rubik(size, Colors.white, FontWeight.w700),
    ).copyWith(height: 1.25, shadows: _kPhotoShadow);
    final st = PosterOptions.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, s) in list.indexed) ...[
          if (i > 0) SizedBox(height: size * 0.15),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (st.showMinutes) ...[
                Padding(
                  padding: EdgeInsets.only(top: size * 0.12),
                  child: Icon(
                    Icons.sports_soccer,
                    size: size,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: size * 0.35),
              ],
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: _nbsp(s.full)),
                      ...posterScorerTail(
                        s,
                        st,
                        size: size,
                        ballColor: _kPhotoGold,
                        minuteStyle: const TextStyle(
                          color: _kPhotoGold,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  style: base,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Üç fotoğraflı tasarımın ortak girişi.
abstract class _PhotoPoster extends StatelessWidget {
  const _PhotoPoster({
    super.key,
    required this.data,
    required this.photo,
    required this.frame,
  });

  final MatchCrossData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  /// "4. HAFTA" ya da eleme maçında "ŞAMPİYONLUK KUPASI · 1. TUR".
  String get weekText => posterRoundLine(
    week: data.week,
    cupName: data.cupName,
    cupRound: data.cupRound,
  );

  /// Dar kapsül için yalnız tur ("1. TUR") ya da hafta.
  String get roundText =>
      posterRoundText(week: data.week, cupRound: data.cupRound);

  bool goalsOn(PosterStyle st) =>
      st.showScorers &&
      (data.homeScorers.isNotEmpty || data.awayScorers.isNotEmpty);

  String get homeScore => '${data.homeScore ?? 0}';
  String get awayScore => '${data.awayScore ?? 0}';
}

/// 1 · Skor Şeridi: fotoğraf tam; altta turnuva renginde eğik skor şeridi,
/// gol atanlar ve imza.
class PhotoBandPoster extends _PhotoPoster {
  const PhotoBandPoster({
    super.key,
    required super.data,
    required super.photo,
    required super.frame,
  });

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final pal = _CrossPalette.of(data.primary, data.secondary);
    final goals = goalsOn(st);
    Widget team(PosterTeam t, bool right) => Expanded(
      child: Padding(
        padding: EdgeInsets.only(left: right ? 6 : 12, right: right ? 12 : 6),
        child: Row(
          textDirection: right ? TextDirection.rtl : TextDirection.ltr,
          children: [
            PosterLogo(url: t.logo, name: t.name, size: st.pick(34, 30)),
            const SizedBox(width: 7),
            Flexible(
              child: PosterText(
                posterTeamName(t.name).trUpper,
                maxLines: 2,
                textAlign: right ? TextAlign.right : TextAlign.left,
                style: PosterLook.bodyOf(
                  context,
                  _cond(st.pick(13, 12), Colors.white, height: 1.05),
                ).copyWith(shadows: _kPhotoShadow),
              ),
            ),
          ],
        ),
      ),
    );
    final score = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterText(
          homeScore,
          style: PosterLook.bodyOf(context, _scoreStyle(st.pick(36, 32))),
        ),
        Container(
          width: 12,
          height: 5,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _kPhotoGold,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        PosterText(
          awayScore,
          style: PosterLook.bodyOf(context, _scoreStyle(st.pick(36, 32))),
        ),
      ],
    );
    return Stack(
      children: [
        _photoLayer(photo, frame),
        _shade(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _kPhotoNavy.withValues(alpha: 0.45),
            _kPhotoNavy.withValues(alpha: 0),
            _kPhotoNavy.withValues(alpha: 0),
            _kPhotoNavy.withValues(alpha: 0.85),
            _kPhotoNavy,
          ],
          stops: goals
              ? const [0, 0.16, 0.55, 0.8, 1]
              : const [0, 0.16, 0.66, 0.86, 1],
        ),
        Positioned(
          top: 14,
          left: 14,
          right: 14,
          child: Row(
            children: [
              PosterLogo(
                url: data.leagueLogo,
                name: data.leagueName,
                size: st.pick(30, 26),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PosterText(
                      data.leagueName.trim().trUpper,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PosterLook.bodyOf(
                        context,
                        _cond(
                          st.pick(12.5, 11.5),
                          Colors.white,
                          italic: true,
                          ls: 0.6,
                        ),
                      ).copyWith(shadows: _kPhotoShadow),
                    ),
                    const SizedBox(height: 2),
                    PosterText(
                      [
                        weekText,
                        data.dateText.trUpper,
                      ].where((e) => e.trim().isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PosterLook.bodyOf(
                        context,
                        _rubik(
                          st.pick(8.5, 8),
                          pal.sub,
                          FontWeight.w700,
                          ls: 1.4,
                        ),
                      ).copyWith(shadows: _kPhotoShadow),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 8,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: ClipPath(
                  clipper: _TagClipper(),
                  child: Container(
                    color: _kPhotoGold,
                    padding: const EdgeInsets.fromLTRB(12, 3, 18, 3),
                    child: PosterText(
                      'MAÇ SONUCU',
                      style: PosterLook.bodyOf(
                        context,
                        GoogleFonts.russoOne(
                          fontSize: st.pick(9.5, 9),
                          color: const Color(0xFF0B1430),
                          letterSpacing: 2,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ClipPath(
                clipper: _BandClipper(),
                child: Container(
                  height: st.pick(60, 54),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [pal.g3, pal.g1, pal.g3]),
                  ),
                  child: Row(
                    children: [
                      team(data.home, false),
                      score,
                      team(data.away, true),
                    ],
                  ),
                ),
              ),
              if (goals) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _PhotoGoals(
                          data.homeScorers,
                          size: st.pick(10, 9.5),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _PhotoGoals(
                          data.awayScorers,
                          size: st.pick(10, 9.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    _AppMark(size: 18, fontSize: 11),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PosterPitchText(
                        data.pitchText,
                        style: PosterLook.bodyOf(
                          context,
                          _rubik(8.5, pal.sub, FontWeight.w700, ls: 1.2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

TextStyle _scoreStyle(double size) => GoogleFonts.russoOne(
  fontSize: size,
  color: Colors.white,
  height: 1,
  shadows: _kPhotoShadow,
);

class _TagClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width - 10, s.height)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(_TagClipper old) => false;
}

class _BandClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 8)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height - 8)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(_BandClipper old) => false;
}

/// 2 · Yan Panel: fotoğraf tam; solda dar koyu panelde alt alta takımlar,
/// skor ve gol atanlar.
class PhotoPanelPoster extends _PhotoPoster {
  const PhotoPanelPoster({
    super.key,
    required super.data,
    required super.photo,
    required super.frame,
  });

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final pal = _CrossPalette.of(data.primary, data.secondary);
    final goals = goalsOn(st);
    Widget row(PosterTeam t, String score, List<PosterScorer> list) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PosterLogo(url: t.logo, name: t.name, size: 26),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PosterText(
                posterTeamName(t.name).trUpper,
                maxLines: 2,
                style: PosterLook.bodyOf(
                  context,
                  _cond(11.5, Colors.white, height: 1.05),
                ),
              ),
              if (goals && list.isNotEmpty) ...[
                const SizedBox(height: 3),
                _PhotoGoals(list, size: 8.5),
              ],
            ],
          ),
        ),
        const SizedBox(width: 4),
        PosterText(score, style: PosterLook.bodyOf(context, _scoreStyle(32))),
      ],
    );
    return Stack(
      children: [
        _photoLayer(photo, frame),
        _shade(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            _kPhotoNavy.withValues(alpha: 0.9),
            _kPhotoNavy.withValues(alpha: 0.78),
            _kPhotoNavy.withValues(alpha: 0),
          ],
          stops: const [0, 0.34, 0.54],
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 158,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            decoration: BoxDecoration(
              border: const Border(
                right: BorderSide(color: _kPhotoGold, width: 3),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  pal.g3.withValues(alpha: 0.55),
                  _kPhotoNavy.withValues(alpha: 0.2),
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Üstte turnuva logosu ve adı.
                Row(
                  children: [
                    PosterLogo(
                      url: data.leagueLogo,
                      name: data.leagueName,
                      size: 22,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: PosterText(
                        _twoLines(data.leagueName),
                        maxLines: 2,
                        style: PosterLook.bodyOf(
                          context,
                          _cond(9, pal.sub, italic: true, height: 1.05),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (weekText.isNotEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: PosterText(
                      weekText,
                      maxLines: 1,
                      style: PosterLook.bodyOf(
                        context,
                        _rubik(8, _kPhotoGold, FontWeight.w800, ls: 2),
                      ),
                    ),
                  ),
                const SizedBox(height: 3),
                PosterText(
                  'MAÇ\nSONUCU',
                  style: PosterLook.bodyOf(
                    context,
                    GoogleFonts.russoOne(
                      fontSize: st.pick(24, 21),
                      color: Colors.white,
                      height: 0.95,
                    ),
                  ),
                ),
                SizedBox(height: st.pick(16, 10)),
                row(data.home, homeScore, data.homeScorers),
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  color: Colors.white.withValues(alpha: 0.18),
                ),
                row(data.away, awayScore, data.awayScorers),
                const Spacer(),
                // Altta uygulama imzası (üstteki turnuva satırından büyük).
                Align(
                  alignment: Alignment.centerLeft,
                  child: _AppMark(size: 26, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 3 · Skor Rozeti: fotoğraf neredeyse bütünüyle açık; sol üstte TV skor
/// rozeti, altta ince gol şeridi ve imza.
class PhotoBugPoster extends _PhotoPoster {
  const PhotoBugPoster({
    super.key,
    required super.data,
    required super.photo,
    required super.frame,
  });

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final pal = _CrossPalette.of(data.primary, data.secondary);
    final goals = goalsOn(st);
    final h = data.homeScore ?? 0, a = data.awayScore ?? 0;
    Widget bugRow(PosterTeam t, String score, bool winner, bool first) =>
        Container(
          decoration: first
              ? null
              : BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(7, 4, 6, 4),
                  child: PosterLogo(url: t.logo, name: t.name, size: 20),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PosterText(
                        posterTeamName(t.name).trUpper,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PosterLook.bodyOf(
                          context,
                          _cond(12.5, Colors.white, ls: 0.5),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 30,
                  alignment: Alignment.center,
                  color: winner ? _kPhotoGold : pal.g1,
                  child: PosterText(
                    score,
                    style: PosterLook.bodyOf(
                      context,
                      GoogleFonts.russoOne(
                        fontSize: 16,
                        height: 1,
                        color: winner ? const Color(0xFF0B1430) : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    Widget line(PosterTeam t, List<PosterScorer> list) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: PosterLogo(url: t.logo, name: t.name, size: 13),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                for (final (i, s) in list.indexed) ...[
                  if (i > 0) const TextSpan(text: '  ·  '),
                  TextSpan(text: _nbsp(s.full)),
                  ...posterScorerTail(
                    s,
                    PosterOptions.of(context),
                    size: 13,
                    ballColor: _kPhotoGold,
                    minuteStyle: const TextStyle(
                      color: _kPhotoGold,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ],
            ),
            style: PosterLook.bodyOf(
              context,
              _rubik(st.pick(10, 9.5), Colors.white, FontWeight.w700),
            ).copyWith(height: 1.3, shadows: _kPhotoShadow),
          ),
        ),
      ],
    );
    return Stack(
      children: [
        _photoLayer(photo, frame),
        _shade(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.35),
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0),
            const Color(0xE0040916),
          ],
          stops: goals ? const [0, 0.26, 0.66, 1] : const [0, 0.26, 0.8, 1],
        ),
        // Rozet en uzun takım adı kadar genişler (en az 160, en çok afiş
        // genişliğinin ~%80'i; daha uzun ad yine kısaltılır).
        Positioned(
          top: 12,
          left: 12,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: 160,
              maxWidth: st.format.size.width * 0.8,
            ),
            child: IntrinsicWidth(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xDB060E22),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  boxShadow: const [
                    BoxShadow(color: Color(0x59000000), blurRadius: 16),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    bugRow(data.home, '$h', h > a, true),
                    bugRow(data.away, '$a', a > h, false),
                    Container(
                      color: pal.g2,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      child: PosterText(
                        [
                          'MAÇ SONUCU',
                          roundText,
                        ].where((e) => e.isNotEmpty).join(' · '),
                        maxLines: 1,
                        style: PosterLook.bodyOf(
                          context,
                          _rubik(7.5, Colors.white, FontWeight.w800, ls: 1.6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (goals) ...[
                if (data.homeScorers.isNotEmpty)
                  line(data.home, data.homeScorers),
                if (data.homeScorers.isNotEmpty && data.awayScorers.isNotEmpty)
                  const SizedBox(height: 3),
                if (data.awayScorers.isNotEmpty)
                  line(data.away, data.awayScorers),
                const SizedBox(height: 6),
              ],
              Container(
                padding: const EdgeInsets.only(top: 5),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    _AppMark(size: 18, fontSize: 11),
                    const Spacer(),
                    PosterLogo(
                      url: data.leagueLogo,
                      name: data.leagueName,
                      size: 16,
                    ),
                    const SizedBox(width: 5),
                    PosterText(
                      data.leagueName.trim().trUpper,
                      style: PosterLook.bodyOf(
                        context,
                        _cond(9.5, pal.sub, italic: true),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
