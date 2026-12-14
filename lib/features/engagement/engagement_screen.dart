import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/widgets/admin_page.dart';

const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFCBD5E1);
const _tile = Color(0xFF111A2E);
const _line = Color(0xFF1E293B);

/// Etkileşim türleri: anahtar, ad, renk, ikon.
const _kinds = <(String, String, Color, IconData)>[
  ('share', 'Paylaşım', Color(0xFFFACC15), Icons.ios_share_rounded),
  ('like', 'Beğeni', Color(0xFFF472B6), Icons.favorite_rounded),
  ('react', 'Tepki', Color(0xFFFB923C), Icons.local_fire_department_rounded),
  ('comment', 'Yorum', Color(0xFF60A5FA), Icons.chat_bubble_rounded),
  ('poll', 'Anket Oyu', Color(0xFF34D399), Icons.how_to_vote_rounded),
  ('goal', 'Gol Beğenisi', Color(0xFFC084FC), Icons.sports_soccer_rounded),
];

const _periods = <(String, String)>[
  ('today', 'Bugün'),
  ('7d', '7 Gün'),
  ('season', 'Sezon'),
];

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Menüde görünür mü: admin, kurucu başkan, bölge sorumlusu.
bool engagementMenuVisible(AppSessionState s) => s.hasManagementPanel;

/// Etkileşimler: turnuvada kim ne kadar paylaştı, beğendi, tepki verdi,
/// yorum yaptı, ankete oy verdi, gol beğendi. Paylaşım yeni sürümden
/// itibaren sayılır; diğerleri geçmiş dahil. Admin tüm turnuvaları (ya da
/// hepsini birden), sorumlu kendi turnuvalarını görür.
class EngagementScreen extends StatefulWidget {
  const EngagementScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'EngagementScreen'),
      builder: (_) => const EngagementScreen(),
    ),
  );

  @override
  State<EngagementScreen> createState() => _EngagementScreenState();
}

class _EngagementScreenState extends State<EngagementScreen> {
  final _sb = Supabase.instance.client;

  /// Seçilebilir turnuvalar (id → ad). Admin için '' = Tüm Turnuvalar.
  List<(String, String)> _leagues = const [];
  String? _league;
  String _period = '7d';
  String? _sort; // null = toplam
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;
  bool _isAdmin = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_league == null && _leagues.isEmpty) _init();
  }

  Future<void> _init() async {
    final s = AppSession.of(context).value;
    _isAdmin = s.isAdmin;
    final allowed = s.panelLeagueIds;
    try {
      var q = _sb.from('leagues').select('id, name');
      if (allowed != null) {
        if (allowed.isEmpty) throw Exception('Yetkili olduğun turnuva yok.');
        q = q.inFilter('id', allowed.toList());
      }
      final rows = await q.order('name');
      final list = <(String, String)>[
        for (final r in rows as List)
          ((r as Map)['id'].toString(), (r['name'] ?? '').toString()),
      ];
      if (_isAdmin) list.insert(0, ('', 'Tüm Turnuvalar'));
      final cur = ActiveTournament.currentLeagueId.value;
      final pick = list.any((l) => l.$1 == cur && cur != null)
          ? cur!
          : (list.length > (_isAdmin ? 1 : 0)
                ? list[_isAdmin && list.length > 1 ? 1 : 0].$1
                : '');
      if (!mounted) return;
      setState(() {
        _leagues = list;
        _league = pick;
      });
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _sb.rpc(
        'engagement_summary',
        params: {
          'p_league_id': (_league ?? '').isEmpty ? null : _league,
          'p_period': _period,
        },
      );
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(r as Map);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Yüklenemedi. Tekrar dene.';
        });
      }
    }
  }

  String get _leagueName => _leagues
      .firstWhere((l) => l.$1 == _league, orElse: () => ('', ''))
      .$2;

  Future<void> _pickLeague() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF111A2E),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final l in _leagues)
              ListTile(
                title: Text(
                  l.$2,
                  style: TextStyle(
                    fontWeight: l.$1 == _league
                        ? FontWeight.w800
                        : FontWeight.w500,
                  ),
                ),
                trailing: l.$1 == _league
                    ? Icon(Icons.check_rounded, color: kAdminAccent)
                    : null,
                onTap: () => Navigator.pop(ctx, l.$1),
              ),
          ],
        ),
      ),
    );
    if (id == null || id == _league) return;
    setState(() => _league = id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final counts = Map<String, dynamic>.from((d?['counts'] as Map?) ?? {});
    final people = [
      for (final p in (d?['people'] as List?) ?? const [])
        if (p is Map) Map<String, dynamic>.from(p),
    ];
    final sort = _sort;
    if (sort != null) {
      people.sort((a, b) => _n(b[sort]).compareTo(_n(a[sort])));
      people.removeWhere((p) => _n(p[sort]) == 0);
    }
    final sortLabel = sort == null
        ? 'TOPLAMA GÖRE'
        : '${_kinds.firstWhere((k) => k.$1 == sort).$2.toUpperCase()} SIRASI';
    return AdminPageScaffold(
      title: 'Etkileşimler',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (_leagues.length > 1 || _leagueName.isNotEmpty)
              InkWell(
                onTap: _leagues.length > 1 ? _pickLeague : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _leagueName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (_leagues.length > 1)
                        const Icon(Icons.expand_more_rounded, color: _muted),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  for (final p in _periods) ...[
                    _chip(p.$2, p.$1 == _period, () {
                      if (p.$1 == _period) return;
                      setState(() => _period = p.$1);
                      _load();
                    }),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.55,
                children: [
                  for (final k in _kinds)
                    _countTile(
                      k,
                      d == null ? null : _n(counts[k.$1]),
                      selected: _sort == k.$1,
                      onTap: () =>
                          setState(() => _sort = _sort == k.$1 ? null : k.$1),
                    ),
                ],
              ),
            ),
            const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Paylaşımlar yeni sürümden itibaren sayılır.',
                  style: TextStyle(fontSize: 11.5, color: _muted),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'KİŞİLER · $sortLabel',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                        color: _muted,
                      ),
                    ),
                  ),
                  if (d != null)
                    Text(
                      '${_n(d['people_count'])} kişi',
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                ],
              ),
            ),
            if (_loading && d == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kAdminDanger),
                ),
              )
            else if (people.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu dönemde etkileşim yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted),
                ),
              )
            else
              for (var i = 0; i < people.length; i++)
                _personRow(i + 1, people[i], sort),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap) => Material(
    color: on ? kAdminAccent : Colors.transparent,
    shape: StadiumBorder(
      side: BorderSide(color: on ? kAdminAccent : const Color(0xFF334155)),
    ),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            color: on ? kAdminOnAccent : _soft,
          ),
        ),
      ),
    ),
  );

  Widget _countTile(
    (String, String, Color, IconData) k,
    int? n, {
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: _tile,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? k.$3 : _line, width: 1.5),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              n == null ? '–' : '$n',
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 24,
                height: 1,
                color: k.$3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              k.$2,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _soft,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _personRow(int rank, Map<String, dynamic> p, String? sort) {
    final name = (p['name'] ?? '').toString();
    final ini = name
        .split(' ')
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first)
        .join();
    final main = sort == null ? _n(p['total']) : _n(p[sort]);
    final mainLabel = sort == null
        ? 'toplam'
        : _kinds.firstWhere((k) => k.$1 == sort).$2.toLowerCase();
    final share = _n(p['share']);
    return InkWell(
      onTap: () => EngagementPersonScreen.open(
        context,
        leagueId: (_league ?? '').isEmpty ? null : _league,
        userId: p['user_id'].toString(),
        period: _period,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 20,
              backgroundColor: _line,
              child: Text(
                ini,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: _soft,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    '${p['sub'] ?? ''}${share > 0 ? ' · $share paylaşım' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$main',
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    height: 1,
                    color: kAdminAccent,
                  ),
                ),
                Text(
                  mainLabel,
                  style: const TextStyle(fontSize: 11, color: _muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Kişi ayrıntısı: 6 sayı + son hareketler (ne, ne zaman).
class EngagementPersonScreen extends StatefulWidget {
  const EngagementPersonScreen({
    super.key,
    required this.leagueId,
    required this.userId,
    required this.period,
  });

  final String? leagueId;
  final String userId;
  final String period;

  static Future<void> open(
    BuildContext context, {
    required String? leagueId,
    required String userId,
    required String period,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'EngagementPersonScreen'),
      builder: (_) => EngagementPersonScreen(
        leagueId: leagueId,
        userId: userId,
        period: period,
      ),
    ),
  );

  @override
  State<EngagementPersonScreen> createState() => _EngagementPersonScreenState();
}

class _EngagementPersonScreenState extends State<EngagementPersonScreen> {
  late final Future<Map<String, dynamic>> _f = Supabase.instance.client
      .rpc(
        'engagement_person',
        params: {
          'p_league_id': widget.leagueId,
          'p_user_id': widget.userId,
          'p_period': widget.period,
        },
      )
      .then((r) => Map<String, dynamic>.from(r as Map));

  static String _when(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final day = DateTime(l.year, l.month, l.day);
    final today = DateTime(now.year, now.month, now.day);
    final hm =
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    if (day == today) return 'Bugün $hm';
    if (today.difference(day).inDays == 1) return 'Dün $hm';
    const m = [
      'Oca',
      'Şub',
      'Mar',
      'Nis',
      'May',
      'Haz',
      'Tem',
      'Ağu',
      'Eyl',
      'Eki',
      'Kas',
      'Ara',
    ];
    return '${l.day} ${m[l.month - 1]} $hm';
  }

  @override
  Widget build(BuildContext context) {
    final periodLabel = _periods
        .firstWhere((p) => p.$1 == widget.period, orElse: () => _periods[1])
        .$2;
    return AdminPageScaffold(
      title: 'Etkileşimler · $periodLabel',
      body: FutureBuilder<Map<String, dynamic>>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(
              child: Text(
                'Yüklenemedi.',
                style: TextStyle(color: kAdminDanger),
              ),
            );
          }
          final d = snap.data;
          if (d == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final counts = Map<String, dynamic>.from(
            (d['counts'] as Map?) ?? {},
          );
          final name = (d['name'] ?? '').toString();
          final acts = [
            for (final a in (d['acts'] as List?) ?? const [])
              if (a is Map) Map<String, dynamic>.from(a),
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w800,
                              fontSize: 24,
                              height: 1.1,
                            ),
                          ),
                          Text(
                            (d['sub'] ?? '').toString(),
                            style: const TextStyle(
                              fontSize: 13,
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${_n(d['total'])}',
                          style: TextStyle(
                            fontFamily: 'BarlowCondensed',
                            fontWeight: FontWeight.w800,
                            fontSize: 30,
                            height: 1,
                            color: kAdminAccent,
                          ),
                        ),
                        const Text(
                          'toplam',
                          style: TextStyle(fontSize: 11, color: _muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.7,
                  children: [
                    for (final k in _kinds)
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                        decoration: BoxDecoration(
                          color: _tile,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${_n(counts[k.$1])}',
                              style: TextStyle(
                                fontFamily: 'BarlowCondensed',
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                                height: 1,
                                color: k.$3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              k.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _soft,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 6),
                child: Text(
                  'SON HAREKETLER',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    color: _muted,
                  ),
                ),
              ),
              if (acts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Bu dönemde hareket yok.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted),
                  ),
                ),
              for (final a in acts) _actRow(a),
            ],
          );
        },
      ),
    );
  }

  Widget _actRow(Map<String, dynamic> a) {
    final k = _kinds.firstWhere(
      (x) => x.$1 == a['kind'],
      orElse: () => _kinds.first,
    );
    final at = DateTime.tryParse('${a['at']}');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _tile,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: k.$3, width: 1.5),
            ),
            child: Icon(k.$4, size: 18, color: k.$3),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (a['what'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${k.$2}${at == null ? '' : ' · ${_when(at)}'}',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
