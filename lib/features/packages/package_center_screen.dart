import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import 'package_edit_screen.dart';
import 'package_item_edit_screen.dart';
import 'package_models.dart';

/// Paket Merkezi (yalnız admin): turnuva paketleri, kalem kataloğu,
/// Kendin Oluştur ve ilk turnuva indirimi. Her şey veritabanında; kaydedince
/// hemen geçerli, sürüm gerekmez.
class PackageCenterScreen extends StatefulWidget {
  const PackageCenterScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'PackageCenterScreen'),
      builder: (_) => const PackageCenterScreen(),
    ),
  );

  @override
  State<PackageCenterScreen> createState() => _PackageCenterScreenState();
}

class _PackageCenterScreenState extends State<PackageCenterScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  int _tab = 0;
  List<PackageItem>? _items;
  List<PackageDef>? _pkgs;
  bool _busy = false;

  // Fiyat ayarları (Kendin Oluştur + ilk turnuva indirimi).
  bool _customOn = false;
  final _base = TextEditingController();
  final _bundleMin = TextEditingController();
  final _bundlePct = TextEditingController();
  final _firstPct = TextEditingController();
  String _loadedCfg = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_base, _bundleMin, _bundlePct, _firstPct]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  String get _cfgKey => [
    _customOn,
    _base.text.trim(),
    _bundleMin.text.trim(),
    _bundlePct.text.trim(),
    _firstPct.text.trim(),
  ].join('|');

  bool get _cfgDirty => _cfgKey != _loadedCfg;

  Future<void> _load() async {
    try {
      final res = await Future.wait<dynamic>([
        _sb.rpc('package_items_list'),
        _sb.rpc('ai_packages_list'),
        _sb
            .from('app_settings')
            .select('value')
            .eq('key', 'tournament_pricing')
            .maybeSingle(),
      ]);
      if (!mounted) return;
      final pricing = (res[2] as Map?)?['value'] as Map?;
      final custom = CustomPackageCfg.fromMap(pricing?['custom'] as Map?);
      String n(num? v) =>
          v == null ? '' : (v == v.roundToDouble() ? '${v.round()}' : '$v');
      setState(() {
        _items = [
          for (final m in res[0] as List) PackageItem.fromMap(m as Map),
        ];
        _pkgs = [for (final m in res[1] as List) PackageDef.fromMap(m as Map)];
        _customOn = custom.enabled;
        _base.text = n(custom.baseFee);
        _bundleMin.text = '${custom.bundleMin}';
        _bundlePct.text = n(custom.bundlePct);
        _firstPct.text = n(pricing?['first_discount_pct'] as num?);
        _loadedCfg = _cfgKey;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _items ??= const [];
          _pkgs ??= const [];
        });
        _snack(dbErrorText(e));
      }
    }
  }

  Future<void> _saveCfg() async {
    final base = double.tryParse(_base.text.trim().replaceAll(',', '.'));
    final min = int.tryParse(_bundleMin.text.trim());
    final pct = double.tryParse(_bundlePct.text.trim().replaceAll(',', '.'));
    final first = int.tryParse(_firstPct.text.trim());
    if (base == null || min == null || pct == null || first == null) {
      _snack('Sayıları kontrol edin.');
      return;
    }
    if (pct > 90 || first > 90) {
      _snack('İndirim en çok %90 olabilir.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'admin_set_custom_package',
        params: {
          'p_cfg': {
            'enabled': _customOn,
            'base_fee': base,
            'bundle_min': min,
            'bundle_pct': pct,
          },
        },
      );
      await _sb.rpc('admin_set_first_discount', params: {'p_pct': first});
      await _load();
      if (mounted) _snack('Fiyat ayarları kaydedildi.');
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPackage(PackageDef? p) async {
    final pkgs = _pkgs, items = _items;
    if (pkgs == null || items == null) return;
    final changed = await PackageEditScreen.open(
      context,
      all: pkgs,
      editing: p,
      items: items,
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _openItem(PackageItem? it) async {
    final items = _items;
    if (items == null) return;
    final changed = await PackageItemEditScreen.open(
      context,
      item: it,
      existingKeys: {for (final i in items) i.key},
    );
    if (changed == true && mounted) await _load();
  }

  // ───────────── Turnuva sekmesi ─────────────

  Widget _pill(String text, Color bg, Color fg) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );

  double _costOf(Iterable<String> keys) {
    var sum = 0.0;
    for (final it in _items ?? const <PackageItem>[]) {
      if (keys.contains(it.key)) sum += it.costTl ?? 0;
    }
    return sum;
  }

  String _namesOf(List<String> keys) {
    final byKey = {for (final i in _items ?? const <PackageItem>[]) i.key: i};
    return [for (final k in keys) byKey[k]?.name ?? k].join(' · ');
  }

  Widget _pkgRow(PackageDef p) {
    final cost = _costOf(p.features);
    return AppListRow(
      onTap: _busy ? null : () => _openPackage(p),
      title: Row(
        children: [
          Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
          if ((p.badge ?? '').isNotEmpty)
            _pill(p.badge!, kAdminAccent, const Color(0xFF0F172A)),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.features.isEmpty ? 'Kalem yok' : _namesOf(p.features),
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5),
          ),
          const SizedBox(height: 2),
          Text(
            [
              p.show ? "Turnuva Oluştur'da görünür" : 'Gizli',
              if (p.seasons > 0) '${p.seasons} turnuva',
              if (p.stale > 0) '${p.stale} eski içerikte',
            ].join(' · '),
            style: TextStyle(
              color: p.stale > 0 ? kAdminAmber : kAppListMuted,
              fontSize: 12,
            ),
          ),
        ],
      ),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            p.fee == null ? '—' : '${fmtPkgTl(p.fee!)} / maç',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (cost > 0)
            Text(
              'maliyet ≈ ${fmtPkgTl(cost.roundToDouble())}',
              style: const TextStyle(color: kAppListMuted, fontSize: 11.5),
            ),
        ],
      ),
    );
  }

  Widget _numField(
    TextEditingController c, {
    required String hint,
    String? suffix,
  }) => TextField(
    controller: c,
    enabled: !_busy,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]'))],
    onChanged: (_) => setState(() {}),
    style: const TextStyle(color: Colors.white, fontSize: 15),
    decoration: InputDecoration(
      isDense: true,
      border: InputBorder.none,
      hintText: hint,
      hintStyle: const TextStyle(color: kAdminMuted),
      suffixText: suffix,
      suffixStyle: const TextStyle(color: kAdminMuted),
    ),
  );

  String _customExample() {
    final cfg = CustomPackageCfg.fromMap({
      'enabled': true,
      'base_fee': double.tryParse(_base.text.replaceAll(',', '.')) ?? 0,
      'bundle_min': int.tryParse(_bundleMin.text) ?? 0,
      'bundle_pct': double.tryParse(_bundlePct.text.replaceAll(',', '.')) ?? 0,
    });
    final pick = [
      for (final i in _items ?? const <PackageItem>[])
        if (i.tournament && !i.hidden && !i.soon && i.price != null) i,
    ].take(3).toList();
    if (pick.isEmpty) return '';
    final f = cfg.feeFor(pick.map((i) => i.price!));
    return 'Örnek: ${pick.map((i) => i.name).join(' + ')} → '
        '${fmtPkgTl(f.raw)}'
        '${f.discount > 0 ? ' − ${fmtPkgTl(f.discount)} = ${fmtPkgTl(f.fee)}' : ''}'
        ' / maç';
  }

  List<Widget> _tournamentTab() {
    final pkgs = [
      for (final p in _pkgs ?? const <PackageDef>[])
        if (p.audience == 'tournament') p,
    ];
    final example = _customExample();
    return [
      const AppListSection('Turnuva paketleri · kurucu'),
      if (pkgs.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Henüz paket yok.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kAdminMuted),
          ),
        ),
      for (final p in pkgs) _pkgRow(p),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
        child: AdminFormSection(
          title: 'Kendin Oluştur',
          child: AdminFieldGroup(
            children: [
              AdminFieldRow(
                icon: Icons.tune_rounded,
                label: "Turnuva Oluştur'da göster",
                onTap: _busy
                    ? null
                    : () => setState(() => _customOn = !_customOn),
                trailing: Switch(
                  value: _customOn,
                  activeThumbColor: kAdminAccent,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _customOn = v),
                ),
                child: Text(
                  _customOn
                      ? 'Kurucu kalemleri tek tek seçer'
                      : 'Yalnız hazır paketler',
                  style: const TextStyle(color: kAdminMuted, fontSize: 13),
                ),
              ),
              AdminFieldRow(
                icon: Icons.sell_outlined,
                label: 'Temel ücret (maç başı)',
                child: _numField(_base, hint: 'Örn. 500', suffix: '₺'),
              ),
              AdminFieldRow(
                icon: Icons.playlist_add_check_rounded,
                label: 'İndirim için en az kalem',
                child: _numField(_bundleMin, hint: 'Örn. 3', suffix: 'kalem'),
              ),
              AdminFieldRow(
                icon: Icons.percent_rounded,
                label: 'Kalem indirimi',
                child: _numField(_bundlePct, hint: 'Örn. 10', suffix: '%'),
              ),
            ],
          ),
        ),
      ),
      if (example.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            '$example. Kalem fiyatları Kalemler sekmesinde.',
            style: const TextStyle(color: kAdminMuted, fontSize: 12),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: AdminFormSection(
          title: 'İlk turnuva indirimi',
          child: AdminFieldGroup(
            children: [
              AdminFieldRow(
                icon: Icons.celebration_outlined,
                label: 'İlk turnuvasını açan kurucuya',
                child: _numField(_firstPct, hint: 'Örn. 25', suffix: '%'),
              ),
            ],
          ),
        ),
      ),
      if (_cfgDirty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AdminPrimaryButton(
            label: 'Fiyat Ayarlarını Kaydet',
            busy: _busy,
            onPressed: _busy ? null : _saveCfg,
          ),
        ),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Text(
          'Paketi değiştirmek yeni satışlarda hemen geçerli olur. O paketi '
          'almış turnuvalar aldıkları içerikte kalır; paket ekranındaki '
          '"Mevcut Turnuvalara Uygula" ile güncellenir.',
          style: TextStyle(color: kAdminMuted, fontSize: 12),
        ),
      ),
    ];
  }

  // ───────────── Kalemler sekmesi ─────────────

  Widget _itemRow(PackageItem it) {
    final (bg, fg) = switch (it.status) {
      'soon' => (const Color(0xFF422006), const Color(0xFFFDE68A)),
      'hidden' => (const Color(0xFF334155), const Color(0xFFCBD5E1)),
      _ => (const Color(0xFF14532D), const Color(0xFFBBF7D0)),
    };
    return AppListRow(
      onTap: _busy ? null : () => _openItem(it),
      leading: Icon(packageItemIcon(it.icon), color: kAdminAccent, size: 24),
      leadingWidth: 24,
      title: Row(
        children: [
          Flexible(child: Text(it.name, overflow: TextOverflow.ellipsis)),
          _pill(it.statusLabel, bg, fg),
        ],
      ),
      subtitle: Text(
        [
          if (it.desc.isNotEmpty) it.desc,
          it.packages == 0 ? 'pakette yok' : '${it.packages} pakette',
        ].join(' · '),
      ),
      trailing: it.tournament
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  it.price == null ? '—' : fmtPkgTl(it.price!),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (it.costTl != null)
                  Text(
                    'maliyet ≈ ${fmtPkgTl(it.costTl!)}',
                    style: const TextStyle(
                      color: kAppListMuted,
                      fontSize: 11.5,
                    ),
                  ),
              ],
            )
          : null,
    );
  }

  List<Widget> _itemsTab() {
    final items = _items ?? const <PackageItem>[];
    return [
      const AppListSection('Kurucu kalemleri · maç başı fiyat'),
      for (final it in items)
        if (it.tournament) _itemRow(it),
      const AppListSection('Kullanıcı kalemleri · Premium'),
      for (final it in items)
        if (!it.tournament) _itemRow(it),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: Text(
          'Ad, açıklama, fiyat ve durum sürümsüz değişir. Maliyet son 90 '
          'günün maç başı ortalamasıdır. Uygulamada henüz karşılığı olmayan '
          'yeni bir kalemi Yakında olarak ekleyin; özellik gelince Açık '
          'yapılır.',
          style: TextStyle(color: kAdminMuted, fontSize: 12),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Paket Merkezi';
    if (!AppSession.of(context).value.isAdmin) {
      return const AdminPageScaffold(
        title: title,
        body: Center(
          child: Text(
            'Bu ekrana yalnızca admin erişebilir.',
            style: TextStyle(color: kAdminMuted),
          ),
        ),
      );
    }
    final ready = _items != null && _pkgs != null;
    return AdminPageScaffold(
      title: title,
      bottomBar: !ready
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: AdminSecondaryButton(
                  label: _tab == 0 ? 'Yeni Paket' : 'Yeni Kalem',
                  onPressed: _busy
                      ? null
                      : () => _tab == 0 ? _openPackage(null) : _openItem(null),
                ),
              ),
            ),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: AdminFormTabs(
                    labels: const ['Turnuva', 'Kalemler'],
                    selected: _tab,
                    onChanged: (i) => setState(() => _tab = i),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                      children: _tab == 0 ? _tournamentTab() : _itemsTab(),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
