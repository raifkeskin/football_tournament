import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/widgets/team_crest.dart';
import '../../../core/widgets/youtube_player_page.dart'
    show SummaryClip, openYoutubeSummaries;
import '../../auth/signup_gate.dart';
import '../../home/widgets/home_section_header.dart';
import '../summary/summary_share.dart';

/// Turnuvanın son günlerdeki onaylı maç özetleri (week_summaries RPC).
class WeekSummary {
  const WeekSummary({
    required this.matchId,
    required this.groupId,
    required this.clip,
  });

  final String matchId;
  final String groupId;
  final SummaryClip clip;

  static WeekSummary? fromMap(Map<String, dynamic> m) {
    String s(Object? v) => (v ?? '').toString().trim();
    final yt = s(m['youtube_id']);
    if (yt.isEmpty) return null;
    return WeekSummary(
      matchId: s(m['match_id']),
      groupId: s(m['group_id']),
      clip: SummaryClip(
        videoId: yt,
        matchId: s(m['match_id']),
        durationSec: (m['duration_sec'] as num?)?.toDouble() ?? 0,
        home: s(m['home']),
        away: s(m['away']),
        homeLogo: s(m['home_logo']),
        awayLogo: s(m['away_logo']),
      ),
    );
  }
}

abstract final class WeekSummariesService {
  static final Map<String, List<WeekSummary>> _cache = {};
  static Set<String>? _seen;
  static const _kSeen = 'summary_seen';

  /// İzlenen özet değişti (halka griye döner).
  static final changes = ValueNotifier<int>(0);

  static List<WeekSummary>? cached(String leagueId) => _cache[leagueId];

  static Future<List<WeekSummary>> fetch(String leagueId) async {
    final res = await Supabase.instance.client.rpc(
      'week_summaries',
      params: {'p_league_id': leagueId},
    );
    final list = [
      for (final r in (res as List? ?? const []))
        WeekSummary.fromMap(Map<String, dynamic>.from(r as Map)),
    ].whereType<WeekSummary>().toList();
    _cache[leagueId] = list;
    return list;
  }

  static Future<Set<String>> seen() async {
    if (_seen != null) return _seen!;
    try {
      final p = await SharedPreferences.getInstance();
      _seen = (p.getStringList(_kSeen) ?? const []).toSet();
    } catch (_) {
      _seen = <String>{};
    }
    return _seen!;
  }

  static Future<void> markSeen(String matchId) async {
    final s = await seen();
    if (!s.add(matchId)) return;
    changes.value++;
    try {
      final p = await SharedPreferences.getInstance();
      final list = s.toList();
      await p.setStringList(
        _kSeen,
        list.length > 200 ? list.sublist(list.length - 200) : list,
      );
    } catch (_) {}
  }
}

/// Ana sayfa: "MAÇ ÖZETLERİ" kartı. Her halka bir maçın özeti (iki arma;
/// skor ve süre yok). İzlenmemiş halka altın-yeşil, izlenen gri. Dokununca
/// özetler yatay tam ekranda o maçtan başlayarak art arda oynar. Özet yoksa
/// hiç çizilmez.
class WeekSummariesCard extends StatefulWidget {
  const WeekSummariesCard({super.key, required this.leagueId, this.groupIds});

  final String leagueId;

  /// Seçili bölgenin grupları (grupsuz maç her zaman); null: süzme yok.
  final Set<String>? groupIds;

  @override
  State<WeekSummariesCard> createState() => _WeekSummariesCardState();
}

class _WeekSummariesCardState extends State<WeekSummariesCard> {
  List<WeekSummary>? _list;
  Set<String> _seen = const {};

  @override
  void initState() {
    super.initState();
    _list = WeekSummariesService.cached(widget.leagueId);
    WeekSummariesService.changes.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(WeekSummariesCard old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      _list = WeekSummariesService.cached(widget.leagueId);
      _load();
    }
  }

  @override
  void dispose() {
    WeekSummariesService.changes.removeListener(_changed);
    super.dispose();
  }

  Future<void> _changed() async {
    final s = await WeekSummariesService.seen();
    if (mounted) setState(() => _seen = Set.of(s));
  }

  Future<void> _load() async {
    try {
      final (list, seen) = await (
        WeekSummariesService.fetch(widget.leagueId),
        WeekSummariesService.seen(),
      ).wait;
      if (mounted) {
        setState(() {
          _list = list;
          _seen = Set.of(seen);
        });
      }
    } catch (_) {
      // Kart gizli kalır.
    }
  }

  Future<void> _open(List<WeekSummary> list, int i) async {
    if (await signupGate(context, kind: GateKind.video)) return;
    if (!mounted) return;
    await openYoutubeSummaries(
      context,
      clips: [for (final s in list) s.clip],
      initial: i,
      onPlay: (k) => WeekSummariesService.markSeen(list[k].matchId),
      onShare: (k) => shareMatchSummary(context, list[k].matchId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final only = widget.groupIds;
    final list = only == null
        ? _list
        : _list
              ?.where((s) => s.groupId.isEmpty || only.contains(s.groupId))
              .toList();
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeSectionHeader(
            topGap: 6,
            title: 'MAÇ ÖZETLERİ',
            action: '${list.length} özet',
            onTap: () => _open(list, 0),
          ),
          SizedBox(
            height: _SummaryRing.size,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _SummaryRing(
                clip: list[i].clip,
                fresh: !_seen.contains(list[i].matchId),
                onTap: () => _open(list, i),
              ),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _SummaryRing extends StatelessWidget {
  const _SummaryRing({
    required this.clip,
    required this.fresh,
    required this.onTap,
  });

  final SummaryClip clip;
  final bool fresh;
  final VoidCallback onTap;

  static const size = 68.0;
  static const _gold = Color(0xFFE2B845);
  static const _green = Color(0xFF34D399);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${clip.home} – ${clip.away} maç özeti',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: fresh
                ? const SweepGradient(colors: [_gold, _green, _gold])
                : null,
            color: fresh ? null : const Color(0xFF334155),
          ),
          child: Container(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF0F172A),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 7,
                  top: 9,
                  child: TeamCrest(
                    name: clip.home,
                    logoUrl: clip.homeLogo,
                    size: 30,
                  ),
                ),
                Positioned(
                  right: 7,
                  bottom: 9,
                  child: TeamCrest(
                    name: clip.away,
                    logoUrl: clip.awayLogo,
                    size: 30,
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
