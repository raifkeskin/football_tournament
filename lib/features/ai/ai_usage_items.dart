import 'package:flutter/material.dart';

import '../../core/utils/team_name.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';

/// Yapay Zekâ Yönetimi › İşler: kalem tanımları, ham kayıt ve detay ekranı.
///
/// Ana ekranda yalnız kalemler ve kullanım sayıları görünür; fiyat yalnız
/// detayda. Her $ tutarın yanında TL karşılığı, işlemin yapıldığı günkü
/// kurla (ai_usage_log.cost_try) yazılır.

class AiUsageItem {
  const AiUsageItem(
    this.key,
    this.name,
    this.desc,
    this.icon, {
    this.backup = false,
  });

  final String key;
  final String name;
  final String desc;
  final IconData icon;

  /// Yedek yöntem: bilgisayar kapalıyken ya da YouTube engellediğinde
  /// sunucuda gol kesiti bulmak için kullanılan adımlar.
  final bool backup;
}

const kAiUsageItems = <AiUsageItem>[
  AiUsageItem(
    'goals',
    'Gol kesitleri',
    'Yayında golleri bulur, kesit çıkarır',
    Icons.movie_outlined,
  ),
  AiUsageItem(
    'moments',
    'Önemli anlar',
    'Kurtarış, direk, kaçan pozisyon gibi anları bulur',
    Icons.sports_handball_rounded,
  ),
  AiUsageItem(
    'news_post',
    'Maç sonucu haberi',
    'Maç bitince haber metnini yazar',
    Icons.newspaper_outlined,
  ),
  AiUsageItem(
    'news_pre',
    'Maç önü haberi',
    'Maçtan önce tanıtım haberini yazar',
    Icons.event_note_outlined,
  ),
  AiUsageItem(
    'esame',
    'Esame kâğıdı okuma',
    'Fotoğraftaki esameden oyuncuları okur',
    Icons.document_scanner_outlined,
  ),
  AiUsageItem(
    'news_day',
    'Günün haberi',
    'Günün maçlarını tek haberde toplar',
    Icons.view_day_outlined,
  ),
  AiUsageItem(
    'h2h',
    'Karşılaşma görseli',
    'İki takımın karşılaşma afişini üretir',
    Icons.face_retouching_natural_rounded,
  ),
  AiUsageItem(
    'kickoff',
    'Başlama anı bulma',
    'Videoda maçın başladığı yeri bulur',
    Icons.play_circle_outline_rounded,
    backup: true,
  ),
  AiUsageItem(
    'clock',
    'Tabela saati okuma',
    'Ekrandaki maç saatini video zamanıyla eşler',
    Icons.timer_outlined,
    backup: true,
  ),
  AiUsageItem(
    'second_half',
    '2. yarı başlangıcı',
    '2. yarının videoda başladığı yeri bulur',
    Icons.skip_next_outlined,
    backup: true,
  ),
  AiUsageItem(
    'full',
    'Tam maç taraması',
    'Maça gol girilmemişse videonun tamamını tarar',
    Icons.manage_search_rounded,
    backup: true,
  ),
];

/// Bilinmeyen (yeni) bir purpose da kaybolmasın.
AiUsageItem aiUsageItemOf(String key) =>
    kAiUsageItems.where((i) => i.key == key).firstOrNull ??
    AiUsageItem(key, key, 'Diğer işlem', Icons.auto_awesome_outlined);

class AiUsageRow {
  AiUsageRow(Map r)
    : at = DateTime.tryParse('${r['at'] ?? ''}')?.toLocal(),
      purpose = '${r['purpose'] ?? ''}',
      model = '${r['model'] ?? ''}',
      matchId = r['match_id']?.toString(),
      home = shortTeamName('${r['home_name'] ?? ''}'),
      away = shortTeamName('${r['away_name'] ?? ''}'),
      season = '${r['season_name'] ?? ''}',
      videoTokens = (r['video_tokens'] as num?)?.toInt() ?? 0,
      outputTokens = (r['output_tokens'] as num?)?.toInt() ?? 0,
      usd = (r['cost_usd'] as num?)?.toDouble() ?? 0,
      tl = (r['cost_try'] as num?)?.toDouble() ?? 0;

  final DateTime? at;
  final String purpose;
  final String model;
  final String? matchId;
  final String home;
  final String away;
  final String season;
  final int videoTokens;
  final int outputTokens;
  final double usd;

  /// İşlem günündeki kurla TL.
  final double tl;

  String get matchName =>
      home.isEmpty && away.isEmpty ? 'Maç dışı' : '$home – $away';

  String get modelLabel => model.contains('pro')
      ? 'Pro'
      : model.contains('banana') || model.contains('image')
      ? 'Görsel'
      : 'Flash';
}

const _monthsShort = [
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

String _two(int n) => n.toString().padLeft(2, '0');

String _group(String whole) =>
    whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// 0.0234 → "0,023 $" (küçük tutarlar 3 basamak).
String fmtUsd(double v) {
  final d = v.abs() < 0.1 && v != 0 ? 3 : 2;
  return '${v.toStringAsFixed(d).replaceAll('.', ',')} \$';
}

/// 1234.5 → "1.234,50 TL"
String fmtTl(double v) {
  final p = v.toStringAsFixed(2).split('.');
  return '${_group(p[0])},${p[1]} TL';
}

/// "0,26 $ · 13,25 TL" — $ her yerde TL karşılığıyla.
String fmtUsdTl(double usd, double tl) => '${fmtUsd(usd)} · ${fmtTl(tl)}';

String fmtCount(int n) => _group('$n');

String fmtDay(DateTime? d) =>
    d == null ? '' : '${d.day} ${_monthsShort[d.month - 1]}';

String fmtDayTime(DateTime? d) =>
    d == null ? '' : '${fmtDay(d)} ${_two(d.hour)}:${_two(d.minute)}';

class _Sum {
  int n = 0;
  double usd = 0;
  double tl = 0;
  final Set<String> matches = {};
  DateTime? first;
  DateTime? last;

  void add(AiUsageRow r) {
    n++;
    usd += r.usd;
    tl += r.tl;
    if (r.matchId != null) matches.add(r.matchId!);
    final at = r.at;
    if (at != null) {
      if (first == null || at.isBefore(first!)) first = at;
      if (last == null || at.isAfter(last!)) last = at;
    }
  }
}

/// Kalem detayı ([item] dolu) ya da toplam detayı ([item] null).
class AiUsageDetailScreen extends StatefulWidget {
  const AiUsageDetailScreen({
    super.key,
    required this.rows,
    required this.scope,
    this.item,
  });

  /// Seçili turnuva + dönem için ham kayıtlar (yeniden eskiye).
  final List<AiUsageRow> rows;

  /// "Turnuva · Aralık 2026" gibi.
  final String scope;
  final AiUsageItem? item;

  @override
  State<AiUsageDetailScreen> createState() => _AiUsageDetailScreenState();
}

class _AiUsageDetailScreenState extends State<AiUsageDetailScreen> {
  final Set<String> _open = {};

  List<AiUsageRow> get _rows => widget.item == null
      ? widget.rows
      : [
          for (final r in widget.rows)
            if (r.purpose == widget.item!.key) r,
        ];

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final rows = _rows;
    final sum = _Sum();
    for (final r in rows) {
      sum.add(r);
    }
    // Maçlara göre (maç dışı kayıtlar tek satırda).
    final byMatch = <String, List<AiUsageRow>>{};
    for (final r in rows) {
      (byMatch[r.matchId ?? ''] ??= []).add(r);
    }
    final matchKeys = byMatch.keys.toList();
    if (item == null) {
      // Toplamda en pahalı maç üstte.
      double cost(String k) => byMatch[k]!.fold(0.0, (a, r) => a + r.usd);
      matchKeys.sort((a, b) => cost(b).compareTo(cost(a)));
    }
    final perMatch = sum.matches.isEmpty ? null : sum.usd / sum.matches.length;
    final perMatchTl = sum.matches.isEmpty ? null : sum.tl / sum.matches.length;

    return AdminPageScaffold(
      title: item?.name ?? 'Toplam Detayı',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              [?item?.desc, widget.scope].join(' · '),
              style: const TextStyle(color: kAdminMuted, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                _Box(label: 'Kullanım', value: fmtCount(sum.n)),
                const SizedBox(width: 8),
                _Box(label: 'Maç', value: fmtCount(sum.matches.length)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                _Box(
                  label: 'Toplam',
                  value: fmtTl(sum.tl),
                  sub: fmtUsd(sum.usd),
                ),
                const SizedBox(width: 8),
                _Box(
                  label: 'İşlem başı',
                  value: sum.n == 0 ? '—' : fmtTl(sum.tl / sum.n),
                  sub: sum.n == 0 ? '' : fmtUsd(sum.usd / sum.n),
                ),
              ],
            ),
          ),
          if (perMatch != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(
                [
                  'Maç başı ortalama ${fmtUsdTl(perMatch, perMatchTl!)}',
                  if (sum.first != null)
                    '${fmtDay(sum.first)} – ${fmtDay(sum.last)}',
                ].join(' · '),
                style: const TextStyle(color: kAdminMuted, fontSize: 12),
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(
              'TL tutarlar işlemin yapıldığı günkü TCMB kuruyla.',
              style: TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ),
          if (item == null) ..._itemShares(rows, sum),
          _Header(
            item == null ? 'MAÇLARA GÖRE' : 'MAÇLAR',
            trailing: 'Dokun: tek tek işlemler',
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Bu dönemde kullanım yok.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kAdminMuted),
              ),
            )
          else
            for (final k in matchKeys) ..._matchRows(k, byMatch[k]!, item),
        ],
      ),
    );
  }

  /// Toplam detayında kalemlere göre pay.
  List<Widget> _itemShares(List<AiUsageRow> rows, _Sum total) {
    final by = <String, _Sum>{};
    for (final r in rows) {
      (by[r.purpose] ??= _Sum()).add(r);
    }
    final keys = by.keys.toList()
      ..sort((a, b) => by[b]!.usd.compareTo(by[a]!.usd));
    final max = keys.isEmpty ? 1.0 : by[keys.first]!.usd;
    return [
      const _Header('KALEMLERE GÖRE'),
      for (final k in keys)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        aiUsageItemOf(k).name,
                        if (aiUsageItemOf(k).backup) 'yedek',
                      ].join(' · '),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  Text(
                    '${fmtUsdTl(by[k]!.usd, by[k]!.tl)} · '
                    '%${total.usd == 0 ? 0 : (by[k]!.usd / total.usd * 100).round()}',
                    style: const TextStyle(
                      color: kAdminMuted,
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: max == 0 ? 0 : by[k]!.usd / max,
                  minHeight: 6,
                  backgroundColor: const Color(0xFF1E293B),
                  color: aiUsageItemOf(k).backup ? kAdminMuted : kAdminAccent,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _matchRows(
    String key,
    List<AiUsageRow> list,
    AiUsageItem? item,
  ) {
    final s = _Sum();
    for (final r in list) {
      s.add(r);
    }
    final first = list.first;
    final open = _open.contains(key);
    final kinds = item != null
        ? ''
        : {for (final r in list) aiUsageItemOf(r.purpose).name}.join(', ');
    return [
      InkWell(
        onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  fmtDay(s.first),
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.matchName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ['${s.n} işlem', if (kinds.isNotEmpty) kinds].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kAdminMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmtTl(s.tl),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    fmtUsd(s.usd),
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ],
              ),
              Icon(
                open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                color: kAdminMuted,
                size: 20,
              ),
            ],
          ),
        ),
      ),
      if (open)
        Container(
          color: const Color(0xFF131D31),
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            children: [
              for (final r in list)
                Padding(
                  padding: const EdgeInsets.fromLTRB(64, 7, 16, 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            fmtDayTime(r.at),
                            if (item == null) aiUsageItemOf(r.purpose).name,
                            r.modelLabel,
                            if (r.videoTokens > 0)
                              'görüntü ${fmtCount(r.videoTokens)}',
                            if (r.outputTokens > 0)
                              'çıktı ${fmtCount(r.outputTokens)}',
                          ].join(' · '),
                          style: const TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        fmtUsdTl(r.usd, r.tl),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
            ),
        ],
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.label, required this.value, this.sub = ''});

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            if (sub.isNotEmpty)
              Text(
                sub,
                style: const TextStyle(color: kAdminMuted, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}
