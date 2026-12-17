import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Video ekranlarında ekran kaydı engeli (gol videoları, önemli anlar,
/// kesitler). Ekran görüntüsü serbest; kayıt sürerken video durur ve
/// üstü kapanır.
///
/// - iPhone: kayıt (ve ekran yansıtma) `UIScreen.isCaptured` ile fark edilir.
/// - Android 15+: `addScreenRecordingCallback` ile fark edilir.
/// - Android 14 ve altı: kayıt fark edilemiyor; video ekranı açıkken
///   FLAG_SECURE (kayıt da ekran görüntüsü de siyah çıkar).
class CaptureGuard {
  static const _ch = MethodChannel('ligmasasi/capture');

  /// Ekran şu an kaydediliyor mu (yalnız en az bir koruma açıkken güncel).
  static final captured = ValueNotifier<bool>(false);

  static int _count = 0;
  static bool _listening = false;

  static Future<void> acquire() async {
    if (kIsWeb) return;
    if (!_listening) {
      _listening = true;
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'captured' && _count > 0) {
          captured.value = call.arguments == true;
        }
      });
    }
    if (++_count != 1) return;
    try {
      final r = await _ch.invokeMethod<bool>('guard', true);
      if (_count > 0) captured.value = r ?? false;
    } catch (_) {}
  }

  static Future<void> release() async {
    if (kIsWeb || _count == 0) return;
    if (--_count != 0) return;
    captured.value = false;
    try {
      await _ch.invokeMethod<bool>('guard', false);
    } catch (_) {}
  }
}

/// Sarmalanan video ekranı açıkken kayıt engeli. Kayıt başlayınca
/// [onCaptured] (videoyu durdur) çağrılır ve ekran siyah kapakla örtülür.
class RecordGuard extends StatefulWidget {
  const RecordGuard({super.key, required this.child, this.onCaptured});

  final Widget child;
  final VoidCallback? onCaptured;

  @override
  State<RecordGuard> createState() => _RecordGuardState();
}

class _RecordGuardState extends State<RecordGuard> {
  bool _captured = CaptureGuard.captured.value;

  @override
  void initState() {
    super.initState();
    CaptureGuard.captured.addListener(_onChange);
    CaptureGuard.acquire();
  }

  @override
  void dispose() {
    CaptureGuard.captured.removeListener(_onChange);
    CaptureGuard.release();
    super.dispose();
  }

  void _onChange() {
    final v = CaptureGuard.captured.value;
    if (v == _captured || !mounted) return;
    if (v) widget.onCaptured?.call();
    setState(() => _captured = v);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (_captured)
          Positioned.fill(
            child: Material(
              color: Colors.black,
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.videocam_off_rounded,
                          size: 44,
                          color: Colors.white54,
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Ekran Kaydı Açık',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Kayıt sürerken video gösterilmez. Kaydı durdurunca '
                          'izlemeye devam edebilirsin.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white60, height: 1.35),
                        ),
                        const SizedBox(height: 18),
                        TextButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white70,
                          ),
                          child: const Text('Kapat'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
