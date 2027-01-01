import 'package:flutter/material.dart';

import 'poster_look.dart';
import 'poster_background.dart';
import 'poster_round.dart';
import 'standings_poster_designs.dart' show TemplateData, TplPlayer;
import 'poster_share.dart';
import 'poster_v2_kit.dart';
import '../../core/utils/string_utils.dart';
import '../../core/utils/team_name.dart';

/// Futbolcunun maç afişi ("yayın grafiği"): fotoğraf tam kare; sol üstte
/// televizyondaki gibi skor kutusu (MS), sağ üstte uygulamanın arması ve
/// adı; altta forma numaralı isim bandı, takım + saha satırı, "Bu maç" ve
/// "Sezon" sayıları. Ölçüler afiş genişliğinin yüzdesi ([_u]); gönderi
/// (360×450) ve hikâye (360×640) aynı düzende çizilir.

/// Skor kutusundaki bir takım satırı.
class PosterTeam {
  const PosterTeam({
    required this.name,
    required this.logo,
    required this.score,
    this.own = false,
  });

  final String name;
  final String logo;
  final int score;

  /// Futbolcunun takımı (yeşil kenar çizgisi).
  final bool own;
}

/// "Bu maç" satırındaki katkı: 1 GOL 12'.
class PosterContribution {
  const PosterContribution({
    required this.count,
    required this.assist,
    this.minutes = '',
  });

  final int count;
  final bool assist;

  /// Dakikalar ("12' 61'"); dakika tutulmayan turnuvada boş.
  final String minutes;
}

class MatchPosterData {
  const MatchPosterData({
    required this.firstName,
    required this.lastName,
    required this.number,
    required this.leagueName,
    required this.leagueLogo,
    required this.week,
    required this.home,
    required this.away,
    required this.teamName,
    required this.teamLogo,
    required this.pitch,
    required this.contributions,
    required this.season,
    this.award = '',
    this.awardStar = false,
    this.cupName,
    this.cupRound,
    this.palette,
  });

  /// Turnuva renklerinden afiş paleti (yoksa lacivert + altın).
  final PosterPalette? palette;

  /// Eleme maçında kupa ve tur adı; lig maçında null ([posterRoundText]).
  final String? cupName;
  final String? cupRound;

  /// "1. TUR" / "10. HAFTA" / ''.
  String get roundText => posterRoundText(week: week, cupRound: cupRound);

  final String firstName;
  final String lastName;

  /// Forma numarası (yoksa boş; numara kutusu çıkmaz).
  final String number;
  final String leagueName;
  final String leagueLogo;
  final int? week;
  final PosterTeam home;
  final PosterTeam away;

  /// Futbolcunun takımı (isim bandındaki arma ve alt satır).
  final String teamName;
  final String teamLogo;

  /// Saha adı (yoksa boş).
  final String pitch;
  final List<PosterContribution> contributions;

  /// Sezon kutuları: (sayı, birim) — en çok üç; sıfırlar gelmez.
  final List<(String, String)> season;

  /// O hafta alınan ödül ("HAFTANIN OYUNCUSU"); yoksa sekme çıkmaz.
  final String award;

  /// Ödülün önünde yıldız (Haftanın Oyuncusu). Yazı tipinde ★ olmadığı
  /// için ikonla çizilir.
  final bool awardStar;
}

/// Oyuncu maç afişi "Maç Fotoğrafı": maçtan (ya da seçilen) fotoğraf tam
/// boy; üstte turnuva bandı (arma, ad, hafta · MAÇ SONU), altta karartma
/// üstünde beyaz zeminsiz skor satırı (armalar, adlar, vurgu renginde
/// skor), oyuncunun adı ve gol / asist sayısı; en altta Lig Masası bandı.
/// Forma numarası, dakikalar, tarih ve saha yazılmaz. Renkler turnuvanın
/// ([MatchPosterData.palette]).
class MatchPlayerPoster extends StatelessWidget {
  const MatchPlayerPoster({
    super.key,
    required this.data,
    this.photo,
    this.frame = const PhotoFrame(),
  });

  final MatchPosterData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final h = size.height;
    final pal = data.palette ?? PosterPalette.fromColors(null, null);
    final band = PosterLmBand.heightOf(st);
    final goals = data.contributions
        .where((c) => !c.assist)
        .fold(0, (a, c) => a + c.count);
    final assists = data.contributions
        .where((c) => c.assist)
        .fold(0, (a, c) => a + c.count);
    final name = [
      data.firstName,
      data.lastName,
    ].where((e) => e.trim().isNotEmpty).join(' ');
    final sub = [
      if (data.roundText.isNotEmpty) data.roundText,
      'MAÇ SONU',
    ].join(' · ');
    final headH = st.pick(56.0, 48.0);
    final contribH = goals + assists > 0 ? st.pick(26.0, 22.0) : 0.0;
    final contribBottom = band + st.pick(14.0, 10.0);
    final lineBottom = contribBottom + contribH + (contribH > 0 ? 10 : 0);
    final nameBottom = lineBottom + 12;
    final nameH = st.pick(30.0, 25.0);
    final scoreH = st.pick(54.0, 46.0);
    final scoreBottom = nameBottom + nameH + st.pick(12.0, 9.0);
    const shadow = [Shadow(color: Colors.black54, blurRadius: 6)];

    Widget team(PosterTeam t, {required bool right}) => Expanded(
      child: _TeamName(
        text: shortTeamName(t.name).trUpper,
        right: right,
        style: (size) => PosterLook.bodyOf(
          context,
          posterLabel(size, spacing: 0.3),
        ).copyWith(height: 1.05, shadows: shadow),
        size: st.pick(14.5, 13),
      ),
    );

    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: pal.deep)),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: band,
            child: photo == null
                ? const PosterPhotoLayer()
                : PosterFadedPhoto(
                    photo: photo!,
                    align: frame.align,
                    zoom: frame.zoom,
                    fadeFrom: 1,
                  ),
          ),
          // Alt yarı turnuvanın koyu rengine kararır (yazılar okunur).
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: band,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    pal.deep.withValues(alpha: 0),
                    pal.deep.withValues(alpha: 0.85),
                    pal.deep,
                  ],
                  stops: st.isPost
                      ? const [0.38, 0.66, 0.84]
                      : const [0.52, 0.74, 0.88],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: headH,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: pal.bg.withValues(alpha: 0.92),
                border: Border(
                  bottom: BorderSide(color: pal.accent, width: 2.5),
                ),
              ),
              child: Row(
                children: [
                  PosterLogo(
                    url: data.leagueLogo,
                    name: data.leagueName,
                    size: headH - 14,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PosterText(
                          data.leagueName.trUpper,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PosterLook.bodyOf(
                            context,
                            posterLabel(st.pick(14.5, 13), spacing: 0.8),
                          ),
                        ),
                        const SizedBox(height: 3),
                        PosterText(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PosterLook.bodyOf(
                            context,
                            posterLabel(
                              st.pick(12.5, 11.5),
                              color: pal.accent,
                              spacing: 1.6,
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
          Positioned(
            left: 14,
            right: 14,
            bottom: scoreBottom,
            height: scoreH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.symmetric(
                  horizontal: BorderSide(
                    color: pal.accent.withValues(alpha: 0.55),
                  ),
                ),
              ),
              child: Row(
                children: [
                  PosterLogo(
                    url: data.home.logo,
                    name: data.home.name,
                    size: scoreH - 20,
                    shadow: true,
                  ),
                  const SizedBox(width: 7),
                  team(data.home, right: false),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: PosterText(
                      '${data.home.score} - ${data.away.score}',
                      style: PosterLook.bodyOf(
                        context,
                        posterDisplay(st.pick(31, 27), color: pal.accent),
                      ).copyWith(shadows: shadow),
                    ),
                  ),
                  team(data.away, right: true),
                  const SizedBox(width: 7),
                  PosterLogo(
                    url: data.away.logo,
                    name: data.away.name,
                    size: scoreH - 20,
                    shadow: true,
                  ),
                ],
              ),
            ),
          ),
          if (name.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: nameBottom,
              height: nameH,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: PosterText(
                  name,
                  maxLines: 1,
                  style: PosterLook.bodyOf(
                    context,
                    posterDisplay(nameH * 0.92),
                  ).copyWith(shadows: shadow),
                ),
              ),
            ),
          Positioned(
            left: 16,
            bottom: lineBottom,
            width: 58,
            height: 3.5,
            child: ColoredBox(color: pal.accent),
          ),
          if (contribH > 0)
            Positioned(
              left: 16,
              right: 16,
              bottom: contribBottom,
              height: contribH,
              child: Row(
                children: [
                  if (goals > 0)
                    PosterText(
                      '$goals GOL',
                      style: PosterLook.bodyOf(
                        context,
                        posterDisplay(contribH * 0.9, color: pal.accent),
                      ),
                    ),
                  if (goals > 0 && assists > 0) const SizedBox(width: 16),
                  if (assists > 0)
                    PosterText(
                      '$assists ASİST',
                      style: PosterLook.bodyOf(
                        context,
                        posterDisplay(contribH * 0.9, color: pal.accent),
                      ),
                    ),
                ],
              ),
            ),
          const Positioned(left: 0, right: 0, bottom: 0, child: PosterLmBand()),
        ],
      ),
    );
  }
}

/// Oyuncu maç afişinin turnuva tasarımı verisi: oyuncu, skor, gol / asist.
TemplateData matchPlayerTemplateData(MatchPosterData d) {
  final goals = d.contributions
      .where((c) => !c.assist)
      .fold(0, (a, c) => a + c.count);
  final assists = d.contributions
      .where((c) => c.assist)
      .fold(0, (a, c) => a + c.count);
  return TemplateData(
    leagueName: d.leagueName,
    leagueLogo: d.leagueLogo,
    title: d.award.trim().isNotEmpty ? d.award.trim() : 'MAÇ AFİŞİ',
    subtitle: [
      if (d.roundText.isNotEmpty) d.roundText,
      '${d.home.name} ${d.home.score}-${d.away.score} ${d.away.name}',
    ].join(' · '),
    player: TplPlayer(
      name: [d.firstName, d.lastName].where((e) => e.isNotEmpty).join(' '),
      number: d.number,
      team: d.teamName,
      teamLogo: d.teamLogo,
    ),
    stats: [
      ('${d.home.score}-${d.away.score}', 'Skor'),
      if (goals > 0) ('$goals', 'Gol'),
      if (assists > 0) ('$assists', 'Asist'),
    ],
  );
}

/// Takım adı: önce tek satırda (gerekirse biraz küçülerek); sığmazsa yalnız
/// kelime arasından iki satıra bölünür (ilk satıra sığan kelimeler kalır,
/// ör. "GAZİOSMANPAŞA / AUTUR"). Kelime ortasından asla bölünmez; tek kelime
/// satıra sığmıyorsa o satır küçülür.
class _TeamName extends StatelessWidget {
  const _TeamName({
    required this.text,
    required this.right,
    required this.style,
    required this.size,
  });

  final String text;
  final bool right;
  final TextStyle Function(double size) style;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final align = right ? TextAlign.right : TextAlign.left;
    double width(String s, double fs) => (TextPainter(
      text: TextSpan(text: s, style: style(fs)),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 1,
    )..layout()).width;

    return LayoutBuilder(
      builder: (context, c) {
        final max = c.maxWidth;
        // Tek satır: en çok %80'e kadar küçülerek sığıyorsa tek satır.
        if (!max.isFinite || width(text, size * 0.8) <= max) {
          var fs = size;
          while (max.isFinite && fs > size * 0.8 && width(text, fs) > max) {
            fs -= 0.5;
          }
          return PosterText(
            text,
            maxLines: 1,
            softWrap: false,
            textAlign: align,
            style: style(fs),
          );
        }
        // İki satır: ilk satıra sığan en çok kelime; kalanı alta.
        final words = text.split(RegExp(r'\s+'));
        var cut = 1;
        while (cut < words.length - 1 &&
            width(words.take(cut + 1).join(' '), size) <= max) {
          cut++;
        }
        final lines = [
          words.take(cut).join(' '),
          if (cut < words.length) words.skip(cut).join(' '),
        ];
        Widget line(String l) => SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            child: PosterText(
              l,
              maxLines: 1,
              softWrap: false,
              style: style(size),
            ),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [for (final l in lines) line(l)],
        );
      },
    );
  }
}
