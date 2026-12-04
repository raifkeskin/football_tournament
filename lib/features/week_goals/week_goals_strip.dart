import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import '../../core/widgets/web_safe_image.dart';
import '../home/widgets/home_section_header.dart';
import 'goal_story_page.dart';
import 'week_goals_service.dart';

/// Ana sayfa: Haftanın Golleri şeridi (dikey küçük kartlar, tasarım A).
/// Kart golü atan takımın renginde; fotoğraf izni olan oyuncunun dekupesi
/// (yoksa yuvarlak fotoğrafı), fotoğrafı yoksa takım arması. Altta ad, büyük
/// soyad ve iki arma arasında skor (golü atan tarafın sayısı beyaz). Dokununca
/// hikâye akışı o golden açılır; izlenmemiş goller yeşil çerçeveli. Gol yoksa
/// hiç çizilmez.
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
            height: _h,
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

  static const _w = 104.0;
  static const _h = 150.0;
  static const _fresh = Color(0xFF22C58B);
  static const _gold = Color(0xFFF2C14E);

  Widget _card(List<WeekGoal> goals, int i) {
    final g = goals[i];
    final fresh = !_seen.contains(g.id);
    final pal = TeamPalette.of(g.teamColor, g.teamColor2);
    final (first, last) = g.nameParts;
    final home = g.scorerIsHome;
    final tag = g.ownGoal
        ? 'K.K.'
        : g.penalty
        ? 'PEN'
        : null;
    return GestureDetector(
      onTap: () => openGoalStories(context, goals: goals, initial: i),
      child: Container(
        width: _w,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: fresh ? _fresh : Colors.white12,
            width: fresh ? 2.2 : 1,
          ),
          // Golü atan takımın renginde zemin (okunur kalacak kadar koyu).
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(pal.primary, pal.background, 0.45)!,
              pal.backgroundDeep,
            ],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _media(g),
            Positioned(
              top: 6,
              left: 6,
              child: Row(
                children: [
                  if (g.minuteText.isNotEmpty) _pill(g.minuteText),
                  if (tag != null) ...[const SizedBox(width: 3), _tag(tag)],
                ],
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
                padding: const EdgeInsets.fromLTRB(7, 20, 7, 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xE6050A18)],
                    stops: [0, 0.45],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (first.isNotEmpty)
                      Text(
                        first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    Text(
                      last.trUpper,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BarlowCondensed',
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        _crest(g.homeLogo, 13),
                        const SizedBox(width: 3),
                        _score('${g.hs}', home != false),
                        _score('–', false),
                        _score('${g.as}', home != true),
                        const SizedBox(width: 3),
                        _crest(g.awayLogo, 13),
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

  /// Dekupe varsa oyuncu (alt kısmı ad bandının arkasında); dekupesiz
  /// fotoğrafta yuvarlak fotoğraf; fotoğraf yoksa (izin verilmemiş ya da
  /// yüklenmemiş) takım arması.
  Widget _media(WeekGoal g) {
    if (g.cutout.isNotEmpty) {
      return Positioned(
        left: 2,
        right: 2,
        top: 20,
        bottom: 26,
        child: WebSafeImage(
          url: g.cutout,
          width: _w - 4,
          height: _h - 46,
          fit: BoxFit.contain,
        ),
      );
    }
    if (g.photo.isNotEmpty) {
      return Positioned(
        top: 26,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            width: 60,
            height: 60,
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: WebSafeImage(
              url: g.photo,
              width: 56,
              height: 56,
              isCircle: true,
            ),
          ),
        ),
      );
    }
    return Positioned(
      top: 28,
      left: 0,
      right: 0,
      child: Center(child: _crest(g.teamLogo, 50)),
    );
  }

  Widget _crest(String url, double size) => SizedBox(
    width: size,
    height: size,
    child: url.isEmpty
        ? Icon(
            Icons.sports_soccer_rounded,
            color: Colors.white54,
            size: size * 0.75,
          )
        : WebSafeImage(
            url: url,
            width: size,
            height: size,
            fit: BoxFit.contain,
          ),
  );

  Widget _score(String text, bool strong) => Text(
    text,
    style: TextStyle(
      fontFamily: 'BarlowCondensed',
      color: strong ? Colors.white : Colors.white54,
      fontSize: 14,
      fontWeight: FontWeight.w800,
      height: 1,
    ),
  );

  Widget _pill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: _gold,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFF111111),
        fontWeight: FontWeight.w900,
        fontSize: 10.5,
      ),
    ),
  );

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: Colors.black45,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: Colors.white38),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w800,
        fontSize: 9.5,
      ),
    ),
  );
}
