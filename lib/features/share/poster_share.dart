import 'dart:async';

import '../identity/my_identity.dart';
import '../../core/services/poster_consent.dart';

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/instagram_share.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/utils/in_app_browser.dart';
import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/photo_choice_popup.dart';
import 'app_photo_picker.dart';
import 'poster_background.dart';
import 'poster_look.dart';
import 'standings_poster_designs.dart' show posterLookForLeague;
import '../../core/widgets/brand_icons.dart';
import '../billing/premium_gate.dart';
import '../../core/services/share_log.dart';

/// Afişlerin hikâye boyutu (mantıksal); paylaşırken 3x çizilir → 1080×1920.
/// Gönderi boyutu için [PosterFormat.post].
const kPosterSize = Size(360, 640);
const _kPixelRatio = 3.0;

const _kPrefFormat = 'poster_format';
const _kPrefScorers = 'poster_scorers';
const _kPrefMinutes = 'poster_scorer_minutes';

/// Afişi önizleme popup'ında gösterir. Pencerede boyut (hikâye / gönderi),
/// zemin (fotoğraf / sade) ve maç sonucunda gol atanlar seçilir; "Paylaş"
/// PNG'yi telefonun paylaşım menüsüne, "Instagram" seçili boyuta göre
/// Instagram'ın hikâye ya da gönderi ekranına (Android ve iOS, Instagram
/// yüklüyse), "Telefona indir" galeriye (web'de dosya olarak) kaydeder.
/// Seçimler cihazda hatırlanır.
///
/// [imageUrls]: afişteki ağ resimleri; çizimden önce yüklenir ki PNG'de
/// eksik kalmasın.
///
/// [kind] ve [leagueId] ya da [seasonId] verilirse turnuvanın o afiş türü
/// için seçtiği arka plan zemin olarak kullanılır ve sade zemin seçeneği
/// çıkar; [kind] yoksa (kadro, esame, diziliş) afiş kendi takım rengi
/// zeminiyle çizilir.
///
/// [formats]: afişin desteklediği boyutlar (birden fazlaysa sekme çıkar).
/// [scorersOption]: "Gol atanlar" anahtarı gösterilsin mi.
/// [rememberFormat]: false ise cihazda son seçilen boyut yerine her zaman
/// [formats]'ın ilki (ör. puan durumu: Hikâye) seçili açılır.
///
/// [backTitle] verilirse pencerenin üstünde geri oku ve bu başlık çıkar;
/// geri okuna basılınca pencere kapanır ve `true` döner (ör. tasarım
/// seçimine dönmek için). [controls] boyut seçiminin altına eklenen ek
/// seçimlerdir (ör. Takım afişinde takım ve slogan).
///
/// Maç afişlerinde ([PosterKind.match]) zemin seçilmez: turnuvanın afiş
/// görseli varsa o, yoksa varsayılan stadyum fotoğrafı kullanılır.
///
/// [photoPoster] verilirse afiş seçilen fotoğrafla çizilir ve pencerede
/// "Fotoğraf seç" çıkar: galeriden seçilen fotoğraf yalnız bu afişte
/// kullanılır, hiçbir yere kaydedilmez. Başlangıçta [photoUrl] (ör.
/// oyuncunun profil fotoğrafı) kullanılır. Önizlemede fotoğraf sürüklenerek
/// kaydırılır, iki parmakla yakınlaştırılır ([PhotoFrame]).
///
/// [photoActive] verilirse fotoğraf düğmeleri ve [photoPoster] yalnız
/// değeri true iken kullanılır; false iken [poster] çizilir (ör. pencerede
/// fotoğraflı / fotoğrafsız tasarım sekmesi). [fileNameOf] verilirse dosya
/// adı paylaşım anında ondan okunur (seçili tasarımın adı).
///
/// [kind] verilen (arka plan görselli) afişte pencerede "Arka Plan ·
/// Telefondan Seç" çıkar: seçilen fotoğraf yalnız bu paylaşımda zemin olur,
/// hiçbir yere kaydedilmez. [backgroundActive] verilirse düğme yalnız true
/// döndürdüğü sürece görünür (ör. yalnız Klasik tasarım seçiliyken);
/// [backgroundWatch] değişince yeniden sorulur.
Future<bool?> showPosterPreview({
  required BuildContext context,
  String? backTitle,
  Widget? controls,
  Widget? poster,
  Widget Function(ImageProvider? photo, PhotoFrame frame)? photoPoster,
  String? photoUrl,
  List<String> photoChoices = const [],
  String choicesTitle = 'FOTOĞRAFLAR',
  required String fileName,
  List<String> imageUrls = const [],
  String? shareText,
  String? leagueId,
  String? seasonId,
  PosterKind? kind,
  String title = 'Afişi Paylaş',
  List<PosterFormat> formats = const [PosterFormat.story],
  bool scorersOption = false,
  bool rememberFormat = true,
  ValueListenable<bool>? photoActive,
  String Function()? fileNameOf,
  Future<void> Function(BuildContext context, Uint8List png)? instagramPost,
  double minZoom = 1,
  bool Function()? backgroundActive,
  Listenable? backgroundWatch,
  String? lookLeagueId,
}) async {
  // Premium kilidi (iap_products.premium_features 'posters'); kapalıyken
  // hiç etkisi yok.
  if (await premiumGate(context, PremiumFeature.posters)) return null;
  if (!context.mounted || await identityMediaGate(context)) return null;
  // Afişlerde sosyal medya / tanıtım izni (en çok 10 dk önceki liste).
  await PosterConsent.ensureLoaded();
  // Turnuvanın afiş ailesinin görünüşü (Dalga, Çapraz…): afiş ailenin yazı
  // tipi, renkleri ve süsüyle çizilir; aile yoksa bugünkü gibi. Afiş kendi
  // görünüşünü verdiyse (içteki kapsam) o geçerli.
  PosterLook? look;
  final lid = lookLeagueId ?? leagueId;
  if (lid != null && lid.isNotEmpty) {
    try {
      look = await posterLookForLeague(lid);
    } catch (_) {}
  }
  if (look != null) {
    final l = look;
    final p = poster;
    if (p != null) poster = PosterLookScope(look: l, child: p);
    final pp = photoPoster;
    if (pp != null) {
      photoPoster = (photo, frame) =>
          PosterLookScope(look: l, child: pp(photo, frame));
    }
  }
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    builder: (_) => _PosterPreviewDialog(
      backTitle: backTitle,
      controls: controls,
      poster: poster,
      photoPoster: photoPoster,
      // Sosyal medya ve tanıtım izni olmayan futbolcunun fotoğrafı afişe
      // girmez.
      photoUrl: PosterConsent.ok(photoUrl) ? photoUrl : null,
      photoChoices: [
        for (final u in photoChoices)
          if (PosterConsent.ok(u)) u,
      ],
      choicesTitle: choicesTitle,
      fileName: fileName,
      imageUrls: imageUrls,
      shareText: shareText,
      leagueId: leagueId,
      seasonId: seasonId,
      kind: kind,
      title: title,
      formats: formats,
      scorersOption: scorersOption,
      rememberFormat: rememberFormat,
      photoActive: photoActive,
      fileNameOf: fileNameOf,
      instagramPost: instagramPost,
      minZoom: minZoom,
      backgroundActive: backgroundActive,
      backgroundWatch: backgroundWatch,
    ),
  );
}

/// Fotoğraflı afişte fotoğrafın kadrajı: [align] görünen bölge
/// (BoxFit.cover hizası), [zoom] 1–3 arası yakınlaştırma.
class PhotoFrame {
  const PhotoFrame({this.align = Alignment.topCenter, this.zoom = 1});

  final Alignment align;
  final double zoom;
}

/// Önizlemedeki fotoğraf sürüklemesi pencerenin kaydırmasına kaptırılmasın:
/// parmak önizlemeye değer değmez hareketi üstlenir.
class _EagerScale extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _PosterPreviewDialog extends StatefulWidget {
  const _PosterPreviewDialog({
    required this.poster,
    required this.photoPoster,
    required this.photoUrl,
    this.photoChoices = const [],
    this.choicesTitle = 'FOTOĞRAFLAR',
    required this.fileName,
    required this.imageUrls,
    required this.title,
    required this.formats,
    required this.scorersOption,
    this.rememberFormat = true,
    this.shareText,
    this.leagueId,
    this.seasonId,
    this.kind,
    this.backTitle,
    this.controls,
    this.photoActive,
    this.instagramPost,
    this.minZoom = 1,
    this.fileNameOf,
    this.backgroundActive,
    this.backgroundWatch,
  });

  /// Arka planı telefondan seçme düğmesi ne zaman görünür (yoksa [kind]
  /// verildiyse hep).
  final bool Function()? backgroundActive;
  final Listenable? backgroundWatch;

  /// false iken fotoğraf düğmeleri gizlenir ve [poster] çizilir.
  final ValueListenable<bool>? photoActive;

  /// Gönderi boyutunda Instagram düğmesi bunu çağırır (ör. afiş + maç
  /// fotoğraflarıyla çoklu gönderi adımı); yoksa yalnız afiş açılır.
  /// Fotoğrafın en çok ne kadar küçültülebileceği (1 = alanı kaplar; daha
  /// küçükse afiş boşluğu kendisi doldurur, ör. bulanık fotoğraf).
  final double minZoom;

  final Future<void> Function(BuildContext context, Uint8List png)?
  instagramPost;

  /// Dosya adı (seçili tasarıma göre); yoksa [fileName].
  final String Function()? fileNameOf;

  final String? backTitle;
  final Widget? controls;
  final Widget? poster;
  final Widget Function(ImageProvider? photo, PhotoFrame frame)? photoPoster;
  final String? photoUrl;

  /// Hazır fotoğraflar (ör. profil + yıldızlanan maç fotoğrafları): küçük
  /// resim şeridi; dokununca afişe o gelir.
  final List<String> photoChoices;

  /// Hazır fotoğraf ızgarasını açan düğmenin adı (ör. MAÇ FOTOĞRAFLARI).
  final String choicesTitle;
  final String fileName;
  final List<String> imageUrls;
  final String title;
  final List<PosterFormat> formats;
  final bool scorersOption;

  /// false: pencere her zaman [formats]'ın ilkiyle açılır (cihazda son
  /// seçilen boyut kullanılmaz).
  final bool rememberFormat;
  final String? shareText;
  final String? leagueId;
  final String? seasonId;
  final PosterKind? kind;

  @override
  State<_PosterPreviewDialog> createState() => _PosterPreviewDialogState();
}

class _PosterPreviewDialogState extends State<_PosterPreviewDialog> {
  final _boundaryKey = GlobalKey();
  late final Future<void> _ready = _prepare();
  bool _sharing = false;
  bool _saving = false;
  bool _instagramBusy = false;

  /// İndirme bitti: düğme birkaç saniye "KAYDEDİLDİ" gösterir (galeriye
  /// kayıt bildirim üretmediği için kullanıcı çalışmadı sanmasın).
  bool _saved = false;
  Timer? _savedTimer;
  late final Future<bool> _instagram = InstagramShare.isAvailable();

  /// Pencerenin altında gösterilen sonuç (snackbar popup'ın arkasında
  /// kalıyordu).
  ({String text, bool error, bool gallery})? _notice;

  void _say(String text, {bool error = false, bool gallery = false}) {
    if (mounted) {
      setState(() => _notice = (text: text, error: error, gallery: gallery));
    }
  }

  void _flashSaved() {
    HapticFeedback.mediumImpact();
    _savedTimer?.cancel();
    setState(() => _saved = true);
    _savedTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.photoActive?.addListener(_onPhotoActive);
  }

  void _onPhotoActive() {
    if (mounted) setState(() {});
  }

  /// Fotoğraflı afiş şu an çiziliyor mu (tasarım sekmesine göre).
  bool get _photoOn =>
      widget.photoPoster != null && (widget.photoActive?.value ?? true);

  @override
  void dispose() {
    widget.photoActive?.removeListener(_onPhotoActive);
    _savedTimer?.cancel();
    super.dispose();
  }

  late PosterFormat _format = widget.formats.first;

  /// Fotoğraflı afişte kullanılan fotoğraf; [_picked] seçildiyse o.
  late final ImageProvider? _profile = (widget.photoUrl ?? '').trim().isEmpty
      ? null
      : NetworkImage(widget.photoUrl!.trim());
  ImageProvider? _picked;
  ImageProvider? get _photo => _picked ?? _profile;

  /// Şeritten seçilen hazır fotoğraf (boşsa profil ya da galeriden seçilen).
  String _choice = '';

  Future<void> _useChoice(String url) async {
    final first = (widget.photoUrl ?? '').trim();
    final image = url == first ? null : NetworkImage(url);
    if (image != null) {
      try {
        await precacheImage(image, context);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _choice = url;
      _picked = image;
      _frame = const PhotoFrame();
    });
  }

  bool get _hasChoices => widget.photoChoices.length > 1;

  /// Hazır fotoğrafların tamamı sayfalı ızgarada (kaydırma yok); dokunulan
  /// afişe gelir, "Telefondan Seç" galeriyi açar.
  Future<void> _openChoices() async {
    final urls = widget.photoChoices;
    final first = (widget.photoUrl ?? '').trim();
    final r = await showPhotoChoicePopup(
      context,
      sources: [PhotoChoiceSource(label: widget.choicesTitle, urls: urls)],
      selected: _choice.isNotEmpty
          ? _choice
          : _picked == null
          ? first
          : null,
    );
    if (r == null || !mounted) return;
    if (r.phone) {
      await _pickPhoto();
    } else if (r.url != null) {
      await _useChoice(r.url!);
    }
  }

  PhotoFrame _frame = const PhotoFrame();
  double _zoomStart = 1;

  /// Önizlemeye dokunuş (fotoğraf sürüklemesinden ayırmak için).
  DateTime? _tapAt;
  double _tapMove = 0;
  bool _tapMulti = false;

  /// Afiş, kendi boyutunda (önizleme ve büyük görünüm aynı çizim).
  Widget _posterAt(Size size) => SizedBox.fromSize(
    size: size,
    child: PosterOptions(
      style: PosterStyle(
        format: _format,
        showScorers: _scorers,
        showMinutes: _minutes,
      ),
      child: PosterBackground(
        image: _bgPicked ?? _background,
        child:
            (_photoOn ? widget.photoPoster!(_photo, _frame) : null) ??
            widget.poster ??
            const SizedBox(),
      ),
    ),
  );

  /// Önizlemeye dokununca afiş tam ekranda; sağ üstteki X ile kapanır.
  void _openLarge(Size size) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black,
      pageBuilder: (ctx, _, _) => Material(
        color: Colors.black,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 52, 8, 8),
                  child: Center(child: FittedBox(child: _posterAt(size))),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  tooltip: 'Kapat',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Önizlemede sürükleme/yakınlaştırma. Parmak sağa giderse fotoğraf da
  /// sağa kayar (hiza sola döner); [width] önizlemenin ekrandaki genişliği.
  void _moveFrame(ScaleUpdateDetails d, double width) {
    final k = 2 / (width * 0.6 * _frame.zoom);
    setState(() {
      _frame = PhotoFrame(
        align: Alignment(
          (_frame.align.x - d.focalPointDelta.dx * k).clamp(-1.0, 1.0),
          (_frame.align.y - d.focalPointDelta.dy * k).clamp(-1.0, 1.0),
        ),
        zoom: (_zoomStart * d.scale).clamp(widget.minZoom, 3.0).toDouble(),
      );
    });
  }

  Future<void> _pickPhoto() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 90,
      );
      if (f == null || !mounted) return;
      final image = MemoryImage(await f.readAsBytes());
      if (!mounted) return;
      await precacheImage(image, context);
      if (mounted) {
        setState(() {
          _choice = '';
          _picked = image;
          _frame = const PhotoFrame();
        });
      }
    } catch (e) {
      _say('Fotoğraf açılamadı: $e', error: true);
    }
  }

  Widget _photoSourceButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(40),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w800),
    ),
  );

  /// Uygulamadaki fotoğraflardan (yıldızladıklarım / maç fotoğrafları).
  Future<void> _pickFromApp() async {
    final url = await showAppPhotoPicker(
      context,
      seasonId: widget.seasonId,
      leagueId: widget.leagueId,
    );
    if (url != null && mounted) await _useChoice(url);
  }

  bool _scorers = true;
  bool _minutes = true;

  /// Turnuvanın afiş arka planı; yoksa afiş kendi zeminini (varsayılan
  /// stadyum fotoğrafı) çizer. Fotoğraf / Sade seçimi kaldırıldı
  /// (2026-11-17): afişler her zaman fotoğraflı.
  ImageProvider? _background;

  /// Bu paylaşım için telefondan seçilen zemin (kaydedilmez).
  ImageProvider? _bgPicked;

  bool get _bgOn =>
      widget.kind != null && (widget.backgroundActive?.call() ?? true);

  Future<void> _pickBackground() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 90,
      );
      if (f == null || !mounted) return;
      final image = MemoryImage(await f.readAsBytes());
      if (!mounted) return;
      await precacheImage(image, context);
      if (mounted) setState(() => _bgPicked = image);
    } catch (e) {
      _say('Fotoğraf açılamadı: $e', error: true);
    }
  }

  /// "ARKA PLAN" satırı: telefondan seç / turnuva görseline dön.
  Widget _backgroundRow() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: PosterControlRow(
      label: 'Arka Plan',
      child: Row(
        children: [
          Expanded(
            child: _photoSourceButton(
              icon: Icons.photo_library_outlined,
              label: _bgPicked == null ? 'TELEFONDAN SEÇ' : 'DEĞİŞTİR',
              onPressed: _busy ? null : _pickBackground,
            ),
          ),
          if (_bgPicked != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _photoSourceButton(
                icon: Icons.undo_rounded,
                label: 'TURNUVA GÖRSELİ',
                onPressed: _busy
                    ? null
                    : () => setState(() => _bgPicked = null),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Future<void> _prepare() async {
    final (_, bgUrl, _) = await (
      GoogleFonts.pendingFonts(),
      widget.kind == null
          ? Future<String?>.value()
          : PosterBackgrounds.resolve(
              kind: widget.kind!,
              leagueId: widget.leagueId,
              seasonId: widget.seasonId,
            ),
      _loadPrefs(),
    ).wait;
    if (!mounted) return;
    var ok = true;
    final bg = bgUrl == null ? null : NetworkImage(bgUrl);
    await Future.wait([
      // Afiş zemini PNG'ye çizilmeden önce hazır olsun.
      precacheImage(kDefaultPosterPhoto, context),
      if (bg != null) precacheImage(bg, context, onError: (_, _) => ok = false),
      for (final u in widget.imageUrls.where((u) => u.trim().isNotEmpty))
        precacheImage(NetworkImage(u), context, onError: (_, _) {}),
      if (_profile != null)
        precacheImage(_profile, context, onError: (_, _) {}),
    ]);
    // Görsel inmezse varsayılan zemin kullanılır. Kayıtlı boyut (gönderi /
    // hikâye) da burada okunduğu için bütün ekran yeniden çizilir; yoksa
    // düğmeler eski boyutu, afiş yeni boyutu gösteriyordu.
    if (!mounted) return;
    setState(() {
      if (bg != null && ok) _background = bg;
    });
  }

  /// Son seçilen boyut / zemin / gol atanlar (cihazda).
  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      final f = PosterFormat.values
          .where((e) => e.name == p.getString(_kPrefFormat))
          .firstOrNull;
      _scorers = p.getBool(_kPrefScorers) ?? true;
      _minutes = p.getBool(_kPrefMinutes) ?? true;
      if (widget.rememberFormat && f != null && widget.formats.contains(f)) {
        _format = f;
      }
    } catch (_) {
      // Tercih okunamazsa varsayılanlar kullanılır.
    }
  }

  Future<void> _savePrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (widget.formats.length > 1) {
        await p.setString(_kPrefFormat, _format.name);
      }
      if (widget.scorersOption) {
        await p.setBool(_kPrefScorers, _scorers);
        await p.setBool(_kPrefMinutes, _minutes);
      }
    } catch (_) {}
  }

  void _set(VoidCallback change) {
    setState(change);
    _savePrefs();
  }

  /// Afişi seçili boyutta PNG'ye çevirir (önizleme küçültülmüş olabilir;
  /// RepaintBoundary afişin kendi boyutunda çizer, 3x ile 1080 genişlik).
  Future<Uint8List> _png() async {
    final boundary =
        _boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _kPixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw Exception('Afiş oluşturulamadı.');
    return data.buffer.asUint8List();
  }

  String get _name =>
      '${widget.fileNameOf?.call() ?? widget.fileName}'
      '${_format == PosterFormat.post ? '_gonderi' : ''}';

  Future<void> _share() async {
    setState(() {
      _sharing = true;
      _notice = null;
    });
    try {
      ShareLog.about('poster', ref: _name);
      final bytes = await _png();
      await ShareLog.sheet(
        ShareParams(
          files: [
            XFile.fromData(bytes, mimeType: 'image/png', name: '$_name.png'),
          ],
          fileNameOverrides: ['$_name.png'],
          text: widget.shareText,
        ),
      );
    } catch (e) {
      _say('Paylaşılamadı: $e', error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// Afişi Instagram'da açar: Hikâye boyutunda hikâye düzenleyicisi
  /// (müzik, çıkartma), Gönderi boyutunda gönderi ekranı (açıklama).
  Future<void> _shareInstagram() async {
    setState(() {
      _instagramBusy = true;
      _notice = null;
    });
    try {
      ShareLog.about('poster', ref: _name);
      final bytes = await _png();
      if (_format == PosterFormat.post && widget.instagramPost != null) {
        if (mounted) await widget.instagramPost!(context, bytes);
        return;
      }
      ShareLog.about('poster', ref: _name);
      final ok = await InstagramShare.share(
        bytes,
        story: _format == PosterFormat.story,
      );
      if (!ok) _say('Instagram açılamadı.', error: true);
    } catch (e) {
      _say('Instagram\'a aktarılamadı: $e', error: true);
    } finally {
      if (mounted) setState(() => _instagramBusy = false);
    }
  }

  /// Telefonda galeriye kaydeder; web'de PNG dosyası olarak indirir.
  /// Instagram vb. uygulamaların içindeki tarayıcı indirmeyi sessizce
  /// engellediği için orada indirme denenmez, ne yapılacağı yazılır.
  Future<void> _download() async {
    final inApp = kIsWeb ? inAppBrowserName() : null;
    if (inApp != null) {
      _say(
        '$inApp içindeki tarayıcı dosya indirmeye izin vermiyor. Sağ üstteki '
        '⋮ menüsünden "Tarayıcıda aç" deyip orada indirin.',
        error: true,
      );
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      ShareLog.about('poster', ref: _name);
      final bytes = await _png();
      if (kIsWeb) {
        await XFile.fromData(
          bytes,
          mimeType: 'image/png',
          name: '$_name.png',
        ).saveTo('$_name.png');
        _say('İndirme başlatıldı: $_name.png (İndirilenler klasörü).');
        _flashSaved();
      } else {
        if (!await Gal.hasAccess(toAlbum: false)) {
          await Gal.requestAccess(toAlbum: false);
        }
        await Gal.putImageBytes(bytes, name: _name);
        _say('Afiş galeriye kaydedildi.', gallery: true);
        _flashSaved();
      }
    } on GalException catch (e) {
      _say(
        e.type == GalExceptionType.accessDenied
            ? 'Galeriye kaydetmek için fotoğraf izni gerekli.'
            : 'Kaydedilemedi: ${e.type.message}',
        error: true,
      );
    } catch (e) {
      _say('Kaydedilemedi: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Pencerenin alt düğmeleri (İndir, Paylaş, Instagram): renkli
  /// dikdörtgen, simge ve yazı içinde; satırı eşit paylaşırlar.
  Widget _actionButton({
    required String label,
    required Widget glyph,
    required bool busy,
    required VoidCallback onTap,
    required Gradient gradient,
  }) {
    return Opacity(
      opacity: _busy && !busy ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          height: 48,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    glyph,
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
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

  Widget _segment<T>({
    required List<T> values,
    required T selected,
    required String Function(T) title,
    String Function(T)? subtitle,
    required ValueChanged<T> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < values.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: values[i] == selected
                      ? kAdminAccent.withValues(alpha: 0.16)
                      : Colors.white.withValues(alpha: 0.04),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: values[i] == selected
                          ? kAdminAccent
                          : Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _busy ? null : () => onChanged(values[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          Text(
                            title(values[i]),
                            style: TextStyle(
                              color: values[i] == selected
                                  ? Colors.white
                                  : Colors.white70,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle(values[i]),
                              style: const TextStyle(
                                color: kAdminMuted,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  bool get _busy => _sharing || _saving || _instagramBusy;

  @override
  Widget build(BuildContext context) {
    final size = _format.size;
    final safe = MediaQuery.paddingOf(context);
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
              // Başlık yok; sağ üstteki kapat düğmesine yer. Tasarım
              // seçiminden gelindiyse geri oku ve tasarımın adı.
              if (widget.backTitle == null)
                const SizedBox(height: 32)
              else
                SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        onPressed: _busy
                            ? null
                            : () => Navigator.pop(context, true),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      Text(
                        '${widget.backTitle!} Afişi',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.formats.length > 1) ...[
                PosterControlRow(
                  label: 'Boyut',
                  child: _segment<PosterFormat>(
                    values: widget.formats,
                    selected: _format,
                    title: (f) => f.label,
                    onChanged: (f) => _set(() => _format = f),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (widget.controls != null) ...[
                widget.controls!,
                const SizedBox(height: 4),
              ],
              if (widget.kind != null)
                ListenableBuilder(
                  listenable:
                      widget.backgroundWatch ?? const AlwaysStoppedAnimation(0),
                  builder: (_, _) =>
                      _bgOn ? _backgroundRow() : const SizedBox.shrink(),
                ),
              if (widget.scorersOption)
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                  dense: false,
                  value: _scorers,
                  activeTrackColor: kAdminAccent,
                  onChanged: _busy ? null : (v) => _set(() => _scorers = v),
                  title: const Text(
                    'Gol atanlar gösterilsin',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
              // Dakikalar ya da her gol için top simgesi (dakikasız turnuva).
              if (widget.scorersOption && _scorers)
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                  dense: false,
                  value: _minutes,
                  activeTrackColor: kAdminAccent,
                  onChanged: _busy ? null : (v) => _set(() => _minutes = v),
                  title: const Text(
                    'Gol dakikaları gösterilsin',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  subtitle: Text(
                    _minutes
                        ? 'Kapalıysa her gol için top simgesi'
                        : 'Her gol için top simgesi gösteriliyor',
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
              if (_photoOn && widget.photoChoices.length > 1) ...[
                SizedBox(
                  height: 56,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.photoChoices.length,
                    itemBuilder: (_, i) {
                      final url = widget.photoChoices[i];
                      final on =
                          url == _choice ||
                          (_choice.isEmpty &&
                              _picked == null &&
                              url == (widget.photoUrl ?? '').trim());
                      // Açılamayan (dosyası silinmiş) fotoğraf boş kutu
                      // bırakmaz, şeritten çıkar.
                      return HideIfBroken(
                        key: ValueKey(url),
                        url: url,
                        builder: (image) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: _busy ? null : () => _useChoice(url),
                            child: Container(
                              width: 50,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: on ? kAdminAccent : Colors.white24,
                                  width: on ? 2.5 : 1,
                                ),
                              ),
                              child: image,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_photoOn) ...[
                Row(
                  children: [
                    if (_hasChoices) ...[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _openChoices,
                          icon: const Icon(Icons.grid_view_rounded, size: 18),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${widget.choicesTitle} (${widget.photoChoices.length})',
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: kAdminAccent,
                            foregroundColor: kAdminOnAccent,
                            minimumSize: const Size.fromHeight(40),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: _photoSourceButton(
                        icon: Icons.photo_library_outlined,
                        label: 'TELEFONDAN',
                        onPressed: _busy ? null : _pickPhoto,
                      ),
                    ),
                    // Maç fotoğrafları listesi varken "Uygulamadan" aynı
                    // fotoğrafları açar; tekrar etmesin.
                    if (!_hasChoices) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: _photoSourceButton(
                          icon: Icons.collections_rounded,
                          label: 'UYGULAMADAN',
                          onPressed: _busy ? null : _pickFromApp,
                        ),
                      ),
                    ],
                  ],
                ),
                // Hazır fotoğraf listesi yoksa seçilen fotoğraftan profil
                // fotoğrafına (ya da fotoğrafsıza) dönüş.
                if (_picked != null && !_hasChoices)
                  Center(
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _choice = '';
                              _picked = null;
                              _frame = const PhotoFrame();
                            }),
                      style: TextButton.styleFrom(
                        foregroundColor: kAdminAccent,
                      ),
                      child: Text(
                        _profile == null
                            ? 'FOTOĞRAFI KALDIR'
                            : 'PROFİL FOTOĞRAFINA DÖN',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                if (_photo != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Fotoğrafı sürükleyerek kaydır, iki parmakla yakınlaştır.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              // Önizleme kalan alana sığar: düğmeler kaydırmadan görünür.
              Expanded(
                child: FutureBuilder<void>(
                  future: _ready,
                  builder: (context, snap) {
                    final done = snap.connectionState == ConnectionState.done;
                    return Center(
                      child: AspectRatio(
                        aspectRatio: size.width / size.height,
                        child: !done
                            ? Center(
                                child: CircularProgressIndicator(
                                  color: kAdminAccent,
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, box) => RawGestureDetector(
                                  gestures: {
                                    if (_photoOn && _photo != null)
                                      _EagerScale:
                                          GestureRecognizerFactoryWithHandlers<
                                            _EagerScale
                                          >(_EagerScale.new, (g) {
                                            g.onStart = (_) {
                                              _zoomStart = _frame.zoom;
                                              _tapAt = DateTime.now();
                                              _tapMove = 0;
                                              _tapMulti = false;
                                            };
                                            g.onUpdate = (d) {
                                              _tapMove +=
                                                  d.focalPointDelta.distance;
                                              if (d.pointerCount > 1) {
                                                _tapMulti = true;
                                              }
                                              _moveFrame(d, box.maxWidth);
                                            };
                                            // Kısa, kıpırtısız dokunuş:
                                            // büyük önizleme.
                                            g.onEnd = (_) {
                                              final t = _tapAt;
                                              if (t != null &&
                                                  !_tapMulti &&
                                                  _tapMove < 8 &&
                                                  DateTime.now()
                                                          .difference(t)
                                                          .inMilliseconds <
                                                      350) {
                                                _openLarge(size);
                                              }
                                            };
                                          })
                                    else
                                      TapGestureRecognizer:
                                          GestureRecognizerFactoryWithHandlers<
                                            TapGestureRecognizer
                                          >(TapGestureRecognizer.new, (g) {
                                            g.onTap = () => _openLarge(size);
                                          }),
                                  },
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: FittedBox(
                                      child: RepaintBoundary(
                                        key: _boundaryKey,
                                        child: _posterAt(size),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    );
                  },
                ),
              ),
              if (_notice != null) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(
                      _notice!.error
                          ? Icons.info_outline_rounded
                          : Icons.check_circle_rounded,
                      size: 18,
                      color: _notice!.error
                          ? const Color(0xFFFBBF24)
                          : kAdminAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _notice!.text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (_notice!.gallery)
                      TextButton(
                        onPressed: () => Gal.open(),
                        child: Text(
                          'GALERİDE AÇ',
                          style: TextStyle(
                            color: kAdminAccent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              FutureBuilder<bool>(
                future: _instagram,
                builder: (context, snap) {
                  final instagram = snap.data == true;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _actionButton(
                              label: _saved ? 'Kaydedildi' : 'İndir',
                              glyph: Icon(
                                _saved
                                    ? Icons.check_rounded
                                    : Icons.download_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              busy: _saving,
                              onTap: _download,
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _actionButton(
                              label: 'Paylaş',
                              glyph: const Icon(
                                Icons.share_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                              busy: _sharing,
                              onTap: _share,
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF5BE374), Color(0xFF1FB94A)],
                              ),
                            ),
                          ),
                          if (instagram) const SizedBox(width: 8),
                          if (instagram)
                            Expanded(
                              child: _actionButton(
                                label: 'Instagram',
                                glyph: const BrandIcon(
                                  BrandIcons.instagram,
                                  color: Colors.white,
                                  size: 19,
                                ),
                                busy: _instagramBusy,
                                onTap: _shareInstagram,
                                gradient: const RadialGradient(
                                  center: Alignment(-0.6, 1.2),
                                  radius: 1.5,
                                  colors: [
                                    Color(0xFFFEDA75),
                                    Color(0xFFFA7E1E),
                                    Color(0xFFD62976),
                                    Color(0xFF962FBF),
                                    Color(0xFF4F5BD5),
                                  ],
                                  stops: [0, 0.25, 0.5, 0.75, 1],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Afiş penceresinde etiketli seçim satırı: solda küçük büyük harfli
/// etiket (Boyut, Tasarım, Sponsorlar), sağda seçenekler.
class PosterControlRow extends StatelessWidget {
  const PosterControlRow({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label.trUpper,
            maxLines: 1,
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// Afiş penceresinde "Tasarım" satırı: kısa adlı sekmeler (ör. Lider /
/// Şerit, Fotoğraflı / Fotoğrafsız). Seçim [value]'da tutulur; [prefKey]
/// verilirse bu cihazda son seçilen sekme saklanır (okumak için [saved]).
class PosterDesignTabs<T> extends StatelessWidget {
  const PosterDesignTabs({
    super.key,
    required this.value,
    required this.values,
    required this.label,
    this.prefKey,
    this.prefName,
    this.rowLabel = 'Tasarım',
  });

  final ValueNotifier<T> value;
  final List<T> values;
  final String Function(T) label;
  final String? prefKey;

  /// Satırın solundaki ad.
  final String rowLabel;

  /// Cihazda saklanan ad (varsayılan [label]).
  final String Function(T)? prefName;

  /// [key]'de saklanan sekme; yoksa ya da okunamazsa [fallback].
  static Future<S> saved<S>(
    String key,
    List<S> values,
    String Function(S) name,
    S fallback,
  ) async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(key);
      return values.where((e) => name(e) == v).firstOrNull ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  void _select(T v) {
    value.value = v;
    final key = prefKey;
    if (key == null) return;
    final n = (prefName ?? label)(v);
    SharedPreferences.getInstance()
        .then((p) => p.setString(key, n))
        .catchError((_) => true);
  }

  Widget _tab(T v, bool selected) => Material(
    color: Colors.transparent,
    child: Ink(
      decoration: BoxDecoration(
        color: selected
            ? kAdminAccent.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _select(v),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          child: Text(
            label(v),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white70,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Tek tasarım (turnuvanın afiş ailesi): sekmeler gösterilmez.
    if (values.length < 2) return const SizedBox.shrink();
    return ValueListenableBuilder<T>(
      valueListenable: value,
      builder: (context, current, _) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PosterControlRow(
          label: rowLabel,
          child: Row(
            children: [
              for (var i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _tab(values[i], values[i] == current)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tüm afişlerin altındaki imza: uygulama logosu ve yanında "LİG MASASI".
class PosterAppMark extends StatelessWidget {
  const PosterAppMark({super.key, this.color = Colors.white70});

  /// Yazı rengi (açık zeminli afişte koyu).
  final Color color;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AppLogo(size: st.pick(26, 20)),
        const SizedBox(width: 7),
        Text(
          'LİG MASASI',
          style: GoogleFonts.barlowCondensed(
            fontSize: st.pick(14, 12),
            color: color,
            fontWeight: FontWeight.w800,
            fontStyle: FontStyle.italic,
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }
}

/// Afişlerde logo: ağ resmi (web'de HTML resim bileşeni PNG'ye çizilemez);
/// yoksa / yüklenemezse baş harfli rozet.
class PosterLogo extends StatelessWidget {
  const PosterLogo({
    super.key,
    required this.url,
    required this.name,
    required this.size,
    this.badgeColor = const Color(0xFFF5C400),
    this.badgeTextColor = const Color(0xFF111827),
    this.shadow = false,
  });

  final String url;
  final String name;
  final double size;
  final Color badgeColor;
  final Color badgeTextColor;

  /// Koyu zeminde öne çıksın diye logonun şeklini izleyen gölge.
  final bool shadow;

  String get _initials {
    final w = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    return w
        .take(2)
        .map((e) => e.characters.first)
        .join()
        .replaceAll('i', 'İ')
        .replaceAll('ı', 'I')
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle),
      child: Text(
        _initials,
        style: TextStyle(
          color: badgeTextColor,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.36,
        ),
      ),
    );
    if (url.trim().isEmpty) return badge;
    Widget image({Color? color}) => Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      color: color,
      colorBlendMode: color == null ? null : BlendMode.srcIn,
      errorBuilder: (_, _, _) => color == null ? badge : const SizedBox(),
    );
    if (!shadow) return image();
    // Logonun kendi şeklinde koyu, bulanık gölge (çerçeve/daire yok).
    return Stack(
      alignment: Alignment.center,
      children: [
        Transform.translate(
          offset: Offset(0, size * 0.035),
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: size * 0.05,
              sigmaY: size * 0.05,
            ),
            child: image(color: Colors.black.withValues(alpha: 0.6)),
          ),
        ),
        image(),
      ],
    );
  }
}

/// Afiş alt başlığı ve yaş kategorisi: "2026 Sezonu +47 Yaş Kategorisi ·
/// 2. Hafta" → ("2026 Sezonu · 2. Hafta", "+47 Yaş Kategorisi"). Kategorisiz
/// alt başlık aynen döner (ikinci değer boş).
(String, String) posterSubtitleParts(String subtitle) {
  var cat = '';
  final out = <String>[];
  for (final p in subtitle.split(' · ')) {
    final m = RegExp(
      r'^(\d{4} Sezonu)\s+((?:\+|U\d).+)$',
      caseSensitive: false,
    ).firstMatch(p.trim());
    if (m != null && cat.isEmpty) {
      out.add(m.group(1)!);
      cat = m.group(2)!.trim();
    } else {
      out.add(p);
    }
  }
  return (out.join(' · '), cat);
}

/// Afiş alt başlığı: kategori varsa ikinci satırda (uzun ad taşmasın).
class PosterSubtitleLines extends StatelessWidget {
  const PosterSubtitleLines({
    super.key,
    required this.subtitle,
    required this.line,
    this.align = CrossAxisAlignment.center,
    this.gap = 2,
  });

  final String subtitle;
  final Widget Function(String text) line;
  final CrossAxisAlignment align;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final (main, cat) = posterSubtitleParts(subtitle);
    if (cat.isEmpty) return line(subtitle);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        line(main),
        SizedBox(height: gap),
        line(cat),
      ],
    );
  }
}

/// Kadrajlı fotoğraf. zoom 1'de alanı kaplar (cover), büyütünce taşan kısım
/// kayar; 1'in altında fotoğrafın kendisi küçülür (kırpılmış hali değil),
/// en küçükte tamamı görünür ve kalan yeri aynı fotoğrafın bulanık hali
/// doldurur. Konum [PhotoFrame.align] ile (taşan ya da boş kalan eksende).
class PosterZoomedPhoto extends StatefulWidget {
  const PosterZoomedPhoto({
    super.key,
    required this.image,
    required this.frame,
    this.size,
  });

  final ImageProvider image;
  final PhotoFrame frame;

  /// Alan ölçüsü (verilmezse yerleştiği alan).
  final Size? size;

  @override
  State<PosterZoomedPhoto> createState() => _PosterZoomedPhotoState();
}

class _PosterZoomedPhotoState extends State<PosterZoomedPhoto> {
  ImageStream? _stream;
  ImageStreamListener? _listener;

  /// Fotoğrafın en / boy oranı (çözülene dek bilinmiyor).
  double? _aspect;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(PosterZoomedPhoto old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) {
      _aspect = null;
      _resolve();
    }
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    if (_listener != null) _stream?.removeListener(_listener!);
    _listener = ImageStreamListener((info, _) {
      final a = info.image.width / info.image.height;
      if (mounted && a != _aspect) setState(() => _aspect = a);
    }, onError: (_, _) {});
    _stream = stream..addListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    super.dispose();
  }

  Widget _cover() => Image(
    image: widget.image,
    fit: BoxFit.cover,
    alignment: widget.frame.align,
    filterQuality: FilterQuality.high,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  @override
  Widget build(BuildContext context) {
    final f = widget.frame;
    return LayoutBuilder(
      builder: (context, box) {
        final s = widget.size ?? box.biggest;
        final a = _aspect;
        if (a == null || !s.width.isFinite || !s.height.isFinite) {
          return SizedBox.fromSize(size: s, child: _cover());
        }
        // Kaplayan ölçü × zoom; kırpılmadan çizilir, alan dışı kesilir.
        final cover = s.width / s.height > a
            ? Size(s.width, s.width / a)
            : Size(s.height * a, s.height);
        final d = cover * f.zoom;
        final left = (s.width - d.width) * (f.align.x + 1) / 2;
        final top = (s.height - d.height) * (f.align.y + 1) / 2;
        final gaps = d.width < s.width - 0.5 || d.height < s.height - 0.5;
        return SizedBox.fromSize(
          size: s,
          child: ClipRect(
            child: Stack(
              children: [
                if (gaps) ...[
                  Positioned.fill(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: _cover(),
                    ),
                  ),
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0x73000000)),
                  ),
                ],
                Positioned(
                  left: left,
                  top: top,
                  width: d.width,
                  height: d.height,
                  child: Image(
                    image: widget.image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
