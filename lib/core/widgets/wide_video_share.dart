import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import '../services/instagram_share.dart';
import '../services/share_log.dart';
import '../services/whatsapp_share.dart';

/// Yatay (16:9) gol / an videosunu paylaşır: Instagram gönderisi, WhatsApp
/// ya da diğer uygulamalar. Seçilen yere doğrudan YATAY dosya gider
/// (dikey ekrandaki Instagram / WhatsApp düğmeleri hikâye sürümünü yollar).
///
/// Dönüş: paylaşım başladıysa true (kullanıcı vazgeçtiyse false).
Future<bool> shareWideVideo(
  BuildContext context, {
  required String url,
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
            if (ig)
              tile(
                ctx,
                'ig',
                const Color(0xFFD62976),
                Icons.camera_alt_outlined,
                'Instagram Gönderisi',
              ),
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
  try {
    final r = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    switch (target) {
      case 'ig':
        if (!await InstagramShare.shareVideo(r.bodyBytes, story: false)) {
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
