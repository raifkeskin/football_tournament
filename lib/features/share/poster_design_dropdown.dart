import 'package:flutter/material.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'poster_background.dart';
import 'poster_share.dart';

/// Açılır tasarım listesindeki bir seçenek.
class PosterDesignItem<T> {
  const PosterDesignItem({
    required this.value,
    required this.label,
    required this.subtitle,
    required this.thumb,
    this.photo = false,
  });

  final T value;
  final String label;
  final String subtitle;

  /// Küçük önizleme: afiş gönderi boyutunda çizilip küçültülür.
  final Widget Function() thumb;

  /// Fotoğraflı tasarım (FOTO etiketi).
  final bool photo;
}

Widget _photoTag() => Container(
  margin: const EdgeInsets.only(left: 6),
  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
  decoration: BoxDecoration(
    color: const Color(0xFFF2C14E),
    borderRadius: BorderRadius.circular(4),
  ),
  child: const Text(
    'FOTO',
    style: TextStyle(
      color: Color(0xFF0B1430),
      fontSize: 8.5,
      fontWeight: FontWeight.w900,
      letterSpacing: 0.8,
    ),
  ),
);

/// Afiş penceresinde "Tasarım" satırı: seçili tasarımın adı; dokununca
/// küçük önizlemeli liste alt alta açılır, seçince kapanır. Liste açıkken
/// [whenClosed] (ör. sponsor / fotoğraf satırları) gizlenir.
class PosterDesignDropdown<T> extends StatefulWidget {
  const PosterDesignDropdown({
    super.key,
    required this.value,
    required this.items,
    this.onChanged,
    this.whenClosed,
  });

  final ValueNotifier<T> value;
  final List<PosterDesignItem<T>> items;
  final ValueChanged<T>? onChanged;

  /// Seçili tasarıma göre altta gösterilen ek satırlar.
  final Widget Function(T value)? whenClosed;

  @override
  State<PosterDesignDropdown<T>> createState() =>
      _PosterDesignDropdownState<T>();
}

class _PosterDesignDropdownState<T> extends State<PosterDesignDropdown<T>> {
  bool _open = false;

  PosterDesignItem<T> _item(T v) => widget.items.firstWhere(
    (e) => e.value == v,
    orElse: () => widget.items.first,
  );

  Widget _thumb(PosterDesignItem<T> it) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: 36,
      height: 45,
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox.fromSize(
          size: PosterFormat.post.size,
          child: IgnorePointer(
            child: PosterOptions(
              style: const PosterStyle(format: PosterFormat.post),
              child: it.thumb(),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _list(T current) => Container(
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
    ),
    child: Column(
      children: [
        for (final it in widget.items)
          Material(
            color: it.value == current
                ? kAdminAccent.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                widget.value.value = it.value;
                widget.onChanged?.call(it.value);
                setState(() => _open = false);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    _thumb(it),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  it.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              if (it.photo) _photoTag(),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            it.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      it.value == current
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 18,
                      color: it.value == current
                          ? kAdminAccent
                          : Colors.white38,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<T>(
      valueListenable: widget.value,
      builder: (context, v, _) {
        final it = _item(v);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Tek tasarım (turnuvanın afiş ailesi): seçici gösterilmez.
            if (widget.items.length > 1)
              PosterControlRow(
                label: 'Tasarım',
                child: Material(
                  color: Colors.transparent,
                  child: Ink(
                    decoration: BoxDecoration(
                      color: _open
                          ? kAdminAccent.withValues(alpha: 0.16)
                          : Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _open
                            ? kAdminAccent
                            : Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _open = !_open),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                it.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (it.photo) _photoTag(),
                            const Spacer(),
                            AnimatedRotation(
                              turns: _open ? 0.5 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: _open ? _list(v) : const SizedBox(width: double.infinity),
            ),
            if (!_open && widget.whenClosed != null) widget.whenClosed!(v),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}
