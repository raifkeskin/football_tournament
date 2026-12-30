import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_style.dart';
import '../../../core/utils/db_error_text.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/team_crest.dart';
import '../../team/models/team.dart';
import '../../share/poster_round.dart' show kCupNameMax;
import '../../team/utils/standings.dart';
import '../widgets/server_bracket_view.dart';

/// Play-Off ağacı kurulumu (yalnız web): 6 kısa soru, sağda sunucunun
/// hazırladığı canlı önizleme (`playoff_preview`). Ağaç sunucuda üretilir.
class PlayoffWizardScreen extends StatefulWidget {
  const PlayoffWizardScreen({
    super.key,
    required this.leagueId,
    required this.seasonId,
    required this.groupId,
    required this.groupName,
    required this.teams,
    required this.seasonMatches,
    this.editId,
  });

  final String leagueId;
  final String seasonId;
  final String groupId;
  final String groupName;
  final List<Team> teams;
  final List<Map<String, dynamic>> seasonMatches;

  /// Taslağı düzenleme (null: yeni ağaç).
  final String? editId;

  @override
  State<PlayoffWizardScreen> createState() => _PlayoffWizardScreenState();
}

class _PlayoffWizardScreenState extends State<PlayoffWizardScreen> {
  static Color get _card => AppStyle.c(0xFF1E293B);
  static Color get _line => AppStyle.c(0xFF334155);
  static const _muted = Color(0xFF94A3B8);
  static const _red = Color(0xFFF87171);
  static Color get _accent => kAdminAccent;

  final _name = TextEditingController(text: 'Play-Off');
  String _source = 'standings';
  List<String> _picked = [];
  bool _skipOn = false;
  List<int> _skip = [0, 0, 0];
  String _pair = 'rank';
  final Map<int, String> _pairPer = {};
  final Map<int, int> _legs = {};
  String _tiebreak = 'pens';
  bool _third = false;

  Map<String, dynamic>? _preview;
  String? _err;
  Timer? _debounce;
  bool _busy = false;
  int _seq = 0;

  late final List<String> _standingOrder = _computeStandings();
  late final Map<String, Team> _byId = {for (final t in widget.teams) t.id: t};

  @override
  void initState() {
    super.initState();
    _picked = _standingOrder.take(8).toList();
    if (widget.editId != null) {
      _loadDraft();
    } else {
      _schedule();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    super.dispose();
  }

  List<String> _computeStandings() {
    final rows = computeGroupStandings(
      leagueId: widget.leagueId,
      groupId: widget.groupId,
      groupName: widget.groupName,
      seasonMatches: widget.seasonMatches,
      allTeams: widget.teams,
    );
    final ids = [for (final r in rows) r.teamId];
    for (final t in widget.teams) {
      if (!ids.contains(t.id)) ids.add(t.id);
    }
    return ids;
  }

  Future<void> _loadDraft() async {
    try {
      final r = await Supabase.instance.client
          .from('playoff_brackets')
          .select('name, answers, ranking')
          .eq('id', widget.editId!)
          .single();
      final a = Map<String, dynamic>.from(r['answers'] as Map? ?? {});
      setState(() {
        _name.text = (r['name'] ?? 'Play-Off').toString();
        _source = (a['source'] ?? 'standings').toString();
        _picked = [for (final x in (r['ranking'] as List? ?? [])) x.toString()];
        final skip = a['skip'];
        _skipOn = skip is List;
        if (skip is List) {
          _skip = [for (final x in skip) (x as num).toInt()];
          while (_skip.length < 3) {
            _skip.add(0);
          }
        }
        final pr = [
          for (final x in (a['pairing'] as List? ?? ['rank'])) '$x',
        ];
        if (pr.length > 1) {
          _pair = 'per';
          for (var i = 0; i < pr.length; i++) {
            _pairPer[i + 1] = pr[i];
          }
        } else {
          _pair = pr.isEmpty ? 'rank' : pr.first;
        }
        final legs = a['legs'];
        if (legs is Map) {
          legs.forEach((k, v) {
            if ('$v' == '2') _legs[int.parse('$k')] = 2;
          });
        }
        _tiebreak = a['tiebreak'] == 'et_pens' ? 'et_pens' : 'pens';
        _third = a['third'] == true;
      });
    } catch (_) {}
    _schedule();
  }

  int get _stageCount => (_preview?['cols'] as num?)?.toInt() ?? 0;

  Map<String, dynamic> _answers() {
    final k = _stageCount;
    return {
      'teams': _picked.length,
      'source': _source,
      'skip': _skipOn ? _trimSkip() : null,
      'pairing': _pair == 'per'
          ? [for (var i = 1; i <= (k == 0 ? 1 : k); i++) _pairPer[i] ?? 'rank']
          : [_pair],
      'legs': {for (final e in _legs.entries) '${e.key}': e.value},
      'tiebreak': _tiebreak,
      // 3.lük maçı yalnız yarı final varsa (2+ tur).
      'third': _third && k >= 2,
      'name': _name.text.trim(),
    };
  }

  List<int> _trimSkip() {
    final s = [..._skip];
    while (s.isNotEmpty && s.last == 0) {
      s.removeLast();
    }
    return s;
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _fetchPreview);
  }

  void _set(VoidCallback f) {
    setState(f);
    _schedule();
  }

  Future<void> _fetchPreview() async {
    if (_picked.length < 2) {
      setState(() {
        _preview = null;
        _err = 'En az 2 takım seçin.';
      });
      return;
    }
    final seq = ++_seq;
    try {
      final res = await Supabase.instance.client.rpc(
        'playoff_preview',
        params: {'p_answers': _answers(), 'p_ranking': _picked},
      );
      if (!mounted || seq != _seq) return;
      final v = Map<String, dynamic>.from(
        res is String ? jsonDecode(res) as Map : res as Map,
      );
      setState(() {
        _preview = v;
        _err = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _err = dbErrorText(e));
    }
  }

  Future<void> _save({required bool publish}) async {
    if (_busy || _preview == null || _err != null) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      final client = Supabase.instance.client;
      String id;
      if (widget.editId != null) {
        id = widget.editId!;
        await client.rpc(
          'playoff_redefine',
          params: {
            'p_id': id,
            'p_name': _name.text.trim(),
            'p_answers': _answers(),
            'p_ranking': _picked,
          },
        );
      } else {
        id = (await client.rpc(
          'playoff_create',
          params: {
            'p_season': widget.seasonId,
            'p_group': widget.groupId,
            'p_name': _name.text.trim(),
            'p_answers': _answers(),
            'p_ranking': _picked,
          },
        )).toString();
      }
      if (publish) {
        await client.rpc('playoff_publish', params: {'p_id': id});
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            publish ? 'Play-Off ağacı yayınlandı.' : 'Taslak kaydedildi.',
          ),
        ),
      );
      nav.pop(id);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(dbErrorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Görünüm
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final questions = ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _q1(),
        _q2(),
        _q3(),
        _q4(),
        _q5(),
        _q6(),
        if (!wide) _previewPane(),
      ],
    );
    return AdminPageScaffold(
      title: widget.editId == null ? 'Play-Off Kur' : 'Play-Off Düzenle',
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 460, child: questions),
                VerticalDivider(width: 1, color: _line),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [_previewPane()],
                  ),
                ),
              ],
            )
          : questions,
      bottomBar: _bottomBar(),
    );
  }

  Widget _card2(int no, String title, List<Widget> children, {String? help}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: _accent,
                  child: Text(
                    '$no',
                    style: const TextStyle(
                      color: Color(0xFF04120C),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            if (help != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 34),
                child: Text(
                  help,
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      );

  Widget _opt(String label, bool on, VoidCallback tap, {String? sub}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: on ? _accent.withValues(alpha: 0.14) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on ? _accent : _line, width: 1.4),
            ),
            child: Row(
              children: [
                Icon(
                  on ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: on ? _accent : _muted,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: on ? Colors.white : Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (sub != null)
                        Text(
                          sub,
                          style: const TextStyle(color: _muted, fontSize: 11.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _seg(
    List<(String, String)> items,
    String value,
    void Function(String) on,
  ) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (v, l) in items)
        ChoiceChip(
          label: Text(l),
          selected: v == value,
          onSelected: (_) => on(v),
          selectedColor: _accent.withValues(alpha: 0.25),
          labelStyle: TextStyle(
            color: v == value ? Colors.white : Colors.white70,
            fontWeight: FontWeight.w700,
          ),
          side: BorderSide(color: v == value ? _accent : _line),
          backgroundColor: Colors.transparent,
        ),
    ],
  );

  Widget _stepper(
    String label,
    int value,
    void Function(int) on, {
    int min = 0,
    int max = 64,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.white70)),
        ),
        IconButton(
          onPressed: value > min ? () => on(value - 1) : null,
          icon: const Icon(Icons.remove_circle_outline),
          color: _muted,
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
        IconButton(
          onPressed: value < max ? () => on(value + 1) : null,
          icon: const Icon(Icons.add_circle_outline),
          color: _accent,
        ),
      ],
    ),
  );

  Widget _q1() => _card2(1, 'Sıralama nereden gelsin?', [
    _opt(
      'Puan Durumundan',
      _source == 'standings',
      () => _set(() {
        _source = 'standings';
        _picked = _standingOrder.take(_picked.length.clamp(2, 64)).toList();
      }),
      sub: 'İlk N takım puan durumundaki sırasıyla alınır.',
    ),
    _opt(
      'Ben Sıralayacağım',
      _source == 'manual',
      () => _set(() => _source = 'manual'),
      sub: 'Takımlara sırayla dokunun; sıra değiştirilebilir.',
    ),
    _opt(
      'Sıra Yok (Kura)',
      _source == 'none',
      () => _set(() {
        _source = 'none';
        if (_pair == 'rank') _pair = 'draw';
      }),
      sub: 'Bütün eşleşmeler kurayla belirlenir.',
    ),
  ]);

  Widget _q2() {
    if (_source == 'standings') {
      return _card2(2, 'Kaç takım katılacak?', [
        _stepper(
          'Takım sayısı',
          _picked.length,
          (n) => _set(() => _picked = _standingOrder.take(n).toList()),
          min: 2,
          max: _standingOrder.length,
        ),
        _rankedList(reorder: false),
      ]);
    }
    return _card2(
      2,
      _source == 'manual'
          ? 'Takımları sırayla seçin'
          : 'Katılacak takımları seçin',
      [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final t in widget.teams)
              FilterChip(
                label: Text(
                  _picked.contains(t.id)
                      ? (_source == 'manual'
                            ? '${_picked.indexOf(t.id) + 1}. ${t.name}'
                            : t.name)
                      : t.name,
                ),
                selected: _picked.contains(t.id),
                onSelected: (on) => _set(() {
                  on ? _picked.add(t.id) : _picked.remove(t.id);
                }),
                selectedColor: _accent.withValues(alpha: 0.25),
                labelStyle: const TextStyle(color: Colors.white),
                side: BorderSide(color: _line),
                backgroundColor: Colors.transparent,
                showCheckmark: false,
              ),
          ],
        ),
        if (_source == 'manual' && _picked.isNotEmpty) ...[
          const SizedBox(height: 10),
          _rankedList(reorder: true),
        ],
      ],
      help: '${_picked.length} takım seçildi.',
    );
  }

  Widget _rankedList({required bool reorder}) {
    Widget row(int i, String id) {
      final t = _byId[id];
      return Container(
        key: ValueKey(id),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '${i + 1}.',
                style: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TeamCrest(
              name: t?.name ?? '?',
              logoUrl: t?.logoUrl ?? '',
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                t?.name ?? '?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
            ),
            if (reorder)
              const Icon(Icons.drag_indicator, color: _muted, size: 18),
          ],
        ),
      );
    }

    if (!reorder) {
      return Column(
        children: [for (var i = 0; i < _picked.length; i++) row(i, _picked[i])],
      );
    }
    return SizedBox(
      height: (_picked.length * 34.0).clamp(34, 420),
      child: ReorderableListView(
        buildDefaultDragHandles: true,
        onReorderItem: (a, b) => _set(() {
          final x = _picked.removeAt(a);
          _picked.insert(b, x);
        }),
        children: [for (var i = 0; i < _picked.length; i++) row(i, _picked[i])],
      ),
    );
  }

  Widget _q3() => _card2(
    3,
    'Üst sıralar sonraki turlardan mı başlasın?',
    [
      _seg(
        const [
          ('no', 'Hayır, Hepsi İlk Turdan'),
          ('yes', 'Evet, Tur Atlasınlar'),
        ],
        _skipOn ? 'yes' : 'no',
        (v) => _set(() => _skipOn = v == 'yes'),
      ),
      if (_skipOn) ...[
        const SizedBox(height: 8),
        _stepper(
          'Yarı Finalden başlayan',
          _skip[0],
          (n) => _set(() => _skip[0] = n),
          max: 3,
        ),
        _stepper(
          'Bir önceki turdan başlayan',
          _skip[1],
          (n) => _set(() => _skip[1] = n),
        ),
        _stepper(
          'İki önceki turdan başlayan',
          _skip[2],
          (n) => _set(() => _skip[2] = n),
        ),
      ],
      if (_err != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _err!,
            style: const TextStyle(color: _red, fontSize: 12.5),
          ),
        ),
    ],
    help: _skipOn
        ? 'Kalan takımlar ilk turdan başlar. Tur sayısı kendiliğinden çıkar.'
        : 'Takım sayısı 2\'nin katı değilse üst sıralar 2. turdan başlar.',
  );

  List<(String, String)> get _pairItems => [
    if (_source != 'none') ('rank', 'Sıralamaya Göre'),
    ('draw', 'Kura'),
    ('manual', 'Ben Belirleyeceğim'),
  ];

  Widget _q4() {
    final cols = [
      for (final c in (_preview?['columns'] as List? ?? const []))
        if (c is Map) c,
    ];
    return _card2(4, 'Eşleşmeler nasıl belirlensin?', [
      for (final (v, l) in _pairItems)
        _opt(
          l,
          _pair == v,
          () => _set(() => _pair = v),
          sub: switch (v) {
            'rank' => 'En iyi sıra en zayıfla eşleşir (1–8, 2–7…).',
            'draw' => 'Kura günü uygulamada çekilir ya da sonucu girilir.',
            _ => 'Eşleşmeleri siz yerleştirirsiniz.',
          },
        ),
      _opt(
        'Turlara Göre Farklı Seç',
        _pair == 'per',
        () => _set(() => _pair = 'per'),
        sub: 'Ör. 1. Tur sıralamaya göre, Yarı Final kurayla.',
      ),
      if (_pair == 'per')
        for (final c in cols)
          if (c['pairing'] != 'fixed' || (_pairPer[c['stage']] != null))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      '${c['title']}',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  Expanded(
                    child: _seg(
                      _pairItems,
                      _pairPer[(c['stage'] as num).toInt()] ??
                          (_source == 'none' ? 'draw' : 'rank'),
                      (v) =>
                          _set(() => _pairPer[(c['stage'] as num).toInt()] = v),
                    ),
                  ),
                ],
              ),
            ),
    ]);
  }

  Widget _q5() {
    final cols = [
      for (final c in (_preview?['columns'] as List? ?? const []))
        if (c is Map) c,
    ];
    return _card2(5, 'Maçlar tek mi, rövanşlı mı?', [
      for (final c in cols)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 110,
                child: Text(
                  '${c['title']}',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
              Expanded(
                child: _seg(
                  const [('1', 'Tek Maç'), ('2', 'Rövanşlı')],
                  '${_legs[(c['stage'] as num).toInt()] ?? 1}',
                  (v) => _set(() {
                    final s = (c['stage'] as num).toInt();
                    v == '2' ? _legs[s] = 2 : _legs.remove(s);
                  }),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 6),
      const Text(
        'Eşitlik olursa',
        style: TextStyle(color: _muted, fontSize: 12),
      ),
      const SizedBox(height: 6),
      _seg(
        const [('pens', 'Penaltı'), ('et_pens', 'Uzatma + Penaltı')],
        _tiebreak,
        (v) => _set(() => _tiebreak = v),
      ),
      if (cols.length >= 2) ...[
        const SizedBox(height: 10),
        const Text(
          '3.lük Maçı Oynansın mı?',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 6),
        _seg(
          const [('no', 'Hayır'), ('yes', 'Evet')],
          _third ? 'yes' : 'no',
          (v) => _set(() => _third = v == 'yes'),
        ),
      ],
    ], help: 'Karar sonra da değiştirilebilir (maç başlamadıysa).');
  }

  Widget _q6() {
    final v = _preview;
    return _card2(6, 'Özet', [
      TextField(
        controller: _name,
        // Afişlerde "KUPA · TUR" satırı taşmasın (sunucu da reddeder).
        maxLength: kCupNameMax,
        onChanged: (_) => _schedule(),
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(
          labelText: 'Play-Off adı',
          counterText: '',
        ),
      ),
      const SizedBox(height: 8),
      if (v != null)
        Text(
          '${v['teams']} takım · ${v['cols']} tur · ${v['match_count']} maç',
          style: TextStyle(
            color: _accent,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
      const SizedBox(height: 4),
      const Text(
        'Taslak yalnız yetkililere görünür. Yayınlanınca herkes görür; '
        'tarafları belli maçlar fikstüre eklenir, sonraki turlar sonuçlar '
        'girildikçe kendiliğinden açılır.',
        style: TextStyle(color: _muted, fontSize: 12),
      ),
    ]);
  }

  Widget _previewPane() {
    final v = _preview;
    if (v == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          _err ?? 'Önizleme hazırlanıyor…',
          style: TextStyle(color: _err != null ? _red : _muted),
        ),
      );
    }
    return ServerBracketView(
      bracketId: 'preview',
      seasonId: widget.seasonId,
      seasonMatches: const [],
      preview: v,
    );
  }

  Widget _bottomBar() => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0F172A),
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _err ?? (_preview == null ? '' : 'Ağaç hazır.'),
              style: TextStyle(color: _err != null ? _red : _muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OutlinedButton(
            onPressed: _busy || _err != null
                ? null
                : () => _save(publish: false),
            child: const Text('Taslak Olarak Kaydet'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _busy || _err != null
                ? null
                : () => _save(publish: true),
            style: FilledButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: const Color(0xFF04120C),
            ),
            child: const Text('Ağacı Oluştur ve Yayınla'),
          ),
        ],
      ),
    ),
  );
}
