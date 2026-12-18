import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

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

/// Kendi depomuzdaki (yayıncının teslim ettiği) MP4 kesiti tam ekran
/// oynatır. [endSec] başlangıçtan büyükse o saniyede durur; değilse dosya
/// sonuna kadar. Bitince "Tekrar İzle". [storyUrl] varsa (gol kesitinin
/// 9:16 hâli) altta "Instagram hikâyesinde paylaş".
class Mp4ClipPage extends StatefulWidget {
  const Mp4ClipPage({
    super.key,
    required this.url,
    required this.title,
    this.startSec = 0,
    this.endSec = 0,
    this.storyUrl,
  });

  final String url;
  final String? storyUrl;
  final String title;
  final int startSec;
  final int endSec;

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

  /// Paylaşım sürerken hangi düğme ('ig' / 'wa'; yatayda 'ig_w' / 'wa_w').
  String? _sharing;
  late final Future<bool> _igAvailable = (widget.storyUrl ?? '').isEmpty
      ? Future.value(false)
      : InstagramShare.isAvailable();

  /// Normal ekranda paylaşım biçimi: false = dikey hikâye, true = yatay.
  bool _wide = false;

  /// İndirilen MP4'ler (bir kez indirilir; düğmeler aynı dosyayı paylaşır).
  Uint8List? _story;
  Uint8List? _wideBytes;

  /// Dikey hikâye ya da yatay MP4'ü indirip Instagram'da ya da WhatsApp'ta
  /// açar. Dikey: Instagram hikâyesi, WhatsApp'a belge (kalite korunur).
  /// Yatay: Instagram gönderisi, WhatsApp'a video (önizleme; HD seçilebilir).
  Future<void> _share(String target, {bool wide = false}) async {
    // Misafir: paylaşım kayıt ister.
    if (_c.value.isPlaying && isGuest(context)) await _c.pause();
    if (!mounted || await signupGate(context)) return;
    if (!mounted) return;
    if (await premiumGate(context, PremiumFeature.goalVideoShare)) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    ShareLog.about('goal_video');
    final origin = WhatsAppShare.originOf(context);
    setState(() => _sharing = wide ? '${target}_w' : target);
    if (_c.value.isPlaying) await _c.pause();
    try {
      var bytes = wide ? _wideBytes : _story;
      if (bytes == null) {
        final r = await http.get(
          Uri.parse(wide ? widget.url : widget.storyUrl!),
        );
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        bytes = r.bodyBytes;
        if (wide) {
          _wideBytes = bytes;
        } else {
          _story = bytes;
        }
      }
      if (target == 'wa') {
        await WhatsAppShare.shareVideo(
          bytes,
          origin: origin,
          asVideo: wide,
          name: wide ? 'lig-masasi.mp4' : 'gol.mp4',
        );
      } else if (!await InstagramShare.shareVideo(bytes, story: !wide)) {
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

  Duration get _start => Duration(seconds: widget.startSec);
  Duration? get _end =>
      widget.endSec > widget.startSec ? Duration(seconds: widget.endSec) : null;

  @override
  void initState() {
    super.initState();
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
    final end = _end;
    final atEnd =
        (end != null && v.position >= end) ||
        (v.duration > Duration.zero &&
            v.position >= v.duration &&
            !v.isPlaying);
    if (atEnd) {
      _c.pause();
      StoreReview.videoWatched();
      setState(() => _ended = true);
    } else {
      setState(() {});
    }
  }

  Future<void> _replay() async {
    setState(() => _ended = false);
    await _c.seekTo(_start);
    await _c.play();
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    _c.dispose();
    resetPlayerOrientation();
    LeagueSwitchScope.setBandHidden(_route, false);
    super.dispose();
  }

  /// Yatay tam ekran: yalnız video, sağ üstte küçült.
  Widget _fullScreen() => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: _c.value.aspectRatio,
            child: ZoomableVideo(
              onTap: () => _c.value.isPlaying
                  ? _c.pause()
                  : _ended
                  ? _replay()
                  : _c.play(),
              child: VideoPlayer(_c),
            ),
          ),
        ),
        if (!_c.value.isPlaying)
          IgnorePointer(
            child: Center(
              child: Icon(
                _ended ? Icons.replay_rounded : Icons.play_circle_fill_rounded,
                size: 64,
                color: Colors.white70,
              ),
            ),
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
              // Tam ekranda paylaşım yatay: Instagram gönderisi, WhatsApp video.
              if ((widget.storyUrl ?? '').isNotEmpty) ...[
                FutureBuilder<bool>(
                  future: _igAvailable,
                  builder: (context, snap) => snap.data == true
                      ? Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _FullShareButton(
                            label: 'Instagram',
                            icon: isGuest(context)
                                ? Icons.lock_rounded
                                : Icons.camera_alt_outlined,
                            color: const Color(0xFFD62976),
                            busy: _sharing == 'ig_w',
                            onPressed: _sharing == null
                                ? () => _share('ig', wide: true)
                                : null,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                _FullShareButton(
                  label: 'WhatsApp',
                  icon: isGuest(context)
                      ? Icons.lock_rounded
                      : Icons.chat_rounded,
                  color: const Color(0xFF1DA851),
                  busy: _sharing == 'wa_w',
                  onPressed: _sharing == null
                      ? () => _share('wa', wide: true)
                      : null,
                ),
                const SizedBox(width: 8),
              ],
              IconButton.filledTonal(
                tooltip: 'Küçült',
                onPressed: () => _setFull(false),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.fullscreen_exit_rounded),
              ),
            ],
          ),
        ),
      ],
    ),
  );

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
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AspectRatio(
                    aspectRatio: _c.value.aspectRatio,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ZoomableVideo(
                          onTap: () => _c.value.isPlaying
                              ? _c.pause()
                              : _ended
                              ? _replay()
                              : _c.play(),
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
                                      backgroundColor: Colors.white.withValues(
                                        alpha: 0.14,
                                      ),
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
                  if ((widget.storyUrl ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: _FormatPicker(
                        wide: _wide,
                        onChanged: _sharing == null
                            ? (v) => setState(() => _wide = v)
                            : null,
                      ),
                    ),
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
                                  busy: _sharing == (_wide ? 'ig_w' : 'ig'),
                                  onPressed: _sharing == null
                                      ? () => _share('ig', wide: _wide)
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
                                busy: _sharing == (_wide ? 'wa_w' : 'wa'),
                                onPressed: _sharing == null
                                    ? () => _share('wa', wide: _wide)
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Tam ekran (tam ekranda paylaşım yatay).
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
                ],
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

/// Normal ekranda paylaşım biçimi: Dikey (hikâye) / Yatay.
class _FormatPicker extends StatelessWidget {
  const _FormatPicker({required this.wide, required this.onChanged});

  final bool wide;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, IconData icon, bool value) {
      final on = wide == value;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onChanged == null || on ? null : () => onChanged!(value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 38,
            decoration: BoxDecoration(
              color: on ? kAdminAccent.withValues(alpha: 0.18) : null,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? kAdminAccent : Colors.white24),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: on ? kAdminAccent : Colors.white70),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: on ? Colors.white : Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        seg('Dikey (Hikâye)', Icons.stay_current_portrait_rounded, false),
        const SizedBox(width: 8),
        seg('Yatay', Icons.stay_current_landscape_rounded, true),
      ],
    );
  }
}

/// Tam ekranın sağ üstündeki küçük paylaşım düğmesi (yatay paylaşım).
class _FullShareButton extends StatelessWidget {
  const _FullShareButton({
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
      backgroundColor: color.withValues(alpha: 0.9),
      foregroundColor: Colors.white,
      disabledBackgroundColor: color.withValues(alpha: 0.45),
      disabledForegroundColor: Colors.white70,
    ),
    icon: busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : Icon(icon, size: 20),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
  );
}
