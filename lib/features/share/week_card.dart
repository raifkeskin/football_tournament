part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Hafta sonuçları haber kartı görseli (2026-12-24)
//
// Ana sayfa ve Haberler kartına tam oturan yatay görsel (540 × 264 birim).
// Turnuvanın "Haftanın Sonuçları" tasarımının ailesiyle çizilir: zemin,
// renkler, yazı tipleri ve maç satırı o ailenin afişindeki gibi. Tarih ve
// saha yazılmaz; maçlar tek listede (çoksa iki sütun). Afiş kırpılmaz,
// kart oranında ayrı çizilir.
// ---------------------------------------------------------------------------

/// Hafta sonuçları kart görseli.
class WeekResultsCardPoster extends StatelessWidget {
  const WeekResultsCardPoster({
    super.key,
    required this.data,
    required this.design,
    required this.week,
    this.template,
  });

  /// Çizim ölçüsü (kartın görsel alanı ≈ 2,05 : 1).
  static const size = Size(540, 264);

  final FixturePosterData data;

  /// Afiş Yönetimi seçimi: 'template' ([template]), 'cross', 'pill',
  /// 'classic'.
  final String design;
  final PosterTemplate? template;
  final int week;

  /// Ailenin anahtarı: dalga, forma, bolme, capraz, hap, klasik.
  String get look {
    final t = template;
    if (design == 'template' && t != null) {
      return kStyledTemplateStyles.contains(t.look) ? t.look : 'capraz';
    }
    return switch (design) {
      'pill' => 'hap',
      'classic' => 'klasik',
      _ => 'capraz',
    };
  }

  @override
  Widget build(BuildContext context) {
    final matches = [for (final d in data.days) ...d.matches];
    final l = look;
    final styled = {'dalga', 'forma', 'bolme'}.contains(l) && template != null;
    final _CardLook c = styled
        ? _StyledCardLook(template!, data, l)
        : switch (l) {
            'hap' => _PillCardLook(),
            'klasik' => _ClassicCardLook(),
            _ => _CrossCardLook(_CrossPalette.of(data.primary, data.secondary)),
          };
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: SizedBox.fromSize(
        size: size,
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fill(child: c.background(size)),
              Padding(
                padding: c.pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 50, child: _header(c)),
                    const SizedBox(height: 12),
                    Expanded(child: _body(c, matches)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(_CardLook c) => Row(
    children: [
      PosterLogo(url: data.leagueLogo, name: data.leagueName, size: 50),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _FitText(
              c.title,
              style: c.titleStyle(26),
              maxSize: 26,
              minSize: 14,
              maxLines: 1,
              align: TextAlign.left,
            ),
            const SizedBox(height: 4),
            Text(
              '$week. HAFTA',
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: c.weekStyle(14),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _body(_CardLook c, List<PosterMatch> ms) => LayoutBuilder(
    builder: (context, box) {
      if (ms.isEmpty) return const SizedBox.shrink();
      final cols = c.columns(ms.length);
      final rows = (ms.length / cols).ceil();
      const gapY = 6.0, gapX = 10.0;
      final h = math.min(c.maxRowH, (box.maxHeight - gapY * (rows - 1)) / rows);
      final w = (box.maxWidth - gapX * (cols - 1)) / cols;
      final k = h / c.maxRowH;
      return Column(
        children: [
          for (var r = 0; r < rows; r++) ...[
            if (r > 0) const SizedBox(height: gapY),
            SizedBox(
              height: h,
              child: Row(
                children: [
                  for (var ci = 0; ci < cols; ci++) ...[
                    if (ci > 0) const SizedBox(width: gapX),
                    SizedBox(
                      width: w,
                      child: r * cols + ci < ms.length
                          ? c.row(ms[r * cols + ci], k, cols > 1)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Ailenin kart parçaları: zemin, başlık, maç satırı.
abstract class _CardLook {
  String get title => 'HAFTANIN SONUÇLARI';
  EdgeInsets get pad => const EdgeInsets.fromLTRB(20, 16, 20, 16);
  Widget background(Size size);
  TextStyle titleStyle(double size);
  TextStyle weekStyle(double size);

  /// Satırın en büyük yüksekliği (k = 1).
  double get maxRowH => 40;

  /// Sütun sayısı: 4 maça kadar tek sütun.
  int columns(int n) => n <= 4 ? 1 : 2;

  Widget row(PosterMatch m, double k, bool narrow);

  static String mid(PosterMatch m) => m.postponed
      ? m.offText
      : (m.score?.replaceAll(' - ', ' – ').replaceAll('-', '–') ??
            m.time.replaceAll('.', ':'));

  static String name(String n) => posterTeamName(n).trUpper;
}

// --------------------------------------------------- Dalga · Forma · Bölme
class _StyledCardLook extends _CardLook {
  _StyledCardLook(this.t, FixturePosterData data, this.look)
    : pal = _SPal.of(t, data.primary, data.secondary) {
    s = _StyledCtx(
      t: t,
      pal: pal,
      u: 1,
      d: _TplData(
        leagueName: data.leagueName,
        leagueLogo: data.leagueLogo,
        title: 'HAFTANIN SONUÇLARI',
        subtitle: data.subtitle,
        primary: data.primary,
        secondary: data.secondary,
        sponsors: const [],
        list: data,
      ),
      kind: 'list',
      st: const PosterStyle(format: PosterFormat.post),
    );
  }

  final PosterTemplate t;
  final String look;
  final _SPal pal;
  late final _StyledCtx s;

  // Forma: sol şerit ve sağ forma çizgileri kartta yarım ölçekte; içerik
  // aralarında kalır.
  @override
  EdgeInsets get pad =>
      look == 'forma' ? const EdgeInsets.fromLTRB(60, 16, 34, 16) : super.pad;

  @override
  Widget background(Size size) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: pal.base),
      if (look == 'forma')
        CustomPaint(painter: _StyledBgPainter(look, pal, 0.5))
      else
        // Süsler gönderi oranındaki afişteki gibi; kart üst kısmını gösterir.
        OverflowBox(
          alignment: Alignment.topCenter,
          maxHeight: size.width * 1.25,
          child: SizedBox(
            width: size.width,
            height: size.width * 1.25,
            child: CustomPaint(painter: _StyledBgPainter(look, pal, 1)),
          ),
        ),
    ],
  );

  @override
  TextStyle titleStyle(double size) => s.disp(size, Colors.white, h: 1);

  @override
  TextStyle weekStyle(double size) => s.body(size, pal.accent, ls: 2.2);

  @override
  double get maxRowH => look == 'forma' ? 66 : 40;

  @override
  int columns(int n) =>
      look == 'forma' ? (n <= 2 ? 1 : (n <= 6 ? 2 : 3)) : super.columns(n);

  Widget _name(String v, TextAlign a, double size, Color c) => Expanded(
    child: s.fit(
      _CardLook.name(v),
      s.body(size, c, h: 1.05),
      lines: 1,
      align: a,
    ),
  );

  @override
  Widget row(PosterMatch m, double k, bool narrow) => switch (look) {
    'forma' => _forma(m, k),
    'bolme' => _bolme(m, k, narrow),
    _ => _dalga(m, k, narrow),
  };

  /// Dalga: beyaz kart, vurgu renginde skor kutusu.
  Widget _dalga(PosterMatch m, double k, bool narrow) {
    final p = pal;
    final scored = m.score != null;
    final logo = 26 * k;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10 * k),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9 * k),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 12 * k,
            offset: Offset(0, 4 * k),
          ),
        ],
      ),
      child: Row(
        children: [
          _name(m.homeName, TextAlign.right, 14 * k, p.card),
          SizedBox(width: 7 * k),
          s.logo(m.homeLogo, m.homeName, logo),
          SizedBox(width: 7 * k),
          Container(
            width: (narrow ? 50 : 62) * k,
            height: 28 * k,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scored ? p.accent : p.navy,
              borderRadius: BorderRadius.circular(7 * k),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _scoreWithTag(
                Text(
                  _CardLook.mid(m),
                  textScaler: TextScaler.noScaling,
                  style: s.disp(20 * k, scored ? p.navy : p.accent),
                ),
                m.postponed ? null : m.tag,
                s.disp(20 * k, scored ? p.navy : p.accent),
              ),
            ),
          ),
          SizedBox(width: 7 * k),
          s.logo(m.awayLogo, m.awayName, logo),
          SizedBox(width: 7 * k),
          _name(m.awayName, TextAlign.left, 14 * k, p.card),
        ],
      ),
    );
  }

  /// Forma: skor tabelası gibi iki satır (ev / deplasman), kazanan parlak.
  Widget _forma(PosterMatch m, double k) {
    final p = pal;
    final (hs, aws) = _scorePair(m.score);
    final scored = hs != null && aws != null;
    Widget line(String name, String logo, int? sc, bool bright, [String? tag]) {
      final col = bright ? Colors.white : Colors.white.withValues(alpha: 0.62);
      return Expanded(
        child: Row(
          children: [
            s.logo(logo, name, 24 * k),
            SizedBox(width: 8 * k),
            _name(name, TextAlign.left, 15 * k, col),
            if (tag != null) ...[
              SizedBox(width: 6 * k),
              Text(
                tag,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: s
                    .disp(11 * k, p.accent)
                    .copyWith(letterSpacing: 1.2 * k),
              ),
              SizedBox(width: 6 * k),
            ],
            if (sc != null)
              SizedBox(
                width: 26 * k,
                child: Text(
                  '$sc',
                  textAlign: TextAlign.right,
                  textScaler: TextScaler.noScaling,
                  style: s.disp(25 * k, bright ? p.accent : col),
                ),
              ),
          ],
        ),
      );
    }

    final lines = Column(
      children: [
        line(m.homeName, m.homeLogo, hs, !scored || hs >= aws),
        line(
          m.awayName,
          m.awayLogo,
          aws,
          !scored || aws >= hs,
          scored ? m.tag : null,
        ),
      ],
    );
    return Container(
      padding: EdgeInsets.symmetric(vertical: 4 * k),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
      ),
      child: scored
          ? lines
          : Row(
              children: [
                Expanded(child: lines),
                SizedBox(width: 8 * k),
                Container(
                  color: p.accent,
                  padding: EdgeInsets.symmetric(
                    horizontal: 6 * k,
                    vertical: 3 * k,
                  ),
                  child: Text(
                    _CardLook.mid(m),
                    textScaler: TextScaler.noScaling,
                    style: s.disp(18 * k, p.navy),
                  ),
                ),
              ],
            ),
    );
  }

  /// Bölme: çizgili satır, vurgu renginde (oynanmamışta çerçeve) skor.
  Widget _bolme(PosterMatch m, double k, bool narrow) {
    final p = pal;
    final scored = m.score != null;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
        ),
      ),
      child: Row(
        children: [
          _name(m.homeName, TextAlign.right, 14 * k, Colors.white),
          SizedBox(width: 7 * k),
          s.logo(m.homeLogo, m.homeName, 28 * k),
          SizedBox(width: 7 * k),
          Container(
            width: (narrow ? 52 : 64) * k,
            height: 28 * k,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scored ? p.accent : null,
              border: scored ? null : Border.all(color: p.accent, width: 2),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _scoreWithTag(
                Text(
                  _CardLook.mid(m),
                  textScaler: TextScaler.noScaling,
                  style: s.disp(19 * k, scored ? p.navy : p.accent),
                ),
                m.postponed ? null : m.tag,
                s.disp(19 * k, scored ? p.navy : p.accent),
              ),
            ),
          ),
          SizedBox(width: 7 * k),
          s.logo(m.awayLogo, m.awayName, 28 * k),
          SizedBox(width: 7 * k),
          _name(m.awayName, TextAlign.left, 14 * k, Colors.white),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Çapraz
class _CrossCardLook extends _CardLook {
  _CrossCardLook(this.pal);

  final _CrossPalette pal;

  @override
  String get title => 'MAÇ SONUÇLARI';

  @override
  Widget background(Size size) {
    Widget stripe(double left, double top, double w, Color c) => Positioned(
      left: size.width * left,
      top: size.height * top,
      width: size.width * w,
      height: size.height * 2.2,
      child: Transform.rotate(
        angle: math.pi / 4,
        child: ColoredBox(color: c),
      ),
    );
    return DecoratedBox(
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
          stripe(0.72, -0.9, 0.08, pal.s2.withValues(alpha: 0.55)),
          stripe(0.84, -0.9, 0.035, pal.s1.withValues(alpha: 0.5)),
          stripe(-0.12, 0.1, 0.05, pal.s3.withValues(alpha: 0.6)),
        ],
      ),
    );
  }

  @override
  TextStyle titleStyle(double size) => GoogleFonts.russoOne(
    fontSize: size,
    color: Colors.white,
    letterSpacing: 1,
    height: 1,
  );

  @override
  TextStyle weekStyle(double size) =>
      _rubik(size, pal.sub, FontWeight.w800, ls: 1.4);

  @override
  Widget row(PosterMatch m, double k, bool narrow) {
    final bg = m.postponed || m.cancelled
        ? const Color(0xFF6B6F7A)
        : m.score != null
        ? pal.g2
        : pal.head;
    final style = _rubik(13 * k, pal.ink, FontWeight.w700);
    Widget side(String name, String logo, bool home) => Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 7 * k),
        child: Row(
          mainAxisAlignment: home
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (!home) ...[
              PosterLogo(url: logo, name: name, size: 24 * k),
              SizedBox(width: 6 * k),
            ],
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: home ? Alignment.centerRight : Alignment.centerLeft,
                child: Text(
                  _CardLook.name(name),
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: style,
                ),
              ),
            ),
            if (home) ...[
              SizedBox(width: 6 * k),
              PosterLogo(url: logo, name: name, size: 24 * k),
            ],
          ],
        ),
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(7 * k),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 10 * k,
            offset: Offset(0, 3 * k),
          ),
        ],
      ),
      child: Row(
        children: [
          side(m.homeName, m.homeLogo, true),
          Container(
            width: (narrow ? 50 : 64) * k,
            color: bg,
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _scoreWithTag(
                Text(
                  _CardLook.mid(m).replaceAll('–', '-'),
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: GoogleFonts.russoOne(
                    fontSize: 19 * k,
                    color: Colors.white,
                    height: 1,
                  ),
                ),
                m.postponed ? null : m.tag,
                GoogleFonts.russoOne(
                  fontSize: 19 * k,
                  color: Colors.white,
                  height: 1,
                ),
              ),
            ),
          ),
          side(m.awayName, m.awayLogo, false),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- Hap
class _PillCardLook extends _CrossCardLook {
  _PillCardLook() : super(_CrossPalette.original);

  @override
  String get title => 'MAÇ SONUÇLARI';

  @override
  Widget background(Size size) => const ColoredBox(color: _kNavy);

  @override
  TextStyle weekStyle(double size) =>
      _rubik(size, _kCoral, FontWeight.w800, ls: 1.4);

  @override
  Widget row(PosterMatch m, double k, bool narrow) {
    final style = _rubik(13 * k, _kPlum, FontWeight.w700);
    Widget side(String name, String logo, bool home) => Expanded(
      child: Row(
        mainAxisAlignment: home
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!home) PosterLogo(url: logo, name: name, size: 24 * k),
          SizedBox(width: 6 * k),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _CardLook.name(name),
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
          ),
          SizedBox(width: 6 * k),
          if (home) PosterLogo(url: logo, name: name, size: 24 * k),
        ],
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10 * k),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          side(m.homeName, m.homeLogo, true),
          Container(
            width: (narrow ? 50 : 62) * k,
            margin: EdgeInsets.symmetric(horizontal: 6 * k),
            padding: EdgeInsets.symmetric(vertical: 3 * k),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _kCoral,
              borderRadius: BorderRadius.circular(999),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _scoreWithTag(
                Text(
                  _CardLook.mid(m),
                  textScaler: TextScaler.noScaling,
                  style: GoogleFonts.russoOne(
                    fontSize: 18 * k,
                    color: Colors.white,
                  ),
                ),
                m.postponed ? null : m.tag,
                GoogleFonts.russoOne(fontSize: 18 * k, color: Colors.white),
              ),
            ),
          ),
          side(m.awayName, m.awayLogo, false),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Klasik
class _ClassicCardLook extends _PillCardLook {
  static const _navy = Color(0xFF0A1A3F);
  static const _gold = Color(0xFFF2C14E);

  @override
  String get title => 'MAÇ SONUÇLARI';

  @override
  Widget background(Size size) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF13285E), _navy],
      ),
    ),
  );

  @override
  TextStyle titleStyle(double size) => _cond(size, Colors.white);

  @override
  TextStyle weekStyle(double size) =>
      _rubik(size, _gold, FontWeight.w800, ls: 1.4);
}
