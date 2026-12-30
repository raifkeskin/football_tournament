import 'package:flutter/material.dart';

import 'active_tournament.dart';
import 'app_accent.dart';
import 'app_settings.dart';

/// Turnuva Kimliği (2026-12-15): turnuva sahibinin seçtiği görünüm ailesi.
/// Renk temasının ([AppAccent]) üstüne zemin, kart biçimi, köşeler, başlık
/// yazı tipi, bant ve sekme biçimini birlikte değiştirir.
///
/// - Yalnız futbolcu / taraftar / misafir ekranlarında uygulanır; yönetim
///   ekranları kendi sabit renkleriyle kalır.
/// - Klasik = bugünkü görünüm; Klasik'te hiçbir şey değişmez.
/// - Kullanıcı menüden Turnuva Teması'nı kapatırsa Klasik görünür.
enum StyleFamily {
  klasik,
  keskin,
  gece,
  blok,
  acik;

  static StyleFamily parse(String? v) => switch ((v ?? '').trim()) {
    'keskin' => keskin,
    'gece' => gece,
    'blok' => blok,
    'acik' => acik,
    _ => klasik,
  };

  /// Uygulamada kullanıma hazır mı: yalnız Klasik ve Keskin (Gece, Renk
  /// Blok ve Açık seçilemez; kayıtlı olan turnuva Klasik görünür).
  bool get ready => this == klasik || this == keskin;

  /// Hazır değilse Klasik.
  StyleFamily get orKlasik => ready ? this : klasik;

  /// leagues.style_family değeri (Klasik: null).
  String? get dbValue => this == klasik ? null : name;

  String get label => switch (this) {
    klasik => 'Klasik',
    keskin => 'Keskin',
    gece => 'Gece',
    blok => 'Renk Blok',
    acik => 'Açık',
  };

  String get description => switch (this) {
    klasik => 'Bugünkü görünüm: koyu zemin, yumuşak köşeli kartlar.',
    keskin => 'Köşesiz, çapraz kesik kartlar; eğik yazı ve çizgili bant.',
    gece => 'Kartsız, ince çizgili; tırnaklı başlık yazısı. Prestij havası.',
    blok => 'Zemin turnuva rengi; beyaz bloklar, kapsül sekmeler.',
    acik => 'Beyaz zemin, gölgeli kartlar, renkli bant.',
  };
}

/// Bir ailenin turnuva renklerinden türetilmiş değerleri. Ekranlar
/// [AppStyle.t] üzerinden okur; turnuva formundaki önizleme
/// [StyleTokens.of] ile istediği renklerle kurar.
@immutable
class StyleTokens {
  const StyleTokens._({
    required this.family,
    required this.primary,
    required this.bg,
    required this.surface,
    required this.surfaceSolid,
    required this.ink,
    required this.inkOnSurface,
    required this.muted,
    required this.mutedOnSurface,
    required this.line,
    required this.accent,
    required this.radius,
    required this.chipRadius,
    required this.buttonRadius,
  });

  final StyleFamily family;

  /// Turnuvanın ana rengi (bant).
  final Color primary;

  /// Sayfa zemini.
  final Color bg;

  /// Kart zemini (Gece'de saydam: kart yerine ince çizgi).
  final Color surface;

  /// Saydam olamayacak yüzeyler için (pencere, açılır liste).
  final Color surfaceSolid;

  /// Zemin üstündeki yazı.
  final Color ink;

  /// Kart üstündeki yazı (Renk Blok'ta beyaz kart üstünde koyu).
  final Color inkOnSurface;

  final Color muted;
  final Color mutedOnSurface;

  /// Kart içi ayırıcı çizgi.
  final Color line;

  /// Vurgu (seçili sekme, ana düğme, öne çıkan sayı).
  final Color accent;

  final double radius;
  final double chipRadius;
  final double buttonRadius;

  bool get isKlasik => family == StyleFamily.klasik;
  bool get isLight => family == StyleFamily.acik;
  bool get italicScore => family == StyleFamily.keskin;

  /// Keskin: kartın sağ üst köşesindeki çapraz kesik.
  double get cutCorner => family == StyleFamily.keskin ? 16 : 0;

  /// Keskin: düğme ve sekmelerin eğikliği (x kayması / yükseklik).
  double get skew => family == StyleFamily.keskin ? -0.24 : 0;

  Color get onAccent => AppAccent.onColorFor(accent);

  /// Kart gölgesi (Renk Blok: alt blok gölgesi; Açık: yumuşak gölge).
  List<BoxShadow> get cardShadow => switch (family) {
    StyleFamily.blok => [
      BoxShadow(color: Color(0x2E000000), offset: Offset(0, 5)),
    ],
    StyleFamily.acik => [
      BoxShadow(color: Color(0x0F111827), offset: Offset(0, 1), blurRadius: 2),
      BoxShadow(color: Color(0x0D111827), offset: Offset(0, 4), blurRadius: 14),
    ],
    _ => const [],
  };

  /// Başlık yazı tipi (bölüm başlıkları, bant adı, sayfa başlığı).
  TextStyle head(TextStyle base) => switch (family) {
    StyleFamily.klasik => base,
    StyleFamily.keskin => base.copyWith(
      fontFamily: 'BarlowCondensed',
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.4,
    ),
    StyleFamily.gece => base.copyWith(
      fontFamily: 'PlayfairDisplay',
      fontStyle: FontStyle.normal,
      fontWeight: FontWeight.w900,
    ),
    StyleFamily.blok => base.copyWith(
      fontFamily: 'SairaSemiCondensed',
      fontStyle: FontStyle.normal,
      fontWeight: FontWeight.w800,
    ),
    StyleFamily.acik => base.copyWith(
      fontFamily: 'SairaSemiCondensed',
      fontStyle: FontStyle.normal,
      fontWeight: FontWeight.w700,
    ),
  };

  /// Keskin başlıkları büyük harfle yazılır.
  bool get upperHeads => family == StyleFamily.keskin;

  /// Skor / rakam yazısı (Keskin eğik, Gece tırnaklı).
  TextStyle score(TextStyle base) => switch (family) {
    StyleFamily.keskin => base.copyWith(fontStyle: FontStyle.italic),
    StyleFamily.gece => base.copyWith(
      fontFamily: 'PlayfairDisplay',
      fontWeight: FontWeight.w900,
    ),
    _ => base,
  };

  static StyleTokens of(
    StyleFamily family, {
    required Color primary,
    required Color secondary,
  }) {
    final accentBase = AppAccent.fromTournament(primary, secondary);
    switch (family) {
      case StyleFamily.klasik:
        return StyleTokens._(
          family: family,
          primary: primary,
          bg: const Color(0xFF0F172A),
          surface: const Color(0xFF1E293B),
          surfaceSolid: const Color(0xFF1E293B),
          ink: const Color(0xFFF8FAFC),
          inkOnSurface: const Color(0xFFF8FAFC),
          muted: const Color(0xFF94A3B8),
          mutedOnSurface: const Color(0xFF94A3B8),
          line: const Color(0x2994A3B8),
          accent: accentBase,
          radius: 14,
          chipRadius: 999,
          buttonRadius: 10,
        );
      case StyleFamily.keskin:
        return StyleTokens._(
          family: family,
          primary: primary,
          bg: const Color(0xFF0A0A0B),
          surface: const Color(0xFF161618),
          surfaceSolid: const Color(0xFF161618),
          ink: const Color(0xFFFAFAFA),
          inkOnSurface: const Color(0xFFFAFAFA),
          muted: const Color(0xFF8A8A93),
          mutedOnSurface: const Color(0xFF8A8A93),
          line: const Color(0x14FFFFFF),
          accent: _vivid(accentBase),
          radius: 0,
          chipRadius: 0,
          buttonRadius: 0,
        );
      case StyleFamily.gece:
        final bg = _night(primary);
        final metal = _metal(primary, secondary, accentBase);
        return StyleTokens._(
          family: family,
          primary: primary,
          bg: bg,
          surface: const Color(0x00000000),
          surfaceSolid: Color.lerp(bg, Colors.white, 0.05)!,
          ink: const Color(0xFFEEF1F5),
          inkOnSurface: const Color(0xFFEEF1F5),
          muted: const Color(0xFF8D97A8),
          mutedOnSurface: const Color(0xFF8D97A8),
          line: metal.withValues(alpha: 0.2),
          accent: metal,
          radius: 0,
          chipRadius: 2,
          buttonRadius: 2,
        );
      case StyleFamily.blok:
        final bg = _blockGround(primary);
        final inkDark = Color.lerp(bg, Colors.black, 0.55)!;
        return StyleTokens._(
          family: family,
          primary: primary,
          bg: bg,
          surface: Colors.white,
          surfaceSolid: Colors.white,
          ink: Colors.white,
          inkOnSurface: inkDark,
          muted: Color.lerp(Colors.white, bg, 0.22)!,
          mutedOnSurface: Color.lerp(inkDark, Colors.white, 0.45)!,
          line: inkDark.withValues(alpha: 0.09),
          accent: _blockAccent(bg, primary, secondary),
          radius: 24,
          chipRadius: 999,
          buttonRadius: 999,
        );
      case StyleFamily.acik:
        return StyleTokens._(
          family: family,
          primary: primary,
          bg: const Color(0xFFF3F4F6),
          surface: Colors.white,
          surfaceSolid: Colors.white,
          ink: const Color(0xFF111827),
          inkOnSurface: const Color(0xFF111827),
          muted: const Color(0xFF6B7280),
          mutedOnSurface: const Color(0xFF6B7280),
          line: const Color(0xFFECEDF0),
          accent: _onWhite(_grayish(primary) ? secondary : primary),
          radius: 16,
          chipRadius: 999,
          buttonRadius: 12,
        );
    }
  }

  /// Beyaz zeminde okunur turnuva rengi (Açık ailesinin vurgusu; Beyaz
  /// Bant'ta ad, alt çizgi ve düğmeler).
  static Color inkOnWhite(Color primary, Color secondary) =>
      _onWhite(_grayish(primary) ? secondary : primary);

  /// Açık zeminde ([bg]) yazı için okunur turnuva rengi: en az [min]
  /// okunurluk (4.5:1, küçük yazı ölçütü) olana kadar koyulaştırılır.
  /// Beyaz Bant'ta ad, düğmeler ve sayfaların banta koyduğu yazılar.
  static Color inkOnLight(
    Color primary,
    Color secondary,
    Color bg, {
    double min = 4.5,
  }) {
    final c = _grayish(primary) ? secondary : primary;
    var h = HSLColor.fromColor(c);
    var out = c;
    for (var i = 0; i < 60 && _contrast(out, bg) < min; i++) {
      h = h.withLightness((h.lightness - 0.02).clamp(0.0, 1.0));
      out = h.toColor();
    }
    return out;
  }

  // ---- renk yardımcıları ----

  static bool _grayish(Color c) {
    final h = HSLColor.fromColor(c);
    return h.saturation < 0.18 || h.lightness < 0.06 || h.lightness > 0.94;
  }

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
  }

  /// Keskin: koyu zeminde canlı vurgu (doygunluk en az %55).
  static Color _vivid(Color c) {
    final h = HSLColor.fromColor(c);
    if (h.saturation >= 0.55) return c;
    return h.withSaturation(0.55).toColor();
  }

  /// Gece zemini: ana rengin tonunu taşıyan neredeyse siyah.
  static Color _night(Color primary) {
    final h = HSLColor.fromColor(primary);
    return h
        .withLightness(0.07)
        .withSaturation((h.saturation * 0.6).clamp(0.0, 0.5))
        .toColor();
  }

  /// Gece vurgusu: ikinci renk açık / madeni (gümüş, altın) ise o; değilse
  /// okunur vurgu.
  static Color _metal(Color primary, Color secondary, Color fallback) {
    final h = HSLColor.fromColor(secondary);
    if (h.lightness >= 0.45 && h.lightness <= 0.92) return secondary;
    return fallback;
  }

  /// Renk Blok zemini: ana renk; beyaz yazı okunacak kadar koyu.
  static Color _blockGround(Color primary) {
    var h = HSLColor.fromColor(primary);
    if (h.saturation < 0.18) h = h.withSaturation(0.35);
    var out = h.toColor();
    for (var i = 0; i < 40 && _contrast(out, Colors.white) < 6; i++) {
      h = h.withLightness((h.lightness - 0.02).clamp(0.08, 1.0));
      out = h.toColor();
    }
    if (h.lightness < 0.14) out = h.withLightness(0.14).toColor();
    return out;
  }

  /// Renk Blok vurgusu: zeminden ayrışan ikinci renk; ayrışmazsa sarı.
  static Color _blockAccent(Color bg, Color primary, Color secondary) {
    if (!_grayish(secondary) && _contrast(secondary, bg) >= 3) {
      return secondary;
    }
    if (_contrast(secondary, bg) >= 4 &&
        HSLColor.fromColor(secondary).lightness > 0.6) {
      return secondary;
    }
    return const Color(0xFFFACC15);
  }

  /// Açık: beyaz zeminde okunur vurgu (koyulaştırılır).
  static Color _onWhite(Color c) {
    var h = HSLColor.fromColor(c);
    var out = c;
    for (var i = 0; i < 45 && _contrast(out, Colors.white) < 3.6; i++) {
      h = h.withLightness((h.lightness - 0.02).clamp(0.0, 1.0));
      out = h.toColor();
    }
    return out;
  }
}

/// Etkin görünüm ailesi ve değerleri. Değişince (turnuva / tasarım / tema
/// anahtarı) tüm ağaç yeniden çizilir; değerler getter'dır, `const` içinde
/// kullanılmaz.
class AppStyle {
  AppStyle._();

  static final family = ValueNotifier<StyleFamily>(StyleFamily.klasik);

  /// Kişi admin mi (ActiveTournament lig listesini yüklerken atar). Kapı
  /// (style_families_enabled) kapalıyken aileyi yalnız admin görür; diğerleri
  /// turnuvada aile seçili olsa da Klasik görür (2026-12-16 kullanıcı kararı).
  static final isAdmin = ValueNotifier<bool>(false);

  static StyleTokens _t = StyleTokens.of(
    StyleFamily.klasik,
    primary: const Color(0xFF064E3B),
    secondary: const Color(0xFF10B981),
  );

  /// Etkin değerler.
  static StyleTokens get t => _t;

  static bool get isKlasik => family.value == StyleFamily.klasik;

  /// Kullanıcı ekranlarındaki sabit (Klasik) koyu renkleri ailenin karşılığına
  /// çevirir. Klasik'te rengi olduğu gibi döner. Yalnız koyu zeminli aileler
  /// (Keskin, Gece) için anlamlıdır; paylaşım görsellerinde kullanılmaz.
  static Color c(int klasik) {
    final f = family.value;
    if (f == StyleFamily.klasik) return Color(klasik);
    final t = _t;
    final alpha = (klasik >> 24) & 0xFF;
    final Color base = switch (klasik | 0xFF000000) {
      0xFF0F172A => t.bg,
      0xFF0B1220 => Color.lerp(t.bg, Colors.black, 0.3)!,
      0xFF111A2E => Color.lerp(t.bg, t.surfaceSolid, 0.4)!,
      0xFF1E293B => t.surfaceSolid,
      0xFF334155 => Color.lerp(t.surfaceSolid, Colors.white, 0.1)!,
      _ => Color(klasik | 0xFF000000),
    };
    return alpha == 0xFF ? base : base.withAlpha(alpha);
  }

  /// Köşe: Klasik'te [r]; Keskin köşesiz, Gece en çok 3. 20 ve üstü (yuvarlak
  /// rozet, kapsül, alt pencere) olduğu gibi kalır.
  static double rv(double r) {
    final f = family.value;
    if (f == StyleFamily.klasik || r >= 20) return r;
    return switch (f) {
      StyleFamily.keskin => 0,
      StyleFamily.gece => r < 3 ? r : 3,
      _ => r,
    };
  }

  static BorderRadius r(double r) => BorderRadius.circular(rv(r));

  static Radius rad(double r) => Radius.circular(rv(r));

  /// Bandın altında soluk turnuva logosu gösterilsin mi.
  static bool get watermark {
    final th = ActiveTournament.theme.value;
    return !isKlasik &&
        th != null &&
        th.styleWatermark &&
        th.logoUrl.isNotEmpty;
  }

  /// Filigranın soluklığı (2026-12-15 kullanıcı seçimi: %14).
  static const watermarkOpacity = 0.14;

  static bool _started = false;

  static void init() {
    if (_started) return;
    _started = true;
    ActiveTournament.theme.addListener(_recompute);
    AppAccent.enabled.addListener(_recompute);
    AppAccent.standard.addListener(_recompute);
    AppAccent.color.addListener(_recompute);
    AppSettings.styleFamiliesEnabled.addListener(_recompute);
    isAdmin.addListener(_recompute);
    _recompute();
  }

  static void _recompute() {
    final th = ActiveTournament.theme.value;
    // Tasarımı admin seçer; seçilen tasarım herkese uygulanır.
    final f = AppAccent.standard.value || !AppAccent.enabled.value || th == null
        ? StyleFamily.klasik
        : StyleFamily.parse(th.styleFamily).orKlasik;
    final next = StyleTokens.of(
      f,
      primary: th?.primary ?? const Color(0xFF064E3B),
      secondary: th?.secondary ?? const Color(0xFF10B981),
    );
    final changed =
        f != family.value ||
        f != StyleFamily.klasik && next.primary != _t.primary ||
        next.accent != _t.accent ||
        next.bg != _t.bg;
    _t = next;
    if (!changed) return;
    family.value = f;
    AppAccent.rebuildAll();
  }
}
