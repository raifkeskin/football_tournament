import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/image_upload_service.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_logo.dart';
import '../match_poster_designs.dart';
import '../poster_background.dart';
import '../poster_look.dart';
import '../poster_share.dart';
import 'kapisma_service.dart';

// ---------------------------------------------------------------------------
// Dev Randevu afişi (eski adı Kapışma, not 28): iki takımdan birer kişi
// (sorumlu ya da futbolcu). Görünüm:
//  * Kafa Kafaya: formalı tam yan profil görselleri birbirine bakar (kişi
//    başına, yön başına bir kez üretilir; ev sahibi sağa, deplasman sola).
//  * Dekupe: kişinin kendi fotoğrafı önden, arka planı telefonda silinir
//    (yapay zekâ yok).
// Kafalar kayıtlı hizayla aynı boya ve göz hizasına getirilir. Görseli
// olmayan kişi yuvarlak fotoğrafla, kişi yoksa armayla çizilir.
// Tasarım: Gece Maçı (karartılmış stadyum zemini, köşelerden takım renginde
// ışık, ortada dikey ışık hüzmesi; üstte altın DEV RANDEVU; altta takımlar
// VS ile, tarih · hafta, saha).
// ---------------------------------------------------------------------------

/// Afişte kişilerin görünümü.
enum KapismaView {
  profile('Kafa Kafaya'),
  front('Dekupe');

  const KapismaView(this.label);

  final String label;
}

/// Bir tarafın elle ince ayarı (afiş biriminde kaydırma + büyütme).
@immutable
class KapismaAdjust {
  const KapismaAdjust({this.dx = 0, this.dy = 0, this.zoom = 1});

  final double dx;
  final double dy;
  final double zoom;
}

/// Pencerede seçili kişiler, görünüm, ad soyad, ince ayar ve görsel
/// hazırlama durumu.
class KapismaPick extends ChangeNotifier {
  KapismaPick(this.data) : home = [...data.home], away = [...data.away] {
    _home = _initial(home, KapismaFacing.right);
    _away = _initial(away, KapismaFacing.left);
    final ready =
        (_home == null || _home!.portrait(KapismaFacing.right) != null) &&
        (_away == null || _away!.portrait(KapismaFacing.left) != null);
    view = ValueNotifier(ready ? KapismaView.profile : KapismaView.front)
      ..addListener(_viewChanged);
  }

  final KapismaData data;
  final List<KapismaPerson> home;
  final List<KapismaPerson> away;

  /// Görünüm (pencerede sekme). İki kişinin de kafa kafaya görseli varsa
  /// Kafa Kafaya, yoksa Dekupe ile açılır (istemeden ücret oluşmaz).
  late final ValueNotifier<KapismaView> view;

  KapismaPerson? _home;
  KapismaPerson? _away;
  KapismaAdjust _homeAdj = const KapismaAdjust();
  KapismaAdjust _awayAdj = const KapismaAdjust();

  /// Kişinin adı soyadı afişte yazılsın mı (varsayılan kapalı).
  bool showNames = false;

  bool busy = false;
  String status = '';
  String error = '';

  /// Dekupe görünümünde eksik dekupeler kendiliğinden hazırlanır (pencere
  /// görüntüyü önceden yüklesin diye verir).
  Future<void> Function(String url)? precache;

  static KapismaPerson? _initial(List<KapismaPerson> l, KapismaFacing f) =>
      l.where((p) => p.portrait(f) != null && p.manager).firstOrNull ??
      l.where((p) => p.manager).firstOrNull ??
      l.where((p) => p.portrait(f) != null).firstOrNull ??
      l.firstOrNull;

  bool get frontal => view.value == KapismaView.front;

  KapismaPerson? person(bool home) => home ? _home : _away;
  List<KapismaPerson> list(bool home) => home ? this.home : away;
  KapismaAdjust adjust(bool home) => home ? _homeAdj : _awayAdj;

  /// Tarafın görünümdeki yönü: Kafa Kafaya'da ev sahibi sağa, deplasman
  /// sola bakar; Dekupe'de önden.
  KapismaFacing facingFor(bool home) => frontal
      ? KapismaFacing.front
      : (home ? KapismaFacing.right : KapismaFacing.left);

  KapismaPortrait? portraitFor(bool home) =>
      person(home)?.portrait(facingFor(home));

  /// Kafa Kafaya görselleri eksik seçili kişiler.
  List<(bool, KapismaPerson)> get missingProfile => [
    for (final h in const [true, false])
      if (person(h) case final p?)
        if (p.portrait(h ? KapismaFacing.right : KapismaFacing.left) == null)
          (h, p),
  ];

  /// Önizlemede önce yüklenecek görseller.
  List<String> get firstUrls => [
    for (final h in const [true, false])
      if (person(h) case final p?)
        portraitFor(h)?.url ?? SupabaseImageUploadService.hdUrl(p.photoUrl),
  ];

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
    if (frontal) ensureFront();
  }

  void setShowNames(bool v) {
    showNames = v;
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

  void _viewChanged() {
    _homeAdj = const KapismaAdjust();
    _awayAdj = const KapismaAdjust();
    error = '';
    notifyListeners();
    if (frontal) ensureFront();
  }

  void _replace(KapismaPerson p) {
    for (final l in [home, away]) {
      for (var i = 0; i < l.length; i++) {
        if (l[i].playerId == p.playerId) l[i] = p;
      }
    }
    if (_home?.playerId == p.playerId) _home = p;
    if (_away?.playerId == p.playerId) _away = p;
  }

  Future<void> _run(
    List<Future<KapismaPerson> Function(void Function(String) onStatus)> jobs,
  ) async {
    if (busy || jobs.isEmpty) return;
    busy = true;
    error = '';
    status = '';
    notifyListeners();
    try {
      for (final (i, job) in jobs.indexed) {
        final done = await job((s) {
          status = jobs.length > 1 ? '${i + 1}/${jobs.length} · $s' : s;
          notifyListeners();
        });
        for (final h in const [true, false]) {
          if (person(h)?.playerId != done.playerId) continue;
          final url = done.portrait(facingFor(h))?.url;
          if (url != null) {
            try {
              await precache?.call(url);
            } catch (_) {}
          }
        }
        _replace(done);
        notifyListeners();
      }
    } on KapismaError catch (e) {
      error = e.message;
    } catch (e) {
      debugPrint('Afiş görseli hazırlanamadı: $e');
      error = 'Görsel hazırlanamadı; tekrar deneyin.';
    } finally {
      busy = false;
      status = '';
      notifyListeners();
    }
  }

  /// Kafa kafaya görsellerini hazırlar (eksikler ya da yalnız [side] tarafı;
  /// [redo] ile yeniden).
  Future<void> prepareProfile({bool? side, bool redo = false}) {
    final targets = <(bool, KapismaPerson)>[
      if (side == null)
        ...missingProfile
      else if (person(side) case final p?)
        (side, p),
    ];
    return _run([
      for (final (h, p) in targets)
        (onStatus) => KapismaService.prepare(
          data.matchId,
          p,
          h ? KapismaFacing.right : KapismaFacing.left,
          redo: redo,
          onStatus: onStatus,
        ),
    ]);
  }

  /// Dekupe görünümünde eksik önden dekupeleri telefonda hazırlar (ücretsiz).
  Future<void> ensureFront() {
    if (!KapismaService.canCut || !data.canMake) return Future.value();
    final targets = <KapismaPerson>[
      for (final h in const [true, false])
        if (person(h) case final p?)
          if (p.portrait(KapismaFacing.front) == null) p,
    ];
    return _run([
      for (final p in targets)
        (onStatus) =>
            KapismaService.prepareFront(data.matchId, p, onStatus: onStatus),
    ]);
  }

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }
}

// ------------------------------------------------------------------ ortak

const _navy = Color(0xFF0B1220);
const _orange = Color(0xFFF26B1D);
const _gold = Color(0xFFF2C14E);
const _title = 'DEV RANDEVU';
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

  /// Saçın üstü ve baş yüksekliği.
  final double headTop;
  final double headH;

  /// Kafa Kafaya'da iki yüzün ön kenarları arası; Dekupe'de iki yüz ortası
  /// arası.
  final double gap;

  /// Gövdenin zemine eridiği aralık.
  final double fadeFrom;
  final double fadeTo;

  double frontX(bool home) => home ? w / 2 - gap / 2 : w / 2 + gap / 2;

  /// Kafa Kafaya'da kafalar az büyütülür ki kesik sırt kenarı afiş kenarına
  /// yaklaşsın; iki tarafa aynı oran (kafalar aynı boyda), en çok 1,12 kat.
  _Geo fitEdges(KapismaPick pick) {
    if (pick.frontal) return this;
    var z = 1.0;
    for (final home in const [true, false]) {
      final a = pick.portraitFor(home)?.anchor;
      if (a == null) continue;
      final dist = home ? frontX(true) : w - frontX(false);
      final need = dist * a.len / (headH * a.ar * a.front);
      if (need > z) z = need;
    }
    if (z <= 1.0) return this;
    return _Geo(
      w: w,
      headTop: headTop,
      headH: headH * (z > 1.12 ? 1.12 : z),
      gap: gap,
      fadeFrom: fadeFrom,
      fadeTo: fadeTo,
    );
  }
}

/// Afişin iki kenarında hafif karartma (kesik kenarlar yumuşak biter).
List<Widget> _edgeShade(double w, double h) => [
  for (final left in const [true, false])
    Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      height: h,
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

/// Bir tarafın kişisi: görünümdeki görseli (Kafa Kafaya'da deplasman
/// görseli geri çevrilir: sola bakan asıl hâline döner), yoksa yuvarlak
/// fotoğraf, kişi yoksa arma.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.pick,
    required this.side,
    required this.home,
    required this.geo,
  });

  final KapismaPick pick;
  final PosterSide side;
  final bool home;
  final _Geo geo;

  @override
  Widget build(BuildContext context) {
    final p = pick.person(home);
    final adj = pick.adjust(home);
    final por = pick.portraitFor(home);
    final frontal = pick.frontal;
    if (p != null && por != null) {
      final a = por.anchor;
      final flip = !home && !frontal;
      final dh = geo.headH * adj.zoom / a.len;
      final dw = dh * a.ar;
      final frontIn = flip ? (1 - a.front) * dw : a.front * dw;
      final left = geo.frontX(home) - frontIn + adj.dx;
      final top = geo.headTop - a.top * dh + adj.dy;
      final f0 = ((geo.fadeFrom - top) / dh).clamp(0.0, 0.98);
      final f1 = ((geo.fadeTo - top) / dh).clamp(f0 + 0.02, 1.0);
      Widget image = Image.network(
        por.url,
        width: dw,
        height: dh,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      if (flip) image = Transform.flip(flipX: true, child: image);
      // Kesik kenarlar (sırt ya da omuzlar) ve gövde yumuşak biter.
      image = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          colors: frontal
              ? const [
                  Color(0x00FFFFFF),
                  Colors.white,
                  Colors.white,
                  Color(0x00FFFFFF),
                ]
              : home
              ? const [Color(0x00FFFFFF), Colors.white]
              : const [Colors.white, Color(0x00FFFFFF)],
          stops: frontal
              ? const [0, 0.07, 0.93, 1]
              : home
              ? const [0, 0.06]
              : const [0.94, 1],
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
    final cx = frontal
        ? geo.frontX(home) + adj.dx
        : geo.frontX(home) + (home ? -d / 2 : d / 2) + adj.dx;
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
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: Color.lerp(side.first, Colors.black, 0.5)!,
                    ),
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

/// "5 ARALIK CUMARTESİ 22:15 · 7. HAFTA".
String _dateWeekLine(MatchPosterInfo info) {
  final date = info.longDateText.trim().isNotEmpty
      ? info.longDateText.trim()
      : [
          info.dateText,
          info.dayName,
        ].where((e) => e.trim().isNotEmpty).join(' ');
  return [
    [date.trUpper, info.timeText.trim()].where((e) => e.isNotEmpty).join(' '),
    info.weekText,
  ].where((e) => e.trim().isNotEmpty).join('  ·  ');
}

/// VS rozeti (takım adlarının arasında).
Widget _vsBadge(double size, {PosterLook? look}) => Container(
  width: size,
  height: size,
  alignment: Alignment.center,
  decoration: BoxDecoration(
    color: look?.navy ?? _navy,
    shape: BoxShape.circle,
    border: Border.all(color: look?.accent ?? _orange, width: size * 0.065),
    boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 14)],
  ),
  child: PosterText(
    'VS',
    style:
        look?.display('VS', size * 0.46) ??
        PosterLook.bodyOr(
          look,
          _cond(size * 0.46, ls: 0),
        ).copyWith(shadows: []),
  ),
);

/// Takım satırı: arma + AD · VS · AD + arma; ad soyad açıksa altında yalnız
/// "Ad Soyad".
Widget _teamsRow({
  required MatchPosterInfo info,
  required KapismaPick pick,
  required double nameSize,
  required double vsSize,
  required double crest,
  PosterLook? look,
}) {
  Widget side(bool home) {
    final s = home ? info.home : info.away;
    final p = pick.person(home);
    return Column(
      crossAxisAlignment: home
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterLook.boxOr(
          look,
          padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
          Row(
            mainAxisSize: look == null ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: home
                ? MainAxisAlignment.start
                : MainAxisAlignment.end,
            children: [
              if (home) ...[
                PosterLogo(url: s.logo, name: s.name, size: crest),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: home
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: PosterText(
                    s.fullLabel,
                    maxLines: 1,
                    style: PosterLook.bodyOr(look, _cond(nameSize)),
                  ),
                ),
              ),
              if (!home) ...[
                const SizedBox(width: 6),
                PosterLogo(url: s.logo, name: s.name, size: crest),
              ],
            ],
          ),
        ),
        if (pick.showNames && p != null) ...[
          const SizedBox(height: 3),
          PosterText(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PosterLook.bodyOr(
              look,
              _rubik(nameSize * 0.5, Colors.white),
            ).copyWith(shadows: _shadow),
          ),
        ],
      ],
    );
  }

  return Row(
    children: [
      Expanded(child: side(true)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: _vsBadge(vsSize, look: look),
      ),
      Expanded(child: side(false)),
    ],
  );
}

/// Altın yaldızlı başlık.
Widget _goldTitle(String text, double size, {double ls = 2}) => ShaderMask(
  blendMode: BlendMode.srcIn,
  shaderCallback: (r) => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFFF4C2), Color(0xFFF2C14E), Color(0xFFB7791F)],
    stops: [0, 0.55, 1],
  ).createShader(r),
  child: PosterText(
    text,
    maxLines: 1,
    style: _cond(size, ls: ls).copyWith(shadows: const []),
  ),
);

// ------------------------------------------------------------ Dev Randevu

/// Dev Randevu afişi (Gece Maçı): turnuvanın stadyum zemini karartılır,
/// köşelerden takım renginde ışık, ortada dikey ışık hüzmesi; üstte turnuva
/// adı ve altın DEV RANDEVU; altta takımlar VS ile, tarih · hafta, saha.
class DevRandevuPoster extends StatelessWidget {
  const DevRandevuPoster({super.key, required this.info, required this.pick});

  final MatchPosterInfo info;
  final KapismaPick pick;

  _Geo _base(PosterStyle st, Size size) {
    final w = size.width, h = size.height;
    return pick.frontal
        ? _Geo(
            w: w,
            headTop: h * st.pick(0.26, 0.24),
            headH: h * st.pick(0.2, 0.23),
            gap: w * 0.48,
            fadeFrom: h * st.pick(0.58, 0.58),
            fadeTo: h * st.pick(0.78, 0.8),
          )
        : _Geo(
            w: w,
            headTop: h * st.pick(0.225, 0.2),
            headH: h * st.pick(0.29, 0.33),
            gap: w * 0.13,
            fadeFrom: h * st.pick(0.64, 0.66),
            fadeTo: h * st.pick(0.84, 0.86),
          );
  }

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width, h = size.height;
    Widget glow(bool home) {
      final c = home ? info.home.first : info.away.first;
      return Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(home ? -1.1 : 1.1, 0.45),
                radius: 0.95,
                colors: [c.withValues(alpha: 0.75), c.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      );
    }

    final look = PosterLook.of(context);
    final navy = look?.deep ?? _navy;
    return ListenableBuilder(
      listenable: pick,
      builder: (context, _) {
        final geo = _base(st, size).fitEdges(pick);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: Image(
                image: PosterBackground.photoOf(context),
                fit: BoxFit.cover,
              ),
            ),
            Positioned.fill(
              child: ColoredBox(
                color:
                    look?.deep.withValues(alpha: 0.8) ??
                    const Color(0xC7050A14),
              ),
            ),
            glow(true),
            glow(false),
            // Ortada dikey ışık hüzmesi.
            Positioned(
              left: w / 2 - 16,
              top: h * 0.1,
              width: 32,
              height: h * 0.66,
              child: IgnorePointer(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x00FFFFFF),
                      Colors.white,
                      Colors.white,
                      Color(0x00FFFFFF),
                    ],
                    stops: [0, 0.3, 0.6, 1],
                  ).createShader(r),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0x00FFFFFF),
                          Color(0x59FFF4D6),
                          Color(0x00FFFFFF),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _Figure(pick: pick, side: info.away, home: false, geo: geo),
            _Figure(pick: pick, side: info.home, home: true, geo: geo),
            ..._edgeShade(w, h),
            // Alt karartma: yazılar her zeminde okunsun.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: h * 0.4,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        navy.withValues(alpha: 0),
                        navy.withValues(alpha: 0.7),
                        navy.withValues(alpha: 0.97),
                      ],
                      stops: const [0, 0.38, 0.62],
                    ),
                  ),
                ),
              ),
            ),
            if (look != null)
              Positioned.fill(
                child: PosterLookDecor(look: look, top: look.isCross),
              ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: h * 0.2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        navy.withValues(alpha: 0.8),
                        navy.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            for (final home in const [true, false])
              Positioned(
                left: home ? 0 : w / 2,
                top: h * 0.18,
                width: w / 2,
                height: h * 0.6,
                child: _AdjustArea(pick: pick, home: home),
              ),
            Positioned(
              left: 12,
              right: 12,
              top: h * st.pick(0.03, 0.025),
              child: IgnorePointer(
                child: Column(
                  children: [
                    PosterText(
                      info.leagueName.trim().trUpper,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PosterLook.bodyOr(
                        look,
                        PosterLook.bodyOf(
                          context,
                          _rubik(
                            st.pick(9.5, 8.5),
                            const Color(0xFFE2E8F0),
                            ls: 2.6,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: st.pick(4, 2)),
                    if (look == null)
                      _goldTitle(_title, st.pick(52, 42), ls: 3)
                    else
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: PosterText(
                          _title,
                          maxLines: 1,
                          style: look.display(
                            _title,
                            st.pick(52, 42),
                            color: look.accent,
                            spacing: look.isCross ? 2 : 1.5,
                            shadows: _shadow,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              top: h * st.pick(0.74, 0.69),
              child: IgnorePointer(
                child: _teamsRow(
                  look: look,
                  info: info,
                  pick: pick,
                  nameSize: st.pick(21, 18),
                  vsSize: st.pick(34, 30),
                  crest: st.pick(26, 22),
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
                    PosterLook.boxOr(
                      look,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 5,
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: PosterText(
                              _dateWeekLine(info),
                              maxLines: 1,
                              style: PosterLook.bodyOr(
                                look,
                                PosterLook.bodyOf(
                                  context,
                                  _rubik(st.pick(12, 11), Colors.white),
                                ),
                              ),
                            ),
                          ),
                          if (info.pitchName.trim().isNotEmpty) ...[
                            SizedBox(height: st.pick(4, 3)),
                            PosterText(
                              info.pitchName.trim().trUpper,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PosterLook.bodyOr(
                                look,
                                PosterLook.bodyOf(
                                  context,
                                  _rubik(
                                    st.pick(11, 10),
                                    const Color(0xFFC0C7D1),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(
                      height: st.pick(10, 6) + PosterLook.footGap(context),
                    ),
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

// ------------------------------------------------------------- pencere

/// Afiş penceresinde (mevcut pencere düzeni): Görünüm sekmesi, Ad Soyad
/// anahtarı, iki satır kişi seçimi (sorumlu başta) ve Kafa Kafaya'da eksik
/// görsel için hazırlama düğmesi.
class KapismaControls extends StatefulWidget {
  const KapismaControls({super.key, required this.pick, required this.info});

  final KapismaPick pick;
  final MatchPosterInfo info;

  @override
  State<KapismaControls> createState() => _KapismaControlsState();
}

class _KapismaControlsState extends State<KapismaControls> {
  KapismaPick get pick => widget.pick;

  @override
  void initState() {
    super.initState();
    pick.precache = (url) => mounted
        ? precacheImage(NetworkImage(url), context)
        : Future<void>.value();
    // Dekupe ile açıldıysa eksik dekupeler hemen hazırlanır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pick.frontal) pick.ensureFront();
    });
  }

  @override
  void dispose() {
    pick.precache = null;
    super.dispose();
  }

  Future<void> _select(bool home, KapismaPerson p) async {
    final url =
        p
            .portrait(
              pick.frontal
                  ? KapismaFacing.front
                  : (home ? KapismaFacing.right : KapismaFacing.left),
            )
            ?.url ??
        SupabaseImageUploadService.hdUrl(p.photoUrl);
    try {
      await precacheImage(NetworkImage(url), context);
    } catch (_) {}
    pick.select(home, p);
  }

  Future<void> _redo(bool home) async {
    final p = pick.person(home);
    if (p == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const PosterText('Görsel Yenilensin mi?'),
        content: PosterText('${p.name} için görsel yeniden hazırlanır.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const PosterText('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const PosterText('Yenile'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await pick.prepareProfile(side: home, redo: true);
    }
  }

  Widget _row(bool home) {
    final side = home ? widget.info.home : widget.info.away;
    final people = pick.list(home);
    final selected = pick.person(home);
    final por = pick.portraitFor(home);
    final redo =
        !pick.frontal &&
        por != null &&
        por.canRedo &&
        pick.data.canMake &&
        pick.data.aiOn &&
        KapismaService.canCut &&
        !pick.busy;
    final facing = pick.facingFor(home);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Row(
              children: [
                PosterLogo(url: side.logo, name: side.name, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: PosterText(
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
              height: 56,
              child: people.isEmpty
                  ? const Align(
                      alignment: Alignment.centerLeft,
                      child: PosterText(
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
                            ready: p.portrait(facing) != null,
                            onTap: pick.busy ? null : () => _select(home, p),
                          ),
                      ],
                    ),
            ),
          ),
          if (redo)
            IconButton(
              tooltip: 'Görseli Yenile',
              visualDensity: VisualDensity.compact,
              onPressed: () => _redo(home),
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

  Widget _chip(
    KapismaPerson p, {
    required bool on,
    required bool ready,
    VoidCallback? onTap,
  }) {
    final first = p.name.split(RegExp(r'\s+')).first;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 50,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 40,
                  height: 40,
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
                if (ready)
                  const Positioned(
                    right: -2,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 7.5,
                      backgroundColor: Color(0xFF16A34A),
                      child: Icon(Icons.check, size: 10, color: Colors.white),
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
                        color: PosterLook.accentOf(context, _gold),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const PosterText(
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
            const SizedBox(height: 2),
            PosterText(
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

  Widget _action() {
    if (pick.busy) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            PosterText(
              pick.status.isEmpty ? 'Hazırlanıyor…' : pick.status,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ],
        ),
      );
    }
    final children = <Widget>[
      if (pick.error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: PosterText(
            pick.error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFF87171), fontSize: 12),
          ),
        ),
      if (!pick.frontal &&
          pick.missingProfile.isNotEmpty &&
          pick.data.canMake &&
          pick.data.aiOn &&
          KapismaService.canCut)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: FilledButton(
            onPressed: () => pick.prepareProfile(),
            style: FilledButton.styleFrom(
              backgroundColor: kAdminAccent,
              foregroundColor: kAdminOnAccent,
              minimumSize: const Size.fromHeight(40),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
            child: const PosterText('Kafa Kafaya Görsel Hazırla'),
          ),
        ),
    ];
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
          const SizedBox(height: 8),
          PosterDesignTabs<KapismaView>(
            value: pick.view,
            values: KapismaView.values,
            label: (v) => v.label,
            rowLabel: 'Görünüm',
          ),
          PosterControlRow(
            label: 'Ad Soyad',
            child: Row(
              children: [
                const Expanded(
                  child: PosterText(
                    'Afişte yazılsın',
                    style: TextStyle(color: Colors.white70, fontSize: 13.5),
                  ),
                ),
                SizedBox(
                  height: 30,
                  child: FittedBox(
                    child: Switch.adaptive(
                      value: pick.showNames,
                      activeTrackColor: kAdminAccent,
                      onChanged: pick.setShowNames,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _row(true),
          _row(false),
          _action(),
        ],
      ),
    );
  }
}
