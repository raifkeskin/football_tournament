import 'package:flutter/material.dart';

import '../../../core/services/photo_cutouts.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../services/basketball_service.dart';

/// Basketbolcu kartı: forma no, pozisyon, boy; sezon ortalamaları
/// (sayı / ribaund / asist) ve basketbol kariyeri (sezon başına).
class BasketPlayerScreen extends StatefulWidget {
  const BasketPlayerScreen({super.key, required this.player});

  final BasketPlayer player;

  static Future<void> open(BuildContext context, BasketPlayer player) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BasketPlayerScreen(player: player),
        ),
      );

  @override
  State<BasketPlayerScreen> createState() => _BasketPlayerScreenState();
}

class _BasketPlayerScreenState extends State<BasketPlayerScreen> {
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

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    return AdminPageScaffold(
      title: 'Basketbolcu',
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _seasons,
        builder: (context, snap) {
          final rows = snap.data ?? const [];
          int sum(String k) =>
              rows.fold(0, (s, r) => s + ((r[k] as num?)?.toInt() ?? 0));
          final games = sum('games');
          String pct(String made, String att) {
            final t = sum(att);
            return t == 0 ? '–' : '%${(sum(made) * 100 / t).round()}';
          }

          final t = _track;
          String avg(String k) =>
              games == 0 ? '0.0' : (sum(k) / games).toStringAsFixed(1);
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
            children: [
              _card(p),
              const SizedBox(height: 14),
              Row(
                children: [
                  _stat('SAYI', avg('points'), 'maç başı'),
                  if (t.trackRebounds)
                    _stat('RİBAUND', avg('rebounds'), 'maç başı'),
                  if (t.trackAssists)
                    _stat('ASİST', avg('assists'), 'maç başı'),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _stat('MAÇ', '$games', 'toplam'),
                  _stat('SAYI', '${sum('points')}', 'toplam'),
                  _stat('ÜÇLÜK', '${sum('threes')}', 'toplam'),
                ],
              ),
              const SizedBox(height: 8),
              // Kaçan atış tutulmuyorsa yüzde yerine isabet sayısı.
              Row(
                children: t.trackMisses
                    ? [
                        _stat(
                          '2 SAYILIK',
                          pct('fg2_made', 'fg2_att'),
                          'isabet',
                        ),
                        _stat('3 SAYILIK', pct('threes', 'fg3_att'), 'isabet'),
                        _stat(
                          'SERBEST ATIŞ',
                          pct('free_throws', 'ft_att'),
                          'isabet',
                        ),
                      ]
                    : [
                        _stat('2 SAYILIK', '${sum('fg2_made')}', 'isabet'),
                        _stat('3 SAYILIK', '${sum('threes')}', 'isabet'),
                        _stat(
                          'SERBEST ATIŞ',
                          '${sum('free_throws')}',
                          'isabet',
                        ),
                      ],
              ),
              if (t.trackSteals || t.trackBlocks || t.trackTurnovers) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (t.trackSteals)
                      _stat('TOP ÇALMA', '${sum('steals')}', 'toplam'),
                    if (t.trackBlocks)
                      _stat('BLOK', '${sum('blocks')}', 'toplam'),
                    if (t.trackTurnovers)
                      _stat('TOP KAYBI', '${sum('turnovers')}', 'toplam'),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Text(
                'KARİYER',
                style: TextStyle(
                  color: kAdminAccent,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              if (snap.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Henüz istatistik yok.',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              else
                for (final r in rows) _seasonRow(r),
            ],
          );
        },
      ),
    );
  }

  /// Dekupe varsa arka plansız (alttan hizalı), yoksa asıl fotoğraf.
  Widget _photo(String url) {
    PhotoCutouts.ensureLoaded();
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: PhotoCutouts.map,
      builder: (context, map, _) {
        final cut = PhotoCutouts.visible(context) ? map[url] : null;
        if (cut == null || cut.isEmpty) {
          return WebSafeImage(url: url, fit: BoxFit.cover);
        }
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: 0.10),
                kAdminAccent.withValues(alpha: 0.35),
              ],
            ),
          ),
          alignment: Alignment.bottomCenter,
          child: WebSafeImage(url: cut, fit: BoxFit.contain),
        );
      },
    );
  }

  Widget _card(BasketPlayer p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            kAdminAccent.withValues(alpha: 0.45),
            const Color(0xFF1E293B),
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 84,
              height: 100,
              child: (p.photoUrl ?? '').isNotEmpty
                  ? _photo(p.photoUrl!)
                  : Container(
                      color: Colors.black26,
                      child: const Icon(
                        Icons.sports_basketball_rounded,
                        color: Colors.white38,
                        size: 40,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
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
                const SizedBox(height: 6),
                Text(
                  p.fullName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if ((p.position ?? '').isNotEmpty)
                      '${p.position} · ${BasketPos.names[p.position] ?? ''}',
                    if (p.height != null) '${p.height} cm',
                  ].join('   '),
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, String sub) => Expanded(
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: kAdminAccent,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          Text(
            sub,
            style: const TextStyle(color: Colors.white38, fontSize: 10.5),
          ),
        ],
      ),
    ),
  );

  Widget _seasonRow(Map<String, dynamic> r) {
    final s = r['seasons'] as Map?;
    final league = (s?['leagues'] as Map?)?['name'] ?? '';
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    final g = n('games');
    String pg(String k) => g == 0 ? '0' : (n(k) / g).toStringAsFixed(1);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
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
            '${pg('points')} SAY  ${pg('rebounds')} RİB  ${pg('assists')} AST',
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
}
