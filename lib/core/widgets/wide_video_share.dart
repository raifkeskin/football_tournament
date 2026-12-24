import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import '../services/instagram_share.dart';
import '../services/share_log.dart';
import '../services/whatsapp_share.dart';

/// Instagram için yan çevrilmiş sürümün adresi: yatay MP4 ile aynı yerde,
/// adı `<ad>_yan.mp4` (Mac'teki kesit hattı üretir; 10 gün sonra silinir).
/// Depodaki bir MP4 değilse null.
String? yanVideoUrl(String clipUrl) {
  const mark = '/object/public/clips/';
  final i = clipUrl.indexOf(mark);
  if (i < 0) return null;
  final q = clipUrl.indexOf('?');
  final path = q < 0 ? clipUrl : clipUrl.substring(0, q);
  if (!path.endsWith('.mp4') || path.endsWith('_yan.mp4')) return null;
  final query = q < 0 ? '' : clipUrl.substring(q);
  return '${path.substring(0, path.length - 4)}_yan.mp4$query';
}

/// Yatay ekrandan paylaşım: Instagram'a yan çevrilmiş sürüm (dikey dosya,
/// görüntü 90° dönük; izleyen telefonu çevirince tam ekran yatay), WhatsApp
/// ve diğer uygulamalara yatay dosya gider. Yan sürüm yoksa Instagram'a
/// [fallbackUrl] (dikey hikâye sürümü) gider.
///
/// Dönüş: paylaşım başladıysa true (kullanıcı vazgeçtiyse false).
Future<bool> shareWideVideo(
  BuildContext context, {
  required String url,
  String? fallbackUrl,
  String? ref,
  Rect? origin,
  VoidCallback? onBusy,
}) async {
  final ig = await InstagramShare.isAvailable();
  if (!context.mounted) return false;
  Widget tile(BuildContext ctx, String v, Color c, IconData i, String t) =>
      ListTile(
        leading: CircleAvatar(
          backgroundColor: c,
          foregroundColor: Colors.white,
          child: Icon(i, size: 20),
        ),
        title: Text(
          t,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        onTap: () => Navigator.pop(ctx, v),
      );
  final target = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: const Color(0xFF141E31),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 6),
              child: Text(
                'Yatay Video Paylaş',
                style: TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (ig) ...[
              tile(
                ctx,
                'reels',
                const Color(0xFFD62976),
                Icons.movie_outlined,
                'Instagram Reels',
              ),
              tile(
                ctx,
                'story',
                const Color(0xFF962FBF),
                Icons.camera_alt_outlined,
                'Instagram Hikâye',
              ),
            ],
            tile(
              ctx,
              'wa',
              const Color(0xFF1DA851),
              Icons.chat_rounded,
              'WhatsApp',
            ),
            tile(
              ctx,
              'other',
              const Color(0xFF475569),
              Icons.ios_share_rounded,
              'Diğer Uygulamalar',
            ),
          ],
        ),
      ),
    ),
  );
  if (target == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  onBusy?.call();
  ShareLog.about('goal_video', ref: ref);
  Future<http.Response> get(String u) =>
      http.get(Uri.parse(u)).timeout(const Duration(seconds: 60));
  try {
    final toIg = target == 'reels' || target == 'story';
    http.Response? r;
    if (toIg) {
      // Yan sürüm; yoksa (eski ya da süresi dolmuş kesit) dikey hikâye.
      final yan = yanVideoUrl(url);
      if (yan != null) {
        final y = await get(yan);
        if (y.statusCode == 200 && y.bodyBytes.length > 100000) r = y;
      }
      if (r == null && (fallbackUrl ?? '').isNotEmpty) {
        final f = await get(fallbackUrl!);
        if (f.statusCode == 200) r = f;
      }
    }
    r ??= await get(url);
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    switch (target) {
      case 'reels' || 'story':
        if (!await InstagramShare.shareVideo(
          r.bodyBytes,
          story: target == 'story',
        )) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Instagram açılamadı.')),
          );
        }
      case 'wa':
        await WhatsAppShare.shareVideo(r.bodyBytes, origin: origin);
      default:
        await ShareLog.sheet(
          ShareParams(
            files: [
              XFile.fromData(
                r.bodyBytes,
                mimeType: 'video/mp4',
                name: 'lig-masasi.mp4',
              ),
            ],
            fileNameOverrides: const ['lig-masasi.mp4'],
            sharePositionOrigin: origin,
          ),
        );
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Video indirilemedi. Tekrar deneyin.')),
    );
  }
  return true;
}
