import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'youtube_player_page.dart';

/// Maç yayını / maç özeti popup'ı: ekranın ortasında, arkası karartılmış
/// 16:9 oynatıcı (sayfa kaymaz, bant büyümez). Başlıkta Büyüt (tam ekran)
/// ve Kapat. Canlı yayında kanal gömmeye izin vermiyorsa doğrudan YouTube.
Future<void> showVideoPopup(
  BuildContext context, {
  required String url,
  required String title,
  bool summary = false,
}) async {
  final id = youtubeVideoId(url);
  if (id == null || (!summary && await youtubeOpensExternally(url))) {
    if (context.mounted) await openYoutubeInApp(context, url);
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (ctx) =>
        _VideoPopup(videoId: id, url: url, title: title, summary: summary),
  );
}

class _VideoPopup extends StatefulWidget {
  const _VideoPopup({
    required this.videoId,
    required this.url,
    required this.title,
    required this.summary,
  });

  final String videoId;
  final String url;
  final String title;
  final bool summary;

  @override
  State<_VideoPopup> createState() => _VideoPopupState();
}

class _VideoPopupState extends State<_VideoPopup> {
  static const _gold = Color(0xFFE2B845);

  late final YoutubePlayerController _controller =
      YoutubePlayerController.fromVideoId(
        videoId: widget.videoId,
        autoPlay: true,
        params: const YoutubePlayerParams(
          // Android'de YouTube'un kendi tam ekranı WebView'da boş ekran
          // bırakıyor; tam ekran başlıktaki Büyüt düğmesiyle.
          showFullscreenButton: kIsWeb,
          strictRelatedVideos: true,
          origin: youtubePlayerOrigin,
        ),
      );

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  Future<void> _fullscreen() async {
    final nav = Navigator.of(context, rootNavigator: true);
    final host = nav.context;
    nav.pop();
    await openYoutubeInApp(host, widget.url, fullscreen: true);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFF111A2E),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 2, 2),
                child: Row(
                  children: [
                    Icon(
                      widget.summary
                          ? Icons.movie_filter_rounded
                          : Icons.live_tv_rounded,
                      color: widget.summary ? _gold : Colors.redAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    // Canlı yayında: oynamıyorsa YouTube'a geçiş.
                    if (!widget.summary)
                      TextButton.icon(
                        onPressed: () =>
                            openYoutubeExternally(context, widget.url),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Icon(
                          Icons.smart_display_rounded,
                          color: Color(0xFFFF3B30),
                          size: 20,
                        ),
                        label: const Text(
                          "YouTube'da Aç",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Büyüt',
                      visualDensity: VisualDensity.compact,
                      onPressed: _fullscreen,
                      icon: const Icon(
                        Icons.fullscreen_rounded,
                        color: Colors.white70,
                        size: 22,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Kapat',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(
                  color: Colors.black,
                  child: YoutubePlayer(controller: _controller),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Altın oynat dairesi (özet düğmelerinde ortak).
class SummaryPlayDot extends StatelessWidget {
  const SummaryPlayDot({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: Color(0xFFE2B845),
      shape: BoxShape.circle,
    ),
    child: Icon(
      Icons.play_arrow_rounded,
      color: const Color(0xFF0B1322),
      size: size * 0.74,
    ),
  );
}
