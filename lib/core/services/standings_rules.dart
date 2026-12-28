import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Puan durumunda puandan sonra bakılan kriterler (seasons.standings_rule).
abstract final class StandingsCriteria {
  static const goalDiff = 'gd';
  static const h2hPoints = 'h2hp';
  static const h2hGoalDiff = 'h2hgd';
  static const goalsFor = 'gf';
  static const wins = 'w';
  static const goalsAgainst = 'ga';

  /// Penceredeki varsayılan sıra (kapalılar dahil).
  static const all = [
    goalDiff,
    h2hPoints,
    h2hGoalDiff,
    goalsFor,
    wins,
    goalsAgainst,
  ];

  static const labels = <String, String>{
    goalDiff: 'Genel averaj',
    h2hPoints: 'İkili maç puanı',
    h2hGoalDiff: 'İkili averaj',
    goalsFor: 'Atılan gol',
    wins: 'Galibiyet sayısı',
    goalsAgainst: 'Az yenilen gol',
  };

  /// "Eşitlikte: …" satırındaki kısa adlar.
  static const short = <String, String>{
    goalDiff: 'genel averaj',
    h2hPoints: 'ikili maç',
    h2hGoalDiff: 'ikili averaj',
    goalsFor: 'atılan gol',
    wins: 'galibiyet',
    goalsAgainst: 'yenilen gol',
  };

  static const help = <String, String>{
    goalDiff: 'Tüm maçlardaki gol farkı',
    h2hPoints: 'Eşit takımların kendi aralarındaki maçlardan puan',
    h2hGoalDiff: 'Eşit takımların kendi aralarındaki gol farkı',
    goalsFor: 'Tüm maçlarda atılan gol',
    wins: 'Daha çok kazanan üstte',
    goalsAgainst: 'Daha az gol yiyen üstte',
  };
}

/// Sezonların puan durumu sıralama kuralı. Kural sezonda özel olarak
/// seçilmemişse fikstür tipinden gelir: tek devre → genel averaj, ikili maç,
/// atılan gol; çift devre → ikili maç, ikili averaj, genel averaj, atılan
/// gol. Sunucuda season_standings_rule aynı varsayılanı kullanır.
/// Açılışta (AppSettings.load ile birlikte) bir kez okunur.
abstract final class StandingsRules {
  static final map =
      ValueNotifier<Map<String, ({bool doubleRound, List<String>? custom})>>(
        const {},
      );

  static List<String> defaultFor(bool doubleRound) => doubleRound
      ? const [
          StandingsCriteria.h2hPoints,
          StandingsCriteria.h2hGoalDiff,
          StandingsCriteria.goalDiff,
          StandingsCriteria.goalsFor,
        ]
      : const [
          StandingsCriteria.goalDiff,
          StandingsCriteria.h2hPoints,
          StandingsCriteria.goalsFor,
        ];

  /// Sezonun geçerli kuralı (bilinmeyen sezonda tek devre varsayılanı).
  static List<String> of(String? seasonId) {
    final e = map.value[seasonId ?? ''];
    if (e == null) return defaultFor(false);
    return e.custom ?? defaultFor(e.doubleRound);
  }

  /// Sezonda özel kural seçilmiş mi (fikstür tipinden bağımsız).
  static bool isCustom(String? seasonId) =>
      map.value[seasonId ?? '']?.custom != null;

  static bool doubleRound(String? seasonId) =>
      map.value[seasonId ?? '']?.doubleRound ?? false;

  /// "genel averaj › ikili maç › atılan gol"
  static String summary(List<String> rule) => rule.isEmpty
      ? 'yalnız puan'
      : rule.map((c) => StandingsCriteria.short[c] ?? c).join(' › ');

  static List<String>? _parse(Object? v) => v is List
      ? [
          for (final x in v)
            if (StandingsCriteria.labels.containsKey('$x')) '$x',
        ]
      : null;

  static Future<void> load() async {
    final withdrawn = WithdrawnTeams.load();
    final base = StandingsBase.load();
    try {
      final rows = await Supabase.instance.client
          .from('seasons')
          .select('id, is_double_round, standings_rule')
          .isFilter('deleted_at', null);
      map.value = {
        for (final r in rows)
          '${r['id']}': (
            doubleRound: r['is_double_round'] == true,
            custom: _parse(r['standings_rule']),
          ),
      };
    } catch (_) {
      // Okunamazsa varsayılan (tek devre) kural.
    }
    await withdrawn;
    await base;
  }

  /// Sezon formu fikstür tipini kaydedince.
  static void putDoubleRound(String seasonId, bool doubleRound) {
    final cur = map.value[seasonId];
    map.value = {
      ...map.value,
      seasonId: (doubleRound: doubleRound, custom: cur?.custom),
    };
  }

  /// Kuralı kaydeder; [rule] null ise sezon fikstür tipine döner. Admin,
  /// kurucu başkan ve o sezonda bölgesi olan bölge sorumlusu (sunucu denetler).
  static Future<void> save(String seasonId, List<String>? rule) async {
    await Supabase.instance.client.rpc(
      'set_season_standings_rule',
      params: {'p_season': seasonId, 'p_rule': rule},
    );
    final cur = map.value[seasonId];
    map.value = {
      ...map.value,
      seasonId: (doubleRound: cur?.doubleRound ?? false, custom: rule),
    };
  }
}

/// Ligden çekilen takımlar (season_teams.withdrawn_*): sezon → takım → seçim
/// ('keep': sonuçları kalır, tabloda en altta "Çekildi"; 'annul': tüm maçları
/// iptal, tablodan çıkar). Ayarlarla birlikte bir kez okunur.
abstract final class WithdrawnTeams {
  static final map = ValueNotifier<Map<String, Map<String, String>>>(const {});

  static Map<String, String> of(String? seasonId) =>
      map.value[seasonId ?? ''] ?? const {};

  static Future<void> load() async {
    try {
      final rows = await Supabase.instance.client
          .from('season_teams')
          .select('season_id, team_id, withdraw_mode')
          .not('withdrawn_at', 'is', null);
      final out = <String, Map<String, String>>{};
      for (final r in rows) {
        (out['${r['season_id']}'] ??= {})['${r['team_id']}'] =
            '${r['withdraw_mode'] ?? 'keep'}';
      }
      map.value = out;
    } catch (_) {
      // Okunamazsa çekilen takım yok sayılır.
    }
  }
}

/// Devir puan durumu (season_teams.base_stats): turnuva uygulamaya ara
/// haftadan alındıysa takımın o ana kadarki O/G/B/M/A/Y/P sayıları. Puan
/// durumu bunlarla başlar, girilen maçlar üstüne eklenir. Sezon → takım →
/// sayılar ("o","g","b","m","a","y","p").
abstract final class StandingsBase {
  static final map = ValueNotifier<Map<String, Map<String, Map<String, int>>>>(
    const {},
  );

  static Map<String, Map<String, int>> of(String? seasonId) =>
      map.value[seasonId ?? ''] ?? const {};

  static Future<void> load() async {
    try {
      final rows = await Supabase.instance.client
          .from('season_teams')
          .select('season_id, team_id, base_stats')
          .not('base_stats', 'is', null);
      final out = <String, Map<String, Map<String, int>>>{};
      for (final r in rows) {
        final b = r['base_stats'];
        if (b is! Map) continue;
        (out['${r['season_id']}'] ??= {})['${r['team_id']}'] = {
          for (final e in b.entries)
            '${e.key}': e.value is num
                ? (e.value as num).toInt()
                : int.tryParse('${e.value}') ?? 0,
        };
      }
      map.value = out;
    } catch (_) {
      // Okunamazsa devir yok sayılır.
    }
  }
}
