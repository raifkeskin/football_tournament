import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../../../core/widgets/photo_standard/face_detect_io.dart';
import '../../../core/widgets/photo_standard/photo_standard.dart';
import 'cutout_compose.dart';

/// Anlık dekupe (telefonda, fotoğraf cihazdan çıkmaz): Android'de ML Kit
/// kişi ayırma (Google Play hizmetleri; model ilk kullanımda iner), iOS'ta
/// Apple Vision (ios/Runner/AppDelegate.swift → PersonMask).
bool get cutoutSupported => Platform.isAndroid || Platform.isIOS;

const _ios = MethodChannel('ligmasasi/cutout');

/// Maskeyi çıkaran ve yüzü bulan kopya en çok bu kadar (hız; dekupe
/// 192×240 olduğundan yeterli).
const _workSide = 720;

bool _warmed = false;

/// Android: modeli önceden indirtmek için küçük bir deneme (kamera açılırken;
/// çekim bitene dek hazır olur). Hata önemsizdir.
Future<void> warmUpCutout() async {
  if (!Platform.isAndroid || _warmed) return;
  _warmed = true;
  try {
    final tiny = img.encodeJpg(img.Image(width: 32, height: 32));
    await _androidMask(Uint8List.fromList(tiny), 32, 32);
  } catch (_) {}
}

class _NotReady implements Exception {}

Future<InstantCutout> makeInstantCutout(
  Uint8List jpeg, {
  void Function(String status)? onStatus,
}) async {
  try {
    final head = img.JpegDecoder().startDecode(jpeg);
    final fw = head?.width ?? 0, fh = head?.height ?? 0;
    if (fw <= 0 || fh <= 0) return const InstantCutout(unavailable: true);

    // Çalışma kopyası.
    var small = jpeg;
    final long = math.max(fw, fh);
    if (long > _workSide) {
      try {
        small = await FlutterImageCompress.compressWithList(
          jpeg,
          minWidth: (fw * _workSide / long).round(),
          minHeight: (fh * _workSide / long).round(),
          quality: 92,
        );
      } catch (_) {
        small = jpeg;
      }
    }
    final sHead = img.JpegDecoder().startDecode(small);
    final sw = sHead?.width ?? fw, sh = sHead?.height ?? fh;
    final scale = fw / sw;

    // Yüz ve profil standardı (asıl boyuta göre).
    final faces = await detectFaces(small) ?? const <PhotoFace>[];
    final full = [
      for (final f in faces)
        PhotoFace(
          Rect.fromLTWH(
            f.box.left * scale,
            f.box.top * scale,
            f.box.width * scale,
            f.box.height * scale,
          ),
          roll: f.roll,
          yaw: f.yaw,
          leftEyeOpen: f.leftEyeOpen,
          rightEyeOpen: f.rightEyeOpen,
        ),
    ];
    final issues = portraitIssues(full, Size(fw.toDouble(), fh.toDouble()));
    if (PhotoStandard.blocks(issues)) {
      return InstantCutout(fail: issues.first, issues: issues, blocks: true);
    }
    final face = faces.reduce((a, b) => a.box.width >= b.box.width ? a : b);

    // Kişi maskesi.
    (Uint8List, int, int)? mask;
    for (var attempt = 0; ; attempt++) {
      try {
        mask = Platform.isIOS
            ? await _iosMask(small)
            : await _androidMask(small, sw, sh);
        break;
      } on _NotReady {
        // Android: model iniyor (ilk kullanım).
        if (attempt >= 7) return InstantCutout(unavailable: true, issues: issues);
        onStatus?.call('Dekupe hazırlanıyor (ilk kullanım)…');
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    if (mask == null) return InstantCutout(unavailable: true, issues: issues);

    final out = await compute(
      composeCutout,
      CutoutInput(
        jpeg: small,
        mask: mask.$1,
        maskW: mask.$2,
        maskH: mask.$3,
        face: [face.box.left, face.box.top, face.box.width, face.box.height],
        srcScale: scale,
      ),
    );
    return InstantCutout(png: out.png, fail: out.fail, issues: issues);
  } catch (e) {
    debugPrint('Anlık dekupe yapılamadı: $e');
    return const InstantCutout(unavailable: true);
  }
}

/// Bütün görselin kişi maskesi (0–255; iOS'ta boyut farklı olabilir):
/// Kapışma görselinin arka planını silmek için. Kişi yoksa, desteklenmiyorsa
/// ya da çıkarılamazsa null. [w]×[h] görselin boyutu (Android maskesi bu
/// boyutta gelir).
Future<(Uint8List, int, int)?> personMask(
  Uint8List bytes,
  int w,
  int h, {
  void Function(String status)? onStatus,
}) async {
  for (var attempt = 0; ; attempt++) {
    try {
      final m = Platform.isIOS
          ? await _iosMask(bytes)
          : await _androidMask(bytes, w, h);
      if (m == null || m.$2 <= 0 || m.$3 <= 0 || m.$1.isEmpty) return null;
      return m;
    } on _NotReady {
      // Android: model iniyor (ilk kullanım).
      if (attempt >= 7) return null;
      onStatus?.call('Hazırlanıyor (ilk kullanım)…');
      await Future<void>.delayed(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('Kişi maskesi çıkarılamadı: $e');
      return null;
    }
  }
}

/// En büyük yüzün kutusu [sol, üst, genişlik, yükseklik] (piksel); yüz
/// yoksa ya da bulunamazsa null (önden dekupe hizası için).
Future<List<double>?> largestFaceBox(Uint8List jpeg) async {
  try {
    final faces = await detectFaces(jpeg);
    if (faces == null || faces.isEmpty) return null;
    final f = faces.reduce((a, b) => a.box.width >= b.box.width ? a : b);
    return [f.box.left, f.box.top, f.box.width, f.box.height];
  } catch (_) {
    return null;
  }
}

Future<(Uint8List, int, int)?> _iosMask(Uint8List jpeg) async {
  final r = await _ios.invokeMapMethod<String, dynamic>('personMask', {
    'bytes': jpeg,
  });
  if (r == null) return null;
  final w = (r['w'] as num?)?.toInt() ?? 0, h = (r['h'] as num?)?.toInt() ?? 0;
  final m = r['mask'];
  // Kişi yoksa boş maske: "ayrılamadı" denir.
  if (w <= 0 || h <= 0 || m is! Uint8List) return (Uint8List(0), 0, 0);
  return (m, w, h);
}

Future<(Uint8List, int, int)?> _androidMask(Uint8List jpeg, int w, int h) async {
  final dir = await getTemporaryDirectory();
  final file = File(
    '${dir.path}/cutout_${DateTime.now().microsecondsSinceEpoch}.jpg',
  );
  await file.writeAsBytes(jpeg, flush: true);
  final seg = SubjectSegmenter(
    options: SubjectSegmenterOptions(
      enableForegroundBitmap: false,
      enableForegroundConfidenceMask: true,
      enableMultipleSubjects: SubjectResultOptions(
        enableConfidenceMask: false,
        enableSubjectBitmap: false,
      ),
    ),
  );
  try {
    final res = await seg.processImage(InputImage.fromFilePath(file.path));
    final m = res.foregroundConfidenceMask;
    if (m == null || m.isEmpty) return (Uint8List(0), 0, 0);
    if (m.length != w * h) return null;
    final out = Uint8List(m.length);
    for (var i = 0; i < m.length; i++) {
      final v = (m[i] * 255).round();
      out[i] = v < 0 ? 0 : (v > 255 ? 255 : v);
    }
    return (out, w, h);
  } on PlatformException catch (e) {
    final msg = '${e.message ?? ''} ${e.code}'.toLowerCase();
    if (msg.contains('download') || msg.contains('waiting')) throw _NotReady();
    rethrow;
  } finally {
    await seg.close();
    try {
      await file.delete();
    } catch (_) {}
  }
}
