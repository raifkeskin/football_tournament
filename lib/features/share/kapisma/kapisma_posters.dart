import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/image_upload_service.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_logo.dart';
import '../match_poster_designs.dart';
import '../poster_background.dart';
import '../poster_share.dart';
import 'kapisma_service.dart';

// ---------------------------------------------------------------------------
// Kapışma afişi (not 28): iki takımdan birer kişi (sorumlu ya da futbolcu)
// tam yan profilde, birbirine bakar. Kafalar kayıtlı hizayla aynı boya ve
// aynı göz hizasına getirilir; arada VS için dar boşluk. Kafa kafaya görseli
// olmayan kişi yuvarlak fotoğrafla, kişi yoksa armayla çizilir.
// Tasarım 1 · Kafa Kafaya (çapraz), Tasarım 2 · İkiye Bölünmüş (dikey).
// ---------------------------------------------------------------------------

/// Bir tarafın elle ince ayarı (afiş biriminde kaydırma + büyütme).
@immutable
class KapismaAdjust {
  const KapismaAdjust({this.dx = 0, this.dy = 0, this.zoom = 1});

  final double dx;
  final double dy;
  final double zoom;
}

/// Pencerede seçili kişiler, ince ayar ve görsel hazırlama durumu.
class KapismaPick extends ChangeNotifier {
  KapismaPick(this.data) : home = [...data.home], away = [...data.away] {
    _home = _initial(home);
    _away = _initial(away);
  }

  final KapismaData data;
  final List<KapismaPerson> home;
  final List<KapismaPerson> away;

  KapismaPerson? _home;
  KapismaPerson? _away;
  KapismaAdjust _homeAdj = const KapismaAdjust();
  KapismaAdjust _awayAdj = const KapismaAdjust();

  bool busy = false;
  String status = '';
  String error = '';

  static KapismaPerson? _initial(List<KapismaPerson> l) =>
      l.where((p) => p.ready && p.manager).firstOrNull ??
      l.where((p) => p.manager).firstOrNull ??
      l.where((p) => p.ready).firstOrNull ??
      l.firstOrNull;

  KapismaPerson? person(bool home) => home ? _home : _away;
  List<KapismaPerson> list(bool home) => home ? this.home : away;
  KapismaAdjust adjust(bool home) => home ? _homeAdj : _awayAdj;

  /// Seçili kişilerden kafa kafaya görseli olmayanlar.
  List<KapismaPerson> get missing => [
    for (final p in [_home, _away])
      if (p != null && !p.ready) p,
  ];

  /// Önizlemede önce yüklenecek görseller.
  List<String> get firstUrls => [
    for (final p in [_home, _away])
      if (p != null) imageUrlOf(p),
  ];

  static String imageUrlOf(KapismaPerson p) =>
      p.ready ? p.cutoutUrl : SupabaseImageUploadService.hdUrl(p.photoUrl);

  void select(bool home, KapismaPerson p) {
    if (home) {
      _home = p;
      _homeAdj = const KapismaAdjust();
    } else {
      _away = p;
      _awayAdj = const KapismaAdjust();
    }
    error = '';
    notifyListeners();
  }

  void setAdjust(bool home, KapismaAdjust a) {
    if (home) {
      _homeAdj = a;
    } else {
      _awayAdj = a;
    }
    notifyListeners();
  }

  void _replace(KapismaPerson p) {
    for (final l in [home, away]) {
      for (var i = 0; i < l.length; i++) {
        if (l[i].playerId == p.playerId) l[i] = p;
      }
    }
    if (_home?.playerId == p.playerId) {
      _home = p;
      _homeAdj = const KapismaAdjust();
    }
    if (_away?.playerId == p.playerId) {
      _away = p;
      _awayAdj = const KapismaAdjust();
    }
  }

  /// Seçili kişilerin (ya da yalnız [side] tarafının) görselini hazırlar.
  Future<void> prepare({
    bool? side,
    bool redo = false,
    Future<void> Function(String url)? precache,
  }) async {
    if (busy) return;
    final targets = <KapismaPerson>[];
    for (final s in side == null ? const [true, false] : [side]) {
      final p = person(s);
      if (p == null || (!redo && p.ready)) continue;
      if (targets.any((t) => t.playerId == p.playerId)) continue;
      targets.add(p);
    }
    if (targets.isEmpty) return;
    busy = true;
    error = '';
    status = '';
    notifyListeners();
    try {
      for (final (i, p) in targets.indexed) {
        final done = await KapismaService.prepare(
          data.matchId,
          p,
          redo: redo,
          onStatus: (s) {
            status = targets.length > 1 ? '${i + 1}/${targets.length} · $s' : s;
            notifyListeners();
          },
        );
        try {
          await precache?.call(done.cutoutUrl);
        } catch (_) {}
        _replace(done);
        notifyListeners();
      }
    } on KapismaError catch (e) {
      error = e.message;
    } catch (e) {
      debugPrint('Kapışma görseli hazırlanamadı: $e');
      error = 'Görsel hazırlanamadı; tekrar deneyin.';
    } finally {
      busy = false;
      status = '';
      notifyListeners();
    }
  }
}

// ------------------------------------------------------------------ ortak

const _navy = Color(0xFF0B1220);
const _orange = Color(0xFFF26B1D);
const _gold = Color(0xFFF2C14E);
const _shadow = [
  Shadow(color: Color(0xB3000000), blurRadius: 10, offset: Offset(0, 2)),
];

TextStyle _cond(double size, {Color color = Colors.white, double ls = 0.5}) =>
    GoogleFonts.barlowCondensed(
      fontSize: size,
      color: color,
      fontWeight: FontWeight.w800,
      fontStyle: FontStyle.italic,
      height: 1.02,
      letterSpacing: ls,
      shadows: _shadow,
    );

TextStyle _rubik(double size, Color color, {double ls = 0.4}) =>
    GoogleFonts.rubik(
      fontSize: size,
      color: color,
      fontWeight: FontWeight.w700,
      letterSpacing: ls,
      height: 1.15,
    );

Color _lift(Color c, double k) => Color.lerp(c, Colors.white, k)!;
Color _dark(Color c, double k) => Color.lerp(c, Colors.black, 1 - k)!;

Widget _mark() => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    const AppLogo(size: 16),
    const SizedBox(width: 5),
    Text(
      'LİG MASASI',
      style: GoogleFonts.barlowCondensed(
        fontSize: 10.5,
        color: Colors.white,
        fontWeight: FontWeight.w800,
        fontStyle: FontStyle.italic,
        letterSpacing: 2,
      ),
    ),
  ],
);

/// Kafaların yerleşimi (afiş biriminde).
@immutable
class _Geo {
  const _Geo({
    required this.w,
    required this.headTop,
    required this.headH,
    required this.gap,
    required this.fadeFrom,
    required this.fadeTo,
  });

  final double w;

  /// Saçın üstü ve baş yüksekliği (saçın üstünden çene altına).
  final double headTop;
  final double headH;

  /// İki yüzün ön kenarları arası (VS buraya).
  final double gap;

  /// Gövdenin karanlığa / zemine eridiği aralık.
  final double fadeFrom;
  final double fadeTo;

  double frontX(bool home) => home ? w / 2 - gap / 2 : w / 2 + gap / 2;

  /// Kafalar büyütülür ki kesik sırt kenarı afiş kenarına ulaşsın; iki
  /// tarafa aynı oran (kafalar aynı boyda kalır), en çok 1,6 kat.
  _Geo fitEdges(KapismaPick pick) {
    var z = 1.0;
    for (final home in const [true, false]) {
      final p = pick.person(home);
      final a = p?.anchor;
      if (p == null || !p.ready || a == null) continue;
      final dist = home ? frontX(true) : w - frontX(false);
      final need = dist * a.len / (headH * a.ar * a.front);
      if (need > z) z = need;
    }
    if (z <= 1.0) return this;
    return _Geo(
      w: w,
      headTop: headTop,
      headH: headH * (z > 1.6 ? 1.6 : z),
      gap: gap,
      fadeFrom: fadeFrom,
      fadeTo: fadeTo,
    );
  }
}

/// Afişin iki kenarında hafif karartma (kesik sırt kenarı yumuşak biter).
List<Widget> _edgeShade(double w, double top, double height) => [
  for (final left in const [true, false])
    Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: top,
      height: height,
      width: w * 0.14,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: left ? Alignment.centerLeft : Alignment.centerRight,
              end: left ? Alignment.centerRight : Alignment.centerLeft,
              colors: const [Color(0x66000000), Color(0x00000000)],
            ),
          ),
        ),
      ),
    ),
];

/// Bir tarafın kişisi: kafa kafaya görseli (ev sahibi sağa, deplasman sola
/// bakar), yoksa yuvarlak fotoğraf, kişi yoksa arma. [originX]: çizildiği
/// alanın afişteki sol kenarı (kırpılmış yarıda).
class _Figure extends StatelessWidget {
  const _Figure({
    required this.pick,
    required this.side,
    required this.home,
    required this.geo,
    this.originX = 0,
  });

  final KapismaPick pick;
  final PosterSide side;
  final bool home;
  final _Geo geo;
  final double originX;

  @override
  Widget build(BuildContext context) {
    final p = pick.person(home);
    final adj = pick.adjust(home);
    final a = p?.anchor;
    if (p != null && p.ready && a != null) {
      final dh = geo.headH * adj.zoom / a.len;
      final dw = dh * a.ar;
      final frontIn = home ? a.front * dw : (1 - a.front) * dw;
      final left = geo.frontX(home) - frontIn + adj.dx - originX;
      final top = geo.headTop - a.top * dh + adj.dy;
      final f0 = ((geo.fadeFrom - top) / dh).clamp(0.0, 0.98);
      final f1 = ((geo.fadeTo - top) / dh).clamp(f0 + 0.02, 1.0);
      Widget image = Image.network(
        p.cutoutUrl,
        width: dw,
        height: dh,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      if (!home) image = Transform.flip(flipX: true, child: image);
      // Sırt kenarı (görselin kesildiği yer) ve gövde yumuşak biter.
      image = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: home
              ? const [Color(0x00FFFFFF), Colors.white]
              : const [Colors.white, Color(0x00FFFFFF)],
          stops: home ? const [0, 0.06] : const [0.94, 1],
        ).createShader(r),
        child: image,
      );
      image = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.white, Colors.white, Color(0x00FFFFFF)],
          stops: [0, f0, f1],
        ).createShader(r),
        child: image,
      );
      return Positioned(
        left: left,
        top: top,
        width: dw,
        height: dh,
        child: IgnorePointer(child: image),
      );
    }
    final d = geo.headH * (p == null ? 1.0 : 1.12) * adj.zoom;
    final cx = geo.frontX(home) + (home ? -d / 2 : d / 2) + adj.dx - originX;
    final cy = geo.headTop + geo.headH * 0.5 + adj.dy;
    return Positioned(
      left: cx - d / 2,
      top: cy - d / 2,
      width: d,
      height: d,
      child: IgnorePointer(
        child: p == null
            ? PosterLogo(url: side.logo, name: side.name, size: d, shadow: true)
            : DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(color: Color(0x80000000), blurRadius: 18),
                  ],
                ),
                child: ClipOval(
                  child: Image.network(
                    SupabaseImageUploadService.hdUrl(p.photoUrl),
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.35),
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) =>
                        ColoredBox(color: _dark(side.first, 0.5)),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Afişin bir yarısında sürükle / iki parmakla büyüt (o tarafın kişisi).
class _AdjustArea extends StatefulWidget {
  const _AdjustArea({required this.pick, required this.home});

  final KapismaPick pick;
  final bool home;

  @override
  State<_AdjustArea> createState() => _AdjustAreaState();
}

class _AdjustAreaState extends State<_AdjustArea> {
  KapismaAdjust _start = const KapismaAdjust();
  Offset _origin = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (d) {
        _start = widget.pick.adjust(widget.home);
        _origin = d.localFocalPoint;
      },
      onScaleUpdate: (d) {
        final delta = d.localFocalPoint - _origin;
        widget.pick.setAdjust(
          widget.home,
          KapismaAdjust(
            dx: _start.dx + delta.dx,
            dy: _start.dy + delta.dy,
            zoom: (_start.zoom * d.scale).clamp(0.6, 1.8),
          ),
        );
      },
    );
  }
}

String _personLine(KapismaPerson? p) {
  if (p == null) return '';
  return p.manager ? '${p.shortName} · sorumlu' : p.shortName;
}

String _infoLine(MatchPosterInfo info) => [
  [
    info.dayName.trim().trUpper,
    info.timeText.trim(),
  ].where((e) => e.isNotEmpty).join(' '),
  info.weekText,
  info.pitchName.trim().trUpper,
].where((e) => e.trim().isNotEmpty).join('  ·  ');

// ------------------------------------------------------- 1 · Kafa Kafaya

/// Tasarım 1 · Kafa Kafaya: çapraz bölünmüş takım renkleri, iki kişi
/// birbirine dönük, ortada VS; altta KAPIŞMA, gün, saat, hafta, saha.
class KapismaCrossPoster extends StatelessWidget {
  const KapismaCrossPoster({super.key, required this.info, required this.pick});

  final MatchPosterInfo info;
  final KapismaPick pick;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width, h = size.height;
    final base = _Geo(
      w: w,
      headTop: h * st.pick(0.215, 0.165),
      headH: h * st.pick(0.32, 0.385),
      gap: w * 0.12,
      fadeFrom: h * st.pick(0.6, 0.6),
      fadeTo: h * st.pick(0.79, 0.8),
    );
    final crest = st.pick(40.0, 34.0);
    Widget crestRing(PosterSide s) => Container(
      width: crest + 8,
      height: crest + 8,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0x33000000),
        border: Border.all(color: Colors.white70, width: 2),
      ),
      child: PosterLogo(url: s.logo, name: s.name, size: crest),
    );
    Widget team(PosterSide s, KapismaPerson? p, bool right) => Column(
      crossAxisAlignment: right
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(s.fullLabel, maxLines: 1, style: _cond(st.pick(25, 22))),
        ),
        if (p != null) ...[
          const SizedBox(height: 3),
          Text(
            _personLine(p),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _rubik(
              st.pick(10.5, 9.5),
              Colors.white,
            ).copyWith(shadows: _shadow),
          ),
        ],
      ],
    );
    final vs = st.pick(46.0, 40.0);
    return ListenableBuilder(
      listenable: pick,
      builder: (context, _) {
        final geo = base.fitEdges(pick);
        final vsY = geo.headTop + geo.headH * 0.56 - vs / 2;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _CrossBgPainter(
                  home: info.home.first,
                  away: info.away.first,
                ),
              ),
            ),
            _Figure(pick: pick, side: info.away, home: false, geo: geo),
            _Figure(pick: pick, side: info.home, home: true, geo: geo),
            ..._edgeShade(w, 0, h),
            // Üst ve alt karartma (yazılar her renkte okunsun).
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: h * 0.2,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x8C000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: h * 0.42,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        _navy.withValues(alpha: 0),
                        _navy.withValues(alpha: 0.55),
                        _navy.withValues(alpha: 0.96),
                        _navy,
                      ],
                      stops: const [0, 0.42, 0.68, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              width: w / 2,
              height: h * 0.82,
              child: _AdjustArea(pick: pick, home: true),
            ),
            Positioned(
              right: 0,
              top: 0,
              width: w / 2,
              height: h * 0.82,
              child: _AdjustArea(pick: pick, home: false),
            ),
            Positioned(
              left: 16,
              right: 16,
              top: h * st.pick(0.035, 0.03),
              child: IgnorePointer(
                child: Text(
                  info.leagueName.trim().trUpper,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _cond(st.pick(15, 13), color: _gold, ls: 2.4),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: h * st.pick(0.075, 0.075),
              child: IgnorePointer(child: crestRing(info.home)),
            ),
            Positioned(
              right: 14,
              top: h * st.pick(0.075, 0.075),
              child: IgnorePointer(child: crestRing(info.away)),
            ),
            Positioned(
              left: w / 2 - vs / 2,
              top: vsY,
              child: IgnorePointer(
                child: Container(
                  width: vs,
                  height: vs,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _navy,
                    shape: BoxShape.circle,
                    border: Border.all(color: _orange, width: 3),
                    boxShadow: const [
                      BoxShadow(color: Color(0x99000000), blurRadius: 16),
                    ],
                  ),
                  child: Text(
                    'VS',
                    style: _cond(vs * 0.46, ls: 0).copyWith(shadows: const []),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: h * st.pick(0.715, 0.66),
              child: IgnorePointer(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: team(info.home, pick.person(true), false)),
                    const SizedBox(width: 12),
                    Expanded(child: team(info.away, pick.person(false), true)),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: st.pick(14, 10),
              child: IgnorePointer(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('KAPIŞMA', style: _cond(st.pick(36, 30), ls: 2.5)),
                    SizedBox(height: st.pick(8, 5)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _infoLine(info),
                        maxLines: 1,
                        style: _rubik(st.pick(11.5, 10.5), Colors.white),
                      ),
                    ),
                    SizedBox(height: st.pick(10, 6)),
                    _mark(),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Kafa Kafaya zemini: sol üstte ev sahibi, sağ altta deplasman rengi;
/// ortada koyu çapraz şerit; kenarlar hafif kararır.
class _CrossBgPainter extends CustomPainter {
  const _CrossBgPainter({required this.home, required this.away});

  final Color home;
  final Color away;

  @override
  void paint(Canvas canvas, Size s) {
    final r = Offset.zero & s;
    canvas.drawRect(r, Paint()..color = _navy);
    final topX = s.width * 0.88, botX = s.width * 0.12;
    final bw = s.width * 0.022;
    final left = Path()
      ..moveTo(0, 0)
      ..lineTo(topX - bw, 0)
      ..lineTo(botX - bw, s.height)
      ..lineTo(0, s.height)
      ..close();
    final right = Path()
      ..moveTo(topX + bw, 0)
      ..lineTo(s.width, 0)
      ..lineTo(s.width, s.height)
      ..lineTo(botX + bw, s.height)
      ..close();
    canvas.drawPath(
      left,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.2),
          radius: 1.1,
          colors: [_lift(home, 0.14), _dark(home, 0.5)],
        ).createShader(r),
    );
    canvas.drawPath(
      right,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.35, -0.2),
          radius: 1.1,
          colors: [_lift(away, 0.14), _dark(away, 0.5)],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_CrossBgPainter old) =>
      old.home != home || old.away != away;
}

// ----------------------------------------------------- 2 · İkiye Bölünmüş

/// Tasarım 2 · İkiye Bölünmüş: dikey iki yarı, üstte arma ve takım adı,
/// ortada iki kişi ve VS, altta büyük maç saati.
class KapismaHalvesPoster extends StatelessWidget {
  const KapismaHalvesPoster({
    super.key,
    required this.info,
    required this.pick,
  });

  final MatchPosterInfo info;
  final KapismaPick pick;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width, h = size.height;
    final bandTop = h * st.pick(0.80, 0.775);
    final base = _Geo(
      w: w,
      headTop: h * st.pick(0.25, 0.205),
      headH: h * st.pick(0.30, 0.35),
      gap: w * 0.12,
      fadeFrom: h * st.pick(0.6, 0.58),
      fadeTo: bandTop - 2,
    );
    final crest = st.pick(38.0, 32.0);
    Widget head(PosterSide s) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: crest + 8,
          height: crest + 8,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0x26000000),
            border: Border.all(color: Colors.white70, width: 2),
          ),
          child: PosterLogo(url: s.logo, name: s.name, size: crest),
        ),
        SizedBox(height: st.pick(10, 6)),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(s.fullLabel, maxLines: 1, style: _cond(st.pick(22, 19))),
        ),
      ],
    );
    Widget name(KapismaPerson? p) => p == null
        ? const SizedBox.shrink()
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  p.shortName.trUpper,
                  maxLines: 1,
                  style: _cond(st.pick(15, 13), ls: 1),
                ),
              ),
              if (p.manager)
                Text('SORUMLU', style: _rubik(st.pick(8.5, 8), _gold, ls: 1.6)),
            ],
          );
    final vs = st.pick(42.0, 36.0);
    final dateLine = [
      info.longDateText.trim(),
      info.pitchName.trim(),
      if (info.week != null) '${info.week}. Hafta',
    ].where((e) => e.isNotEmpty).join(' · ');
    final time = info.timeText.trim().isEmpty ? '--:--' : info.timeText.trim();
    Widget half(bool home, _Geo geo) {
      final c = home ? info.home.first : info.away.first;
      return Positioned(
        left: home ? 0 : w / 2,
        top: 0,
        width: w / 2,
        height: bandTop,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_lift(c, 0.08), _dark(c, 0.42)],
                    ),
                  ),
                ),
              ),
              _Figure(
                pick: pick,
                side: home ? info.home : info.away,
                home: home,
                geo: geo,
                originX: home ? 0 : w / 2,
              ),
            ],
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: pick,
      builder: (context, _) {
        final geo = base.fitEdges(pick);
        final vsY = geo.headTop + geo.headH * 0.56 - vs / 2;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(child: ColoredBox(color: _navy)),
            half(true, geo),
            half(false, geo),
            ..._edgeShade(w, 0, bandTop),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: h * 0.22,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x66000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: w / 2 - 0.75,
              top: h * 0.2,
              width: 1.5,
              height: bandTop - h * 0.2 - h * 0.03,
              child: const IgnorePointer(
                child: ColoredBox(color: Color(0x59FFFFFF)),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              width: w / 2,
              height: bandTop,
              child: _AdjustArea(pick: pick, home: true),
            ),
            Positioned(
              right: 0,
              top: 0,
              width: w / 2,
              height: bandTop,
              child: _AdjustArea(pick: pick, home: false),
            ),
            for (final home in const [true, false])
              Positioned(
                left: home ? 8 : w / 2 + 8,
                width: w / 2 - 16,
                top: h * st.pick(0.04, 0.035),
                child: IgnorePointer(child: head(home ? info.home : info.away)),
              ),
            for (final home in const [true, false])
              Positioned(
                left: home ? 8 : w / 2 + 8,
                width: w / 2 - 16,
                bottom: h - bandTop + st.pick(10, 6),
                child: IgnorePointer(child: name(pick.person(home))),
              ),
            Positioned(
              left: w / 2 - vs / 2,
              top: vsY,
              child: IgnorePointer(
                child: Container(
                  width: vs,
                  height: vs,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _orange,
                    borderRadius: BorderRadius.circular(vs * 0.24),
                    boxShadow: const [
                      BoxShadow(color: Color(0x80000000), blurRadius: 14),
                    ],
                  ),
                  child: Text(
                    'VS',
                    style: _cond(
                      vs * 0.48,
                      color: _navy,
                      ls: 0,
                    ).copyWith(shadows: const []),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: bandTop,
              bottom: 0,
              child: IgnorePointer(
                child: ColoredBox(
                  color: _navy,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'KAPIŞMA',
                        style: _rubik(st.pick(9.5, 8.5), _gold, ls: 2.4),
                      ),
                      Text(
                        time,
                        style: _cond(
                          st.pick(50, 40),
                          ls: 1,
                        ).copyWith(shadows: const []),
                      ),
                      SizedBox(height: st.pick(4, 2)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            dateLine,
                            maxLines: 1,
                            style: _rubik(
                              st.pick(11, 10),
                              const Color(0xFFC0C7D1),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: st.pick(10, 6)),
                      _mark(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------- pencere

/// Pencerede iki satır kişi seçimi (sorumlu başta) ve kafa kafaya görseli
/// hazırlama düğmesi.
class KapismaControls extends StatelessWidget {
  const KapismaControls({super.key, required this.pick, required this.info});

  final KapismaPick pick;
  final MatchPosterInfo info;

  Future<void> _select(BuildContext context, bool home, KapismaPerson p) async {
    try {
      await precacheImage(NetworkImage(KapismaPick.imageUrlOf(p)), context);
    } catch (_) {}
    pick.select(home, p);
  }

  Future<void> _prepare(
    BuildContext context, {
    bool? side,
    bool redo = false,
  }) => pick.prepare(
    side: side,
    redo: redo,
    precache: (url) => context.mounted
        ? precacheImage(NetworkImage(url), context)
        : Future.value(),
  );

  Future<void> _redo(BuildContext context, bool home) async {
    final p = pick.person(home);
    if (p == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Görsel Yenilensin mi?'),
        content: Text(
          '${p.name} için kafa kafaya görsel yeniden hazırlanır. '
          'Her kişi için bir kez yenilenebilir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Yenile'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _prepare(context, side: home, redo: true);
    }
  }

  Widget _row(BuildContext context, bool home) {
    final side = home ? info.home : info.away;
    final people = pick.list(home);
    final selected = pick.person(home);
    final redo =
        selected != null &&
        selected.ready &&
        selected.canRedo &&
        pick.data.canMake &&
        KapismaService.canCut &&
        !pick.busy;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Row(
              children: [
                PosterLogo(url: side.logo, name: side.name, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    home ? 'EV SAHİBİ' : 'DEPLASMAN',
                    maxLines: 1,
                    style: const TextStyle(
                      color: kAdminMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 58,
              child: people.isEmpty
                  ? const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Fotoğraflı kişi yok',
                        style: TextStyle(color: kAdminMuted, fontSize: 11.5),
                      ),
                    )
                  : ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final p in people)
                          _chip(
                            p,
                            on: p.playerId == selected?.playerId,
                            onTap: pick.busy
                                ? null
                                : () => _select(context, home, p),
                          ),
                      ],
                    ),
            ),
          ),
          if (redo)
            IconButton(
              tooltip: 'Görseli Yenile',
              visualDensity: VisualDensity.compact,
              onPressed: () => _redo(context, home),
              icon: const Icon(
                Icons.refresh_rounded,
                color: Colors.white70,
                size: 20,
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(KapismaPerson p, {required bool on, VoidCallback? onTap}) {
    final first = p.name.split(RegExp(r'\s+')).first;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 52,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white10,
                    border: Border.all(
                      color: on ? kAdminAccent : Colors.white24,
                      width: on ? 2.5 : 1,
                    ),
                  ),
                  child: Image.network(
                    p.photoUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                if (p.ready)
                  const Positioned(
                    right: -2,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 8,
                      backgroundColor: Color(0xFF16A34A),
                      child: Icon(Icons.check, size: 11, color: Colors.white),
                    ),
                  ),
                if (p.manager)
                  Positioned(
                    left: -3,
                    top: -3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: _gold,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'S',
                        style: TextStyle(
                          color: _navy,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: on ? Colors.white : Colors.white60,
                fontSize: 10.5,
                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(BuildContext context) {
    const hint = TextStyle(color: Colors.white60, fontSize: 12);
    if (pick.busy) {
      return Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              pick.status.isEmpty ? 'Hazırlanıyor…' : pick.status,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
        ],
      );
    }
    final missing = pick.missing;
    final children = <Widget>[
      if (pick.error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            pick.error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFF87171), fontSize: 12),
          ),
        ),
    ];
    if (missing.isNotEmpty && pick.data.canMake && KapismaService.canCut) {
      children.addAll([
        FilledButton.icon(
          onPressed: () => _prepare(context),
          style: FilledButton.styleFrom(
            backgroundColor: kAdminAccent,
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.face_retouching_natural_rounded, size: 18),
          label: Text(
            missing.length > 1
                ? 'Kafa Kafaya Görselleri Hazırla (${missing.length})'
                : 'Kafa Kafaya Görsel Hazırla',
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Kişi başına bir kez hazırlanır (~15 sn), sonra hep kullanılır.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      ]);
    } else if (missing.isNotEmpty) {
      children.add(
        const Text(
          'Kafa kafaya görsel telefondaki uygulamadan hazırlanır; '
          'şimdilik fotoğraf kullanılıyor.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    } else {
      children.add(
        const Text(
          'Kişileri afişte sürükle, iki parmakla büyüt.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pick,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, true),
          _row(context, false),
          const SizedBox(height: 6),
          _action(context),
        ],
      ),
    );
  }
}
