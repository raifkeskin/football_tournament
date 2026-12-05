import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../identity/identity_access.dart';
import '../../team/widgets/team_adoption.dart';
import '../../team/widgets/team_phones.dart';

/// Ana sayfada takım sorumlusuna takım özeti (turnuva geneli katılım
/// kartının takıma uyarlaması): telefonu kayıtlı, uygulamada, kimlik onaylı
/// — her biri "11/30", yüzde ve çubuk. Eksik telefon varsa "Tamamla" düğmesi
/// telefon listesini açar. Veri `team_app_adoption` (yetkisi yoksa kart yok).
class TeamSummaryHomeCard extends StatefulWidget {
  const TeamSummaryHomeCard({super.key, required this.seasonId});

  final String? seasonId;

  @override
  State<TeamSummaryHomeCard> createState() => _TeamSummaryHomeCardState();
}

class _TeamSummaryHomeCardState extends State<TeamSummaryHomeCard> {
  final Map<String, TeamAdoption?> _data = {};
  String _key = '';

  @override
  void initState() {
    super.initState();
    TeamAdoption.changes.addListener(_reload);
  }

  @override
  void dispose() {
    TeamAdoption.changes.removeListener(_reload);
    super.dispose();
  }

  List<String> _teams(AppSessionState s) {
    final sid = widget.seasonId;
    if (sid == null || sid.isEmpty) return const [];
    return [
      for (final t in s.managedTeams)
        if (t.seasonId == sid) t.teamId,
    ]..sort();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant TeamSummaryHomeCard old) {
    super.didUpdateWidget(old);
    if (old.seasonId != widget.seasonId) _sync();
  }

  void _sync() {
    final teams = _teams(AppSession.of(context).value);
    final key = '${widget.seasonId}|${teams.join(',')}';
    if (key == _key) return;
    _key = key;
    _data.removeWhere((k, _) => !teams.contains(k));
    for (final t in teams) {
      _data[t] = TeamAdoption.cached(widget.seasonId!, t);
    }
    _reload();
  }

  void _reload() {
    final sid = widget.seasonId;
    if (sid == null || sid.isEmpty) return;
    final key = _key;
    for (final t in _data.keys.toList()) {
      TeamAdoption.load(sid, t).then((a) {
        if (!mounted || key != _key) return;
        setState(() => _data[t] = a);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Oturum değişince (takım ataması) didChangeDependencies yeniden eşler.
    final session = AppSession.of(context).value;
    final showId = IdentityAccess.visible(session);
    final cards = [
      for (final e in _data.entries)
        if (e.value != null && e.value!.total > 0)
          _card(e.key, e.value!, showId),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: cards,
    );
  }

  Widget _cell(String done, int total, String label, int pct, Color color) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: done,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  TextSpan(
                    text: '/$total',
                    style: const TextStyle(
                      color: kAdminMuted,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
            const SizedBox(height: 5),
            AdoptionBar(percent: pct, height: 5, color: color),
            const SizedBox(height: 3),
            Text(
              '%$pct',
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );

  Widget _card(String teamId, TeamAdoption a, bool showId) {
    final name = a.teamName.isEmpty ? 'Takımım' : a.teamName;
    final waiting = a.players.where((p) => !p.registered && p.phoneOk).length;
    final missing = a.missingPhones;
    void openPhones() => showTeamPhonesDialog(
      context: context,
      seasonId: widget.seasonId!,
      teamId: teamId,
      title: name,
      initial: a,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (a.logoUrl.isNotEmpty) ...[
                  WebSafeImage(
                    url: a.logoUrl,
                    width: 30,
                    height: 30,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$name · Takım Özeti',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFE2E8F0),
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Kadroda ${a.total} futbolcu',
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _cell(
                  '${a.phoneOk}',
                  a.total,
                  'Telefonu kayıtlı',
                  a.phonePercent,
                  kPhoneAmber,
                ),
                const SizedBox(width: 10),
                _cell(
                  '${a.registered}',
                  a.total,
                  'Uygulamada',
                  a.percent,
                  kAdminAccent,
                ),
                if (showId) ...[
                  const SizedBox(width: 10),
                  _cell(
                    '${a.verified}',
                    a.total,
                    'Kimlik onaylı',
                    a.verifiedPercent,
                    const Color(0xFF38BDF8),
                  ),
                ],
              ],
            ),
            if (waiting > 0) ...[
              const SizedBox(height: 10),
              Text(
                'Telefonu kayıtlı ama uygulamada değil: $waiting',
                style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
            ],
            if (missing > 0) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: openPhones,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kPhoneAmber,
                    backgroundColor: kPhoneAmber.withValues(alpha: 0.14),
                    side: BorderSide(
                      color: kPhoneAmber.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: Text('$missing Eksik Telefonu Tamamla'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
