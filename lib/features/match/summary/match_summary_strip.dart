import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../week_goals/goal_story_page.dart';
import '../../week_goals/week_goals_service.dart';
import '../moments/key_moment_service.dart';
import '../moments/key_moment_widgets.dart';
import '../models/match.dart';
import '../services/match_highlight_service.dart';

/// Maç Özeti şeridinin bir klibi (gol ya da onaylı önemli an).
class MatchSummaryItem {
  MatchSummaryItem(this.raw) : goal = WeekGoal.fromMap(raw);

  final Map<String, dynamic> raw;

  /// Hikâye oynatıcısına giden biçim.
  final WeekGoal goal;

  String _s(String k) => (raw[k] ?? '').toString().trim();
  int? _i(String k) {
    final v = raw[k];
    return v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  }

  bool get isMoment => goal.isMoment;
  String get photo => _s('photo');
  String get cutout => _s('cutout');
  String get teamLogo => _s('team_logo');
  String get teamId => _s('team_id');
  bool get isHome => teamId.isNotEmpty && teamId == _s('home_id');
  Color? get teamColor => parseHexColor(_s('team_color'));
  Color get momentColor => keyMomentColor(goal.momentColor);
  String get momentIcon => _s('moment_icon');
  int? get runHome => _i('rh');
  int? get runAway => _i('ra');

  /// Golden sonraki skor "1 – 0" (gol ise).
  String get scoreAfter =>
      runHome == null || runAway == null ? '' : '${runHome!} – ${runAway!}';

  /// Ad ve soyad ayrı (kart altında ad ince, soyad kalın büyük).
  (String, String) get nameParts {
    final n = goal.scorer.trim();
    if (n.isEmpty) return ('', goal.team.trUpper);
    final p = n.split(RegExp(r'\s+'));
    if (p.length < 2) return ('', n.trUpper);
    return (p.sublist(0, p.length - 1).join(' '), p.last.trUpper);
  }
}

class MatchSummaryService {
  MatchSummaryService._();

  static final Map<String, List<MatchSummaryItem>> _cache = {};

  static List<MatchSummaryItem>? cached(String matchId) => _cache[matchId];

  static Future<List<MatchSummaryItem>> fetch(String matchId) async {
    final raw = await Supabase.instance.client.rpc(
      'match_summary',
      params: {'p_match_id': matchId},
    );
    final list = [
      if (raw is List)
        for (final r in raw)
          if (r is Map) MatchSummaryItem(Map<String, dynamic>.from(r)),
    ];
    _cache[matchId] = list;
    return list;
  }
}

/// Önizleme: admin şeridin köşesinden A / B / C seçer (yalnız bu oturumda).
/// Karar verilince seçici ve diğer iki tasarım kaldırılacak.
final matchSummaryDesign = ValueNotifier<String>('B');

/// Bitmiş maçta goller ve onaylı önemli anlar, maçtaki sırasıyla. Dokununca
/// tam ekran hikâye oynatıcı (Haftanın Golleri ile aynı) o klipten başlar.
/// Klip yoksa hiç yer kaplamaz.
class MatchSummaryStrip extends StatefulWidget {
  const MatchSummaryStrip({super.key, required this.match});

  final MatchModel match;

  @override
  State<MatchSummaryStrip> createState() => _MatchSummaryStripState();
}

class _MatchSummaryStripState extends State<MatchSummaryStrip> {
  late List<MatchSummaryItem> _items =
      MatchSummaryService.cached(widget.match.id) ?? const [];
  Set<String> _seen = const {};

  @override
  void initState() {
    super.initState();
    MatchHighlightService.changes.addListener(_load);
    KeyMomentService.changes.addListener(_load);
    WeekGoalsService.changes.addListener(_loadSeen);
    matchSummaryDesign.addListener(_onDesign);
    _load();
    _loadSeen();
  }

  @override
  void dispose() {
    MatchHighlightService.changes.removeListener(_load);
    KeyMomentService.changes.removeListener(_load);
    WeekGoalsService.changes.removeListener(_loadSeen);
    matchSummaryDesign.removeListener(_onDesign);
    super.dispose();
  }

  void _onDesign() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (widget.match.status != MatchStatus.finished) return;
    try {
      final l = await MatchSummaryService.fetch(widget.match.id);
      if (mounted) setState(() => _items = l);
    } catch (_) {}
  }

  Future<void> _loadSeen() async {
    final s = await WeekGoalsService.seen();
    if (mounted) setState(() => _seen = {...s});
  }

  Future<void> _open(int i) async {
    await openGoalStories(
      context,
      goals: [for (final it in _items) it.goal],
      initial: i,
    );
    _loadSeen();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final admin = AppSession.of(context).value.isAdmin;
    final d = matchSummaryDesign.value;
    final goals = _items.where((e) => !e.isMoment).length;
    final moments = _items.length - goals;
    final count = [
      if (goals > 0) '$goals gol',
      if (moments > 0) '$moments önemli an',
    ].join(' · ');
    final body = switch (d) {
      'A' => _rings(),
      'C' => _banner(count),
      _ => _cards(),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d != 'C' || admin)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                children: [
                  if (d != 'C') ...[
                    const Text(
                      'MAÇ ÖZETİ',
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        count,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (admin) _designPicker(d),
                ],
              ),
            ),
          body,
        ],
      ),
    );
  }

  Widget _designPicker(String d) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final k in const ['A', 'B', 'C'])
          GestureDetector(
            onTap: () => matchSummaryDesign.value = k,
            child: Container(
              width: 24,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: d == k ? kAdminAccent : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                k,
                style: TextStyle(
                  color: d == k ? Colors.black : Colors.white60,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// Dekupe → fotoğraf → arma.
  Widget _face(MatchSummaryItem it, {required double size}) {
    final url = it.cutout.isNotEmpty ? it.cutout : it.photo;
    if (url.isNotEmpty) {
      return WebSafeImage(
        url: url,
        width: size,
        height: size,
        fit: it.cutout.isNotEmpty ? BoxFit.contain : BoxFit.cover,
      );
    }
    return Center(
      child: it.teamLogo.isEmpty
          ? Icon(Icons.shield_rounded, size: size * 0.5, color: Colors.white38)
          : WebSafeImage(
              url: it.teamLogo,
              width: size * 0.55,
              height: size * 0.55,
              fit: BoxFit.contain,
            ),
    );
  }

  Color _teamBg(MatchSummaryItem it) =>
      it.teamColor ??
      (it.isHome ? const Color(0xFFB91C1C) : const Color(0xFF1D4ED8));

  // ---------------------------------------------------------------- A
  Widget _rings() {
    const ring = 58.0;
    return SizedBox(
      height: ring + 22,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: _items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          if (i == 0) {
            return _ringBox(
              ring: ring,
              border: SweepGradient(colors: [kAdminAccent, kAdminAccent]),
              inner: Container(
                color: const Color(0xFF1E293B),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: kAdminAccent,
                  size: 28,
                ),
              ),
              label: const Text(
                'Tümü',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
              onTap: () => _open(0),
            );
          }
          final it = _items[i - 1];
          final seen = _seen.contains(it.goal.id);
          final c = it.isMoment ? it.momentColor : kAdminAccent;
          return _ringBox(
            ring: ring,
            border: seen
                ? const SweepGradient(colors: [Colors.white24, Colors.white24])
                : SweepGradient(colors: [c, c.withValues(alpha: 0.6), c]),
            inner: Container(
              color: Color.lerp(_teamBg(it), Colors.black, 0.35),
              child: _face(it, size: ring),
            ),
            label: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${it.goal.minuteText} ',
                    style: const TextStyle(color: Colors.white),
                  ),
                  TextSpan(text: _lastName(it)),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            onTap: () => _open(i - 1),
          );
        },
      ),
    );
  }

  /// Halka altında soyad (yoksa takım).
  static String _lastName(MatchSummaryItem it) {
    final n = it.goal.scorer.trim();
    if (n.isEmpty) return it.goal.team;
    return n.split(RegExp(r'\s+')).last;
  }

  Widget _ringBox({
    required double ring,
    required Gradient border,
    required Widget inner,
    required Widget label,
    required VoidCallback onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: SizedBox(
      width: ring + 6,
      child: Column(
        children: [
          Container(
            width: ring,
            height: ring,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: border),
            child: Container(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF0F172A),
              ),
              padding: const EdgeInsets.all(2),
              child: ClipOval(child: inner),
            ),
          ),
          const SizedBox(height: 4),
          label,
        ],
      ),
    ),
  );

  // ---------------------------------------------------------------- B
  Widget _cards() {
    const w = 84.0, h = 108.0, band = 18.0;
    return SizedBox(
      height: h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final it = _items[i];
          final bg = _teamBg(it);
          final (first, last) = it.nameParts;
          // Alt bant: golde sarı "⚽ GOL · 1–0", önemli anda tür renginde tür adı.
          final bandColor = it.isMoment
              ? it.momentColor
              : const Color(0xFFF2C14E);
          final bandText = it.isMoment
              ? it.goal.momentLabel.trUpper
              : (it.scoreAfter.isEmpty
                    ? '⚽ GOL'
                    : '⚽ GOL · ${it.scoreAfter.replaceAll(' ', '')}');
          return GestureDetector(
            onTap: () => _open(i),
            child: Container(
              width: w,
              height: h,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(bg, Colors.black, 0.15)!,
                    Color.lerp(bg, Colors.black, 0.7)!,
                  ],
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 6,
                    right: 6,
                    top: 6,
                    bottom: band + 22,
                    child: _face(it, size: 64),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: band,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(6, 12, 6, 3),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xEE020617)],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (first.isNotEmpty)
                            Text(
                              first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 9.5,
                                height: 1.1,
                              ),
                            ),
                          Text(
                            last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              height: 1.1,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: band,
                    child: Container(
                      color: bandColor,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          bandText,
                          maxLines: 1,
                          style: TextStyle(
                            color: bandColor.computeLuminance() > 0.45
                                ? const Color(0xFF111111)
                                : Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 6,
                    top: 4,
                    child: Text(
                      it.goal.minuteText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- C
  Widget _banner(String count) {
    final home = _items.firstWhere(
      (e) => e.isHome && e.teamColor != null,
      orElse: () => _items.first,
    );
    final away = _items.firstWhere(
      (e) => !e.isHome && e.teamColor != null,
      orElse: () => _items.last,
    );
    return GestureDetector(
      onTap: () => _open(0),
      child: Container(
        height: 96,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            colors: [
              Color.lerp(_teamBg(home), Colors.black, 0.45)!,
              const Color(0xFF0F172A),
              Color.lerp(_teamBg(away), Colors.black, 0.45)!,
            ],
          ),
        ),
        child: Stack(
          children: [
            // Kliplerin yüzleri sağda soluk sıra.
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: Opacity(
                opacity: 0.35,
                child: Row(
                  children: [
                    for (final it in _items.take(4))
                      SizedBox(width: 46, child: _face(it, size: 96)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: kAdminAccent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'MAÇ ÖZETİ',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                letterSpacing: 0.6,
                              ),
                            ),
                            Text(
                              count,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _items.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: GestureDetector(
                              onTap: () => _open(i),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  _items[i].isMoment
                                      ? '${_items[i].goal.minuteText} ${_items[i].goal.momentLabel}'
                                      : '${_items[i].goal.minuteText} ⚽',
                                  style: TextStyle(
                                    color: _items[i].isMoment
                                        ? _items[i].momentColor
                                        : Colors.white,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
