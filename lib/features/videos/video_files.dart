import 'dart:math';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_video.dart';
import 'video_recorder_screen.dart';

/// Uygulamada çekilen / seçilen video (yüklenmeden önce).
class PickedVideo {
  const PickedVideo(this.file, this.seconds, this.bytes);
  final XFile file;
  final int seconds;
  final int bytes;

  String get sizeLabel => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  String get durationLabel =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// Uygulama içi videolar (`video_files`): MP4 clips kovasında
/// `interviews/<sezon>/<uuid>.mp4`. Yetki veritabanında (medya yetkilisi /
/// haber sahibi).
class VideoFiles {
  VideoFiles._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// En uzun video (saniye) ve en büyük dosya (kova sınırı).
  static const maxSeconds = 120;
  static const maxBytes = 100 * 1024 * 1024;

  /// Süre toleransı: kayıt 2:00'de durur ama dosya birkaç kare uzun olabilir.
  static const _graceSeconds = 5;

  static const select =
      'id, season_id, match_id, news_id, kind, team_id, title, url, '
      'storage_key, duration_sec, cover_url, created_at, '
      'teams(name, logo_url), seasons(leagues(logo_url)), '
      'matches(week, home:teams!home_team_id(name), away:teams!away_team_id(name))';

  /// Kamerayla çeker (telefon) ya da galeriden / dosyadan seçer; süre ve
  /// boyutu denetler. Uymazsa ya da vazgeçilirse null (uyarı gösterilir).
  static Future<PickedVideo?> pick(
    BuildContext context, {
    required bool camera,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    XFile? f;
    if (camera && canRecordVideo) {
      f = await VideoRecorderScreen.open(context, maxSeconds: maxSeconds);
    } else {
      f = await ImagePicker().pickVideo(source: ImageSource.gallery);
    }
    if (f == null) return null;
    final bytes = await f.length();
    if (bytes > maxBytes) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Video 100 MB\'tan büyük. Daha kısa bir video seçin ya da '
            'uygulamadan çekin.',
          ),
        ),
      );
      return null;
    }
    var seconds = 0;
    final c = localVideoController(f);
    try {
      await c.initialize();
      seconds = c.value.duration.inSeconds;
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Video açılamadı. MP4 video seçin.')),
      );
      return null;
    } finally {
      await c.dispose();
    }
    if (seconds > maxSeconds + _graceSeconds) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Video en çok 2 dakika olabilir.')),
      );
      return null;
    }
    return PickedVideo(f, seconds, bytes);
  }

  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Dosyayı yükler ve kaydı ekler; yeni kaydın kimliğini döner. Kayıt
  /// eklenemezse yüklenen dosya silinir.
  static Future<String> upload(
    PickedVideo v, {
    required String? seasonId,
    String? matchId,
    String? newsId,
    String kind = 'tournament',
    String? teamId,
    String? title,
    String? coverUrl,
  }) async {
    final season = (seasonId ?? '').trim();
    if (season.isEmpty) throw Exception('Sezon bulunamadı.');
    final key = 'interviews/$season/${_uuid()}.mp4';
    final bucket = _db.storage.from('clips');
    final data = await v.file.readAsBytes();
    await bucket.uploadBinary(
      key,
      data,
      fileOptions: const FileOptions(
        contentType: 'video/mp4',
        cacheControl: '31536000',
      ),
    );
    final url = bucket.getPublicUrl(key);
    try {
      final id = await _db.rpc(
        'video_file_add',
        params: {
          'p_season': season,
          'p_match': matchId,
          'p_news': newsId,
          'p_kind': kind,
          'p_team': teamId,
          'p_title': title,
          'p_key': key,
          'p_url': url,
          'p_duration': v.seconds,
          'p_size': v.bytes,
          'p_cover': coverUrl,
        },
      );
      return (id ?? '').toString();
    } catch (_) {
      try {
        await bucket.remove([key]);
      } catch (_) {}
      rethrow;
    }
  }

  /// Kaydı ve dosyayı siler.
  static Future<void> delete(String id) async {
    final key = await _db.rpc('video_file_delete', params: {'p_id': id});
    final k = (key ?? '').toString();
    if (k.isNotEmpty) {
      try {
        await _db.storage.from('clips').remove([k]);
      } catch (_) {}
    }
  }

  static Future<void> setKind(String id, String kind) =>
      _db.rpc('video_file_set_kind', params: {'p_id': id, 'p_kind': kind});

  static Future<void> setCover(String id, String? cover) =>
      _db.rpc('video_file_set_cover', params: {'p_id': id, 'p_cover': cover});

  /// Haberin videosu (yoksa null).
  static Future<Map<String, dynamic>?> forNews(String newsId) async {
    final rows = await _db
        .from('video_files')
        .select(select)
        .eq('news_id', newsId)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Satırlar (haber videoları hariç): sezon / takım / maç.
  static Future<List<Map<String, dynamic>>> rows({
    String? seasonId,
    String? teamId,
    String? matchId,
  }) async {
    var q = _db.from('video_files').select(select).isFilter('news_id', null);
    if (seasonId != null) q = q.eq('season_id', seasonId);
    if (teamId != null) q = q.eq('team_id', teamId);
    if (matchId != null) q = q.eq('match_id', matchId);
    final r = await q.order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(r);
  }
}
