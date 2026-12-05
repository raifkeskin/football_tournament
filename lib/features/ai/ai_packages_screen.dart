import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';

/// Ücretli yapay zekâ işlemleri (sunucudaki ai_feature_keys ile aynı sıra).
const kAiFeatures = <(String, String, IconData)>[
  ('esame', 'Esame okuma', Icons.document_scanner_outlined),
  ('news', 'Maç haberleri', Icons.newspaper_outlined),
  ('clips', 'Gol kesitleri', Icons.movie_filter_outlined),
  ('moments', 'Önemli anlar', Icons.sports_handball_rounded),
  ('h2h', 'Kafa kafaya görsel', Icons.face_retouching_natural_rounded),
];

class _Pkg {
  _Pkg({
    this.id,
    required String name,
    Set<String>? features,
    this.seasons = 0,
    num? fee,
    this.show = false,
    String? desc,
  }) : name = TextEditingController(text: name),
       fee = TextEditingController(text: fee == null ? '' : '${fee.round()}'),
       desc = TextEditingController(text: desc ?? ''),
       features = features ?? <String>{};

  final String? id;
  final TextEditingController name;

  /// Maç başı ücret (₺, talep formundaki anlık teklif).
  final TextEditingController fee;
  final TextEditingController desc;
  bool show;
  final Set<String> features;
  final int seasons;

  void dispose() {
    name.dispose();
    fee.dispose();
    desc.dispose();
  }
}

/// Paketler (yalnız admin): paket adı ve içerdiği ücretli işlemler; kaydedince
/// hemen geçerli, sürüm gerekmez. Sezona paket Yapay Zekâ Yönetimi'nden
/// verilir.
class AiPackagesScreen extends StatefulWidget {
  const AiPackagesScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'AiPackagesScreen'),
      builder: (_) => const AiPackagesScreen(),
    ),
  );

  @override
  State<AiPackagesScreen> createState() => _AiPackagesScreenState();
}

class _AiPackagesScreenState extends State<AiPackagesScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  List<_Pkg>? _items;
  bool _busy = false;
  bool _dirty = false;

  /// İlk turnuva indirimi (%), app_settings.tournament_pricing.
  final _discount = TextEditingController();
  String _discountLoaded = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final p in _items ?? const <_Pkg>[]) {
      p.dispose();
    }
    _discount.dispose();
    super.dispose();
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _load() async {
    try {
      final rows = await _sb.rpc('ai_packages_list');
      final pricing = await _sb
          .from('app_settings')
          .select('value')
          .eq('key', 'tournament_pricing')
          .maybeSingle();
      if (!mounted) return;
      final pct = (pricing?['value'] as Map?)?['first_discount_pct'];
      _discountLoaded = pct == null ? '' : '${(pct as num).round()}';
      _discount.text = _discountLoaded;
      for (final p in _items ?? const <_Pkg>[]) {
        p.dispose();
      }
      setState(() {
        _items = [
          for (final r in rows as List)
            _Pkg(
              id: r['id']?.toString(),
              name: (r['name'] ?? '').toString(),
              features: {
                for (final f in (r['features'] as List? ?? const []))
                  f.toString(),
              },
              seasons: (r['seasons'] as num?)?.toInt() ?? 0,
              fee: r['fee'] as num?,
              show: r['show'] == true,
              desc: r['desc']?.toString(),
            ),
        ];
        _dirty = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _items = const []);
        _snack(dbErrorText(e));
      }
    }
  }

  Future<void> _save() async {
    final items = _items ?? const <_Pkg>[];
    if (items.any((p) => p.name.text.trim().isEmpty)) {
      _snack('Paket adı boş olamaz.');
      return;
    }
    if (items.any(
      (p) => p.show && (int.tryParse(p.fee.text.trim()) ?? 0) <= 0,
    )) {
      _snack("Turnuva Oluştur'da gösterilen pakete maç başı ücret girin.");
      return;
    }
    final pct = int.tryParse(_discount.text.trim());
    if (_discount.text.trim() != _discountLoaded &&
        (pct == null || pct < 0 || pct > 90)) {
      _snack('İlk turnuva indirimi 0-90 arası olmalı.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'ai_packages_save',
        params: {
          'p_items': [
            for (final p in items)
              {
                'id': p.id,
                'name': p.name.text.trim(),
                'features': [
                  for (final f in kAiFeatures)
                    if (p.features.contains(f.$1)) f.$1,
                ],
                'fee': int.tryParse(p.fee.text.trim()),
                'show': p.show,
                'desc': p.desc.text.trim(),
              },
          ],
        },
      );
      if (_discount.text.trim() != _discountLoaded && pct != null) {
        await _sb.rpc('admin_set_first_discount', params: {'p_pct': pct});
      }
      await _load();
      if (mounted) _snack('Paketler kaydedildi.');
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(_Pkg p) async {
    if (p.id == null) {
      setState(() {
        _items!.remove(p);
        p.dispose();
      });
      return;
    }
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Paket Silinsin mi?',
      message: '"${p.name.text.trim()}" paketi silinir.',
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _sb.rpc('ai_package_delete', params: {'p_id': p.id});
      await _load();
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(_Pkg p) {
    return AdminFormSection(
      title: p.seasons > 0 ? '${p.seasons} sezonda kullanılıyor' : 'Paket',
      child: AdminFieldGroup(
        children: [
          AdminFieldRow(
            icon: Icons.workspace_premium_outlined,
            label: 'Paket adı',
            trailing: IconButton(
              tooltip: 'Sil',
              onPressed: _busy ? null : () => _delete(p),
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: kAdminDanger,
              ),
            ),
            child: TextField(
              controller: p.name,
              maxLength: 40,
              enabled: !_busy,
              onChanged: (_) => setState(() => _dirty = true),
              style: const TextStyle(color: Colors.white, fontSize: 15),
              decoration: const InputDecoration(
                isDense: true,
                counterText: '',
                border: InputBorder.none,
                hintText: 'Örn. Standart',
                hintStyle: TextStyle(color: kAdminMuted),
              ),
            ),
          ),
          for (final f in kAiFeatures)
            AdminFieldRow(
              icon: f.$3,
              label: f.$2,
              onTap: _busy
                  ? null
                  : () => setState(() {
                      _dirty = true;
                      if (!p.features.remove(f.$1)) p.features.add(f.$1);
                    }),
              trailing: Checkbox(
                value: p.features.contains(f.$1),
                activeColor: kAdminAccent,
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _dirty = true;
                        if (v == true) {
                          p.features.add(f.$1);
                        } else {
                          p.features.remove(f.$1);
                        }
                      }),
              ),
              child: Text(
                p.features.contains(f.$1) ? 'Pakette var' : 'Pakette yok',
                style: TextStyle(
                  color: p.features.contains(f.$1)
                      ? const Color(0xFF4ADE80)
                      : kAdminMuted,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          AdminFieldRow(
            icon: Icons.sell_outlined,
            label: 'Maç başı ücret',
            child: TextField(
              controller: p.fee,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _dirty = true),
              style: const TextStyle(color: Colors.white, fontSize: 15),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Örn. 800',
                hintStyle: TextStyle(color: kAdminMuted),
                suffixText: '₺',
                suffixStyle: TextStyle(color: kAdminMuted),
              ),
            ),
          ),
          AdminFieldRow(
            icon: Icons.storefront_outlined,
            label: "Turnuva Oluştur'da göster",
            onTap: _busy
                ? null
                : () => setState(() {
                    _dirty = true;
                    p.show = !p.show;
                  }),
            trailing: Switch(
              value: p.show,
              activeThumbColor: kAdminAccent,
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _dirty = true;
                      p.show = v;
                    }),
            ),
            child: Text(
              p.show ? 'Talep formunda fiyatıyla görünür' : 'Görünmez',
              style: const TextStyle(color: kAdminMuted, fontSize: 13),
            ),
          ),
          AdminFieldRow(
            icon: Icons.short_text_rounded,
            label: 'Kısa açıklama',
            child: TextField(
              controller: p.desc,
              enabled: !_busy,
              maxLength: 80,
              onChanged: (_) => setState(() => _dirty = true),
              style: const TextStyle(color: Colors.white, fontSize: 15),
              decoration: const InputDecoration(
                isDense: true,
                counterText: '',
                border: InputBorder.none,
                hintText: 'Örn. Gol videoları dahil',
                hintStyle: TextStyle(color: kAdminMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Paketler';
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
    final items = _items;
    return AdminPageScaffold(
      title: title,
      bottomBar: items == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: AdminSecondaryButton(
                        label: 'Yeni Paket',
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _dirty = true;
                                items.add(_Pkg(name: ''));
                              }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AdminPrimaryButton(
                        label: 'Kaydet',
                        busy: _busy,
                        onPressed: _busy || !_dirty ? null : _save,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    'Paket adı ve içeriği buradan; kaydedince hemen geçerli, '
                    'sürüm gerekmez. Sezona paket Yapay Zekâ Yönetimi\'nden '
                    'verilir. Paketi olmayan sezonda önemli anlar hariç bütün işlemler açıktır.',
                    style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                ),
                AdminFormSection(
                  title: 'Turnuva Oluştur fiyatları',
                  child: AdminFieldGroup(
                    children: [
                      AdminFieldRow(
                        icon: Icons.percent_rounded,
                        label: 'İlk turnuva indirimi',
                        child: TextField(
                          controller: _discount,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setState(() => _dirty = true),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Örn. 25',
                            hintStyle: TextStyle(color: kAdminMuted),
                            suffixText: '%',
                            suffixStyle: TextStyle(color: kAdminMuted),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Henüz paket yok.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kAdminMuted),
                    ),
                  ),
                for (final p in items) _card(p),
              ],
            ),
    );
  }
}
