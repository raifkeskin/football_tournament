import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/widgets/team_crest.dart';
import 'kura_globe.dart';
import 'kura_models.dart';

const kuraCard = Color(0xFF131C2E);
const kuraCard2 = Color(0xFF1A2438);
const kuraLine = Color(0x1AFFFFFF);
const kuraInk = Color(0xFFF8FAFC);
const kuraMuted = Color(0xFF94A3B8);
const kuraGold = Color(0xFFFBBF24);
const kuraLive = Color(0xFFEF4444);

/// Kuranın ağacı: turlar sütun, kartlar sunucunun satır düzeninde (y).
/// Belli takım armasıyla; rakibi iki takımdan biri olan taraf "A / B";
/// ikiden fazla aday varsa düz yazı ("Ç1 galibi").
class KuraTree extends StatelessWidget {
  const KuraTree({
    super.key,
    required this.state,
    required this.boxKeys,
    required this.slotKeys,
    this.currentTie,
    this.currentStage,
    this.flash,
    this.hidden = const {},
    this.scroll,
  });

  final KuraState state;
  final Map<String, GlobalKey> boxKeys;
  final Map<String, GlobalKey> slotKeys;
  final String? currentTie;
  final int? currentStage;

  /// Az önce dolan taraf ("M1:h"): kısa parlama.
  final String? flash;

  /// Uçuş sürerken boş görünecek taraflar.
  final Set<String> hidden;
  final ScrollController? scroll;

  static const rowUnit = 42.0;
  static const headH = 24.0;
  static const boxHead = 20.0;
  static const rowH = 28.0;
  static const gap = 22.0;
  static const minCol = 150.0;

  static const double boxH = boxHead + rowH * 2 + 2;

  @override
  Widget build(BuildContext context) {
    final cfg = state.config;
    final cols = math.max(1, cfg.stages);
    return LayoutBuilder(
      builder: (context, k) {
        final avail = k.maxWidth - 24;
        final colW = math.max(minCol, (avail - gap * (cols - 1)) / cols);
        final width = colW * cols + gap * (cols - 1);
        final height = headH + cfg.rows * 2 * rowUnit;
        double left(KuraTie t) => (t.stage - 1) * (colW + gap);
        double top(KuraTie t) => headH + (2 * t.y + 1) * rowUnit - boxH / 2;
        return Container(
          decoration: BoxDecoration(
            color: kuraCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kuraLine),
          ),
          padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  '${cfg.name} · ağaç',
                  style: const TextStyle(
                    color: kuraMuted,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              SingleChildScrollView(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var s = 1; s <= cols; s++)
                        Positioned(
                          left: (s - 1) * (colW + gap),
                          top: 0,
                          width: colW,
                          child: Text(
                            cfg.stageName(s),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: s == currentStage ? kuraGold : kuraMuted,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _LinesPainter(
                            cfg: cfg,
                            left: left,
                            top: top,
                            colW: colW,
                          ),
                        ),
                      ),
                      for (final t in cfg.ties)
                        Positioned(
                          left: left(t),
                          top: top(t),
                          width: colW,
                          height: boxH,
                          child: _box(t),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _box(KuraTie t) {
    final cur = t.code == currentTie;
    return Container(
      key: boxKeys.putIfAbsent(t.code, GlobalKey.new),
      decoration: BoxDecoration(
        color: kuraCard2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cur ? kuraGold : kuraLine),
        boxShadow: cur
            ? [
                BoxShadow(
                  color: kuraGold.withValues(alpha: 0.25),
                  spreadRadius: 2,
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: boxHead,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            color: Colors.white.withValues(alpha: 0.04),
            child: Row(
              children: [
                Text(
                  t.label,
                  style: TextStyle(
                    color: cur ? kuraGold : kuraInk,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                if (t.dateShort != null)
                  Text(
                    t.dateShort!,
                    style: const TextStyle(color: kuraMuted, fontSize: 11.5),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: kuraLine),
          _side(t, 'h'),
          const Divider(height: 1, thickness: 1, color: kuraLine),
          _side(t, 'a'),
        ],
      ),
    );
  }

  Widget _side(KuraTie t, String side) {
    final key = '${t.code}:$side';
    final hide = hidden.contains(key);
    final teamId = hide ? null : state.teamAt(t.code, side);
    final team = state.team(teamId);
    final cands = hide ? null : state.candidates(t.code, side);
    final pool = state.poolAt(t.code, side);
    final slotKey = slotKeys.putIfAbsent(key, GlobalKey.new);
    Widget row;
    if (team != null) {
      final seed = state.config.seedOf(team.id);
      row = Row(
        children: [
          SizedBox(
            key: slotKey,
            width: 20,
            height: 20,
            child: TeamCrest(
              name: team.display,
              logoUrl: team.logoUrl,
              size: 20,
              circle: true,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              team.display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kuraInk,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                height: 1.1,
              ),
            ),
          ),
          if (seed != null && state.config.ranked)
            Text(
              '$seed.',
              style: const TextStyle(
                color: kuraMuted,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
        ],
      );
    } else if (cands != null) {
      final a = state.team(cands[0]), b = state.team(cands[1]);
      row = Row(
        children: [
          SizedBox(
            key: slotKey,
            width: 32,
            height: 20,
            child: Stack(
              children: [
                for (final (i, x) in [a, b].indexed)
                  if (x != null)
                    Positioned(
                      left: i * 12.0,
                      child: Container(
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: kuraCard2,
                        ),
                        padding: const EdgeInsets.all(1),
                        child: TeamCrest(
                          name: x.display,
                          logoUrl: x.logoUrl,
                          size: 18,
                          circle: true,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: a?.display ?? ''),
                  const TextSpan(
                    text: ' / ',
                    style: TextStyle(
                      color: kuraGold,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(text: b?.display ?? ''),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFDBE3EE),
                fontWeight: FontWeight.w700,
                fontSize: 11.5,
                height: 1.1,
              ),
            ),
          ),
        ],
      );
    } else {
      row = Row(
        children: [
          SizedBox(
            key: slotKey,
            width: 20,
            height: 20,
            child: pool == null
                ? null
                : Center(child: KuraBall(color: pool.color, size: 9)),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              state.hint(t.code, side),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kuraMuted,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      );
    }
    final body = SizedBox(
      height: rowH - 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: row,
      ),
    );
    if (flash != key) return body;
    return TweenAnimationBuilder<double>(
      key: ValueKey('flash-$key-${state.step}'),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 1300),
      curve: Curves.easeOut,
      builder: (context, v, child) => DecoratedBox(
        decoration: BoxDecoration(color: kuraGold.withValues(alpha: 0.5 * v)),
        child: child,
      ),
      child: body,
    );
  }
}

class _LinesPainter extends CustomPainter {
  _LinesPainter({
    required this.cfg,
    required this.left,
    required this.top,
    required this.colW,
  });

  final KuraConfig cfg;
  final double Function(KuraTie) left;
  final double Function(KuraTie) top;
  final double colW;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final (from, to, side) in cfg.edges) {
      final a = cfg.tieOf[from], b = cfg.tieOf[to];
      if (a == null || b == null) continue;
      final x1 = left(a) + colW;
      final y1 = top(a) + KuraTree.boxH / 2 + KuraTree.boxHead / 2;
      final x2 = left(b);
      final y2 =
          top(b) +
          KuraTree.boxHead +
          1 +
          KuraTree.rowH * (side == 'h' ? 0.5 : 1.5);
      final xm = (x1 + x2) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(x1, y1)
          ..lineTo(xm, y1)
          ..lineTo(xm, y2)
          ..lineTo(x2, y2),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter old) =>
      old.colW != colW || old.cfg != cfg;
}
