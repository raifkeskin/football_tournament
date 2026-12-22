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
  static void put(String teamId, {String? first, String? second, String? style}) {
    if (teamId.isEmpty) return;
    _kits[teamId] = (first: first, second: second, style: style);
    version.value++;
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
