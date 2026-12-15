import 'package:flutter/material.dart';

import '../../../core/widgets/admin_page.dart';
import '../screens/basket_match_screen.dart';
import '../screens/basket_player_screen.dart';
import '../services/basketball_service.dart';
import '../../../core/services/app_style.dart';

/// Ana sayfa (basketbol turnuvası): kısa puan durumu (ilk 5 takım).
class BasketHomeStandings extends StatefulWidget {
  const BasketHomeStandings({
    super.key,
    required this.seasonId,
    required this.groupId,
    this.focusTeams = const {},
  });

  final String seasonId;
  final String groupId;

  /// Kişinin takımları (satır vurgulanır).
  final Set<String?> focusTeams;

  @override
  State<BasketHomeStandings> createState() => _BasketHomeStandingsState();
}

class _BasketHomeStandingsState extends State<BasketHomeStandings> {
  late final Future<List<BasketStandingRow>> _f = BasketballService.standings(
    seasonId: widget.seasonId,
    groupId: widget.groupId,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<BasketStandingRow>>(
      future: _f,
      builder: (context, snap) {
        final rows = snap.data;
        if (rows == null || rows.isEmpty) {
          return const SizedBox(height: 12);
        }
        const head = TextStyle(
          color: Colors.white54,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        );
        Widget c(String v, {TextStyle? s, double w = 30}) => SizedBox(
          width: w,
          child: Text(
            v,
            textAlign: TextAlign.center,
            style:
                s ??
                const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
          ),
        );
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          decoration: BoxDecoration(
            color: AppStyle.c(0xFF1E293B),
            borderRadius: AppStyle.r(16),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  c('#', w: 22, s: head),
                  const Expanded(child: Text('TAKIM', style: head)),
                  c('G', s: head),
                  c('M', s: head),
                  c('AV', w: 40, s: head),
                  c('P', s: head),
                ],
              ),
              for (var i = 0; i < rows.length && i < 5; i++)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: widget.focusTeams.contains(rows[i].team.id)
                        ? kAdminAccent.withValues(alpha: 0.15)
                        : null,
                    borderRadius: AppStyle.r(8),
                  ),
                  child: Row(
                    children: [
                      c(
                        '${i + 1}',
                        w: 22,
                        s: const TextStyle(color: Colors.white54),
                      ),
                      TeamCrest(team: rows[i].team, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rows[i].team.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      c('${rows[i].won}'),
                      c('${rows[i].lost}'),
                      c(
                        rows[i].diff > 0
                            ? '+${rows[i].diff}'
                            : '${rows[i].diff}',
                        w: 40,
                      ),
                      c(
                        '${rows[i].points}',
                        s: TextStyle(
                          color: kAdminAccent,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Ana sayfa (basketbol turnuvası): sayı krallığı ilk 3 (maç başı).
class BasketHomeLeaders extends StatefulWidget {
  const BasketHomeLeaders({
    super.key,
    required this.seasonId,
    this.groupId,
    this.header,
  });

  final String seasonId;
  final String? groupId;

  /// Liste boş değilse üstüne konan başlık.
  final Widget? header;

  @override
  State<BasketHomeLeaders> createState() => _BasketHomeLeadersState();
}

class _BasketHomeLeadersState extends State<BasketHomeLeaders> {
  late final Future<List<BasketLeaderRow>> _f = BasketballService.leaders(
    seasonId: widget.seasonId,
    groupId: widget.groupId,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<BasketLeaderRow>>(
      future: _f,
      builder: (context, snap) {
        final all = snap.data ?? const <BasketLeaderRow>[];
        final top = [...all.where((r) => r.points > 0)]
          ..sort((a, b) => b.perGame(b.points).compareTo(a.perGame(a.points)));
        if (top.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?widget.header,
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppStyle.c(0xFF1E293B),
                borderRadius: AppStyle.r(16),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < top.length && i < 3; i++)
                    InkWell(
                      onTap: () =>
                          BasketPlayerScreen.open(context, top[i].player),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 22,
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                  color: i == 0 ? kAdminAccent : Colors.white54,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            TeamCrest(team: top[i].team, size: 22),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                top[i].player.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              top[i].perGame(top[i].points).toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            const Text(
                              ' SAY/M',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
