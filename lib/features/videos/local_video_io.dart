import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:gal/gal.dart';
import 'package:video_player/video_player.dart';

/// Yerel video dosyasının oynatıcısı.
VideoPlayerController localVideoController(XFile file) =>
    VideoPlayerController.file(File(file.path));

/// Videoyu telefonun galerisine kaydeder (izin gerekirse ister). Hata
/// fırlatmaz; kaydedemezse false.
Future<bool> saveVideoToGallery(XFile file) async {
  try {
    if (!await Gal.hasAccess()) await Gal.requestAccess();
    await Gal.putVideo(file.path);
    return true;
  } catch (_) {
    return false;
  }
}

/// Telefonda kamerayla çekim yapılabilir.
const bool canRecordVideo = true;
