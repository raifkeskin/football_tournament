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
    _timer?.cancel();
    final list = await KuraService.live(widget.seasonId);
    if (!mounted) return;
    final k = list
        .where((m) => '${m['bracket_id']}' == widget.bracketId)
        .firstOrNull;
    setState(() => _kura = k);
    _timer = Timer(kuraBandRefresh([?k]), _load);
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
    _timer = Timer(
      list.isEmpty ? const Duration(minutes: 5) : kuraBandRefresh(list),
      _load,
    );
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

/// Bantta geri sayım: "04:32 kaldı" (1 saatten az), "5 sa 12 dk kaldı",
/// "3 gün 4 sa kaldı"; saati geldiyse "başlıyor".
String kuraCountdownClock(DateTime at, [DateTime? now]) {
  final d = at.difference(now ?? DateTime.now());
  if (d.inSeconds <= 0) return 'başlıyor';
  if (d.inHours < 1) {
    return '${_two(d.inMinutes)}:${_two(d.inSeconds % 60)} kaldı';
  }
  final h = d.inHours % 24;
  if (d.inDays > 0) return '${d.inDays} gün${h > 0 ? ' $h sa' : ''} kaldı';
  final m = d.inMinutes % 60;
  return '${d.inHours} sa${m > 0 ? ' $m dk' : ''} kaldı';
}

/// Bandın yeniden bakma aralığı: kura başlamak üzereyse saatinde (geçtiyse
/// 3 sn'de bir, canlıya geçişi kaçırmamak için), yoksa 30 sn.
Duration kuraBandRefresh(Iterable<Map<String, dynamic>> list) {
  var wait = const Duration(seconds: 30);
  for (final k in list) {
    if (k['status'] == 'live') continue;
    final at = DateTime.tryParse('${k['scheduled_at'] ?? ''}')?.toLocal();
    if (at == null) continue;
    final d = at.difference(DateTime.now()) + const Duration(seconds: 1);
    final w = d.inSeconds < 3 ? const Duration(seconds: 3) : d;
    if (w < wait) wait = w;
  }
  return wait;
}

/// Kura bugün mü.
bool kuraIsToday(DateTime at, [DateTime? now]) {
  final n = now ?? DateTime.now();
  return at.year == n.year && at.month == n.month && at.day == n.day;
}

/// "Bugün 17:45"; başka gün tam tarih: "31 Aralık 2026 Perşembe 22:00".
String kuraWhen(DateTime at, [DateTime? now]) {
  const months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];
  const days = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];
  final hm = '${_two(at.hour)}:${_two(at.minute)}';
  if (kuraIsToday(at, now)) return 'Bugün $hm';
  return '${at.day} ${months[at.month - 1]} ${at.year} '
      '${days[at.weekday - 1]} $hm';
}

/// Tek kura satırı: üstte "CANLI KURA" + ağacın adı (bütün; uzunsa iki
/// satır), altta küçük yazıyla durum: canlıysa "Prova · 5/14 top çekildi"
/// (rozet yanıp söner, çerçeve parlar), planlıysa "Bugün 17:40 · 04:32
/// kaldı" (saniye saniye geri sayım); başka gün tam tarih, geri sayım alt
/// satırda.
class KuraBandTile extends StatefulWidget {
  const KuraBandTile({
    super.key,
    required this.kura,
    required this.onTap,
    this.showName = false,
  });

  final Map<String, dynamic> kura;
  final VoidCallback onTap;

  /// Ağacın adı başlıkta (ana sayfa); yoksa "Kura provası" / "Play-Off kurası".
  final bool showName;

  @override
  State<KuraBandTile> createState() => _KuraBandTileState();
}

class _KuraBandTileState extends State<KuraBandTile>
    with SingleTickerProviderStateMixin {
  Timer? _tick;

  /// Canlıyken yanıp sönme (rozet + çerçeve).
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant KuraBandTile old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _blink.dispose();
    super.dispose();
  }

  /// Planlıyken saniyede bir yenilenir (geri sayım); canlıyken yanıp söner.
  void _sync() {
    final scheduled = widget.kura['status'] != 'live';
    if (scheduled) {
      if (_blink.isAnimating) _blink.stop();
      _blink.value = 1;
    } else if (!_blink.isAnimating) {
      _blink.repeat(reverse: true);
    }
    if (scheduled && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!scheduled) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kura;
    final live = k['status'] == 'live';
    final prova = k['mode'] != 'real';
    final at = DateTime.tryParse('${k['scheduled_at'] ?? ''}')?.toLocal();
    // Ana sayfa: "Şampiyonlar Yolu Kura Çekimi".
    final name = '${k['name'] ?? 'Play-Off'}'.trim();
    final title = widget.showName
        ? (name.toLowerCase().contains('kura') ? name : '$name Kura Çekimi')
        : (prova ? 'Kura provası' : 'Play-Off kurası');
    final pre = prova ? 'Prova · ' : '';
    final String line;
    String? line2;
    if (live) {
      final step = k['step'] ?? 0;
      final total = k['total'] ?? 0;
      line = '$pre${step == 0 ? 'kura başladı' : '$step/$total top çekildi'}';
    } else if (at == null) {
      line = '${pre}yakında';
    } else if (kuraIsToday(at)) {
      line = '$pre${kuraWhen(at)} · ${kuraCountdownClock(at)}';
    } else {
      // Başka gün: tam tarih bir satır, geri sayım altında.
      line = '$pre${kuraWhen(at)}';
      line2 = kuraCountdownClock(at);
    }
    final accent = live ? const Color(0xFFEF4444) : const Color(0xFFF5B82E);
    final sub = TextStyle(
      color: Colors.white.withValues(alpha: 0.78),
      fontWeight: FontWeight.w600,
      fontSize: 12.5,
      height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final badge = Container(
      margin: const EdgeInsets.only(top: 1),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            'CANLI',
            style: TextStyle(
              color: live ? Colors.white : const Color(0xFF1F1500),
              fontWeight: FontWeight.w800,
              fontSize: 11.5,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
    return Material(
      color: live ? const Color(0xFF3B0D12) : const Color(0xFF2A2109),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _blink,
          builder: (context, child) {
            // Canlı: çerçeve ve hafif kırmızı ışık nabız gibi.
            final t = live ? Curves.easeInOut.transform(_blink.value) : 1.0;
            return Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: live ? 0.45 + 0.55 * t : 0.6),
                  width: live ? 1.5 : 1,
                ),
                boxShadow: live
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45 * t),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              child: child,
            );
          },
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        live
                            ? FadeTransition(
                                opacity: Tween<double>(
                                  begin: 0.3,
                                  end: 1,
                                ).animate(_blink),
                                child: badge,
                              )
                            : badge,
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sub,
                    ),
                    if (line2 != null) ...[
                      const SizedBox(height: 2),
                      Text(line2, maxLines: 1, style: sub),
                    ],
                  ],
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
