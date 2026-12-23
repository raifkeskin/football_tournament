import 'package:flutter/material.dart';

import 'admin_form.dart';
import 'admin_page.dart';
import 'app_underline_tabs.dart';

/// Fotoğraf seçme penceresinin bir sekmesi (ör. "Yıldızlı", "Maç").
class PhotoChoiceSource {
  const PhotoChoiceSource({
    required this.label,
    required this.urls,
    this.empty = 'Fotoğraf yok.',
  });

  final String label;
  final List<String> urls;

  /// Sekme boşken yazan açıklama.
  final String empty;
}

/// Pencerenin sonucu: hazır fotoğraf ([url]) ya da "Telefondan Seç".
class PhotoChoice {
  const PhotoChoice.url(String this.url) : phone = false;
  const PhotoChoice.phone() : url = null, phone = true;

  final String? url;
  final bool phone;
}

/// Uygulamanın standart penceresinde fotoğraf seçimi: sekmeler, sayfa
/// sayfa 3×3 ızgara (kaydırma yok; ok düğmeleri ya da yana sürükleme) ve
/// altta "Telefondan Seç". [selected] seçili fotoğraf çerçeveli görünür.
/// [loader] verilirse sekmeler pencere açıkken yüklenir ([sources] yerine).
/// Açılamayan fotoğraf ızgarada yer kaplamaz.
Future<PhotoChoice?> showPhotoChoicePopup(
  BuildContext context, {
  List<PhotoChoiceSource> sources = const [],
  Future<List<PhotoChoiceSource>>? loader,
  String title = 'Fotoğraf Seç',
  String? subtitle,
  String? selected,
  bool phone = true,
}) {
  return showAdminPopup<PhotoChoice>(
    context: context,
    builder: (ctx) => AdminDialogCloseOverlay(
      onClose: () => Navigator.pop(ctx),
      child: loader == null
          ? _PhotoChoiceBody(
              sources: sources,
              title: title,
              subtitle: subtitle,
              selected: selected,
              phone: phone,
            )
          : FutureBuilder<List<PhotoChoiceSource>>(
              future: loader,
              builder: (context, snap) => _PhotoChoiceBody(
                key: ValueKey(snap.hasData),
                sources: snap.data ?? const [],
                loading: !snap.hasData && !snap.hasError,
                title: title,
                subtitle: subtitle,
                selected: selected,
                phone: phone,
              ),
            ),
    ),
  );
}

class _PhotoChoiceBody extends StatefulWidget {
  const _PhotoChoiceBody({
    super.key,
    this.loading = false,
    required this.sources,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.phone,
  });

  final List<PhotoChoiceSource> sources;
  final bool loading;
  final String title;
  final String? subtitle;
  final String? selected;
  final bool phone;

  @override
  State<_PhotoChoiceBody> createState() => _PhotoChoiceBodyState();
}

class _PhotoChoiceBodyState extends State<_PhotoChoiceBody> {
  static const _cols = 3, _rows = 3, _per = _cols * _rows;

  /// Açılışta seçili fotoğrafın olduğu sekme, yoksa ilk dolu sekme.
  late int _tab = () {
    final s = widget.selected;
    if (s != null) {
      final i = widget.sources.indexWhere((e) => e.urls.contains(s));
      if (i >= 0) return i;
    }
    final i = widget.sources.indexWhere((e) => e.urls.isNotEmpty);
    return i < 0 ? 0 : i;
  }();

  late int _page = () {
    final s = widget.selected;
    if (s == null || widget.sources.isEmpty) return 0;
    final i = widget.sources[_tab].urls.indexOf(s);
    return i < 0 ? 0 : i ~/ _per;
  }();

  /// Açılamayan fotoğraflar (ızgaradan çıkar).
  final _broken = <String>{};

  List<String> get _urls => widget.sources.isEmpty
      ? const []
      : [
          for (final u in widget.sources[_tab].urls)
            if (!_broken.contains(u)) u,
        ];

  int get _pages => (_urls.length / _per).ceil().clamp(1, 999);

  void _go(int d) {
    final next = (_page + d).clamp(0, _pages - 1);
    if (next != _page) setState(() => _page = next);
  }

  @override
  Widget build(BuildContext context) {
    final urls = _urls;
    if (_page > _pages - 1) _page = _pages - 1;
    final start = _page * _per;
    final shown = urls.skip(start).take(_per).toList();
    final src = widget.sources.isEmpty ? null : widget.sources[_tab];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: AdminDialogHeader(
            icon: Icons.photo_library_rounded,
            title: widget.title,
            subtitle: widget.subtitle,
          ),
        ),
        if (widget.sources.length > 1)
          AppUnderlineTabs(
            labels: [
              for (final s in widget.sources) '${s.label} · ${s.urls.length}',
            ],
            selected: _tab,
            accent: kAdminAccent,
            fontSize: 14,
            height: 44,
            onSelect: (i) => setState(() {
              _tab = i;
              _page = 0;
            }),
          ),
        // Kısa ekranda ızgara küçülür (pencere kaymaz).
        Flexible(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -150) _go(1);
                if (v > 150) _go(-1);
              },
              child: AspectRatio(
                aspectRatio: _cols / _rows,
                child: widget.loading
                    ? Center(
                        child: CircularProgressIndicator(color: kAdminAccent),
                      )
                    : shown.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            src?.empty ?? 'Fotoğraf yok.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, box) {
                          const gap = 6.0;
                          final side =
                              (box.maxWidth - gap * (_cols - 1)) / _cols;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final u in shown)
                                _tile(u, side, on: u == widget.selected),
                            ],
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
        if (_pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: _page > 0 ? () => _go(-1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                ),
                Text(
                  '${_page + 1} / $_pages',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  onPressed: _page < _pages - 1 ? () => _go(1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                ),
              ],
            ),
          )
        else
          const SizedBox(height: 12),
        if (widget.phone)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: AdminSecondaryButton(
              label: 'Telefondan Seç',
              onPressed: () =>
                  Navigator.pop(context, const PhotoChoice.phone()),
            ),
          )
        else
          const SizedBox(height: 4),
      ],
    );
  }

  Widget _tile(String url, double side, {required bool on}) => GestureDetector(
    onTap: () => Navigator.pop(context, PhotoChoice.url(url)),
    child: Container(
      width: side,
      height: side,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF111A2E),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.08),
          width: on ? 3 : 1,
        ),
      ),
      child: Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: 300,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _broken.add(url));
          });
          return const SizedBox.shrink();
        },
      ),
    ),
  );
}
