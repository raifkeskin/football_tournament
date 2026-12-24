import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import 'cutout_compose.dart';
import 'cutout_maker_stub.dart'
    if (dart.library.io) 'cutout_maker_io.dart'
    as maker;

enum CutoutAction { save, retake, recrop }

class CutoutDecision {
  const CutoutDecision(this.action, {this.cutout});

  final CutoutAction action;

  /// Kaydedilecek dekupe (192×240 PNG); dekupesiz kayıtta null.
  final Uint8List? cutout;
}

bool get instantCutoutSupported => maker.cutoutSupported;

/// Android: dekupe modelini kamera açılırken indirtmeye başlar.
void warmUpInstantCutout() => maker.warmUpCutout();

/// Çekimden hemen sonra: dekupe çıktı mı, fotoğraf profil standardına uygun
/// mu? Kullanıcı o an tekrar çekebilir. Kapatılırsa null.
Future<CutoutDecision?> showCutoutCheck(
  BuildContext context, {
  required Uint8List jpeg,
  required String name,
  required bool isAdmin,
  bool fromGallery = false,
}) {
  return Navigator.of(context).push<CutoutDecision>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          _CutoutCheckScreen(
            jpeg: jpeg,
            name: name,
            isAdmin: isAdmin,
            fromGallery: fromGallery,
          ),
    ),
  );
}

class _CutoutCheckScreen extends StatefulWidget {
  const _CutoutCheckScreen({
    required this.jpeg,
    required this.name,
    required this.isAdmin,
    this.fromGallery = false,
  });

  final Uint8List jpeg;
  final String name;
  final bool isAdmin;

  /// Galeriden seçildiyse "TEKRAR SEÇ" (galeri yeniden açılır).
  final bool fromGallery;

  @override
  State<_CutoutCheckScreen> createState() => _CutoutCheckScreenState();
}

const _ok = Color(0xFF22C55E);

class _CutoutCheckScreenState extends State<_CutoutCheckScreen> {
  InstantCutout? _r;
  String _status = 'Arka plan ayrılıyor…';

  @override
  void initState() {
    super.initState();
    maker
        .makeInstantCutout(
          widget.jpeg,
          onStatus: (s) {
            if (mounted) setState(() => _status = s);
          },
        )
        .then((r) {
          if (mounted) setState(() => _r = r);
        });
  }

  void _done(CutoutAction a, {Uint8List? cutout}) =>
      Navigator.of(context).pop(CutoutDecision(a, cutout: cutout));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Fotoğraf kontrolü'),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  Text(
                    widget.name,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _panel(
                          'FOTOĞRAF',
                          Image.memory(widget.jpeg, fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _panel('DİZİLİŞTE', _pitch())),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _verdict(),
                  const SizedBox(height: 12),
                  ..._checks(),
                ],
              ),
            ),
            _buttons(),
          ],
        ),
      ),
    );
  }

  Widget _panel(String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: kAdminMuted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 6),
      AspectRatio(
        aspectRatio: 7 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: child,
        ),
      ),
    ],
  );

  /// Dekupenin dizilişteki görünümü: çim zemin, ayak altı halkası.
  Widget _pitch() {
    final r = _r;
    final png = r?.png;
    Widget inner;
    if (r == null) {
      inner = Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: kAdminAccent,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    } else if (png != null) {
      inner = Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: 10,
            child: Container(
              width: 92,
              height: 20,
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: const BorderRadius.all(
                  Radius.elliptical(46, 10),
                ),
                border: Border.all(color: kAdminAccent, width: 2.5),
              ),
            ),
          ),
          Positioned.fill(
            top: 14,
            bottom: 18,
            child: Image.memory(
              png,
              fit: BoxFit.contain,
              alignment: Alignment.bottomCenter,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ],
      );
    } else {
      final unavailable = r.unavailable;
      inner = Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                unavailable
                    ? Icons.schedule_rounded
                    : Icons.person_off_rounded,
                color: unavailable ? Colors.white70 : kAdminDanger,
                size: 36,
              ),
              const SizedBox(height: 8),
              Text(
                unavailable ? 'Dekupe sonra hazırlanır' : 'Dekupe olmadı',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment(0, -0.6),
          colors: [
            Color(0xFF166534),
            Color(0xFF166534),
            Color(0xFF15803D),
            Color(0xFF15803D),
          ],
          stops: [0, 0.5, 0.5, 1],
          tileMode: TileMode.repeated,
        ),
      ),
      child: inner,
    );
  }

  Widget _verdict() {
    final r = _r;
    final (Color tone, IconData? icon, String title, String sub) = r == null
        ? (
            kAdminMuted,
            null,
            'Kontrol ediliyor…',
            'Arka plan ayrılıyor; yüz ve kadraj denetleniyor.',
          )
        : r.png != null && r.issues.isEmpty
        ? (
            _ok,
            Icons.check_circle_rounded,
            'Fotoğraf uygun',
            'Dekupe hazır; dizilişte böyle görünecek.',
          )
        : r.png != null
        ? (
            kAdminAmber,
            Icons.error_rounded,
            'Dekupe hazır, uyarılar var',
            'Uyarıları düzeltmek için tekrar çekebilir ya da böyle '
                'kaydedebilirsin.',
          )
        : r.fail != null
        ? (
            kAdminDanger,
            Icons.cancel_rounded,
            r.blocks ? 'Fotoğraf kullanılamaz' : 'Dekupe olmadı',
            r.fail!,
          )
        : (
            Colors.white70,
            Icons.schedule_rounded,
            'Dekupe şu an denetlenemedi',
            'Fotoğraf kaydedilir; dekupe sonra hazırlanır.',
          );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            height: 30,
            child: icon == null
                ? Padding(
                    padding: const EdgeInsets.all(4),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: tone,
                    ),
                  )
                : Icon(icon, color: tone, size: 30),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: tone == Colors.white70 ? Colors.white : tone,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _checks() {
    final r = _r;
    if (r == null) return const [];
    final rows = <Widget>[];
    if (r.blocks) {
      rows.add(_row(Icons.close_rounded, kAdminDanger, r.issues.first));
      return rows;
    }
    rows.add(_row(Icons.check_rounded, _ok, 'Tek kişi, yüz bulundu'));
    if (r.issues.isEmpty) {
      rows.add(_row(Icons.check_rounded, _ok, 'Kadraj ve bakış uygun'));
    } else {
      for (final i in r.issues) {
        rows.add(_row(Icons.priority_high_rounded, kAdminAmber, i));
      }
    }
    rows.add(
      r.png != null
          ? _row(Icons.check_rounded, _ok, 'Arka plan ayrıldı (dekupe)')
          : r.unavailable
          ? _row(
              Icons.remove_rounded,
              kAdminMuted,
              'Dekupe bu cihazda şu an denetlenemedi',
            )
          : _row(Icons.close_rounded, kAdminDanger, 'Arka plan ayrılamadı'),
    );
    return rows;
  }

  Widget _row(IconData icon, Color color, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 15),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, height: 1.3),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buttons() {
    final r = _r;
    final failed = r != null && r.png == null && !r.unavailable;
    final canSave = r != null && (!failed || !r.blocks || widget.isAdmin);
    final retake = failed
        ? FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kAdminAccent,
              foregroundColor: kAdminOnAccent,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _done(CutoutAction.retake),
            icon: Icon(
              widget.fromGallery
                  ? Icons.photo_library_outlined
                  : Icons.camera_alt_rounded,
            ),
            label: Text(
              widget.fromGallery ? 'TEKRAR SEÇ' : 'TEKRAR ÇEK',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          )
        : OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _done(CutoutAction.retake),
            icon: Icon(
              widget.fromGallery
                  ? Icons.photo_library_outlined
                  : Icons.camera_alt_rounded,
            ),
            label: Text(
              widget.fromGallery ? 'TEKRAR SEÇ' : 'TEKRAR ÇEK',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failed)
            retake
          else
            Row(
              children: [
                Expanded(child: retake),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: r == null
                        ? null
                        : () => _done(CutoutAction.save, cutout: r.png),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text(
                      'KAYDET',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: () => _done(CutoutAction.recrop),
                child: const Text(
                  'Kadrajı düzenle',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              if (failed && canSave)
                TextButton(
                  onPressed: () => _done(CutoutAction.save),
                  child: Text(
                    r.blocks ? 'Yine de kaydet' : 'Dekupesiz kaydet',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
