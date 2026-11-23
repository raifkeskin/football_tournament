import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'pro_match_detail_screen.dart';
import 'pro_standings.dart';

/// Profesyonel lig maçı (sunucu `pro_matches`; API-Football'dan dakikada bir
/// `pro_sync_tick` doldurur). Logo yok: takım rengi `pro_team_colors`.
class ProMatch {
  const ProMatch({
    required this.id,
    required this.leagueId,
    required this.leagueName,
    required this.kickoff,
    required this.status,
    required this.elapsed,
    required this.homeId,
    required this.homeName,
    required this.awayId,
    required this.awayName,
    required this.homeGoals,
    required this.awayGoals,
    required this.events,
    this.referee = '',
    this.venue = '',
    this.city = '',
    this.round = '',
  });

  final String referee;
  final String venue;
  final String city;

  /// "Regular Season - 12" gibi; [weekText] okunur hâli.
  final String round;

  /// "12. Hafta" (bilinmiyorsa API'nin yazdığı).
  String get weekText {
    final m = RegExp(r'Regular Season - (\d+)').firstMatch(round);
    return m == null ? round : '${m.group(1)}. Hafta';
  }

  final int id;
  final int leagueId;
  final String leagueName;
  final DateTime kickoff;
  final String status;
  final int? elapsed;
  final int? homeId;
  final String homeName;
  final int? awayId;
  final String awayName;
  final int? homeGoals;
  final int? awayGoals;
  final List<ProEvent> events;

  static const _live = {'1H', '2H', 'ET', 'LIVE', 'HT', 'BT', 'P'};
  static const _final = {'FT', 'AET', 'PEN'};

  bool get isLive => _live.contains(status);
  bool get isFinal => _final.contains(status);
  bool get notStarted => status == 'NS' || status == 'TBD';

  /// Skor ("2-1"); başlamadıysa saat.
  String get scoreText => homeGoals == null || awayGoals == null
      ? _hm(kickoff)
      : '$homeGoals-$awayGoals';

  /// Durum: 67' · İY · MS · Ertelendi …
  String get statusText => switch (status) {
    '1H' || '2H' || 'LIVE' => "${elapsed ?? ''}'",
    'HT' => 'İY',
    'ET' => "Uzatma ${elapsed ?? ''}'",
    'BT' => 'Ara',
    'P' => 'Penaltılar',
    'FT' => 'MS',
    'AET' => 'Uzt. sonu',
    'PEN' => 'Pen. sonu',
    'PST' => 'Ertelendi',
    'CANC' => 'İptal',
    'SUSP' || 'INT' => 'Durdu',
    'ABD' => 'Yarıda kaldı',
    _ => _hm(kickoff),
  };

  static String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static ProMatch? parse(Map r) {
    final k = DateTime.tryParse((r['kickoff'] ?? '').toString())?.toLocal();
    if (k == null) return null;
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return ProMatch(
      id: n(r['fixture_id']) ?? 0,
      leagueId: n(r['league_id']) ?? 0,
      leagueName: (r['league_name'] ?? '').toString(),
      kickoff: k,
      status: (r['status'] ?? 'NS').toString(),
      elapsed: n(r['elapsed']),
      homeId: n(r['home_id']),
      homeName: (r['home_name'] ?? '').toString(),
      awayId: n(r['away_id']),
      awayName: (r['away_name'] ?? '').toString(),
      homeGoals: n(r['home_goals']),
      awayGoals: n(r['away_goals']),
      events: [
        for (final e in (r['events'] as List? ?? const []))
          if (e is Map) ProEvent.parse(e),
      ],
      referee: (r['referee'] ?? '').toString(),
      venue: (r['venue'] ?? '').toString(),
      city: (r['city'] ?? '').toString(),
      round: (r['round'] ?? '').toString(),
    );
  }
}

/// Maç olayı: gol, kart, değişiklik, VAR.
class ProEvent {
  const ProEvent({
    required this.minute,
    required this.extra,
    required this.teamId,
    required this.type,
    required this.detail,
    required this.player,
    required this.assist,
  });

  final int minute;
  final int? extra;
  final int? teamId;
  final String type;
  final String detail;
  final String player;
  final String assist;

  String get minuteText =>
      extra == null || extra == 0 ? "$minute'" : "$minute+$extra'";

  static ProEvent parse(Map e) {
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return ProEvent(
      minute: n(e['m']) ?? 0,
      extra: n(e['x']),
      teamId: n(e['t']),
      type: (e['type'] ?? '').toString(),
      detail: (e['d'] ?? '').toString(),
      player: (e['p'] ?? '').toString(),
      assist: (e['a'] ?? '').toString(),
    );
  }
}

/// Bugünün maçları ve takım renkleri; oturumda önbellekli (ekran açılır
/// açılmaz son bilinen hâl çizilir).
class ProScores {
  ProScores._();

  static final today = ValueNotifier<List<ProMatch>?>(null);
  static Map<int, (Color, Color)> _colors = {};
  static DateTime? _loadedAt;

  /// Admin her zaman; diğerleri `pro_scores_enabled` açıkken.
  static bool visibleFor(AppSessionState s) =>
      s.isAdmin || AppSettings.proScoresEnabled.value;

  static (Color, Color) colorsOf(int? teamId) =>
      _colors[teamId] ?? (const Color(0xFF64748B), const Color(0xFF94A3B8));

  static Color? _hex(Object? v) {
    final s = (v ?? '').toString().replaceAll('#', '').trim();
    if (s.length != 6) return null;
    final x = int.tryParse(s, radix: 16);
    return x == null ? null : Color(0xFF000000 | x);
  }

  /// Bugünün (cihaz saatine göre) maçları; [force] değilse 50 sn içinde
  /// yeniden okunmaz.
  static Future<void> refresh({bool force = false}) async {
    final last = _loadedAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 50)) {
      return;
    }
    _loadedAt = DateTime.now();
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    try {
      final sb = Supabase.instance.client;
      final (rows, colors) = await (
        sb
            .from('pro_matches')
            .select()
            .gte('kickoff', start.toUtc().toIso8601String())
            .lt('kickoff', end.toUtc().toIso8601String())
            .order('kickoff'),
        _colors.isEmpty
            ? sb.from('pro_team_colors').select('team_id, c1, c2')
            : Future.value(const <Map<String, dynamic>>[]),
      ).wait;
      if (colors.isNotEmpty) {
        _colors = {
          for (final c in colors)
            if (_hex(c['c1']) != null)
              (c['team_id'] as num).toInt(): (
                _hex(c['c1'])!,
                _hex(c['c2']) ?? _hex(c['c1'])!,
              ),
        };
      }
      today.value = [for (final r in rows) ?ProMatch.parse(r)];
    } catch (_) {
      // Okunamazsa son bilinen hâl kalır.
    }
  }

  /// Canlı ya da yakında başlayacak maç varsa sık yenilenir.
  static bool get busy {
    final list = today.value ?? const <ProMatch>[];
    final now = DateTime.now();
    return list.any(
      (m) =>
          m.isLive ||
          (m.notStarted &&
              now.isAfter(m.kickoff.subtract(const Duration(minutes: 5))) &&
              now.isBefore(m.kickoff.add(const Duration(minutes: 130)))),
    );
  }
}

/// İki renkli takım noktası (logo yerine).
class ProTeamDot extends StatelessWidget {
  const ProTeamDot({super.key, required this.teamId, this.size = 12});

  final int? teamId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (a, b) = ProScores.colorsOf(teamId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [a, a, b, b],
          stops: const [0, 0.5, 0.5, 1],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
    );
  }
}

/// Ana sayfada sponsor şeridinin altında kayan skor şeridi. Bugün maç yoksa
/// hiç görünmez. Dokununca [ProScoresScreen].
class ProScoresTicker extends StatefulWidget {
  const ProScoresTicker({super.key});

  @override
  State<ProScoresTicker> createState() => _ProScoresTickerState();
}

class _ProScoresTickerState extends State<ProScoresTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ProScores.refresh();
    // Canlı maç varken dakikada bir, yoksa 10 dakikada bir.
    _timer = Timer.periodic(const Duration(minutes: 1), (t) {
      if (ProScores.busy || t.tick % 10 == 0) ProScores.refresh(force: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _item(ProMatch m) {
    const name = TextStyle(
      color: Colors.white,
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.only(right: 22),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ProTeamDot(teamId: m.homeId),
          const SizedBox(width: 5),
          Text(m.homeName, style: name),
          const SizedBox(width: 6),
          // Başlamamış maçta saat iki takımın ortasında.
          Text(
            m.notStarted ? m.statusText : m.scoreText,
            style: TextStyle(
              color: m.notStarted ? kAdminMuted : Colors.white,
              fontSize: m.notStarted ? 12 : 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 6),
          Text(m.awayName, style: name),
          const SizedBox(width: 5),
          ProTeamDot(teamId: m.awayId),
          if (!m.notStarted) ...[
            const SizedBox(width: 6),
            Text(
              m.statusText,
              style: TextStyle(
                color: m.isLive ? const Color(0xFFF87171) : kAdminMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<ProMatch>?>(
      valueListenable: ProScores.today,
      builder: (context, list, _) {
        if (list == null || list.isEmpty) return const SizedBox.shrink();
        // Canlılar önde.
        final sorted = [...list]
          ..sort((a, b) {
            if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
            return a.kickoff.compareTo(b.kickoff);
          });
        final live = sorted.any((m) => m.isLive);
        return Material(
          color: const Color(0xFF0F172A),
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: 'ProScoresScreen'),
                builder: (_) => const ProScoresScreen(),
              ),
            ),
            child: Container(
              height: 34,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    height: double.infinity,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    color: live ? const Color(0xFFDC2626) : kAdminAccent,
                    child: Text(
                      live ? 'CANLI' : 'BUGÜN',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _Marquee(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 14),
                          for (final m in sorted) _item(m),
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
}

/// İçerik sığmıyorsa sola doğru sürekli kayar (iki kopya yan yana).
class _Marquee extends StatefulWidget {
  const _Marquee({required this.child});

  final Widget child;

  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _first = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// Saniyede kayma (piksel).
  static const _speed = 38.0;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (!_scroll.hasClients || dt <= 0 || dt > 0.5) return;
    final w = _first.currentContext?.size?.width ?? 0;
    final view = _scroll.position.viewportDimension;
    if (w <= view) {
      if (_scroll.offset != 0) _scroll.jumpTo(0);
      return;
    }
    var x = _scroll.offset + _speed * dt;
    if (x >= w) x -= w;
    _scroll.jumpTo(x);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: widget.child,
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        children: [
          KeyedSubtree(key: _first, child: widget.child),
          widget.child,
        ],
      ),
    );
  }
}

/// Bugünün maçları; maça dokununca olaylar (gol, kart, değişiklik).
class ProScoresScreen extends StatefulWidget {
  const ProScoresScreen({super.key});

  @override
  State<ProScoresScreen> createState() => _ProScoresScreenState();
}

class _ProScoresScreenState extends State<ProScoresScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ProScores.refresh(force: true);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ProScores.busy) ProScores.refresh(force: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _row(ProMatch m) {
    const name = TextStyle(
      color: Colors.white,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'ProMatchDetailScreen'),
          builder: (_) => ProMatchDetailScreen(match: m),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      m.homeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: name,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ProTeamDot(teamId: m.homeId, size: 14),
                ],
              ),
            ),
            SizedBox(
              width: 76,
              child: Column(
                children: [
                  Text(
                    m.notStarted ? m.statusText : m.scoreText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (!m.notStarted)
                    Text(
                      m.statusText,
                      style: TextStyle(
                        color: m.isLive ? const Color(0xFFF87171) : kAdminMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  ProTeamDot(teamId: m.awayId, size: 14),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      m.awayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: name,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    return AdminPageScaffold(
      title: 'Profesyonel Ligler',
      actions: [
        if (ProStandings.visibleFor(session))
          AdminBarAction(
            icon: Icons.leaderboard_rounded,
            tooltip: 'Puan Durumu',
            onPressed: () => ProStandingsScreen.open(context),
          ),
      ],
      body: ValueListenableBuilder<List<ProMatch>?>(
        valueListenable: ProScores.today,
        builder: (context, list, _) {
          final matches = list ?? const <ProMatch>[];
          // Türkiye ligleri önce, sonra büyük 5 lig (bilinmeyen sona).
          const order = [203, 204, 206, 2, 3, 848, 39, 140, 135, 78, 61];
          int rank(int id) {
            final i = order.indexOf(id);
            return i < 0 ? order.length : i;
          }

          final sorted = [...matches]
            ..sort((a, b) {
              final c = rank(a.leagueId).compareTo(rank(b.leagueId));
              return c != 0 ? c : a.kickoff.compareTo(b.kickoff);
            });
          final byLeague = <String, List<ProMatch>>{};
          for (final m in sorted) {
            (byLeague[m.leagueName] ??= []).add(m);
          }
          return RefreshIndicator(
            color: kAdminAccent,
            onRefresh: () => ProScores.refresh(force: true),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, kAdminFabClearance),
              children: [
                if (list != null && matches.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Text(
                      'Bugün maç yok.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kAdminMuted),
                    ),
                  ),
                for (final e in byLeague.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                    child: Text(
                      '${e.key.trUpper} · BUGÜN',
                      style: const TextStyle(
                        color: kAdminMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < e.value.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          _row(e.value[i]),
                        ],
                      ],
                    ),
                  ),
                ],
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    'Skorlar maç sırasında birkaç dakikada bir güncellenir. '
                    'Maça dokununca olaylar, kadrolar ve istatistikler açılır.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
