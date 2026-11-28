import 'package:flutter/material.dart';

import '../../../core/widgets/admin_page.dart';
import '../screens/basket_match_screen.dart';
import '../services/basketball_service.dart';

/// Maç İstatistik sekmesi: iki takım karşılıklı (isabet/deneme ve yüzde,
/// ribaund hücum-savunma, asist, top kaybı, top çalma, blok, faul); altında
/// oran çubuğu, büyük değer renkli kutuda.
class BasketTeamStats extends StatelessWidget {
  const BasketTeamStats({super.key, required this.data, this.top});

  final BasketMatchData data;

  /// En üstte gösterilecek alan (maç detayında çeyrek tablosu).
  final Widget? top;

  static const _away = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    final d = data;
    final h = d.match.homeTeamId;
    final a = d.match.awayTeamId;
    String pct(int m, int t) => t == 0 ? '' : '(%${(m * 100 / t).round()})';

    final rules = d.rules;
    Widget shot(String label, int kind) {
      final (hm, ht) = d.shooting(kind, teamId: h);
      final (am, at) = d.shooting(kind, teamId: a);
      // Kaçan atış tutulmuyorsa yalnız isabet (yüzde yok).
      final miss = rules.trackMisses;
      return _StatRow(
        label: label,
        left: miss ? '$hm/$ht' : '$hm',
        leftSub: miss ? pct(hm, ht) : '',
        right: miss ? '$am/$at' : '$am',
        rightSub: miss ? pct(am, at) : '',
        lv: hm,
        rv: am,
      );
    }

    Widget plain(String label, Set<String> types) {
      final l = d.teamCountOf(h, types);
      final r = d.teamCountOf(a, types);
      return _StatRow(label: label, left: '$l', right: '$r', lv: l, rv: r);
    }

    final hOr = d.teamCountOf(h, {BasketEventType.oreb});
    final hDr = d.teamCountOf(h, {BasketEventType.dreb});
    final aOr = d.teamCountOf(a, {BasketEventType.oreb});
    final aDr = d.teamCountOf(a, {BasketEventType.dreb});
    final hReb = d.teamCountOf(h, BasketEventType.rebounds);
    final aReb = d.teamCountOf(a, BasketEventType.rebounds);
    final split = rules.reboundSplit && hOr + hDr + aOr + aDr > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        ?top,
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: Colors.white.withValues(alpha: 0.04),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        d.home?.shortName ?? d.home?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: kAdminAccent,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Text(
                      'Genel',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        d.away?.shortName ?? d.away?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: _away,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              shot('2 Sayı', 2),
              shot('3 Sayı', 3),
              shot('Serbest Atış', 1),
              if (rules.trackRebounds)
                _StatRow(
                  label: split ? 'Ribaund (H-S)' : 'Ribaund',
                  left: '$hReb',
                  leftSub: split ? '($hOr-$hDr)' : '',
                  right: '$aReb',
                  rightSub: split ? '($aOr-$aDr)' : '',
                  lv: hReb,
                  rv: aReb,
                ),
              if (rules.trackAssists) plain('Asist', {BasketEventType.assist}),
              if (rules.trackTurnovers)
                plain('Top Kaybı', {BasketEventType.turnover}),
              if (rules.trackSteals)
                plain('Top Çalma', {BasketEventType.steal}),
              if (rules.trackBlocks) plain('Blok', {BasketEventType.block}),
              plain('Faul', {BasketEventType.foul}),
              plain('Mola', {BasketEventType.timeout}),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.left,
    required this.right,
    required this.lv,
    required this.rv,
    this.leftSub = '',
    this.rightSub = '',
  });

  final String label;
  final String left;
  final String right;
  final String leftSub;
  final String rightSub;
  final int lv;
  final int rv;

  @override
  Widget build(BuildContext context) {
    const num = TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    const sub = TextStyle(
      color: Colors.white70,
      fontSize: 13.5,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget value(String t, Color c, bool win) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: win ? c : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        t,
        style: num.copyWith(
          color: win && c.computeLuminance() > 0.6 ? Colors.black : null,
        ),
      ),
    );
    final total = lv + rv;
    final lFlex = total == 0 ? 1 : lv;
    final rFlex = total == 0 ? 1 : rv;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        children: [
          Row(
            children: [
              value(left, kAdminAccent, lv > rv),
              if (leftSub.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(leftSub, style: sub),
              ],
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
              if (rightSub.isNotEmpty) ...[
                Text(rightSub, style: sub),
                const SizedBox(width: 8),
              ],
              value(right, BasketTeamStats._away, rv > lv),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 9,
              child: Row(
                children: [
                  if (lv > 0 || total == 0)
                    Expanded(
                      flex: lFlex,
                      child: Container(
                        color: kAdminAccent.withValues(
                          alpha: total == 0 ? 0.25 : 1,
                        ),
                      ),
                    ),
                  if (rv > 0 || total == 0)
                    Expanded(
                      flex: rFlex,
                      child: Container(
                        color: BasketTeamStats._away.withValues(
                          alpha: total == 0 ? 0.25 : 1,
                        ),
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
