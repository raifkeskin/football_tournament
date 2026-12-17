import 'package:flutter/material.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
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

/// Ana sayfada bandın hemen altında bölge şeridi (2026-12-16): sezon
/// seçimi bantta turnuva adının altında; şeritte yalnız seçili sezonun
/// bölgeleri (birden çoksa). 3 ve daha az bölge: eşit bölmeler (C);
/// daha fazlası: tek satır + açılır liste (A).
/// Kapı season_strip_enabled (kapalıyken yalnız admin).
class SeasonStrip extends StatelessWidget {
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

  /// Şerit görünüyor mu (kapı + seçili sezonda birden çok bölge).
  static bool shows(AppSessionState s, int groupCount) =>
      gateOn(s) && groupCount > 1;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettings.seasonStripEnabled,
        ActiveTournament.theme,
      ]),
      builder: (context, _) {
        final session = AppSession.of(context).value;
        if (!shows(session, groups.length)) return const SizedBox.shrink();
        final t = ActiveTournament.theme.value;
        final p = t?.primary ?? const Color(0xFF0F766E);
        final pd = t?.primaryDark ?? const Color(0xFF064E3B);
        final line = t?.secondary ?? Colors.white;
        final keskin = KeskinBox.on;
        final k = AppStyle.t;
        final accent = keskin ? k.accent : p;
        final onAccent = keskin ? k.onAccent : Colors.white;
        final cur =
            groups.where((x) => x.id == currentGroup).firstOrNull ??
            groups.first;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 3, 10, 3),
          decoration: keskin
              ? BoxDecoration(
                  color: k.surfaceSolid,
                  border: Border(bottom: BorderSide(color: k.accent, width: 2)),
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
          child: groups.length <= 3
              ? _segments(cur, accent, onAccent, keskin)
              : _row(context, cur, accent, keskin),
        );
      },
    );
  }

  /// C: eşit bölmeler; tek satır, uzun ad sığmazsa küçülür (şerit ince).
  Widget _segments(
    SeasonStripGroup cur,
    Color accent,
    Color onAccent,
    bool keskin,
  ) {
    Widget seg(SeasonStripGroup g) {
      final on = g.id == cur.id;
      return Material(
        color: on ? accent : Colors.transparent,
        borderRadius: AppStyle.r(8),
        child: InkWell(
          borderRadius: AppStyle.r(8),
          onTap: on ? null : () => onGroup?.call(g.id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 24),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                keskin ? trUpper(g.label) : g.label,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontStyle: keskin ? FontStyle.italic : null,
                  fontSize: 13.5,
                  height: 1.1,
                  color: on ? onAccent : Colors.white60,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: 'Bölge seç',
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.3),
          borderRadius: AppStyle.r(10),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final g in groups) ...[
                if (g != groups.first) const SizedBox(width: 3),
                Expanded(child: seg(g)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// A: tek satır (seçili bölge + bölge sayısı); dokununca liste.
  Widget _row(
    BuildContext context,
    SeasonStripGroup cur,
    Color accent,
    bool keskin,
  ) {
    return Builder(
      builder: (context) => Semantics(
        button: true,
        label: 'Bölge seç: ${cur.label}',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context, accent),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 3, 6, 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: AppStyle.r(10),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Bölge',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    keskin ? trUpper(cur.label) : cur.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontStyle: keskin ? FontStyle.italic : null,
                      fontSize: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${groups.length}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: keskin ? accent : const Color(0xFFF5B83D),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, Color accent) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final top = box.localToGlobal(Offset(0, box.size.height)).dy;
    final picked = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) => _Popover(
        top: top + 10,
        groups: groups,
        currentGroup: currentGroup,
        accent: accent,
      ),
      transitionBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    );
    if (picked != null && picked != currentGroup) onGroup?.call(picked);
  }
}

/// Bölge listesi (A), sezon listesiyle aynı tasarım dili: koyu kart,
/// tam adlar, seçili bölge işaretli, kişinin bölgesi "SENİN".
class _Popover extends StatelessWidget {
  const _Popover({
    required this.top,
    required this.groups,
    required this.currentGroup,
    required this.accent,
  });

  final double top;
  final List<SeasonStripGroup> groups;
  final String? currentGroup;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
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
                      const Padding(
                        padding: EdgeInsets.fromLTRB(14, 11, 14, 9),
                        child: Text(
                          'BÖLGE',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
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
      onTap: () => Navigator.pop(context, g.id),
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
