import 'package:flutter/material.dart';
import '../../../core/utils/friendly_error.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/team_crest.dart';

/// Ana sayfa: oyuncunun açık Katılım Durum Sorgulamaları; "Geliyorum /
/// Gelemiyorum" buradan işaretlenir. Sorgu sonlandırılınca ya da maç
/// başlayınca kart kalkar (attendance_my_polls).
class AttendanceHomeCard extends StatefulWidget {
  const AttendanceHomeCard({super.key, required this.leagueId});

  final String leagueId;

  /// Ana sayfa yenilenince artırılır.
  static final refresh = ValueNotifier<int>(0);

  /// Bir yanıt kaydedilince artar; anket sayacını gösteren yerler yenilenir.
  static final answerSaved = ValueNotifier<int>(0);

  /// Bütün sorgular yanıtlandıysa kart kalkar; selamlamada yeşil tikli
  /// katılım ikonu çıkar (ilk cevabın durumu: yes / no).
  static final answered = ValueNotifier<String?>(null);

  /// İkona dokununca kart yeniden açılır (yanıt değiştirmek için).
  static final expanded = ValueNotifier<bool>(false);

  @override
  State<AttendanceHomeCard> createState() => _AttendanceHomeCardState();
}

class _AttendanceHomeCardState extends State<AttendanceHomeCard> {
  /// Turnuva başına son liste: ekrana dönüşte kart beklemeden görünür.
  static final Map<String, List<Map<String, dynamic>>> _cache = {};

  List<Map<String, dynamic>> _polls = const [];
  String? _busy;
  String? _uid;

  /// Yanıtı değiştirilen satır, tümü gösterilsin mi.
  String? _editingId;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _polls = _cache[widget.leagueId] ?? const [];
    AttendanceHomeCard.refresh.addListener(_load);
    AttendanceHomeCard.expanded.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Selamlamadaki ikonun durumu (çizim sırasında değiştirilmez).
  void _publish(String? v) {
    if (AttendanceHomeCard.answered.value == v) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AttendanceHomeCard.answered.value = v;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final uid = AppSession.of(context).value.user?.id;
    if (uid != _uid) {
      _uid = uid;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant AttendanceHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leagueId != widget.leagueId) {
      _polls = _cache[widget.leagueId] ?? const [];
      _load();
    }
  }

  @override
  void dispose() {
    AttendanceHomeCard.refresh.removeListener(_load);
    AttendanceHomeCard.expanded.removeListener(_rebuild);
    super.dispose();
  }

  Future<void> _load() async {
    if (_uid == null) {
      if (_polls.isNotEmpty && mounted) setState(() => _polls = const []);
      return;
    }
    final league = widget.leagueId;
    try {
      final rows = await Supabase.instance.client.rpc(
        'attendance_my_polls',
        params: {'p_league_id': league},
      );
      final list = [
        for (final r in (rows as List? ?? const []))
          Map<String, dynamic>.from(r as Map),
      ];
      _cache[league] = list;
      if (mounted && league == widget.leagueId) setState(() => _polls = list);
    } catch (_) {}
  }

  Future<void> _answer(Map<String, dynamic> p, String status) async {
    if (_busy != null) return;
    if (p['status'] == status) {
      // Aynı cevap: değiştirmeden kapatılır.
      setState(() => _editingId = null);
      return;
    }
    setState(() => _busy = '${p['id']}');
    try {
      await Supabase.instance.client.rpc(
        'attendance_set',
        params: {
          'p_poll_id': p['id'],
          'p_player_id': p['player_id'],
          'p_status': status,
        },
      );
      AttendanceHomeCard.answerSaved.value++;
      final prev = p['status'];
      if (prev == 'yes') p['yes_count'] = _count(p, 'yes_count') - 1;
      if (prev == 'no') p['no_count'] = _count(p, 'no_count') - 1;
      p['${status}_count'] = _count(p, '${status}_count') + 1;
      p['status'] = status;
      _editingId = null;
      // Yanıt değiştirmek için açıldıysa: hepsi yanıtlıysa yeniden ikona döner.
      if (_polls.every((x) => x['status'] != null)) {
        AttendanceHomeCard.expanded.value = false;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kaydedilemedi: ${friendlyErrorText(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_uid == null || _polls.isEmpty) {
      _publish(null);
      return const SizedBox.shrink();
    }
    // Hepsi yanıtlandıysa kart yer kaplamaz: selamlamada ikon olur.
    if (_polls.every((p) => p['status'] != null)) {
      _publish('${_polls.first['status']}');
      if (!AttendanceHomeCard.expanded.value) return const SizedBox.shrink();
    } else {
      _publish(null);
    }
    // Cevapsızlar üstte, sonra maç sırası (RPC tarih sırasıyla döner).
    final sorted = [
      ..._polls.where((p) => p['status'] == null),
      ..._polls.where((p) => p['status'] != null),
    ];
    final single = sorted.length == 1;
    final shown = _showAll || sorted.length <= 3 ? sorted : sorted.take(3);
    final rest = sorted.length - shown.length;
    final todo = sorted.where((p) => p['status'] == null).length;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
            child: Row(
              children: [
                const Icon(
                  Icons.how_to_reg_rounded,
                  color: kAdminAccent,
                  size: 18,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Katılım Durum Sorgulama',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kAdminAccent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (single)
                  _countsButton(sorted.first)
                else
                  Text(
                    todo > 0 ? '$todo yanıt bekliyor' : 'Hepsi yanıtlandı',
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          for (final (i, p) in shown.indexed) ...[
            if (i > 0 || !single)
              Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
            _row(p, single: single),
          ],
          if (rest > 0) ...[
            Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
            InkWell(
              onTap: () => setState(() => _showAll = true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Text(
                  '+$rest sorgu daha',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: kAdminAccent,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  int _count(Map<String, dynamic> p, String key) =>
      int.tryParse('${p[key] ?? 0}') ?? 0;

  Widget _dots(Map<String, dynamic> p, {double size = 12.5}) {
    Widget dot(Color c) => Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    final style = TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot(kAdminAccent),
        const SizedBox(width: 4),
        Text('${_count(p, 'yes_count')}', style: style),
        const SizedBox(width: 8),
        dot(kAdminDanger),
        const SizedBox(width: 4),
        Text('${_count(p, 'no_count')}', style: style),
      ],
    );
  }

  /// Tek sorguda başlığın sağı: sayılar; basınca liste.
  Widget _countsButton(Map<String, dynamic> p) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(9),
    child: InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () => _showList(p),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.list_rounded, size: 16, color: Colors.white70),
            const SizedBox(width: 6),
            _dots(p),
          ],
        ),
      ),
    ),
  );

  /// Cevap verildiyse durum rozeti (cevap beklerken düğmeler zaten altta).
  Widget _statusPill(String status) {
    final yes = status == 'yes';
    final c = yes ? kAdminAccent : kAdminDanger;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            yes ? Icons.check_rounded : Icons.close_rounded,
            size: 14,
            color: c,
          ),
          const SizedBox(width: 3),
          Text(
            yes ? 'Geliyorsun' : 'Gelemiyorsun',
            style: TextStyle(
              color: c,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  /// Bilet koçanı: gün adı, gün, ay, saat.
  Widget _stub(Map<String, dynamic> p) {
    final d = DateTime.tryParse('${p['date'] ?? ''}');
    final t = '${p['time'] ?? ''}';
    const dark = Color(0xFF04211A);
    const small = TextStyle(
      color: dark,
      fontSize: 10.5,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
    );
    return Container(
      width: 62,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: kAdminAccent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (d != null) ...[
            Text(DateFormat('EEE', 'tr_TR').format(d).trUpper, style: small),
            Text(
              '${d.day}',
              style: const TextStyle(
                color: dark,
                fontSize: 26,
                height: 1.05,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(DateFormat('MMM', 'tr_TR').format(d).trUpper, style: small),
          ] else
            const Text('—', style: TextStyle(color: dark, fontSize: 22)),
          if (t.length >= 5) ...[
            const SizedBox(height: 3),
            Text(
              t.substring(0, 5),
              style: const TextStyle(
                color: dark,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _teamLine(String name, String logo, {required bool mine}) => Row(
    children: [
      TeamCrest(name: name, logoUrl: logo, size: 22),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: mine ? Colors.white : Colors.white70,
            fontSize: 14,
            fontWeight: mine ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  Widget _smallButton(String text, VoidCallback onTap) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: onTap,
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white38),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    ),
  );

  /// Bilet: solda tarih/saat koçanı; sağda armalı takımlar, saha ve yanıt.
  Widget _row(Map<String, dynamic> p, {required bool single}) {
    final id = '${p['id']}';
    final status = p['status']?.toString();
    final editing = _editingId == id;
    final busy = _busy == id;
    final choose = status == null || editing;
    final team = '${p['team'] ?? ''}';
    final home = '${p['home'] ?? ''}';
    final away = '${p['away'] ?? ''}';
    final pitch = '${p['pitch'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _stub(p),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _teamLine(
                    home,
                    '${p['home_logo'] ?? ''}',
                    mine: home == team,
                  ),
                  const SizedBox(height: 5),
                  _teamLine(
                    away,
                    '${p['away_logo'] ?? ''}',
                    mine: away == team,
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      if (pitch.isNotEmpty) ...[
                        const Icon(
                          Icons.place_outlined,
                          size: 14,
                          color: kAdminMuted,
                        ),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          pitch,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (!single) ...[
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _showList(p),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: _dots(p, size: 12),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (status != null && !editing) ...[
                        _statusPill(status),
                        const SizedBox(width: 6),
                        _smallButton(
                          'Değiştir',
                          () => setState(() => _editingId = id),
                        ),
                      ] else if (editing)
                        _smallButton(
                          'Vazgeç',
                          () => setState(() => _editingId = null),
                        ),
                    ],
                  ),
                  if (choose) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _choice(
                            'Geliyorum',
                            kAdminAccent,
                            status == 'yes',
                            busy ? null : () => _answer(p, 'yes'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _choice(
                            'Gelemiyorum',
                            kAdminDanger,
                            status == 'no',
                            busy ? null : () => _answer(p, 'no'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Gelen / gelemeyen / cevapsız listesi (kadrodaki herkes görebilir).
  Future<void> _showList(Map<String, dynamic> p) async {
    final future = Supabase.instance.client.rpc(
      'attendance_summary',
      params: {'p_match_id': p['match_id'], 'p_team_id': p['team_id']},
    );
    var tab = 'yes';
    await showAdminPopup<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setPopup) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          child: FutureBuilder(
            future: future,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const SizedBox(
                  height: 160,
                  child: Center(
                    child: CircularProgressIndicator(color: kAdminAccent),
                  ),
                );
              }
              final data = snap.data is Map ? snap.data as Map : const {};
              final players = [
                for (final r in (data['players'] as List? ?? const []))
                  Map<String, dynamic>.from(r as Map),
              ];
              final groups = {
                'yes': players.where((x) => x['status'] == 'yes').toList(),
                'no': players.where((x) => x['status'] == 'no').toList(),
                'none': players.where((x) => x['status'] == null).toList(),
              };
              const labels = {
                'yes': 'Geliyor',
                'no': 'Gelemiyor',
                'none': 'Cevapsız',
              };
              const colors = {
                'yes': kAdminAccent,
                'no': kAdminDanger,
                'none': Colors.white70,
              };
              final list = groups[tab]!;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AdminDialogHeader(
                    icon: Icons.how_to_reg_rounded,
                    title: 'Katılım Listesi',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final k in ['yes', 'no', 'none']) ...[
                        if (k != 'yes') const SizedBox(width: 6),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setPopup(() => tab = k),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: tab == k ? colors[k]! : Colors.white24,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '${groups[k]!.length}',
                                    style: TextStyle(
                                      color: tab == k
                                          ? colors[k]
                                          : Colors.white70,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    labels[k]!,
                                    style: TextStyle(
                                      color: tab == k ? colors[k] : kAdminMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(ctx).height * 0.45,
                    ),
                    child: list.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(18),
                            child: Text(
                              'Kimse yok.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: kAdminMuted),
                            ),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              // İki sütun: kalabalık listede aşağı uzamasın.
                              for (var i = 0; i < list.length; i += 2)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _listName(
                                          list[i],
                                          p,
                                          colors[tab]!,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: i + 1 < list.length
                                            ? _listName(
                                                list[i + 1],
                                                p,
                                                colors[tab]!,
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Listedeki ad; kişinin kendisi renkli ve kalın.
  Widget _listName(Map<String, dynamic> x, Map<String, dynamic> p, Color c) {
    final me = '${x['id']}' == '${p['player_id']}';
    return Text(
      '${x['name'] ?? ''}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: me ? (c == Colors.white70 ? kAdminAmber : c) : Colors.white,
        fontWeight: me ? FontWeight.w800 : FontWeight.w600,
        fontSize: 13.5,
        height: 1.25,
      ),
    );
  }

  Widget _choice(String label, Color color, bool on, VoidCallback? onTap) {
    return Material(
      color: on ? color : color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: 1.5),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}
