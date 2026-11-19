import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../config/app_config.dart';

/// Katılım Durum Sorgulama bildirimi, Geliyorum / Gelemiyorum düğmeleriyle
/// (yalnız Android). send-push bu cihaza (caps: attend_actions) bildirimi
/// yalnız veri olarak gönderir; bildirimi burası gösterir. Düğme, uygulama
/// açılmadan oyuncunun kişisel anahtarıyla attendance_link_answer çağırır;
/// oturuma gerek yoktur.
class AttendPush {
  AttendPush._();

  /// Aboneliğe yazılan yetenek: bu sürüm düğmeli bildirimi gösterebilir.
  static const cap = 'attend_actions';

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static final _fln = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// Bildirimin kendisine basılınca açılacak adres (NativePush verir).
  static void Function(String url)? onOpen;

  /// Uygulama açıkken düğmeyle cevap verilince (ana sayfa kartı yenilenir).
  static void Function()? onAnswered;

  // Sonuç ekranın üstünde kısa süre görünür (sessiz). Android kanal önemini
  // sonradan değiştirmez: eski 'attend_result' (düşük önem) yerine yeni kanal.
  static const _resultChannel = AndroidNotificationDetails(
    'attend_result_v2',
    'Katılım cevabı',
    channelDescription: 'Bildirimden verilen katılım cevabının sonucu',
    importance: Importance.high,
    priority: Priority.high,
    playSound: false,
    enableVibration: false,
    timeoutAfter: 10000,
  );

  static Future<void> _init() async {
    if (_ready) return;
    await _fln.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: attendPushBackgroundResponse,
    );
    _ready = true;
  }

  /// Uygulama açılışında (NativePush.init içinden).
  static Future<void> init() async {
    if (!supported) return;
    try {
      await _init();
      FirebaseMessaging.onBackgroundMessage(attendPushBackgroundMessage);
      FirebaseMessaging.onMessage.listen((m) {
        if (m.data['kind'] == 'attend') show(m.data);
      });
      // Uygulama kapalıyken bildirime basılarak açıldıysa.
      final launch = await _fln.getNotificationAppLaunchDetails();
      final r = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && r != null) {
        await _onResponse(r);
      }
    } catch (e) {
      debugPrint('AttendPush: $e');
    }
  }

  /// Aynı sorgu için tek bildirim (cevap bildirimi de onun yerine geçer).
  static int _id(String poll) =>
      poll.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x3fffffff);

  static Future<void> show(Map<String, dynamic> data) async {
    final poll = '${data['poll'] ?? ''}';
    if (poll.isEmpty) return;
    await _init();
    await _fln.show(
      id: _id(poll),
      title: '${data['title'] ?? 'Katılım Durum Sorgulama'}',
      body: '${data['body'] ?? ''}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'attend',
          'Katılım sorguları',
          channelDescription: 'Maça katılım durumunu soran bildirimler',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation('${data['body'] ?? ''}'),
          actions: const [
            AndroidNotificationAction(
              'yes',
              'Geliyorum',
              cancelNotification: true,
            ),
            AndroidNotificationAction(
              'no',
              'Gelemiyorum',
              cancelNotification: true,
            ),
          ],
        ),
      ),
      payload: jsonEncode({
        'url': data['url'] ?? '/',
        'k': data['k'] ?? '',
        'poll': poll,
        'body': data['body'] ?? '',
      }),
    );
  }

  static Future<void> _onResponse(NotificationResponse r) async {
    final action = r.actionId;
    if (action == 'yes' || action == 'no') {
      final ok = await answer(r);
      if (ok) onAnswered?.call();
      return;
    }
    try {
      final p = jsonDecode(r.payload ?? '{}') as Map<String, dynamic>;
      final url = '${p['url'] ?? ''}';
      if (url.isNotEmpty) onOpen?.call(url);
    } catch (_) {}
  }

  /// Düğmeyle cevap: kişisel anahtarla kaydedilir, sonuç kısa bildirimle
  /// söylenir.
  static Future<bool> answer(NotificationResponse r) async {
    Map<String, dynamic> p;
    try {
      p = jsonDecode(r.payload ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return false;
    }
    final status = r.actionId == 'yes' ? 'yes' : 'no';
    final poll = '${p['poll'] ?? ''}';
    var ok = false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(
        Uri.parse(
          '${AppConfig.supabaseUrl}/rest/v1/rpc/attendance_link_answer',
        ),
      );
      req.headers
        ..contentType = ContentType.json
        ..set('apikey', AppConfig.supabaseAnonKey)
        ..set('Authorization', 'Bearer ${AppConfig.supabaseAnonKey}');
      req.write(
        jsonEncode({'p_token': p['k'], 'p_poll_id': poll, 'p_status': status}),
      );
      final res = await req.close().timeout(const Duration(seconds: 20));
      await res.drain<void>();
      ok = res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('AttendPush answer: $e');
    } finally {
      client.close(force: true);
    }
    try {
      await _init();
      await _fln.show(
        id: _id(poll),
        title: ok
            ? (status == 'yes'
                  ? 'Kaydedildi: Geliyorsun'
                  : 'Kaydedildi: Gelemiyorsun')
            : 'Cevap kaydedilemedi',
        body: ok ? '${p['body'] ?? ''}' : 'Uygulamayı açıp tekrar dene.',
        notificationDetails: const NotificationDetails(android: _resultChannel),
        payload: jsonEncode({'url': p['url'] ?? '/'}),
      );
    } catch (_) {}
    return ok;
  }
}

/// Uygulama arka planda / kapalıyken gelen FCM verisi (ayrı isolate).
@pragma('vm:entry-point')
Future<void> attendPushBackgroundMessage(RemoteMessage m) async {
  if (m.data['kind'] == 'attend') await AttendPush.show(m.data);
}

/// Uygulama açık değilken bildirim düğmesine basıldı (ayrı isolate).
@pragma('vm:entry-point')
Future<void> attendPushBackgroundResponse(NotificationResponse r) async {
  if (r.actionId == 'yes' || r.actionId == 'no') await AttendPush.answer(r);
}
