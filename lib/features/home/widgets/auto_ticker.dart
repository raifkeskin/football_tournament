import 'dart:async';

import 'package:flutter/material.dart';

/// Yana kendiliğinden kayan şerit (web geniş ana sayfa: haftanın maçları).
/// Öğeler sona gelince baştan sürer (liste iki kez dizilir). Fare üstündeyken
/// durur; "hareketi azalt" açıksa kaymaz, elle kaydırılır. Öğeler şeride
/// sığıyorsa kaymaz.
class AutoTicker extends StatefulWidget {
  const AutoTicker({
    super.key,
    required this.children,
    this.height = 44,
    this.gap = 10,
    this.speed = 40,
  });

  final List<Widget> children;
  final double height;
  final double gap;

  /// Saniyede piksel.
  final double speed;

  @override
  State<AutoTicker> createState() => _AutoTickerState();
}

class _AutoTickerState extends State<AutoTicker> {
  final _scroll = ScrollController();
  Timer? _timer;
  bool _hover = false;
  bool _overflow = false;
  static const _step = Duration(milliseconds: 30);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = null;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _timer = Timer.periodic(_step, (_) => _tick());
  }

  void _tick() {
    if (_hover || !_scroll.hasClients) return;
    final p = _scroll.position;
    final over = p.maxScrollExtent > 0;
    if (over != _overflow) setState(() => _overflow = over);
    if (!over) return;
    // Liste iki kez dizili: ilk kopyanın sonuna gelince başa sar.
    final half = (p.maxScrollExtent + p.viewportDimension) / 2;
    var next = p.pixels + widget.speed * _step.inMilliseconds / 1000;
    if (next >= half) next -= half;
    _scroll.jumpTo(next.clamp(0, p.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.children;
    if (items.isEmpty) return const SizedBox.shrink();
    // Sığmayan şeritte döngü için iki kopya (sığıyorsa tek).
    final n = _overflow ? items.length * 2 : items.length;
    return MouseRegion(
      onEnter: (_) => _hover = true,
      onExit: (_) => _hover = false,
      child: SizedBox(
        height: widget.height,
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemCount: n,
          separatorBuilder: (_, _) => SizedBox(width: widget.gap),
          itemBuilder: (_, i) => items[i % items.length],
        ),
      ),
    );
  }
}
