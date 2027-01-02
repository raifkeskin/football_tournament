import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_logo.dart';
import 'app_photo_picker.dart';
import 'duo_cutout.dart';
import 'match_poster_designs.dart';
import 'poster_background.dart';
import 'poster_look.dart';
import 'poster_share.dart';

// ---------------------------------------------------------------------------
// Maç öncesi iki fotoğraflı afişler: her takımın ayrı fotoğrafı, afişte ayrı
// ayrı sürüklenip yakınlaştırılır; fotoğraf kendi alanını hep doldurur.
// A · Üst / Alt (takım fotoğrafları), B · Karşı Karşıya (tekli, dekupe).
// ---------------------------------------------------------------------------

/// Seçilebilir hazır fotoğraf (uygulamadan).
class DuoPhotoChoice {
  const DuoPhotoChoice(this.url, {this.label = ''});

  final String url;

  /// Kişi adı (tekli) ya da maç tarihi (takım fotoğrafı).
  final String label;
}

/// İki tarafın fotoğrafı, kadrajı ve hazır seçenekleri.
class DuoPhotos extends ChangeNotifier {
  DuoPhotos({required this.homeChoices, required this.awayChoices})
    : _home = _first(homeChoices),
      _away = _first(awayChoices),
      _homeUrl = homeChoices.isEmpty ? '' : homeChoices.first.url,
      _awayUrl = awayChoices.isEmpty ? '' : awayChoices.first.url;

  static ImageProvider? _first(List<DuoPhotoChoice> c) =>
      c.isEmpty ? null : NetworkImage(c.first.url);

  final List<DuoPhotoChoice> homeChoices;
  final List<DuoPhotoChoice> awayChoices;

  ImageProvider? _home;
  ImageProvider? _away;
  String _homeUrl;
  String _awayUrl;
  PhotoFrame _homeFrame = const PhotoFrame(align: Alignment.center);
  PhotoFrame _awayFrame = const PhotoFrame(align: Alignment.center);

  ImageProvider? photo(bool home) => home ? _home : _away;
  PhotoFrame frame(bool home) => home ? _homeFrame : _awayFrame;

  /// Seçili hazır fotoğrafın adresi (telefondan seçildiyse boş).
  String url(bool home) => home ? _homeUrl : _awayUrl;
  List<DuoPhotoChoice> choices(bool home) => home ? homeChoices : awayChoices;

  /// Önizlemede çizilecek ilk fotoğrafların adresleri (önceden yüklenir).
  List<String> get firstUrls => [
    if (_homeUrl.isNotEmpty) _homeUrl,
    if (_awayUrl.isNotEmpty) _awayUrl,
  ];

  void set(bool home, ImageProvider? image, String url) {
    if (home) {
      _home = image;
      _homeUrl = url;
      _homeFrame = const PhotoFrame(align: Alignment.center);
    } else {
      _away = image;
      _awayUrl = url;
      _awayFrame = const PhotoFrame(align: Alignment.center);
    }
    notifyListeners();
  }

  void setFrame(bool home, PhotoFrame f) {
    if (home) {
      _homeFrame = f;
    } else {
      _awayFrame = f;
    }
    notifyListeners();
  }
}

/// Afişte bir tarafın fotoğraf alanı: fotoğraf alanı kaplar (cover), kadraj
/// yalnız taşan kısımda kayar, yakınlaştırma kendi noktasında büyür; bu
/// yüzden kenarda boşluk kalmaz. Sürükle / iki parmakla yakınlaştır.
class _DuoPhotoArea extends StatefulWidget {
  const _DuoPhotoArea({
    required this.photos,
    required this.home,
    required this.side,
  });

  final DuoPhotos photos;
  final bool home;
  final PosterSide side;

  @override
  State<_DuoPhotoArea> createState() => _DuoPhotoAreaState();
}

class _DuoPhotoAreaState extends State<_DuoPhotoArea> {
  double _zoomStart = 1;
  Offset _last = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final image = widget.photos.photo(widget.home);
    final frame = widget.photos.frame(widget.home);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final Widget child = image == null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFF0B1220),
                      Color.lerp(
                        widget.side.first,
                        const Color(0xFF0B1220),
                        0.35,
                      )!,
                    ],
                  ),
                ),
                child: Center(
                  child: Opacity(
                    opacity: 0.22,
                    child: PosterLogo(
                      url: widget.side.logo,
                      name: widget.side.name,
                      size: size.shortestSide * 0.7,
                    ),
                  ),
                ),
              )
            : PosterZoomedPhoto(image: image, frame: frame, size: size);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: image == null
              ? null
              : (d) {
                  _zoomStart = frame.zoom;
                  _last = d.localFocalPoint;
                },
          onScaleUpdate: image == null
              ? null
              : (d) {
                  final f = widget.photos.frame(widget.home);
                  final delta = d.localFocalPoint - _last;
                  _last = d.localFocalPoint;
                  final kx = 2 / (size.width * 0.6 * f.zoom);
                  final ky = 2 / (size.height * 0.6 * f.zoom);
                  widget.photos.setFrame(
                    widget.home,
                    PhotoFrame(
                      align: Alignment(
                        (f.align.x - delta.dx * kx).clamp(-1.0, 1.0),
                        (f.align.y - delta.dy * ky).clamp(-1.0, 1.0),
                      ),
                      zoom: (_zoomStart * d.scale).clamp(0.3, 3.0),
                    ),
                  );
                },
          child: ClipRect(child: child),
        );
      },
    );
  }
}

const _gold = Color(0xFFF2C14E);
const _navy = Color(0xFF050C1E);
const _sub = Color(0xFFC0C7D1);
const _shadow = [
  Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 2)),
];

TextStyle _cond(
  double size, {
  Color color = Colors.white,
  bool italic = false,
}) => GoogleFonts.barlowCondensed(
  fontSize: size,
  color: color,
  fontWeight: FontWeight.w800,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  height: 1.05,
  letterSpacing: 0.5,
);

TextStyle _rubik(double size, Color color, {double ls = 0.6}) =>
    GoogleFonts.rubik(
      fontSize: size,
      color: color,
      fontWeight: FontWeight.w700,
      letterSpacing: ls,
      height: 1.1,
    );

Widget _mark() => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    const AppLogo(size: 18),
    const SizedBox(width: 6),
    Text(
      'LİG MASASI',
      style: _cond(11, italic: true).copyWith(letterSpacing: 2),
    ),
  ],
);

String _dateLine(MatchPosterInfo info) {
  final d = info.longDateText.trim().isNotEmpty
      ? info.longDateText.trim()
      : [
          info.dateText,
          info.dayName,
        ].where((e) => e.trim().isNotEmpty).join(' ');
  return d.trUpper;
}

String _time(MatchPosterInfo info) {
  final t = info.timeText.trim();
  return t.isEmpty ? '--.--' : t.replaceAll(':', '.');
}

/// A · Üst / Alt: ev sahibi fotoğrafı üstte, deplasman altta; ortada saat
/// bandı. Takım fotoğraflarına uygun.
class DuoStackPoster extends StatelessWidget {
  const DuoStackPoster({super.key, required this.info, required this.photos});

  final MatchPosterInfo info;
  final DuoPhotos photos;

  Widget _tag(PosterSide s, Color navy, PosterLook? look) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterLogo(url: s.logo, name: s.name, size: 24),
        const SizedBox(width: 6),
        PosterText(s.fullLabel, style: PosterLook.bodyOr(look, _cond(12))),
      ],
    );
    if (look != null) {
      return look.box(
        padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
        child: row,
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
        color: navy.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final h = st.format.size.height;
    const band = 76.0;
    final half = h / 2 - band / 2;
    final week = info.weekText;
    final look = PosterLook.of(context);
    final navy = look?.navy ?? _navy;
    final gold = look?.accent ?? PosterLook.accentOf(context, _gold);
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: navy)),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: half,
            child: _DuoPhotoArea(photos: photos, home: true, side: info.home),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: half,
            child: _DuoPhotoArea(photos: photos, home: false, side: info.away),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: half,
            height: band,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  color: navy,
                  border: Border.symmetric(
                    horizontal: BorderSide(color: gold, width: 2),
                  ),
                ),
                child: Stack(
                  children: [
                    if (look != null)
                      Positioned.fill(
                        child: PosterLookDecor(look: look, band: true),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: PosterText(
                                    [
                                      week,
                                      'MAÇ GÜNÜ',
                                    ].where((e) => e.isNotEmpty).join(' · '),
                                    maxLines: 1,
                                    style: PosterLook.bodyOr(
                                      look,
                                      PosterLook.bodyOf(
                                        context,
                                        _rubik(8.5, gold, ls: 2),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                PosterText(
                                  _time(info),
                                  style:
                                      look?.display(_time(info), 28) ??
                                      PosterLook.bodyOf(
                                        context,
                                        GoogleFonts.russoOne(
                                          fontSize: 28,
                                          color: Colors.white,
                                          height: 1,
                                        ),
                                      ),
                                ),
                                const SizedBox(height: 3),
                                PosterText(
                                  [
                                    _dateLine(info),
                                    info.pitchName.trim().trUpper,
                                  ].where((e) => e.isNotEmpty).join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PosterLook.bodyOr(
                                    look,
                                    PosterLook.bodyOf(
                                      context,
                                      _rubik(8.5, _sub),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PosterText(
                            'VS',
                            style:
                                look?.display('VS', 40, color: gold) ??
                                PosterLook.bodyOr(
                                  look,
                                  PosterLook.bodyOf(
                                    context,
                                    _cond(40, color: gold, italic: true),
                                  ),
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 10,
            top: half - 36,
            child: IgnorePointer(child: _tag(info.home, navy, look)),
          ),
          Positioned(
            left: 10,
            bottom: 10,
            child: IgnorePointer(child: _tag(info.away, navy, look)),
          ),
          Positioned(
            left: 10,
            right: 10,
            top: 10,
            child: IgnorePointer(
              child: Row(
                children: [
                  _mark(),
                  const Spacer(),
                  PosterLogo(
                    url: info.leagueLogo,
                    name: info.leagueName,
                    size: 30,
                    shadow: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// B · Karşı Karşıya: zemin iki takımın renginde (ev sahibi sol, deplasman
/// sağ), iki kişi arka planı silinmiş (dekupe) iri ve aynı kafa boyunda;
/// üstte MAÇ GÜNÜ + turnuva arması, altta armalar ve maç bilgisi. Tekli
/// fotoğraflara (sorumlu, oyuncu) uygun. Dekupe yapılamazsa (web) fotoğraf
/// yuvarlak köşeli kartta.
class KarsiKarsiyaPoster extends StatelessWidget {
  const KarsiKarsiyaPoster({
    super.key,
    required this.info,
    required this.photos,
  });

  final MatchPosterInfo info;
  final DuoPhotos photos;

  /// Zemin rengi: beyaz / çok açık takım rengi yerine ikinci renk.
  static Color _tone(PosterSide s) {
    bool light(Color c) => c.computeLuminance() > 0.62;
    if (!light(s.first)) return s.first;
    if (!light(s.second)) return s.second;
    return const Color(0xFF3A4556);
  }

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width, h = size.height;
    final story = st.format == PosterFormat.story;
    final look = PosterLook.of(context);
    final hc = _tone(info.home);
    final ac = _tone(info.away);
    final mid = Color.lerp(hc, ac, 0.5)!;
    final deep = Color.lerp(mid, Colors.black, 0.82)!;
    // Kişi alanları (yarıdan geniş; ortada üst üste biner).
    final area = Size(w * 0.70, story ? h * 0.70 : h * 0.80);
    final areaTop = story ? h * 0.19 : h * 0.138;
    final head = story ? 150.0 : 100.0;
    const titleShadow = [Shadow(color: Color(0x99000000), blurRadius: 10)];
    TextStyle titleStyle() =>
        look?.display('MAÇ GÜNÜ', 25, shadows: titleShadow) ??
        _cond(27, italic: true).copyWith(shadows: titleShadow);
    TextStyle body(double s, Color c, {FontWeight fw = FontWeight.w800}) =>
        PosterLook.bodyOr(
          look,
          PosterLook.bodyOf(context, _cond(s, color: c)),
        ).copyWith(fontWeight: fw, shadows: _shadow);
    Widget person(bool home) => Positioned(
      left: home ? -w * 0.08 : null,
      right: home ? null : -w * 0.08,
      top: areaTop,
      width: area.width,
      height: area.height,
      child: IgnorePointer(
        child: _CutPerson(
          photos: photos,
          home: home,
          side: home ? info.home : info.away,
          head: head,
          tx: home ? 0.45 : 0.55,
        ),
      ),
    );
    final line = [
      _dateLine(info),
      _time(info),
      info.pitchName.trim().trUpper,
    ].where((e) => e.isNotEmpty && e != '--.--').join('  ·  ');
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color.lerp(hc, Colors.black, 0.45)!,
                  hc,
                  mid,
                  ac,
                  Color.lerp(ac, Colors.black, 0.45)!,
                ],
                stops: const [0, 0.3, 0.5, 0.7, 1],
              ),
            ),
          ),
          const IgnorePointer(child: CustomPaint(painter: _Stripes())),
          Positioned(
            left: -w * 0.17,
            top: areaTop - 20,
            child: _glow(Color.lerp(hc, Colors.white, 0.35)!, w * 0.83),
          ),
          Positioned(
            right: -w * 0.17,
            top: areaTop - 20,
            child: _glow(Color.lerp(ac, Colors.white, 0.35)!, w * 0.83),
          ),
          const IgnorePointer(child: CustomPaint(painter: _Swoosh())),
          person(false),
          person(true),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                    Colors.transparent,
                    deep.withValues(alpha: 0.9),
                    deep,
                  ],
                  stops: const [0, 0.16, 0.5, 0.76, 1],
                ),
              ),
            ),
          ),
          // Sürükle / yakınlaştır: sol yarı ev sahibi, sağ yarı deplasman.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: w / 2,
            child: _FrameDrag(photos: photos, home: true, size: area),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: w / 2,
            child: _FrameDrag(photos: photos, home: false, size: area),
          ),
          IgnorePointer(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, story ? 40 : 18, 16, 12),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PosterText('MAÇ GÜNÜ', style: titleStyle()),
                        const SizedBox(width: 12),
                        Container(
                          width: 46,
                          height: 46,
                          padding: const EdgeInsets.all(5),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: PosterLogo(
                            url: info.leagueLogo,
                            name: info.leagueName,
                            size: 36,
                          ),
                        ),
                        const SizedBox(width: 12),
                        PosterText('MAÇ GÜNÜ', style: titleStyle()),
                      ],
                    ),
                  ),
                  if (info.weekText.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    PosterText(
                      info.weekText,
                      style: body(11, Colors.white.withValues(alpha: 0.85)),
                    ),
                  ],
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PosterLogo(
                        url: info.home.logo,
                        name: info.home.name,
                        size: 44,
                      ),
                      const SizedBox(width: 16),
                      PosterLogo(
                        url: info.away.logo,
                        name: info.away.name,
                        size: 44,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  PosterText(
                    '${info.home.fullLabel}  v  ${info.away.fullLabel}',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: body(14, Colors.white),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: PosterText(
                      line,
                      maxLines: 1,
                      style: body(11.5, Colors.white70, fw: FontWeight.w700),
                    ),
                  ),
                  SizedBox(height: 10 + PosterLook.footGap(context)),
                  _mark(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _glow(Color c, double size) => IgnorePointer(
  child: Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: RadialGradient(
        colors: [c.withValues(alpha: 0.55), c.withValues(alpha: 0)],
      ),
    ),
  ),
);

Widget _fade(Widget child, Gradient g) => ShaderMask(
  blendMode: BlendMode.dstIn,
  shaderCallback: g.createShader,
  child: child,
);

/// Bir tarafın kişisi. Dekupe hazırsa kafa [head] boyunda, saç üstü alanın
/// 0,12'sinde, yüz ortası [tx]'te (iki taraf böylece aynı boy ve hizada);
/// kadraj (sürükle / yakınlaştır) bunun üstüne uygulanır. Fotoğraf yoksa
/// soluk takım arması, dekupe yapılamazsa kartta fotoğraf.
class _CutPerson extends StatelessWidget {
  const _CutPerson({
    required this.photos,
    required this.home,
    required this.side,
    required this.head,
    required this.tx,
  });

  final DuoPhotos photos;
  final bool home;
  final PosterSide side;
  final double head;
  final double tx;

  @override
  Widget build(BuildContext context) {
    final image = photos.photo(home);
    final frame = photos.frame(home);
    return LayoutBuilder(
      builder: (context, box) {
        final s = box.biggest;
        if (image == null) {
          return Align(
            alignment: Alignment(tx * 2 - 1, -0.35),
            child: Opacity(
              opacity: 0.28,
              child: PosterLogo(
                url: side.logo,
                name: side.name,
                size: s.width * 0.62,
              ),
            ),
          );
        }
        if (!duoCutSupported) return _card(image, frame, s);
        return FutureBuilder<DuoCut?>(
          future: duoCutOf(image, photos.url(home)),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return Align(
                alignment: Alignment(tx * 2 - 1, -0.3),
                child: const SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white70,
                  ),
                ),
              );
            }
            final cut = snap.data;
            if (cut == null) return _card(image, frame, s);
            return _placed(cut, frame, s);
          },
        );
      },
    );
  }

  Widget _placed(DuoCut cut, PhotoFrame frame, Size s) {
    final a = cut.anchor;
    final len = a.len.clamp(0.12, 0.9);
    final dh = head / len * frame.zoom;
    final dw = dh * a.ar;
    // Kaydırma: alanın en çok %30'u (sürükleme parmağı izler).
    final ox = -frame.align.x * s.width * 0.3;
    final oy = -frame.align.y * s.height * 0.3;
    final left = tx * s.width - a.front * dw + ox;
    final top = s.height * 0.12 - a.top * dh + oy;
    // Altı zemine erir; fotoğrafın kestiği yan kenar (omuz) sert kalmasın.
    final img = _fade(
      _fade(
        Image(
          image: cut.image,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.high,
        ),
        const LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, 0.08, 0.92, 1],
        ),
      ),
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.68, 1],
      ),
    );
    // Alan kırpılmaz (gövde ortada öbür kişinin altına uzanır); afiş kendi
    // kenarında kırpar.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: left, top: top, width: dw, height: dh, child: img),
      ],
    );
  }

  /// Dekupe yoksa: fotoğraf yuvarlak köşeli, beyaz kenarlı kartta.
  Widget _card(ImageProvider image, PhotoFrame frame, Size s) {
    final cw = s.width * 0.58, ch = s.height * 0.6;
    return Stack(
      children: [
        Positioned(
          left: (s.width - cw) / 2,
          top: s.height * 0.06,
          width: cw,
          height: ch,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(color: Color(0x80000000), blurRadius: 18),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, b) => PosterZoomedPhoto(
                image: image,
                frame: frame,
                size: b.biggest,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bir tarafın kadrajını sürükleme / iki parmakla yakınlaştırma.
class _FrameDrag extends StatefulWidget {
  const _FrameDrag({
    required this.photos,
    required this.home,
    required this.size,
  });

  final DuoPhotos photos;
  final bool home;
  final Size size;

  @override
  State<_FrameDrag> createState() => _FrameDragState();
}

class _FrameDragState extends State<_FrameDrag> {
  double _zoomStart = 1;
  Offset _last = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final on = widget.photos.photo(widget.home) != null;
    final size = widget.size;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: !on
          ? null
          : (d) {
              _zoomStart = widget.photos.frame(widget.home).zoom;
              _last = d.localFocalPoint;
            },
      onScaleUpdate: !on
          ? null
          : (d) {
              final f = widget.photos.frame(widget.home);
              final delta = d.localFocalPoint - _last;
              _last = d.localFocalPoint;
              final kx = 2 / (size.width * 0.6 * f.zoom);
              final ky = 2 / (size.height * 0.6 * f.zoom);
              widget.photos.setFrame(
                widget.home,
                PhotoFrame(
                  align: Alignment(
                    (f.align.x - delta.dx * kx).clamp(-1.0, 1.0),
                    (f.align.y - delta.dy * ky).clamp(-1.0, 1.0),
                  ),
                  zoom: (_zoomStart * d.scale).clamp(0.5, 2.5),
                ),
              );
            },
    );
  }
}

/// Zeminde dikey açık / koyu şeritler.
class _Stripes extends CustomPainter {
  const _Stripes();

  @override
  void paint(Canvas c, Size s) {
    const bands = [
      (0.04, 0.07, 0.07),
      (0.16, 0.05, -0.10),
      (0.27, 0.09, 0.06),
      (0.43, 0.04, -0.08),
      (0.55, 0.08, 0.07),
      (0.70, 0.05, -0.10),
      (0.80, 0.09, 0.06),
      (0.93, 0.05, -0.08),
    ];
    for (final (x, bw, a) in bands) {
      c.drawRect(
        Rect.fromLTWH(x * s.width, 0, bw * s.width, s.height),
        Paint()
          ..color = (a > 0 ? Colors.white : Colors.black).withValues(
            alpha: a.abs(),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes old) => false;
}

/// Alttan sağa kıvrılan ışık çizgisi.
class _Swoosh extends CustomPainter {
  const _Swoosh();

  @override
  void paint(Canvas c, Size s) {
    final path = Path()
      ..moveTo(s.width * 0.05, s.height * 0.98)
      ..cubicTo(
        s.width * 0.45,
        s.height * 0.86,
        s.width * 0.7,
        s.height * 0.62,
        s.width * 1.05,
        s.height * 0.5,
      );
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..color = Colors.white.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_Swoosh old) => false;
}

/// Pencerede iki satır: Ev sahibi / Deplasman fotoğrafı. Hazır fotoğraflar
/// (takım fotoğrafları en yeni maçtan başlayarak ya da sorumlu / oyuncular)
/// ve telefondan seçim.
class DuoPhotoControls extends StatelessWidget {
  const DuoPhotoControls({
    super.key,
    required this.photos,
    required this.info,
    required this.emptyText,
    this.duo,
    this.leagueId,
  });

  final DuoPhotos photos;
  final MatchPosterInfo info;

  /// Sezon / takım kimlikleri ("Uygulamadan Seç" için).
  final MatchDuoChoices? duo;
  final String? leagueId;

  /// Hazır fotoğraf yoksa satırda yazan.
  final String emptyText;

  Future<void> _pick(BuildContext context, bool home) async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (f == null || !context.mounted) return;
      final image = MemoryImage(await f.readAsBytes());
      if (!context.mounted) return;
      await precacheImage(image, context);
      photos.set(home, image, '');
    } catch (_) {
      // Seçilemezse mevcut fotoğraf kalır.
    }
  }

  /// Uygulamadaki fotoğraflardan (yıldızladıklarım / bu takımın maç
  /// fotoğrafları).
  Future<void> _pickFromApp(BuildContext context, bool home) async {
    final team = home ? duo?.homeTeamId : duo?.awayTeamId;
    final url = await showAppPhotoPicker(
      context,
      seasonId: duo?.seasonId,
      leagueId: leagueId,
      teamIds: [if ((team ?? '').isNotEmpty) team!],
    );
    if (url != null && context.mounted) await _use(context, home, url);
  }

  Future<void> _use(BuildContext context, bool home, String url) async {
    final image = NetworkImage(url);
    try {
      await precacheImage(image, context);
    } catch (_) {}
    photos.set(home, image, url);
  }

  Widget _row(BuildContext context, bool home) {
    final side = home ? info.home : info.away;
    final choices = photos.choices(home);
    final selected = photos.url(home);
    final phoneOn = selected.isEmpty && photos.photo(home) != null;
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
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _thumbBox(
                    on: phoneOn,
                    onTap: () => _pick(context, home),
                    child: const Icon(
                      Icons.add_photo_alternate_outlined,
                      color: Colors.white70,
                      size: 22,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _thumbBox(
                      on: false,
                      onTap: () => _pickFromApp(context, home),
                      child: const Icon(
                        Icons.collections_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                  ),
                  if (choices.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Center(
                        child: PosterText(
                          emptyText,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ),
                  // Açılamayan (dosyası silinmiş) fotoğraf boş kutu bırakmaz.
                  for (final c in choices)
                    HideIfBroken(
                      key: ValueKey(c.url),
                      url: c.url,
                      builder: (image) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _thumbBox(
                          on: c.url == selected,
                          onTap: () => _use(context, home, c.url),
                          child: image,
                        ),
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

  Widget _thumbBox({
    required bool on,
    required VoidCallback onTap,
    required Widget child,
  }) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 46,
      height: 46,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: on ? kAdminAccent : Colors.white24,
          width: on ? 2.5 : 1,
        ),
      ),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, true),
          _row(context, false),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: PosterText(
              'Fotoğrafları afişte ayrı ayrı sürükle, iki parmakla yakınlaştır.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
