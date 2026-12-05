import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import 'iap_gate.dart';

/// Mağaza ödeme planı: aynı parça ürünü × adet (tek onay).
class PartPlan {
  const PartPlan({
    required this.unit,
    required this.qty,
    required this.product,
    required this.payable,
  });

  final int unit;
  final int qty;
  final String product;
  final double payable;

  static PartPlan? fromMap(dynamic m) {
    if (m is! Map) return null;
    final unit = (m['unit'] as num?)?.toInt() ?? 0;
    final qty = (m['qty'] as num?)?.toInt() ?? 0;
    final product = '${m['product'] ?? ''}';
    if (unit <= 0 || qty <= 0 || product.isEmpty) return null;
    return PartPlan(
      unit: unit,
      qty: qty,
      product: product,
      payable: (m['payable'] as num?)?.toDouble() ?? (unit * qty).toDouble(),
    );
  }
}

/// Sezon ücret durumu (`season_billing` RPC, tutar üzerinden).
class SeasonBilling {
  const SeasonBilling({
    required this.feePerMatch,
    required this.enforced,
    required this.totalMatches,
    required this.heldMatches,
    required this.totalAmount,
    required this.paidAmount,
    required this.dueAmount,
    required this.parts,
    required this.payments,
  });

  final double? feePerMatch;
  final bool enforced;
  final int totalMatches;
  final int heldMatches;
  final double totalAmount;
  final double paidAmount;
  final double dueAmount;
  final PartPlan? parts;

  /// (tarih, platform, tutar, adet)
  final List<(DateTime?, String, double, int?)> payments;

  factory SeasonBilling.fromMap(Map<String, dynamic> m) {
    double? d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');
    int i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return SeasonBilling(
      feePerMatch: d(m['fee_per_match']),
      enforced: m['enforced'] == true,
      totalMatches: i(m['total_matches']),
      heldMatches: i(m['held_matches']),
      totalAmount: d(m['total_amount']) ?? 0,
      paidAmount: d(m['paid_amount']) ?? 0,
      dueAmount: d(m['due_amount']) ?? 0,
      parts: PartPlan.fromMap(m['parts']),
      payments: [
        for (final p in (m['payments'] as List? ?? const []))
          if (p is Map)
            (
              DateTime.tryParse('${p['at']}')?.toLocal(),
              '${p['platform'] ?? ''}',
              d(p['amount']) ?? 0,
              (p['quantity'] as num?)?.toInt(),
            ),
      ],
    );
  }
}

/// Bir ödeme olayı (ekran dinler).
class IapEvent {
  const IapEvent(this.kind, {this.message, this.seasonId, this.result});

  /// pending | success | error | canceled | premium
  final String kind;
  final String? message;
  final String? seasonId;

  /// Parça ödemesinde sunucu cevabı (converted, league_id, season_id, paid…).
  final Map<String, dynamic>? result;
}

/// Mağaza ödemesi: ürünleri çeker, maç paketi alır, her ödemeyi sunucuya
/// (iap-verify) doğrulatır; sunucu "tamam" demeden işlem bitirilmez
/// (kesilen ödeme uygulama yeniden açılınca tekrar doğrulanır).
class IapService {
  IapService._();
  static final instance = IapService._();

  static SupabaseClient get _sb => Supabase.instance.client;
  static const _targetKey = 'iap_target_for_';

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
      final premium = AppSettings.iapPremiumProducts.value.keys.toSet();
      for (final p in r.pastPurchases) {
        if (p.status != PurchaseStatus.purchased) continue;
        // Parça tüketilmemişse ya da abonelik onaylanmamışsa doğrulanmamış.
        if (isPart(p.productID) ||
            (premium.contains(p.productID) && p.pendingCompletePurchase)) {
          await _verify(p);
        }
      }
    } catch (_) {}
  }

  /// Turnuva ödeme parçası ürünü mü (`parca_<tutar>`)?
  static bool isPart(String productId) => productId.startsWith(partPrefix);
  static const partPrefix = 'parca_';

  /// Sunucudaki billing_parts ile aynı bölme (ekranda gösterim için;
  /// ödemede sunucunun planı geçerli).
  static PartPlan? planFor(
    double amount, {
    int step = 100,
    int max = 11000,
    int maxParts = 10,
  }) {
    final amt = amount.floor();
    if (amt <= 0) return null;
    PartPlan mk(int u, int n) => PartPlan(
      unit: u,
      qty: n,
      product: '$partPrefix$u',
      payable: (u * n).toDouble(),
    );
    if (amt <= step) return mk(step, 1);
    final n0 = (amt / max).ceil();
    for (var n = n0 < 1 ? 1 : n0; n <= maxParts; n++) {
      if (amt % (n * step) == 0) return mk(amt ~/ n, n);
    }
    if (n0 > maxParts) return null;
    return mk((amt / n0 / step).floor() * step, n0);
  }

  Future<SeasonBilling?> billing(String seasonId) async {
    final m = await _sb.rpc('season_billing', params: {'p_season': seasonId});
    if (m is Map) return SeasonBilling.fromMap(Map<String, dynamic>.from(m));
    return null;
  }

  /// Hazırlık kontrolü: örnek parça ürünlerinden mağazada bulunan sayısı.
  static const sampleParts = {
    'parca_100',
    'parca_1000',
    'parca_10000',
    'parca_11000',
  };
  Future<int> sampleCount() async {
    if (!await InAppPurchase.instance.isAvailable()) return 0;
    final res = await InAppPurchase.instance.queryProductDetails(sampleParts);
    return res.productDetails.length;
  }

  /// Parça × adet öde (tek onay). iOS'ta adet uygulamadan gelir; Android'de
  /// Google Play penceresinde kullanıcı seçer (sunucu ödenen adedi sayar).
  /// Ürün mağazada yoksa hata metni döner.
  Future<String?> buyParts(
    PartPlan plan, {
    String? requestId,
    String? seasonId,
  }) async {
    if (!await InAppPurchase.instance.isAvailable()) {
      return 'Mağaza şu an kullanılamıyor.';
    }
    final res = await InAppPurchase.instance.queryProductDetails({
      plan.product,
    });
    if (res.productDetails.isEmpty) return 'Ödeme şu an kullanılamıyor.';
    final p = res.productDetails.first;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_targetKey${p.id}',
      requestId != null ? 'r:$requestId' : 's:$seasonId',
    );
    final uid = _sb.auth.currentUser?.id;
    await InAppPurchase.instance.buyConsumable(
      purchaseParam: defaultTargetPlatform == TargetPlatform.iOS
          ? AppStorePurchaseParam(
              productDetails: p,
              quantity: plan.qty,
              applicationUserName: uid,
            )
          : PurchaseParam(productDetails: p, applicationUserName: uid),
      // Android'de tüketimi sunucu yapar (doğruladıktan sonra).
      autoConsume: false,
    );
    return null;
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
    final isPack = isPart(p.productID);
    final prefs = await SharedPreferences.getInstance();
    final target = prefs.getString('$_targetKey${p.productID}');
    final requestId = target != null && target.startsWith('r:')
        ? target.substring(2)
        : null;
    final seasonId = target != null && target.startsWith('s:')
        ? target.substring(2)
        : null;
    if (isPack && target == null) {
      // Hangi turnuva için alındığı bilinmiyor: işlem açık kalır, admin
      // elle işler. (Normalde olmaz: satın almadan önce yazılır.)
      _events.add(IapEvent('error', message: 'Ödeme turnuvaya bağlanamadı.'));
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
          'requestId': ?requestId,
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
          await prefs.remove('$_targetKey${p.productID}');
        } else {
          await hasPremium(force: true);
        }
        final result = data['result'];
        _events.add(
          IapEvent(
            isPack ? 'success' : 'premium',
            seasonId: seasonId,
            result: result is Map ? Map<String, dynamic>.from(result) : null,
          ),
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
