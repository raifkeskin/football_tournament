import 'package:flutter/material.dart';

import '../../../core/widgets/summary_play_dot.dart';
import '../../../core/widgets/youtube_player_page.dart' show openYoutubeSummary;
import '../../auth/signup_gate.dart';
import '../services/match_summary_service.dart';
import '../summary/summary_share.dart';

/// Maç özetini uygulama içi tam sayfa oynatıcıda açar (misafir önce kayıt penceresini görür).
Future<void> openMatchSummary(
  BuildContext context,
  MatchSummary summary,
) async {
  if (await signupGate(context, kind: GateKind.video)) return;
  if (!context.mounted) return;
  // Tam sayfa, YouTube düğmeleri/öneri şeridi olmadan kendi çubuğumuzla;
  // YouTube'a yalnız "YouTube'da Aç" ile gidilir.
  await openYoutubeSummary(
    context,
    url: summary.url,
    durationSec: summary.durationSec,
    onShare: summary.matchId.isEmpty
        ? null
        : () => shareMatchSummary(context, summary.matchId),
  );
}

/// Maç detayında skor bandının altında dar "MAÇ ÖZETİ" bandı (yalnız onaylı
/// ve yayına alınmış özet varsa; yoksa yer kaplamaz). Dokununca tam sayfa.
class MatchSummaryBand extends StatefulWidget {
  const MatchSummaryBand({super.key, required this.matchId});

  final String matchId;

  @override
  State<MatchSummaryBand> createState() => _MatchSummaryBandState();
}

class _MatchSummaryBandState extends State<MatchSummaryBand> {
  static const _gold = Color(0xFFE2B845);
  late MatchSummary? _summary = MatchSummaryService.cached(widget.matchId);

  @override
  void initState() {
    super.initState();
    MatchSummaryService.load(widget.matchId).then((s) {
      if (mounted && s?.youtubeId != _summary?.youtubeId) {
        setState(() => _summary = s);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Material(
        color: Colors.black.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _gold.withValues(alpha: 0.45)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openMatchSummary(context, s),
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 10, 0),
              child: Row(
                children: [
                  const SummaryPlayDot(size: 30),
                  const SizedBox(width: 10),
                  const Text(
                    'MAÇ ÖZETİ',
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      letterSpacing: 0.8,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    s.durationText,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'İzle',
                    style: TextStyle(
                      color: _gold,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: _gold,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sana Özel › GEÇEN MAÇ: manşetin altında tek satır özet şeridi (~34 px);
/// özet yoksa yer kaplamaz.
class MatchSummaryPill extends StatefulWidget {
  const MatchSummaryPill({super.key, required this.matchId});

  final String matchId;

  @override
  State<MatchSummaryPill> createState() => _MatchSummaryPillState();
}

class _MatchSummaryPillState extends State<MatchSummaryPill> {
  static const _gold = Color(0xFFE2B845);
  late MatchSummary? _summary = MatchSummaryService.cached(widget.matchId);

  @override
  void initState() {
    super.initState();
    MatchSummaryService.load(widget.matchId).then((s) {
      if (mounted && s?.youtubeId != _summary?.youtubeId) {
        setState(() => _summary = s);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.black.withValues(alpha: 0.25),
        shape: StadiumBorder(
          side: BorderSide(color: _gold.withValues(alpha: 0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openMatchSummary(context, s),
          child: SizedBox(
            height: 34,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 0, 8, 0),
              child: Row(
                children: [
                  const SummaryPlayDot(),
                  const SizedBox(width: 8),
                  const Text(
                    'MAÇ ÖZETİ',
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      letterSpacing: 0.8,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.durationText,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: _gold,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
