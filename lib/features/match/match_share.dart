import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/services/share_log.dart';
import '../../core/utils/team_name.dart';

/// Maçın paylaşım linki: uygulaması olanda maç detayı açılır, olmayanda
/// ligmasasi.com/mac sayfası (skor, goller, mağaza düğmesi).
String matchShareLink(String matchId) => 'https://ligmasasi.com/mac/$matchId';

/// WhatsApp önizleme kartı maça özel (skor + takımlar) olunca true yapılır;
/// o zaman mesajda yalnız link gider. Şimdilik kart genel: takımlar ve skor
/// mesajın ilk satırında.
const _cardShowsMatch = false;

/// "Maçı Paylaş": her maç (oynanacak, canlı, bitmiş).
Future<void> shareMatchLink(
  BuildContext context, {
  required String matchId,
  required String homeName,
  required String awayName,
  int? homeScore,
  int? awayScore,
}) async {
  if (matchId.isEmpty) return;
  final link = matchShareLink(matchId);
  final home = shortTeamName(homeName);
  final away = shortTeamName(awayName);
  final score = homeScore != null && awayScore != null
      ? ' $homeScore-$awayScore '
      : ' – ';
  final text = _cardShowsMatch ? link : '$home$score$away\n$link';
  final box = context.findRenderObject() as RenderBox?;
  ShareLog.about('match_link', ref: matchId);
  await ShareLog.sheet(
    ShareParams(
      text: text,
      sharePositionOrigin: box != null && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null,
    ),
  );
}
