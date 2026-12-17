import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'active_tournament.dart';
import 'app_settings.dart';

/// Uygulamanın vurgu rengi (seçili sekme, ana düğme, pencere başlığı,
/// onay kutusu…). Varsayılan yeşil; "Turnuva Teması" açıkken seçili
/// turnuvanın ana renginden türetilir (2026-11-17). Anahtara hiç dokunmamış
/// kullanıcıda açık/kapalı sunucudan gelir (tournament_theme_default_on);
/// menüden yapılan seçim cihazda saklanır ve her zaman önce gelir.
///
/// Okunabilirlik: renk koyu zeminde en az 3.2:1 karşıtlığa kadar açılır;
/// ana renk renksizse (gri / siyah / beyaz) ikinci renk kullanılır. Vurgu
/// üstündeki yazı rengi [onColor] ile siyah ya da beyaz seçilir.
class AppAccent {
  AppAccent._();

  static const defaultColor = Color(0xFF10B981);
  static const _bg = Color(0xFF0F172A);
  static const _kPref = 'tournament_theme_on';

  /// Turnuva teması uygulanıyor mu: herkeste sunucu ayarı
  /// (tournament_theme_default_on); yalnız admin menüden değiştirir. Eski
  /// sürümlerin cihazda sakladığı seçim artık dikkate alınmaz.
  static final enabled = ValueNotifier<bool>(false);

  static bool get _defaultOn =>
      AppSettings.tournamentThemeEnabled.value &&
      AppSettings.tournamentThemeDefaultOn.value;

  static void _syncDefault() => enabled.value = _defaultOn;

  /// Etkin vurgu rengi.
  static final color = ValueNotifier<Color>(defaultColor);

  /// Admin Paneli (Profil sekmesindeki kartlı yönetim menüsü) ve oradan
  /// açılan sayfalar: turnuvadan bağımsız Lig Masası yeşili (bant dahil).
  /// Yönetim Paneli turnuva renginde kalır (2026-12-04). LeagueSwitchScope
  /// sayfa yığınına bakarak ayarlar.
  static final standard = ValueNotifier<bool>(false);

  /// Turnuva teması şu an uygulanıyor mu (anahtar açık + turnuva renkli).
  static bool get active => color.value != defaultColor;

  /// Vurgunun üstündeki yazı / ikon rengi.
  static Color get onColor => onColorFor(color.value);

  /// Vurgunun açık tonu (koyu zeminde küçük yazılar, eski 0xFF34D399).
  static Color get light {
    if (!active) return const Color(0xFF34D399);
    final h = HSLColor.fromColor(color.value);
    return h.withLightness((h.lightness + 0.08).clamp(0.0, 0.85)).toColor();
  }

  /// Pencere zemininin koyu (vurgu tonlu) ucu; eskisi koyu yeşil.
  static Color get dialogDeep => active
      ? Color.lerp(color.value, const Color(0xFF0B1322), 0.66)!
      : const Color(0xFF064E3B);

  /// Düz pencere / menü zemini (afiş penceresi); eskisi koyu camgöbeği.
  static Color get dialogFlat => active
      ? Color.lerp(color.value, const Color(0xFF0B1322), 0.84)!
      : const Color(0xFF0F3133);

  /// Bant / menü / haber vurgusu: tema açıkken tek vurgu rengi; kapalıyken
  /// eskisi gibi turnuvanın ikinci rengi (yoksa yeşil).
  static Color get band => active
      ? color.value
      : standard.value
      ? defaultColor
      : (ActiveTournament.theme.value?.secondary ?? defaultColor);

  /// Belirli bir turnuvanın ikinci rengi verildiğinde: o turnuva seçili
  /// turnuvaysa ve tema açıksa vurgu; değilse verilen renk.
  static Color bandFor(String? leagueId, Color fallback) => standard.value
      ? defaultColor
      : active &&
            leagueId != null &&
            leagueId == ActiveTournament.theme.value?.leagueId
      ? color.value
      : fallback;

  static bool _started = false;

  /// Açılışta bir kez: kayıtlı tercihi okur ve turnuva değişince rengi
  /// yeniden hesaplar.
  static Future<void> init() async {
    if (_started) return;
    _started = true;
    // Eski sürümün cihaz seçimi temizlenir (artık kullanılmıyor).
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kPref);
    } catch (_) {}
    enabled.value = _defaultOn;
    AppSettings.tournamentThemeEnabled.addListener(_syncDefault);
    AppSettings.tournamentThemeDefaultOn.addListener(_syncDefault);
    ActiveTournament.theme.addListener(_recompute);
    enabled.addListener(_recompute);
    // Bant renkleri vurgu değişmese de (tema kapalıyken) değişir: hep çiz.
    standard.addListener(() {
      _recompute();
      _rebuildAll();
    });
    _recompute();
  }

  /// Yalnızca admin: tüm kullanıcılar için açar / kapatır.
  static Future<void> setEnabled(bool on) async {
    enabled.value = on;
    try {
      await AppSettings.setTournamentThemeDefaultOn(on);
    } catch (_) {
      _syncDefault();
    }
  }

  static void _recompute() {
    final t = ActiveTournament.theme.value;
    final next = standard.value || !enabled.value || t == null
        ? defaultColor
        : fromTournament(t.primary, t.secondary);
    if (next == color.value) return;
    color.value = next;
    _rebuildAll();
  }

  /// Tüm ağacı yeniden çizdirir (AppStyle de kullanır).
  static void rebuildAll() => _rebuildAll();

  /// Vurgu sabit değil (getter); değişince tüm ağaç yeniden çizilir.
  /// Seyrek olur: anahtar ya da turnuva değişince.
  static void _rebuildAll() {
    final binding = WidgetsBinding.instance;
    // Çizim ortasında tetiklenebilir (turnuva değişimi): bir sonraki kareye.
    binding.addPostFrameCallback((_) {
      final root = binding.rootElement;
      if (root == null) return;
      void mark(Element e) {
        e.markNeedsBuild();
        e.visitChildren(mark);
      }

      root.visitChildren(mark);
    });
    binding.scheduleFrame();
  }

  /// Turnuva renklerinden okunur vurgu: ana renk (renksizse ikinci).
  static Color fromTournament(Color primary, Color secondary) {
    bool grayish(Color c) {
      final h = HSLColor.fromColor(c);
      return h.saturation < 0.18 || h.lightness < 0.06 || h.lightness > 0.94;
    }

    final base = grayish(primary) && !grayish(secondary) ? secondary : primary;
    return readable(base);
  }

  /// Koyu zeminde okunana dek rengi açar (tonu korur).
  static Color readable(Color c) {
    var h = HSLColor.fromColor(c);
    var out = c;
    for (var i = 0; i < 45 && _contrast(out, _bg) < 3.2; i++) {
      h = h.withLightness((h.lightness + 0.02).clamp(0.0, 0.92));
      out = h.toColor();
    }
    return out;
  }

  static Color onColorFor(Color c) =>
      _contrast(c, Colors.black) >= _contrast(c, Colors.white)
      ? const Color(0xFF0B1322)
      : Colors.white;

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
  }
}
