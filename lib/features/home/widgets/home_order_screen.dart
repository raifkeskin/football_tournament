import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/home_order.dart';
import '../../../core/services/view_as.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import 'my_week_card.dart';

/// Ana sayfa kart sırası düzenleme ekranı.
/// * Kişi: kendi sırası (hesabında saklanır).
/// * [asDefault] (yalnız admin): düzenleme yapmamış herkesin varsayılan sırası.
class HomeOrderScreen extends StatefulWidget {
  const HomeOrderScreen({super.key, this.asDefault = false});

  final bool asDefault;

  static Future<void> open(BuildContext context, {bool asDefault = false}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'HomeOrderScreen'),
          builder: (_) => HomeOrderScreen(asDefault: asDefault),
        ),
      );

  @override
  State<HomeOrderScreen> createState() => _HomeOrderScreenState();
}

/// Kişinin rolü gereği hiç göremeyeceği kartlar düzenleme listesinde
/// çıkmaz (ana sayfadaki koşullarla aynı). İçeriğe bağlı kartlar
/// (ertelenen, cezalılar…) ileride çıkabileceği için listede kalır.
const _roleCards = {'sana_ozel', 'siradaki'};

bool homeCardVisibleFor(String key, AppSessionState s) {
  final followCard = s.isAdmin || AppSettings.followCardEnabled.value;
  switch (key) {
    case 'sana_ozel':
      return s.playerId != null && MyWeekCard.enabledFor(s);
    case 'siradaki':
      // Takip kartı açıkken yalnız futbolcu olmayan takım sorumlusuna.
      return !followCard || (s.playerId == null && s.managedTeams.isNotEmpty);
    case 'takip':
      return followCard && s.user != null;
  }
  return true;
}

class _HomeOrderScreenState extends State<HomeOrderScreen> {
  /// Tam sıra (görünmeyen kartlar dahil); kayıtta bu yazılır.
  late List<String> _full;

  /// Ekranda düzenlenen kartlar (kişinin görebildikleri).
  late List<String> _order;
  late final Set<String> _hidden;
  bool _saving = false;

  List<String> get _resetFull =>
      widget.asDefault ? List.of(HomeOrder.appDefault) : HomeOrder.defaults;
  List<String> get _reset => [
    for (final k in _resetFull)
      if (!_hidden.contains(k)) k,
  ];

  /// Görünen kartların yeni sırası, gizli kartlar yerinde kalarak.
  List<String> _merged() {
    final it = _order.iterator;
    return [
      for (final k in _full)
        if (_hidden.contains(k)) k else if (it.moveNext()) it.current,
    ];
  }

  bool _inited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inited) return;
    _inited = true;
    _full = widget.asDefault ? HomeOrder.defaults : HomeOrder.effective;
    // Admin varsayılan sırası herkes için: bütün kartlar listelenir.
    final session = AppSession.of(context).value;
    _hidden = widget.asDefault
        ? const <String>{}
        : {
            for (final k in _full)
              if (!homeCardVisibleFor(k, session)) k,
          };
    _order = [
      for (final k in _full)
        if (!_hidden.contains(k)) k,
    ];
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    if (ViewAs.isOn) {
      messenger.showSnackBar(const SnackBar(content: Text(ViewAs.blockedText)));
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.asDefault) {
        await HomeOrder.saveDefault(_merged());
      } else {
        await HomeOrder.saveMine(_merged());
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            widget.asDefault
                ? 'Varsayılan sıra kaydedildi.'
                : 'Ana sayfa sıran kaydedildi.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Kaydedilemedi. Tekrar deneyin.')),
      );
    }
  }

  Widget _row(int i) {
    final k = _order[i];
    // Kişinin listesinde rol notu gereksiz (görmediği kart zaten yok).
    final note = !widget.asDefault && _roleCards.contains(k)
        ? null
        : HomeOrder.notes[k];
    return ReorderableDelayedDragStartListener(
      key: ValueKey(k),
      index: i,
      child: Material(
        color: kAdminBg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: kAdminAccent,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          HomeOrder.labels[k] ?? k,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (note != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              note,
                              style: const TextStyle(
                                color: kAdminMuted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        color: Colors.white54,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: Colors.white.withValues(alpha: 0.06),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final changedFromReset = !_listEq(_order, _reset);
    return AdminPageScaffold(
      title: widget.asDefault
          ? 'Ana Sayfa Varsayılan Sırası'
          : 'Ana Sayfa Düzeni',
      bottomBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 52,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: changedFromReset && !_saving
                      ? () => setState(() {
                          _full = _resetFull;
                          _order = _reset;
                        })
                      : null,
                  child: const Text(
                    'Varsayılana Dön',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AdminPrimaryButton(
                label: 'Kaydet',
                busy: _saving,
                onPressed: _save,
              ),
            ),
          ],
        ),
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text(
            widget.asDefault
                ? 'Kendi sırasını kurmamış herkes ana sayfayı bu sırayla '
                      'görür. Sırasını değiştirmiş kişiler etkilenmez. Kartı '
                      'sağdaki tutamaçtan ya da basılı tutarak sürükleyin.'
                : 'Kartı sağdaki tutamaçtan ya da basılı tutarak sürükle. '
                      'Bazı kartlar yalnız içeriği olunca görünür. Sıran '
                      'hesabında saklanır, telefon değişse de kalır.',
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
        itemCount: _order.length,
        onReorderItem: (from, to) =>
            setState(() => _order.insert(to, _order.removeAt(from))),
        itemBuilder: (_, i) => _row(i),
      ),
    );
  }

  static bool _listEq(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Ana sayfada bir kez görünen ipucu: kartların sırası değiştirilebilir.
/// "Düzenle" ya da ✕ ile kalkar (bu cihazda).
class HomeOrderTip extends StatelessWidget {
  const HomeOrderTip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: HomeOrder.tipDismissed,
      builder: (context, done, _) {
        if (done || HomeOrder.hasOwn) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
          child: Material(
            color: kAdminAccent.withValues(alpha: 0.12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: kAdminAccent.withValues(alpha: 0.35)),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => HomeOrderScreen.open(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 2, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.swap_vert_rounded,
                      color: kAdminAccent,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Ana sayfanı kendine göre düzenle: kartların '
                        'sırasını sen belirle.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ),
                    Text(
                      'Düzenle',
                      style: TextStyle(
                        color: kAdminAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Kapat',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white54,
                        size: 18,
                      ),
                      onPressed: HomeOrder.dismissTip,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Ana sayfanın en altında ince "Ana Sayfayı Düzenle" düğmesi.
class HomeOrderEditLink extends StatelessWidget {
  const HomeOrderEditLink({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Center(
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: Colors.white60),
          onPressed: () => HomeOrderScreen.open(context),
          icon: const Icon(Icons.swap_vert_rounded, size: 18),
          label: const Text(
            'Ana Sayfayı Düzenle',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
