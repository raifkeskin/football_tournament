import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'poster_look.dart';
import '../../core/utils/team_colors.dart';
import '../../core/widgets/app_logo.dart';
import 'poster_background.dart';

/// Kişisel afişlerin (profil "Kapak", Tüm Sezon, maç "Maç Fotoğrafı") ortak
/// parçaları: turnuva renklerinden afiş paleti, çizgili zemin, standart alt
/// Lig Masası bandı ve yazı stilleri.

/// Turnuvanın iki renginden afiş paleti. Zemin koyu kalır (beyaz yazı
/// okunur); vurgu zeminde seçilmiyorsa altın.
@immutable
class PosterPalette {
  const PosterPalette({
    required this.bg,
    required this.deep,
    required this.accent,
    required this.onAccent,
  });

  /// Ana zemin (turnuvanın ana rengi; açıksa koyulaştırılır).
  final Color bg;

  /// Zeminin koyu tonu (geçişin alt ucu, fotoğraf karartması).
  final Color deep;

  /// Vurgu (turnuvanın ikinci rengi; okunmuyorsa altın).
  final Color accent;

  /// Vurgu zeminde yazı rengi.
  final Color onAccent;

  static const _gold = Color(0xFFE2B845);
  static const _navy = Color(0xFF0B1830);

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  factory PosterPalette.of(String? primaryHex, String? secondaryHex) =>
      PosterPalette.fromColors(
        parseHexColor(primaryHex),
        parseHexColor(secondaryHex),
      );

  factory PosterPalette.fromColors(Color? primary, Color? secondary) {
    var bg = primary ?? _navy;
    if (bg.computeLuminance() > 0.3) bg = Color.lerp(bg, Colors.black, 0.55)!;
    final deep = Color.lerp(bg, Colors.black, 0.55)!;
    var accent = secondary ?? _gold;
    if (_contrast(accent, bg) < 3) {
      accent = _contrast(_gold, bg) >= 3 ? _gold : Colors.white;
    }
    final onAccent = accent.computeLuminance() > 0.4
        ? Color.lerp(bg, Colors.black, 0.6)!
        : Colors.white;
    return PosterPalette(
      bg: bg,
      deep: deep,
      accent: accent,
      onAccent: onAccent,
    );
  }

  /// Lig Masası (turnuvadan bağımsız) paleti: koyu yeşil + altın.
  static const lm = PosterPalette(
    bg: Color(0xFF0B2A1F),
    deep: Color(0xFF06170F),
    accent: Color(0xFFD4AF37),
    onAccent: Color(0xFF0B2A1F),
  );
}

/// Başlık / sayı yazısı (Russo One).
TextStyle posterDisplay(double size, {Color color = Colors.white}) =>
    GoogleFonts.russoOne(fontSize: size, color: color, height: 1);

/// Etiket yazısı (Barlow Condensed).
TextStyle posterLabel(
  double size, {
  Color color = Colors.white,
  double spacing = 0,
  FontWeight weight = FontWeight.w700,
}) => GoogleFonts.barlowCondensed(
  fontSize: size,
  color: color,
  fontWeight: weight,
  letterSpacing: spacing,
  height: 1,
);

/// Çapraz ince çizgili doku (afiş zemini).
class PosterStripes extends StatelessWidget {
  const PosterStripes({
    super.key,
    required this.color,
    this.width = 10,
    this.gap = 12,
  });

  final Color color;
  final double width;
  final double gap;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _StripesPainter(color, width, gap),
    child: const SizedBox.expand(),
  );
}

class _StripesPainter extends CustomPainter {
  _StripesPainter(this.color, this.width, this.gap);

  final Color color;
  final double width;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = width;
    final step = width + gap;
    // 135° çizgiler: x + y = sabit.
    for (var c = -size.height; c < size.width + size.height; c += step) {
      canvas.drawLine(
        Offset(c, 0),
        Offset(c - size.height, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StripesPainter old) =>
      old.color != color || old.width != width || old.gap != gap;
}

/// Standart alt Lig Masası bandı: koyu zemin, altın üst çizgi, arma +
/// LİG MASASI, sağda "UYGULAMAYI İNDİR · ligmasasi.com/indir".
class PosterLmBand extends StatelessWidget {
  const PosterLmBand({super.key, this.color = const Color(0xFF0B1220)});

  final Color color;

  /// Bandın yüksekliği (afiş biçimine göre).
  static double heightOf(PosterStyle st) =>
      st.format.size.width / 100 * (st.isPost ? 9 : 10.5);

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final u = st.format.size.width / 100;
    final k = st.isPost ? 0.88 : 1.0;
    return Container(
      height: heightOf(st),
      padding: EdgeInsets.symmetric(horizontal: 4 * u),
      decoration: BoxDecoration(
        color: color,
        border: const Border(
          top: BorderSide(color: Color(0xFFD4AF37), width: 1.5),
        ),
      ),
      child: Row(
        children: [
          AppLogo(size: 7 * u * k),
          SizedBox(width: 2.2 * u),
          Expanded(
            child: Text(
              'LİG MASASI',
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: PosterLook.bodyOf(
                context,
                posterDisplay(3.9 * u * k),
              ).copyWith(letterSpacing: 1),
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
                  posterLabel(
                    3 * u * k,
                    color: const Color(0xFFD4AF37),
                    spacing: 0.3 * u,
                  ),
                ),
              ),
              SizedBox(height: 0.6 * u),
              PosterText(
                'ligmasasi.com/indir',
                textScaler: TextScaler.noScaling,
                style: PosterLook.bodyOf(
                  context,
                  posterLabel(3.3 * u * k, weight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fotoğraf katmanı: kutuyu kaplar, kullanıcının çerçevesi (yakınlık,
/// hizalama) uygulanır, alt kenarı zemine erir.
class PosterFadedPhoto extends StatelessWidget {
  const PosterFadedPhoto({
    super.key,
    required this.photo,
    required this.align,
    required this.zoom,
    this.fadeFrom = 0.72,
    this.topShade = false,
  });

  /// Üstteki başlık yazısı okunsun diye fotoğrafın tepesinde koyu gölge.
  final bool topShade;

  final ImageProvider photo;
  final Alignment align;
  final double zoom;

  /// Erimenin başladığı yükseklik oranı (1: erime yok).
  final double fadeFrom;

  @override
  Widget build(BuildContext context) {
    final image = ClipRect(
      child: Transform.scale(
        scale: zoom,
        alignment: align,
        child: Image(
          image: photo,
          fit: BoxFit.cover,
          alignment: align,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
    final shaded = !topShade
        ? image
        : Stack(
            fit: StackFit.expand,
            children: [
              image,
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xB3000000), Color(0x00000000)],
                    stops: [0, 0.32],
                  ),
                ),
              ),
            ],
          );
    if (fadeFrom >= 1) return shaded;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Colors.black, Colors.black, Colors.transparent],
        stops: [0, fadeFrom, 1],
      ).createShader(r),
      child: shaded,
    );
  }
}
