class Pitch {
  const Pitch({
    required this.id,
    required this.name,
    required this.city,
    required this.country,
    required this.location,
    this.photoUrl,
  });

  final String id;
  final String name;
  final String city;
  final String country;
  final String location;

  /// Saha fotoğrafı (Saha Yönetimi'nden yüklenir).
  final String? photoUrl;
}

class NewsItem {
  const NewsItem({
    required this.id,
    required this.tournamentId,
    this.seasonId = '',
    required this.content,
    required this.isPublished,
    required this.createdAt,
    this.imageUrl,
    this.imageUrls = const [],
    this.cardImageUrl,
    this.likeCount = 0,
    this.leagueName = '',
    this.leagueLogoUrl,
    this.leagueIsPrivate = false,
    this.likedByMe = false,
    this.publishUntil,
    this.regionId,
    this.regionName = '',
    this.liveDrawId,
    this.autoKind,
    this.matchId,
    this.week,
    this.autoData,
    this.linkUrl,
    this.kicker,
    this.headline,
    this.article,
    this.deck,
    this.summary,
    this.pendingUntil,
    this.reactions = const {},
    this.commentCount = 0,
    this.poll = const {},
    this.pinnedAt,
    this.sponsorId,
    this.sponsorName = '',
    this.sponsorLogo,
  });

  /// Sponsorlu içerik: haberin sponsoru (null değilse reklam).
  final String? sponsorId;
  final String sponsorName;
  final String? sponsorLogo;

  bool get isSponsored => sponsorId != null;

  /// Transfer haberi (not 37): auto_data'da futbolcu ve iki takım.
  bool get isTransfer => autoKind == 'transfer';

  /// Turnuvanın haber akışında en üste sabitlendiği an (turnuva başına en
  /// çok 3); null ise sabit değil.
  final DateTime? pinnedAt;

  /// Tribün tepkileri: yuva (1-3) → sayı. Etiketler haber türüne göre.
  final Map<int, int> reactions;

  /// Yayındaki yorum sayısı.
  final int commentCount;

  /// Maç önü anketinin oyları: 'home' | 'draw' | 'away' → sayı (maç önü ve
  /// maç sonucu haberlerinde). Boşsa ankette oy yok.
  final Map<String, int> poll;

  /// Elle yazılan haberin dış bağlantısı (Instagram gönderisi vb.).
  final String? linkUrl;

  /// Elle yazılan haberin tür etiketi (DUYURU, TRANSFER, MAÇ GÜNÜ, GENEL).
  final String? kicker;

  /// Sorumlunun düzenlediği manşet; null ise kurallarla yazılan başlık.
  final String? headline;

  /// Sorumlunun düzenlediği haber metni (paragraflar boş satırla ayrılır);
  /// null ise kurallarla yazılan metin.
  final String? article;

  /// Spor editörü tarzı haberin spotu; null ise kurallarla yazılan spot.
  final String? deck;

  /// Paylaşım görselindeki küpür için 3-4 cümlelik özet (spor editörü yazar;
  /// metin elle düzenlenince silinir). null: özet yok.
  final String? summary;

  /// Onay bekleyen otomatik haber: bu saatte kendiliğinden yayınlanır.
  final DateTime? pendingUntil;
  bool get isPending => !isPublished && pendingUntil != null;

  /// Haberden açılan dış bağlantı: aktarılan Instagram gönderisi ya da
  /// haberin bağlantısı.
  String? get externalLink => isInstagram ? igPermalink : linkUrl;

  /// Bağlantı Instagram'a mı ("Instagram'da aç" yazılır).
  bool get externalIsInstagram =>
      isInstagram ||
      (Uri.tryParse(linkUrl ?? '')?.host ?? '').contains('instagram.com');

  /// Canlı kura haberi ise kuranın kimliği (kart kura görünümüyle çizilir).
  final String? liveDrawId;

  /// Sistemin oluşturduğu haber: 'match_result' (tek maç skor kartı),
  /// 'week_results' (haftanın sonuçları), 'match_preview' / 'day_preview'
  /// (maç günü kartı ve günün programı), 'instagram' (turnuvanın
  /// Instagram gönderisi) veya 'goal_of_week' / 'player_of_week' /
  /// 'team_of_week' (Haftanın Seçimi). null: elle yazılmış haber.
  final String? autoKind;
  final String? matchId;
  final int? week;

  /// Otomatik haberin kart verisi (takımlar, skor, golcüler).
  final Map<String, dynamic>? autoData;

  /// Eleme (Play-Off) maçında "Kupa · Tur" (ör. "Şampiyonluk Kupası ·
  /// Çeyrek Final"); lig maçında boş.
  String get cupLabel => (autoData?['cup'] ?? '').toString().trim();

  /// Eleme maçında yalnız tur adı ("Çeyrek Final"); lig maçında boş.
  String get cupRound => (autoData?['cup_round'] ?? '').toString().trim();

  /// Haber üst satırı: eleme maçında "Kupa · Tur", lig maçında "N. Hafta".
  String? get roundLabel => cupLabel.isNotEmpty
      ? cupLabel
      : week == null
      ? null
      : '$week. Hafta';

  bool get isMatchResult => autoKind == 'match_result' && autoData != null;
  bool get isWeekResults => autoKind == 'week_results' && autoData != null;

  /// Maç günü haberleri: tek maç kartı ve günün programı.
  bool get isMatchPreview => autoKind == 'match_preview' && autoData != null;
  bool get isDayPreview => autoKind == 'day_preview' && autoData != null;

  /// Haftanın Seçimi: kurucu başkan / bölge sorumlusunun seçtiği haftanın
  /// golü, oyuncusu ya da takımı.
  bool get isWeeklyPick =>
      autoData != null &&
      (autoKind == 'goal_of_week' ||
          autoKind == 'player_of_week' ||
          autoKind == 'team_of_week');

  /// Haftanın Enleri bülteni: haftanın 11'i ve sorumlunun seçtiği enler.
  bool get isWeekAwards => autoKind == 'week_awards' && autoData != null;

  /// Turnuva anketi: soru ve 2–5 seçenek (auto_data), oylar [poll]'da.
  bool get isPoll => autoKind == 'poll' && autoData != null;

  /// Turnuvanın Instagram hesabından aktarılan gönderi (instagram-sync).
  bool get isInstagram => autoKind == 'instagram';

  /// Gönderinin Instagram adresi.
  String? get igPermalink {
    final u = (autoData?['permalink'] ?? '').toString().trim();
    return u.isEmpty ? null : u;
  }

  /// Video/Reels: kapak gösterilir, oynatma Instagram'da.
  bool get igIsVideo => autoData?['video'] == true;

  final String id;
  final String tournamentId;

  /// Haber sezona bağlıdır; [tournamentId] sezondan türetilir.
  final String seasonId;
  final String content;
  final bool isPublished;
  final DateTime? createdAt;
  final String? imageUrl;

  /// Haberin fotoğrafları (en fazla 5; ilki kapak = [imageUrl]).
  final List<String> imageUrls;

  /// Hafta sonuçları haberinin kart görseli (haber kartının oranında; afiş
  /// kartta kırpılmasın diye ayrı çizilir). Yoksa null.
  final String? cardImageUrl;
  final int likeCount;

  /// Akış kartının başlığı için (`leagues` ile birlikte okunduğunda dolu).
  final String leagueName;
  final String? leagueLogoUrl;
  final bool leagueIsPrivate;

  /// Giriş yapmış kullanıcı bu haberi beğenmiş mi (akışla aynı sorguda okunur,
  /// böylece [likeCount] ile tutarlıdır).
  final bool likedByMe;

  /// Yayın bitiş zamanı; geçince haber herkese kapanır (null: süresiz).
  final DateTime? publishUntil;

  /// İsteğe bağlı bölge (ör. İstanbul (Avrupa)); null: tüm turnuva.
  final String? regionId;

  /// Akışta bölge etiketi (`season_regions` ile okunduğunda dolu).
  final String regionName;

  bool get isExpired =>
      publishUntil != null && !publishUntil!.isAfter(DateTime.now());

  /// Akışta görünüyor mu: yayında ve süresi dolmamış.
  bool get isLive => isPublished && !isExpired;
}
