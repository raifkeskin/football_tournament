import 'package:flutter/material.dart';
import '../../../core/services/poster_consent.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/admin_page.dart';
import '../../share/poster_background.dart';
import '../../share/poster_design_prefs.dart';
import '../../share/poster_share.dart';
import '../../tournament/models/league_extras.dart';
import 'poll.dart';

/// Anket sonucu afişi (Instagram gönderisi 4:5 ve hikâye 9:16).
/// A Kazanan: tek kahraman, büyük fotoğraf / logo ve yüzde.
/// B Podyum: ilk üç kürsüde.
/// C Tablo: bütün seçenekler çubuklarla (fotoğraf gerektirmez).
enum PollPosterDesign { winner, podium, table }

extension PollPosterDesignX on PollPosterDesign {
  String get label => switch (this) {
    PollPosterDesign.winner => 'A · Kazanan',
    PollPosterDesign.podium => 'B · Podyum',
    PollPosterDesign.table => 'C · Tablo',
  };
}

const _navy = Color(0xFF0B1322);
const _navy2 = Color(0xFF16233D);
const _gold = Color(0xFFE2B845);
const _goldInk = Color(0xFF1A1405);
const _soft = Color(0xFFCDD6E3);
const _paper = Color(0xFFF4F6FA);
const _ink = Color(0xFF0B1322);

TextStyle _cond(
  double size, {
  Color color = Colors.white,
  double spacing = 0,
  FontWeight weight = FontWeight.w800,
  double height = 1,
}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  height: height,
  color: color,
  fontWeight: weight,
  letterSpacing: spacing,
);

/// Kapanan anketin afiş penceresini açar.
Future<void> showPollPoster(BuildContext context, NewsItem item) async {
  final d = PollData.of(item);
  if (d == null) return;
  final tally = PollTally(item.poll, d.options);
  if (tally.total == 0) return;
  // Turnuvanın Anket seçimi (açık tasarımlar, varsayılan).
  final prefs = await PosterDesignPrefs.of(
    item.tournamentId,
    PosterCategory.poll,
  );
  if (!context.mounted) return;
  final shown = prefs.apply(PollPosterDesign.values, (e) => e.name);
  final pick = ValueNotifier<PollPosterDesign>(
    prefs.initial(
      shown,
      d.type == PollType.match || d.type == PollType.other
          ? PollPosterDesign.table
          : PollPosterDesign.winner,
      (e) => e.name,
    ),
  );
  try {
    await showPosterPreview(
      context: context,
      title: 'Anket Afişi',
      fileName: 'anket_${item.id.substring(0, 8)}',
      formats: const [PosterFormat.post, PosterFormat.story],
      imageUrls: [
        d.leagueLogo,
        for (final o in d.options) ...[o.photo, o.logo, o.homeLogo, o.awayLogo],
      ].where((u) => u.isNotEmpty).toList(),
      controls: shown.length < 2
          ? null
          : _DesignControls(pick: pick, designs: shown),
      poster: ValueListenableBuilder<PollPosterDesign>(
        valueListenable: pick,
        builder: (_, v, _) => PollPoster(data: d, tally: tally, design: v),
      ),
    );
  } finally {
    pick.dispose();
  }
}

class _DesignControls extends StatelessWidget {
  const _DesignControls({required this.pick, required this.designs});

  final ValueNotifier<PollPosterDesign> pick;
  final List<PollPosterDesign> designs;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PollPosterDesign>(
      valueListenable: pick,
      builder: (_, v, _) => Row(
        children: [
          for (final d in designs) ...[
            if (d != designs.first) const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: d == v
                    ? kAdminAccent.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.04),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: d == v
                        ? kAdminAccent
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => pick.value = d,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Text(
                      d.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: d == v ? Colors.white : Colors.white70,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PollPoster extends StatelessWidget {
  const PollPoster({
    super.key,
    required this.data,
    required this.tally,
    required this.design,
  });

  final PollData data;
  final PollTally tally;
  final PollPosterDesign design;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final u = size.width / 100;
    return Material(
      type: MaterialType.transparency,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: ClipRect(
          child: switch (design) {
            PollPosterDesign.winner => _winner(u, st.isPost),
            PollPosterDesign.podium => _podium(u, st.isPost),
            PollPosterDesign.table => _table(u, st.isPost),
          },
        ),
      ),
    );
  }

  PollOption _opt(String key) => data.options.firstWhere((o) => o.key == key);

  String get _kicker => [
    if (data.leagueName.isNotEmpty) data.leagueName,
    if (data.scopeLabel.isNotEmpty) data.scopeLabel,
  ].join(' · ').trUpper;

  Widget _photoOrLogo(PollOption o, double s, {bool circle = true}) {
    Widget fallback() => Container(
      width: s,
      height: s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: o.color == null
            ? _navy2
            : TeamPalette.of(o.color, null).background,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
      ),
      child: Text(o.initials, style: _cond(s * 0.36)),
    );
    if (o.photo.isNotEmpty &&
        PosterConsent.ok(o.photo) &&
        data.type != PollType.team) {
      final img = Image.network(
        o.photo,
        width: s,
        height: s,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => fallback(),
      );
      return circle ? ClipOval(child: img) : img;
    }
    if (data.type == PollType.match) {
      return SizedBox(
        width: s,
        height: s,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PosterLogo(url: o.homeLogo, name: '', size: s * 0.46),
            SizedBox(width: s * 0.04),
            PosterLogo(url: o.awayLogo, name: '', size: s * 0.46),
          ],
        ),
      );
    }
    if (o.logo.isNotEmpty) {
      return PosterLogo(url: o.logo, name: o.label, size: s, shadow: true);
    }
    return fallback();
  }

  // ---- A · Kazanan ---------------------------------------------------------

  Widget _winner(double u, bool post) {
    final key = tally.leader!;
    final o = _opt(key);
    final pct = tally.percents[key] ?? 0;
    final hasPhoto =
        o.photo.isNotEmpty &&
        PosterConsent.ok(o.photo) &&
        data.type != PollType.team;
    final heroH = post ? 70 * u : 100 * u;
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: _navy)),
        // Kahraman: oyuncunun fotoğrafı tam genişlik; yoksa büyük logo.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: heroH + 18 * u,
          child: hasPhoto
              ? Image.network(
                  o.photo,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, _, _) => const SizedBox(),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.2),
                      radius: 0.9,
                      colors: [
                        o.color == null
                            ? _navy2
                            : TeamPalette.of(o.color, null).background,
                        _navy,
                      ],
                    ),
                  ),
                  child: Center(child: _photoOrLogo(o, 46 * u)),
                ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: heroH * 0.45,
          height: heroH * 0.55 + 18 * u + 1,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x000B1322), _navy],
              ),
            ),
          ),
        ),
        Positioned(
          top: 5 * u,
          left: 6 * u,
          right: 6 * u,
          child: Row(
            children: [
              if (data.leagueLogo.isNotEmpty) ...[
                PosterLogo(url: data.leagueLogo, name: '', size: 9 * u),
                SizedBox(width: 2.4 * u),
              ],
              Expanded(
                child: Text(
                  _kicker,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _cond(3.4 * u, color: _gold, spacing: 0.5 * u),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 6 * u,
          right: 6 * u,
          bottom: post ? 12 * u : 16 * u,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.fromLTRB(2.4 * u, 1 * u, 2.4 * u, 0.8 * u),
                color: _gold,
                child: Text(
                  '${data.awardTitle} · taraftar seçimi'.trUpper,
                  style: _cond(3.3 * u, color: _goldInk, spacing: 0.4 * u),
                ),
              ),
              SizedBox(height: 2.4 * u),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _plainName(o).trUpper,
                          maxLines: 2,
                          style: _cond(11 * u, height: 0.92),
                        ),
                        if (_subOf(o).isNotEmpty) ...[
                          SizedBox(height: 1.6 * u),
                          Text(
                            _subOf(o).trUpper,
                            maxLines: 2,
                            style: _cond(
                              3.4 * u,
                              color: _soft,
                              spacing: 0.3 * u,
                              weight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 3 * u),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('%$pct', style: _cond(15 * u, color: _gold)),
                      Text(
                        '${tally.total} OY',
                        style: _cond(3.2 * u, color: _soft, spacing: 0.4 * u),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: post ? 3.5 * u : 6 * u,
          child: const PosterAppMark(),
        ),
      ],
    );
  }

  /// Gol seçeneğinde ad "Ad Soyad · 34'" kaydedilir; afişte ad ve dakika
  /// ayrı satırlarda.
  String _plainName(PollOption o) {
    if (data.type != PollType.goal) return o.label;
    final i = o.label.lastIndexOf(' · ');
    return i > 0 ? o.label.substring(0, i) : o.label;
  }

  String _subOf(PollOption o) {
    if (data.type != PollType.goal) return o.sub;
    final i = o.label.lastIndexOf(' · ');
    final minute = i > 0 ? o.label.substring(i + 3) : '';
    return [minute, o.sub].where((e) => e.isNotEmpty).join(' · ');
  }

  // ---- B · Podyum ----------------------------------------------------------

  Widget _podium(double u, bool post) {
    final rank = tally.ranking.take(3).toList();
    final pct = tally.percents;
    // Ortada birinci, solda ikinci, sağda üçüncü.
    final order = [
      if (rank.length > 1) rank[1],
      rank[0],
      if (rank.length > 2) rank[2],
    ];
    final maxBar = post ? 30 * u : 46 * u;
    final top = pct[rank[0]] == 0 ? 1 : pct[rank[0]]!;
    Widget column(String key) {
      final o = _opt(key);
      final p = pct[key] ?? 0;
      final first = key == rank[0];
      final place = rank.indexOf(key) + 1;
      final face = first ? 24 * u : 18 * u;
      return Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Container(
              padding: EdgeInsets.all(0.7 * u),
              decoration: BoxDecoration(
                shape: data.type == PollType.team || data.type == PollType.match
                    ? BoxShape.rectangle
                    : BoxShape.circle,
                border:
                    data.type == PollType.team || data.type == PollType.match
                    ? null
                    : Border.all(color: _gold, width: 0.6 * u),
              ),
              child: _photoOrLogo(o, face),
            ),
            SizedBox(height: 1.8 * u),
            SizedBox(
              height: 9 * u,
              child: Text(
                _plainName(o).trUpper,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: _cond(first ? 4.2 * u : 3.6 * u, height: 1.02),
              ),
            ),
            SizedBox(height: 1.4 * u),
            Container(
              height: (maxBar * (0.35 + 0.65 * p / top)).clamp(10 * u, maxBar),
              width: double.infinity,
              margin: EdgeInsets.symmetric(horizontal: 1.2 * u),
              decoration: BoxDecoration(
                color: first ? _gold : _gold.withValues(alpha: 0.72),
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(1.6 * u),
                ),
              ),
              padding: EdgeInsets.only(top: 2 * u),
              child: Column(
                children: [
                  Text('%$p', style: _cond(7 * u, color: _goldInk)),
                  Text(
                    '$place.',
                    style: _cond(3.4 * u, color: _goldInk, spacing: 0.3 * u),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A2A48), _navy],
          stops: [0, 0.7],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(5 * u, post ? 6 * u : 12 * u, 5 * u, 0),
        child: Column(
          children: [
            if (data.leagueLogo.isNotEmpty) ...[
              PosterLogo(url: data.leagueLogo, name: '', size: 11 * u),
              SizedBox(height: 2 * u),
            ],
            Text(
              _kicker,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: _cond(3.3 * u, color: _gold, spacing: 0.5 * u),
            ),
            SizedBox(height: 1.6 * u),
            Text(
              data.type == PollType.other
                  ? data.question.trUpper
                  : data.awardTitle.trUpper,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: _cond(8.5 * u, height: 0.98),
            ),
            SizedBox(height: 1 * u),
            Text(
              'TARAFTAR SEÇTİ',
              style: _cond(3.2 * u, color: _soft, spacing: 0.6 * u),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [for (final k in order) column(k)],
              ),
            ),
            Container(height: 0.4 * u, color: _gold.withValues(alpha: 0.6)),
            SizedBox(height: 2.4 * u),
            Text(
              '${tally.total} OY',
              style: _cond(3.4 * u, color: _soft, spacing: 0.6 * u),
            ),
            SizedBox(height: 1.6 * u),
            const PosterAppMark(),
            SizedBox(height: post ? 3.5 * u : 6 * u),
          ],
        ),
      ),
    );
  }

  // ---- C · Tablo -----------------------------------------------------------

  Widget _table(double u, bool post) {
    final pct = tally.percents;
    final rank = tally.ranking;
    final rowH = post ? 9.5 * u : 13 * u;
    return ColoredBox(
      color: _paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(7 * u, post ? 7 * u : 14 * u, 7 * u, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (data.leagueLogo.isNotEmpty) ...[
                  PosterLogo(url: data.leagueLogo, name: '', size: 9 * u),
                  SizedBox(width: 2.4 * u),
                ],
                Expanded(
                  child: Text(
                    'ANKET SONUCU · $_kicker',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _cond(
                      3.3 * u,
                      color: const Color(0xFF8A6A10),
                      spacing: 0.4 * u,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 3 * u),
            Text(
              data.question.trUpper,
              maxLines: post ? 2 : 3,
              style: _cond(9 * u, color: _ink, height: 0.98),
            ),
            SizedBox(height: post ? 4 * u : 7 * u),
            for (final k in rank) ...[
              _bar(u, rowH, _opt(k), pct[k] ?? 0, k == rank.first),
              SizedBox(height: 2 * u),
            ],
            const Spacer(),
            Row(
              children: [
                Text(
                  '${tally.total} OY',
                  style: _cond(
                    3.6 * u,
                    color: const Color(0xFF5A6577),
                    spacing: 0.5 * u,
                  ),
                ),
                const Spacer(),
                Text(
                  'LİG MASASI',
                  style: _cond(
                    3.6 * u,
                    color: const Color(0xFF5A6577),
                    spacing: 0.6 * u,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
              ],
            ),
            SizedBox(height: post ? 5 * u : 9 * u),
          ],
        ),
      ),
    );
  }

  Widget _bar(double u, double h, PollOption o, int p, bool win) {
    return SizedBox(
      height: h,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(1.6 * u),
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFFE2E7EF))),
            Positioned.fill(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: (p / 100).clamp(0.0, 1.0),
                child: ColoredBox(
                  color: win ? _gold : _gold.withValues(alpha: 0.45),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 2.6 * u),
              child: Row(
                children: [
                  if (data.type != PollType.other) ...[
                    _photoOrLogo(o, h * 0.68),
                    SizedBox(width: 2.2 * u),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _cond(4.4 * u, color: _ink),
                        ),
                        if (o.sub.isNotEmpty)
                          Text(
                            o.sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _cond(
                              2.9 * u,
                              color: const Color(0xFF3B4658),
                              weight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text('%$p', style: _cond(6 * u, color: _ink)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
