import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_logo.dart';
import 'app_photo_picker.dart';
import 'match_poster_designs.dart';
import 'poster_background.dart';
import 'poster_look.dart';
import 'poster_share.dart';

// ---------------------------------------------------------------------------
// Maç öncesi iki fotoğraflı afişler: her takımın ayrı fotoğrafı, afişte ayrı
// ayrı sürüklenip yakınlaştırılır; fotoğraf kendi alanını hep doldurur.
// A · Üst / Alt (takım fotoğrafları), B · Çapraz Bölünme (tekli).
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

/// B · Çapraz Bölünme: afiş çaprazlama ikiye bölünür (ev sahibi sol,
/// deplasman sağ), ortada VS; altta takımlar ve maç bilgisi. Tekli
/// fotoğraflara (sorumlu, oyuncu) uygun.
class DuoSplitPoster extends StatelessWidget {
  const DuoSplitPoster({super.key, required this.info, required this.photos});

  final MatchPosterInfo info;
  final DuoPhotos photos;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final regionW = w * 0.62;
    final look = PosterLook.of(context);
    final navy = look?.navy ?? _navy;
    final gold = look?.accent ?? PosterLook.accentOf(context, _gold);
    Widget team(PosterSide s, bool right) => Row(
      mainAxisAlignment: right
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: [
        if (!right) ...[
          PosterLogo(url: s.logo, name: s.name, size: 26),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: PosterText(
            s.fullLabel,
            maxLines: 2,
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: PosterLook.bodyOr(
              look,
              PosterLook.bodyOf(context, _cond(12)),
            ).copyWith(shadows: _shadow),
          ),
        ),
        if (right) ...[
          const SizedBox(width: 6),
          PosterLogo(url: s.logo, name: s.name, size: 26),
        ],
      ],
    );
    Widget dot() => Container(
      width: 3,
      height: 3,
      margin: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: gold, shape: BoxShape.circle),
    );
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: navy)),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: regionW,
            child: ClipPath(
              clipper: const _SplitClip(left: true),
              child: _DuoPhotoArea(photos: photos, home: true, side: info.home),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: regionW,
            child: ClipPath(
              clipper: const _SplitClip(left: false),
              child: _DuoPhotoArea(
                photos: photos,
                home: false,
                side: info.away,
              ),
            ),
          ),
          if (look != null)
            Positioned.fill(
              child: PosterLookDecor(look: look, top: look.isCross),
            ),
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _SplitLine(gold))),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 26),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      navy.withValues(alpha: 0.7),
                      navy.withValues(alpha: 0),
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    PosterLogo(
                      url: info.leagueLogo,
                      name: info.leagueName,
                      size: 28,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PosterText(
                            info.leagueName.trim().trUpper,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PosterLook.bodyOr(
                              look,
                              PosterLook.bodyOf(
                                context,
                                _cond(12, italic: true),
                              ),
                            ).copyWith(shadows: _shadow),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: PosterText(
                              [
                                info.weekText,
                                'MAÇ GÜNÜ',
                              ].where((e) => e.isNotEmpty).join(' · '),
                              maxLines: 1,
                              style: PosterLook.bodyOr(
                                look,
                                PosterLook.bodyOf(
                                  context,
                                  _rubik(8, gold, ls: 1.6),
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
            ),
          ),
          Positioned(
            left: w / 2 - 26,
            top: size.height * 0.46 - 26,
            child: IgnorePointer(
              child: Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: navy,
                  shape: BoxShape.circle,
                  border: Border.all(color: gold, width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Color(0x80000000), blurRadius: 18),
                  ],
                ),
                child: PosterText(
                  'VS',
                  style:
                      look?.display('VS', 24, color: gold) ??
                      PosterLook.bodyOr(
                        look,
                        PosterLook.bodyOf(
                          context,
                          _cond(24, color: gold, italic: true),
                        ),
                      ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 30, 12, 9),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      navy.withValues(alpha: 0),
                      navy.withValues(alpha: look == null ? 0.88 : 0.55),
                      navy.withValues(alpha: look == null ? 1 : 0.7),
                    ],
                    stops: const [0, 0.34, 1],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: team(info.home, false)),
                        const SizedBox(width: 10),
                        Expanded(child: team(info.away, true)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    PosterLook.boxOr(
                      look,
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          children: [
                            PosterText(
                              _dateLine(info),
                              style: PosterLook.bodyOr(
                                look,
                                PosterLook.bodyOf(
                                  context,
                                  _rubik(8.5, Colors.white),
                                ),
                              ),
                            ),
                            dot(),
                            PosterText(
                              _time(info),
                              style: PosterLook.bodyOr(
                                look,
                                PosterLook.bodyOf(
                                  context,
                                  _rubik(8.5, Colors.white),
                                ),
                              ),
                            ),
                            if (info.pitchName.trim().isNotEmpty) ...[
                              dot(),
                              PosterText(
                                info.pitchName.trim().trUpper,
                                style: PosterLook.bodyOr(
                                  look,
                                  PosterLook.bodyOf(context, _rubik(8.5, _sub)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: 6 + PosterLook.footGap(context)),
                    _mark(),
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

/// Çapraz bölünme: çizgi üstte genişliğin %62'sinden altta %38'ine iner.
/// Her taraf %62 genişliğinde bir alan; bu kırpma alanın çizgiye kadarki
/// kısmını bırakır.
class _SplitClip extends CustomClipper<Path> {
  const _SplitClip({required this.left});

  final bool left;

  @override
  Path getClip(Size s) {
    // Alan genişliği afişin 0.62'si: çizgi solda x = s.w (üst) → 0.613 s.w
    // (alt); sağda x = 0.387 s.w (üst) → 0 (alt).
    const k = 0.38 / 0.62;
    if (left) {
      return Path()
        ..moveTo(0, 0)
        ..lineTo(s.width, 0)
        ..lineTo(s.width * k, s.height)
        ..lineTo(0, s.height)
        ..close();
    }
    return Path()
      ..moveTo(s.width * (1 - k), 0)
      ..lineTo(s.width, 0)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
  }

  @override
  bool shouldReclip(_SplitClip old) => old.left != left;
}

class _SplitLine extends CustomPainter {
  const _SplitLine(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawLine(
      Offset(s.width * 0.62, 0),
      Offset(s.width * 0.38, s.height),
      Paint()
        ..color = color
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_SplitLine old) => old.color != color;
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
