import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_style.dart';
import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/team_crest.dart';

/// Ana sayfa: takım sorumlusunun kadro isteği (oyuncu onaylar). Kabul
/// edilince oyuncu kadroya girer; turnuva sorumlusuna bilgi gider.
class RosterOfferCard extends StatefulWidget {
  const RosterOfferCard({super.key});

  @override
  State<RosterOfferCard> createState() => _RosterOfferCardState();
}

class _RosterOfferCardState extends State<RosterOfferCard> {
  List<Map<String, dynamic>> _offers = const [];
  String? _uid;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppSession.of(context).value;
    final uid = (s.playerId ?? '').isEmpty ? null : s.user?.id;
    if (uid != _uid) {
      _uid = uid;
      _load();
    }
  }

  Future<void> _load() async {
    if (_uid == null) {
      if (_offers.isNotEmpty) setState(() => _offers = const []);
      return;
    }
    try {
      final r = await Supabase.instance.client.rpc('my_roster_offers');
      if (!mounted) return;
      setState(
        () => _offers = [
          for (final x in (r as List? ?? const []))
            Map<String, dynamic>.from(x as Map),
        ],
      );
    } catch (_) {}
  }

  Future<void> _respond(Map<String, dynamic> o, bool accept) async {
    final team = '${o['team_name'] ?? 'Takım'}';
    if (!accept) {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'İsteği Reddet',
        message: '$team kadro isteği reddedilsin mi?',
        confirmLabel: 'REDDET',
        icon: Icons.close_rounded,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    String r;
    try {
      r = '${await Supabase.instance.client.rpc('roster_offer_respond', params: {'p_id': o['id'], 'p_accept': accept})}';
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showAdminInfoDialog(
          context: context,
          title: 'İşlem yapılamadı',
          message: friendlyErrorText(e.toString()),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
    if (!mounted) return;
    final text = switch (r) {
      'joined' => '$team kadrosuna eklendin.',
      'rejected' => 'İstek reddedildi.',
      'other_team' =>
        'Bu sezon başka bir takımın kadrosundasın; önce oradan '
            'çıkarılman gerekir.',
      'closed' =>
        'Lig başladığı için kadroya ekleme yalnızca transfer döneminde '
            'yapılabilir.',
      _ => 'Bu isteğin süresi dolmuş.',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (_offers.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final o in _offers) _card(o)],
    );
  }

  Widget _card(Map<String, dynamic> o) {
    final team = '${o['team_name'] ?? 'Takım'}';
    final league = '${o['league_name'] ?? ''}'.trim();
    final jersey = o['jersey'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: AppStyle.c(0xFF1E293B),
          borderRadius: AppStyle.r(14),
          border: Border.all(color: kAdminAccent.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TeamCrest(
                  logoUrl: '${o['team_logo'] ?? ''}',
                  name: team,
                  size: 36,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'KADRO İSTEĞİ',
                        style: TextStyle(
                          color: kAdminAccent,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$team seni ${league.isEmpty ? '' : '$league '}'
                        'kadrosuna eklemek istiyor'
                        '${jersey == null ? '' : ' (forma $jersey)'}.',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _respond(o, false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Colors.white24),
                      minimumSize: const Size.fromHeight(42),
                    ),
                    child: const Text('Reddet'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : () => _respond(o, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: const Color(0xFF04221A),
                      minimumSize: const Size.fromHeight(42),
                    ),
                    child: const Text(
                      'Kabul Et',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
