import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'package_models.dart';

/// Turnuva paketi ekle / düzenle (Paket Merkezi). Kaydedince yeni satışlarda
/// hemen geçerli; paketi almış turnuvalar "Mevcut Turnuvalara Uygula"
/// denmedikçe aldıkları içerikte kalır.
class PackageEditScreen extends StatefulWidget {
  const PackageEditScreen({
    super.key,
    required this.all,
    required this.editing,
    required this.items,
  });

  /// Bütün paketler (kaydetme sırası korunur).
  final List<PackageDef> all;

  /// null = yeni paket.
  final PackageDef? editing;
  final List<PackageItem> items;

  static Future<bool?> open(
    BuildContext context, {
    required List<PackageDef> all,
    required PackageDef? editing,
    required List<PackageItem> items,
  }) => Navigator.push<bool>(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'PackageEditScreen'),
      builder: (_) =>
          PackageEditScreen(all: all, editing: editing, items: items),
    ),
  );

  @override
  State<PackageEditScreen> createState() => _PackageEditScreenState();
}

/// Mağaza payı (küçük işletme programı).
const _storePct = 15;

class _PackageEditScreenState extends State<PackageEditScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  late final PackageDef _p = widget.editing ?? PackageDef.empty('tournament');
  late final _name = TextEditingController(text: _p.name);
  late final _desc = TextEditingController(text: _p.desc);
  late final _fee = TextEditingController(
    text: _p.fee == null ? '' : '${_p.fee!.round()}',
  );
  late bool _badge = (_p.badge ?? '').isNotEmpty;
  late bool _show = _p.show;
  late final Set<String> _features = {..._p.features};
  bool _busy = false;
  bool _dirty = false;

  List<PackageItem> get _catalog => [
    for (final i in widget.items)
      if (i.audience == _p.audience && !i.hidden) i,
  ];

  @override
  void dispose() {
    for (final c in [_name, _desc, _fee]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  void _touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
  });

  Map<String, dynamic> get _item => {
    'id': _p.id,
    'name': _name.text.trim(),
    'audience': _p.audience,
    'features': [
      for (final i in _catalog)
        if (_features.contains(i.key)) i.key,
    ],
    'fee': _fee.text.trim(),
    'show': _show,
    'desc': _desc.text.trim(),
    'badge': _badge ? 'Önerilen' : '',
  };

  Future<bool> _save() async {
    if (_name.text.trim().isEmpty) {
      _snack('Paket adı yazın.');
      return false;
    }
    if (_show && (double.tryParse(_fee.text.trim()) ?? 0) <= 0) {
      _snack("Turnuva Oluştur'da görünmesi için maç başı ücret girin.");
      return false;
    }
    setState(() => _busy = true);
    try {
      final items = [
        for (final p in widget.all)
          if (p.id != null && p.id == _p.id) _item else p.keepItem,
        if (_p.id == null) _item,
      ];
      // Önerilen rozeti tek pakette: bunu işaretleyince diğerlerinden kalkar.
      if (_badge) {
        for (final it in items) {
          if (it['id'] != _p.id && it['audience'] == _p.audience) {
            final other = widget.all.where((p) => p.id == it['id']).firstOrNull;
            if ((other?.badge ?? '').isNotEmpty) it['badge'] = '';
          }
        }
      }
      await _sb.rpc('ai_packages_save', params: {'p_items': items});
      _dirty = false;
      return true;
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveAndClose() async {
    if (await _save() && mounted) Navigator.pop(context, true);
  }

  Future<void> _applyExisting() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Mevcut Turnuvalara Uygulansın mı?',
      message:
          'Bu paketi kullanan ${_p.seasons} turnuvanın içeriği paketin '
          'şimdiki hâline güncellenir. Eklenen kalemler açılır, çıkarılanlar '
          'kapanır. Ücret değişmez.',
      confirmLabel: 'UYGULA',
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    if (_dirty && !await _save()) return;
    setState(() => _busy = true);
    try {
      final n = await _sb.rpc(
        'ai_package_apply_existing',
        params: {'p_id': _p.id},
      );
      if (!mounted) return;
      _snack('$n turnuva güncellendi.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Paket Silinsin mi?',
      message: '"${_p.name}" paketi silinir.',
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _sb.rpc('ai_package_delete', params: {'p_id': _p.id});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _text(
    TextEditingController c, {
    required String hint,
    int max = 40,
    bool number = false,
  }) => TextField(
    controller: c,
    enabled: !_busy,
    maxLength: max,
    keyboardType: number ? TextInputType.number : null,
    inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
    onChanged: (_) => setState(() => _dirty = true),
    style: const TextStyle(color: Colors.white, fontSize: 15),
    decoration: InputDecoration(
      isDense: true,
      counterText: '',
      border: InputBorder.none,
      hintText: hint,
      hintStyle: const TextStyle(color: kAdminMuted),
      suffixText: number ? '₺' : null,
      suffixStyle: const TextStyle(color: kAdminMuted),
    ),
  );

  Widget _switch(bool v, ValueChanged<bool> f) => Switch(
    value: v,
    activeThumbColor: kAdminAccent,
    onChanged: _busy ? null : (x) => _touch(() => f(x)),
  );

  Widget _summary() {
    var cost = 0.0;
    for (final i in _catalog) {
      if (_features.contains(i.key)) cost += i.costTl ?? 0;
    }
    final fee = double.tryParse(_fee.text.trim()) ?? 0;
    final store = (fee * _storePct / 100).roundToDouble();
    final net = fee - store - cost;
    Widget kv(
      String k,
      String v, {
      Color c = Colors.white,
      bool bold = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(
                color: bold ? Colors.white : kAdminMuted,
                fontSize: 13.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            v,
            style: TextStyle(
              color: c,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          kv('Fiyat (maç başı)', fee > 0 ? fmtPkgTl(fee) : '—'),
          kv(
            'Mağaza payı (%$_storePct)',
            fee > 0 ? '−${fmtPkgTl(store)}' : '—',
          ),
          kv(
            'Bizim maliyet (maç başı)',
            '≈ −${fmtPkgTl(cost.roundToDouble())}',
          ),
          const Divider(color: Colors.white12, height: 14),
          kv(
            'Kalan',
            fee > 0 ? '≈ ${fmtPkgTl(net.roundToDouble())}' : '—',
            c: const Color(0xFF4ADE80),
            bold: true,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = _p.id == null;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showAdminConfirmDialog(
          context: context,
          title: 'Değişiklikler Kaydedilmedi',
          message: 'Çıkarsanız yaptığınız değişiklikler kaybolur.',
          confirmLabel: 'ÇIK',
          cancelLabel: 'VAZGEÇ',
        );
        if (leave && context.mounted) {
          _dirty = false;
          Navigator.pop(context);
        }
      },
      child: AdminPageScaffold(
        title: isNew ? 'Yeni Paket' : _p.name,
        bandTrailing: isNew
            ? null
            : IconButton(
                tooltip: 'Paketi Sil',
                onPressed: _busy ? null : _delete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: kAdminDanger,
                ),
              ),
        bottomBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: AdminPrimaryButton(
              label: 'Kaydet',
              busy: _busy,
              onPressed: _busy || !_dirty ? null : _saveAndClose,
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            AdminFormSection(
              title: 'Genel',
              child: AdminFieldGroup(
                children: [
                  AdminFieldRow(
                    icon: Icons.workspace_premium_outlined,
                    label: 'Paket adı',
                    child: _text(_name, hint: 'Örn. Premium'),
                  ),
                  AdminFieldRow(
                    icon: Icons.short_text_rounded,
                    label: 'Kısa açıklama',
                    child: _text(
                      _desc,
                      hint: 'Örn. Gol videoları dahil',
                      max: 80,
                    ),
                  ),
                  AdminFieldRow(
                    icon: Icons.sell_outlined,
                    label: 'Maç başı ücret',
                    child: _text(_fee, hint: 'Örn. 800', number: true),
                  ),
                  AdminFieldRow(
                    icon: Icons.verified_outlined,
                    label: 'Önerilen rozeti',
                    onTap: _busy ? null : () => _touch(() => _badge = !_badge),
                    trailing: _switch(_badge, (v) => _badge = v),
                    child: Text(
                      _badge
                          ? 'Bu paket öne çıkar ve önceden seçili gelir'
                          : 'Yok',
                      style: const TextStyle(color: kAdminMuted, fontSize: 13),
                    ),
                  ),
                  AdminFieldRow(
                    icon: Icons.storefront_outlined,
                    label: "Turnuva Oluştur'da göster",
                    onTap: _busy ? null : () => _touch(() => _show = !_show),
                    trailing: _switch(_show, (v) => _show = v),
                    child: Text(
                      _show ? 'Talep formunda fiyatıyla görünür' : 'Görünmez',
                      style: const TextStyle(color: kAdminMuted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            AdminFormSection(
              title: 'Kalemler',
              child: AdminFieldGroup(
                children: [
                  for (final i in _catalog)
                    AdminFieldRow(
                      icon: packageItemIcon(i.icon),
                      label: i.name,
                      onTap: _busy
                          ? null
                          : () => _touch(() {
                              if (!_features.remove(i.key)) {
                                _features.add(i.key);
                              }
                            }),
                      trailing: _switch(
                        _features.contains(i.key),
                        (v) =>
                            v ? _features.add(i.key) : _features.remove(i.key),
                      ),
                      child: Text(
                        [
                          _features.contains(i.key) ? 'Pakette' : 'Pakette yok',
                          if (i.soon) 'yakında',
                          if (i.costTl != null)
                            'maliyet ≈ ${fmtPkgTl(i.costTl!)}',
                        ].join(' · '),
                        style: TextStyle(
                          color: _features.contains(i.key)
                              ? const Color(0xFF4ADE80)
                              : kAdminMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _summary(),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                isNew || _p.seasons == 0
                    ? 'Kaydet: yeni satışlarda hemen geçerli, sürüm gerekmez.'
                    : 'Kaydet: yeni satışlarda hemen geçerli. Bu paketi '
                          'kullanan ${_p.seasons} turnuva aldığı içerikte kalır'
                          '${_p.stale > 0 ? ' (${_p.stale} turnuva şu an eski içerikte)' : ''}.',
                style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
            ),
            if (!isNew && _p.seasons > 0)
              AdminSecondaryButton(
                label: 'Mevcut Turnuvalara Uygula',
                onPressed: _busy ? null : _applyExisting,
              ),
          ],
        ),
      ),
    );
  }
}
