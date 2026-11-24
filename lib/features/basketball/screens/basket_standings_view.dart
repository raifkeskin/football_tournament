import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_page.dart';
import '../services/basketball_service.dart';
import 'basket_match_screen.dart';
import 'basket_player_screen.dart';
import 'basket_rules_screen.dart';

/// Basketbol puan durumu (Turnuva Sayfası sekmesi): O-G-M, atılan / yenen,
/// averaj, puan. Puanlar ve eşitlik kuralı sezonun basketbol kurallarından.
class BasketStandingsView extends StatefulWidget {
  const BasketStandingsView({
    super.key,
    required this.seasonId,
    required this.groupId,
    this.leagueId,
  });

  final String seasonId;
  final String groupId;

  /// Verilirse ve kişi turnuvayı yönetiyorsa "Kuralları düzenle".
  final String? leagueId;

  @override
  State<BasketStandingsView> createState() => _BasketStandingsViewState();
}

class _BasketStandingsViewState extends State<BasketStandingsView> {
  late Future<(List<BasketStandingRow>, BasketRules)> _f = _load();

  Future<(List<BasketStandingRow>, BasketRules)> _load() async {
    final res = await Future.wait(<Future<dynamic>>[
      BasketballService.standings(
        seasonId: widget.seasonId,
        groupId: widget.groupId,
      ),
      BasketballService.rules(widget.seasonId),
    ]);
    return (res[0] as List<BasketStandingRow>, res[1] as BasketRules);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _f = _load());
        await _f;
      },
      child: FutureBuilder<(List<BasketStandingRow>, BasketRules)>(
        future: _f,
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) {
            return Center(
              child: snap.hasError
                  ? const Text(
                      'Puan durumu yüklenemedi.',
                      style: TextStyle(color: Colors.white54),
                    )
                  : const CircularProgressIndicator(),
            );
          }
          final (rows, rules) = data;
          const head = TextStyle(
            color: Colors.white54,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          );
          const num = TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontFeatures: [FontFeature.tabularFigures()],
          );
          Widget c(String v, {double w = 30, TextStyle s = num}) => SizedBox(
            width: w,
            child: Text(v, textAlign: TextAlign.center, style: s),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 120),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        c('#', w: 22, s: head),
                        const Expanded(child: Text('TAKIM', style: head)),
                        c('O', s: head),
                        c('G', s: head),
                        c('M', s: head),
                        c('AV', w: 40, s: head),
                        c('P', w: 30, s: head),
                      ],
                    ),
                    const Divider(color: Colors.white10),
                    for (var i = 0; i < rows.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            c(
                              '${i + 1}',
                              w: 22,
                              s: num.copyWith(color: Colors.white54),
                            ),
                            TeamCrest(team: rows[i].team, size: 22),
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
                            c('${rows[i].played}'),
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
                              s: num.copyWith(
                                fontWeight: FontWeight.w900,
                                color: kAdminAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Galibiyet ${rules.winPoints}, mağlubiyet ${rules.lossPoints} puan. '
                'Eşitlikte ${rules.tiebreak == 'h2h' ? 'önce ikili averaj, sonra genel averaj' : 'önce genel averaj, sonra ikili averaj'}.',
                style: const TextStyle(color: Colors.white38, fontSize: 11.5),
              ),
              if (AppSession.of(context).value.canManageLeague(widget.leagueId))
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final saved = await BasketRulesScreen.open(
                        context,
                        widget.seasonId,
                      );
                      if (saved == true && mounted) {
                        setState(() => _f = _load());
                      }
                    },
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Kuralları düzenle'),
                    style: TextButton.styleFrom(foregroundColor: kAdminAccent),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Basketbol liderleri (İstatistik sekmesi): sayı, ribaund, asist, üçlük.
class BasketLeadersView extends StatefulWidget {
  const BasketLeadersView({
    super.key,
    required this.seasonId,
    required this.groupId,
  });

  final String seasonId;
  final String? groupId;

  @override
  State<BasketLeadersView> createState() => _BasketLeadersViewState();
}

class _BasketLeadersViewState extends State<BasketLeadersView> {
  late Future<List<BasketLeaderRow>> _f = BasketballService.leaders(
    seasonId: widget.seasonId,
    groupId: widget.groupId,
  );

  /// Ortalama mı toplam mı.
  bool _perGame = true;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        setState(
          () => _f = BasketballService.leaders(
            seasonId: widget.seasonId,
            groupId: widget.groupId,
          ),
        );
        await _f;
      },
      child: FutureBuilder<List<BasketLeaderRow>>(
        future: _f,
        builder: (context, snap) {
          final rows = snap.data;
          if (rows == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (rows.isEmpty) {
            return ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(
                    child: Text(
                      'Henüz istatistik yok.',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 120),
            children: [
              Center(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Maç başı')),
                    ButtonSegment(value: false, label: Text('Toplam')),
                  ],
                  selected: {_perGame},
                  onSelectionChanged: (s) => setState(() => _perGame = s.first),
                  style: SegmentedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    selectedForegroundColor: Colors.white,
                    selectedBackgroundColor: kAdminAccent.withValues(
                      alpha: 0.35,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _board('SAYI KRALLIĞI', rows, (r) => r.points),
              _board('RİBAUND', rows, (r) => r.rebounds),
              _board('ASİST', rows, (r) => r.assists),
              _board('ÜÇLÜK', rows, (r) => r.threes),
            ],
          );
        },
      ),
    );
  }

  Widget _board(
    String title,
    List<BasketLeaderRow> all,
    int Function(BasketLeaderRow) v,
  ) {
    double score(BasketLeaderRow r) =>
        _perGame ? r.perGame(v(r)) : v(r).toDouble();
    final list = [...all]..sort((a, b) => score(b).compareTo(score(a)));
    final top = list.take(5).where((r) => v(r) > 0).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: kAdminAccent,
              fontWeight: FontWeight.w800,
              fontSize: 12,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < top.length; i++)
            InkWell(
              onTap: () => BasketPlayerScreen.open(context, top[i].player),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            top[i].player.fullName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${top[i].team?.name ?? ''} · ${top[i].games} maç',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _perGame
                          ? score(top[i]).toStringAsFixed(1)
                          : '${v(top[i])}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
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
}
