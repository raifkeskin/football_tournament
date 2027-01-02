import '../../core/widgets/admin_page.dart' show kAdminAccent;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/team_name.dart';
import '../../core/utils/team_colors.dart';
import 'match_day_posters.dart';
import 'poster_background.dart';
import 'poster_share.dart';

/// Maç öncesi Takım Afişi (Sana Özel'deki [MatchDayTeamPoster]) maç
/// detayından: takımın rengi, sezondaki formu (son 5), oynadığı maç ve puanı,
/// turnuvadaki takım fotoğrafları (en yenisi seçili; pencerede telefondan da
/// seçilir). Yalnız o takımın sorumlusu ve admin açar (çağıran denetler).
/// Hata olursa false döner.
Future<bool> openMatchDayTeamPoster(
  BuildContext context, {
  required String leagueId,
  required String seasonId,
  required String teamId,
  required int? week,
  String? cupName,
  String? cupRound,
  required DateTime? date,
  required String time,
  required String pitch,

  /// Saha adı boşsa sahadan okunur.
  String? pitchId,
  required String homeName,
  required String homeLogo,
  required String awayName,
  required String awayLogo,
}) async {
  final sb = Supabase.instance.client;
  Future<Object?> safe(Future<Object?> f) async {
    try {
      return await f;
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> rows(Object? v) => [
    if (v is List)
      for (final r in v)
        if (r is Map) Map<String, dynamic>.from(r),
  ];

  try {
    final r = await Future.wait<Object?>([
      safe(
        sb
            .from('leagues')
            .select('name, logo_url')
            .eq('id', leagueId)
            .maybeSingle(),
      ),
      safe(
        sb.from('teams').select('first_color').eq('id', teamId).maybeSingle(),
      ),
      safe(
        sb
            .from('matches')
            .select(
              'home_team_id, away_team_id, home_score, away_score, '
              'match_date, match_time',
            )
            .eq('season_id', seasonId)
            .eq('status', 'finished')
            .isFilter('deleted_at', null)
            .or('home_team_id.eq.$teamId,away_team_id.eq.$teamId'),
      ),
      // Takımın bu turnuvadaki takım fotoğrafları (en yenisi başta).
      safe(
        sb
            .from('match_media')
            .select('url, matches!inner(league_id)')
            .eq('team_id', teamId)
            .eq('media_type', 'Takım Fotosu')
            .eq('matches.league_id', leagueId)
            .order('created_at', ascending: false)
            .limit(10),
      ),
    ]);
    if (!context.mounted) return false;
    final league = r[0] as Map?;
    final team = r[1] as Map?;
    final fin = rows(r[2]);
    final photos = [
      for (final p in rows(r[3]))
        if ((p['url'] ?? '').toString().trim().isNotEmpty)
          p['url'].toString().trim(),
    ];

    // Form ve puan (Sana Özel'deki my_today ile aynı hesap).
    fin.sort((a, b) {
      String k(Map x) => '${x['match_date'] ?? ''} ${x['match_time'] ?? ''}';
      return k(a).compareTo(k(b));
    });
    var points = 0;
    final form = <String>[];
    for (final m in fin) {
      final hs = (m['home_score'] as num?)?.toInt() ?? 0;
      final as = (m['away_score'] as num?)?.toInt() ?? 0;
      final home = m['home_team_id'].toString() == teamId;
      final mine = home ? hs : as, theirs = home ? as : hs;
      final res = mine > theirs ? 'G' : (mine == theirs ? 'B' : 'M');
      points += res == 'G' ? 3 : (res == 'B' ? 1 : 0);
      form.add(res);
    }

    if (pitch.trim().isEmpty && (pitchId ?? '').trim().isNotEmpty) {
      final p = await safe(
        sb.from('pitches').select('name').eq('id', pitchId!).maybeSingle(),
      );
      pitch = ((p as Map?)?['name'] ?? '').toString().trim();
      if (!context.mounted) return false;
    }
    final leagueName = (league?['name'] ?? '').toString().trim();
    final leagueLogo = (league?['logo_url'] ?? '').toString().trim();
    final today = DateTime.now();
    final day = date == null ? null : DateUtils.dateOnly(date);
    final data = MatchDayPosterData(
      leagueName: leagueName,
      leagueLogo: leagueLogo,
      week: week,
      cupName: (cupName ?? '').trim().isEmpty ? null : cupName!.trim(),
      cupRound: (cupRound ?? '').trim().isEmpty ? null : cupRound!.trim(),
      dateLabel: date == null ? '' : matchDayDateLabel(date),
      dayLabel: date == null ? '' : matchDayName(date),
      time: time,
      pitch: pitch,
      home: MatchDayPosterTeam(name: posterTeamName(homeName), logo: homeLogo),
      away: MatchDayPosterTeam(name: posterTeamName(awayName), logo: awayLogo),
      teamColor:
          parseHexColor(team?['first_color']?.toString()) ??
          const Color(0xFF0B5D1E),
      form: form.length > 5 ? form.sublist(form.length - 5) : form,
      teamPlayed: fin.length,
      teamPoints: points,
      badge:
          day != null &&
              day == DateUtils.dateOnly(today.add(const Duration(days: 1)))
          ? 'YARIN'
          : 'BUGÜN',
    );
    // Takım istatistiği isteğe bağlı (varsayılan kapalı).
    final showStats = ValueNotifier(false);
    await showPosterPreview(
      context: context,
      title: 'Takım Afişi',
      fileName: 'mac_gunu_takim${week != null ? '_${week}_hafta' : ''}',
      formats: const [PosterFormat.story, PosterFormat.post],
      imageUrls: [
        leagueLogo,
        homeLogo,
        awayLogo,
      ].where((u) => u.isNotEmpty).toList(),
      lookLeagueId: leagueId,
      controls: data.form.isEmpty
          ? null
          : ValueListenableBuilder<bool>(
              valueListenable: showStats,
              builder: (_, on, _) => SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                value: on,
                activeTrackColor: kAdminAccent,
                onChanged: (v) => showStats.value = v,
                title: const Text(
                  'Takım istatistiği gösterilsin',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
                subtitle: const Text(
                  'Son maçlar ve puan',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
            ),
      photoPoster: (photo, frame) => ValueListenableBuilder<bool>(
        valueListenable: showStats,
        builder: (_, on, _) => MatchDayTeamPoster(
          data: data,
          photo: photo,
          frame: frame,
          showStats: on,
        ),
      ),
      photoUrl: photos.isEmpty ? null : photos.first,
      photoChoices: photos,
    );
    return true;
  } catch (e) {
    debugPrint('Takım afişi açılamadı: $e');
    return false;
  }
}
