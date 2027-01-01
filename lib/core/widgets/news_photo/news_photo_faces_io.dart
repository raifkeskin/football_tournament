import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'news_photo.dart';

/// Haber fotoğrafındaki yüzler (cihazda, ML Kit). Fotoğraf görselin
/// zaten indirdiği disk önbelleğinden okunur: ikinci kez indirilmez.
/// Android ve iOS dışında null.
Future<NewsPhotoFaces?> detectNewsPhotoFaces(String url) async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final file = await DefaultCacheManager().getSingleFile(url);
  final bytes = await file.readAsBytes();
  // Piksel boyutu (yüz kutuları buna göre orana çevrilir).
  final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buf);
  var w = desc.width.toDouble(), h = desc.height.toDouble();
  desc.dispose();
  buf.dispose();
  if (w <= 0 || h <= 0) return null;

  final detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      // Takım fotoğrafında yüzler küçük.
      minFaceSize: 0.02,
    ),
  );
  try {
    final faces = await detector.processImage(
      InputImage.fromFilePath(file.path),
    );
    final boxes = [for (final f in faces) f.boundingBox];
    if (boxes.isEmpty) return NewsPhotoFaces.none;
    // Fotoğraf döndürülmüş (EXIF) olabilir: kutular sığmıyorsa boyutlar
    // yer değiştirir.
    final maxR = boxes.map((b) => b.right).reduce((a, b) => a > b ? a : b);
    final maxB = boxes.map((b) => b.bottom).reduce((a, b) => a > b ? a : b);
    if ((maxR > w * 1.02 || maxB > h * 1.02) &&
        maxR <= h * 1.02 &&
        maxB <= w * 1.02) {
      final t = w;
      w = h;
      h = t;
    }
    if (maxR > w * 1.02 || maxB > h * 1.02) return null;
    return NewsPhotoFaces.fromBoxes(boxes, w, h);
  } finally {
    await detector.close();
  }
}
