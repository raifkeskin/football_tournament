import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_page.dart';
import '../../core/widgets/mp4_clip_page.dart';

/// Maç özeti onayı (Yönetim Paneli › Bekleyen Onaylar). Mac özeti hazırlar,
/// onay bekler (kullanıcıya görünmez). Yetkili (admin, kurucu başkan, bölge
/// sorumlusu) izler; sorun yoksa onaylar. Çıkarılacak önemli an varsa seçip
/// yeniden oluşturur: an reddedilir, Mac ~6 dk'da özeti yeniden hazırlar ve
/// yine onaya düşer. Goller çıkarılamaz.
class MatchSummaryReviewScreen extends StatefulWidget {
  const MatchSummaryReviewScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'MatchSummaryReviewScreen'),
          builder: (_) => MatchSummaryReviewScreen(leagueId: leagueId),
        ),
      );

  /// Yönetim Paneli sayacı: onay bekleyen özet sayısı.
  static Future<int> pendingCount(String leagueId) async {
    final r = await Supabase.instance.client.rpc(
      'match_summaries_pending',
      params: {'p_league': leagueId},
    );
    return [
      for (final e in (r as List? ?? const []))
        if ((e as Map)['status'] == 'pending') e,
    ].length;
  }

  @override
  State<MatchSummaryReviewScreen> createState() =>
      _MatchSummaryReviewScreenState();
}

class _MatchSummaryReviewScreenState extends State<MatchSummaryReviewScreen> {
  static const _line = Color(0xFF2B3A57);
  static const _mid = Color(0xFF94A3B8);

  SupabaseClient get _sb => Supabase.instance.client;

  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  /// Maç → çıkarılmak üzere seçilen an kimlikleri.
  final Map<String, Set<String>> _remove = {};
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc(
        'match_summaries_pending',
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

  String _dur(dynamic v) {
    final s = (v is num ? v : num.tryParse('$v') ?? 0).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  String _title(Map<String, dynamic> m) =>
      '${m['home']} ${m['home_score'] ?? ''}-${m['away_score'] ?? ''} ${m['away']}';

  Future<void> _approve(Map<String, dynamic> m) async {
    final id = '${m['match_id']}';
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Özeti Onayla',
      message:
          '${_title(m)} maç özeti onaylanacak. YouTube kanalı hazır olunca '
          'yüklenip uygulamada gösterilecek.',
      confirmLabel: 'Onayla',
      destructive: false,
      icon: Icons.check_circle_outline_rounded,
      cancelLabel: 'Vazgeç',
    );
    if (!ok) return;
    await _call(id, 'match_summary_approve', {
      'p_match': id,
    }, 'Özet onaylandı.');
  }

  Future<void> _regenerate(Map<String, dynamic> m) async {
    final id = '${m['match_id']}';
    final ids = _remove[id] ?? const <String>{};
    if (ids.isEmpty) return;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Yeniden Oluştur',
      message:
          'Seçilen ${ids.length} an önemli anlardan da çıkarılacak (reddedilir) '
          've özet yeniden hazırlanacak (~6 dk). Hazır olunca yine onaya düşer.',
      confirmLabel: 'Yeniden Oluştur',
      destructive: true,
      icon: Icons.refresh_rounded,
      cancelLabel: 'Vazgeç',
    );
    if (!ok) return;
    await _call(id, 'match_summary_regenerate', {
      'p_match': id,
      'p_exclude': ids.toList(),
    }, 'Özet yeniden hazırlanıyor.');
    _remove.remove(id);
  }

  Future<void> _call(
    String id,
    String fn,
    Map<String, dynamic> params,
    String done,
  ) async {
    setState(() => _busy.add(id));
    try {
      await _sb.rpc(fn, params: params);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(done)));
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Bağlantı hatası. Tekrar deneyin.')),
          );
      }
    }
    if (mounted) setState(() => _busy.remove(id));
    await _load();
  }

  Widget _logo(dynamic url) {
    final u = (url ?? '').toString();
    if (u.isEmpty) return const SizedBox(width: 32, height: 32);
    return Image.network(
      u,
      width: 32,
      height: 32,
      errorBuilder: (_, _, _) => const SizedBox(width: 32, height: 32),
    );
  }

  Color _tagColor(String t) => switch (t) {
    'GOL' => const Color(0xFFF5B700),
    'KURTARIŞ' => const Color(0xFF38BDF8),
    'DİREK' => const Color(0xFFFB923C),
    'KIRMIZI KART' => const Color(0xFFEF4444),
    _ => const Color(0xFF94A3B8),
  };

  Widget _summary(Map<String, dynamic> m) {
    final id = '${m['match_id']}';
    final status = '${m['status']}';
    final video = (m['video_url'] ?? '').toString();
    final err = (m['error'] ?? '').toString();
    final busy = _busy.contains(id);
    final sel = _remove.putIfAbsent(id, () => <String>{});
    final items = [
      for (final e in (m['items'] as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
    final regenerating = status == 'regenerate';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _logo(m['home_logo']),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _title(m),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _logo(m['away_logo']),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            regenerating
                ? 'Yeniden hazırlanıyor (~6 dk). Hazır olunca bildirim gelir.'
                : '${_dur(m['duration_sec'])} · ${items.where((e) => e['tur'] == 'GOL').length} gol · '
                      '${items.where((e) => e['tur'] != 'GOL').length} önemli an',
            style: TextStyle(
              color: regenerating ? kAdminAccent : _mid,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (err.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              err,
              style: const TextStyle(color: Color(0xFFEF4444), fontSize: 13),
            ),
          ],
          if (!regenerating && video.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Mp4ClipPage(url: video, title: _title(m)),
                ),
              ),
              icon: const Icon(Icons.play_circle_outline_rounded),
              label: const Text('Özeti İzle'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kAdminAccent,
                side: BorderSide(color: kAdminAccent),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
          if (!regenerating && items.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'ÖZETTEKİLER · çıkarmak istediğiniz anı işaretleyin',
              style: TextStyle(
                color: _mid,
                fontSize: 11.5,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w800,
              ),
            ),
            for (final e in items) _itemRow(e, sel),
          ],
          if (!regenerating) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (sel.isNotEmpty)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : () => _regenerate(m),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFEF4444)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        'Seçilenleri Çıkar ve Yeniden Oluştur (${sel.length})',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: FilledButton(
                      onPressed: busy || video.isEmpty
                          ? null
                          : () => _approve(m),
                      style: FilledButton.styleFrom(
                        backgroundColor: kAdminAccent,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Onayla'),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemRow(Map<String, dynamic> e, Set<String> sel) {
    final tur = '${e['tur']}';
    final ids = [for (final x in (e['ids'] as List? ?? const [])) '$x'];
    final removable = tur != 'GOL' && ids.isNotEmpty;
    final on = removable && ids.every(sel.contains);
    final skor = (e['skor'] ?? '').toString();
    return InkWell(
      onTap: removable
          ? () => setState(() {
              if (on) {
                sel.removeAll(ids);
              } else {
                sel.addAll(ids);
              }
            })
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            SizedBox(
              width: 38,
              child: Text(
                "${e['dk'] ?? ''}'",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: _tagColor(tur),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                tur,
                style: TextStyle(
                  color: tur == 'KIRMIZI KART'
                      ? Colors.white
                      : const Color(0xFF0B1220),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                [
                  (e['yazi'] ?? '').toString(),
                  if (skor.isNotEmpty) '($skor)',
                ].where((s) => s.isNotEmpty).join(' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: on ? _mid : Colors.white,
                  fontSize: 14,
                  decoration: on ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (removable)
              Icon(
                on ? Icons.remove_circle_rounded : Icons.remove_circle_outline,
                color: on ? const Color(0xFFEF4444) : _mid,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Maç Özeti Onayı',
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
                      child: Text(_error!, style: const TextStyle(color: _mid)),
                    )
                  else if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Onay bekleyen maç özeti yok.',
                        style: TextStyle(color: _mid),
                      ),
                    )
                  else
                    for (final m in _items) _summary(m),
                ],
              ),
      ),
    );
  }
}
