import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Yatay tam ekranda videonun ekranı doldurması (2026-12-26).
///
/// Varsayılan (otomatik): ekran ile videonun oranı arasındaki fark küçükse
/// (kenar başına en çok %10 kesilecekse) video ekranı doldurur; fazlaysa
/// sığdırılır, iki yanda / üstte-altta eşit siyah kalır. Örnek: 16:9 video
/// 20:9 telefonda doldurur (üstten/alttan %10), 16:10 tablette doldurur
/// (yanlardan %5), 4:3 iPad'de sığdırır (%12,5 kesilirdi).
///
/// Kullanıcı tam ekranda "Doldur" / "Sığdır" (ya da çift dokunma) ile
/// değiştirir; seçim cihazda hatırlanır.
abstract final class VideoFit {
  static const _key = 'video_fit';

  /// 'auto' | 'fill' | 'fit'
  static final mode = ValueNotifier<String>('auto');
  static bool _loaded = false;

  /// Kenar başına en çok bu kadar kesilecekse otomatik doldurur.
  static const maxEdgeCrop = 0.10;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_key);
      if (v == 'fill' || v == 'fit') mode.value = v!;
    } catch (_) {}
  }

  /// Ekran ile video oranı neredeyse aynı: doldurmanın etkisi yok, düğme
  /// gösterilmez.
  static bool same(Size screen, double video) {
    if (screen.isEmpty || video <= 0) return true;
    final r = screen.width / screen.height;
    return (r - video).abs() / video < 0.02;
  }

  /// Bu ekranda video doldurulsun mu (yalnız yatay ekranda).
  static bool cover(Size screen, double video) {
    if (screen.isEmpty || video <= 0 || screen.width <= screen.height) {
      return false;
    }
    if (same(screen, video)) return false;
    if (mode.value == 'fill') return true;
    if (mode.value == 'fit') return false;
    final r = screen.width / screen.height;
    final crop = r >= video ? (1 - video / r) / 2 : (1 - r / video) / 2;
    return crop <= maxEdgeCrop + 1e-6;
  }

  /// Doldururken gereken büyütme (sığdırılmış videoya göre).
  static double scale(Size screen, double video) {
    if (screen.isEmpty || video <= 0) return 1;
    final r = screen.width / screen.height;
    return r >= video ? r / video : video / r;
  }

  /// Şu anki duruma göre tersine çevirir ve hatırlar.
  static Future<void> toggle(Size screen, double video) async {
    final next = cover(screen, video) ? 'fit' : 'fill';
    mode.value = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, next);
    } catch (_) {}
  }

  /// Tam ekran video açıkken uygulamanın kök güvenli alan boşlukları
  /// (kamera çentiği, alttaki 24 px pay) kaldırılır: oynatıcının tam ekran
  /// katmanı ekranın tamamına göre hesaplanıyor, boşluk kalınca video
  /// kayıyor ve altı kesiliyordu (2026-12-26).
  static final fullBleed = ValueNotifier<bool>(false);
  static final _owners = <Object>{};

  static void setFullBleed(Object owner, bool on) {
    final changed = on ? _owners.add(owner) : _owners.remove(owner);
    if (!changed) return;
    // Kurulum / kapanış sırasında ağaç kilitliyken bildirilmez.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      fullBleed.value = _owners.isNotEmpty;
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
