import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulamanın gövde yazı tipi (admin seçer: Barlow ya da Saira Semi
/// Condensed). Başlıklar (Batangas) ve skor / rakamlar (BarlowCondensed)
/// değişmez. Son seçim telefonda da saklanır: açılışta sunucu okunamasa da
/// doğru yazı tipiyle başlar, sonradan değişip titremez.
class AppFonts {
  AppFonts._();

  static const _kPref = 'body_font_saira';

  static final saira = ValueNotifier<bool>(false);

  static String get body => saira.value ? 'SairaSemiCondensed' : 'Barlow';

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      saira.value = p.getBool(_kPref) ?? false;
    } catch (_) {}
  }

  /// Sunucudan gelen değer: bildirir ve telefonda saklar.
  static Future<void> apply(bool v) async {
    saira.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kPref, v);
    } catch (_) {}
  }
}
