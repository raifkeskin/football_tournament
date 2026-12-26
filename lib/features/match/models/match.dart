import '../utils/minute_label.dart';

import 'dart:convert';

enum MatchStatus { notStarted, live, finished, postponed, cancelled, halftime }

class LineupPlayer {
  const LineupPlayer({required this.playerId, required this.name, this.number});

  final String playerId;
  final String name;
  final String? number;

  factory LineupPlayer.fromMap(Map<String, dynamic> map) {
    return LineupPlayer(
      playerId: map['playerId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      number: map['number']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {'playerId': playerId, 'name': name, 'number': number};
  }
}

class MatchLineup {
  const MatchLineup({required this.starting, required this.subs});

  final List<LineupPlayer> starting;
  final List<LineupPlayer> subs;

  factory MatchLineup.fromMap(Map<String, dynamic> map) {
    final startingRaw = map['starting'];
    final subsRaw = map['subs'];
    final starting = (startingRaw is List)
        ? startingRaw
              .whereType<Map>()
              .map((e) => LineupPlayer.fromMap(Map<String, dynamic>.from(e)))
              .toList()
        : const <LineupPlayer>[];
    final subs = (subsRaw is List)
        ? subsRaw
              .whereType<Map>()
              .map((e) => LineupPlayer.fromMap(Map<String, dynamic>.from(e)))
              .toList()
        : const <LineupPlayer>[];
    return MatchLineup(starting: starting, subs: subs);
  }

  Map<String, dynamic> toMap() {
    return {
      'starting': starting.map((p) => p.toMap()).toList(),
      'subs': subs.map((p) => p.toMap()).toList(),
    };
  }
}

class MatchScorePart {
  const MatchScorePart({required this.home, required this.away});

  final int home;
  final int away;

  factory MatchScorePart.fromMap(Map<String, dynamic> map) {
    int readInt(dynamic v, {int fallback = 0}) {
      if (v == null) return fallback;
      if (v is num) return v.toInt();
      final s = v.toString().replaceAll('\u0000', '').trim();
      return int.tryParse(s) ??
          double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
          fallback;
    }

    return MatchScorePart(
      home: readInt(map['home']),
      away: readInt(map['away']),
    );
  }

  Map<String, dynamic> toMap() => {'home': home, 'away': away};
}

class MatchScore {
  const MatchScore({required this.halfTime, required this.fullTime});

  final MatchScorePart halfTime;
  final MatchScorePart fullTime;

  factory MatchScore.fromMap(Map<String, dynamic> map) {
    final htRaw = map['halfTime'];
    final ftRaw = map['fullTime'];
    final ht = (htRaw is Map)
        ? MatchScorePart.fromMap(Map<String, dynamic>.from(htRaw))
        : const MatchScorePart(home: 0, away: 0);
    final ft = (ftRaw is Map)
        ? MatchScorePart.fromMap(Map<String, dynamic>.from(ftRaw))
        : const MatchScorePart(home: 0, away: 0);
    return MatchScore(halfTime: ht, fullTime: ft);
  }

  Map<String, dynamic> toMap() {
    return {'halfTime': halfTime.toMap(), 'fullTime': fullTime.toMap()};
  }
}

/// Penaltı atışlarında tek atış.
class ShootoutKick {
  const ShootoutKick({required this.home, required this.scored});

  final bool home;
  final bool scored;

  static List<ShootoutKick>? listFrom(dynamic raw) {
    if (raw is String) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return null;
      }
    }
    if (raw is! List) return null;
    return [
      for (final e in raw)
        if (e is Map) ShootoutKick(home: e['t'] == 'h', scored: e['g'] == true),
    ];
  }
}

/// Fikstürde "Erteleme Maçları" sayfasının hafta yerine geçen değeri:
/// yeni tarihi girilmiş, henüz oynanmamış erteleme maçları (was_postponed).
const kMakeUpWeek = 1000;

/// Hafta adı: "5. Hafta" ya da "Erteleme Maçları".
String weekLabel(int week) =>
    week == kMakeUpWeek ? 'Erteleme Maçları' : '$week. Hafta';

class MatchModel {
  final String id;
  final String leagueId;
  final String? firebaseId;
  final String homeTeamId;
  final String awayTeamId;
  final int homeScore;
  final int awayScore;
  final String? matchDate; // YYYY-MM-DD
  final String? matchTime; // HH:mm
  final int? week;
  final String? pitchId;
  final String? pitchName;

  /// Maç bilgisi: hakemin adı (Maçı Düzenle'den girilir).
  final String? refereeName;

  /// Erteleme nedeni (not 38): weather | pitch | team_request | other.
  final String? postponeReason;
  final String? postponeNote;

  /// Ertelenmiş, sonra yeni tarih verilmiş maç ("ERTELEME MAÇI" yazısı).
  final bool wasPostponed;

  /// Yarıda kalan maç: durum 'cancelled' (puan/istatistiğe sayılmaz, eski
  /// sürümler "İptal" görür); durduğu dakika ve sebebi. Skor kayıtta kalır.
  final int? abandonedMinute;
  final String? abandonReason;

  /// Yarıda kalan maçın kararı: null bekliyor | tescil | hukmen |
  /// cift_hukmen | tekrar. Hükmende sahadaki skor [abandonFieldHome]/[Away];
  /// tekrarda yeni maç [abandonReplayId].
  final String? abandonDecision;
  final String? abandonWinnerId;
  final int? abandonFieldHome;
  final int? abandonFieldAway;
  final String? abandonNote;
  final String? abandonReplayId;

  /// Hükmen / çift hükmende sahadaki goller istatistiğe sayılır mı (null:
  /// eski karar, sayılmaz). Çift hükmende geçerliyse saha skoru görünür.
  final bool? abandonGoalsValid;

  /// Hakem listesinden seçilen orta hakem ve yardımcılar (`referees`).
  final String? refereeId;
  final String? assistantReferee1Id;
  final String? assistantReferee2Id;
  final MatchStatus status;
  final int? minute;

  /// Başlama düdüğü ve 2. yarı başlangıcının sunucu saati (maç akışı).
  final DateTime? kickoffAt;
  final DateTime? secondHalfAt;

  /// Maçın gözlemcisi (auth kullanıcı id'si).
  final String? observerId;
  final String seasonId;
  final String? groupId;
  final MatchScore? score;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? homeFormation;
  final String? awayFormation;
  final List<String>? homeOrder;
  final List<String>? awayOrder;

  /// Eleme maçında beraberlik kuralı: null → lig maçı; 'et_pens' → uzatma
  /// sonra penaltı; 'pens' → doğrudan penaltı; 'agg_leg1' → rövanşın
  /// 1. ayağı (berabere biter).
  final String? tiebreak;
  final String? cupName;
  final String? cupRound;

  /// Uzatmanın başladığı an (sunucu saati).
  final DateTime? extraTimeAt;

  /// Penaltı atışları sırasıyla (true: gol); null → atışlar başlamadı.
  final List<ShootoutKick>? shootout;
  final int? homePens;
  final int? awayPens;

  /// Play-Off rövanşında (2. ayak) 1. ayakta bu maçın ev sahibi / deplasman
  /// takımının attığı goller; eşitlik toplam skora göre değerlendirilir.
  final int? playoffCarryH;
  final int? playoffCarryA;

  /// Hızlı skorla bitirildi, olaylar sonradan girilecek ("Maç detayları
  /// işleniyor..."); bu sürede skor gollerden aşağı çekilmez.
  final bool detailsPending;

  MatchModel({
    required this.id,
    required this.leagueId,
    required this.status,
    required this.homeTeamId,
    required this.awayTeamId,
    required this.homeScore,
    required this.awayScore,
    this.matchDate,
    this.matchTime,
    this.week,
    this.pitchId,
    this.pitchName,
    this.refereeName,
    this.postponeReason,
    this.postponeNote,
    this.wasPostponed = false,
    this.abandonedMinute,
    this.abandonReason,
    this.abandonDecision,
    this.abandonWinnerId,
    this.abandonFieldHome,
    this.abandonFieldAway,
    this.abandonNote,
    this.abandonReplayId,
    this.abandonGoalsValid,
    this.refereeId,
    this.assistantReferee1Id,
    this.assistantReferee2Id,
    this.minute,
    this.kickoffAt,
    this.secondHalfAt,
    this.observerId,
    required this.seasonId,
    this.groupId,
    this.firebaseId,
    this.score,
    this.createdAt,
    this.updatedAt,
    this.homeFormation,
    this.awayFormation,
    this.homeOrder,
    this.awayOrder,
    this.tiebreak,
    this.cupName,
    this.cupRound,
    this.extraTimeAt,
    this.shootout,
    this.homePens,
    this.awayPens,
    this.playoffCarryH,
    this.playoffCarryA,
    this.detailsPending = false,
  });

  /// Beraberliğin olmadığı eleme maçı (puan tablosuna sayılmaz).
  bool get isKnockout => tiebreak == 'pens' || tiebreak == 'et_pens';

  /// Eleme maçında eşitlik (rövanşta toplam skor).
  bool get knockoutLevel =>
      homeScore + (playoffCarryH ?? 0) == awayScore + (playoffCarryA ?? 0);

  /// Penaltı atışlarıyla sonuçlanmış ya da atışları süren maç.
  bool get hasPens => homePens != null && awayPens != null;

  /// Sonucu belirleyen taraf: true ev sahibi, false deplasman; berabere ya
  /// da penaltılar sürüyorsa null.
  bool? get homeWins {
    if (homeScore != awayScore) return homeScore > awayScore;
    if (hasPens && homePens != awayPens) return homePens! > awayPens!;
    return null;
  }

  /// Kupa ve tur etiketi ("Şampiyonluk Kupası · Yarı Final").
  String? get cupLabel {
    final parts = [
      (cupName ?? '').trim(),
      (cupRound ?? '').trim(),
    ].where((e) => e.isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Ertelenip yeni bir güne (bugün ya da ileri) alınmış maç. Durum yine
  /// 'postponed'dır (puan/istatistik akışı değişmez); listelerde oynanacak
  /// maç gibi görünür, detayda "Ertelenen Maç" yazar.
  bool get isRescheduled {
    if (status != MatchStatus.postponed) return false;
    final d = DateTime.tryParse((matchDate ?? '').trim());
    if (d == null) return false;
    final now = DateTime.now();
    return !d.isBefore(DateTime(now.year, now.month, now.day));
  }

  /// Ertelenmiş ve henüz yeni tarihi girilmemiş maç (tarih yok ya da eski
  /// tarihte kalmış): esame açılmaz.
  bool get awaitingNewDate => status == MatchStatus.postponed && !isRescheduled;

  /// Listelerde gösterilecek durum: yeni güne alınmış ertelenen maç,
  /// oynanacak maç (notStarted) gibi görünür.
  /// Yarıda kalmış maç (durduğu dakika girilmiş; kararı ne olursa olsun)
  /// ya da oynanmadan hükmen / çift hükmen kararı verilmiş maç.
  bool get isAbandoned => abandonedMinute != null || abandonDecision != null;

  /// Oynanmadan karar verilmiş maç (ertelenen maça hükmen, ligden çekilme).
  bool get decidedUnplayed =>
      abandonedMinute == null && abandonDecision != null;

  /// Yarıda kalmış, kararı bekleyen maç (puan/istatistiğe sayılmaz).
  bool get abandonPending => isAbandoned && abandonDecision == null;

  /// Yarıda kalan maçta skor görünür mü (bekleyen, tescil, hükmen).
  bool get abandonScoreVisible =>
      isAbandoned &&
      (abandonDecision == null ||
          abandonDecision == 'tescil' ||
          abandonDecision == 'hukmen' ||
          (abandonDecision == 'cift_hukmen' && abandonGoalsValid == true));

  /// Kart/fikstür için kısa etiket (tescilde null: MS yazar).
  String? get abandonTag => !isAbandoned
      ? null
      : switch (abandonDecision) {
          null => "YK $abandonedMinute'",
          'hukmen' => 'HÜK',
          'cift_hukmen' => 'ÇH',
          'tekrar' => 'TKR',
          _ => null,
        };

  /// Maç detayı için karar cümlesi ([home]/[away]: takım adları).
  String abandonDecisionText(String home, String away) {
    final field = abandonDecision == 'hukmen' && abandonedMinute != null
        ? ' · sahada ${abandonFieldHome ?? 0}–${abandonFieldAway ?? 0}'
        : '';
    return switch (abandonDecision) {
      null => 'Karar bekleniyor',
      'tescil' => 'Karar: skor tescil edildi ($homeScore–$awayScore)',
      'hukmen' =>
        'Karar: ${abandonWinnerId == awayTeamId ? away : home} hükmen galip '
            '($homeScore–$awayScore)$field',
      'cift_hukmen' =>
        abandonGoalsValid == true
            ? 'Karar: iki takım da hükmen mağlup (puan yok; goller geçerli, '
                  'sahada $homeScore–$awayScore)'
            : 'Karar: iki takım da hükmen mağlup (0–3)',
      'tekrar' => 'Karar: maç yeniden oynanacak',
      _ => '',
    };
  }

  MatchStatus get displayStatus =>
      isRescheduled ? MatchStatus.notStarted : status;

  factory MatchModel.fromMap(Map<String, dynamic> map, String id) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];

    final rawMatchDate =
        v('matchDate', 'match_date') ?? v('dateString', 'date_string');
    DateTime? legacyTs;
    String? matchDateStr;
    if (rawMatchDate is DateTime) {
      legacyTs = rawMatchDate;
      matchDateStr =
          "${legacyTs.year}-${legacyTs.month.toString().padLeft(2, '0')}-${legacyTs.day.toString().padLeft(2, '0')}";
    } else if (rawMatchDate is String) {
      final s = rawMatchDate.trim();
      if (s.isEmpty) {
        matchDateStr = null;
      } else {
        final dt = DateTime.tryParse(s);
        if (dt != null) {
          matchDateStr =
              "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
          legacyTs = legacyTs ?? dt;
        } else {
          matchDateStr = s;
        }
      }
    } else if (rawMatchDate != null) {
      final s = rawMatchDate.toString().trim();
      matchDateStr = s.isEmpty ? null : s;
    }
    int? readScore(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v.trim());
      return null;
    }

    int readInt(dynamic v, {int fallback = 0}) {
      if (v == null) return fallback;
      if (v is num) return v.toInt();
      final s = v.toString().replaceAll('\u0000', '').trim();
      return int.tryParse(s) ??
          double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
          fallback;
    }

    MatchScore? readScoreObject() {
      final sRaw = map['score_json'] ?? map['scoreJson'] ?? map['score'];
      if (sRaw is Map) {
        return MatchScore.fromMap(Map<String, dynamic>.from(sRaw));
      }
      if (sRaw is String) {
        final str = sRaw.trim();
        if (str.isNotEmpty) {
          try {
            final decoded = jsonDecode(str);
            if (decoded is Map) {
              return MatchScore.fromMap(Map<String, dynamic>.from(decoded));
            }
          } catch (_) {}
        }
      }
      final htHome = readInt(map['halfTimeHomeScore']);
      final htAway = readInt(map['halfTimeAwayScore']);
      return MatchScore(
        halfTime: MatchScorePart(home: htHome, away: htAway),
        fullTime: MatchScorePart(
          home: readInt(map['homeScore']),
          away: readInt(map['awayScore']),
        ),
      );
    }

    final legacyDateString = (map['dateString'] ?? '').toString().trim();
    if ((matchDateStr ?? '').isEmpty && legacyDateString.isNotEmpty) {
      matchDateStr = legacyDateString;
    }

    String? matchTimeStr;
    final rawMatchTime = (v('matchTime', 'match_time') ?? '').toString().trim();
    if (rawMatchTime.isNotEmpty) {
      matchTimeStr = rawMatchTime;
    } else {
      final legacyTime = (v('time', 'time') ?? '').toString().trim();
      if (legacyTime.isNotEmpty) {
        matchTimeStr = legacyTime;
      } else if (legacyTs != null) {
        matchTimeStr =
            "${legacyTs.hour.toString().padLeft(2, '0')}:${legacyTs.minute.toString().padLeft(2, '0')}";
      }
    }

    final pitchIdRaw = (v('pitchId', 'pitch_id') ?? '').toString().trim();
    final pitchNameRaw = (v('pitchName', 'pitch_name') ?? '').toString().trim();
    final refereeRaw = (v('refereeName', 'referee_name') ?? '')
        .toString()
        .trim();

    final rawStatus = (v('status', 'status') ?? '').toString().trim();
    final resolvedStatus = MatchStatus.values.firstWhere(
      (e) => e.name == (rawStatus.isEmpty ? 'notStarted' : rawStatus),
      orElse: () => MatchStatus.notStarted,
    );

    DateTime? readDate(dynamic value) {
      if (value is DateTime) return value;
      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    String? idOrNull(dynamic value) {
      final t = (value ?? '').toString().trim();
      return t.isEmpty || t == 'null' ? null : t;
    }

    List<String>? readStringList(dynamic value) {
      if (value == null) return null;
      if (value is List) {
        return value.map((e) => e.toString()).toList();
      }
      return null;
    }

    return MatchModel(
      id: id,
      leagueId: (map['leagueId'] ?? map['league_id'] ?? '').toString(),
      firebaseId:
          (v('firebaseId', 'firebase_id') ?? '').toString().trim().isEmpty
          ? null
          : (v('firebaseId', 'firebase_id') ?? '').toString().trim(),
      homeTeamId: (v('homeTeamId', 'home_team_id') ?? '').toString(),
      awayTeamId: (v('awayTeamId', 'away_team_id') ?? '').toString(),
      homeScore: readInt(v('homeScore', 'home_score')),
      awayScore: readInt(v('awayScore', 'away_score')),
      matchDate: (matchDateStr ?? '').trim().isEmpty ? null : matchDateStr,
      matchTime: (matchTimeStr ?? '').trim().isEmpty ? null : matchTimeStr,
      week: readScore(v('week', 'week')),
      pitchId: pitchIdRaw.isEmpty ? null : pitchIdRaw,
      pitchName: pitchNameRaw.isEmpty ? null : pitchNameRaw,
      refereeName: refereeRaw.isEmpty ? null : refereeRaw,
      postponeReason:
          (v('postponeReason', 'postpone_reason') ?? '').toString().isEmpty
          ? null
          : v('postponeReason', 'postpone_reason').toString(),
      postponeNote:
          (v('postponeNote', 'postpone_note') ?? '').toString().trim().isEmpty
          ? null
          : v('postponeNote', 'postpone_note').toString().trim(),
      wasPostponed: v('wasPostponed', 'was_postponed') == true,
      abandonedMinute: readScore(v('abandonedMinute', 'abandoned_minute')),
      abandonReason:
          (v('abandonReason', 'abandon_reason') ?? '').toString().trim().isEmpty
          ? null
          : v('abandonReason', 'abandon_reason').toString().trim(),
      abandonDecision: idOrNull(v('abandonDecision', 'abandon_decision')),
      abandonWinnerId: idOrNull(v('abandonWinnerId', 'abandon_winner_id')),
      abandonFieldHome: readScore(v('abandonFieldHome', 'abandon_field_home')),
      abandonFieldAway: readScore(v('abandonFieldAway', 'abandon_field_away')),
      abandonNote: idOrNull(v('abandonNote', 'abandon_note')),
      abandonReplayId: idOrNull(v('abandonReplayId', 'abandon_replay_id')),
      abandonGoalsValid: switch (v(
        'abandonGoalsValid',
        'abandon_goals_valid',
      )) {
        final bool b => b,
        _ => null,
      },
      refereeId: idOrNull(v('refereeId', 'referee_id')),
      assistantReferee1Id: idOrNull(
        v('assistantReferee1Id', 'assistant_referee1_id'),
      ),
      assistantReferee2Id: idOrNull(
        v('assistantReferee2Id', 'assistant_referee2_id'),
      ),
      status: resolvedStatus,
      minute: readScore(v('minute', 'minute')),
      kickoffAt: readDate(v('kickoffAt', 'kickoff_at'))?.toUtc(),
      secondHalfAt: readDate(v('secondHalfAt', 'second_half_at'))?.toUtc(),
      observerId:
          (v('observerId', 'observer_id') ?? '').toString().trim().isEmpty
          ? null
          : (v('observerId', 'observer_id') ?? '').toString().trim(),
      seasonId: (map['seasonId'] ?? map['season_id'] ?? '').toString(),
      groupId: (v('groupId', 'group_id') ?? '').toString().trim().isEmpty
          ? null
          : (v('groupId', 'group_id') ?? '').toString().trim(),
      score: readScoreObject(),
      createdAt: readDate(v('createdAt', 'created_at')),
      updatedAt: readDate(v('updatedAt', 'updated_at')),
      homeFormation: v('homeFormation', 'home_formation')?.toString(),
      awayFormation: v('awayFormation', 'away_formation')?.toString(),
      homeOrder: readStringList(v('homeOrder', 'home_order')),
      awayOrder: readStringList(v('awayOrder', 'away_order')),
      tiebreak: switch (v('tiebreak', 'tiebreak')?.toString()) {
        'pens' => 'pens',
        'et_pens' => 'et_pens',
        // Play-Off rövanşının 1. ayağı: berabere biter, puan tablosuna girmez.
        'agg_leg1' => 'agg_leg1',
        _ => null,
      },
      cupName: v('cupName', 'cup_name')?.toString(),
      cupRound: v('cupRound', 'cup_round')?.toString(),
      extraTimeAt: readDate(v('extraTimeAt', 'extra_time_at'))?.toUtc(),
      shootout: ShootoutKick.listFrom(map['shootout']),
      homePens: readScore(v('homePens', 'home_pens')),
      awayPens: readScore(v('awayPens', 'away_pens')),
      playoffCarryH: readScore(v('playoffCarryH', 'playoff_carry_h')),
      playoffCarryA: readScore(v('playoffCarryA', 'playoff_carry_a')),
      detailsPending: v('detailsPending', 'details_pending') == true,
    );
  }

  Map<String, dynamic> toMap({bool snakeCase = false}) {
    final dateStr = (matchDate ?? '').trim();
    final timeStr = (matchTime ?? '').trim();
    final computedScore =
        (score ??
                MatchScore(
                  halfTime: const MatchScorePart(home: 0, away: 0),
                  fullTime: MatchScorePart(home: homeScore, away: awayScore),
                ))
            .toMap();

    final base = <String, dynamic>{};
    if (!snakeCase) {
      base.addAll({
        'leagueId': leagueId,
        'firebaseId': firebaseId,
        'homeTeamId': homeTeamId,
        'awayTeamId': awayTeamId,
        'homeScore': homeScore,
        'awayScore': awayScore,
        'scoreJson': computedScore,
        'matchDate': dateStr.isEmpty ? null : dateStr,
        'matchTime': timeStr.isEmpty ? null : timeStr,
        'week': week,
        'pitchId': pitchId,
        'pitchName': pitchName,
        'refereeName': refereeName,
        'refereeId': refereeId,
        'assistantReferee1Id': assistantReferee1Id,
        'assistantReferee2Id': assistantReferee2Id,
        'status': status.name,
        'minute': minute,
        'seasonId': seasonId,
        'groupId': groupId,
        'createdAt': createdAt?.toIso8601String(),
        'updatedAt': updatedAt?.toIso8601String(),
      });
    } else {
      base.addAll({
        // Yalnızca Supabase `matches` tablosunda gerçekten var olan kolonlar.
        // firebase_id, pitch_name, minute ve score_json kolonları tabloda
        // yok; gönderilirse INSERT tamamen başarısız olur.
        if (id.trim().isNotEmpty) 'id': id.trim(),
        'league_id': leagueId.trim().isEmpty ? null : leagueId.trim(),
        'home_team_id': homeTeamId,
        'away_team_id': awayTeamId,
        'season_id': seasonId.trim().isEmpty ? null : seasonId.trim(),
        'group_id': (groupId ?? '').trim().isEmpty ? null : groupId!.trim(),
        'pitch_id': (pitchId ?? '').trim().isEmpty ? null : pitchId!.trim(),
        'week': week,
        'match_date': dateStr.isEmpty ? null : dateStr,
        'match_time': timeStr.isEmpty ? null : timeStr,
        'status': status.name,
        'home_score': homeScore,
        'away_score': awayScore,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      });
    }
    return base;
  }
}

class MatchEvent {
  final String id;
  final String matchId;
  final String teamId;
  final String eventType;

  /// Dakika tutulmayan sezonda (halısaha) null.
  final int? minute;

  /// Uzatma dakikası (30+2' → minute 30, addedMinute 2); yoksa null.
  final int? addedMinute;
  final String eventName;
  final String? playerId;
  final String? assistPlayerId;
  final String? subInPlayerId;
  final bool isOwnGoal;
  final bool isPenalty;

  MatchEvent({
    required this.id,
    required this.matchId,
    String? seasonId,
    String? leagueId,
    required this.teamId,
    required this.eventType,
    this.minute,
    this.addedMinute,
    required this.eventName,
    this.playerId,
    this.assistPlayerId,
    this.subInPlayerId,
    this.isOwnGoal = false,
    this.isPenalty = false,
  });

  factory MatchEvent.fromMap(Map<String, dynamic> map, String id) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];

    final rawMinute = v('minute', 'minute');
    int? minute;
    if (rawMinute is num) {
      minute = rawMinute.toInt();
    } else if (rawMinute is String) {
      minute =
          int.tryParse(rawMinute.trim()) ??
          double.tryParse(rawMinute.replaceAll(',', '.'))?.toInt();
    }
    return MatchEvent(
      id: id,
      matchId: (v('matchId', 'match_id') ?? '').toString(),
      seasonId:
          (v('seasonId', 'season_id') ?? v('tournamentId', 'season_id') ?? '')
              .toString()
              .trim(),
      eventName: (v('playerName', 'player_name') ?? '').toString(),
      playerId: (v('playerId', 'player_id'))?.toString(),
      assistPlayerId: (v('assistPlayerId', 'assist_player_id'))?.toString(),
      subInPlayerId: (v('subInPlayerId', 'sub_in_player_id'))?.toString(),
      eventType: (v('eventType', 'event_type') ?? '').toString(),
      minute: minute,
      addedMinute: readAddedMinute(map),
      teamId: (v('teamId', 'team_id') ?? '').toString(),
      isOwnGoal: (v('isOwnGoal', 'is_own_goal') as bool?) ?? false,
      isPenalty: (v('isPenalty', 'is_penalty') as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap({bool snakeCase = false}) {
    if (!snakeCase) {
      return {
        'matchId': matchId,
        'teamId': teamId,
        'eventType': eventType,
        'playerName': eventName,
        'playerId': playerId,
        'assistPlayerId': assistPlayerId,
        'subInPlayerId': subInPlayerId,
        'minute': minute,
        'isOwnGoal': isOwnGoal,
        'isPenalty': isPenalty,
      };
    }
    return {
      'match_id': matchId,
      'team_id': teamId,
      'player_id': playerId,
      'assist_player_id': assistPlayerId,
      'sub_in_player_id': subInPlayerId,
      'event_type': eventType,
      // match_events tablosunda player_name kolonu yok; oyuncu adı okurken
      // player_id üzerinden players tablosundan bulunur.
      'minute': minute,
      // Yalnız uzatmada gönderilir (eski kayıtlar etkilenmez).
      if (addedMinute != null) 'added_minute': addedMinute,
      'is_own_goal': isOwnGoal,
      // Yalnız penaltıda gönderilir; kolon yokken diğer olaylar etkilenmez.
      if (isPenalty) 'is_penalty': true,
    };
  }
}

class GroupModel {
  final String id;
  final String seasonId;
  final String name;

  /// Grubun bölgesi (season_regions); bölgesiz gruplarda null.
  final String? regionId;

  GroupModel({
    required this.id,
    required this.seasonId,
    required this.name,
    this.regionId,
  });

  factory GroupModel.fromMap(Map<String, dynamic> map, String id) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];
    return GroupModel(
      id: id,
      seasonId: (v('seasonId', 'season_id') ?? '').toString(),
      name: (v('name', 'name') ?? '').toString(),
      regionId: v('regionId', 'region_id')?.toString(),
    );
  }

  Map<String, dynamic> toMap({bool snakeCase = false}) {
    if (!snakeCase) {
      return {'seasonId': seasonId, 'name': name};
    }
    return {'season_id': seasonId, 'name': name};
  }
}

class PlayerModel {
  const PlayerModel({
    required this.id,
    required this.name,
    this.phone,
    this.nationalId,
    this.birthDate,
    this.mainPosition,
    this.position,
    this.preferredFoot,
    this.height,
    this.weight,
    this.photoUrl,
    this.number,
    this.teamId,
    this.tournamentId,
    this.suspendedMatches = 0,
  });

  final String id;
  final String name;
  final String? phone;
  final String? nationalId;
  final String? birthDate;
  final String? mainPosition;
  final String? position;
  final String? preferredFoot;
  final int? height;
  final int? weight;
  final String? photoUrl;
  final String? number;
  final String? teamId;
  final String? tournamentId;
  final int suspendedMatches;

  factory PlayerModel.fromMap(Map<String, dynamic> map, String id) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];

    String? normalizeBirthDate(dynamic value) {
      if (value == null) return null;
      if (value is DateTime) {
        final dd = value.day.toString().padLeft(2, '0');
        final mm = value.month.toString().padLeft(2, '0');
        final yyyy = value.year.toString().padLeft(4, '0');
        return '$dd/$mm/$yyyy';
      }
      final s = value.toString().replaceAll('\u0000', '').trim();
      if (s.isEmpty) return null;
      final m = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$').firstMatch(s);
      if (m != null) {
        final dd = m.group(1)!.padLeft(2, '0');
        final mm = m.group(2)!.padLeft(2, '0');
        final yyyy = m.group(3)!.padLeft(4, '0');
        return '$dd/$mm/$yyyy';
      }
      final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
      if (iso != null) {
        final yyyy = iso.group(1)!;
        final mm = iso.group(2)!;
        final dd = iso.group(3)!;
        return '$dd/$mm/$yyyy';
      }
      return null;
    }

    final isRoster =
        (v('leagueId', 'league_id') ??
            v('playerPhone', 'player_phone') ??
            v('teamId', 'team_id')) !=
        null;
    final phoneRaw =
        (v('playerPhone', 'player_phone') ??
                v('phone', 'phone') ??
                v('playerId', 'player_id') ??
                id)
            .toString()
            .trim();
    final phone = phoneRaw.isEmpty ? null : phoneRaw;
    final name = (v('playerName', 'player_name') ?? v('name', 'name') ?? '')
        .toString()
        .trim();
    // Herkese açık alan doğum yılıdır (birth_year); tam tarih yalnız admine
    // ve oyuncunun kendisine gelir. Yıl geldiyse birthDate "1989" olur.
    final birthDate =
        normalizeBirthDate(v('birthDate', 'birth_date')) ??
        (v('birthYear', 'birth_year') as num?)?.toInt().toString();
    final mainPosition = (v('mainPosition', 'main_position') as String?)
        ?.trim();
    final position =
        (v('subPosition', 'sub_position') ?? v('position', 'position'))
            ?.toString()
            .trim();
    final preferredFoot = (v('preferredFoot', 'preferred_foot') as String?)
        ?.trim();
    final nationalId = (v('nationalId', 'national_id'))?.toString().trim();
    final photoUrl = (v('photoUrl', 'photo_url') as String?)?.trim();
    int readInt(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toInt();
      final s = v.toString().replaceAll('\u0000', '').trim();
      return int.tryParse(s) ??
          double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
          0;
    }

    int? readNullableInt(dynamic v) {
      if (v == null) return null;
      final n = readInt(v);
      return n == 0 ? null : n;
    }

    final height = readNullableInt(v('height', 'height'));
    final weight = readNullableInt(v('weight', 'weight'));

    final suspendedMatches = readInt(
      v('suspendedMatches', 'suspended_matches'),
    );

    final numberRaw =
        (v('jerseyNumber', 'jersey_number') ?? v('number', 'number'))
            ?.toString()
            .trim();
    final number = (numberRaw ?? '').isEmpty ? null : numberRaw;

    if (isRoster) {
      final tournamentId = (v('leagueId', 'league_id') ?? '').toString().trim();
      final teamId = (v('teamId', 'team_id') ?? '').toString().trim();
      return PlayerModel(
        id: id,
        name: name,
        phone: phone,
        nationalId: (nationalId ?? '').isEmpty ? null : nationalId,
        number: number,
        birthDate: birthDate,
        mainPosition: mainPosition,
        position: (position ?? '').isEmpty ? null : position,
        preferredFoot: preferredFoot,
        height: height,
        weight: weight,
        photoUrl: photoUrl,
        teamId: teamId.isEmpty ? null : teamId,
        tournamentId: tournamentId.isEmpty ? null : tournamentId,
        suspendedMatches: suspendedMatches,
      );
    }

    return PlayerModel(
      id: id,
      name: name,
      phone: phone,
      nationalId: (nationalId ?? '').isEmpty ? null : nationalId,
      birthDate: birthDate,
      mainPosition: mainPosition,
      position: (position ?? '').isEmpty ? null : position,
      preferredFoot: preferredFoot,
      height: height,
      weight: weight,
      photoUrl: photoUrl,
      suspendedMatches: suspendedMatches,
    );
  }

  Map<String, dynamic> toPlayerIdentityMap() {
    return {
      'name': name,
      'nationalId': nationalId,
      'birthDate': birthDate,
      'mainPosition': mainPosition,
      'preferredFoot': preferredFoot,
      'height': height,
      'weight': weight,
    };
  }

  Map<String, dynamic> toPlayerIdentityMapDb({bool snakeCase = false}) {
    if (!snakeCase) return toPlayerIdentityMap();
    return {
      'name': name,
      'birth_date': birthDate,
      'main_position': mainPosition,
    };
  }

  Map<String, dynamic> toRosterMap({bool snakeCase = false}) {
    if (!snakeCase) {
      return {
        'tournamentId': tournamentId,
        'teamId': teamId,
        'playerPhone': phone,
        'playerName': name,
        'jerseyNumber': number,
      };
    }
    return {
      'league_id': tournamentId,
      'team_id': teamId,
      'player_phone': phone,
      'player_name': name,
      'jersey_number': number,
    };
  }
}

class MatchRosterModel {
  final String id;
  final String matchId;
  final String leagueId;
  final String seasonId;
  final String teamId;
  final String playerId; // phone
  final bool isHome;
  final bool isStarting;
  final String? jerseyNumber;
  final bool isCaptain;

  /// Diziliş sekmesinde oyuncunun saha sırası (match_rosters.pos_x).
  final int? slot;

  /// Esamedeki sıra (match_rosters.list_order); eski kayıtlarda null.
  final int? listOrder;
  final PlayerModel? playerInfo;

  const MatchRosterModel({
    required this.id,
    required this.matchId,
    required this.leagueId,
    required this.seasonId,
    required this.teamId,
    required this.playerId,
    required this.isHome,
    required this.isStarting,
    this.jerseyNumber,
    this.isCaptain = false,
    this.slot,
    this.listOrder,
    this.playerInfo,
  });

  factory MatchRosterModel.fromMap(
    Map<String, dynamic> map,
    String id, {
    PlayerModel? playerInfo,
  }) {
    return MatchRosterModel(
      id: id,
      matchId: (map['match_id'] ?? '').toString(),
      leagueId: (map['league_id'] ?? '').toString(),
      seasonId: (map['season_id'] ?? '').toString(),
      teamId: (map['team_id'] ?? '').toString(),
      playerId: (map['player_id'] ?? '').toString(),
      isHome: map['is_home'] == true,
      isStarting: map['is_starting'] == true,
      jerseyNumber: map['jersey_number']?.toString(),
      isCaptain: map['is_captain'] == true,
      slot: (map['pos_x'] as num?)?.toInt(),
      listOrder: (map['list_order'] as num?)?.toInt(),
      playerInfo: playerInfo,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'match_id': matchId,
      'league_id': leagueId,
      'team_id': teamId,
      'player_id': playerId,
      'is_home': isHome,
      'is_starting': isStarting,
      'jersey_number': jerseyNumber,
    };
  }
}
