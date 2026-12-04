import 'package:supabase_flutter/supabase_flutter.dart';

/// Afiş ve tanıtım görsellerinde fotoğraf izni (2026-12-04): fotoğrafı
/// uygulamada görünen ama "sosyal medya ve tanıtım" izni olmayan
/// futbolcuların fotoğraf, turnuva fotoğrafı ve dekupe adresleri
/// (poster_blocked_photos). Bu adresler afişe girmez; yerine fotoğrafsız
/// (forma / baş harf) görünüm kullanılır. Okunamazsa engel uygulanmaz.
class PosterConsent {
  PosterConsent._();

  static Set<String> _blocked = const {};
  static DateTime? _loadedAt;
  static Future<void>? _loading;

  /// Açılışta ve afiş pencereleri açılırken; 10 dakikadan eskiyse yenilenir.
  static Future<void> ensureLoaded() {
    final at = _loadedAt;
    if (at != null && DateTime.now().difference(at).inMinutes < 10) {
      return Future.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  static Future<void> _load() async {
    try {
      final r = await Supabase.instance.client.rpc('poster_blocked_photos');
      _blocked = {
        for (final u in (r as List? ?? const [])) u.toString().trim(),
      };
      _loadedAt = DateTime.now();
    } catch (_) {
      // Oturum yok / ağ hatası: bir sonraki açılışta yeniden denenir.
    }
  }

  /// Bu adres afişte kullanılabilir mi?
  static bool ok(String? url) {
    final u = (url ?? '').trim();
    return u.isEmpty || !_blocked.contains(u);
  }

  /// İzinliyse adres, değilse boş.
  static String of(String? url) => ok(url) ? (url ?? '').trim() : '';
}
