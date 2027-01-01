import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

final Map<String, String> _viewTypeByKey = {};

Widget buildWebSafeImage(
  BuildContext context, {
  required String url,
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  BorderRadius? borderRadius,
  bool isCircle = false,
  double? fallbackIconSize,
  Alignment alignment = Alignment.center,
}) {
  final trimmed = url.trim();
  final fallback = Icon(
    Icons.shield,
    color: Colors.grey,
    size: fallbackIconSize,
  );

  if (trimmed.isEmpty) {
    return SizedBox(
      width: width,
      height: height,
      child: Center(child: fallback),
    );
  }

  // Önce normal (tuvale çizilen) resim: Supabase depolaması ve Wikimedia
  // CORS'a izin verir. Gömülü HTML resim (platform view) yalnızca bu
  // yüklenemezse kullanılır; çok sayıda platform view'da Flutter yarı saydam
  // zeminleri resmin üstüne çizip logoları soluk gösterebiliyor.
  Widget htmlFallback() => _htmlImage(
    trimmed,
    width: width,
    height: height,
    fit: fit,
    borderRadius: borderRadius,
    isCircle: isCircle,
    fallback: fallback,
    alignment: alignment,
  );

  Widget image = Image.network(
    trimmed,
    width: width,
    height: height,
    fit: fit,
    alignment: alignment,
    errorBuilder: (_, _, _) => htmlFallback(),
  );
  if (isCircle) {
    image = ClipOval(child: image);
  } else if (borderRadius != null) {
    image = ClipRRect(borderRadius: borderRadius, child: image);
  }
  return SizedBox(width: width, height: height, child: image);
}

Widget _htmlImage(
  String trimmed, {
  required double? width,
  required double? height,
  required BoxFit fit,
  required BorderRadius? borderRadius,
  required bool isCircle,
  required Widget fallback,
  Alignment alignment = Alignment.center,
}) {
  final fitCss = switch (fit) {
    BoxFit.contain => 'contain',
    BoxFit.fill => 'fill',
    BoxFit.fitHeight => 'contain',
    BoxFit.fitWidth => 'contain',
    BoxFit.none => 'none',
    BoxFit.scaleDown => 'scale-down',
    _ => 'cover',
  };

  final radiusPx = isCircle ? 9999 : (borderRadius?.topLeft.x ?? 0).toDouble();
  final w = (width ?? 0).toDouble();
  final h = (height ?? 0).toDouble();

  final pos = '${(alignment.x + 1) * 50}% ${(alignment.y + 1) * 50}%';
  final key = '$trimmed|$w|$h|$fitCss|$radiusPx|$isCircle|$pos';
  final viewType = _viewTypeByKey[key] ??=
      'websafeimg_${_viewTypeByKey.length}_${key.hashCode}';

  try {
    ui.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
      final container = web.HTMLDivElement();
      container.style.width = w > 0 ? '${w}px' : '100%';
      container.style.height = h > 0 ? '${h}px' : '100%';
      container.style.overflow = 'hidden';
      container.style.borderRadius = '${radiusPx}px';

      final img = web.HTMLImageElement();
      img.src = trimmed;
      img.style.width = '100%';
      img.style.height = '100%';
      img.style.objectFit = fitCss;
      img.style.objectPosition = pos;
      img.style.border = '0';
      img.onerror = ((web.Event _) {
        img.style.display = 'none';
      }).toJS;
      container.appendChild(img);
      return container;
    });
  } catch (_) {}

  return SizedBox(
    width: width,
    height: height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Center(child: fallback),
        HtmlElementView(viewType: viewType),
      ],
    ),
  );
}

Future<void> precacheWebSafeImageImpl(BuildContext context, String url) =>
    precacheImage(NetworkImage(url), context, onError: (_, _) {});

Future<double?> _aspectOf(ImageProvider p) {
  final done = Completer<double?>();
  final stream = p.resolve(ImageConfiguration.empty);
  late final ImageStreamListener l;
  l = ImageStreamListener(
    (info, _) {
      if (!done.isCompleted) {
        done.complete(info.image.width / info.image.height);
      }
      stream.removeListener(l);
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete(null);
      stream.removeListener(l);
    },
  );
  stream.addListener(l);
  return done.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () => null,
  );
}

Future<double?> webSafeImageAspectImpl(String url) =>
    _aspectOf(NetworkImage(url));
