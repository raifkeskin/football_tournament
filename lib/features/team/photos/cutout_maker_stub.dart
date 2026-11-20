import 'dart:typed_data';

import 'cutout_compose.dart';

/// Web: anlık dekupe yok (dekupe sonra Mac betiğiyle).
bool get cutoutSupported => false;

Future<void> warmUpCutout() async {}

Future<InstantCutout> makeInstantCutout(
  Uint8List jpeg, {
  void Function(String status)? onStatus,
}) async => const InstantCutout(unavailable: true);
