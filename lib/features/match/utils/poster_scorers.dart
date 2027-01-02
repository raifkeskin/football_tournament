import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/string_utils.dart';
import '../../share/match_result_poster.dart' show PosterScorer;
import 'match_clock.dart';
import 'minute_label.dart';

/// Afişlerin gol atanları (ev, deplasman): "Hasan Fehmi G." + dakikalar
/// ya da dakikasız maçta "×2 (P)". Tek maç afişi ve haftalık gönderi aynı
/// listeyi kullanır.
Future<(List<PosterScorer>, List<PosterScorer>)> posterScorers({
  required String matchId,
  required String seasonId,
  required String homeTeamId,
}) async {
  final db = Supabase.instance.client;
  final raw = await db
      .from('match_events')
      .select(
        'team_id, minute, added_minute, player_id, is_own_goal, is_penalty',
      )
      .eq('match_id', matchId)
      .eq('event_type', 'goal');
  // Dakikalar her oyuncuda sırayla yazılsın (62' 11' 44' değil 11' 44' 62'):
  // sorgu sırası rastgele; dakika, sonra uzatma dakikası, dakikasızlar sonda.
  int? num0(Object? v) => v is num ? v.toInt() : null;
  final rows = [...raw]
    ..sort((a, b) {
      final ma = num0(a['minute']) ?? 1 << 20;
      final mb = num0(b['minute']) ?? 1 << 20;
      if (ma != mb) return ma.compareTo(mb);
      return (num0(a['added_minute']) ?? 0).compareTo(
        num0(b['added_minute']) ?? 0,
      );
    });
  // Maç süresini aşan dakika maç detayındaki gibi uzatma yazılır (70+1').
  await MatchClock.ensureLoaded();
  final fullTime = MatchClock.periodOf(seasonId) * 2;
  // match_events'te ad yok: adlar (soyad değil) oyunculardan okunur.
  final ids = {
    for (final r in rows)
      if ((r['player_id'] ?? '').toString().isNotEmpty) '${r['player_id']}',
  };
  final firstNames = <String, String>{};
  final fullNames = <String, String>{};
  if (ids.isNotEmpty) {
    for (final p
        in await db
            .from('players')
            .select('id, name, surname')
            .inFilter('id', ids.toList())) {
      final name = (p['name'] ?? '').toString().trim();
      final sn = (p['surname'] ?? '').toString().trim();
      // Soyad ayrı sütunda değilse ad alanı "Ad Soyad" olabilir: son
      // kelime soyad sayılır.
      // Afişte ad + soyadın baş harfi: "Hasan Fehmi G.".
      final parts = name.split(RegExp(r'\s+'));
      final first = sn.isEmpty && parts.length > 1
          ? parts.sublist(0, parts.length - 1).join(' ')
          : name;
      final last = sn.isNotEmpty ? sn : (parts.length > 1 ? parts.last : '');
      fullNames['${p['id']}'] = last.isEmpty ? first : '$first $last';
      firstNames['${p['id']}'] = last.isEmpty
          ? first
          : '$first ${last.characters.first.trUpper}.';
    }
  }
  // taraf → oyuncu → dakikalar (null: dakikasız); aynı adlı iki oyuncu
  // karışmasın diye oyuncu kimliğiyle tutulur.
  final sides = [<String, List<String?>>{}, <String, List<String?>>{}];
  final labels = <String, String>{};
  final fullLabels = <String, String>{};
  final firstMinute = <String, int>{};
  for (final r in rows) {
    final own = r['is_own_goal'] == true;
    final team = (r['team_id'] ?? '').toString();
    var home = team == homeTeamId;
    if (own) home = !home;
    final pid = (r['player_id'] ?? '').toString();
    final fn = firstNames[pid] ?? '';
    final label = fn.isEmpty ? 'Gol' : fn;
    final key = '$pid|$own';
    labels[key] = own ? '$label (K.K.)' : label;
    final full = fullNames[pid] ?? label;
    fullLabels[key] = own ? '$full (K.K.)' : full;
    final minute = r['minute'] is num ? (r['minute'] as num).toInt() : null;
    final pen = r['is_penalty'] == true && !own;
    (sides[home ? 0 : 1][key] ??= []).add(
      minute == null
          ? (pen ? '(P)' : null)
          : '${minuteLabel(minute, readAddedMinute(r), fullTime: fullTime)}'
                '${pen ? ' (P)' : ''}',
    );
    if (minute != null) {
      firstMinute[key] = minute < (firstMinute[key] ?? 999)
          ? minute
          : firstMinute[key]!;
    }
  }
  List<PosterScorer> build(Map<String, List<String?>> side) {
    final names = side.keys.toList()
      ..sort(
        (a, b) => (firstMinute[a] ?? 999).compareTo(firstMinute[b] ?? 999),
      );
    return [
      for (final n in names)
        (
          name: labels[n]!,
          full: fullLabels[n] ?? labels[n]!,
          detail: side[n]!.any((x) => x != null && x.contains("'"))
              ? side[n]!.whereType<String>().join(' ')
              : [
                  if (side[n]!.length > 1) '×${side[n]!.length}',
                  if (side[n]!.contains('(P)')) '(P)',
                ].join(' '),
        ),
    ];
  }

  return (build(sides[0]), build(sides[1]));
}
