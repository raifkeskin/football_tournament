import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_style.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../models/match_media.dart';

/// Maçın fotoğraflarından biri o takımın "Takım Fotosu" olur. Takımın önceki
/// takım fotosu "Maçtan Fotoğraflar"a (Önemli An) döner, silinmez. Yetki
/// sunucuda: owns_match (admin, kurucu, bölge sorumlusu).
Future<void> setMatchTeamPhoto({
  required String matchId,
  required String mediaId,
  required String teamId,
}) async {
  final db = Supabase.instance.client;
  await db
      .from('match_media')
      .update({'media_type': 'Önemli An'})
      .eq('match_id', matchId)
      .eq('team_id', teamId)
      .eq('media_type', 'Takım Fotosu')
      .neq('id', mediaId);
  await db
      .from('match_media')
      .update({'media_type': 'Takım Fotosu', 'team_id': teamId})
      .eq('id', mediaId);
}

/// Takım fotosu işaretini kaldırır: fotoğraf "Maçtan Fotoğraflar"da kalır.
Future<void> clearMatchTeamPhoto(String mediaId) => Supabase.instance.client
    .from('match_media')
    .update({'media_type': 'Önemli An'})
    .eq('id', mediaId);

/// Takım fotosu seçim penceresi: üstte iki takım (✓ seçili / ✗ eksik),
/// altta maçın fotoğrafları; fotoğrafa dokununca seçili takımın takım fotosu
/// olur. Eksik takım kalmadıysa pencere kapanır. [onUpload] verilirse altta
/// "Telefondan Yükle" (pencere kapanır, yükleme penceresi açılır).
/// Değişiklik olduysa true döner.
Future<bool> showTeamPhotoPicker(
  BuildContext context, {
  required String matchId,
  required String homeTeamId,
  required String awayTeamId,
  required String homeName,
  required String awayName,
  String? initialTeamId,
  VoidCallback? onUpload,
}) async {
  var upload = false;
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppStyle.c(0xFF0F172A),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
    ),
    builder: (_) => _TeamPhotoPicker(
      matchId: matchId,
      homeTeamId: homeTeamId,
      awayTeamId: awayTeamId,
      homeName: homeName,
      awayName: awayName,
      initialTeamId: initialTeamId,
      onUpload: onUpload == null ? null : () => upload = true,
    ),
  );
  if (upload) onUpload?.call();
  return changed == true;
}

class _TeamPhotoPicker extends StatefulWidget {
  const _TeamPhotoPicker({
    required this.matchId,
    required this.homeTeamId,
    required this.awayTeamId,
    required this.homeName,
    required this.awayName,
    this.initialTeamId,
    this.onUpload,
  });

  final String matchId;
  final String homeTeamId;
  final String awayTeamId;
  final String homeName;
  final String awayName;
  final String? initialTeamId;
  final VoidCallback? onUpload;

  @override
  State<_TeamPhotoPicker> createState() => _TeamPhotoPickerState();
}

class _TeamPhotoPickerState extends State<_TeamPhotoPicker> {
  List<MatchMediaModel>? _photos;
  String? _error;
  bool _busy = false;
  bool _changed = false;
  late String _team = _firstTeam();

  String _firstTeam() {
    final t = widget.initialTeamId;
    if (t == widget.homeTeamId || t == widget.awayTeamId) return t!;
    return widget.homeTeamId;
  }

  @override
  void initState() {
    super.initState();
    _load(pickMissing: widget.initialTeamId == null);
  }

  Future<void> _load({bool pickMissing = false}) async {
    try {
      final rows = await Supabase.instance.client
          .from('match_media')
          .select('id, match_id, team_id, media_type, url, created_at')
          .eq('match_id', widget.matchId)
          .order('created_at', ascending: false);
      final list = [
        for (final r in rows as List)
          MatchMediaModel.fromMap(Map<String, dynamic>.from(r), '${r['id']}'),
      ].where(_selectable).toList();
      if (!mounted) return;
      setState(() {
        _photos = list;
        // İlk açılışta eksik olan takım seçili gelir.
        if (pickMissing &&
            _teamPhoto(list, widget.homeTeamId) != null &&
            _teamPhoto(list, widget.awayTeamId) == null) {
          _team = widget.awayTeamId;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Seçilebilir: maçtan fotoğraflar ve takım fotoları (Maçın Adamı, link
  /// türleri hariç).
  static bool _selectable(MatchMediaModel m) =>
      m.url.trim().isNotEmpty &&
      (m.mediaType == 'Önemli An' || m.mediaType == 'Takım Fotosu');

  static MatchMediaModel? _teamPhoto(List<MatchMediaModel> l, String teamId) {
    for (final m in l) {
      if (m.mediaType == 'Takım Fotosu' && m.teamId == teamId) return m;
    }
    return null;
  }

  String _nameOf(String teamId) => shortTeamName(
    teamId == widget.homeTeamId ? widget.homeName : widget.awayName,
  );

  Future<void> _pick(MatchMediaModel m) async {
    final list = _photos;
    if (_busy || list == null) return;
    if (m.mediaType == 'Takım Fotosu' && m.teamId == _team) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await setMatchTeamPhoto(
        matchId: widget.matchId,
        mediaId: m.id,
        teamId: _team,
      );
      _changed = true;
      final done = _team;
      await _load();
      if (!mounted) return;
      final fresh = _photos ?? const <MatchMediaModel>[];
      final other = done == widget.homeTeamId
          ? widget.awayTeamId
          : widget.homeTeamId;
      messenger.showSnackBar(
        SnackBar(content: Text('${_nameOf(done)} takım fotosu seçildi.')),
      );
      if (other.isNotEmpty && _teamPhoto(fresh, other) == null) {
        setState(() => _team = other);
      } else {
        nav.pop(true);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Kaydedilemedi: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = kAdminAccent;
    final h = MediaQuery.sizeOf(context).height;
    final photos = _photos;
    final current = photos == null ? null : _teamPhoto(photos, _team);

    Widget teamPill(String teamId, String name) {
      final on = _team == teamId;
      final has = photos != null && _teamPhoto(photos, teamId) != null;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _team = teamId),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: on ? accent : Colors.transparent,
              borderRadius: AppStyle.r(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  has ? Icons.check_circle_rounded : Icons.error_outline,
                  size: 16,
                  color: on
                      ? onColorOf(accent)
                      : (has
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFFFBBF24)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    shortTeamName(name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: on ? onColorOf(accent) : Colors.white70,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: h * 0.85,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 6, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Takım Fotosu Seç',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(_changed),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.3),
                borderRadius: AppStyle.r(12),
                border: Border.all(color: Colors.white10),
              ),
              child: Row(
                children: [
                  if (widget.homeTeamId.isNotEmpty)
                    teamPill(widget.homeTeamId, widget.homeName),
                  if (widget.awayTeamId.isNotEmpty)
                    teamPill(widget.awayTeamId, widget.awayName),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Text(
              current == null
                  ? '${_nameOf(_team)} için takım fotoğrafına dokunun.'
                  : 'Değiştirmek için başka bir fotoğrafa dokunun.',
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: _grid(photos, accent)),
                if (_busy)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.35),
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.onUpload != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          widget.onUpload!();
                          Navigator.of(context).pop(_changed);
                        },
                  icon: Icon(Icons.add_a_photo_outlined, color: accent),
                  label: Text(
                    'Telefondan Yükle',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _grid(List<MatchMediaModel>? photos, Color accent) {
    if (_error != null) {
      return Center(
        child: Text(
          'Fotoğraflar yüklenemedi.',
          style: const TextStyle(color: Colors.white60),
        ),
      );
    }
    if (photos == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (photos.isEmpty) {
      return const Center(
        child: Text(
          'Bu maçta henüz fotoğraf yok.',
          style: TextStyle(color: Colors.white60),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 2,
        crossAxisSpacing: 2,
      ),
      itemCount: photos.length,
      itemBuilder: (context, i) {
        final m = photos[i];
        final isTeam = m.mediaType == 'Takım Fotosu';
        final mine = isTeam && m.teamId == _team;
        final label = !isTeam
            ? null
            : m.teamId == widget.homeTeamId || m.teamId == widget.awayTeamId
            ? _nameOf(m.teamId!)
            : 'Takım';
        return GestureDetector(
          onTap: () => _pick(m),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: AppStyle.c(0xFF1E293B),
                child: WebSafeImage(
                  url: m.url,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                  fallbackIconSize: 22,
                ),
              ),
              if (mine)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: accent, width: 3),
                  ),
                ),
              if (label != null)
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: mine
                          ? accent
                          : Colors.black.withValues(alpha: 0.65),
                      borderRadius: AppStyle.r(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.groups_rounded,
                          size: 12,
                          color: mine ? onColorOf(accent) : Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: mine ? onColorOf(accent) : Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
