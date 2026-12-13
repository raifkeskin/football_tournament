import '../../../player/models/award.dart';
import '../../models/league.dart';
import '../../models/league_extras.dart';
import '../../../match/models/match.dart';

abstract class ILeagueService {
  Stream<List<League>> watchLeagues();

  Stream<League?> watchLeagueById(String leagueId);

  Stream<String> watchLeagueName(String leagueId);

  Future<String> addLeague(League league);

  Future<void> updateLeague(League league);

  Future<void> deleteLeagueCascade(String leagueId);

  Future<void> setDefaultLeague({required String leagueId});

  Future<void> setLeagueDefaultFlag({
    required String leagueId,
    required bool isDefault,
  });

  Stream<List<GroupModel>> watchGroups(String leagueId);

  Future<void> addGroup(GroupModel group);

  Future<void> deleteGroupCascade(String groupId);

  Future<List<String>> listPitchesOnce();

  Stream<List<Pitch>> watchPitches();

  Future<void> addPitch({
    required String name,
    String? city,
    String? country,
    String? location,
    String? photoUrl,
  });

  Future<void> updatePitch({
    required String pitchId,
    required String name,
    String? city,
    String? country,
    String? location,
    String? photoUrl,
  });

  Future<void> deletePitch(String pitchId);

  Stream<List<NewsItem>> watchNews({
    required String tournamentId,
    bool includeUnpublished = false,
  });

  /// Haberler akışı: yayındaki haberler, en yeni önce. [seasonId] verilirse
  /// o sezon, yoksa [leagueId] turnuvası, ikisi de boşsa tümü.
  /// Giriş yapılmışsa her haberde [NewsItem.likedByMe] dolu gelir.
  /// [pending]: yayın yerine onay bekleyen otomatik haberler.
  Stream<List<NewsItem>> watchNewsFeed({
    String? leagueId,
    String? seasonId,
    bool pending = false,
  });

  /// Yönetim listesi "Tümü": verilen turnuvaların tüm haberleri (taslak ve
  /// süresi dolmuşlar dahil), en yeni üstte.
  Stream<List<NewsItem>> watchNewsForLeagues(Set<String> leagueIds);

  Future<void> setNewsLike({required String newsId, required bool liked});

  /// Haberin manşetini ve metnini değiştirir; boş = kurallarla yazılana dön.
  Future<void> setNewsHeadline({
    required String newsId,
    String? headline,
    String? article,
    List<String>? imageUrls,
  });

  /// Haber sezona yazılır: [seasonId] yoksa bölgenin sezonu, o da yoksa
  /// turnuvanın aktif sezonu.
  /// Eklenen haberin kimliği.
  Future<String?> addNews({
    required String tournamentId,
    String? seasonId,
    required String content,
    List<String> imageUrls = const [],
    bool isPublished = true,
    DateTime? publishUntil,
    String? regionId,
    String? linkUrl,
    String? headline,
    String? kicker,
    String? sponsorId,
  });

  Future<void> setNewsPublished({
    required String newsId,
    required bool isPublished,
  });

  /// [imageUrl] null ise fotoğraf, [publishUntil] null ise süre, [regionId]
  /// null ise bölge kaldırılır.
  Future<void> updateNews({
    required String newsId,
    required String content,
    List<String> imageUrls = const [],
    DateTime? publishUntil,
    String? regionId,
    String? linkUrl,
    String? headline,
    String? kicker,
    String? sponsorId,
  });

  Future<void> deleteNews({required String newsId});

  /// Tek haber (Transferler listesinden haberi açmak için).
  Future<NewsItem?> getNewsById(String id);

  Stream<List<Award>> watchAwardsForLeague(String leagueId);

  Future<void> addAward({
    required String leagueId,
    required String name,
    String? description,
  });

  Future<void> deleteAward(String awardId);

  Future<String> exportCollectionToJson(String collectionName);

  Future<Map<String, dynamic>> buildFirestoreBackup({
    List<String>? collections,
  });
}
