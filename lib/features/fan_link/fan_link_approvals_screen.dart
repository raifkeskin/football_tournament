import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';

/// Profil bağlama onayı: taraftar "Futbolcu Ol" dediğinde adına kayıtlı
/// (ibrazla onaylı ya da başka numaralı) bir profil bulunduysa talep buraya
/// düşer. Admin ya da profilin turnuvalarından birinin sahibi onaylar
/// (fan_link_pending / fan_link_decide).
class FanLinkApprovalsScreen extends StatefulWidget {
  const FanLinkApprovalsScreen({super.key, this.leagueId});

  /// Yönetim Panelinden açılınca turnuva; null: yetkili olunan hepsi.
  final String? leagueId;

  static Future<void> open(BuildContext context, {String? leagueId}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'FanLinkApprovalsScreen'),
          builder: (_) => FanLinkApprovalsScreen(leagueId: leagueId),
        ),
      );

  /// Bekleyen talepler (Yönetim Paneli sayacı da kullanır).
  static Future<List<Map<String, dynamic>>> load(String? leagueId) async {
    final r = await Supabase.instance.client.rpc(
      'fan_link_pending',
      params: {'p_league': leagueId},
    );
    return [
      for (final e in (r as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
  }

  /// Karar verilince panel sayacı yenilensin.
  static final changed = ValueNotifier<int>(0);

  @override
  State<FanLinkApprovalsScreen> createState() => _FanLinkApprovalsScreenState();
}

class _FanLinkApprovalsScreenState extends State<FanLinkApprovalsScreen> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await FanLinkApprovalsScreen.load(widget.leagueId);
      if (!mounted) return;
      setState(() {
        _items = list;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = dbErrorText(e);
        _loading = false;
      });
    }
  }

  static String _date(Object? v) {
    final d = DateTime.tryParse('${v ?? ''}');
    if (d == null) return '-';
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  Future<void> _review(Map<String, dynamic> r) async {
    final messenger = ScaffoldMessenger.of(context);
    final lines = [
      'Hesap: ${r['fan_name'] ?? ''} · ${r['fan_phone'] ?? ''}',
      'Kimlik (çip): ${r['chip_name'] ?? ''} · ${_date(r['chip_birth'])}',
      'Profil: ${r['player_name'] ?? ''} · ${_date(r['player_birth'])}',
      if ((r['team'] ?? '').toString().isNotEmpty) '${r['team']}',
      if (r['verified'] == true) 'Profil kimlikle onaylı (aynı kimlik).',
      if (r['profile_phone'] != null)
        'Profilde farklı numara var: ${r['profile_phone']}. Onaylarsan '
            'hesabın numarası yazılır.',
    ];
    final ok = await showAdminDecisionDialog(
      context: context,
      title: 'Profil bağlama',
      message:
          '${lines.join('\n')}\n\nBu hesap bu futbolcu profiline bağlansın mı?',
      confirmLabel: 'Bağla',
      cancelLabel: 'Reddet',
      destructive: false,
      icon: Icons.link_rounded,
    );
    if (ok == null || !mounted) return;
    try {
      await Supabase.instance.client.rpc(
        'fan_link_decide',
        params: {'p_id': r['id'], 'p_approve': ok},
      );
      messenger.showSnackBar(
        SnackBar(content: Text(ok ? 'Profil bağlandı.' : 'Talep reddedildi.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(dbErrorText(e))));
    }
    FanLinkApprovalsScreen.changed.value++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Profil Bağlama Onayı',
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: kAdminMuted),
                      ),
                    )
                  else if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 60),
                      child: Text(
                        'Bağlama onayı bekleyen talep yok.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kAdminMuted, fontSize: 15),
                      ),
                    )
                  else
                    for (final r in _items)
                      AppListRow(
                        onTap: () => _review(r),
                        leading: const Icon(
                          Icons.link_rounded,
                          color: Color(0xFF38BDF8),
                          size: 28,
                        ),
                        leadingWidth: 30,
                        title: Text(
                          '${r['player_name'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            'Hesap: ${r['fan_name'] ?? ''}',
                            if ((r['team'] ?? '').toString().isNotEmpty)
                              '${r['team']}',
                          ].join(' · '),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}
