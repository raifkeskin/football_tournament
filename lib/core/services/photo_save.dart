import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Fotoğrafı telefonun galerisine kaydeder (web'de dosya olarak indirir);
/// tarayıcı açılmaz. Sonucu [messenger] ile bildirir.
Future<void> savePhotoToGallery(
  String url,
  ScaffoldMessengerState? messenger,
) async {
  void say(String t) => messenger?.showSnackBar(SnackBar(content: Text(t)));
  try {
    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final name = 'ligmasasi_${DateTime.now().millisecondsSinceEpoch}';
    if (kIsWeb) {
      await XFile.fromData(
        res.bodyBytes,
        mimeType: 'image/jpeg',
        name: '$name.jpg',
      ).saveTo('$name.jpg');
      say('Fotoğraf indirildi.');
    } else {
      if (!await Gal.hasAccess(toAlbum: false)) {
        await Gal.requestAccess(toAlbum: false);
      }
      await Gal.putImageBytes(res.bodyBytes, name: name);
      say('Fotoğraf galeriye kaydedildi.');
    }
  } on GalException catch (e) {
    say(
      e.type == GalExceptionType.accessDenied
          ? 'Galeriye kaydetmek için fotoğraf izni gerekli.'
          : 'Kaydedilemedi: ${e.type.message}',
    );
  } catch (_) {
    say('Fotoğraf indirilemedi.');
  }
}
