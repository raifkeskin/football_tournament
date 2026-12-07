import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'package_models.dart';

/// Kalem ekle / düzenle (Paket Merkezi › Kalemler). Ad, açıklama, fiyat ve
/// durum sürümsüz değişir. Anahtar yalnız eklerken belirlenir.
class PackageItemEditScreen extends StatefulWidget {
  const PackageItemEditScreen({
    super.key,
    required this.item,
    required this.existingKeys,
  });

  /// null = yeni kalem.
  final PackageItem? item;
  final Set<String> existingKeys;

  static Future<bool?> open(
    BuildContext context, {
    required PackageItem? item,
    required Set<String> existingKeys,
  }) => Navigator.push<bool>(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: 'PackageItemEditScreen'),
      builder: (_) =>
          PackageItemEditScreen(item: item, existingKeys: existingKeys),
    ),
  );

  @override
  State<PackageItemEditScreen> createState() => _PackageItemEditScreenState();
}

/// Uygulamada karşılığı olan kalemler: silinmez (gizlenebilir).
const _builtIn = {
  'esame',
  'news',
  'clips',
  'moments',
  'h2h',
  'goal_videos',
  'key_moments',
  'goal_video_share',
  'posters',
  'detailed_stats',
};

class _PackageItemEditScreenState extends State<PackageItemEditScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  late final PackageItem? _it = widget.item;
  late final _name = TextEditingController(text: _it?.name ?? '');
  late final _desc = TextEditingController(text: _it?.desc ?? '');
  late final _price = TextEditingController(
    text: _it?.price == null ? '' : '${_it!.price!.round()}',
  );
  late String _audience = _it?.audience ?? 'tournament';
  // Yeni kalemin uygulamada karşılığı henüz yok: Yakında başlar.
  late String _status = _it?.status ?? 'soon';
  late String _icon = _it?.icon ?? 'star';
  bool _busy = false;
  bool _dirty = false;

  bool get _isNew => _it == null;

  String get _key {
    if (!_isNew) return _it!.key;
    var k = packageKeyFromName(_name.text);
    if (widget.existingKeys.contains(k)) {
      var n = 2;
      while (widget.existingKeys.contains('${k}_$n')) {
        n++;
      }
      k = '${k}_$n';
    }
    return k;
  }

  @override
  void dispose() {
    for (final c in [_name, _desc, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      _snack('Kalem adı yazın.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'package_item_save',
        params: {
          'p_item': {
            'key': _key,
            'audience': _audience,
            'name': _name.text.trim(),
            'desc': _desc.text.trim(),
            'icon': _icon,
            'price': _audience == 'tournament' ? _price.text.trim() : '',
            'status': _status,
          },
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Kalem Silinsin mi?',
      message: '"${_it!.name}" kalemi silinir.',
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _sb.rpc('package_item_delete', params: {'p_key': _it.key});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _snack(dbErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickStatus() async {
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'Durum',
      items: const ['active', 'soon', 'hidden'],
      labelBuilder: (s) => switch (s) {
        'soon' => 'Yakında · görünür, satın alınamaz',
        'hidden' => 'Gizli · hiçbir yerde görünmez',
        _ => 'Açık · satılır ve çalışır',
      },
      selected: _status,
    );
    if (picked == null || picked == _status) return;
    setState(() {
      _status = picked;
      _dirty = true;
    });
  }

  Future<void> _pickAudience() async {
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'Kime',
      items: const ['tournament', 'user'],
      labelBuilder: (s) => s == 'tournament'
          ? 'Turnuva kurucusu · turnuva paketlerinde'
          : 'Kullanıcı · Premium paketlerinde',
      selected: _audience,
    );
    if (picked == null || picked == _audience) return;
    setState(() {
      _audience = picked;
      _dirty = true;
    });
  }

  Future<void> _pickIcon() async {
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'Simge',
      items: kPackageItemIcons,
      labelBuilder: (k) => switch (k) {
        'scan' => 'Tarama',
        'news' => 'Haber',
        'movie' => 'Video',
        'moment' => 'Önemli an',
        'face' => 'Afiş',
        'stats' => 'İstatistik',
        'share' => 'Paylaş',
        'poster' => 'Görsel',
        'camera' => 'Fotoğraf',
        'live' => 'Canlı yayın',
        _ => 'Yıldız',
      },
      selected: _icon,
    );
    if (picked == null || picked == _icon) return;
    setState(() {
      _icon = picked;
      _dirty = true;
    });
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

  @override
  Widget build(BuildContext context) {
    final canDelete = !_isNew && !_builtIn.contains(_it!.key);
    final statusLabel = switch (_status) {
      'soon' => 'Yakında',
      'hidden' => 'Gizli',
      _ => 'Açık',
    };
    return AdminPageScaffold(
      title: _isNew ? 'Yeni Kalem' : _it!.name,
      bandTrailing: canDelete
          ? IconButton(
              tooltip: 'Kalemi Sil',
              onPressed: _busy ? null : _delete,
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: kAdminDanger,
              ),
            )
          : null,
      bottomBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: AdminPrimaryButton(
            label: 'Kaydet',
            busy: _busy,
            onPressed: _busy || !_dirty ? null : _save,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          AdminFormSection(
            title: 'Kalem',
            child: AdminFieldGroup(
              children: [
                AdminFieldRow(
                  icon: packageItemIcon(_icon),
                  label: 'Ad',
                  child: _text(_name, hint: 'Örn. Maç istatistiği'),
                ),
                AdminFieldRow(
                  icon: Icons.short_text_rounded,
                  label: 'Açıklama',
                  child: _text(
                    _desc,
                    hint: 'Örn. Şut, korner, topla oynama',
                    max: 120,
                  ),
                ),
                AdminSelectRow(
                  icon: Icons.groups_outlined,
                  label: 'Kime',
                  value: _audience == 'tournament'
                      ? 'Turnuva kurucusu'
                      : 'Kullanıcı (Premium)',
                  placeholder: '',
                  // Pakete girmiş kalemin hedefi değişmez.
                  onTap: _isNew && !_busy ? _pickAudience : null,
                ),
                if (_audience == 'tournament')
                  AdminFieldRow(
                    icon: Icons.sell_outlined,
                    label: 'Kendin Oluştur fiyatı (maç başı)',
                    child: _text(_price, hint: 'Örn. 150', number: true),
                  ),
                AdminSelectRow(
                  icon: Icons.toggle_on_outlined,
                  label: 'Durum',
                  value: statusLabel,
                  placeholder: '',
                  onTap: _busy ? null : _pickStatus,
                ),
                AdminSelectRow(
                  icon: Icons.category_outlined,
                  label: 'Simge',
                  value: '',
                  placeholder: 'Değiştir',
                  onTap: _busy ? null : _pickIcon,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
            child: Text(
              [
                'Anahtar: $_key',
                if (_isNew)
                  'Uygulamada henüz karşılığı olmayan kalem Yakında olarak '
                      'eklenir; özellik uygulamaya gelince Açık yapılır.',
                if (!_isNew && _builtIn.contains(_it!.key))
                  'Uygulamada karşılığı olduğu için silinmez; Gizli '
                      'yapılabilir.',
              ].join('\n'),
              style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
