import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/services/app_style.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/models/league_extras.dart';

/// Röportaj haberinin görseli (fotoğraf yerine):
/// - 1–2 kişi konuştuysa ve hepsinin dekupesi varsa dekupeler + mikrofon,
/// - yalnız bir takımdan konuşulduysa o takımın logosu + mikrofon,
/// - iki takımdan konuşulduysa iki logo + ortada mikrofon.
/// Mikrofon turnuvanın 2. renginde. Veri `auto_data` (home/away + videolar).
class InterviewNewsVisual extends StatelessWidget {
  const InterviewNewsVisual({
    super.key,
    required this.item,
    this.compact = false,
  });

  final NewsItem item;

  /// Listedeki küçük kapak.
  final bool compact;

  static bool handles(NewsItem n) =>
      n.autoKind == 'interviews' && n.autoData != null;

  @override
  Widget build(BuildContext context) {
    final d = item.autoData!;
    final home = _Team(
      '${d['home_id'] ?? ''}',
      '${d['home_logo'] ?? ''}'.trim(),
      TeamPalette.of(
        d['home_color']?.toString(),
        d['home_color2']?.toString(),
      ).background,
    );
    final away = _Team(
      '${d['away_id'] ?? ''}',
      '${d['away_logo'] ?? ''}'.trim(),
      TeamPalette.of(
        d['away_color']?.toString(),
        d['away_color2']?.toString(),
      ).background,
    );

    // Konuşan kişiler (tekrarsız) ve takımları.
    final people = <_Person>[];
    final teamIds = <String>{};
    for (final v in (d['videos'] as List? ?? const [])) {
      if (v is! Map) continue;
      final vt = v['team_id']?.toString();
      if (vt != null && vt.isNotEmpty) teamIds.add(vt);
      for (final p in (v['players'] as List? ?? const [])) {
        if (p is! Map) continue;
        final id = '${p['id'] ?? ''}';
        final team = p['team_id']?.toString();
        if (team != null && team.isNotEmpty) teamIds.add(team);
        if (id.isEmpty || people.any((x) => x.id == id)) continue;
        people.add(
          _Person(id, '${p['cutout'] ?? ''}'.trim(), team ?? vt ?? ''),
        );
      }
    }
    _Team teamOf(String id) => id == away.id ? away : home;
    final teams = [
      for (final t in [home, away])
        if (teamIds.contains(t.id)) t,
    ];
    final shownTeams = teams.isEmpty ? [home, away] : teams;

    return ValueListenableBuilder<TournamentTheme?>(
      valueListenable: ActiveTournament.theme,
      builder: (context, theme, _) {
        final micBg = theme?.secondary ?? AppAccent.color.value;
        final micInk = micBg.computeLuminance() > 0.45
            ? const Color(0xFF0B1220)
            : Colors.white;
        Widget mic(double s) => Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            color: micBg,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: micBg.withValues(alpha: 0.25),
                spreadRadius: s * 0.1,
              ),
            ],
          ),
          child: Icon(Icons.mic_rounded, size: s * 0.58, color: micInk),
        );

        final cutouts =
            people.isNotEmpty &&
            people.length <= 2 &&
            people.every((p) => p.cutout.isNotEmpty);
        final bg = _background(
          cutouts ? [for (final p in people) teamOf(p.team)] : shownTeams,
        );

        return LayoutBuilder(
          builder: (context, c) {
            final h = c.maxHeight.isFinite ? c.maxHeight : 200.0;
            final w = c.maxWidth.isFinite ? c.maxWidth : 320.0;
            if (cutouts) {
              return _cutoutLayout(people, teamOf, mic, bg, w, h);
            }
            return DecoratedBox(
              decoration: bg,
              child: Align(
                alignment: compact
                    ? Alignment.center
                    : const Alignment(0, -0.35),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: _logoRow(shownTeams, mic),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  BoxDecoration _background(List<_Team> ts) {
    final dark = AppStyle.c(0xFF0B1220);
    if (ts.length >= 2 && ts.first.id != ts.last.id) {
      return BoxDecoration(
        gradient: LinearGradient(
          colors: [ts.first.band, dark, ts.last.band],
          stops: const [0, 0.5, 1],
        ),
      );
    }
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [ts.first.band, dark],
      ),
    );
  }

  Widget _crest(_Team t, double s) => SizedBox(
    width: s,
    height: s,
    child: t.logo.isEmpty
        ? Icon(Icons.shield_rounded, size: s * 0.8, color: Colors.white38)
        : WebSafeImage(url: t.logo, width: s, height: s, fit: BoxFit.contain),
  );

  Widget _logoRow(List<_Team> ts, Widget Function(double) mic) {
    final single = ts.length == 1;
    final crest = compact ? (single ? 46.0 : 34.0) : (single ? 84.0 : 64.0);
    final m = compact ? 26.0 : (single ? 60.0 : 52.0);
    final gap = compact ? 6.0 : 18.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _crest(ts.first, crest),
        SizedBox(width: gap),
        mic(m),
        if (!single) ...[SizedBox(width: gap), _crest(ts.last, crest)],
      ],
    );
  }

  Widget _cutoutLayout(
    List<_Person> people,
    _Team Function(String) teamOf,
    Widget Function(double) mic,
    BoxDecoration bg,
    double w,
    double h,
  ) {
    Widget cut(_Person p, Alignment a) => Align(
      alignment: a,
      child: WebSafeImage(
        url: p.cutout,
        height: h * (compact ? 0.92 : 0.9),
        fit: BoxFit.contain,
      ),
    );
    final micSize = compact ? 24.0 : 46.0;
    final crestSize = compact ? 0.0 : 34.0;
    if (people.length == 1) {
      final p = people.first;
      return DecoratedBox(
        decoration: bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            cut(p, compact ? Alignment.bottomCenter : const Alignment(0.75, 1)),
            Positioned(
              left: compact ? 6 : 14,
              top: compact ? 6 : 14,
              child: Row(
                children: [
                  if (!compact) ...[
                    _crest(teamOf(p.team), crestSize),
                    const SizedBox(width: 8),
                  ],
                  mic(micSize),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final a = people.first, b = people.last;
    final ta = teamOf(a.team), tb = teamOf(b.team);
    return DecoratedBox(
      decoration: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          cut(a, const Alignment(-0.85, 1)),
          cut(b, const Alignment(0.85, 1)),
          Align(
            alignment: Alignment(0, compact ? -0.55 : -0.5),
            child: compact
                ? mic(micSize)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _crest(ta, crestSize * 0.8),
                      const SizedBox(width: 6),
                      mic(micSize),
                      if (ta.id != tb.id) ...[
                        const SizedBox(width: 6),
                        _crest(tb, crestSize * 0.8),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Team {
  _Team(this.id, this.logo, this.band);
  final String id;
  final String logo;
  final Color band;
}

class _Person {
  _Person(this.id, this.cutout, this.team);
  final String id;
  final String cutout;
  final String team;
}
