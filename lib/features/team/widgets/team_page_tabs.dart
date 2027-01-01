import 'package:flutter/material.dart';

import '../../../core/services/photo_cutouts.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../match/models/match.dart';
import '../../match/screens/match_details_screen.dart';
import '../../player/models/player_stats.dart';
import '../../player/services/player_profile_service.dart';
import '../../player/widgets/player_card.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

const _muted = Color(0xFF94A3B8);
Color get _card => AppStyle.c(0xFF1E293B);
Color get _accent => kAdminAccent;

/// Takım sayfasının sekme çubuğu (maç detayındaki sekmelerle aynı görünüm).
class TeamPageTabBar extends StatelessWidget {
  const TeamPageTabBar({
    super.key,
    required this.index,
    required this.onChanged,
    this.labels = const ['Kadro', 'Fikstür', 'İstatistik'],
    Color? indicatorColor,
    this.filled = false,
    this.icons = const [],
    this.scrollable = false,
    this.twoRows = false,
    this.dense = false,
  }) : _indicatorColor = indicatorColor;

  /// true (filled ile): alçak sekmeler; listede daha çok satır görünsün.
  final bool dense;

  final int index;
  final ValueChanged<int> onChanged;
  final List<String> labels;

  /// Seçili sekmenin alt çizgisi (oyuncu kartında turnuva rengi).
  final Color? _indicatorColor;
  Color get indicatorColor => _indicatorColor ?? _accent;

  /// true: seçili sekmenin zemini tamamen renklenir (alt çizgi yerine).
  final bool filled;

  /// Sekme adının önündeki simgeler (sırayla; null = simge yok).
  final List<Widget?> icons;

  /// true: sekmeler doğal genişliğinde, yana kayar ve aralarında ince ayraç
  /// olur; yazı büyütülse de küçülmez, üst üste binmez (oyuncu kartı).
  final bool scrollable;

  /// true: 4'ten çok sekme iki sıraya bölünür (hepsi görünür); sekmeler
  /// alçak, hepsi eşit genişlikte, iki sırada aynı sütunlarda (oyuncu
  /// kartı).
  final bool twoRows;

  @override
  Widget build(BuildContext context) {
    if (filled) return _buildFilled();
    if (twoRows) return _buildRows();
    if (scrollable) return _ScrollTabs(bar: this);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => onChanged(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        // Keskin: alt çizgi yerine eğik dolu blok.
                        color: i == index && !KeskinBox.on
                            ? indicatorColor
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  alignment: Alignment.center,
                  // Dar ekranda dört sekme sığsın diye yazı küçülür.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _keskinLabel(
                      i == index,
                      Text(
                        labels[i],
                        maxLines: 1,
                        style: TextStyle(
                          color: i == index
                              ? (KeskinBox.on
                                    ? AppStyle.t.onAccent
                                    : Colors.white)
                              : _muted,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          fontStyle: KeskinBox.on ? FontStyle.italic : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

extension on TeamPageTabBar {
  /// Keskin: seçili sekmenin adı turnuva renginde eğik blokta.
  Widget _keskinLabel(bool selected, Widget text) {
    if (!KeskinBox.on || !selected) return text;
    return KeskinBlock(
      color: indicatorColor,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: text,
    );
  }

  Widget _buildRows() {
    final n = labels.length;
    final split = n > 4 ? (n + 1) ~/ 2 : n;
    final line = Colors.white.withValues(alpha: 0.08);
    Widget row(int from, int to) => Row(
      children: [
        for (var i = from; i < to; i++) ...[
          if (i > from)
            Container(
              width: 1,
              height: 14,
              color: Colors.white.withValues(alpha: 0.14),
            ),
          Expanded(
            child: InkWell(
              onTap: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 7, 4, 6),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: i == index ? indicatorColor : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    style: TextStyle(
                      color: i == index ? Colors.white : _muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        // Eksik sırada boş hücre: sütunlar iki sırada hizalı kalır.
        for (var k = to - from; k < split; k++) const Spacer(),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(0, split),
          if (split < n) ...[Container(height: 1, color: line), row(split, n)],
        ],
      ),
    );
  }
}

class _ScrollTabs extends StatefulWidget {
  const _ScrollTabs({required this.bar});

  final TeamPageTabBar bar;

  @override
  State<_ScrollTabs> createState() => _ScrollTabsState();
}

class _ScrollTabsState extends State<_ScrollTabs> {
  final _keys = <int, GlobalKey>{};

  @override
  void didUpdateWidget(covariant _ScrollTabs old) {
    super.didUpdateWidget(old);
    if (old.bar.index != widget.bar.index) {
      // Seçilen sekme kenarda kaldıysa görünür alana kaydır.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _keys[widget.bar.index]?.currentContext;
        if (c != null && c.mounted) {
          Scrollable.ensureVisible(
            c,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bar;
    final divider = Container(
      width: 1,
      height: 16,
      color: Colors.white.withValues(alpha: 0.14),
    );
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      // Sığarsa satırı doldurur; sığmazsa yana kayar.
      child: LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: c.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < b.labels.length; i++) ...[
                  if (i > 0) divider,
                  InkWell(
                    key: _keys.putIfAbsent(i, GlobalKey.new),
                    onTap: () => b.onChanged(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: i == b.index
                                ? b.indicatorColor
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Text(
                        b.labels[i],
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: i == b.index ? Colors.white : _muted,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on TeamPageTabBar {
  Widget _buildFilled() {
    return Container(
      padding: EdgeInsets.all(dense ? 2 : 3),
      decoration: BoxDecoration(
        color: _card.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(dense ? 11 : 14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            // Yazısız (yalnız simgeli) sekme dar kalır.
            Expanded(
              flex: labels[i].isEmpty ? 2 : 3,
              child: Material(
                color: i == index ? indicatorColor : Colors.transparent,
                borderRadius: BorderRadius.circular(dense ? 9 : 11),
                child: InkWell(
                  borderRadius: BorderRadius.circular(dense ? 9 : 11),
                  onTap: () => onChanged(i),
                  child: Container(
                    height: dense ? 30 : 38,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i < icons.length && icons[i] != null) ...[
                            icons[i]!,
                            if (labels[i].isNotEmpty) const SizedBox(width: 5),
                          ],
                          if (labels[i].isNotEmpty)
                            Text(
                              labels[i],
                              maxLines: 1,
                              style: TextStyle(
                                color: i == index ? Colors.white : _muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Takımın sezondaki maçları: yaklaşanlar önce, sonra oynananlar (yeniden
/// eskiye). Satıra dokununca maç detayı açılır.
class TeamFixtureTab extends StatefulWidget {
  const TeamFixtureTab({
    super.key,
    required this.seasonId,
    required this.teamId,
    required this.teamName,
  });

  final String seasonId;
  final String teamId;
  final String teamName;

  @override
  State<TeamFixtureTab> createState() => _TeamFixtureTabState();
}

class _TeamFixtureTabState extends State<TeamFixtureTab> {
  // Sekme değişince yeniden okunmasın: sezon+takım başına bir kez.
  static final Map<String, Future<List<TeamMatch>>> _cache = {};

  late Future<List<TeamMatch>> _future;

  String get _key => '${widget.seasonId}|${widget.teamId}';

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(TeamFixtureTab old) {
    super.didUpdateWidget(old);
    if (old.seasonId != widget.seasonId || old.teamId != widget.teamId) {
      _future = _load();
    }
  }

  Future<List<TeamMatch>> _load() => _cache.putIfAbsent(
    _key,
    () => PlayerProfileService().loadTeamMatches(
      MyTeam(
        seasonId: widget.seasonId,
        teamId: widget.teamId,
        teamName: widget.teamName,
        leagueName: '',
        seasonName: '',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TeamMatch>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator(color: _accent)),
          );
        }
        if (snap.hasError) {
          _cache.remove(_key);
          return _empty('Maçlar yüklenemedi.');
        }
        final all = snap.data ?? const <TeamMatch>[];
        if (all.isEmpty) return _empty('Bu sezon için maç yok.');
        final upcoming = all.where((m) => !_isDone(m.match)).toList();
        final played = all.where((m) => _isDone(m.match)).toList().reversed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (upcoming.isNotEmpty) ...[
              _label('YAKLAŞAN MAÇLAR'),
              for (final m in upcoming) _row(context, m),
            ],
            if (played.isNotEmpty) ...[
              _label('OYNANAN MAÇLAR'),
              for (final m in played) _row(context, m),
            ],
          ],
        );
      },
    );
  }

  static bool _isDone(MatchModel m) =>
      m.status == MatchStatus.finished || m.status == MatchStatus.cancelled;

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(
      text,
      style: TextStyle(
        color: _accent,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.all(32),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: _muted),
    ),
  );

  Widget _row(BuildContext context, TeamMatch tm) {
    final m = tm.match;
    final isHome = m.homeTeamId.trim() == widget.teamId.trim();
    final opponent = isHome ? tm.awayName : tm.homeName;
    final opponentLogo = isHome ? tm.awayLogo : tm.homeLogo;
    final d = tm.startsAt;
    String two(int v) => v.toString().padLeft(2, '0');
    final date = d == null ? '–' : '${two(d.day)}.${two(d.month)}';
    final time = d == null ? '' : '${two(d.hour)}:${two(d.minute)}';

    // Sağdaki sonuç kutusu: skor (G/B/M rengiyle), ERT, İPT ya da saat.
    final (String text, Color color) result = switch (m.displayStatus) {
      // Yarıda kalan maç: skor sarı (sonuç sayılmaz).
      MatchStatus.cancelled when m.isAbandoned => (
        m.abandonScoreVisible
            ? '${m.homeScore} - ${m.awayScore}'
            : (m.abandonTag ?? 'İPT'),
        const Color(0xFFFBBF24),
      ),
      MatchStatus.cancelled => ('İPT', Colors.white54),
      MatchStatus.postponed => ('ERT', Colors.white54),
      MatchStatus.finished => () {
        final mine = isHome ? m.homeScore : m.awayScore;
        final their = isHome ? m.awayScore : m.homeScore;
        return (
          '${m.homeScore} - ${m.awayScore}',
          mine > their
              ? _accent
              : mine < their
              ? const Color(0xFFF87171)
              : const Color(0xFFFBBF24),
        );
      }(),
      MatchStatus.live || MatchStatus.halftime => (
        '${m.homeScore} - ${m.awayScore}',
        const Color(0xFFF87171),
      ),
      MatchStatus.notStarted => (time.isEmpty ? '–' : time, Colors.white),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _card,
        borderRadius: AppStyle.r(14),
        child: InkWell(
          borderRadius: AppStyle.r(14),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              settings: const RouteSettings(name: 'MatchDetailsScreen'),
              builder: (_) => StyleScope(child: MatchDetailsScreen(match: m)),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Column(
                    children: [
                      Text(
                        date,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        m.week == null ? '' : '${m.week}. hf',
                        style: const TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 30,
                  height: 30,
                  child: opponentLogo.trim().isEmpty
                      ? const Icon(Icons.shield_outlined, color: _muted)
                      : WebSafeImage(
                          url: opponentLogo,
                          width: 30,
                          height: 30,
                          fit: BoxFit.contain,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shortTeamName(opponent),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        [
                          isHome ? 'İç saha' : 'Deplasman',
                          if ((tm.pitchName ?? '').trim().isNotEmpty)
                            tm.pitchName!.trim(),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: result.$2.withValues(alpha: 0.12),
                    borderRadius: AppStyle.r(10),
                  ),
                  child: Text(
                    result.$1,
                    style: TextStyle(
                      color: result.$2,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

/// Takım oyuncularının sezon istatistikleri (gol sırasına göre). Sayılar
/// istatistik ekranıyla aynı kaynaktan gelir.
class TeamStatsTab extends StatelessWidget {
  const TeamStatsTab({
    super.key,
    required this.seasonId,
    required this.teamId,
    required this.players,
    this.photoOf,
  });

  final String seasonId;
  final String teamId;
  final List<PlayerModel> players;

  /// Oyuncunun (turnuvadaki) fotoğrafı; yoksa boş.
  final String Function(PlayerModel)? photoOf;

  /// Dekupesi varsa dekupe, yoksa yuvarlak fotoğraf, hiç yoksa hiçbir şey.
  Widget _photo(BuildContext context, PlayerModel p) {
    final url = (photoOf?.call(p) ?? p.photoUrl ?? '').trim();
    if (url.isEmpty) return const SizedBox.shrink();
    final round = Container(
      width: 32,
      height: 32,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: WebSafeImage(url: url, width: 32, height: 32, fit: BoxFit.cover),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: ValueListenableBuilder<Map<String, String>>(
        valueListenable: PhotoCutouts.map,
        builder: (context, cutouts, _) {
          final cut = PhotoCutouts.visible(context) ? cutouts[url] : null;
          if (cut == null || cut.isEmpty) return round;
          return SizedBox(
            width: 32,
            height: 32,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -4,
                  right: -4,
                  bottom: 0,
                  height: 42,
                  child: Image.network(
                    cut,
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomCenter,
                    errorBuilder: (_, _, _) => round,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // İstatistik anahtarı oyuncu id'si.
    final idByKey = <String, String>{for (final p in players) p.id: p.id};
    PhotoCutouts.ensureLoaded();
    return StreamBuilder<List<PlayerStats>>(
      stream: ServiceLocator.matchService.watchPlayerStats(
        tournamentId: seasonId,
      ),
      builder: (context, snap) {
        if (!snap.hasData) {
          return Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator(color: _accent)),
          );
        }
        // Kadrodaki oyuncular; istatistiği olmayan da 0 ile listelenir.
        final stats = <String, PlayerStats>{};
        for (final s in snap.data!) {
          final id = idByKey[s.playerPhone.trim()];
          if (id != null) stats[id] = s;
        }
        final rows = players.toList()
          ..sort((a, b) {
            final x = stats[a.id], y = stats[b.id];
            final g = (y?.goals ?? 0).compareTo(x?.goals ?? 0);
            if (g != 0) return g;
            final as = (y?.assists ?? 0).compareTo(x?.assists ?? 0);
            if (as != 0) return as;
            return (y?.matchesPlayed ?? 0).compareTo(x?.matchesPlayed ?? 0);
          });
        int sum(int Function(PlayerStats) f) =>
            stats.values.fold(0, (a, s) => a + f(s));

        const head = TextStyle(
          color: _muted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        );
        Widget cell(String v, TextStyle style) => SizedBox(
          width: 30,
          child: Text(v, textAlign: TextAlign.center, style: style),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 14),
            Row(
              children: [
                _total('${sum((s) => s.goals)}', 'Gol', _accent),
                const SizedBox(width: 8),
                _total(
                  '${sum((s) => s.assists)}',
                  'Asist',
                  const Color(0xFFA78BFA),
                ),
                const SizedBox(width: 8),
                _total(
                  '${sum((s) => s.yellowCards)}',
                  'Sarı',
                  const Color(0xFFFBBF24),
                ),
                const SizedBox(width: 8),
                _total(
                  '${sum((s) => s.redCards)}',
                  'Kırmızı',
                  const Color(0xFFF87171),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: _card,
                borderRadius: AppStyle.r(16),
              ),
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('Oyuncu', style: head)),
                      for (final h in ['M', 'G', 'A', 'S', 'K']) cell(h, head),
                    ],
                  ),
                  for (final p in rows)
                    InkWell(
                      onTap: () => showPlayerCard(context, playerKey: p.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            _photo(context, p),
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            for (final v in [
                              stats[p.id]?.matchesPlayed ?? 0,
                              stats[p.id]?.goals ?? 0,
                              stats[p.id]?.assists ?? 0,
                              stats[p.id]?.yellowCards ?? 0,
                              stats[p.id]?.redCards ?? 0,
                            ])
                              cell(
                                '$v',
                                TextStyle(
                                  color: v == 0 ? Colors.white38 : Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _total(String value, String label, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
        ],
      ),
    ),
  );
}
