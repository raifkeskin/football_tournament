import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../week_goals/goal_story_page.dart';
import '../../week_goals/week_goals_service.dart';
import '../moments/key_moment_service.dart';
import '../moments/key_moment_widgets.dart';
import '../models/match.dart';
import '../services/match_highlight_service.dart';
import '../../../core/widgets/dashed_border.dart';
import '../../../core/services/app_style.dart';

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
  int? get startSec => _i('start_sec');

  /// Aynı pozisyondaki diğer oyuncular (ör. aynı anda iki kırmızı kart):
  /// şeritte tek kart, adlar yan yana.
  final List<String> others = [];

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
    final list = <MatchSummaryItem>[];
    for (final r in raw is List ? raw : const []) {
      if (r is! Map) continue;
      final it = MatchSummaryItem(Map<String, dynamic>.from(r));
      // Aynı kesit (aynı tür, aynı başlangıç) tek kart: diğer oyuncunun adı
      // ilk karta eklenir.
      final same = it.isMoment && it.startSec != null
          ? list
                .where(
                  (x) =>
                      x.isMoment &&
                      x.startSec == it.startSec &&
                      x.momentIcon == it.momentIcon,
                )
                .firstOrNull
          : null;
      if (same != null) {
        final (_, last) = it.nameParts;
        same.others.add(last);
        continue;
      }
      list.add(it);
    }
    _cache[matchId] = list;
    return list;
  }
}

/// Bitmiş maçta goller ve onaylı önemli anlar, maçtaki sırasıyla (kart
/// şeridi, başlıksız). Gol kartında sağ üstte çapraz "GOL" kurdelesi + altta beyaz skor
/// bandı; önemli anda sağ üstte tür ikonu + altta tür renginde bant.
/// Dokununca tam ekran hikâye oynatıcı o klipten başlar. Klip yoksa yer
/// kaplamaz.
class MatchSummaryStrip extends StatefulWidget {
  const MatchSummaryStrip({super.key, required this.match});

  final MatchModel match;

  @override
  State<MatchSummaryStrip> createState() => _MatchSummaryStripState();
}

class _MatchSummaryStripState extends State<MatchSummaryStrip> {
  late List<MatchSummaryItem> _items =
      MatchSummaryService.cached(widget.match.id) ?? const [];

  @override
  void initState() {
    super.initState();
    MatchHighlightService.changes.addListener(_load);
    KeyMomentService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    MatchHighlightService.changes.removeListener(_load);
    KeyMomentService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.match.status != MatchStatus.finished) return;
    try {
      final l = await MatchSummaryService.fetch(widget.match.id);
      if (mounted) setState(() => _items = l);
    } catch (_) {}
  }

  Future<void> _open(int i) => openGoalStories(
    context,
    goals: [for (final it in _items) it.goal],
    initial: i,
  );

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    // Başlık yok: kartlar doğrudan (gol kurdelesi / an ikonu türü anlatır).
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
      child: _cards(),
    );
  }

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

  Widget _cards() {
    // Gol kartı da önemli an kartı boyutunda (66x86; kullanıcı isteği).
    const w = 66.0, h = 86.0, band = 16.0;
    return SizedBox(
      height: h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final it = _items[i];
          if (it.isMoment) return _momentCard(i, it);
          final bg = _teamBg(it);
          final (first, last) = it.nameParts;
          final bandColor = it.isMoment ? it.momentColor : Colors.white;
          final bandText = it.isMoment
              ? it.goal.momentLabel.trUpper
              : (it.scoreAfter.isEmpty ? '⚽ GOL' : '⚽ ${it.scoreAfter}');
          return GestureDetector(
            onTap: () => _open(i),
            child: Container(
              width: w,
              height: h,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: AppStyle.r(10),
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
                    bottom: band + 18,
                    child: _face(it, size: 48),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: band,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(5, 10, 5, 2),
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
                                fontSize: 8.5,
                                height: 1.1,
                              ),
                            ),
                          Text(
                            last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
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
                                ? AppStyle.c(0xFF0F172A)
                                : Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 5,
                    top: 3,
                    child: Text(
                      it.goal.minuteText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                        shadows: [Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                  if (it.isMoment)
                    Positioned(
                      right: 5,
                      top: 5,
                      child: Container(
                        width: 21,
                        height: 21,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.5),
                          borderRadius: AppStyle.r(6),
                        ),
                        child: KeyMomentIcon(
                          icon: it.momentIcon,
                          color: it.momentColor,
                          size: 14,
                        ),
                      ),
                    )
                  else
                    // Çapraz "GOL" kurdelesi (sağ üst köşe).
                    Positioned(
                      top: 7,
                      right: -19,
                      child: Transform.rotate(
                        angle: 0.7,
                        child: Container(
                          width: 64,
                          padding: const EdgeInsets.symmetric(vertical: 1.5),
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: Color(0xFF22C55E),
                            boxShadow: [
                              BoxShadow(color: Colors.black45, blurRadius: 6),
                            ],
                          ),
                          child: const Text(
                            'GOL',
                            style: TextStyle(
                              color: Color(0xFF052E16),
                              fontSize: 8,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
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

  /// Önemli an kartı: gol kartıyla aynı boyutta (66x86) ve kesik çerçeveli;
  /// ilk bakışta gol kartından ayrılır, zaman sırası korunur.
  Widget _momentCard(int i, MatchSummaryItem it) {
    const w = 66.0, h = 86.0, band = 16.0;
    final c = it.momentColor;
    final (_, own) = it.nameParts;
    final last = [own, ...it.others].join(' · ');
    return Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: () => _open(i),
        child: DashedBorder(
          color: c,
          radius: 10,
          strokeWidth: 1.3,
          child: Container(
            width: w,
            height: h,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppStyle.c(0xFF111A2E),
              borderRadius: AppStyle.r(10),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 6,
                  right: 6,
                  top: 16,
                  bottom: band + 14,
                  child: _face(it, size: 44),
                ),
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: band + 1,
                  child: Text(
                    last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      shadows: [Shadow(blurRadius: 4)],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: band,
                  child: Container(
                    color: c.withValues(alpha: 0.22),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        it.others.isEmpty
                            ? it.goal.momentLabel
                            : '${it.others.length + 1} × ${it.goal.momentLabel}',
                        maxLines: 1,
                        style: TextStyle(
                          color: c,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 5,
                  top: 3,
                  child: Text(
                    it.goal.minuteText,
                    style: TextStyle(
                      color: c,
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: KeyMomentIcon(icon: it.momentIcon, color: c, size: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
