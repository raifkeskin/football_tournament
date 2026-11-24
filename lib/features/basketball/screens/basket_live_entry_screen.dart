import 'package:flutter/material.dart';

import '../../../core/widgets/admin_page.dart';
import '../services/basketball_service.dart';
import 'basket_match_screen.dart';

/// Basketbol canlı giriş (gözlemci / turnuva yöneticisi): oyuncuya dokun →
/// +1 / +2 / +3 / Ribaund / Asist / Faul. Çeyrek başlat-ilerlet, maçı bitir,
/// son olayı geri al. Skor sunucuda olaylardan hesaplanır.
class BasketLiveEntryScreen extends StatefulWidget {
  const BasketLiveEntryScreen({super.key, required this.data});

  final BasketMatchData data;

  @override
  State<BasketLiveEntryScreen> createState() => _BasketLiveEntryScreenState();
}

class _BasketLiveEntryScreenState extends State<BasketLiveEntryScreen> {
  BasketMatchData get d => widget.data;
  bool _busy = false;

  /// Bu ekranda eklenen olaylar (geri alma sırası).
  final List<BasketEvent> _mine = [];

  int get _q => d.quarter < 1 ? 1 : d.quarter;

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kaydedilemedi, tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(String teamId, String type, {String? playerId}) =>
      _run(() async {
        if (d.quarter < 1) await _startMatch(silent: true);
        final e = await BasketballService.addEvent(
          matchId: d.match.id,
          teamId: teamId,
          playerId: playerId,
          type: type,
          quarter: _q,
        );
        d.events = [...d.events, e];
        _mine.add(e);
      });

  Future<void> _undo() => _run(() async {
    final e = _mine.isNotEmpty ? _mine.removeLast() : null;
    final target = e ?? (d.events.isEmpty ? null : d.events.last);
    if (target == null) return;
    await BasketballService.deleteEvent(target.id);
    d.events = [
      for (final x in d.events)
        if (x.id != target.id) x,
    ];
  });

  Future<void> _startMatch({bool silent = false}) async {
    await BasketballService.setQuarter(d.match.id, 1);
    await BasketballService.setMatchStatus(d.match.id, 'live');
    d.quarter = 1;
    d.status = 'live';
  }

  Future<void> _nextQuarter() async {
    final next = _q + 1;
    final ot = next > d.rules.quarters;
    final ok = await _confirm(
      ot
          ? '${d.rules.quarterLabel(next)} (uzatma) başlasın mı?'
          : '${d.rules.quarterLabel(next)} başlasın mı?',
    );
    if (!ok) return;
    await _run(() async {
      await BasketballService.setQuarter(d.match.id, next);
      d.quarter = next;
    });
  }

  Future<void> _finish() async {
    final hs = d.score(d.match.homeTeamId);
    final as = d.score(d.match.awayTeamId);
    if (hs == as) {
      await _confirm(
        'Skor eşit ($hs–$as). Basketbolda beraberlik yok: uzatma oynanır.',
        okText: 'Tamam',
        cancel: false,
      );
      return;
    }
    if (!await _confirm('Maç $hs–$as bitsin mi?')) return;
    await _run(() async {
      await BasketballService.setMatchStatus(d.match.id, 'finished');
      d.status = 'finished';
    });
  }

  Future<bool> _confirm(
    String text, {
    String okText = 'Evet',
    bool cancel = true,
  }) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        content: Text(text, style: const TextStyle(color: Colors.white)),
        actions: [
          if (cancel)
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(okText),
          ),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _playerSheet(BasketPlayer p) async {
    final type = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${p.jersey ?? ''}  ${p.fullName}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${d.playerPoints(p.id)} sayı · ${d.count(p.id, 'foul')} faul',
                style: const TextStyle(color: Colors.white54),
              ),
              const SizedBox(height: 14),
              GridView.count(
                shrinkWrap: true,
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.6,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final (t, label, color) in const [
                    ('pt1', '+1', Color(0xFF22C55E)),
                    ('pt2', '+2', Color(0xFF22C55E)),
                    ('pt3', '+3', Color(0xFFF59E0B)),
                    ('rebound', 'RİBAUND', Color(0xFF38BDF8)),
                    ('assist', 'ASİST', Color(0xFFA78BFA)),
                    ('foul', 'FAUL', Color(0xFFF87171)),
                  ])
                    Material(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(c, t),
                        child: Center(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w900,
                              fontSize: label.length <= 2 ? 26 : 14,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (type == null) return;
    await _add(p.teamId, type, playerId: p.id);
    if (type == 'foul' &&
        mounted &&
        d.count(p.id, 'foul') == d.rules.playerFoulLimit) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${p.fullName} ${d.rules.playerFoulLimit}. faulünü yaptı: oyundan çıkar.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final started = d.quarter >= 1;
    return AdminPageScaffold(
      title: 'Canlı Giriş',
      bottomBar: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _busy || d.events.isEmpty ? null : _undo,
              icon: const Icon(Icons.undo_rounded),
              label: const Text('Geri al'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white24),
                minimumSize: const Size.fromHeight(46),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
                minimumSize: const Size.fromHeight(46),
              ),
              onPressed: _busy
                  ? null
                  : !started
                  ? () => _run(() => _startMatch())
                  : d.isFinished
                  ? null
                  : _nextQuarter,
              child: Text(
                !started
                    ? 'MAÇI BAŞLAT'
                    : d.isFinished
                    ? 'MAÇ BİTTİ'
                    : 'SONRAKİ ÇEYREK',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (started && !d.isFinished) ...[
            const SizedBox(width: 10),
            IconButton.filledTonal(
              tooltip: 'Maçı bitir',
              onPressed: _busy ? null : _finish,
              icon: const Icon(Icons.flag_rounded),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          BasketScoreHeader(data: d, compact: true),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (team, id) in [
                  (d.home, d.match.homeTeamId),
                  (d.away, d.match.awayTeamId),
                ])
                  Expanded(child: _teamColumn(team, id)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _teamColumn(BasketTeam? team, String teamId) {
    final fouls = d.teamFouls(teamId, _q);
    final bonus = fouls >= d.rules.teamFoulLimit;
    return ListView(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 16),
      children: [
        Row(
          children: [
            TeamCrest(team: team, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                team?.shortName ?? team?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              'Takım faulü $fouls${bonus ? ' · BONUS' : ''}',
              style: TextStyle(
                color: bonus ? const Color(0xFFF87171) : Colors.white54,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _busy ? null : () => _add(teamId, 'timeout'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: Colors.white70,
              ),
              child: const Text('MOLA', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (final p in d.playersOf(teamId)) _playerButton(p),
      ],
    );
  }

  Widget _playerButton(BasketPlayer p) {
    final fouls = d.count(p.id, 'foul');
    final out = fouls >= d.rules.playerFoulLimit;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: out ? const Color(0xFF450A0A) : const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _busy ? null : () => _playerSheet(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '${p.jersey ?? ''}',
                    style: TextStyle(
                      color: kAdminAccent,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    p.shortName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                Text(
                  '${d.playerPoints(p.id)}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'F$fouls',
                  style: TextStyle(
                    color: out ? const Color(0xFFF87171) : Colors.white38,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
