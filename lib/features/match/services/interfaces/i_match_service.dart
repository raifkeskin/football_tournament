import '../../models/fixture_import.dart';
import '../../models/match.dart';
import '../../models/match_media.dart';
import '../../../player/models/player_stats.dart';

abstract class IMatchService {
  Stream<List<MatchModel>> watchMatchesForLeague(String leagueId);

  Stream<List<MatchModel>> watchMatchesByDate({
    required String leagueId,
    required DateTime date,
  });

  Stream<List<MatchModel>> watchFixtureMatches(
    String leagueId,
    int week, {
    String? groupId,
    String? seasonId,
  });

  Future<int?> getFixtureMaxWeek(String leagueId, {String? groupId});

  Stream<MatchModel> watchMatch(String matchId);

  Stream<List<Map<String, dynamic>>> watchInlineMatchEvents(String matchId);

  /// Maçın olaylarını bir kez sunucudan yeniden okutur (açık akışlar yeni
  /// listeyi alır); ör. bitmiş maçta gol listesi skorla tutmuyorsa.
  void refreshMatchEvents(String matchId);

  Future<String> addMatch(MatchModel match);

  Future<void> addMatchEvent(MatchEvent event);

  /// Olayı siler; canlı maçta silinen gol skordan da düşülür.
  Future<void> deleteMatchEvent(String eventId);

  /// Olayın dakikasını düzeltir ([added] uzatma: 45+2'). Gol kesitleri yeni
  /// dakikayla yeniden eşleşir (match_events_link_highlights).
  Future<void> updateEventMinute(
    String eventId, {
    required int minute,
    int? added,
  });

  /// Olayın oyuncusunu, asistini, giren oyuncusunu ve dakikasını düzeltir.
  /// Tür, takım ve skoru etkileyen alanlar değişmez.
  Future<void> updateMatchEvent(MatchEvent event);

  /// Maçın geçerli golleri (dakika sırasıyla, oyuncu adıyla); VAR iptali
  /// için seçilir.
  Future<List<MatchEvent>> fetchGoalEvents(String matchId);

  /// VAR: golü iptal eder (event_type 'goal' → 'goal_cancelled') ya da
  /// iptali geri alır. Skor düzeltmesi ve "VAR: Gol iptal" bildirimi
  /// veritabanı tetikleyicisinde (match_events_var_cancel).
  Future<void> setGoalCancelled(String eventId, {required bool cancelled});

  /// VAR: kırmızı kartı iptal eder ('red_card' → 'red_card_cancelled') ve
  /// karttan doğan cezayı siler.
  Future<void> cancelRedCard(String eventId);

  /// Maç akışını ilerletir: start | end_first_half | start_second_half |
  /// start_extra_time | start_shootout | finish | undo. Saat sunucuda
  /// tutulur (advance_match_phase).
  Future<void> advanceMatchPhase({
    required String matchId,
    required String action,
  });

  /// Penaltı atışı ekler ([home]: ev sahibi mi, [scored]: gol mü); [home]
  /// null ise son atışı geri alır (shootout_kick).
  Future<void> shootoutKick({
    required String matchId,
    required bool? home,
    bool scored = false,
  });

  /// Maçı eleme maçı yapar ([tiebreak]: 'et_pens' | 'pens') ya da lig
  /// maçına döndürür (null).
  Future<void> setMatchKnockout({
    required String matchId,
    required String? tiebreak,
    String? cupName,
    String? cupRound,
  });

  /// Hızlı skor girişinde penaltı skoru; null ikisini de siler.
  Future<void> setPenaltyScore({
    required String matchId,
    required int? home,
    required int? away,
  });

  /// Maçın gözlemcisini atar; null ise kaldırır (admin / turnuva sahibi).
  Future<void> setMatchObserver({
    required String matchId,
    required String? userId,
  });

  /// Gözlemci olarak atanabilecek kayıtlı kullanıcılar.
  Future<List<({String userId, String label})>> listObserverCandidates();

  Future<void> updateMatchPitchName({
    required String matchId,
    required String? pitchName,
  });

  Future<void> addMatchMedia(MatchMediaModel media);

  Stream<List<MatchMediaModel>> watchMatchMedia(String matchId);

  Future<void> updateMatchSchedule({
    required String matchId,
    required String matchDateDb,
    required String matchTime,
    String? pitchId,
    String? pitchName,
    String? refereeName,
  });

  Future<void> updateMatchLineup({
    required String matchId,
    required bool isHome,
    required MatchLineup lineup,
  });

  Future<void> updateMatchFormationState({
    required String matchId,
    String? homeFormation,
    String? awayFormation,
    List<String>? homeOrder,
    List<String>? awayOrder,
  });

  /// Maçı ertelenmiş / iptal ya da yeniden oynanacak (notStarted) yapar.
  /// Ertelemede yeni tarih ([matchDate] YYYY-MM-DD, [matchTime] HH:mm)
  /// girilebilir. Oynanmayan maç puan durumuna ve istatistiğe sayılmaz.
  Future<void> setMatchSchedulingStatus({
    required String matchId,
    required MatchStatus status,
    String? matchDate,
    String? matchTime,

    /// true: tarih ve saat silinir (ertelendi, yeni tarih belirlenmedi).
    bool clearDate = false,

    /// Erteleme nedeni (not 38); erteleme dışında durumlarda temizlenir.
    String? postponeReason,
    String? postponeNote,

    /// Yarıda kalan maç (yalnız iptalde): durduğu dakika ve sebebi; başka
    /// durumlarda ve düz iptalde temizlenir.
    int? abandonedMinute,
    String? abandonReason,
  });

  /// Yarıda kalan maçın kararı (match_abandon_decide): [decision] null →
  /// karar geri alınır; hükmende [winnerId], tekrarda [date]/[time].
  /// Oynanmamış maça yalnız hükmen / çift hükmen. [goalsValid]: hükmen /
  /// çift hükmende sahadaki goller istatistiğe sayılsın mı.
  Future<void> decideAbandonedMatch({
    required String matchId,
    required String? decision,
    String? winnerId,
    String? note,
    String? date,
    String? time,
    bool? goalsValid,
  });

  /// [detailsPending]: olaylar sonradan girilecek ("Maç detayları
  /// işleniyor...").
  Future<void> completeMatchWithScoreAndDefaultEvents({
    required String matchId,
    required int homeScore,
    required int awayScore,
    bool detailsPending = false,
  });

  /// "Maç detayları işleniyor..." ibaresini elle kapatır / açar.
  Future<void> setDetailsPending(String matchId, bool pending);

  Future<void> insertDefaultMatchEvents(String matchId, int duration);

  Stream<List<MatchRosterModel>> watchMatchRosters(
    String matchId,
    String teamId,
  );

  Future<void> updateMatchRoster({
    required String matchId,
    required String leagueId,
    required String seasonId,
    required String teamId,
    required bool isHome,
    required List<MatchRosterModel> rosters,
  });

  Stream<List<PlayerStats>> watchPlayerStats({required String tournamentId});

  Future<void> commitPlayerStatsForCompletedMatch({required String matchId});

  Future<void> importTeamsAndFixture({
    required String tournamentId,
    required List<FixtureImportTeam> teams,
    required List<FixtureImportMatch> matches,
  });

  Future<int> deleteAllMatchesAndEvents();

  Future<Map<String, int>> migrateMatchesTimeTimestampToMatchFields();

  Future<Map<String, int>> normalizeMatchesDocIdsByLeagueWeekHomeTeam();

  // i_match_service.dart içine ekle
  Future<void> deleteMatchMedia(String mediaId);

  Future<bool> hasBroadcast(String matchId);
  Future<String?> getBroadcastUrl(String matchId);
}
