import 'package:flutter/material.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/style_kit.dart';
import 'home_dashboard.dart' show DashColors;

/// Bir haftanın ertelenen maç satırları; [week] 0 ise maçın haftası yok.
@immutable
class PostponedWeek {
  const PostponedWeek({required this.week, required this.rows});

  final int week;
  final List<Widget> rows;
}

/// Ana sayfa: önceki haftalarda ertelenen maçlar tek kartta.
///
/// Kart kapalı başlar ve yalnız maç sayısını gösterir; başlığa dokununca
/// maçlar haftalarına göre açılır. Maç satırlarını ana sayfa verir, böylece
/// diğer bölümlerdeki satırlarla aynı görünür.
class PostponedMatchesCard extends StatefulWidget {
  const PostponedMatchesCard({
    super.key,
    required this.weeks,
    this.onOpenFixture,
    this.onPoster,
  });

  /// Tarihi belli erteleme maçlarının afişi; verilmezse düğme çıkmaz.
  final VoidCallback? onPoster;

  /// Haftalara göre satırlar, hafta sırasıyla.
  final List<PostponedWeek> weeks;

  /// "Fikstürde Gör"; verilmezse bağlantı çıkmaz.
  final VoidCallback? onOpenFixture;

  @override
  State<PostponedMatchesCard> createState() => _PostponedMatchesCardState();
}

class _PostponedMatchesCardState extends State<PostponedMatchesCard> {
  static const _duration = Duration(milliseconds: 200);
  static const _curve = Curves.easeOutCubic;
  static const double _barWidth = 3;

  bool _expanded = false;

  int get _matchCount =>
      widget.weeks.fold(0, (sum, week) => sum + week.rows.length);

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final keskin = KeskinBox.on;
    final Widget card = Material(
      color: DashColors.surface,
      // Keskin: köşesiz; sağ üst köşe aşağıda çapraz kesilir.
      shape: keskin
          ? const RoundedRectangleBorder()
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Sol kenarda kart boyunca ertelenen sarısı; takımının maç satırı
          // kendi işaretini bunun üstüne çizer.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: keskin ? 4 : _barWidth,
            child: const ColoredBox(color: DashColors.yellow),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                count: _matchCount,
                expanded: _expanded,
                duration: _duration,
                curve: _curve,
                onTap: _toggle,
                onPoster: widget.onPoster,
              ),
              AnimatedSize(
                duration: _duration,
                curve: _curve,
                alignment: Alignment.topCenter,
                child: _expanded
                    ? _Body(
                        weeks: widget.weeks,
                        onOpenFixture: widget.onOpenFixture,
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ],
      ),
    );
    return keskin
        ? ClipPath(clipper: const CutCornerClipper(14), child: card)
        : card;
  }
}

/// Kartın başlığı: ikon, "Ertelenen Maçlar", maç sayısı ve açma oku.
class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.expanded,
    required this.duration,
    required this.curve,
    required this.onTap,
    this.onPoster,
  });

  final VoidCallback? onPoster;
  final int count;
  final bool expanded;
  final Duration duration;
  final Curve curve;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      expanded: expanded,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  // Keskin: yuvarlak yerine kare ikon kutusu.
                  shape: KeskinBox.on ? BoxShape.rectangle : BoxShape.circle,
                  color: DashColors.yellow.withValues(alpha: 0.14),
                ),
                child: const Icon(
                  Icons.event_busy_rounded,
                  size: 20,
                  color: DashColors.yellow,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      count > 1 ? 'Ertelenen Maçlar' : 'Ertelenen Maç',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: DashColors.text,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '$count maç',
                      style: TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DashColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onPoster != null) ...[
                Material(
                  color: DashColors.yellow.withValues(alpha: 0.14),
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onPoster,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(9, 6, 11, 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.ios_share_rounded,
                            size: 16,
                            color: DashColors.yellow,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Afiş',
                            style: TextStyle(
                              fontFamily: AppFonts.body,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: DashColors.yellow,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
                child: AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: duration,
                  curve: curve,
                  child: const Icon(
                    Icons.expand_more_rounded,
                    size: 22,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Açık kartın içi: haftalara göre maçlar ve "Fikstürde Gör".
class _Body extends StatelessWidget {
  const _Body({required this.weeks, this.onOpenFixture});

  final List<PostponedWeek> weeks;
  final VoidCallback? onOpenFixture;

  static final _line = Divider(
    height: 1,
    thickness: 1,
    color: Colors.white.withValues(alpha: 0.06),
  );

  @override
  Widget build(BuildContext context) {
    final openFixture = onOpenFixture;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final week in weeks) ...[
          _line,
          if (week.week > 0) _WeekLabel(week.week),
          for (var i = 0; i < week.rows.length; i++) ...[
            if (i > 0) _line,
            week.rows[i],
          ],
        ],
        if (openFixture != null) ...[_line, _FixtureLink(onTap: openFixture)],
      ],
    );
  }
}

class _WeekLabel extends StatelessWidget {
  const _WeekLabel(this.week);

  final int week;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 9, 12, 0),
      child: Text(
        '$week. HAFTA',
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: DashColors.muted,
        ),
      ),
    );
  }
}

class _FixtureLink extends StatelessWidget {
  const _FixtureLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        child: Text(
          'Fikstürde Gör ›',
          textAlign: TextAlign.right,
          style: TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: DashColors.accent(),
          ),
        ),
      ),
    );
  }
}
