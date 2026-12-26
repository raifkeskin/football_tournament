import 'record_guard.dart';

import 'dart:async';

import '../utils/orientation_lock.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../services/app_session.dart';
import '../services/app_settings.dart';
import '../services/store_review.dart';
import '../services/watch_log.dart';
import 'app_name_band.dart';
import 'team_crest.dart';
import 'video_fit.dart';
import 'mp4_clip_page.dart';
import '../../features/auth/signup_gate.dart';
import '../../features/billing/premium_gate.dart';
import '../../features/identity/my_identity.dart';

const youtubePlayerOrigin = 'https://ligmasasi.com';

/// Oynatıcı tam ekrana geçince ekran yataya döner (sistem çubukları gizli),
/// çıkınca telefonun kendi yönüne bırakılır. Web'de bunu index.html'deki
/// `fullscreenchange` dinleyicisi yapar.
void landscapeOnFullscreen(
  YoutubePlayerController controller, {
  ValueChanged<bool>? onChanged,
}) {
  if (kIsWeb) return;
  controller.setFullScreenListener((full) {
    onChanged?.call(full);
    if (full) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      // Yönler yalnız serbest bırakılırsa iOS (ve yatay tutulan Android)
      // ekranı yatayda bırakır: bar ve Kapat düğmesi gelmez, tam ekrandan
      // çıkılmamış görünür. Çıkışta dikeye döndürülür; sayfa kapanınca
      // resetPlayerOrientation serbest bırakır.
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  });
}

/// Tam ekrandan çıkışta ya da oynatıcı kapanınca yönlendirmeyi geri verir.
void resetPlayerOrientation() {
  if (kIsWeb) return;
  OrientationLock.backToPortrait();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
}

/// YouTube linkinden 11 karakterlik video kimliği (watch, youtu.be, embed,
/// shorts, live); YouTube'a ait değilse null.
String? youtubeVideoId(String url) {
  final u = url.trim();
  if (RegExp(r'^[_\-a-zA-Z0-9]{11}$').hasMatch(u)) return u;
  final normalized = u.contains('://') ? u : 'https://$u';
  final uri = Uri.tryParse(normalized);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  String? id;
  if (host.endsWith('youtu.be')) {
    id = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
  } else if (host.contains('youtube.com') ||
      host.contains('youtube-nocookie.com')) {
    id = uri.queryParameters['v'];
    final seg = uri.pathSegments;
    if (id == null &&
        seg.length >= 2 &&
        const {'embed', 'shorts', 'live', 'v'}.contains(seg.first)) {
      id = seg[1];
    }
  }
  if (id == null || !RegExp(r'^[_\-a-zA-Z0-9]{11}$').hasMatch(id)) {
    return null;
  }
  return id;
}

/// Video uygulama içinde (gömülü) oynatılabilir mi: YouTube oEmbed 200 →
/// evet, 401/403 → kanal izin vermiyor. Sonuç 10 dakika hatırlanır; ağ
/// hatasında / web'de tarayıcı engellerse null (bilinmiyor).
final Map<String, (bool?, DateTime)> _embedOk = {};
final Map<String, Future<bool?>> _embedAsk = {};

Future<bool?> _youtubeEmbeddable(String videoId) {
  final c = _embedOk[videoId];
  if (c != null &&
      c.$1 != null &&
      DateTime.now().difference(c.$2) < const Duration(minutes: 10)) {
    return Future.value(c.$1);
  }
  return _embedAsk[videoId] ??= () async {
    bool? ok;
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://www.youtube.com/oembed?format=json&url='
              '${Uri.encodeComponent('https://www.youtube.com/watch?v=$videoId')}',
            ),
          )
          .timeout(const Duration(seconds: 6));
      ok = switch (res.statusCode) {
        200 => true,
        401 || 403 => false,
        _ => null,
      };
    } catch (_) {}
    _embedOk[videoId] = (ok, DateTime.now());
    _embedAsk.remove(videoId);
    return ok;
  }();
}

/// Maç detayı açılınca arka planda sorulur; düğmeye basıldığında sonuç hazır.
void prefetchYoutubeEmbeddable(String url) {
  final id = youtubeVideoId(url);
  if (id != null) unawaited(_youtubeEmbeddable(id));
}

/// Kanal gömmeye izin vermiyorsa true (doğrudan YouTube'a gidilir). Sonuç
/// hazır değilse en çok 2 sn beklenir; bilinmiyorsa uygulama içinde denenir.
Future<bool> youtubeOpensExternally(String url) async {
  final id = youtubeVideoId(url);
  if (id == null) return false;
  try {
    final ok = await _youtubeEmbeddable(
      id,
    ).timeout(const Duration(seconds: 2), onTimeout: () => null);
    return ok == false;
  } catch (_) {
    return false;
  }
}

/// Linki YouTube uygulamasında (yoksa tarayıcıda) açar. Kanal canlı
/// yayının uygulama içinde gösterilmesine izin vermediğinde (oynatıcı hata
/// bildirmiyor) kullanıcı buradan izler.
Future<void> openYoutubeExternally(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  final ok =
      uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('YouTube açılamadı.')));
  }
}

/// Yayını uygulamanın içinde, tam ekran oynatır (kullanıcı YouTube'a
/// gitmeden izler). Link YouTube'a ait değilse dışarıda açılır.
/// [fullscreen]: telefonda doğrudan yatay tam ekranda başlar.
Future<void> openYoutubeInApp(
  BuildContext context,
  String url, {
  bool fullscreen = false,
}) async {
  final id = youtubeVideoId(url);
  if (id == null) {
    final uri = Uri.tryParse(url.trim());
    final ok =
        uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Yayın linki açılamadı.')));
    }
    return;
  }
  // Kanal uygulama içinde oynatmaya izin vermiyor: doğrudan YouTube.
  if (await youtubeOpensExternally(url)) {
    if (context.mounted) await openYoutubeExternally(context, url);
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'YoutubePlayerPage'),
      fullscreenDialog: true,
      builder: (_) =>
          _YoutubePlayerPage(videoId: id, url: url, fullscreen: fullscreen),
    ),
  );
}

class _YoutubePlayerPage extends StatefulWidget {
  const _YoutubePlayerPage({
    required this.videoId,
    required this.url,
    this.fullscreen = false,
  });

  final String videoId;
  final String url;
  final bool fullscreen;

  @override
  State<_YoutubePlayerPage> createState() => _YoutubePlayerPageState();
}

class _YoutubePlayerPageState extends State<_YoutubePlayerPage> {
  late final _controller = YoutubePlayerController.fromVideoId(
    videoId: widget.videoId,
    autoPlay: true,
    params: const YoutubePlayerParams(
      // Android'de YouTube'un kendi tam ekranı WebView'da boş ekran
      // bırakıyor; telefonda tam ekran YoutubePlayerFrame düğmesiyle.
      showFullscreenButton: kIsWeb,
      strictRelatedVideos: true,
      origin: youtubePlayerOrigin,
    ),
  );

  @override
  void initState() {
    super.initState();
    // Çerçevenin tam ekran dinleyicisi kurulduktan sonra.
    if (widget.fullscreen && !kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.enterFullScreen();
      });
    }
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  // YouTube'a geçiş videonun içindeki YouTube logosundan.
  @override
  Widget build(BuildContext context) {
    return YoutubePlayerFrame(
      controller: _controller,
      title: 'Maç Yayını',
      youtubeUrl: widget.url,
    );
  }
}

/// YouTube yayınının yalnızca [startSec]–[endSec] aralığını tam ekran
/// oynatır (YZ gol kesitleri). Video kesilmez; oynatıcı aralıkta başlar ve
/// durur.
Future<void> openYoutubeClip(
  BuildContext context, {
  required String videoId,
  required int startSec,
  required int endSec,
  String title = 'Gol',
  String? clipUrl,
  String? storyUrl,
  String premiumFeature = PremiumFeature.goalVideos,
}) async {
  // Misafir gol videosunu izleyemez: ortak kayıt penceresi.
  if (await signupGate(context, kind: GateKind.video) || !context.mounted) {
    return;
  }
  // Premium kilidi (gol videoları / önemli anlar); kapalıyken etkisi yok.
  if (await premiumGate(context, premiumFeature) || !context.mounted) {
    return;
  }
  // Kimliği doğrulanmamış futbolcu: NFC / ibraz yönlendirmesi.
  if (await identityMediaGate(
        context,
        clip: (videoId: videoId, startSec: startSec),
      ) ||
      !context.mounted) {
    return;
  }
  // Gol kesitinin MP4 hâli (Mac'te üretilir): YouTube yerine dosya oynar,
  // hikâye MP4'ü Instagram'da paylaşılabilir. Yeni özellik: önce yalnız
  // admin.
  if ((clipUrl ?? '').isNotEmpty) {
    var allowed = AppSettings.goalClipMp4Enabled.value;
    if (!allowed) {
      try {
        allowed = AppSession.of(context).value.isAdmin;
      } catch (_) {}
    }
    if (allowed) {
      await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'Mp4ClipPage'),
          fullscreenDialog: true,
          builder: (_) =>
              Mp4ClipPage(url: clipUrl!, title: title, storyUrl: storyUrl),
        ),
      );
      StoreReview.maybeAsk();
      return;
    }
  }
  // Yayıncının teslim ettiği kesit: video_id alanında kendi depomuzdaki MP4
  // adresi (http…) durur; YouTube yerine yerel oynatıcı.
  if (videoId.startsWith('http')) {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'Mp4ClipPage'),
        fullscreenDialog: true,
        builder: (_) => Mp4ClipPage(
          url: videoId,
          title: title,
          startSec: startSec,
          endSec: endSec,
        ),
      ),
    );
    return;
  }
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'YoutubeClipPage'),
      fullscreenDialog: true,
      builder: (_) => _YoutubeClipPage(
        videoId: videoId,
        startSec: startSec,
        endSec: endSec,
        title: title,
      ),
    ),
  );
}

/// Maç özetini (kendi kanalımızdaki tam video) uygulama içinde, YouTube
/// düğmeleri ve öneri şeridi olmadan kendi oynatma çubuğumuzla oynatır;
/// açılıştaki YouTube başlığı kapakla örtülür. Telefonda doğrudan yatay tam
/// ekranda başlar; üst barda kırmızı YouTube düğmesi YouTube'da açar.
Future<void> openYoutubeSummary(
  BuildContext context, {
  required String url,
  required double durationSec,
  String title = 'Maç Özeti',
  Future<void> Function()? onShare,
}) async {
  final id = youtubeVideoId(url);
  if (id == null || durationSec <= 1) return openYoutubeInApp(context, url);
  if (await youtubeOpensExternally(url)) {
    if (context.mounted) await openYoutubeExternally(context, url);
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'YoutubeSummaryPage'),
      fullscreenDialog: true,
      builder: (_) => _YoutubeClipPage(
        videoId: id,
        startSec: 0,
        endSec: durationSec.floor(),
        title: title,
        youtubeUrl: url,
        fullscreen: true,
        onShare: onShare == null ? null : (_) => onShare(),
      ),
    ),
  );
}

/// Art arda oynatılan maç özetlerinden biri.
class SummaryClip {
  const SummaryClip({
    required this.videoId,
    required this.durationSec,
    required this.home,
    required this.away,
    this.homeLogo = '',
    this.awayLogo = '',
    this.matchId = '',
  });

  final String videoId;
  final String matchId;
  final double durationSec;
  final String home;
  final String away;
  final String homeLogo;
  final String awayLogo;

  String get title => '$home – $away';
  String get url => 'https://youtu.be/$videoId';
}

/// Maç özetleri yatay tam ekranda art arda: biten özetten sonra sıradaki
/// kendiliğinden başlar; sağa/sola kaydırarak ya da üstteki düğmelerle
/// geçilir. [onPlay] her özet başladığında (izlendi işareti için).
Future<void> openYoutubeSummaries(
  BuildContext context, {
  required List<SummaryClip> clips,
  int initial = 0,
  void Function(int index)? onPlay,
  Future<void> Function(int index)? onShare,
}) async {
  if (clips.isEmpty) return;
  final first = clips[initial];
  if (await youtubeOpensExternally(first.url)) {
    onPlay?.call(initial);
    if (context.mounted) await openYoutubeExternally(context, first.url);
    return;
  }
  if (!context.mounted) return;
  onPlay?.call(initial);
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'YoutubeSummaryPage'),
      fullscreenDialog: true,
      builder: (_) => _YoutubeClipPage(
        videoId: first.videoId,
        startSec: 0,
        endSec: first.durationSec.floor(),
        title: first.title,
        youtubeUrl: first.url,
        fullscreen: true,
        playlist: clips,
        index: initial,
        onPlay: onPlay,
        onShare: onShare,
      ),
    ),
  );
}

class _YoutubeClipPage extends StatefulWidget {
  const _YoutubeClipPage({
    required this.videoId,
    required this.startSec,
    required this.endSec,
    required this.title,
    this.youtubeUrl,
    this.fullscreen = false,
    this.playlist,
    this.index = 0,
    this.onPlay,
    this.onShare,
  });

  /// Verilirse üst barda (tam ekranda Kapat'ın yanında) "Paylaş" düğmesi;
  /// listede o an oynayan özetin sırası verilir.
  final Future<void> Function(int index)? onShare;

  /// Art arda oynatılacak özetler ([index] ilk açılan).
  final List<SummaryClip>? playlist;
  final int index;
  final void Function(int index)? onPlay;

  final String videoId;
  final int startSec;
  final int endSec;
  final String title;

  /// Verilirse üst barda kırmızı YouTube düğmesi (maç özeti).
  final String? youtubeUrl;

  /// Telefonda doğrudan yatay tam ekranda başlar (maç özeti).
  final bool fullscreen;

  @override
  State<_YoutubeClipPage> createState() => _YoutubeClipPageState();
}

class _YoutubeClipPageState extends State<_YoutubeClipPage> {
  // Bitiş YouTube'a bırakılmaz (endSeconds yok): video sonunda YouTube öneri
  // şeridi gösterir ve gömülü oynatıcıda kapatılamaz. Bitiş saniyesinde
  // video duraklatılır, üstü "Tekrar İzle" katmanıyla örtülür.
  //
  // YouTube oynatma başlarken 2-3 sn başlığı ve ortada ‖ işaretini gösterir
  // (gömülü oynatıcıda kapatılamaz). Kesit [_lead] sn önceden başlar ve bu
  // süre siyah kapakla örtülür; kapak kalkınca kesitin başı ekrandadır.
  static const _lead = 3;
  static const _coverFor = Duration(milliseconds: 2700);

  late final int _from = math.max(0, widget.startSec - _lead);

  late final _controller = YoutubePlayerController.fromVideoId(
    videoId: widget.videoId,
    autoPlay: true,
    startSeconds: _from.toDouble(),
    params: const YoutubePlayerParams(
      // Android'de YouTube'un kendi tam ekranı WebView'da boş ekran
      // bırakıyor; telefonda tam ekran YoutubePlayerFrame düğmesiyle.
      showFullscreenButton: kIsWeb,
      // YouTube'un çizelgesi tüm yayını (2 saat) gösterip kesitin dışına
      // atlatıyor; yerine yalnız kesiti gösteren _ClipControls.
      showControls: false,
      strictRelatedVideos: true,
      origin: youtubePlayerOrigin,
    ),
  );

  StreamSubscription<YoutubeVideoState>? _position;
  StreamSubscription<YoutubePlayerValue>? _state;
  late int _i = widget.index;
  SummaryClip? get _clip {
    final l = widget.playlist;
    return l == null || _i >= l.length ? null : l[_i];
  }

  int get _endSec => _clip?.durationSec.floor() ?? widget.endSec;
  String get _title => _clip?.title ?? widget.title;
  String? get _url => _clip?.url ?? widget.youtubeUrl;
  bool get _hasNext => (widget.playlist?.length ?? 0) > _i + 1;

  /// Sıradakine geçerken eski videonun konumu/bitişi birkaç saniye daha
  /// gelebilir; o arada bitiş sayılmaz.
  bool _switching = false;
  Timer? _switchTimer;
  bool _ended = false;
  bool _covered = true;
  Timer? _uncover;

  /// Tekrar İzle'de başa sarma bitene kadar oynatıcı eski (bitiş) konumunu
  /// birkaç kez daha bildirir; o arada bitiş sayılmaz (yoksa katman geri
  /// gelir ve ikinci kez basmak gerekir — 2026-12-26 hata).
  bool _rewinding = false;
  Timer? _rewindTimer;

  /// İzlenme kaydı (admin İstatistikler); art arda özetlerde her özet ayrı.
  WatchSession? _watch;
  bool _playing = false;

  /// Maç özeti (tam ekran / art arda) mı, gol/an kesiti mi.
  bool get _isSummary => widget.fullscreen || widget.playlist != null;

  WatchSession _newWatch() {
    final id = _clip?.videoId ?? widget.videoId;
    return WatchSession(
      ref: WatchSession.youtubeRef(id, _isSummary ? 0 : widget.startSec),
      source: 'youtube',
      surface: _isSummary ? 'summary' : 'clip',
      startSec: widget.startSec,
      endSec: _endSec,
    );
  }

  @override
  void initState() {
    super.initState();
    _watch = _newWatch();
    _position = _controller.videoStateStream.listen((v) {
      if (!_switching) {
        _watch?.update(playing: _playing, position: v.position);
      }
      final ms = v.position.inMilliseconds;
      if (_rewinding && ms < _endSec * 1000 - 1000) _rewinding = false;
      if (!_ended && !_switching && !_rewinding && ms >= _endSec * 1000 - 150) {
        _finish();
      }
    });
    _state = _controller.stream.listen((v) {
      _playing = v.playerState == PlayerState.playing;
      _watch?.update(playing: _playing);
      if (!_ended &&
          !_switching &&
          !_rewinding &&
          v.playerState == PlayerState.ended) {
        _finish();
      }
      // Oynatma başlayınca YouTube'un açılış yazıları sönene kadar kapak.
      if (_covered &&
          _uncover == null &&
          v.playerState == PlayerState.playing) {
        _uncover = Timer(_coverFor, _removeCover);
      }
    });
    // Oynatma hiç başlamazsa (otomatik oynatma engeli) kapak takılı kalmasın.
    Timer(const Duration(seconds: 8), _removeCover);
    // Çerçevenin tam ekran dinleyicisi kurulduktan sonra.
    if (widget.fullscreen && !kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.enterFullScreen();
      });
    }
  }

  void _removeCover() {
    if (mounted && _covered) setState(() => _covered = false);
  }

  void _finish() {
    _watch?.complete();
    if (_hasNext) {
      _go(_i + 1);
      return;
    }
    _controller.pauseVideo();
    if (mounted) setState(() => _ended = true);
  }

  @override
  void dispose() {
    _watch?.close();
    _position?.cancel();
    _state?.cancel();
    _uncover?.cancel();
    _switchTimer?.cancel();
    _rewindTimer?.cancel();
    _controller.close();
    super.dispose();
  }

  /// Listede [i]. özete geçer (aynı oynatıcı; tam ekran bozulmaz).
  Future<void> _go(int i) async {
    final l = widget.playlist;
    if (l == null || i < 0 || i >= l.length || i == _i) return;
    _uncover?.cancel();
    _uncover = null;
    setState(() {
      _i = i;
      _ended = false;
      _covered = true;
    });
    widget.onPlay?.call(i);
    _watch?.close();
    _watch = _newWatch();
    _switching = true;
    _switchTimer?.cancel();
    _switchTimer = Timer(const Duration(seconds: 3), () => _switching = false);
    Timer(const Duration(seconds: 8), _removeCover);
    await _controller.loadVideoById(
      videoId: l[i].videoId,
      startSeconds: _from.toDouble(),
    );
  }

  // Tekrar izlemede YouTube başlığı yine çıkar: açılıştaki gibi [_from]'dan
  // başlar ve kapak oynatma başladıktan [_coverFor] sonra kalkar.
  Future<void> _replay() async {
    _uncover?.cancel();
    _uncover = null;
    _rewinding = true;
    _rewindTimer?.cancel();
    _rewindTimer = Timer(const Duration(seconds: 5), () => _rewinding = false);
    setState(() {
      _ended = false;
      _covered = true;
    });
    Timer(const Duration(seconds: 8), _removeCover);
    await _controller.seekTo(seconds: _from.toDouble(), allowSeekAhead: true);
    await _controller.playVideo();
  }

  @override
  Widget build(BuildContext context) {
    return RecordGuard(
      onCaptured: _controller.pauseVideo,
      child: _frame(context),
    );
  }

  Widget _frame(BuildContext context) {
    final clips = _ClipControls(
      key: ValueKey('clip_$_i'),
      controller: _controller,
      startSec: widget.startSec,
      endSec: _endSec,
      ended: _ended,
      onReplay: _replay,
    );
    final list = widget.playlist;
    return YoutubePlayerFrame(
      controller: _controller,
      title: _title,
      youtubeUrl: _url,
      onShare: widget.onShare == null ? null : () => widget.onShare!(_i),
      controls: list == null || list.length < 2
          ? clips
          : GestureDetector(
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -250) _go(_i + 1);
                if (v > 250) _go(_i - 1);
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  clips,
                  _PlaylistNav(clips: list, index: _i, onGo: _go),
                ],
              ),
            ),
      actions: [
        IconButton(
          tooltip: 'Tekrar izle',
          onPressed: _replay,
          icon: const Icon(Icons.replay_rounded),
        ),
      ],
      overlay: _ended
          ? ColoredBox(
              color: Colors.black,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      onPressed: _replay,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.replay_rounded),
                      label: const Text('Tekrar İzle'),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white60,
                      ),
                      child: const Text('Kapat'),
                    ),
                  ],
                ),
              ),
            )
          : _covered
          ? const ColoredBox(
              color: Colors.black,
              child: Center(
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white54,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

/// Art arda özetlerde üstte kaçıncı özette olunduğunu gösteren çizgiler,
/// sağ üstte "‹" ve "Sıradaki: … ›" düğmeleri.
class _PlaylistNav extends StatelessWidget {
  const _PlaylistNav({
    required this.clips,
    required this.index,
    required this.onGo,
  });

  final List<SummaryClip> clips;
  final int index;
  final ValueChanged<int> onGo;

  Widget _pill({required Widget child, required VoidCallback onTap}) =>
      Material(
        color: const Color(0xCC0F172A),
        shape: const StadiumBorder(side: BorderSide(color: Colors.white24)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: child,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final next = index + 1 < clips.length ? clips[index + 1] : null;
    return Stack(
      children: [
        Positioned(
          top: 5,
          left: 12,
          right: 12,
          child: IgnorePointer(
            child: Row(
              children: [
                for (var k = 0; k < clips.length; k++) ...[
                  if (k > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: k <= index ? Colors.white : Colors.white30,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Positioned(
          top: 14,
          right: 12,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (index > 0)
                _pill(
                  onTap: () => onGo(index - 1),
                  child: const Icon(
                    Icons.chevron_left_rounded,
                    color: Colors.white,
                  ),
                ),
              if (next != null) ...[
                const SizedBox(width: 8),
                _pill(
                  onTap: () => onGo(index + 1),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 2),
                      TeamCrest(
                        name: next.home,
                        logoUrl: next.homeLogo,
                        size: 22,
                      ),
                      const SizedBox(width: 3),
                      TeamCrest(
                        name: next.away,
                        logoUrl: next.awayLogo,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Sıradaki',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Oynatıcı sayfası iskeleti. Dikeyde üst bar + ortada 16:9 oynatıcı (altta
/// isteğe bağlı [footer]); tam ekran düğmesine basılınca ya da telefon yatay
/// tutulunca bar ve sistem çubukları gizlenir, oynatıcı ekranı doldurur.
/// Ağaç yapısı değişmez (yalnız bar gizlenir), geçişte video yeniden
/// yüklenmez. [overlay] oynatıcının üstüne çizilir (ör. kesit sonu).
class YoutubePlayerFrame extends StatefulWidget {
  const YoutubePlayerFrame({
    super.key,
    required this.controller,
    required this.title,
    this.actions = const [],
    this.overlay,
    this.footer,
    this.youtubeUrl,
    this.controls,
    this.onShare,
  });

  /// Verilirse "Paylaş" düğmesi (üst bar; tam ekranda Kapat'ın yanında).
  final VoidCallback? onShare;

  /// YouTube düğmeleri kapalıyken oynatıcının üstüne çizilen kendi
  /// düğmelerimiz (tam ekranda da görünür).
  final Widget? controls;

  /// Video uygulama içinde oynatılamıyorsa (kanal gömmeye izin vermiyor,
  /// video yok) ortada açıklama ve "YouTube'da izle" düğmesi çıkar.
  final String? youtubeUrl;

  final YoutubePlayerController controller;
  final String title;
  final List<Widget> actions;
  final Widget? overlay;
  final Widget? footer;

  @override
  State<YoutubePlayerFrame> createState() => _YoutubePlayerFrameState();
}

class _YoutubePlayerFrameState extends State<YoutubePlayerFrame> {
  bool _full = false;

  /// Yatay tam ekranda doldurma (VideoFit): oynatıcı katmanı ekranın tamamı
  /// olur, içindeki YouTube çerçevesi CSS ile büyütülür. Yalnız kendi
  /// düğmelerimizle oynayan videoda (özet, kesit); YouTube'un kendi düğme
  /// çubuğu doldurmada kesilirdi.
  double _zoom = 1;
  double? _sentZoom;
  bool _docReady = false;

  void _onFitChanged() {
    if (mounted) setState(() {});
  }

  /// Büyütmeyi oynatıcı sayfasına yazar (sayfa yüklendikten sonra).
  void _syncZoom() {
    if (kIsWeb || !_docReady || !mounted || _sentZoom == _zoom) return;
    _sentZoom = _zoom;
    final css = _zoom > 1.001
        ? 'html,body{overflow:hidden}.embed-container iframe{'
              'transform:scale(${_zoom.toStringAsFixed(4)});'
              'transform-origin:50% 50%}'
        : '';
    widget.controller.webViewController
        .runJavaScript(
          "(function(){var e=document.getElementById('lm-fit');"
          "if(!e){e=document.createElement('style');e.id='lm-fit';"
          "(document.head||document.documentElement).appendChild(e);}"
          "e.textContent='$css';})();",
        )
        .catchError((_) {});
  }

  /// Oynatıcı hatası (gömme izni yok, video bulunamadı).
  YoutubeError _error = YoutubeError.none;
  StreamSubscription<YoutubePlayerValue>? _errorSub;

  /// Oynatıcı her zaman hata bildirmiyor (yalnız kapak görseli kalıyor):
  /// açılırken YouTube'a videonun gömülebilir olup olmadığı sorulur.
  Future<void> _checkEmbeddable() async {
    final url = (widget.youtubeUrl ?? '').trim();
    if (url.isEmpty) return;
    try {
      final res = await http
          .get(
            Uri.https('www.youtube.com', '/oembed', {
              'url': url,
              'format': 'json',
            }),
          )
          .timeout(const Duration(seconds: 6));
      if (!mounted || _error != YoutubeError.none) return;
      if (res.statusCode == 401 || res.statusCode == 403) {
        setState(() => _error = YoutubeError.notEmbeddable);
      } else if (res.statusCode == 404) {
        setState(() => _error = YoutubeError.videoNotFound);
      }
    } catch (_) {
      // Sorulamazsa oynatıcının kendi hatası beklenir.
    }
  }

  Future<void> _openExternally() async {
    final uri = Uri.tryParse((widget.youtubeUrl ?? '').trim());
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('YouTube açılamadı.')));
    }
  }

  bool? _immersive;

  /// Tam ekranda uygulamanın ortak (turnuva) bandı gizlenir.
  Route<dynamic>? _route;
  bool? _bandHidden;

  void _syncBand(bool fill) {
    final route = ModalRoute.of(context);
    if (route == null || (_bandHidden == fill && _route == route)) return;
    _route = route;
    _bandHidden = fill;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      LeagueSwitchScope.setBandHidden(route, fill);
    });
  }

  @override
  void initState() {
    super.initState();
    _errorSub = widget.controller.stream.listen((v) {
      if (v.error != _error && mounted) setState(() => _error = v.error);
      // Oynatıcıdan ilk haber geldiğinde sayfa yüklenmiştir.
      if (!_docReady && v.playerState != PlayerState.unknown) {
        _docReady = true;
        _syncZoom();
      }
    });
    VideoFit.mode.addListener(_onFitChanged);
    VideoFit.ensureLoaded();
    _checkEmbeddable();
    landscapeOnFullscreen(
      widget.controller,
      onChanged: (full) {
        if (mounted) setState(() => _full = full);
      },
    );
  }

  @override
  void dispose() {
    _errorSub?.cancel();
    VideoFit.mode.removeListener(_onFitChanged);
    VideoFit.setFullBleed(this, false);
    resetPlayerOrientation();
    LeagueSwitchScope.setBandHidden(_route, false);
    super.dispose();
  }

  /// Telefon kendiliğinden yataya dönünce de sistem çubukları gizlenir.
  void _syncImmersive(bool fill) {
    if (kIsWeb || _immersive == fill) return;
    _immersive = fill;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setEnabledSystemUIMode(
        fill ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final fill = _full || landscape;
    _syncImmersive(fill);
    _syncBand(fill);
    if (!kIsWeb) VideoFit.setFullBleed(this, fill);
    // Tam ekrandayken geri tuşu önce tam ekrandan çıkarır.
    return PopScope(
      canPop: !_full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _full) widget.controller.exitFullScreen();
      },
      child: _scaffold(context, fill),
    );
  }

  /// Video gömülerek oynatılamıyor: açıklama ve YouTube'a geçiş.
  Widget _errorCover() {
    final embed = const {
      YoutubeError.notEmbeddable,
      YoutubeError.sameAsNotEmbeddable,
    }.contains(_error);
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.82),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                embed
                    ? 'Yayının sahibi bu videonun uygulama içinde '
                          'oynatılmasına izin vermiyor.'
                    : 'Video şu an burada oynatılamıyor.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, height: 1.35),
              ),
              if ((widget.youtubeUrl ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF0000),
                  ),
                  onPressed: _openExternally,
                  icon: const Icon(Icons.smart_display_rounded),
                  label: const Text(
                    "YouTube'da izle",
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _scaffold(BuildContext context, bool fill) {
    // Doldurma yalnız yatay tam ekranda ve kendi düğmelerimizle oynayan
    // videoda (VideoFit kuralı).
    final screen = MediaQuery.sizeOf(context);
    final canFit =
        !kIsWeb &&
        widget.controls != null &&
        screen.width > screen.height &&
        !VideoFit.same(screen, 16 / 9);
    final cover = canFit && _full && VideoFit.cover(screen, 16 / 9);
    _zoom = cover ? VideoFit.scale(screen, 16 / 9) : 1;
    if (_sentZoom != _zoom) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncZoom());
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: fill
          ? null
          : AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              leading: IconButton(
                tooltip: 'Kapat',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
              title: Text(widget.title, style: const TextStyle(fontSize: 16)),
              actions: [
                if (widget.onShare != null)
                  IconButton(
                    tooltip: 'Paylaş',
                    onPressed: widget.onShare,
                    icon: const Icon(Icons.share_rounded),
                  ),
                ...widget.actions,
                // Kanal gömmeye izin vermeyince oynatıcı her zaman hata
                // bildirmiyor (canlı yayın): YouTube'a geçiş hep açık.
                if ((widget.youtubeUrl ?? '').trim().isNotEmpty)
                  IconButton(
                    tooltip: "YouTube'da aç",
                    onPressed: _openExternally,
                    icon: const Icon(
                      Icons.smart_display_rounded,
                      color: Color(0xFFFF3B30),
                    ),
                  ),
                // Telefonda YouTube'un tam ekran düğmesi gizli; yerine bu.
                if (!kIsWeb)
                  IconButton(
                    tooltip: 'Tam ekran',
                    icon: const Icon(Icons.fullscreen_rounded),
                    onPressed: () => widget.controller.enterFullScreen(),
                  ),
              ],
            ),
      body: SafeArea(
        top: !fill,
        bottom: !fill,
        left: !fill,
        right: !fill,
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          YoutubePlayer(
                            controller: widget.controller,
                            // Doldururken oynatıcı katmanı ekranın tamamı.
                            aspectRatio: cover ? screen.aspectRatio : 16 / 9,
                            // Tam ekranda oynatıcı sayfanın üstündeki ayrı
                            // katmanda çizilir; çıkış düğmesi de oraya.
                            // Düğmeler kamera çentiğinin altında kalmaz.
                            controlsBuilder: (context, isFullscreen) =>
                                SafeArea(
                                  top: false,
                                  left: isFullscreen,
                                  right: isFullscreen,
                                  bottom: isFullscreen,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (widget.controls != null)
                                        widget.controls!,
                                      if (isFullscreen)
                                        _FullscreenExit(
                                          fitCover: canFit ? cover : null,
                                          onFit: () => VideoFit.toggle(
                                            MediaQuery.sizeOf(context),
                                            16 / 9,
                                          ),
                                          onExit:
                                              widget.controller.exitFullScreen,
                                          onShare: widget.onShare == null
                                              ? null
                                              : () {
                                                  // Paylaşırken video durur.
                                                  widget.controller
                                                      .pauseVideo();
                                                  widget.onShare!();
                                                },
                                        ),
                                    ],
                                  ),
                                ),
                          ),
                          if (widget.overlay != null) widget.overlay!,
                          if (_error != YoutubeError.none) _errorCover(),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!fill && widget.footer != null) widget.footer!,
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tam ekranda sol üstte "Kapat" düğmesi; girişte birkaç saniye nasıl
/// çıkılacağını söyleyen ipucu. Boş alanlar dokunuşu oynatıcıya bırakır.
class _FullscreenExit extends StatefulWidget {
  const _FullscreenExit({
    required this.onExit,
    this.onShare,
    this.fitCover,
    this.onFit,
  });

  final VoidCallback onExit;

  /// Doldurma düğmesi: null ise yok; true ise video dolduruyor ("Sığdır").
  final bool? fitCover;
  final VoidCallback? onFit;
  final VoidCallback? onShare;

  @override
  State<_FullscreenExit> createState() => _FullscreenExitState();
}

class _FullscreenExitState extends State<_FullscreenExit> {
  bool _hint = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _hint = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _pill(IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: Colors.black.withValues(alpha: 0.6),
      shape: const StadiumBorder(side: BorderSide(color: Colors.white38)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 22),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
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
    return Stack(
      children: [
        Positioned(
          top: 14,
          left: 14,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _pill(Icons.close_rounded, 'Kapat', widget.onExit),
              if (widget.onShare != null) ...[
                const SizedBox(width: 8),
                _pill(Icons.share_rounded, 'Paylaş', widget.onShare!),
              ],
              if (widget.fitCover != null && widget.onFit != null) ...[
                const SizedBox(width: 8),
                widget.fitCover!
                    ? _pill(Icons.fit_screen_rounded, 'Sığdır', widget.onFit!)
                    : _pill(Icons.crop_free_rounded, 'Doldur', widget.onFit!),
              ],
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 28,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _hint ? 1 : 0,
              duration: const Duration(milliseconds: 400),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Çıkmak için Kapat\'a basın ya da ekranı aşağı kaydırın',
                    style: TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Gol kesitinin kendi düğmeleri: oynat/duraklat, yalnız kesit süresini
/// gösteren çubuk (kesit içinde ileri/geri sarılır) ve süre. Videoya
/// dokunmak oynatır/duraklatır; YouTube'a dokunuş gitmez.
class _ClipControls extends StatefulWidget {
  const _ClipControls({
    super.key,
    required this.controller,
    required this.startSec,
    required this.endSec,
    required this.ended,
    required this.onReplay,
  });

  final YoutubePlayerController controller;
  final int startSec;
  final int endSec;
  final bool ended;
  final VoidCallback onReplay;

  @override
  State<_ClipControls> createState() => _ClipControlsState();
}

class _ClipControlsState extends State<_ClipControls> {
  StreamSubscription<YoutubeVideoState>? _posSub;
  StreamSubscription<YoutubePlayerValue>? _stateSub;
  double _pos = 0;
  double? _drag;
  bool _playing = false;

  double get _len => (widget.endSec - widget.startSec).clamp(1, 36000) * 1.0;

  @override
  void initState() {
    super.initState();
    _posSub = widget.controller.videoStateStream.listen((v) {
      final p = (v.position.inMilliseconds / 1000 - widget.startSec).clamp(
        0.0,
        _len,
      );
      if (mounted && (p - _pos).abs() > 0.05) setState(() => _pos = p);
    });
    _stateSub = widget.controller.stream.listen((v) {
      final playing =
          v.playerState == PlayerState.playing ||
          v.playerState == PlayerState.buffering;
      if (mounted && playing != _playing) setState(() => _playing = playing);
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _stateSub?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (widget.ended) return widget.onReplay();
    _playing ? widget.controller.pauseVideo() : widget.controller.playVideo();
  }

  Future<void> _seek(double v) async {
    setState(() {
      _pos = v;
      _drag = null;
    });
    await widget.controller.seekTo(
      seconds: widget.startSec + v,
      allowSeekAhead: true,
    );
    if (!_playing) await widget.controller.playVideo();
  }

  static String _fmt(double s) {
    final t = s.round();
    return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final value = (_drag ?? _pos).clamp(0.0, _len);
    // Yatay tam ekranda çift dokunma: Doldur / Sığdır (VideoFit).
    final screen = MediaQuery.sizeOf(context);
    final canFit =
        !kIsWeb &&
        screen.width > screen.height &&
        !VideoFit.same(screen, 16 / 9);
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          onDoubleTap: canFit
              ? () => VideoFit.toggle(MediaQuery.sizeOf(context), 16 / 9)
              : null,
          child: const SizedBox.expand(),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xB3000000), Color(0x00000000)],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 12, 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: _playing ? 'Duraklat' : 'Oynat',
                    color: Colors.white,
                    onPressed: _toggle,
                    icon: Icon(
                      widget.ended
                          ? Icons.replay_rounded
                          : _playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: Colors.white,
                        inactiveTrackColor: Colors.white30,
                        thumbColor: Colors.white,
                        overlayShape: SliderComponentShape.noOverlay,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                      ),
                      child: Slider(
                        value: value,
                        max: _len,
                        onChanged: (v) => setState(() => _drag = v),
                        onChangeEnd: _seek,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${_fmt(value)} / ${_fmt(_len)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
