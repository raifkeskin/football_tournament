import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/services/service_locator.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'clip_reels_screen.dart';
import 'match_summary_review_screen.dart';

/// Maç özeti hazırlığı (2026-12-31, kullanıcı).
///
/// Maç bitince özet bilgisayarda kendiliğinden hazırlanır; ama gol videosu
/// eksikse, onay bekleyen gol ya da oylanmamış önemli an varsa beklenir.
/// Bu durumda Yönetim Paneli / Maç Masası'nda "Özeti Hazırla" bu pencereyi
/// açar: neyin eksik olduğu, "Eksik Golü Bul" (bilgisayar yalnız eksik golün
/// önceki ve sonraki gol arasındaki bölümünü tarar; bulunan gol onaya düşer),
/// onay kısayolları ve yayın kaynaklı sorunda "Yine De Hazırla".

/// Turnuvanın son günlerde biten, yayını taranmış bir maçının özet durumu
/// (match_summary_waiting satırı).
class SummaryWaiting {
  SummaryWaiting(this.raw);

  final Map<String, dynamic> raw;

  static int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  String get matchId => '${raw['match_id']}';
  String get home => '${raw['home'] ?? ''}';
  String get away => '${raw['away'] ?? ''}';
  int get goals => _n(raw['goals']);
  int get missing => _n(raw['missing']);
  int get goalsPending => _n(raw['goals_pending']);
  int get momentsPending => _n(raw['moments_pending']);
  String? get summary => raw['summary'] as String?;
  bool get stream => raw['stream'] == true;
  bool get finding => raw['finding'] == true;
  bool get forced => raw['force_at'] != null;

  bool get _open => summary == null || summary == 'regenerate';

  /// Yetkilinin bir şey yapması gereken maç: özet henüz yok ve eksik /
  /// onaysız gol ya da oylanmamış an var ("Yine De Hazırla" seçilmediyse).
  bool get needsAction =>
      _open &&
      !forced &&
      (missing > 0 || goalsPending > 0 || momentsPending > 0);

  String get issueText => [
    if (missing > 0) '$missing gol videosu eksik',
    if (goalsPending > 0) '$goalsPending gol onay bekliyor',
    if (momentsPending > 0) '$momentsPending an oylanmadı',
  ].join(' · ');

  static Future<List<SummaryWaiting>> fetch(String leagueId) async {
    final r = await Supabase.instance.client.rpc(
      'match_summary_waiting',
      params: {'p_league': leagueId},
    );
    return [
      for (final e in (r as List? ?? const []))
        if (e is Map) SummaryWaiting(Map<String, dynamic>.from(e)),
    ];
  }
}

/// Özet penceresi; bir şey değiştiyse (istek, onay) true döner.
Future<bool> showSummaryPrepSheet(
  BuildContext context, {
  required String matchId,
  required String leagueId,
  required String home,
  required String away,
}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: const Color(0xFF13203A),
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _SummaryPrepSheet(
      matchId: matchId,
      leagueId: leagueId,
      home: home,
      away: away,
    ),
  );
  return r ?? false;
}

class _SummaryPrepSheet extends StatefulWidget {
  const _SummaryPrepSheet({
    required this.matchId,
    required this.leagueId,
    required this.home,
    required this.away,
  });

  final String matchId;
  final String leagueId;
  final String home;
  final String away;

  @override
  State<_SummaryPrepSheet> createState() => _SummaryPrepSheetState();
}

class _SummaryPrepSheetState extends State<_SummaryPrepSheet> {
  static const _line = Color(0xFF2B3A57);
  static const _mid = kAdminMuted;
  static const _amber = kAdminAmber;
  static const _red = kAdminDanger;

  SupabaseClient get _sb => Supabase.instance.client;

  Map<String, dynamic>? _s;
  String? _error;
  bool _busy = false;
  bool _changed = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc(
        'match_summary_state',
        params: {'p_match': widget.matchId},
      );
      if (!mounted) return;
      setState(() {
        _s = r is Map ? Map<String, dynamic>.from(r) : null;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorText(e));
    }
    // Arama sürerken (bilgisayar birkaç dakikada bitirir) kendiliğinden yenilenir.
    _poll?.cancel();
    if (mounted && (_finding || _summary?['status'] == 'regenerate')) {
      _poll = Timer(const Duration(seconds: 10), _load);
    }
  }

  static int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  List<Map<String, dynamic>> get _goals => [
    for (final e in (_s?['goals'] as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];
  Map<String, dynamic>? get _summary =>
      (_s?['summary'] as Map?)?.cast<String, dynamic>();
  Map<String, dynamic>? get _request =>
      (_s?['request'] as Map?)?.cast<String, dynamic>();

  int get _missing => _goals.where((g) => g['clip'] == null).length;
  int get _goalsWaiting => _goals
      .where((g) => g['clip'] == 'pending' || g['clip'] == 'unsure')
      .length;
  int get _momentsPending => _n(_s?['moments_pending']);
  bool get _stream => _s?['stream'] == true;
  bool get _approved => _summary?['status'] == 'approved';

  bool get _finding {
    final r = _request;
    if (r == null || r['find_requested_at'] == null) return false;
    final req = DateTime.tryParse('${r['find_requested_at']}');
    final fin = DateTime.tryParse('${r['find_finished_at'] ?? ''}');
    return fin == null || (req != null && fin.isBefore(req));
  }

  bool get _forced => _request?['force_at'] != null;

  List<Map<String, dynamic>> get _findResult => _finding
      ? const []
      : [
          for (final e in (_request?['find_result'] as List? ?? const []))
            if (e is Map) Map<String, dynamic>.from(e),
        ];

  bool get _blocked => _missing > 0 || _goalsWaiting > 0 || _momentsPending > 0;

  String _minute(Map g) {
    final a = _n(g['added']);
    return a > 0 ? "${g['minute']}+$a'" : "${g['minute']}'";
  }

  Future<void> _rpc(String fn, String okText) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _sb.rpc(fn, params: {'p_match': widget.matchId});
      _changed = true;
      messenger.showSnackBar(SnackBar(content: Text(okText)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyErrorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _findMissing() => _rpc(
    'match_summary_find_missing',
    'Eksik gol aranıyor; bilgisayar birkaç dakika içinde bitirir.',
  );

  Future<void> _prepareAnyway() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Yine De Hazırla',
      message:
          'Onay bekleyen ya da videosu olmayan goller ve oylanmamış önemli '
          'anlar özete girmez; özet eldeki onaylı videolarla hazırlanır. '
          'Skor yine doğru yazılır. Hazırlanan özet onayınıza gelir.',
      confirmLabel: 'Yine De Hazırla',
      destructive: false,
      icon: Icons.movie_filter_outlined,
      cancelLabel: 'Vazgeç',
    );
    if (!ok || !mounted) return;
    await _rpc(
      'match_summary_prepare_anyway',
      'Özet eldeki onaylı videolarla hazırlanacak.',
    );
  }

  Future<void> _openReels(ClipReelKind kind) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final m = await ServiceLocator.matchService
          .watchMatch(widget.matchId)
          .first;
      if (!mounted) return;
      await ClipReelsScreen.openMatch(
        context,
        match: m,
        homeName: widget.home,
        awayName: widget.away,
        kind: kind,
      );
      _changed = true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Maç açılamadı. Tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _openSummary() async {
    await MatchSummaryReviewScreen.open(context, widget.leagueId);
    _changed = true;
    await _load();
  }

  // --- görünüm --------------------------------------------------------------

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
    child: Text(
      t,
      style: const TextStyle(
        color: _mid,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );

  Widget _row(
    String state,
    String text, {
    String? sub,
    String? right,
    Widget? lead,
  }) {
    final (mark, color) = switch (state) {
      'ok' => ('✓', AppAccent.light),
      'warn' => ('!', _amber),
      'bad' => ('✗', _red),
      _ => ('○', _mid),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            child:
                lead ??
                Text(
                  mark,
                  style: TextStyle(color: color, fontWeight: FontWeight.w900),
                ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: text,
                children: [
                  if (sub != null && sub.isNotEmpty)
                    TextSpan(
                      text: '\n$sub',
                      style: const TextStyle(color: _mid, fontSize: 12.5),
                    ),
                ],
              ),
              style: const TextStyle(color: Colors.white, fontSize: 14.5),
            ),
          ),
          if (right != null) ...[
            const SizedBox(width: 8),
            Text(
              right,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _button(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    bool primary = true,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SizedBox(
      height: 50,
      child: primary
          ? FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              onPressed: _busy ? null : onTap,
              icon: Icon(icon),
              label: Text(
                label,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          : OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: _line, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              onPressed: _busy ? null : onTap,
              icon: Icon(icon),
              label: Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
    ),
  );

  Widget _summaryRow() {
    final s = _summary;
    final st = s?['status'] as String?;
    final err = (s?['error'] as String?)?.trim();
    if (st == 'approved') {
      return s?['youtube'] == true
          ? _row('ok', 'Özet yayında')
          : _row('ok', 'Özet onaylandı', sub: 'Uygulamaya yükleniyor.');
    }
    if (st == 'pending') {
      return err != null && err.isNotEmpty
          ? _row('bad', 'Özet hazırlanamadı', sub: err)
          : _row('warn', 'Özet onay bekliyor');
    }
    if (st == 'regenerate' || (_forced && st == null)) {
      return _row(
        'none',
        'Özet hazırlanıyor',
        sub: _forced ? 'Eldeki onaylı videolarla.' : null,
      );
    }
    if (_s?['scan'] == null) {
      return _row(
        'bad',
        'Maçın yayın kaydı taranmadı',
        sub: 'Yayın linki yoksa özet hazırlanamaz.',
      );
    }
    if (_blocked) {
      return _row(
        'warn',
        'Özet bekliyor',
        sub:
            'Eksik ya da onaysız gol, oylanmamış önemli an varken özet '
            'kendiliğinden hazırlanmaz.',
      );
    }
    return _row(
      'none',
      'Özet kendiliğinden hazırlanacak',
      sub: 'Bilgisayar birkaç dakika içinde hazırlar, onayınıza gelir.',
    );
  }

  List<Widget> _goalRows() => [
    for (final g in _goals)
      switch (g['clip'] as String?) {
        'approved' => _row(
          'ok',
          '${_minute(g)} ${g['player'] ?? 'Gol'}',
          sub: g['team'] as String?,
          right: 'Videolu',
        ),
        'pending' => _row(
          'warn',
          '${_minute(g)} ${g['player'] ?? 'Gol'}',
          sub: g['team'] as String?,
          right: 'Onay bekliyor',
        ),
        'unsure' => _row(
          'warn',
          '${_minute(g)} ${g['player'] ?? 'Gol'}',
          sub: g['team'] as String?,
          right: 'Belirsiz',
        ),
        _ => _row(
          'bad',
          '${_minute(g)} ${g['player'] ?? 'Gol'}',
          sub: g['team'] as String?,
          right: 'Video yok',
        ),
      },
  ];

  List<Widget> _findRows() {
    if (_finding) {
      return [
        _row(
          'none',
          'Eksik gol aranıyor…',
          sub:
              'Bilgisayar yalnız önceki ve sonraki gol arasındaki bölümü '
              'tarar; birkaç dakika sürer.',
          lead: const Padding(
            padding: EdgeInsets.only(top: 2),
            child: SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ];
    }
    final res = _findResult;
    if (res.isEmpty) return const [];
    return [
      _label('SON ARAMA'),
      for (final x in res)
        x['ok'] == true
            ? _row(
                'ok',
                "${x['dk']}' ${x['ad'] ?? ''} bulundu",
                sub: 'Onayınızı bekliyor.',
              )
            : _row(
                'bad',
                x['dk'] == null
                    ? 'Aranamadı'
                    : "${x['dk']}' ${x['ad'] ?? ''} bulunamadı",
                sub: x['neden'] as String?,
              ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Maç Özeti',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.of(context).pop(_changed),
                    icon: const Icon(Icons.close_rounded, color: _mid),
                  ),
                ],
              ),
              Text(
                '${widget.home} – ${widget.away}',
                style: const TextStyle(color: _mid, fontSize: 13),
              ),
              if (s == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (s == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(_error!, style: const TextStyle(color: _red)),
                )
              else ...[
                const SizedBox(height: 8),
                _summaryRow(),
                _label('GOLLER'),
                if (_goals.isEmpty)
                  _row('none', 'Maçta gol yok')
                else
                  ..._goalRows(),
                ..._findRows(),
                _label('ÖNEMLİ ANLAR'),
                _momentsPending > 0
                    ? _row('warn', '$_momentsPending an oylanmadı')
                    : _row(
                        'ok',
                        _n(s['moments_approved']) > 0
                            ? 'Hepsi oylandı · ${_n(s['moments_approved'])} an özete girer'
                            : 'Oylanacak an yok',
                      ),
                if (!_approved) ...[
                  if (_missing > 0 && !_stream && !_forced)
                    _row(
                      'bad',
                      'Yayın kaydı bilgisayarda yok',
                      sub: 'Eksik gol aranamaz.',
                    ),
                  if (_missing > 0 && _stream && !_finding)
                    _button(
                      'Eksik Golü Bul',
                      Icons.manage_search_rounded,
                      _findMissing,
                    ),
                  if (_goalsWaiting > 0)
                    _button(
                      'Golleri Onayla',
                      Icons.sports_soccer_rounded,
                      () => _openReels(ClipReelKind.goal),
                      primary: _missing == 0,
                    ),
                  if (_momentsPending > 0)
                    _button(
                      'Anları Oyla',
                      Icons.star_rounded,
                      () => _openReels(ClipReelKind.moment),
                      primary: _missing == 0 && _goalsWaiting == 0,
                    ),
                ],
                if (_summary?['status'] == 'pending' &&
                    ((_summary?['error'] as String?) ?? '').isEmpty)
                  _button(
                    'Özeti İzle ve Onayla',
                    Icons.movie_filter_outlined,
                    _openSummary,
                  ),
                if (_blocked && !_approved && !_forced && _stream) ...[
                  const SizedBox(height: 6),
                  _button(
                    'Yine De Hazırla',
                    Icons.movie_filter_outlined,
                    _prepareAnyway,
                    primary: false,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Yayın kaynaklı sorunda (gol yayında yok, görüntü '
                      'kesik): özet eldeki onaylı videolarla hazırlanır.',
                      style: TextStyle(color: _mid, fontSize: 12),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Maç Masası › Onaylar: özeti bekleyen (eksik / onaysız gol ya da
/// oylanmamış an) maçlar; dokununca özet penceresi.
class SummaryPrepListScreen extends StatefulWidget {
  const SummaryPrepListScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'SummaryPrepListScreen'),
          builder: (_) => SummaryPrepListScreen(leagueId: leagueId),
        ),
      );

  /// Sayaç: yetkilinin bir şey yapması gereken maç sayısı.
  static Future<int> waitingCount(String leagueId) async =>
      (await SummaryWaiting.fetch(leagueId)).where((x) => x.needsAction).length;

  @override
  State<SummaryPrepListScreen> createState() => _SummaryPrepListScreenState();
}

class _SummaryPrepListScreenState extends State<SummaryPrepListScreen> {
  static const _line = Color(0xFF2B3A57);

  List<SummaryWaiting> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await SummaryWaiting.fetch(widget.leagueId);
      if (!mounted) return;
      setState(() {
        _items = [
          for (final x in all)
            if (x.needsAction || x.finding) x,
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

  String _date(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    if (d == null) return '';
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  Widget _row(SummaryWaiting m) => InkWell(
    onTap: () async {
      await showSummaryPrepSheet(
        context,
        matchId: m.matchId,
        leagueId: widget.leagueId,
        home: m.home,
        away: m.away,
      );
      if (mounted) _load();
    },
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
                  '${m.home} ${m.raw['home_score'] ?? ''}-'
                  '${m.raw['away_score'] ?? ''} ${m.away}',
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
                    _date(m.raw['match_date']),
                    m.finding ? 'Eksik gol aranıyor…' : m.issueText,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Colors.white54),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Maç Özeti Hazırlığı',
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
                        'Özeti bekleyen maç yok. Eksiksiz maçların özeti '
                        'kendiliğinden hazırlanır.',
                        style: TextStyle(color: kAdminMuted),
                      ),
                    )
                  else
                    for (final m in _items) _row(m),
                ],
              ),
      ),
    );
  }
}
