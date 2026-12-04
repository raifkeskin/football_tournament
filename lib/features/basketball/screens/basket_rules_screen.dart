import 'package:flutter/material.dart';

import '../../../core/widgets/admin_page.dart';
import '../services/basketball_service.dart';

/// Sezonun basketbol kuralları (turnuva yöneticisi): çeyrek sayısı / süresi,
/// uzatma, faul sınırları, mola, puanlar ve eşitlik kuralı.
class BasketRulesScreen extends StatefulWidget {
  const BasketRulesScreen({super.key, required this.seasonId});

  final String seasonId;

  static Future<bool?> open(BuildContext context, String seasonId) =>
      Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => BasketRulesScreen(seasonId: seasonId),
        ),
      );

  @override
  State<BasketRulesScreen> createState() => _BasketRulesScreenState();
}

class _BasketRulesScreenState extends State<BasketRulesScreen> {
  Map<String, dynamic>? _v;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    BasketballService.rules(widget.seasonId).then((r) {
      if (mounted) setState(() => _v = r.toMap());
    });
  }

  Future<void> _save() async {
    final v = _v;
    if (v == null) return;
    setState(() => _saving = true);
    try {
      await BasketballService.saveRules(
        widget.seasonId,
        BasketRules.fromMap(v),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Kaydedilemedi.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return AdminPageScaffold(
      title: 'Basketbol Kuralları',
      bottomBar: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: kAdminAccent,
          foregroundColor: kAdminOnAccent,
          minimumSize: const Size.fromHeight(48),
        ),
        onPressed: v == null || _saving ? null : _save,
        child: const Text(
          'KAYDET',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: v == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
              children: [
                _section('MAÇ'),
                _stepper('Çeyrek sayısı', 'quarters', 1, 8),
                _stepper('Çeyrek süresi (dk)', 'quarter_minutes', 1, 30),
                _stepper('Uzatma süresi (dk)', 'overtime_minutes', 1, 15),
                _stepper('Yarı başı mola', 'timeouts_per_half', 0, 10),
                _section('FAUL'),
                _stepper('Oyuncu faul sınırı', 'player_foul_limit', 1, 10),
                _stepper('Takım faulü (bonus)', 'team_foul_limit', 1, 20),
                _card(
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: v['foul_stops_clock'] != false,
                    onChanged: (x) => setState(() => v['foul_stops_clock'] = x),
                    activeThumbColor: kAdminAccent,
                    title: const Text(
                      'Faulde süre dursun',
                      style: TextStyle(color: Colors.white),
                    ),
                    subtitle: const Text(
                      'Faul girilince maç saati kendiliğinden durur.',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                ),
                _section('TUTULAN İSTATİSTİKLER'),
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Sayı ve faul her zaman tutulur. Kapatılan istatistik canlı '
                    'girişte düğme olarak, maç detayında ve oyuncu ekranında '
                    'görünmez; girilmiş veri silinmez.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
                _track(
                  'track_misses',
                  'Kaçan Atış',
                  'Kapalıysa yalnız isabetler girilir; yüzde gösterilmez.',
                ),
                _track('track_rebounds', 'Ribaund'),
                _track(
                  'track_reb_split',
                  'Hücum / Savunma Ayrımı',
                  'Kapalıysa tek "Ribaund" düğmesi.',
                  v['track_rebounds'] != false,
                ),
                _track(
                  'track_assists',
                  'Asist',
                  'İsabetten sonra asisti yapan sorulur.',
                ),
                _track('track_steals', 'Top Çalma'),
                _track('track_blocks', 'Blok'),
                _track('track_turnovers', 'Top Kaybı'),
                _section('PUAN DURUMU'),
                _stepper('Galibiyet puanı', 'win_points', 0, 5),
                _stepper('Mağlubiyet puanı', 'loss_points', 0, 5),
                _stepper('Hükmen mağlubiyet', 'forfeit_points', 0, 5),
                const SizedBox(height: 8),
                _card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Eşitlikte önce',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'h2h',
                            label: Text('İkili averaj'),
                          ),
                          ButtonSegment(
                            value: 'overall',
                            label: Text('Genel averaj'),
                          ),
                        ],
                        selected: {v['tiebreak'] as String},
                        onSelectionChanged: (s) =>
                            setState(() => v['tiebreak'] = s.first),
                        style: SegmentedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          selectedForegroundColor: Colors.white,
                          selectedBackgroundColor: kAdminAccent.withValues(
                            alpha: 0.35,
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

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Text(
      t,
      style: TextStyle(
        color: kAdminAccent,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _card(Widget child) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(14),
    ),
    child: child,
  );

  /// Tutulan istatistik anahtarı (varsayılan açık).
  Widget _track(
    String key,
    String title, [
    String? subtitle,
    bool enabled = true,
  ]) {
    final v = _v!;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: _card(
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: v[key] != false,
          onChanged: enabled ? (x) => setState(() => v[key] = x) : null,
          activeThumbColor: kAdminAccent,
          title: Text(title, style: const TextStyle(color: Colors.white)),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
        ),
      ),
    );
  }

  Widget _stepper(String label, String key, int min, int max) {
    final v = _v!;
    final n = (v[key] as num).toInt();
    return _card(
      Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white)),
          ),
          IconButton(
            onPressed: n > min ? () => setState(() => v[key] = n - 1) : null,
            icon: const Icon(Icons.remove_circle_outline),
            color: Colors.white70,
          ),
          SizedBox(
            width: 32,
            child: Text(
              '$n',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 16,
              ),
            ),
          ),
          IconButton(
            onPressed: n < max ? () => setState(() => v[key] = n + 1) : null,
            icon: const Icon(Icons.add_circle_outline),
            color: Colors.white70,
          ),
        ],
      ),
    );
  }
}
