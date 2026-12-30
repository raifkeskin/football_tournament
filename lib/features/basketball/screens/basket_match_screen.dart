import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/widgets/app_name_band.dart';
import '../../../core/services/app_session.dart';
import '../../../core/utils/realtime_signal.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/resilient_stream.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../auth/signup_gate.dart';
import '../../match/models/match.dart';
import '../posters/basket_match_posters.dart';
import '../services/basketball_service.dart';
import 'basket_court_entry_screen.dart';
import 'basket_player_screen.dart';
import '../widgets/basket_lineup_view.dart';
import '../widgets/basket_match_hero.dart';
import '../widgets/basket_team_stats.dart';
import '../../../core/services/view_as.dart';
import '../../../core/services/app_style.dart';

/// Basketbol maç detayı: skor bandı, çeyrek skorları, Akış / Kutu Skor /
/// Kadrolar. Futbolun MatchDetailsScreen'i basketbol turnuvasında bunu açar.
class BasketMatchScreen extends StatefulWidget {
  const BasketMatchScreen({super.key, required this.match});

  final MatchModel match;

  @override
  State<BasketMatchScreen> createState() => _BasketMatchScreenState();
}

/// Maç ekranının ortak verisi (detay ve canlı giriş paylaşır).
class BasketMatchData {
  BasketMatchData({
    required this.match,
    required this.rules,
    required this.home,
    required this.away,
    required this.players,
    required this.events,
    required this.quarter,
    required this.status,
    this.homeStarters = const [],
    this.awayStarters = const [],
    this.homeOnCourt = const [],
    this.awayOnCourt = const [],
    this.clockMs,
    this.clockSince,
    this.clockOffset = Duration.zero,
  });

  final MatchModel match;

  /// Maç saati: son ayarda kalan (null = çeyrek tam süresi), çalışıyorsa
  /// başladığı an (sunucu saati); [clockOffset] = sunucu − cihaz saati.
  int? clockMs;
  DateTime? clockSince;
  Duration clockOffset;

  DateTime get serverNow => DateTime.now().add(clockOffset);
  bool get clockRunning => clockSince != null;

  /// Kalan süre (ms).
  int remainingMs() {
    final base = clockMs ?? rules.periodMs(quarter < 1 ? 1 : quarter);
    final since = clockSince;
    if (since == null) return base;
    final left = base - serverNow.difference(since).inMilliseconds;
    return left < 0 ? 0 : left;
  }

  /// Sunucudan dönen saat değerlerini işler.
  void applyClock((int, DateTime?, DateTime) r) {
    clockMs = r.$1;
    clockSince = r.$2;
    clockOffset = r.$3.difference(DateTime.now());
  }

  final BasketRules rules;
  final BasketTeam? home;
  final BasketTeam? away;
  final List<BasketPlayer> players;
  List<BasketEvent> events;
  int quarter;
  String status;

  /// İlk 5 (diziliş); boşsa girilmemiş.
  List<BasketStarter> homeStarters;
  List<BasketStarter> awayStarters;

  List<BasketStarter> startersOf(String teamId) =>
      teamId == match.homeTeamId ? homeStarters : awayStarters;

  /// Sahadaki 5 (kayıtlı); boşsa ilk 5, o da yoksa forma sırasıyla ilk 5.
  List<String> homeOnCourt;
  List<String> awayOnCourt;

  List<String> onCourtOf(String teamId) {
    final saved = teamId == match.homeTeamId ? homeOnCourt : awayOnCourt;
    final ids = {for (final p in playersOf(teamId)) p.id};
    final valid = [
      for (final id in saved)
        if (ids.contains(id)) id,
    ];
    if (valid.isNotEmpty) return valid;
    final st = [
      for (final s in startersOf(teamId))
        if (ids.contains(s.playerId)) s.playerId,
    ];
    if (st.isNotEmpty) return st;
    return [for (final p in playersOf(teamId).take(5)) p.id];
  }

  int countOf(String playerId, Set<String> types) => events
      .where((e) => e.playerId == playerId && types.contains(e.type))
      .length;

  int teamCountOf(String teamId, Set<String> types) =>
      events.where((e) => e.teamId == teamId && types.contains(e.type)).length;

  int rebounds(String playerId) => countOf(playerId, BasketEventType.rebounds);

  /// (isabet, deneme) — atış türü 1 / 2 / 3; oyuncu ya da takım.
  (int, int) shooting(int kind, {String? playerId, String? teamId}) {
    final (made, miss) = BasketEventType.shots[kind]!;
    int c(String t) =>
        playerId != null ? countOf(playerId, {t}) : teamCountOf(teamId!, {t});
    final m = c(made);
    return (m, m + c(miss));
  }

  static Future<BasketMatchData> load(MatchModel m) async {
    final sb = Supabase.instance.client;
    final res = await Future.wait(<Future<dynamic>>[
      BasketballService.rules(m.seasonId),
      BasketballService.teams([m.homeTeamId, m.awayTeamId]),
      BasketballService.roster(m.seasonId, [m.homeTeamId, m.awayTeamId]),
      BasketballService.events(m.id),
      BasketballService.meta(m.id),
      sb.from('matches').select('status').eq('id', m.id).maybeSingle(),
      BasketballService.serverNow(),
    ]);
    final serverNow = res[6] as DateTime?;
    final teams = res[1] as Map<String, BasketTeam>;
    final meta = res[4] as BasketMeta;
    return BasketMatchData(
      match: m,
      rules: res[0] as BasketRules,
      home: teams[m.homeTeamId],
      away: teams[m.awayTeamId],
      players: res[2] as List<BasketPlayer>,
      events: res[3] as List<BasketEvent>,
      quarter: meta.quarter,
      homeStarters: meta.homeStarters,
      awayStarters: meta.awayStarters,
      homeOnCourt: meta.homeOnCourt,
      awayOnCourt: meta.awayOnCourt,
      clockMs: meta.clockMs,
      clockSince: meta.clockSince,
      clockOffset: serverNow == null
          ? Duration.zero
          : serverNow.difference(DateTime.now()),
      status: ((res[5] as Map?)?['status'] ?? m.status.name).toString(),
    );
  }

  int score(String teamId) => [
    for (final e in events)
      if (e.teamId == teamId) e.points,
  ].fold(0, (a, b) => a + b);

  int quarterScore(String teamId, int q) => [
    for (final e in events)
      if (e.teamId == teamId && e.quarter == q) e.points,
  ].fold(0, (a, b) => a + b);

  /// Görünen çeyrek sayısı: kural + oynanan uzatmalar.
  int get quarterCount {
    var maxQ = quarter;
    for (final e in events) {
      if (e.quarter > maxQ) maxQ = e.quarter;
    }
    return maxQ > rules.quarters ? maxQ : rules.quarters;
  }

  int count(String playerId, String type) =>
      events.where((e) => e.playerId == playerId && e.type == type).length;

  int playerPoints(String playerId) => [
    for (final e in events)
      if (e.playerId == playerId) e.points,
  ].fold(0, (a, b) => a + b);

  /// Takımın bu çeyrekteki faulleri (bonus için).
  int teamFouls(String teamId, int q) => events
      .where((e) => e.teamId == teamId && e.quarter == q && e.type == 'foul')
      .length;

  List<BasketPlayer> playersOf(String teamId) => [
    for (final p in players)
      if (p.teamId == teamId) p,
  ];

  bool get isLive => status == 'live' || status == 'halftime';
  bool get isFinished => status == 'finished';
}

class _BasketMatchScreenState extends State<BasketMatchScreen>
    with TickerProviderStateMixin {
  /// Akış sekmesi yalnız yetkiliye (lig yöneticisi / gözlemci) görünür;
  /// sekme sayısı yetkiye göre kurulur.
  TabController? _tabs;
  bool? _tabsStaff;

  TabController _tabsFor(bool staff) {
    if (_tabs == null || _tabsStaff != staff) {
      final old = _tabs;
      _tabs = TabController(length: staff ? 5 : 4, vsync: this);
      _tabsStaff = staff;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
    return _tabs!;
  }

  BasketMatchData? _data;
  Object? _error;
  Timer? _poll;
  Timer? _debounce;
  final _subs = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    _load();
    // Canlı: basketbol olayı / çeyrek / maç satırı değişince (match:<id>
    // yayını) yeniden okunur; kopmalara karşı canlı maçta 60 sn yoklama.
    final id = widget.match.id;
    for (final (table, column) in const [
      ('basket_match_events', 'match_id'),
      ('basket_match_meta', 'match_id'),
      ('matches', 'id'),
    ]) {
      _subs.add(
        resilientStream<RowChange>(
          () => realtimeRowChanges(
            Supabase.instance.client,
            table: table,
            column: column,
            value: id,
            broadcastTopics: ['match:$id'],
          ),
        ).listen((_) => _soon(), onError: (_) {}),
      );
    }
    _poll = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_data?.isLive == true) _load();
    });
  }

  /// Art arda gelen olaylar tek okumaya iner.
  void _soon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _load);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _debounce?.cancel();
    _poll?.cancel();
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await BasketMatchData.load(widget.match);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted && _data == null) setState(() => _error = e);
    }
  }

  bool _canEnter(BuildContext context) {
    final s = AppSession.of(context).value;
    final uid = Me.id;
    return s.canManageLeague(widget.match.leagueId) ||
        (uid != null && widget.match.observerId == uid);
  }

  /// Sonuç afişinin verisi: skor, çeyrekler (uzatmalar "U"), oyuncular.
  BasketResultInputs _resultInputs(BasketMatchData d) {
    final m = d.match;
    final hasEvents = d.events.isNotEmpty;
    final regular = d.rules.quarters;
    final count = d.quarterCount;
    final ots = count - regular;
    final played = {
      for (final e in d.events)
        if ((e.playerId ?? '').isNotEmpty) e.playerId!,
    };
    return BasketResultInputs(
      homeScore: hasEvents ? d.score(m.homeTeamId) : m.homeScore,
      awayScore: hasEvents ? d.score(m.awayTeamId) : m.awayScore,
      quarters: !hasEvents
          ? const []
          : [
              for (var q = 1; q <= count; q++)
                (
                  q <= regular
                      ? '$qÇ'
                      : ots == 1
                      ? 'U'
                      : 'U${q - regular}',
                  d.quarterScore(m.homeTeamId, q),
                  d.quarterScore(m.awayTeamId, q),
                ),
            ],
      players: [
        for (final p in d.players)
          if (played.contains(p.id))
            (
              id: p.id,
              home: p.teamId == m.homeTeamId,
              name: p.fullName,
              photo: (p.photoUrl ?? '').trim(),
              points: d.playerPoints(p.id),
              rebounds: d.rebounds(p.id),
              assists: d.count(p.id, BasketEventType.assist),
            ),
      ],
      showRebounds: d.rules.trackRebounds,
      showAssists: d.rules.trackAssists,
    );
  }

  bool _showPoster(BuildContext context, BasketMatchData d) {
    if (loggedInPosterAccess(context) == PosterAccess.hidden) return false;
    final st = d.match.status;
    return AppSession.of(context).value.isAdmin ||
        (st != MatchStatus.postponed && st != MatchStatus.cancelled);
  }

  Future<void> _openEntry() async {
    final d = _data;
    if (d == null) return;
    await BasketCourtEntryScreen.open(context, d);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final canEnter = _canEnter(context);
    final tabs = _tabsFor(canEnter);
    return AdminPageScaffold(
      title: 'Maç Detayı',
      // Bantta uygulama adı yerine maçın turnuvası (tasarım B).
      bandCenter: _TournamentBandTitle(match: widget.match),
      actions: [
        // Maç önü / sonuç afişi: girişli herkes; misafir kayıt penceresi.
        // Ertelenen / iptal yalnız admin.
        if (d != null && _showPoster(context, d))
          AdminBarAction(
            icon: Icons.ios_share_rounded,
            tooltip: d.isFinished
                ? 'Maç sonucunu paylaş'
                : 'Maç afişini paylaş',
            onPressed: () =>
                loggedInPosterAccess(context) == PosterAccess.signup
                ? signupGate(context, kind: GateKind.poster)
                : d.isFinished
                ? shareBasketResultPoster(
                    context,
                    match: d.match,
                    inputs: _resultInputs(d),
                  )
                : shareBasketMatchPoster(context, d.match),
          ),
      ],
      bottomBar: canEnter && d != null
          ? FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _openEntry,
              icon: const Icon(Icons.sports_basketball_rounded),
              label: Text(
                d.isFinished ? 'İSTATİSTİĞİ DÜZENLE' : 'CANLI GİRİŞ',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            )
          : null,
      body: d == null
          ? Center(
              child: _error != null
                  ? const Text(
                      'Maç yüklenemedi.',
                      style: TextStyle(color: Colors.white54),
                    )
                  : const CircularProgressIndicator(),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: NestedScrollView(
                // Futbol maç detayıyla aynı dil: takım renkli başlık, tam
                // genişlikte ikonlu sekme şeridi.
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(child: BasketMatchHero(data: d)),
                  SliverToBoxAdapter(
                    child: _TabStrip(controller: tabs, staff: canEnter),
                  ),
                ],
                body: TabBarView(
                  controller: tabs,
                  children: [
                    // Detay: çeyrek skorları (takımlar sütun, çeyrekler satır).
                    ListView(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                      children: [_QuarterTable(data: d)],
                    ),
                    // İstatistik: takım karşılaştırması.
                    BasketTeamStats(data: d),
                    // Akış: maçı yöneten yetkililere (futboldaki gibi).
                    if (canEnter) _Feed(data: d),
                    _BoxScore(data: d),
                    BasketLineupView(
                      data: d,
                      canEdit: canEnter,
                      onChanged: () => setState(() {}),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Takım arması; yoksa takım renginde baş harf.
class TeamCrest extends StatelessWidget {
  const TeamCrest({super.key, required this.team, this.size = 40});

  final BasketTeam? team;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = team;
    if (t != null && t.logoUrl.isNotEmpty) {
      return WebSafeImage(
        url: t.logoUrl,
        width: size,
        height: size,
        fit: BoxFit.contain,
      );
    }
    final c = _hex(t?.color) ?? AppStyle.c(0xFF334155);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white24, width: 2),
      ),
      child: Text(
        (t?.name ?? '?').isEmpty ? '?' : t!.name.substring(0, 1),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: size * 0.42,
        ),
      ),
    );
  }

  static Color? _hex(String? s) {
    final v = (s ?? '').trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v)) return null;
    return Color(int.parse('FF${v.substring(1)}', radix: 16));
  }
}

/// Çeyrek skorları (tasarım C): üstte iki takım arma + tam adla yan yana,
/// altta çeyrekler satır satır; ortada çeyrek adı ve ev sahibinin payını
/// gösteren ince çubuk, çeyreği kazananın sayısı turuncu; en altta toplam.
class _QuarterTable extends StatelessWidget {
  const _QuarterTable({required this.data});

  final BasketMatchData data;

  static const _win = Color(0xFFFFB347);
  static const _line = Color(0x14FFFFFF);
  static const _num = [FontFeature.tabularFigures()];

  @override
  Widget build(BuildContext context) {
    final d = data;
    final n = d.quarterCount;
    final h = d.match.homeTeamId;
    final a = d.match.awayTeamId;
    final hc = TeamCrest._hex(d.home?.color) ?? const Color(0xFF3B6FE0);
    final ac = TeamCrest._hex(d.away?.color) ?? const Color(0xFF94A3B8);

    Widget head(BasketTeam? t, Color c) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [c.withValues(alpha: 0.28), Colors.transparent],
          ),
        ),
        child: Column(
          children: [
            TeamCrest(team: t, size: 44),
            const SizedBox(height: 6),
            Text(
              t?.name ?? '',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );

    Widget value(int? v, bool win, {bool total = false}) => Expanded(
      child: Text(
        v == null ? '–' : '$v',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: win ? _win : (total ? Colors.white : const Color(0xFFCBD5E1)),
          fontWeight: total || win ? FontWeight.w800 : FontWeight.w700,
          fontSize: total ? 26 : 17,
          fontFeatures: _num,
        ),
      ),
    );

    Widget row(String label, int? hv, int? av, {bool total = false}) {
      final sum = (hv ?? 0) + (av ?? 0);
      return Container(
        color: total ? const Color(0xFF172033) : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            value(hv, hv != null && av != null && hv > av, total: total),
            SizedBox(
              width: 92,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: total ? Colors.white : const Color(0xFF8E98AD),
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                      letterSpacing: 0.3,
                    ),
                  ),
                  if (!total && hv != null && av != null && sum > 0) ...[
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: AppStyle.r(2),
                      child: SizedBox(
                        height: 4,
                        child: Row(
                          children: [
                            if (hv > 0)
                              Expanded(
                                flex: hv,
                                child: ColoredBox(color: hc),
                              ),
                            if (av > 0)
                              Expanded(
                                flex: av,
                                child: ColoredBox(
                                  color: ac.withValues(alpha: 0.55),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            value(av, hv != null && av != null && av > hv, total: total),
          ],
        ),
      );
    }

    final rows = <Widget>[];
    for (var q = 1; q <= n; q++) {
      final played = q <= d.quarter || d.isFinished;
      final label = q <= d.rules.quarters
          ? '$q. Çeyrek'
          : 'Uzatma ${q - d.rules.quarters}';
      if (rows.isNotEmpty) {
        rows.add(const Divider(height: 1, thickness: 1, color: _line));
      }
      rows.add(
        row(
          label,
          played ? d.quarterScore(h, q) : null,
          played ? d.quarterScore(a, q) : null,
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B),
        borderRadius: AppStyle.r(16),
      ),
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [head(d.home, hc), head(d.away, ac)],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: _line),
          ...rows,
          row('TOPLAM', d.score(h), d.score(a), total: true),
        ],
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({required this.controller, required this.staff});

  final TabController controller;
  final bool staff;

  @override
  Widget build(BuildContext context) {
    // İnce sekme: ikon ve yazı yan yana.
    Widget tab(IconData icon, String label) => Tab(
      height: 40,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 5),
          Flexible(child: Text(label, maxLines: 1)),
        ],
      ),
    );
    return Container(
      height: 40,
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF111A2E),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: TabBar(
        controller: controller,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorColor: kAdminAccent,
        indicatorWeight: 3,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white60,
        overlayColor: WidgetStateProperty.all(Colors.transparent),
        labelPadding: EdgeInsets.zero,
        labelStyle: const TextStyle(
          fontFamily: 'Batangas',
          fontWeight: FontWeight.w800,
          fontSize: 11.5,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Batangas',
          fontWeight: FontWeight.w600,
          fontSize: 11.5,
        ),
        tabs: [
          tab(Icons.scoreboard_outlined, 'Detay'),
          tab(Icons.bar_chart_rounded, 'İstatistik'),
          if (staff) tab(Icons.schedule_rounded, 'Akış'),
          tab(Icons.groups_rounded, 'Kadro'),
          tab(Icons.sports_basketball_rounded, 'Diziliş'),
        ],
      ),
    );
  }
}

/// Olay akışı: en yeni üstte, çeyrek başlıklarıyla; sayıda o anki skor.
class _Feed extends StatelessWidget {
  const _Feed({required this.data});

  final BasketMatchData data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d.events.isEmpty) {
      return const _Empty('Henüz olay yok.');
    }
    final byId = {for (final p in d.players) p.id: p};
    // Çeyreğe göre, çeyrek içinde giriş sırasına göre (sonradan eklenen
    // önceki çeyrek olayı kendi çeyreğine düşer; liste karışmaz).
    final sorted = [...d.events]
      ..sort((x, y) {
        final c = x.quarter.compareTo(y.quarter);
        return c != 0 ? c : x.createdAt.compareTo(y.createdAt);
      });
    // Akan skor (eski → yeni).
    var h = 0;
    var a = 0;
    final running = <String, String>{};
    for (final e in sorted) {
      if (e.points > 0) {
        if (e.teamId == d.match.homeTeamId) h += e.points;
        if (e.teamId == d.match.awayTeamId) a += e.points;
        running[e.id] = '$h–$a';
      }
    }
    final list = sorted.reversed.toList();
    final items = <Widget>[];
    int? lastQ;
    for (final e in list) {
      if (e.quarter != lastQ) {
        lastQ = e.quarter;
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(
              d.rules.quarterLabel(e.quarter).replaceAll('Ç', 'ÇEYREK'),
              style: TextStyle(
                color: kAdminAccent,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.8,
              ),
            ),
          ),
        );
      }
      final home = e.teamId == d.match.homeTeamId;
      final p = byId[e.playerId];
      final text = [
        BasketEventType.label(e.type),
        if (p != null) '${p.jersey ?? ''} ${p.fullName}'.trim(),
      ].join(' · ');
      items.add(
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppStyle.c(0xFF1E293B),
            borderRadius: AppStyle.r(12),
            border: Border(
              left: home
                  ? BorderSide(color: kAdminAccent, width: 3)
                  : BorderSide.none,
              right: home
                  ? BorderSide.none
                  : const BorderSide(color: Color(0xFF94A3B8), width: 3),
            ),
          ),
          child: Row(
            children: [
              _EventBadge(type: e.type),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              if (running[e.id] != null)
                Text(
                  running[e.id]!,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: items,
    );
  }
}

class _EventBadge extends StatelessWidget {
  const _EventBadge({required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (type) {
      'pt1' => ('+1', const Color(0xFF22C55E)),
      'pt2' => ('+2', const Color(0xFF22C55E)),
      'pt3' => ('+3', const Color(0xFFF59E0B)),
      'miss1' || 'miss2' || 'miss3' => ('✗', const Color(0xFF94A3B8)),
      'rebound' || 'oreb' || 'dreb' => ('R', const Color(0xFF38BDF8)),
      'turnover' => ('TK', const Color(0xFFFB923C)),
      'steal' => ('TÇ', const Color(0xFF2DD4BF)),
      'block' => ('B', const Color(0xFFE879F9)),
      'assist' => ('A', const Color(0xFFA78BFA)),
      'foul' => ('F', const Color(0xFFF87171)),
      _ => ('M', const Color(0xFF94A3B8)),
    };
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        shape: BoxShape.circle,
        border: Border.all(color: color),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w900,
          fontSize: 12,
        ),
      ),
    );
  }
}

/// Kutu skor: takım başı oyuncu tablosu (SAY / RİB / AST / FAUL).
/// Kadro sekmesi: iki takım ayrı ayrı (üstte takım seçimi), seçilenin
/// oyuncu istatistikleri (kutu skor).
class _BoxScore extends StatefulWidget {
  const _BoxScore({required this.data});

  final BasketMatchData data;

  @override
  State<_BoxScore> createState() => _BoxScoreState();
}

class _BoxScoreState extends State<_BoxScore> {
  bool _home = true;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return BoxScoreTable(
      data: d,
      teamId: _home ? d.match.homeTeamId : d.match.awayTeamId,
      top: BasketTeamSwitch(
        home: d.home,
        away: d.away,
        homeSelected: _home,
        onChanged: (h) => setState(() => _home = h),
      ),
    );
  }
}

/// Takım seçici (futboldaki gibi ince): seçili taraf takım renginde dolar,
/// diğeri o rengin soluk hali; arma + takım adı.
class BasketTeamSwitch extends StatelessWidget {
  const BasketTeamSwitch({
    super.key,
    required this.home,
    required this.away,
    required this.homeSelected,
    required this.onChanged,
  });

  final BasketTeam? home;
  final BasketTeam? away;
  final bool homeSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final r = AppStyle.r(9);
    Widget side(bool isHome) {
      final team = isHome ? home : away;
      final on = homeSelected == isHome;
      final color = TeamCrest._hex(team?.color) ?? kAdminAccent;
      // Çok açık takım renginde yazı koyu.
      final fg = on && color.computeLuminance() > 0.6
          ? AppStyle.c(0xFF0F172A)
          : Colors.white;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(isHome),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              // Seçili taraf takım rengiyle dolar; diğeri o rengin soluğu.
              color: on ? color : color.withValues(alpha: 0.16),
              borderRadius: r,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TeamCrest(team: team, size: 20),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    team?.name ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: on ? fg : Colors.white70,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0B1220),
        borderRadius: AppStyle.r(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(children: [side(true), const SizedBox(width: 4), side(false)]),
    );
  }
}

/// Kutu skor (B): satırda foto, ad, Sayı · Ribaund · Asist · Faul (sezonda
/// tutulanlar); oyuncuya dokununca şut ve diğer istatistikler tam adlarıyla
/// açılır. Kaçan atış tutulmuyorsa yalnız isabet sayısı (yüzde yok). Takım
/// seçici ve sütun başlıkları kaydırınca üstte sabit; başlıktaki ⌄ tümünü
/// açar/kapatır.
class BoxScoreTable extends StatefulWidget {
  const BoxScoreTable({
    super.key,
    required this.data,
    required this.teamId,
    this.top,
  });

  final BasketMatchData data;
  final String teamId;

  /// Başlığın üstünde sabit duran alan (takım seçici).
  final Widget? top;

  @override
  State<BoxScoreTable> createState() => _BoxScoreTableState();
}

class _BoxScoreTableState extends State<BoxScoreTable> {
  final Set<String> _open = {};

  static const _muted = Color(0xFF8E98AD);
  static const _dim = Color(0xFF5D6780);
  static const _pts = Color(0xFFFFB347);
  static const _line = Color(0x14FFFFFF);

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final r = d.rules;
    final teamId = widget.teamId;
    final players = d.playersOf(teamId);
    final team = teamId == d.match.homeTeamId ? d.home : d.away;
    final teamColor = TeamCrest._hex(team?.color) ?? AppStyle.c(0xFF334155);
    int teamSum(int Function(String) f) =>
        players.fold(0, (s, p) => s + f(p.id));
    int count(String? pid, Set<String> t) =>
        pid == null ? teamSum((id) => d.countOf(id, t)) : d.countOf(pid, t);
    int reb(String? pid) => pid == null ? teamSum(d.rebounds) : d.rebounds(pid);
    int pts(String? pid) => pid == null ? d.score(teamId) : d.playerPoints(pid);

    // Satır sütunları: (başlık, değer).
    final cols = <(String, int Function(String?))>[
      ('Sayı', pts),
      if (r.trackRebounds) ('Ribaund', reb),
      if (r.trackAssists)
        ('Asist', (pid) => count(pid, {BasketEventType.assist})),
      ('Faul', (pid) => count(pid, {BasketEventType.foul})),
    ];
    final w = (MediaQuery.sizeOf(context).width * 0.11).clamp(38.0, 50.0);
    const num = [FontFeature.tabularFigures()];
    final allOpen =
        players.isNotEmpty && players.every((p) => _open.contains(p.id));
    void toggleAll() => setState(() {
      if (allOpen) {
        _open.clear();
      } else {
        _open.addAll(players.map((p) => p.id));
      }
    });

    Widget head() => SizedBox(
      height: 30,
      child: Row(
        children: [
          const SizedBox(width: 40),
          const Expanded(
            child: Text(
              'Oyuncu',
              style: TextStyle(
                color: _muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final (i, c) in cols.indexed)
            SizedBox(
              width: w,
              child: Text(
                c.$1,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: TextStyle(
                  color: i == 0 ? _pts : _muted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          // Tümünü aç / kapat.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: players.isEmpty ? null : toggleAll,
            child: SizedBox(
              width: 18,
              height: 30,
              child: AnimatedRotation(
                turns: allOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: const Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    Widget valueCells(String? pid, {bool total = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, c) in cols.indexed)
          SizedBox(
            width: w,
            child: Builder(
              builder: (_) {
                final v = c.$2(pid);
                final foulOut =
                    c.$1 == 'Faul' && pid != null && v >= r.playerFoulLimit;
                return Text(
                  '$v',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: foulOut
                        ? const Color(0xFFF87171)
                        : i == 0
                        ? _pts
                        : v == 0 && !total
                        ? _dim
                        : Colors.white,
                    fontSize: i == 0 ? 18 : 16,
                    fontWeight: i == 0 || total
                        ? FontWeight.w900
                        : FontWeight.w700,
                    fontFeatures: num,
                  ),
                );
              },
            ),
          ),
      ],
    );

    Widget avatar(BasketPlayer p) {
      final url = (p.photoUrl ?? '').trim();
      final initials = [
        p.name,
        p.surname,
      ].where((x) => x.isNotEmpty).map((x) => x.characters.first).join();
      // Fotoğrafa dokununca basketbolcu kartı (satıra dokununca ayrıntı açılır).
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => BasketPlayerScreen.open(context, p),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Container(
            width: 30,
            height: 30,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: teamColor,
              border: Border.all(color: Colors.white24, width: 1.5),
            ),
            alignment: Alignment.center,
            child: url.isNotEmpty
                ? WebSafeImage(
                    url: url,
                    width: 30,
                    height: 30,
                    fit: BoxFit.cover,
                  )
                : Text(
                    initials.trUpper,
                    style: TextStyle(
                      color: teamColor.computeLuminance() > 0.6
                          ? AppStyle.c(0xFF0F172A)
                          : Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
        ),
      );
    }

    // Açılan alan: şutlar + diğer istatistikler (tam adlar).
    Widget details(BasketPlayer p) {
      final rows = <Widget>[];
      for (final (label, k) in const [
        ('2 Sayılık', 2),
        ('3 Sayılık', 3),
        ('Serbest Atış', 1),
      ]) {
        final (m, a) = d.shooting(k, playerId: p.id);
        if (r.trackMisses) {
          final pct = a == 0 ? null : (m * 100 / a).round();
          final off = a == 0;
          rows.add(
            SizedBox(
              height: 24,
              child: Row(
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: off ? _dim : _muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: AppStyle.r(4),
                      child: LinearProgressIndicator(
                        value: a == 0 ? 0 : m / a,
                        minHeight: 7,
                        backgroundColor: const Color(0xFF33405A),
                        color: const Color(0xFF3FBF8A),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '$m/$a',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: off ? _dim : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        fontFeatures: num,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      pct == null ? '–' : '%$pct',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: off ? _dim : _pts,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        fontFeatures: num,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else {
          rows.add(_kv(label, '$m isabet', m == 0));
        }
      }
      final extra = <(String, int)>[
        if (r.reboundSplit) ...[
          ('Hücum Ribaundu', d.countOf(p.id, {BasketEventType.oreb})),
          (
            'Savunma Ribaundu',
            d.countOf(p.id, {BasketEventType.dreb, BasketEventType.rebound}),
          ),
        ],
        if (r.trackSteals)
          ('Top Çalma', d.countOf(p.id, {BasketEventType.steal})),
        if (r.trackBlocks) ('Blok', d.countOf(p.id, {BasketEventType.block})),
        if (r.trackTurnovers)
          ('Top Kaybı', d.countOf(p.id, {BasketEventType.turnover})),
      ];
      return Container(
        color: const Color(0xFF182033),
        padding: const EdgeInsets.fromLTRB(52, 2, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...rows,
            if (extra.isNotEmpty) ...[
              const Divider(height: 12, color: _line),
              for (var i = 0; i < extra.length; i += 2)
                Row(
                  children: [
                    Expanded(
                      child: _kv(
                        extra[i].$1,
                        '${extra[i].$2}',
                        extra[i].$2 == 0,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: i + 1 < extra.length
                          ? _kv(
                              extra[i + 1].$1,
                              '${extra[i + 1].$2}',
                              extra[i + 1].$2 == 0,
                            )
                          : const SizedBox(),
                    ),
                  ],
                ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => BasketPlayerScreen.open(context, p),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: kAdminAccent,
                ),
                child: const Text('Oyuncu Kartı ›'),
              ),
            ),
          ],
        ),
      );
    }

    final bg = AppStyle.c(0xFF111A2E);
    final topH = widget.top == null ? 0.0 : 56.0;
    return CustomScrollView(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedHeader(
            height: topH + 32,
            child: Container(
              color: bg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.top != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: SizedBox(height: 40, child: widget.top),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: SizedBox(height: 31, child: head()),
                  ),
                  const Divider(height: 1, color: _line),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 24),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in players) ...[
                  InkWell(
                    onTap: () => setState(
                      () => _open.contains(p.id)
                          ? _open.remove(p.id)
                          : _open.add(p.id),
                    ),
                    child: Container(
                      height: 52,
                      color: _open.contains(p.id)
                          ? const Color(0xFF182033)
                          : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          avatar(p),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Flexible(
                                  child: Text(
                                    // Kısaltma yok: ad soyad açık.
                                    '${p.name} ${p.surname}'.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (p.jersey != null) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '#${p.jersey}',
                                    style: const TextStyle(
                                      color: _dim,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          valueCells(p.id),
                          SizedBox(
                            width: 18,
                            child: AnimatedRotation(
                              turns: _open.contains(p.id) ? 0.5 : 0,
                              duration: const Duration(milliseconds: 150),
                              child: const Icon(
                                Icons.expand_more_rounded,
                                size: 18,
                                color: _muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_open.contains(p.id)) details(p),
                  const Divider(height: 1, color: _line),
                ],
                Container(
                  height: 48,
                  color: const Color(0xFF232D43),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      const SizedBox(width: 40),
                      const Expanded(
                        child: Text(
                          'TOPLAM',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      valueCells(null, total: true),
                      const SizedBox(width: 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _kv(String k, String v, bool zero) => SizedBox(
    height: 24,
    child: Row(
      children: [
        Expanded(
          child: Text(
            k,
            style: TextStyle(
              color: zero ? _dim : _muted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          v,
          style: TextStyle(
            color: zero ? _dim : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 13,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Oyuncu satırı: forma no, ad, pozisyon, boy.
class BasketPlayerTile extends StatelessWidget {
  const BasketPlayerTile({super.key, required this.player, this.trailing});

  final BasketPlayer player;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = player;
    return Card(
      color: AppStyle.c(0xFF1E293B),
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
      child: ListTile(
        dense: true,
        onTap: () => BasketPlayerScreen.open(context, p),
        leading: CircleAvatar(
          backgroundColor: kAdminAccent.withValues(alpha: 0.25),
          child: Text(
            '${p.jersey ?? ''}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        title: Text(
          p.fullName,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          [
            if ((p.position ?? '').isNotEmpty)
              BasketPos.names[p.position] != null
                  ? '${p.position} · ${BasketPos.names[p.position]}'
                  : p.position!,
            if (p.height != null) '${p.height} cm',
          ].join(' · '),
          style: const TextStyle(color: Colors.white54),
        ),
        trailing: trailing,
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Center(
      child: Text(text, style: const TextStyle(color: Colors.white54)),
    ),
  );
}

/// MM:SS; son dakikada saniyenin onda biri de (59.4). Saat çalışırken
/// kendini yeniler.
String basketClockText(int ms) {
  if (ms < 60000) {
    final t = (ms / 100).floor();
    return '${t ~/ 10}.${t % 10}';
  }
  final s = (ms / 1000).ceil();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:'
      '${(s % 60).toString().padLeft(2, '0')}';
}

class BasketClockText extends StatefulWidget {
  const BasketClockText({super.key, required this.data, required this.style});

  final BasketMatchData data;
  final TextStyle style;

  @override
  State<BasketClockText> createState() => _BasketClockTextState();
}

class _BasketClockTextState extends State<BasketClockText> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted && widget.data.clockRunning) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    basketClockText(widget.data.remainingMs()),
    style: widget.style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// Kaydırınca üstte sabit kalan sabit yükseklikli başlık.
class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox.expand(child: child);

  @override
  bool shouldRebuild(covariant _PinnedHeader old) => true;
}

/// Maç detayı bandı (tasarım B): geri okunun yanında turnuva logosu, adı;
/// altında sezon · kategori · hafta. Logo yoksa top simgesi.
class _TournamentBandTitle extends StatefulWidget {
  const _TournamentBandTitle({required this.match});

  final MatchModel match;

  @override
  State<_TournamentBandTitle> createState() => _TournamentBandTitleState();
}

class _TournamentBandTitleState extends State<_TournamentBandTitle> {
  static final _cache = <String, (String, String, String)>{};

  (String, String, String)? _info;

  @override
  void initState() {
    super.initState();
    final key = '${widget.match.leagueId}|${widget.match.seasonId}';
    _info = _cache[key];
    if (_info == null) _load(key);
  }

  Future<void> _load(String key) async {
    try {
      final sb = Supabase.instance.client;
      final l = await sb
          .from('leagues')
          .select('name, logo_url')
          .eq('id', widget.match.leagueId)
          .maybeSingle();
      final s = await sb
          .from('seasons')
          .select('name, subtitle')
          .eq('id', widget.match.seasonId)
          .maybeSingle();
      final name = '${l?['name'] ?? ''}'.trim();
      final logo = '${l?['logo_url'] ?? ''}'.trim();
      final sName = '${s?['name'] ?? ''}'.trim();
      final sSub = '${s?['subtitle'] ?? ''}'.trim();
      final season = [
        // "2026 Sezonu U19" + alt başlık "U19" → tekrar yazılmaz.
        if (sName.isNotEmpty)
          sSub.isNotEmpty && sName.endsWith(sSub)
              ? sName.substring(0, sName.length - sSub.length).trim()
              : sName,
        if (sSub.isNotEmpty) sSub,
      ].join(' · ');
      final info = (name, logo, season);
      _cache[key] = info;
      if (mounted) setState(() => _info = info);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width - 112;
    final info = _info;
    final week = widget.match.week;
    final sub = [
      if (info != null && info.$3.isNotEmpty) info.$3,
      if (week != null && week > 0) '$week. Hafta',
    ].join(' · ');
    return SizedBox(
      width: w,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.2),
            ),
            child: info != null && info.$2.isNotEmpty
                ? WebSafeImage(url: info.$2, fit: BoxFit.contain)
                : Icon(
                    Icons.sports_basketball_rounded,
                    color: bandFgMuted(context),
                    size: 22,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (info?.$1 ?? '').trUpper,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: bandFg(context),
                    fontFamily: 'Batangas',
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    height: 1.1,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: bandFgMuted(context),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
