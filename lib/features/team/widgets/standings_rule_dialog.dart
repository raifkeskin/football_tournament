import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/standings_rules.dart';
import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';

/// Puan durumu sıralamasını değiştirebilir mi: admin, kurucu başkan ve o
/// sezonda bölgesi olan bölge sorumlusu (sunucu da aynı kuralı uygular).
bool canEditStandingsRule(
  AppSessionState s, {
  required String? leagueId,
  required String seasonId,
}) => s.canManageLeague(leagueId) || s.regionsInSeason(seasonId).isNotEmpty;

/// Puan Durumu Sıralaması penceresi: puandan sonra bakılacak kriterler
/// sürüklenerek sıralanır, istenmeyen kapatılır. Varsayılan sezonun fikstür
/// tipinden gelir (Rövanşlı açık/kapalı); varsayılanla aynı sıra kaydedilirse
/// sezon fikstür tipini izlemeye devam eder. Kaydedilirse true döner.
Future<bool> showStandingsRuleDialog(
  BuildContext context, {
  required String seasonId,
  bool? doubleRound,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _StandingsRuleDialog(
      seasonId: seasonId,
      doubleRound: doubleRound ?? StandingsRules.doubleRound(seasonId),
    ),
  );
  return saved == true;
}

class _StandingsRuleDialog extends StatefulWidget {
  const _StandingsRuleDialog({
    required this.seasonId,
    required this.doubleRound,
  });

  final String seasonId;
  final bool doubleRound;

  @override
  State<_StandingsRuleDialog> createState() => _StandingsRuleDialogState();
}

class _StandingsRuleDialogState extends State<_StandingsRuleDialog> {
  late List<String> _order;
  late Set<String> _on;
  bool _saving = false;
  String? _error;

  List<String> get _default => StandingsRules.defaultFor(widget.doubleRound);

  @override
  void initState() {
    super.initState();
    _reset(StandingsRules.of(widget.seasonId));
  }

  /// Açık kriterler kuraldaki sırayla üstte, kapalılar alışılmış sırayla altta.
  void _reset(List<String> rule) {
    _order = [
      ...rule,
      for (final c in StandingsCriteria.all)
        if (!rule.contains(c)) c,
    ];
    _on = {...rule};
  }

  List<String> get _rule => [
    for (final c in _order)
      if (_on.contains(c)) c,
  ];

  bool get _isDefault => listEquals(_rule, _default);

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // Varsayılanla aynıysa sezon fikstür tipini izlemeye devam eder.
      await StandingsRules.save(widget.seasonId, _isDefault ? null : _rule);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is PostgrestException ? e.message : friendlyErrorText(e);
        });
      }
    }
  }

  Widget _fixed(IconData icon, String title, String sub) => Container(
    color: Colors.white.withValues(alpha: 0.03),
    padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
    child: Row(
      children: [
        Icon(icon, size: 16, color: kAdminMuted),
        const SizedBox(width: 30),
        Expanded(child: _texts(title, sub, on: true)),
      ],
    ),
  );

  Widget _texts(String title, String sub, {required bool on}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        style: TextStyle(
          color: on ? Colors.white : Colors.white38,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(
        sub,
        style: TextStyle(
          color: on ? kAdminMuted : Colors.white24,
          fontSize: 11.5,
          height: 1.25,
        ),
      ),
    ],
  );

  Widget _item(int i) {
    final c = _order[i];
    final on = _on.contains(c);
    final n = on ? _rule.indexOf(c) + 1 : null;
    return Material(
      key: ValueKey(c),
      color: const Color(0xFF1E293B),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.drag_indicator_rounded,
                  color: kAdminMuted,
                  size: 20,
                ),
              ),
            ),
            SizedBox(
              width: 20,
              child: Text(
                n == null ? '–' : '$n',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'BarlowCondensed',
                  color: n == null ? Colors.white24 : const Color(0xFFFBBF24),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _texts(
                StandingsCriteria.labels[c] ?? c,
                StandingsCriteria.help[c] ?? '',
                on: on,
              ),
            ),
            Switch.adaptive(
              value: on,
              activeTrackColor: kAdminAccent,
              onChanged: _saving
                  ? null
                  : (v) => setState(() => v ? _on.add(c) : _on.remove(c)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.88;
    final fixture = widget.doubleRound ? 'Rövanşlı (çift devre)' : 'Tek maç';
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(context),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            decoration: adminDialogDecoration(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AdminDialogHeader(
                  icon: Icons.sort_rounded,
                  title: 'Puan Durumu Sıralaması',
                  subtitle: 'Puan eşitse yukarıdan aşağı sırayla bakılır',
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _isDefault
                              ? 'Fikstür: $fixture. Bu sezonun varsayılan '
                                    'sıralaması kullanılıyor.'
                              : 'Fikstür: $fixture. Özel sıralama; fikstür '
                                    'tipi değişse de bu sıra kalır.',
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                        if (!_isDefault)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _saving
                                  ? null
                                  : () => setState(() => _reset(_default)),
                              icon: const Icon(Icons.restart_alt, size: 18),
                              label: const Text('Varsayılana Dön'),
                            ),
                          ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _fixed(
                                Icons.lock_outline_rounded,
                                'Puan',
                                'Her zaman ilk',
                              ),
                              ReorderableListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                buildDefaultDragHandles: false,
                                itemCount: _order.length,
                                onReorderItem: (from, to) => setState(
                                  () =>
                                      _order.insert(to, _order.removeAt(from)),
                                ),
                                itemBuilder: (_, i) => _item(i),
                              ),
                              _fixed(
                                Icons.lock_outline_rounded,
                                'Takım adı',
                                'Her zaman son',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(
                                text: 'Eşitlikte: ',
                                style: TextStyle(color: kAdminMuted),
                              ),
                              TextSpan(text: StandingsRules.summary(_rule)),
                            ],
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: kAdminDanger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                AdminPrimaryButton(
                  label: _saving ? 'KAYDEDİLİYOR…' : 'KAYDET',
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Puan durumunun altındaki kural satırı: "Eşitlikte: genel averaj › ikili
/// maç › atılan gol". Değiştirebilen (admin, kurucu, bölge sorumlusu) için
/// dokununca Puan Durumu Sıralaması penceresi açılır.
class StandingsRuleLine extends StatelessWidget {
  const StandingsRuleLine({
    super.key,
    required this.seasonId,
    required this.leagueId,
  });

  final String seasonId;
  final String? leagueId;

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final canEdit = canEditStandingsRule(
      session,
      leagueId: leagueId,
      seasonId: seasonId,
    );
    return ValueListenableBuilder(
      valueListenable: StandingsRules.map,
      builder: (context, _, _) {
        final text = Text.rich(
          TextSpan(
            children: [
              const TextSpan(
                text: 'Puan Eşitliğinde : ',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(
                text: StandingsRules.summary(StandingsRules.of(seasonId)),
              ),
            ],
          ),
          style: const TextStyle(color: Color(0xCC94A3B8), fontSize: 11),
        );
        if (!canEdit) return text;
        return InkWell(
          onTap: () => showStandingsRuleDialog(context, seasonId: seasonId),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Flexible(child: text),
                const SizedBox(width: 6),
                Icon(Icons.tune_rounded, size: 15, color: kAdminAccent),
              ],
            ),
          ),
        );
      },
    );
  }
}
