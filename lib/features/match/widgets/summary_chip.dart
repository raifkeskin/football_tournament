import 'package:flutter/material.dart';

import '../services/match_summary_service.dart';
import 'match_summary_band.dart' show openMatchSummary;

/// Bitmiş maçın skorunun altında küçük "▶ ÖZET" etiketi: maçın onaylı ve
/// yayında özeti varsa görünür (yoksa yer kaplamaz), dokununca özet tam
/// sayfada oynar. Özetler toplu sorulur ([MatchSummaryService]).
class SummaryChip extends StatefulWidget {
  const SummaryChip({super.key, required this.matchId, required this.color});

  final String matchId;

  /// Vurgu (turnuva teması).
  final Color color;

  @override
  State<SummaryChip> createState() => _SummaryChipState();
}

class _SummaryChipState extends State<SummaryChip> {
  late MatchSummary? _summary = MatchSummaryService.cached(widget.matchId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SummaryChip old) {
    super.didUpdateWidget(old);
    if (old.matchId != widget.matchId) {
      _summary = MatchSummaryService.cached(widget.matchId);
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.matchId;
    final s = await MatchSummaryService.load(id);
    if (mounted &&
        id == widget.matchId &&
        s?.youtubeId != _summary?.youtubeId) {
      setState(() => _summary = s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    if (s == null) return const SizedBox.shrink();
    final c = widget.color;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Material(
        color: c.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => openMatchSummary(context, s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.play_arrow_rounded, size: 12, color: c),
                const SizedBox(width: 1),
                Text(
                  'ÖZET',
                  style: TextStyle(
                    color: c,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
