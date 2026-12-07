import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../tournament/models/league_extras.dart';
import '../../../core/services/view_as.dart';

/// Turnuva anketi (news.auto_kind = 'poll'). Soru, tür, kapsam ve
/// seçenekler haberin auto_data'sında; oy sayıları news.poll'da
/// ({"1": n, ...}). Yazma yalnız veritabanı fonksiyonlarıyla
/// (poll_publish / poll_vote / poll_close).

/// Anketin türü: yalnız [other] serbest metin, diğerlerinde seçenekler
/// turnuva kayıtlarından seçilir.
enum PollType { match, team, player, goal, other }

extension PollTypeX on PollType {
  String get key => name;

  String get label => switch (this) {
    PollType.match => 'Maç',
    PollType.team => 'Takım',
    PollType.player => 'Oyuncu',
    PollType.goal => 'Gol',
    PollType.other => 'Diğer',
  };

  IconData get icon => switch (this) {
    PollType.match => Icons.stadium_rounded,
    PollType.team => Icons.shield_rounded,
    PollType.player => Icons.person_rounded,
    PollType.goal => Icons.sports_soccer_rounded,
    PollType.other => Icons.edit_note_rounded,
  };

  /// "Haftanın golü" / "Sezonun golü" sorusundaki ad.
  String get noun => switch (this) {
    PollType.match => 'maçı',
    PollType.team => 'takımı',
    PollType.player => 'oyuncusu',
    PollType.goal => 'golü',
    PollType.other => '',
  };

  /// Türe ve kapsama göre hazır soru.
  String defaultQuestion({required bool season}) {
    if (this == PollType.other) return '';
    final who = switch (this) {
      PollType.match => 'hangisiydi',
      PollType.goal => 'hangisi',
      PollType.team => 'hangisi',
      _ => 'kim',
    };
    return season
        ? 'Sezonun $noun sizce $who?'
        : 'Bu haftanın $noun sizce $who?';
  }

  static PollType of(String? key) =>
      PollType.values.where((t) => t.key == key).firstOrNull ?? PollType.other;
}

/// Anketin bir seçeneği. [key] '1'–'5'; görünen veri seçildiği anda
/// kaydedilir (oyuncu takım değiştirse de anket aynı kalır).
class PollOption {
  const PollOption({
    required this.key,
    required this.label,
    this.sub = '',
    this.photo = '',
    this.logo = '',
    this.color,
    this.teamId,
    this.playerId,
    this.matchId,
    this.eventId,
    this.clip,
    this.homeLogo = '',
    this.awayLogo = '',
  });

  factory PollOption.fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    String s(String k) => (m[k] ?? '').toString().trim();
    String? id(String k) => s(k).isEmpty ? null : s(k);
    return PollOption(
      key: s('key'),
      label: s('label'),
      sub: s('sub'),
      photo: s('photo'),
      logo: s('logo'),
      color: id('color'),
      teamId: id('team_id'),
      playerId: id('player_id'),
      matchId: id('match_id'),
      eventId: id('event_id'),
      clip: m['clip'] is Map
          ? Map<String, dynamic>.from(m['clip'] as Map)
          : null,
      homeLogo: s('home_logo'),
      awayLogo: s('away_logo'),
    );
  }

  final String key;

  /// Ad: oyuncu / takım adı, gol için atan, maç için "A 2–1 B".
  final String label;

  /// Alt satır: gol için "34' · A – B", oyuncu için takım, maç için hafta.
  final String sub;

  /// Oyuncunun fotoğrafı (oyuncu ve gol).
  final String photo;

  /// Takımın logosu (takım, oyuncu ve gol).
  final String logo;

  /// Takım rengi (logo yoksa rozet).
  final String? color;
  final String? teamId;
  final String? playerId;
  final String? matchId;
  final String? eventId;

  /// Gol kesiti: {video_id, start, end, clip_url?, story_url?}.
  final Map<String, dynamic>? clip;

  /// Maç seçeneğinde iki takımın logosu.
  final String homeLogo;
  final String awayLogo;

  bool get hasClip => (clip?['video_id'] ?? '').toString().isNotEmpty;

  /// Aynı kaydın iki kez seçilmemesi için kimlik.
  String get refId => eventId ?? playerId ?? matchId ?? teamId ?? label;

  PollOption withKey(String k) => PollOption(
    key: k,
    label: label,
    sub: sub,
    photo: photo,
    logo: logo,
    color: color,
    teamId: teamId,
    playerId: playerId,
    matchId: matchId,
    eventId: eventId,
    clip: clip,
    homeLogo: homeLogo,
    awayLogo: awayLogo,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    if (sub.isNotEmpty) 'sub': sub,
    if (photo.isNotEmpty) 'photo': photo,
    if (logo.isNotEmpty) 'logo': logo,
    'color': ?color,
    'team_id': ?teamId,
    'player_id': ?playerId,
    'match_id': ?matchId,
    'event_id': ?eventId,
    'clip': ?clip,
    if (homeLogo.isNotEmpty) 'home_logo': homeLogo,
    if (awayLogo.isNotEmpty) 'away_logo': awayLogo,
  };

  /// Avatarda fotoğraf yoksa baş harfler.
  String get initials {
    final w = label.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (w.isEmpty) return '?';
    final s = w.length == 1
        ? w.first.characters.take(2).toString()
        : '${w.first.characters.first}${w.last.characters.first}';
    return s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();
  }
}

/// Haberin anket verisi.
class PollData {
  const PollData({
    required this.type,
    required this.season,
    required this.week,
    required this.question,
    required this.closesAt,
    required this.options,
    this.closedEarly = false,
    this.leagueName = '',
    this.leagueLogo = '',
  });

  factory PollData.fromJson(Map<String, dynamic> d) => PollData(
    type: PollTypeX.of(d['type']?.toString()),
    season: d['scope'] == 'season',
    week: (d['week'] as num?)?.toInt(),
    question: (d['question'] ?? '').toString().trim(),
    closesAt: DateTime.tryParse((d['closes_at'] ?? '').toString())?.toLocal(),
    options: [
      for (final o in (d['options'] as List? ?? const []))
        PollOption.fromJson(o),
    ]..sort((a, b) => a.key.compareTo(b.key)),
    closedEarly: d['closed_early'] == true,
    leagueName: (d['league_name'] ?? '').toString().trim(),
    leagueLogo: (d['league_logo'] ?? '').toString().trim(),
  );

  static PollData? of(NewsItem n) =>
      n.isPoll ? PollData.fromJson(n.autoData!) : null;

  final PollType type;

  /// Sezon geneli (false: [week]. hafta).
  final bool season;
  final int? week;
  final String question;
  final DateTime? closesAt;
  final List<PollOption> options;
  final bool closedEarly;
  final String leagueName;
  final String leagueLogo;

  bool get isOpen => closesAt != null && DateTime.now().isBefore(closesAt!);

  /// Kart etiketi: "ANKET · 9. HAFTA" / "ANKET · SEZON".
  String get scopeLabel => season
      ? 'SEZON'
      : week != null
      ? '$week. HAFTA'
      : '';

  /// "Haftanın golü" / "Sezonun oyuncusu" (sonuç kartı başlığı).
  String get awardTitle {
    if (type == PollType.other) return 'Anket sonucu';
    return season ? 'Sezonun ${type.noun}' : 'Haftanın ${type.noun}';
  }
}

/// Anketteki oy sayıları ve yüzdeler.
class PollTally {
  PollTally(Map<String, int> raw, List<PollOption> options)
    : counts = {for (final o in options) o.key: raw[o.key] ?? 0};

  final Map<String, int> counts;

  int get total => counts.values.fold(0, (a, b) => a + b);

  /// Yuvarlanmış yüzde; toplamı 100 olsun diye en büyük kalanlar +1 alır.
  Map<String, int> get percents {
    final t = total;
    if (t == 0) return {for (final k in counts.keys) k: 0};
    final exact = {for (final e in counts.entries) e.key: e.value * 100 / t};
    final floor = {for (final e in exact.entries) e.key: e.value.floor()};
    var left = 100 - floor.values.fold(0, (a, b) => a + b);
    final order = exact.keys.toList()
      ..sort(
        (a, b) => (exact[b]! - floor[b]!).compareTo(exact[a]! - floor[a]!),
      );
    for (final k in order) {
      if (left <= 0) break;
      floor[k] = floor[k]! + 1;
      left--;
    }
    return floor;
  }

  /// Çoktan aza sıralı seçenek anahtarları (eşitlikte seçenek sırası).
  List<String> get ranking => counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : a.compareTo(b);
    });

  String? get leader => total == 0 ? null : ranking.first;
}

/// Anket bu hesaba açık mı: admin, ayar açıksa herkes, kapalıyken deneme
/// hesapları. Anket haberleri ve "Anket Oluştur" girişi buna bağlı.
bool pollsVisible(AppSessionState s) {
  if (s.isAdmin || AppSettings.pollsEnabled.value) return true;
  final u = s.user;
  return u != null && AppSettings.pollsUsers.value.contains(u.id);
}

/// Anket açabilir mi: özellik açık ve turnuvanın / bölgenin sorumlusu.
bool canCreatePolls(AppSessionState s) =>
    pollsVisible(s) && s.hasManagementPanel;

/// Anketin oylarını ve yönetimini görebilir mi (sahibi / bölge sorumlusu).
bool canManagePoll(AppSessionState s, NewsItem n) =>
    s.isAdmin || s.canManageRegion(n.tournamentId, n.regionId);

class PollService {
  PollService._();

  static SupabaseClient get _sb => Supabase.instance.client;

  static String message(Object e) =>
      e is PostgrestException ? e.message : e.toString();

  /// Bu hesabın verdiği oy (seçenek anahtarı).
  static Future<String?> myVote(String newsId) async {
    final uid = Me.id;
    if (uid == null) return null;
    final row = await _sb
        .from('poll_votes')
        .select('option_key')
        .eq('news_id', newsId)
        .eq('user_id', uid)
        .maybeSingle();
    return row?['option_key']?.toString();
  }

  static Future<void> vote(String newsId, String key) =>
      _sb.rpc('poll_vote', params: {'p_news_id': newsId, 'p_option': key});

  /// Güncel oy sayıları.
  static Future<Map<String, int>> counts(String newsId) async {
    final row = await _sb
        .from('news')
        .select('poll')
        .eq('id', newsId)
        .maybeSingle();
    final p = row?['poll'];
    return {
      if (p is Map)
        for (final e in p.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
    };
  }

  static Future<String> publish({
    required String seasonId,
    String? regionId,
    required Map<String, dynamic> data,
    bool notify = false,
    String? newsId,
  }) async {
    final r = await _sb.rpc(
      'poll_publish',
      params: {
        'p_season_id': seasonId,
        'p_region_id': regionId,
        'p_data': data,
        'p_notify': notify,
        'p_news_id': newsId,
      },
    );
    return r.toString();
  }

  static Future<void> close(String newsId) =>
      _sb.rpc('poll_close', params: {'p_news_id': newsId});
}
