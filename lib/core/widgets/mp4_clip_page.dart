import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'wide_video_share.dart';
import 'package:video_player/video_player.dart';

import 'video_fit.dart';
import 'zoomable_video.dart';

import '../services/instagram_share.dart';
import '../services/whatsapp_share.dart';
import 'app_name_band.dart';
import '../utils/orientation_lock.dart';
import '../services/store_review.dart';
import 'youtube_player_page.dart' show resetPlayerOrientation;
import 'admin_page.dart';
import 'record_guard.dart';
import '../../features/auth/signup_gate.dart';
import '../../features/billing/premium_gate.dart';
import '../services/share_log.dart';
import '../services/watch_log.dart';

/// Kendi depomuzdaki (yayıncının teslim ettiği) MP4 kesiti tam ekran
/// oynatır. [endSec] başlangıçtan büyükse o saniyede durur; değilse dosya
/// sonuna kadar. Bitince "Tekrar İzle". [storyUrl] varsa (gol kesitinin
/// 9:16 hâli) altta "Instagram hikâyesinde paylaş". Videonun altında 5 sn
/// geri / oynat / 5 sn ileri. [footer] verilirse (önemli an onayı) en altta
/// gösterilir.
class Mp4ClipPage extends StatefulWidget {
  const Mp4ClipPage({
    super.key,
    required this.url,
    required this.title,
    this.startSec = 0,
    this.endSec = 0,
    this.storyUrl,
    this.footer,
  });

  final String url;
  final String? storyUrl;
  final String title;
  final int startSec;
  final int endSec;
  final Widget? footer;

  @override
  State<Mp4ClipPage> createState() => _Mp4ClipPageState();
}

class _Mp4ClipPageState extends State<Mp4ClipPage> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(
    Uri.parse(widget.url),
  );
  bool _ready = false;
  bool _ended = false;
  String? _error;

  /// Sarma sürerken oynatıcı eski konumu (ör. bitiş) bir kez daha
  /// bildirebilir; o arada bitiş sayılmaz. Yoksa Tekrar İzle katmanı geri
  /// gelir ve ikinci kez basmak gerekir (2026-12-26 hata).
  bool _seeking = false;

  /// İzlenme kaydı (admin İstatistikler).
  late final WatchSession _watch = WatchSession(
    ref: widget.url,
    source: 'mp4',
    surface: 'clip',
    startSec: widget.startSec,
    endSec: widget.endSec,
  );

  /// Tam ekran düğmesiyle yatay tam ekran (telefon yan çevrilince de).
  bool _full = false;
  bool? _immersive;
  Route<dynamic>? _route;
  bool? _bandHidden;

  void _setFull(bool full) {
    setState(() => _full = full);
    if (kIsWeb) return;
    if (full) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      // Yalnız serbest bırakmak ekranı yatayda bırakır: önce dikeye.
      OrientationLock.backToPortrait();
    }
  }

  /// Tam ekranda sistem çubukları ve uygulamanın turnuva bandı gizlenir.
  void _syncFill(bool fill) {
    // Kök güvenli alan boşlukları kalkar: video ekranın tam ortasında.
    if (!kIsWeb) VideoFit.setFullBleed(this, fill);
    if (!kIsWeb && _immersive != fill) {
      _immersive = fill;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        SystemChrome.setEnabledSystemUIMode(
          fill ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        );
      });
    }
    final route = ModalRoute.of(context);
    if (route == null || (_bandHidden == fill && _route == route)) return;
    _route = route;
    _bandHidden = fill;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      LeagueSwitchScope.setBandHidden(route, fill);
    });
  }

  /// Paylaşım sürerken hangi düğme ('ig' / 'wa' / 'wide').
  String? _sharing;
  late final Future<bool> _igAvailable = (widget.storyUrl ?? '').isEmpty
      ? Future.value(false)
      : InstagramShare.isAvailable();

  /// Hikâye MP4'ü (bir kez indirilir; iki düğme de aynı dosyayı paylaşır).
  Uint8List? _story;

  /// Hikâye MP4'ünü indirip Instagram hikâyesinde ya da WhatsApp'ta açar.
  Future<void> _share(String target) async {
    // Misafir: paylaşım kayıt ister.
    if (_c.value.isPlaying && isGuest(context)) await _c.pause();
    if (!mounted || await signupGate(context)) return;
    if (!mounted) return;
    if (await premiumGate(context, PremiumFeature.goalVideoShare)) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    ShareLog.about('goal_video');
    final origin = WhatsAppShare.originOf(context);
    setState(() => _sharing = target);
    if (_c.value.isPlaying) await _c.pause();
    try {
      var bytes = _story;
      if (bytes == null) {
        final r = await http.get(Uri.parse(widget.storyUrl!));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        bytes = _story = r.bodyBytes;
      }
      if (target == 'wa') {
        await WhatsAppShare.shareVideo(bytes, origin: origin);
      } else if (!await InstagramShare.shareVideo(bytes, story: true)) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Instagram açılamadı.')),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Video indirilemedi. Tekrar deneyin.')),
      );
    } finally {
      if (mounted) setState(() => _sharing = null);
    }
  }

  /// Yatay MP4'ü (oynayan dosya) indirip telefonun paylaş menüsünü açar.
  Future<void> _shareWide(BuildContext ctx) async {
    if (_c.value.isPlaying) await _c.pause();
    if (!mounted || await signupGate(context)) return;
    if (!mounted || !ctx.mounted) return;
    final box = ctx.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      await shareWideVideo(
        context,
        url: widget.url,
        fallbackUrl: widget.storyUrl,
        origin: origin,
        onBusy: () => setState(() => _sharing = 'wide'),
      );
    } finally {
      if (mounted) setState(() => _sharing = null);
    }
  }

  Duration get _start => Duration(seconds: widget.startSec);
  Duration? get _end =>
      widget.endSec > widget.startSec ? Duration(seconds: widget.endSec) : null;

  @override
  void initState() {
    super.initState();
    VideoFit.mode.addListener(_onFitChanged);
    VideoFit.ensureLoaded();
    // Telefon yan çevrilince yatay tam ekran (build'de yön okunur); Tam Ekran
    // düğmesiyle girilip çıkılınca dik kilitlenir (_setFull).
    if (!kIsWeb && !OrientationLock.isTablet) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _c.addListener(_tick);
    _c
        .initialize()
        .then((_) async {
          if (_start > Duration.zero) await _c.seekTo(_start);
          await _c.play();
          if (mounted) setState(() => _ready = true);
        })
        .catchError((Object e) {
          if (mounted) setState(() => _error = 'Video açılamadı.');
        });
  }

  void _tick() {
    if (!_ready || _ended) return;
    final v = _c.value;
    _watch.update(
      playing: v.isPlaying,
      position: v.position,
      duration: v.duration,
    );
    final end = _end;
    final atEnd =
        (end != null && v.position >= end) ||
        (v.duration > Duration.zero &&
            v.position >= v.duration &&
            !v.isPlaying);
    if (atEnd && !_seeking) {
      _c.pause();
      _watch.complete();
      StoreReview.videoWatched();
      setState(() => _ended = true);
    } else {
      setState(() {});
    }
  }

  Future<void> _seekAndPlay(Duration to) async {
    _seeking = true;
    try {
      await _c.seekTo(to);
      await _c.play();
    } finally {
      _seeking = false;
    }
  }

  Future<void> _replay() async {
    setState(() => _ended = false);
    await _seekAndPlay(_start);
  }

  /// 5 sn geri / ileri (kesit sınırları içinde). Bitmişken geri sarınca
  /// kalan kısım yeniden oynar.
  Future<void> _skip(int seconds) async {
    if (!_ready) return;
    final v = _c.value;
    final last = _end ?? v.duration;
    var to = v.position + Duration(seconds: seconds);
    if (to < _start) to = _start;
    if (to > last) to = last;
    if (_ended) {
      if (seconds > 0) return;
      setState(() => _ended = false);
      await _seekAndPlay(to);
      return;
    }
    _seeking = true;
    try {
      await _c.seekTo(to);
    } finally {
      _seeking = false;
    }
    if (mounted) setState(() {});
  }

  void _togglePlay() => _c.value.isPlaying
      ? _c.pause()
      : _ended
      ? _replay()
      : _c.play();

  /// 5 sn geri · oynat/duraklat · 5 sn ileri.
  Widget _controls({double size = 30, bool compact = false}) {
    Widget b(String tip, IconData icon, VoidCallback onTap, {double? s}) =>
        IconButton(
          tooltip: tip,
          onPressed: onTap,
          iconSize: s ?? size,
          color: Colors.white,
          style: compact
              ? IconButton.styleFrom(backgroundColor: Colors.black45)
              : null,
          icon: Icon(icon),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        b('5 sn geri', Icons.replay_5_rounded, () => _skip(-5)),
        SizedBox(width: compact ? 18 : 24),
        b(
          _c.value.isPlaying ? 'Duraklat' : 'Oynat',
          _c.value.isPlaying
              ? Icons.pause_rounded
              : _ended
              ? Icons.replay_rounded
              : Icons.play_arrow_rounded,
          _togglePlay,
          s: size + 6,
        ),
        SizedBox(width: compact ? 18 : 24),
        b('5 sn ileri', Icons.forward_5_rounded, () => _skip(5)),
      ],
    );
  }

  void _onFitChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    VideoFit.mode.removeListener(_onFitChanged);
    VideoFit.setFullBleed(this, false);
    _watch.close();
    _c.removeListener(_tick);
    _c.dispose();
    resetPlayerOrientation();
    LeagueSwitchScope.setBandHidden(_route, false);
    super.dispose();
  }

  /// Yatay tam ekran: yalnız video, sağ üstte küçült. Ekran oranına göre
  /// video ekranı doldurur ya da sığdırılır (VideoFit); çift dokunma ve
  /// Doldur / Sığdır düğmesi değiştirir.
  Widget _fullScreen() {
    final screen = MediaQuery.sizeOf(context);
    final ar = _c.value.aspectRatio;
    final canFit =
        !kIsWeb && screen.width > screen.height && !VideoFit.same(screen, ar);
    final cover = canFit && VideoFit.cover(screen, ar);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: ZoomableVideo(
              onTap: _togglePlay,
              onDoubleTap: canFit ? () => VideoFit.toggle(screen, ar) : null,
              child: SizedBox.expand(
                child: FittedBox(
                  fit: cover ? BoxFit.cover : BoxFit.contain,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: ar * 100,
                    height: 100,
                    child: VideoPlayer(_c),
                  ),
                ),
              ),
            ),
          ),
          if (!_c.value.isPlaying)
            IgnorePointer(
              child: Center(
                child: Icon(
                  _ended
                      ? Icons.replay_rounded
                      : Icons.play_circle_fill_rounded,
                  size: 64,
                  color: Colors.white70,
                ),
              ),
            ),
          // Düğmeler kamera çentiğinin altında kalmaz.
          Positioned.fill(
            child: SafeArea(
              top: false,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 34,
                    child: Center(child: _controls(size: 24, compact: true)),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: VideoProgressIndicator(
                      _c,
                      allowScrubbing: true,
                      padding: const EdgeInsets.fromLTRB(24, 10, 24, 12),
                      colors: VideoProgressColors(
                        playedColor: kAdminAccent,
                        bufferedColor: Colors.white24,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Yatay paylaşım: oynayan yatay MP4 telefonun paylaş menüsüne.
                        if ((widget.storyUrl ?? '').isNotEmpty) ...[
                          // Yalnız simge (2026-12-26): üstteki düğmeler
                          // simgeden anlaşılıyor.
                          Builder(
                            builder: (ctx) => IconButton.filledTonal(
                              tooltip: 'Paylaş',
                              onPressed: _sharing == null
                                  ? () => _shareWide(ctx)
                                  : null,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: Colors.black38,
                                disabledForegroundColor: Colors.white70,
                              ),
                              icon: _sharing == 'wide'
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      isGuest(context)
                                          ? Icons.lock_rounded
                                          : Icons.ios_share_rounded,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (canFit) ...[
                          IconButton.filledTonal(
                            tooltip: cover ? 'Sığdır' : 'Doldur',
                            onPressed: () => VideoFit.toggle(screen, ar),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                              foregroundColor: Colors.white,
                            ),
                            icon: Icon(
                              cover
                                  ? Icons.fit_screen_rounded
                                  : Icons.crop_free_rounded,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        // Cihaz yan çevrildiği için tam ekransa (tablet
                        // yatay) küçültmek bir şey değiştirmez: yalnız X.
                        if (_full) ...[
                          IconButton.filledTonal(
                            tooltip: 'Küçült',
                            onPressed: () => _setFull(false),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black54,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.fullscreen_exit_rounded),
                          ),
                          const SizedBox(width: 8),
                        ],
                        IconButton.filledTonal(
                          tooltip: 'Kapat',
                          onPressed: () {
                            _full = false;
                            Navigator.of(context).pop();
                          },
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final fill = _ready && (_full || landscape);
    _syncFill(fill);
    // Tam ekrandayken geri tuşu önce tam ekrandan çıkarır.
    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _full) _setFull(false);
      },
      child: RecordGuard(
        onCaptured: _c.pause,
        child: fill ? _fullScreen() : _page(),
      ),
    );
  }

  Widget _page() {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Tekrar izle',
            onPressed: _ready ? _replay : null,
            icon: const Icon(Icons.replay_rounded),
          ),
        ],
      ),
      body: Center(
        child: _error != null
            ? Text(_error!, style: const TextStyle(color: Colors.white70))
            : !_ready
            ? const CircularProgressIndicator()
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AspectRatio(
                      aspectRatio: _c.value.aspectRatio,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ZoomableVideo(
                            onTap: _togglePlay,
                            child: VideoPlayer(_c),
                          ),
                          if (!_c.value.isPlaying && !_ended)
                            const IgnorePointer(
                              child: Center(
                                child: Icon(
                                  Icons.play_circle_fill_rounded,
                                  size: 64,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                          if (_ended)
                            ColoredBox(
                              color: Colors.black87,
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: _replay,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.14),
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.replay_rounded),
                                      label: const Text('Tekrar İzle'),
                                    ),
                                    const SizedBox(height: 10),
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.white60,
                                      ),
                                      child: const Text('Kapat'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    VideoProgressIndicator(
                      _c,
                      allowScrubbing: true,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      colors: VideoProgressColors(
                        playedColor: kAdminAccent,
                        bufferedColor: Colors.white24,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                    _controls(),
                    if ((widget.storyUrl ?? '').isNotEmpty)
                      FutureBuilder<bool>(
                        future: _igAvailable,
                        builder: (context, snap) => Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Row(
                            children: [
                              if (snap.data == true) ...[
                                Expanded(
                                  child: _ShareButton(
                                    label: 'Instagram',
                                    icon: isGuest(context)
                                        ? Icons.lock_rounded
                                        : Icons.camera_alt_outlined,
                                    color: const Color(0xFFD62976),
                                    busy: _sharing == 'ig',
                                    onPressed: _sharing == null
                                        ? () => _share('ig')
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: _ShareButton(
                                  label: 'WhatsApp',
                                  icon: isGuest(context)
                                      ? Icons.lock_rounded
                                      : Icons.chat_rounded,
                                  color: const Color(0xFF1DA851),
                                  busy: _sharing == 'wa',
                                  onPressed: _sharing == null
                                      ? () => _share('wa')
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Tam ekran (yatay paylaşım tam ekrandaki Paylaş'tan).
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: OutlinedButton.icon(
                        onPressed: () => _setFull(true),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.fullscreen_rounded),
                        label: const Text(
                          'Tam Ekran',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    ?widget.footer,
                  ],
                ),
              ),
      ),
    );
  }
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      disabledBackgroundColor: color.withValues(alpha: 0.5),
      disabledForegroundColor: Colors.white70,
      minimumSize: const Size(0, 46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : Icon(icon),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
  );
}
