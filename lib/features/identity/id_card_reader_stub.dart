import 'package:flutter/widgets.dart' show BuildContext;

import 'id_card.dart';

/// Web: kimlik kartı çipi tarayıcıdan okunamaz; doğrulama uygulamadan yapılır.
class IdCardReader {
  IdCardReader._();

  static const supported = false;

  static String get placementHint =>
      'Kimliğinizi telefonun arkasına, tam ortaya düz yaslayın';

  static const antennaTop = false;

  static const detectTries = 3;

  static Future<NfcState> nfcState() async => NfcState.unsupported;

  static bool debugCapture = false;
  static String? lastDebug;

  static Future<bool> openNfcSettings() async => false;

  static Future<({IdCardKey? key, String? fallback})?> scanLive(
    BuildContext context,
  ) async => null;

  static Future<IdCardKey?> scanBackSide() async => null;

  static Future<IdCardData> readChip(
    IdCardKey key, {
    void Function(String status)? onStatus,
    void Function(double progress)? onProgress,
    void Function(int attempt)? onAttempt,
  }) async => throw const IdCardError('Kimlik okuma yalnız uygulamada.');
}
