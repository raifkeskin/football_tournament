import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/web_safe_image.dart';
import '../home/widgets/home_section_header.dart';
import 'goal_story_page.dart';
import 'week_goals_service.dart';

/// Ana sayfa: Haftanın Golleri şeridi (dikey küçük kartlar). Dokununca
/// hikâye akışı o golden açılır; izlenmemiş goller yeşil çerçeveli. Gol
/// yoksa hiç çizilmez.
class WeekGoalsStrip extends StatefulWidget {
  const WeekGoalsStrip({super.key, required this.leagueId});

  final String leagueId;

  @override
  State<WeekGoalsStrip> createState() => _WeekGoalsStripState();
}

class _WeekGoalsStripState extends State<WeekGoalsStrip> {
  List<WeekGoal>? _goals;
  Set<String> _seen = const {};

  @override
  void initState() {
    super.initState();
    _goals = WeekGoalsService.cached(widget.leagueId);
    WeekGoalsService.changes.addListener(_changed);
    AppSettings.weekGoalsEnabled.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(WeekGoalsStrip old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      _goals = WeekGoalsService.cached(widget.leagueId);
      _load();
    }
  }

  @override
  void dispose() {
    WeekGoalsService.changes.removeListener(_changed);
    AppSettings.weekGoalsEnabled.removeListener(_load);
    super.dispose();
  }

  void _changed() async {
    final s = await WeekGoalsService.seen();
    if (mounted) setState(() => _seen = Set.of(s));
  }

  Future<void> _load() async {
    if (!mounted) return;
    final session = AppSession.of(context).value;
    if (!WeekGoalsService.on(session)) return;
    try {
      final (list, seen) = await (
        WeekGoalsService.fetch(widget.leagueId),
        WeekGoalsService.seen(),
      ).wait;
      if (mounted) {
        setState(() {
          _goals = list;
          _seen = Set.of(seen);
        });
      }
    } catch (_) {
      // Şerit gizli kalır.
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final goals = _goals;
    if (!WeekGoalsService.on(session) || goals == null || goals.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeSectionHeader(
            topGap: 6,
            title: 'HAFTANIN GOLLERİ',
            action: '${goals.length} gol',
            onTap: () => openGoalStories(context, goals: goals),
          ),
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: goals.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => _card(goals, i),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(List<WeekGoal> goals, int i) {
    final g = goals[i];
    final fresh = !_seen.contains(g.id);
    return GestureDetector(
      onTap: () => openGoalStories(context, goals: goals, initial: i),
      child: Container(
        width: 95,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: fresh ? const Color(0xFF22C58B) : Colors.white12,
            width: fresh ? 2.2 : 1,
          ),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1F6B3F), Color(0xFF123A26)],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Saha çizgisi + takım arması
            Positioned(
              top: 34,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: g.teamLogo.isEmpty
                      ? const Icon(
                          Icons.sports_soccer_rounded,
                          color: Colors.white54,
                          size: 34,
                        )
                      : WebSafeImage(
                          url: g.teamLogo,
                          width: 46,
                          height: 46,
                          fit: BoxFit.contain,
                        ),
                ),
              ),
            ),
            if (g.minuteText.isNotEmpty)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2C14E),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    g.minuteText,
                    style: const TextStyle(
                      color: Color(0xFF111111),
                      fontWeight: FontWeight.w900,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ),
            const Positioned(
              top: 6,
              right: 6,
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white70,
                size: 18,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(6, 18, 6, 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xD9000000)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.shortName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          '${g.hs}-${g.as}',
                          style: const TextStyle(
                            color: Color(0xFFF2C14E),
                            fontWeight: FontWeight.w800,
                            fontSize: 10.5,
                          ),
                        ),
                        const Spacer(),
                        if (g.likes > 0) ...[
                          const Icon(
                            Icons.favorite_rounded,
                            size: 11,
                            color: Color(0xFFFF4D5E),
                          ),
                          const SizedBox(width: 2),
                          Text(
                            '${g.likes}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
