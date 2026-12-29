import 'dart:async';

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/league_photos.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/image_upload_service.dart';
import '../../../core/services/photo_cutouts.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/photo_crop_screen.dart';
import '../../../core/widgets/web_safe_image.dart';
import 'cutout_check_screen.dart';
import 'guided_camera_stub.dart'
    if (dart.library.io) 'guided_camera_io.dart'
    as cam;
import '../../../core/services/view_as.dart';

enum _Source { camera, gallery }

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
    // Turnuva fotoğrafını yalnız turnuva yetkilileri ekler (futbolcu kendi
    // turnuva fotoğrafını çekmez; kendi fotoğrafı Bilgilerim'de).
    if (s.playerId == playerId && !s.isAdmin) return false;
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

  /// Kılavuzlu kamera (telefon) ya da galeri (web) → kadraj → anlık dekupe
  /// kontrolü (telefon; uygun değilse o an tekrar çekilir) → kaydet.
  static Future<bool> shoot(
    BuildContext context, {
    required String playerId,
    required String name,
    required String seasonId,
    required String teamId,
  }) async {
    final session = AppSession.of(context);
    final isAdmin = session.value.isAdmin;
    XFile? cropped;
    Uint8List? cutout;
    if (cam.guidedCameraSupported) {
      // Telefonda kaynak seçimi: kılavuzlu kamera ya da galeri (aynı kadraj +
      // dekupe kontrolünden geçer).
      final source = await _pickSource(context);
      if (source == null || !context.mounted) return false;
      if (instantCutoutSupported) warmUpInstantCutout();
      Uint8List? shot;
      var step = CutoutAction.retake;
      while (true) {
        if (step == CutoutAction.retake) {
          shot = source == _Source.gallery
              ? await _fromGallery()
              : await cam.openGuidedCamera(context, name: name);
          if (shot == null || !context.mounted) return false;
          cropped = null;
        }
        final c = await cropPortraitPhoto(context, shot!);
        if (!context.mounted) return false;
        // Kadraj düzenlenirken vazgeçilirse önceki kadraj kalır.
        if (c != null) cropped = c;
        if (cropped == null) return false;
        if (!instantCutoutSupported) break;
        final jpeg = await cropped.readAsBytes();
        if (!context.mounted) return false;
        final d = await showCutoutCheck(
          context,
          jpeg: jpeg,
          name: name,
          isAdmin: isAdmin,
          fromGallery: source == _Source.gallery,
        );
        if (d == null || !context.mounted) return false;
        if (d.action == CutoutAction.save) {
          cutout = d.cutout;
          break;
        }
        step = d.action;
      }
    } else {
      cropped = await pickAndCropPortraitPhoto(context);
    }
    if (cropped == null || !context.mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    // Futbolcu kendi fotoğrafını kendi klasörüne yükler (players/self/<uid>).
    final uid = Me.id;
    final selfDir = session.value.playerId == playerId && uid != null
        ? 'self/$uid'
        : null;
    try {
      final url = await SupabaseImageUploadService().uploadImage(
        cropped,
        folder: MediaFolder.players,
        subfolder: selfDir,
      );
      if ((url ?? '').trim().isEmpty) {
        throw Exception('Fotoğraf yüklenemedi.');
      }
      final cutUrl = cutout == null
          ? null
          : await _uploadCutout(
              cutout,
              selfDir == null ? 'players/cutouts' : 'players/$selfDir/cutouts',
            );
      return await _save(
        messenger,
        session,
        playerId: playerId,
        name: name,
        seasonId: seasonId,
        teamId: teamId,
        url: url!.trim(),
        cutoutUrl: cutUrl,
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

  /// "Kamerayla Çek / Galeriden Seç" seçimi (telefon).
  static Future<_Source?> _pickSource(BuildContext context) {
    final accent = kAdminAccent;
    Widget row(IconData icon, String label, _Source v) => ListTile(
      leading: Icon(icon, color: accent),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      onTap: () => Navigator.of(context).pop(v),
    );
    return showModalBottomSheet<_Source>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(Icons.photo_camera_outlined, 'Kamerayla Çek', _Source.camera),
            row(Icons.photo_library_outlined, 'Galeriden Seç', _Source.gallery),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Galeriden fotoğraf: kılavuzlu kamerayla aynı boyut (≤1600 px, dik).
  static Future<Uint8List?> _fromGallery() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 92,
    );
    return x?.readAsBytes();
  }

  /// Anlık dekupe (192×240 PNG). Yüklenemezse null: dekupe sonra Mac
  /// betiğiyle hazırlanır.
  static Future<String?> _uploadCutout(Uint8List png, String dir) async {
    try {
      final rand = Random().nextInt(0x7fffffff).toRadixString(16);
      final path = '$dir/${DateTime.now().millisecondsSinceEpoch}_$rand.png';
      final bucket = _sb.storage.from(SupabaseImageUploadService.bucket);
      await bucket.uploadBinary(
        path,
        png,
        fileOptions: const FileOptions(
          contentType: 'image/png',
          cacheControl: '31536000',
        ),
      );
      return bucket.getPublicUrl(path);
    } catch (e) {
      debugPrint('Dekupe yüklenemedi: $e');
      return null;
    }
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
    String? cutoutUrl,
  }) async {
    final res = await _sb.rpc(
      'set_player_league_photo',
      params: {
        'p_player_id': playerId,
        'p_season_id': seasonId,
        'p_team_id': teamId,
        'p_photo_url': url,
        'p_cutout_url': ?cutoutUrl,
      },
    );
    final visible = res is Map && res['visible'] == true;
    // Dizilişte dekupe hemen görünsün (oturum başı okunan eşleşme).
    if (cutoutUrl != null && res is Map && res['cutout'] == true) {
      PhotoCutouts.put(url, cutoutUrl);
    }
    // Turnuvanın fotoğraf haritası tazelenir: kadro, istatistik ve kendi
    // kartı yeni fotoğrafı gösterir (turnuva fotoğrafı kişinin kendi
    // fotoğrafının yerine geçmez; bkz. [LeaguePhotos]).
    unawaited(
      LeaguePhotos.leagueOfSeason(seasonId).then(LeaguePhotos.refresh),
    );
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
