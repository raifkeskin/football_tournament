import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../../core/services/instagram_share.dart';
import '../../core/services/store_review.dart';
import '../../core/services/whatsapp_share.dart';
import '../../core/widgets/admin_form.dart' show kAdminMuted;
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/signup_gate.dart';
import '../billing/premium_gate.dart';
import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import 'goal_comments_sheet.dart';
import 'week_goals_service.dart';

/// Haftanın Golleri tam ekran: Instagram hikâyesi gibi. Üstte ilerleme
/// çizgileri; sağa dokun / sola kaydır → sonraki, sola dokun → önceki,
/// basılı tut → dur, aşağı kaydır → kapat. Sağda beğen, yorum, paylaş
/// (misafirde kilitli; basınca kayıt penceresi). Misafir hikâyeyi açmak
/// isteyince kayıt penceresi çıkar, hikâye açılmaz.
Future<void> openGoalStories(
  BuildContext context, {
  required List<WeekGoal> goals,
  int initial = 0,
}) async {
  if (await signupGate(
        context,
        kind: GateKind.goals,
        hero: GateGoalsHero(
          count: goals.length,
          week: goals.isEmpty ? null : goals.first.week,
          names: {
            for (final g in goals)
              if (g.scorer.isNotEmpty) g.scorer,
          }.toList(),
        ),
      ) ||
      !context.mounted) {
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'GoalStoryPage'),
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => GoalStoryPage(goals: goals, initial: initial),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(a),
          child: child,
        ),
      ),
    ),
  );
  StoreReview.maybeAsk();
}

class GoalStoryPage extends StatefulWidget {
  const GoalStoryPage({super.key, required this.goals, this.initial = 0});

  final List<WeekGoal> goals;
  final int initial;

  @override
  State<GoalStoryPage> createState() => _GoalStoryPageState();
}

class _GoalStoryPageState extends State<GoalStoryPage> {
  late final PageController _pages = PageController(
    initialPage: widget.initial,
  );
  late int _index = widget.initial;

  /// Oynatıcılar: geçerli + bir önceki / sonraki (hazır beklesin).
  final _players = <int, VideoPlayerController>{};
  bool _held = false;
  bool _sheetOpen = false;
  double _drag = 0;
  String? _sharing;

  List<WeekGoal> get _g => widget.goals;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WeekGoalsService.changes.addListener(_onChange);
    _activate(_index);
  }

  @override
  void dispose() {
    WeekGoalsService.changes.removeListener(_onChange);
    for (final c in _players.values) {
      c.dispose();
    }
    _pages.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  VideoPlayerController _player(int i) => _players.putIfAbsent(i, () {
    final c = VideoPlayerController.networkUrl(Uri.parse(_g[i].playUrl));
    c
        .initialize()
        .then((_) {
          if (!mounted) return;
          setState(() {});
          if (i == _index && !_held && !_sheetOpen) c.play();
        })
        .catchError((Object _) {});
    return c;
  });

  void _activate(int i) {
    for (final e in _players.entries.toList()) {
      if ((e.key - i).abs() > 1) {
        e.value.dispose();
        _players.remove(e.key);
      } else if (e.key != i) {
        e.value.pause();
        e.value.seekTo(Duration.zero);
      }
    }
    final c = _player(i);
    c.removeListener(_tick);
    c.addListener(_tick);
    if (c.value.isInitialized) {
      c.seekTo(Duration.zero);
      c.play();
    }
    if (i + 1 < _g.length) _player(i + 1);
    if (i > 0) _player(i - 1);
    WeekGoalsService.markSeen(_g[i].id);
  }

  void _tick() {
    final c = _players[_index];
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.isInitialized &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 150) &&
        !v.isPlaying &&
        !_held &&
        !_sheetOpen) {
      StoreReview.videoWatched();
      _next();
      return;
    }
    setState(() {});
  }

  void _go(int i) {
    if (i < 0 || i >= _g.length) {
      if (i >= _g.length) Navigator.of(context).maybePop();
      return;
    }
    _pages.animateToPage(
      i,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  void _next() => _go(_index + 1);
  void _prev() {
    final c = _players[_index];
    // Videonun başındaysa önceki gol, değilse baştan.
    if (c != null && c.value.position > const Duration(seconds: 2)) {
      c.seekTo(Duration.zero);
      c.play();
    } else {
      _go(_index - 1);
    }
  }

  void _hold(bool on) {
    setState(() => _held = on);
    final c = _players[_index];
    if (c == null) return;
    on ? c.pause() : c.play();
  }

  Future<void> _like(WeekGoal g) async {
    if (await signupGate(
      context,
      kind: GateKind.social,
      title: 'Beğenmek için kayıt ol',
      message: 'Golleri beğen, yorum yaz ve gol videolarını paylaş.',
    )) {
      return;
    }
    try {
      await WeekGoalsService.toggleLike(g);
      HapticFeedback.lightImpact();
    } catch (e) {
      _snack('$e'.replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _comments(WeekGoal g) async {
    _players[_index]?.pause();
    setState(() => _sheetOpen = true);
    await showGoalComments(context, goal: g);
    if (!mounted) return;
    setState(() => _sheetOpen = false);
    if (!_held) _players[_index]?.play();
  }

  Future<void> _share(WeekGoal g) async {
    if (await signupGate(context)) return;
    if (!mounted) return;
    if (await premiumGate(context, PremiumFeature.goalVideoShare)) return;
    if (!mounted) return;
    _players[_index]?.pause();
    setState(() => _sheetOpen = true);
    final ig = await InstagramShare.isAvailable();
    if (!mounted) return;
    final target = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF141E31),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ig)
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFD62976),
                    foregroundColor: Colors.white,
                    child: Icon(Icons.camera_alt_outlined, size: 20),
                  ),
                  title: const Text(
                    'Instagram hikâyesi',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, 'ig'),
                ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF1DA851),
                  foregroundColor: Colors.white,
                  child: Icon(Icons.chat_rounded, size: 20),
                ),
                title: const Text(
                  'WhatsApp',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, 'wa'),
              ),
            ],
          ),
        ),
      ),
    );
    if (target != null && mounted) {
      final origin = WhatsAppShare.originOf(context);
      setState(() => _sharing = target);
      try {
        final r = await http
            .get(Uri.parse(g.storyUrl))
            .timeout(const Duration(seconds: 60));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        if (target == 'wa') {
          await WhatsAppShare.shareVideo(r.bodyBytes, origin: origin);
        } else if (!await InstagramShare.shareVideo(r.bodyBytes, story: true)) {
          _snack('Instagram açılamadı.');
        }
      } catch (_) {
        _snack('Video indirilemedi. Tekrar deneyin.');
      } finally {
        if (mounted) setState(() => _sharing = null);
      }
    }
    if (!mounted) return;
    setState(() => _sheetOpen = false);
    if (!_held) _players[_index]?.play();
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: (d) {
          if (_drag > 110 || (d.primaryVelocity ?? 0) > 700) {
            Navigator.of(context).maybePop();
          } else {
            setState(() => _drag = 0);
          }
        },
        child: Transform.translate(
          offset: Offset(0, _drag.clamp(0, 400)),
          child: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: _g.length,
                onPageChanged: (i) {
                  _players[_index]?.removeListener(_tick);
                  setState(() => _index = i);
                  _activate(i);
                },
                itemBuilder: (_, i) => _story(i, pad),
              ),
              // İlerleme çizgileri + kapat
              Positioned(
                top: pad.top + 8,
                left: 10,
                right: 10,
                child: Column(
                  children: [
                    _progress(),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: _matchChip(_g[_index])),
                        IconButton(
                          tooltip: 'Kapat',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress() {
    final c = _players[_index];
    double cur = 0;
    if (c != null &&
        c.value.isInitialized &&
        c.value.duration > Duration.zero) {
      cur = c.value.position.inMilliseconds / c.value.duration.inMilliseconds;
    }
    // Çok golde çizgiler incelir: en çok 30 parça gösterilir.
    final n = _g.length;
    return Row(
      children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) SizedBox(width: n > 20 ? 2 : 3),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2.5,
                value: i < _index ? 1 : (i == _index ? cur.clamp(0, 1) : 0),
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation(Colors.white),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _matchChip(WeekGoal g) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _logo(g.homeLogo),
          const SizedBox(width: 6),
          Text(
            '${g.hs} - ${g.as}',
            style: const TextStyle(
              color: Color(0xFFF2C14E),
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
          const SizedBox(width: 6),
          _logo(g.awayLogo),
          if (g.week != null) ...[
            const SizedBox(width: 8),
            Text(
              '${g.week}. Hafta',
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _logo(String url) => SizedBox(
    width: 20,
    height: 20,
    child: url.isEmpty
        ? const Icon(Icons.shield_outlined, size: 16, color: Colors.white54)
        : WebSafeImage(url: url, width: 20, height: 20, fit: BoxFit.contain),
  );

  Widget _story(int i, EdgeInsets pad) {
    final g = _g[i];
    final c = _players[i];
    final ready = c != null && c.value.isInitialized;
    final guest = isGuest(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ready)
          Center(
            child: AspectRatio(
              aspectRatio: c.value.aspectRatio,
              child: VideoPlayer(c),
            ),
          )
        else
          Center(child: CircularProgressIndicator(color: kAdminAccent)),
        // Dokunma alanları: sol üçte bir önceki, sağ sonraki; basılı tut dur.
        Row(
          children: [
            Expanded(
              flex: 1,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _prev,
                onLongPressStart: (_) => _hold(true),
                onLongPressEnd: (_) => _hold(false),
              ),
            ),
            Expanded(
              flex: 2,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _next,
                onLongPressStart: (_) => _hold(true),
                onLongPressEnd: (_) => _hold(false),
              ),
            ),
          ],
        ),
        // Alt bilgi
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 40, 90, pad.bottom + 18),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC000000)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (g.minuteText.isNotEmpty || g.isMoment)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: g.isMoment
                            ? (parseHexColor(g.momentColor) ??
                                  const Color(0xFFF2C14E))
                            : const Color(0xFFF2C14E),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        g.isMoment
                            ? [
                                if (g.minuteText.isNotEmpty) g.minuteText,
                                g.momentLabel.trUpper,
                              ].join(' · ')
                            : '${g.minuteText} · GOL${g.penalty ? ' (P)' : ''}',
                        style: const TextStyle(
                          color: Color(0xFF111111),
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    g.who,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    g.scoreLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                  if (g.comments > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${g.comments} yorumun hepsini gör',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // Sağ düğmeler (önemli anda yok: beğeni / yorum gol kesitine bağlı)
        if (!g.isMoment)
          Positioned(
            right: 10,
            bottom: pad.bottom + 110,
            child: Column(
              children: [
                _action(
                  icon: g.liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: g.liked ? const Color(0xFFFF4D5E) : Colors.white,
                  label: '${g.likes}',
                  locked: guest,
                  onTap: () => _like(g),
                ),
                const SizedBox(height: 16),
                _action(
                  icon: Icons.mode_comment_outlined,
                  label: '${g.comments}',
                  onTap: () => _comments(g),
                ),
                if (g.storyUrl.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _action(
                    icon: Icons.send_rounded,
                    label: 'Paylaş',
                    locked: guest,
                    busy: _sharing != null && i == _index,
                    onTap: () => _share(g),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color color = Colors.white,
    bool locked = false,
    bool busy = false,
  }) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Column(
        children: [
          LockBadge(
            locked: locked,
            child: Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(icon, color: color, size: 26),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              shadows: [Shadow(blurRadius: 4, color: Colors.black54)],
            ),
          ),
        ],
      ),
    );
  }
}
