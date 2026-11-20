import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_settings.dart';
import '../../../core/services/image_upload_service.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/photo_crop_screen.dart';
import '../../../core/widgets/web_safe_image.dart';
import 'guided_camera_stub.dart'
    if (dart.library.io) 'guided_camera_io.dart'
    as cam;

/// Kadroda "Fotoğraf Çek" (guided_photo_enabled): takım sorumlusu, kurucu
/// başkan ve bölge sorumlusu (kapalıyken yalnız admin).
class GuidedPhoto {
  GuidedPhoto._();

  static bool on({required bool isAdmin}) =>
      isAdmin || AppSettings.guidedPhotoEnabled.value;
}

class _Row {
  _Row(Map<String, dynamic> m)
    : id = '${m['player_id']}',
      name = '${m['name'] ?? ''}',
      surname = '${m['surname'] ?? ''}',
      jersey = (m['jersey'] as num?)?.toInt(),
      photo = (m['photo_url'] as String?)?.trim(),
      held = m['held'] == true,
      leaguePhoto = m['league_photo'] == true,
      leagueAt = DateTime.tryParse('${m['league_photo_at'] ?? ''}'),
      teamChanged = m['team_changed'] == true;

  final String id, name, surname;
  final int? jersey;
  final String? photo;
  final bool held, leaguePhoto, teamChanged;
  final DateTime? leagueAt;

  String get fullName => '$name $surname'.trim();

  /// Çekilmesi gerekiyor: turnuva fotoğrafı yok ya da takımı değişti.
  bool get needed => !leaguePhoto || teamChanged;
}

/// Kadronun turnuva fotoğrafları: fotoğrafı olmayanlar ve takımı değişenler
/// üstte; her satırda kılavuzlu kamera. Çekilen fotoğraf kadraj ekranından
/// geçer (standart kontrolü), turnuvaya ve takıma bağlı kaydedilir ve genel
/// profil fotoğrafı olur. Fotoğraf izni olmayanın fotoğrafı gizli kalır.
class RosterPhotoScreen extends StatefulWidget {
  const RosterPhotoScreen({
    super.key,
    required this.seasonId,
    required this.teamId,
    required this.teamName,
  });

  final String seasonId;
  final String teamId;
  final String teamName;

  static Future<void> open(
    BuildContext context, {
    required String seasonId,
    required String teamId,
    required String teamName,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'RosterPhotoScreen'),
      builder: (_) => RosterPhotoScreen(
        seasonId: seasonId,
        teamId: teamId,
        teamName: teamName,
      ),
    ),
  );

  @override
  State<RosterPhotoScreen> createState() => _RosterPhotoScreenState();
}

class _RosterPhotoScreenState extends State<RosterPhotoScreen> {
  final _sb = Supabase.instance.client;
  List<_Row> _rows = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  static const _amber = Color(0xFFFBBF24);
  static const _ok = Color(0xFF34D399);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc(
        'team_photo_status',
        params: {'p_season_id': widget.seasonId, 'p_team_id': widget.teamId},
      );
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final x in (r as List? ?? const []))
            if (x is Map) _Row(Map<String, dynamic>.from(x)),
        ];
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Kadro yüklenemedi. Aşağı çekip yenileyin.';
        });
      }
    }
  }

  /// Kılavuzlu kamera (telefon) ya da galeri (web) → kadraj → yükle → kaydet.
  Future<void> _shoot(_Row r) async {
    if (_busyId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    XFile? cropped;
    if (cam.guidedCameraSupported) {
      final bytes = await cam.openGuidedCamera(context, name: r.fullName);
      if (bytes == null || !mounted) return;
      cropped = await cropPortraitPhoto(context, bytes);
    } else {
      cropped = await pickAndCropPortraitPhoto(context);
    }
    if (cropped == null || !mounted) return;
    setState(() => _busyId = r.id);
    try {
      final url = await SupabaseImageUploadService().uploadImage(
        cropped,
        folder: MediaFolder.players,
      );
      if ((url ?? '').trim().isEmpty) {
        throw Exception('Fotoğraf yüklenemedi.');
      }
      final res = await _sb.rpc(
        'set_player_league_photo',
        params: {
          'p_player_id': r.id,
          'p_season_id': widget.seasonId,
          'p_team_id': widget.teamId,
          'p_photo_url': url,
        },
      );
      final visible = res is Map && res['visible'] == true;
      await _load();
      if (!mounted) return;
      final next = _rows.where((x) => x.needed && x.id != r.id).firstOrNull;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            visible
                ? '${r.fullName}: fotoğraf kaydedildi.'
                : '${r.fullName}: kaydedildi; futbolcu fotoğraf izni '
                      'verince görünür.',
          ),
          action: next == null
              ? null
              : SnackBarAction(
                  label: 'SIRADAKİ',
                  onPressed: () {
                    if (mounted) _shoot(next);
                  },
                ),
        ),
      );
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğraf kaydedilemedi.')),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  (String, Color) _status(_Row r) {
    if (r.teamChanged) return ('Takım değişti · yenile', _amber);
    if (!r.leaguePhoto) {
      return (
        (r.photo ?? '').isEmpty ? 'Fotoğraf yok' : 'Turnuva fotoğrafı yok',
        _amber,
      );
    }
    if (r.held) return ('Çekildi · fotoğraf izni bekleniyor', kAdminMuted);
    final at = r.leagueAt;
    return (
      at == null ? 'Tamam' : 'Tamam · ${DateFormat('dd.MM.yyyy').format(at)}',
      _ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final needed = _rows.where((r) => r.needed).length;
    return AdminPageScaffold(
      title: 'Kadro Fotoğrafları',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kAdminAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kAdminAccent.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Icon(Icons.photo_camera_rounded, color: kAdminAccent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${widget.teamName}: turnuva fotoğrafı formayla, '
                      'kılavuzlu kamerayla çekilir. Fotoğrafı olmayanlar ve '
                      'takımı değişenler üstte.'
                      '${_loading ? '' : '\n$needed / ${_rows.length} futbolcunun fotoğrafı gerekiyor.'}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(30),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kAdminMuted),
                ),
              )
            else if (_rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Text(
                  'Kadroda futbolcu yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kAdminMuted),
                ),
              )
            else
              for (final r in _rows) _tile(r),
          ],
        ),
      ),
    );
  }

  Widget _tile(_Row r) {
    final (status, color) = _status(r);
    final busy = _busyId == r.id;
    final photo = (r.photo ?? '').trim();
    final initials = [r.name, r.surname]
        .where((w) => w.trim().isNotEmpty)
        .map((w) => w.trim().characters.first)
        .join()
        .toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF1A2436),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : () => _shoot(r),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF334155),
                    border: Border.all(color: color.withValues(alpha: 0.7)),
                  ),
                  child: photo.isEmpty
                      ? Text(
                          initials.isEmpty ? '?' : initials,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : WebSafeImage(
                          url: photo,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (r.jersey != null) '${r.jersey}',
                          r.fullName,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 38,
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : r.needed
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: kAdminAccent,
                            foregroundColor: kAdminOnAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: () => _shoot(r),
                          icon: const Icon(
                            Icons.photo_camera_rounded,
                            size: 18,
                          ),
                          label: const Text(
                            'Çek',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white70,
                            side: const BorderSide(color: Color(0xFF2B3A57)),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: () => _shoot(r),
                          child: const Text(
                            'Yenile',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
