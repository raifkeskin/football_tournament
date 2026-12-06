import 'package:flutter/material.dart';

import '../../../core/services/app_accent.dart';

/// Yan menünün liste satırı: vurgu renginde ikon, ad, sağda ok (ya da
/// verilen içerik) ve altında ince çizgi.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.divider = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Sağdaki içerik; verilmezse ok.
  final Widget? trailing;

  /// Alttaki ince çizgi; bir kutunun son satırında kapatılır.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: divider
              ? BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                )
              : null,
          child: Row(
            children: [
              Icon(icon, color: AppAccent.light, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              trailing ??
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white38,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Yan menüde açılır grup (ör. Görünüm Ayarları). Kapalı başlar; başlık
/// satırına dokununca içindeki satırlar ince çerçeveli bir kutuda açılır.
class MenuExpandableGroup extends StatefulWidget {
  const MenuExpandableGroup({
    super.key,
    required this.icon,
    required this.label,
    required this.children,
  });

  final IconData icon;
  final String label;
  final List<Widget> children;

  @override
  State<MenuExpandableGroup> createState() => _MenuExpandableGroupState();
}

class _MenuExpandableGroupState extends State<MenuExpandableGroup> {
  static const _duration = Duration(milliseconds: 200);
  static const _curve = Curves.easeOutCubic;

  bool _expanded = false;

  void _toggle() {
    setState(() => _expanded = !_expanded);
    // Menü kaydırılabilir: açılan satırlar ekranın altında kalmasın.
    if (_expanded) Future.delayed(_duration, _revealPanel);
  }

  void _revealPanel() {
    if (!mounted || !_expanded) return;
    Scrollable.ensureVisible(
      context,
      duration: _duration,
      curve: _curve,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _expanded,
          child: MenuRow(
            icon: widget.icon,
            label: widget.label,
            onTap: _toggle,
            trailing: AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: _duration,
              curve: _curve,
              child: const Icon(
                Icons.expand_more_rounded,
                color: Colors.white38,
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: _duration,
          curve: _curve,
          alignment: Alignment.topCenter,
          child: _expanded
              ? _GroupPanel(children: widget.children)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Açık grubun satırları: hafif zeminli, ince çerçeveli kutu.
class _GroupPanel extends StatelessWidget {
  const _GroupPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Menüdeki kısa yol: ikon, ad ve dokununca yapılacak iş.
@immutable
class MenuShortcut {
  const MenuShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Ana bölüm kutularının altındaki kısa yollar: ikişerli hap düğmeler.
/// Sayı tekse son düğme satırı tek başına kaplar.
class MenuShortcutGrid extends StatelessWidget {
  const MenuShortcutGrid({super.key, required this.items});

  final List<MenuShortcut> items;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i += 2) ...[
          if (i > 0) const SizedBox(height: _gap),
          Row(
            children: [
              Expanded(child: _ShortcutPill(items[i])),
              if (i + 1 < items.length) ...[
                const SizedBox(width: _gap),
                Expanded(child: _ShortcutPill(items[i + 1])),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _ShortcutPill extends StatelessWidget {
  const _ShortcutPill(this.item);

  final MenuShortcut item;

  static const double _height = 38;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item.onTap,
        child: SizedBox(
          height: _height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            // Büyük yazı boyutunda ad sığmazsa küçülür, kesilmez.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(item.icon, size: 17, color: AppAccent.light),
                  const SizedBox(width: 7),
                  Text(
                    item.label,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
