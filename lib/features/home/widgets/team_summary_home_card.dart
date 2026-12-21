import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../identity/identity_access.dart';
import '../../team/widgets/team_adoption.dart';
import '../../team/widgets/team_phones.dart';
import '../../team/widgets/team_status_screen.dart';
import '../../../core/services/app_style.dart';

/// Ana sayfada takım sorumlusuna takım özeti (turnuva geneli katılım
/// kartının takıma uyarlaması): telefonu kayıtlı, uygulamada, kimlik onaylı
/// — her biri "11/30", yüzde ve çubuk. Altında eksikler tek satırda
/// (Telefon | Uygulama | Kimlik); dokununca Takım Durumu o sekmede açılır.
/// Hepsi tamamsa kart görünmez. Kart açılır/kapanır: kapalıyken yalnız
/// başlık; seçim cihazda takım bazında saklanır (varsayılan kapalı). Veri `team_app_adoption` (yetkisi yoksa
/// kart yok).
class TeamSummaryHomeCard extends StatefulWidget {
  const TeamSummaryHomeCard({super.key, required this.seasonId});

  final String? seasonId;

  @override
  State<TeamSummaryHomeCard> createState() => _TeamSummaryHomeCardState();
}

class _TeamSummaryHomeCardState extends State<TeamSummaryHomeCard> {
  final Map<String, TeamAdoption?> _data = {};
  String _key = '';

  static const _kPrefOpen = 'team_summary_open';
  // Oturum boyunca bellekte; ilk açılışta cihazdan okunur.
  static Set<String>? _open;

  @override
  void initState() {
    super.initState();
    TeamAdoption.changes.addListener(_reload);
    if (_open == null) {
      SharedPreferences.getInstance().then((p) {
        _open ??= (p.getStringList(_kPrefOpen) ?? const []).toSet();
        if (mounted) setState(() {});
      });
    }
  }

  void _toggle(String teamId) {
    final open = _open ??= {};
    setState(() {
      if (!open.remove(teamId)) open.add(teamId);
    });
    SharedPreferences.getInstance().then(
      (p) => p.setStringList(_kPrefOpen, open.toList()),
    );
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
        if (e.value != null &&
            e.value!.total > 0 &&
            !_complete(e.value!, showId))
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

  /// Eksik sayıları: numarası olmayan (sorumlu ekleyebilir), numarası olup
  /// uygulamada olmayan, kimliği onaysız (yalnız kimlik açıksa).
  static ({int phone, int invite, int identity}) _missing(
    TeamAdoption a,
    bool showId,
  ) => (
    phone: a.missingPhones,
    invite: a.players.where((p) => !p.registered && p.phoneOk).length,
    identity: showId ? a.total - a.verified : 0,
  );

  /// Hepsi tamamsa kart gösterilmez.
  static bool _complete(TeamAdoption a, bool showId) {
    final c = _missing(a, showId);
    return c.phone == 0 && c.invite == 0 && c.identity == 0;
  }

  /// Üç eksik tek satırda ("11 Telefon | 8 Uygulama | 24 Kimlik"); her
  /// bölüm Takım Durumu'nu kendi sekmesinde açar. Tamam olan bölümde ✓.
  /// Sığmazsa (dar telefon, büyük yazı, üç haneli sayı) yazı küçülür.
  Widget _strip(
    List<(int, String, Color, TeamStatusTab)> parts,
    void Function(TeamStatusTab) open,
  ) {
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: AppStyle.r(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (n, label, color, tab)) in parts.indexed)
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : Border(
                            left: BorderSide(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => open(tab),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (n == 0)
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: kInviteGreen,
                                  )
                                else
                                  Text(
                                    '$n',
                                    style: TextStyle(
                                      color: color,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                const SizedBox(width: 5),
                                Text(
                                  label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    color: n == 0 ? kAdminMuted : Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(String teamId, TeamAdoption a, bool showId) {
    final name = a.teamName.isEmpty ? 'Takımım' : a.teamName;
    final counts = _missing(a, showId);
    void open(TeamStatusTab tab) => TeamStatusScreen.open(
      context,
      seasonId: widget.seasonId!,
      teamId: teamId,
      title: name,
      tab: tab,
      showId: showId,
      initial: a,
    );
    final expanded = _open?.contains(teamId) ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: AppStyle.c(0xFF1E293B),
          borderRadius: AppStyle.r(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => _toggle(teamId),
              borderRadius: AppStyle.r(10),
              child: Row(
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
                  const SizedBox(width: 8),
                  Tooltip(
                    message: expanded ? 'Kapat' : 'Aç',
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: Color(0xFFE2E8F0),
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: !expanded
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                                kIdentityBlue,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'EKSİKLER · dokun, tamamla',
                          style: TextStyle(
                            color: kAdminMuted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _strip([
                          (
                            counts.phone,
                            'Telefon',
                            kPhoneAmber,
                            TeamStatusTab.phone,
                          ),
                          (
                            counts.invite,
                            'Uygulama',
                            kAdminAccent,
                            TeamStatusTab.invite,
                          ),
                          if (showId)
                            (
                              counts.identity,
                              'Kimlik',
                              kIdentityBlue,
                              TeamStatusTab.identity,
                            ),
                        ], open),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
