class Season {
  const Season({
    required this.id,
    required this.leagueId,
    required this.name,
    this.subtitle,
    this.startDate,
    this.endDate,
    this.startingPlayerCount = 11,
    this.subPlayerCount = 7,
    this.city,
    required this.country,
    this.isActive = true,
    this.isDefault = false,
    this.transferStartDate,
    this.transferEndDate,
    this.teamsPerGroup = 4,
    this.numberOfGroups = 1,
    this.instagramUrl,
    this.youtubeUrl,
    this.matchPeriodDuration = 25,
    this.numberOfPlayerChanges = 3,
    this.isDoubleRound = false,
    this.trackGoalMinutes = true,
    this.assistantReferees = true,
    this.liveStreamEnabled = true,
    this.broadcasterEnabled = true,
    this.photographerEnabled = true,
    this.requireVerifiedId = false,
    this.verifiedIdMode = 'any',
    this.verifiedIdRoster = 'off',
    this.goalkeeperAddAnytime = false,
    this.rollingSubs = false,
    this.refereesTracked = true,
    this.motmTracked = true,
    this.singlePitchId,
    this.feePerMatch,
  });

  final String id;
  final String leagueId;
  final String name;
  final String? subtitle;
  final DateTime? startDate;
  final DateTime? endDate;
  final int startingPlayerCount;
  final int subPlayerCount;
  final String? city;
  final String country;
  final bool isActive;
  final bool isDefault;
  final DateTime? transferStartDate;
  final DateTime? transferEndDate;
  final int teamsPerGroup;
  final int numberOfGroups;
  final String? instagramUrl;
  final String? youtubeUrl;
  final int matchPeriodDuration;
  final int numberOfPlayerChanges;

  /// Lig aşaması rövanşlı mı (her eşleşme iki kez, ev sahibi değişerek)?
  final bool isDoubleRound;

  /// Gol/kart dakikası tutuluyor mu? Halısahada çoğunlukla false: dakika
  /// alanı gizlenir, maç detayında golcüler takım altında listelenir.
  final bool trackGoalMinutes;

  /// Maçlarda yan (yardımcı) hakem seçilir mi? Halısahada tek hakem: kapalı.
  final bool assistantReferees;

  /// Medya sekmesi: sezonda canlı yayın çekiliyor mu / yayıncı / fotoğrafçı
  /// var mı. Kapalıysa Yönetim Panelinde ilgili alan hiç gösterilmez.
  final bool liveStreamEnabled;
  final bool broadcasterEnabled;
  final bool photographerEnabled;

  /// Onaylı kimlik zorunlu mu? Açıksa kimliği çipten doğrulanmamış oyuncu
  /// esameye eklenemez (sunucu da engeller).
  final bool requireVerifiedId;

  /// Kadroya kimler yazılabilir: any (hepsi), chip (yalnız çip onaylı),
  /// chip_ibraz (çip + ibraz onaylı).
  final String verifiedIdMode;

  /// Kadroya eklemede kimlik kuralı (mod 'any' değilse): off, warn, block.
  final String verifiedIdRoster;

  /// Kaleci istisnası: lig başladıktan sonra transfer dönemi dışında da ana
  /// mevkisi kaleci olan oyuncu kadroya eklenebilir (sunucu da uygular).
  final bool goalkeeperAddAnytime;

  /// Tekrar oyuna giriş: oyundan çıkan oyuncu yeniden girebilir (halısahada
  /// dönüşümlü değişiklik). Kapalıyken çıkan yedeklerde seçilemez (sunucu da).
  final bool rollingSubs;

  /// `seasons.referees_tracked`: false ise sezonda hakem uyarısı / Hakem Ata
  /// yok. Yalnız okunur; formda ayrıca yazılır (toJson'a girmez, eski
  /// kayıt akışları sıfırlamasın).
  final bool refereesTracked;

  /// `seasons.motm_tracked`: false ise sezonda maçın adamı tutulmaz;
  /// istatistik ekranlarında gösterilmez.
  final bool motmTracked;

  /// `seasons.single_pitch_id`: tüm maçlar bu sahada (yeni maça sunucu yazar).
  final String? singlePitchId;

  /// `seasons.fee_per_match`: maç başı sezon ücreti (TL); null = ücretsiz.
  /// Yalnız okunur; formda yalnız admin ayrıca yazar (sunucu da yalnız
  /// admin değişikliğini kabul eder), toJson'a girmez.
  final double? feePerMatch;

  factory Season.fromMap(Map<String, dynamic> map) {
    dynamic v(String camel, String snake) => map[camel] ?? map[snake];

    int intFrom(dynamic value, {required int fallback}) {
      if (value == null) return fallback;
      if (value is num) return value.toInt();
      final s = value.toString().replaceAll('\u0000', '').trim();
      return int.tryParse(s) ??
          double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
          fallback;
    }

    bool boolFrom(dynamic value, {required bool fallback}) {
      if (value == null) return fallback;
      if (value is bool) return value;
      if (value is num) return value != 0;
      final s = value.toString().trim().toLowerCase();
      if (s == 'true' || s == '1' || s == 'yes' || s == 'y') return true;
      if (s == 'false' || s == '0' || s == 'no' || s == 'n') return false;
      return fallback;
    }

    String? nullableTrimmed(dynamic value) {
      final s = (value ?? '').toString().trim();
      return s.isEmpty ? null : s;
    }

    return Season(
      id: (v('id', 'id') as String?) ?? '',
      leagueId: (nullableTrimmed(v('leagueId', 'league_id')) ?? ''),
      name: (v('name', 'name') as String?) ?? '',
      subtitle: nullableTrimmed(v('subtitle', 'subtitle')),
      startDate: _readDate(v('startDate', 'start_date')),
      endDate: _readDate(v('endDate', 'end_date')),
      startingPlayerCount: intFrom(
        v('startingPlayerCount', 'starting_player_count'),
        fallback: 11,
      ),
      subPlayerCount: intFrom(
        v('subPlayerCount', 'sub_player_count'),
        fallback: 7,
      ),
      city: nullableTrimmed(v('city', 'city')),
      country: (nullableTrimmed(v('country', 'country')) ?? ''),
      numberOfGroups: intFrom(
        v('numberOfGroups', 'number_of_groups'),
        fallback: 1,
      ),
      numberOfPlayerChanges: intFrom(
        v('numberOfPlayerChanges', 'number_of_player_changes'),
        fallback: 3,
      ),
      teamsPerGroup: intFrom(
        v('teamsPerGroup', 'teams_per_group'),
        fallback: 4,
      ),
      isActive: boolFrom(v('isActive', 'is_active'), fallback: true),
      isDefault: boolFrom(v('isDefault', 'is_default'), fallback: false),
      isDoubleRound: boolFrom(
        v('isDoubleRound', 'is_double_round'),
        fallback: false,
      ),
      trackGoalMinutes: boolFrom(
        v('trackGoalMinutes', 'track_goal_minutes'),
        fallback: true,
      ),
      assistantReferees: boolFrom(
        v('assistantReferees', 'assistant_referees_enabled'),
        fallback: true,
      ),
      liveStreamEnabled: boolFrom(
        v('liveStreamEnabled', 'live_stream_enabled'),
        fallback: true,
      ),
      broadcasterEnabled: boolFrom(
        v('broadcasterEnabled', 'broadcaster_enabled'),
        fallback: true,
      ),
      photographerEnabled: boolFrom(
        v('photographerEnabled', 'photographer_enabled'),
        fallback: true,
      ),
      verifiedIdMode: (v('verifiedIdMode', 'verified_id_mode') ?? 'any')
          .toString(),
      verifiedIdRoster: (v('verifiedIdRoster', 'verified_id_roster') ?? 'off')
          .toString(),
      requireVerifiedId: boolFrom(
        v('requireVerifiedId', 'require_verified_id'),
        fallback: false,
      ),
      goalkeeperAddAnytime: boolFrom(
        v('goalkeeperAddAnytime', 'goalkeeper_add_anytime'),
        fallback: false,
      ),
      rollingSubs: boolFrom(v('rollingSubs', 'rolling_subs'), fallback: false),
      refereesTracked: boolFrom(
        v('refereesTracked', 'referees_tracked'),
        fallback: true,
      ),
      motmTracked: boolFrom(v('motmTracked', 'motm_tracked'), fallback: true),
      singlePitchId: nullableTrimmed(v('singlePitchId', 'single_pitch_id')),
      feePerMatch: switch (v('feePerMatch', 'fee_per_match')) {
        final num n => n.toDouble(),
        final String t => double.tryParse(t),
        _ => null,
      },
      transferStartDate: _readDate(
        v('transferStartDate', 'transfer_start_date'),
      ),
      transferEndDate: _readDate(v('transferEndDate', 'transfer_end_date')),
      instagramUrl: nullableTrimmed(v('instagramUrl', 'instagram_url')),
      youtubeUrl: nullableTrimmed(v('youtubeUrl', 'youtube_url')),
      matchPeriodDuration: intFrom(
        v('matchPeriodDuration', 'match_period_duration'),
        fallback: 25,
      ),
    );
  }

  factory Season.fromJson(Map<String, dynamic> json) => Season.fromMap(json);

  Map<String, dynamic> toJson() {
    String? dateOnly(DateTime? d) {
      if (d == null) return null;
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }

    return {
      'id': id,
      'name': name,
      'subtitle': subtitle,
      'start_date': dateOnly(startDate),
      'end_date': dateOnly(endDate),
      'starting_player_count': startingPlayerCount,
      'sub_player_count': subPlayerCount,
      'city': city,
      'country': country,
      'is_active': isActive,
      'is_default': isDefault,
      'transfer_start_date': dateOnly(transferStartDate),
      'transfer_end_date': dateOnly(transferEndDate),
      'teams_per_group': teamsPerGroup,
      'number_of_groups': numberOfGroups,
      'instagram_url': instagramUrl,
      'youtube_url': youtubeUrl,
      'match_period_duration': matchPeriodDuration,
      'number_of_player_changes': numberOfPlayerChanges,
      'is_double_round': isDoubleRound,
      'track_goal_minutes': trackGoalMinutes,
      'motm_tracked': motmTracked,
      'assistant_referees_enabled': assistantReferees,
      'live_stream_enabled': liveStreamEnabled,
      'broadcaster_enabled': broadcasterEnabled,
      'photographer_enabled': photographerEnabled,
      'require_verified_id': requireVerifiedId,
      'verified_id_mode': verifiedIdMode,
      'verified_id_roster': verifiedIdRoster,
      'goalkeeper_add_anytime': goalkeeperAddAnytime,
      'rolling_subs': rollingSubs,
      'league_id': leagueId.trim().isEmpty ? null : leagueId.trim(),
    };
  }

  Map<String, dynamic> toMap({bool snakeCase = false}) {
    String? dateOnly(DateTime? d) {
      if (d == null) return null;
      final y = d.year.toString().padLeft(4, '0');
      final m = d.month.toString().padLeft(2, '0');
      final day = d.day.toString().padLeft(2, '0');
      return '$y-$m-$day';
    }

    if (!snakeCase) {
      return {
        'id': id,
        'leagueId': leagueId,
        'name': name,
        'subtitle': subtitle,
        'startDate': dateOnly(startDate),
        'endDate': dateOnly(endDate),
        'startingPlayerCount': startingPlayerCount,
        'subPlayerCount': subPlayerCount,
        'city': city,
        'country': country,
        'isActive': isActive,
        'isDefault': isDefault,
        'transferStartDate': transferStartDate?.toIso8601String(),
        'transferEndDate': transferEndDate?.toIso8601String(),
        'youtubeUrl': youtubeUrl,
        'instagramUrl': instagramUrl,
        'matchPeriodDuration': matchPeriodDuration,
        'numberOfGroups': numberOfGroups,
        'numberOfPlayerChanges': numberOfPlayerChanges,
        'isDoubleRound': isDoubleRound,
        'trackGoalMinutes': trackGoalMinutes,
        'motmTracked': motmTracked,
        'assistantReferees': assistantReferees,
        'liveStreamEnabled': liveStreamEnabled,
        'broadcasterEnabled': broadcasterEnabled,
        'photographerEnabled': photographerEnabled,
        'requireVerifiedId': requireVerifiedId,
        'verifiedIdMode': verifiedIdMode,
        'verifiedIdRoster': verifiedIdRoster,
        'goalkeeperAddAnytime': goalkeeperAddAnytime,
        'rollingSubs': rollingSubs,
        'teamsPerGroup': teamsPerGroup,
      };
    }
    return toJson();
  }

  static DateTime? _readDate(dynamic value) {
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}
