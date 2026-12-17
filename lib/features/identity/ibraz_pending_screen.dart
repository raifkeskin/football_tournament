import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import '../auth/registration/registration_service.dart'
    show RegistrationService;
import '../team/screens/team_squad_screen.dart' show BirthDateInputFormatter;
import 'id_card_reader.dart' show tcValid;
import 'identity_service.dart';
import 'verified_badge.dart';

/// Kimlik ibrazı onayı bekleyen kayıtlar. Yetkili, kişinin girdiği bilgileri
/// kimlikle gözle karşılaştırır; yanlışsa düzeltir, sonra onaylar ya da
/// reddeder. Onaylanan profil turuncu tikli olur.
class IbrazPendingScreen extends StatefulWidget {
  const IbrazPendingScreen({super.key, this.leagueId, this.regionId});

  /// Yönetim Panelinden açılınca turnuva ve bölge kapsamı; null: hepsi.
  final String? leagueId;
  final String? regionId;

  static Future<void> open(
    BuildContext context, {
    String? leagueId,
    String? regionId,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'IbrazPendingScreen'),
      builder: (_) =>
          IbrazPendingScreen(leagueId: leagueId, regionId: regionId),
    ),
  );

  /// Bekleyen ibrazları turnuva / bölgeye süzer. Turnuvada (Tümü): o
  /// turnuvanın aktif sezon kadrolarındakiler + hiçbir kadroda olmayanlar
  /// (yeni kayıt). Bölge seçiliyse yalnız o bölgedeki takımların kadroları.
  static Future<List<Map<String, dynamic>>> scoped(
    List<Map<String, dynamic>> rows, {
    String? leagueId,
    String? regionId,
  }) async {
    if (leagueId == null || rows.isEmpty) return rows;
    final sb = Supabase.instance.client;
    final ids = [for (final r in rows) '${r['id']}'];
    final seasons = await sb
        .from('seasons')
        .select('id')
        .eq('league_id', leagueId)
        .eq('is_active', true)
        .isFilter('deleted_at', null);
    final sids = [for (final r in seasons) '${r['id']}'];
    final rostered = await sb
        .from('season_team_players')
        .select('player_id, season_id, team_id')
        .inFilter('player_id', ids)
        .eq('is_active', true);
    final anyRoster = {for (final r in rostered) '${r['player_id']}'};
    Set<String> keep;
    if (regionId == null) {
      keep = {
        for (final r in rostered)
          if (sids.contains('${r['season_id']}')) '${r['player_id']}',
      };
      return [
        for (final r in rows)
          if (keep.contains('${r['id']}') || !anyRoster.contains('${r['id']}'))
            r,
      ];
    }
    if (sids.isEmpty) return const [];
    final teams = await sb
        .from('season_teams')
        .select('season_id, team_id, groups(region_id)')
        .inFilter('season_id', sids);
    final inRegion = {
      for (final t in teams)
        if ('${(t['groups'] as Map?)?['region_id'] ?? ''}' == regionId)
          '${t['season_id']}|${t['team_id']}',
    };
    keep = {
      for (final r in rostered)
        if (inRegion.contains('${r['season_id']}|${r['team_id']}'))
          '${r['player_id']}',
    };
    return [
      for (final r in rows)
        if (keep.contains('${r['id']}')) r,
    ];
  }

  /// Panel şeridi ve sayaç yenilensin diye onay/ret sonrası artar.
  static final changed = ValueNotifier<int>(0);

  @override
  State<IbrazPendingScreen> createState() => _IbrazPendingScreenState();
}

class _IbrazPendingScreenState extends State<IbrazPendingScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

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
      final r = await _sb.rpc('ibraz_pending_list');
      final items = await IbrazPendingScreen.scoped(
        [
          for (final e in (r as List? ?? const []))
            Map<String, dynamic>.from(e as Map),
        ],
        leagueId: widget.leagueId,
        regionId: widget.regionId,
      );
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Liste yüklenemedi. Aşağı çekerek yenileyin.';
        });
      }
    }
  }

  static String _birthText(dynamic v) {
    final d = DateTime.tryParse((v ?? '').toString());
    return d == null ? '' : DateFormat('dd-MM-yyyy').format(d);
  }

  String _ago(dynamic v) {
    final d = DateTime.tryParse((v ?? '').toString());
    if (d == null) return '';
    final diff = DateTime.now().difference(d.toLocal());
    if (diff.inDays >= 1) return '${diff.inDays} gün önce';
    if (diff.inHours >= 1) return '${diff.inHours} sa önce';
    return 'az önce';
  }

  Future<void> _review(Map<String, dynamic> row) async {
    final first = TextEditingController(text: (row['name'] ?? '').toString());
    final last = TextEditingController(text: (row['surname'] ?? '').toString());
    final birth = TextEditingController(text: _birthText(row['birth']));
    final tc = TextEditingController(text: (row['tc'] ?? '').toString());
    String? error;
    var busy = false;

    final done = await showAdminPopup<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> approve() async {
            DateTime? b;
            try {
              b = birth.text.length == 10
                  ? DateFormat('dd-MM-yyyy').parseStrict(birth.text)
                  : null;
            } catch (_) {
              b = null;
            }
            if (!tcValid(tc.text.trim())) {
              setD(() => error = 'TC kimlik numarası geçersiz.');
              return;
            }
            if (b == null) {
              setD(() => error = 'Doğum tarihi GG-AA-YYYY olmalı.');
              return;
            }
            setD(() {
              busy = true;
              error = null;
            });
            try {
              final r = await _sb.rpc(
                'ibraz_approve',
                params: {
                  'p_player': row['id'],
                  'p_first': first.text.trim(),
                  'p_last': last.text.trim(),
                  'p_birth': DateFormat('yyyy-MM-dd').format(b),
                  'p_tc': tc.text.trim(),
                },
              );
              final code = (r ?? '').toString();
              if (code == 'ok') {
                if (ctx.mounted) Navigator.pop(ctx, true);
                return;
              }
              setD(() {
                busy = false;
                error = switch (code) {
                  'tc_taken' =>
                    'Bu TC başka bir onaylı profilde kayıtlı. Çift kayıt olabilir.',
                  'duplicate' =>
                    'Aynı ad soyad ve doğum tarihli başka bir profil var.',
                  'invalid_tc' => 'TC kimlik numarası geçersiz.',
                  'invalid_data' => 'Ad, soyad ve doğum tarihini kontrol edin.',
                  'forbidden' => 'Bu kaydı onaylama yetkiniz yok.',
                  'not_pending' => 'Bu kayıt zaten işlenmiş.',
                  _ => RegistrationService.message(code) ?? 'İşlem başarısız.',
                };
              });
            } catch (_) {
              setD(() {
                busy = false;
                error = 'Bağlantı hatası. Tekrar deneyin.';
              });
            }
          }

          Future<void> reject() async {
            final ok = await showAdminConfirmDialog(
              context: ctx,
              title: 'Kaydı Reddet',
              message:
                  'Kimlik ibrazı onaylanmayacak; profil onaysız kalır ve '
                  'girilen TC silinir. Emin misiniz?',
              confirmLabel: 'Reddet',
              destructive: true,
            );
            if (!ok) return;
            setD(() => busy = true);
            try {
              await _sb.rpc('ibraz_reject', params: {'p_player': row['id']});
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (_) {
              setD(() {
                busy = false;
                error = 'Bağlantı hatası. Tekrar deneyin.';
              });
            }
          }

          Widget field(
            IconData icon,
            String label,
            TextEditingController c, {
            List<TextInputFormatter>? formatters,
            TextInputType? type,
            TextCapitalization cap = TextCapitalization.none,
          }) => AdminFieldRow(
            icon: icon,
            label: label,
            child: TextField(
              controller: c,
              enabled: !busy,
              keyboardType: type,
              inputFormatters: formatters,
              textCapitalization: cap,
              onChanged: (_) => setD(() => error = null),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              decoration: adminInlineInputDecoration(hint: label),
            ),
          );

          return AdminDialogCloseOverlay(
            onClose: busy ? null : () => Navigator.pop(ctx, false),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: AdminDialogHeader(
                    icon: Icons.verified_user_outlined,
                    title: 'İbrazla Onay',
                    subtitle: 'Bilgileri kimlik kartıyla karşılaştır',
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AdminFormSection(
                          title: 'Kişinin girdiği bilgiler',
                          child: AdminFieldGroup(
                            children: [
                              field(
                                Icons.credit_card_rounded,
                                'TC Kimlik No',
                                tc,
                                type: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(11),
                                ],
                              ),
                              field(
                                Icons.person_outline_rounded,
                                'Ad',
                                first,
                                cap: TextCapitalization.words,
                              ),
                              field(
                                Icons.person_outline_rounded,
                                'Soyad',
                                last,
                                cap: TextCapitalization.words,
                              ),
                              field(
                                Icons.cake_outlined,
                                'Doğum Tarihi',
                                birth,
                                type: TextInputType.number,
                                formatters: [BirthDateInputFormatter()],
                              ),
                            ],
                          ),
                        ),
                        const Text(
                          'Yanlış girilmiş alan varsa kimlikteki gibi düzelt.',
                          style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: kAdminDanger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            onPressed: busy ? null : reject,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: kAdminDanger,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text(
                              'REDDET',
                              style: TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AdminPrimaryButton(
                          label: 'ONAYLA',
                          busy: busy,
                          onPressed: busy ? null : approve,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (done == true) {
      IdentityService.invalidate((row['id'] ?? '').toString());
      IbrazPendingScreen.changed.value++;
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Onay Bekleyenler',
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
                        'Kimlik ibrazı bekleyen kayıt yok.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kAdminMuted, fontSize: 15),
                      ),
                    )
                  else
                    for (final p in _items) _card(p),
                ],
              ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> p) {
    final name = '${p['name'] ?? ''} ${p['surname'] ?? ''}'.trim();
    final team = (p['team'] ?? '').toString();
    final sub = [
      _birthText(p['birth']),
      if (team.isNotEmpty) team,
      _ago(p['requested_at']),
    ].where((e) => e.isNotEmpty).join(' · ');
    return AppListRow(
      onTap: () => _review(p),
      leading: const Icon(
        Icons.verified_rounded,
        color: kIbrazOrange,
        size: 30,
      ),
      leadingWidth: 30,
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(sub),
    );
  }
}
