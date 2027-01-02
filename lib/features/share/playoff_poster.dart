part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Play-Off afişi: bir kupanın eşleşme ağacı. Her afiş ailesi aynı ağacı kendi
// kart / renk diliyle çizer ([_BracketSkin]). Tur adı yalnız sütun başında;
// kartta yazmaz. Çizgiler simetrik: iki eşleşme bir sonrakine birleşerek,
// tek eşleşme düz çizgiyle bağlanır. Tek eşleşmeli kupa (ör. 7.–8. sıra
// finali) karşılaşma afişi gibi büyük çizilir.
// ---------------------------------------------------------------------------

/// Eşleşmedeki bir taraf.
@immutable
class PosterTieSide {
  const PosterTieSide({
    this.name = '',
    this.logo = '',
    this.hint = '',
    this.out = false,
    this.win = false,
    this.tag = '',
    this.score = '',
    this.cands = const [],
  });

  /// Takım adı; boşsa [hint] yazılır ("Yıldız / Aras galibi").
  final String name;
  final String logo;

  final String hint;

  /// Ligden çekildi / elendi: soluk ve bulanık.
  final bool out;

  /// Tur atladı / kazandı.
  final bool win;

  /// Sağdaki küçük etiket ("ÇEKİLDİ").
  final String tag;

  /// Skor ("2", rövanşta toplam; penaltıda "1 (4)").
  final String score;

  /// Belli olmayan tarafın adayları (önceki eşleşmenin takımları): yazı
  /// yerine armaları çizilir.
  final List<({String name, String logo})> cands;

  bool get known => name.trim().isNotEmpty;
}

/// Ağaçtaki bir eşleşme kutusu.
@immutable
class PosterTie {
  const PosterTie({
    required this.col,
    required this.y,
    required this.home,
    required this.away,
    this.foot = '',
    this.footOk = false,
    this.from = const [],
  });

  /// Sütun (tur sırası, 0'dan).
  final int col;

  /// Dikey konum, satır biriminde (0 en üst; 0.5 iki satırın ortası).
  final double y;
  final PosterTieSide home;
  final PosterTieSide away;

  /// Alt satır ("TARİH BEKLENİYOR", "26.12 · 21:00", "TUR ATLADI").
  final String foot;

  /// Alt satır olumlu (yeşil, ✓).
  final bool footOk;

  /// Bu eşleşmeye bağlanan önceki eşleşmeler ([PosterBracket.ties] sırası).
  final List<int> from;
}

/// Bir kupanın Play-Off ağacı.
@immutable
class PosterBracket {
  const PosterBracket({
    required this.cupName,
    required this.columns,
    required this.ties,
    this.third = '',
    this.note = '',
  });

  /// "ŞAMPİYONLUK KUPASI".
  final String cupName;

  /// Sütun başlıkları ("1. TUR", "YARI FİNAL", "FİNAL").
  final List<String> columns;
  final List<PosterTie> ties;

  /// Finalin altındaki 3.lük satırı ("Yarı final mağlupları"); boşsa yok.
  final String third;

  /// Afiş altı notu ("Maç tarihleri belli olunca duyurulacak").
  final String note;

  /// Tek eşleşme (yalnız final): karşılaşma gibi büyük çizilir.
  bool get single => ties.length == 1;
}

/// Ağacın ailedeki görünümü.
@immutable
class _BracketSkin {
  const _BracketSkin({
    required this.card,
    required this.ink,
    required this.muted,
    required this.divider,
    required this.line,
    required this.lineWin,
    required this.accent,
    required this.name,
    required this.head,
    required this.small,
    this.headInk = Colors.white,
    this.headBox,
    this.finalCard,
    this.ok = const Color(0xFF4ADE80),
    this.tagInk = const Color(0xFFF87171),
    this.onBg = Colors.white,
    this.onBgMuted = const Color(0xB3FFFFFF),
  });

  /// Eşleşme kutusu.
  final BoxDecoration card;

  /// Final kutusu (yoksa [card] + vurgu kenarı).
  final BoxDecoration? finalCard;

  /// Kutu içindeki yazı.
  final Color ink;
  final Color muted;
  final Color divider;

  /// Kutular arası çizgiler (zemin üstünde).
  final Color line;
  final Color lineWin;
  final Color accent;

  /// Takım adı / sütun başlığı / küçük yazı (punto verilir).
  final TextStyle Function(double size, Color c) name;
  final TextStyle Function(double size, Color c) head;
  final TextStyle Function(double size, Color c) small;

  /// Sütun başlığı rengi ve (varsa) kutusu.
  final Color headInk;
  final BoxDecoration? headBox;
  final Color ok;
  final Color tagInk;

  /// Zemin üstündeki yazı (3.lük satırı, not).
  final Color onBg;
  final Color onBgMuted;
}

class _PosterBracketView extends StatelessWidget {
  const _PosterBracketView({
    required this.b,
    required this.skin,
    required this.u,
  });

  final PosterBracket b;
  final _BracketSkin skin;

  /// Ölçek (styled ailelerde genişlik / 540).
  final double u;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _tree(box.biggest));

  Widget _tree(Size area) {
    if (b.single) return _duel(area);
    final n = math.max(1, b.columns.length);
    final gap = math.max(16 * u, area.width * 0.055);
    final cw = (area.width - gap * (n - 1)) / n;
    final headH = 34 * u;
    final noteH = b.note.isEmpty ? 0.0 : 30 * u;
    final rows = b.ties.fold<double>(0, (a, t) => math.max(a, t.y)) + 1;
    final avail = area.height - headH - noteH;
    // Kutu en çok 190u; ağaç alanın ortasına yerleşir.
    final unit = math.min(avail / rows, 226 * u);
    final ch = unit * 0.84;
    final off = math.max(0.0, (avail - rows * unit) / 2);
    double left(int c) => c * (cw + gap);
    double top(PosterTie t) => off + headH + t.y * unit + (unit - ch) / 2;
    final narrow = cw < 170 * u;
    final lastCol = b.ties.fold<int>(0, (a, t) => math.max(a, t.col));
    final finalTie = b.ties.lastWhere((t) => t.col == lastCol);
    final segs = <(Offset, Offset, bool)>[];
    for (final t in b.ties) {
      if (t.from.isEmpty) continue;
      final to = Offset(left(t.col), top(t) + ch / 2);
      final src = [for (final i in t.from) b.ties[i]];
      final xm = left(src.first.col) + cw + gap / 2;
      for (final s in src) {
        final a = Offset(left(s.col) + cw, top(s) + ch / 2);
        final win = s.home.win || s.away.win;
        if ((a.dy - to.dy).abs() < 0.5) {
          segs.add((a, to, win));
          continue;
        }
        segs
          ..add((a, Offset(xm, a.dy), win))
          ..add((Offset(xm, a.dy), Offset(xm, to.dy), win));
      }
      if (src.length > 1 || (src.first.y - t.y).abs() > 0.01) {
        segs.add((Offset(xm, to.dy), to, false));
      }
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _BracketLines(segs, skin.line, skin.lineWin, 2.2 * u),
          ),
        ),
        for (var c = 0; c < b.columns.length; c++)
          Positioned(
            left: left(c),
            top: off,
            width: cw,
            height: headH - 8 * u,
            child: Center(child: _colHead(b.columns[c])),
          ),
        for (final t in b.ties)
          Positioned(
            left: left(t.col),
            top: top(t),
            width: cw,
            height: ch,
            child: _card(t, isFinal: identical(t, finalTie), narrow: narrow),
          ),
        if (b.third.isNotEmpty)
          Positioned(
            left: left(lastCol) - gap / 2,
            width: cw + gap,
            top: top(finalTie) + ch + 12 * u,
            child: PosterText(
              b.third,
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: skin.small(13 * u, skin.onBgMuted),
            ),
          ),
        if (b.note.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            top: off + headH + rows * unit,
            height: noteH,
            child: Center(
              child: _FitText(
                b.note,
                style: skin.small(14 * u, skin.onBgMuted),
                maxSize: 14 * u,
              ),
            ),
          ),
      ],
    );
  }

  Widget _colHead(String text) {
    final t = _FitText(
      text,
      style: skin.head(19 * u, skin.headInk),
      maxSize: 19 * u,
    );
    if (skin.headBox == null) return t;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12 * u, vertical: 3 * u),
      decoration: skin.headBox,
      child: t,
    );
  }

  Widget _card(PosterTie t, {required bool isFinal, required bool narrow}) {
    final deco = isFinal
        ? (skin.finalCard ??
              skin.card.copyWith(
                border: Border.all(color: skin.accent, width: 2.4 * u),
              ))
        : skin.card;
    return Container(
      decoration: deco,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.symmetric(horizontal: 10 * u, vertical: 4 * u),
      child: LayoutBuilder(
        builder: (context, box) {
          final ih = box.maxHeight;
          final footH = t.foot.isEmpty ? 0.0 : (ih * 0.24).floorToDouble();
          final rowH = ((ih - footH - 1) / 2).floorToDouble();
          return Column(
            children: [
              SizedBox(height: rowH, child: _side(t.home, rowH, narrow)),
              Container(height: 1, color: skin.divider),
              SizedBox(height: rowH, child: _side(t.away, rowH, narrow)),
              if (footH > 0)
                Container(
                  height: footH,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: skin.divider)),
                  ),
                  child: _FitText(
                    t.foot,
                    style: skin.small(
                      12.5 * u,
                      t.footOk ? skin.ok : skin.muted,
                    ),
                    maxSize: 12.5 * u,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// [size] puntoda en uzun takım adının, en uzun kelimenin ve en geniş
  /// skorun genişliği.
  (double, double, double) _widest(double size) {
    double w(String t) {
      final tp = TextPainter(
        text: TextSpan(text: t, style: skin.name(size, skin.ink)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      return tp.width;
    }

    var name = 0.0, word = 0.0, score = 0.0;
    for (final t in b.ties) {
      for (final x in [t.home, t.away]) {
        if (x.known) {
          final n = shortTeamName(x.name).trUpper;
          name = math.max(name, w(n));
          for (final p in n.split(' ')) {
            word = math.max(word, w(p));
          }
        }
        if (x.score.isNotEmpty) score = math.max(score, w(x.score));
      }
    }
    return (name, word, score);
  }

  Widget _side(PosterTieSide s, double h, bool narrow) {
    final nameSize = h * 0.30;
    if (!s.known && s.cands.isNotEmpty) {
      final c = h * (narrow ? 0.50 : 0.56);
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, x) in s.cands.indexed) ...[
              if (i > 0)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: h * 0.08),
                  child: PosterText(
                    '/',
                    textScaler: TextScaler.noScaling,
                    style: skin.small(nameSize, skin.muted),
                  ),
                ),
              Opacity(
                opacity: 0.85,
                child: PosterLogo(url: x.logo, name: x.name, size: c),
              ),
            ],
          ],
        ),
      );
    }
    if (!s.known) {
      return Align(
        alignment: Alignment.centerLeft,
        child: _FitText(
          s.hint,
          style: skin
              .small(nameSize * 0.85, skin.muted)
              .copyWith(fontStyle: FontStyle.italic),
          maxSize: nameSize * 0.85,
          align: TextAlign.left,
        ),
      );
    }
    final logo = h * (narrow ? 0.56 : 0.64);
    Widget faded(Widget w) => !s.out
        ? w
        : Opacity(
            opacity: 0.34,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 1.1 * u,
                sigmaY: 1.1 * u,
              ),
              child: ColorFiltered(
                colorFilter: const ColorFilter.matrix(_kGreyMatrix),
                child: w,
              ),
            ),
          );
    // Bütün adlar tek puntoda: en uzun ad sığacak kadar (ör. BMR OTO).
    return LayoutBuilder(
      builder: (context, box) {
        final base = h * 0.32;
        final (longest, word, scoreW) = _widest(base);
        final room =
            box.maxWidth -
            logo -
            h * 0.16 -
            (scoreW > 0 ? scoreW + 4 * u : 0) -
            (s.tag.isNotEmpty && !narrow ? h * 0.9 : 0) -
            2;
        // Uzun ad iki satıra iner; punto bütün adlarda aynı.
        final size = longest <= 0 || longest <= room
            ? base
            : math.max(
                h * 0.18,
                math.min(
                  base * room / word,
                  math.min(base, base * 1.8 * room / longest),
                ),
              );
        return _sideRow(s, h, narrow, logo, size, faded);
      },
    );
  }

  Widget _sideRow(
    PosterTieSide s,
    double h,
    bool narrow,
    double logo,
    double nameSize,
    Widget Function(Widget) faded,
  ) {
    return Row(
      children: [
        faded(PosterLogo(url: s.logo, name: s.name, size: logo)),
        SizedBox(width: h * 0.16),
        Expanded(
          child: faded(
            Align(
              alignment: Alignment.centerLeft,
              child: PosterText(
                shortTeamName(s.name).trUpper,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: skin.name(nameSize, skin.ink).copyWith(height: 1.0),
              ),
            ),
          ),
        ),
        if (s.score.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(left: 4 * u),
            child: PosterText(
              s.score,
              textScaler: TextScaler.noScaling,
              style: skin.name(nameSize, s.win ? skin.accent : skin.ink),
            ),
          ),
        if (s.tag.isNotEmpty && !narrow)
          Container(
            margin: EdgeInsets.only(left: 4 * u),
            padding: EdgeInsets.symmetric(horizontal: 5 * u, vertical: 2 * u),
            decoration: BoxDecoration(
              color: skin.tagInk.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(5 * u),
            ),
            child: PosterText(
              s.tag,
              textScaler: TextScaler.noScaling,
              style: skin.small(h * 0.22, skin.tagInk),
            ),
          ),
      ],
    );
  }

  /// Tek eşleşme: iki büyük arma, ortada VS.
  Widget _duel(Size area) {
    final t = b.ties.first;
    // Başlık, adlar ve not (~170u) sığdıktan sonra kalan yüksekliğe göre.
    final logo = math.max(
      40 * u,
      math.min(
        area.height - 170 * u,
        math.min(area.height * 0.34, area.width * 0.26),
      ),
    );
    Widget side(PosterTieSide s) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterLogo(url: s.logo, name: s.name, size: logo, shadow: true),
        SizedBox(height: 12 * u),
        SizedBox(
          height: 54 * u,
          child: Align(
            alignment: Alignment.topCenter,
            child: _FitText(
              posterTeamName(s.name).trUpper,
              style: skin.name(24 * u, skin.onBg),
              maxSize: 24 * u,
              maxLines: 2,
            ),
          ),
        ),
      ],
    );
    return Column(
      children: [
        if (b.columns.isNotEmpty) _colHead(b.columns.first),
        const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: side(t.home)),
            Padding(
              padding: EdgeInsets.only(top: logo * 0.32),
              child: PosterText(
                t.home.score.isNotEmpty && t.away.score.isNotEmpty
                    ? '${t.home.score} – ${t.away.score}'
                    : 'VS',
                textScaler: TextScaler.noScaling,
                style: skin.head(44 * u, skin.accent),
              ),
            ),
            Expanded(child: side(t.away)),
          ],
        ),
        const Spacer(),
        if (t.foot.isNotEmpty || b.note.isNotEmpty)
          _FitText(
            b.note.isNotEmpty ? b.note : t.foot,
            style: skin.small(15 * u, skin.onBgMuted),
            maxSize: 15 * u,
          ),
      ],
    );
  }
}

/// Gri tonlama (çekilen takım).
const _kGreyMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0,
];

class _BracketLines extends CustomPainter {
  _BracketLines(this.segs, this.color, this.win, this.width);

  final List<(Offset, Offset, bool)> segs;
  final Color color;
  final Color win;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (a, b, w) in segs) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = w ? win : color
          ..strokeWidth = width
          ..strokeCap = StrokeCap.square,
      );
    }
  }

  @override
  bool shouldRepaint(_BracketLines old) =>
      old.segs != segs || old.color != color;
}

// ---------------------------------------------------------------------------
// Klasik aile: koyu zemin, ortada turnuva logosu, büyük PLAY-OFF başlığı,
// kupa adı kapsülü, altta Lig Masası imzası.
// ---------------------------------------------------------------------------

class PlayoffClassicPoster extends StatelessWidget {
  const PlayoffClassicPoster({super.key, required this.data});

  final TemplateData data;

  static const _gold = Color(0xFFFBBF24);
  static const _slate = Color(0xFF1E293B);

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final b = data.bracket;
    final u = size.width / 540;
    final skin = _BracketSkin(
      card: BoxDecoration(
        color: _slate,
        borderRadius: BorderRadius.circular(12 * u),
        border: Border.all(color: const Color(0xFF334155), width: 1.4 * u),
      ),
      ink: Colors.white,
      muted: const Color(0xFF94A3B8),
      divider: const Color(0xFF334155),
      line: const Color(0xFF64748B),
      lineWin: _gold,
      accent: _gold,
      name: (sz, c) =>
          PosterLook.bodyOf(context, _cond(sz, c, w: FontWeight.w800)),
      head: (sz, c) => PosterLook.bodyOf(
        context,
        _cond(sz, c, w: FontWeight.w800, ls: 2.4 * u),
      ),
      small: (sz, c) => PosterLook.bodyOf(
        context,
        _cond(sz, c, w: FontWeight.w700, ls: 0.8 * u),
      ),
      headInk: _gold,
    );
    return Container(
      width: size.width,
      height: size.height,
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.topCenter,
          radius: 1.2,
          colors: [Color(0xFF1E293B), Color(0xFF070B14)],
        ),
      ),
      padding: EdgeInsets.fromLTRB(24 * u, st.pick(40, 24) * u, 24 * u, 18 * u),
      child: Column(
        children: [
          PosterLogo(
            url: data.leagueLogo,
            name: data.leagueName,
            size: st.pick(92, 66) * u,
          ),
          SizedBox(height: 8 * u),
          PosterText(
            data.leagueName.trUpper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: TextScaler.noScaling,
            style: PosterLook.bodyOf(
              context,
              _cond(15 * u, const Color(0xFF94A3B8), ls: 1.6 * u),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: PosterText(
              'PLAY-OFF',
              textScaler: TextScaler.noScaling,
              style: PosterLook.bodyOf(
                context,
                _cond(st.pick(84, 66) * u, Colors.white, w: FontWeight.w900),
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(18 * u, 5 * u, 18 * u, 4 * u),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(40 * u),
              border: Border.all(color: _gold.withValues(alpha: 0.7)),
              color: _gold.withValues(alpha: 0.08),
            ),
            child: PosterText(
              (b?.cupName ?? data.title).trUpper,
              textScaler: TextScaler.noScaling,
              style: PosterLook.bodyOf(
                context,
                _cond(18 * u, _gold, ls: 3 * u),
              ),
            ),
          ),
          SizedBox(height: st.pick(28, 16) * u),
          Expanded(
            child: b == null
                ? const SizedBox.shrink()
                : _PosterBracketView(b: b, skin: skin, u: u),
          ),
        ],
      ),
    );
  }
}

/// Sunucu güdümlü ağaç görünümünden (playoff_view) afiş ağacı.
PosterBracket posterBracketFromView(Map<String, dynamic> v) {
  List<Map<String, dynamic>> list(Object? x) => [
    if (x is List)
      for (final e in x)
        if (e is Map) Map<String, dynamic>.from(e),
  ];
  double dbl(Object? x) =>
      x is num ? x.toDouble() : double.tryParse('${x ?? ''}') ?? 0;
  final nodes =
      [
        for (final n in list(v['nodes']))
          if (n['type'] == 'tie' && n['third'] != true) n,
      ]..sort((a, b) {
        final c = dbl(a['x']).compareTo(dbl(b['x']));
        return c != 0 ? c : dbl(a['y']).compareTo(dbl(b['y']));
      });
  final index = {
    for (var i = 0; i < nodes.length; i++) nodes[i]['id'].toString(): i,
  };
  final from = <String, List<int>>{};
  for (final e in list(v['edges'])) {
    final i = index[e['from']?.toString()];
    if (i != null) (from[e['to']?.toString() ?? ''] ??= []).add(i);
  }
  final byId = {
    for (final n in list(v['nodes'])) (n['id'] ?? '').toString(): n,
  };
  // Hedef eşleşmenin tarafını besleyen önceki eşleşme ("h" / "a").
  final feeder = <String, String>{
    for (final e in list(v['edges']))
      '${e['to']}|${e['side']}': (e['from'] ?? '').toString(),
  };
  // Belli olmayan tarafın adayları: önceki eşleşmenin takımları (o da
  // belli değilse onun adayları); en çok 3 arma, fazlası yazıyla.
  List<({String name, String logo})> cands(
    String nodeId,
    String sideKey,
    int depth,
  ) {
    if (depth > 3) return const [];
    final src = byId[feeder['$nodeId|$sideKey']];
    if (src == null) return const [];
    final out = <({String name, String logo})>[];
    final ss = list(src['sides']);
    for (var i = 0; i < ss.length; i++) {
      final x = ss[i];
      final nm = (x['short'] ?? x['name'] ?? '').toString();
      if (nm.trim().isNotEmpty) {
        out.add((name: nm, logo: (x['logo'] ?? '').toString()));
      } else {
        out.addAll(
          cands((src['id'] ?? '').toString(), i == 0 ? 'h' : 'a', depth + 1),
        );
      }
    }
    return out;
  }

  PosterTieSide side(
    Map<String, dynamic> s, [
    String node = '',
    String key = '',
  ]) {
    final score = s['score'];
    final pens = s['pens'];
    return PosterTieSide(
      name: (s['short'] ?? s['name'] ?? '').toString(),
      logo: (s['logo'] ?? '').toString(),
      hint: (s['hint'] ?? '').toString(),
      out: s['out'] == true,
      win: s['win'] == true,
      tag: (s['tag'] ?? '').toString().trUpper,
      score: score == null ? '' : (pens == null ? '$score' : '$score ($pens)'),
      cands: () {
        final nm = (s['short'] ?? s['name'] ?? '').toString();
        if (nm.trim().isNotEmpty || node.isEmpty) {
          return const <({String name, String logo})>[];
        }
        final c = cands(node, key, 0);
        return c.length <= 3 ? c : const <({String name, String logo})>[];
      }(),
    );
  }

  final ties = <PosterTie>[];
  for (final n in nodes) {
    final sides = list(n['sides']);
    final foot = (n['foot'] ?? '').toString();
    final walk = foot == 'Hükmen' || foot.startsWith('Rakipsiz');
    ties.add(
      PosterTie(
        col: dbl(n['x']).round(),
        y: dbl(n['y']),
        home: sides.isNotEmpty
            ? side(sides[0], '${n['id']}', 'h')
            : const PosterTieSide(),
        away: sides.length > 1
            ? side(sides[1], '${n['id']}', 'a')
            : const PosterTieSide(),
        // Ağaçta tarih / saat yazılmaz; yalnız tur atlayan belirtilir.
        foot: walk ? 'TUR ATLADI' : '',
        footOk: walk || n['done'] == true,
        from: from[n['id']?.toString()] ?? const [],
      ),
    );
  }
  // 3.lük maçı finalin altında tek satır.
  var third = '';
  for (final n in list(v['nodes'])) {
    if (n['third'] != true) continue;
    final s = list(n['sides']);
    String nm(int i) => i < s.length
        ? shortTeamName((s[i]['name'] ?? '').toString()).trUpper
        : '';
    third = nm(0).isNotEmpty && nm(1).isNotEmpty
        ? '3.LÜK MAÇI · ${nm(0)} – ${nm(1)}'
        : '3.LÜK MAÇI · YARI FİNAL MAĞLUPLARI';
  }
  return PosterBracket(
    cupName: (v['name'] ?? '').toString(),
    columns: [
      for (final c in list(v['columns'])) (c['title'] ?? '').toString().trUpper,
    ],
    ties: ties,
    third: third,
    note: '',
  );
}

/// Alt Lig Masası bandı: ailenin kendi imzası ([_AppMark]) gizlenir, afiş
/// bandın üstünde kalan yüksekliğe ([cut] kadar kısa) çizilir.
class _NoAppMark extends InheritedWidget {
  const _NoAppMark({required this.cut, required super.child});

  final double cut;

  @override
  bool updateShouldNotify(_NoAppMark old) => old.cut != cut;
}

/// Afişin çizim boyutu: biçim boyutu, alt bant varsa onun üstü.
Size _posterArea(BuildContext context, Size size) {
  final cut = context.dependOnInheritedWidgetOfExactType<_NoAppMark>()?.cut;
  return cut == null ? size : Size(size.width, size.height - cut);
}

/// Play-Off afişi çerçevesi: afiş üstte, en altta standart Lig Masası bandı
/// (Bilet afişiyle aynı: arma + LİG MASASI, sağda indirme adresi). Ailenin
/// kendi imzası gizlenir.
class PlayoffPosterFrame extends StatelessWidget {
  const PlayoffPosterFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final u = size.width / 100;
    final post = st.format == PosterFormat.post;
    final band = post ? 9 * u : 10.5 * u;
    final k = post ? 0.86 : 1.0;
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Column(
        children: [
          Expanded(
            child: _NoAppMark(cut: band, child: child),
          ),
          SizedBox(
            height: band,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF060A14),
                border: Border(
                  top: BorderSide(
                    color: const Color(0xFFFBBF24),
                    width: 0.3 * u,
                  ),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 5 * u),
                child: Row(
                  children: [
                    AppLogo(size: 7.2 * u * k),
                    SizedBox(width: 2.2 * u),
                    Expanded(
                      child: Text(
                        'LİG MASASI',
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: PosterLook.bodyOf(
                          context,
                          _cond(
                            5.4 * u * k,
                            Colors.white,
                            italic: true,
                            ls: 0.45 * u,
                          ),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        PosterText(
                          'UYGULAMAYI İNDİR',
                          textScaler: TextScaler.noScaling,
                          style: PosterLook.bodyOf(
                            context,
                            _cond(
                              2.5 * u * k,
                              const Color(0xFFFBBF24),
                              ls: 0.15 * u,
                            ),
                          ),
                        ),
                        SizedBox(height: 0.7 * u),
                        PosterText(
                          'ligmasasi.com/indir',
                          textScaler: TextScaler.noScaling,
                          style: PosterLook.bodyOf(
                            context,
                            _cond(
                              3.3 * u * k,
                              Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
