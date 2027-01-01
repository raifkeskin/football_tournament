import 'poster_look.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import '../../core/utils/team_kits.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/widgets/pitch_token_style.dart';
import 'lineup_poster.dart';
import 'poster_background.dart';
import 'poster_round.dart';
import 'poster_share.dart';
import 'squad_poster.dart';

/// İki takımlı kadro afişi verisi: ev sahibi ve deplasmanın maç kadrosu
/// (her biri kendi [LineupPosterData]'sı; turnuva / maç bilgisi ev
/// sahibinden okunur).
class DuoLineupData {
  const DuoLineupData({
    required this.home,
    required this.away,
    this.seasonName = '',
  });

  final LineupPosterData home;
  final LineupPosterData away;
  final String seasonName;

  String get leagueName => home.leagueName;
  String get leagueLogo => home.leagueLogo;
}

TextStyle _cond({
  Color? color,
  double? fontSize,
  FontWeight fontWeight = FontWeight.w800,
  double? letterSpacing,
  double? height,
  FontStyle? fontStyle,
}) => GoogleFonts.barlowCondensed(
  color: color,
  fontSize: fontSize,
  fontWeight: fontWeight,
  letterSpacing: letterSpacing,
  height: height,
  fontStyle: fontStyle,
);

const _kGold = Color(0xFFE8C468);
const _kGoldDeep = Color(0xFFD4A843);
const _kNavy = Color(0xFF0A0F1C);

/// Hat etiketi: kaleci, ilk hat defans, son hat forvet, aradakiler orta saha.
String _lineLabel(int i, int count) {
  if (i == 0) return 'KL';
  if (i == 1) return 'DF';
  if (i == count - 1) return 'FV';
  return 'OS';
}

/// Takımın formasındaki renk / desen (ikinci renk birinciyle aynıysa düz).
JerseyKit? _kitOf(LineupPosterData d) {
  final p = d.palette;
  if (d.jerseyPattern == JerseyPattern.plain ||
      p.secondary.toARGB32() == p.primary.toARGB32()) {
    return null;
  }
  return (stripe: p.secondary, pattern: d.jerseyPattern);
}

/// Forma içinde numara; kaleci düz, iki takımdan ayrı renkte forma.
Widget _jersey(
  LineupPosterData d,
  PosterPlayer pl, {
  required double width,
  bool keeper = false,
}) {
  final p = d.palette;
  final color = keeper ? d.keeperColor : p.primary;
  final light = color.computeLuminance() > 0.5;
  final kit = keeper ? null : _kitOf(d);
  return JerseyShape(
    width: width,
    color: color,
    borderColor: keeper ? keeperBorderColor(color) : p.secondary,
    kit: kit,
    child: PosterText(
      (pl.number ?? '').isEmpty ? '–' : pl.number!,
      style:
          _cond(
            color: light ? const Color(0xFF0B1220) : Colors.white,
            fontSize: width * 0.42,
          ).copyWith(
            shadows: kit == null
                ? null
                : [
                    Shadow(
                      color: light ? Colors.white : Colors.black87,
                      blurRadius: 2,
                    ),
                  ],
          ),
    ),
  );
}

/// Afişin üstü: turnuva logosu + adı, sezon · hafta, sağda "MAÇ KADROLARI".
class _TournamentBand extends StatelessWidget {
  const _TournamentBand({required this.data});

  final DuoLineupData data;

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final st = PosterOptions.of(context);
    final d = data;
    const fg = Colors.white;
    const muted = Color(0xFF94A3B8);
    // Eleme maçında "Şampiyonluk Kupası · 1. Tur" (sezon yazılmaz).
    final sub = posterSubtitle(
      season: d.seasonName,
      week: d.home.week,
      cupName: d.home.cupName,
      cupRound: d.home.cupRound,
    );
    final logo = st.pick(30, 25);
    return Container(
      padding: EdgeInsets.fromLTRB(16, st.pick(12, 10), 16, st.pick(9, 7)),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
      ),
      child: Row(
        children: [
          if (d.leagueLogo.isNotEmpty || d.leagueName.isNotEmpty) ...[
            PosterLogo(url: d.leagueLogo, name: d.leagueName, size: logo),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                PosterText(
                  d.leagueName.trUpper,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PosterLook.bodyOr(
                    look,
                    _cond(
                      color: fg,
                      fontSize: st.pick(15, 13),
                      height: 1,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (sub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: PosterText(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: muted,
                        fontSize: st.pick(8.5, 7.5),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              PosterText(
                'MAÇ',
                style: PosterLook.bodyOr(
                  look,
                  _cond(
                    color:
                        (look?.accent ?? PosterLook.accentOf(context, _kGold)),
                    fontSize: st.pick(7, 6),
                    letterSpacing: 1.6,
                    height: 1,
                  ),
                ),
              ),
              PosterText(
                'KADROLARI',
                style: PosterLook.bodyOr(
                  look,
                  _cond(
                    color: fg,
                    fontSize: st.pick(13, 11.5),
                    letterSpacing: 0.8,
                    height: 1.05,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Afişin altı: belirgin uygulama kimliği (arma, LİG MASASI, Şimdi İndir).
class PosterAppBand extends StatelessWidget {
  const PosterAppBand({super.key});

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final st = PosterOptions.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(16, st.pick(10, 8), 16, st.pick(12, 9)),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF111A2E), Color(0xFF070B14)],
        ),
        border: Border(
          top: BorderSide(color: (look?.accent ?? _kGoldDeep), width: 1.5),
        ),
      ),
      child: Row(
        children: [
          AppLogo(size: st.pick(46, 38)),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'LİG MASASI',
                  maxLines: 1,
                  style: PosterLook.bodyOr(
                    look,
                    _cond(
                      color:
                          (look?.accent ??
                          PosterLook.accentOf(context, _kGold)),
                      fontSize: st.pick(23, 19),
                      letterSpacing: 1,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                PosterText(
                  'Kadrolar, canlı skor ve istatistikler uygulamada',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFFCBD5E1),
                    fontSize: st.pick(7.5, 6.5),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (look?.accent ?? _kGoldDeep),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: PosterText(
                  'ŞİMDİ İNDİR',
                  style: PosterLook.bodyOr(
                    look,
                    _cond(
                      color: _kNavy,
                      fontSize: st.pick(8.5, 7.5),
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              PosterText(
                'ligmasasi.com/indir',
                style: TextStyle(
                  color: const Color(0xFF94A3B8),
                  fontSize: st.pick(6.5, 6),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "12 Ali Çetin · 14 Murat Öz …"
String _subsText(LineupPosterData d) => [
  for (final p in d.subs)
    [
      if ((p.number ?? '').isNotEmpty) p.number!,
      [p.firstName, p.lastName].where((e) => e.isNotEmpty).join(' '),
    ].join(' '),
].join(' · ');

String _fullName(PosterPlayer p) {
  final n = [p.firstName, p.lastName].where((e) => e.isNotEmpty).join(' ');
  return p.isCaptain ? '$n (K)' : n;
}

String _dateLine(LineupPosterData d) => [
  posterDate(d.matchDate),
  d.pitchName.trim(),
].where((e) => e.isNotEmpty).join(' · ');

// ---------------------------------------------------------------------------
// D · Ayna Liste (açık zemin)
// ---------------------------------------------------------------------------

/// İki takımın ilk 11'i karşılıklı satırlarda; ortada mevki (KL / DF / OS /
/// FV), üstte takım renklerinde çapraz bölünmüş başlık.
class DuoMirrorPoster extends StatelessWidget {
  const DuoMirrorPoster({super.key, required this.data});

  final DuoLineupData data;

  static const _bg = Color(0xFFF3F1EC);
  static const _ink = Color(0xFF0F172A);
  static const _rule = Color(0xFFDDD8CE);

  /// Mevkiye göre gruplar (birden çok orta saha hattı tek grupta).
  static Map<String, List<PosterPlayer>> _groups(LineupPosterData d) {
    final out = <String, List<PosterPlayer>>{
      'KL': [],
      'DF': [],
      'OS': [],
      'FV': [],
    };
    for (var i = 0; i < d.lines.length; i++) {
      out[_lineLabel(i, d.lines.length)]!.addAll(d.lines[i]);
    }
    return out;
  }

  Widget _teamPanel(
    BuildContext context,
    LineupPosterData d, {
    required bool left,
  }) {
    final st = PosterOptions.of(context);
    final p = d.palette;
    final onP = p.primary.computeLuminance() > 0.55
        ? const Color(0xFF0B1220)
        : Colors.white;
    return ClipPath(
      clipper: _SlantClipper(left: left),
      child: Container(
        color: p.primary,
        padding: EdgeInsets.only(left: left ? 16 : 28, right: left ? 28 : 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: left
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            PosterLogo(
              url: d.teamLogo,
              name: d.teamName,
              size: st.pick(34, 27),
              badgeColor: p.secondary,
              badgeTextColor: p.primary,
            ),
            const SizedBox(height: 4),
            PosterText(
              d.teamName.trUpper,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: left ? TextAlign.left : TextAlign.right,
              style: PosterLook.bodyOf(
                context,
                _cond(color: onP, fontSize: st.pick(18, 15), height: 1),
              ),
            ),
            const SizedBox(height: 2),
            PosterText(
              [
                left ? 'Ev Sahibi' : 'Deplasman',
                if (d.formation.isNotEmpty) d.formation,
              ].join(' · '),
              style: TextStyle(
                color: onP.withValues(alpha: 0.85),
                fontSize: st.pick(7.5, 6.5),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final st = PosterOptions.of(context);
    final h = data.home;
    final a = data.away;
    final gh = _groups(h);
    final ga = _groups(a);
    final rows = <(PosterPlayer?, PosterPlayer?, String, bool)>[];
    for (final label in const ['KL', 'DF', 'OS', 'FV']) {
      final l = gh[label]!;
      final r = ga[label]!;
      final n = l.length > r.length ? l.length : r.length;
      for (var i = 0; i < n; i++) {
        rows.add((
          i < l.length ? l[i] : null,
          i < r.length ? r[i] : null,
          i == 0 ? label : '',
          label == 'KL',
        ));
      }
    }
    final nameSize = st.pick(10.5, 8.5);
    final jw = st.pick(17.0, 14.0);
    Widget name(PosterPlayer? pl, TextAlign align) => PosterText(
      pl == null ? '' : _fullName(pl),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        color: _ink,
        fontSize: nameSize,
        fontWeight: FontWeight.w700,
      ),
    );
    Widget subs(LineupPosterData d, Color c, TextAlign align) => Column(
      crossAxisAlignment: align == TextAlign.right
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        PosterText(
          'YEDEKLER',
          style: PosterLook.bodyOr(
            look,
            _cond(color: c, fontSize: st.pick(7, 6), letterSpacing: 1.2),
          ),
        ),
        PosterText(
          _subsText(d),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: TextStyle(
            color: const Color(0xFF334155),
            fontSize: st.pick(7, 6),
            fontWeight: FontWeight.w500,
            height: 1.3,
          ),
        ),
      ],
    );
    return ColoredBox(
      color: _bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: _kNavy,
            child: _TournamentBand(data: data),
          ),
          SizedBox(
            height: st.pick(92, 70),
            child: Stack(
              children: [
                Row(
                  children: [
                    Expanded(child: _teamPanel(context, h, left: true)),
                    Expanded(child: _teamPanel(context, a, left: false)),
                  ],
                ),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _bg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PosterText(
                          h.timeText.isEmpty ? 'VS' : h.timeText,
                          style: PosterLook.bodyOr(
                            look,
                            _cond(
                              color: _ink,
                              fontSize: st.pick(15, 12.5),
                              height: 1,
                            ),
                          ),
                        ),
                        if (posterDate(h.matchDate).isNotEmpty)
                          PosterText(
                            posterDate(h.matchDate).trUpper,
                            style: PosterLook.bodyOr(
                              look,
                              _cond(
                                color: const Color(0xFF475569),
                                fontSize: st.pick(5.5, 5),
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (h.pitchName.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: st.pick(7, 4)),
              child: PosterText(
                h.pitchName.trim().trUpper,
                textAlign: TextAlign.center,
                style: PosterLook.bodyOr(
                  look,
                  _cond(
                    color: const Color(0xFF475569),
                    fontSize: st.pick(7, 6),
                    letterSpacing: 1.4,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Column(
                children: [
                  for (final (l, r, label, keeper) in rows)
                    Expanded(
                      child: Container(
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: _rule)),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: name(l, TextAlign.right)),
                            const SizedBox(width: 5),
                            SizedBox(
                              width: jw,
                              child: l == null
                                  ? null
                                  : _jersey(h, l, width: jw, keeper: keeper),
                            ),
                            SizedBox(
                              width: st.pick(24, 21),
                              child: PosterText(
                                label,
                                textAlign: TextAlign.center,
                                style: PosterLook.bodyOr(
                                  look,
                                  _cond(
                                    color: const Color(0xFF64748B),
                                    fontSize: st.pick(6.5, 5.5),
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: jw,
                              child: r == null
                                  ? null
                                  : _jersey(a, r, width: jw, keeper: keeper),
                            ),
                            const SizedBox(width: 5),
                            Expanded(child: name(r, TextAlign.left)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (h.subs.isNotEmpty || a.subs.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                st.pick(8, 5),
                16,
                st.pick(9, 6),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: subs(h, _darken(h.palette.primary), TextAlign.right),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: subs(a, _darken(a.palette.primary), TextAlign.left),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 8),
          const PosterAppBand(),
        ],
      ),
    );
  }

  /// Açık zeminde okunur takım rengi.
  static Color _darken(Color c) {
    final hsl = HSLColor.fromColor(c);
    return hsl.lightness > 0.45 ? hsl.withLightness(0.35).toColor() : c;
  }
}

/// Başlıkta iki takım panelinin çapraz kenarı.
class _SlantClipper extends CustomClipper<Path> {
  const _SlantClipper({required this.left});

  final bool left;

  @override
  Path getClip(Size s) {
    const slant = 14.0;
    return left
        ? (Path()
            ..moveTo(0, 0)
            ..lineTo(s.width + slant / 2, 0)
            ..lineTo(s.width - slant / 2, s.height)
            ..lineTo(0, s.height)
            ..close())
        : (Path()
            ..moveTo(slant / 2, 0)
            ..lineTo(s.width, 0)
            ..lineTo(s.width, s.height)
            ..lineTo(-slant / 2, s.height)
            ..close());
  }

  @override
  bool shouldReclip(_SlantClipper old) => old.left != left;
}

// ---------------------------------------------------------------------------
// E · Yatay Saha
// ---------------------------------------------------------------------------

/// Yatay saha: ev sahibi solda, deplasman sağda; üstte turnuva bandı, altta
/// uygulama bandı.
class DuoPitchPoster extends StatelessWidget {
  const DuoPitchPoster({super.key, required this.data});

  final DuoLineupData data;

  static const _line = Color(0x99FFFFFF);

  /// Takım adı yanında forma deseni şeridi.
  Widget _kitBar(LineupPosterData d, {required bool right}) {
    final p = d.palette;
    final kit = _kitOf(d);
    return Container(
      width: 40,
      height: 2.5,
      margin: const EdgeInsets.only(top: 3),
      decoration: BoxDecoration(
        gradient: kit == null
            ? null
            : LinearGradient(
                colors: kit.pattern == JerseyPattern.half
                    ? [p.primary, p.primary, kit.stripe, kit.stripe]
                    : [
                        for (var i = 0; i < 5; i++) ...[
                          p.primary,
                          p.primary,
                          kit.stripe,
                          kit.stripe,
                        ],
                      ],
                stops: kit.pattern == JerseyPattern.half
                    ? const [0, .5, .5, 1]
                    : [
                        for (var i = 0; i < 5; i++) ...[
                          i / 5,
                          (i + .5) / 5,
                          (i + .5) / 5,
                          (i + 1) / 5,
                        ],
                      ],
              ),
        color: kit == null ? p.primary : null,
      ),
    );
  }

  Widget _team(
    BuildContext context,
    LineupPosterData d, {
    required bool right,
  }) {
    final st = PosterOptions.of(context);
    final logo = PosterLogo(
      url: d.teamLogo,
      name: d.teamName,
      size: st.pick(28, 23),
      badgeColor: d.palette.primary,
      badgeTextColor: Colors.white,
    );
    final text = Flexible(
      child: Column(
        crossAxisAlignment: right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          PosterText(
            d.teamName.trUpper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PosterLook.bodyOf(
              context,
              _cond(color: Colors.white, fontSize: st.pick(14, 12), height: 1),
            ),
          ),
          _kitBar(d, right: right),
        ],
      ),
    );
    return Row(
      mainAxisAlignment: right
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: right
          ? [text, const SizedBox(width: 6), logo]
          : [logo, const SizedBox(width: 6), text],
    );
  }

  /// Oyuncu konumları: x = hat (kaleciden hücuma), y = hattaki sıra.
  List<Widget> _tokens(
    LineupPosterData d,
    Size box, {
    required bool away,
    required double jw,
    required double fs,
  }) {
    final out = <Widget>[];
    final n = d.lines.length;
    for (var li = 0; li < n; li++) {
      final line = d.lines[li];
      // Kaleci kenarda; diğer hatlar orta çizgiye kadar eşit aralıkla.
      final fx = li == 0
          ? 0.055
          : 0.17 + (li - 1) * (0.27 / ((n - 2).clamp(1, 9)));
      final x = (away ? 1 - fx : fx) * box.width;
      for (var i = 0; i < line.length; i++) {
        final fy = (i + 1) / (line.length + 1);
        final y = (away ? 1 - fy : fy) * box.height;
        final pl = line[i];
        final label = pl.lastName.isNotEmpty
            ? '${pl.firstName.characters.first}. ${pl.lastName}'
            : pl.firstName;
        const w = 46.0;
        out.add(
          Positioned(
            left: x - w / 2,
            top: y - jw * 0.6,
            width: w,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _jersey(d, pl, width: jw, keeper: li == 0),
                const SizedBox(height: 1),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  decoration: BoxDecoration(
                    color: _kNavy.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: PosterText(
                    pl.isCaptain ? '$label (K)' : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: fs,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final look = PosterLook.of(context);
    final st = PosterOptions.of(context);
    final h = data.home;
    final a = data.away;
    final date = _dateLine(h);
    Widget subs(LineupPosterData d, Color c, bool right) => Column(
      crossAxisAlignment: right
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        PosterText(
          'YEDEKLER',
          style: PosterLook.bodyOr(
            look,
            _cond(color: c, fontSize: st.pick(6.5, 5.5), letterSpacing: 1),
          ),
        ),
        PosterText(
          _subsText(d),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: right ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: st.pick(7, 6),
            fontWeight: FontWeight.w500,
            height: 1.35,
          ),
        ),
      ],
    );
    return ColoredBox(
      color: _kNavy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TournamentBand(data: data),
          Padding(
            padding: EdgeInsets.fromLTRB(16, st.pick(10, 7), 16, st.pick(8, 6)),
            child: Row(
              children: [
                Expanded(child: _team(context, h, right: false)),
                SizedBox(
                  width: st.pick(92, 84),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PosterText(
                        h.timeText.isEmpty ? 'VS' : h.timeText,
                        style: PosterLook.bodyOr(
                          look,
                          _cond(
                            color: Colors.white,
                            fontSize: st.pick(16, 14),
                            height: 1,
                          ),
                        ),
                      ),
                      if (date.isNotEmpty)
                        PosterText(
                          date,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: const Color(0xFF94A3B8),
                            fontSize: st.pick(6, 5.5),
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(child: _team(context, a, right: true)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final box = Size(c.maxWidth, c.maxHeight);
                    final jw = st.pick(17.0, 15.0);
                    final fs = st.pick(5.6, 5.0);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Positioned.fill(
                          child: CustomPaint(
                            painter: _HorizontalPitchPainter(),
                          ),
                        ),
                        if (h.formation.isNotEmpty)
                          Positioned(
                            left: 5,
                            top: 3,
                            child: PosterText(
                              h.formation,
                              style: PosterLook.bodyOr(
                                look,
                                _cond(color: Colors.white, fontSize: 6.5),
                              ),
                            ),
                          ),
                        if (a.formation.isNotEmpty)
                          Positioned(
                            right: 5,
                            top: 3,
                            child: PosterText(
                              a.formation,
                              style: PosterLook.bodyOr(
                                look,
                                _cond(color: Colors.white, fontSize: 6.5),
                              ),
                            ),
                          ),
                        ..._tokens(h, box, away: false, jw: jw, fs: fs),
                        ..._tokens(a, box, away: true, jw: jw, fs: fs),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (h.subs.isNotEmpty || a.subs.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                st.pick(8, 5),
                16,
                st.pick(9, 6),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: subs(h, h.palette.accent, false)),
                  const SizedBox(width: 12),
                  Expanded(child: subs(a, a.palette.accent, true)),
                ],
              ),
            )
          else
            const SizedBox(height: 8),
          const PosterAppBand(),
        ],
      ),
    );
  }
}

/// Yan çevrilmiş saha: çim şeritleri, orta çizgi + yuvarlak, iki ceza sahası.
class _HorizontalPitchPainter extends CustomPainter {
  const _HorizontalPitchPainter();

  @override
  void paint(Canvas canvas, Size s) {
    const a = Color(0xFF166534);
    const b = Color(0xFF15803D);
    const stripes = 12;
    final w = s.width / stripes;
    for (var i = 0; i < stripes; i++) {
      canvas.drawRect(
        Rect.fromLTWH(i * w, 0, w + 0.5, s.height),
        Paint()..color = i.isEven ? a : b,
      );
    }
    final line = Paint()
      ..color = DuoPitchPoster._line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & s, line);
    canvas.drawLine(
      Offset(s.width / 2, 0),
      Offset(s.width / 2, s.height),
      line,
    );
    canvas.drawCircle(Offset(s.width / 2, s.height / 2), s.height * 0.12, line);
    final boxW = s.width * 0.12;
    final top = s.height * 0.26;
    final bottom = s.height * 0.74;
    canvas.drawRect(Rect.fromLTRB(0, top, boxW, bottom), line);
    canvas.drawRect(Rect.fromLTRB(s.width - boxW, top, s.width, bottom), line);
  }

  @override
  bool shouldRepaint(_HorizontalPitchPainter old) => false;
}

/// Örnek veri (Yönetim Paneli önizlemesi): iki takım, 4-4-2 / 4-3-3.
DuoLineupData sampleDuoLineup({
  required String leagueName,
  required String leagueLogo,
  String seasonName = '',
}) {
  PosterPlayer p(String no, String name, [bool c = false]) =>
      PosterPlayer.fromFullName(name, number: no, isCaptain: c);
  LineupPosterData side({
    required String name,
    required TeamPalette palette,
    required JerseyPattern pattern,
    required String formation,
    required List<List<PosterPlayer>> lines,
    required List<PosterPlayer> subs,
    required bool home,
    required TeamPalette opponent,
  }) => LineupPosterData(
    teamName: name,
    teamLogo: '',
    opponentName: '',
    opponentLogo: '',
    isHome: home,
    leagueName: leagueName,
    leagueLogo: leagueLogo,
    week: 9,
    matchDate: '2026-12-20',
    timeText: '21:00',
    pitchName: 'Arena Halı Saha',
    palette: palette,
    formation: formation,
    lines: lines,
    subs: subs,
    tokenStyle: PitchTokenStyle.shirt,
    jerseyPattern: pattern,
    opponentPalette: opponent,
  );
  final homePalette = TeamPalette.of('#16A34A', '#FFFFFF');
  final awayPalette = TeamPalette.of('#B91C1C', '#111827');
  return DuoLineupData(
    seasonName: seasonName,
    home: side(
      name: 'Yeşil FK',
      home: true,
      palette: homePalette,
      opponent: awayPalette,
      pattern: JerseyPattern.stripes,
      formation: '4-4-2',
      lines: [
        [p('1', 'Emre Kaya')],
        [
          p('2', 'Burak Şen'),
          p('4', 'Mert Aydın'),
          p('5', 'Ozan Demir', true),
          p('3', 'Can Yıldız'),
        ],
        [
          p('7', 'Serkan Uçar'),
          p('6', 'Onur Tekin'),
          p('8', 'Kerem Ak'),
          p('11', 'Hakan Er'),
        ],
        [p('9', 'Tolga Arı'), p('10', 'Umut Koç')],
      ],
      subs: [p('12', 'Ali Çetin'), p('14', 'Murat Öz'), p('17', 'Deniz Can')],
    ),
    away: side(
      name: 'Kızıltepe SK',
      home: false,
      palette: awayPalette,
      opponent: homePalette,
      pattern: JerseyPattern.half,
      formation: '4-3-3',
      lines: [
        [p('1', 'Yusuf Gül')],
        [
          p('2', 'Barış Tan'),
          p('4', 'Cem Ateş'),
          p('5', 'Eren Bal'),
          p('3', 'Sinan Ok', true),
        ],
        [p('6', 'Volkan İnce'), p('8', 'Kaan Uz'), p('10', 'Arda Gök')],
        [p('7', 'Efe Saran'), p('9', 'Batu Kurt'), p('11', 'Taner Sel')],
      ],
      subs: [p('13', 'İlker Su'), p('16', 'Rıza Kar'), p('18', 'Okan Taş')],
    ),
  );
}
