import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/service_locator.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../match/widgets/match_highlights_section.dart';
import 'clip_reels_screen.dart';

/// Gol videosu onayı (Maç Masası › Onaylar, 2026-12-27).
/// Onay bekleyen gol kesiti olan maçlar; dokununca maçın Gol Kesitleri
/// sayfası açılır (izle / onayla / kesiti kaydır). Üstte "Sırayla İzle ve
/// Onayla": hepsi Reels tipi tam ekranda (2026-12-31).
class GoalClipPendingScreen extends StatefulWidget {
  const GoalClipPendingScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'GoalClipPendingScreen'),
          builder: (_) => GoalClipPendingScreen(leagueId: leagueId),
        ),
      );

  /// Sayaç: onay bekleyen gol kesiti sayısı. [withUnsure] (admin): Belirsiz
  /// işaretlenenler de (maç özeti onları da bekler, admin karar verir).
  static Future<int> pendingCount(
    String leagueId, {
    bool withUnsure = false,
  }) async {
    final r = await Supabase.instance.client.rpc(
      'goal_clips_pending',
      params: {'p_league': leagueId},
    );
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    var total = 0;
    for (final e in (r as List? ?? const [])) {
      final m = e as Map;
      total += n(m['pending']) + (withUnsure ? n(m['unsure']) : 0);
    }
    return total;
  }

  @override
  State<GoalClipPendingScreen> createState() => _GoalClipPendingScreenState();
}

class _GoalClipPendingScreenState extends State<GoalClipPendingScreen> {
  static const _line = Color(0xFF2B3A57);

  SupabaseClient get _sb => Supabase.instance.client;

  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc(
        'goal_clips_pending',
        params: {'p_league': widget.leagueId},
      );
      if (!mounted) return;
      setState(() {
        _items = [
          for (final e in (r as List? ?? const []))
            Map<String, dynamic>.from(e as Map),
        ];
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Liste yüklenemedi. Aşağı çekerek yenileyin.';
        });
      }
    }
  }

  int _n(Map m, String k) {
    final v = m[k];
    return v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  }

  Future<void> _open(Map<String, dynamic> row) async {
    final id = '${row['match_id']}';
    if (_opening != null) return;
    setState(() => _opening = id);
    try {
      final m = await ServiceLocator.matchService.watchMatch(id).first;
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MatchHighlightReviewPage(
            match: m,
            homeName: '${row['home'] ?? ''}',
            awayName: '${row['away'] ?? ''}',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Maç açılamadı. Tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
    await _load();
  }

  String _date(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    if (d == null) return '';
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  Widget _row(Map<String, dynamic> m) {
    final id = '${m['match_id']}';
    return InkWell(
      onTap: () => _open(m),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${m['home']} ${m['home_score'] ?? ''}-'
                    '${m['away_score'] ?? ''} ${m['away']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      _date(m['match_date']),
                      if (_n(m, 'unsure') > 0) '${_n(m, 'unsure')} belirsiz',
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (_opening == id)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                '${_n(m, 'pending')} gol',
                style: const TextStyle(
                  color: kAdminAmber,
                  fontWeight: FontWeight.w800,
                ),
              ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white54),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Gol Videosu Onayı',
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: kAdminMuted),
                      ),
                    )
                  else if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Onay bekleyen gol videosu yok.',
                        style: TextStyle(color: kAdminMuted),
                      ),
                    )
                  else ...[
                    if (_items.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                        child: SizedBox(
                          height: 54,
                          child: FilledButton.icon(
                            onPressed: () async {
                              await ClipReelsScreen.openLeague(
                                context,
                                leagueId: widget.leagueId,
                                kind: ClipReelKind.goal,
                              );
                              if (mounted) _load();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: kAdminAccent,
                              foregroundColor: kAdminOnAccent,
                            ),
                            icon: const Icon(
                              Icons.smart_display_rounded,
                              size: 24,
                            ),
                            label: Text(
                              'Sırayla İzle ve Onayla (${_items.fold<int>(0, (a, m) => a + _n(m, 'pending'))})',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    for (final m in _items) _row(m),
                  ],
                ],
              ),
      ),
    );
  }
}
