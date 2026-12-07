import 'package:flutter/material.dart';

/// Paket Merkezi veri modelleri. Kalemler ve paketler veritabanında
/// (package_items, ai_packages); ad, fiyat, içerik sürümsüz değişir.

/// Kalem simgesi: katalogdaki `icon` anahtarı (bilinmeyen → genel simge).
IconData packageItemIcon(String? key) => switch (key) {
  'scan' => Icons.document_scanner_outlined,
  'news' => Icons.newspaper_outlined,
  'movie' => Icons.movie_outlined,
  'moment' => Icons.sports_handball_rounded,
  'face' => Icons.face_retouching_natural_rounded,
  'stats' => Icons.bar_chart_rounded,
  'share' => Icons.ios_share_rounded,
  'poster' => Icons.image_outlined,
  'star' => Icons.star_outline_rounded,
  'camera' => Icons.photo_camera_outlined,
  'live' => Icons.live_tv_rounded,
  _ => Icons.extension_outlined,
};

/// Yeni kalemde seçilebilen simgeler.
const kPackageItemIcons = [
  'scan',
  'news',
  'movie',
  'moment',
  'face',
  'stats',
  'share',
  'poster',
  'star',
  'camera',
  'live',
];

class PackageItem {
  PackageItem.fromMap(Map m)
    : key = '${m['key']}',
      audience = '${m['audience'] ?? 'tournament'}',
      name = '${m['name'] ?? ''}',
      desc = '${m['desc'] ?? ''}',
      icon = m['icon']?.toString(),
      price = (m['price'] as num?)?.toDouble(),
      status = '${m['status'] ?? 'active'}',
      costTl = (m['cost_tl'] as num?)?.toDouble(),
      packages = (m['packages'] as num?)?.toInt() ?? 0;

  final String key;

  /// tournament (kurucu) | user (kullanıcı)
  final String audience;
  final String name;
  final String desc;
  final String? icon;

  /// Kendin Oluştur'da maç başı fiyat (kurucu kalemi).
  final double? price;

  /// active | soon (yakında) | hidden (gizli)
  final String status;

  /// Son 90 günde maç başı bizim maliyet (TL).
  final double? costTl;
  final int packages;

  bool get tournament => audience == 'tournament';
  bool get soon => status == 'soon';
  bool get hidden => status == 'hidden';

  String get statusLabel => switch (status) {
    'soon' => 'Yakında',
    'hidden' => 'Gizli',
    _ => 'Açık',
  };
}

class PackageDef {
  PackageDef.fromMap(Map m)
    : id = m['id']?.toString(),
      name = '${m['name'] ?? ''}',
      audience = '${m['audience'] ?? 'tournament'}',
      badge = m['badge']?.toString(),
      features = [for (final f in (m['features'] as List? ?? const [])) '$f'],
      fee = (m['fee'] as num?)?.toDouble(),
      show = m['show'] == true,
      desc = '${m['desc'] ?? ''}',
      seasons = (m['seasons'] as num?)?.toInt() ?? 0,
      stale = (m['stale'] as num?)?.toInt() ?? 0;

  PackageDef.empty(this.audience)
    : id = null,
      name = '',
      badge = null,
      features = const [],
      fee = null,
      show = false,
      desc = '',
      seasons = 0,
      stale = 0;

  final String? id;
  final String name;
  final String audience;
  final String? badge;
  final List<String> features;
  final double? fee;
  final bool show;
  final String desc;

  /// Bu paketi kullanan sezon sayısı.
  final int seasons;

  /// Paket sonradan değiştiği için eski içerikte kalan sezon sayısı.
  final int stale;

  /// ai_packages_save için (yalnız ad + kalem; diğer alanlar değişmez).
  Map<String, dynamic> get keepItem => {
    'id': id,
    'name': name,
    'features': features,
    'audience': audience,
  };
}

/// Kendin Oluştur ayarı (tournament_pricing.custom).
class CustomPackageCfg {
  CustomPackageCfg.fromMap(Map? m)
    : enabled = m?['enabled'] == true,
      baseFee = (m?['base_fee'] as num?)?.toDouble() ?? 500,
      bundleMin = (m?['bundle_min'] as num?)?.toInt() ?? 3,
      bundlePct = (m?['bundle_pct'] as num?)?.toDouble() ?? 10;

  final bool enabled;
  final double baseFee;
  final int bundleMin;
  final double bundlePct;

  /// Sunucudaki custom_package_fee ile aynı kural.
  ({double raw, double discount, double fee}) feeFor(Iterable<double> prices) {
    final list = prices.toList();
    final raw = baseFee + list.fold<double>(0, (a, p) => a + p);
    final discount = bundleMin > 0 && list.length >= bundleMin
        ? (raw * bundlePct / 100).roundToDouble()
        : 0.0;
    return (raw: raw, discount: discount, fee: raw - discount);
  }
}

/// 1234.5 → "1.234 TL" (küsurat varsa ",50").
String fmtPkgTl(double v) {
  final whole = v.truncateToDouble() == v;
  final s = v.toStringAsFixed(whole ? 0 : 2).split('.');
  final g = s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '$g${s.length > 1 ? ',${s[1]}' : ''} TL';
}

/// Türkçe addan kalem anahtarı: "Maç İstatistiği" → mac_istatistigi.
String packageKeyFromName(String name) {
  const map = {
    'ç': 'c',
    'ğ': 'g',
    'ı': 'i',
    'i̇': 'i',
    'ö': 'o',
    'ş': 's',
    'ü': 'u',
    'â': 'a',
    'î': 'i',
    'û': 'u',
  };
  var s = name.toLowerCase().replaceAll('İ', 'i');
  map.forEach((k, v) => s = s.replaceAll(k, v));
  s = s.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  s = s.replaceAll(RegExp(r'^_+|_+$'), '');
  if (s.isEmpty || !RegExp(r'^[a-z]').hasMatch(s)) s = 'k_$s';
  return s.length > 31 ? s.substring(0, 31).replaceAll(RegExp(r'_+$'), '') : s;
}
