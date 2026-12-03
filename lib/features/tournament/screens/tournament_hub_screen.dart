import '../../basketball/screens/basket_standings_view.dart';
import 'dart:math' as math;

import '../../auth/signup_gate.dart';
import 'package:flutter/material.dart';
import '../../../core/services/season_category.dart';

import '../../../core/services/app_accent.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/team_colors.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/global_filter.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/table_feed.dart';
import '../../../core/services/active_tournament.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/icons_3d.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../match/models/match.dart';
import '../../match/screens/fixture_screen.dart';
import '../../news/screens/news_screens.dart';
import '../../player/screens/stats_screen.dart';
import '../../team/screens/groups_screen.dart';
import '../models/league.dart';
import '../models/league_format.dart';
import 'playoff_view.dart';
import '../models/season.dart';
import '../../team/transfers/transfers_screen.dart';

enum TournamentHubTab { standings, playoff, fixture, stats, news }

/// Sekme adları.
const _tabLabels = {
  TournamentHubTab.standings: 'Puan Durumu',
  TournamentHubTab.playoff: 'Play-Off',
  TournamentHubTab.fixture: 'Fikstür',
  TournamentHubTab.stats: 'İstatistik',
  TournamentHubTab.news: 'Haberler',
};

/// Turnuva Sayfası: bir turnuva + sezon + grubun Puan Durumu, Fikstür,
/// İstatistik ve Haberler sekmeleri. Bantta sezon seçici (aktif sezon seçili
/// gelir; önceki sezonlara geçilebilir). Birden fazla grup varsa sekmelerin
/// üstünde grup çipleri; [groupId] verilirse (ör. takvimden) o grup seçili
/// açılır.
class TournamentHubScreen extends StatefulWidget {
  const TournamentHubScreen({
    super.key,
    required this.leagueId,
    this.seasonId,
    this.groupId,
    this.regionId,
    this.initialTab = TournamentHubTab.standings,
    this.initialWeek,
  });

  final String leagueId;

  /// Boşsa turnuvanın varsayılan (aktif) sezonu.
  final String? seasonId;

  /// Boşsa sezonun ilk grubu.
  final String? groupId;

  /// [groupId] boşsa bu bölgenin ilk grubu seçili açılır (ör. ana sayfadaki
  /// haberden gelince haberin bölgesi; Haberler sekmesi bölgeye göre süzer).
  final String? regionId;
  final TournamentHubTab initialTab;

  /// Fikstür bu haftayla açılır (ör. ana sayfada "Geçen hafta › Sonuçlar").
  final int? initialWeek;

  static Future<void> open(
    BuildContext context, {
    required String leagueId,
    String? seasonId,
    String? groupId,
    String? regionId,
    TournamentHubTab initialTab = TournamentHubTab.standings,
    int? initialWeek,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TournamentHubScreen'),
        builder: (_) => TournamentHubScreen(
          leagueId: leagueId,
          seasonId: seasonId,
          groupId: groupId,
          regionId: regionId,
          initialTab: initialTab,
          initialWeek: initialWeek,
        ),
      ),
    );
  }

  @override
  State<TournamentHubScreen> createState() => _TournamentHubScreenState();
}

class _TournamentHubScreenState extends State<TournamentHubScreen>
    with SingleTickerProviderStateMixin {
  static const _bgDark = Color(0xFF0F172A);

  /// Görünen sekmeler: Play-Off yalnız sezonun lig formatında kupa varsa
  /// ve ("Bugün bitse" açık, eşleşme oluşturulmuş ya da yetkili) görünür.
  List<TournamentHubTab> _visible = [
    for (final t in TournamentHubTab.values)
      if (t != TournamentHubTab.playoff) t,
  ];

  late TabController _tabs = TabController(
    length: _visible.length,
    vsync: this,
    initialIndex: math.max(0, _visible.indexOf(widget.initialTab)),
  )..addListener(_onTab);

  TournamentHubTab get _current => _visible[_tabs.index];

  /// Seçili sezonun lig formatı ve oluşturulmuş eşleşme var mı.
  LeagueFormat? _format;
  bool _hasBrackets = false;
  String? _playoffSeason;

  Future<void> _loadPlayoff(String seasonId) async {
    _playoffSeason = seasonId;
    try {
      final row = await Supabase.instance.client
          .from('seasons')
          .select('league_format')
          .eq('id', seasonId)
          .maybeSingle();
      final brackets = await loadCupBrackets(seasonId);
      if (!mounted || _playoffSeason != seasonId) return;
      _format = LeagueFormat.fromJson(row?['league_format']);
      _hasBrackets = brackets.isNotEmpty;
      _syncTabs();
    } catch (_) {}
  }

  void _syncTabs() {
    final f = _format;
    final show =
        f != null &&
        f.cups.isNotEmpty &&
        (f.showIfNow ||
            _hasBrackets ||
            AppSession.of(context).value.canManageLeague(widget.leagueId));
    final next = [
      for (final t in TournamentHubTab.values)
        if (t != TournamentHubTab.playoff || show) t,
    ];
    if (next.length == _visible.length) return;
    final current = _current;
    final old = _tabs;
    setState(() {
      _visible = next;
      _tabs = TabController(
        length: next.length,
        vsync: this,
        initialIndex: math.max(0, next.indexOf(current)),
      )..addListener(_onTab);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  late final Stream<League?> _leagueStream = ServiceLocator.leagueService
      .watchLeagueById(widget.leagueId);
  late final Stream<List<Season>> _seasonsStream = watchTableRows(
    Supabase.instance.client,
    table: 'seasons',
    column: 'league_id',
    value: widget.leagueId,
    orderBy: 'start_date',
    ascending: false,
  ).map((rows) => rows.map((r) => Season.fromMap(r)).toList());

  String? _seasonId;
  String? _groupId;
  Stream<List<GroupModel>>? _groupsStream;

  /// Fikstür sekmesinin seçili hafta afişi (yetki ve maç varsa dolu).
  final _fixtureShare = ValueNotifier<VoidCallback?>(null);

  /// Fikstür sekmesinin seçili gün videosu (şimdilik yalnız admin).
  final _fixtureVideo = ValueNotifier<VoidCallback?>(null);

  /// İstatistik sekmesinin Gol / Asist krallığı afişi.
  final _statsShare = ValueNotifier<VoidCallback?>(null);

  @override
  void initState() {
    super.initState();
    _seasonId = widget.seasonId;
    _groupId = widget.groupId;
    if (_seasonId != null) {
      _groupsStream = ServiceLocator.leagueService.watchGroups(_seasonId!);
      _loadPlayoff(_seasonId!);
    }
    SeasonCategory.chosen.addListener(_onCategory);
  }

  List<Season> _lastSeasons = const [];
  List<GroupModel> _lastGroups = const [];

  /// Banttaki kategori (+40 / +47) değişince sayfa o sezona geçer.
  void _onCategory() {
    final c = SeasonCategory.chosen.value[widget.leagueId];
    if (!mounted || c == null || c == _seasonId) return;
    if (!_lastSeasons.any((s) => s.id == c)) return;
    _changeSeason(c, _lastGroups);
  }

  static int _yearOf(Season s) =>
      s.startDate?.year ??
      int.tryParse(RegExp(r'\d{4}').firstMatch(s.name)?.group(0) ?? '') ??
      0;

  /// Bu sayfanın rotası: bant içeriği (geri, turnuva kimliği, sezon) ona
  /// bağlanır.
  ModalRoute<dynamic>? _route;

  @override
  void dispose() {
    SeasonCategory.chosen.removeListener(_onCategory);
    LeagueSwitchScope.setPageBand(_route, null);
    _tabs.dispose();
    _fixtureShare.dispose();
    _fixtureVideo.dispose();
    _statsShare.dispose();
    super.dispose();
  }

  /// Bant: solda geri, ortada turnuvanın logosu ve adı, sağda sezon.
  void _syncBand(
    League? league,
    Season? season,
    List<Season> seasons,
    List<GroupModel> groups,
  ) {
    _route = ModalRoute.of(context);
    _lastSeasons = seasons;
    _lastGroups = groups;
    if (league == null) return;
    final theme = TournamentTheme.fromRow({
      'id': league.id,
      'name': league.name,
      'short_name': league.shortName,
      'logo_url': league.logoUrl,
      'theme_primary': league.themePrimary,
      'theme_secondary': league.themeSecondary,
    });
    if (theme == null) return;
    LeagueSwitchScope.setPageBand(
      _route,
      PageBand(
        theme: theme,
        onBack: () => Navigator.of(context).maybePop(),
        trailing: season == null
            ? null
            // Sağda yalnız yıl; aynı yılın kategorileri (+40 / +47) ortada.
            : _BandSeasonButton(
                text: '${_yearOf(season)}',
                canPick: seasons.map(_yearOf).toSet().length > 1,
                onTap: () => _pickSeason(seasons, groups),
              ),
      ),
    );
  }

  void _onTab() {
    if (!_tabs.indexIsChanging && mounted) setState(() {});
  }

  void _useSeason(String seasonId) {
    _seasonId = seasonId;
    _groupsStream = ServiceLocator.leagueService.watchGroups(seasonId);
    _loadPlayoff(seasonId);
  }

  /// Başka sezona geçiş: aynı adlı grup varsa o, yoksa ilk grup açılır.
  Future<void> _changeSeason(String seasonId, List<GroupModel> current) async {
    if (seasonId == _seasonId) return;
    final currentName = current
        .where((g) => g.id == _groupId)
        .firstOrNull
        ?.name
        .trim()
        .toLowerCase();
    final groups = await ServiceLocator.leagueService
        .watchGroups(seasonId)
        .first;
    if (!mounted) return;
    final same = groups
        .where((g) => g.name.trim().toLowerCase() == currentName)
        .firstOrNull;
    setState(() {
      _useSeason(seasonId);
      _groupId = (same ?? groups.firstOrNull)?.id;
    });
  }

  /// Yıl listesi: bandın altında, sağa yaslı açılır. Seçilen yılda birden
  /// çok kategori varsa seçili kategori (yoksa ilk aktif) açılır.
  Future<void> _pickSeason(
    List<Season> seasons,
    List<GroupModel> groups,
  ) async {
    final band = bandRectInOverlay();
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (band == null || overlay == null) return;
    final years = seasons.map(_yearOf).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    final cur = seasons.where((s) => s.id == _seasonId).firstOrNull;
    final curYear = cur == null ? null : _yearOf(cur);
    final picked = await showMenu<int>(
      context: context,
      color: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(band.right - 8, band.bottom, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final y in years)
          PopupMenuItem<int>(
            value: y,
            child: Row(
              children: [
                Icon(
                  y == curYear
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 18,
                  color: y == curYear ? Colors.white : Colors.white38,
                ),
                const SizedBox(width: 10),
                Text(
                  '$y',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (picked == null || picked == curYear) return;
    final ofYear = [
      for (final s in seasons)
        if (_yearOf(s) == picked) s,
    ];
    if (ofYear.isEmpty) return;
    final chosen = SeasonCategory.of(widget.leagueId, [
      for (final s in ofYear)
        if (s.isActive) s.id,
    ]);
    final target =
        chosen ??
        ofYear.where((s) => s.isActive).firstOrNull?.id ??
        ofYear.first.id;
    await _changeSeason(target, groups);
  }

  static Color _color(String? hex, Color fallback) {
    final h = (hex ?? '').replaceAll('#', '').trim();
    final v = int.tryParse(h, radix: 16);
    return h.length == 6 && v != null ? Color(0xFF000000 | v) : fallback;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<League?>(
      stream: _leagueStream,
      builder: (context, leagueSnap) {
        final league = leagueSnap.data;
        final accent = AppAccent.bandFor(
          league?.id,
          _color(league?.themeSecondary, const Color(0xFF10B981)),
        );
        return StreamBuilder<List<Season>>(
          stream: _seasonsStream,
          builder: (context, seasonSnap) {
            final seasons = seasonSnap.data ?? const <Season>[];
            if (_seasonId == null && seasons.isNotEmpty) {
              _useSeason(pickDefaultSeasonId(seasons));
            }
            return StreamBuilder<List<GroupModel>>(
              stream: _groupsStream,
              builder: (context, groupSnap) {
                final groups = [...groupSnap.data ?? const <GroupModel>[]]
                  ..sort(
                    (a, b) =>
                        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  );
                final group =
                    groups.where((g) => g.id == _groupId).firstOrNull ??
                    (widget.regionId == null
                        ? null
                        : groups
                              .where((g) => g.regionId == widget.regionId)
                              .firstOrNull) ??
                    groups.firstOrNull;
                final season = seasons
                    .where((s) => s.id == _seasonId)
                    .firstOrNull;
                _syncBand(league, season, seasons, groups);
                // Başlık çubuğu yok: sekmeler doğrudan bandın altında.
                return Scaffold(
                  backgroundColor: _bgDark,
                  // Afiş paylaşma: sekmelerin yanında değil, sağ altta yüzer.
                  floatingActionButton: _shareButton(group, accent),
                  body: Stack(
                    children: [
                      Positioned.fill(
                        child: _HubBackdrop(
                          primary: _color(
                            league?.themePrimary,
                            const Color(0xFF13223F),
                          ),
                          glow: _color(
                            league?.themeSecondary,
                            const Color(0xFFC0C7D1),
                          ),
                          logoUrl: league?.logoUrl ?? '',
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 3'ten fazla grup: ana sayfadaki gibi bandın
                            // altında satır boyu şerit + açılır liste.
                            if (groups.length > 3 && group != null)
                              _GroupStrip(
                                groups: groups,
                                selected: group,
                                accent: accent,
                                onSelect: (id) => setState(() => _groupId = id),
                              ),
                            // Sekme bandı doğrudan bandın (varsa grup
                            // şeridinin) altında, kenardan kenara.
                            _HubTabBar(
                              controller: _tabs,
                              accent: accent,
                              tabs: _visible,
                            ),
                            // 2-3 grup: sekmelerin altında ortalı grup çipleri;
                            // tek gruplu turnuvada satır yok.
                            if (groups.length > 1 &&
                                groups.length <= 3 &&
                                group != null) ...[
                              const SizedBox(height: 8),
                              _GroupChips(
                                groups: groups,
                                selectedId: group.id,
                                accent: accent,
                                onSelect: (id) => setState(() => _groupId = id),
                              ),
                            ],
                            Expanded(
                              child: season == null || group == null
                                  ? Center(
                                      child:
                                          groupSnap.hasData &&
                                              seasonSnap.hasData
                                          ? const Text(
                                              'Bu sezonda henüz grup yok.',
                                              style: TextStyle(
                                                color: Colors.white70,
                                              ),
                                            )
                                          : const CircularProgressIndicator(),
                                    )
                                  : TabBarView(
                                      controller: _tabs,
                                      children: [
                                        for (final t in _visible)
                                          _tabView(t, season, group, accent),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _tabView(
    TournamentHubTab tab,
    Season season,
    GroupModel group,
    Color accent,
  ) {
    // Basketbol turnuvası: Puan Durumu ve İstatistik basketbol sürümü.
    final basket = ActiveTournament.isBasketball(widget.leagueId);
    if (basket && tab == TournamentHubTab.standings) {
      return _KeepAlive(
        child: BasketStandingsView(
          key: ValueKey('bst|${season.id}|${group.id}'),
          seasonId: season.id,
          groupId: group.id,
          leagueId: widget.leagueId,
        ),
      );
    }
    if (basket && tab == TournamentHubTab.stats) {
      return _KeepAlive(
        child: BasketLeadersView(
          key: ValueKey('bss|${season.id}|${group.id}'),
          seasonId: season.id,
          groupId: group.id,
        ),
      );
    }
    switch (tab) {
      case TournamentHubTab.standings:
        return _KeepAlive(
          child: StandingsView(
            key: ValueKey('st|${season.id}|${group.id}'),
            leagueId: widget.leagueId,
            seasonId: season.id,
            groupId: group.id,
          ),
        );
      case TournamentHubTab.playoff:
        return _KeepAlive(
          child: PlayoffView(
            key: ValueKey('po|${season.id}|${group.id}'),
            leagueId: widget.leagueId,
            seasonId: season.id,
            groupId: group.id,
            groupName: group.name,
            format: _format ?? const LeagueFormat(),
            canManage: AppSession.of(
              context,
            ).value.canManageLeague(widget.leagueId),
            onBracketsChanged: () => _loadPlayoff(season.id),
          ),
        );
      case TournamentHubTab.fixture:
        return _KeepAlive(
          child: FixtureView(
            key: ValueKey('fx|${season.id}|${group.id}'),
            leagueId: widget.leagueId,
            seasonId: season.id,
            groupId: group.id,
            initialWeek: widget.initialWeek,
            shareAction: _fixtureShare,
            videoAction: _fixtureVideo,
            accent: accent,
          ),
        );
      case TournamentHubTab.stats:
        return _KeepAlive(
          child: StatsView(
            key: ValueKey('ss|${season.id}|${group.id}'),
            seasonId: season.id,
            groupId: group.id,
            leagueId: widget.leagueId,
            shareAction: _statsShare,
            accent: accent,
          ),
        );
      case TournamentHubTab.news:
        return _KeepAlive(
          child: Column(
            children: [
              // Sezonun transferleri (not 37); transfer yoksa görünmez.
              TransfersLink(
                key: ValueKey('tr|${season.id}'),
                seasonId: season.id,
                leagueName: season.name,
              ),
              Expanded(
                child: NewsListBody(
                  key: ValueKey('nw|${season.id}|${group.regionId}'),
                  leagueId: widget.leagueId,
                  seasonId: season.id,
                  regionId: group.regionId,
                ),
              ),
            ],
          ),
        );
    }
  }

  /// Puan Durumu ve Fikstür sekmelerinde sağ altta yüzen afiş paylaşma
  /// düğmesi.
  Widget? _shareButton(GroupModel? group, Color accent) {
    Widget fab(VoidCallback onPressed) => FloatingActionButton.small(
      heroTag: null,
      tooltip: 'Afişi paylaş',
      backgroundColor: accent,
      foregroundColor: onColorOf(accent),
      onPressed: onPressed,
      child: const Icon(Icons.ios_share_rounded),
    );
    final seasonId = _seasonId;
    // Basketbol afişleri sonraki fazda.
    if (ActiveTournament.isBasketball(widget.leagueId)) return null;
    switch (_current) {
      case TournamentHubTab.standings:
        // Afişi girişli herkes (taraftar dahil) paylaşır; misafir düğmeyi
        // görür, basınca kayıt penceresi açılır.
        if (group == null || seasonId == null) return null;
        switch (loggedInPosterAccess(context)) {
          case PosterAccess.hidden:
            return null;
          case PosterAccess.signup:
            return fab(() => signupGate(context, kind: GateKind.poster));
          case PosterAccess.share:
            break;
        }
        return fab(
          () => shareGroupStandings(
            context,
            leagueId: widget.leagueId,
            seasonId: seasonId,
            groupId: group.id,
          ),
        );
      case TournamentHubTab.fixture:
        // Gün videosu paylaş düğmesinin solunda, ikincil renkte.
        return ListenableBuilder(
          listenable: Listenable.merge([_fixtureShare, _fixtureVideo]),
          builder: (context, _) {
            final share = _fixtureShare.value;
            final video = _fixtureVideo.value;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (video != null)
                  FloatingActionButton.small(
                    heroTag: null,
                    tooltip: 'Günün maçları videosu',
                    backgroundColor: const Color(0xFF1E293B),
                    foregroundColor: accent,
                    onPressed: video,
                    child: const Icon(Icons.movie_creation_outlined),
                  ),
                if (video != null && share != null) const SizedBox(width: 12),
                if (share != null) fab(share),
              ],
            );
          },
        );
      case TournamentHubTab.stats:
        return ValueListenableBuilder<VoidCallback?>(
          valueListenable: _statsShare,
          builder: (context, share, _) =>
              share == null ? const SizedBox.shrink() : fab(share),
        );
      case TournamentHubTab.playoff:
      case TournamentHubTab.news:
        return null;
    }
  }
}

/// Grup çipleri: sığarsa ortalı, sığmazsa yana kayar.
class _GroupChips extends StatelessWidget {
  const _GroupChips({
    required this.groups,
    required this.selectedId,
    required this.accent,
    required this.onSelect,
  });

  final List<GroupModel> groups;
  final String selectedId;
  final Color accent;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: c.maxWidth - 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final g in groups)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _chip(g),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(GroupModel g) {
    final on = g.id == selectedId;
    return Material(
      color: on ? accent : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: on ? accent : Colors.white.withValues(alpha: 0.14),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: on ? null : () => onSelect(g.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            g.name.trim().isEmpty ? 'Grup' : g.name.trim(),
            style: TextStyle(
              color: on ? onColorOf(accent) : Colors.white70,
              fontSize: 12.5,
              fontWeight: on ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// 3'ten fazla grupta bandın hemen altında satır boyu şerit: ortada seçili
/// grup ▾; dokununca gruplar listesi açılır.
class _GroupStrip extends StatelessWidget {
  const _GroupStrip({
    required this.groups,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  final List<GroupModel> groups;
  final GroupModel selected;
  final Color accent;
  final ValueChanged<String> onSelect;

  static String _name(GroupModel g) =>
      g.name.trim().isEmpty ? 'Grup' : g.name.trim();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Grup seç',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color.lerp(accent, Colors.black, 0.55)!,
                Color.lerp(accent, Colors.black, 0.35)!,
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: accent.withValues(alpha: 0.8),
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.place_rounded, size: 16, color: Colors.white70),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  _name(selected),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    letterSpacing: 0.3,
                    color: Colors.white,
                  ),
                ),
              ),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Color(0xFFF5B83D),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final top = box.localToGlobal(Offset(0, box.size.height)).dy + 6;
    final size = MediaQuery.sizeOf(context);
    final w = (size.width * 0.82).clamp(260.0, 380.0);
    final id = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (ctx, _, _) => Stack(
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
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFF2C3446)),
                ),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: w,
                    maxWidth: w,
                    maxHeight: size.height - top - 40,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, g) in groups.indexed)
                          InkWell(
                            onTap: () => Navigator.pop(ctx, g.id),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: g.id == selected.id
                                    ? accent.withValues(alpha: 0.16)
                                    : null,
                                border: i == 0
                                    ? null
                                    : const Border(
                                        top: BorderSide(
                                          color: Color(0xFF2C3446),
                                        ),
                                      ),
                              ),
                              child: Row(
                                children: [
                                  if (g.id == selected.id) ...[
                                    Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Expanded(
                                    child: Text(
                                      _name(g),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: g.id == selected.id
                                            ? Colors.white
                                            : Colors.white.withValues(
                                                alpha: 0.9,
                                              ),
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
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
              ),
            ),
          ),
        ],
      ),
    );
    if (id != null && id != selected.id) onSelect(id);
  }
}

/// Bantta sağda sezon: birden fazla sezon varsa ▾ ile liste açılır.
class _BandSeasonButton extends StatelessWidget {
  const _BandSeasonButton({
    required this.text,
    required this.canPick,
    required this.onTap,
  });

  final String text;
  final bool canPick;
  final VoidCallback onTap;

  static const _style = TextStyle(
    color: Colors.white,
    fontSize: 12.5,
    fontWeight: FontWeight.w800,
    decoration: TextDecoration.none,
  );

  /// "2026 Sezonu" bantta sığmıyor: yıl üstte, "Sezonu" altında küçük ve
  /// ortalı. Yılla başlamayan ad tek satır.
  Widget _label() {
    final m = RegExp(
      r'^(\d{4}(?:\s*[-/]\s*\d{2,4})?)\s+(.+)$',
    ).firstMatch(text.trim());
    if (m == null) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _style,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          m.group(1)!,
          maxLines: 1,
          style: _style.copyWith(fontSize: 14, height: 1.05),
        ),
        Text(
          m.group(2)!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _style.copyWith(
            color: Colors.white70,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            height: 1.05,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: canPick ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: _label()),
              if (canPick)
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sekmelerin 3B ikonları.
const _tabArt = {
  TournamentHubTab.standings: Icon3DKind.podium,
  TournamentHubTab.playoff: Icon3DKind.trophy,
  TournamentHubTab.fixture: Icon3DKind.calendar,
  TournamentHubTab.stats: Icon3DKind.bars,
  TournamentHubTab.news: Icon3DKind.news,
};

/// Sekme bandı: koyu nötr (turnuva renginden bağımsız), uygulama bandına
/// yapışık, kenardan kenara. Seçili sekme turnuva vurgusunda hap (3B ikon +
/// ad); diğerleri yalnız 3B ikon (basılı tutunca adı).
class _HubTabBar extends StatelessWidget {
  const _HubTabBar({
    required this.controller,
    required this.accent,
    required this.tabs,
  });

  final TabController controller;
  final Color accent;
  final List<TournamentHubTab> tabs;

  @override
  Widget build(BuildContext context) {
    final onAccent = accent.computeLuminance() > 0.45
        ? const Color(0xFF0B1220)
        : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xFF0B1220),
        border: Border(bottom: BorderSide(color: Color(0x14FFFFFF))),
      ),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final sel = controller.index;
          return Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                if (i == sel)
                  Semantics(
                    button: true,
                    selected: true,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 44,
                      padding: const EdgeInsets.only(left: 8, right: 14),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon3D(_tabArt[tabs[i]]!, size: 28),
                          const SizedBox(width: 7),
                          Text(
                            (_tabLabels[tabs[i]] ?? '').trUpper,
                            style: TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w900,
                              fontSize: 15.5,
                              letterSpacing: .4,
                              color: onAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: Tooltip(
                      message: _tabLabels[tabs[i]] ?? '',
                      child: Semantics(
                        button: true,
                        label: _tabLabels[tabs[i]],
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => controller.animateTo(i),
                          child: SizedBox(
                            height: 44,
                            child: Center(
                              child: Icon3D(_tabArt[tabs[i]]!, size: 30),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

/// Sekmeler arasında geçince içerik yeniden kurulmasın.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Turnuva ekranının zemini: üstten turnuva renginden koyuya geçiş, sol üstte
/// ikinci rengin hafif parıltısı, sağda eğik soluk turnuva logosu, sol altta
/// küçük soluk uygulama logosu. Tüm sekmelerin arkasında durur.
class _HubBackdrop extends StatelessWidget {
  const _HubBackdrop({
    required this.primary,
    required this.glow,
    required this.logoUrl,
  });

  final Color primary;
  final Color glow;
  final String logoUrl;

  static const _base = Color(0xFF0B1220);

  /// Logoyu gri tonlu ve soluk çizer. Düz beyaz silüet kullanılmaz: logolar
  /// çoğunlukla dolu arma olduğundan silüet içi boş bir lekeye döner.
  static Widget _silhouette(Widget child, double opacity) => Opacity(
    opacity: opacity,
    child: ColorFiltered(
      colorFilter: const ColorFilter.matrix([
        0.3, 0.59, 0.11, 0, 0, //
        0.3, 0.59, 0.11, 0, 0, //
        0.3, 0.59, 0.11, 0, 0, //
        0, 0, 0, 1, 0,
      ]),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Açık/canlı turnuva renkleri (ör. kırmızı) tabloyu boğmasın: koyuyla
    // karıştırılır.
    final top = Color.lerp(primary, _base, 0.25)!;
    final mid = Color.lerp(primary, _base, 0.7)!;
    return LayoutBuilder(
      builder: (context, box) {
        final logoW = math.min(box.maxWidth * 1.0, 420.0);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [top, mid, _base],
                    stops: const [0, 0.38, 0.78],
                  ),
                ),
              ),
            ),
            Positioned(
              left: -120,
              top: -60,
              width: 420,
              height: 420,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      glow.withValues(alpha: 0.16),
                      glow.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            if (logoUrl.trim().isNotEmpty)
              Positioned(
                right: -logoW * 0.3,
                top: box.maxHeight * 0.36,
                width: logoW,
                child: Transform.rotate(
                  angle: -0.21,
                  child: _silhouette(
                    WebSafeImage(url: logoUrl, fit: BoxFit.contain),
                    0.14,
                  ),
                ),
              ),
            Positioned(
              left: 20,
              bottom: 22,
              width: 56,
              child: _silhouette(Image.asset(AppLogo.asset), 0.18),
            ),
          ],
        );
      },
    );
  }
}
