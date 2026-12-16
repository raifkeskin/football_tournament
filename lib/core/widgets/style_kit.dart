import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/active_tournament.dart';
import '../services/app_style.dart';
import 'app_name_band.dart';
import 'web_safe_image.dart';

/// Turnuva Kimliği parçaları (bkz. [AppStyle]). Klasik'te hepsi bugünkü
/// görünümü verir; ekranlar yalnız kullanıcı ekranlarında kullanır.

/// Kullanıcı ekranının sarmalayıcısı: ailenin zemini, bandın altında soluk
/// turnuva logosu ve tema (saydam iskelet zemini, kart rengi, başlık yazı
/// tipi). Klasik'te çocuğu olduğu gibi döner.
class StyleScope extends StatelessWidget {
  const StyleScope({super.key, required this.child, this.watermark = true});

  final Widget child;

  /// Filigran gösterilsin mi (turnuvaya bağlı olmayan ekranlarda kapalı).
  final bool watermark;

  /// İçte ikinci bir StyleScope zemin ve filigranı tekrarlamasın (sekme
  /// içindeki ekran, itilen sayfada da sarılıdır).
  static bool _inside(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_StyleScopeMark>() != null;

  @override
  Widget build(BuildContext context) {
    if (_inside(context)) return child;
    return ValueListenableBuilder<StyleFamily>(
      valueListenable: AppStyle.family,
      builder: (context, family, _) {
        if (family == StyleFamily.klasik) return child;
        final t = AppStyle.t;
        final base = Theme.of(context);
        final scheme = base.colorScheme.copyWith(
          brightness: t.isLight ? Brightness.light : Brightness.dark,
          surface: t.surfaceSolid,
          onSurface: t.inkOnSurface,
          surfaceContainerHighest: t.surfaceSolid,
          onSurfaceVariant: t.mutedOnSurface,
          secondary: t.accent,
          onSecondary: t.onAccent,
          outlineVariant: t.line,
        );
        TextStyle? head(TextStyle? s) =>
            s == null ? null : t.head(s).copyWith(color: t.ink);
        final tt = base.textTheme.apply(bodyColor: t.ink, displayColor: t.ink);
        return Theme(
          data: base.copyWith(
            colorScheme: scheme,
            brightness: t.isLight ? Brightness.light : Brightness.dark,
            scaffoldBackgroundColor: Colors.transparent,
            canvasColor: t.surfaceSolid,
            cardColor: t.surfaceSolid,
            dividerColor: t.line,
            cardTheme: base.cardTheme.copyWith(
              color: t.surfaceSolid,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(t.radius),
              ),
            ),
            dialogTheme: base.dialogTheme.copyWith(
              backgroundColor: t.surfaceSolid,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(t.radius),
              ),
            ),
            bottomSheetTheme: base.bottomSheetTheme.copyWith(
              backgroundColor: t.surfaceSolid,
              modalBackgroundColor: t.surfaceSolid,
            ),
            textTheme: tt.copyWith(
              headlineLarge: head(tt.headlineLarge),
              headlineMedium: head(tt.headlineMedium),
              headlineSmall: head(tt.headlineSmall),
              titleLarge: head(tt.titleLarge),
              titleMedium: head(tt.titleMedium),
            ),
          ),
          child: _StyleScopeMark(
            child: ColoredBox(
              color: t.bg,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (family == StyleFamily.keskin)
                    const Positioned.fill(child: KeskinStripes()),
                  if (watermark) const StyleWatermark(),
                  child,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StyleScopeMark extends InheritedWidget {
  const _StyleScopeMark({required super.child});

  @override
  bool updateShouldNotify(_StyleScopeMark old) => false;
}

/// Bandın altında, sayfanın ortasında soluk turnuva logosu (%14). Dokunuş
/// almaz; turnuvadan bağımsız sekmelerde (tüm turnuvaların takvimi / puan
/// durumu) görünmez.
class StyleWatermark extends StatelessWidget {
  const StyleWatermark({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ActiveTournament.theme,
        LeagueSwitchScope.genericTab,
      ]),
      builder: (context, _) {
        if (!AppStyle.watermark || LeagueSwitchScope.genericTab.value) {
          return const SizedBox.shrink();
        }
        final url = ActiveTournament.theme.value!.logoUrl;
        final keskin = AppStyle.t.family == StyleFamily.keskin;
        return IgnorePointer(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = math.min(c.maxWidth * 0.82, 380.0);
              return Align(
                alignment: const Alignment(0, -0.15),
                child: Opacity(
                  opacity: AppStyle.watermarkOpacity,
                  child: Transform.rotate(
                    angle: keskin ? -0.21 : 0,
                    child: WebSafeImage(
                      url: url,
                      width: size,
                      height: size,
                      fit: BoxFit.contain,
                      fallbackIconSize: 0,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// Keskin kartının sağ üst köşesindeki çapraz kesik.
class CutCornerClipper extends CustomClipper<Path> {
  const CutCornerClipper(this.cut);

  final double cut;

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - cut, 0)
    ..lineTo(size.width, cut)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(CutCornerClipper old) => old.cut != cut;
}

/// Ailenin kartı:
/// - Klasik: koyu, yuvarlak köşeli kutu.
/// - Keskin: köşesiz, sağ üstü çapraz kesik.
/// - Gece: kutu yok; üstte ve altta ince çizgi.
/// - Renk Blok: beyaz, çok yuvarlak, altında blok gölge.
/// - Açık: beyaz, yumuşak gölgeli.
class StyleCard extends StatelessWidget {
  const StyleCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.onTap,
    this.highlight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  /// Öne çıkan kart (ör. Sana Özel): Keskin'de solda vurgu şeridi, Gece'de
  /// vurgu çerçeve, Renk Blok'ta vurgu zemini.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final t = AppStyle.t;
    final radius = BorderRadius.circular(t.radius);
    Widget body = Padding(padding: padding ?? EdgeInsets.zero, child: child);
    if (onTap != null) {
      body = InkWell(onTap: onTap, borderRadius: radius, child: body);
    }
    final Color fill = highlight && t.family == StyleFamily.blok
        ? t.accent
        : t.surface;
    final Widget card = switch (t.family) {
      StyleFamily.keskin => ClipPath(
        clipper: CutCornerClipper(t.cutCorner),
        child: Material(
          color: fill,
          child: highlight
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: t.accent, width: 5)),
                  ),
                  child: body,
                )
              : body,
        ),
      ),
      StyleFamily.gece => DecoratedBox(
        decoration: BoxDecoration(
          border: highlight
              ? Border.all(color: t.accent)
              : Border.symmetric(horizontal: BorderSide(color: t.line)),
        ),
        child: Material(type: MaterialType.transparency, child: body),
      ),
      _ => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: t.cardShadow,
          border: highlight && t.family == StyleFamily.acik
              ? Border(top: BorderSide(color: t.accent, width: 4))
              : null,
        ),
        child: Material(
          color: fill,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: body,
        ),
      ),
    };
    return Padding(padding: margin ?? EdgeInsets.zero, child: card);
  }
}

/// Bölüm başlığı:
/// - Keskin: solda vurgu şeridi, büyük harf eğik dar yazı.
/// - Gece: ortalı tırnaklı yazı, iki yanında ince çizgi.
/// - Diğerleri: solda başlık, sağda isteğe bağlı bağlantı.
class StyleSectionTitle extends StatelessWidget {
  const StyleSectionTitle(
    this.text, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 18, 16, 8),
  });

  final String text;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final t = AppStyle.t;
    final size = switch (t.family) {
      StyleFamily.keskin => 22.0,
      StyleFamily.gece => 19.0,
      StyleFamily.blok => 17.0,
      _ => 15.0,
    };
    final style = t.head(
      TextStyle(
        color: t.ink,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 1.1,
      ),
    );
    final label = Text(
      t.upperHeads ? trUpper(text) : text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (t.family == StyleFamily.gece) {
      final line = Expanded(child: Container(height: 1, color: t.line));
      return Padding(
        padding: padding,
        child: Row(
          children: [
            line,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: label,
            ),
            line,
          ],
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (t.family == StyleFamily.keskin) ...[
            Container(width: 5, height: size + 2, color: t.accent),
            const SizedBox(width: 9),
          ],
          Expanded(child: label),
          ?trailing,
        ],
      ),
    );
  }
}

/// Keskin: çocuğu eğik bir kutuya koyar, yazıyı düz tutar.
class StyleSkew extends StatelessWidget {
  const StyleSkew({super.key, required this.child, required this.skew});

  final Widget child;
  final double skew;

  @override
  Widget build(BuildContext context) {
    if (skew == 0) return child;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.skewX(skew),
      child: child,
    );
  }
}

/// Ailenin sekme şeridi:
/// - Klasik / Açık: alt çizgi.
/// - Keskin: eğik bloklar, seçili vurgu dolu.
/// - Gece: yalnız yazı, seçilinin altında nokta.
/// - Renk Blok: kapsül içinde kapsül seçim.
class StyleTabs extends StatelessWidget {
  const StyleTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onTap,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppStyle.t;
    Widget tab(int i) {
      final on = i == index;
      final text = t.upperHeads ? trUpper(labels[i]) : labels[i];
      switch (t.family) {
        case StyleFamily.keskin:
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: () => onTap(i),
              child: StyleSkew(
                skew: t.skew,
                child: Container(
                  color: on ? t.accent : t.surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: StyleSkew(
                    skew: -t.skew,
                    child: Text(
                      text,
                      style: t.head(
                        TextStyle(
                          color: on ? t.onAccent : t.muted,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        case StyleFamily.gece:
          return InkWell(
            onTap: () => onTap(i),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 12, 9, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: TextStyle(
                      color: on ? t.accent : t.muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: on ? t.accent : Colors.transparent,
                    ),
                  ),
                ],
              ),
            ),
          );
        case StyleFamily.blok:
          return GestureDetector(
            onTap: () => onTap(i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: on ? t.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                text,
                style: TextStyle(
                  color: on ? t.onAccent : t.muted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
        case StyleFamily.klasik:
        case StyleFamily.acik:
          return InkWell(
            onTap: () => onTap(i),
            child: Container(
              padding: const EdgeInsets.fromLTRB(9, 12, 9, 10),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: on ? t.accent : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              child: Text(
                text,
                style: TextStyle(
                  color: on ? t.ink : t.muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
      }
    }

    final row = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [for (var i = 0; i < labels.length; i++) tab(i)]),
    );
    return switch (t.family) {
      StyleFamily.blok => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: row,
      ),
      StyleFamily.keskin => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: row,
      ),
      _ => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line)),
        ),
        child: row,
      ),
    };
  }
}

/// Ailenin düğmesi (ana: vurgu dolu; ikincil: çerçeveli).
/// Keskin eğik ve büyük harf; Gece ince köşeli; Renk Blok kapsül.
class StyleButton extends StatelessWidget {
  const StyleButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = true,
    this.onSurface = true,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;

  /// Kart üstünde mi (Renk Blok'ta yazı rengi değişir).
  final bool onSurface;

  @override
  Widget build(BuildContext context) {
    final t = AppStyle.t;
    final ink = onSurface ? t.inkOnSurface : t.ink;
    final text = t.upperHeads ? trUpper(label) : label;
    final style = t.family == StyleFamily.keskin
        ? t.head(TextStyle(color: primary ? t.onAccent : ink, fontSize: 17))
        : TextStyle(
            color: primary ? t.onAccent : ink,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          );
    final box = Container(
      height: 44,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: primary ? t.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(t.buttonRadius),
        border: primary
            ? null
            : Border.all(
                color: t.family == StyleFamily.gece ? t.accent : t.line,
                width: 1.5,
              ),
      ),
      child: StyleSkew(
        skew: -t.skew,
        child: Text(text, maxLines: 1, style: style),
      ),
    );
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: GestureDetector(
        onTap: onTap,
        child: StyleSkew(skew: t.skew, child: box),
      ),
    );
  }
}

/// Türkçe büyük harf (i → İ, ı → I).
String trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/// Keskin zemini: çok soluk çapraz çizgiler (bandın deseniyle aynı dil).
class KeskinStripes extends StatelessWidget {
  const KeskinStripes({super.key});

  @override
  Widget build(BuildContext context) =>
      const IgnorePointer(child: CustomPaint(painter: _StripePainter()));
}

class _StripePainter extends CustomPainter {
  const _StripePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x07FFFFFF)
      ..strokeWidth = 2;
    const gap = 14.0;
    for (var x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(_StripePainter old) => false;
}

/// Keskin kutusu: sağ üst köşesi çapraz kesik, solda vurgu şeridi.
class KeskinBox extends StatelessWidget {
  const KeskinBox({
    super.key,
    required this.child,
    this.color,
    this.stripe = true,
    this.cut = 14,
  });

  final Widget child;
  final Color? color;
  final bool stripe;
  final double cut;

  static bool get on => AppStyle.family.value == StyleFamily.keskin;

  @override
  Widget build(BuildContext context) {
    final t = AppStyle.t;
    return ClipPath(
      clipper: CutCornerClipper(cut),
      child: Material(
        color: color ?? t.surface,
        child: stripe
            ? DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: t.accent, width: 4)),
                ),
                child: child,
              )
            : child,
      ),
    );
  }
}

/// Keskin: dolu eğik blok (skor, sıra numarası, seçici); yazı düz kalır.
class KeskinBlock extends StatelessWidget {
  const KeskinBlock({
    super.key,
    required this.child,
    required this.color,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
  });

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    const k = -0.24;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.skewX(k),
      child: ColoredBox(
        color: color,
        child: Padding(
          padding: padding,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.skewX(-k),
            child: child,
          ),
        ),
      ),
    );
  }
}
