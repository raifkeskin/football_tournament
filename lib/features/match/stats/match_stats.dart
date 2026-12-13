import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/utils/db_error_text.dart';
import '../../../core/widgets/admin_page.dart';
import '../models/match.dart';

/// Maç İstatistiği (Maç Detayı › İstatistik). Veri: match_stats (maç × dönem
/// × anahtar), match_stat_meta (ivmelenme, canlı), match_stat_events
/// (pozisyonlar). Görünürlük sunucuda (match_stats_visible): admin her zaman;
/// turnuva / bölge sorumlusu sezonun paketinde 'stats' varsa.
class MatchStatsService {
  MatchStatsService._();

  static SupabaseClient get _sb => Supabase.instance.client;
  static final Map<String, bool> _seasonOn = {};

  static bool? cachedSeasonOn(String seasonId) => _seasonOn[seasonId];

  /// Sezonda 'stats' kalemi açık mı (paket ya da elle açık).
  static Future<bool> seasonOn(String seasonId) async {
    final c = _seasonOn[seasonId];
    if (c != null) return c;
    try {
      final r = await _sb.rpc(
        'season_features',
        params: {'p_season_id': seasonId},
      );
      final on = r is Map && r['stats'] == true;
      return _seasonOn[seasonId] = on;
    } catch (_) {
      return false;
    }
  }

  static Future<MatchStatsData> load(String matchId) async {
    final res = await Future.wait<dynamic>([
      _sb
          .from('match_stats')
          .select('period, stat, home, away, approx')
          .eq('match_id', matchId),
      _sb
          .from('match_stat_meta')
          .select('momentum, half_minute, live, as_of_minute')
          .eq('match_id', matchId)
          .maybeSingle(),
      _sb
          .from('match_stat_events')
          .select(
            'id, half, minute, side, kind, player_name, note, video_url, '
            'approved',
          )
          .eq('match_id', matchId)
          .order('minute', ascending: true),
    ]);
    final stats = <String, Map<String, StatValue>>{};
    for (final r in (res[0] as List).cast<Map<String, dynamic>>()) {
      (stats[r['period'] as String] ??= {})[r['stat'] as String] = StatValue(
        (r['home'] as num).toDouble(),
        (r['away'] as num).toDouble(),
        r['approx'] == true,
      );
    }
    final meta = res[1] as Map<String, dynamic>?;
    return MatchStatsData(
      stats: stats,
      momentum: [
        for (final v in (meta?['momentum'] as List?) ?? const [])
          (v as num).toDouble().clamp(-1.0, 1.0),
      ],
      halfMinute: (meta?['half_minute'] as num?)?.toInt(),
      live: meta?['live'] == true,
      asOfMinute: (meta?['as_of_minute'] as num?)?.toInt(),
      events: [
        for (final r in (res[2] as List).cast<Map<String, dynamic>>())
          StatEvent.fromRow(r),
      ],
    );
  }

  static Future<void> approve(String id) =>
      _sb.from('match_stat_events').update({'approved': true}).eq('id', id);

  static Future<void> remove(String id) =>
      _sb.from('match_stat_events').delete().eq('id', id);
}

class StatValue {
  const StatValue(this.home, this.away, this.approx);
  final double home;
  final double away;
  final bool approx;
}

class StatEvent {
  const StatEvent({
    required this.id,
    required this.half,
    required this.minute,
    required this.home,
    required this.kind,
    this.player,
    this.note,
    this.videoUrl,
    required this.approved,
  });

  factory StatEvent.fromRow(Map<String, dynamic> r) => StatEvent(
    id: r['id'] as String,
    half: (r['half'] as num?)?.toInt(),
    minute: (r['minute'] as num?)?.toInt(),
    home: r['side'] == 'home',
    kind: r['kind'] as String,
    player: r['player_name'] as String?,
    note: r['note'] as String?,
    videoUrl: r['video_url'] as String?,
    approved: r['approved'] == true,
  );

  final String id;
  final int? half;
  final int? minute;
  final bool home;
  final String kind;
  final String? player;
  final String? note;
  final String? videoUrl;
  final bool approved;
}

class MatchStatsData {
  const MatchStatsData({
    required this.stats,
    required this.momentum,
    required this.halfMinute,
    required this.live,
    required this.asOfMinute,
    required this.events,
  });

  final Map<String, Map<String, StatValue>> stats;
  final List<double> momentum;
  final int? halfMinute;
  final bool live;
  final int? asOfMinute;
  final List<StatEvent> events;

  bool get isEmpty =>
      stats.values.every((m) => m.isEmpty) &&
      momentum.isEmpty &&
      events.isEmpty;
}

/// (anahtar, ad, yüzde mi)
const _general = <(String, String, bool)>[
  ('possession', 'Topla Oynama', true),
  ('shots', 'Toplam Şut', false),
  ('shots_on', 'İsabetli Şut', false),
  ('shots_off', 'İsabetsiz Şut', false),
  // Toplam Şut = İsabetli + İsabetsiz + Engellenen (savunmacıya çarpıp kesilen).
  ('shots_blocked', 'Engellenen Şut', false),
  ('woodwork', 'Direkten Dönen', false),
  ('saves', 'Kaleci Kurtarışı', false),
  ('big_chances_missed', 'Kaçan Net Pozisyon', false),
  ('corners', 'Korner', false),
  ('fouls', 'Faul', false),
];

const _detailed = <(String, List<(String, String, bool)>)>[
  (
    'Pas & Oyun Kurulumu',
    [
      ('passes', 'Toplam Pas', false),
      ('passes_acc', 'İsabetli Pas', false),
      ('pass_pct', 'Pas İsabeti', true),
    ],
  ),
  (
    'Saha Hakimiyeti',
    [('opp_half', 'Rakip Yarı Saha', true), ('final_third', '3. Bölge', true)],
  ),
];

const _attack = <(String, String)>[
  ('attack_left', 'Sol Kanat'),
  ('attack_center', 'Merkez'),
  ('attack_right', 'Sağ Kanat'),
];

const _periods = <(String, String)>[
  ('full', 'Tüm Maç'),
  ('h1', '1. Yarı'),
  ('h2', '2. Yarı'),
];

class MatchStatsTab extends StatefulWidget {
  const MatchStatsTab({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
    required this.isAdmin,
    this.homeColor,
    this.awayColor,
  });

  final MatchModel match;
  final String homeName;
  final String awayName;
  final bool isAdmin;
  final Color? homeColor;
  final Color? awayColor;

  @override
  State<MatchStatsTab> createState() => _MatchStatsTabState();
}

class _MatchStatsTabState extends State<MatchStatsTab>
    with AutomaticKeepAliveClientMixin {
  MatchStatsData? _data;
  Object? _error;
  int _section = 0;
  String _period = 'full';
  int _filter = 0;
  Timer? _timer;

  Color get _home => widget.homeColor ?? const Color(0xFFF5B800);
  Color get _away {
    final a = widget.awayColor ?? const Color(0xFF22B573);
    // Aynı renk olursa deplasman yeşil.
    return a.toARGB32() == _home.toARGB32() ? const Color(0xFF22B573) : a;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await MatchStatsService.load(widget.match.id);
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
      });
      // Canlı okumada dakikada bir tazelenir.
      _timer?.cancel();
      if (d.live) {
        _timer = Timer(const Duration(seconds: 60), _load);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  TextStyle _t(double size, {FontWeight w = FontWeight.w600, Color? c}) =>
      TextStyle(
        fontFamily: AppFonts.body,
        fontSize: size,
        fontWeight: w,
        color: c ?? Colors.white,
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final d = _data;
    if (_error != null) {
      return _center('İstatistik okunamadı: ${dbErrorText(_error!)}');
    }
    if (d == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    // Admin dışı: yalnız pozisyon varsa gösterilecek bir şey yok.
    if (d.isEmpty ||
        (!widget.isAdmin &&
            d.momentum.isEmpty &&
            d.stats.values.every((m) => m.isEmpty))) {
      return _emptyState();
    }

    final hasDetailed = d.stats.values.any(
      (m) =>
          _detailed.any((g) => g.$2.any((s) => m.containsKey(s.$1))) ||
          _attack.any((s) => m.containsKey(s.$1)),
    );
    final sections = <(int, String)>[
      if (d.stats.values.any((m) => m.isNotEmpty)) (0, 'Genel'),
      if (hasDetailed) (1, 'Detaylı'),
      // Pozisyon listesi yalnız admin (kontrol/onay aracı).
      if (widget.isAdmin && d.events.isNotEmpty) (2, 'Pozisyonlar'),
    ];
    final section = sections.any((s) => s.$1 == _section)
        ? _section
        : (sections.isEmpty ? -1 : sections.first.$1);
    final periods = [
      for (final p in _periods)
        if (section == 2
            ? (p.$1 == 'full' ||
                  d.events.any((e) => e.half == (p.$1 == 'h1' ? 1 : 2)))
            : (d.stats[p.$1]?.isNotEmpty ?? false))
          p,
    ];
    final period = periods.any((p) => p.$1 == _period)
        ? _period
        : (periods.isEmpty ? 'full' : periods.first.$1);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          if (d.live) ...[_liveBanner(d), const SizedBox(height: 10)],
          if (d.momentum.isNotEmpty) ...[
            _momentumCard(d),
            const SizedBox(height: 10),
          ],
          // Bölüm sekmeleri ve dönem seçici tek ince satırda; grafiklere
          // yer kalsın.
          if (sections.length > 1 || periods.length > 1) ...[
            Row(
              children: [
                if (sections.length > 1)
                  Expanded(
                    child: _segment(
                      [for (final s in sections) s.$2],
                      sections.indexWhere((s) => s.$1 == section),
                      (i) => setState(() => _section = sections[i].$1),
                    ),
                  )
                else
                  const Spacer(),
                if (periods.length > 1) ...[
                  const SizedBox(width: 8),
                  _periodChip(periods, period),
                ],
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (section == 0) _generalCard(d.stats[period] ?? const {}),
          if (section == 1) ..._detailedCards(d.stats[period] ?? const {}),
          if (section == 2) ..._events(d, period),
        ],
      ),
    );
  }

  Widget _center(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: _t(14, c: Colors.white70),
      ),
    ),
  );

  Widget _emptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bar_chart_rounded,
            size: 52,
            color: Colors.white.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 14),
          Text(
            'Bu maçta istatistik tutulmamıştır',
            textAlign: TextAlign.center,
            style: _t(17, w: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'Goller ve kartlar Detay sekmesinde.',
            textAlign: TextAlign.center,
            style: _t(13, c: Colors.white60),
          ),
        ],
      ),
    ),
  );

  BoxDecoration get _cardDeco => BoxDecoration(
    color: Colors.white.withValues(alpha: 0.045),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
  );

  Widget _card(String title, List<Widget> children, {String? right}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: _cardDeco,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: _t(14, w: FontWeight.w700)),
                ),
                if (right != null)
                  Text(right, style: _t(11, c: Colors.white54)),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 11),
              children[i],
            ],
          ],
        ),
      );

  /// Dönem seçici: küçük açılır düğme (Tüm Maç ▾).
  Widget _periodChip(List<(String, String)> periods, String period) =>
      PopupMenuButton<String>(
        initialValue: period,
        color: const Color(0xFF1A2438),
        position: PopupMenuPosition.under,
        onSelected: (v) => setState(() => _period = v),
        itemBuilder: (_) => [
          for (final p in periods)
            PopupMenuItem(
              value: p.$1,
              height: 38,
              child: Text(
                p.$2,
                style: _t(
                  13,
                  w: p.$1 == period ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
        ],
        child: Container(
          height: 30,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                periods.firstWhere((p) => p.$1 == period).$2,
                style: _t(12, w: FontWeight.w700),
              ),
              const Icon(
                Icons.arrow_drop_down_rounded,
                size: 20,
                color: Colors.white70,
              ),
            ],
          ),
        ),
      );

  Widget _segment(
    List<String> labels,
    int selected,
    ValueChanged<int> onTap, {
    bool small = false,
  }) => Container(
    height: 30,
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.045),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Material(
              color: i == selected
                  ? (small
                        ? Colors.white.withValues(alpha: 0.10)
                        : kAdminAccent)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              child: InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: i == selected ? null : () => onTap(i),
                child: Center(
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(
                      12,
                      w: i == selected ? FontWeight.w800 : FontWeight.w600,
                      c: i == selected
                          ? (small ? Colors.white : Colors.black)
                          : Colors.white60,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  String _fmt(double v, bool pct) {
    final s = v == v.roundToDouble()
        ? v.round().toString()
        : v.toStringAsFixed(1).replaceAll('.', ',');
    return pct ? '%$s' : s;
  }

  Widget _bar(String label, StatValue v, bool pct) {
    final total = v.home + v.away;
    final hf = total <= 0 ? 0.5 : v.home / total;
    final homeWins = v.home > v.away;
    final awayWins = v.away > v.home;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 64,
              child: Text(
                _fmt(v.home, pct),
                style: _t(
                  15,
                  w: homeWins ? FontWeight.w800 : FontWeight.w600,
                  c: homeWins ? _home : Colors.white,
                ),
              ),
            ),
            Expanded(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: _t(13, c: Colors.white70),
              ),
            ),
            SizedBox(
              width: 64,
              child: Text(
                _fmt(v.away, pct),
                textAlign: TextAlign.right,
                style: _t(
                  15,
                  w: awayWins ? FontWeight.w800 : FontWeight.w600,
                  c: awayWins ? _away : Colors.white,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 6,
          child: Row(
            children: [
              Expanded(
                flex: (hf * 1000).round().clamp(1, 999),
                child: Container(
                  decoration: BoxDecoration(
                    color: _home,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Expanded(
                flex: ((1 - hf) * 1000).round().clamp(1, 999),
                child: Container(
                  decoration: BoxDecoration(
                    color: _away,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _teamsHeader() => Row(
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: _home, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          widget.homeName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _t(12.5, w: FontWeight.w800, c: _home),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          widget.awayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: _t(12.5, w: FontWeight.w800, c: _away),
        ),
      ),
      const SizedBox(width: 6),
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: _away, shape: BoxShape.circle),
      ),
    ],
  );

  Widget _generalCard(Map<String, StatValue> s) {
    final rows = [
      for (final g in _general)
        if (s[g.$1] != null) _bar(g.$2, s[g.$1]!, g.$3),
    ];
    if (rows.isEmpty) return _center('Bu dönem için istatistik yok.');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _teamsHeader(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            rows[i],
          ],
        ],
      ),
    );
  }

  List<Widget> _detailedCards(Map<String, StatValue> s) {
    final out = <Widget>[];
    for (final g in _detailed) {
      final rows = [
        for (final r in g.$2)
          if (s[r.$1] != null) (r, s[r.$1]!),
      ];
      if (rows.isEmpty) continue;
      out.add(
        _card(g.$1, [
          for (final r in rows) _bar(r.$1.$2, r.$2, r.$1.$3),
        ], right: rows.any((r) => r.$2.approx) ? 'yaklaşık' : null),
      );
    }
    final att = [
      for (final a in _attack)
        if (s[a.$1] != null) (a.$2, s[a.$1]!),
    ];
    if (att.isNotEmpty) {
      out.add(
        _card('Hücum Yönü', [
          for (final a in att)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
              ),
              child: Row(
                children: [
                  Text(
                    _fmt(a.$2.home, true),
                    style: _t(14, w: FontWeight.w800, c: _home),
                  ),
                  Expanded(
                    child: Text(
                      a.$1,
                      textAlign: TextAlign.center,
                      style: _t(13, c: Colors.white70),
                    ),
                  ),
                  Text(
                    _fmt(a.$2.away, true),
                    style: _t(14, w: FontWeight.w800, c: _away),
                  ),
                ],
              ),
            ),
        ], right: att.any((a) => a.$2.approx) ? 'yaklaşık' : null),
      );
    }
    if (out.isEmpty) out.add(_center('Bu dönem için detaylı istatistik yok.'));
    return out;
  }

  Widget _liveBanner(MatchStatsData d) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: const Color(0xFFE5383B).withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: const Color(0xFFE5383B).withValues(alpha: 0.35),
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: Color(0xFFE5383B),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Canlı istatistik · yaklaşık 1 dk gecikmeli',
            style: _t(12.5, c: const Color(0xFFF2C6CC)),
          ),
        ),
        if (d.asOfMinute != null)
          Text("${d.asOfMinute}' itibarıyla", style: _t(12, c: Colors.white54)),
      ],
    ),
  );

  Widget _momentumCard(MatchStatsData d) {
    final n = d.momentum.length;
    // Gol anları: grafiğin üstünde (ev) / altında (deplasman) işaret.
    final goals = [
      for (final e in d.events)
        if (e.kind == 'goal' && e.minute != null) (e.minute!, e.home),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 6),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Maç İvmelenmesi',
                  style: _t(12.5, w: FontWeight.w700),
                ),
              ),
              if (goals.isNotEmpty) ...[
                const Icon(
                  Icons.sports_soccer_rounded,
                  size: 11,
                  color: Colors.white54,
                ),
                const SizedBox(width: 3),
                Text('gol', style: _t(10.5, c: Colors.white54)),
                const SizedBox(width: 10),
              ],
              Text(
                d.halfMinute != null
                    ? "0'–$n' · İY ${d.halfMinute}'"
                    : "0'–$n'",
                style: _t(10.5, c: Colors.white54),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 36,
            child: CustomPaint(
              painter: _MomentumPainter(
                values: d.momentum,
                halfMinute: d.halfMinute,
                home: _home,
                away: _away,
                goals: goals,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _kindLabel = {
    'goal': 'GOL',
    'shot_on': 'İsabetli şut',
    'shot_off': 'İsabetsiz şut',
    'shot_blocked': 'Engellenen şut',
    'woodwork': 'Direkten döndü',
    'big_chance': 'Net pozisyon kaçtı',
  };

  List<Widget> _events(MatchStatsData d, String period) {
    const filters = ['Tümü', 'Goller', 'Şutlar', 'Kaçanlar'];
    bool match(StatEvent e) => switch (_filter) {
      1 => e.kind == 'goal',
      2 => const {
        'shot_on',
        'shot_off',
        'shot_blocked',
        'woodwork',
      }.contains(e.kind),
      3 => e.kind == 'big_chance',
      _ => true,
    };
    final list = [
      for (final e in d.events)
        if ((period == 'full' || e.half == (period == 'h1' ? 1 : 2)) &&
            match(e))
          e,
    ];
    return [
      _segment(
        filters,
        _filter,
        (i) => setState(() => _filter = i),
        small: true,
      ),
      const SizedBox(height: 6),
      if (list.isEmpty)
        _center('Bu seçimde pozisyon yok.')
      else
        for (final e in list) _eventRow(e),
    ];
  }

  Widget _eventRow(StatEvent e) {
    final goal = e.kind == 'goal';
    final team = e.home ? widget.homeName : widget.awayName;
    final sub = [
      team,
      if (e.player != null) e.player!,
      if (e.note != null) e.note!,
    ].where((s) => s.isNotEmpty);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              e.minute == null ? '–' : "${e.minute}'",
              style: _t(14, w: FontWeight.w700, c: Colors.white54),
            ),
          ),
          Container(
            width: 4,
            height: 28,
            decoration: BoxDecoration(
              color: e.home ? _home : _away,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _kindLabel[e.kind] ?? e.kind,
                        style: _t(
                          14,
                          w: goal ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!e.approved) ...[
                      const SizedBox(width: 6),
                      Text(
                        'onay bekliyor',
                        style: _t(10.5, c: const Color(0xFFF59E0B)),
                      ),
                    ],
                  ],
                ),
                Text(
                  sub.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _t(12, c: Colors.white54),
                ),
              ],
            ),
          ),
          if (widget.isAdmin && !e.approved) ...[
            IconButton(
              tooltip: 'Onayla',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.check_rounded, color: Color(0xFF4ADE80)),
              onPressed: () => _act(() => MatchStatsService.approve(e.id)),
            ),
            IconButton(
              tooltip: 'Sil',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close_rounded, color: Color(0xFFF87171)),
              onPressed: () => _act(() => MatchStatsService.remove(e.id)),
            ),
          ],
          if (e.videoUrl != null)
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(e.videoUrl!),
                mode: LaunchMode.externalApplication,
              ),
              style: TextButton.styleFrom(
                foregroundColor: kAdminAccent,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text('İzle', style: _t(12, w: FontWeight.w700, c: null)),
            ),
        ],
      ),
    );
  }

  Future<void> _act(Future<void> Function() fn) async {
    try {
      await fn();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kaydedilemedi: ${dbErrorText(e)}')),
      );
    }
  }
}

class _MomentumPainter extends CustomPainter {
  _MomentumPainter({
    required this.values,
    required this.halfMinute,
    required this.home,
    required this.away,
    this.goals = const [],
  });

  final List<double> values;
  final List<(int, bool)> goals;
  final int? halfMinute;
  final Color home;
  final Color away;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const pad = 5.0; // gol işaretlerine yer
    final mid = size.height / 2;
    final step = size.width / values.length;
    final w = (step * 0.7).clamp(1.0, 8.0);
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 1,
    );
    final hp = Paint();
    final ap = Paint();
    hp.color = home;
    ap.color = away;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == 0) continue;
      final h = (v.abs() * (mid - pad - 1)).clamp(1.5, mid - pad - 1);
      final x = i * step + (step - w) / 2;
      final r = v > 0
          ? Rect.fromLTWH(x, mid - h, w, h)
          : Rect.fromLTWH(x, mid, w, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(1)),
        v > 0 ? hp : ap,
      );
    }
    final hm = halfMinute;
    if (hm != null && hm > 0 && hm < values.length) {
      final x = hm * step;
      final p = Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 1;
      for (var y = 0.0; y < size.height; y += 5) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 2.5), p);
      }
    }
    // Gol: ince dikey çizgi + takım renginde halkalı nokta (ev üstte).
    final ring = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final guide = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (final (minute, isHome) in goals) {
      final x = ((minute - 0.5) * step).clamp(4.0, size.width - 4);
      final y = isHome ? 4.0 : size.height - 4;
      canvas.drawLine(Offset(x, y), Offset(x, mid), guide);
      canvas.drawCircle(
        Offset(x, y),
        3.6,
        Paint()..color = isHome ? home : away,
      );
      canvas.drawCircle(Offset(x, y), 3.6, ring);
    }
  }

  @override
  bool shouldRepaint(_MomentumPainter old) =>
      old.values != values ||
      old.home != home ||
      old.away != away ||
      old.goals != goals;
}
