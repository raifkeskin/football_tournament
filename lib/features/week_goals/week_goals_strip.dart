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
/// hikâye akışı o golden açılır; izlenmemiş golde üstteki takım şeridi kalın
/// ve parlak (tasarım B). Gol yoksa hiç çizilmez.
class WeekGoalsStrip extends StatefulWidget {
  const WeekGoalsStrip({super.key, required this.leagueId, this.groupIds});

  final String leagueId;

  /// Ana sayfada seçili bölgenin grupları: yalnız onların golleri (grupsuz
  /// maçınki de). null: süzme yok.
  final Set<String>? groupIds;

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
    final only = widget.groupIds;
    final goals = only == null
        ? _goals
        : _goals
              ?.where((g) => g.groupId.isEmpty || only.contains(g.groupId))
              .toList();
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
            height: WeekGoalCard.height,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: goals.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => WeekGoalCard(
                goals: goals,
                index: i,
                fresh: !_seen.contains(goals[i].id),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Haftanın Golleri kartı (tasarım B): ana sayfa şeridinde ve Sana Özel
/// kartının video sekmesinde aynı görünüm. Dokununca hikâye akışı [goals]
/// listesiyle [index]'ten açılır. [badge] (ör. ASİST, KURTARIŞ) dakikanın
/// altında renkli etiket.
class WeekGoalCard extends StatelessWidget {
  const WeekGoalCard({
    super.key,
    required this.goals,
    required this.index,
    this.fresh = false,
    this.badge,
    this.badgeColor,
  });

  final List<WeekGoal> goals;
  final int index;
  final bool fresh;
  final String? badge;
  final Color? badgeColor;

  static const _w = 104.0;
  static const height = 150.0;
  static const _cardBg = Color(0xFF121A2B);

  /// Tasarım B (2026-12-05): koyu kart, üstte takımın iki renginde şerit
  /// (izlenmemişte kalın ve parlak, izlenmişte ince ve soluk), oyuncunun
  /// arkasında takım renginde ışık, dakika sol üstte koyu rozette (sarı).
  @override
  Widget build(BuildContext context) {
    final i = index;
    final g = goals[i];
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
          color: _cardBg,
          gradient: RadialGradient(
            center: const Alignment(0.4, 0.1),
            radius: 0.8,
            colors: [pal.primary.withValues(alpha: 0.55), _cardBg],
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: fresh ? 5 : 3,
              child: Opacity(
                opacity: fresh ? 1 : 0.45,
                child: Row(
                  children: [
                    Expanded(flex: 62, child: ColoredBox(color: pal.primary)),
                    Expanded(flex: 38, child: ColoredBox(color: pal.secondary)),
                  ],
                ),
              ),
            ),
            _media(g, pal),
            Positioned(
              top: 9,
              left: 8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Dakika koyu rozette: takım rengi ve fotoğraf ne olursa
                  // olsun okunur.
                  if (g.minuteText.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.fromLTRB(6, 2, 7, 2),
                      decoration: BoxDecoration(
                        color: const Color(0xD90A0F1C),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Text(
                        g.minuteText,
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          height: 1.1,
                          color: Color(0xFFFBBF24),
                        ),
                      ),
                    ),
                  if (tag != null) ...[const SizedBox(height: 2), _tag(tag)],
                  if (badge != null) ...[
                    const SizedBox(height: 2),
                    _tag(badge!, color: badgeColor),
                  ],
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 22, 8, 7),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x000A0F1C), Color(0xF00A0F1C)],
                    stops: [0, 0.52],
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

  /// Dekupe varsa oyuncu sağa yaslı (alt kısmı ad bandının
  /// arkasında); dekupesiz fotoğraf takımın iki renginde halkalı yuvarlak;
  /// fotoğraf yoksa (izin verilmemiş ya da yüklenmemiş) takım arması.
  Widget _media(WeekGoal g, TeamPalette pal) {
    if (g.cutout.isNotEmpty) {
      return Positioned(
        left: 6,
        top: 18,
        width: _w - 6,
        height: 112,
        child: WebSafeImage(
          url: g.cutout,
          width: _w - 6,
          height: 112,
          fit: BoxFit.contain,
        ),
      );
    }
    if (g.photo.isNotEmpty) {
      return Positioned(
        top: 30,
        left: 36,
        child: Container(
          width: 60,
          height: 60,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [pal.secondary, pal.primary],
            ),
          ),
          child: WebSafeImage(
            url: g.photo,
            width: 54,
            height: 54,
            isCircle: true,
          ),
        ),
      );
    }
    return Positioned(top: 30, left: 30, child: _crest(g.teamLogo, 56));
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

  Widget _tag(String text, {Color? color}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: BoxDecoration(
      color: color ?? Colors.black45,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: color ?? Colors.white38),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: color == null ? Colors.white : const Color(0xFF0A1020),
        fontWeight: FontWeight.w800,
        fontSize: 9.5,
      ),
    ),
  );
}
