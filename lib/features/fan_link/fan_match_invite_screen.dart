import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_page.dart';
import '../../core/widgets/team_crest.dart';
import '../team/widgets/squad_popups.dart';
import 'fan_link_service.dart';

// Not 40: admin "Bildirim Gönder" dedi; taraftar bildirime dokununca bu kart
// açılır. EVET, BENİM → kimlik (çip) okutma → mevcut profil bağlama talebi
// → admin onayı. HAYIR → eşleşme kapanır (farklı kişi).

class FanMatchInviteScreen extends StatefulWidget {
  const FanMatchInviteScreen({super.key, required this.matchId});

  final String matchId;

  static Future<void> open(BuildContext context, String matchId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'FanMatchInviteScreen'),
          builder: (_) => FanMatchInviteScreen(matchId: matchId),
        ),
      );

  @override
  State<FanMatchInviteScreen> createState() => _FanMatchInviteScreenState();
}

class _FanMatchInviteScreenState extends State<FanMatchInviteScreen> {
  final _sb = Supabase.instance.client;
  Map<String, dynamic>? _info;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _sb.rpc(
        'fan_match_invite_info',
        params: {'p_id': widget.matchId},
      );
      if (mounted) {
        setState(() {
          _info = r is Map ? Map<String, dynamic>.from(r) : null;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reply(bool yes) async {
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'fan_match_reply',
        params: {'p_id': widget.matchId, 'p_yes': yes},
      );
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    if (!yes) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Teşekkürler, kaydettik.')),
      );
      return;
    }
    // Kimlik okutma ve bağlama talebi (mevcut akış).
    await FanLinkService.start(context);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = _info;
    return AdminPageScaffold(
      title: 'Futbolcu Profili',
      body: _loading
          ? Center(child: CircularProgressIndicator(color: kAdminAccent))
          : d == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu davet artık geçerli değil.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              children: [
                Center(
                  child: SquadPlayerAvatar(
                    name: (d['player_name'] ?? '').toString(),
                    photoUrl: (d['photo_url'] ?? '').toString(),
                    size: 96,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  (d['title'] ?? '').toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                if ((d['team_name'] ?? '').toString().isNotEmpty)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TeamCrest(
                        name: d['team_name'].toString(),
                        logoUrl: (d['team_logo'] ?? '').toString(),
                        size: 22,
                        circle: true,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          [
                            d['team_name'].toString(),
                            if ((d['league_name'] ?? '').toString().isNotEmpty)
                              d['league_name'].toString(),
                          ].join(' · '),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 14),
                Text(
                  (d['body'] ?? '').toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                if (d['linked'] == true || d['status'] != 'open')
                  const Text(
                    'Bu eşleşme sonuçlandı.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  )
                else ...[
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _reply(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: kAdminAccent,
                        foregroundColor: kAdminOnAccent,
                      ),
                      icon: const Icon(Icons.badge_outlined),
                      label: const Text(
                        'Evet, Benim · Kimliğimi Okut',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => _reply(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                      ),
                      child: const Text(
                        'Hayır, Ben Değilim',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Kimlik kartının çipi okunur; ad, soyad ve doğum tarihin '
                    'profille eşleşirse yönetici onayıyla profil hesabına '
                    'bağlanır.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                ],
              ],
            ),
    );
  }
}
