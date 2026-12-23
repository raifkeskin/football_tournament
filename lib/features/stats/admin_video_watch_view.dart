import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_page.dart';

const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);
const _line = Color(0x1FFFFFFF);
Color get _accent => kAdminAccent;

int _n(Object? v) => (v as num?)?.round() ?? 0;

/// Süre: "45 sn", "3 dk 20 sn", "2 sa 5 dk".
String _dur(Object? v) {
  final s = _n(v);
  if (s < 60) return '$s sn';
  if (s < 3600) return '${s ~/ 60} dk${s % 60 == 0 ? '' : ' ${s % 60} sn'}';
  return '${s ~/ 3600} sa ${(s % 3600) ~/ 60} dk';
}

String _date(Object? v) {
  final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
  if (d == null) return '';
  String two(int x) => x.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}

String _surface(Object? v) => switch ('$v') {
  'story' => 'Haftanın Golleri',
  'award' => 'Haftanın Enleri',
  'summary' => 'Maç Özeti',
  _ => 'Kesit',
};

/// Admin İstatistikler › Videolar: video izlenme kaydı (clip_watches).
/// Haftalık toplam, en çok izlenenler; videoya dokununca kim, kaç kez,
/// ne kadar izledi. Yalnız yeni sürümde (izlenme kaydı olan) sayılır.
class AdminVideoWatchView extends StatefulWidget {
  const AdminVideoWatchView({super.key, this.onCount});

  /// Son 7 gündeki izlenme sayısı (sekme düğmesi için).
  final ValueChanged<int>? onCount;

  @override
  State<AdminVideoWatchView> createState() => _AdminVideoWatchViewState();
}

class _AdminVideoWatchViewState extends State<AdminVideoWatchView> {
  static const _periods = [(7, '7 gün'), (30, '30 gün'), (365, '1 yıl')];
  int _days = 7;
  late Future<(List<Map>, List<Map>)> _future = _load();

  Future<(List<Map>, List<Map>)> _load() async {
    final db = Supabase.instance.client;
    final r = await Future.wait([
      db.rpc('admin_clip_watch_top', params: {'p_days': _days}),
      db.rpc('admin_clip_watch_weeks', params: {'p_weeks': 8}),
    ]);
    List<Map> list(Object? v) => [
      for (final x in (v as List? ?? const []))
        if (x is Map) x,
    ];
    final top = list(r[0]);
    final weeks = list(r[1]);
    if (_days == 7) {
      widget.onCount?.call(top.fold<int>(0, (s, x) => s + _n(x['views'])));
    }
    return (top, weeks);
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  void _setDays(int d) {
    if (d == _days) return;
    _days = d;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<Map>, List<Map>)>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Text(
              'Okunamadı: ${snap.error}',
              style: const TextStyle(color: _muted),
            ),
          );
        }
        final data = snap.data;
        return RefreshIndicator(
          color: _accent,
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _section('HAFTALIK · son 8 hafta'),
              if (data == null)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: _accent),
                  ),
                )
              else if (data.$2.isEmpty)
                _empty()
              else
                for (final w in data.$2) _weekRow(w),
              _section('EN ÇOK İZLENENLER'),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final (d, label) in _periods)
                      ChoiceChip(
                        label: Text(label),
                        selected: _days == d,
                        onSelected: (_) => _setDays(d),
                        selectedColor: _accent,
                        labelStyle: TextStyle(
                          color: _days == d ? Colors.white : _soft,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              if (data != null && data.$1.isEmpty) _empty(),
              if (data != null)
                for (final v in data.$1) _videoRow(context, v),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  'Gerçek oynama süresi sayılır (duraklatma ve arka plan '
                  'sayılmaz). Yalnız izlenme kaydı olan yeni sürümden '
                  'izleyenler görünür; YouTube uygulamasında açılan videolar '
                  'sayılmaz. Ayrıntılı kayıt 12 ay tutulur.',
                  style: TextStyle(color: _muted, fontSize: 12.5),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Text(
      t,
      style: const TextStyle(
        color: _muted,
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _empty() => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Text('Henüz kayıt yok.', style: TextStyle(color: _muted)),
  );

  Widget _row({required Widget child, VoidCallback? onTap}) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: child,
    ),
  );

  Widget _weekRow(Map w) {
    final d = DateTime.tryParse('${w['week']}');
    final label = d == null
        ? '${w['week']}'
        : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} haftası';
    return _row(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${_n(w['viewers'])} kişi · ${_n(w['minutes'])} dk · '
                  'MP4 ${_n(w['mp4'])} · YouTube ${_n(w['youtube'])}',
                  style: const TextStyle(color: _muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          _bigNumber(_n(w['views']), 'izlenme'),
        ],
      ),
    );
  }

  Widget _bigNumber(int v, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        '$v',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      Text(label, style: const TextStyle(color: _muted, fontSize: 11.5)),
    ],
  );

  Widget _videoRow(BuildContext context, Map v) {
    final sub = [
      if ('${v['match'] ?? ''}'.isNotEmpty) '${v['match']}',
      if ('${v['league'] ?? ''}'.isNotEmpty) '${v['league']}',
    ].join(' · ');
    return _row(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ViewersPage(video: v),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${v['title'] ?? 'Video'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _soft, fontSize: 12.5),
                  ),
                Text(
                  '${_surface(v['surface'])} · ${_n(v['viewers'])} kişi · '
                  'ort. %${_n(v['avg_pct'])} · ${_n(v['completed'])} sonuna kadar · '
                  '${_dur(v['watched'])}',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _bigNumber(_n(v['views']), 'izlenme'),
        ],
      ),
    );
  }
}

/// Bir videoyu kim, kaç kez, ne kadar izledi.
class _ViewersPage extends StatelessWidget {
  const _ViewersPage({required this.video});

  final Map video;

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: '${video['title'] ?? 'Video'}',
      body: FutureBuilder<dynamic>(
        future: Supabase.instance.client.rpc(
          'admin_clip_watch_viewers',
          params: {'p_ref': video['ref']},
        ),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'Okunamadı: ${snap.error}',
                style: const TextStyle(color: _muted),
              ),
            );
          }
          if (!snap.hasData) {
            return Center(child: CircularProgressIndicator(color: _accent));
          }
          final rows = [
            for (final x in (snap.data as List? ?? const []))
              if (x is Map) x,
          ];
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  [
                    if ('${video['match'] ?? ''}'.isNotEmpty) '${video['match']}',
                    '${_n(video['views'])} izlenme · ${rows.length} kişi',
                  ].join('\n'),
                  style: const TextStyle(color: _muted, fontSize: 13),
                ),
              ),
              for (final r in rows)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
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
                              '${r['name'] ?? 'Kullanıcı'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${_n(r['times'])} kez · ${_dur(r['watched'])} · '
                              '${_date(r['last_at'])}'
                              '${'${r['platform'] ?? ''}'.isEmpty ? '' : ' · ${r['platform']}'}',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (r['completed'] == true)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(
                                Icons.check_circle_rounded,
                                size: 16,
                                color: _accent,
                              ),
                            ),
                          Text(
                            '%${_n(r['max_pct'])}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
