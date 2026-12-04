import 'package:flutter/material.dart';

import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';

/// Admin: profesyonel ligleri aç / kapat (`pro_leagues`). Kapalı ligin
/// sunucu isteği gitmez; canlı skor, maç takvimi ve puan durumunda görünmez.
class ProLeaguesAdminScreen extends StatefulWidget {
  const ProLeaguesAdminScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'ProLeaguesAdminScreen'),
      builder: (_) => const ProLeaguesAdminScreen(),
    ),
  );

  @override
  State<ProLeaguesAdminScreen> createState() => _ProLeaguesAdminScreenState();
}

class _L {
  const _L(this.id, this.name, this.country, this.table);
  final int id;
  final String name;
  final String country;

  /// Puan durumunun kaynağı (bilgi).
  final String table;
}

const _groups = <(String, List<_L>)>[
  (
    'TÜRKİYE',
    [
      _L(203, 'Süper Lig', 'Türkiye', 'Puan durumu sonuçlardan hesaplanır'),
      _L(204, '1. Lig', 'Türkiye', 'Puan durumu sonuçlardan hesaplanır'),
    ],
  ),
  (
    'AVRUPA KUPALARI',
    [
      _L(2, 'Şampiyonlar Ligi', 'UEFA', 'Puan durumu football-data.org'),
      _L(3, 'Avrupa Ligi', 'UEFA', 'Puan durumu yok (Pro pakette var)'),
      _L(848, 'Konferans Ligi', 'UEFA', 'Puan durumu yok (Pro pakette var)'),
    ],
  ),
  (
    'AVRUPA LİGLERİ',
    [
      _L(39, 'Premier Lig', 'İngiltere', 'Puan durumu football-data.org'),
      _L(140, 'La Liga', 'İspanya', 'Puan durumu football-data.org'),
      _L(135, 'Serie A', 'İtalya', 'Puan durumu football-data.org'),
      _L(78, 'Bundesliga', 'Almanya', 'Puan durumu football-data.org'),
      _L(61, 'Ligue 1', 'Fransa', 'Puan durumu football-data.org'),
    ],
  ),
];

class _ProLeaguesAdminScreenState extends State<ProLeaguesAdminScreen> {
  bool _saving = false;

  Future<void> _toggle(int id, bool on) async {
    final cur = {...AppSettings.proLeagues.value};
    on ? cur.add(id) : cur.remove(id);
    setState(() => _saving = true);
    try {
      await AppSettings.setProLeagues(cur);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Kaydedilemedi: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Profesyonel Ligler',
      body: ValueListenableBuilder<Set<int>>(
        valueListenable: AppSettings.proLeagues,
        builder: (context, on, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, kAdminFabClearance),
          children: [
            for (final g in _groups) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                child: Text(
                  g.$1,
                  style: TextStyle(
                    color: kAdminAccent,
                    fontSize: 12,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < g.$2.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          color: Colors.white.withValues(alpha: 0.06),
                        ),
                      SwitchListTile.adaptive(
                        value: on.contains(g.$2[i].id),
                        onChanged: _saving
                            ? null
                            : (v) => _toggle(g.$2[i].id, v),
                        activeTrackColor: kAdminAccent,
                        title: Text(
                          '${g.$2[i].name} · ${g.$2[i].country}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          g.$2[i].table,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
              child: Text(
                'Kapalı lig için sunucu istek atmaz; canlı skor, maç takvimi ve '
                'puan durumunda görünmez. Açınca maçları bir sonraki istekte '
                '(en geç ertesi sabah) gelir.\n\n'
                'Puan durumu hesaplanan bir ligi (Süper Lig, 1. Lig) kapatırsan, '
                'kapalıyken oynanan maçlar hesaba girmez ve tablo eksik kalır.',
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
