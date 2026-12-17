import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_accent.dart';
import '../services/app_style.dart';

/// Sade sekme şeridi (futbol uygulaması düzeni): koyu nötr zeminde sekme
/// adları, seçili sekme beyaz + turnuva renginde alt çizgi. Adlar her zaman
/// yazılı; yazı turnuva renginin üstüne binmez, böylece her turnuva renginde
/// okunur (beyaz 18.7:1, seçili olmayan %66 beyaz 8.5:1).
///
/// Sığarsa artan yer sekmelere eşit dağılır. Sığmazsa (5 sekme, dar ekran,
/// büyük yazı) yazı küçültülmez ve kesilmez: şerit yatay kayar, seçili sekme
/// görünür alana gelir, sağdaki solma devamı olduğunu gösterir.
class AppUnderlineTabs extends StatefulWidget {
  const AppUnderlineTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    required this.accent,
    this.leading,
    this.leadingSize = 20,
    this.fontSize = 15,
    this.height = 48,
    this.indicatorHeight = 3,
    this.tabPadding = 12,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Alt çizginin rengi (koyu zeminde görünene dek açılır).
  final Color accent;

  /// Adın solundaki küçük ikon; seçili olmayanlarda soluk çizilir.
  final Widget Function(int index, bool selected)? leading;
  final double leadingSize;
  final double fontSize;
  final double height;
  final double indicatorHeight;

  /// Sekmenin iki yanındaki boşluk; alt çizgi de bu kadar içeriden başlar.
  final double tabPadding;

  static const background = Color(0xFF0B1220);
  static const _outer = 6.0;
  static const _gap = 6.0;
  static const _unselected = Color(0xA8FFFFFF);

  @override
  State<AppUnderlineTabs> createState() => _AppUnderlineTabsState();
}

class _AppUnderlineTabsState extends State<AppUnderlineTabs> {
  final _scroll = ScrollController();
  final _moreRight = ValueNotifier<bool>(false);
  List<double> _widths = const [];
  int? _revealed;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateMore);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _moreRight.dispose();
    super.dispose();
  }

  void _updateMore() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    _moreRight.value = p.pixels < p.maxScrollExtent - 1;
  }

  /// Seçili sekmeyi görünür alanın ortasına getirir.
  void _reveal({required bool animate}) {
    if (!mounted || !_scroll.hasClients || _widths.isEmpty) return;
    final i = widget.selected.clamp(0, _widths.length - 1);
    var x = AppUnderlineTabs._outer;
    for (var k = 0; k < i; k++) {
      x += _widths[k];
    }
    final p = _scroll.position;
    final target = (x + _widths[i] / 2 - p.viewportDimension / 2).clamp(
      0.0,
      p.maxScrollExtent,
    );
    if (animate) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    } else {
      _scroll.jumpTo(target);
    }
    _updateMore();
  }

  double _textWidth(String text, TextStyle style, TextScaler scaler) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final w = tp.width.ceilToDouble() + 1;
    tp.dispose();
    return w;
  }

  Widget _tab(int i, double width, double height, Color line) {
    final sel = i == widget.selected;
    final lead = widget.leading;
    // Keskin: seçili sekme turnuva renginde dolu eğik blok, yazı eğik.
    final keskin = AppStyle.family.value == StyleFamily.keskin;
    return SizedBox(
      width: width,
      height: height,
      child: Semantics(
        button: true,
        selected: sel,
        child: InkWell(
          onTap: () => widget.onSelect(i),
          child: Stack(
            children: [
              if (keskin)
                Positioned(
                  left: widget.tabPadding - 6,
                  right: widget.tabPadding - 6,
                  top: 9,
                  bottom: 9,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: sel ? 1 : 0,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.skewX(-0.24),
                      child: ColoredBox(color: line),
                    ),
                  ),
                ),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (lead != null) ...[
                      Opacity(opacity: sel ? 1 : .55, child: lead(i, sel)),
                      const SizedBox(width: AppUnderlineTabs._gap),
                    ],
                    Text(
                      widget.labels[i],
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                        fontStyle: keskin ? FontStyle.italic : null,
                        letterSpacing: .1,
                        color: sel
                            ? (keskin
                                  ? AppAccent.onColorFor(line)
                                  : Colors.white)
                            : AppUnderlineTabs._unselected,
                      ),
                    ),
                  ],
                ),
              ),
              if (!keskin)
                Positioned(
                  left: widget.tabPadding,
                  right: widget.tabPadding,
                  bottom: 0,
                  height: widget.indicatorHeight,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: sel ? 1 : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: line,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(widget.indicatorHeight),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final line = AppAccent.readable(widget.accent);
    final lead = widget.leading == null
        ? 0.0
        : widget.leadingSize + AppUnderlineTabs._gap;
    final height = math.max(
      widget.height,
      scaler.scale(widget.fontSize) * 1.35 + 18,
    );
    return Material(
      // Klasik'te aynı renk; ailelerde ailenin koyu zemini.
      color: AppStyle.c(0xFF0B1220),
      shape: const Border(bottom: BorderSide(color: Color(0x14FFFFFF))),
      child: LayoutBuilder(
        builder: (context, box) {
          // Ölçü, sekmelerin çizildiği yazı tipiyle ve kalın: seçilince
          // genişlik değişmez.
          final measureStyle = DefaultTextStyle.of(context).style.copyWith(
            fontSize: widget.fontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: .1,
          );
          final natural = [
            for (final l in widget.labels)
              _textWidth(l, measureStyle, scaler) +
                  lead +
                  widget.tabPadding * 2,
          ];
          final avail = box.maxWidth - AppUnderlineTabs._outer * 2;
          final sum = natural.fold<double>(0, (a, b) => a + b);
          final fits = sum <= avail || natural.isEmpty;
          final extra = fits && natural.isNotEmpty
              ? (avail - sum) / natural.length
              : 0.0;
          final widths = [for (final w in natural) w + extra];
          final row = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < widths.length; i++)
                _tab(i, widths[i], height, line),
            ],
          );
          if (fits) {
            _revealed = null;
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppUnderlineTabs._outer,
              ),
              child: row,
            );
          }
          _widths = widths;
          if (_revealed != widget.selected) {
            final animate = _revealed != null;
            _revealed = widget.selected;
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _reveal(animate: animate),
            );
          }
          return Stack(
            children: [
              SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppUnderlineTabs._outer,
                ),
                child: row,
              ),
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                width: 28,
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _moreRight,
                    builder: (context, more, _) => AnimatedOpacity(
                      duration: const Duration(milliseconds: 150),
                      opacity: more ? 1 : 0,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0x000B1220),
                              AppUnderlineTabs.background,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
