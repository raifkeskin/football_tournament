import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/widgets/app_date_picker.dart';
import '../../../core/widgets/app_name_band.dart';
import 'kura_live_band.dart' show kuraCountdown, kuraWhen;
import 'kura_screen.dart';
import 'kura_service.dart';
import 'kura_tree.dart';

/// Web'de `yonetim.ligmasasi.com/kura`: yetkili kura merkezi;
/// `/kura/<id>`: doğrudan o kura (izleme / yönetme).
class KuraWeb {
  KuraWeb._();

  static final bool entry =
      kIsWeb &&
      Uri.base.pathSegments.isNotEmpty &&
      Uri.base.pathSegments.first == 'kura';

  static String? get id {
    final segs = Uri.base.pathSegments.where((s) => s.isNotEmpty).toList();
    return segs.length > 1 ? segs[1] : null;
  }

  static Widget home() {
    final k = id;
    return k != null ? KuraScreen(kuraId: k) : const KuraCenterScreen();
  }

  static Route<void> route() => PageRouteBuilder<void>(
    settings: const RouteSettings(name: 'KuraWeb'),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => home(),
  );
}

/// Yetkilinin Play-Off ağaçları: prova / gerçek kura başlatma, süreni izleme.
class KuraCenterScreen extends StatefulWidget {
  const KuraCenterScreen({super.key});

  @override
  State<KuraCenterScreen> createState() => _KuraCenterScreenState();
}

class _KuraCenterScreenState extends State<KuraCenterScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String? _busy;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _route = ModalRoute.of(context);
      LeagueSwitchScope.setBandHidden(_route, true);
      LeagueSwitchScope.setWebWide(_route, true);
    });
  }

  @override
  void dispose() {
    LeagueSwitchScope.setBandHidden(_route, false);
    LeagueSwitchScope.setWebWide(_route, false);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await KuraService.brackets();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = KuraService.message(e));
    }
  }

  Future<void> _start(Map<String, dynamic> b, String mode) async {
    if (mode == 'real') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Gerçek Kurayı Başlat'),
          content: const Text(
            'Bu kura gerçek: son topta eşleşmeler Play-Off ağacına yazılır. '
            'Lig sıralamasının son hali girildiyse başlatın.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Gerçek Kurayı Başlat'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = '${b['id']}');
    try {
      final m = await KuraService.start('${b['id']}', mode);
      if (!mounted) return;
      await KuraScreen.open(context, '${m['id']}', initial: m);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(KuraService.message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Gerçek kurayı saate planlar (varsa saatini değiştirir).
  Future<void> _schedule(Map<String, dynamic> b, DateTime? current) async {
    final now = DateTime.now();
    final day = await showAppDatePicker(
      context: context,
      initialDate: current ?? now,
      firstYear: now.year,
      lastYear: now.year + 1,
    );
    if (day == null || !mounted) return;
    final time = await showAppTimeInput(
      context: context,
      title: 'Kura Saati',
      initial: current == null
          ? null
          : TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (time == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!at.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kura saati ileri bir zaman olmalı.')),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          current == null ? 'Canlı Kurayı Planla' : 'Kura Saatini Değiştir',
        ),
        content: Text(
          'Kura saati: ${kuraWhen(at)}\n\n'
          '• Ana sayfada geri sayım bandı çıkar, duyuru haberi düşer.\n'
          '• Kurayı turnuvayı gören herkes izleyebilir (web\'de girişsiz).\n'
          '• Saatinde kura ekranından Kurayı Başlat\'a basarsınız; başlarken '
          'turnuvanın futbolcularına bildirim gider.\n'
          '• Eşleşmeler başlattığınız andaki lig sıralamasıyla çekilir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(current == null ? 'Planla' : 'Saati Değiştir'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = '${b['id']}');
    try {
      await KuraService.schedule('${b['id']}', at);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Canlı kura planlandı: ${kuraWhen(at)}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(KuraService.message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: const Color(0xFF0B1220),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
                children: [
                  const Text(
                    'Canlı Kura',
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: 36,
                      color: kuraInk,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Play-Off kurasını buradan başlatın; toplar sizin '
                    'tıklamanızla çekilir. Provayı yalnız yetkililer izler ve '
                    'hiçbir yere kaydedilmez. Gerçek kurayı saate planlayın: '
                    'turnuvayı gören herkes web\'den ve uygulamadan izler.',
                    style: TextStyle(color: kuraMuted, fontSize: 14.5),
                  ),
                  const SizedBox(height: 18),
                  if (_error != null)
                    Text(_error!, style: const TextStyle(color: kuraLive))
                  else if (rows == null)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (rows.isEmpty)
                    const Text(
                      'Kura çekilecek Play-Off ağacı yok.',
                      style: TextStyle(color: kuraMuted, fontSize: 15),
                    )
                  else
                    for (final b in rows) _card(b),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> b) {
    final kura = b['kura'] is Map
        ? Map<String, dynamic>.from(b['kura'] as Map)
        : null;
    final live = kura?['status'] == 'live';
    final planned = b['planned'] is Map
        ? Map<String, dynamic>.from(b['planned'] as Map)
        : null;
    final plannedAt = DateTime.tryParse(
      '${planned?['scheduled_at'] ?? ''}',
    )?.toLocal();
    final busy = _busy == '${b['id']}';
    final ranked = b['ranked'] == true;
    final drawn = b['drawn'] == true;
    String? last;
    if (kura != null) {
      final mode = kura['mode'] == 'real' ? 'Gerçek kura' : 'Prova';
      last = switch (kura['status']) {
        'live' => '$mode sürüyor · ${kura['step']}/${kura['total']} top',
        'done' => '$mode tamamlandı',
        'scheduled' => null,
        _ => '$mode kapatıldı',
      };
    }
    if (planned != null) {
      last = planned['status'] == 'live'
          ? 'Gerçek kura sürüyor · ${planned['step']}/${planned['total']} top'
          : 'Planlı gerçek kura: ${plannedAt == null ? '' : '${kuraWhen(plannedAt)} · ${kuraCountdown(plannedAt)}'}';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kuraCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: live ? kuraLive.withValues(alpha: 0.6) : kuraLine,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if ((b['league_logo'] ?? '').toString().isNotEmpty)
                Container(
                  height: 34,
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Image.network(
                    '${b['league_logo']}',
                    height: 28,
                    errorBuilder: (_, _, _) => const SizedBox(width: 28),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${b['name']}',
                      style: const TextStyle(
                        color: kuraInk,
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      [
                        if ((b['league'] ?? '').toString().isNotEmpty)
                          b['league'],
                        if ((b['season'] ?? '').toString().isNotEmpty)
                          b['season'],
                        b['status'] == 'published' ? 'Yayında' : 'Taslak',
                      ].join(' · '),
                      style: const TextStyle(color: kuraMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (last != null) ...[
            const SizedBox(height: 8),
            Text(
              last,
              style: TextStyle(
                color: live ? kuraLive : kuraMuted,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
          ],
          if (!ranked) ...[
            const SizedBox(height: 8),
            const Text(
              'Sıralama eksik: önce Play-Off ağacında takımları sıralayın.',
              style: TextStyle(color: kuraGold, fontSize: 13.5),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (planned != null)
                FilledButton.icon(
                  onPressed: () async {
                    await KuraScreen.open(context, '${planned['id']}');
                    await _load();
                  },
                  style: FilledButton.styleFrom(backgroundColor: kuraLive),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Kuraya Git'),
                )
              else if (live)
                FilledButton.icon(
                  onPressed: () async {
                    await KuraScreen.open(context, '${kura!['id']}');
                    await _load();
                  },
                  style: FilledButton.styleFrom(backgroundColor: kuraLive),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Kuraya Dön'),
                ),
              FilledButton.icon(
                onPressed: busy || !ranked ? null : () => _start(b, 'prova'),
                style: FilledButton.styleFrom(
                  backgroundColor: kuraGold,
                  foregroundColor: const Color(0xFF111827),
                ),
                icon: const Icon(Icons.science_outlined),
                label: Text(live ? 'Yeni Prova Başlat' : 'Prova Başlat'),
              ),
              if (planned == null || planned['status'] == 'scheduled')
                OutlinedButton.icon(
                  onPressed: busy || drawn
                      ? null
                      : () => _schedule(b, plannedAt),
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(
                    planned == null ? 'Gerçek Kurayı Planla' : 'Saati Değiştir',
                  ),
                ),
              if (planned == null)
                OutlinedButton.icon(
                  onPressed: busy || !ranked || drawn
                      ? null
                      : () => _start(b, 'real'),
                  icon: const Icon(Icons.sports_soccer_rounded),
                  label: const Text('Gerçek Kurayı Hemen Başlat'),
                ),
            ],
          ),
          if (drawn)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Bu ağacın kurası çekildi.',
                style: TextStyle(color: kuraMuted, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }
}
