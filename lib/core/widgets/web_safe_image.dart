import 'package:flutter/widgets.dart';

import 'web_safe_image_stub.dart'
    if (dart.library.html) 'web_safe_image_web.dart';

/// Görseli belleğe önceden yükler: sonra çizilen [WebSafeImage] ilk karede
/// hazır görünür (geç oturan logo yok). Yüklenemezse sessizce geçer.
Future<void> precacheWebSafeImage(BuildContext context, String url) {
  final u = url.trim();
  if (u.isEmpty) return Future<void>.value();
  return precacheWebSafeImageImpl(context, u);
}

final Map<String, double> _aspects = {};
final Map<String, Future<double?>> _aspectJobs = {};

/// Daha önce okunmuş en/boy oranı (genişlik / yükseklik); yoksa null.
double? webSafeImageAspectCached(String url) => _aspects[url.trim()];

/// Görselin en/boy oranını okur (görsel önbelleğe de girer). Okunamazsa
/// (ör. web'de izin yok) null.
Future<double?> webSafeImageAspect(String url) {
  final u = url.trim();
  if (u.isEmpty) return Future.value(null);
  final known = _aspects[u];
  if (known != null) return Future.value(known);
  return _aspectJobs[u] ??= () async {
    try {
      final r = await webSafeImageAspectImpl(u);
      if (r != null && r > 0) _aspects[u] = r;
      return r;
    } catch (_) {
      return null;
    } finally {
      _aspectJobs.remove(u);
    }
  }();
}

class WebSafeImage extends StatelessWidget {
  const WebSafeImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.isCircle = false,
    this.fallbackIconSize,
    this.alignment = Alignment.center,
  });

  /// Kırpılan (cover) görselde hangi kısmın görüneceği.
  final Alignment alignment;

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final bool isCircle;
  final double? fallbackIconSize;

  @override
  Widget build(BuildContext context) {
    return buildWebSafeImage(
      context,
      url: url,
      width: width,
      height: height,
      fit: fit,
      borderRadius: borderRadius,
      isCircle: isCircle,
      fallbackIconSize: fallbackIconSize,
      alignment: alignment,
    );
  }
}
