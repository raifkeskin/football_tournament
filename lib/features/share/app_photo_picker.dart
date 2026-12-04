import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/services/app_session.dart';
import '../../core/services/poster_consent.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_underline_tabs.dart';
import 'player_season_poster.dart';

/// Afişlerde "Uygulamadan Seç": uygulamadaki fotoğraflardan biri seçilir.
/// İki sekme: Yıldızladıklarım (girişli futbolcunun "Bu benim" dediği maç
/// fotoğrafları) ve Maç Fotoğrafları (sezonun / turnuvanın maç ve takım
/// fotoğrafları; [teamIds] verilirse o takımların maçları önde değil,
/// yalnız onlar). Sosyal medya / tanıtım izni olmayanın fotoğrafı listelenmez
/// (PosterConsent). Açılamayan (dosyası silinmiş) fotoğraf hiç gösterilmez.
Future<String?> showAppPhotoPicker(
  BuildContext context, {
  String? seasonId,
  String? leagueId,
  List<String> teamIds = const [],
}) async {
  await PosterConsent.ensureLoaded();
  if (!context.mounted) return null;
  final s = AppSession.of(context).value;
  final me = (s.playerId ?? '').trim();
  final starsOn = me.isNotEmpty && playerPosterAllowed(s);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppAccent.dialogFlat,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: _AppPhotoPicker(
        playerId: starsOn ? me : null,
        seasonId: seasonId,
        leagueId: leagueId,
        teamIds: teamIds,
      ),
    ),
  );
}

class _AppPhotoPicker extends StatefulWidget {
  const _AppPhotoPicker({
    required this.playerId,
    required this.seasonId,
    required this.leagueId,
    required this.teamIds,
  });

  final String? playerId;
  final String? seasonId;
  final String? leagueId;
  final List<String> teamIds;

  @override
  State<_AppPhotoPicker> createState() => _AppPhotoPickerState();
}

class _AppPhotoPickerState extends State<_AppPhotoPicker> {
  late int _tab = widget.playerId == null ? 1 : 0;
  List<String>? _stars;
  List<String>? _match;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final pid = widget.playerId;
    final results = await Future.wait([
      pid == null ? Future.value(const <String>[]) : loadStarredPhotos(pid),
      _loadMatchPhotos(),
    ]);
    if (!mounted) return;
    setState(() {
      _stars = [
        for (final u in results[0])
          if (PosterConsent.ok(u)) u,
      ];
      _match = [
        for (final u in results[1])
          if (PosterConsent.ok(u)) u,
      ];
    });
  }

  Future<List<String>> _loadMatchPhotos() async {
    final season = (widget.seasonId ?? '').trim();
    final league = (widget.leagueId ?? '').trim();
    if (season.isEmpty && league.isEmpty) return const [];
    try {
      var q = Supabase.instance.client
          .from('match_media')
          .select(
            'url, team_id, matches!inner(season_id, league_id, '
            'home_team_id, away_team_id)',
          )
          .inFilter('media_type', ['Önemli An', 'Takım Fotosu']);
      q = season.isNotEmpty
          ? q.eq('matches.season_id', season)
          : q.eq('matches.league_id', league);
      final rows = await q.order('created_at', ascending: false).limit(400);
      final teams = widget.teamIds.toSet();
      final seen = <String>{};
      final out = <String>[];
      for (final r in rows) {
        final url = (r['url'] ?? '').toString().trim();
        if (url.isEmpty || !seen.add(url)) continue;
        if (teams.isNotEmpty) {
          final m = r['matches'] is Map ? r['matches'] as Map : const {};
          final tid = (r['team_id'] ?? '').toString();
          final ok = tid.isNotEmpty
              ? teams.contains(tid)
              : teams.contains((m['home_team_id'] ?? '').toString()) ||
                    teams.contains((m['away_team_id'] ?? '').toString());
          if (!ok) continue;
        }
        out.add(url);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _tab == 0 ? _stars : _match;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
          child: Row(
            children: [
              const Text(
                'UYGULAMADAN SEÇ',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
              ),
            ],
          ),
        ),
        AppUnderlineTabs(
          labels: [
            if (widget.playerId != null) 'Yıldızladıklarım',
            'Maç Fotoğrafları',
          ],
          selected: widget.playerId == null ? 0 : _tab,
          onSelect: (i) =>
              setState(() => _tab = widget.playerId == null ? 1 : i),
          accent: kAdminAccent,
          fontSize: 14,
          height: 42,
        ),
        Expanded(
          child: list == null
              ? Center(child: CircularProgressIndicator(color: kAdminAccent))
              : list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      _tab == 0
                          ? 'Yıldızladığın fotoğraf yok. Maç fotoğraflarında '
                                '"Bu benim" yıldızına dokunarak ekleyebilirsin.'
                          : 'Bu turnuvada maç fotoğrafı yok.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
                )
              : _Grid(
                  key: ValueKey(_tab),
                  urls: list,
                  onPick: (u) => Navigator.pop(context, u),
                ),
        ),
      ],
    );
  }
}

/// Fotoğraf ızgarası; açılamayan fotoğraf ızgaradan çıkarılır (boş kutu
/// kalmaz).
class _Grid extends StatefulWidget {
  const _Grid({super.key, required this.urls, required this.onPick});

  final List<String> urls;
  final ValueChanged<String> onPick;

  @override
  State<_Grid> createState() => _GridState();
}

class _GridState extends State<_Grid> {
  final _broken = <String>{};

  @override
  Widget build(BuildContext context) {
    final urls = [
      for (final u in widget.urls)
        if (!_broken.contains(u)) u,
    ];
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
      ),
      itemCount: urls.length,
      itemBuilder: (_, i) {
        final url = urls[i];
        return GestureDetector(
          onTap: () => widget.onPick(url),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              url,
              fit: BoxFit.cover,
              cacheWidth: 300,
              errorBuilder: (_, _, _) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _broken.add(url));
                });
                return const SizedBox.shrink();
              },
            ),
          ),
        );
      },
    );
  }
}

/// Liste / şerit içindeki küçük resim: açılamazsa ([Image.errorBuilder])
/// kendisi dahil hiç yer kaplamaz.
class HideIfBroken extends StatefulWidget {
  const HideIfBroken({super.key, required this.url, required this.builder});

  final String url;

  /// [image] fotoğrafın kendisi; çerçeve / dokunma onun etrafına kurulur.
  final Widget Function(Widget image) builder;

  @override
  State<HideIfBroken> createState() => _HideIfBrokenState();
}

class _HideIfBrokenState extends State<HideIfBroken> {
  bool _broken = false;

  @override
  Widget build(BuildContext context) {
    if (_broken) return const SizedBox.shrink();
    return widget.builder(
      Image.network(
        widget.url,
        fit: BoxFit.cover,
        cacheWidth: 150,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _broken = true);
          });
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
