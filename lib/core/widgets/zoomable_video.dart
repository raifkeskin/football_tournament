import 'package:flutter/material.dart';

/// Video üstünde iki parmakla büyütme / küçültme (1×–4×). Büyütülmüşken tek
/// parmakla kaydırılır, çift dokunuş eski hâline döndürür. Büyütülmemişken
/// tek dokunuş beklemeden [onTap]'e gider (çift dokunuş beklenmez).
class ZoomableVideo extends StatefulWidget {
  const ZoomableVideo({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onZoomChanged,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Büyütülmemişken çift dokunma (ör. Doldur / Sığdır); büyütülmüşken çift
  /// dokunma büyütmeyi sıfırlar.
  final VoidCallback? onDoubleTap;

  /// Büyütme başladı / bitti (ör. hikâyede sayfa kaydırmayı kapatmak için).
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<ZoomableVideo> createState() => _ZoomableVideoState();
}

class _ZoomableVideoState extends State<ZoomableVideo>
    with SingleTickerProviderStateMixin {
  final _t = TransformationController();
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  Animation<Matrix4>? _back;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _t.addListener(_onTransform);
    _anim.addListener(() {
      final b = _back;
      if (b != null) _t.value = b.value;
    });
  }

  void _onTransform() {
    final z = _t.value.getMaxScaleOnAxis() > 1.01;
    if (z == _zoomed) return;
    setState(() => _zoomed = z);
    widget.onZoomChanged?.call(z);
  }

  void _reset() {
    _back = Matrix4Tween(
      begin: _t.value,
      end: Matrix4.identity(),
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _t.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTap: _zoomed ? _reset : widget.onDoubleTap,
      child: InteractiveViewer(
        transformationController: _t,
        minScale: 1,
        maxScale: 4,
        panEnabled: _zoomed,
        clipBehavior: Clip.hardEdge,
        child: widget.child,
      ),
    );
  }
}
