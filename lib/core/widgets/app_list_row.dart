import 'package:flutter/material.dart';

/// Liste ekranı standardı: öğe başına kart yok. Satır kenardan kenara,
/// yan boşluk satırın içinde; altta ince çizgi (öndeki görselin hizasından).
/// Liste bandın hemen altından başlar: ListView'a yatay/üst boşluk verme,
/// yalnız [kAppListBottomPad] kadar alt boşluk.
const kAppListSidePad = 16.0;
const kAppListBottomPad = 24.0;
const kAppListDivider = Color(0x12FFFFFF);
const kAppListMuted = Color(0xFF94A3B8);

/// Standart liste satırı.
class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.highlight,
    this.divider = true,
    this.leadingWidth = 40,
    this.padding = const EdgeInsets.fromLTRB(
      kAppListSidePad,
      11,
      kAppListSidePad - 6,
      11,
    ),
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Hafif zemin vurgusu (seçili / açık / kendi kaydı).
  final Color? highlight;
  final bool divider;

  /// Çizgi girintisi için öndeki görselin genişliği.
  final double leadingWidth;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlight ?? Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: padding,
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DefaultTextStyle.merge(
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                          child: title,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          DefaultTextStyle.merge(
                            style: const TextStyle(
                              color: kAppListMuted,
                              fontSize: 12.5,
                            ),
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
          if (divider)
            Divider(
              height: 1,
              thickness: 1,
              indent: leading == null
                  ? kAppListSidePad
                  : kAppListSidePad + leadingWidth + 12,
              color: kAppListDivider,
            ),
        ],
      ),
    );
  }
}

/// Liste içindeki bölüm başlığı (grup adı vb.).
class AppListSection extends StatelessWidget {
  const AppListSection(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(kAppListSidePad, 16, kAppListSidePad, 6),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        color: kAppListMuted,
        fontSize: 12,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.8,
      ),
    ),
  );
}

/// Çok satırlı / düğmeli öğeler için standart blok: kart yerine kenardan
/// kenara zemin + alt çizgi; yan boşluk içeride.
class AppListBlock extends StatelessWidget {
  const AppListBlock({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.highlight,
    this.divider = true,
    this.padding = const EdgeInsets.fromLTRB(
      kAppListSidePad,
      12,
      kAppListSidePad,
      12,
    ),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? highlight;
  final bool divider;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(padding: padding, child: child);
    return Material(
      color: highlight ?? Colors.transparent,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          onTap == null && onLongPress == null
              ? body
              : InkWell(onTap: onTap, onLongPress: onLongPress, child: body),
          if (divider)
            const Divider(
              height: 1,
              thickness: 1,
              indent: kAppListSidePad,
              color: kAppListDivider,
            ),
        ],
      ),
    );
  }
}
