import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/string_utils.dart';
import '../../core/widgets/app_logo.dart';
import 'poster_design_prefs.dart';
import 'poster_share.dart' show PosterLogo;

/// Haftanın Enleri kişi afişleri (Oyuncusu, Golü, Kalecisi, Centilmeni):
/// dev takım arması önünde dekupe oyuncu, altta arma karolu ad bandı ve
/// "LİG MASASI". Her afiş ailesinin kendi tasarımı var; turnuvanın ailesi
/// (Afiş Yönetimi › Haftanın Enleri) seçer. Tasarım 540×675 birimde çizilir,
/// her boyuta orantılı ölçeklenir (paylaşımda 1080×1350).

/// Kategorideki tasarımlar; [card] uygulamanın ilk Enler kartı (ailesi
/// olmayan turnuvaların varsayılanı).
enum WeekAwardDesign {
  card('Kart'),
  classic('Klasik'),
  arena('Arena'),
  dalga('Dalga'),
  forma('Forma'),
  bolme('Bölme'),
  cross('Çapraz'),
  pill('Hap');

  const WeekAwardDesign(this.label);

  final String label;

  static WeekAwardDesign? of(Object? key) {
    final k = (key ?? '').toString().trim();
    for (final d in values) {
      if (d.name == k) return d;
    }
    return null;
  }

  /// Ailenin Enler tasarımı.
  static WeekAwardDesign forFamily(PosterFamily f) => switch (f) {
    PosterFamily.classic => classic,
    PosterFamily.arena => arena,
    PosterFamily.dalga => dalga,
    PosterFamily.forma => forma,
    PosterFamily.bolme => bolme,
    PosterFamily.cross => cross,
    PosterFamily.pill => pill,
  };
}

/// Turnuvanın Enler görünümü: tasarım, turnuva renkleri ve Klasik zemini.
@immutable
class WeekAwardLook {
  const WeekAwardLook({
    this.design = WeekAwardDesign.card,
    this.primary,
    this.secondary,
    this.background = '',
  });

  static const plain = WeekAwardLook();

  final WeekAwardDesign design;
  final Color? primary;
  final Color? secondary;

  /// Turnuvanın ortak afiş zemini (yalnız Klasik); boşsa stadyum.
  final String background;

  bool get poster => design != WeekAwardDesign.card;

  Map<String, Object?> toJson() => {
    'd': design.name,
    'p': primary?.toARGB32(),
    's': secondary?.toARGB32(),
    'bg': background,
  };

  static WeekAwardLook fromJson(Map m) => WeekAwardLook(
    design: WeekAwardDesign.of(m['d']) ?? WeekAwardDesign.card,
    primary: m['p'] is int ? Color(m['p'] as int) : null,
    secondary: m['s'] is int ? Color(m['s'] as int) : null,
    background: (m['bg'] ?? '').toString(),
  );
}

/// Turnuva başına görünüm: önce bellekteki / cihazdaki kopya (ekran
/// beklemesin), sonra sunucudan taze okunur.
class WeekAwardLooks {
  WeekAwardLooks._();

  static final Map<String, WeekAwardLook> _mem = {};
  static final Map<String, Future<WeekAwardLook>> _loading = {};
  static const _prefix = 'week_award_look_';

  static WeekAwardLook? cached(String? leagueId) {
    final id = (leagueId ?? '').trim();
    return id.isEmpty ? WeekAwardLook.plain : _mem[id];
  }

  /// Cihazda saklanan son görünüm (uygulama yeniden açıldığında).
  static Future<WeekAwardLook?> stored(String leagueId) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('$_prefix$leagueId');
      if (raw == null) return null;
      final m = jsonDecode(raw);
      return m is Map ? WeekAwardLook.fromJson(m) : null;
    } catch (_) {
      return null;
    }
  }

  static Color? _hex(Object? v) {
    var s = (v ?? '').toString().trim().replaceFirst('#', '');
    if (s.length == 6) s = 'FF$s';
    if (s.length != 8) return null;
    final n = int.tryParse(s, radix: 16);
    return n == null ? null : Color(n);
  }

  /// Kategorinin seçimi: varsayılan (yıldız), tek açık tasarım ya da
  /// turnuvanın ailesi; hiçbiri yoksa ilk Enler kartı.
  static WeekAwardDesign designOf(Object? posterDesigns) {
    final prefs =
        PosterDesignPrefs.parseAll(
          posterDesigns,
        )[PosterCategory.weekAwards.key] ??
        PosterCategoryPrefs.empty;
    final family = PosterDesignPrefs.familyOf(posterDesigns);
    return WeekAwardDesign.of(prefs.def) ??
        (prefs.on.length == 1 ? WeekAwardDesign.of(prefs.on.first) : null) ??
        (family == null ? null : WeekAwardDesign.forFamily(family)) ??
        WeekAwardDesign.card;
  }

  static Future<WeekAwardLook> load(String? leagueId) {
    final id = (leagueId ?? '').trim();
    if (id.isEmpty) return Future.value(WeekAwardLook.plain);
    return _loading[id] ??= _fetch(id).whenComplete(() => _loading.remove(id));
  }

  static Future<WeekAwardLook> _fetch(String id) async {
    try {
      final row = await Supabase.instance.client
          .from('leagues')
          .select(
            'poster_designs, theme_primary, theme_secondary, poster_bg_url',
          )
          .eq('id', id)
          .maybeSingle();
      final look = WeekAwardLook(
        design: designOf(row?['poster_designs']),
        primary: _hex(row?['theme_primary']),
        secondary: _hex(row?['theme_secondary']),
        background: (row?['poster_bg_url'] ?? '').toString().trim(),
      );
      _mem[id] = look;
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString('$_prefix$id', jsonEncode(look.toJson()));
      } catch (_) {}
      return look;
    } catch (_) {
      return _mem[id] ?? (await stored(id)) ?? WeekAwardLook.plain;
    }
  }

  static void remember(String leagueId, WeekAwardLook look) =>
      _mem[leagueId] = look;
}

/// Afişin verisi. [photo] dekupe (saydam PNG) ise [cutout] true; değilse
/// fotoğraf çerçevesiz, kenarları yumuşayarak çizilir.
@immutable
class WeekAwardPosterData {
  const WeekAwardPosterData({
    required this.title,
    required this.name,
    required this.teamName,
    required this.teamLogo,
    required this.leagueName,
    required this.leagueLogo,
    required this.week,
    this.teamColor,
    this.photo,
    this.cutout = false,
  });

  /// "OYUNCUSU", "GOLÜ", "KALECİSİ", "CENTİLMENİ".
  final String title;
  final String name;
  final String teamName;
  final String teamLogo;
  final Color? teamColor;
  final String leagueName;
  final String leagueLogo;
  final int week;
  final ImageProvider? photo;
  final bool cutout;

  String get weekText => week > 0 ? '$week. HAFTA' : '';
}

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// Turnuva renkleri: ana renk (t1) ve vurgu (t2), koyu tonları.
class _Pal {
  factory _Pal(Color? primary, Color? secondary) {
    final p0 = primary ?? const Color(0xFF13223F);
    // Çok açık ana renk beyaz yazıyı okutmaz: koyulaşır.
    var p = p0;
    var k = 0.0;
    while (p.computeLuminance() > 0.2 && k < 0.8) {
      k += 0.1;
      p = _mix(p0, Colors.black, k);
    }
    // Vurgu ana renge çok yakınsa açılır (bant kenarı ve başlıklar görünsün).
    final s0 = secondary ?? const Color(0xFFE0B341);
    var s = s0;
    var a = 0.0;
    while (_contrast(s, p) < 2.2 && a < 0.9) {
      a += 0.15;
      s = _mix(s0, Colors.white, a);
    }
    return _Pal._(p, s);
  }

  _Pal._(this.t1, this.t2)
    : t1d = _mix(t1, Colors.black, 0.3),
      t1x = _mix(t1, Colors.black, 0.5);

  final Color t1, t2, t1d, t1x;

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance() + 0.05, lb = b.computeLuminance() + 0.05;
    return la > lb ? la / lb : lb / la;
  }

  /// Klasik'in sis rengi: vurgu doygunsa vurgu, değilse ana rengin
  /// doygunlaştırılmışı (gümüş → mavi); sarı kehribara çekilir.
  Color get tint {
    var h = HSVColor.fromColor(t2);
    if (h.saturation < 0.35) {
      h = HSVColor.fromColor(t1).withSaturation(0.75).withValue(0.85);
    }
    if (h.hue > 36 && h.hue < 72) h = h.withHue(38);
    return h.toColor();
  }
}

class WeekAwardPoster extends StatelessWidget {
  const WeekAwardPoster({super.key, required this.data, required this.look});

  final WeekAwardPosterData data;
  final WeekAwardLook look;

  static const w = 540.0, h = 675.0;

  @override
  Widget build(BuildContext context) {
    final pal = _Pal(look.primary, look.secondary);
    final d = data;
    final children = switch (look.design) {
      WeekAwardDesign.arena => _arena(d),
      WeekAwardDesign.dalga => _dalga(d, pal),
      WeekAwardDesign.forma => _forma(d, pal),
      WeekAwardDesign.bolme => _bolme(d, pal),
      WeekAwardDesign.cross => _cross(d, pal),
      WeekAwardDesign.pill => _pill(d),
      _ => _classic(d, pal, look.background),
    };
    // Material dışında (ör. ekran dışı çizimde) yazılar alt çizgisiz kalsın.
    return Material(
      type: MaterialType.transparency,
      child: FittedBox(
        child: SizedBox(
          width: w,
          height: h,
          child: ClipRect(
            child: Stack(clipBehavior: Clip.hardEdge, children: children),
          ),
        ),
      ),
    );
  }

  // ---- Ortak parçalar ----------------------------------------------------

  static Widget _at(
    double left,
    double top,
    Widget child, {
    double? width,
    double? height,
  }) => Positioned(
    left: left,
    top: top,
    width: width,
    height: height,
    child: child,
  );

  /// Merkezi (cx, cy) olan kare.
  static Widget _centered(double cx, double cy, double size, Widget child) =>
      Positioned(
        left: cx - size / 2,
        top: cy - size / 2,
        width: size,
        height: size,
        child: child,
      );

  static Widget _crest(WeekAwardPosterData d, double size, {Color? glow}) {
    final logo = PosterLogo(
      url: d.teamLogo,
      name: d.teamName,
      size: size,
      shadow: true,
    );
    if (glow == null) return logo;
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: size * 0.8,
          height: size * 0.8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: glow, blurRadius: size * 0.18)],
          ),
        ),
        logo,
      ],
    );
  }

  /// Tek satır; sığmazsa küçülür.
  static Widget _fit(
    String text,
    TextStyle style, {
    Alignment align = Alignment.center,
    TextAlign textAlign = TextAlign.center,
  }) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: align,
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: style,
      textAlign: textAlign,
    ),
  );

  /// Oyuncu: dekupe genişliğe oturur, alt kısmı kesilir ([fade] yüzde
  /// verilirse oradan aşağı saydamlaşır). Dekupe değilse fotoğraf aynı
  /// alanı kaplar, alt ve yan kenarları yumuşar.
  static Widget _player(
    WeekAwardPosterData d,
    double left,
    double top,
    double width, {
    double? maxh,
    double? fade,
  }) {
    var height = width * 1.2;
    if (maxh != null) height = math.min(height, maxh);
    final photo = d.photo;
    if (photo == null) return const SizedBox.shrink();
    Widget body;
    if (d.cutout) {
      Widget image({Color? color}) => Image(
        image: photo,
        width: width,
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.high,
        color: color,
        colorBlendMode: color == null ? null : BlendMode.srcIn,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      body = OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: Stack(
          children: [
            Transform.translate(
              offset: const Offset(0, 8),
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                child: image(color: Colors.black.withValues(alpha: 0.5)),
              ),
            ),
            image(),
          ],
        ),
      );
      if (fade != null) {
        body = _fadeDown(body, fade / 100);
      }
    } else {
      body = Image(
        image: photo,
        width: width,
        height: height,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      // Çerçevesiz: yanlar ve alt yumuşar, arka plana karışır.
      body = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          colors: [
            Colors.transparent,
            Colors.black,
            Colors.black,
            Colors.transparent,
          ],
          stops: [0, 0.12, 0.88, 1],
        ).createShader(r),
        child: _fadeDown(body, fade == null ? 0.62 : fade / 100),
      );
    }
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: ClipRect(child: body),
    );
  }

  static Widget _fadeDown(Widget child, double from) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Colors.black, Colors.black, Colors.transparent],
      stops: [0, from.clamp(0.0, 0.99), 1],
    ).createShader(r),
    child: child,
  );

  static TextStyle _bc(
    double size, {
    Color color = Colors.white,
    FontWeight w = FontWeight.w700,
    bool italic = false,
    double ls = 0,
    double h = 1.1,
  }) => GoogleFonts.barlowCondensed(
    fontSize: size,
    color: color,
    fontWeight: w,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    letterSpacing: ls,
    height: h,
  );

  /// Turnuva logosu ve altında adı (sağ üst).
  static Widget _leagueBlock(
    WeekAwardPosterData d, {
    required double logo,
    required TextStyle style,
    double gap = 4,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      PosterLogo(url: d.leagueLogo, name: d.leagueName, size: logo),
      SizedBox(height: gap),
      Text(
        d.leagueName.trUpper,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    ],
  );

  /// "HAFTANIN" + ödül; ikinci satır sığmazsa küçülür.
  static Widget _titleBlock(TextStyle style, String title, {double gap = 0}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _fit('HAFTANIN', style, align: Alignment.centerLeft),
          SizedBox(height: gap),
          _fit(title, style, align: Alignment.centerLeft),
        ],
      );

  // ---- Aileler -----------------------------------------------------------

  static List<Widget> _classic(WeekAwardPosterData d, _Pal p, String bg) {
    final acc = p.t2;
    final tn = p.tint;
    final rnd = math.Random(d.name.hashCode);
    final sparks = <Widget>[
      for (var i = 0; i < 26; i++)
        () {
          final s = const [1.5, 2.0, 2.5, 3.0][rnd.nextInt(4)];
          return Positioned(
            left: 10 + rnd.nextInt(520).toDouble(),
            top: 140 + rnd.nextInt(400).toDouble(),
            width: s,
            height: s,
            child: Opacity(
              opacity: 0.25 + rnd.nextDouble() * 0.45,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _mix(tn, Colors.white, 0.4),
                  boxShadow: [BoxShadow(color: tn, blurRadius: 4)],
                ),
              ),
            ),
          );
        }(),
    ];
    final ImageProvider stadium = bg.isNotEmpty
        ? NetworkImage(bg)
        : const AssetImage('assets/anasayfa.jpg');
    const sat = 0.3, br = 0.5;
    const rw = 0.2126 * (1 - sat),
        gw = 0.7152 * (1 - sat),
        bw = 0.0722 * (1 - sat);
    final titleStyle = GoogleFonts.montserrat(
      fontSize: 52,
      fontWeight: FontWeight.w800,
      height: 1,
      letterSpacing: 1,
      color: Colors.white,
    );
    Widget titleLine(String t) => _fit(t, titleStyle);
    final tg = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white,
        Colors.white,
        _mix(acc, Colors.white, 0.62),
        _mix(acc, Colors.white, 0.25),
      ],
      stops: const [0, 0.3, 0.68, 1],
    );
    Widget metal(String t) => Stack(
      children: [
        Transform.translate(
          offset: const Offset(0, 3),
          child: _fit(
            t,
            titleStyle.copyWith(
              color: Colors.black.withValues(alpha: 0.6),
              shadows: const [
                Shadow(
                  color: Colors.black54,
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
          ),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: tg.createShader,
          child: titleLine(t),
        ),
      ],
    );
    final week = d.weekText;
    return [
      Positioned.fill(
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            (rw + sat) * br, gw * br, bw * br, 0, 0, //
            rw * br, (gw + sat) * br, bw * br, 0, 0, //
            rw * br, gw * br, (bw + sat) * br, 0, 0, //
            0, 0, 0, 1, 0,
          ]),
          child: Image(
            image: stadium,
            fit: BoxFit.cover,
            alignment: const Alignment(0, 0.2),
            errorBuilder: (_, _, _) => Image.asset(
              'assets/anasayfa.jpg',
              fit: BoxFit.cover,
              alignment: const Alignment(0, 0.2),
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: CustomPaint(
          painter: _BlendFill(
            _mix(tn, Colors.black, 0.35).withValues(alpha: 0.5),
            BlendMode.color,
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.2),
              radius: 0.9,
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: 0.55),
              ],
              stops: const [0.35, 1],
            ),
          ),
        ),
      ),
      Positioned(
        left: -60,
        right: -60,
        top: 120,
        height: 330,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [tn.withValues(alpha: 0.33), tn.withValues(alpha: 0)],
              stops: const [0, 0.65],
            ),
          ),
        ),
      ),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                for (final a in const [0.9, 0.55, 0.05, 0.1, 0.75, 0.9])
                  const Color(0xFF04060C).withValues(alpha: a),
              ],
              stops: const [0, 0.22, 0.45, 0.7, 0.92, 1],
            ),
          ),
        ),
      ),
      ..._lights(30, 192, tn),
      ..._lights(448, 192, tn, flip: true),
      ...sparks,
      _at(
        276,
        238,
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [tn.withValues(alpha: 0.33), tn.withValues(alpha: 0)],
              stops: const [0, 0.68],
            ),
          ),
        ),
        width: 230,
        height: 230,
      ),
      _at(283, 244, _crest(d, 216), width: 216, height: 216),
      _player(d, 82, 168, 370, maxh: 400),
      Positioned(
        right: 10,
        top: 16,
        width: 84,
        child: _leagueBlock(
          d,
          logo: 60,
          gap: 3,
          style: _bc(8.5, color: Colors.white.withValues(alpha: 0.8), ls: 0.5),
        ),
      ),
      Positioned(
        left: 100,
        right: 100,
        top: 36,
        child: Column(children: [metal('HAFTANIN'), metal(d.title)]),
      ),
      if (week.isNotEmpty)
        Positioned(
          left: 0,
          right: 0,
          top: 152,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 120,
                height: 2,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [acc.withValues(alpha: 0), acc],
                  ),
                ),
              ),
              ClipPath(
                clipper: const _HexClip(12),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _mix(acc, Colors.black, 0.5),
                        _mix(acc, Colors.white, 0.5),
                        acc,
                        _mix(acc, Colors.black, 0.5),
                      ],
                    ),
                  ),
                  child: ClipPath(
                    clipper: const _HexClip(11),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(26, 6, 26, 5),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF1D2230), Color(0xFF0A0D14)],
                        ),
                      ),
                      child: Text(
                        week,
                        style: GoogleFonts.montserrat(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          letterSpacing: 0.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: 120,
                height: 2,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [acc, acc.withValues(alpha: 0)],
                  ),
                ),
              ),
            ],
          ),
        ),
      _NameBand(
        data: d,
        accent: acc,
        base: const Color(0xFF10131C),
        nameStyle: GoogleFonts.montserrat(
          fontSize: 26,
          fontWeight: FontWeight.w700,
        ),
        top: 548,
      ),
    ];
  }

  /// Işık kulesi: parlama + 3×4 lamba.
  static List<Widget> _lights(
    double x,
    double y,
    Color tint, {
    bool flip = false,
  }) => [
    Positioned(
      left: x - 110,
      top: y - 100,
      width: 280,
      height: 240,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.42),
              tint.withValues(alpha: 0.27),
              tint.withValues(alpha: 0),
            ],
            stops: const [0, 0.35, 0.7],
          ),
        ),
      ),
    ),
    Positioned(
      left: x,
      top: y,
      width: 62,
      height: 40,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(flip ? -1.0 : 1.0, 1.0, 1.0)
          ..rotateZ(-8 * math.pi / 180),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var r = 0; r < 3; r++)
              for (var c = 0; c < 4; c++)
                Positioned(
                  left: c * 15.0 + (r % 2) * 2,
                  top: r * 13.0,
                  width: 10,
                  height: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [
                        const BoxShadow(color: Colors.white, blurRadius: 5),
                        BoxShadow(color: tint, blurRadius: 12),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    ),
  ];

  static List<Widget> _arena(WeekAwardPosterData d) {
    const g = Color(0xFFE0B341);
    final top = [
      d.leagueName.trUpper,
      d.weekText,
    ].where((e) => e.isNotEmpty).join(' · ');
    return [
      const Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.08),
              radius: 0.95,
              colors: [Color(0xFF1C3A6B), Color(0xFF0A1A33), Color(0xFF050D1C)],
              stops: [0, 0.58, 1],
            ),
          ),
        ),
      ),
      const Positioned.fill(
        child: CustomPaint(painter: _RaysPainter(Offset(270, 380), g)),
      ),
      Positioned.fill(
        left: 12,
        top: 12,
        right: 12,
        bottom: 12,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: g.withValues(alpha: 0.53), width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
      Positioned.fill(
        left: 18,
        top: 18,
        right: 18,
        bottom: 18,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: g.withValues(alpha: 0.27)),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      Positioned(
        left: 34,
        right: 34,
        top: 30,
        height: 40,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PosterLogo(url: d.leagueLogo, name: d.leagueName, size: 40),
              const SizedBox(width: 10),
              Text(
                top,
                style: GoogleFonts.oswald(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 3,
                  color: g,
                ),
              ),
            ],
          ),
        ),
      ),
      Positioned(
        left: 34,
        right: 34,
        top: 80,
        height: 60,
        child: _fit(
          'HAFTANIN ${d.title}',
          GoogleFonts.oswald(
            fontSize: 50,
            fontWeight: FontWeight.w700,
            height: 1.1,
            letterSpacing: 4,
            color: Colors.white,
          ),
        ),
      ),
      _at(210, 150, const ColoredBox(color: g), width: 120, height: 2),
      _centered(270, 360, 320, _crest(d, 320, glow: g.withValues(alpha: 0.35))),
      _player(d, 80, 175, 380, maxh: 380),
      _NameBand(
        data: d,
        accent: g,
        base: const Color(0xFF0A1A33),
        nameStyle: GoogleFonts.oswald(
          fontSize: 28,
          fontWeight: FontWeight.w600,
        ),
        top: 532,
        left: 36,
        right: 36,
      ),
    ];
  }

  static List<Widget> _dalga(WeekAwardPosterData d, _Pal p) {
    final title = GoogleFonts.anton(
      fontSize: 54,
      height: 1.06,
      color: Colors.white,
    );
    return [
      Positioned.fill(child: ColoredBox(color: p.t1)),
      const Positioned.fill(child: CustomPaint(painter: _DalgaTopPainter())),
      Positioned(
        right: -80,
        top: 150,
        width: 400,
        height: 400,
        child: _crest(d, 400),
      ),
      Positioned(
        left: 30,
        top: 26,
        width: 300,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _titleBlock(title, d.title),
            const SizedBox(height: 6),
            Text(
              d.weekText,
              style: _bc(16, color: p.t2, w: FontWeight.w800, ls: 3),
            ),
          ],
        ),
      ),
      Positioned(
        right: 28,
        top: 26,
        width: 120,
        child: _leagueBlock(d, logo: 78, gap: 5, style: _bc(11, ls: 1)),
      ),
      _player(d, 20, 165, 380, maxh: 380),
      Positioned.fill(child: CustomPaint(painter: _DalgaWavePainter(p))),
      _NameBand(
        data: d,
        accent: p.t2,
        base: _mix(p.t1, Colors.black, 0.55),
        nameStyle: GoogleFonts.anton(fontSize: 29),
        top: 548,
      ),
    ];
  }

  static List<Widget> _forma(WeekAwardPosterData d, _Pal p) {
    return [
      Positioned.fill(
        child: CustomPaint(painter: _StripesPainter(p.t1, p.t1d)),
      ),
      _at(0, 0, ColoredBox(color: p.t2), width: 86, height: h),
      Positioned(
        left: 43 - 315,
        top: 337 - 45,
        width: 630,
        height: 90,
        child: Transform.rotate(
          angle: -math.pi / 2,
          child: _fit(
            'HAFTANIN ${d.title}',
            GoogleFonts.bebasNeue(
              fontSize: 80,
              height: 1.05,
              letterSpacing: 3,
              color: p.t1d,
            ),
          ),
        ),
      ),
      _at(
        118,
        28,
        Text(
          d.weekText,
          style: GoogleFonts.bebasNeue(
            fontSize: 26,
            letterSpacing: 2,
            height: 1,
            color: Colors.white,
          ),
        ),
      ),
      Positioned(
        left: 118,
        top: 56,
        width: 300,
        child: Text(
          d.leagueName.trUpper,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.bebasNeue(
            fontSize: 16,
            letterSpacing: 2,
            color: Colors.white.withValues(alpha: 0.75),
          ),
        ),
      ),
      Positioned(
        right: 26,
        top: 20,
        width: 76,
        height: 76,
        child: PosterLogo(url: d.leagueLogo, name: d.leagueName, size: 76),
      ),
      _centered(313, 320, 370, _crest(d, 370)),
      _player(d, 118, 150, 390, maxh: 440),
      Positioned(
        left: 86,
        right: 0,
        top: 470,
        bottom: 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                p.t1d.withValues(alpha: 0),
                p.t1d.withValues(alpha: 0.95),
                p.t1d,
              ],
              stops: const [0, 0.34, 1],
            ),
          ),
        ),
      ),
      _NameBand(
        data: d,
        accent: p.t2,
        base: _mix(p.t1, Colors.black, 0.55),
        nameStyle: GoogleFonts.bebasNeue(fontSize: 38),
        top: 548,
        left: 98,
        right: 16,
      ),
    ];
  }

  static List<Widget> _bolme(WeekAwardPosterData d, _Pal p) {
    final wk = d.week > 0 ? '${d.week}' : '';
    final title = GoogleFonts.archivoBlack(
      fontSize: 40,
      height: 1.05,
      color: p.t1,
    );
    return [
      Positioned.fill(child: ColoredBox(color: p.t1)),
      _at(0, 0, ColoredBox(color: p.t2), width: w, height: 400),
      _at(0, 400, ColoredBox(color: p.t1d), width: w, height: 8),
      if (wk.isNotEmpty)
        Positioned(
          right: -18,
          top: -60,
          child: Opacity(
            opacity: 0.12,
            child: Text(
              wk,
              style: GoogleFonts.archivoBlack(
                fontSize: 420,
                height: 1,
                letterSpacing: -10,
                color: p.t1,
              ),
            ),
          ),
        ),
      Positioned(
        left: 28,
        top: 26,
        width: 290,
        child: _titleBlock(title, d.title),
      ),
      if (d.weekText.isNotEmpty)
        _at(
          28,
          124,
          Container(
            color: p.t1,
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            child: Text(
              d.weekText,
              style: GoogleFonts.archivoBlack(
                fontSize: 14,
                letterSpacing: 2,
                height: 1.1,
                color: p.t2,
              ),
            ),
          ),
        ),
      Positioned(
        right: 26,
        top: 24,
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text(
                d.leagueName.trUpper,
                textAlign: TextAlign.right,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.archivoBlack(
                  fontSize: 11,
                  height: 1.2,
                  color: p.t1,
                ),
              ),
            ),
            const SizedBox(width: 10),
            PosterLogo(url: d.leagueLogo, name: d.leagueName, size: 66),
          ],
        ),
      ),
      Positioned(
        right: -24,
        top: 350 - 165,
        width: 330,
        height: 330,
        child: _crest(d, 330),
      ),
      _player(d, 28, 150, 390, fade: 68),
      _NameBand(
        data: d,
        accent: p.t2,
        base: _mix(p.t1, Colors.black, 0.55),
        nameStyle: GoogleFonts.archivoBlack(fontSize: 24),
        top: 550,
      ),
    ];
  }

  static List<Widget> _cross(WeekAwardPosterData d, _Pal p) {
    // Audiowide'da Türkçe harfler var; başlık ve ad aynı yazı tipi.
    final title = GoogleFonts.audiowide(
      fontSize: 40,
      height: 1.05,
      color: Colors.white,
    );
    return [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: const Alignment(-0.34, -1),
              end: const Alignment(0.34, 1),
              colors: [p.t1, p.t1d, p.t1x],
              stops: const [0, 0.6, 1],
            ),
          ),
        ),
      ),
      Positioned(
        left: -120,
        top: 250,
        width: 900,
        height: 200,
        child: Transform.rotate(
          angle: -32 * math.pi / 180,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.12),
                  Colors.white.withValues(alpha: 0.03),
                ],
              ),
            ),
          ),
        ),
      ),
      Positioned(
        left: -80,
        top: 120,
        width: 900,
        height: 26,
        child: Transform.rotate(
          angle: -32 * math.pi / 180,
          child: ColoredBox(color: p.t2.withValues(alpha: 0.9)),
        ),
      ),
      Positioned(
        left: 24,
        top: 30,
        width: 330,
        child: _titleBlock(title, d.title),
      ),
      _at(24, 124, Text(d.weekText, style: _bc(15, color: p.t2, ls: 2))),
      Positioned(
        right: 24,
        top: 22,
        width: 110,
        child: _leagueBlock(
          d,
          logo: 80,
          style: _bc(12, w: FontWeight.w800, italic: true, h: 1.05),
        ),
      ),
      _centered(
        270,
        350,
        340,
        Transform.rotate(angle: -8 * math.pi / 180, child: _crest(d, 340)),
      ),
      _player(d, 80, 170, 380, maxh: 420),
      _NameBand(
        data: d,
        accent: p.t2,
        base: _mix(p.t1, Colors.black, 0.6),
        nameStyle: GoogleFonts.audiowide(fontSize: 22),
        top: 540,
        rotate: -3,
      ),
    ];
  }

  static List<Widget> _pill(WeekAwardPosterData d) {
    const n = Color(0xFF0C1640),
        c = Color(0xFFEF5B53),
        soft = Color(0xFF16235A);
    final c1 = d.teamColor ?? const Color(0xFF1E3A8A);
    // Bowlby One SC'de Ü noktaları için satır yüksekliği 1.18.
    TextStyle bowlby(double s, Color col) =>
        GoogleFonts.bowlbyOneSc(fontSize: s, height: 1.18, color: col);
    Widget pill(double left, double top, double width) => Positioned(
      left: left,
      top: top,
      width: width,
      height: 120,
      child: Transform.rotate(
        angle: -30 * math.pi / 180,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: soft,
            borderRadius: BorderRadius.circular(60),
          ),
        ),
      ),
    );
    return [
      const Positioned.fill(child: ColoredBox(color: n)),
      pill(-90, 430, 300),
      pill(330, 70, 320),
      Positioned(
        left: 100,
        top: 150,
        width: 340,
        height: 420,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(170),
            border: Border.all(color: c, width: 3),
            gradient: RadialGradient(
              center: const Alignment(0, -0.3),
              radius: 0.8,
              colors: [c1, c1.withValues(alpha: 0.67), soft],
              stops: const [0, 0.4, 1],
            ),
          ),
        ),
      ),
      _centered(270, 310, 310, _crest(d, 310)),
      Positioned(
        left: 100,
        top: 150,
        width: 340,
        height: 420,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(170),
          child: Stack(children: [_player(d, 0, 30, 340)]),
        ),
      ),
      Positioned(
        left: 24,
        right: 24,
        top: 24,
        height: 44,
        child: Row(
          children: [
            PosterLogo(url: d.leagueLogo, name: d.leagueName, size: 44),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                d.leagueName.trUpper,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.rubik(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  color: Colors.white,
                ),
              ),
            ),
            if (d.weekText.isNotEmpty)
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(d.weekText, style: bowlby(14, n)),
              ),
          ],
        ),
      ),
      Positioned(
        left: 30,
        right: 30,
        top: 86,
        height: 52,
        child: Center(
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 26),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(26),
            ),
            child: _fit('HAFTANIN ${d.title}', bowlby(28, Colors.white)),
          ),
        ),
      ),
      _NameBand(
        data: d,
        accent: c,
        base: soft,
        nameStyle: bowlby(21, Colors.white),
        teamStyle: GoogleFonts.rubik(fontSize: 13, fontWeight: FontWeight.w700),
        top: 548,
        left: 26,
        right: 26,
        pill: true,
        metal: false,
      ),
    ];
  }
}

/// Alt bant: solda banda bitişik arma karosu, üst katta ad soyad, alt katta
/// takım adı, sağda basamaklı kenar; altında uygulama logosu + LİG MASASI.
/// Kenar rengi afişin vurgusu ([metal]: metalik geçiş).
class _NameBand extends StatelessWidget {
  const _NameBand({
    required this.data,
    required this.accent,
    required this.base,
    required this.nameStyle,
    required this.top,
    this.teamStyle,
    this.left = 22,
    this.right = 22,
    this.pill = false,
    this.metal = true,
    this.rotate = 0,
  });

  final WeekAwardPosterData data;
  final Color accent;
  final Color base;
  final TextStyle nameStyle;
  final TextStyle? teamStyle;
  final double top, left, right;
  final bool pill, metal;
  final double rotate;

  static const _tw = 108.0;

  @override
  Widget build(BuildContext context) {
    final bw = WeekAwardPoster.w - left - right;
    final th = pill ? 100.0 : 98.0;
    final ty = pill ? -1.0 : 0.0;
    final bl = pill ? th - 40 : _tw - 30;
    final g1 = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        _mix(base, Colors.white, 0.16),
        base,
        _mix(base, Colors.black, 0.35),
      ],
    );
    final g2 = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [_mix(base, Colors.black, 0.25), _mix(base, Colors.black, 0.5)],
    );
    final l = _mix(accent, Colors.white, 0.6),
        dk = _mix(accent, Colors.black, 0.55);
    final Gradient edge = metal
        ? LinearGradient(
            begin: const Alignment(-1, -0.18),
            end: const Alignment(1, 0.18),
            colors: [dk, l, accent, dk, accent, l, dk],
            stops: const [0, 0.1, 0.24, 0.46, 0.7, 0.88, 1],
          )
        : LinearGradient(colors: [accent, accent]);
    final step = <_BandShape>[
      if (!pill) _BandShape(Rect.fromLTWH(bw + 2 - 150, 16, 150, 62), 18, g2),
    ];
    final shapes = <_BandShape>[
      _BandShape(Rect.fromLTWH(bl, 52, bw - 96 - bl, 36), 14, g2),
      _BandShape(Rect.fromLTWH(bl, 4, bw - bl, 52), 16, g1),
      _BandShape(
        Rect.fromLTWH(0, ty, pill ? th : _tw, th),
        14,
        g1,
        circle: pill,
      ),
    ];
    final team = data.teamName;
    final tabFill = _mix(base, Colors.black, 0.35);
    final tab = Container(
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(gradient: edge, shape: _tabShape(pill)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        decoration: ShapeDecoration(color: tabFill, shape: _tabShape(pill)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppLogo(size: 15),
            const SizedBox(width: 6),
            Text(
              'LİG MASASI',
              style: GoogleFonts.barlowCondensed(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                height: 1,
                letterSpacing: 2.5,
                color: _mix(accent, Colors.white, 0.7),
              ),
            ),
          ],
        ),
      ),
    );
    Widget band = SizedBox(
      width: bw,
      height: 112,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Önce bütün parçaların gölgesi; basamak sekmenin, katlar ve
          // karo sekmenin üstünde.
          Positioned.fill(
            child: CustomPaint(
              painter: _BandPainter(
                shapes: [...step, ...shapes],
                edge: edge,
                glow: accent,
                pill: pill,
                shadowOnly: true,
              ),
            ),
          ),
          if (step.isNotEmpty)
            Positioned.fill(
              child: CustomPaint(
                painter: _BandPainter(
                  shapes: step,
                  edge: edge,
                  glow: accent,
                  pill: pill,
                ),
              ),
            ),
          Positioned(
            left: bl,
            right: 96,
            top: 86,
            child: Center(child: tab),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _BandPainter(
                shapes: shapes,
                edge: edge,
                glow: accent,
                pill: pill,
              ),
            ),
          ),
          // Alt kat: takım adı.
          Positioned(
            left: bl + 38,
            top: 52,
            width: bw - 96 - bl - 38 - 18,
            height: 36,
            child: Center(
              child: WeekAwardPoster._fit(
                team,
                (teamStyle ?? GoogleFonts.barlow(fontWeight: FontWeight.w500))
                    .copyWith(
                      fontSize: teamStyle?.fontSize ?? 14,
                      height: 1.2,
                      color: _mix(accent, Colors.white, 0.78),
                    ),
              ),
            ),
          ),
          // Üst kat: ad soyad (üstte ince ışık çizgisi).
          Positioned(
            left: bl + (bw - bl) * 0.12,
            width: (bw - bl) * 0.76,
            top: 6,
            height: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0),
                    Colors.white.withValues(alpha: 0.5),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: bl + 38,
            top: 4,
            width: bw - bl - 38 - 24,
            height: 52,
            child: Center(
              child: WeekAwardPoster._fit(
                data.name.trUpper,
                nameStyle.copyWith(
                  color: Colors.white,
                  letterSpacing: 0.5,
                  height: nameStyle.height ?? 1.2,
                ),
              ),
            ),
          ),
          // Arma karosu.
          Positioned(
            left: 0,
            top: ty,
            width: pill ? th : _tw,
            height: th,
            child: Center(
              child: PosterLogo(
                url: data.teamLogo,
                name: data.teamName,
                size: 72,
              ),
            ),
          ),
        ],
      ),
    );
    if (rotate != 0) {
      band = Transform.rotate(angle: rotate * math.pi / 180, child: band);
    }
    return Positioned(
      left: left,
      top: top,
      width: bw,
      height: 112,
      child: band,
    );
  }

  static ShapeBorder _tabShape(bool pill) => pill
      ? const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
        )
      : const _TabBorder();
}

class _BandShape {
  const _BandShape(this.rect, this.slant, this.fill, {this.circle = false});

  final Rect rect;
  final double slant;
  final Gradient fill;
  final bool circle;
}

class _BandPainter extends CustomPainter {
  const _BandPainter({
    required this.shapes,
    required this.edge,
    required this.glow,
    required this.pill,
    this.shadowOnly = false,
  });

  final List<_BandShape> shapes;
  final Gradient edge;
  final Color glow;
  final bool pill;

  /// Yalnız gölge ve parıltı (parçalar ayrı katmanlarda çizilir).
  final bool shadowOnly;

  Path _path(_BandShape s, Rect r, double slant) {
    if (s.circle) return Path()..addOval(r);
    if (pill) {
      return Path()
        ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)));
    }
    return Path()
      ..moveTo(r.left + slant, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right - slant, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!shadowOnly) {
      for (final s in shapes) {
        final outer = _path(s, s.rect, s.slant);
        canvas.drawPath(outer, Paint()..shader = edge.createShader(s.rect));
        final ir = s.rect.deflate(2);
        canvas.drawPath(
          _path(s, ir, s.slant),
          Paint()..shader = s.fill.createShader(ir),
        );
      }
      return;
    }
    for (final s in shapes) {
      final outer = _path(s, s.rect, s.slant);
      canvas.drawPath(
        outer.shift(const Offset(0, 8)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawPath(
        outer,
        Paint()
          ..color = glow.withValues(alpha: 0.53)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BandPainter old) =>
      old.shapes != shapes ||
      old.edge != edge ||
      old.glow != glow ||
      old.shadowOnly != shadowOnly;
}

/// Sekme: alt kenarı iki yandan 10 birim içeri (ters yamuk).
class _TabBorder extends ShapeBorder {
  const _TabBorder();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);

  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) => Path()
    ..moveTo(r.left, r.top)
    ..lineTo(r.right, r.top)
    ..lineTo(r.right - 10, r.bottom)
    ..lineTo(r.left + 10, r.bottom)
    ..close();

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// Hafta rozeti: iki ucu sivri altıgen.
class _HexClip extends CustomClipper<Path> {
  const _HexClip(this.tip);

  final double tip;

  @override
  Path getClip(Size s) => Path()
    ..moveTo(tip, 0)
    ..lineTo(s.width - tip, 0)
    ..lineTo(s.width, s.height / 2)
    ..lineTo(s.width - tip, s.height)
    ..lineTo(tip, s.height)
    ..lineTo(0, s.height / 2)
    ..close();

  @override
  bool shouldReclip(covariant _HexClip old) => old.tip != tip;
}

/// Alttakiyle karışan düz renk (Klasik'te stadyumu turnuva rengine boyar).
class _BlendFill extends CustomPainter {
  const _BlendFill(this.color, this.mode);

  final Color color;
  final BlendMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = color
        ..blendMode = mode,
    );
  }

  @override
  bool shouldRepaint(covariant _BlendFill old) =>
      old.color != color || old.mode != mode;
}

/// Arena: merkezden altın ışınlar (merkezden uzaklaştıkça söner).
class _RaysPainter extends CustomPainter {
  const _RaysPainter(this.center, this.color);

  final Offset center;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 430.0;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: 0.13),
          color.withValues(alpha: 0.13),
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.18, 1],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    for (var a = 0.0; a < 360; a += 15) {
      final a0 = a * math.pi / 180, a1 = (a + 5) * math.pi / 180;
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..lineTo(center.dx + r * math.sin(a0), center.dy - r * math.cos(a0))
          ..lineTo(center.dx + r * math.sin(a1), center.dy - r * math.cos(a1))
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter old) =>
      old.center != center || old.color != color;
}

/// Dalga: sol dairesel ışık ve sağ üst kıvrımlar.
class _DalgaTopPainter extends CustomPainter {
  const _DalgaTopPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      const Offset(-60, 260),
      190,
      Paint()..color = Colors.white.withValues(alpha: 0.06),
    );
    canvas.drawPath(
      Path()
        ..moveTo(240, 0)
        ..cubicTo(320, 90, 430, 40, 540, 130)
        ..lineTo(540, 0)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.07),
    );
    canvas.drawPath(
      Path()
        ..moveTo(350, 0)
        ..cubicTo(415, 55, 480, 28, 540, 76)
        ..lineTo(540, 0)
        ..close(),
      Paint()..color = Colors.white.withValues(alpha: 0.1),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Dalga: alttaki koyu dalgalar ve vurgu çizgileri.
class _DalgaWavePainter extends CustomPainter {
  const _DalgaWavePainter(this.p);

  final _Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(0, 500)
        ..cubicTo(130, 452, 270, 545, 410, 492)
        ..cubicTo(470, 470, 515, 478, 540, 466)
        ..lineTo(540, 675)
        ..lineTo(0, 675)
        ..close(),
      Paint()..color = p.t1d,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 600)
        ..cubicTo(150, 560, 310, 637, 540, 580)
        ..lineTo(540, 675)
        ..lineTo(0, 675)
        ..close(),
      Paint()..color = p.t1x,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = p.t2
      ..strokeWidth = 5;
    canvas.drawPath(
      Path()
        ..moveTo(0, 532)
        ..cubicTo(150, 480, 300, 576, 540, 506),
      line,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 547)
        ..cubicTo(150, 495, 300, 591, 540, 521),
      line
        ..strokeWidth = 2
        ..color = p.t2.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _DalgaWavePainter old) => old.p != p;
}

/// Forma: dikey şeritler.
class _StripesPainter extends CustomPainter {
  const _StripesPainter(this.a, this.b);

  final Color a, b;

  @override
  void paint(Canvas canvas, Size size) {
    final pa = Paint()..color = a, pb = Paint()..color = b;
    for (var x = 0.0, i = 0; x < size.width; x += 54, i++) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 54, size.height), i.isEven ? pa : pb);
    }
  }

  @override
  bool shouldRepaint(covariant _StripesPainter old) => old.a != a || old.b != b;
}
