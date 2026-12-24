import '../../core/widgets/record_guard.dart';
import '../../core/widgets/app_name_band.dart' show LeagueSwitchScope;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../core/widgets/wide_video_share.dart';
import 'package:video_player/video_player.dart';

import '../../core/services/instagram_share.dart';
import '../../core/services/store_review.dart';
import '../../core/services/whatsapp_share.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../../core/utils/orientation_lock.dart';
import '../../core/widgets/zoomable_video.dart';
import '../auth/signup_gate.dart';
import '../billing/premium_gate.dart';
import '../../core/services/share_log.dart';
import 'goal_comments_sheet.dart';
import 'week_goals_service.dart';
import '../../core/services/watch_log.dart';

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

  /// İki parmakla büyütülmüşken sayfa kaydırma, aşağı çekip kapatma ve
  /// dokunma alanları kapalı (tek parmak videoyu kaydırır).
  bool _zoomed = false;
  int _zoomEpoch = 0;

  /// Ekrandaki parmak sayısı: iki parmak inince sayfa kaydırma / aşağı çekme
  /// kapanır, iki parmaklı büyütmeyi onlar yakalamasın.
  int _pointers = 0;
  bool get _lock => _zoomed || _pointers > 1;

  /// Yatay izleme: telefon yan çevrilince ya da Yatay düğmesiyle golün geniş
  /// (16:9) videosu tam ekran oynar; dikeye dönünce hikâye kaldığı yerden.
  VideoPlayerController? _wide;
  int _wideIndex = -1;
  bool _land = false;

  /// Yatay düğmesiyle girilip çıkıldıysa telefon artık dik kilitli kalır
  /// (yan tutulan telefon hemen yeniden yataya dönmesin).
  bool _autoRotate = true;
  String? _sharing;

  List<WeekGoal> get _g => widget.goals;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _allowRotation();
    WeekGoalsService.changes.addListener(_onChange);
    _activate(_index);
  }

  /// Telefonda hikâye açıkken yan çevirme serbest (yatayda geniş video).
  void _allowRotation() {
    if (kIsWeb || OrientationLock.isTablet) return;
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  /// Yatay düğmesi: ekran yataya döner.
  void _goLandscape() {
    if (kIsWeb) return;
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  /// Yataydan çıkış düğmesi: dikeye döner ve dik kalır.
  void _leaveLandscape() {
    _autoRotate = false;
    if (kIsWeb) {
      setState(() => _land = false);
      return;
    }
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
  }

  /// Yön değişince (build'den sonra): geniş video açılır / kapanır.
  void _syncLand(bool land) {
    if (land == _land) return;
    _land = land;
    // Yatayda tam ekran: uygulama bandı ve sistem çubukları gizlenir (video
    // kenarlarda boşluk bırakmadan ekranı doldurur).
    final route = ModalRoute.of(context);
    if (route != null) _bandRoute = route;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      LeagueSwitchScope.setBandHidden(_bandRoute, land);
      if (!kIsWeb) {
        SystemChrome.setEnabledSystemUIMode(
          land ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      }
      land ? _enterLand() : _exitLand();
    });
  }

  Route<dynamic>? _bandRoute;

  void _enterLand() {
    final story = _players[_index];
    final at = story?.value.position ?? Duration.zero;
    story?.pause();
    _openWide(_index, at);
  }

  void _openWide(int i, Duration at) {
    _wide?.removeListener(_wideTick);
    _wide?.dispose();
    final g = _g[i];
    final url = g.clipUrl.isNotEmpty ? g.clipUrl : g.playUrl;
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _wide = c;
    _wideIndex = i;
    c.addListener(_wideTick);
    c
        .initialize()
        .then((_) async {
          if (!mounted || _wide != c) return;
          if (at > Duration.zero && at < c.value.duration) await c.seekTo(at);
          if (_land && !_sheetOpen) c.play();
          if (mounted) setState(() {});
        })
        .catchError((Object _) {});
    setState(() {});
  }

  /// Geniş video bitince sıradaki gol (yatayda kalınır); son golse durur.
  void _wideTick() {
    final c = _wide;
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.isInitialized &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 150) &&
        !v.isPlaying &&
        _wideIndex + 1 < _g.length) {
      final n = _wideIndex + 1;
      _pages.jumpToPage(n);
      _openWide(n, Duration.zero);
      return;
    }
    setState(() {});
  }

  void _exitLand() {
    final c = _wide;
    final at = c?.value.position ?? Duration.zero;
    c?.removeListener(_wideTick);
    c?.dispose();
    _wide = null;
    _wideIndex = -1;
    final story = _players[_index];
    if (story != null && story.value.isInitialized) {
      story.seekTo(at);
      if (!_held && !_sheetOpen) story.play();
    }
    if (_autoRotate) {
      _allowRotation();
    }
    setState(() {});
  }

  /// İzlenme kaydı (admin İstatistikler): ekrandaki gol.
  WatchSession? _watch;

  @override
  void dispose() {
    _watch?.close();
    _wide?.removeListener(_wideTick);
    _wide?.dispose();
    OrientationLock.backToPortrait();
    if (_land) {
      LeagueSwitchScope.setBandHidden(_bandRoute, false);
      if (!kIsWeb) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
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
          if (i == _index && !_held && !_sheetOpen && !_land) c.play();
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
    _watch?.close();
    _watch = WatchSession(ref: _g[i].playUrl, source: 'mp4', surface: 'story');
    final c = _player(i);
    c.removeListener(_tick);
    c.addListener(_tick);
    if (c.value.isInitialized) {
      c.seekTo(Duration.zero);
      if (!_land) c.play();
    }
    if (i + 1 < _g.length) _player(i + 1);
    if (i > 0) _player(i - 1);
    WeekGoalsService.markSeen(_g[i].id);
  }

  void _tick() {
    final c = _players[_index];
    if (c == null || !mounted) return;
    final v = c.value;
    _watch?.update(
      playing: v.isPlaying,
      position: v.position,
      duration: v.duration,
    );
    if (v.isInitialized &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 150) &&
        !v.isPlaying &&
        !_held &&
        !_sheetOpen) {
      _watch?.complete();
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
      message: 'Golleri ve önemli anları beğen, yorum yaz, videolarını paylaş.',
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
      ShareLog.about('goal_video', ref: g.id);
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

  /// Yatay ekranda: oynayan geniş (16:9) MP4 indirilip telefonun paylaş
  /// menüsü açılır (WhatsApp/Instagram'a yatay gider).
  Future<void> _shareWide(BuildContext ctx) async {
    if (_wideIndex < 0 || _wideIndex >= _g.length) return;
    final g = _g[_wideIndex];
    final url = g.clipUrl.isNotEmpty ? g.clipUrl : g.playUrl;
    if (url.isEmpty) return;
    _wide?.pause();
    if (await signupGate(context)) return;
    if (!mounted) return;
    if (await premiumGate(context, PremiumFeature.goalVideoShare)) return;
    if (!mounted || !ctx.mounted) return;
    final box = ctx.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      await shareWideVideo(
        context,
        url: url,
        fallbackUrl: g.storyUrl,
        ref: g.id,
        origin: origin,
        onBusy: () => setState(() => _sharing = 'wide'),
      );
    } finally {
      if (mounted) setState(() => _sharing = null);
    }
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final land =
        !kIsWeb &&
        !OrientationLock.isTablet &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    _syncLand(land);
    return RecordGuard(
      onCaptured: () {
        _players[_index]?.pause();
        _wide?.pause();
      },
      child: Stack(
        children: [
          Listener(
            onPointerDown: (_) => _pointer(1),
            onPointerUp: (_) => _pointer(-1),
            onPointerCancel: (_) => _pointer(-1),
            child: _scaffold(pad),
          ),
          if (land) Positioned.fill(child: _landscape()),
        ],
      ),
    );
  }

  void _pointer(int d) {
    final before = _pointers > 1;
    _pointers = (_pointers + d).clamp(0, 10);
    if ((_pointers > 1) != before) setState(() {});
  }

  /// Yatay tam ekran: golün geniş videosu; dokun → dur/oynat, iki parmakla
  /// büyüt; sağ üstte dikeye dön.
  Widget _landscape() {
    final c = _wide;
    final ready = c != null && c.value.isInitialized;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (ready)
            Center(
              child: AspectRatio(
                aspectRatio: c.value.aspectRatio,
                child: ZoomableVideo(
                  key: ValueKey('wide$_wideIndex'),
                  onTap: () async {
                    if (c.value.isPlaying) return c.pause();
                    // Bitmişse baştan.
                    if (c.value.position >=
                        c.value.duration - const Duration(milliseconds: 300)) {
                      await c.seekTo(Duration.zero);
                    }
                    await c.play();
                  },
                  child: VideoPlayer(c),
                ),
              ),
            )
          else
            Center(child: CircularProgressIndicator(color: kAdminAccent)),
          if (ready && !c.value.isPlaying)
            const IgnorePointer(
              child: Center(
                child: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 64,
                  color: Colors.white70,
                ),
              ),
            ),
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (ready)
                    Builder(
                      builder: (ctx) => FilledButton.icon(
                        onPressed: _sharing == null
                            ? () => _shareWide(ctx)
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: Colors.black38,
                          disabledForegroundColor: Colors.white70,
                        ),
                        icon: _sharing == 'wide'
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.ios_share_rounded, size: 20),
                        label: const Text(
                          'Paylaş',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Dikey',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _leaveLandscape,
                    icon: const Icon(Icons.fullscreen_exit_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scaffold(EdgeInsets pad) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onVerticalDragUpdate: _lock
            ? null
            : (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: _lock
            ? null
            : (d) {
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
                physics: _lock ? const NeverScrollableScrollPhysics() : null,
                itemCount: _g.length,
                onPageChanged: (i) {
                  _players[_index]?.removeListener(_tick);
                  setState(() {
                    _index = i;
                    // Yeni golde büyütme sıfırdan başlar.
                    if (_zoomed) _zoomEpoch++;
                    _zoomed = false;
                  });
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
              child: ZoomableVideo(
                key: ValueKey('zv$i-$_zoomEpoch'),
                onZoomChanged: (z) => setState(() => _zoomed = z),
                child: VideoPlayer(c),
              ),
            ),
          )
        else
          Center(child: CircularProgressIndicator(color: kAdminAccent)),
        // Dokunma alanları: sol üçte bir önceki, sağ sonraki; basılı tut dur.
        // Büyütülmüşken kapalı (video kaydırılır, çift dokunuş küçültür).
        if (!_lock)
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
        // Alt bilgi: dakika, oyuncu ve skor videonun kendi bandında yazılı
        // (tekrar olmasın); burada yalnız yorum sayısı.
        if (g.comments > 0)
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
        // Sağ düğmeler: gol ve önemli anda aynı (beğeni / yorum / paylaşım
        // ortak tabloda: match_clips).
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
              if (!kIsWeb && !OrientationLock.isTablet) ...[
                const SizedBox(height: 16),
                _action(
                  icon: Icons.screen_rotation_rounded,
                  label: 'Yatay',
                  onTap: _goLandscape,
                ),
              ],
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
