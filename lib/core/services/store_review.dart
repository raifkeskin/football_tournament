import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'view_as.dart';

/// Mağaza puanı: telefonun kendi değerlendirme penceresi (uygulamadan
/// çıkmadan yıldız). Sonuna kadar izlenen gol / önemli an videoları sayılır;
/// video sayfası kapanınca koşullar tutuyorsa istenir. Pencerenin gerçekten
/// çıkıp çıkmadığına telefon karar verir (iPhone yılda en çok 3 kez).
///
/// Ayar `app_settings.store_review` (sürümsüz değişir):
/// `{"enabled": true, "every_days": 30, "min_videos": 3, "min_days": 7}`
/// min_days: ilk izlenen videodan bu yana geçmesi gereken gün.
/// Deneme: `"test_users": ["<auth uid>"], "test_round": 1` — listedeki hesap
/// uygulamayı açınca pencere sayaçlara bakılmadan bir kez istenir;
/// test_round artırılınca yeniden istenir.
class StoreReview {
  StoreReview._();

  static const _kCount = 'store_review_videos';
  static const _kLast = 'store_review_last';
  static const _kFirst = 'store_review_first';
  static const _kTestRound = 'store_review_test_round';

  static Map<String, dynamic>? _cfg;
  static bool _askedThisSession = false;

  static Future<Map<String, dynamic>> _config() async {
    if (_cfg != null) return _cfg!;
    try {
      final row = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'store_review')
          .maybeSingle();
      final v = row?['value'];
      _cfg = v is Map ? Map<String, dynamic>.from(v) : const {};
    } catch (_) {
      return const {};
    }
    return _cfg!;
  }

  static int _int(Map<String, dynamic> c, String k, int d) {
    final v = c[k];
    return v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? d;
  }

  /// Açılışta: deneme listesindeki hesaba pencere bir kez istenir.
  static Future<void> maybeAskTester() async {
    // Gözlem modunda pencere adminin cihazında açılmasın.
    if (kIsWeb || _askedThisSession || ViewAs.isOn) return;
    try {
      final uid = Me.id;
      if (uid == null) return;
      final c = await _config();
      final users = c['test_users'];
      if (users is! List || !users.contains(uid)) return;
      final round = _int(c, 'test_round', 1);
      final p = await SharedPreferences.getInstance();
      if ((p.getInt(_kTestRound) ?? 0) >= round) return;
      final r = InAppReview.instance;
      if (!await r.isAvailable()) return;
      _askedThisSession = true;
      await p.setInt(_kTestRound, round);
      await r.requestReview();
    } catch (_) {}
  }

  /// Bir video sonuna kadar izlendi.
  static Future<void> videoWatched() async {
    if (kIsWeb) return;
    try {
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!p.containsKey(_kFirst)) await p.setInt(_kFirst, now);
      await p.setInt(_kCount, (p.getInt(_kCount) ?? 0) + 1);
    } catch (_) {}
  }

  /// Video sayfası kapandıktan sonra çağrılır; koşullar tutarsa istenir.
  static Future<void> maybeAsk() async {
    if (kIsWeb || _askedThisSession || ViewAs.isOn) return;
    try {
      final c = await _config();
      if (c['enabled'] != true) return;
      final p = await SharedPreferences.getInstance();
      final count = p.getInt(_kCount) ?? 0;
      final first = p.getInt(_kFirst);
      final last = p.getInt(_kLast) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      const day = 24 * 3600 * 1000;
      if (count < _int(c, 'min_videos', 3) || first == null) return;
      if (now - first < _int(c, 'min_days', 7) * day) return;
      if (now - last < _int(c, 'every_days', 30) * day) return;
      final r = InAppReview.instance;
      if (!await r.isAvailable()) return;
      _askedThisSession = true;
      await p.setInt(_kLast, now);
      await p.setInt(_kCount, 0);
      // Sayfa geçişi bitsin.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await r.requestReview();
    } catch (_) {}
  }
}
