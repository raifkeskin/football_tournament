import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/service_locator.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../models/match.dart';
import '../widgets/minute_input_dialog.dart';
import '../widgets/shootout_board.dart';
import 'match_clock.dart';
import 'season_match_settings.dart';

/// Maç akışında sıradaki adım (başlama düdüğü → İY → 2. yarı → maç sonu).
/// Detay başlığındaki düğme ve tam ekran saha aynı kuralı kullanır.
typedef MatchFlowStep = ({
  String action,
  String label,
  IconData icon,
  Color color,
});

MatchFlowStep? nextMatchFlowStep(MatchModel m) => switch (m.status) {
  // Ertelenen maç yeni tarihinde doğrudan başlatılır.
  MatchStatus.notStarted || MatchStatus.postponed => (
    action: 'start',
    label: 'Başlama Düdüğü',
    icon: Icons.sports_rounded,
    color: const Color(0xFF10B981),
  ),
  MatchStatus.live when m.secondHalfAt == null => (
    action: 'end_first_half',
    label: 'İlk Yarıyı Bitir',
    icon: Icons.pause_circle_outline_rounded,
    color: const Color(0xFFF59E0B),
  ),
  MatchStatus.halftime => (
    action: 'start_second_half',
    label: '2. Yarıyı Başlat',
    icon: Icons.play_circle_outline_rounded,
    color: const Color(0xFF10B981),
  ),
  // Eleme maçı berabere: önce uzatma (kural izin veriyorsa), sonra
  // penaltılar. Atışlar sürerken düğme yerine atış paneli görünür.
  MatchStatus.live
      when m.isKnockout &&
          m.homeScore == m.awayScore &&
          m.shootout == null &&
          m.tiebreak == 'et_pens' &&
          m.extraTimeAt == null =>
    (
      action: 'start_extra_time',
      label: 'Uzatmaya Geç',
      icon: Icons.more_time_rounded,
      color: const Color(0xFFF59E0B),
    ),
  MatchStatus.live
      when m.isKnockout && m.homeScore == m.awayScore && m.shootout == null =>
    (
      action: 'start_shootout',
      label: 'Penaltılara Geç',
      icon: Icons.sports_soccer_rounded,
      color: const Color(0xFFF59E0B),
    ),
  MatchStatus.live
      when m.shootout != null &&
          m.homeScore == m.awayScore &&
          !shootoutDecided(m.shootout!) =>
    null,
  MatchStatus.live => (
    action: 'finish',
    label: 'Maçı Bitir',
    icon: Icons.sports_score_rounded,
    color: const Color(0xFFEF4444),
  ),
  _ => null,
};

/// Esamesi (maç kadrosu) hiç girilmemiş takımlar.
Future<Set<String>> teamsWithoutRoster(MatchModel m) async {
  final rows = await Supabase.instance.client
      .from('match_rosters')
      .select('team_id')
      .eq('match_id', m.id);
  final has = {for (final r in rows) r['team_id']?.toString()};
  return {
    for (final t in [m.homeTeamId, m.awayTeamId])
      if (!has.contains(t)) t,
  };
}

/// Başlama düdüğünden önce: esamesi eksik takım varsa uyarı.
/// Dönüş: true = başlat; false = vazgeçildi. "Esame Gir" seçilirse
/// [onOpenRoster] çağrılır ve false döner. Kontrol edilemezse (ağ) başlatır.
Future<bool> confirmStartWithRosters(
  BuildContext context,
  MatchModel m, {
  required String homeName,
  required String awayName,
  VoidCallback? onOpenRoster,
}) async {
  Set<String> missing;
  try {
    missing = await teamsWithoutRoster(m);
  } catch (_) {
    missing = const {};
  }
  if (missing.isEmpty) {
    if (context.mounted) await _goalEntryReminder(context);
    return true;
  }
  if (!context.mounted) return false;
  final names = [
    if (missing.contains(m.homeTeamId)) shortTeamName(homeName),
    if (missing.contains(m.awayTeamId)) shortTeamName(awayName),
  ];
  final who = names.length == 2
      ? '${names[0]} ve ${names[1]} takımlarının'
      : '${names.first} takımının';
  final r = await showAdminDecisionDialog(
    context: context,
    title: 'Esame Girişleri Tamamlanmadı',
    message:
        '$who esamesi girilmedi. Esamesiz takım için yalnız gol girilir '
        '(oyuncusuz); asist, kart ve değişiklik girilemez. Gol oyuncusu '
        'esame girildikten sonra golü düzenleyerek eklenebilir.\n\n'
        'Devam etmek istediğinize emin misiniz?',
    confirmLabel: 'YİNE DE BAŞLAT',
    cancelLabel: onOpenRoster == null ? null : 'ESAME GİR',
    destructive: false,
    icon: Icons.warning_amber_rounded,
  );
  if (r == false) onOpenRoster?.call();
  if (r == true && context.mounted) await _goalEntryReminder(context);
  return r == true;
}

/// Başlama düdüğünde maçı yönetene: gol videoları doğru bantla ve
/// kendiliğinden hazırlansın diye gol bilgileri eksiksiz girilmeli.
Future<void> _goalEntryReminder(BuildContext context) => showAdminInfoDialog(
  context: context,
  title: 'Gol Bilgilerini Eksiksiz Girin',
  message:
      'Gol videolarının otomatik ve doğru hazırlanması için her golde '
      'dakikayı, takımı ve atan oyuncuyu eksiksiz girin. Atanı girilmeyen '
      'golün videosu onay bekler.',
  icon: Icons.sports_soccer_rounded,
  iconColor: kAdminAccent,
);

/// Esamesiz takıma oyuncusuz gol: dakika (sezon tutuyorsa) maç saatinden,
/// saat çalışmıyorsa sorulur. Dönüş: eklenen olayın id'si (GERİ AL için).
Future<String?> saveRosterlessGoal(
  BuildContext context,
  MatchModel m, {
  required String teamId,
  ({int minute, int? added})? minute,
}) async {
  final s = await SeasonMatchSettings.of(m.seasonId);
  await MatchClock.ensureLoaded();
  var min = minute ?? MatchClock.liveMinuteParts(m);
  if (m.status == MatchStatus.halftime && min == null) {
    min = (minute: MatchClock.periodOf(m.seasonId), added: null);
  }
  if (s.tracksGoalMinutes && min == null) {
    if (!context.mounted) return null;
    min = await showMinuteInputDialog(
      context,
      title: 'Gol dakikası',
      hint: 'Maç saati çalışmıyor; dakikayı yazın.',
    );
    if (min == null) return null;
  }
  await ServiceLocator.matchService.addMatchEvent(
    MatchEvent(
      id: '',
      matchId: m.id,
      leagueId: m.leagueId,
      teamId: teamId,
      eventType: 'goal',
      minute: s.tracksGoalMinutes ? min?.minute : null,
      addedMinute: s.tracksGoalMinutes ? min?.added : null,
      eventName: '',
    ),
  );
  final row = await Supabase.instance.client
      .from('match_events')
      .select('id')
      .eq('match_id', m.id)
      .eq('team_id', teamId)
      .eq('event_type', 'goal')
      .isFilter('player_id', null)
      .order('created_at', ascending: false)
      .limit(1);
  return row.isEmpty ? null : row.first['id'].toString();
}
