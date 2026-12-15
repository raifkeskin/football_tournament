import 'package:flutter/material.dart';

import '../../../core/services/app_style.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/style_kit.dart';

/// Turnuva formundaki Tasarım seçimi: beş ailenin küçük önizlemesi
/// (turnuvanın girilen renkleriyle). Seçilen aile futbolcu, taraftar ve
/// misafir ekranlarında uygulanır.
class StyleFamilyPicker extends StatelessWidget {
  const StyleFamilyPicker({
    super.key,
    required this.value,
    required this.primaryHex,
    required this.secondaryHex,
    required this.onChanged,
    this.enabled = true,
  });

  final StyleFamily value;
  final String? primaryHex;
  final String? secondaryHex;
  final ValueChanged<StyleFamily> onChanged;
  final bool enabled;

  static Color? _hex(String? v) {
    final s = (v ?? '').trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return null;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final p = _hex(primaryHex) ?? const Color(0xFF064E3B);
    final s =
        _hex(secondaryHex) ??
        (_hex(primaryHex) == null ? const Color(0xFF10B981) : Colors.white);
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 8.0;
        final w = ((c.maxWidth - gap * 2) / 3).floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final f in StyleFamily.values)
              SizedBox(
                width: w,
                child: Opacity(
                  // Renk Blok ve Açık henüz yok: seçilemez, "Yakında".
                  opacity: f.ready ? 1 : 0.45,
                  child: _Tile(
                    tokens: StyleTokens.of(f, primary: p, secondary: s),
                    selected: f == value,
                    onTap: enabled && f.ready ? () => onChanged(f) : null,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tokens, required this.selected, this.onTap});

  final StyleTokens tokens;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final f = t.family;
    final band = switch (f) {
      StyleFamily.gece => BoxDecoration(
        color: t.bg,
        border: Border(bottom: BorderSide(color: t.accent)),
      ),
      StyleFamily.blok => BoxDecoration(color: t.bg),
      StyleFamily.keskin => BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-1, -1),
          end: const Alignment(-0.8, -0.2),
          colors: [
            t.primary,
            t.primary,
            Color.lerp(t.primary, Colors.black, 0.18)!,
            Color.lerp(t.primary, Colors.black, 0.18)!,
          ],
          stops: const [0, 0.5, 0.5, 1],
          tileMode: TileMode.repeated,
        ),
      ),
      _ => BoxDecoration(color: t.primary),
    };
    final card = switch (f) {
      StyleFamily.keskin => ClipPath(
        clipper: const CutCornerClipper(8),
        child: Container(height: 22, color: t.surface),
      ),
      StyleFamily.gece => Container(
        height: 22,
        decoration: BoxDecoration(
          border: Border.symmetric(horizontal: BorderSide(color: t.line)),
        ),
      ),
      _ => Container(
        height: 22,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.radius / 2.5),
          boxShadow: t.cardShadow,
        ),
      ),
    };
    final chip = StyleSkew(
      skew: t.skew,
      child: Container(
        width: 26,
        height: 10,
        decoration: BoxDecoration(
          color: t.accent,
          borderRadius: BorderRadius.circular(
            t.chipRadius > 20 ? 6 : t.chipRadius,
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      label: f.label,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? kAdminAccent : Colors.white24,
                  width: selected ? 2.5 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  height: 96,
                  color: t.bg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 22,
                        decoration: band,
                        alignment: Alignment.center,
                        child: Text(
                          'Aa',
                          style: t.head(
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              fontStyle: FontStyle.italic,
                              fontFamily: 'BarlowCondensed',
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(7, 8, 7, 0),
                        child: Row(children: [chip]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(7, 7, 7, 0),
                        child: card,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(7, 6, 7, 0),
                        child: Container(
                          height: 4,
                          color: t.muted.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              f.ready ? f.label : '${f.label} · Yakında',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white70,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
