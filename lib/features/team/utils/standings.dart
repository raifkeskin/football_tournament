import '../../../core/services/standings_rules.dart';
import '../models/team.dart';

/// Puan tablosunda bir takımın satırı.
class StandingEntry {
  StandingEntry({
    required this.teamId,
    required this.baseName,
    required this.logo,
    this.withdrawn = false,
  });

  final String teamId;

  /// Takımın yalın adı.
  final String baseName;

  /// Ligden çekildi ('keep'): tabloda en altta, adın yanında "- Çekildi -".
  final bool withdrawn;

  /// Düz metin ad (afişler vb.); çekilen takımda "- Çekildi -" eki.
  String get name => withdrawn ? '$baseName - Çekildi -' : baseName;
  final String logo;
  int played = 0;
  int won = 0;
  int drawn = 0;
  int lost = 0;
  int goalsFor = 0;
  int goalsAgainst = 0;
  int points = 0;

  /// Son maçlar, eskiden yeniye: 'G' galibiyet, 'B' beraberlik, 'M'
  /// mağlubiyet (en çok 5).
  List<String> form = const [];

  int get goalDiff => goalsFor - goalsAgainst;
}

int _asInt(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim()) ?? 0;
}

int _score(Map<String, dynamic> m, String side) {
  final score = m['score'] ?? m['score_json'] ?? m['scoreJson'];
  if (score is Map) {
    final fullTime = score['fullTime'];
    if (fullTime is Map && fullTime[side] != null) {
      return _asInt(fullTime[side]);
    }
  }
  return side == 'home'
      ? _asInt(m['homeScore'] ?? m['home_score'])
      : _asInt(m['awayScore'] ?? m['away_score']);
}

String _homeId(Map<String, dynamic> m) =>
    (m['home_team_id'] ?? m['homeTeamId'] ?? '').toString().trim();
String _awayId(Map<String, dynamic> m) =>
    (m['away_team_id'] ?? m['awayTeamId'] ?? '').toString().trim();

bool _isCompleted(Map<String, dynamic> m) {
  final status = (m['status'] ?? '').toString().trim().toLowerCase();
  // Ertelenen / iptal edilen maç oynanmamıştır; puana sayılmaz.
  if (status == 'cancelled' || status == 'postponed') return false;
  return m['is_completed'] == true ||
      m['isCompleted'] == true ||
      status == 'finished' ||
      status == 'completed';
}

/// Oynanmakta olan maç (devre arası dahil).
bool isLiveMatchRow(Map<String, dynamic> m) {
  final status = (m['status'] ?? '').toString().trim().toLowerCase();
  return status == 'live' || status == 'halftime';
}

/// Bir grubun puan tablosu (ekran ve paylaşım afişi aynı hesabı kullanır).
///
/// Takımlar: grupta maçı olanlar ve gruba atanmış olanlar. Sıralama: puan,
/// sonra sezonun kuralı ([StandingsRules]: sezonda seçilen kriterler ya da
/// fikstür tipine göre varsayılan), en son ad. [seasonId] verilmezse maç
/// satırlarındaki sezon, o da yoksa [leagueId] (çoğu çağıranda sezon).
///
/// [includeLive]: oynanmakta olan maçlar o anki skorla bitmiş sayılır
/// (maç detayındaki canlı puan durumu).
List<StandingEntry> computeGroupStandings({
  required String leagueId,
  required String groupId,
  required String groupName,
  required List<Map<String, dynamic>> seasonMatches,
  required List<Team> allTeams,
  bool includeLive = false,
  String? seasonId,
}) {
  final groupMatches = seasonMatches.where((m) {
    // Eleme (play-off) maçları puan tablosuna sayılmaz.
    if (m['tiebreak'] != null) return false;
    final g = (m['group_id'] ?? m['groupId'] ?? m['groupName'] ?? '')
        .toString()
        .trim();
    if (g.isEmpty) return false;
    return g == groupId || g == groupName.trim();
  }).toList();

  final playedIds = <String>{
    for (final m in groupMatches) ...[_homeId(m), _awayId(m)],
  }..remove('');

  // Ligden çekilen takımlar: 'annul' tablodan çıkar, 'keep' en altta.
  final withdrawn = WithdrawnTeams.of(
    (seasonId ?? '').trim().isNotEmpty ? seasonId : leagueId,
  );
  final table = <String, StandingEntry>{
    for (final t in allTeams)
      // Fikstürü henüz çekilmemiş grupta da gruba atanmış takımlar 0
      // puanla listelenir (grup kimliği benzersiz; sezon/turnuva ayrıca
      // karşılaştırılmaz).
      if (playedIds.contains(t.id) ||
          (groupId.trim().isNotEmpty &&
              (t.groupId ?? '').toString().trim() == groupId.trim()))
        if (withdrawn[t.id] != 'annul')
          t.id: StandingEntry(
            teamId: t.id,
            baseName: t.name,
            withdrawn: withdrawn.containsKey(t.id),
            logo: t.logoUrl,
          ),
  };

  // Sezonun kuralı: önce verilen sezon, yoksa maç satırlarındaki sezon,
  // yoksa [leagueId] (çoğu çağıranda sezon kimliği).
  var sid = (seasonId ?? '').trim();
  if (sid.isEmpty) {
    for (final m in seasonMatches) {
      final v = '${m['season_id'] ?? m['seasonId'] ?? ''}'.trim();
      if (v.isNotEmpty) {
        sid = v;
        break;
      }
    }
  }
  if (sid.isEmpty) sid = leagueId;

  // Devir sayıları (turnuva ara haftadan alındıysa): tablo bunlarla başlar.
  final base = StandingsBase.of(sid);
  if (base.isNotEmpty) {
    for (final e in table.values) {
      final b = base[e.teamId];
      if (b == null) continue;
      e
        ..played += b['o'] ?? 0
        ..won += b['g'] ?? 0
        ..drawn += b['b'] ?? 0
        ..lost += b['m'] ?? 0
        ..goalsFor += b['a'] ?? 0
        ..goalsAgainst += b['y'] ?? 0
        ..points += b['p'] ?? 0;
    }
  }

  // Form için maçlar oynanma sırasıyla (tarih, saat, hafta).
  String playedKey(Map<String, dynamic> m) =>
      '${m['match_date'] ?? m['matchDate'] ?? ''}'
      '|${m['match_time'] ?? m['matchTime'] ?? ''}'
      '|${(_asInt(m['week'])).toString().padLeft(3, '0')}';
  final formOf = <String, List<(String, String)>>{};

  for (final m in groupMatches) {
    final h = table[_homeId(m)];
    final a = table[_awayId(m)];
    // Yarıda kalan maçta iki takım da hükmen mağlup: ikisine de 0–3
    // mağlubiyet, puan yok (maç iptal durumunda; sunucu da aynı hesabı yapar).
    if ((m['abandon_decision'] ?? m['abandonDecision']) == 'cift_hukmen') {
      final key = playedKey(m);
      for (final e in [h, a]) {
        if (e == null) continue;
        e
          ..played += 1
          ..lost += 1
          ..goalsAgainst += 3;
        formOf.putIfAbsent(e.teamId, () => []).add((key, 'M'));
      }
      continue;
    }
    final counted = _isCompleted(m) || (includeLive && isLiveMatchRow(m));
    if (!counted || h == null || a == null) continue;
    final hs = _score(m, 'home');
    final as = _score(m, 'away');
    final key = playedKey(m);
    formOf.putIfAbsent(h.teamId, () => []).add((
      key,
      hs > as ? 'G' : (hs == as ? 'B' : 'M'),
    ));
    formOf.putIfAbsent(a.teamId, () => []).add((
      key,
      as > hs ? 'G' : (hs == as ? 'B' : 'M'),
    ));
    h
      ..played += 1
      ..goalsFor += hs
      ..goalsAgainst += as;
    a
      ..played += 1
      ..goalsFor += as
      ..goalsAgainst += hs;
    if (hs > as) {
      h
        ..won += 1
        ..points += 3;
      a.lost += 1;
    } else if (as > hs) {
      a
        ..won += 1
        ..points += 3;
      h.lost += 1;
    } else {
      h
        ..drawn += 1
        ..points += 1;
      a
        ..drawn += 1
        ..points += 1;
    }
  }

  for (final e in table.values) {
    final f = formOf[e.teamId];
    if (f == null) continue;
    f.sort((x, y) => x.$1.compareTo(y.$1));
    e.form = [for (final r in f.skip(f.length > 5 ? f.length - 5 : 0)) r.$2];
  }

  final counted = [
    for (final m in groupMatches)
      if (_isCompleted(m) || (includeLive && isLiveMatchRow(m))) m,
  ];
  final ranked = _rank(table.values.toList(), [
    'p',
    ...StandingsRules.of(sid),
  ], counted);
  final out = WithdrawnTeams.of(sid);
  if (out.isEmpty) return ranked;
  return [
    for (final e in ranked)
      if (!out.containsKey(e.teamId)) e,
    for (final e in ranked)
      if (out[e.teamId] == 'keep') e,
  ];
}

/// Kriterlere göre sıralar (özyinelemeli): ilk kritere göre gruplar, eşit
/// kalan her grubu sonraki kriterlerle sıralar. İkili kriterler o gruptaki
/// takımların yalnız kendi aralarındaki maçlarından hesaplanır (3 takım
/// eşitse üçünün mini tablosu). Kriter kalmazsa ada göre. Sunucuda
/// standings_sort aynı hesabı yapar.
List<StandingEntry> _rank(
  List<StandingEntry> list,
  List<String> crits,
  List<Map<String, dynamic>> matches,
) {
  if (list.length <= 1) return list;
  if (crits.isEmpty) {
    return [...list]
      ..sort((x, y) => x.name.toLowerCase().compareTo(y.name.toLowerCase()));
  }
  final c = crits.first;
  final rest = crits.sublist(1);
  final ids = {for (final e in list) e.teamId};
  int h2h(StandingEntry e, {required bool points}) {
    var p = 0, g = 0;
    for (final m in matches) {
      final h = _homeId(m), a = _awayId(m);
      if (!ids.contains(h) || !ids.contains(a)) continue;
      if (h != e.teamId && a != e.teamId) continue;
      final hs = _score(m, 'home'), as = _score(m, 'away');
      final mine = h == e.teamId ? hs : as;
      final other = h == e.teamId ? as : hs;
      g += mine - other;
      p += mine > other ? 3 : (mine == other ? 1 : 0);
    }
    return points ? p : g;
  }

  int value(StandingEntry e) => switch (c) {
    'p' => e.points,
    StandingsCriteria.goalDiff => e.goalDiff,
    StandingsCriteria.goalsFor => e.goalsFor,
    StandingsCriteria.wins => e.won,
    StandingsCriteria.goalsAgainst => -e.goalsAgainst,
    StandingsCriteria.h2hPoints => h2h(e, points: true),
    StandingsCriteria.h2hGoalDiff => h2h(e, points: false),
    _ => 0,
  };
  final byValue = <int, List<StandingEntry>>{};
  for (final e in list) {
    byValue.putIfAbsent(value(e), () => []).add(e);
  }
  final keys = byValue.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final k in keys) ..._rank(byValue[k]!, rest, matches)];
}
