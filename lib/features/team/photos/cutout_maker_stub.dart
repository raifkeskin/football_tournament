import 'dart:typed_data';

import 'cutout_compose.dart';

/// Web: anlık dekupe yok (dekupe sonra Mac betiğiyle).
bool get cutoutSupported => false;

Future<void> warmUpCutout() async {}

Future<InstantCutout> makeInstantCutout(
  Uint8List jpeg, {
  void Function(String status)? onStatus,
}) async => const InstantCutout(unavailable: true);

/// Web: kişi maskesi yok (Kapışma görseli telefondan hazırlanır).
Future<(Uint8List, int, int)?> personMask(
  Uint8List bytes,
  int w,
  int h, {
  void Function(String status)? onStatus,
}) async => null;

/// Web: yüz bulma yok.
Future<List<double>?> largestFaceBox(Uint8List jpeg) async => null;
