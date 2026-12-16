import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/instagram_share.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../sponsors/sponsor.dart';
import '../../core/services/share_log.dart';
import 'poster_background.dart';
import 'poster_design_dropdown.dart';
import 'poster_share.dart';
import 'standings_poster_designs.dart';
import 'standings_poster_picker.dart' show PosterSponsorField;
import 'poster_design_prefs.dart';

/// Maç sonucu afişinin tasarımları. [photo]: maçtan bir fotoğraf zemin olur.
enum MatchResultDesign {
  template('Turnuva Tasarımı', 'Turnuvanın afiş tasarımı', false),
  classic('Klasik', 'Turnuva zemini', false),
  cross('Çapraz', 'Haftanın Maçları çerçevesi', false),
  band('Skor Şeridi', 'Fotoğraf + eğik skor şeridi', true),
  panel('Yan Panel', 'Fotoğraf + yan panel', true),
  bug('Skor Rozeti', 'Fotoğraf + köşe skor rozeti', true);

  const MatchResultDesign(this.label, this.subtitle, this.photo);

  final String label;
  final String subtitle;
  final bool photo;

  static MatchResultDesign parse(String? v) =>
      values.firstWhere((e) => e.name == v, orElse: () => cross);
}

const _kPrefDesign = 'match_result_poster_design';

Future<MatchResultDesign> _savedDesign() async {
  try {
    final p = await SharedPreferences.getInstance();
    return MatchResultDesign.parse(p.getString(_kPrefDesign));
  } catch (_) {
    return MatchResultDesign.cross;
  }
}

void _saveDesign(MatchResultDesign d) {
  SharedPreferences.getInstance()
      .then((p) => p.setString(_kPrefDesign, d.name))
      .catchError((_) => true);
}

/// Seçili tasarım fotoğraflı mı (önizleme penceresinin fotoğraf düğmeleri).
class _PhotoActive implements ValueListenable<bool> {
  _PhotoActive(this.design);

  final ValueListenable<MatchResultDesign> design;

  @override
  bool get value => design.value.photo;

  @override
  void addListener(VoidCallback l) => design.addListener(l);

  @override
  void removeListener(VoidCallback l) => design.removeListener(l);
}

/// Maç sonucu afişi penceresi: Tasarım (açılır liste, küçük önizlemeli),
/// fotoğraflı tasarımda maçın fotoğrafları, Klasik / Çapraz'da sponsorlar.
/// Gönderi boyutunda Instagram düğmesi afiş + en çok 9 maç fotoğrafıyla
/// çoklu gönderi adımını açar; açıklama [caption] panoya kopyalanır.
Future<void> showMatchResultShare({
  required BuildContext context,
  required MatchCrossData data,
  required Widget Function(List<Sponsor> sponsors) classic,
  required List<Sponsor> sponsors,
  required List<String> photos,
  required String caption,
  required String fileSlug,
  required String leagueId,
  required List<String> imageUrls,

  /// Turnuvanın seçtiği afiş tasarımı; verilirse listede ilk ve seçili.
  Widget Function(List<Sponsor> sponsors)? template,
  String templateName = '',

  /// Turnuvanın Maç Sonucu kategorisi seçimi (açık tasarımlar, varsayılan).
  PosterCategoryPrefs prefs = PosterCategoryPrefs.empty,
}) async {
  var saved = await _savedDesign();
  if (template != null) saved = MatchResultDesign.template;
  if (template == null && saved == MatchResultDesign.template) {
    saved = MatchResultDesign.cross;
  }
  final designs = prefs.apply([
    for (final d in MatchResultDesign.values)
      if (d != MatchResultDesign.template || template != null) d,
  ], (d) => d.name);
  saved = prefs.initial(designs, saved, (d) => d.name);
  final design = ValueNotifier(saved);
  if (!context.mounted) return;
  final sponsorSel = ValueNotifier<Set<String>>({
    for (final s in sponsors) s.id,
  });
  List<Sponsor> visible() => [
    for (final s in sponsors)
      if (sponsorSel.value.contains(s.id)) s,
  ];
  final firstPhoto = photos.isEmpty ? null : NetworkImage(photos.first);

  Widget build(
    MatchResultDesign d,
    List<Sponsor> sp,
    ImageProvider? photo,
    PhotoFrame frame,
  ) => switch (d) {
    MatchResultDesign.template => template?.call(sp) ?? classic(sp),
    MatchResultDesign.classic => classic(sp),
    MatchResultDesign.cross => MatchCrossPoster(data: data.withSponsors(sp)),
    MatchResultDesign.band => PhotoBandPoster(
      data: data,
      photo: photo,
      frame: frame,
    ),
    MatchResultDesign.panel => PhotoPanelPoster(
      data: data,
      photo: photo,
      frame: frame,
    ),
    MatchResultDesign.bug => PhotoBugPoster(
      data: data,
      photo: photo,
      frame: frame,
    ),
  };

  try {
    await showPosterPreview(
      context: context,
      title: 'Maç Sonucunu Paylaş',
      fileName: 'mac_sonucu_$fileSlug',
      fileNameOf: () => design.value == MatchResultDesign.classic
          ? 'mac_sonucu_$fileSlug'
          : 'mac_sonucu_${design.value.name}_$fileSlug',
      imageUrls: [
        ...imageUrls,
        for (final s in sponsors)
          if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
      ],
      leagueId: leagueId,
      kind: PosterKind.match,
      backgroundWatch: design,
      backgroundActive: () => design.value == MatchResultDesign.classic,
      formats: const [PosterFormat.post, PosterFormat.story],
      scorersOption: true,
      controls: PosterDesignDropdown<MatchResultDesign>(
        value: design,
        onChanged: _saveDesign,
        items: [
          for (final d in designs)
            PosterDesignItem(
              value: d,
              label: d == MatchResultDesign.template && templateName.isNotEmpty
                  ? templateName
                  : d.label,
              subtitle: d.subtitle,
              photo: d.photo,
              thumb: () => build(d, const [], firstPhoto, const PhotoFrame()),
            ),
        ],
        whenClosed: (d) => d.photo || sponsors.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 8),
                child: PosterControlRow(
                  label: 'Sponsorlar',
                  child: PosterSponsorField(
                    selected: sponsorSel,
                    onChanged: (v) => sponsorSel.value = v,
                    sponsors: sponsors,
                  ),
                ),
              ),
      ),
      poster: ListenableBuilder(
        listenable: Listenable.merge([design, sponsorSel]),
        builder: (_, _) =>
            build(design.value, visible(), null, const PhotoFrame()),
      ),
      photoPoster: (photo, frame) => ValueListenableBuilder<MatchResultDesign>(
        valueListenable: design,
        builder: (_, d, _) => build(d, const [], photo, frame),
      ),
      photoUrl: photos.isEmpty ? null : photos.first,
      photoChoices: photos,
      choicesTitle: 'MAÇ FOTOĞRAFLARI',
      photoActive: _PhotoActive(design),
      minZoom: 0.3,
      instagramPost: (ctx, png) =>
          _instagramPost(ctx, png: png, photos: photos, caption: caption),
    );
  } finally {
    design.dispose();
    sponsorSel.dispose();
  }
}

// ------------------------------------------------------------------ Instagram

/// Gönderi: afiş + seçilen maç fotoğrafları (en çok 9) Instagram'da çoklu
/// gönderi olarak açılır; açıklama panoya kopyalanır. Fotoğraf yoksa yalnız
/// afiş açılır.
Future<void> _instagramPost(
  BuildContext context, {
  required Uint8List png,
  required List<String> photos,
  required String caption,
}) async {
  if (photos.isEmpty) {
    await Clipboard.setData(ClipboardData(text: caption));
    ShareLog.about('match_result');
    await InstagramShare.share(png, story: false);
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => _CarouselDialog(png: png, photos: photos, caption: caption),
  );
}

class _CarouselDialog extends StatefulWidget {
  const _CarouselDialog({
    required this.png,
    required this.photos,
    required this.caption,
  });

  final Uint8List png;
  final List<String> photos;
  final String caption;

  @override
  State<_CarouselDialog> createState() => _CarouselDialogState();
}

class _CarouselDialogState extends State<_CarouselDialog> {
  static const _max = 9;
  final _picked = <String>[];
  bool _busy = false;
  String? _error;
  String? _notice;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  void _toggle(String url) {
    setState(() {
      _error = null;
      if (_picked.contains(url)) {
        _picked.remove(url);
      } else if (_picked.length < _max) {
        _picked.add(url);
      } else {
        _error = 'En çok $_max fotoğraf seçilebilir.';
      }
    });
  }

  /// Fotoğrafı tam ekran açar: kaydırarak diğerlerine geçilir, iki
  /// parmakla yakınlaşır; "Seç / Çıkar" sıraya ekler ya da çıkarır.
  Future<void> _zoom(String url) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _PhotoViewer(
        photos: widget.photos,
        initial: widget.photos.indexOf(url),
        order: (u) => _picked.contains(u) ? _picked.indexOf(u) + 2 : null,
        toggle: _toggle,
        full: () => _picked.length >= _max,
      ),
    );
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Clipboard.setData(ClipboardData(text: widget.caption));
      final photos = await Future.wait(
        _picked.map((u) async {
          final r = await http
              .get(Uri.parse(u))
              .timeout(const Duration(seconds: 30));
          if (r.statusCode != 200) throw Exception('Fotoğraf inmedi');
          return r.bodyBytes;
        }),
      );
      ShareLog.about('match_result');
      final r = await InstagramShare.shareMany([widget.png, ...photos]);
      if (!mounted) return;
      if (r == 'feed' || r == 'sheet') {
        Navigator.pop(context);
        return;
      }
      if (r == 'gallery') {
        setState(
          () => _notice =
              'Görseller Fotoğraflar\'a kaydedildi. Instagram\'da diğer '
              'fotoğrafları çoklu seçimle ekle, açıklamayı yapıştır.',
        );
        return;
      }
      // Android'de çoklu görseli alan gönderi ekranı yok (Instagram Reels'e
      // açıyordu): fotoğraflar galeriye kaydedilir, gönderi ekranı afişle
      // açılır; diğerleri Instagram'da çoklu seçimle eklenir.
      if (photos.isNotEmpty) {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        final stamp = DateTime.now().millisecondsSinceEpoch;
        for (final (i, b) in photos.indexed) {
          await Gal.putImageBytes(b, name: 'ligmasasi_${stamp}_${i + 1}');
        }
      }
      ShareLog.about('match_result');
      final ok = await InstagramShare.share(widget.png, story: false);
      if (!mounted) return;
      setState(() {
        if (ok) {
          _notice =
              'Fotoğraflar galeriye kaydedildi. Instagram gönderisi afişle '
              'açıldı: çoklu seçimle diğer fotoğrafları ekle, açıklamayı '
              'yapıştır.';
        } else {
          _error = 'Instagram açılamadı.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Hazırlanamadı: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _badge(String text, {bool gold = false, bool empty = false}) =>
      Container(
        width: 20,
        height: 20,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: empty
              ? Colors.black.withValues(alpha: 0.35)
              : gold
              ? const Color(0xFFF2C14E)
              : kAdminAccent,
          border: empty
              ? Border.all(
                  color: Colors.white.withValues(alpha: 0.85),
                  width: 1.5,
                )
              : null,
        ),
        child: Text(
          text,
          style: TextStyle(
            color: gold ? const Color(0xFF0B1430) : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final cells = <Widget>[
      Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(widget.png, fit: BoxFit.cover),
          Positioned(top: 4, right: 4, child: _badge('1', gold: true)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              color: Colors.black.withValues(alpha: 0.6),
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: const Text(
                'AFİŞ',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
        ],
      ),
      for (final u in widget.photos)
        GestureDetector(
          onTap: _busy ? null : () => _toggle(u),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                u,
                fit: BoxFit.cover,
                cacheWidth: 360,
                errorBuilder: (_, _, _) =>
                    const ColoredBox(color: Colors.white10),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: _picked.contains(u)
                    ? _badge('${_picked.indexOf(u) + 2}')
                    : _badge('', empty: true),
              ),
              // Büyüteç: tam ekran açar, oradan da seçilir.
              Positioned(
                left: 2,
                bottom: 2,
                child: IconButton(
                  onPressed: _busy ? null : () => _zoom(u),
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: 0.55),
                    minimumSize: const Size(30, 30),
                    padding: EdgeInsets.zero,
                  ),
                  icon: const Icon(
                    Icons.zoom_in_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.fromLTRB(12, safe.top + 8, 12, safe.bottom + 8),
      child: AdminDialogCloseOverlay(
        onClose: _busy ? null : () => Navigator.pop(context),
        child: Container(
          width: double.infinity,
          height: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: adminDialogDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              const Text(
                'Instagram gönderisi',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Afiş ilk görsel olur. Yanına maçın fotoğraflarından en çok 9 '
                'tane seç; dokunma sırası gönderideki sıradır.',
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Afiş + ${_picked.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const TextSpan(text: ' / 9 fotoğraf'),
                  ],
                ),
                style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.count(
                  crossAxisCount: 3,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                  childAspectRatio: 4 / 5,
                  children: [
                    for (final (i, c) in cells.indexed)
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            width: 2,
                            color: i == 0
                                ? const Color(0xFFF2C14E)
                                : _picked.contains(widget.photos[i - 1])
                                ? kAdminAccent
                                : Colors.transparent,
                          ),
                        ),
                        child: c,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Text(
                          'Açıklama',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                        Spacer(),
                        Text(
                          'Maç sonu haberi',
                          style: TextStyle(
                            color: Color(0xFFF2C14E),
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.caption,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _ios
                    ? 'Açıklama panoya kopyalanır. Görseller Fotoğraflar\'a '
                          'kaydedilir; Instagram afişle açılır, diğer '
                          'fotoğrafları çoklu seçimle ekleyip müziği ve '
                          'açıklamayı ekleyerek paylaşırsın. Afiş kesilmesin '
                          'diye Instagram\'da "Oran"a dokunup 4:5\'i seç.'
                    : 'Açıklama panoya kopyalanır. Instagram\'da müziği '
                          'ekleyip açıklamayı yapıştırarak paylaşırsın. Afiş '
                          'kesilmesin diye "Oran"a dokunup 4:5\'i seç '
                          '(Instagram kare açar).',
                style: const TextStyle(
                  color: kAdminMuted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
              if (_notice != null) ...[
                const SizedBox(height: 6),
                Text(
                  _notice!,
                  style: TextStyle(color: kAdminAccent, fontSize: 12.5),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFFBBF24),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                height: 50,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF962FBF),
                        Color(0xFFD62976),
                        Color(0xFFFA7E1E),
                      ],
                    ),
                  ),
                  child: TextButton(
                    onPressed: _busy ? null : _open,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Instagram\'da aç · ${_picked.length + 1} görsel',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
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
}

/// Tam ekran fotoğraf: yana kaydırarak gezilir, iki parmakla yakınlaşır;
/// alttaki düğme fotoğrafı gönderiye ekler ya da çıkarır.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.photos,
    required this.initial,
    required this.order,
    required this.toggle,
    required this.full,
  });

  final List<String> photos;
  final int initial;

  /// Seçiliyse gönderideki sırası (afiş 1), değilse null.
  final int? Function(String url) order;
  final void Function(String url) toggle;

  /// 9 fotoğraf seçildi mi.
  final bool Function() full;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _page = PageController(
    initialPage: widget.initial.clamp(0, 1 << 20),
  );
  late int _i = widget.initial.clamp(0, widget.photos.length - 1);

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.photos[_i];
    final order = widget.order(url);
    final safe = MediaQuery.paddingOf(context);
    final blocked = order == null && widget.full();
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          PageView.builder(
            controller: _page,
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: Image.network(
                  widget.photos[i],
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white38,
                    size: 48,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: safe.top + 8,
            left: 8,
            right: 8,
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_i + 1} / ${widget.photos.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                const SizedBox(width: 48),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: safe.bottom + 20,
            child: Center(
              child: FilledButton.icon(
                onPressed: blocked
                    ? null
                    : () => setState(() => widget.toggle(url)),
                icon: Icon(
                  order == null
                      ? Icons.add_circle_outline_rounded
                      : Icons.remove_circle_outline_rounded,
                ),
                label: Text(
                  order == null
                      ? (blocked ? '9 fotoğraf seçildi' : 'Seç')
                      : '$order. sırada · Çıkar',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: order == null
                      ? kAdminAccent
                      : Colors.black.withValues(alpha: 0.6),
                  foregroundColor: Colors.white,
                  side: order == null
                      ? null
                      : const BorderSide(color: Colors.white),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
