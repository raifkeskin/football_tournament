import 'package:football_tournament/features/auth/signup_gate.dart';
import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_page.dart';
import '../services/basketball_service.dart';
import 'basket_match_screen.dart';
import 'basket_player_screen.dart';
import 'basket_rules_screen.dart';
import '../../team/screens/team_squad_screen.dart';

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
          final focus = AppSession.of(
            context,
          ).value.managedTeams.map((t) => t.teamId).toSet();
          return ListView(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 120),
            children: [
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      color: Colors.white.withValues(alpha: 0.04),
                      padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
                      child: const _HeaderRow(),
                    ),
                    for (var i = 0; i < rows.length; i++)
                      _StandingRow(
                        rank: i + 1,
                        row: rows[i],
                        leader: i == 0 && rows[i].played > 0,
                        highlight: focus.contains(rows[i].team.id),
                        odd: i.isOdd,
                        onTap: widget.leagueId == null
                            ? null
                            : () async {
                                // Misafir takım sayfasına gidemez.
                                if (await signupGate(
                                      context,
                                      kind: GateKind.team,
                                    ) ||
                                    !context.mounted) {
                                  return;
                                }
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    settings: const RouteSettings(
                                      name: 'TeamSquadScreen',
                                    ),
                                    builder: (_) => TeamSquadScreen(
                                      teamId: rows[i].team.id,
                                      tournamentId: widget.leagueId!,
                                      teamName: rows[i].team.name,
                                      teamLogoUrl: rows[i].team.logoUrl,
                                    ),
                                  ),
                                );
                              },
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Dot(color: kAdminAccent, label: 'Galibiyet'),
                          const _Dot(
                            color: Color(0xFFF87171),
                            label: 'Mağlubiyet',
                          ),
                          Text(
                            'O: Oynanan  G: Galibiyet  M: Mağlubiyet  '
                            'AS: Atılan sayı  YS: Yenilen sayı  AV: Averaj',
                            style: TextStyle(
                              color: const Color(
                                0xFF94A3B8,
                              ).withValues(alpha: 0.8),
                              fontSize: 10,
                            ),
                          ),
                          Text(
                            'Galibiyet ${rules.winPoints}, mağlubiyet '
                            '${rules.lossPoints} puan. Eşitlikte '
                            '${rules.tiebreak == 'h2h' ? 'önce ikili, sonra genel averaj' : 'önce genel, sonra ikili averaj'}.',
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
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

// Sütun genişlikleri (başlık ve satır ortak).
const _wRank = 26.0;
const _wStat = 24.0;
const _wBig = 32.0;
const _wPts = 30.0;

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    const st = TextStyle(
      color: Color(0xFF94A3B8),
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.3,
    );
    Widget c(String t, double w) => SizedBox(
      width: w,
      child: Text(t, textAlign: TextAlign.center, style: st),
    );
    return Row(
      children: [
        c('#', _wRank),
        const SizedBox(width: 6),
        const Expanded(child: Text('TAKIM', style: st)),
        c('O', _wStat),
        c('G', _wStat),
        c('M', _wStat),
        c('AS', _wBig),
        c('YS', _wBig),
        c('AV', _wBig),
        c('P', _wPts),
      ],
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.rank,
    required this.row,
    required this.leader,
    required this.highlight,
    required this.odd,
    this.onTap,
  });

  final int rank;
  final BasketStandingRow row;
  final bool leader;
  final bool highlight;
  final bool odd;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const num = TextStyle(
      color: Colors.white,
      fontSize: 13.5,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget c(String t, double w, {TextStyle style = num}) => SizedBox(
      width: w,
      child: Text(t, textAlign: TextAlign.center, style: style),
    );
    final form = row.form.length > 5
        ? row.form.sublist(row.form.length - 5)
        : row.form;
    return Material(
      color: highlight
          ? kAdminAccent.withValues(alpha: 0.14)
          : odd
          ? Colors.white.withValues(alpha: 0.025)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: leader ? kAdminAccent : Colors.transparent,
                width: 3,
              ),
              top: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(3, 9, 10, 9),
          child: Row(
            children: [
              SizedBox(
                width: _wRank,
                child: Center(
                  child: leader
                      ? Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: kAdminAccent,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '$rank',
                            style: TextStyle(
                              color: kAdminOnAccent,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                            ),
                          ),
                        )
                      : Text(
                          '$rank',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 6),
              TeamCrest(team: row.team, size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.team.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    if (form.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          for (final w in form)
                            Container(
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.only(right: 3),
                              decoration: BoxDecoration(
                                color: w
                                    ? kAdminAccent
                                    : const Color(0xFFF87171),
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              c('${row.played}', _wStat),
              c('${row.won}', _wStat),
              c('${row.lost}', _wStat),
              c(
                '${row.pointsFor}',
                _wBig,
                style: num.copyWith(fontSize: 12, color: Colors.white70),
              ),
              c(
                '${row.pointsAgainst}',
                _wBig,
                style: num.copyWith(fontSize: 12, color: Colors.white70),
              ),
              c(
                row.diff > 0 ? '+${row.diff}' : '${row.diff}',
                _wBig,
                style: num.copyWith(
                  fontSize: 12.5,
                  color: row.diff > 0
                      ? kAdminAccent
                      : row.diff < 0
                      ? const Color(0xFFF87171)
                      : Colors.white70,
                ),
              ),
              c(
                '${row.points}',
                _wPts,
                style: num.copyWith(fontWeight: FontWeight.w900, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5),
      ),
    ],
  );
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
