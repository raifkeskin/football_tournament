import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/service_locator.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../match/moments/key_moment_widgets.dart';
import 'clip_reels_screen.dart';

/// Önemli an onayı (Yönetim Paneli › Bekleyen Onaylar, 2026-12-26).
/// Onay bekleyen anı olan maçlar; dokununca maçın an onay sayfası açılır
/// (İzle'de karar video ekranında verilir, sıradaki an kendiliğinden gelir).
/// Üstte model doğruluğu: elle verilen son 50 kararda puan seviyesine göre
/// onay oranı. 2026-12-31: emin anlar otomatik; üstte "Sırayla İzle ve
/// Onayla" (Reels tipi tam ekran).
class KeyMomentPendingScreen extends StatefulWidget {
  const KeyMomentPendingScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'KeyMomentPendingScreen'),
          builder: (_) => KeyMomentPendingScreen(leagueId: leagueId),
        ),
      );

  /// Yönetim Paneli sayacı: onay bekleyen an sayısı (Belirsiz hariç).
  static Future<int> pendingCount(String leagueId) async {
    final r = await Supabase.instance.client.rpc(
      'key_moments_pending',
      params: {'p_league': leagueId},
    );
    var n = 0;
    for (final e in (r as List? ?? const [])) {
      final v = (e as Map)['pending'];
      n += v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    }
    return n;
  }

  @override
  State<KeyMomentPendingScreen> createState() => _KeyMomentPendingScreenState();
}

class _KeyMomentPendingScreenState extends State<KeyMomentPendingScreen> {
  static const _line = Color(0xFF2B3A57);

  SupabaseClient get _sb => Supabase.instance.client;

  List<Map<String, dynamic>> _items = const [];
  Map<String, dynamic>? _accuracy;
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
      final r = await Future.wait([
        _sb.rpc('key_moments_pending', params: {'p_league': widget.leagueId}),
        _sb
            .rpc('key_moments_model_accuracy', params: {'p_limit': 50})
            .catchError((Object _) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _items = [
          for (final e in (r[0] as List? ?? const []))
            Map<String, dynamic>.from(e as Map),
        ];
        _accuracy = r[1] is Map ? Map<String, dynamic>.from(r[1] as Map) : null;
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
          builder: (_) => KeyMomentReviewPage(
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

  /// Model doğruluğu: seviye başına onaylanan / karar verilen.
  Widget _accuracyBox() {
    final a = _accuracy;
    if (a == null || _n(a, 'n') == 0) return const SizedBox.shrink();
    Widget line(String label, String key, Color color) {
      final all = _n(a, key);
      final ok = _n(a, '${key}_onay');
      final pct = all == 0 ? null : (ok * 100 / all).round();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ),
            Text(
              pct == null ? '—' : '%$pct',
              style: TextStyle(
                color: pct != null && pct >= 90 ? color : Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            SizedBox(
              width: 64,
              child: Text(
                '$ok / $all',
                textAlign: TextAlign.right,
                style: const TextStyle(color: kAdminMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'MODEL DOĞRULUĞU · SON ${_n(a, 'n')} KARAR',
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          line('Yüksek', 'yuksek', const Color(0xFF22C55E)),
          line('Orta', 'orta', kAdminAmber),
          line('Düşük', 'dusuk', const Color(0xFFF87171)),
          const SizedBox(height: 6),
          const Text(
            'Onaylanan / karar verilen. Emin olunan anlar (güçlü spiker '
            'sözü + kale görünür) video hazır olunca kendiliğinden yayına '
            'girer; diğerleri onay bekler.',
            style: TextStyle(color: kAdminMuted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _row(Map<String, dynamic> m) {
    final id = '${m['match_id']}';
    final pending = _n(m, 'pending');
    final unsure = _n(m, 'unsure');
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
                      if (unsure > 0) '$unsure belirsiz',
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
                '$pending an',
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
      title: 'Önemli An Onayı',
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  _accuracyBox(),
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
                        'Onay bekleyen önemli an yok.',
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
                                kind: ClipReelKind.moment,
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
