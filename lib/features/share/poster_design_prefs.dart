import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Afiş kategorileri (Yönetim Paneli › Afiş Arka Planı › Afiş Tasarımları).
/// Turnuva her kategoride hangi tasarımların pencerede görüneceğini, hangisinin
/// varsayılan olduğunu ve kategorinin turnuva tasarımını (şablon) seçer.
enum PosterCategory {
  matchDay('match_day', 'Maç Öncesi'),
  matchResult('match_result', 'Maç Sonucu'),
  fixture('fixture', 'Haftanın Maçları'),
  results('results', 'Haftanın Sonuçları'),
  standings('standings', 'Puan Durumu'),
  king('king', 'Krallık'),
  teamResult('team_result', 'Takım Sonucu'),
  lineup('lineup', 'Kadro / Diziliş'),
  motm('motm', 'Maçın Oyuncusu'),
  playerSeason('player_season', 'Bireysel Sezon'),
  suspended('suspended', 'Cezalılar'),
  poll('poll', 'Anket');

  const PosterCategory(this.key, this.label);

  /// `leagues.poster_designs` anahtarı.
  final String key;
  final String label;

  /// Şablonun bu kategoride kullandığı yerleşim (`spec.layouts` anahtarı);
  /// null: kategori şablon kullanmaz.
  String? get layout => switch (this) {
    matchDay => 'match',
    matchResult => 'result',
    fixture || results => 'list',
    standings => 'standings',
    king => 'king',
    teamResult => 'team_result',
    lineup => 'lineup',
    motm => 'motm',
    playerSeason => 'player_season',
    suspended => 'suspended',
    poll => 'poll',
  };
}

/// Bir kategorinin seçimi. [on] boşsa bütün tasarımlar görünür (bugünkü
/// davranış). Tasarım anahtarları pencerelerdeki enum adlarıdır
/// (`template` = turnuva tasarımı).
@immutable
class PosterCategoryPrefs {
  const PosterCategoryPrefs({this.on = const [], this.def, this.tpl});

  static const empty = PosterCategoryPrefs();

  final List<String> on;
  final String? def;

  /// Kategorinin turnuva tasarımı (`poster_templates.key`).
  final String? tpl;

  bool get isEmpty => on.isEmpty && def == null && tpl == null;

  bool allows(String key) => on.isEmpty || on.contains(key);

  static PosterCategoryPrefs parse(Object? raw) {
    if (raw is! Map) return empty;
    final on = raw['on'];
    String? s(Object? v) {
      final t = (v ?? '').toString().trim();
      return t.isEmpty ? null : t;
    }

    return PosterCategoryPrefs(
      on: on is List ? [for (final v in on) ?s(v)] : const [],
      def: s(raw['def']),
      tpl: s(raw['tpl']),
    );
  }

  Map<String, Object> toJson() => {
    if (on.isNotEmpty) 'on': on,
    'def': ?def,
    'tpl': ?tpl,
  };

  PosterCategoryPrefs copyWith({
    List<String>? on,
    String? def,
    bool clearDef = false,
    String? tpl,
    bool clearTpl = false,
  }) => PosterCategoryPrefs(
    on: on ?? this.on,
    def: clearDef ? null : (def ?? this.def),
    tpl: clearTpl ? null : (tpl ?? this.tpl),
  );

  /// Penceredeki seçenekler: yalnız açık olanlar (hiçbiri kalmıyorsa hepsi),
  /// varsayılan en başta.
  List<T> apply<T>(List<T> items, String Function(T) keyOf) {
    var list = on.isEmpty
        ? List<T>.of(items)
        : [
            for (final i in items)
              if (on.contains(keyOf(i))) i,
          ];
    if (list.isEmpty) list = List<T>.of(items);
    final d = def;
    if (d != null) {
      final i = list.indexWhere((e) => keyOf(e) == d);
      if (i > 0) list.insert(0, list.removeAt(i));
    }
    return list;
  }

  /// Pencerenin açılıştaki seçimi: turnuvanın varsayılanı; yoksa [saved]
  /// (bu cihazda son seçilen) listede varsa o, yoksa listenin ilki.
  T initial<T>(List<T> shown, T saved, String Function(T) keyOf) {
    final d = def;
    if (d != null) {
      for (final e in shown) {
        if (keyOf(e) == d) return e;
      }
    }
    if (shown.contains(saved)) return saved;
    return shown.isEmpty ? saved : shown.first;
  }
}

/// `leagues.poster_designs` okuma / yazma.
class PosterDesignPrefs {
  PosterDesignPrefs._();

  static final Map<String, Map<String, PosterCategoryPrefs>> _cache = {};

  static Map<String, PosterCategoryPrefs> parseAll(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        '${e.key}': PosterCategoryPrefs.parse(e.value),
  };

  /// Turnuvanın bütün kategorileri; okunamazsa son bilinen (yoksa boş).
  static Future<Map<String, PosterCategoryPrefs>> forLeague(
    String? leagueId,
  ) async {
    final lid = (leagueId ?? '').trim();
    if (lid.isEmpty) return const {};
    try {
      final row = await Supabase.instance.client
          .from('leagues')
          .select('poster_designs')
          .eq('id', lid)
          .maybeSingle();
      final all = parseAll(row?['poster_designs']);
      _cache[lid] = all;
      return all;
    } catch (e) {
      debugPrint('Afiş tasarım seçimi okunamadı: $e');
      return _cache[lid] ?? const {};
    }
  }

  static Future<PosterCategoryPrefs> of(
    String? leagueId,
    PosterCategory cat,
  ) async => (await forLeague(leagueId))[cat.key] ?? PosterCategoryPrefs.empty;

  /// Bütün kategorileri kaydeder (boş kategoriler yazılmaz).
  static Future<void> save(
    String leagueId,
    Map<String, PosterCategoryPrefs> all,
  ) async {
    final json = {
      for (final e in all.entries)
        if (!e.value.isEmpty) e.key: e.value.toJson(),
    };
    await Supabase.instance.client
        .from('leagues')
        .update({'poster_designs': json})
        .eq('id', leagueId);
    _cache[leagueId] = {...all};
  }
}
