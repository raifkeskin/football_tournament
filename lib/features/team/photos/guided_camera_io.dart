import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

import '../../../core/widgets/admin_page.dart';

/// Kılavuzlu kamera (telefon): ekranda baş-omuz çerçevesi; kamera
/// görüntüsünde yüz anlık bulunur ve "yaklaş / uzaklaş / düz baksın"
/// diye yönlendirilir, uygun olunca çerçeve yeşile döner. Çekilen fotoğraf
/// dik çevrilmiş JPEG olarak döner (kadraj ekranı ayrıca açılır). Görüntü
/// telefondan çıkmaz; yalnız seçilen fotoğraf yüklenir.
Future<Uint8List?> openGuidedCamera(
  BuildContext context, {
  required String name,
}) => Navigator.of(context).push<Uint8List>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _GuidedCameraScreen(name: name),
  ),
);

/// Telefonda kamera var (web'de yok; orada galeriden seçilir).
const bool guidedCameraSupported = true;

enum _Hint { starting, noFace, many, closer, farther, straight, upright, ready }

class _GuidedCameraScreen extends StatefulWidget {
  const _GuidedCameraScreen({required this.name});

  final String name;

  @override
  State<_GuidedCameraScreen> createState() => _GuidedCameraScreenState();
}

class _GuidedCameraScreenState extends State<_GuidedCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  CameraDescription? _camera;
  bool _front = false;
  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.08,
    ),
  );
  bool _busy = false;
  bool _starting = false;
  bool _shooting = false;
  bool _closed = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  _Hint _hint = _Hint.starting;
  String? _error;

  static const _green = Color(0xFF22C55E);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _stop(rebuild: false);
    _detector.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed || _shooting) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stop();
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      _start();
    }
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'Kamera yok');
      final want = _front
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      final cam = cams.firstWhere(
        (c) => c.lensDirection == want,
        orElse: () => cams.first,
      );
      final c = CameraController(
        cam,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await c.initialize();
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      final state = WidgetsBinding.instance.lifecycleState;
      if (!mounted || _closed || state != AppLifecycleState.resumed) {
        await c.dispose();
        return;
      }
      _camera = cam;
      setState(() {
        _controller = c;
        _error = null;
        _hint = _Hint.starting;
      });
      await c.startImageStream(_onFrame);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.code.contains('Access')
            ? 'Kamera izni verilmedi. Telefon ayarlarından Lig Masası için '
                  'kamera iznini açın.'
            : 'Kamera açılamadı.',
      );
    } catch (_) {
      if (mounted) setState(() => _error = 'Kamera açılamadı.');
    } finally {
      _starting = false;
    }
  }

  /// Önizleme önce ekrandan kaldırılır, sonra kamera kapatılır.
  Future<void> _stop({bool rebuild = true}) async {
    final c = _controller;
    if (c == null) return;
    if (rebuild && mounted) {
      setState(() => _controller = null);
      await WidgetsBinding.instance.endOfFrame;
    } else {
      _controller = null;
    }
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    try {
      await c.dispose();
    } catch (_) {}
  }

  Future<void> _switchCamera() async {
    if (_starting || _shooting) return;
    _front = !_front;
    await _stop();
    await _start();
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _shooting || _closed) return;
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds < 200) return;
    _busy = true;
    _last = now;
    try {
      final input = _inputImage(image);
      if (input == null) return;
      final faces = await _detector.processImage(input);
      final h = _evaluate(faces, image);
      if (mounted && h != _hint) setState(() => _hint = h);
    } catch (_) {
      // Tek kare işlenemedi; sonraki kare denenir.
    } finally {
      _busy = false;
    }
  }

  /// Telefonun yönünden bağımsız ölçüler: yüz sayısı, yüzün görüntüye
  /// oranı (yüz kutusu kareye yakın; uzun kenara göre) ve baş açıları.
  _Hint _evaluate(List<Face> faces, CameraImage image) {
    if (faces.isEmpty) return _Hint.noFace;
    double side(Face f) =>
        math.max(f.boundingBox.width, f.boundingBox.height).toDouble();
    final sorted = [...faces]..sort((a, b) => side(b).compareTo(side(a)));
    final main = sorted.first;
    // Arkadaki küçük yüzler sayılmaz; yakın boyda ikinci yüz varsa kalabalık.
    if (sorted.length > 1 && side(sorted[1]) > side(main) * 0.6) {
      return _Hint.many;
    }
    final longSide = math.max(image.width, image.height).toDouble();
    final ratio = side(main) / longSide;
    if (ratio < 0.17) return _Hint.closer;
    if (ratio > 0.40) return _Hint.farther;
    if ((main.headEulerAngleY ?? 0).abs() > 15) return _Hint.straight;
    if ((main.headEulerAngleZ ?? 0).abs() > 12) return _Hint.upright;
    return _Hint.ready;
  }

  static const _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  InputImage? _inputImage(CameraImage image) {
    final cam = _camera;
    final c = _controller;
    if (cam == null || c == null) return null;
    final sensor = cam.sensorOrientation;
    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(sensor);
    } else {
      final dev = _orientations[c.value.deviceOrientation] ?? 0;
      final deg = cam.lensDirection == CameraLensDirection.front
          ? (sensor + dev) % 360
          : (sensor - dev + 360) % 360;
      rotation = InputImageRotationValue.fromRawValue(deg);
    }
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (rotation == null || format == null || image.planes.length != 1) {
      return null;
    }
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _shoot() async {
    final c = _controller;
    if (c == null || _shooting || !c.value.isInitialized) return;
    setState(() => _shooting = true);
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final file = await c.takePicture();
      final raw = await file.readAsBytes();
      HapticFeedback.mediumImpact();
      // Dik çevrilmiş, en çok 1600 piksel JPEG (telefona göre değişen yön
      // bilgisine bağlı kalmaz).
      final upright = await compute(_uprightJpeg, raw);
      await _stop();
      if (mounted) Navigator.of(context).pop(upright ?? raw);
    } catch (_) {
      if (!mounted) return;
      setState(() => _shooting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fotoğraf çekilemedi, tekrar deneyin.')),
      );
      try {
        if (!c.value.isStreamingImages) await c.startImageStream(_onFrame);
      } catch (_) {}
    }
  }

  (String, Color) get _hintText => switch (_hint) {
    _Hint.starting => ('Kamera hazırlanıyor…', Colors.white),
    _Hint.noFace => ('Yüzü çerçeveye getir', Colors.white),
    _Hint.many => ('Karede tek kişi olmalı', const Color(0xFFFBBF24)),
    _Hint.closer => ('Biraz yaklaş', const Color(0xFFFBBF24)),
    _Hint.farther => (
      'Biraz uzaklaş · omuzlar da görünsün',
      const Color(0xFFFBBF24),
    ),
    _Hint.straight => ('Kameraya düz baksın', const Color(0xFFFBBF24)),
    _Hint.upright => ('Başını dik tutsun', const Color(0xFFFBBF24)),
    _Hint.ready => ('Hazır · çekebilirsin', _green),
  };

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ready = _hint == _Hint.ready;
    final (text, color) = _hintText;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (c != null && c.value.isInitialized)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: c.value.previewSize?.height ?? 1,
                height: c.value.previewSize?.width ?? 1,
                child: CameraPreview(c),
              ),
            )
          else if (_error == null)
            const Center(child: CircularProgressIndicator(color: _green)),
          if (_error == null)
            IgnorePointer(
              child: CustomPaint(
                painter: _GuidePainter(color: ready ? _green : Colors.white),
              ),
            ),
          if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Kapat',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          widget.name,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 6),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kamerayı çevir',
                        icon: const Icon(
                          Icons.cameraswitch_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                        onPressed: _switchCamera,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                if (_error == null)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: color.withValues(alpha: 0.8)),
                    ),
                    child: Text(
                      text,
                      style: TextStyle(
                        color: color,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                const Spacer(),
                if (_error == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      'Formayla, baş ve omuzlar çerçevede; düz zemin önünde.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                if (_error == null)
                  Semantics(
                    button: true,
                    label: 'Fotoğrafı çek',
                    child: GestureDetector(
                      onTap: _shoot,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 78,
                        height: 78,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ready ? _green : Colors.white,
                            width: 5,
                          ),
                        ),
                        padding: const EdgeInsets.all(5),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _shooting
                                ? Colors.white38
                                : (ready ? _green : Colors.white),
                          ),
                          child: _shooting
                              ? const Padding(
                                  padding: EdgeInsets.all(18),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: kAdminBg,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 22),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ekranın ortasında vesikalık (7:9) çerçeve; dışı karartılır, içinde baş
/// oval kılavuzu ve omuz çizgisi.
class _GuidePainter extends CustomPainter {
  const _GuidePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.78;
    final h = w * 9 / 7;
    final frame = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.47),
      width: w,
      height: h,
    );
    final rr = RRect.fromRectAndRadius(frame, const Radius.circular(18));
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rr);
    canvas.drawPath(outside, Paint()..color = const Color(0x8C000000));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = color;
    canvas.drawRRect(rr, stroke);
    // Baş: çerçevenin üst yarısında oval; omuzlar: altta yay.
    final head = Rect.fromCenter(
      center: Offset(frame.center.dx, frame.top + h * 0.36),
      width: w * 0.46,
      height: h * 0.44,
    );
    final guide = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color.withValues(alpha: 0.85);
    canvas.drawOval(head, guide);
    final shoulders = Path()
      ..moveTo(frame.left + w * 0.08, frame.bottom - h * 0.02)
      ..quadraticBezierTo(
        frame.left + w * 0.1,
        head.bottom + h * 0.07,
        frame.center.dx - w * 0.16,
        head.bottom + h * 0.035,
      )
      ..moveTo(frame.right - w * 0.08, frame.bottom - h * 0.02)
      ..quadraticBezierTo(
        frame.right - w * 0.1,
        head.bottom + h * 0.07,
        frame.center.dx + w * 0.16,
        head.bottom + h * 0.035,
      );
    canvas.drawPath(shoulders, guide);
  }

  @override
  bool shouldRepaint(covariant _GuidePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Kameradan gelen JPEG'i dik çevirir ve en çok 1600 piksele indirir.
Uint8List? _uprightJpeg(Uint8List raw) {
  try {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return null;
    var im = img.bakeOrientation(decoded);
    final longSide = math.max(im.width, im.height);
    if (longSide > 1600) {
      im = im.width >= im.height
          ? img.copyResize(im, width: 1600)
          : img.copyResize(im, height: 1600);
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: 90));
  } catch (_) {
    return null;
  }
}
