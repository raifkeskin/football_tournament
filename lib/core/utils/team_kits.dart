import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'team_colors.dart';

/// Forma deseni (teams.jersey_style): düz, çizgili, parçalı.
enum JerseyPattern { plain, stripes, half }

JerseyPattern jerseyPatternOf(String? raw) => switch (raw) {
  'stripes' => JerseyPattern.stripes,
  'half' => JerseyPattern.half,
  _ => JerseyPattern.plain,
};

/// Dizilişte formanın ikinci rengi ve deseni.
typedef JerseyKit = ({Color stripe, JerseyPattern pattern});

/// Kaleci forması adayları (sırayla denenir). Yeşil yok: saha yeşil.
const kKeeperKitColors = <Color>[
  Color(0xFFFACC15), // sarı
  Color(0xFFDC2626), // kırmızı
  Color(0xFF111827), // siyah
  Color(0xFFF97316), // turuncu
  Color(0xFF06B6D4), // turkuaz
  Color(0xFF7C3AED), // mor
  Color(0xFFEC4899), // pembe
  Color(0xFF9CA3AF), // gri
];

/// İki rengin göze yakın uzaklığı ("redmean" RGB; 0 – ~765).
double _colorDistance(Color a, Color b) {
  final r1 = a.r * 255, g1 = a.g * 255, b1 = a.b * 255;
  final r2 = b.r * 255, g2 = b.g * 255, b2 = b.b * 255;
  final rm = (r1 + r2) / 2;
  final dr = r1 - r2, dg = g1 - g2, db = b1 - b2;
  return math.sqrt(
    (2 + rm / 256) * dr * dr + 4 * dg * dg + (2 + (255 - rm) / 256) * db * db,
  );
}

/// Kaleci forma rengi: [avoid] renklerinin hepsinden yeterince ayrı ilk
/// aday; hiçbiri yeterince ayrı değilse en uzak olanı. Forma düz çizilir.
Color keeperKitColor(Iterable<Color?> avoid) {
  final list = avoid.whereType<Color>().toList();
  if (list.isEmpty) return kKeeperKitColors.first;
  var best = kKeeperKitColors.first;
  var bestD = -1.0;
  for (final c in kKeeperKitColors) {
    final d = list.map((a) => _colorDistance(a, c)).reduce(math.min);
    if (d >= 200) return c;
    if (d > bestD) {
      bestD = d;
      best = c;
    }
  }
  return best;
}

/// Bir maçın iki kalecisi: ikisi de iki takımın renklerinden ayrı, deplasman
/// kalecisi ev sahibi kalecisinden de ayrı. Tek takımlı afiş de aynı
/// rengi kullanır (ev / deplasman sırasıyla).
({Color home, Color away}) keeperKitPair(
  Iterable<Color?> homeColors,
  Iterable<Color?> awayColors,
) {
  final all = [...homeColors, ...awayColors];
  final home = keeperKitColor(all);
  return (home: home, away: keeperKitColor([...all, home]));
}

/// Kaleci formasının kenarı ve numarası: açık formada koyu, koyuda açık.
Color keeperBorderColor(Color c) => c.computeLuminance() > 0.35
    ? Color.lerp(c, const Color(0xFF000000), 0.45)!
    : const Color(0xFFFFFFFF);
Color keeperNumberColor(Color c) => c.computeLuminance() > 0.35
    ? const Color(0xFF0B1220)
    : const Color(0xFFFFFFFF);

/// Takımların renk + forma deseni önbelleği (dizilişteki forma çizimi).
/// Uygulama oturumu boyunca bir kez okunur.
class TeamKits {
  TeamKits._();

  static final _kits =
      <String, ({String? first, String? second, String? style})>{};
  static final _pending = <String>{};

  /// Yeni takımlar yüklendikçe artar (formalar yeniden çizilir).
  static final version = ValueNotifier<int>(0);

  static Future<void> ensure(Iterable<String?> ids) async {
    final missing = ids
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .where((id) => !_kits.containsKey(id) && !_pending.contains(id))
        .toSet();
    if (missing.isEmpty) return;
    _pending.addAll(missing);
    try {
      final rows = await Supabase.instance.client
          .from('teams')
          .select('id, first_color, second_color, jersey_style')
          .inFilter('id', missing.toList());
      for (final r in rows) {
        _kits[r['id'].toString()] = (
          first: r['first_color']?.toString(),
          second: r['second_color']?.toString(),
          style: r['jersey_style']?.toString(),
        );
      }
      version.value++;
    } catch (_) {
      // Okunamazsa forma düz kalır.
    } finally {
      _pending.removeAll(missing);
    }
  }

  /// Takım ayarı kaydedilince: formalar uygulamayı yeniden açmadan yeni
  /// desen / renklerle çizilir.
  static void put(
    String teamId, {
    String? first,
    String? second,
    String? style,
  }) {
    if (teamId.isEmpty) return;
    _kits[teamId] = (first: first, second: second, style: style);
    version.value++;
  }

  /// Takımın kayıtlı iki rengi (önbellekte yoksa boş).
  static List<Color?> colorsOf(String? teamId) {
    final k = teamId == null ? null : _kits[teamId];
    if (k == null) return const [];
    return [parseHexColor(k.first), parseHexColor(k.second)];
  }

  /// Maçın iki kalecisinin forma rengi (bkz. [keeperKitPair]): takımların
  /// kayıtlı renkleri ve ekranda çizilen renkleri ([homeColor], [awayColor])
  /// dışında.
  static ({Color home, Color away}) keepers(
    String? homeTeamId,
    String? awayTeamId, {
    Color? homeColor,
    Color? awayColor,
  }) {
    return keeperKitPair(
      [...colorsOf(homeTeamId), homeColor],
      [...colorsOf(awayTeamId), awayColor],
    );
  }

  /// [color] ile çizilen formanın deseni ve ikinci rengi. Forma takımın
  /// renklerinden biriyle çizilmiyorsa (kaleci, seçili oyuncu) ya da desen
  /// düzse null: düz forma.
  static JerseyKit? kitFor(String? teamId, Color color) {
    final k = teamId == null ? null : _kits[teamId];
    if (k == null) return null;
    final pattern = jerseyPatternOf(k.style);
    if (pattern == JerseyPattern.plain) return null;
    const white = Color(0xFFFFFFFF);
    final f = parseHexColor(k.first);
    final s = parseHexColor(k.second);
    final v = color.toARGB32();
    Color? stripe;
    if (f != null && f.toARGB32() == v) {
      stripe = s ?? white;
    } else if (s != null && s.toARGB32() == v) {
      stripe = f ?? white;
    } else if (v == 0xFF334155) {
      // Renkleri rakiple çakışan deplasman: nötr zemin + ana renk.
      stripe = f;
    }
    if (stripe == null || stripe.toARGB32() == v) return null;
    return (stripe: stripe, pattern: pattern);
  }
}
