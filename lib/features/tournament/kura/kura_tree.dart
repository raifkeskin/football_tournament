import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/team_crest.dart';
import 'kura_models.dart';

const kuraBg = Color(0xFF070B16);
const kuraCard = Color(0xFF0F1729);
const kuraCard2 = Color(0xFF151F33);
const kuraLine = Color(0x1AFFFFFF);
const kuraInk = Color(0xFFF4F6FB);
const kuraMuted = Color(0xFF94A0BC);
const kuraMuted2 = Color(0xFFC9D3EA);
const kuraGold = Color(0xFFF5B82E);
const kuraOnGold = Color(0xFF1F1500);
const kuraLive = Color(0xFFE5393A);

const _faint = Color(0xFF8E9AB6);

/// Arma açık zemin dairede (koyu armalar lacivert zeminde kaybolmasın).
class KuraCrest extends StatelessWidget {
  const KuraCrest({super.key, required this.team, required this.size});

  final KuraTeam? team;
  final double size;

  @override
  Widget build(BuildContext context) => TeamCrest(
    name: team?.display ?? 'Takım',
    logoUrl: team?.logoUrl ?? '',
    size: size,
    circle: true,
  );
}

/// "YENİ" rozeti (az önce dolan kart).
class KuraNewBadge extends StatelessWidget {
  const KuraNewBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: kuraGold,
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text(
      'YENİ',
      style: TextStyle(
        color: kuraOnGold,
        fontWeight: FontWeight.w800,
        fontSize: 11,
        letterSpacing: 0.4,
      ),
    ),
  );
}

/// Boş yuva halkası: kesikli (kurayla dolacak) ya da düz (galip bekleniyor);
/// ortada torbanın renginde nokta.
class KuraRing extends StatelessWidget {
  const KuraRing({
    super.key,
    required this.size,
    this.color = const Color(0x3DFFFFFF),
    this.dot,
    this.solid = false,
  });

  final double size;
  final Color color;
  final Color? dot;
  final bool solid;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _RingPainter(color, solid),
      child: dot == null
          ? null
          : Center(
              child: Container(
                width: size * 0.32,
                height: size * 0.32,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.color, this.solid);

  final Color color;
  final bool solid;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 1;
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = solid ? 1.6 : 2;
    if (solid) {
      canvas.drawCircle(c, r, p);
      return;
    }
    const n = 14;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        i * 2 * math.pi / n,
        math.pi / n,
        false,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.color != color || old.solid != solid;
}

/// Kartın bir tarafı: belli takım armasıyla; galip tarafında iki aday
/// belliyse iki küçük arma + "P1 galibi"; boşsa halka + "1. Torba".
/// Uzun adlar iki satıra iner (kesilmez).
class KuraSlotRow extends StatelessWidget {
  const KuraSlotRow({
    super.key,
    required this.state,
    required this.tie,
    required this.side,
    this.big = false,
    this.slotKey,
    this.hidden = false,
    this.next = false,
    this.highlight = false,
    this.flash = false,
    this.end = false,
    this.both = false,
  });

  final KuraState state;
  final KuraTie tie;
  final String side;
  final bool big;

  /// Sağa hizalı (fikstür satırında VS'nin sağı): ad solda, arma sağda.
  final bool end;

  /// Galibi belli olmayan yuvada iki aday takım ad ve armasıyla (fikstür
  /// satırı); yoksa üst üste mini armalar + "P1 galibi".
  final bool both;

  /// Uçan armanın hedefi (arma kutusu).
  final Key? slotKey;

  /// Arma uçarken boş görünür.
  final bool hidden;

  /// Sıradaki topun gideceği taraf.
  final bool next;

  /// Az önce dolan taraf (altın zemin).
  final bool highlight;

  /// Kısa parlama (yerine oturunca).
  final bool flash;

  static double crestSize(bool big) => big ? 28 : 26;
  static double rowHeight(bool big) => big ? 40 : 38;

  @override
  Widget build(BuildContext context) {
    final cs = crestSize(big);
    final fs = big ? 14.0 : 13.0;
    TextStyle st(Color c, FontWeight w) =>
        TextStyle(color: c, fontWeight: w, fontSize: fs, height: 1.12);
    final team = hidden ? null : state.team(state.teamAt(tie.code, side));
    final cands = hidden ? null : state.candidates(tie.code, side);
    final pool = state.poolAt(tie.code, side);
    Widget lead;
    Widget text;
    if (team != null) {
      lead = KuraCrest(team: team, size: cs);
      text = Text(
        team.display,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: st(kuraInk, FontWeight.w600),
      );
    } else if (cands != null) {
      final a = state.team(cands[0]), b = state.team(cands[1]);
      final m = (cs * 0.72).roundToDouble();
      Widget mini(KuraTeam? x) => x == null
          ? SizedBox.square(dimension: m)
          : Container(
              decoration: BoxDecoration(
                color: kuraCard,
                shape: BoxShape.circle,
                border: Border.all(color: kuraCard, width: 2),
              ),
              child: KuraCrest(team: x, size: m - 4),
            );
      if (both) {
        // Fikstür satırı: "P1 galibi" ve iki aday takım (arma + ad).
        Widget line(KuraTeam? x) {
          final crest = x == null
              ? SizedBox.square(dimension: 22)
              : KuraCrest(team: x, size: 22);
          final name = Flexible(
            child: Text(
              x?.display ?? 'Takım',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: st(kuraMuted2, FontWeight.w600).copyWith(fontSize: 13),
            ),
          );
          return Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              mainAxisAlignment: end
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: end
                  ? [name, const SizedBox(width: 7), crest]
                  : [crest, const SizedBox(width: 7), name],
            ),
          );
        }

        return Padding(
          key: slotKey,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: end
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                state.hint(tie.code, side),
                maxLines: 1,
                style: const TextStyle(
                  color: kuraMuted,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
              ),
              line(a),
              line(b),
            ],
          ),
        );
      }
      lead = Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(left: -1, top: -1, child: mini(a)),
          Positioned(right: -1, bottom: -1, child: mini(b)),
        ],
      );
      text = Text(
        state.hint(tie.code, side),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: st(kuraMuted2, FontWeight.w600),
      );
    } else if (next) {
      lead = KuraRing(size: cs, color: kuraGold, dot: kuraGold);
      text = Text(
        'Sıradaki',
        maxLines: 1,
        style: st(kuraGold, FontWeight.w700),
      );
    } else if (pool != null) {
      lead = KuraRing(size: cs, dot: pool.color);
      text = Text(
        pool.hint,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: st(_faint, FontWeight.w500),
      );
    } else {
      lead = KuraRing(size: cs, solid: true, color: const Color(0x2EFFFFFF));
      text = Text(
        state.hint(tie.code, side),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: st(_faint, FontWeight.w500),
      );
    }
    Widget row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: rowHeight(big)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            if (!end) ...[
              SizedBox(key: slotKey, width: cs, height: cs, child: lead),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: end
                  ? DefaultTextStyle.merge(
                      textAlign: TextAlign.end,
                      child: text,
                    )
                  : text,
            ),
            if (end) ...[
              const SizedBox(width: 8),
              SizedBox(key: slotKey, width: cs, height: cs, child: lead),
            ],
          ],
        ),
      ),
    );
    if (highlight) {
      row = DecoratedBox(
        decoration: BoxDecoration(
          color: kuraGold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: row,
      );
    }
    if (!flash) return row;
    return TweenAnimationBuilder<double>(
      key: ValueKey('flash-${tie.code}:$side-${state.step}'),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 1300),
      curve: Curves.easeOut,
      builder: (context, v, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: kuraGold.withValues(alpha: 0.45 * v),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      ),
      child: row,
    );
  }
}

/// Maç kartı (ekrandaki tur kartları ve ağaç): kod + iki taraf. Tarih yok
/// (fikstürde gösterilir).
class KuraTieCard extends StatelessWidget {
  const KuraTieCard({
    super.key,
    required this.state,
    required this.tie,
    this.big = false,
    this.slotKeys,
    this.hidden = const {},
    this.flash,
    this.isNew = false,
    this.newSide,
    this.nextSide,
  });

  final KuraState state;
  final KuraTie tie;
  final bool big;
  final Map<String, GlobalKey>? slotKeys;
  final Set<String> hidden;
  final String? flash;

  /// Son çekilen top bu karta geldi.
  final bool isNew;
  final String? newSide;

  /// Sıradaki top bu kartın bu tarafına gelecek.
  final String? nextSide;

  static double padV(bool big) => big ? 9 : 7;
  static double headH(bool big) => big ? 26 : 24;

  /// Ağaçtaki sabit yükseklik (çerçeve kalınlığı dahil: Container çerçeveyi
  /// iç boşluğa ekler).
  static double height(bool big) =>
      padV(big) * 2 + headH(big) + KuraSlotRow.rowHeight(big) * 2 + 2 + 4;

  @override
  Widget build(BuildContext context) {
    Widget side(String sd) {
      final key = '${tie.code}:$sd';
      return KuraSlotRow(
        state: state,
        tie: tie,
        side: sd,
        big: big,
        slotKey: slotKeys?.putIfAbsent(key, GlobalKey.new),
        hidden: hidden.contains(key),
        next: nextSide == sd,
        highlight: isNew && newSide == sd,
        flash: flash == key,
      );
    }

    final glow = isNew && big;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: big ? 10 : 9,
        vertical: padV(big),
      ),
      decoration: BoxDecoration(
        color: glow ? null : (big ? const Color(0x0DFFFFFF) : kuraCard),
        gradient: glow
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  kuraGold.withValues(alpha: 0.10),
                  kuraGold.withValues(alpha: 0.02),
                ],
              )
            : null,
        borderRadius: BorderRadius.circular(big ? 16 : 14),
        border: Border.all(
          color: isNew ? kuraGold.withValues(alpha: 0.78) : kuraLine,
          width: isNew ? 1.4 : 1,
        ),
        boxShadow: isNew && !big
            ? [
                BoxShadow(
                  color: kuraGold.withValues(alpha: 0.14),
                  spreadRadius: 3,
                ),
              ]
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: headH(big),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tie.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: big ? 20 : 17,
                      height: 1,
                      color: isNew ? kuraGold : kuraInk,
                    ),
                  ),
                ),
                if (isNew) const KuraNewBadge(),
              ],
            ),
          ),
          side('h'),
          const SizedBox(height: 2),
          side('a'),
        ],
      ),
    );
  }
}

/// Web'de bu turun eşleşmesi tek satır: "P1  A takımı  VS  B takımı" (sağdaki
/// sağa hizalı).
/// Yuvalar KuraSlotRow (uçuş hedefi, Sıradaki, YENİ zemin) — kartla aynı.
class KuraTieLine extends StatelessWidget {
  const KuraTieLine({
    super.key,
    required this.state,
    required this.tie,
    this.slotKeys,
    this.hidden = const {},
    this.flash,
    this.isNew = false,
    this.newSide,
    this.nextSide,
  });

  final KuraState state;
  final KuraTie tie;
  final Map<String, GlobalKey>? slotKeys;
  final Set<String> hidden;
  final String? flash;
  final bool isNew;
  final String? newSide;
  final String? nextSide;

  @override
  Widget build(BuildContext context) {
    Widget side(String sd) {
      final key = '${tie.code}:$sd';
      return KuraSlotRow(
        state: state,
        tie: tie,
        side: sd,
        big: true,
        slotKey: slotKeys?.putIfAbsent(key, GlobalKey.new),
        hidden: hidden.contains(key),
        next: nextSide == sd,
        highlight: isNew && newSide == sd,
        flash: flash == key,
        end: sd == 'a',
        both: true,
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
      decoration: BoxDecoration(
        color: isNew ? null : const Color(0x0DFFFFFF),
        gradient: isNew
            ? LinearGradient(
                colors: [
                  kuraGold.withValues(alpha: 0.10),
                  kuraGold.withValues(alpha: 0.02),
                ],
              )
            : null,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isNew ? kuraGold.withValues(alpha: 0.78) : kuraLine,
          width: isNew ? 1.4 : 1,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              tie.label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 21,
                height: 1,
                color: isNew ? kuraGold : kuraInk,
              ),
            ),
          ),
          Expanded(child: side('h')),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'VS',
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: kuraMuted,
              ),
            ),
          ),
          Expanded(child: side('a')),
          SizedBox(
            width: 52,
            child: isNew
                ? const Align(
                    alignment: Alignment.centerRight,
                    child: KuraNewBadge(),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Kuranın ağacı: turlar sütun, kartlar sunucunun satır düzeninde (y).
/// Çizgiler kartların arasındaki boşluktan geçer (kartın üstüne binmez).
class KuraTree extends StatelessWidget {
  const KuraTree({
    super.key,
    required this.state,
    this.newTie,
    this.newSide,
    this.nextTie,
    this.nextSide,
    this.currentStage,
    this.scroll,
    this.padding = 16,
    this.hidden = const {},
  });

  final KuraState state;

  /// Uçuşu süren yuvalar ("TIE:side"); konunca görünür.
  final Set<String> hidden;
  final String? newTie;
  final String? newSide;
  final String? nextTie;
  final String? nextSide;
  final int? currentStage;
  final ScrollController? scroll;
  final double padding;

  static const rowUnit = 68.0;
  static const headH = 30.0;
  static const gap = 30.0;
  static const minCol = 156.0;

  static double get boxH => KuraTieCard.height(false);

  /// Sütun genişliği (sekmeden kaydırma da bunu kullanır).
  static double colWidth(double avail, int cols) =>
      math.max(minCol, (avail - gap * (cols - 1)) / cols);

  @override
  Widget build(BuildContext context) {
    final cfg = state.config;
    final cols = math.max(1, cfg.stages);
    return LayoutBuilder(
      builder: (context, k) {
        final colW = colWidth(k.maxWidth - padding * 2, cols);
        final width = colW * cols + gap * (cols - 1);
        final height = headH + cfg.rows * 2 * rowUnit;
        double left(KuraTie t) => (t.stage - 1) * (colW + gap);
        double top(KuraTie t) => headH + (2 * t.y + 1) * rowUnit - boxH / 2;
        return SingleChildScrollView(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: padding),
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
                      cfg.stageName(s).trUpper,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: s == currentStage ? kuraGold : kuraMuted2,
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
                    child: KuraTieCard(
                      state: state,
                      tie: t,
                      hidden: hidden,
                      isNew: t.code == newTie,
                      newSide: newSide,
                      nextSide: t.code == nextTie ? nextSide : null,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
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
      ..color = const Color(0x57A0B0D2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round;
    final h = KuraTree.boxH / 2;
    for (final (from, to, _) in cfg.edges) {
      final a = cfg.tieOf[from], b = cfg.tieOf[to];
      if (a == null || b == null) continue;
      final x1 = left(a) + colW;
      final y1 = top(a) + h;
      final x2 = left(b);
      final y2 = top(b) + h;
      final xm = ((x1 + x2) / 2).roundToDouble();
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
