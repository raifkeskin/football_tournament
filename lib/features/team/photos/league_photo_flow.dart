import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/image_upload_service.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/photo_crop_screen.dart';
import '../../../core/widgets/web_safe_image.dart';
import 'guided_camera_stub.dart'
    if (dart.library.io) 'guided_camera_io.dart'
    as cam;

/// Fotoğraf eklenebilecek turnuva (photo_targets): futbolcunun o turnuvadaki
/// takımı ve son aktif sezonu.
class PhotoTarget {
  PhotoTarget(Map<String, dynamic> m)
    : seasonId = '${m['season_id']}',
      teamId = '${m['team_id']}',
      leagueName = '${m['league_name'] ?? ''}',
      teamName = '${m['team_name'] ?? ''}',
      hasPhoto = m['has_photo'] == true,
      teamChanged = m['team_changed'] == true;

  final String seasonId, teamId, leagueName, teamName;
  final bool hasPhoto, teamChanged;

  String get label => '$leagueName · $teamName';
}

/// Turnuva fotoğrafı akışı (kadro listesi, oyuncu kartı, kendi profili):
/// kılavuzlu kamera (web'de galeri) → kadraj (standart kontrolü) → yükle →
/// set_player_league_photo. Ya da uygun mevcut fotoğraf onayla işaretlenir.
class LeaguePhotoFlow {
  LeaguePhotoFlow._();

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Oyuncu kartında düğme görünsün mü (kesin yetki sunucuda; düğmeye
  /// basınca yetkili turnuva yoksa söylenir).
  static bool mayShow(AppSessionState s, String playerId) {
    if (playerId.isEmpty) return false;
    if (s.playerId == playerId) {
      return AppSettings.selfGuidedPhotoEnabled.value;
    }
    final staff =
        s.isAdmin || s.hasManagementPanel || s.managedTeams.isNotEmpty;
    return staff && (s.isAdmin || AppSettings.guidedPhotoEnabled.value);
  }

  /// Hedef turnuva seçilir (tek ise doğrudan), sonra çekim ya da mevcut
  /// fotoğraf. Kaydedildiyse true.
  static Future<bool> start(
    BuildContext context, {
    required String playerId,
    required String name,
    String? currentPhoto,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    List<PhotoTarget> targets;
    try {
      final r = await _sb.rpc(
        'photo_targets',
        params: {'p_player_id': playerId},
      );
      targets = [
        for (final x in (r as List? ?? const []))
          if (x is Map) PhotoTarget(Map<String, dynamic>.from(x)),
      ];
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Turnuvalar okunamadı, tekrar deneyin.')),
      );
      return false;
    }
    if (!context.mounted) return false;
    final self = AppSession.of(context).value.playerId == playerId;
    if (targets.isEmpty) {
      await showAdminInfoDialog(
        context: context,
        title: 'Turnuva Fotoğrafı',
        message: self
            ? 'Bir turnuva kadrosunda değilsin. Fotoğrafını turnuva '
                  'sorumlusu ekler.'
            : 'Bu futbolcu için fotoğraf ekleyebileceğin bir turnuva yok.',
        icon: Icons.no_photography_rounded,
        iconColor: kAdminAccent,
      );
      return false;
    }
    final target = targets.length == 1
        ? targets.first
        : await showAdminOptionPicker<PhotoTarget>(
            context: context,
            title: 'Hangi turnuva için?',
            items: targets,
            labelBuilder: (t) =>
                '${t.label}${t.teamChanged
                    ? ' · takım değişti'
                    : t.hasPhoto
                    ? ' · fotoğrafı var'
                    : ''}',
          );
    if (target == null || !context.mounted) return false;
    final existing = (currentPhoto ?? '').trim();
    if (existing.isNotEmpty && !target.hasPhoto) {
      final how = await showAdminOptionPicker<String>(
        context: context,
        title: 'Turnuva fotoğrafı · ${target.leagueName}',
        items: const ['shoot', 'existing'],
        labelBuilder: (v) =>
            v == 'shoot' ? 'Kamerayla çek' : 'Mevcut fotoğrafı kullan',
      );
      if (how == null || !context.mounted) return false;
      if (how == 'existing') {
        return useExisting(
          context,
          playerId: playerId,
          name: name,
          seasonId: target.seasonId,
          teamId: target.teamId,
          photoUrl: existing,
          jerseyOf: target.teamName,
        );
      }
    }
    return shoot(
      context,
      playerId: playerId,
      name: name,
      seasonId: target.seasonId,
      teamId: target.teamId,
    );
  }

  /// Kılavuzlu kamera (telefon) ya da galeri (web) → kadraj → kaydet.
  static Future<bool> shoot(
    BuildContext context, {
    required String playerId,
    required String name,
    required String seasonId,
    required String teamId,
  }) async {
    XFile? cropped;
    if (cam.guidedCameraSupported) {
      final bytes = await cam.openGuidedCamera(context, name: name);
      if (bytes == null || !context.mounted) return false;
      cropped = await cropPortraitPhoto(context, bytes);
    } else {
      cropped = await pickAndCropPortraitPhoto(context);
    }
    if (cropped == null || !context.mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    final session = AppSession.of(context);
    try {
      final url = await SupabaseImageUploadService().uploadImage(
        cropped,
        folder: MediaFolder.players,
      );
      if ((url ?? '').trim().isEmpty) {
        throw Exception('Fotoğraf yüklenemedi.');
      }
      return await _save(
        messenger,
        session,
        playerId: playerId,
        name: name,
        seasonId: seasonId,
        teamId: teamId,
        url: url!.trim(),
      );
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğraf kaydedilemedi.')),
      );
    }
    return false;
  }

  /// Uygun mevcut fotoğraf (ör. turnuvada çekilmiş, dekupeli): büyük
  /// gösterilip onaylanırsa turnuva fotoğrafı olarak işaretlenir.
  static Future<bool> useExisting(
    BuildContext context, {
    required String playerId,
    required String name,
    required String seasonId,
    required String teamId,
    required String photoUrl,
    required String jerseyOf,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF13203A),
        title: Text(
          name,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 180,
                height: 180 * 9 / 7,
                child: WebSafeImage(url: photoUrl, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Bu fotoğraf $jerseyOf formasıyla ve standart kadrajda mı? '
              'Onaylarsan turnuva fotoğrafı olarak kaydedilir.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('VAZGEÇ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kAdminAccent,
              foregroundColor: kAdminOnAccent,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'KULLAN',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    final session = AppSession.of(context);
    try {
      return await _save(
        messenger,
        session,
        playerId: playerId,
        name: name,
        seasonId: seasonId,
        teamId: teamId,
        url: photoUrl,
      );
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğraf kaydedilemedi.')),
      );
    }
    return false;
  }

  static Future<bool> _save(
    ScaffoldMessengerState messenger,
    AppSessionController session, {
    required String playerId,
    required String name,
    required String seasonId,
    required String teamId,
    required String url,
  }) async {
    final res = await _sb.rpc(
      'set_player_league_photo',
      params: {
        'p_player_id': playerId,
        'p_season_id': seasonId,
        'p_team_id': teamId,
        'p_photo_url': url,
      },
    );
    final visible = res is Map && res['visible'] == true;
    // Kendi fotoğrafıysa üstteki kartlar da güncellensin.
    if (visible && session.value.playerId == playerId) {
      session.setPhotoUrl(url);
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          visible
              ? '$name: turnuva fotoğrafı kaydedildi.'
              : '$name: kaydedildi; fotoğraf izni verilince görünür.',
        ),
      ),
    );
    return true;
  }
}
