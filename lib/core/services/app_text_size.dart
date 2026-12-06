import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Uygulama içi yazı boyutu (menü › Yazı Boyutu). Telefonun yazı ayarı
/// uygulamaya etki etmez; varsayılan %100, kişi %90–%120 arası seçer (daha önce %130 seçen %120 olur).
/// Yalnız bu cihazda saklanır (kişisel veri değil, çıkışta silinmez).
class AppTextSize {
  AppTextSize._();

  static const steps = <double>[0.9, 1.0, 1.1, 1.2];
  static const _kPref = 'app_text_scale';

  static final scale = ValueNotifier<double>(1.0);

  static double _snap(double v) {
    var best = 1.0;
    for (final s in steps) {
      if ((s - v).abs() < (best - v).abs()) best = s;
    }
    return best;
  }

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getDouble(_kPref);
      if (v != null) scale.value = _snap(v);
    } catch (_) {}
  }

  static Future<void> set(double v) async {
    scale.value = _snap(v);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(_kPref, scale.value);
    } catch (_) {}
  }

  static String label(double v) => '%${(v * 100).round()}';
}
