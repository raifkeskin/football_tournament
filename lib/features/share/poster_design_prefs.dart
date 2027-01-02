import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Afiş kategorileri (Yönetim Paneli › Afiş Yönetimi). Turnuva her
/// kategoride kapattığı tasarımları, ilk açılanı (varsayılan) ve kategorinin
/// turnuva tasarımını (şablon) seçer.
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
  poll('poll', 'Anket'),
  weekAwards('week_awards', 'Haftanın Enleri'),
  playoff('playoff', 'Play-Off');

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
    // Kodla çizilir (her ailenin kendi tasarımı); şablon yok.
    weekAwards => null,
    playoff => 'playoff',
  };
}

/// Maç sonucu afişinin fotoğraflı tasarımları (MatchResultDesign adları).
const kMatchResultPhotoDesigns = ['band', 'panel', 'bug'];

/// Afiş ailesi: bütün afişlerin görünüşü (yazı tipi, renk, süs). Aile
/// seçilince her türde ailenin tasarımı ilk açılan olur (`def`); hiçbir
/// tasarım gizlenmez. Sunucu tasarımı olan aileler (Dalga, Forma, Bölme,
/// Arena) `poster_templates` satırı varsa seçilebilir.
enum PosterFamily {
  classic('classic', 'Klasik'),
  pill('pill', 'Hap'),
  cross('cross', 'Çapraz'),
  dalga('dalga', 'Dalga'),
  forma('forma', 'Forma'),
  bolme('bolme', 'Bölme'),
  arena('arena', 'Arena');

  const PosterFamily(this.key, this.label);

  final String key;
  final String label;

  /// Sunucu tasarımı (`poster_templates.key`); kodla çizilen ailelerde null.
  String? get templateKey => switch (this) {
    dalga || forma || bolme || arena => key,
    _ => null,
  };

  /// Kodlu ailenin (Çapraz, Hap) olmayan türleri için sunucu tasarımı
  /// (`poster_templates.key`): ailenin çerçevesiyle çizilir.
  String? get moreTemplateKey => switch (this) {
    cross => 'capraz',
    pill => 'hap',
    _ => null,
  };

  /// Kategoride ailenin tasarımları; ilki varsayılan. Boş: aile bu türü çizmiyor. [hasLayout]: ailenin sunucu
  /// tasarımı ([templateKey] ya da [moreTemplateKey]) bu türü taşıyor mu.
  List<String> designsFor(PosterCategory c, {bool hasLayout = false}) {
    final base = _designsFor(c, hasLayout: hasLayout);
    // Maç sonucunda fotoğraflı tasarımlar (Skor Şeridi, Yan Panel, Skor
    // Rozeti) her ailede ailenin tasarımının ardından açık kalır.
    if (c == PosterCategory.matchResult && base.isNotEmpty) {
      return [
        ...base,
        for (final k in kMatchResultPhotoDesigns)
          if (!base.contains(k)) k,
      ];
    }
    return base;
  }

  List<String> _designsFor(PosterCategory c, {bool hasLayout = false}) {
    const tpl = 'template';
    // Haftanın Enleri: her ailenin kodla çizilen kendi tasarımı (anahtar =
    // WeekAwardDesign adı).
    if (c == PosterCategory.weekAwards) return [weekAwardsKey];
    if (templateKey != null) return hasLayout ? const [tpl] : const [];
    final coded = switch (this) {
      // Klasik: uygulamanın ilk tasarımları; türün bütün klasik seçenekleri.
      classic => switch (c) {
        PosterCategory.matchDay ||
        PosterCategory.matchResult ||
        PosterCategory.fixture ||
        PosterCategory.results ||
        PosterCategory.standings ||
        PosterCategory.motm ||
        PosterCategory.playerSeason => const ['classic'],
        PosterCategory.king => const ['leader', 'strips'],
        PosterCategory.teamResult => const ['band', 'colors'],
        PosterCategory.lineup => const ['duoList', 'duoPitch', 'list', 'pitch'],
        PosterCategory.suspended => const ['photo', 'plain'],
        PosterCategory.poll => const ['winner', 'podium', 'table'],
        PosterCategory.weekAwards => const ['classic'],
        PosterCategory.playoff => const ['classic'],
      },
      pill => switch (c) {
        PosterCategory.fixture ||
        PosterCategory.results ||
        PosterCategory.standings => const ['pill'],
        _ => const <String>[],
      },
      cross => switch (c) {
        PosterCategory.matchDay ||
        PosterCategory.matchResult ||
        PosterCategory.fixture ||
        PosterCategory.results ||
        PosterCategory.standings => const ['cross'],
        _ => const <String>[],
      },
      _ => const <String>[],
    };
    if (coded.isNotEmpty) return coded;
    return moreTemplateKey != null && hasLayout ? const [tpl] : const [];
  }

  /// Kategorinin varsayılan tasarımı; null: türün kendi seçimi (ankette
  /// sorunun türüne göre Kazanan / Tablo).
  String? defaultFor(PosterCategory c, List<String> keys) {
    if (keys.isEmpty) return null;
    if (this == classic && c == PosterCategory.poll) return null;
    return keys.first;
  }

  /// Kategorideki ilk tasarım anahtarı; aile bu türü çizmiyorsa null.
  String? designFor(PosterCategory c, {bool hasLayout = false}) =>
      designsFor(c, hasLayout: hasLayout).firstOrNull;

  /// Haftanın Enleri'nde ailenin tasarımı (`WeekAwardDesign` adı).
  String get weekAwardsKey => switch (this) {
    classic => 'classic',
    pill => 'pill',
    cross => 'cross',
    dalga => 'dalga',
    forma => 'forma',
    bolme => 'bolme',
    arena => 'arena',
  };

  static PosterFamily? of(Object? key) {
    final k = (key ?? '').toString().trim();
    for (final f in values) {
      if (f.key == k) return f;
    }
    return null;
  }
}

/// Bir kategorinin seçimi: [off] kapatılan tasarımlar (pencerede çıkmaz),
/// geri kalan hepsi görünür. [on] eski sürümlerin yazdığı "yalnız bunlar"
/// listesi: okunur ama artık yazılmaz. Tasarım anahtarları pencerelerdeki
/// enum adlarıdır (`template` = turnuva tasarımı).
@immutable
class PosterCategoryPrefs {
  const PosterCategoryPrefs({
    this.on = const [],
    this.off = const [],
    this.def,
    this.tpl,
  });

  static const empty = PosterCategoryPrefs();

  final List<String> on;
  final List<String> off;
  final String? def;

  /// Kategorinin turnuva tasarımı (`poster_templates.key`).
  final String? tpl;

  bool get isEmpty => on.isEmpty && off.isEmpty && def == null && tpl == null;

  bool allows(String key) =>
      !off.contains(key) && (on.isEmpty || on.contains(key));

  static PosterCategoryPrefs parse(Object? raw) {
    if (raw is! Map) return empty;
    final on = raw['on'];
    final off = raw['off'];
    String? s(Object? v) {
      final t = (v ?? '').toString().trim();
      return t.isEmpty ? null : t;
    }

    return PosterCategoryPrefs(
      on: on is List ? [for (final v in on) ?s(v)] : const [],
      off: off is List ? [for (final v in off) ?s(v)] : const [],
      def: s(raw['def']),
      tpl: s(raw['tpl']),
    );
  }

  Map<String, Object> toJson() => {
    if (on.isNotEmpty) 'on': on,
    if (off.isNotEmpty) 'off': off,
    'def': ?def,
    'tpl': ?tpl,
  };

  PosterCategoryPrefs copyWith({
    List<String>? on,
    List<String>? off,
    String? def,
    bool clearDef = false,
    String? tpl,
    bool clearTpl = false,
  }) => PosterCategoryPrefs(
    on: on ?? this.on,
    off: off ?? this.off,
    def: clearDef ? null : (def ?? this.def),
    tpl: clearTpl ? null : (tpl ?? this.tpl),
  );

  /// Penceredeki seçenekler: kapatılmamış olanlar (hiçbiri kalmıyorsa
  /// hepsi), varsayılan en başta.
  List<T> apply<T>(List<T> items, String Function(T) keyOf) {
    var list = [
      for (final i in items)
        if (allows(keyOf(i))) i,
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
  static final Map<String, PosterFamily?> _families = {};

  /// Ailenin saklandığı anahtar (kategori değil; `_` ile başlayanlar
  /// kategori olarak okunmaz).
  static const familyKey = '_family';

  static Map<String, PosterCategoryPrefs> parseAll(Object? raw) => {
    if (raw is Map)
      for (final e in raw.entries)
        if (!'${e.key}'.startsWith('_'))
          '${e.key}': PosterCategoryPrefs.parse(e.value),
  };

  /// Turnuvanın seçtiği afiş ailesi (yoksa null).
  static PosterFamily? familyOf(Object? raw) =>
      raw is Map ? PosterFamily.of(raw[familyKey]) : null;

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
      _families[lid] = familyOf(row?['poster_designs']);
      return all;
    } catch (e) {
      debugPrint('Afiş tasarım seçimi okunamadı: $e');
      return _cache[lid] ?? const {};
    }
  }

  /// Turnuvanın afiş ailesi (son okumadan; okunmamışsa sunucudan).
  static Future<PosterFamily?> familyFor(String? leagueId) async {
    final lid = (leagueId ?? '').trim();
    if (lid.isEmpty) return null;
    if (!_families.containsKey(lid)) await forLeague(lid);
    return _families[lid];
  }

  static Future<PosterCategoryPrefs> of(
    String? leagueId,
    PosterCategory cat,
  ) async => (await forLeague(leagueId))[cat.key] ?? PosterCategoryPrefs.empty;

  /// Bütün kategorileri ve aileyi kaydeder (boş kategoriler yazılmaz).
  static Future<void> save(
    String leagueId,
    Map<String, PosterCategoryPrefs> all, {
    PosterFamily? family,
  }) async {
    final json = <String, Object>{
      for (final e in all.entries)
        if (!e.value.isEmpty) e.key: e.value.toJson(),
      familyKey: ?family?.key,
    };
    await Supabase.instance.client
        .from('leagues')
        .update({'poster_designs': json})
        .eq('id', leagueId);
    _cache[leagueId] = {...all};
    _families[leagueId] = family;
  }
}
