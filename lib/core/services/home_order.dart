import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'view_as.dart';

/// Ana sayfa kartlarının sırası.
/// * Varsayılan sıra: app_settings `home_card_order` (admin, Admin Paneli ›
///   Ana Sayfa Varsayılan Sırası). Anahtar yoksa [appDefault].
/// * Kişinin sırası: `user_home_prefs` (hesapta) + cihazda kopya (anında
///   açılış için). Düzenleme yapmamış herkes varsayılanı görür.
/// * Sırada olmayan yeni kart varsayılandaki yerine eklenir; bilinmeyen
///   anahtar atlanır (eski / yeni sürüm uyumu).
abstract final class HomeOrder {
  static const settingKey = 'home_card_order';

  /// Uygulamanın kendi varsayılanı (ayar yokken; bugünkü sıra).
  static const appDefault = <String>[
    'sana_ozel',
    'mac_ozetleri',
    'gol_videolari',
    'siradaki',
    'takip',
    'haberler',
    'bu_hafta',
    'ertelenen',
    'puan',
    'krallik',
    'asist',
    'cezalilar',
    'gecen_hafta',
    'enler',
  ];

  static const labels = <String, String>{
    'sana_ozel': 'Sana Özel',
    'mac_ozetleri': 'Maç Özetleri',
    'gol_videolari': 'Haftanın Golleri',
    'siradaki': 'Takımının Maçı',
    'takip': 'Takip Ettiklerim',
    'haberler': 'Haberler',
    'bu_hafta': 'Bu Haftanın Maçları',
    'ertelenen': 'Ertelenen Maçlar',
    'puan': 'Puan Durumu',
    'krallik': 'Gol Krallığı',
    'asist': 'Asist Krallığı',
    'cezalilar': 'Cezalılar',
    'gecen_hafta': 'Geçen Haftanın Sonuçları',
    'enler': 'Turnuvanın Enleri',
  };

  /// Kartın ne zaman göründüğü (düzenleme ekranında alt satır).
  static const notes = <String, String>{
    'sana_ozel': 'Futbolculara',
    'mac_ozetleri': 'Maç özeti olunca',
    'gol_videolari': 'Gol videosu olunca',
    'siradaki': 'Takım sorumlusuna',
    'takip': 'Takım takip edince',
    'ertelenen': 'Ertelenen maç olunca',
    'asist': 'Asist tutulan turnuvada',
    'cezalilar': 'Cezalı oyuncu olunca',
  };

  /// Admin'in belirlediği varsayılan (null = uygulamanınki).
  static final defaultOrder = ValueNotifier<List<String>?>(null);

  /// Kişinin kendi sırası (null = varsayılanı kullanır). Çizim sırasında
  /// sessiz değişir ([ensureFor]); arkadan gelen değişiklik [changes] ile.
  static List<String>? _mine;
  static List<String>? get mine => _mine;
  static bool get hasOwn => _mine != null;

  /// Kişinin sırası arkadan değişti (hesaptan okundu / kaydedildi).
  static final changes = ValueNotifier<int>(0);

  static void _setMine(List<String>? v) {
    _mine = v;
    changes.value++;
  }

  /// Ana sayfadaki "Ana sayfanı düzenle" ipucu kapatıldı mı (cihazda).
  static final tipDismissed = ValueNotifier<bool>(true);

  static const _kTip = 'home_order_tip_done';
  static String _kLocal(String? uid) => 'home_order:${uid ?? '-'}';

  static SharedPreferences? _prefs;
  static String? _loadedFor = '\u0000';
  static final _fetched = <String>{};

  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      tipDismissed.value = _prefs!.getBool(_kTip) ?? false;
    } catch (_) {}
  }

  /// AppSettings.load okur.
  static void applyDefault(Object? v) {
    final list = _parse(v);
    defaultOrder.value = list == null || list.isEmpty ? null : list;
  }

  static List<String>? _parse(Object? v) {
    if (v is! List) return null;
    return [
      for (final x in v)
        if (labels.containsKey(x.toString())) x.toString(),
    ];
  }

  /// Geçerli varsayılan (yeni kartlar eklenmiş).
  static List<String> get defaults =>
      normalize(defaultOrder.value ?? appDefault, base: appDefault);

  /// Ana sayfada uygulanan sıra.
  static List<String> get effective =>
      _mine == null ? defaults : normalize(_mine!, base: defaults);

  /// Bilinmeyenleri atlar, eksik kartları [base]'deki yerlerine ekler.
  static List<String> normalize(
    List<String> list, {
    required List<String> base,
  }) {
    final out = <String>[];
    for (final k in list) {
      if (labels.containsKey(k) && !out.contains(k)) out.add(k);
    }
    for (var i = 0; i < base.length; i++) {
      final k = base[i];
      if (out.contains(k)) continue;
      var at = 0;
      for (var j = i - 1; j >= 0; j--) {
        final p = out.indexOf(base[j]);
        if (p >= 0) {
          at = p + 1;
          break;
        }
      }
      out.insert(at, k);
    }
    return out;
  }

  /// Ana sayfa her çizimde çağırır: hesap değişince cihazdaki kopyayı
  /// hemen, hesaptakini arkadan okur (bir açılışta bir kez).
  static void ensureFor(String? uid) {
    if (uid != _loadedFor) {
      _loadedFor = uid;
      // Sessiz: ana sayfa çizerken çağırır, aynı çizimde yeni sıra kullanılır.
      _mine = _parse(_prefs?.getStringList(_kLocal(uid)));
    }
    if (uid == null || ViewAs.isOn || !_fetched.add(uid)) return;
    _fetch(uid);
  }

  static Future<void> _fetch(String uid) async {
    try {
      final row = await _sb
          .from('user_home_prefs')
          .select('card_order')
          .eq('user_id', uid)
          .maybeSingle();
      if (_loadedFor != uid) return;
      final list = row == null ? null : _parse(row['card_order']);
      final v = list == null || list.isEmpty ? null : list;
      if (!listEquals(v, _mine)) {
        _setMine(v);
        await _writeLocal(uid, v);
      }
    } catch (e) {
      debugPrint('Ana sayfa sırası okunamadı: $e');
      _fetched.remove(uid);
    }
  }

  static Future<void> _writeLocal(String? uid, List<String>? v) async {
    try {
      final p = _prefs ??= await SharedPreferences.getInstance();
      if (v == null) {
        await p.remove(_kLocal(uid));
      } else {
        await p.setStringList(_kLocal(uid), v);
      }
    } catch (_) {}
  }

  /// Kişinin sırası; null = varsayılana dön.
  static Future<void> saveMine(List<String>? order) async {
    final uid = Me.id;
    final v = order == null || listEquals(order, defaults) ? null : order;
    _loadedFor = uid;
    _setMine(v);
    await _writeLocal(uid, v);
    await dismissTip();
    if (uid == null) return;
    if (v == null) {
      await _sb.from('user_home_prefs').delete().eq('user_id', uid);
    } else {
      await _sb.from('user_home_prefs').upsert({
        'user_id': uid,
        'card_order': v,
      }, onConflict: 'user_id');
    }
  }

  /// Yalnız admin: herkesin (düzenleme yapmamış) varsayılan sırası.
  static Future<void> saveDefault(List<String>? order) async {
    if (order == null || listEquals(order, appDefault)) {
      await _sb.from('app_settings').delete().eq('key', settingKey);
      defaultOrder.value = null;
      return;
    }
    await _sb.from('app_settings').upsert({
      'key': settingKey,
      'value': order,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    defaultOrder.value = order;
  }

  static Future<void> dismissTip() async {
    if (tipDismissed.value) return;
    tipDismissed.value = true;
    try {
      final p = _prefs ??= await SharedPreferences.getInstance();
      await p.setBool(_kTip, true);
    } catch (_) {}
  }
}
