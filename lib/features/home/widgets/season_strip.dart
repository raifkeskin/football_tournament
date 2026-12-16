import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/season_category.dart';
import '../../../core/widgets/style_kit.dart';
import '../../../core/services/app_style.dart';

/// Bölge/grup seçeneği (sezon şeridinin açılır listesinde).
class SeasonStripGroup {
  const SeasonStripGroup({
    required this.id,
    required this.label,
    this.teams = 0,
    this.mine = false,
  });

  final String id;
  final String label;
  final int teams;
  final bool mine;
}

/// Ana sayfada bandın hemen altında sezon şeridi (tasarım 1): turnuvada
/// birden çok aktif sezon (yaş kategorisi) varken görünür. Solda sezon,
/// sağda bölge/grup (birden çoksa); dokununca açılır liste (A).
/// Kapı season_strip_enabled (kapalıyken yalnız admin).
class SeasonStrip extends StatefulWidget {
  const SeasonStrip({
    super.key,
    required this.leagueId,
    this.groups = const [],
    this.currentGroup,
    this.onGroup,
  });

  final String leagueId;
  final List<SeasonStripGroup> groups;
  final String? currentGroup;
  final ValueChanged<String>? onGroup;

  static bool gateOn(AppSessionState s) =>
      s.isAdmin || AppSettings.seasonStripEnabled.value;

  /// Şerit bu turnuvada görünüyor mu (kapı + birden çok aktif sezon).
  static bool shows(AppSessionState s, String? leagueId) =>
      leagueId != null &&
      gateOn(s) &&
      SeasonCategory.activeCached(leagueId).length > 1;

  @override
  State<SeasonStrip> createState() => _SeasonStripState();
}

class _SeasonStripState extends State<SeasonStrip> {
  @override
  void initState() {
    super.initState();
    SeasonCategory.activeOf(widget.leagueId);
  }

  @override
  void didUpdateWidget(covariant SeasonStrip old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      SeasonCategory.activeOf(widget.leagueId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        SeasonCategory.changes,
        SeasonCategory.chosen,
        AppSettings.seasonStripEnabled,
        ActiveTournament.theme,
      ]),
      builder: (context, _) {
        final session = AppSession.of(context).value;
        if (!SeasonStrip.gateOn(session)) return const SizedBox.shrink();
        final list = SeasonCategory.activeCached(widget.leagueId);
        if (list.length < 2) return const SizedBox.shrink();
        final sel =
            SeasonCategory.of(widget.leagueId, list.map((s) => s.id)) ??
            list.first.id;
        final cur = list.firstWhere(
          (s) => s.id == sel,
          orElse: () => list.first,
        );
        final t = ActiveTournament.theme.value;
        final p = t?.primary ?? const Color(0xFF0F766E);
        final pd = t?.primaryDark ?? const Color(0xFF064E3B);
        final line = t?.secondary ?? Colors.white;
        final groups = widget.groups;
        // Keskin: düz koyu şerit, vurgu alt çizgi, eğik büyük harf sezon adı,
        // bölge turnuva renginde eğik blokta.
        final keskin = KeskinBox.on;
        final k = AppStyle.t;
        final g = groups.length > 1
            ? groups.where((x) => x.id == widget.currentGroup).firstOrNull
            : null;
        return Semantics(
          button: true,
          label: 'Sezon ve bölge seç',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _open(context, list, sel),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
              decoration: keskin
                  ? BoxDecoration(
                      color: k.surfaceSolid,
                      border: Border(
                        bottom: BorderSide(color: k.accent, width: 2),
                      ),
                    )
                  : BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color.lerp(pd, Colors.black, 0.25)!,
                          Color.lerp(p, Colors.black, 0.2)!,
                        ],
                      ),
                      border: Border(bottom: BorderSide(color: line, width: 2)),
                    ),
              // Sezon adı ortada; bölge (varsa) sağda.
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    // Bölge hapı sağdaysa uzun sezon adı onun altına girmesin.
                    padding: EdgeInsets.symmetric(
                      horizontal: g != null ? 100 : 0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            keskin ? trUpper(cur.label) : cur.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w800,
                              fontStyle: keskin ? FontStyle.italic : null,
                              fontSize: keskin ? 17 : 16,
                              letterSpacing: 0.3,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: keskin ? k.accent : const Color(0xFFF5B83D),
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                  if (g != null && keskin)
                    Align(
                      alignment: Alignment.centerRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: KeskinBlock(
                          color: k.accent,
                          padding: const EdgeInsets.fromLTRB(10, 3, 10, 3),
                          child: Text(
                            trUpper(g.label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w800,
                              fontStyle: FontStyle.italic,
                              fontSize: 14,
                              color: k.onAccent,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (g != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 160),
                        padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.place_rounded,
                              size: 14,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                g.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'BarlowCondensed',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _open(
    BuildContext context,
    List<CategorySeason> list,
    String sel,
  ) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final top = box.localToGlobal(Offset(0, box.size.height)).dy;
    final groups = widget.groups.length > 1 ? widget.groups : const [];
    final accent = ActiveTournament.theme.value?.primary ?? Colors.teal;
    final picked = await showGeneralDialog<(String, String)>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) => _Popover(
        top: top + 6,
        leagueId: widget.leagueId,
        seasons: list,
        selected: sel,
        groups: groups.cast<SeasonStripGroup>(),
        currentGroup: widget.currentGroup,
        accent: accent,
      ),
      transitionBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    );
    // Sezon pencerede seçilince hemen uygulanır (bölgeli sezonda pencere
    // açık kalır); burada yalnız bölge.
    if (picked == null) return;
    if (picked.$1 == 's') {
      await SeasonCategory.choose(widget.leagueId, picked.$2);
    } else {
      widget.onGroup?.call(picked.$2);
    }
  }
}

/// Açılır liste (A): üstte sezonlar, altında seçili sezonun bölgeleri.
/// 2026-12-01: bölgesi olan sezona dokununca liste kapanmaz, o sezonun
/// bölgeleri gelir (başka bölge seçilebilsin); bölgesi yoksa kapanır.
class _Popover extends StatefulWidget {
  const _Popover({
    required this.top,
    required this.leagueId,
    required this.seasons,
    required this.selected,
    required this.groups,
    required this.currentGroup,
    required this.accent,
  });

  final double top;
  final String leagueId;
  final List<CategorySeason> seasons;
  final String selected;
  final List<SeasonStripGroup> groups;
  final String? currentGroup;
  final Color accent;

  @override
  State<_Popover> createState() => _PopoverState();
}

class _PopoverState extends State<_Popover> {
  late String selected = widget.selected;
  late List<SeasonStripGroup> groups = widget.groups;
  late String? currentGroup = widget.currentGroup;
  bool _loading = false;

  double get top => widget.top;
  List<CategorySeason> get seasons => widget.seasons;
  Color get accent => widget.accent;

  /// Sezonun bölgeleri (grup + takım sayısı).
  Future<List<SeasonStripGroup>> _groupsOf(String seasonId) async {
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
    return [
      for (final r in res[0])
        SeasonStripGroup(
          id: r['id'].toString(),
          label: (r['name'] ?? '').toString(),
          teams: counts[r['id'].toString()] ?? 0,
        ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  }

  Future<void> _pickSeason(String id) async {
    if (id == selected) {
      if (groups.length < 2) Navigator.pop(context, ('s', id));
      return;
    }
    setState(() {
      selected = id;
      groups = const [];
      currentGroup = null;
      _loading = true;
    });
    // Sezon hemen uygulanır; pencere bölgeler için açık kalabilir.
    SeasonCategory.choose(widget.leagueId, id);
    List<SeasonStripGroup> list;
    try {
      list = await _groupsOf(id);
    } catch (_) {
      list = const [];
    }
    if (!mounted || selected != id) return;
    if (list.length < 2) {
      Navigator.pop(context, ('s', id));
      return;
    }
    setState(() {
      groups = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Kısa adlar (+40 | +47) yan yana, uzunlar alt alta.
    final short = seasons.every((s) => s.label.characters.length <= 10);
    Widget season(CategorySeason s) {
      final on = s.id == selected;
      return Material(
        color: on ? accent : Colors.transparent,
        borderRadius: AppStyle.r(8),
        child: InkWell(
          borderRadius: AppStyle.r(8),
          onTap: () => _pickSeason(s.id),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: short ? 6 : 12,
              vertical: 8,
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

    return Stack(
      children: [
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: Center(
            child: Material(
              color: const Color(0xFF1E2739),
              elevation: 12,
              shape: RoundedRectangleBorder(
                borderRadius: AppStyle.r(14),
                side: const BorderSide(color: Color(0xFF2C3446)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: (size.width * 0.82).clamp(260, 380),
                  minWidth: (size.width * 0.82).clamp(260, 380),
                  maxHeight: size.height - top - 40,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        margin: const EdgeInsets.all(10),
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.3),
                          borderRadius: AppStyle.r(10),
                        ),
                        child: short
                            ? Row(
                                children: [
                                  for (final s in seasons)
                                    Expanded(child: season(s)),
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
                        ),
                      for (final g in groups)
                        _groupRow(context, g, g.id == currentGroup),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupRow(BuildContext context, SeasonStripGroup g, bool on) {
    return InkWell(
      onTap: () => Navigator.pop(context, ('g', g.id)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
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
            // Ad + SENİN solda, takım sayısı hep sağ kenarda hizalı.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.9),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (g.mine) ...[
                    const SizedBox(width: 6),
                    const Text(
                      'SENİN',
                      style: TextStyle(
                        color: Color(0xFFF5B83D),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ],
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
