import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/utils/realtime_signal.dart';
import '../../../core/utils/resilient_stream.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../match/models/match.dart';
import '../services/basketball_service.dart';
import 'basket_court_entry_screen.dart';
import 'basket_player_screen.dart';
import '../widgets/basket_lineup_view.dart';
import '../widgets/basket_team_stats.dart';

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
  });

  final MatchModel match;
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
    ]);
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
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);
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
    _tabs.dispose();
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
    final uid = Supabase.instance.client.auth.currentUser?.id;
    return s.canManageLeague(widget.match.leagueId) ||
        (uid != null && widget.match.observerId == uid);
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
    return AdminPageScaffold(
      title: 'Maç Detayı',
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
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(child: BasketScoreHeader(data: d)),
                  SliverToBoxAdapter(child: _QuarterTable(data: d)),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: _TabStrip(controller: _tabs),
                    ),
                  ),
                ],
                body: TabBarView(
                  controller: _tabs,
                  children: [
                    _Feed(data: d),
                    BasketTeamStats(data: d),
                    _BoxScore(data: d),
                    BasketLineupView(
                      data: d,
                      canEdit: canEnter,
                      onChanged: () => setState(() {}),
                    ),
                    _Rosters(data: d),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Skor bandı (detay ve canlı giriş).
class BasketScoreHeader extends StatelessWidget {
  const BasketScoreHeader({
    super.key,
    required this.data,
    this.compact = false,
  });

  final BasketMatchData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final m = d.match;
    final hs = d.score(m.homeTeamId);
    final as = d.score(m.awayTeamId);
    final started = d.isLive || d.isFinished || d.events.isNotEmpty;
    final String status;
    if (d.isFinished) {
      status = 'MAÇ SONU';
    } else if (d.isLive) {
      status = 'CANLI · ${d.rules.quarterLabel(d.quarter < 1 ? 1 : d.quarter)}';
    } else {
      status = [
        if ((m.matchDate ?? '').isNotEmpty) _trDate(m.matchDate!),
        if ((m.matchTime ?? '').isNotEmpty) m.matchTime!,
      ].join(' · ');
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: EdgeInsets.symmetric(vertical: compact ? 10 : 16, horizontal: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            kAdminAccent.withValues(alpha: 0.28),
            const Color(0xFF1E293B),
            kAdminAccent.withValues(alpha: 0.28),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _TeamSide(team: d.home, compact: compact),
              ),
              Column(
                children: [
                  Text(
                    started ? '$hs  –  $as' : 'VS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 28 : 36,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: d.isLive
                          ? const Color(0xFFDC2626)
                          : Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      status,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: _TeamSide(team: d.away, compact: compact),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _trDate(String ymd) {
    final p = ymd.split('-');
    if (p.length != 3) return ymd;
    return '${p[2]}.${p[1]}.${p[0]}';
  }
}

class _TeamSide extends StatelessWidget {
  const _TeamSide({required this.team, required this.compact});

  final BasketTeam? team;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = team;
    final size = compact ? 34.0 : 52.0;
    return Column(
      children: [
        TeamCrest(team: t, size: size),
        const SizedBox(height: 6),
        Text(
          t?.name ?? '—',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: compact ? 12 : 13.5,
          ),
        ),
      ],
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
    final c = _hex(t?.color) ?? const Color(0xFF334155);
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

class _QuarterTable extends StatelessWidget {
  const _QuarterTable({required this.data});

  final BasketMatchData data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final n = d.quarterCount;
    const head = TextStyle(
      color: Colors.white54,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    );
    const cell = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget row(BasketTeam? t, String teamId, {bool header = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(
                header ? '' : (t?.shortName ?? t?.name ?? ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: cell.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            for (var q = 1; q <= n; q++)
              SizedBox(
                width: 34,
                child: Text(
                  header
                      ? d.rules.quarterLabel(q).replaceAll('. Ç', '')
                      : (q <= d.quarter || d.isFinished
                            ? '${d.quarterScore(teamId, q)}'
                            : '–'),
                  textAlign: TextAlign.center,
                  style: header ? head : cell,
                ),
              ),
            SizedBox(
              width: 40,
              child: Text(
                header ? 'T' : '${d.score(teamId)}',
                textAlign: TextAlign.center,
                style: header
                    ? head
                    : cell.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          row(null, '', header: true),
          row(d.home, d.match.homeTeamId),
          const Divider(height: 1, color: Colors.white10),
          row(d.away, d.match.awayTeamId),
        ],
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({required this.controller});

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: TabBar(
        controller: controller,
        // Beş sekme: dar ekranda kayar.
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorPadding: const EdgeInsets.all(4),
        indicator: BoxDecoration(
          color: kAdminAccent.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kAdminAccent.withValues(alpha: 0.6)),
        ),
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white60,
        labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        tabs: const [
          Tab(text: 'Akış', height: 40),
          Tab(text: 'İstatistik', height: 40),
          Tab(text: 'Kutu Skor', height: 40),
          Tab(text: 'Diziliş', height: 40),
          Tab(text: 'Kadrolar', height: 40),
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
    // Akan skor (eski → yeni).
    var h = 0;
    var a = 0;
    final running = <String, String>{};
    for (final e in d.events) {
      if (e.points > 0) {
        if (e.teamId == d.match.homeTeamId) h += e.points;
        if (e.teamId == d.match.awayTeamId) a += e.points;
        running[e.id] = '$h–$a';
      }
    }
    final list = d.events.reversed.toList();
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
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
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
class _BoxScore extends StatelessWidget {
  const _BoxScore({required this.data});

  final BasketMatchData data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        for (final (team, id) in [
          (d.home, d.match.homeTeamId),
          (d.away, d.match.awayTeamId),
        ]) ...[
          const SizedBox(height: 10),
          BoxScoreTable(data: d, team: team, teamId: id),
        ],
      ],
    );
  }
}

class BoxScoreTable extends StatelessWidget {
  const BoxScoreTable({
    super.key,
    required this.data,
    required this.team,
    required this.teamId,
  });

  final BasketMatchData data;
  final BasketTeam? team;
  final String teamId;

  static const _nameW = 128.0;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final players = d.playersOf(teamId);
    const head = TextStyle(
      color: Colors.white54,
      fontSize: 11,
      fontWeight: FontWeight.w800,
    );
    const num = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    // (başlık, genişlik, oyuncu değeri)
    String shot(int k, String? pid) {
      final (m, a) = pid == null
          ? d.shooting(k, teamId: teamId)
          : d.shooting(k, playerId: pid);
      return '$m/$a';
    }

    int teamSum(int Function(String) f) =>
        players.fold(0, (s, p) => s + f(p.id));
    final cols = <(String, double, String Function(String?))>[
      (
        'SAY',
        40,
        (pid) => pid == null ? '${d.score(teamId)}' : '${d.playerPoints(pid)}',
      ),
      ('2S', 46, (pid) => shot(2, pid)),
      ('3S', 46, (pid) => shot(3, pid)),
      ('SA', 46, (pid) => shot(1, pid)),
      (
        'RİB',
        38,
        (pid) => pid == null ? '${teamSum(d.rebounds)}' : '${d.rebounds(pid)}',
      ),
      for (final (h, t) in const [
        ('AST', BasketEventType.assist),
        ('TK', BasketEventType.turnover),
        ('TÇ', BasketEventType.steal),
        ('BLK', BasketEventType.block),
        ('F', BasketEventType.foul),
      ])
        (
          h,
          38,
          (pid) => pid == null
              ? '${teamSum((id) => d.countOf(id, {t}))}'
              : '${d.countOf(pid, {t})}',
        ),
    ];
    final tableW = cols.fold(0.0, (s, c) => s + c.$2);

    Widget cell(String v, double w, {TextStyle style = num}) => SizedBox(
      width: w,
      child: Text(v, textAlign: TextAlign.center, style: style),
    );

    Widget statsRow(String? pid, {bool header = false, bool total = false}) =>
        Row(
          children: [
            for (final c in cols)
              cell(
                header ? c.$1 : c.$3(pid),
                c.$2,
                style: header
                    ? head
                    : c.$1 == 'SAY' || total
                    ? num.copyWith(fontWeight: FontWeight.w900)
                    : c.$1 == 'F' &&
                          pid != null &&
                          d.countOf(pid, {BasketEventType.foul}) >=
                              d.rules.playerFoulLimit
                    ? num.copyWith(color: const Color(0xFFF87171))
                    : num,
              ),
          ],
        );

    const rowH = 34.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TeamCrest(team: team, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  team?.name ?? '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Sabit ad sütunu.
              SizedBox(
                width: _nameW,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: rowH),
                    for (final p in players)
                      SizedBox(
                        height: rowH,
                        child: InkWell(
                          onTap: () => BasketPlayerScreen.open(context, p),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 24,
                                child: Text(
                                  '${p.jersey ?? ''}',
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  p.shortName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(
                      height: rowH,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'TOPLAM',
                          style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Kayan istatistik sütunları.
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableW,
                    child: Column(
                      children: [
                        SizedBox(
                          height: rowH,
                          child: statsRow(null, header: true),
                        ),
                        for (final p in players)
                          SizedBox(height: rowH, child: statsRow(p.id)),
                        Container(
                          height: rowH,
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: Colors.white10),
                            ),
                          ),
                          child: statsRow(null, total: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'SAY sayı · 2S/3S/SA isabet/deneme · RİB ribaund · AST asist · '
            'TK top kaybı · TÇ top çalma · BLK blok · F faul',
            style: TextStyle(color: Colors.white38, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _Rosters extends StatelessWidget {
  const _Rosters({required this.data});

  final BasketMatchData data;

  @override
  Widget build(BuildContext context) {
    final d = data;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        for (final (team, id) in [
          (d.home, d.match.homeTeamId),
          (d.away, d.match.awayTeamId),
        ]) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
            child: Row(
              children: [
                TeamCrest(team: team, size: 22),
                const SizedBox(width: 8),
                Text(
                  team?.name ?? '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          for (final p in d.playersOf(id)) BasketPlayerTile(player: p),
          if (d.playersOf(id).isEmpty) const _Empty('Kadro girilmemiş.'),
        ],
      ],
    );
  }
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
      color: const Color(0xFF1E293B),
      margin: const EdgeInsets.only(bottom: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
