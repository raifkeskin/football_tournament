import 'package:flutter/material.dart';

import '../screens/basket_player_screen.dart';
import '../services/basketball_service.dart';
import '../../../core/services/app_style.dart';

/// Takım sayfası İstatistik sekmesi (basketbol sezonu): üstte takım toplamı
/// (Sayı · Ribaund · Asist · Faul), altta oyuncu tablosu (M · SAY · RİB ·
/// AST · F). Sezonda tutulmayan istatistik gizlenir; kadrodaki istatistiği
/// olmayan oyuncu 0 ile listelenir. Satıra dokununca basketbolcu kartı.
class BasketTeamSeasonStats extends StatefulWidget {
  const BasketTeamSeasonStats({
    super.key,
    required this.seasonId,
    required this.teamId,
  });

  final String seasonId;
  final String teamId;

  @override
  State<BasketTeamSeasonStats> createState() => _BasketTeamSeasonStatsState();
}

class _BasketTeamSeasonStatsState extends State<BasketTeamSeasonStats> {
  static const _muted = Color(0xFF94A3B8);
  static Color get _card => AppStyle.c(0xFF1E293B);

  late Future<(List<BasketPlayer>, List<BasketLeaderRow>, BasketRules)> _fut =
      _load();

  @override
  void didUpdateWidget(covariant BasketTeamSeasonStats old) {
    super.didUpdateWidget(old);
    if (old.seasonId != widget.seasonId || old.teamId != widget.teamId) {
      _fut = _load();
    }
  }

  Future<(List<BasketPlayer>, List<BasketLeaderRow>, BasketRules)>
  _load() async {
    final r = await Future.wait(<Future<dynamic>>[
      BasketballService.roster(widget.seasonId, [widget.teamId]),
      BasketballService.leaders(seasonId: widget.seasonId),
      BasketballService.rules(widget.seasonId),
    ]);
    return (
      (r[0] as List<BasketPlayer>)
          .where((p) => p.teamId == widget.teamId)
          .toList(),
      (r[1] as List<BasketLeaderRow>)
          .where((x) => x.team?.id == widget.teamId)
          .toList(),
      r[2] as BasketRules,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _fut,
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) {
          return Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: snap.hasError
                  ? const Text(
                      'İstatistik alınamadı.',
                      style: TextStyle(color: _muted),
                    )
                  : const CircularProgressIndicator(),
            ),
          );
        }
        final (players, stats, rules) = data;
        final byId = {for (final s in stats) s.player.id: s};
        final rows = [...players]
          ..sort((a, b) {
            final x = byId[a.id], y = byId[b.id];
            final p = (y?.points ?? 0).compareTo(x?.points ?? 0);
            if (p != 0) return p;
            return (y?.games ?? 0).compareTo(x?.games ?? 0);
          });
        int sum(int Function(BasketLeaderRow) f) =>
            stats.fold(0, (a, s) => a + f(s));

        // Sütunlar: (başlık, değer); tutulmayan istatistik yok.
        final cols = <(String, int Function(BasketLeaderRow?))>[
          ('M', (s) => s?.games ?? 0),
          ('SAY', (s) => s?.points ?? 0),
          if (rules.trackRebounds) ('RİB', (s) => s?.rebounds ?? 0),
          if (rules.trackAssists) ('AST', (s) => s?.assists ?? 0),
          ('F', (s) => s?.fouls ?? 0),
        ];

        const head = TextStyle(
          color: _muted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        );
        Widget cell(String v, TextStyle style) => SizedBox(
          width: 36,
          child: Text(v, textAlign: TextAlign.center, style: style),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 14),
            Row(
              children: [
                _total('${sum((s) => s.points)}', 'Sayı', Colors.orange),
                if (rules.trackRebounds) ...[
                  const SizedBox(width: 8),
                  _total(
                    '${sum((s) => s.rebounds)}',
                    'Ribaund',
                    const Color(0xFF60A5FA),
                  ),
                ],
                if (rules.trackAssists) ...[
                  const SizedBox(width: 8),
                  _total(
                    '${sum((s) => s.assists)}',
                    'Asist',
                    const Color(0xFFA78BFA),
                  ),
                ],
                const SizedBox(width: 8),
                _total(
                  '${sum((s) => s.fouls)}',
                  'Faul',
                  const Color(0xFFF87171),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: _card,
                borderRadius: AppStyle.r(16),
              ),
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('Oyuncu', style: head)),
                      for (final c in cols) cell(c.$1, head),
                    ],
                  ),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'Kadroda oyuncu yok.',
                        style: TextStyle(color: _muted),
                      ),
                    ),
                  for (final p in rows)
                    InkWell(
                      onTap: () => BasketPlayerScreen.open(context, p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            for (final c in cols)
                              () {
                                final v = c.$2(byId[p.id]);
                                return cell(
                                  '$v',
                                  TextStyle(
                                    color: v == 0
                                        ? Colors.white38
                                        : Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                );
                              }(),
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

  Widget _total(String value, String label, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
        ],
      ),
    ),
  );
}
