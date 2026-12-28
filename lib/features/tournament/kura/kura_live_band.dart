import 'dart:async';

import 'package:flutter/material.dart';

import 'kura_screen.dart';
import 'kura_service.dart';

/// Play-Off sekmesinde planlı / süren canlı kura bandı. Gerçek kurayı
/// sezonu gören herkes, provayı yalnız yetkililer görür (sunucu süzer).
class KuraLiveBand extends StatefulWidget {
  const KuraLiveBand({
    super.key,
    required this.seasonId,
    required this.bracketId,
  });

  final String seasonId;
  final String bracketId;

  @override
  State<KuraLiveBand> createState() => _KuraLiveBandState();
}

class _KuraLiveBandState extends State<KuraLiveBand> {
  Map<String, dynamic>? _kura;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void didUpdateWidget(covariant KuraLiveBand old) {
    super.didUpdateWidget(old);
    if (old.bracketId != widget.bracketId) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await KuraService.live(widget.seasonId);
    if (!mounted) return;
    final k = list
        .where((m) => '${m['bracket_id']}' == widget.bracketId)
        .firstOrNull;
    setState(() => _kura = k);
  }

  @override
  Widget build(BuildContext context) {
    final k = _kura;
    if (k == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KuraBandTile(
        kura: k,
        onTap: () async {
          await KuraScreen.open(context, '${k['id']}');
          _load();
        },
      ),
    );
  }
}

/// Ana sayfanın en üstünde: turnuvada planlı / süren canlı kura.
class KuraHomeBand extends StatefulWidget {
  const KuraHomeBand({super.key, required this.leagueId});

  final String leagueId;

  @override
  State<KuraHomeBand> createState() => _KuraHomeBandState();
}

class _KuraHomeBandState extends State<KuraHomeBand>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> _list = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didUpdateWidget(covariant KuraHomeBand old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      _list = const [];
      _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    final league = widget.leagueId;
    final list = await KuraService.upcoming(league);
    if (!mounted || league != widget.leagueId) return;
    setState(() => _list = list);
    // Kura varken sık (geri sayım / canlı adım), yokken seyrek bakılır.
    _timer = Timer(Duration(seconds: list.isEmpty ? 300 : 30), _load);
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Column(
        children: [
          for (final k in _list.take(2))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: KuraBandTile(
                kura: k,
                showName: true,
                onTap: () async {
                  await KuraScreen.open(context, '${k['id']}');
                  _load();
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Kalan süre: "1 sa 12 dk sonra", "5 dk sonra", "birazdan başlıyor".
String kuraCountdown(DateTime at, [DateTime? now]) {
  final d = at.difference(now ?? DateTime.now());
  if (d.inMinutes < 1) return 'birazdan başlıyor';
  final days = d.inDays;
  final h = d.inHours % 24;
  final m = d.inMinutes % 60;
  if (days > 0) return '$days gün ${h > 0 ? '$h sa ' : ''}sonra';
  if (d.inHours > 0) return '${d.inHours} sa ${m > 0 ? '$m dk ' : ''}sonra';
  return '${d.inMinutes} dk sonra';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "Bugün 17:45" / "Yarın 17:45" / "3 Oca 17:45".
String kuraWhen(DateTime at, [DateTime? now]) {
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
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = day.difference(today).inDays;
  final hm = '${_two(at.hour)}:${_two(at.minute)}';
  if (diff == 0) return 'Bugün $hm';
  if (diff == 1) return 'Yarın $hm';
  return '${at.day} ${months[at.month - 1]} $hm';
}

/// Tek kura satırı: canlıysa kırmızı "CANLI KURA · İzle", planlıysa saat ve
/// geri sayım.
class KuraBandTile extends StatelessWidget {
  const KuraBandTile({
    super.key,
    required this.kura,
    required this.onTap,
    this.showName = false,
  });

  final Map<String, dynamic> kura;
  final VoidCallback onTap;

  /// Ağacın adı da yazılır (ana sayfa).
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final k = kura;
    final live = k['status'] == 'live';
    final prova = k['mode'] != 'real';
    final at = DateTime.tryParse('${k['scheduled_at'] ?? ''}')?.toLocal();
    final name = '${k['name'] ?? 'Play-Off'}';
    final String line;
    if (live) {
      final step = k['step'] ?? 0;
      final total = k['total'] ?? 0;
      line =
          '${prova ? 'Prova · ' : ''}${showName ? '$name · ' : ''}'
          '${step == 0 ? 'kura başladı' : '$step/$total top çekildi'}';
    } else {
      line =
          '${showName ? '$name · ' : ''}'
          '${at == null ? 'yakında' : '${kuraWhen(at)} · ${kuraCountdown(at)}'}';
    }
    final accent = live ? const Color(0xFFEF4444) : const Color(0xFFF5B82E);
    return Material(
      color: live ? const Color(0xFF3B0D12) : const Color(0xFF2A2109),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.6)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (live) ...[const _Dot(), const SizedBox(width: 5)],
                    Text(
                      'CANLI KURA',
                      style: TextStyle(
                        color: live ? Colors.white : const Color(0xFF1F1500),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                live ? 'İzle' : 'Aç',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// Yanıp sönen beyaz nokta (canlı).
class _Dot extends StatefulWidget {
  const _Dot();

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: 0.25, end: 1).animate(_c),
    child: Container(
      width: 7,
      height: 7,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
    ),
  );
}
