import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/share_log.dart';

/// Maç özetinin paylaşım linki: uygulaması olanda özet uygulamada açılır,
/// olmayanda ligmasasi.com/ozet sayfası (video + skor + goller + indir).
String matchSummaryLink(String matchId) =>
    'https://ligmasasi.com/ozet/$matchId';

/// Paylaşım penceresi (WhatsApp vb.): "Ev 3-1 Deplasman · Maç Özeti" + link.
/// Başlık okunamazsa yalnız "Maç Özeti" ile paylaşılır.
Future<void> shareMatchSummary(BuildContext context, String matchId) async {
  if (matchId.isEmpty) return;
  var title = 'Maç Özeti';
  try {
    final d = await Supabase.instance.client
        .rpc('summary_page', params: {'p_match_id': matchId})
        .timeout(const Duration(seconds: 4));
    if (d is Map) {
      final home = (d['home'] ?? '').toString().trim();
      final away = (d['away'] ?? '').toString().trim();
      final hs = d['hs'];
      final as = d['as'];
      if (home.isNotEmpty && away.isNotEmpty) {
        final score = hs != null && as != null ? ' $hs-$as ' : ' – ';
        title = '$home$score$away · Maç Özeti';
      }
    }
  } catch (_) {
    // Başlıksız paylaşılır.
  }
  if (!context.mounted) return;
  final box = context.findRenderObject() as RenderBox?;
  ShareLog.about('match_summary', ref: matchId);
  await ShareLog.sheet(
    ShareParams(
      text: '$title 🎬\n${matchSummaryLink(matchId)}',
      sharePositionOrigin: box != null && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null,
    ),
  );
}
