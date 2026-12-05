import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/match_event_icons.dart';
import '../match/insights/insight_widgets.dart' show RatingBadge;
import '../tournament/screens/formation_tab.dart' show FullPitchPainter;
import 'pro_scores.dart';

const _card = Color(0xFF1E293B);

/// Profesyonel maçın detayı; bizim maç detayımızın düzeni: Detay (olaylar +
/// maç bilgisi), Kadro (oyuncular, puan), Diziliş (saha), İstatistik.
/// Detay sunucudan (`pro_match_detail`); eskiyse sunucu tek istekle yeniler.
class ProMatchDetailScreen extends StatefulWidget {
  const ProMatchDetailScreen({super.key, required this.match});

  /// Testte: detay önbelleğini doldurur (sunucuya gitmeden çizim).
  @visibleForTesting
  static void debugSeed(int fixtureId, Map data) =>
      _ProMatchDetailScreenState._cache[fixtureId] = data;

  final ProMatch match;

  @override
  State<ProMatchDetailScreen> createState() => _ProMatchDetailScreenState();
}

class _ProMatchDetailScreenState extends State<ProMatchDetailScreen> {
  static final Map<int, Map> _cache = {};

  Map? _data;
  bool _loaded = false;
  Timer? _timer;

  ProMatch get _m =>
      ProScores.today.value
          ?.where((x) => x.id == widget.match.id)
          .firstOrNull ??
      widget.match;

  @override
  void initState() {
    super.initState();
    _data = _cache[widget.match.id];
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (t) {
      if (_m.isLive || _pending) _load();
    });
  }

  bool _pending = false;

  Future<void> _load() async {
    try {
      final r = await Supabase.instance.client.rpc(
        'pro_match_detail',
        params: {'p_fixture_id': widget.match.id},
      );
      if (!mounted) return;
      final m = r is Map ? r : const {};
      final d = m['data'];
      setState(() {
        if (d is Map) {
          _data = d;
          _cache[widget.match.id] = d;
        }
        _pending = m['pending'] == true;
        _loaded = true;
      });
      if (_m.isLive) ProScores.refresh();
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Maç Detayı',
      body: ValueListenableBuilder<List<ProMatch>?>(
        valueListenable: ProScores.today,
        builder: (context, _, _) {
          final m = _m;
          final d = _ProDetail.of(_data, m);
          // Kadro / Diziliş yalnız kadro çekildiyse; İstatistik yalnız biten
          // ve istatistiği gelmiş maçta (ücretsiz pakette maç boyunca
          // güncellenmez; boş ya da yarım sekme gösterilmez).
          final squad = d.hasLineups;
          final lineup = squad && d.home != null && d.away != null;
          final stats = m.isFinal && d.hasStats;
          final tabs = <(String, Widget)>[
            ('Detay', _DetailTab(match: m, detail: d)),
            if (squad)
              ('Kadro', _SquadTab(match: m, detail: d, loaded: _loaded)),
            if (lineup)
              ('Diziliş', _LineupTab(match: m, detail: d, loaded: _loaded)),
            if (stats)
              ('İstatistik', _StatsTab(match: m, detail: d, loaded: _loaded)),
          ];
          if (tabs.length == 1) {
            return Column(
              children: [
                _Header(match: m),
                Expanded(child: tabs.first.$2),
              ],
            );
          }
          return DefaultTabController(
            key: ValueKey(tabs.map((t) => t.$1).join('|')),
            length: tabs.length,
            child: Column(
              children: [
                _Header(match: m),
                TabBar(
                  indicatorColor: kAdminAccent,
                  indicatorWeight: 3,
                  indicatorSize: TabBarIndicatorSize.tab,
                  labelColor: Colors.white,
                  unselectedLabelColor: kAdminMuted,
                  dividerColor: Colors.white.withValues(alpha: 0.08),
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                  tabs: [for (final t in tabs) Tab(text: t.$1)],
                ),
                Expanded(
                  child: TabBarView(children: [for (final t in tabs) t.$2]),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Veri

class _ProPlayer {
  _ProPlayer({
    required this.id,
    required this.name,
    required this.number,
    required this.pos,
    required this.grid,
    required this.starter,
    this.stats = const {},
  });

  final int id;
  final String name;
  final int? number;
  final String pos;
  final String grid;
  final bool starter;
  Map stats;

  /// Oyuncu puanı yalnız İstatistik sekmesi açıldığında (maç bitti ve
  /// istatistik gerçek değerlerle geldi) gösterilir; ilk çekimde gelen
  /// geçici / boş puan yazılmaz.
  bool showRating = true;

  Map get _g => (stats['games'] as Map?) ?? const {};
  int? get minutes => _int(_g['minutes']);

  /// Sahaya çıktı mı (oynadığı dakika > 0). Oyuna girmeyen yedeğin puanı
  /// ve istatistiği gösterilmez (API 0.0 / boş döndürür).
  bool get played => (minutes ?? 0) > 0;

  double? get rating {
    if (!showRating || !played) return null;
    final r = double.tryParse('${_g['rating'] ?? ''}');
    return r == null || r <= 0 ? null : r;
  }

  bool get captain => _g['captain'] == true;
  int get goals => _int((stats['goals'] as Map?)?['total']) ?? 0;
  int get assists => _int((stats['goals'] as Map?)?['assists']) ?? 0;
  int get yellows => _int((stats['cards'] as Map?)?['yellow']) ?? 0;
  int get reds => _int((stats['cards'] as Map?)?['red']) ?? 0;

  String get short {
    final w = name.trim().split(RegExp(r'\s+'));
    return w.length > 1 ? w.last : name;
  }

  String get posText => switch (pos) {
    'G' => 'K',
    'D' => 'D',
    'M' => 'O',
    'F' => 'F',
    _ => '',
  };
}

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

class _ProTeamSide {
  _ProTeamSide({
    required this.id,
    required this.name,
    required this.formation,
    required this.coach,
    required this.players,
    required this.stats,
  });

  final int? id;
  final String name;
  final String formation;
  final String coach;
  final List<_ProPlayer> players;
  final Map<String, Object?> stats;

  List<_ProPlayer> get starters => [
    for (final p in players)
      if (p.starter) p,
  ];
  List<_ProPlayer> get subs => [
    for (final p in players)
      if (!p.starter) p,
  ];
}

class _ProDetail {
  _ProDetail({required this.home, required this.away, required this.events});

  final _ProTeamSide? home;
  final _ProTeamSide? away;
  final List<ProEvent> events;

  bool get hasLineups =>
      (home?.players.isNotEmpty ?? false) ||
      (away?.players.isNotEmpty ?? false);

  /// İstatistik geldi: en az bir değer sıfırdan farklı (ilk çekimde hepsi
  /// boş / 0 gelir, o zaman sekme ve oyuncu puanları gösterilmez).
  bool get hasStats => _filled(home?.stats) || _filled(away?.stats);

  static bool _filled(Map<String, Object?>? st) =>
      st != null &&
      st.values.any(
        (v) => (double.tryParse('${v ?? ''}'.replaceAll('%', '')) ?? 0) != 0,
      );

  static _ProDetail of(Map? d, ProMatch m) {
    if (d == null) {
      return _ProDetail(home: null, away: null, events: m.events);
    }
    final playerStats = <int, Map>{};
    for (final t in (d['players'] as List? ?? const [])) {
      if (t is! Map) continue;
      for (final p in (t['players'] as List? ?? const [])) {
        if (p is! Map) continue;
        final id = _int((p['player'] as Map?)?['id']);
        final st = (p['statistics'] as List?)?.firstOrNull;
        if (id != null && st is Map) playerStats[id] = st;
      }
    }
    final teamStats = <int, Map<String, Object?>>{};
    for (final t in (d['statistics'] as List? ?? const [])) {
      if (t is! Map) continue;
      final id = _int((t['team'] as Map?)?['id']);
      if (id == null) continue;
      teamStats[id] = {
        for (final s in (t['statistics'] as List? ?? const []))
          if (s is Map) '${s['type']}': s['value'],
      };
    }
    _ProTeamSide? side(int? teamId, String name) {
      Map? l;
      for (final x in (d['lineups'] as List? ?? const [])) {
        if (x is Map && _int((x['team'] as Map?)?['id']) == teamId) l = x;
      }
      List<_ProPlayer> list(Object? raw, bool starter) => [
        for (final e in (raw as List? ?? const []))
          if (e is Map && e['player'] is Map)
            _ProPlayer(
              id: _int(e['player']['id']) ?? 0,
              name: '${e['player']['name'] ?? ''}',
              number: _int(e['player']['number']),
              pos: '${e['player']['pos'] ?? ''}',
              grid: '${e['player']['grid'] ?? ''}',
              starter: starter,
              stats: playerStats[_int(e['player']['id'])] ?? const {},
            ),
      ];
      return _ProTeamSide(
        id: teamId,
        name: name,
        formation: '${l?['formation'] ?? ''}',
        coach: '${(l?['coach'] as Map?)?['name'] ?? ''}',
        players: [
          ...list(l?['startXI'], true),
          ...list(l?['substitutes'], false),
        ],
        stats: teamStats[teamId] ?? const {},
      );
    }

    final events = [
      for (final e in (d['events'] as List? ?? const []))
        if (e is Map)
          ProEvent(
            minute: _int((e['time'] as Map?)?['elapsed']) ?? 0,
            extra: _int((e['time'] as Map?)?['extra']),
            teamId: _int((e['team'] as Map?)?['id']),
            type: '${e['type'] ?? ''}',
            detail: '${e['detail'] ?? ''}',
            player: '${(e['player'] as Map?)?['name'] ?? ''}',
            assist: '${(e['assist'] as Map?)?['name'] ?? ''}',
          ),
    ];
    final out = _ProDetail(
      home: side(m.homeId, m.homeName),
      away: side(m.awayId, m.awayName),
      events: events.isEmpty ? m.events : events,
    );
    // Puanlar İstatistik sekmesiyle aynı kurala bağlı.
    final ratings = m.isFinal && out.hasStats;
    for (final t in [out.home, out.away]) {
      for (final p in t?.players ?? const <_ProPlayer>[]) {
        p.showRating = ratings;
      }
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// Ortak parçalar

Widget _box({required Widget child, EdgeInsets? padding}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: padding ?? const EdgeInsets.fromLTRB(14, 12, 14, 12),
  decoration: BoxDecoration(
    color: _card.withValues(alpha: 0.7),
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
  ),
  child: child,
);

Widget _sectionTitle(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
  child: Text(
    t,
    style: TextStyle(
      color: kAdminAccent,
      fontSize: 12,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
    ),
  ),
);

Widget _empty(String text) => Padding(
  padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
  child: Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(color: kAdminMuted, height: 1.4),
  ),
);

class _Header extends StatelessWidget {
  const _Header({required this.match});

  final ProMatch match;

  Widget _team(int? id, String name) => Expanded(
    child: Column(
      children: [
        ProTeamDot(teamId: id, size: 40),
        const SizedBox(height: 8),
        Text(
          name,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = match;
    final (hc, _) = ProScores.colorsOf(m.homeId);
    final (ac, _) = ProScores.colorsOf(m.awayId);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(hc, const Color(0xFF0F172A), 0.6)!,
            const Color(0xFF0F172A),
            Color.lerp(ac, const Color(0xFF0F172A), 0.6)!,
          ],
        ),
      ),
      child: Column(
        children: [
          Text(
            [
              m.leagueName,
              if (m.weekText.isNotEmpty) m.weekText,
            ].join(' · ').toUpperCase(),
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _team(m.homeId, m.homeName),
              SizedBox(
                width: 110,
                child: Column(
                  children: [
                    Text(
                      m.notStarted ? m.statusText : m.scoreText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (!m.notStarted)
                      Text(
                        m.statusText,
                        style: TextStyle(
                          color: m.isLive
                              ? const Color(0xFFF87171)
                              : kAdminMuted,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                  ],
                ),
              ),
              _team(m.awayId, m.awayName),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detay: zaman çizgisi + maç bilgisi

class _DetailTab extends StatelessWidget {
  const _DetailTab({required this.match, required this.detail});

  final ProMatch match;
  final _ProDetail detail;

  static String label(ProEvent e) => switch (e.type) {
    'Goal' => switch (e.detail) {
      'Penalty' => 'Penaltı golü',
      'Own Goal' => 'Kendi kalesine',
      'Missed Penalty' => 'Kaçan penaltı',
      _ => 'Gol',
    },
    'Card' => switch (e.detail) {
      'Yellow Card' => 'Sarı kart',
      'Red Card' => 'Kırmızı kart',
      _ => 'İkinci sarıdan kırmızı',
    },
    'subst' => 'Oyuncu değişikliği',
    'Var' => 'VAR · ${_varText(e.detail)}',
    _ => e.type,
  };

  /// VAR kararının Türkçesi (API İngilizce yazar).
  static String _varText(String d) {
    final x = d.toLowerCase();
    String why() => x.contains('offside')
        ? ' (ofsayt)'
        : x.contains('handball')
        ? ' (el)'
        : x.contains('foul')
        ? ' (faul)'
        : '';
    if (x.contains('goal') &&
        (x.contains('disallowed') || x.contains('cancelled'))) {
      return 'Gol iptal${why()}';
    }
    if (x.contains('goal') && x.contains('confirmed')) return 'Gol onaylandı';
    if (x.contains('penalty') && x.contains('confirmed')) {
      return 'Penaltı verildi';
    }
    if (x.contains('penalty') && x.contains('cancelled')) {
      return 'Penaltı iptal';
    }
    if (x.contains('card')) return 'Kart kararı değişti';
    return d;
  }

  static Widget icon(ProEvent e) {
    if (e.type == 'Goal') {
      return BallIcon(
        size: 18,
        tint: e.detail == 'Own Goal'
            ? BallTint.red
            : e.detail == 'Missed Penalty'
            ? BallTint.grey
            : BallTint.normal,
      );
    }
    if (e.type == 'Card') {
      return e.detail == 'Yellow Card'
          ? const RefereeCardIcon.yellow(height: 17)
          : const RefereeCardIcon.red(height: 17);
    }
    if (e.type == 'subst') {
      return const Icon(
        Icons.swap_vert_rounded,
        size: 20,
        color: Color(0xFF60A5FA),
      );
    }
    return const Icon(Icons.tv_rounded, size: 17, color: kAdminMuted);
  }

  Widget _side(ProEvent e, bool end) {
    final sub = e.type == 'Goal' && e.assist.isNotEmpty
        ? 'Asist: ${e.assist}'
        : e.type == 'subst' && e.assist.isNotEmpty
        ? e.assist
        : label(e);
    final text = Flexible(
      child: Column(
        crossAxisAlignment: end
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            e.player.isEmpty ? label(e) : e.player,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 13.5,
            ),
          ),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
          ),
        ],
      ),
    );
    return Row(
      mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: end
          ? [text, const SizedBox(width: 8), icon(e)]
          : [icon(e), const SizedBox(width: 8), text],
    );
  }

  Widget _info(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: const TextStyle(color: kAdminMuted, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final m = match;
    final events = [...detail.events]
      ..sort((a, b) {
        final c = a.minute.compareTo(b.minute);
        return c != 0 ? c : (a.extra ?? 0).compareTo(b.extra ?? 0);
      });
    final referee = m.referee.replaceAll(RegExp(r',\s*[^,]*$'), '').trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        _sectionTitle('MAÇ AKIŞI'),
        if (events.isEmpty)
          _box(
            child: Text(
              m.notStarted
                  ? 'Maç başlayınca goller, kartlar ve değişiklikler burada görünür.'
                  : 'Bu maçın olay ayrıntısı henüz yok.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kAdminMuted),
            ),
          )
        else
          _box(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Column(
              children: [
                for (final e in events)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: e.teamId == m.awayId
                                ? const SizedBox()
                                : _side(e, true),
                          ),
                        ),
                        SizedBox(
                          width: 52,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Center(
                                child: Container(
                                  width: 2,
                                  color: Colors.white.withValues(alpha: 0.1),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.1),
                                  ),
                                ),
                                child: Text(
                                  e.minuteText,
                                  style: TextStyle(
                                    color: kAdminAccent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: e.teamId == m.awayId
                                ? _side(e, false)
                                : const SizedBox(),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        _sectionTitle('MAÇ BİLGİSİ'),
        _box(
          child: Column(
            children: [
              _info('Tarih', _date(m.kickoff)),
              if (m.weekText.isNotEmpty) _info('Hafta', m.weekText),
              if (referee.isNotEmpty) _info('Hakem', referee),
              if (m.venue.isNotEmpty) _info('Stadyum', m.venue),
              if (m.city.isNotEmpty) _info('Şehir', m.city),
            ],
          ),
        ),
      ],
    );
  }

  static String _date(DateTime d) {
    const months = [
      'Ocak',
      'Şubat',
      'Mart',
      'Nisan',
      'Mayıs',
      'Haziran',
      'Temmuz',
      'Ağustos',
      'Eylül',
      'Ekim',
      'Kasım',
      'Aralık',
    ];
    final hm =
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return '${d.day} ${months[d.month - 1]} ${d.year} · $hm';
  }
}

// ---------------------------------------------------------------------------
// Kadro: oyuncu listesi + puan; dokununca oyuncunun maç istatistiği

class _SquadTab extends StatelessWidget {
  const _SquadTab({
    required this.match,
    required this.detail,
    required this.loaded,
  });

  final ProMatch match;
  final _ProDetail detail;
  final bool loaded;

  Widget _row(BuildContext context, _ProTeamSide t, _ProPlayer p, bool first) {
    final icons = <Widget>[
      for (var i = 0; i < p.goals; i++)
        const Padding(
          padding: EdgeInsets.only(left: 3),
          child: BallIcon(size: 14),
        ),
      if (p.assists > 0)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            p.assists > 1 ? 'A×${p.assists}' : 'A',
            style: const TextStyle(
              color: Color(0xFF60A5FA),
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      for (var i = 0; i < p.yellows; i++)
        const Padding(
          padding: EdgeInsets.only(left: 4),
          child: RefereeCardIcon.yellow(height: 13),
        ),
      for (var i = 0; i < p.reds; i++)
        const Padding(
          padding: EdgeInsets.only(left: 4),
          child: RefereeCardIcon.red(height: 13),
        ),
    ];
    final played = p.minutes != null && p.minutes! > 0;
    return InkWell(
      onTap: p.stats.isEmpty || !p.played
          ? null
          : () => _showPlayer(context, t, p),
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: first
              ? null
              : Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
                ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '${p.number ?? ''}',
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: kAdminMuted,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          p.name + (p.captain ? ' (K)' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: played || p.starter
                                ? Colors.white
                                : Colors.white60,
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      ...icons,
                    ],
                  ),
                  Text(
                    [
                      if (p.posText.isNotEmpty) p.posText,
                      if (played) "${p.minutes}'",
                      if (!p.starter && played) 'oyuna girdi',
                    ].join(' · '),
                    style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (p.rating != null) RatingBadge(value: p.rating!),
          ],
        ),
      ),
    );
  }

  Widget _team(BuildContext context, _ProTeamSide t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Row(
            children: [
              ProTeamDot(teamId: t.id, size: 14),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (t.formation.isNotEmpty)
                Text(
                  t.formation,
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
        if (t.coach.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Teknik direktör · ${t.coach}',
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ),
        _box(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < t.starters.length; i++)
                _row(context, t, t.starters[i], i == 0),
            ],
          ),
        ),
        if (t.subs.isNotEmpty) ...[
          _sectionTitle('YEDEKLER'),
          _box(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < t.subs.length; i++)
                  _row(context, t, t.subs[i], i == 0),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!detail.hasLineups) {
      return ListView(
        children: [
          _empty(
            !loaded
                ? ''
                : match.notStarted
                ? 'Kadrolar maç başladıktan birkaç dakika sonra görünür.'
                : 'Kadro bilgisi hazırlanıyor; birazdan yenilenir.',
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        if (detail.home != null) _team(context, detail.home!),
        const SizedBox(height: 8),
        if (detail.away != null) _team(context, detail.away!),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Oyuncuya dokununca maç istatistiği açılır.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kAdminMuted, fontSize: 12),
          ),
        ),
      ],
    );
  }
}

void _showPlayer(BuildContext context, _ProTeamSide t, _ProPlayer p) {
  final s = p.stats;
  Map g(String k) => (s[k] as Map?) ?? const {};
  String v(Object? x) => x == null ? '–' : '$x';
  final passes = _int(g('passes')['total']);
  final acc = _int(g('passes')['accuracy']);
  final rows = <(String, String)>[
    ('Dakika', v(p.minutes)),
    ('Gol', v(p.goals)),
    ('Asist', v(p.assists)),
    ('Şut (isabetli)', '${v(g('shots')['total'])} (${v(g('shots')['on'])})'),
    (
      'Pas (isabet)',
      passes == null
          ? '–'
          : '$passes (${passes == 0 ? 0 : ((acc ?? 0) * 100 / passes).round()}%)',
    ),
    ('Kilit pas', v(g('passes')['key'])),
    ('İkili mücadele', '${v(g('duels')['won'])} / ${v(g('duels')['total'])}'),
    ('Top kapma', v(g('tackles')['total'])),
    (
      'Çalım',
      '${v(g('dribbles')['success'])} / ${v(g('dribbles')['attempts'])}',
    ),
    (
      'Faul (yaptı / maruz)',
      '${v(g('fouls')['committed'])} / ${v(g('fouls')['drawn'])}',
    ),
    if (p.pos == 'G') ...[
      ('Kurtarış', v(g('goals')['saves'])),
      ('Yenilen gol', v(g('goals')['conceded'])),
    ],
  ];
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0F172A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ProTeamDot(teamId: t.id, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        [
                          t.name,
                          if (p.number != null) '#${p.number}',
                          if (p.posText.isNotEmpty) p.posText,
                        ].join(' · '),
                        style: const TextStyle(color: kAdminMuted),
                      ),
                    ],
                  ),
                ),
                if (p.rating != null) RatingBadge(value: p.rating!),
              ],
            ),
            const SizedBox(height: 14),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(color: kAdminMuted),
                      ),
                    ),
                    Text(
                      value,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Diziliş: tam saha, ev sahibi üstte, deplasman altta (bizim Diziliş gibi)

class _LineupTab extends StatelessWidget {
  const _LineupTab({
    required this.match,
    required this.detail,
    required this.loaded,
  });

  final ProMatch match;
  final _ProDetail detail;
  final bool loaded;

  List<Widget> _tokens(_ProTeamSide t, bool top, Size size) {
    final rows = <int, List<(int, _ProPlayer)>>{};
    for (final p in t.starters) {
      final g = p.grid.split(':');
      final r = int.tryParse(g.first) ?? 1;
      final c = int.tryParse(g.length > 1 ? g[1] : '1') ?? 1;
      (rows[r] ??= []).add((c, p));
    }
    if (rows.isEmpty) return const [];
    final maxR = rows.keys.reduce((a, b) => a > b ? a : b);
    final (c1, c2) = ProScores.colorsOf(t.id);
    final ink = c2.computeLuminance() > 0.5 && c1.computeLuminance() > 0.5
        ? Colors.black
        : (c1.computeLuminance() > 0.6 ? Colors.black : Colors.white);
    final out = <Widget>[];
    rows.forEach((r, list) {
      list.sort((a, b) => a.$1.compareTo(b.$1));
      for (var i = 0; i < list.length; i++) {
        final p = list[i].$2;
        final frac = maxR == 1 ? 0.0 : (r - 1) / (maxR - 1);
        final y = top ? 0.05 + frac * 0.39 : 0.95 - frac * 0.39;
        final xf = (i + 0.5) / list.length;
        final x = top ? 1 - xf : xf;
        out.add(
          Positioned(
            left: x * size.width - 34,
            top: y * size.height - 20,
            width: 68,
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c1,
                        shape: BoxShape.circle,
                        border: Border.all(color: c2, width: 2),
                        boxShadow: const [
                          BoxShadow(color: Colors.black45, blurRadius: 4),
                        ],
                      ),
                      child: Text(
                        '${p.number ?? ''}',
                        style: TextStyle(
                          color: ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (p.rating != null)
                      Positioned(
                        right: -16,
                        top: -7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: RatingBadge.colorOf(p.rating!),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            p.rating!.toStringAsFixed(1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    if (p.goals > 0)
                      const Positioned(
                        left: -8,
                        bottom: -4,
                        child: BallIcon(size: 13),
                      ),
                    if (p.yellows > 0 || p.reds > 0)
                      Positioned(
                        left: -6,
                        top: -6,
                        child: p.reds > 0
                            ? const RefereeCardIcon.red(height: 11)
                            : const RefereeCardIcon.yellow(height: 11),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  p.short,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                  ),
                ),
              ],
            ),
          ),
        );
      }
    });
    return out;
  }

  Widget _formRow(_ProTeamSide t) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    child: Row(
      children: [
        ProTeamDot(teamId: t.id, size: 12),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            t.name,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Text(
          t.formation,
          style: const TextStyle(
            color: kAdminMuted,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final h = detail.home, a = detail.away;
    if (!detail.hasLineups || h == null || a == null) {
      return ListView(
        children: [
          _empty(
            !loaded
                ? ''
                : match.notStarted
                ? 'Diziliş maç başladıktan birkaç dakika sonra görünür.'
                : 'Diziliş hazırlanıyor; birazdan yenilenir.',
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
      children: [
        _formRow(h),
        AspectRatio(
          aspectRatio: 0.66,
          child: LayoutBuilder(
            builder: (context, box) {
              final size = Size(box.maxWidth, box.maxHeight);
              return ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(painter: FullPitchPainter()),
                    ),
                    ..._tokens(h, true, size),
                    ..._tokens(a, false, size),
                  ],
                ),
              );
            },
          ),
        ),
        _formRow(a),
        _sectionTitle('YEDEKLER'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final t in [h, a]) ...[
              if (t == a) const SizedBox(width: 10),
              Expanded(
                child: _box(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final p in t.subs)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 22,
                                child: Text(
                                  '${p.number ?? ''}',
                                  style: const TextStyle(
                                    color: kAdminMuted,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              if ((p.minutes ?? 0) > 0)
                                const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 13,
                                  color: Color(0xFF22C55E),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// İstatistik: iki takım karşılaştırma çubukları

class _StatsTab extends StatelessWidget {
  const _StatsTab({
    required this.match,
    required this.detail,
    required this.loaded,
  });

  final ProMatch match;
  final _ProDetail detail;
  final bool loaded;

  static const _labels = [
    ('Ball Possession', 'Topla oynama'),
    ('Total Shots', 'Şut'),
    ('Shots on Goal', 'İsabetli şut'),
    ('Shots insidebox', 'Ceza sahası içinden şut'),
    ('Corner Kicks', 'Korner'),
    ('Fouls', 'Faul'),
    ('Offsides', 'Ofsayt'),
    ('Total passes', 'Pas'),
    ('Passes %', 'Pas isabeti'),
    ('expected_goals', 'Beklenen gol (xG)'),
    ('Goalkeeper Saves', 'Kurtarış'),
    ('Yellow Cards', 'Sarı kart'),
    ('Red Cards', 'Kırmızı kart'),
  ];

  static double _num(Object? v) =>
      double.tryParse('${v ?? 0}'.replaceAll('%', '')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final h = detail.home, a = detail.away;
    if (!detail.hasStats || h == null || a == null) {
      return ListView(
        children: [
          _empty(!loaded ? '' : 'İstatistikler maç başlayınca görünür.'),
        ],
      );
    }
    final (hc, _) = ProScores.colorsOf(h.id);
    final (ac0, ac2) = ProScores.colorsOf(a.id);
    // İki takımın ana rengi çok yakınsa deplasman ikinci rengini kullanır.
    final ac = (hc.toARGB32() == ac0.toARGB32()) ? ac2 : ac0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        _box(
          child: Column(
            children: [
              Row(
                children: [
                  ProTeamDot(teamId: h.id, size: 12),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      h.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    a.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ProTeamDot(teamId: a.id, size: 12),
                ],
              ),
              const SizedBox(height: 6),
              for (final (key, label) in _labels)
                if (h.stats.containsKey(key) || a.stats.containsKey(key))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Builder(
                      builder: (context) {
                        final hv = h.stats[key], av = a.stats[key];
                        final hn = _num(hv), an = _num(av);
                        final tot = hn + an;
                        return Column(
                          children: [
                            Row(
                              children: [
                                Text(
                                  '${hv ?? 0}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: kAdminMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${av ?? 0}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: SizedBox(
                                height: 6,
                                child: tot == 0
                                    ? ColoredBox(
                                        color: Colors.white.withValues(
                                          alpha: 0.08,
                                        ),
                                      )
                                    : Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            flex: (hn * 100).round().clamp(
                                              1,
                                              1 << 30,
                                            ),
                                            child: ColoredBox(color: hc),
                                          ),
                                          const SizedBox(width: 3),
                                          Expanded(
                                            flex: (an * 100).round().clamp(
                                              1,
                                              1 << 30,
                                            ),
                                            child: ColoredBox(color: ac),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
