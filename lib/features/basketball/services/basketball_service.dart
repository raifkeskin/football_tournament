import 'package:supabase_flutter/supabase_flutter.dart';

import '../basketball_gate.dart';

/// Basketbol olay türleri (basket_match_events.event_type).
abstract final class BasketEventType {
  static const pt1 = 'pt1';
  static const pt2 = 'pt2';
  static const pt3 = 'pt3';
  static const miss1 = 'miss1';
  static const miss2 = 'miss2';
  static const miss3 = 'miss3';

  /// Türü belirsiz (eski) ribaund; yeni girişler oreb / dreb.
  static const rebound = 'rebound';
  static const oreb = 'oreb';
  static const dreb = 'dreb';
  static const assist = 'assist';
  static const turnover = 'turnover';
  static const steal = 'steal';
  static const block = 'block';
  static const foul = 'foul';
  static const timeout = 'timeout';

  static const rebounds = {rebound, oreb, dreb};

  /// Atış türü → (isabet, kaçan).
  static const shots = {2: (pt2, miss2), 3: (pt3, miss3), 1: (pt1, miss1)};

  static int points(String t) => switch (t) {
    pt1 => 1,
    pt2 => 2,
    pt3 => 3,
    _ => 0,
  };

  static String label(String t) => switch (t) {
    pt1 => 'Serbest atış',
    pt2 => '2 sayı',
    pt3 => '3 sayı',
    miss1 => 'Serbest atış kaçtı',
    miss2 => '2 sayı kaçtı',
    miss3 => '3 sayı kaçtı',
    rebound => 'Ribaund',
    oreb => 'Hücum ribaundu',
    dreb => 'Savunma ribaundu',
    assist => 'Asist',
    turnover => 'Top kaybı',
    steal => 'Top çalma',
    block => 'Blok',
    foul => 'Faul',
    timeout => 'Mola',
    _ => t,
  };
}

class BasketEvent {
  const BasketEvent({
    required this.id,
    required this.teamId,
    required this.playerId,
    required this.type,
    required this.quarter,
    required this.createdAt,
  });

  final String id;
  final String teamId;
  final String? playerId;
  final String type;
  final int quarter;
  final DateTime createdAt;

  int get points => BasketEventType.points(type);

  factory BasketEvent.fromMap(Map<String, dynamic> r) => BasketEvent(
    id: r['id'].toString(),
    teamId: r['team_id'].toString(),
    playerId: r['player_id']?.toString(),
    type: (r['event_type'] ?? '').toString(),
    quarter: (r['quarter'] as num?)?.toInt() ?? 1,
    createdAt:
        DateTime.tryParse((r['created_at'] ?? '').toString())?.toLocal() ??
        DateTime.now(),
  );
}

/// Sezonun basketbol kuralları (basket_season_rules; satır yoksa varsayılan).
class BasketRules {
  const BasketRules({
    this.quarters = 4,
    this.quarterMinutes = 10,
    this.overtimeMinutes = 5,
    this.playerFoulLimit = 5,
    this.teamFoulLimit = 4,
    this.timeoutsPerHalf = 2,
    this.winPoints = 2,
    this.lossPoints = 1,
    this.forfeitPoints = 0,
    this.tiebreak = 'h2h',
    this.foulStopsClock = true,
    this.trackMisses = true,
    this.trackRebounds = true,
    this.trackRebSplit = true,
    this.trackAssists = true,
    this.trackSteals = true,
    this.trackBlocks = true,
    this.trackTurnovers = true,
  });

  // Sezonda tutulan istatistikler (varsayılan hepsi). Kapalı olan canlı
  // girişte düğme olarak, maç detayında ve oyuncu ekranında görünmez;
  // girilmiş veri silinmez. Sayı ve faul her zaman tutulur.
  final bool trackMisses;
  final bool trackRebounds;
  final bool trackRebSplit;
  final bool trackAssists;
  final bool trackSteals;
  final bool trackBlocks;
  final bool trackTurnovers;

  /// Hücum / savunma ribaundu ayrı mı (ribaund tutuluyorsa).
  bool get reboundSplit => trackRebounds && trackRebSplit;

  /// Olay türü bu sezon tutuluyor mu (sayı, faul, mola her zaman).
  bool tracks(String type) => switch (type) {
    BasketEventType.miss1 ||
    BasketEventType.miss2 ||
    BasketEventType.miss3 => trackMisses,
    BasketEventType.oreb || BasketEventType.dreb => trackRebounds,
    BasketEventType.assist => trackAssists,
    BasketEventType.steal => trackSteals,
    BasketEventType.block => trackBlocks,
    BasketEventType.turnover => trackTurnovers,
    _ => true,
  };

  /// Faul girilince maç saati dursun.
  final bool foulStopsClock;

  /// Çeyreğin (uzatmada uzatmanın) tam süresi, ms.
  int periodMs(int quarter) =>
      (quarter > quarters ? overtimeMinutes : quarterMinutes) * 60000;

  final int quarters;
  final int quarterMinutes;
  final int overtimeMinutes;
  final int playerFoulLimit;
  final int teamFoulLimit;
  final int timeoutsPerHalf;
  final int winPoints;
  final int lossPoints;
  final int forfeitPoints;

  /// 'h2h' ikili averaj önce, 'overall' genel averaj önce.
  final String tiebreak;

  factory BasketRules.fromMap(Map<String, dynamic>? r) {
    if (r == null) return const BasketRules();
    int i(String k, int d) => (r[k] as num?)?.toInt() ?? d;
    return BasketRules(
      quarters: i('quarters', 4),
      quarterMinutes: i('quarter_minutes', 10),
      overtimeMinutes: i('overtime_minutes', 5),
      playerFoulLimit: i('player_foul_limit', 5),
      teamFoulLimit: i('team_foul_limit', 4),
      timeoutsPerHalf: i('timeouts_per_half', 2),
      winPoints: i('win_points', 2),
      lossPoints: i('loss_points', 1),
      forfeitPoints: i('forfeit_points', 0),
      tiebreak: r['tiebreak'] == 'overall' ? 'overall' : 'h2h',
      foulStopsClock: r['foul_stops_clock'] != false,
      trackMisses: r['track_misses'] != false,
      trackRebounds: r['track_rebounds'] != false,
      trackRebSplit: r['track_reb_split'] != false,
      trackAssists: r['track_assists'] != false,
      trackSteals: r['track_steals'] != false,
      trackBlocks: r['track_blocks'] != false,
      trackTurnovers: r['track_turnovers'] != false,
    );
  }

  Map<String, dynamic> toMap() => {
    'quarters': quarters,
    'quarter_minutes': quarterMinutes,
    'overtime_minutes': overtimeMinutes,
    'player_foul_limit': playerFoulLimit,
    'team_foul_limit': teamFoulLimit,
    'timeouts_per_half': timeoutsPerHalf,
    'win_points': winPoints,
    'loss_points': lossPoints,
    'forfeit_points': forfeitPoints,
    'tiebreak': tiebreak,
    'foul_stops_clock': foulStopsClock,
    'track_misses': trackMisses,
    'track_rebounds': trackRebounds,
    'track_reb_split': trackRebSplit,
    'track_assists': trackAssists,
    'track_steals': trackSteals,
    'track_blocks': trackBlocks,
    'track_turnovers': trackTurnovers,
  };

  /// Çeyrek adı: 1–4 → "1. Ç", sonrası "UZ1".
  String quarterLabel(int q) => q <= quarters ? '$q. Ç' : 'UZ${q - quarters}';
}

/// Basketbol mevkileri (players.main_position): sahadaki sıra ve Türkçe ad.
abstract final class BasketPos {
  static const all = ['PG', 'SG', 'SF', 'PF', 'C'];

  static const names = {
    'PG': 'Oyun Kurucu',
    'SG': 'Şutör Guard',
    'SF': 'Kısa Forvet',
    'PF': 'Uzun Forvet',
    'C': 'Pivot',
  };

  static bool isBasket(String? p) => p != null && all.contains(p);
}

/// İlk 5'te bir oyuncu ve oynadığı mevki.
class BasketStarter {
  const BasketStarter(this.playerId, this.pos);

  final String playerId;
  final String pos;
}

class BasketMeta {
  const BasketMeta({
    this.quarter = 0,
    this.homeStarters = const [],
    this.awayStarters = const [],
    this.homeOnCourt = const [],
    this.awayOnCourt = const [],
    this.clockMs,
    this.clockSince,
  });

  final int quarter;

  /// Maç saati: son ayarda kalan (null = çeyrek tam süresi) ve çalışıyorsa
  /// başladığı an (sunucu saati).
  final int? clockMs;
  final DateTime? clockSince;
  final List<BasketStarter> homeStarters;
  final List<BasketStarter> awayStarters;

  /// Sahadaki 5 (sıra = mevki yuvası); boşsa ilk 5'ten başlar.
  final List<String> homeOnCourt;
  final List<String> awayOnCourt;

  static List<String> _ids(dynamic v) => [
    if (v is List)
      for (final x in v)
        if (x != null) x.toString(),
  ];

  static List<BasketStarter> _list(dynamic v) => [
    if (v is List)
      for (final x in v)
        if (x is Map && x['player_id'] != null)
          BasketStarter(
            x['player_id'].toString(),
            BasketPos.isBasket(x['pos']?.toString())
                ? x['pos'].toString()
                : 'SF',
          ),
  ];

  factory BasketMeta.fromMap(Map<String, dynamic>? r) => BasketMeta(
    quarter: (r?['current_quarter'] as num?)?.toInt() ?? 0,
    homeStarters: _list(r?['home_starters']),
    awayStarters: _list(r?['away_starters']),
    homeOnCourt: _ids(r?['home_on_court']),
    awayOnCourt: _ids(r?['away_on_court']),
    clockMs: (r?['clock_ms'] as num?)?.toInt(),
    clockSince: DateTime.tryParse('${r?['clock_running_since'] ?? ''}'),
  );
}

class BasketTeam {
  const BasketTeam({
    required this.id,
    required this.name,
    required this.logoUrl,
    this.shortName,
    this.color,
    this.color2,
  });

  final String id;
  final String name;
  final String logoUrl;
  final String? shortName;
  final String? color;

  /// İkinci renk (maç başlığında renk çakışırsa).
  final String? color2;

  factory BasketTeam.fromMap(Map<String, dynamic> r) => BasketTeam(
    id: r['id'].toString(),
    name: (r['name'] ?? '').toString(),
    logoUrl: (r['logo_url'] ?? '').toString(),
    shortName: r['short_name']?.toString(),
    color: r['first_color']?.toString(),
    color2: r['second_color']?.toString(),
  );
}

class BasketPlayer {
  const BasketPlayer({
    required this.id,
    required this.teamId,
    required this.name,
    required this.surname,
    this.jersey,
    this.position,
    this.photoUrl,
    this.height,
  });

  final String id;
  final String teamId;
  final String name;
  final String surname;
  final int? jersey;
  final String? position;
  final String? photoUrl;
  final int? height;

  String get fullName => '$name $surname'.trim();

  /// "A. Yıldız" (kutu skor için kısa).
  String get shortName =>
      name.isEmpty ? surname : '${name.substring(0, 1)}. $surname';
}

/// Puan durumu satırı.
class BasketStandingRow {
  BasketStandingRow(this.team);

  final BasketTeam team;
  int played = 0;
  int won = 0;
  int lost = 0;
  int pointsFor = 0;
  int pointsAgainst = 0;
  int points = 0;

  /// Son maçlar (eskiden yeniye): true galibiyet.
  final List<bool> form = [];

  int get diff => pointsFor - pointsAgainst;
}

/// Lider satırı (sezon istatistiği).
class BasketLeaderRow {
  const BasketLeaderRow({
    required this.player,
    required this.team,
    required this.games,
    required this.points,
    required this.threes,
    required this.rebounds,
    required this.assists,
    required this.fouls,
    this.steals = 0,
    this.blocks = 0,
  });

  final int steals;
  final int blocks;

  final BasketPlayer player;
  final BasketTeam? team;
  final int games;
  final int points;
  final int threes;
  final int rebounds;
  final int assists;
  final int fouls;

  double perGame(int v) => games == 0 ? 0 : v / games;
}

/// Basketbol verisi. Futbol servislerinden bağımsız; yalnız basket_ tabloları
/// ve ortak (teams / players / matches / season_team_players) okunur.
class BasketballService {
  BasketballService._();

  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<BasketRules> rules(String seasonId) async {
    final r = await _sb
        .from('basket_season_rules')
        .select()
        .eq('season_id', seasonId)
        .maybeSingle();
    return BasketRules.fromMap(r);
  }

  /// Birden çok sezonda tutulanların birleşimi (oyuncu kariyeri): bir
  /// istatistik herhangi bir sezonda tutuluyorsa görünür.
  static Future<BasketRules> trackedAny(Iterable<String> seasonIds) async {
    final ids = seasonIds.toSet().toList();
    if (ids.isEmpty) return const BasketRules();
    final rows = await _sb
        .from('basket_season_rules')
        .select()
        .inFilter('season_id', ids);
    final list = [for (final r in rows) BasketRules.fromMap(r)];
    // Kuralı kaydedilmemiş sezon varsayılanla (hepsi açık) sayılır.
    if (list.length < ids.length) list.add(const BasketRules());
    bool any(bool Function(BasketRules) f) => list.any(f);
    return BasketRules(
      trackMisses: any((r) => r.trackMisses),
      trackRebounds: any((r) => r.trackRebounds),
      trackRebSplit: any((r) => r.reboundSplit),
      trackAssists: any((r) => r.trackAssists),
      trackSteals: any((r) => r.trackSteals),
      trackBlocks: any((r) => r.trackBlocks),
      trackTurnovers: any((r) => r.trackTurnovers),
    );
  }

  static Future<void> saveRules(String seasonId, BasketRules rules) async {
    await _sb.from('basket_season_rules').upsert({
      'season_id': seasonId,
      ...rules.toMap(),
    });
  }

  static Future<List<BasketEvent>> events(String matchId) async {
    final rows = await _sb
        .from('basket_match_events')
        .select('id, team_id, player_id, event_type, quarter, created_at')
        .eq('match_id', matchId)
        .order('created_at');
    return [for (final r in rows) BasketEvent.fromMap(r)];
  }

  /// Maç durumu satırı: çeyrek + iki takımın ilk 5'i.
  static Future<BasketMeta> meta(String matchId) async {
    final r = await _sb
        .from('basket_match_meta')
        .select(
          'current_quarter, home_starters, away_starters, '
          'home_on_court, away_on_court, clock_ms, clock_running_since',
        )
        .eq('match_id', matchId)
        .maybeSingle();
    return BasketMeta.fromMap(r);
  }

  /// İlk 5'i kaydeder (yalnız o takımın sütunu).
  static Future<void> saveStarters(
    String matchId, {
    required bool home,
    required List<BasketStarter> starters,
  }) async {
    await _sb.from('basket_match_meta').upsert({
      'match_id': matchId,
      home ? 'home_starters' : 'away_starters': [
        for (final s in starters) {'player_id': s.playerId, 'pos': s.pos},
      ],
    });
  }

  /// Sahadaki 5'i kaydeder (değişiklikte).
  static Future<void> saveOnCourt(
    String matchId, {
    required bool home,
    required List<String> ids,
  }) async {
    await _sb.from('basket_match_meta').upsert({
      'match_id': matchId,
      home ? 'home_on_court' : 'away_on_court': ids,
    });
  }

  static Future<int> currentQuarter(String matchId) async {
    final r = await _sb
        .from('basket_match_meta')
        .select('current_quarter')
        .eq('match_id', matchId)
        .maybeSingle();
    return (r?['current_quarter'] as num?)?.toInt() ?? 0;
  }

  /// Yeni çeyrek: saat tam süreye kurulur, durmuş bekler (hakem başlatır).
  static Future<void> setQuarter(
    String matchId,
    int quarter, {
    required int clockMs,
  }) async {
    await _sb.from('basket_match_meta').upsert({
      'match_id': matchId,
      'current_quarter': quarter,
      'quarter_started_at': DateTime.now().toUtc().toIso8601String(),
      'quarter_running': true,
      'clock_ms': clockMs,
      'clock_running_since': null,
    });
  }

  /// Maç saatini kurar; [run] ise sunucu saatiyle şimdi başlar.
  /// (kalan ms, başladığı an, sunucu saati) döner.
  static Future<(int, DateTime?, DateTime)> setClock(
    String matchId,
    int ms, {
    required bool run,
  }) async {
    final r = Map<String, dynamic>.from(
      await _sb.rpc(
            'basket_clock_set',
            params: {'p_match_id': matchId, 'p_ms': ms, 'p_run': run},
          )
          as Map,
    );
    return (
      (r['clock_ms'] as num).toInt(),
      DateTime.tryParse('${r['clock_running_since'] ?? ''}'),
      DateTime.parse('${r['server_now']}'),
    );
  }

  /// Sunucu saati (cihaz saat farkı için).
  static Future<DateTime?> serverNow() async {
    try {
      return DateTime.tryParse('${await _sb.rpc('basket_now')}');
    } catch (_) {
      return null;
    }
  }

  static Future<BasketEvent> addEvent({
    required String matchId,
    required String teamId,
    String? playerId,
    required String type,
    required int quarter,
  }) async {
    final r = await _sb
        .from('basket_match_events')
        .insert({
          'match_id': matchId,
          'team_id': teamId,
          'player_id': playerId,
          'event_type': type,
          'quarter': quarter,
        })
        .select('id, team_id, player_id, event_type, quarter, created_at')
        .single();
    return BasketEvent.fromMap(r);
  }

  static Future<void> deleteEvent(String id) async {
    await _sb.from('basket_match_events').delete().eq('id', id);
  }

  /// Maç durumu: 'live' (başladı) ya da 'finished' (bitti).
  static Future<void> setMatchStatus(String matchId, String status) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _sb
        .from('matches')
        .update({
          'status': status,
          if (status == 'live') 'kickoff_at': now,
          'is_completed': status == 'finished',
        })
        .eq('id', matchId);
  }

  static Future<Map<String, BasketTeam>> teams(Iterable<String> ids) async {
    final list = ids.where((e) => e.isNotEmpty).toSet().toList();
    if (list.isEmpty) return {};
    final rows = await _sb
        .from('teams')
        .select('id, name, short_name, logo_url, first_color, second_color')
        .inFilter('id', list);
    return {for (final r in rows) r['id'].toString(): BasketTeam.fromMap(r)};
  }

  /// Oyuncu bir basketbol turnuvasının kadrosundaysa son sezonundaki
  /// basketbolcu bilgisi (kart için); değilse null.
  static Future<BasketPlayer?> basketPlayerById(String playerId) async {
    final id = playerId.trim();
    if (id.isEmpty || !BasketballGate.on) return null;
    try {
      final rows = await _sb
          .from('season_team_players')
          .select(
            'team_id, jersey_number, '
            'seasons!inner(start_date, leagues!inner(sport)), '
            'players(id, name, surname, photo_url, height)',
          )
          .eq('player_id', id)
          .eq('seasons.leagues.sport', 'basketball');
      Map<String, dynamic>? best;
      var bestDate = '';
      for (final r in rows) {
        final s = r['seasons'];
        final d = s is Map ? '${s['start_date'] ?? ''}' : '';
        if (best == null || d.compareTo(bestDate) > 0) {
          best = r;
          bestDate = d;
        }
      }
      final p = best?['players'];
      if (best == null || p is! Map) return null;
      final pos = await basketPositions([id]);
      return BasketPlayer(
        id: id,
        teamId: best['team_id'].toString(),
        name: (p['name'] ?? '').toString(),
        surname: (p['surname'] ?? '').toString(),
        jersey: int.tryParse('${best['jersey_number'] ?? ''}'),
        position: pos[id],
        photoUrl: p['photo_url']?.toString(),
        height: (p['height'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Sezon kadrosu (aktif), takım bazında forma numarasına göre.
  static Future<List<BasketPlayer>> roster(
    String seasonId,
    Iterable<String> teamIds,
  ) async {
    final rows = await _sb
        .from('season_team_players')
        .select(
          'team_id, jersey_number, '
          'players(id, name, surname, main_position, photo_url, height)',
        )
        .eq('season_id', seasonId)
        .eq('is_active', true)
        .inFilter('team_id', teamIds.toList());
    final list = <BasketPlayer>[];
    for (final r in rows) {
      final p = r['players'];
      if (p is! Map) continue;
      list.add(
        BasketPlayer(
          id: p['id'].toString(),
          teamId: r['team_id'].toString(),
          name: (p['name'] ?? '').toString(),
          surname: (p['surname'] ?? '').toString(),
          jersey: int.tryParse('${r['jersey_number'] ?? ''}'),
          position: p['main_position']?.toString(),
          photoUrl: p['photo_url']?.toString(),
          height: (p['height'] as num?)?.toInt(),
        ),
      );
    }
    // Basketbol mevkisi ayrı tablodan (futbol mevkisi players'ta kalır).
    final pos = await basketPositions([for (final p in list) p.id]);
    final out = [
      for (final p in list)
        BasketPlayer(
          id: p.id,
          teamId: p.teamId,
          name: p.name,
          surname: p.surname,
          jersey: p.jersey,
          position:
              pos[p.id] ?? (BasketPos.isBasket(p.position) ? p.position : null),
          photoUrl: p.photoUrl,
          height: p.height,
        ),
    ]..sort((a, b) => (a.jersey ?? 999).compareTo(b.jersey ?? 999));
    return out;
  }

  /// Oyuncuların basketbol mevkileri (basket_player_info).
  static Future<Map<String, String>> basketPositions(List<String> ids) async {
    if (ids.isEmpty) return {};
    final rows = await _sb
        .from('basket_player_info')
        .select('player_id, position')
        .inFilter('player_id', ids);
    return {
      for (final r in rows)
        if (r['position'] != null)
          r['player_id'].toString(): r['position'].toString(),
    };
  }

  static Future<void> saveBasketPosition(String playerId, String? pos) async {
    await _sb.from('basket_player_info').upsert({
      'player_id': playerId,
      'position': BasketPos.isBasket(pos) ? pos : null,
    });
  }

  static final _seasonSport = <String, bool>{};

  /// Sezon basketbol turnuvasının mı? Kapı kapalıyken sorgu yok (false).
  static Future<bool> isBasketballSeason(String? seasonId) async {
    final id = (seasonId ?? '').trim();
    if (id.isEmpty || !BasketballGate.on) return false;
    final hit = _seasonSport[id];
    if (hit != null) return hit;
    try {
      final r = await _sb
          .from('seasons')
          .select('leagues(sport)')
          .eq('id', id)
          .maybeSingle();
      final v = (r?['leagues'] as Map?)?['sport'] == 'basketball';
      _seasonSport[id] = v;
      return v;
    } catch (_) {
      return false;
    }
  }

  /// Puan durumu (grup): yalnız biten maçlar. Kurallar sezondan.
  static Future<List<BasketStandingRow>> standings({
    required String seasonId,
    required String groupId,
  }) async {
    final res = await Future.wait(<Future<dynamic>>[
      rules(seasonId),
      _sb
          .from('season_teams')
          .select('team_id')
          .eq('season_id', seasonId)
          .eq('group_id', groupId),
      _sb
          .from('matches')
          .select(
            'home_team_id, away_team_id, home_score, away_score, '
            'match_date, match_time',
          )
          .eq('season_id', seasonId)
          .eq('group_id', groupId)
          .eq('status', 'finished')
          .isFilter('deleted_at', null)
          .order('match_date')
          .order('match_time'),
    ]);
    final r = res[0] as BasketRules;
    final teamIds = [for (final x in res[1] as List) x['team_id'].toString()];
    final matches = (res[2] as List).cast<Map<String, dynamic>>();
    final teamMap = await teams(teamIds);
    final rows = {
      for (final id in teamIds)
        if (teamMap[id] != null) id: BasketStandingRow(teamMap[id]!),
    };
    for (final m in matches) {
      final h = rows[m['home_team_id'].toString()];
      final a = rows[m['away_team_id'].toString()];
      final hs = (m['home_score'] as num?)?.toInt();
      final as = (m['away_score'] as num?)?.toInt();
      if (h == null || a == null || hs == null || as == null) continue;
      h
        ..played += 1
        ..pointsFor += hs
        ..pointsAgainst += as;
      a
        ..played += 1
        ..pointsFor += as
        ..pointsAgainst += hs;
      if (hs != as) {
        h.form.add(hs > as);
        a.form.add(as > hs);
      }
      if (hs > as) {
        h
          ..won += 1
          ..points += r.winPoints;
        a
          ..lost += 1
          ..points += r.lossPoints;
      } else if (as > hs) {
        a
          ..won += 1
          ..points += r.winPoints;
        h
          ..lost += 1
          ..points += r.lossPoints;
      }
    }
    return sortStandings(rows.values.toList(), matches, r.tiebreak);
  }

  /// Sıralama: puan; eşitlikte kurala göre ikili averaj (eşit puanlılar
  /// arasındaki maçlar) ya da genel averaj; sonra atılan sayı, ad.
  static List<BasketStandingRow> sortStandings(
    List<BasketStandingRow> rows,
    List<Map<String, dynamic>> matches,
    String tiebreak,
  ) {
    int h2h(BasketStandingRow x, Set<String> tied) {
      var d = 0;
      for (final m in matches) {
        final hId = m['home_team_id'].toString();
        final aId = m['away_team_id'].toString();
        if (!tied.contains(hId) || !tied.contains(aId)) continue;
        final hs = (m['home_score'] as num?)?.toInt() ?? 0;
        final as = (m['away_score'] as num?)?.toInt() ?? 0;
        if (hId == x.team.id) d += hs - as;
        if (aId == x.team.id) d += as - hs;
      }
      return d;
    }

    final tiedOf = <int, Set<String>>{};
    for (final r in rows) {
      (tiedOf[r.points] ??= {}).add(r.team.id);
    }
    rows.sort((a, b) {
      final p = b.points.compareTo(a.points);
      if (p != 0) return p;
      final tied = tiedOf[a.points] ?? const {};
      final hd = h2h(b, tied).compareTo(h2h(a, tied));
      final od = b.diff.compareTo(a.diff);
      if (tiebreak == 'h2h') {
        if (hd != 0) return hd;
        if (od != 0) return od;
      } else {
        if (od != 0) return od;
        if (hd != 0) return hd;
      }
      final f = b.pointsFor.compareTo(a.pointsFor);
      if (f != 0) return f;
      return a.team.name.compareTo(b.team.name);
    });
    return rows;
  }

  /// Sezon liderleri (grup verilirse yalnız o gruptaki takımlar).
  static Future<List<BasketLeaderRow>> leaders({
    required String seasonId,
    String? groupId,
  }) async {
    final res = await Future.wait(<Future<dynamic>>[
      _sb.from('basket_player_season_stats').select().eq('season_id', seasonId),
      if (groupId != null)
        _sb
            .from('season_teams')
            .select('team_id')
            .eq('season_id', seasonId)
            .eq('group_id', groupId),
    ]);
    var stats = (res[0] as List).cast<Map<String, dynamic>>();
    if (groupId != null) {
      final ids = {for (final x in res[1] as List) x['team_id'].toString()};
      stats = [
        for (final s in stats)
          if (ids.contains(s['team_id'].toString())) s,
      ];
    }
    if (stats.isEmpty) return const [];
    final teamIds = {for (final s in stats) s['team_id'].toString()};
    final players = await roster(seasonId, teamIds);
    final byId = {for (final p in players) p.id: p};
    final teamMap = await teams(teamIds);
    int n(dynamic v) => (v as num?)?.toInt() ?? 0;
    return [
      for (final s in stats)
        if (byId[s['player_id'].toString()] != null)
          BasketLeaderRow(
            player: byId[s['player_id'].toString()]!,
            team: teamMap[s['team_id'].toString()],
            games: n(s['games']),
            points: n(s['points']),
            threes: n(s['threes']),
            rebounds: n(s['rebounds']),
            assists: n(s['assists']),
            fouls: n(s['fouls']),
            steals: n(s['steals']),
            blocks: n(s['blocks']),
          ),
    ];
  }

  /// Oyuncunun basketbol sezonları (kart / profil): sezon başına toplam.
  static Future<List<Map<String, dynamic>>> playerSeasons(
    String playerId,
  ) async {
    final rows =
        (await _sb
                .from('basket_player_season_stats')
                .select()
                .eq('player_id', playerId))
            .cast<Map<String, dynamic>>();
    if (rows.isEmpty) return rows;
    // Görünümden gömme (embed) yerine ayrı istek: ilişki çıkarımına güvenme.
    final seasons = await _sb
        .from('seasons')
        .select('id, name, leagues(name)')
        .inFilter(
          'id',
          {for (final r in rows) r['season_id'].toString()}.toList(),
        );
    final byId = {for (final s in seasons) s['id'].toString(): s};
    return [
      for (final r in rows) {...r, 'seasons': byId[r['season_id'].toString()]},
    ];
  }

  /// Oyuncunun maç maç istatistiği (olayı olan maçlar, yeniden eskiye):
  /// maç bilgisi + olay türü sayıları + rakip takım.
  static Future<List<BasketPlayerGame>> playerGames(String playerId) async {
    final ev =
        (await _sb
                .from('basket_match_events')
                .select('match_id, team_id, event_type')
                .eq('player_id', playerId))
            .cast<Map<String, dynamic>>();
    if (ev.isEmpty) return const [];
    final counts = <String, Map<String, int>>{};
    final teamOf = <String, String>{};
    for (final e in ev) {
      final m = '${e['match_id']}';
      final c = counts.putIfAbsent(m, () => {});
      final t = '${e['event_type']}';
      c[t] = (c[t] ?? 0) + 1;
      teamOf[m] = '${e['team_id']}';
    }
    final matches = await _sb
        .from('matches')
        .select(
          'id, match_date, match_time, home_team_id, away_team_id, '
          'home_score, away_score, status',
        )
        .inFilter('id', counts.keys.toList());
    final teamIds = <String>{
      for (final m in matches) ...[
        '${m['home_team_id']}',
        '${m['away_team_id']}',
      ],
    };
    final teams = await _sb
        .from('teams')
        .select('id, name')
        .inFilter('id', teamIds.toList());
    final names = {for (final t in teams) '${t['id']}': '${t['name'] ?? ''}'};
    final list = <BasketPlayerGame>[];
    for (final m in matches) {
      final id = '${m['id']}';
      final mine = teamOf[id] ?? '';
      final home = '${m['home_team_id']}' == mine;
      final opp = home ? '${m['away_team_id']}' : '${m['home_team_id']}';
      final my = (home ? m['home_score'] : m['away_score']) as num?;
      final their = (home ? m['away_score'] : m['home_score']) as num?;
      list.add(
        BasketPlayerGame(
          matchId: id,
          date: DateTime.tryParse('${m['match_date'] ?? ''}'),
          opponent: names[opp] ?? '',
          myScore: my?.toInt(),
          oppScore: their?.toInt(),
          finished: '${m['status']}' == 'finished',
          counts: counts[id] ?? const {},
        ),
      );
    }
    list.sort(
      (a, b) => (b.date ?? DateTime(2000)).compareTo(a.date ?? DateTime(2000)),
    );
    return list;
  }

  /// Takım adı (oyuncu kartı başlığı için).
  static Future<String> teamName(String teamId) async {
    if (teamId.isEmpty) return '';
    final r = await _sb
        .from('teams')
        .select('name')
        .eq('id', teamId)
        .maybeSingle();
    return '${r?['name'] ?? ''}';
  }
}

/// Oyuncunun tek maçtaki istatistiği.
class BasketPlayerGame {
  const BasketPlayerGame({
    required this.matchId,
    required this.date,
    required this.opponent,
    required this.myScore,
    required this.oppScore,
    required this.finished,
    required this.counts,
  });

  final String matchId;
  final DateTime? date;
  final String opponent;
  final int? myScore;
  final int? oppScore;
  final bool finished;
  final Map<String, int> counts;

  int n(String type) => counts[type] ?? 0;
  int nAny(Set<String> types) => types.fold(0, (s, t) => s + n(t));
  int get points =>
      n(BasketEventType.pt1) +
      2 * n(BasketEventType.pt2) +
      3 * n(BasketEventType.pt3);
  int get rebounds => nAny(BasketEventType.rebounds);

  /// G / M / null (oynanmadı ya da skor yok).
  bool? get won => !finished || myScore == null || oppScore == null
      ? null
      : myScore! > oppScore!;
}
