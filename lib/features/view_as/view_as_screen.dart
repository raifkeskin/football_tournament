import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import '../../core/widgets/web_safe_image.dart';
import 'view_as_flow.dart';

/// Kullanıcı Gözünden Gör (yalnız admin): hesap seçilir, uygulama o kişinin
/// yetkisi ve verisiyle salt okunur açılır.
class ViewAsScreen extends StatefulWidget {
  const ViewAsScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'ViewAsScreen'),
      builder: (_) => const ViewAsScreen(),
    ),
  );

  @override
  State<ViewAsScreen> createState() => _ViewAsScreenState();
}

class _ViewAsScreenState extends State<ViewAsScreen> {
  static const _muted = kAppListMuted;

  List<ViewAsAccount>? _all;
  bool _failed = false;
  final _search = TextEditingController();

  /// Rol süzgeci (null = Hepsi).
  String? _role;

  /// Gözlem açılıyor (satırda bekleme).
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Supabase.instance.client.rpc('view_as_users');
      final list = [
        for (final r in (res as List? ?? const []))
          ViewAsAccount.fromRow(Map<String, dynamic>.from(r as Map)),
      ]..sort((a, b) => _fold(a.name).compareTo(_fold(b.name)));
      if (mounted) {
        setState(() {
          _all = list;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Türkçe harfe duyarsız karşılaştırma.
  static String _fold(String v) => v
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase()
      .replaceAll('ı', 'i')
      .replaceAll('ş', 's')
      .replaceAll('ç', 'c')
      .replaceAll('ğ', 'g')
      .replaceAll('ö', 'o')
      .replaceAll('ü', 'u')
      .trim();

  bool _matches(ViewAsAccount a, String q) {
    if (_role != null && !a.roles.contains(_role)) return false;
    if (q.isEmpty) return true;
    var digits = q.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 3 && digits.length == q.replaceAll(' ', '').length) {
      if (digits.startsWith('90') && digits.length > 10) {
        digits = digits.substring(2);
      }
      if (digits.startsWith('0')) digits = digits.substring(1);
      return a.phone.contains(digits);
    }
    final hay = _fold('${a.name} ${a.subtitle}');
    return _fold(q).split(RegExp(r'\s+')).every(hay.contains);
  }

  Future<void> _open(ViewAsAccount a) async {
    if (_opening != null) return;
    setState(() => _opening = a.uid);
    final messenger = ScaffoldMessenger.of(context);
    final error = await ViewAsFlow.start(a);
    if (!mounted) return;
    setState(() => _opening = null);
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Widget _avatar(ViewAsAccount a) {
    final url = a.photoUrl ?? '';
    if (url.isNotEmpty) {
      return WebSafeImage(url: url, width: 40, height: 40, isCircle: true);
    }
    const colors = [
      Color(0xFFB45309),
      Color(0xFF1D4ED8),
      Color(0xFF047857),
      Color(0xFF7C3AED),
      Color(0xFFBE123C),
      Color(0xFF0E7490),
    ];
    final parts = a.name.trim().split(RegExp(r'\s+'));
    final initials = [
      for (final p in parts.take(2))
        if (p.isNotEmpty) p.characters.first,
    ].join().trUpper;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors[a.uid.hashCode.abs() % colors.length],
        shape: BoxShape.circle,
      ),
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _row(ViewAsAccount a) {
    final busy = _opening == a.uid;
    return AppListRow(
      leading: _avatar(a),
      title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(a.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              'Gör',
              style: TextStyle(
                color: AppAccent.light,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
      onTap: () => _open(a),
    );
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      textInputAction: TextInputAction.search,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Ad, soyad ya da telefon',
        hintStyle: const TextStyle(color: _muted),
        prefixIcon: Icon(Icons.search_rounded, color: AppAccent.light),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Temizle',
                icon: const Icon(Icons.close_rounded, color: Colors.white60),
                onPressed: () => setState(_search.clear),
              ),
        filled: true,
        fillColor: const Color(0xFF131D33),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF1F2A40)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF1F2A40)),
        ),
      ),
    ),
  );

  Widget _chips(List<ViewAsAccount> all) {
    final present = {for (final a in all) ...a.roles};
    final chips = <(String?, String)>[
      (null, 'Hepsi'),
      for (final e in ViewAsAccount.roleLabels.entries)
        if (present.contains(e.key)) (e.key, e.value),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (key, label) in chips)
            ChoiceChip(
              label: Text(label),
              selected: _role == key,
              showCheckmark: false,
              onSelected: (_) => setState(() => _role = key),
              labelStyle: TextStyle(
                color: _role == key ? AppAccent.onColor : Colors.white70,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
              selectedColor: AppAccent.color.value,
              backgroundColor: const Color(0xFF131D33),
              side: BorderSide(
                color: _role == key
                    ? AppAccent.color.value
                    : const Color(0xFF334155),
              ),
              shape: const StadiumBorder(),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.all(28),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: _muted, fontSize: 14.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final Widget body;
    if (all == null) {
      body = _failed
          ? Center(child: _message('Liste yüklenemedi. Bağlantını kontrol et.'))
          : const Center(child: CircularProgressIndicator());
    } else {
      final q = _search.text.trim();
      final shown = all.where((a) => _matches(a, q)).toList();
      final recent = q.isEmpty && _role == null
          ? (all.where((a) => a.lastViewedAt != null).toList()
                  ..sort((a, b) => b.lastViewedAt!.compareTo(a.lastViewedAt!)))
                .take(5)
                .toList()
          : const <ViewAsAccount>[];
      body = ListView(
        padding: const EdgeInsets.only(bottom: kAppListBottomPad),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          _searchField(),
          _chips(all),
          if (recent.isNotEmpty) ...[
            const AppListSection('Son Bakılanlar'),
            for (final a in recent) _row(a),
          ],
          AppListSection(
            q.isEmpty && _role == null
                ? 'Tüm Hesaplar · ${shown.length}'
                : 'Sonuç · ${shown.length}',
          ),
          if (shown.isEmpty) _message('Aramaya uyan hesap yok.'),
          for (final a in shown) _row(a),
        ],
      );
    }
    return AdminPageScaffold(title: 'Kullanıcı Gözünden Gör', body: body);
  }
}
