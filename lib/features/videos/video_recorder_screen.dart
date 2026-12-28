import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/widgets/admin_page.dart';
import 'local_video.dart';

/// Röportaj / haber videosu çekimi (yalnız telefon): 720p, en çok
/// [maxSeconds] saniye; süre dolunca kendiliğinden durur. Çekim bitince
/// önizleme: Tekrar Çek ya da Kullan. Kullan'da video galeriye de kaydedilir
/// ve dosya döner.
class VideoRecorderScreen extends StatefulWidget {
  const VideoRecorderScreen({super.key, this.maxSeconds = 120});

  final int maxSeconds;

  static Future<XFile?> open(BuildContext context, {int maxSeconds = 120}) =>
      Navigator.of(context).push<XFile>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'VideoRecorderScreen'),
          fullscreenDialog: true,
          builder: (_) => VideoRecorderScreen(maxSeconds: maxSeconds),
        ),
      );

  @override
  State<VideoRecorderScreen> createState() => _VideoRecorderScreenState();
}

class _VideoRecorderScreenState extends State<VideoRecorderScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cams = const [];
  CameraController? _c;
  bool _front = false;
  String? _error;
  bool _starting = false;

  bool _recording = false;
  int _elapsed = 0;
  Timer? _timer;

  /// Çekilen dosya (önizleme aşaması).
  XFile? _file;
  VideoPlayerController? _preview;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _c?.dispose();
    _preview?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Arka plana geçerken çekim durur; çekilen kısım önizlemeye düşer.
      if (_recording) {
        _stop();
      } else if (_file == null) {
        final c = _c;
        _c = null;
        c?.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed &&
        _c == null &&
        _file == null) {
      _init();
    }
  }

  Future<void> _init() async {
    if (_starting) return;
    _starting = true;
    try {
      if (_cams.isEmpty) _cams = await availableCameras();
      if (_cams.isEmpty) throw CameraException('none', 'Kamera bulunamadı.');
      final want = _front
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      final cam = _cams.firstWhere(
        (c) => c.lensDirection == want,
        orElse: () => _cams.first,
      );
      final c = CameraController(
        cam,
        ResolutionPreset.high,
        enableAudio: true,
        fps: 30,
        videoBitrate: 2500000,
        audioBitrate: 128000,
      );
      await c.initialize();
      try {
        await c.prepareForVideoRecording();
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      final old = _c;
      setState(() {
        _c = c;
        _error = null;
      });
      await old?.dispose();
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = _errorText(e));
    } catch (_) {
      if (mounted) setState(() => _error = 'Kamera açılamadı.');
    } finally {
      _starting = false;
    }
  }

  String _errorText(CameraException e) {
    final code = e.code.toLowerCase();
    if (code.contains('audio')) {
      return 'Ses kaydı için mikrofon izni gerekli. Telefonun Ayarlar › '
          'Uygulamalar bölümünden izin verin.';
    }
    if (code.contains('denied') || code.contains('permission')) {
      return 'Video çekmek için kamera ve mikrofon izni gerekli. Telefonun '
          'Ayarlar › Uygulamalar bölümünden izin verin.';
    }
    return e.description ?? 'Kamera açılamadı.';
  }

  Future<void> _switch() async {
    if (_recording || _cams.length < 2) return;
    setState(() => _front = !_front);
    await _init();
  }

  Future<void> _start() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _recording) return;
    try {
      await c.startVideoRecording();
      HapticFeedback.mediumImpact();
      setState(() {
        _recording = true;
        _elapsed = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => _elapsed++);
        if (_elapsed >= widget.maxSeconds) _stop();
      });
    } on CameraException catch (e) {
      setState(() => _error = _errorText(e));
    }
  }

  Future<void> _stop() async {
    final c = _c;
    if (c == null || !_recording) return;
    _timer?.cancel();
    _timer = null;
    setState(() => _recording = false);
    try {
      final file = await c.stopVideoRecording();
      HapticFeedback.mediumImpact();
      final p = localVideoController(file);
      await p.initialize();
      await p.setLooping(true);
      if (!mounted) {
        await p.dispose();
        return;
      }
      setState(() {
        _file = file;
        _preview = p;
      });
      // Önizlemede kamera kapanır (pil, ısı).
      final old = _c;
      _c = null;
      await old?.dispose();
      await p.play();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Video kaydedilemedi. Tekrar deneyin.');
      }
    }
  }

  Future<void> _retake() async {
    final p = _preview;
    setState(() {
      _file = null;
      _preview = null;
      _elapsed = 0;
    });
    await p?.dispose();
    await _init();
  }

  Future<void> _use() async {
    final f = _file;
    if (f == null || _saving) return;
    setState(() => _saving = true);
    await _preview?.pause();
    await saveVideoToGallery(f);
    if (mounted) Navigator.of(context).pop(f);
  }

  static String _mmss(int s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: _file != null ? _previewView() : _cameraView()),
    );
  }

  Widget _topBar({Widget? center}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Kapat',
          onPressed: _recording ? null : () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
        ),
        Expanded(child: Center(child: center ?? const SizedBox.shrink())),
        const SizedBox(width: 48),
      ],
    ),
  );

  Widget _cameraView() {
    final c = _c;
    final left = widget.maxSeconds - _elapsed;
    return Column(
      children: [
        _topBar(
          center: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _recording
                  ? const Color(0xFFDC2626)
                  : Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              _recording
                  ? '● ${_mmss(_elapsed)} / ${_mmss(widget.maxSeconds)}'
                  : 'En çok ${widget.maxSeconds ~/ 60} dakika',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: _error != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_off_rounded,
                          color: Colors.white54,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: _init,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                          ),
                          child: const Text('Tekrar Dene'),
                        ),
                      ],
                    ),
                  )
                : c == null || !c.value.isInitialized
                ? const CircularProgressIndicator(color: Colors.white)
                : CameraPreview(c),
          ),
        ),
        if (_recording && left <= 10)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '$left sn kaldı',
              style: const TextStyle(
                color: Color(0xFFFCA5A5),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox(width: 52),
              Semantics(
                button: true,
                label: _recording ? 'Çekimi bitir' : 'Çekime başla',
                child: GestureDetector(
                  onTap: c == null ? null : (_recording ? _stop : _start),
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                    ),
                    alignment: Alignment.center,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: _recording ? 30 : 60,
                      height: _recording ? 30 : 60,
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(
                          _recording ? 6 : 30,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                height: 52,
                child: _cams.length > 1
                    ? IconButton(
                        tooltip: 'Kamerayı değiştir',
                        onPressed: _recording ? null : _switch,
                        icon: const Icon(
                          Icons.cameraswitch_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                        disabledColor: Colors.white24,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _previewView() {
    final p = _preview!;
    return Column(
      children: [
        _topBar(
          center: Text(
            'Önizleme · ${_mmss(p.value.duration.inSeconds)}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: () => p.value.isPlaying ? p.pause() : p.play(),
            child: Center(
              child: AspectRatio(
                aspectRatio: p.value.aspectRatio,
                child: VideoPlayer(p),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _retake,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('Tekrar Çek'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _use,
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    icon: _saving
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kAdminOnAccent,
                            ),
                          )
                        : const Icon(Icons.check_rounded),
                    label: const Text('Kullan'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
