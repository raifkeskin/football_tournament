import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_page.dart';
import '../identity/admin_registrations_screen.dart';
import 'admin_video_watch_view.dart';

const _card = Color(0xFF1E293B);
const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);
Color get _accent => kAdminAccent;

/// Admin İstatistikler: kaynak kullanımı (trafik, depolama, Drive;
/// admin_usage_stats), kayıtlı kullanıcılar, futbolcular, etkin cihazlar ve
/// son 30 günde açılan cihazların sürüm dağılımı (admin_app_stats).
class AdminStatsScreen extends StatefulWidget {
  const AdminStatsScreen({super.key});

  @override
  State<AdminStatsScreen> createState() => _AdminStatsScreenState();
}

class _AdminStatsScreenState extends State<AdminStatsScreen> {
  late Future<Map<String, dynamic>> _future = _load();
  late Future<Map<String, dynamic>> _usage = _loadUsage();
  late Future<List<Map>> _adoption = _loadAdoption();

  /// Turnuva bazında kadroda / telefonu kayıtlı / uygulamaya kayıtlı.
  Future<List<Map>> _loadAdoption() async {
    final r = await Supabase.instance.client.rpc('admin_league_adoption');
    return [
      for (final v in (r as List? ?? const []))
        if (v is Map) v,
    ];
  }

  /// Sekmeler: 0 Genel, 1 Kayıtlar, 2 Cihazlar, 3 Videolar.
  int _tab = 0;
  Map<String, dynamic>? _d;
  int? _regCount;
  int? _watchCount;

  Future<Map<String, dynamic>> _load() async {
    final r = await Supabase.instance.client.rpc('admin_app_stats');
    final d = Map<String, dynamic>.from(r as Map);
    if (mounted) setState(() => _d = d);
    return d;
  }

  Future<Map<String, dynamic>> _loadUsage() async {
    final r = await Supabase.instance.client.rpc('admin_usage_stats');
    return Map<String, dynamic>.from(r as Map);
  }

  bool _collecting = false;

  /// Trafiği şimdi topla: son toplamadan bu ana kadarki kayıtlar tek sorguyla
  /// arka planda yazılır; birkaç saniye sonra kartlar yenilenir.
  Future<void> _collect() async {
    setState(() => _collecting = true);
    try {
      await Supabase.instance.client.rpc('usage_collect_now');
      // SMS bakiyesi: yeni sorgu at, yanıtı okuyup yaz.
      await Supabase.instance.client.rpc('sms_balance_refresh');
      await Future<void>.delayed(const Duration(seconds: 6));
      await Supabase.instance.client.rpc('sms_balance_refresh');
      if (!mounted) return;
      final u = _loadUsage();
      setState(() => _usage = u);
      await u;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Güncellenemedi: $e')));
      }
    } finally {
      if (mounted) setState(() => _collecting = false);
    }
  }

  Future<void> _refresh() async {
    final f = _load();
    final u = _loadUsage();
    final a = _loadAdoption();
    setState(() {
      _future = f;
      _usage = u;
      _adoption = a;
    });
    await Future.wait([f, u, a]);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    int total(String k) => ((d?['app_matrix'] as List?) ?? const []).fold<int>(
      0,
      (s, r) => s + (r is Map ? _num(r[k]) : 0),
    );
    final tabs = [
      ('Genel', d == null ? null : _num(d['users'])),
      ('Kayıtlar', _regCount),
      ('Cihazlar', d == null ? null : total('android') + total('ios')),
      ('Videolar', _watchCount),
    ];
    // Diğer yönetim ekranları gibi: geri tuşu üst bantta, başlık altında.
    return AdminPageScaffold(
      title: 'İstatistikler',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _tabButton(i, tabs[i].$1, tabs[i].$2)),
                ],
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                _statsTab(_general),
                AdminRegistrationsView(
                  onCount: (n) {
                    if (mounted && n != _regCount) {
                      setState(() => _regCount = n);
                    }
                  },
                ),
                _statsTab(_devices),
                AdminVideoWatchView(
                  onCount: (n) {
                    if (mounted && n != _watchCount) {
                      setState(() => _watchCount = n);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Sekme düğmesi: ad üstte, sayı alt satırda.
  Widget _tabButton(int i, String label, int? count) {
    final on = _tab == i;
    return Material(
      color: on ? _accent : _card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _tab = i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: on ? Colors.white : _muted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                count == null ? '–' : '$count',
                style: TextStyle(
                  color: on ? Colors.white : _soft,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statsTab(List<Widget> Function(Map<String, dynamic> d) build) =>
      FutureBuilder<Map<String, dynamic>>(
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
          if (!snap.hasData) {
            return Center(child: CircularProgressIndicator(color: _accent));
          }
          return RefreshIndicator(
            color: _accent,
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
              children: build(snap.data!),
            ),
          );
        },
      );

  List<Widget> _general(Map<String, dynamic> d) {
    int n(String k) => (d[k] as num?)?.toInt() ?? 0;
    return [
      FutureBuilder<Map<String, dynamic>>(
        future: _usage,
        builder: (context, u) => u.hasData
            ? _UsageSection(
                data: u.data!,
                collecting: _collecting,
                onCollect: _collect,
              )
            : const SizedBox.shrink(),
      ),
      _section('KULLANICILAR'),
      _grid([
        ('Hesabı olan', n('users')),
        ('Son 24 saatte giriş', n('users_24h')),
        ('Son 7 günde giriş', n('users_7d')),
        ('Son 7 günde yeni', n('users_new_7d')),
      ]),
      if (d['roles'] is Map) ...[
        _section('HESAP TÜRLERİ'),
        _grid([
          ('Sorumlu', _num(d['roles']['manager'])),
          ('Futbolcu', _num(d['roles']['player'])),
          ('Taraftar', _num(d['roles']['fan'])),
          ('Misafir', _num(d['roles']['guest'])),
          ('Diğer (admin vb.)', _num(d['roles']['other'])),
        ]),
      ],
      if (d['daily_new'] is List) ...[
        _section('GÜNLÜK YENİ · son 14 gün'),
        _dailyNew([
          for (final r in d['daily_new'] as List)
            if (r is Map) r,
        ]),
      ],
      _section('FUTBOLCULAR'),
      _grid([
        ('Toplam kayıt', n('players')),
        ('Hesabına bağlı', n('players_linked')),
        ('Bildirim izni veren', n('push_devices')),
      ]),
      FutureBuilder<List<Map>>(
        future: _adoption,
        builder: (context, a) {
          final rows = a.data ?? const <Map>[];
          if (rows.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _section('TURNUVA BAZINDA KATILIM · aktif kadro'),
              for (final r in rows) _adoptionCard(r),
            ],
          );
        },
      ),
    ];
  }

  /// Bir turnuvanın kartı: kadroda, telefonu kayıtlı, uygulamada (oranla).
  Widget _adoptionCard(Map r) {
    final total = _num(r['total']);
    final phone = _num(r['with_phone']);
    final reg = _num(r['registered']);
    final waiting = _num(r['phone_unregistered']);
    final pct = total == 0 ? 0 : (reg * 100 / total).round();
    Widget cell(String value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (r['name'] ?? '').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _soft,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (r['passive'] == true)
                Container(
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: _muted.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Pasif',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              cell('$total', 'Kadroda'),
              cell('$phone', 'Telefonu kayıtlı'),
              cell('$reg', 'Uygulamada · %$pct'),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 6,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: Colors.white.withValues(alpha: 0.1)),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: pct.clamp(0, 100) / 100,
                    child: ColoredBox(color: _accent),
                  ),
                ],
              ),
            ),
          ),
          if (waiting > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Telefonu kayıtlı ama uygulamada değil: $waiting',
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _devices(Map<String, dynamic> d) {
    int n(String k) => (d[k] as num?)?.toInt() ?? 0;
    final matrix = [
      for (final v in (d['app_matrix'] as List? ?? const []))
        if (v is Map) v,
    ];
    final os = [
      for (final v in (d['os'] as List? ?? const []))
        if (v is Map) v,
    ];
    final since = DateTime.tryParse(
      (d['tracking_since'] ?? '').toString(),
    )?.toLocal();
    return [
      _section('UYGULAMAYI AÇAN CİHAZLAR'),
      _grid([
        ('Son 24 saat', n('clients_1d')),
        ('Son 7 gün', n('clients_7d')),
        ('Son 30 gün', n('clients_30d')),
      ]),
      _section('UYGULAMA SÜRÜMÜ · kayıtlı kişi'),
      if (matrix.isEmpty)
        const Text('Henüz kayıt yok.', style: TextStyle(color: _muted))
      else
        _matrix(matrix),
      _section('TELEFON İŞLETİM SİSTEMİ'),
      _osCards(os),
      const SizedBox(height: 14),
      Text(
        'Her kayıtlı kişi (misafir hariç) bir kez, en son kullandığı telefondaki '
        'sürümle sayılır; web sayılmaz. Sürüm kaydı'
        '${since == null ? '' : ' ${since.day}.${since.month}.${since.year}'} '
        'tarihinde başladı; o tarihten beri uygulamayı açmamış kişiler '
        'görünmez. İşletim sistemi sürümü 1.0.8 (263) ve sonrasında bildirilir.',
        style: const TextStyle(color: _muted, fontSize: 12.5),
      ),
    ];
  }

  /// Uygulama sürümü × Android / iOS (kişi sayısı); eski sürümler turuncu.
  Widget _matrix(List<Map> rows) {
    const head = TextStyle(
      color: _muted,
      fontSize: 12,
      fontWeight: FontWeight.w800,
    );
    final latest = rows.isEmpty ? '' : '${rows.first['version']}';
    final major = latest.split('+').first;
    String label(String v) {
      final p = v.split('+');
      return p.length == 2 ? '${p[0]} (${p[1]})' : v;
    }

    int ta = 0, ti = 0;
    for (final r in rows) {
      ta += _num(r['android']);
      ti += _num(r['ios']);
    }
    Widget row(String l, int a, int i, {bool bold = false, Color? color}) {
      final st = TextStyle(
        color: color ?? (bold ? Colors.white : _soft),
        fontSize: 13.5,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      Widget c(int v, {bool b = false}) => SizedBox(
        width: 58,
        child: Text(
          v == 0 ? '–' : '$v',
          textAlign: TextAlign.right,
          style: v == 0
              ? st.copyWith(color: _muted)
              : (b ? st.copyWith(fontWeight: FontWeight.w800) : st),
        ),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(l, style: st)),
            c(a),
            c(i),
            c(a + i, b: true),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Expanded(child: Text('Sürüm', style: head)),
              SizedBox(
                width: 58,
                child: Text('Android', textAlign: TextAlign.right, style: head),
              ),
              SizedBox(
                width: 58,
                child: Text('iOS', textAlign: TextAlign.right, style: head),
              ),
              SizedBox(
                width: 58,
                child: Text('Toplam', textAlign: TextAlign.right, style: head),
              ),
            ],
          ),
          const Divider(color: Colors.white12, height: 10),
          for (final r in rows)
            row(
              label('${r['version']}'),
              _num(r['android']),
              _num(r['ios']),
              color: '${r['version']}'.split('+').first == major
                  ? null
                  : const Color(0xFFF5A25D),
            ),
          const Divider(color: Colors.white24, height: 10),
          row('Toplam', ta, ti, bold: true),
        ],
      ),
    );
  }

  /// İşletim sistemi ana sürümleri: Android ve iOS yan yana.
  Widget _osCards(List<Map> os) {
    Widget card(String platform, String title, Color color, String prefix) {
      final rows = [
        for (final r in os)
          if (r['platform'] == platform) r,
      ];
      final known = [
        for (final r in rows)
          if (r['os'] != '?') r,
      ];
      final unknown = rows
          .where((r) => r['os'] == '?')
          .fold<int>(0, (s, r) => s + _num(r['users']));
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(color: color, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            for (final r in known)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$prefix ${r['os']}',
                        style: const TextStyle(color: _soft, fontSize: 13.5),
                      ),
                    ),
                    Text(
                      '${r['users']}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            if (unknown > 0)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Bilinmiyor (eski sürüm)',
                        style: TextStyle(color: _muted, fontSize: 12.5),
                      ),
                    ),
                    Text(
                      '$unknown',
                      style: const TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: card('android', 'Android', const Color(0xFF34D399), 'Android'),
        ),
        const SizedBox(width: 8),
        Expanded(child: card('ios', 'iOS', const Color(0xFF7FB4FF), 'iOS')),
      ],
    );
  }

  static int _num(dynamic v) => (v as num?)?.toInt() ?? 0;

  /// Gün gün yeni hesaplar (role göre) ve ilk kez açılan cihazlar.
  Widget _dailyNew(List<Map> rows) {
    const cols = [
      ('manager', 'Sor.'),
      ('player', 'Fut.'),
      ('fan', 'Tar.'),
      ('guest', 'Mis.'),
      ('devices', 'Cihaz'),
    ];
    const head = TextStyle(
      color: _muted,
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
    );
    Widget cell(String t, TextStyle st, {double w = 44}) => SizedBox(
      width: w,
      child: Text(t, textAlign: TextAlign.center, style: st),
    );
    final totals = {
      for (final (k, _) in cols) k: rows.fold<int>(0, (s, r) => s + _num(r[k])),
    };
    Widget row(String label, int Function(String) v, {bool bold = false}) {
      final st = TextStyle(
        color: bold ? Colors.white : _soft,
        fontSize: 13,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label, style: st)),
            for (final (k, _) in cols)
              cell(
                v(k) == 0 ? '·' : '${v(k)}',
                v(k) == 0 ? st.copyWith(color: _muted) : st,
              ),
          ],
        ),
      );
    }

    const months = [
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
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: Text('Gün', style: head)),
              for (final (_, t) in cols) cell(t, head),
            ],
          ),
          const Divider(color: Colors.white12, height: 10),
          for (final r in rows)
            row(() {
              final dt = DateTime.tryParse((r['day'] ?? '').toString());
              return dt == null ? '' : '${dt.day} ${months[dt.month - 1]}';
            }(), (k) => _num(r[k])),
          const Divider(color: Colors.white12, height: 10),
          row('Toplam', (k) => totals[k] ?? 0, bold: true),
          const SizedBox(height: 4),
          const Text(
            'Sor. = takım/bölge sorumlusu, kurucu · Mis. = misafir girişi · '
            'Cihaz = uygulamayı o gün ilk kez açan cihaz. Hesap, bugünkü '
            'rolüne göre sayılır.',
            style: TextStyle(color: _muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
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

  Widget _grid(List<(String, int)> items) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (label, value) in items)
        Container(
          width: 160,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$value',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(color: _muted, fontSize: 12.5),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Kaynak kullanımı: bu ayın trafiği (önbelleksiz / önbellekli), depolama ve
/// Drive arşivi; kotaya göre çubuk (%60'ta sarı, %80'de kırmızı), son 30 gün
/// günlük trafik ve en çok yer kaplayan turnuvalar.
class _UsageSection extends StatelessWidget {
  const _UsageSection({
    required this.data,
    required this.collecting,
    required this.onCollect,
  });

  final Map<String, dynamic> data;
  final bool collecting;
  final VoidCallback onCollect;

  static String gb(num bytes) {
    final g = bytes / 1e9;
    if (g >= 10) return '${g.toStringAsFixed(0)} GB';
    if (g >= 1) return '${g.toStringAsFixed(1)} GB';
    return '${(bytes / 1e6).toStringAsFixed(0)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final q = data['quotas'] is Map ? data['quotas'] as Map : const {};
    final month = data['month'] is Map ? data['month'] as Map : const {};
    num m(String kind, String k) => ((month[kind] as Map?)?[k] as num?) ?? 0;
    num sum(String k) =>
        month.keys.fold<num>(0, (a, kind) => a + m(kind.toString(), k));
    final storage = data['storage'] is Map ? data['storage'] as Map : const {};
    num st(String b) => ((storage[b] as Map?)?['bytes'] as num?) ?? 0;
    final storageTotal = storage.keys.fold<num>(
      0,
      (a, b) => a + st(b.toString()),
    );
    final drive = data['drive'] is Map ? data['drive'] as Map : null;
    final driveBy = drive?['by_league'] is Map
        ? (drive!['by_league'] as Map).entries
              .where((e) => !e.key.toString().startsWith('.'))
              .toList()
        : <MapEntry>[];
    driveBy.sort((a, b) => (b.value as num).compareTo(a.value as num));
    final daily = [
      for (final d in (data['daily'] as List? ?? const []))
        if (d is Map) d,
    ];
    final leagues = [
      for (final l in (data['storage_leagues'] as List? ?? const []))
        if (l is Map) l,
    ];
    final since = DateTime.tryParse(
      (data['collected_since'] ?? '').toString(),
    )?.toLocal();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 0, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'KAYNAK KULLANIMI · bu ay',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: collecting ? null : onCollect,
                style: TextButton.styleFrom(foregroundColor: _accent),
                icon: collecting
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _accent,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Şimdi güncelle'),
              ),
            ],
          ),
        ),
        _meter(
          'Trafik',
          sum('bytes'),
          (q['egress_gb'] as num?) ?? 250,
          'Video ${gb(m('video', 'bytes'))} · Fotoğraf ${gb(m('dosya', 'bytes'))}',
        ),
        _meter(
          'Önbellekli trafik',
          sum('cached'),
          (q['cached_egress_gb'] as num?) ?? 250,
          'Video ${gb(m('video', 'cached'))} · Fotoğraf ${gb(m('dosya', 'cached'))}',
        ),
        _meter(
          'Depolama',
          storageTotal,
          (q['storage_gb'] as num?) ?? 100,
          'Videolar ${gb(st('clips'))} · Fotoğraflar ${gb(st('media'))}',
        ),
        _smsCard(data['sms']),
        if (drive != null)
          _meter(
            'Drive arşivi',
            (drive['bytes'] as num?) ?? 0,
            null,
            [
              for (final e in driveBy.take(2)) '${e.key} ${gb(e.value as num)}',
            ].join(' · '),
          ),
        if (daily.isNotEmpty) _dailyChart(daily),
        if (leagues.isNotEmpty) ...[
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Depolamada en çok yer kaplayan turnuvalar',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                for (final l in leagues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            (l['league'] ?? '').toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _soft, fontSize: 13),
                          ),
                        ),
                        Text(
                          gb((l['bytes'] as num?) ?? 0),
                          style: const TextStyle(
                            color: _soft,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
          child: Text(
            since == null
                ? 'Trafik ölçümü ilk toplamadan sonra görünür.'
                : 'Trafik ${since.day}.${since.month}.${since.year} tarihinden '
                      'beri ölçülüyor. Uygulama verisinin (listeler, skorlar) '
                      'boyutu kayıtlarda yazmadığı için dahil değil; asıl yük '
                      'video ve fotoğraf. Her gece 04:00\'te kendiliğinden '
                      'güncellenir; %60\'ta sarı, %80\'de kırmızı Telegram '
                      'uyarısı gelir (kırmızıda video freni).',
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  /// İletiMerkezi SMS bakiyesi; eşiğin altındaysa kırmızı (Telegram uyarısı
  /// veritabanından gider).
  Widget _smsCard(dynamic raw) {
    final m = raw is Map ? raw : const {};
    final bal = (m['balance'] as num?)?.toInt();
    final thr = (m['threshold'] as num?)?.toInt() ?? 1000;
    final at = DateTime.tryParse('${m['at'] ?? ''}')?.toLocal();
    String n(int v) => v.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    final low = bal != null && bal < thr;
    String two(int v) => v.toString().padLeft(2, '0');
    final sub = bal == null
        ? 'Bakiye ilk sorgudan sonra görünür.'
        : '${n(thr)} SMS altına inince Telegram uyarısı gelir'
              '${at == null ? '' : ' · ${two(at.hour)}:${two(at.minute)} itibarıyla'}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'SMS bakiyesi',
                style: TextStyle(color: _soft, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              Text(
                bal == null ? '—' : '${n(bal)} SMS',
                style: TextStyle(
                  color: low ? const Color(0xFFF87171) : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(sub, style: const TextStyle(color: _muted, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _meter(String label, num used, num? quotaGb, String sub) {
    final ratio = quotaGb == null || quotaGb <= 0
        ? null
        : (used / (quotaGb * 1e9)).clamp(0.0, 1.0).toDouble();
    final color = ratio == null || ratio < 0.6
        ? _accent
        : ratio < 0.8
        ? const Color(0xFFFBBF24)
        : const Color(0xFFF87171);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: _soft,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                quotaGb == null ? gb(used) : '${gb(used)} / $quotaGb GB',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                color: color,
                backgroundColor: Colors.white12,
              ),
            ),
          ],
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(sub, style: const TextStyle(color: _muted, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  /// Son 30 gün: günlük trafik (önbelleksiz yeşil, önbellekli soluk).
  Widget _dailyChart(List<Map> daily) {
    num total(Map d) =>
        ((d['bytes'] as num?) ?? 0) + ((d['cached'] as num?) ?? 0);
    final peak = daily.fold<num>(0, (a, d) => total(d) > a ? total(d) : a);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Günlük trafik',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
              const Spacer(),
              Text(
                'en yüksek ${gb(peak)}',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final d in daily)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: peak == 0
                                ? 0
                                : 56 * ((d['cached'] as num?) ?? 0) / peak,
                            color: _accent.withValues(alpha: 0.35),
                          ),
                          Container(
                            height: peak == 0
                                ? 0
                                : 56 * ((d['bytes'] as num?) ?? 0) / peak,
                            color: _accent,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
