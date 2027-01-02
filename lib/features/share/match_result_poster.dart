import 'poster_look.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/string_utils.dart';
import '../../core/utils/team_name.dart';
import '../sponsors/sponsor.dart';
import 'poster_background.dart';
import 'poster_round.dart';
import 'poster_share.dart';
import 'standings_poster_designs.dart' show PosterSponsorBand;

/// Afişte bir golcü: "Kaya" + "12' 58'" ya da "×3" (dakikasız sezon).
/// [full]: tam ad ("Recep Öztürk"); fotoğraflı sonuç afişleri bunu yazar,
/// diğer tasarımlar kısa adı ([name]: "Recep Ö.").
typedef PosterScorer = ({String name, String detail, String full});

/// Golcünün gol sayısı: dakika sayısı, yoksa "×N", yoksa 1.
int posterScorerGoals(PosterScorer s) {
  final mins = RegExp(r"\d+(\+\d+)?'").allMatches(s.detail).length;
  if (mins > 0) return mins;
  final x = RegExp(r'×(\d+)').firstMatch(s.detail);
  return int.tryParse(x?.group(1) ?? '') ?? 1;
}

/// Golcü adından sonraki parça: dakikalar ([PosterStyle.showMinutes]) ya
/// da her gol için bir top simgesi (5'ten fazlasında "⚽ ×6").
List<InlineSpan> posterScorerTail(
  PosterScorer s,
  PosterStyle st, {
  required double size,
  required Color ballColor,
  TextStyle? minuteStyle,
  String sep = ' ',
}) {
  if (st.showMinutes) {
    if (s.detail.isEmpty) return const [];
    return [
      TextSpan(text: sep),
      TextSpan(text: s.detail.replaceAll(' ', '\u00A0'), style: minuteStyle),
    ];
  }
  final n = posterScorerGoals(s);
  final ball = size * 0.82;
  return [
    TextSpan(text: sep),
    WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < (n > 5 ? 1 : n); i++)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : ball * 0.12),
              child: Icon(Icons.sports_soccer, size: ball, color: ballColor),
            ),
          if (n > 5)
            PosterText(
              ' ×$n',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: size * 0.9,
                color: ballColor,
                fontWeight: FontWeight.w800,
              ),
            ),
        ],
      ),
    ),
  ];
}

/// Biten tek maçın sonuç afişi: turnuva logosu ve adı, grup · sezon, hafta;
/// "MAÇ SONUCU" ve skor; takım logoları, adları ve (seçiliyse) gol atanlar.
/// Saha / tarih / saat yazmaz. Zemin ve boyut [PosterOptions]'tan gelir.
class MatchResultPoster extends StatelessWidget {
  const MatchResultPoster({
    super.key,
    required this.leagueName,
    required this.leagueLogo,
    required this.subtitle,
    required this.week,
    required this.homeName,
    required this.homeLogo,
    required this.awayName,
    required this.awayLogo,
    required this.homeScore,
    required this.awayScore,
    this.homeScorers = const [],
    this.awayScorers = const [],
    this.sponsors = const [],
    this.cupRound,
  });

  /// Eleme maçında tur adı: kırmızı bantta hafta yerine yazılır ("1. TUR");
  /// kupa adı [subtitle] satırında.
  final String? cupRound;

  /// İmzanın üstünde beyaz bantta gösterilecek turnuva sponsorları.
  final List<Sponsor> sponsors;

  final String leagueName;
  final String leagueLogo;

  /// "Avrupa Yakası · 2026 Sezonu" (grup yalnız birden fazla grup varsa).
  final String subtitle;
  final int? week;
  final String homeName;
  final String homeLogo;
  final String awayName;
  final String awayLogo;
  final int homeScore;
  final int awayScore;
  final List<PosterScorer> homeScorers;
  final List<PosterScorer> awayScorers;

  static const _gold = Color(0xFFF6C744);

  /// Boşlukları bölünmez yapar (satır içinde kesilmesin).
  static String _nb(String s) => s.replaceAll(' ', '\u00A0');
  static const _goldDeep = Color(0xFFC98A12);
  static const _navy = Color(0xFF0A1433);
  static const _red = Color(0xFFD7182A);
  static const _shadow = [
    Shadow(color: Color(0xAA000000), blurRadius: 10, offset: Offset(0, 3)),
  ];

  TextStyle _cond(
    double size, {
    Color color = Colors.white,
    FontWeight w = FontWeight.w800,
    bool italic = false,
    double spacing = 0,
    List<Shadow>? shadows,
  }) => GoogleFonts.barlowCondensed(
    fontSize: size,
    color: color,
    fontWeight: w,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    letterSpacing: spacing,
    height: 1,
    shadows: shadows,
  );

  Widget _goldText(String text, double size) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFF1B8), _gold, _goldDeep],
        stops: [0, 0.45, 1],
      ).createShader(r),
      child: PosterText(
        text,
        maxLines: 1,
        textAlign: TextAlign.center,
        style: _cond(size, italic: true, spacing: 0.5),
      ),
    );
  }

  Widget _team(
    String name,
    String logo,
    List<PosterScorer> scorers,
    PosterStyle st,
  ) {
    final halo = st.pick(160, 112);
    final logoSize = st.pick(116, 82);
    final teamName = posterTeamName(name).trUpper;
    return Expanded(
      child: Column(
        children: [
          // Çerçevesiz logo; koyu hale zeminden bağımsız olarak öne çıkarır.
          SizedBox(
            width: halo,
            height: logoSize + st.pick(8, 6),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: halo,
                  height: halo,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        _navy.withValues(alpha: 0.8),
                        _navy.withValues(alpha: 0.5),
                        _navy.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                ),
                PosterLogo(url: logo, name: name, size: logoSize, shadow: true),
              ],
            ),
          ),
          SizedBox(height: st.pick(8, 4)),
          PosterText(
            teamName,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: _cond(
              teamName.length > 22 ? st.pick(15.5, 12.5) : st.pick(19, 15),
              shadows: _shadow,
            ).copyWith(height: 1.05),
          ),
          if (st.showScorers && scorers.isNotEmpty) ...[
            SizedBox(height: st.pick(6, 3)),
            Text.rich(
              TextSpan(
                children: [
                  for (var i = 0; i < scorers.length; i++) ...[
                    // Ad ve dakika bölünmez boşlukla bağlı: satır sonuna
                    // gelirse ikisi birlikte alta iner.
                    if (i > 0) const TextSpan(text: '  ·  '),
                    TextSpan(text: _nb(scorers[i].name)),
                    ...posterScorerTail(
                      scorers[i],
                      st,
                      size: st.pick(13.5, 11),
                      ballColor: _gold,
                      sep: '\u00A0',
                      minuteStyle: const TextStyle(color: _gold),
                    ),
                  ],
                ],
              ),
              maxLines: st.isPost ? 3 : 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _cond(
                st.pick(13.5, 11),
                w: FontWeight.w700,
                color: const Color(0xFFE2E8F0),
                shadows: _shadow,
              ).copyWith(height: 1.3),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final st = PosterOptions.of(context);
    final round = posterRoundText(week: week, cupRound: cupRound);
    final weekText = round.isEmpty ? 'MAÇ SONU' : round;
    final digits = PosterLook.bodyOr(
      look,
      GoogleFonts.barlow(
        fontSize: st.pick(104, 72),
        fontWeight: FontWeight.w800,
        color: Colors.white,
        height: 1,
        shadows: _shadow,
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        const PosterPhotoLayer(),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _navy.withValues(alpha: st.plain ? 0.3 : 0.9),
                _navy.withValues(alpha: st.plain ? 0 : 0.55),
                _navy.withValues(alpha: st.plain ? 0 : 0.55),
                _navy.withValues(alpha: st.plain ? 0.3 : 0.9),
              ],
              stops: const [0, 0.4, 0.62, 1],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            st.pick(30, 16),
            16,
            st.pick(14, 10),
          ),
          child: Column(
            children: [
              PosterLogo(
                url: leagueLogo,
                name: leagueName,
                size: st.pick(84, 56),
                shadow: true,
              ),
              SizedBox(height: st.pick(8, 4)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: _goldText(leagueName.trim().trUpper, st.pick(30, 22)),
              ),
              if (subtitle.trim().isNotEmpty) ...[
                SizedBox(height: st.pick(5, 3)),
                PosterSubtitleLines(
                  subtitle: subtitle.trim(),
                  line: (t) => PosterText(
                    t.trUpper,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PosterLook.bodyOr(
                      look,
                      _cond(
                        st.pick(14, 11.5),
                        w: FontWeight.w700,
                        color: _gold,
                        spacing: 1.2,
                        shadows: _shadow,
                      ),
                    ),
                  ),
                ),
              ],
              SizedBox(height: st.pick(10, 6)),
              // Kırmızı kurdele: hafta.
              Transform(
                transform: Matrix4.skewX(-0.18),
                alignment: Alignment.center,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: st.pick(5, 3),
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF9E0F1D), _red, Color(0xFF9E0F1D)],
                    ),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: PosterText(
                    weekText,
                    maxLines: 1,
                    style: PosterLook.bodyOr(
                      look,
                      _cond(st.pick(20, 15), italic: true, spacing: 1),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              PosterText(
                'MAÇ SONUCU',
                style: PosterLook.bodyOr(
                  look,
                  _cond(
                    st.pick(17, 13.5),
                    color: _gold,
                    spacing: 2.4,
                    shadows: _shadow,
                  ),
                ),
              ),
              SizedBox(height: st.pick(4, 2)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PosterText('$homeScore', style: digits),
                  Container(
                    width: st.pick(30, 22),
                    height: st.pick(8, 6),
                    margin: EdgeInsets.symmetric(horizontal: st.pick(18, 14)),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: const [
                        BoxShadow(color: Color(0x88000000), blurRadius: 8),
                      ],
                    ),
                  ),
                  PosterText('$awayScore', style: digits),
                ],
              ),
              SizedBox(height: st.pick(18, 8)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _team(homeName, homeLogo, homeScorers, st),
                  const SizedBox(width: 8),
                  _team(awayName, awayLogo, awayScorers, st),
                ],
              ),
              const Spacer(),
              if (sponsors.isNotEmpty) ...[
                PosterSponsorBand(sponsors: sponsors),
                SizedBox(height: st.pick(10, 6)),
              ],
              const PosterAppMark(),
            ],
          ),
        ),
      ],
    );
  }
}
