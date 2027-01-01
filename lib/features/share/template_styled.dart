part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Biçimli sunucu tasarımları: Dalga, Forma, Bölme
//
// Bu aileler alan (zone) yerleşimiyle çizilemeyecek kadar biçimli; görünüm
// kodda, renkler / yazı tipi / hangi türleri çizdiği sunucudaki
// `poster_templates` satırında (`style`, `font`, `colors`, `use_theme`,
// `layouts_v2`). Turnuva renkleri seçiliyse zemin ana renkten, vurgu ikinci
// renkten gelir. Eski sürümler `layouts_v2`'yi okumadığı için bu tasarımları
// görmez (turnuvanın genel tasarımına ya da kodlu afişe düşer).
//
// Ölçü birimi: 540 genişlikli tuvalin pikseli (`u`); hikâyede fazla yükseklik
// boşluklara dağılır. Çok maçlı afişlerde satırlar orantılı küçülür.
// ---------------------------------------------------------------------------

/// Biçimli tasarım anahtarları (`spec.style`).
const kStyledTemplateStyles = {'dalga', 'forma', 'bolme', 'capraz', 'hap'};

/// Kodlu ailelerin (Çapraz, Hap) eksik türleri: ailenin çerçevesi + genel
/// tür içeriği ([_StyledMore]).
const kShellTemplateStyles = {'capraz', 'hap'};

/// Biçimli tasarımın renkleri.
class _SPal {
  const _SPal({
    required this.base,
    required this.l1,
    required this.l2,
    required this.l3,
    required this.navy,
    required this.deep,
    required this.accent,
    required this.card,
    required this.soft,
  });

  /// Zemin (turnuvanın ana rengi).
  final Color base;

  /// Zeminden biraz açık tonlar (süs katmanları).
  final Color l1, l2, l3;

  /// Koyu bantlar ve vurgu üstündeki yazı.
  final Color navy;
  final Color deep;
  final Color accent;

  /// Beyaz kart üstündeki yazı.
  final Color card;

  /// Zemin üstünde soluk etiket.
  final Color soft;

  static _SPal of(PosterTemplate t, Color? primary, Color? secondary) {
    if (t.look == 'capraz') {
      final c = _CrossPalette.of(primary, secondary);
      return _SPal(
        base: c.g2,
        l1: c.g1,
        l2: c.s1,
        l3: c.s2,
        navy: c.head,
        deep: c.g4,
        accent: c.lead,
        card: c.ink,
        soft: c.sub,
      );
    }
    if (t.look == 'hap') {
      return const _SPal(
        base: _kNavy,
        l1: Color(0xFF16214F),
        l2: Color(0xFF1C2A60),
        l3: Color(0xFF26356F),
        navy: Color(0xFF080E2C),
        deep: Color(0xFF050920),
        accent: _kCoral,
        card: _kNavy,
        soft: Color(0xFFC9CFE3),
      );
    }
    final theme = t.useTheme && primary != null;
    final b0 = theme ? primary : t.bg;
    // Çok açık ana renk beyaz yazıyı okutmaz: koyulaşır.
    var base = b0;
    var k = 0.0;
    while (base.computeLuminance() > 0.18 && k < 0.8) {
      k += 0.1;
      base = Color.lerp(b0, Colors.black, k)!;
    }
    final a0 = theme ? (secondary ?? t.accent) : t.accent;
    var accent = a0;
    var a = 0.0;
    while (_TplPalette._contrast(accent, base) < 3 && a < 0.9) {
      a += 0.15;
      accent = Color.lerp(a0, Colors.white, a)!;
    }
    Color lt(double v) => Color.lerp(base, Colors.white, v)!;
    Color dk(double v) => Color.lerp(base, Colors.black, v)!;
    return _SPal(
      base: base,
      l1: lt(0.05),
      l2: lt(0.09),
      l3: lt(0.18),
      navy: dk(0.33),
      deep: dk(0.5),
      accent: accent,
      card: dk(0.4),
      soft: lt(0.78),
    );
  }
}

/// Ailenin görünüşü (kodla çizilen afişlere aile dokunuşu: yazı tipi,
/// vurgu, koyu bant, zemin süsü). Renkler ailenin kuralıyla turnuvanın
/// renklerinden. Şimdilik Dalga ve Çapraz; diğer aileler (ve Klasik) null:
/// afişler bugünkü gibi.
PosterLook? posterLookFor(
  PosterFamily? family, {
  PosterTemplate? template,
  Color? primary,
  Color? secondary,
}) {
  switch (family) {
    case PosterFamily.cross:
      final c = _CrossPalette.of(primary, secondary);
      return PosterLook(
        style: 'capraz',
        base: c.g2,
        l1: c.g1,
        l2: c.s1,
        l3: c.s2,
        navy: c.head,
        deep: c.g4,
        accent: c.lead,
        soft: c.sub,
        gradient: [c.g1, c.g2, c.g3, c.g4],
        stripes: [c.s1, c.s2, c.s3, c.s4],
        // Çapraz maç ve fikstür afişlerinin başlık yazı tipi.
        font: (text, size, color) => GoogleFonts.russoOne(
          fontSize: size,
          color: color,
          letterSpacing: 1,
        ),
        fontScale: 0.86,
        // Gövde: köşeli Chakra Petch (Russo One ile aynı aile havası).
        body: (s) => GoogleFonts.chakraPetch(
          textStyle: s.copyWith(fontWeight: FontWeight.w700),
        ),
        bodyScale: 0.84,
      );
    case PosterFamily.dalga:
      final t = template;
      if (t == null || t.look != 'dalga') return null;
      final p = _SPal.of(t, primary, secondary);
      return PosterLook(
        style: 'dalga',
        base: p.base,
        l1: p.l1,
        l2: p.l2,
        l3: p.l3,
        navy: p.navy,
        deep: p.deep,
        accent: p.accent,
        soft: p.soft,
        gradient: [p.base, Color.lerp(p.base, p.navy, 0.6)!],
        stripes: [p.l3, p.l2, p.navy, p.deep],
        font: (text, size, color) => t.style(size, color, w: FontWeight.w400),
        fontScale: 0.92,
        // Gövde: Anton'un yanında dar, uzun Oswald.
        body: (s) => GoogleFonts.oswald(
          textStyle: s.copyWith(fontWeight: FontWeight.w600),
        ),
        bodyScale: 0.86,
      );
    default:
      return null;
  }
}

/// Turnuvanın ailesinin görünüşü (aile seçilmemişse, Klasik'te ya da
/// henüz dokunuşu olmayan ailede null: afişler bugünkü gibi).
Future<PosterLook?> posterLookForLeague(
  String? leagueId, {
  Color? primary,
  Color? secondary,
}) async {
  final family = await PosterDesignPrefs.familyFor(leagueId);
  if (family == null) return null;
  // Renk verilmediyse turnuvanın renkleri okunur (Sana Özel kartı gibi
  // rengi elinde olmayan yerler).
  if (primary == null && secondary == null) {
    try {
      final r = await Supabase.instance.client
          .from('leagues')
          .select('theme_primary, theme_secondary')
          .eq('id', leagueId!)
          .maybeSingle();
      primary = parseHexColor(r?['theme_primary']?.toString());
      secondary = parseHexColor(r?['theme_secondary']?.toString());
    } catch (_) {}
  }
  final key = family.templateKey;
  final t = key == null ? null : await PosterTemplates.byKey(key);
  t?.warm();
  final look = posterLookFor(
    family,
    template: t,
    primary: primary,
    secondary: secondary,
  );
  // Gövde yazı tipini önceden indir (afiş ilk çizimde doğru görünsün).
  look?.body(const TextStyle(fontSize: 12));
  return look;
}

/// "2026 Sezonu · 11. Hafta · B Grubu" → hafta ("11. HAFTA", 11) ve kalan
/// satır ("2026 SEZONU · B GRUBU").
({String week, int? weekNo, String season}) _styledSub(String subtitle) {
  final re = RegExp(r'^(\d+)\s*\.?\s*hafta$', caseSensitive: false);
  String week = '';
  int? no;
  final rest = <String>[];
  for (final raw in subtitle.split('·')) {
    final p = raw.trim();
    if (p.isEmpty) continue;
    final m = re.firstMatch(p);
    if (m != null && week.isEmpty) {
      no = int.tryParse(m.group(1)!);
      week = '$no. HAFTA';
    } else {
      rest.add(p.trUpper);
    }
  }
  return (week: week, weekNo: no, season: rest.join(' · '));
}

/// "3 - 1" → (3, 1).
(int?, int?) _scorePair(String? s) {
  final p = (s ?? '').split(RegExp(r'[-–]')).map((e) => e.trim()).toList();
  if (p.length != 2) return (null, null);
  return (int.tryParse(p[0]), int.tryParse(p[1]));
}

class _StyledPoster extends StatelessWidget {
  const _StyledPoster({required this.t, required this.kind, required this.d});

  final PosterTemplate t;
  final String kind;
  final _TplData d;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = _posterArea(context, st.format.size);
    final u = size.width / 540;
    final pal = _SPal.of(t, d.primary, d.secondary);
    final spH = d.sponsors.isEmpty
        ? 0.0
        : PosterSponsorBand.heightOf(st, d.sponsors) + st.pick(26, 18);
    final area = Size(size.width, size.height - spH);
    final s = _StyledCtx(t: t, pal: pal, u: u, d: d, kind: kind, st: st);
    if (kShellTemplateStyles.contains(t.look)) return _shell(context, s);
    final Widget body = switch (t.look) {
      'forma' => _FormaBody(s: s),
      'bolme' => _BolmeBody(s: s),
      _ => _DalgaBody(s: s),
    };
    return SizedBox(
      width: size.width,
      height: size.height,
      child: ClipRect(
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: pal.base)),
            Positioned.fill(
              child: CustomPaint(painter: _StyledBgPainter(t.look, pal, u)),
            ),
            Positioned(
              left: 0,
              top: 0,
              width: area.width,
              height: area.height,
              child: body,
            ),
            if (d.sponsors.isNotEmpty)
              Positioned(
                left: st.pick(18, 14),
                right: st.pick(18, 14),
                bottom: st.pick(18, 12),
                child: PosterSponsorBand(sponsors: d.sponsors),
              ),
          ],
        ),
      ),
    );
  }
}

extension on _StyledPoster {
  /// Çapraz / Hap çerçevesi: ailenin kodlu afişlerindeki zemin ve başlık,
  /// ortada genel tür içeriği.
  Widget _shell(BuildContext context, _StyledCtx s) {
    final st = s.st;
    // Başlık iki satır: en uzun satır sığmazsa küçülür.
    final words = s.title.trim().split(RegExp(r'\s+'));
    final lines = words.length < 2
        ? [s.title.trim()]
        : [
            words.sublist(0, (words.length / 2).ceil()).join(' '),
            words.sublist((words.length / 2).ceil()).join(' '),
          ];
    final longest = lines.fold<int>(0, (a, l) => math.max(a, l.length));
    final title = lines.join('\n');
    // Ankette soru içerikte; başlığın altında tekrar edilmez.
    final subtitle = kind == 'poll' ? '' : d.subtitle;
    Widget body(BoxConstraints box) => SizedBox(
      width: box.maxWidth,
      height: box.maxHeight,
      child: _StyledMore(s: s),
    );
    if (t.look == 'hap') {
      return _pillShell(
        context,
        st: st,
        title: title,
        subtitle: subtitle,
        leagueLogo: d.leagueLogo,
        leagueName: d.leagueName,
        sp: _SponsorMetrics(st, d.sponsors, pill: true),
        titleSize: 38 * math.min(1.0, 8 / math.max(1, longest)),
        // Büyük harf noktaları (Ü, Ö, İ) üst satıra taşmasın.
        titleHeight: 1.18,
        body: body,
      );
    }
    final pal = _CrossPalette.of(d.primary, d.secondary);
    final lv = st.format == PosterFormat.story ? 0 : 1;
    // Orbitron'da Ğ, İ, Ş yok: başlıkta varsa Audiowide.
    final orbitron = !RegExp('[ĞİŞğış]').hasMatch(title);
    final titleStyle = orbitron
        ? GoogleFonts.orbitron(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
            height: 0.98,
          )
        : GoogleFonts.audiowide(
            color: Colors.white,
            letterSpacing: 1.5,
            height: 0.98,
          );
    return _crossShell(
      st: st,
      pal: pal,
      lv: lv,
      sp: _SponsorMetrics(st, d.sponsors, pill: false),
      header: _crossHeader(
        st,
        pal,
        lv,
        title: title,
        titleStyle: titleStyle,
        // En uzun satır başlık sütununa sığsın (harf ~0.9 em).
        titleScale: math.min(
          1.0,
          (st.format.size.width - 38 - _xl(st, _X.logoCol, lv)) /
              (math.max(1, longest) * 0.9 * _xl(st, _X.title, lv)),
        ),
        subtitle: subtitle,
        leagueLogo: d.leagueLogo,
        leagueName: d.leagueName,
      ),
      body: body,
    );
  }
}

/// Çizim bağlamı: tasarım, renkler, ölçü ve veri.
class _StyledCtx {
  _StyledCtx({
    required this.t,
    required this.pal,
    required this.u,
    required this.d,
    required this.kind,
    required this.st,
  }) : sub = _styledSub(d.subtitle);

  final PosterTemplate t;
  final _SPal pal;
  final double u;
  final _TplData d;
  final String kind;
  final PosterStyle st;
  final ({String week, int? weekNo, String season}) sub;

  bool get isMatch => kind == 'match' || kind == 'result';

  /// Genel türler (krallık, kadro, oyuncu…): [_StyledMore] çizer.
  bool get isMore => kStyledMoreKinds.contains(kind);

  /// Başlıkta gün bandı gösterilen maç (tek maç ve kadro).
  MatchCrossData? get bandMatch => isMatch || kind == 'lineup' ? d.match : null;

  /// Hikâyede listeler ve tablo en çok bu kadar büyür.
  double get grow => st.format == PosterFormat.story ? 1.25 : 1.0;
  bool get isResult => kind == 'result';
  bool get listResults => d.list?.results ?? false;

  /// Başlık yazısı (tek satır).
  String get title => switch (kind) {
    'match' => 'MAÇ GÜNÜ',
    'result' => 'MAÇ SONUCU',
    'list' => listResults ? 'HAFTANIN SONUÇLARI' : 'HAFTANIN MAÇLARI',
    'standings' => 'PUAN DURUMU',
    _ => d.title,
  };

  /// Gösterim yazı tipi (Anton / Bebas Neue / Archivo Black…).
  TextStyle disp(double size, Color c, {double ls = 0, double h = 1}) => t
      .style(size, c, w: FontWeight.w400)
      .copyWith(letterSpacing: ls, height: h);

  /// Dar gövde yazısı (Barlow Condensed).
  TextStyle body(
    double size,
    Color c, {
    FontWeight w = FontWeight.w700,
    double ls = 0,
    double h = 1,
  }) => _cond(size, c, w: w, ls: ls, height: h);

  String team(String name) => posterTeamName(name).trUpper;

  Widget logo(String url, String name, double size) =>
      PosterLogo(url: url, name: name, size: size);

  Widget league(double size) =>
      PosterLogo(url: d.leagueLogo, name: d.leagueName, size: size);

  Widget brand() => _AppMark(size: 24 * u, fontSize: 13 * u);

  /// Tek satır, sığmazsa küçülen yazı.
  Widget fit(
    String text,
    TextStyle style, {
    double? min,
    int lines = 1,
    TextAlign align = TextAlign.left,
  }) => _FitText(
    text,
    style: style,
    maxSize: style.fontSize ?? 14,
    minSize: min ?? math.max(5, (style.fontSize ?? 14) * 0.45),
    maxLines: lines,
    align: align,
  );

  /// Gün bandının tarih + saha satırı (saha sığmazsa kısalır).
  Widget dayRow(
    String date,
    String pitch,
    TextStyle dateStyle,
    TextStyle pitchStyle,
  ) {
    final p = pitch.trim();
    return Row(
      children: [
        Text(
          date.trim().trUpper,
          maxLines: 1,
          softWrap: false,
          textScaler: TextScaler.noScaling,
          style: dateStyle,
        ),
        if (p.isNotEmpty) ...[
          SizedBox(width: 10 * u),
          Expanded(child: PosterPitchText(p, style: pitchStyle)),
        ] else
          const Spacer(),
      ],
    );
  }

  /// Maç sonucundaki goller (iki sütun); yoksa boş.
  Widget scorers(Color ink, Color line, {double size = 17}) {
    final m = d.match;
    if (m == null || !st.showScorers) return const SizedBox.shrink();
    if (m.homeScorers.isEmpty && m.awayScorers.isEmpty) {
      return const SizedBox.shrink();
    }
    Widget col(List<PosterScorer> list, TextAlign align) => Text.rich(
      TextSpan(
        children: [
          for (final (i, x) in list.indexed) ...[
            if (i > 0) const TextSpan(text: '\n'),
            TextSpan(text: x.name),
            ...posterScorerTail(x, st, size: size * u, ballColor: ink),
          ],
        ],
      ),
      textAlign: align,
      textScaler: TextScaler.noScaling,
      style: body(size * u, ink, w: FontWeight.w600, h: 1.35),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topCenter,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 200 * u,
              child: col(m.homeScorers, TextAlign.right),
            ),
            Container(
              width: 1.2 * u,
              margin: EdgeInsets.symmetric(horizontal: 14 * u),
              color: line,
            ),
            SizedBox(width: 200 * u, child: col(m.awayScorers, TextAlign.left)),
          ],
        ),
      ),
    );
  }

  /// Saat ya da skor ("21:00" / "3 – 1").
  String get mid {
    final m = d.match!;
    if (m.result) {
      final (h, a) = _scorePair(m.score);
      final hs = m.homeScore ?? h;
      final aw = m.awayScore ?? a;
      if (hs != null && aw != null) return '$hs – $aw';
      return (m.score ?? '').replaceAll('-', '–');
    }
    final tm = m.time.trim();
    return (tm.isEmpty || tm == '--.--') ? '—' : tm.replaceAll('.', ':');
  }

  String get midLabel => isResult ? 'MAÇ SONU' : 'SAAT';

  String listMid(PosterMatch m) => m.postponed
      ? m.offLong
      : (m.score?.replaceAll(' - ', ' – ').replaceAll('-', '–') ??
            m.time.replaceAll('.', ':'));

  /// Haftanın maç günleri (boş günler atlanır).
  List<PosterDay> get days =>
      (d.list?.days ?? const []).where((x) => x.matches.isNotEmpty).toList();

  String get byes =>
      (d.list?.byes ?? const []).map((b) => team(b.name)).join(', ');
}

// ---------------------------------------------------------------------------
// Zemin süsleri
// ---------------------------------------------------------------------------

class _StyledBgPainter extends CustomPainter {
  _StyledBgPainter(this.style, this.pal, this.u);

  final String style;
  final _SPal pal;
  final double u;

  @override
  void paint(Canvas canvas, Size size) {
    switch (style) {
      case 'forma':
        _forma(canvas, size);
      case 'bolme':
        _bolme(canvas, size);
      default:
        _dalga(canvas, size);
    }
  }

  void _dalga(Canvas canvas, Size size) {
    final h = size.height;
    // Üst süsler tuvalin üstüne, alt dalgalar altına bağlı.
    Offset tp(double x, double y) => Offset(x * u, y * u);
    Offset bt(double x, double y) => Offset(x * u, h - (675 - y) * u);
    canvas.drawCircle(tp(-60, 250), 190 * u, Paint()..color = pal.l1);
    Path curve(
      Offset Function(double, double) p,
      List<double> pts, {
      bool closeTop = false,
      bool closeBottom = false,
    }) {
      final path = Path()..moveTo(p(pts[0], pts[1]).dx, p(pts[0], pts[1]).dy);
      for (var i = 2; i + 5 < pts.length; i += 6) {
        final a = p(pts[i], pts[i + 1]);
        final b = p(pts[i + 2], pts[i + 3]);
        final c = p(pts[i + 4], pts[i + 5]);
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
      }
      if (closeTop) {
        final e = p(540, 0);
        path
          ..lineTo(e.dx, e.dy)
          ..close();
      }
      if (closeBottom) {
        path
          ..lineTo(540 * u, h)
          ..lineTo(0, h)
          ..close();
      }
      return path;
    }

    canvas.drawPath(
      curve(tp, [240, 0, 320, 90, 430, 40, 540, 130], closeTop: true),
      Paint()..color = pal.l2,
    );
    canvas.drawPath(
      curve(tp, [350, 0, 415, 55, 480, 28, 540, 76], closeTop: true),
      Paint()..color = pal.l3,
    );
    canvas.drawPath(
      curve(bt, [
        0, 540, 130, 488, 270, 585, 410, 528, //
        470, 505, 515, 514, 540, 500,
      ], closeBottom: true),
      Paint()..color = pal.navy,
    );
    canvas.drawPath(
      curve(bt, [0, 605, 150, 563, 310, 643, 540, 583], closeBottom: true),
      Paint()..color = pal.deep,
    );
    canvas.drawPath(
      curve(bt, [0, 573, 150, 520, 300, 618, 540, 546]),
      Paint()
        ..color = pal.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * u,
    );
    canvas.drawPath(
      curve(bt, [0, 591, 150, 538, 300, 636, 540, 564]),
      Paint()
        ..color = pal.accent.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * u,
    );
  }

  void _forma(Canvas canvas, Size size) {
    final h = size.height, w = size.width;
    // Sol dikey şerit + vurgu kenarı.
    canvas.drawRect(Rect.fromLTWH(0, 0, 92 * u, h), Paint()..color = pal.navy);
    canvas.drawRect(
      Rect.fromLTWH(87 * u, 0, 5 * u, h),
      Paint()..color = pal.accent,
    );
    // Sağ kenarda forma çizgileri.
    canvas.drawRect(
      Rect.fromLTWH(w - 10 * u, 0, 10 * u, h),
      Paint()..color = pal.accent,
    );
    canvas.drawRect(
      Rect.fromLTWH(w - 20 * u, 0, 4 * u, h),
      Paint()..color = pal.accent,
    );
    canvas.drawRect(
      Rect.fromLTWH(w - 42 * u, 0, 16 * u, h),
      Paint()..color = pal.l2,
    );
  }

  void _bolme(Canvas canvas, Size size) {
    // Sol altta nokta deseni.
    final dot = Paint()..color = Colors.white.withValues(alpha: 0.16);
    final step = 14 * u;
    final top = size.height - 230 * u;
    for (var y = top + step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < 300 * u; x += step) {
        canvas.drawCircle(Offset(x, y), 2.3 * u, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_StyledBgPainter old) =>
      old.style != style || old.pal.base != pal.base || old.u != u;
}

// ---------------------------------------------------------------------------
// Ortak: puan tablosu
// ---------------------------------------------------------------------------

/// Puan tablosu: # · logo · TAKIM · O G B M AV · P. Takım çoksa satırlar
/// alçalır, yazılar küçülür.
class _StyledTable extends StatelessWidget {
  const _StyledTable({
    required this.s,
    required this.ink,
    required this.zebra,
    required this.head,
    required this.rank,
    required this.points,
    required this.cols,
    required this.gap,
    required this.padX,
    this.headBg,
    this.headLine,
    this.twoLine = false,
    this.numSize = 15,
  });

  final _StyledCtx s;
  final Color ink;
  final Color zebra;
  final TextStyle head;
  final TextStyle Function(double k) rank;
  final Widget Function(int p, double k) points;

  /// Sütun genişlikleri (u): #, logo, O, G, B, M, AV, P (ad esnek).
  final List<double> cols;
  final double gap;
  final double padX;
  final Color? headBg;
  final Color? headLine;
  final bool twoLine;
  final double numSize;

  @override
  Widget build(BuildContext context) {
    final u = s.u;
    final rows = s.d.table ?? const <StandingEntry>[];
    return LayoutBuilder(
      builder: (context, box) {
        final headH = 30 * u;
        final n = math.max(1, rows.length);
        final rowH = math.min(38 * u * s.grow, (box.maxHeight - headH) / n);
        final k = rowH / (38 * u);
        Widget cell(double w, Widget child) => SizedBox(
          width: w * u,
          child: Center(child: child),
        );
        Widget txt(String v, TextStyle st) => Text(
          v,
          maxLines: 1,
          softWrap: false,
          textScaler: TextScaler.noScaling,
          style: st,
        );
        Widget line(List<Widget> c) => Row(
          children: [
            for (final (i, w) in c.indexed) ...[
              if (i > 0) SizedBox(width: gap * u),
              w,
            ],
          ],
        );
        final numSt = s.body(numSize * u * k, ink, w: FontWeight.w600);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: headH,
              padding: EdgeInsets.symmetric(horizontal: padX * u),
              decoration: BoxDecoration(
                color: headBg,
                border: headLine == null
                    ? null
                    : Border(
                        bottom: BorderSide(color: headLine!, width: 2 * u),
                      ),
              ),
              child: line([
                cell(cols[0], txt('#', head)),
                SizedBox(width: cols[1] * u),
                Expanded(child: txt('TAKIM', head)),
                for (final (i, h) in ['O', 'G', 'B', 'M', 'AV', 'P'].indexed)
                  cell(cols[i + 2], txt(h, head)),
              ]),
            ),
            for (final (i, e) in rows.indexed)
              Container(
                height: rowH,
                color: i.isOdd ? zebra : null,
                padding: EdgeInsets.symmetric(horizontal: padX * u),
                child: line([
                  cell(cols[0], txt('${i + 1}', rank(k))),
                  SizedBox(
                    width: cols[1] * u,
                    child: Center(
                      child: s.logo(
                        e.logo,
                        e.name,
                        math.min(cols[1] * u, rowH * 0.7),
                      ),
                    ),
                  ),
                  Expanded(
                    child: s.fit(
                      s.team(e.name),
                      s.body(
                        14 * u * (twoLine ? 1 : k),
                        ink,
                        w: FontWeight.w600,
                      ),
                      lines: twoLine && k > 0.75 ? 2 : 1,
                    ),
                  ),
                  cell(cols[2], txt('${e.played}', numSt)),
                  cell(cols[3], txt('${e.won}', numSt)),
                  cell(cols[4], txt('${e.drawn}', numSt)),
                  cell(cols[5], txt('${e.lost}', numSt)),
                  cell(
                    cols[6],
                    txt(
                      '${e.goalDiff > 0 ? '+' : (e.goalDiff < 0 ? '−' : '')}${e.goalDiff.abs()}',
                      numSt,
                    ),
                  ),
                  cell(cols[7], points(e.points, k)),
                ]),
              ),
          ],
        );
      },
    );
  }
}

/// Çok maçlı afişte küçültme oranı: [need] (u cinsinden doğal yükseklik)
/// [avail] piksele sığsın.
/// Hikâyede (uzun tuval) boş kalmasın diye satırlar biraz büyüyebilir.
double _shrink(double need, double avail, double u, {double max = 1}) =>
    need <= 0 ? 1 : (avail / (need * u)).clamp(0.4, max);

// ---------------------------------------------------------------------------
// A · DALGA
// ---------------------------------------------------------------------------

class _DalgaBody extends StatelessWidget {
  const _DalgaBody({required this.s});

  final _StyledCtx s;

  @override
  Widget build(BuildContext context) {
    final u = s.u, p = s.pal;
    final titlePx = switch (s.kind) {
      'match' || 'result' => 66.0,
      'standings' => 56.0,
      _ when s.isMore => 50.0,
      _ => 42.0,
    };
    final season = s.isMore && s.kind != 'poll' ? s.sub.season : '';
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              s.fit(s.title, s.disp(titlePx * u, Colors.white, h: 0.98)),
              if (s.sub.week.isNotEmpty) ...[
                SizedBox(height: 8 * u),
                Text(
                  s.sub.week,
                  textScaler: TextScaler.noScaling,
                  style: s.body(18 * u, p.accent, ls: 2.5 * u),
                ),
              ],
              if (season.isNotEmpty) ...[
                SizedBox(height: 6 * u),
                s.fit(season, s.body(14 * u, p.soft, ls: 1.2 * u)),
              ],
            ],
          ),
        ),
        SizedBox(width: 16 * u),
        s.league(84 * u),
      ],
    );
    return Stack(
      children: [
        Padding(
          // Play-Off ağacı alanı geniş ister: alt boşluk yalnız imza kadar.
          padding: EdgeInsets.fromLTRB(
            32 * u,
            30 * u,
            32 * u,
            (s.kind == 'playoff' ? 64 : 150) * u,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              SizedBox(height: 22 * u),
              Expanded(
                child: switch (s.kind) {
                  'match' || 'result' => _match(),
                  'standings' => _table(),
                  _ when s.isMore => _StyledMore(s: s),
                  _ => _list(),
                },
              ),
            ],
          ),
        ),
        Positioned(left: 32 * u, bottom: 20 * u, child: s.brand()),
      ],
    );
  }

  Widget _day(
    String date,
    String pitch,
    double k, {
    double size = 15,
    double h = 32,
  }) {
    final u = s.u, p = s.pal;
    return Container(
      height: h * u * k,
      padding: EdgeInsets.symmetric(horizontal: 12 * u * k),
      decoration: BoxDecoration(
        color: p.navy,
        borderRadius: BorderRadius.circular(9 * u * k),
      ),
      child: s.dayRow(
        date,
        pitch,
        s.disp(size * u * k, Colors.white, ls: 0.8 * u),
        s.body((size - 1) * u * k, p.accent, ls: 0.6 * u),
      ),
    );
  }

  Widget _match() {
    final u = s.u, p = s.pal, m = s.d.match!;
    Widget side(PosterTeam t) => Padding(
      padding: EdgeInsets.fromLTRB(12 * u, 20 * u, 12 * u, 14 * u),
      child: Column(
        children: [
          s.logo(t.logo, t.name, 110 * u),
          SizedBox(height: 10 * u),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: s.fit(
                s.team(t.name),
                s.body(19 * u, p.card, h: 1.05),
                lines: 2,
                align: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
    final card = Container(
      height: 200 * u,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18 * u),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 30 * u,
            offset: Offset(0, 12 * u),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: side(m.home)),
          Container(
            width: 112 * u,
            color: p.accent,
            padding: EdgeInsets.symmetric(horizontal: 6 * u),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  s.midLabel,
                  textScaler: TextScaler.noScaling,
                  style: s.body(12 * u, p.navy, ls: 2.5 * u),
                ),
                SizedBox(height: 6 * u),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    s.mid,
                    textScaler: TextScaler.noScaling,
                    style: s.disp(40 * u, p.navy),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: side(m.away)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(flex: 2),
        _day(m.dateText, m.pitchText, 1, size: 17, h: 38),
        SizedBox(height: 10 * u),
        card,
        if (s.isResult) ...[
          SizedBox(height: 14 * u),
          Flexible(flex: 6, child: s.scorers(Colors.white, p.accent)),
        ],
        const Spacer(flex: 5),
      ],
    );
  }

  Widget _list() {
    final u = s.u, p = s.pal;
    final days = s.days;
    final results = s.listResults;
    final n = days.fold<int>(0, (a, x) => a + x.matches.length);
    final need =
        days.length * 32 +
        n * 62 +
        math.max(0, days.length - 1) * 16 +
        (s.byes.isEmpty ? 0 : 26);
    return LayoutBuilder(
      builder: (context, box) {
        final k = _shrink(need.toDouble(), box.maxHeight, u, max: s.grow);
        Widget name(String v, TextAlign a) => Expanded(
          child: s.fit(
            s.team(v),
            s.body(15 * u * k, p.card, h: 1.05),
            lines: 2,
            align: a,
          ),
        );
        Widget card(PosterMatch m) {
          final scored = m.score != null;
          return Container(
            height: 54 * u * k,
            padding: EdgeInsets.symmetric(horizontal: 12 * u * k),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12 * u * k),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 20 * u * k,
                  offset: Offset(0, 8 * u * k),
                ),
              ],
            ),
            child: Row(
              children: [
                name(m.homeName, TextAlign.right),
                SizedBox(width: 8 * u),
                s.logo(m.homeLogo, m.homeName, 36 * u * k),
                SizedBox(width: 8 * u),
                Container(
                  width: 72 * u,
                  height: 36 * u * k,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: results || scored ? p.accent : p.navy,
                    borderRadius: BorderRadius.circular(8 * u * k),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _scoreWithTag(
                      Text(
                        s.listMid(m),
                        textScaler: TextScaler.noScaling,
                        style: s.disp(
                          (scored ? 23 : 20) * u * k,
                          results || scored ? p.navy : p.accent,
                        ),
                      ),
                      m.postponed ? null : m.tag,
                      s.disp(
                        (scored ? 23 : 20) * u * k,
                        results || scored ? p.navy : p.accent,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 8 * u),
                s.logo(m.awayLogo, m.awayName, 36 * u * k),
                SizedBox(width: 8 * u),
                name(m.awayName, TextAlign.left),
              ],
            ),
          );
        }

        return _fitList(
          box,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (gi, day) in days.indexed) ...[
                if (gi > 0) SizedBox(height: 16 * u * k),
                _day(day.dateText, day.pitchText, k),
                for (final m in day.matches) ...[
                  SizedBox(height: 8 * u * k),
                  card(m),
                ],
              ],
              if (s.byes.isNotEmpty) ...[
                SizedBox(height: 10 * u * k),
                s.fit(
                  'BAY: ${s.byes}',
                  s.body(
                    14 * u * k,
                    Colors.white.withValues(alpha: 0.85),
                    ls: 0.8 * u,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _table() {
    final u = s.u, p = s.pal;
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16 * u),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 30 * u,
              offset: Offset(0, 12 * u),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: _StyledTable(
          s: s,
          ink: p.card,
          zebra: Color.lerp(Colors.white, p.base, 0.07)!,
          head: s.body(12 * u, p.navy, ls: 1 * u),
          headBg: p.accent,
          rank: (k) => s.disp(16 * u * k, p.base),
          points: (v, k) => Text(
            '$v',
            textScaler: TextScaler.noScaling,
            style: s.disp(19 * u * k, p.base),
          ),
          cols: const [22, 26, 24, 24, 24, 24, 32, 34],
          gap: 6,
          padX: 12,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// B · FORMA
// ---------------------------------------------------------------------------

class _FormaBody extends StatelessWidget {
  const _FormaBody({required this.s});

  final _StyledCtx s;

  String get _side => switch (s.kind) {
    'list' => s.listResults ? 'SONUÇLAR' : 'FİKSTÜR',
    _ => s.title,
  };

  @override
  Widget build(BuildContext context) {
    final u = s.u, p = s.pal;
    final strip = Padding(
      padding: EdgeInsets.fromLTRB(0, 30 * u, 5 * u, 26 * u),
      child: Column(
        children: [
          if (s.sub.weekNo != null)
            Container(
              width: 64 * u,
              padding: EdgeInsets.fromLTRB(4 * u, 9 * u, 4 * u, 7 * u),
              color: p.accent,
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${s.sub.weekNo}.',
                      textScaler: TextScaler.noScaling,
                      style: s.disp(40 * u, p.navy, h: 0.9),
                    ),
                  ),
                  SizedBox(height: 2 * u),
                  Text(
                    'HAFTA',
                    textScaler: TextScaler.noScaling,
                    style: s.body(12 * u, p.navy, ls: 1.5 * u),
                  ),
                ],
              ),
            ),
          SizedBox(height: 16 * u),
          Expanded(
            child: RotatedBox(
              quarterTurns: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: s.fit(
                  _side,
                  s.disp(78 * u, Colors.white, ls: 1 * u, h: 1.1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Stack(
      children: [
        Positioned(left: 0, top: 0, bottom: 0, width: 92 * u, child: strip),
        Positioned(
          left: 116 * u,
          right: 60 * u,
          top: 30 * u,
          bottom: 24 * u,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  s.league(56 * u),
                  SizedBox(width: 12 * u),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        s.fit(
                          s.d.leagueName.trim().trUpper,
                          s.disp(24 * u, Colors.white, ls: 0.5 * u, h: 0.95),
                          lines: 2,
                        ),
                        if (s.sub.season.isNotEmpty && s.kind != 'poll') ...[
                          SizedBox(height: 3 * u),
                          s.fit(
                            s.sub.season,
                            s.body(
                              12 * u,
                              p.accent,
                              w: FontWeight.w600,
                              ls: 2.5 * u,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Expanded(
                child: switch (s.kind) {
                  'match' || 'result' => _match(),
                  'standings' => _table(),
                  _ when s.isMore => Padding(
                    padding: EdgeInsets.only(top: 22 * u),
                    child: _StyledMore(s: s),
                  ),
                  _ => _list(),
                },
              ),
              SizedBox(height: 12 * u),
              Align(alignment: Alignment.centerLeft, child: s.brand()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _day(String date, String pitch, double k, {bool big = false}) {
    final u = s.u, p = s.pal;
    final fs = big ? 22.0 : 19.0;
    return Container(
      padding: big
          ? EdgeInsets.fromLTRB(12 * u, 9 * u, 12 * u, 7 * u)
          : EdgeInsets.fromLTRB(10 * u, 7 * u * k, 10 * u, 5 * u * k),
      decoration: BoxDecoration(
        color: p.navy,
        border: Border(
          left: BorderSide(color: p.accent, width: 5 * u),
        ),
      ),
      child: s.dayRow(
        date,
        pitch,
        s.disp(fs * u * k, Colors.white, ls: 0.6 * u),
        s.body((fs - 5) * u * k, p.accent, ls: 0.6 * u),
      ),
    );
  }

  Widget _match() {
    final u = s.u, p = s.pal, m = s.d.match!;
    Widget team(PosterTeam t) => SizedBox(
      height: 92 * u,
      child: Row(
        children: [
          s.logo(t.logo, t.name, 92 * u),
          SizedBox(width: 14 * u),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: s.fit(
                s.team(t.name),
                s.disp(31 * u, Colors.white, h: 0.95),
                lines: 2,
              ),
            ),
          ),
        ],
      ),
    );
    final midRow = Row(
      children: [
        Container(
          color: p.accent,
          padding: EdgeInsets.fromLTRB(14 * u, 6 * u, 14 * u, 3 * u),
          child: Text(
            s.mid,
            textScaler: TextScaler.noScaling,
            style: s.disp(40 * u, p.navy),
          ),
        ),
        SizedBox(width: 12 * u),
        Expanded(
          child: Container(
            height: 2 * u,
            color: Colors.white.withValues(alpha: 0.35),
          ),
        ),
        if (!s.isResult) ...[
          SizedBox(width: 12 * u),
          Text(
            'VS',
            textScaler: TextScaler.noScaling,
            style: s.disp(30 * u, p.accent),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(flex: 3),
        _day(m.dateText, m.pitchText, 1, big: true),
        SizedBox(height: 24 * u),
        team(m.home),
        SizedBox(height: 18 * u),
        midRow,
        SizedBox(height: 18 * u),
        team(m.away),
        if (s.isResult) ...[
          SizedBox(height: 16 * u),
          Flexible(
            flex: 8,
            child: Align(
              alignment: Alignment.topLeft,
              child: s.scorers(Colors.white, p.accent, size: 16),
            ),
          ),
        ],
        const Spacer(flex: 4),
      ],
    );
  }

  Widget _list() {
    final u = s.u, p = s.pal;
    final days = s.days;
    final n = days.fold<int>(0, (a, x) => a + x.matches.length);
    final need =
        days.length * 32 +
        n * 81 +
        math.max(0, days.length - 1) * 16 +
        (s.byes.isEmpty ? 0 : 26);
    final title = Padding(
      padding: EdgeInsets.only(top: 22 * u, bottom: 12 * u),
      child: s.fit(s.title, s.disp(30 * u, Colors.white)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final k = _shrink(need.toDouble(), box.maxHeight, u, max: s.grow);
              Widget row(String name, String logo, int? sc, bool bright) {
                final col = bright
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.62);
                return SizedBox(
                  height: 32 * u * k,
                  child: Row(
                    children: [
                      s.logo(logo, name, 28 * u * k),
                      SizedBox(width: 10 * u),
                      Expanded(
                        child: s.fit(s.team(name), s.body(16 * u * k, col)),
                      ),
                      if (sc != null)
                        SizedBox(
                          width: 30 * u,
                          child: Text(
                            '$sc',
                            textAlign: TextAlign.right,
                            textScaler: TextScaler.noScaling,
                            style: s.disp(30 * u * k, bright ? p.accent : col),
                          ),
                        ),
                    ],
                  ),
                );
              }

              Widget match(PosterMatch m) {
                final (hs, aws) = _scorePair(m.score);
                final scored = hs != null && aws != null;
                final rows = Column(
                  children: [
                    row(m.homeName, m.homeLogo, hs, !scored || hs >= aws),
                    row(m.awayName, m.awayLogo, aws, !scored || aws >= hs),
                  ],
                );
                return Container(
                  padding: EdgeInsets.symmetric(vertical: 8 * u * k),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.18),
                        width: 1 * u,
                      ),
                    ),
                  ),
                  child: scored && (m.tag ?? '').isEmpty
                      ? rows
                      : scored
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            rows,
                            SizedBox(height: 3 * u * k),
                            Text(
                              m.tag!,
                              maxLines: 1,
                              textScaler: TextScaler.noScaling,
                              style: s
                                  .disp(13 * u * k, p.accent)
                                  .copyWith(letterSpacing: 1.5 * u),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: rows),
                            SizedBox(width: 12 * u),
                            Container(
                              color: p.accent,
                              padding: EdgeInsets.fromLTRB(
                                8 * u,
                                6 * u * k,
                                8 * u,
                                3 * u * k,
                              ),
                              child: Text(
                                s.listMid(m),
                                textScaler: TextScaler.noScaling,
                                style: s.disp(26 * u * k, p.navy),
                              ),
                            ),
                          ],
                        ),
                );
              }

              return _fitList(
                box,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (gi, day) in days.indexed) ...[
                      if (gi > 0) SizedBox(height: 16 * u * k),
                      _day(day.dateText, day.pitchText, k),
                      for (final m in day.matches) match(m),
                    ],
                    if (s.byes.isNotEmpty) ...[
                      SizedBox(height: 10 * u * k),
                      s.fit(
                        'BAY: ${s.byes}',
                        s.body(
                          14 * u * k,
                          Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _table() {
    final u = s.u, p = s.pal;
    return Padding(
      padding: EdgeInsets.only(top: 26 * u),
      child: Align(
        alignment: Alignment.topCenter,
        child: _StyledTable(
          s: s,
          ink: Colors.white,
          zebra: Colors.white.withValues(alpha: 0.07),
          head: s.body(11 * u, p.accent, ls: 1 * u),
          headLine: p.accent,
          rank: (k) => s.disp(20 * u * k, p.accent),
          points: (v, k) => Text(
            '$v',
            textScaler: TextScaler.noScaling,
            style: s.disp(24 * u * k, p.accent),
          ),
          cols: const [18, 24, 18, 18, 18, 18, 26, 26],
          gap: 5,
          padX: 0,
          twoLine: true,
          numSize: 14,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// C · BÖLME
// ---------------------------------------------------------------------------

class _BolmeBody extends StatelessWidget {
  const _BolmeBody({required this.s});

  final _StyledCtx s;

  @override
  Widget build(BuildContext context) {
    final u = s.u;
    final match = s.isMatch;
    final titlePx = switch (s.kind) {
      'match' || 'result' => 60.0,
      'standings' => 44.0,
      _ when s.isMore => 44.0,
      _ => 34.0,
    };
    final po = s.kind == 'playoff';
    final bandH = match
        ? 262.0
        : (s.bandMatch != null ? 238.0 : (po ? 170.0 : 196.0));
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _band(bandH, match ? 300 : 230, titlePx),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  32 * u,
                  (match ? 30 : 18) * u,
                  32 * u,
                  // Play-Off: imza alttaki Lig Masası bandında.
                  (po ? 16 : 64) * u,
                ),
                child: switch (s.kind) {
                  'match' || 'result' => _match(),
                  'standings' => _table(),
                  _ when s.isMore => _StyledMore(s: s),
                  _ => _list(),
                },
              ),
            ),
          ],
        ),
        Positioned(right: 32 * u, bottom: 22 * u, child: s.brand()),
      ],
    );
  }

  Widget _band(double height, double numPx, double titlePx) {
    final u = s.u, p = s.pal;
    final m = s.bandMatch;
    TextStyle outline() {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * u
        ..color = p.navy.withValues(alpha: 0.18);
      try {
        return GoogleFonts.getFont(
          s.t.font,
          fontSize: numPx * u,
          height: 1,
          foreground: paint,
        );
      } catch (_) {
        return GoogleFonts.archivoBlack(
          fontSize: numPx * u,
          height: 1,
          foreground: paint,
        );
      }
    }

    return Container(
      height: height * u,
      decoration: BoxDecoration(
        color: p.accent,
        border: Border(
          bottom: BorderSide(color: p.navy, width: 7 * u),
        ),
      ),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        children: [
          if (s.sub.weekNo != null)
            Positioned(
              right: -14 * u,
              top: -34 * u,
              child: Text(
                '${s.sub.weekNo}.',
                textScaler: TextScaler.noScaling,
                style: outline(),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(32 * u, 28 * u, 32 * u, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    s.league(56 * u),
                    SizedBox(width: 12 * u),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          s.fit(
                            s.d.leagueName.trim().trUpper,
                            s.disp(15 * u, p.navy),
                            lines: 2,
                          ),
                          if (s.sub.season.isNotEmpty && s.kind != 'poll') ...[
                            SizedBox(height: 3 * u),
                            s.fit(
                              s.sub.season,
                              s.body(12 * u, p.navy, ls: 2.5 * u),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 20 * u),
                s.fit(s.title, s.disp(titlePx * u, p.navy)),
                if (s.sub.week.isNotEmpty) ...[
                  SizedBox(height: 8 * u),
                  Text(
                    s.sub.week,
                    textScaler: TextScaler.noScaling,
                    style: s.body(18 * u, p.navy, ls: 2.5 * u),
                  ),
                ],
              ],
            ),
          ),
          if (m != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _day(
                m.dateText,
                m.pitchText,
                1,
                size: 16,
                pad: EdgeInsets.fromLTRB(32 * u, 11 * u, 32 * u, 10 * u),
              ),
            ),
        ],
      ),
    );
  }

  Widget _day(
    String date,
    String pitch,
    double k, {
    double size = 14,
    EdgeInsets? pad,
  }) {
    final u = s.u, p = s.pal;
    return Container(
      color: p.navy,
      padding:
          pad ?? EdgeInsets.symmetric(horizontal: 12 * u, vertical: 8 * u * k),
      child: s.dayRow(
        date,
        pitch,
        s.disp(size * u * k, Colors.white),
        s.body((size + 1) * u * k, p.accent, ls: 0.8 * u),
      ),
    );
  }

  Widget _match() {
    final u = s.u, p = s.pal, m = s.d.match!;
    Widget side(PosterTeam t) => Column(
      children: [
        s.logo(t.logo, t.name, 132 * u),
        SizedBox(height: 14 * u),
        SizedBox(
          height: 58 * u,
          child: Align(
            alignment: Alignment.topCenter,
            child: s.fit(
              s.team(t.name),
              s.disp(17 * u, Colors.white, h: 1.1),
              lines: 3,
              align: TextAlign.center,
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.grow > 1) const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: side(m.home)),
            SizedBox(
              width: 116 * u,
              child: Padding(
                padding: EdgeInsets.only(top: 44 * u),
                child: Column(
                  children: [
                    Text(
                      s.midLabel,
                      textScaler: TextScaler.noScaling,
                      style: s.body(12 * u, p.soft, ls: 2.5 * u),
                    ),
                    SizedBox(height: 6 * u),
                    Container(
                      color: p.accent,
                      padding: EdgeInsets.fromLTRB(
                        12 * u,
                        9 * u,
                        12 * u,
                        8 * u,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          s.mid,
                          textScaler: TextScaler.noScaling,
                          style: s.disp(28 * u, p.navy),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: side(m.away)),
          ],
        ),
        if (s.isResult) ...[
          SizedBox(height: 12 * u),
          Flexible(flex: 6, child: s.scorers(Colors.white, p.accent)),
        ],
        const Spacer(flex: 2),
      ],
    );
  }

  Widget _list() {
    final u = s.u, p = s.pal;
    final days = s.days;
    final n = days.fold<int>(0, (a, x) => a + x.matches.length);
    final need =
        days.length * 30 +
        n * 61 +
        math.max(0, days.length - 1) * 16 +
        (s.byes.isEmpty ? 0 : 26);
    return LayoutBuilder(
      builder: (context, box) {
        final k = _shrink(need.toDouble(), box.maxHeight, u, max: s.grow);
        Widget name(String v, TextAlign a) => Expanded(
          child: s.fit(
            s.team(v),
            s.body(15 * u * k, Colors.white, h: 1.05),
            lines: 2,
            align: a,
          ),
        );
        Widget row(PosterMatch m) {
          final scored = m.score != null;
          return Container(
            padding: EdgeInsets.symmetric(vertical: 10 * u * k),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: Colors.white.withValues(alpha: 0.2),
                  width: 1 * u,
                ),
              ),
            ),
            child: SizedBox(
              height: 40 * u * k,
              child: Row(
                children: [
                  name(m.homeName, TextAlign.right),
                  SizedBox(width: 9 * u),
                  s.logo(m.homeLogo, m.homeName, 40 * u * k),
                  SizedBox(width: 9 * u),
                  Container(
                    width: 76 * u,
                    height: 34 * u * k,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scored ? p.accent : null,
                      border: scored
                          ? null
                          : Border.all(color: p.accent, width: 2 * u),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _scoreWithTag(
                        Text(
                          s.listMid(m),
                          textScaler: TextScaler.noScaling,
                          style: s.disp(
                            (scored ? 20 : 17) * u * k,
                            scored ? p.navy : p.accent,
                          ),
                        ),
                        m.postponed ? null : m.tag,
                        s.disp(
                          (scored ? 20 : 17) * u * k,
                          scored ? p.navy : p.accent,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 9 * u),
                  s.logo(m.awayLogo, m.awayName, 40 * u * k),
                  SizedBox(width: 9 * u),
                  name(m.awayName, TextAlign.left),
                ],
              ),
            ),
          );
        }

        return _fitList(
          box,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (gi, day) in days.indexed) ...[
                if (gi > 0) SizedBox(height: 16 * u * k),
                _day(day.dateText, day.pitchText, k),
                for (final m in day.matches) row(m),
              ],
              if (s.byes.isNotEmpty) ...[
                SizedBox(height: 10 * u * k),
                s.fit(
                  'BAY: ${s.byes}',
                  s.body(14 * u * k, Colors.white.withValues(alpha: 0.85)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _table() {
    final u = s.u, p = s.pal;
    return Align(
      alignment: Alignment.topCenter,
      child: _StyledTable(
        s: s,
        ink: Colors.white,
        zebra: Colors.white.withValues(alpha: 0.07),
        head: s.body(12 * u, p.accent, ls: 1 * u),
        rank: (k) => s.disp(14 * u * k, p.accent),
        points: (v, k) => Container(
          width: double.infinity,
          color: p.accent,
          padding: EdgeInsets.symmetric(vertical: 5 * u * k),
          child: Text(
            textAlign: TextAlign.center,
            '$v',
            textScaler: TextScaler.noScaling,
            style: s.disp(15 * u * k, p.navy),
          ),
        ),
        cols: const [22, 26, 24, 24, 24, 24, 32, 36],
        gap: 6,
        padX: 8,
      ),
    );
  }
}

/// Çok maçlı liste alanına sığmazsa bütünüyle küçülür (son güvence).
Widget _fitList(BoxConstraints box, Widget child) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.topCenter,
  child: SizedBox(width: box.maxWidth, child: child),
);
