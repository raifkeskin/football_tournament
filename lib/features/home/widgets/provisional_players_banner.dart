import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/match_pick_sheet.dart';
import '../../match/screens/provisional_players_screen.dart';
import '../../match/services/provisional_players.dart';

/// Yönetim Paneli ⚠: "N geçici oyuncu kayıt bekliyor" (maç günü esameye
/// kağıttan geçici eklenenler). Dokununca Geçici Oyuncular ekranı açılır.
class ProvisionalPlayersBanner extends StatefulWidget {
  const ProvisionalPlayersBanner({
    super.key,
    required this.leagueId,
    this.regionId,
    this.onCount,
    this.compact = false,
  });

  final String leagueId;

  /// Yönetim Panelinde seçili bölge: yalnız o bölgenin (ve bölgesiz) kayıtları.
  final String? regionId;

  /// Görünen kayıt sayısı değişince (gizliyse 0); panel uyarı sekmesi.
  final ValueChanged<int>? onCount;

  /// Yönetim Paneli › Bekleyen Onaylar içinde tek satır olarak çizilir.
  final bool compact;

  @override
  State<ProvisionalPlayersBanner> createState() =>
      _ProvisionalPlayersBannerState();
}

class _ProvisionalPlayersBannerState extends State<ProvisionalPlayersBanner> {
  static const _red = Color(0xFFF87171);
  static final Map<String, List<Map<String, dynamic>>> _cache = {};

  List<Map<String, dynamic>> _items = const [];
  bool _canSee = false;
  int? _reported;

  @override
  void initState() {
    super.initState();
    _items = _inRegion(_cache[widget.leagueId] ?? const []);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final canSee = AppSession.of(context).value.hasManagementPanel;
    if (canSee != _canSee) {
      _canSee = canSee;
      _load();
    }
  }

  List<Map<String, dynamic>> _inRegion(List<Map<String, dynamic>> list) {
    final r = widget.regionId;
    if (r == null) return list;
    return [
      for (final x in list)
        if (x['region_id'] == null || x['region_id'].toString() == r) x,
    ];
  }

  @override
  void didUpdateWidget(covariant ProvisionalPlayersBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.regionId != widget.regionId &&
        oldWidget.leagueId == widget.leagueId) {
      setState(() => _items = _inRegion(_cache[widget.leagueId] ?? const []));
    }
    if (oldWidget.leagueId != widget.leagueId) {
      _items = _inRegion(_cache[widget.leagueId] ?? const []);
      _load();
    }
  }

  Future<void> _load() async {
    if (!_canSee) {
      if (_items.isNotEmpty && mounted) setState(() => _items = const []);
      return;
    }
    final league = widget.leagueId;
    try {
      final list = await ProvisionalPlayers.list(league);
      _cache[league] = list;
      if (mounted && league == widget.leagueId) {
        setState(() => _items = _inRegion(list));
      }
    } catch (_) {
      // Uyarı gösterilemezse panel etkilenmez.
    }
  }

  Future<void> _open() async {
    await ProvisionalPlayersScreen.open(
      context,
      leagueId: widget.leagueId,
      regionId: widget.regionId,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _canSee ? _items.length : 0;
    if (shown != _reported) {
      _reported = shown;
      final cb = widget.onCount;
      if (cb != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => cb(shown));
      }
    }
    if (shown == 0) return const SizedBox.shrink();
    if (widget.compact) {
      return PanelAlertRow(
        icon: Icons.person_add_alt_1_rounded,
        color: const Color(0xFFF43F5E),
        title: 'Geçici Oyuncu Kayıt',
        count: shown,
        onTap: _open,
      );
    }
    final first = _items.first;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Material(
        color: _red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _open,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _red.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 16,
                  backgroundColor: _red,
                  child: Icon(
                    Icons.person_add_alt_1_rounded,
                    size: 17,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shown == 1
                            ? 'Geçici oyuncu kayıt bekliyor'
                            : '$shown geçici oyuncu kayıt bekliyor',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        shown == 1
                            ? '${first['name']} · ${first['team_name'] ?? ''}'
                            : 'Kimlik okut, kişiyle eşle ya da bilgileri tamamla',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: _red),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
