import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

// Kullanıcı Gözünden Gör (yalnız admin, salt okunur).
//
// Adminin kendi oturumu hiç değişmez. Gözlem açıkken uygulamanın sunucu
// istekleri `x-view-as` başlığını taşır; sunucu (pgrst_pre_request) bu
// istekleri seçilen kişinin kimliğiyle ve salt okunur çalıştırır, yazmaları
// reddeder. Uygulama tarafında da tablo yazmaları, dosya yükleme, sunucu
// fonksiyonları ve oturum değişiklikleri sunucuya gitmeden durdurulur.

/// Gözlemdeki hesap.
@immutable
class ViewAsTarget {
  const ViewAsTarget({
    required this.id,
    required this.user,
    required this.name,
    required this.subtitle,
    required this.endsAt,
  });

  /// Sunucudaki gözlem kaydı (istek başlığı).
  final String id;

  /// Seçilen kişinin hesabı: uygulama gözlem boyunca onu "giriş yapan"
  /// sayar (bkz. [Me]).
  final User user;
  final String name;
  final String subtitle;

  /// Kayıt sunucuda 30 dk sonra kapanır; uygulama biraz önce çıkar.
  final DateTime endsAt;
}

/// Uygulamanın gördüğü hesap: normalde giriş yapan kişi, gözlem modunda
/// seçilen kişi. Kimliğe göre okunan yerlerde bu kullanılır; giriş/çıkış
/// akışları ve cihaz kayıtları gerçek oturuma (auth.currentUser) bakar.
abstract final class Me {
  static User? get user =>
      ViewAs.target.value?.user ?? Supabase.instance.client.auth.currentUser;

  static String? get id => user?.id;
}

abstract final class ViewAs {
  static final target = ValueNotifier<ViewAsTarget?>(null);

  static bool get isOn => target.value != null;

  static const blockedText = 'Gözlem modunda değişiklik yapılamaz.';
  static const _header = 'x-view-as';

  /// Gözlem süresi bitince ya da sunucu kaydı kapanınca (main.dart atar):
  /// uygulama adminin kendi hesabına döner.
  static Future<void> Function({bool expired})? onEnd;

  /// Uyarı balonları için kök ScaffoldMessenger.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  static Timer? _timer;

  static void begin(ViewAsTarget t) {
    _timer?.cancel();
    target.value = t;
    final left = t.endsAt.difference(DateTime.now());
    _timer = Timer(left.isNegative ? Duration.zero : left, () {
      if (target.value?.id == t.id) onEnd?.call(expired: true);
    });
  }

  static void end() {
    _timer?.cancel();
    _timer = null;
    target.value = null;
  }

  /// Başlık eklenmeyen RPC'ler: gözlemin kendisi ve adminin kendi cihaz
  /// kayıtları (hata kaydı, sürüm bilgisi).
  static const _ownRpcs = {
    'view_as_users',
    'view_as_start',
    'view_as_stop',
    'log_client_error',
    'client_ping',
  };

  /// Ekran açılınca kendiliğinden yazan RPC'ler: reddedilince uyarı çıkmaz.
  static const _quietRpcs = {'mark_notifications_read'};

  static DateTime _touchAt = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _warnAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Ekrana dokunuldu (kökteki Listener). Uyarı yalnız dokunuştan hemen
  /// sonraki reddedilen yazmada çıkar; arka plan yazmaları sessiz kalır.
  static void touched() => _touchAt = DateTime.now();

  static void warn() {
    final now = DateTime.now();
    if (now.difference(_touchAt) > const Duration(seconds: 3)) return;
    if (now.difference(_warnAt) < const Duration(seconds: 2)) return;
    _warnAt = now;
    messengerKey.currentState?.showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF0F172A),
        content: Row(
          children: [
            Icon(Icons.visibility_rounded, color: Color(0xFFFACC15), size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                blockedText,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Gözlem açıkken isteği hazırlar: okuma isteklerine başlığı ekler, yazma
  /// isteklerini sunucuya göndermeden reddeder (dönen cevap kullanılır).
  static http.StreamedResponse? prepare(http.BaseRequest r) {
    final t = target.value;
    if (t == null) return null;
    final path = r.url.path;
    final method = r.method.toUpperCase();
    final read = method == 'GET' || method == 'HEAD';
    if (path.startsWith('/rest/v1/')) {
      final seg = path.substring('/rest/v1/'.length);
      if (seg.startsWith('rpc/')) {
        if (_ownRpcs.contains(seg.substring(4))) return null;
        // Fonksiyonlar sunucuda salt okunur çalışır; yazan fonksiyon
        // reddedilir (bkz. [inspect]).
        r.headers[_header] = t.id;
        return null;
      }
      if (!read) return _blocked(r, rest: true);
      r.headers[_header] = t.id;
      return null;
    }
    if (path.startsWith('/storage/v1/')) {
      // İmzalı bağlantı ve listeleme POST'la yapılır ama okumadır.
      if (read ||
          path.startsWith('/storage/v1/object/sign/') ||
          path.startsWith('/storage/v1/object/list/')) {
        return null;
      }
      return _blocked(r);
    }
    if (path.startsWith('/functions/v1/')) return _blocked(r);
    if (path.startsWith('/auth/v1/')) {
      if (read) return null;
      // Adminin kendi oturumunun yenilenmesi.
      if (path == '/auth/v1/token' &&
          r.url.queryParameters['grant_type'] == 'refresh_token') {
        return null;
      }
      return _blocked(r);
    }
    return null;
  }

  static http.StreamedResponse _blocked(
    http.BaseRequest r, {
    bool rest = false,
  }) {
    warn();
    final body = utf8.encode(
      jsonEncode(
        rest
            ? {
                'code': '25006',
                'message': blockedText,
                'details': null,
                'hint': null,
              }
            : {
                'statusCode': '403',
                'code': 'view_as',
                'error': 'view_as',
                'msg': blockedText,
                'message': blockedText,
              },
      ),
    );
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      rest ? 405 : 403,
      contentLength: body.length,
      request: r,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  /// Gözlemdeki isteğin hata cevabı: sunucu yazmayı reddettiyse uyarı (ekranın
  /// kendi hata metni de Türkçe olsun diye cevap gövdesi değişir), gözlem
  /// kaydı kapandıysa adminin hesabına dönüş. Cevap gövdesini döner.
  static List<int> inspect(http.BaseRequest r, int status, List<int> bytes) {
    if (target.value == null || status < 400) return bytes;
    final path = r.url.path;
    if (!path.startsWith('/rest/v1/')) return bytes;
    Object? body;
    try {
      body = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return bytes;
    }
    if (body is! Map) return bytes;
    final code = (body['code'] ?? '').toString();
    final message = (body['message'] ?? '').toString();
    if (code == 'PT403' && message == 'view_as_expired') {
      onEnd?.call(expired: true);
      return bytes;
    }
    if (code != '25006') return bytes;
    final seg = path.substring('/rest/v1/'.length);
    if (!(seg.startsWith('rpc/') && _quietRpcs.contains(seg.substring(4)))) {
      warn();
    }
    return utf8.encode(
      jsonEncode({
        'code': '25006',
        'message': blockedText,
        'details': null,
        'hint': null,
      }),
    );
  }
}
