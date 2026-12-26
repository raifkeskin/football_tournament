import 'package:camera/camera.dart' show XFile;
import 'package:video_player/video_player.dart';

/// Web: seçilen dosyanın tarayıcı (blob) adresi.
VideoPlayerController localVideoController(XFile file) =>
    VideoPlayerController.networkUrl(Uri.parse(file.path));

/// Web'de galeri yok.
Future<bool> saveVideoToGallery(XFile file) async => false;

/// Web'de kamerayla çekim yok (yalnız dosya seçilir).
const bool canRecordVideo = false;
