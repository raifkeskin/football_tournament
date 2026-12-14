import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'share_log.dart';

/// Görseli telefondaki Instagram uygulamasında açar: hikâye düzenleyicisi
/// (müzik, çıkartma) ya da gönderi ekranı (açıklama). Paylaşım Instagram'da o
/// an açık olan hesaptan yapılır. Android (MainActivity.kt) ve iOS
/// (AppDelegate.swift); web'de [isAvailable] false döner. iOS'ta hikâye için
/// Facebook App ID gerekir, yoksa gönderi yolu açılır.
class InstagramShare {
  InstagramShare._();

  static const _channel = MethodChannel('ligmasasi/instagram');

  /// Meta uygulamasının (LigMasasi Yayın) Facebook App ID'si; Instagram
  /// hikâye paylaşımında kaynağı belirtir. Boşsa gönderilmez.
  static const _facebookAppId = '2164236947498221';

  static Future<bool>? _available;

  /// Instagram yüklü mü (bir kez sorulur).
  static Future<bool> isAvailable() {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return Future.value(false);
    }
    return _available ??= _channel
        .invokeMethod<bool>('isInstalled')
        .then((v) => v ?? false)
        .catchError((_) => false);
  }

  /// PNG'yi Instagram'da açar; açılamazsa false.
  static Future<bool> share(Uint8List png, {required bool story}) async {
    final ok = await _channel.invokeMethod<bool>('share', {
      'bytes': png,
      'story': story,
      'appId': _facebookAppId,
    });
    if (ok == true) ShareLog.hit('instagram');
    return ok ?? false;
  }

  /// Birden çok görseli (ilk afiş, en çok 10) Instagram'da çoklu gönderi
  /// olarak açar. Android: gönderi ekranı hepsiyle açılır ('feed'); çoklu
  /// görseli alan gönderi ekranı yoksa açılmaz ('none'). iOS: görseller
  /// Fotoğraflar'a kaydedilir, Instagram afişle açılır ('gallery').
  /// Açılamazsa 'none'.
  static Future<String> shareMany(List<Uint8List> images) async {
    final r = await _channel.invokeMethod<Object?>('shareMany', {
      'images': images,
    });
    final out = r is String ? r : (r == true ? 'gallery' : 'none');
    if (out != 'none') ShareLog.hit('instagram');
    return out;
  }

  /// MP4'ü Instagram'da açar (hikâyede arka plan videosu); açılamazsa false.
  static Future<bool> shareVideo(Uint8List mp4, {required bool story}) async {
    final ok = await _channel.invokeMethod<bool>('share', {
      'bytes': mp4,
      'story': story,
      'appId': _facebookAppId,
      'video': true,
    });
    if (ok == true) ShareLog.hit('instagram');
    return ok ?? false;
  }
}
