import 'package:flutter/material.dart';

import '../../../core/widgets/web_safe_image.dart';
import '../../match/services/match_summary_service.dart';
import '../../match/widgets/match_summary_band.dart' show openMatchSummary;

/// Maç sonucu haberinde görsel yerine maç özeti: özet onaylanıp yayına
/// alındıysa [builder] özeti alır, yoksa null (fotoğraf / bant kalır).
class NewsSummaryBuilder extends StatefulWidget {
  const NewsSummaryBuilder({
    super.key,
    required this.matchId,
    required this.builder,
  });

  final String matchId;
  final Widget Function(BuildContext context, MatchSummary? summary) builder;

  @override
  State<NewsSummaryBuilder> createState() => _NewsSummaryBuilderState();
}

class _NewsSummaryBuilderState extends State<NewsSummaryBuilder> {
  late MatchSummary? _s = widget.matchId.isEmpty
      ? null
      : MatchSummaryService.cached(widget.matchId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NewsSummaryBuilder old) {
    super.didUpdateWidget(old);
    if (old.matchId != widget.matchId) {
      _s = MatchSummaryService.cached(widget.matchId);
      _load();
    }
  }

  void _load() {
    final id = widget.matchId;
    if (id.isEmpty) return;
    MatchSummaryService.load(id).then((s) {
      if (!mounted || id != widget.matchId) return;
      if (s?.youtubeId != _s?.youtubeId) setState(() => _s = s);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _s);
}

/// Özetin kapağı (YouTube küçük resmi) + oynat düğmesi + "MAÇ ÖZETİ · 2:35";
/// dokununca uygulama içinde oynar. Verilen alanı doldurur.
class NewsSummaryCover extends StatelessWidget {
  const NewsSummaryCover({super.key, required this.summary});

  final MatchSummary summary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0B1120),
      child: InkWell(
        onTap: () => openMatchSummary(context, summary),
        child: Stack(
          fit: StackFit.expand,
          children: [
            WebSafeImage(
              url: 'https://i.ytimg.com/vi/${summary.youtubeId}/hqdefault.jpg',
              fit: BoxFit.cover,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0x99000000)],
                  stops: [0.45, 1],
                ),
              ),
            ),
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  summary.durationSec > 0
                      ? 'MAÇ ÖZETİ · ${summary.durationText}'
                      : 'MAÇ ÖZETİ',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
