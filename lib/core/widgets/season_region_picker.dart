import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/active_tournament.dart';
import '../services/season_category.dart';

/// Turnuva seçilirken (bant / menü / Tüm Turnuvalar) birden çok aktif sezonu
/// (yaş kategorisi) olan turnuvada sezon ve bölge penceresi.
///
/// Kural (2026-12-01): bölgesi olan sezona dokununca pencere kapanmaz,
/// bölgeleri gösterir (başka bölge seçilebilsin); bölgesi yoksa seçim kabul
/// edilir, pencere kapanır. Bölge seçilince kapanır. Sezon seçildikten sonra
/// pencere dışına dokunulursa sezon yine uygulanır (bölge kişiye göre).
///
/// Dönüş: false = vazgeçildi; true = devam (sezon / bölge kaydedildi ya da
/// turnuvanın tek sezonu var).
Future<bool> pickSeasonRegion(BuildContext context, LeagueChoice league) async {
  if (league.seasonCount < 2) return true;
  final seasons = await SeasonCategory.activeOf(league.id);
  if (seasons.length < 2) return true;
  if (!context.mounted) return false;
  final cur =
      SeasonCategory.of(league.id, seasons.map((s) => s.id)) ??
      seasons.first.id;
  final holder = _Choice(cur);
  final accent = Color.lerp(
    ActiveTournament.themeColorOf(league.id) ?? const Color(0xFF0F766E),
    Colors.white,
    0.05,
  )!;
  final done = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Kapat',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => _SeasonRegionDialog(
      league: league,
      seasons: seasons,
      holder: holder,
      accent: accent,
    ),
    transitionBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  );
  // Pencere dışına dokunuldu: sezon değiştiyse yine de uygulanır.
  if (done != true && !holder.touched) return false;
  await SeasonCategory.choose(league.id, holder.season);
  ActiveTournament.requestGroup(league.id, holder.group);
  return true;
}

class _Choice {
  _Choice(this.season);
  String season;
  String? group;

  /// Kişi pencerede bir sezona dokundu mu.
  bool touched = false;
}

class _Group {
  const _Group(this.id, this.name, this.teams);
  final String id;
  final String name;
  final int teams;
}

/// Sezonun bölgeleri (grup + takım sayısı); 5 dk bellekte.
final Map<String, (DateTime, List<_Group>)> _groupCache = {};

Future<List<_Group>> _groupsOf(String seasonId) async {
  final hit = _groupCache[seasonId];
  if (hit != null && DateTime.now().difference(hit.$1).inMinutes < 5) {
    return hit.$2;
  }
  final sb = Supabase.instance.client;
  final res = await Future.wait<List<dynamic>>([
    sb
        .from('groups')
        .select('id, name')
        .eq('season_id', seasonId)
        .isFilter('deleted_at', null),
    sb.from('season_teams').select('group_id').eq('season_id', seasonId),
  ]);
  final counts = <String, int>{};
  for (final r in res[1]) {
    final g = r['group_id']?.toString();
    if (g != null) counts[g] = (counts[g] ?? 0) + 1;
  }
  final list = [
    for (final r in res[0])
      _Group(
        r['id'].toString(),
        (r['name'] ?? '').toString(),
        counts[r['id'].toString()] ?? 0,
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  _groupCache[seasonId] = (DateTime.now(), list);
  return list;
}

class _SeasonRegionDialog extends StatefulWidget {
  const _SeasonRegionDialog({
    required this.league,
    required this.seasons,
    required this.holder,
    required this.accent,
  });

  final LeagueChoice league;
  final List<CategorySeason> seasons;
  final _Choice holder;
  final Color accent;

  @override
  State<_SeasonRegionDialog> createState() => _SeasonRegionDialogState();
}

class _SeasonRegionDialogState extends State<_SeasonRegionDialog> {
  List<_Group>? _groups;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load(widget.holder.season, initial: true);
  }

  Future<void> _load(String seasonId, {bool initial = false}) async {
    setState(() => _loading = true);
    List<_Group> list;
    try {
      list = await _groupsOf(seasonId);
    } catch (_) {
      list = const [];
    }
    if (!mounted || widget.holder.season != seasonId) return;
    setState(() {
      _loading = false;
      _groups = list;
    });
    // Bölgesi olmayan (ya da tek bölgeli) sezona dokunuldu: seçim tamam.
    if (!initial && list.length < 2) Navigator.pop(context, true);
  }

  void _pickSeason(CategorySeason s) {
    final h = widget.holder;
    h.touched = true;
    if (h.season == s.id && (_groups?.length ?? 0) < 2 && !_loading) {
      Navigator.pop(context, true);
      return;
    }
    if (h.season == s.id) return;
    setState(() {
      h.season = s.id;
      h.group = null;
      _groups = null;
    });
    _load(s.id);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final accent = widget.accent;
    final seasons = widget.seasons;
    final sel = widget.holder.season;
    final short = seasons.every((s) => s.label.characters.length <= 10);
    final groups = _groups ?? const <_Group>[];

    Widget season(CategorySeason s) {
      final on = s.id == sel;
      return Material(
        color: on ? accent : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _pickSeason(s),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: short ? 6 : 12,
              vertical: 9,
            ),
            child: Text(
              s.label,
              textAlign: short ? TextAlign.center : TextAlign.start,
              maxLines: 2,
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: on ? Colors.white : Colors.white60,
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Material(
        color: const Color(0xFF1E2739),
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF2C3446)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (size.width * 0.86).clamp(260, 400),
            minWidth: (size.width * 0.86).clamp(260, 400),
            maxHeight: size.height * 0.75,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                  child: Text(
                    widget.league.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.all(10),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: short
                      ? Row(
                          children: [
                            for (final s in seasons) Expanded(child: season(s)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [for (final s in seasons) season(s)],
                        ),
                ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white54,
                        ),
                      ),
                    ),
                  )
                else if (groups.length > 1)
                  for (final g in groups) _groupRow(g),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _groupRow(_Group g) {
    final on = widget.holder.group == g.id;
    final accent = widget.accent;
    return InkWell(
      onTap: () {
        widget.holder.group = g.id;
        widget.holder.touched = true;
        Navigator.pop(context, true);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: on ? accent.withValues(alpha: 0.16) : null,
          border: const Border(top: BorderSide(color: Color(0xFF2C3446))),
        ),
        child: Row(
          children: [
            if (on) ...[
              Icon(Icons.check_rounded, size: 18, color: accent),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                g.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: on ? 1 : 0.9),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (g.teams > 0)
              Text(
                '${g.teams} takım',
                style: const TextStyle(color: Colors.white54, fontSize: 11.5),
              ),
          ],
        ),
      ),
    );
  }
}
