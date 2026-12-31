class League {
  const League({
    required this.id,
    required this.name,
    required this.logoUrl,
    required this.country,
    this.city,
    this.managerFullName,
    this.managerPhoneRaw10,
    this.startDate,
    this.endDate,
    this.season,
    this.isActive = true,
    this.transferEnabled = false,
    this.teamRosterMode = 'approval',
    this.autoResultNews = true,
    this.autoPreviewNews = true,
    this.youtubeLive = false,
    this.isDefault = false,
    this.isPrivate = false,
    this.accessCode,
    this.transferStartDate,
    this.transferEndDate,
    this.youtubeUrl,
    this.instagramUrl,
    this.matchPeriodDuration = 25,
    this.startingPlayerCount = 11,
    this.subPlayerCount = 7,
    this.numberOfGroups = 1,
    this.groups = const [],
    this.groupCount = 1,
    this.teamsPerGroup = 4,
    this.createdAt,
    this.updatedAt,
    this.themePrimary,
    this.themeSecondary,
    this.styleFamily,
    this.styleWatermark = true,
    this.bandWhite = false,
    this.clipBand,
    this.shortName,
    this.rosterOpenHours = 1,
    this.sponsorMainSeconds = 8,
    this.sponsorSubSeconds = 4,
    this.facebookUrl,
    this.websiteUrl,
    this.sport = 'football',
  });

  final String id;
  final String name;
  final String logoUrl;
  final String country;
  final String? city;
  final String? managerFullName;
  final String? managerPhoneRaw10;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? season;
  final bool isActive;
  final bool transferEnabled;

  /// Takım sorumlusunun kadro yetkisi: 'off' (yalnız turnuva yetkilileri),
  /// 'approval' (talep → onay), 'direct' (onaysız). Lig başladıktan sonra
  /// ekleme/çıkarma yalnız transfer döneminde.
  final String teamRosterMode;

  /// Maç bitince / hafta tamamlanınca otomatik sonuç haberi (yalnız admin).
  final bool autoResultNews;

  /// Maç günü sabahı otomatik maç kartı / günün programı (yalnız admin).
  final bool autoPreviewNews;

  /// YouTube canlı yayın: açıksa kanaldaki yayınlar maçlara otomatik
  /// bağlanır (edge function youtube-autolink).
  final bool youtubeLive;
  final bool isDefault;
  final bool isPrivate;
  final String? accessCode;
  final DateTime? transferStartDate;
  final DateTime? transferEndDate;
  final String? youtubeUrl;
  final String? instagramUrl;
  final int matchPeriodDuration;
  final int startingPlayerCount;
  final int subPlayerCount;
  final int numberOfGroups;
  final List<String> groups;
  final int groupCount;
  final int teamsPerGroup;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Uygulama teması (#RRGGBB) ve bantta görünen kısa ad.
  final String? themePrimary;
  final String? themeSecondary;

  /// Turnuva Kimliği (leagues.style_family): null = Klasik.
  final String? styleFamily;

  /// Bandın altında soluk turnuva logosu (Klasik dışında).
  final bool styleWatermark;

  /// Beyaz Bant (leagues.band_white).
  final bool bandWhite;

  /// Gol / önemli an MP4 bandı (leagues.clip_band): null = mevcut B.
  final String? clipBand;
  final String? shortName;

  /// Takım sorumlusunun esameyi maçtan kaç saat önce girebileceği.
  final int rosterOpenHours;

  /// Ana sayfadaki sponsor şeridinde ana / alt sponsorun ekranda kalma
  /// süresi (saniye).
  final int sponsorMainSeconds;
  final int sponsorSubSeconds;

  /// Sosyal medya / web (instagramUrl ve youtubeUrl yukarıda).
  final String? facebookUrl;
  final String? websiteUrl;

  /// Turnuvanın sporu: 'football' (varsayılan) ya da 'basketball'.
  /// Yalnız okunur; toJson yazmaz (mevcut kayıtlar hep futbol kalır).
  final String sport;

  bool get isBasketball => sport == 'basketball';

  factory League.fromMap(Map<String, dynamic> map) {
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

    return League(
      id: (v('id', 'id') as String?) ?? '',
      name: (v('name', 'name') as String?) ?? '',
      logoUrl: (v('logoUrl', 'logo_url') ?? v('logo', 'logo')) as String? ?? '',
      country: (v('country', 'country') as String?) ?? '',
      city: nullableTrimmed(v('city', 'city')),
      managerFullName: () {
        final direct =
            (v('managerFullName', 'manager_full_name') as String?)?.trim() ??
            '';
        if (direct.isNotEmpty) return direct;
        final mn = (v('managerName', 'manager_name') as String?)?.trim() ?? '';
        final ms =
            (v('managerSurname', 'manager_surname') as String?)?.trim() ?? '';
        final combined = ('$mn $ms').trim();
        return combined.isEmpty ? null : combined;
      }(),
      managerPhoneRaw10:
          (v('managerPhoneRaw10', 'manager_phone_raw10') ??
                  v('managerPhone', 'manager_phone'))
              as String?,
      startDate: _readDate(v('startDate', 'start_date')),
      endDate: _readDate(v('endDate', 'end_date')),
      season: v('season', 'season') as String?,
      // Tek kaynak status; is_active eski kayıtlar için yedek.
      isActive: v('status', 'status') != null
          ? v('status', 'status') == 'active'
          : boolFrom(v('isActive', 'is_active'), fallback: true),
      transferEnabled: boolFrom(
        v('transferEnabled', 'transfer_enabled'),
        fallback: false,
      ),
      teamRosterMode:
          (v('teamRosterMode', 'team_roster_mode') as String?) ?? 'approval',
      autoResultNews: boolFrom(
        v('autoResultNews', 'auto_result_news'),
        fallback: true,
      ),
      autoPreviewNews: boolFrom(
        v('autoPreviewNews', 'auto_preview_news'),
        fallback: true,
      ),
      youtubeLive: boolFrom(v('youtubeLive', 'youtube_live'), fallback: false),
      isDefault: boolFrom(v('isDefault', 'is_default'), fallback: false),
      isPrivate: boolFrom(v('isPrivate', 'is_private'), fallback: false),
      accessCode: nullableTrimmed(v('accessCode', 'access_code')),
      transferStartDate: _readDate(
        v('transferStartDate', 'transfer_start_date'),
      ),
      transferEndDate: _readDate(v('transferEndDate', 'transfer_end_date')),
      youtubeUrl: v('youtubeUrl', 'youtube_url') as String?,
      instagramUrl: v('instagramUrl', 'instagram_url') as String?,
      matchPeriodDuration: intFrom(
        v('matchPeriodDuration', 'match_period_duration'),
        fallback: 25,
      ),
      startingPlayerCount: intFrom(
        v('startingPlayerCount', 'starting_player_count'),
        fallback: 11,
      ),
      subPlayerCount: intFrom(
        v('subPlayerCount', 'sub_player_count'),
        fallback: 7,
      ),
      numberOfGroups: intFrom(
        v('numberOfGroups', 'number_of_groups'),
        fallback: 1,
      ),
      groups:
          (v('groups', 'groups') as List?)?.map((e) => e.toString()).toList() ??
          const [],
      teamsPerGroup: intFrom(
        v('teamsPerGroup', 'teams_per_group'),
        fallback: 4,
      ),
      createdAt: _readDate(v('createdAt', 'created_at')),
      updatedAt: _readDate(v('updatedAt', 'updated_at')),
      themePrimary: nullableTrimmed(v('themePrimary', 'theme_primary')),
      themeSecondary: nullableTrimmed(v('themeSecondary', 'theme_secondary')),
      styleFamily: nullableTrimmed(v('styleFamily', 'style_family')),
      styleWatermark: boolFrom(
        v('styleWatermark', 'style_watermark'),
        fallback: true,
      ),
      bandWhite: boolFrom(v('bandWhite', 'band_white'), fallback: false),
      clipBand: nullableTrimmed(v('clipBand', 'clip_band')),
      shortName: nullableTrimmed(v('shortName', 'short_name')),
      facebookUrl: nullableTrimmed(v('facebookUrl', 'facebook_url')),
      websiteUrl: nullableTrimmed(v('websiteUrl', 'website_url')),
      rosterOpenHours: intFrom(
        v('rosterOpenHours', 'roster_open_hours'),
        fallback: 1,
      ),
      sponsorMainSeconds: intFrom(
        v('sponsorMainSeconds', 'sponsor_main_seconds'),
        fallback: 8,
      ),
      sponsorSubSeconds: intFrom(
        v('sponsorSubSeconds', 'sponsor_sub_seconds'),
        fallback: 4,
      ),
      sport: v('sport', 'sport') == 'basketball' ? 'basketball' : 'football',
    );
  }

  factory League.fromJson(Map<String, dynamic> json) => League.fromMap(json);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'logo_url': logoUrl,
      'access_code': accessCode,
      'is_private': isPrivate,
      'status': isActive ? 'active' : 'passive',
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
        'name': name,
        'logoUrl': logoUrl,
        'country': country,
        'city': city,
        'managerFullName': managerFullName,
        'managerPhoneRaw10': managerPhoneRaw10,
        'startDate': dateOnly(startDate),
        'endDate': dateOnly(endDate),
        'season': season,
        'isActive': isActive,
        'isDefault': isDefault,
        'isPrivate': isPrivate,
        'accessCode': accessCode,
        'transferStartDate': transferStartDate?.toIso8601String(),
        'transferEndDate': transferEndDate?.toIso8601String(),
        'youtubeUrl': youtubeUrl,
        'instagramUrl': instagramUrl,
        'matchPeriodDuration': matchPeriodDuration,
        'startingPlayerCount': startingPlayerCount,
        'subPlayerCount': subPlayerCount,
        'numberOfGroups': numberOfGroups,
        'groupCount': groupCount,
        'teamsPerGroup': teamsPerGroup,
        'sport': sport,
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
