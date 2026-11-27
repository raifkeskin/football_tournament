import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import 'iap_gate.dart';

/// Sezon ücret durumu (`season_billing` RPC).
class SeasonBilling {
  const SeasonBilling({
    required this.feePerMatch,
    required this.totalMatches,
    required this.paidMatches,
    required this.dueMatches,
    required this.dueAmount,
  });

  final double? feePerMatch;
  final int totalMatches;
  final int paidMatches;
  final int dueMatches;
  final double dueAmount;

  factory SeasonBilling.fromMap(Map<String, dynamic> m) {
    double? d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');
    int i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return SeasonBilling(
      feePerMatch: d(m['fee_per_match']),
      totalMatches: i(m['total_matches']),
      paidMatches: i(m['paid_matches']),
      dueMatches: i(m['due_matches']),
      dueAmount: d(m['due_amount']) ?? 0,
    );
  }
}

/// Bir ödeme olayı (ekran dinler).
class IapEvent {
  const IapEvent(this.kind, {this.message, this.seasonId});

  /// pending | success | error | canceled
  final String kind;
  final String? message;
  final String? seasonId;
}

/// Mağaza ödemesi: ürünleri çeker, maç paketi alır, her ödemeyi sunucuya
/// (iap-verify) doğrulatır; sunucu "tamam" demeden işlem bitirilmez
/// (kesilen ödeme uygulama yeniden açılınca tekrar doğrulanır).
class IapService {
  IapService._();
  static final instance = IapService._();

  static SupabaseClient get _sb => Supabase.instance.client;
  static const _seasonKey = 'iap_season_for_';

  StreamSubscription<List<PurchaseDetails>>? _sub;
  final _events = StreamController<IapEvent>.broadcast();
  Stream<IapEvent> get events => _events.stream;

  /// Satın alma dinleyicisini başlatır (bir kez). Kapı kapalıysa mağazaya
  /// hiç dokunulmaz.
  void ensureStarted(AppSessionState s) {
    if (_sub != null || !IapGate.supported) return;
    if (!IapGate.tournamentOn(s) && !IapGate.premiumOn(s)) return;
    _sub = InAppPurchase.instance.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) =>
          _events.add(IapEvent('error', message: 'Ödeme alınamadı.')),
    );
    // Android: doğrulanmadan kalan (tüketilmemiş / onaylanmamış) ödemeler
    // akışa kendiliğinden gelmez; açılışta bir kez sorulur.
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_recoverAndroid());
    }
  }

  Future<void> _recoverAndroid() async {
    try {
      final add = InAppPurchase.instance
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final r = await add.queryPastPurchases();
      final known = {
        ...AppSettings.iapMatchPacks.value.keys,
        ...AppSettings.iapPremiumProducts.value.keys,
      };
      for (final p in r.pastPurchases) {
        if (p.status != PurchaseStatus.purchased) continue;
        if (!known.contains(p.productID)) continue;
        final packUnconsumed =
            AppSettings.iapMatchPacks.value.containsKey(p.productID);
        // Paket tüketilmemişse ya da abonelik onaylanmamışsa doğrulanmamış.
        if (packUnconsumed || p.pendingCompletePurchase) await _verify(p);
      }
    } catch (_) {}
  }

  Future<SeasonBilling?> billing(String seasonId) async {
    final rows = await _sb.rpc('season_billing', params: {'p_season': seasonId});
    if (rows is List && rows.isNotEmpty) {
      return SeasonBilling.fromMap(Map<String, dynamic>.from(rows.first as Map));
    }
    return null;
  }

  /// Mağazadaki maç paketleri (maç sayısına göre büyükten küçüğe).
  Future<List<(ProductDetails, int)>> matchPacks() async {
    final packs = AppSettings.iapMatchPacks.value;
    if (packs.isEmpty || !await InAppPurchase.instance.isAvailable()) {
      return const [];
    }
    final res = await InAppPurchase.instance.queryProductDetails(
      packs.keys.toSet(),
    );
    final out = [
      for (final p in res.productDetails)
        if (packs[p.id] != null) (p, packs[p.id]!),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  /// Eksik maçı karşılayan paket planı: büyükten küçüğe (40 → 20 + 20).
  static List<(ProductDetails, int)> plan(
    List<(ProductDetails, int)> packs,
    int due,
  ) {
    final out = <(ProductDetails, int)>[];
    var left = due;
    for (final p in packs) {
      while (left >= p.$2) {
        out.add(p);
        left -= p.$2;
      }
    }
    // Kalan (en küçük paketten az) olmaz: 1 maçlık paket her zaman var.
    // Yoksa en küçük paketle tamamlanır (fazla ödeme kredi olarak kalır).
    if (left > 0 && packs.isNotEmpty) out.add(packs.last);
    return out;
  }

  /// Bir maç paketi satın al (mağaza penceresi açılır).
  Future<void> buyMatchPack(ProductDetails p, String seasonId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_seasonKey${p.id}', seasonId);
    await InAppPurchase.instance.buyConsumable(
      purchaseParam: PurchaseParam(
        productDetails: p,
        // iOS appAccountToken / Android obfuscatedAccountId: sunucu, ödemenin
        // bu hesaba ait olduğunu bununla denetler.
        applicationUserName: _sb.auth.currentUser?.id,
      ),
      // Android'de tüketimi sunucu yapar (doğruladıktan sonra).
      autoConsume: false,
    );
  }

  // ───────────── Premium ─────────────

  /// Premium durumu (has_premium); null = henüz bilinmiyor.
  final premium = ValueNotifier<bool?>(null);
  DateTime? _premiumAt;

  /// Premium mi? Kısa süre (5 dk) önbellekten; [force] ile sunucudan.
  Future<bool> hasPremium({bool force = false}) async {
    if (_sb.auth.currentUser == null) return false;
    final at = _premiumAt;
    if (!force &&
        premium.value != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5)) {
      return premium.value!;
    }
    try {
      final v = await _sb.rpc('has_premium') == true;
      premium.value = v;
      _premiumAt = DateTime.now();
      return v;
    } catch (_) {
      return premium.value ?? false;
    }
  }

  /// Aboneliğin bitişi (kendi satırı; yoksa null).
  Future<DateTime?> premiumExpiry() async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = await _sb
        .from('premium_subscriptions')
        .select('expires_at')
        .eq('user_id', uid)
        .inFilter('status', ['active', 'grace'])
        .order('expires_at', ascending: false)
        .limit(1);
    if (rows.isEmpty) return null;
    return DateTime.tryParse('${rows.first['expires_at']}')?.toLocal();
  }

  /// Mağazadaki premium abonelikleri (dönem: month / year).
  Future<List<(ProductDetails, String)>> premiumProducts() async {
    final ids = AppSettings.iapPremiumProducts.value;
    if (ids.isEmpty || !await InAppPurchase.instance.isAvailable()) {
      return const [];
    }
    final res = await InAppPurchase.instance.queryProductDetails(
      ids.keys.toSet(),
    );
    final out = [
      for (final p in res.productDetails)
        if (ids[p.id] != null) (p, ids[p.id]!),
    ]..sort((a, b) => b.$2.compareTo(a.$2)); // year önce
    return out;
  }

  Future<void> buyPremium(ProductDetails p) =>
      InAppPurchase.instance.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: p,
          applicationUserName: _sb.auth.currentUser?.id,
        ),
      );

  /// Satın Alımları Geri Yükle (cihazı değiştiren / uygulamayı silen).
  Future<void> restore() => InAppPurchase.instance.restorePurchases();

  Future<void> _onPurchases(List<PurchaseDetails> list) async {
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _events.add(const IapEvent('pending'));
        case PurchaseStatus.canceled:
          await _complete(p);
          _events.add(const IapEvent('canceled'));
        case PurchaseStatus.error:
          await _complete(p);
          _events.add(IapEvent('error', message: 'Ödeme tamamlanamadı.'));
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verify(p);
      }
    }
  }

  Future<void> _verify(PurchaseDetails p) async {
    final isPack = AppSettings.iapMatchPacks.value.containsKey(p.productID);
    final prefs = await SharedPreferences.getInstance();
    final seasonId = prefs.getString('$_seasonKey${p.productID}');
    if (isPack && seasonId == null) {
      // Hangi sezon için alındığı bilinmiyor: işlem açık kalır, admin
      // elle kredi verebilir. (Normalde olmaz: satın almadan önce yazılır.)
      _events.add(IapEvent('error', message: 'Ödeme sezona bağlanamadı.'));
      return;
    }
    final android = defaultTargetPlatform == TargetPlatform.android;
    try {
      final res = await _sb.functions.invoke(
        'iap-verify',
        body: {
          'platform': android ? 'android' : 'ios',
          'productId': p.productID,
          'seasonId': ?seasonId,
          if (android)
            'purchaseToken': p.verificationData.serverVerificationData
          else
            'transactionId': p.purchaseID,
        },
      );
      final data = res.data;
      if (data is Map && data['ok'] == true) {
        await _complete(p);
        if (isPack) {
          await prefs.remove('$_seasonKey${p.productID}');
        } else {
          await hasPremium(force: true);
        }
        _events.add(
          IapEvent(isPack ? 'success' : 'premium', seasonId: seasonId),
        );
      } else {
        _events.add(IapEvent('error', message: 'Ödeme doğrulanamadı.'));
      }
    } on FunctionException catch (e) {
      final d = e.details;
      if (e.status == 403 && d is Map && d['error'] == 'other_user') {
        // Mağaza hesabındaki satın alma başka bir uygulama hesabına ait.
        await _complete(p);
        _events.add(
          IapEvent(
            'error',
            message: 'Bu satın alma başka bir hesaba ait.',
          ),
        );
        return;
      }
      // Geçici hata: işlem bitirilmez, uygulama açılınca yeniden denenir.
      _events.add(
        IapEvent(
          'error',
          message: 'Ödeme alındı, onay bekleniyor. Birazdan tekrar bakın.',
        ),
      );
    } catch (_) {
      _events.add(
        IapEvent(
          'error',
          message: 'Ödeme alındı, onay bekleniyor. Birazdan tekrar bakın.',
        ),
      );
    }
  }

  Future<void> _complete(PurchaseDetails p) async {
    if (!p.pendingCompletePurchase) return;
    try {
      await InAppPurchase.instance.completePurchase(p);
    } catch (_) {}
  }
}
