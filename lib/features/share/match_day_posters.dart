import 'package:flutter/material.dart';

import '../../core/utils/string_utils.dart';
import '../../core/widgets/app_logo.dart';
import 'poster_background.dart';
import 'poster_round.dart';
import 'poster_share.dart';

/// Maç günü afişleri ("Bu hafta sen" kartının BUGÜN sekmesi):
/// - [MatchDayTicketPoster]: futbolcunun "Bilet" afişi. Fotoğraf afişin
///   tamamına yayılır; üstte turnuva ve "MAÇ GÜNÜ", altta kopartılan bilet
///   koçanı (iki arma, tarih, saat, saha) ve sezon sayıları (afiş
///   penceresinden kapatılabilir); en altta Lig Masası bandı. İsim ve forma
///   numarası yok (kullanıcı kararı 2026-11-14). Kesikli çizgi kaldırıldı,
///   Lig Masası bandı eklendi (2026-12-26).
/// - [MatchDayTeamPoster]: takım sorumlusunun afişi. Üstte turnuva bandı,
///   ortada üzerine yazı binmeyen takım fotoğrafı, altta koyu panelde
///   "MAÇ GÜNÜ", armaların altında takım adları, saat, saha ve form.
/// Ölçüler afiş genişliğinin yüzdesi; gönderi (360×450) ve hikâye
/// (360×640) aynı düzende çizilir.

class MatchDayPosterTeam {
  const MatchDayPosterTeam({required this.name, required this.logo});

  final String name;
  final String logo;
}

class MatchDayPosterData {
  const MatchDayPosterData({
    required this.leagueName,
    required this.leagueLogo,
    required this.week,
    required this.dateLabel,
    required this.dayLabel,
    required this.time,
    required this.pitch,
    required this.home,
    required this.away,
    required this.teamColor,
    this.season = const [],
    this.form = const [],
    this.teamPlayed = 0,
    this.teamPoints = 0,
    this.badge = 'BUGÜN',
    this.cupName,
    this.cupRound,
  });

  /// Eleme maçında kupa ve tur adı ("Şampiyonluk Kupası", "1. Tur"); lig
  /// maçında null. Tur adı hafta yerine yazılır, kupa adı turnuva adının
  /// altında küçük satırda.
  final String? cupName;
  final String? cupRound;

  /// "1. TUR" / "10. HAFTA" / ''.
  String get roundText => posterRoundText(week: week, cupRound: cupRound);

  /// "ŞAMPİYONLUK KUPASI" / ''.
  String get cupText => posterCupText(cupName: cupName, cupRound: cupRound);

  /// Gün rozeti: maç günü "BUGÜN", bir gün önce "YARIN".
  final String badge;

  final String leagueName;
  final String leagueLogo;
  final int? week;

  /// "14 KASIM CUMARTESİ"
  final String dateLabel;

  /// "CUMARTESİ"
  final String dayLabel;

  /// "22:15" (boş olabilir)
  final String time;

  /// Saha adı (boş olabilir).
  final String pitch;
  final MatchDayPosterTeam home;
  final MatchDayPosterTeam away;

  /// Futbolcunun takımının rengi (bilet afişinin zemini).
  final Color teamColor;

  /// Bilet afişindeki sezon sayıları: (sayı, birim); sıfırlar gelmez.
  final List<(String, String)> season;

  /// Takımın son maçları, eskiden yeniye ('G', 'B', 'M').
  final List<String> form;
  final int teamPlayed;
  final int teamPoints;
}

const _gold = Color(0xFFE2B845);
const _ink = Color(0xFF0B0F0D);
const _deep = Color(0xFF03140A);
const _win = Color(0xFF1F9D47);
const _draw = Color(0xFF64748B);
const _loss = Color(0xFFDC2626);

TextStyle _cond(
  double size, {
  Color color = Colors.white,
  double spacing = 0,
  bool italic = false,
  double height = 1,
}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  fontWeight: FontWeight.w800,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  letterSpacing: spacing,
  color: color,
  height: height,
);

/// "LM LİG MASASI" arması (afişin köşesi).
Widget _brand(double u) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    AppLogo(size: 7.4 * u),
    SizedBox(width: 1.4 * u),
    Text('LİG MASASI', style: _cond(3.6 * u, spacing: 0.3 * u)),
  ],
);

Widget _leagueRow(MatchDayPosterData d, double u, {bool center = false}) {
  final name = Text(
    d.leagueName.trUpper,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    textAlign: center ? TextAlign.center : TextAlign.start,
    style: _cond(3.2 * u, spacing: 0.3 * u, height: 1.1),
  );
  final logo = d.leagueLogo.isEmpty
      ? const SizedBox.shrink()
      : PosterLogo(url: d.leagueLogo, name: d.leagueName, size: 10 * u);
  final cup = d.cupText;
  final cupLine = cup.isEmpty
      ? null
      : Padding(
          padding: EdgeInsets.only(top: 0.6 * u),
          // Sığmazsa tek satırda küçülür (kesilmez, üst üste binmez).
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: center ? Alignment.center : Alignment.centerLeft,
            child: Text(
              cup,
              maxLines: 1,
              style: _cond(2.8 * u, color: Colors.white70, spacing: 0.5 * u),
            ),
          ),
        );
  if (center) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        SizedBox(height: 1.4 * u),
        name,
        ?cupLine,
      ],
    );
  }
  return Row(
    children: [
      logo,
      SizedBox(width: 1.8 * u),
      Expanded(
        child: cupLine == null
            ? name
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, cupLine],
              ),
      ),
    ],
  );
}

Widget _teamColumn(MatchDayPosterTeam t, double u, double logo, double font) =>
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PosterLogo(url: t.logo, name: t.name, size: logo, shadow: true),
        SizedBox(height: 1.4 * u),
        Text(
          t.name.trUpper,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: _cond(font, spacing: 0.1 * u, height: 1.05),
        ),
      ],
    );

/// Bilet afişi (futbolcu).
class MatchDayTicketPoster extends StatelessWidget {
  const MatchDayTicketPoster({
    super.key,
    required this.data,
    this.photo,
    this.frame = const PhotoFrame(),
    this.showSeason = true,
  });

  final MatchDayPosterData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  /// Sezon sayıları satırı ("SEZON · 7 MAÇ · 2 GOL"); afiş penceresindeki
  /// anahtarla kapatılabilir.
  final bool showSeason;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final h = size.height;
    final u = w / 100;
    // Turnuva adı ve logosu en üstte; başlık küçük, fotoğraf ön planda
    // (2026-12-05). En altta Lig Masası bandı; bilet koçanı onun üstünde.
    final top = st.isPost ? 3 * u : 4 * u;
    final band = st.isPost ? 9 * u : 10.5 * u;
    final bottom = band + (st.isPost ? 3 * u : 3.5 * u);
    final d = data;
    final base = d.teamColor;
    final dark = Color.lerp(base, Colors.black, 0.55)!;

    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.25),
                    radius: 1.1,
                    colors: [
                      Color.lerp(base, Colors.white, 0.12)!,
                      base,
                      dark,
                      _deep,
                    ],
                    stops: const [0, 0.4, 0.8, 1],
                  ),
                ),
              ),
            ),
            if (photo != null)
              Positioned.fill(
                child: ClipRect(
                  child: Transform.scale(
                    scale: frame.zoom,
                    alignment: frame.align,
                    child: Image(
                      image: photo!,
                      width: w,
                      height: h,
                      fit: BoxFit.cover,
                      alignment: frame.align,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              )
            else
              Positioned.fill(
                child: Center(
                  child: Opacity(
                    opacity: 0.16,
                    child: PosterLogo(
                      url: d.home.logo,
                      name: d.home.name,
                      size: 60 * u,
                    ),
                  ),
                ),
              ),
            // Üstte yazıların, altta bilet koçanının zemini.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      _deep.withValues(alpha: 0.7),
                      _deep.withValues(alpha: 0),
                      _deep.withValues(alpha: 0),
                      _deep.withValues(alpha: 0.85),
                      _deep,
                    ],
                    stops: st.isPost
                        ? const [0, 0.26, 0.5, 0.72, 0.86]
                        : const [0, 0.2, 0.52, 0.72, 0.84],
                  ),
                ),
              ),
            ),
            Positioned(
              top: top,
              left: 6 * u,
              right: 6 * u,
              child: Column(
                children: [
                  _leagueRow(d, u, center: true),
                  SizedBox(height: st.isPost ? 1 * u : 1.6 * u),
                  if (d.roundText.isNotEmpty)
                    Text(
                      d.roundText,
                      style: _cond(4.4 * u, color: _gold, spacing: 1.3 * u),
                    ),
                  SizedBox(height: 0.6 * u),
                  Text(
                    'MAÇ GÜNÜ',
                    maxLines: 1,
                    style:
                        _cond(
                          st.isPost ? 10.5 * u : 13 * u,
                          italic: true,
                          height: 0.9,
                        ).copyWith(
                          shadows: const [
                            Shadow(color: Color(0x66000000), blurRadius: 10),
                          ],
                        ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 6 * u,
              right: 6 * u,
              bottom: bottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: _teamColumn(d.home, u, 12 * u, 3.4 * u)),
                      SizedBox(width: 2 * u),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            d.dateLabel,
                            style: _cond(
                              3 * u,
                              color: Colors.white.withValues(alpha: 0.8),
                              spacing: 0.25 * u,
                            ),
                          ),
                          SizedBox(height: 1.2 * u),
                          Text(
                            d.time.isEmpty ? d.badge : d.time,
                            style: _cond(12 * u),
                          ),
                          if (d.pitch.isNotEmpty) ...[
                            SizedBox(height: 1.2 * u),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: 36 * u),
                              child: Text(
                                d.pitch.trUpper,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                style: _cond(
                                  2.9 * u,
                                  color: Colors.white.withValues(alpha: 0.8),
                                  spacing: 0.2 * u,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      SizedBox(width: 2 * u),
                      Expanded(child: _teamColumn(d.away, u, 12 * u, 3.4 * u)),
                    ],
                  ),
                  if (showSeason && d.season.isNotEmpty) ...[
                    SizedBox(height: 3.4 * u),
                    Text(
                      'SEZON · ${d.season.map((s) => '${s.$1} ${s.$2}').join(' · ')}',
                      style: _cond(3.2 * u, color: _gold, spacing: 0.4 * u),
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: band,
              child: _ticketBand(u, isPost: st.isPost),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bilet afişinin alt bandı: arma + "LİG MASASI", sağda indirme adresi.
Widget _ticketBand(double u, {required bool isPost}) {
  final k = isPost ? 0.86 : 1.0;
  return DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFF060A14).withValues(alpha: 0.96),
      border: Border(
        top: BorderSide(color: _gold, width: 0.3 * u),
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
              style: _cond(5.4 * u * k, italic: true, spacing: 0.45 * u),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'UYGULAMAYI İNDİR',
                style: _cond(2.5 * u * k, color: _gold, spacing: 0.15 * u),
              ),
              SizedBox(height: 0.7 * u),
              Text(
                'ligmasasi.com/indir',
                style: _cond(
                  3.3 * u * k,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Takım afişi (takım sorumlusu).
class MatchDayTeamPoster extends StatelessWidget {
  const MatchDayTeamPoster({
    super.key,
    required this.data,
    this.photo,
    this.frame = const PhotoFrame(align: Alignment.center),
  });

  final MatchDayPosterData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final h = size.height;
    final u = w / 100;
    final k = st.isPost ? 0.78 : 1.0;
    final top = st.isPost ? 0.0 : 9 * u;
    final bottom = st.isPost ? 3.5 * u : 13 * u;
    final d = data;

    Widget formBox(String r) => Container(
      width: 6.4 * u * k,
      height: 6.4 * u * k,
      margin: EdgeInsets.only(right: 1.2 * u),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: r == 'G'
            ? _win
            : r == 'B'
            ? _draw
            : _loss,
        borderRadius: BorderRadius.circular(1.2 * u),
      ),
      child: Text(r, style: _cond(3.8 * u * k)),
    );

    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: w,
        height: h,
        child: ColoredBox(
          color: _deep,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: top),
              SizedBox(
                height: 15 * u,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4 * u),
                  child: Row(
                    children: [
                      Expanded(child: _leagueRow(d, u)),
                      SizedBox(width: 3 * u),
                      _brand(u),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (photo != null)
                      ClipRect(
                        child: Transform.scale(
                          scale: frame.zoom,
                          alignment: frame.align,
                          child: Image(
                            image: photo!,
                            fit: BoxFit.cover,
                            alignment: frame.align,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      )
                    else
                      Center(
                        child: Opacity(
                          opacity: 0.2,
                          child: PosterLogo(
                            url: d.home.logo,
                            name: d.home.name,
                            size: 40 * u,
                          ),
                        ),
                      ),
                    // Fotoğrafın altı panele yumuşak geçer.
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: 16 * u,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [_deep.withValues(alpha: 0), _deep],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(4 * u, 0, 4 * u, bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Altın etikette yalnız hafta / tur: gün rozeti ("BUGÜN")
                    // yazılmaz, tarih altta (kullanıcı kararı 2026-12-30).
                    if (d.roundText.isNotEmpty) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.4 * u,
                            vertical: 1.4 * u,
                          ),
                          decoration: BoxDecoration(
                            color: _gold,
                            borderRadius: BorderRadius.circular(u),
                          ),
                          child: Text(
                            d.roundText,
                            maxLines: 1,
                            style: _cond(
                              4 * u * k,
                              color: _ink,
                              spacing: 0.5 * u,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: 1.6 * u),
                    ],
                    Text(
                      'MAÇ GÜNÜ',
                      maxLines: 1,
                      style: _cond(17 * u * k, italic: true, height: 0.95),
                    ),
                    SizedBox(height: 4 * u * k),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _teamColumn(d.home, u, 14 * u * k, 4 * u * k),
                        ),
                        Padding(
                          padding: EdgeInsets.only(top: 4 * u * k),
                          child: Text(
                            'VS',
                            style: _cond(7 * u * k, color: _gold),
                          ),
                        ),
                        Expanded(
                          child: _teamColumn(d.away, u, 14 * u * k, 4 * u * k),
                        ),
                      ],
                    ),
                    SizedBox(height: 3.4 * u * k),
                    Container(
                      height: 0.4 * u,
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                    SizedBox(height: 2.4 * u * k),
                    Row(
                      children: [
                        Text(
                          [
                            d.dayLabel,
                            d.time,
                          ].where((x) => x.isNotEmpty).join(' '),
                          style: _cond(3.8 * u * k, spacing: 0.25 * u),
                        ),
                        SizedBox(width: 3 * u),
                        Expanded(
                          child: Text(
                            d.pitch.trUpper,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: _cond(3.8 * u * k, spacing: 0.25 * u),
                          ),
                        ),
                      ],
                    ),
                    if (d.form.isNotEmpty) ...[
                      SizedBox(height: 3.4 * u * k),
                      Row(
                        children: [
                          Text(
                            'SON MAÇLAR ',
                            style: _cond(3.4 * u * k, spacing: 0.3 * u),
                          ),
                          SizedBox(width: 1.2 * u),
                          for (final r
                              in d.form.length > 5
                                  ? d.form.sublist(d.form.length - 5)
                                  : d.form)
                            formBox(r),
                          const Spacer(),
                          Text(
                            '${d.teamPlayed} MAÇTA ${d.teamPoints} PUAN',
                            style: _cond(
                              3.4 * u * k,
                              color: _gold,
                              spacing: 0.3 * u,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _months = [
  'OCAK',
  'ŞUBAT',
  'MART',
  'NİSAN',
  'MAYIS',
  'HAZİRAN',
  'TEMMUZ',
  'AĞUSTOS',
  'EYLÜL',
  'EKİM',
  'KASIM',
  'ARALIK',
];
const _days = [
  'PAZARTESİ',
  'SALI',
  'ÇARŞAMBA',
  'PERŞEMBE',
  'CUMA',
  'CUMARTESİ',
  'PAZAR',
];

/// "14 KASIM CUMARTESİ"
String matchDayDateLabel(DateTime d) =>
    '${d.day} ${_months[d.month - 1]} ${_days[d.weekday - 1]}';

/// "CUMARTESİ"
String matchDayName(DateTime d) => _days[d.weekday - 1];
