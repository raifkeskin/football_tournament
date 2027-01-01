import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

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

  // Diskte önbelleklenir: logolar her açılışta yeniden indirilmez
  // (storage indirme kotasını korur).
  final img = CachedNetworkImage(
    imageUrl: trimmed,
    width: width,
    height: height,
    fit: fit,
    alignment: alignment,
    fadeInDuration: const Duration(milliseconds: 150),
    errorWidget: (_, _, _) => SizedBox(
      width: width,
      height: height,
      child: Center(child: fallback),
    ),
  );

  if (isCircle) {
    return ClipOval(child: img);
  }
  if (borderRadius != null) {
    return ClipRRect(borderRadius: borderRadius, child: img);
  }
  return img;
}

Future<void> precacheWebSafeImageImpl(BuildContext context, String url) =>
    precacheImage(CachedNetworkImageProvider(url), context, onError: (_, _) {});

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
    _aspectOf(CachedNetworkImageProvider(url));
