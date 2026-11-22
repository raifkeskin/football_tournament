import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/instagram_share.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../sponsors/sponsor.dart';
import 'poster_background.dart';
import 'poster_share.dart';
import 'standings_poster_designs.dart';
import 'standings_poster_picker.dart' show PosterSponsorField;

/// Maç sonucu afişinin tasarımları. [photo]: maçtan bir fotoğraf zemin olur.
enum MatchResultDesign {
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
}) async {
  final design = ValueNotifier(await _savedDesign());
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
      formats: const [PosterFormat.post, PosterFormat.story],
      scorersOption: true,
      controls: _ResultControls(
        design: design,
        sponsorSel: sponsorSel,
        sponsors: sponsors,
        thumb: (d) => build(d, const [], firstPhoto, const PhotoFrame()),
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
      instagramPost: (ctx, png) =>
          _instagramPost(ctx, png: png, photos: photos, caption: caption),
    );
  } finally {
    design.dispose();
    sponsorSel.dispose();
  }
}

BoxDecoration _field(bool on) => BoxDecoration(
  color: on
      ? kAdminAccent.withValues(alpha: 0.16)
      : Colors.white.withValues(alpha: 0.04),
  borderRadius: BorderRadius.circular(12),
  border: Border.all(
    color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
  ),
);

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

class _ResultControls extends StatefulWidget {
  const _ResultControls({
    required this.design,
    required this.sponsorSel,
    required this.sponsors,
    required this.thumb,
  });

  final ValueNotifier<MatchResultDesign> design;
  final ValueNotifier<Set<String>> sponsorSel;
  final List<Sponsor> sponsors;

  /// Listede tasarımın küçük önizlemesi (gönderi boyutunda çizilir).
  final Widget Function(MatchResultDesign d) thumb;

  @override
  State<_ResultControls> createState() => _ResultControlsState();
}

class _ResultControlsState extends State<_ResultControls> {
  bool _open = false;

  Widget _thumb(MatchResultDesign d) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: 36,
      height: 45,
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox.fromSize(
          size: PosterFormat.post.size,
          child: PosterOptions(
            style: const PosterStyle(format: PosterFormat.post),
            child: widget.thumb(d),
          ),
        ),
      ),
    ),
  );

  Widget _list(MatchResultDesign current) => Container(
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
    ),
    child: Column(
      children: [
        for (final d in MatchResultDesign.values)
          Material(
            color: d == current
                ? kAdminAccent.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                widget.design.value = d;
                _saveDesign(d);
                setState(() => _open = false);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    _thumb(d),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                d.label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              if (d.photo) _photoTag(),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            d.subtitle,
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
                      d == current
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 18,
                      color: d == current ? kAdminAccent : Colors.white38,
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
    return ValueListenableBuilder<MatchResultDesign>(
      valueListenable: widget.design,
      builder: (context, d, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PosterControlRow(
            label: 'Tasarım',
            child: Material(
              color: Colors.transparent,
              child: Ink(
                decoration: _field(_open),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() => _open = !_open),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    child: Row(
                      children: [
                        Text(
                          d.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        if (d.photo) _photoTag(),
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
            child: _open ? _list(d) : const SizedBox(width: double.infinity),
          ),
          if (!d.photo && widget.sponsors.isNotEmpty && !_open) ...[
            const SizedBox(height: 8),
            PosterControlRow(
              label: 'Sponsorlar',
              child: PosterSponsorField(
                selected: widget.sponsorSel,
                onChanged: (v) => widget.sponsorSel.value = v,
                sponsors: widget.sponsors,
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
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
      final ok = await InstagramShare.shareMany([widget.png, ...photos]);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context);
      } else {
        setState(() => _error = 'Instagram açılamadı.');
      }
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
                cacheWidth: 260,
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
                  crossAxisCount: 4,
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
                          'açıklamayı ekleyerek paylaşırsın.'
                    : 'Açıklama panoya kopyalanır. Instagram\'da müziği '
                          'ekleyip açıklamayı yapıştırarak paylaşırsın.',
                style: const TextStyle(
                  color: kAdminMuted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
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
