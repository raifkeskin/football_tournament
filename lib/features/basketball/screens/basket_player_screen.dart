import 'package:flutter/material.dart';

import '../../../core/services/photo_cutouts.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../share/player_season_poster.dart' show canShowPlayerPoster;
import '../posters/basket_match_posters.dart';
import '../services/basketball_service.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

/// Basketbolcu kartı (futbolcu kartı iskeleti): başlıkta arka plansız
/// (dekupe) fotoğraf, forma no, ad, takım, mevki, boy; sekmeler Özet
/// (şerit + Hücum / Savunma / Disiplin kategorileri, toplam ve maç başı),
/// Maçlar (maç maç; dokununca o maçın tüm detayı) ve Kariyer (sezon başına).
/// Sezonda tutulmayan istatistik hiçbir yerde görünmez.
class BasketPlayerScreen extends StatefulWidget {
  const BasketPlayerScreen({super.key, required this.player});

  final BasketPlayer player;

  static Future<void> open(BuildContext context, BasketPlayer player) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StyleScope(child: BasketPlayerScreen(player: player)),
        ),
      );

  @override
  State<BasketPlayerScreen> createState() => _BasketPlayerScreenState();
}

class _BasketPlayerScreenState extends State<BasketPlayerScreen> {
  static Color get _card => AppStyle.c(0xFF1E293B);
  static const _card2 = Color(0xFF172033);
  static const _muted = Color(0xFF8E98AD);
  static const _dim = Color(0xFF5D6780);
  static const _gold = Color(0xFFFFB347);
  static const _line = Color(0x14FFFFFF);
  static const _num = [FontFeature.tabularFigures()];

  int _tab = 0;
  final Set<String> _open = {};

  /// Oyuncunun sezonlarında tutulan istatistikler (birleşim).
  BasketRules _track = const BasketRules();

  late final Future<List<Map<String, dynamic>>> _seasons =
      BasketballService.playerSeasons(widget.player.id).then((rows) async {
        try {
          _track = await BasketballService.trackedAny(
            rows.map((r) => r['season_id'].toString()),
          );
        } catch (_) {}
        return rows;
      });

  late final Future<List<BasketPlayerGame>> _games =
      BasketballService.playerGames(widget.player.id);

  late final Future<String> _team = BasketballService.teamName(
    widget.player.teamId,
  );

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Basketbolcu',
      // Sezon afişi: futboldaki oyuncu afişiyle aynı yetki (oyuncu kendi
      // kartında, yöneticiler her kartta; ayar kapalıyken yalnız admin).
      actions: [
        if (canShowPlayerPoster(context, widget.player.id))
          AdminBarAction(
            icon: Icons.ios_share_rounded,
            tooltip: 'Sezon afişini paylaş',
            onPressed: () async {
              final rows = await _seasons;
              if (!context.mounted) return;
              if (rows.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Bu oyuncunun henüz sezon istatistiği yok.'),
                  ),
                );
                return;
              }
              await shareBasketPlayerPoster(
                context,
                player: widget.player,
                seasons: rows,
              );
            },
          ),
      ],
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _seasons,
        builder: (context, snap) {
          final rows = snap.data ?? const [];
          final loading = snap.connectionState != ConnectionState.done;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _hero(),
              _tabs(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: loading
                    ? const Padding(
                        padding: EdgeInsets.all(30),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : switch (_tab) {
                        0 => _summary(rows),
                        1 => _matches(),
                        _ => _career(rows),
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- başlık

  Widget _hero() {
    final p = widget.player;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            kAdminAccent.withValues(alpha: 0.5),
            AppStyle.c(0xFF111A2E),
          ],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(width: 96, height: 116, child: _photo(p.photoUrl)),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${p.jersey ?? '–'}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${p.name} ${p.surname}'.trim(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  FutureBuilder<String>(
                    future: _team,
                    builder: (context, s) => Text(
                      [
                        if ((s.data ?? '').isNotEmpty) s.data!,
                        if ((p.position ?? '').isNotEmpty)
                          '${p.position} · ${BasketPos.names[p.position] ?? ''}',
                        if (p.height != null) '${p.height} cm',
                      ].join('  ·  '),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Dekupe varsa arka plansız (alttan hizalı); yoksa yuvarlatılmış asıl
  /// fotoğraf; o da yoksa top ikonu.
  Widget _photo(String? photoUrl) {
    final url = (photoUrl ?? '').trim();
    if (url.isEmpty) {
      return const Align(
        alignment: Alignment.bottomCenter,
        child: Icon(
          Icons.sports_basketball_rounded,
          color: Colors.white38,
          size: 56,
        ),
      );
    }
    PhotoCutouts.ensureLoaded();
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: PhotoCutouts.map,
      builder: (context, map, _) {
        final cut = PhotoCutouts.visible(context) ? map[url] : null;
        if (cut == null || cut.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: AppStyle.r(14),
              child: WebSafeImage(url: url, fit: BoxFit.cover),
            ),
          );
        }
        return Align(
          alignment: Alignment.bottomCenter,
          child: WebSafeImage(url: cut, fit: BoxFit.contain),
        );
      },
    );
  }

  Widget _tabs() {
    const labels = ['Özet', 'Maçlar', 'Kariyer'];
    return Container(
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF111A2E),
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          for (final (i, l) in labels.indexed)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _tab = i),
                child: Container(
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: _tab == i ? kAdminAccent : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    l,
                    style: TextStyle(
                      color: _tab == i ? Colors.white : _muted,
                      fontWeight: _tab == i ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- özet

  Widget _summary(List<Map<String, dynamic>> rows) {
    final t = _track;
    int sum(String k) =>
        rows.fold(0, (s, r) => s + ((r[k] as num?)?.toInt() ?? 0));
    final games = sum('games');
    if (games == 0) return _empty('Henüz istatistik yok.');
    String avg(int v) => (v / games).toStringAsFixed(1);

    Widget kv(String label, String total, String per, {double? bar}) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                  if (bar != null) ...[
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: AppStyle.r(3),
                      child: LinearProgressIndicator(
                        value: bar,
                        minHeight: 6,
                        backgroundColor: const Color(0xFF33405A),
                        color: kAdminAccent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              width: 58,
              child: Text(
                total,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  fontFeatures: _num,
                ),
              ),
            ),
            SizedBox(
              width: 62,
              child: Text(
                per,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  fontFeatures: _num,
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget shot(String label, String made, String att) {
      final m = sum(made);
      if (!t.trackMisses) return kv(label, '$m', 'isabet');
      final a = sum(att);
      return kv(
        label,
        '$m/$a',
        a == 0 ? '–' : '%${(m * 100 / a).round()}',
        bar: a == 0 ? 0 : m / a,
      );
    }

    final reb = sum('rebounds');
    final rebLabel = t.reboundSplit && sum('oreb') + sum('dreb') > 0
        ? 'Ribaund (Hücum ${sum('oreb')} · Savunma ${sum('dreb')})'
        : 'Ribaund';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _strip([
          ('$games', 'MAÇ', null),
          ('${sum('points')}', 'SAYI', '${avg(sum('points'))} / maç'),
          if (t.trackRebounds) ('$reb', 'RİBAUND', '${avg(reb)} / maç'),
          if (t.trackAssists)
            ('${sum('assists')}', 'ASİST', '${avg(sum('assists'))} / maç'),
        ]),
        const SizedBox(height: 10),
        _category('HÜCUM', const Color(0xFFE2622B), [
          _colHead(),
          kv('Sayı', '${sum('points')}', avg(sum('points'))),
          if (t.trackAssists)
            kv('Asist', '${sum('assists')}', avg(sum('assists'))),
          shot('2 Sayılık', 'fg2_made', 'fg2_att'),
          shot('3 Sayılık', 'threes', 'fg3_att'),
          shot('Serbest Atış', 'free_throws', 'ft_att'),
        ]),
        if (t.trackRebounds || t.trackSteals || t.trackBlocks)
          _category('SAVUNMA', const Color(0xFF38BDF8), [
            if (t.trackRebounds) kv(rebLabel, '$reb', avg(reb)),
            if (t.trackSteals)
              kv('Top Çalma', '${sum('steals')}', avg(sum('steals'))),
            if (t.trackBlocks)
              kv('Blok', '${sum('blocks')}', avg(sum('blocks'))),
          ]),
        _category('DİSİPLİN', const Color(0xFFF87171), [
          if (t.trackTurnovers)
            kv('Top Kaybı', '${sum('turnovers')}', avg(sum('turnovers'))),
          kv('Faul', '${sum('fouls')}', avg(sum('fouls'))),
        ]),
      ],
    );
  }

  static const _headKey = ValueKey('colhead');

  Widget _colHead() => const Padding(
    key: _headKey,
    padding: EdgeInsets.fromLTRB(12, 6, 12, 0),
    child: Row(
      children: [
        Expanded(child: SizedBox()),
        SizedBox(
          width: 58,
          child: Text(
            'TOPLAM',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: _dim,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        SizedBox(
          width: 62,
          child: Text(
            'MAÇ BAŞI',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: _dim,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _category(String title, Color dot, List<Widget> rows) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: AppStyle.r(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _card2,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0 && rows[i - 1].key != _headKey)
              const Divider(height: 1, color: _line),
            r,
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  /// Üst şerit: (değer, başlık, maç başı).
  Widget _strip(List<(String, String, String?)> items) {
    return Container(
      decoration: BoxDecoration(
        color: _card,
        borderRadius: AppStyle.r(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (final (i, it) in items.indexed) ...[
              if (i > 0) const VerticalDivider(width: 1, color: _line),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Text(
                        it.$1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          height: 1,
                          fontFeatures: _num,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        it.$2,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (it.$3 != null)
                        Text(
                          it.$3!,
                          style: const TextStyle(
                            color: _gold,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------- maçlar

  Widget _matches() {
    final t = _track;
    return FutureBuilder<List<BasketPlayerGame>>(
      future: _games,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(30),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final games = snap.data ?? const <BasketPlayerGame>[];
        if (games.isEmpty) return _empty('Henüz maç yok.');
        final cols = <(String, int Function(BasketPlayerGame))>[
          ('SAYI', (g) => g.points),
          if (t.trackRebounds) ('RİB', (g) => g.rebounds),
          if (t.trackAssists) ('AST', (g) => g.n(BasketEventType.assist)),
        ];
        Widget cell(String v, {bool head = false, bool gold = false}) =>
            SizedBox(
              width: 40,
              child: Text(
                v,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: head ? _dim : (gold ? _gold : Colors.white),
                  fontSize: head ? 10 : 17,
                  fontWeight: FontWeight.w900,
                  fontFeatures: _num,
                ),
              ),
            );
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: _card,
            borderRadius: AppStyle.r(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: _card2,
                padding: const EdgeInsets.fromLTRB(12, 7, 30, 7),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'MAÇ',
                        style: TextStyle(
                          color: _dim,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    for (final c in cols) cell(c.$1, head: true),
                  ],
                ),
              ),
              for (final g in games) ...[
                InkWell(
                  onTap: () => setState(
                    () => _open.contains(g.matchId)
                        ? _open.remove(g.matchId)
                        : _open.add(g.matchId),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                    child: Row(
                      children: [
                        _result(g.won),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                g.opponent,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                [
                                  if (g.date != null) _date(g.date!),
                                  if (g.myScore != null && g.oppScore != null)
                                    '${g.myScore}-${g.oppScore}',
                                ].join(' · '),
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 11.5,
                                  fontFeatures: _num,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final (i, c) in cols.indexed)
                          cell('${c.$2(g)}', gold: i == 0),
                        SizedBox(
                          width: 22,
                          child: AnimatedRotation(
                            turns: _open.contains(g.matchId) ? 0.5 : 0,
                            duration: const Duration(milliseconds: 150),
                            child: const Icon(
                              Icons.expand_more_rounded,
                              size: 18,
                              color: _muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_open.contains(g.matchId)) _gameDetail(g),
                const Divider(height: 1, color: _line),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Maçın tüm detayı: şutlar + diğer tutulan istatistikler küçük kutularda.
  Widget _gameDetail(BasketPlayerGame g) {
    final t = _track;
    String shot(String made, String miss) => t.trackMisses
        ? '${g.n(made)}/${g.n(made) + g.n(miss)}'
        : '${g.n(made)}';
    final items = <(String, String)>[
      (shot(BasketEventType.pt2, BasketEventType.miss2), '2 SAYILIK'),
      (shot(BasketEventType.pt3, BasketEventType.miss3), '3 SAYILIK'),
      (shot(BasketEventType.pt1, BasketEventType.miss1), 'SERBEST ATIŞ'),
      if (t.trackRebounds && t.reboundSplit) ...[
        ('${g.n(BasketEventType.oreb)}', 'HÜCUM RİB.'),
        ('${g.n(BasketEventType.dreb)}', 'SAVUNMA RİB.'),
      ],
      if (t.trackSteals) ('${g.n(BasketEventType.steal)}', 'TOP ÇALMA'),
      if (t.trackBlocks) ('${g.n(BasketEventType.block)}', 'BLOK'),
      if (t.trackTurnovers) ('${g.n(BasketEventType.turnover)}', 'TOP KAYBI'),
      ('${g.n(BasketEventType.foul)}', 'FAUL'),
    ];
    return Container(
      color: const Color(0xFF182033),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = (c.maxWidth - 12) / 3;
          return Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final it in items)
                Container(
                  width: w,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: AppStyle.r(8),
                  ),
                  child: Column(
                    children: [
                      Text(
                        it.$1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          fontFeatures: _num,
                        ),
                      ),
                      Text(
                        it.$2,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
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

  Widget _result(bool? won) {
    final (txt, bg, fg) = switch (won) {
      true => ('G', const Color(0xFF4ADE80), AppStyle.c(0xFF0F172A)),
      false => ('M', const Color(0xFFF87171), AppStyle.c(0xFF0F172A)),
      null => ('–', const Color(0xFF475569), Colors.white),
    };
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppStyle.r(6),
      ),
      child: Text(
        txt,
        style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 11),
      ),
    );
  }

  static const _months = [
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

  String _date(DateTime d) => '${d.day} ${_months[d.month - 1]}';

  // -------------------------------------------------------------- kariyer

  Widget _career(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return _empty('Henüz istatistik yok.');
    return Column(children: [for (final r in rows) _seasonRow(r)]);
  }

  Widget _seasonRow(Map<String, dynamic> r) {
    final s = r['seasons'] as Map?;
    final league = (s?['leagues'] as Map?)?['name'] ?? '';
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final g = n('games');
    String pg(String k) => g == 0 ? '0' : (n(k) / g).toStringAsFixed(1);
    final t = _track;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: AppStyle.r(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$league',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${s?['name'] ?? ''} · $g maç',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            [
              '${pg('points')} SAYI',
              if (t.trackRebounds) '${pg('rebounds')} RİB',
              if (t.trackAssists) '${pg('assists')} AST',
            ].join('  '),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: Text(text, style: const TextStyle(color: Colors.white54)),
    ),
  );
}
