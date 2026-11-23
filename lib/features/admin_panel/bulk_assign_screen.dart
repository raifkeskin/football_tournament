import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../home/widgets/unassigned_referees_banner.dart';
import '../home/widgets/unscheduled_matches_banner.dart';
import '../referees/admin_referees_screen.dart';
import '../referees/referee_service.dart';

/// Toplu atamanın türü: orta hakem ya da saha.
enum BulkAssignKind { referee, pitch }

/// Yönetim Paneli › HAKEM / SAHA: turnuvanın başlamamış maçları listelenir,
/// işaretlenen maçlara seçilen hakem / saha tek düğmeyle atanır.
/// Bir şey atandıysa true döner.
Future<bool> openBulkAssign(
  BuildContext context, {
  required String leagueId,
  String? regionId,
  required BulkAssignKind kind,
  Set<String> preselect = const {},
}) async {
  final changed = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'BulkAssignScreen'),
      builder: (_) => BulkAssignScreen(
        leagueId: leagueId,
        regionId: regionId,
        kind: kind,
        preselect: preselect,
      ),
    ),
  );
  return changed == true;
}

class _Row {
  _Row(Map<String, dynamic> r)
    : id = '${r['id']}',
      week = r['week'] is num ? (r['week'] as num).toInt() : null,
      date = DateTime.tryParse('${r['match_date'] ?? ''}'),
      time = '${r['match_time'] ?? ''}',
      home = '${r['home_name'] ?? 'Ev Sahibi'}',
      away = '${r['away_name'] ?? 'Deplasman'}',
      refereeId = _s(r['referee_id']),
      refereeName = _s(r['referee_name']),
      pitchId = _s(r['pitch_id']),
      pitchName = _s(r['pitch_name']),
      refereesTracked = r['referees_tracked'] != false;

  static String? _s(dynamic v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty || s == 'null' ? null : s;
  }

  final String id;
  final int? week;
  final DateTime? date;
  final String time;
  final String home;
  final String away;
  String? refereeId;
  String? refereeName;
  String? pitchId;
  String? pitchName;
  final bool refereesTracked;

  /// Bu ekranda az önce atandı (yeşil etiket).
  bool just = false;

  String get when {
    String two(int v) => v.toString().padLeft(2, '0');
    final t = time.length >= 5 ? time.substring(0, 5) : time;
    final d = date;
    if (d == null) return t.isEmpty ? 'Tarih yok' : t;
    return '${two(d.day)}.${two(d.month)}${t.isEmpty ? '' : ' · $t'}';
  }
}

enum _Scope { empty, week, all }

class BulkAssignScreen extends StatefulWidget {
  const BulkAssignScreen({
    super.key,
    required this.leagueId,
    this.regionId,
    required this.kind,
    this.preselect = const {},
  });

  final String leagueId;
  final String? regionId;
  final BulkAssignKind kind;
  final Set<String> preselect;

  @override
  State<BulkAssignScreen> createState() => _BulkAssignScreenState();
}

class _BulkAssignScreenState extends State<BulkAssignScreen> {
  static const _card = Color(0xFF1E293B);
  static const _card2 = Color(0xFF273449);
  static const _warn = Color(0xFFFACC15);
  static const _green = Color(0xFF86EFAC);
  static final _sb = Supabase.instance.client;

  late BulkAssignKind _kind = widget.kind;
  _Scope _scope = _Scope.empty;
  List<_Row>? _rows;
  String? _error;
  bool _saving = false;
  bool _changed = false;
  final Set<String> _sel = {};

  // Seçenekler (id → ad) ve seçili değer.
  Map<String, String> _referees = const {};
  Map<String, String> _pitches = const {};
  String? _refereeId;
  String? _pitchId;

  bool get _isRef => _kind == BulkAssignKind.referee;

  @override
  void initState() {
    super.initState();
    _sel.addAll(widget.preselect);
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<dynamic>([
        _sb.rpc(
          'bulk_assign_list',
          params: {
            'p_league_id': widget.leagueId,
            'p_region_id': widget.regionId,
          },
        ),
        RefereeService.leagueList(
          widget.leagueId,
        ).catchError((_) => const <Referee>[]),
        _sb.from('pitches').select('id, name').order('name'),
      ]);
      if (!mounted) return;
      final rows = [
        for (final r in (results[0] as List? ?? const []))
          _Row(Map<String, dynamic>.from(r as Map)),
      ];
      setState(() {
        _rows = rows;
        _referees = {for (final r in results[1] as List<Referee>) r.id: r.name};
        _pitches = {
          for (final r in results[2] as List)
            '${(r as Map)['id']}': '${r['name'] ?? ''}',
        };
        // Tek seçenek varsa o seçili gelir.
        if (_referees.length == 1) _refereeId ??= _referees.keys.first;
        if (_pitches.length == 1) _pitchId ??= _pitches.keys.first;
        // Önceden işaretli maç atanmamışlarda değilse kapsam "Tüm sezon".
        if (_sel.isNotEmpty &&
            !_visible().any((m) => _sel.contains(m.id))) {
          _scope = _Scope.all;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = RefereeService.message(e));
    }
  }

  String? _current(_Row m) => _isRef ? m.refereeName : m.pitchName;
  String? _currentId(_Row m) => _isRef ? m.refereeId : m.pitchId;
  String? get _value => _isRef ? _refereeId : _pitchId;
  String get _valueName =>
      (_isRef ? _referees[_refereeId] : _pitches[_pitchId]) ?? '';

  List<_Row> _visible() {
    final all = [
      for (final m in _rows ?? const <_Row>[])
        if (!_isRef || m.refereesTracked) m,
    ];
    switch (_scope) {
      case _Scope.all:
        return all;
      case _Scope.empty:
        return [
          for (final m in all)
            if (_current(m) == null || m.just) m,
        ];
      case _Scope.week:
        final weeks = [
          for (final m in all)
            if (m.week != null) m.week!,
        ];
        if (weeks.isEmpty) return all;
        final w = weeks.reduce((a, b) => a < b ? a : b);
        return [
          for (final m in all)
            if (m.week == w) m,
        ];
    }
  }

  Future<void> _pickValue() async {
    final map = _isRef ? _referees : _pitches;
    const addKey = '__add__';
    final v = await showAdminOptionPicker<String>(
      context: context,
      title: _isRef ? 'Hakem Seç' : 'Saha Seç',
      items: [...map.keys, if (_isRef) addKey],
      selected: _value,
      labelBuilder: (k) => k == addKey ? '＋ Yeni hakem ekle' : (map[k] ?? ''),
      emptyText: _isRef
          ? 'Turnuvada kayıtlı hakem yok.'
          : 'Kayıtlı saha yok.',
    );
    if (v == null || !mounted) return;
    if (v == addKey) {
      final ok = await showRefereeAddForm(context, widget.leagueId);
      if (ok && mounted) {
        final list = await RefereeService.leagueList(widget.leagueId);
        if (mounted) {
          setState(() => _referees = {for (final r in list) r.id: r.name});
        }
      }
      return;
    }
    setState(() => _isRef ? _refereeId = v : _pitchId = v);
  }

  Future<void> _assign() async {
    final value = _value;
    final ids = [
      for (final m in _visible())
        if (_sel.contains(m.id)) m.id,
    ];
    if (value == null || ids.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final name = _valueName;
    setState(() => _saving = true);
    try {
      await _sb.rpc(
        'bulk_assign_matches',
        params: {
          'p_match_ids': ids,
          'p_kind': _isRef ? 'referee' : 'pitch',
          'p_value': value,
        },
      );
      // Panel / ana sayfa uyarıları (hakemsiz, stadsız) hemen yenilensin.
      UnassignedRefereesBanner.refresh.value++;
      UnscheduledMatchesBanner.refresh.value++;
      if (!mounted) return;
      setState(() {
        for (final m in _rows ?? const <_Row>[]) {
          if (!ids.contains(m.id)) continue;
          if (_isRef) {
            m.refereeId = value;
            m.refereeName = name;
          } else {
            m.pitchId = value;
            m.pitchName = name;
          }
          m.just = true;
        }
        _sel.clear();
        _saving = false;
        _changed = true;
      });
      messenger.showSnackBar(
        SnackBar(content: Text('${ids.length} maça $name atandı.')),
      );
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(RefereeService.message(e))),
      );
    }
  }

  void _switchKind(BulkAssignKind k) {
    if (k == _kind) return;
    setState(() {
      _kind = k;
      _sel.clear();
      for (final m in _rows ?? const <_Row>[]) {
        m.just = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: AdminPageScaffold(
        title: 'Toplu Atama',
        body: _body(),
        bottomBar: _rows == null ? null : _footer(),
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: kAdminMuted),
          ),
        ),
      );
    }
    final rows = _rows;
    if (rows == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final list = _visible();
    final allSel = list.isNotEmpty && list.every((m) => _sel.contains(m.id));
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _tabs(),
        const SizedBox(height: 10),
        _picker(),
        const SizedBox(height: 10),
        _scopes(),
        const SizedBox(height: 6),
        Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                '${list.length} maç',
                style: const TextStyle(color: kAdminMuted, fontSize: 12),
              ),
            ),
            const Spacer(),
            if (list.isNotEmpty)
              TextButton(
                onPressed: () => setState(() {
                  for (final m in list) {
                    allSel ? _sel.remove(m.id) : _sel.add(m.id);
                  }
                }),
                child: Text(
                  allSel ? 'Seçimi kaldır' : 'Tümünü seç',
                  style: TextStyle(
                    color: kAdminAccent,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Text(
              _scope == _Scope.empty
                  ? (_isRef
                        ? 'Hakemi atanmamış maç kalmadı.'
                        : 'Sahası boş maç kalmadı.')
                  : 'Başlamamış maç yok.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kAdminMuted),
            ),
          ),
        ..._grouped(list),
      ],
    );
  }

  List<Widget> _grouped(List<_Row> list) {
    final out = <Widget>[];
    int? week = -1;
    for (final m in list) {
      if (m.week != week) {
        week = m.week;
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
            child: Text(
              week == null ? 'HAFTASIZ' : '$week. HAFTA',
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
        );
      }
      out.add(_matchTile(m));
    }
    return out;
  }

  Widget _tabs() {
    Widget tab(String label, BulkAssignKind k) {
      final on = _kind == k;
      return Expanded(
        child: GestureDetector(
          onTap: _saving ? null : () => _switchKind(k),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? _card2 : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: on ? Colors.white : kAdminMuted,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          tab('Hakem', BulkAssignKind.referee),
          const SizedBox(width: 6),
          tab('Saha', BulkAssignKind.pitch),
        ],
      ),
    );
  }

  Widget _picker() {
    final name = _valueName;
    return Material(
      color: _card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _saving ? null : _pickValue,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isRef ? 'ATANACAK HAKEM' : 'ATANACAK SAHA',
                style: const TextStyle(
                  color: kAdminMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    _isRef ? Icons.sports_outlined : Icons.stadium_outlined,
                    color: kAdminAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name.isEmpty
                          ? (_isRef ? 'Hakem seçin' : 'Saha seçin')
                          : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: name.isEmpty ? kAdminMuted : Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Text(
                    'Değiştir ›',
                    style: TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scopes() {
    Widget chip(String label, _Scope s) {
      final on = _scope == s;
      return ChoiceChip(
        label: Text(label),
        selected: on,
        showCheckmark: false,
        onSelected: _saving
            ? null
            : (_) => setState(() {
                _scope = s;
                _sel.retainAll(_visible().map((m) => m.id));
              }),
        labelStyle: TextStyle(
          color: on ? Colors.white : Colors.white70,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        selectedColor: kAdminAccent,
        backgroundColor: _card,
        side: BorderSide(color: on ? kAdminAccent : Colors.white24),
        shape: const StadiumBorder(),
      );
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        chip('Atanmamışlar', _Scope.empty),
        chip('Sıradaki hafta', _Scope.week),
        chip('Tüm sezon', _Scope.all),
      ],
    );
  }

  Widget _matchTile(_Row m) {
    final sel = _sel.contains(m.id);
    final cur = _current(m);
    final Color tagBg;
    final Color tagFg;
    if (cur == null) {
      tagBg = _warn.withValues(alpha: 0.15);
      tagFg = _warn;
    } else if (m.just) {
      tagBg = const Color(0x2E22C55E);
      tagFg = _green;
    } else {
      tagBg = _card2;
      tagFg = Colors.white;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _saving
              ? null
              : () => setState(() => sel ? _sel.remove(m.id) : _sel.add(m.id)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: sel ? kAdminAccent : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  sel
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  color: sel ? kAdminAccent : Colors.white38,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${m.home} – ${m.away}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        m.when,
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 11,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tagBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      cur ?? (_isRef ? 'Hakem yok' : 'Saha yok'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tagFg,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer() {
    final value = _value;
    final picked = [
      for (final m in _visible())
        if (_sel.contains(m.id)) m,
    ];
    final over = value == null
        ? 0
        : picked.where((m) {
            final c = _currentId(m);
            return c != null && c != value;
          }).length;
    final n = picked.length;
    final label = n == 0
        ? 'Maç seçin'
        : value == null
        ? (_isRef ? 'Hakem seçin' : 'Saha seçin')
        : '$n MAÇA ATA';
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          border: Border(top: BorderSide(color: Color(0xFF334155))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (over > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '⚠ $over maçın ${_isRef ? 'hakemi' : 'sahası'} değişecek',
                  style: const TextStyle(color: _warn, fontSize: 12),
                ),
              ),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: n == 0 || value == null || _saving ? null : _assign,
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  disabledBackgroundColor: _card2,
                  disabledForegroundColor: kAdminMuted,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
