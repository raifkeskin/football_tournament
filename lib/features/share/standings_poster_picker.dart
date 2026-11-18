import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../sponsors/sponsor.dart';
import 'poster_share.dart';
import 'standings_poster_designs.dart';
import '../../core/services/app_accent.dart';

const _kPrefDesign = 'standings_poster_design';

/// Puan durumu afiş penceresindeki seçim: tasarım ve afişte gösterilecek
/// sponsorların id'leri.
class StandingsPick {
  const StandingsPick({required this.design, this.selected = const {}});

  final StandingsDesign design;
  final Set<String> selected;

  StandingsPick copyWith({StandingsDesign? design, Set<String>? selected}) =>
      StandingsPick(
        design: design ?? this.design,
        selected: selected ?? this.selected,
      );

  List<Sponsor> visible(List<Sponsor> sponsors) => [
    for (final s in sponsors)
      if (selected.contains(s.id)) s,
  ];

  /// Fikstür afişinin seçimi ayrı saklanır.
  static const fixturePref = 'fixture_poster_design';

  /// Bu cihazda son seçilen tasarım (yoksa Çapraz). [key]: afiş türüne göre
  /// ayrı saklama (varsayılan puan durumu).
  static Future<StandingsDesign> savedDesign([
    String key = _kPrefDesign,
  ]) async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(key);
      return v == null ? StandingsDesign.cross : StandingsDesign.parse(v);
    } catch (_) {
      return StandingsDesign.cross;
    }
  }

  static void saveDesign(StandingsDesign d, [String key = _kPrefDesign]) {
    SharedPreferences.getInstance()
        .then((p) => p.setString(key, d.name))
        .catchError((_) => true);
  }
}

BoxDecoration _fieldDecoration(bool on) => BoxDecoration(
  color: on
      ? kAdminAccent.withValues(alpha: 0.16)
      : Colors.white.withValues(alpha: 0.04),
  borderRadius: BorderRadius.circular(12),
  border: Border.all(
    color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
  ),
);

/// Afiş penceresindeki puan durumu seçimleri: Tasarım (Klasik / Çapraz /
/// Hap) ve Sponsorlar (dokununca onay kutulu liste açılır).
class StandingsPosterControls extends StatelessWidget {
  const StandingsPosterControls({
    super.key,
    required this.pick,
    required this.sponsors,
    this.prefKey = _kPrefDesign,
  });

  final ValueNotifier<StandingsPick> pick;
  final List<Sponsor> sponsors;

  /// Seçilen tasarımın saklandığı anahtar ([StandingsPick.fixturePref]).
  final String prefKey;

  Widget _segment(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: _fieldDecoration(selected),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StandingsPick>(
      valueListenable: pick,
      builder: (context, v, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PosterControlRow(
            label: 'Tasarım',
            child: Row(
              children: [
                for (final d in StandingsDesign.values) ...[
                  if (d.index > 0) const SizedBox(width: 8),
                  _segment(d.label, v.design == d, () {
                    pick.value = v.copyWith(design: d);
                    StandingsPick.saveDesign(d, prefKey);
                  }),
                ],
              ],
            ),
          ),
          if (sponsors.isNotEmpty) ...[
            const SizedBox(height: 8),
            PosterControlRow(
              label: 'Sponsorlar',
              child: _SponsorField(pick: pick, sponsors: sponsors),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// "Tümü · 5 sponsor" özet alanı; dokununca altında onay kutulu liste
/// açılır (en üstte Tümü). Klasik tasarımda sponsor olmadığı için kapalı.
class _SponsorField extends StatefulWidget {
  const _SponsorField({required this.pick, required this.sponsors});

  final ValueNotifier<StandingsPick> pick;
  final List<Sponsor> sponsors;

  @override
  State<_SponsorField> createState() => _SponsorFieldState();
}

class _SponsorFieldState extends State<_SponsorField> {
  final _menu = MenuController();

  String _summary(StandingsPick v) {
    if (v.design == StandingsDesign.classic) {
      return 'Klasik tasarımda sponsor yok';
    }
    final n = widget.sponsors.where((s) => v.selected.contains(s.id)).length;
    final all = widget.sponsors.length;
    if (n == all) return 'Tümü · $all sponsor';
    if (n == 0) return 'Sponsor gösterilmiyor';
    return '$n / $all sponsor';
  }

  void _toggle(Sponsor s) {
    final v = widget.pick.value;
    final next = {...v.selected};
    next.contains(s.id) ? next.remove(s.id) : next.add(s.id);
    widget.pick.value = v.copyWith(selected: next);
  }

  void _toggleAll() {
    final v = widget.pick.value;
    final allOn = widget.sponsors.every((s) => v.selected.contains(s.id));
    widget.pick.value = v.copyWith(
      selected: allOn ? <String>{} : {for (final s in widget.sponsors) s.id},
    );
  }

  Widget _box(bool on) => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(
      color: on ? kAdminAccent : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(
        color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.45),
        width: 2,
      ),
    ),
    child: on
        ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
        : null,
  );

  Widget _row({
    required bool on,
    required VoidCallback onTap,
    Widget? logo,
    required String title,
    required String tag,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        height: 42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              _box(on),
              const SizedBox(width: 10),
              if (logo != null) ...[logo, const SizedBox(width: 10)],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tag,
                style: const TextStyle(
                  color: kAdminMuted,
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _logo(Sponsor s) => Container(
    width: 36,
    height: 26,
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
    ),
    child: s.logoUrl.trim().isEmpty
        ? null
        : Image.network(
            s.logoUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox(),
          ),
  );

  Widget _list(double width) => ValueListenableBuilder<StandingsPick>(
    valueListenable: widget.pick,
    builder: (context, v, _) {
      final allOn = widget.sponsors.every((s) => v.selected.contains(s.id));
      return SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              on: allOn,
              onTap: _toggleAll,
              title: 'Tümü',
              tag: '${widget.sponsors.length} sponsor',
            ),
            Container(
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              color: Colors.white.withValues(alpha: 0.1),
            ),
            for (final s in widget.sponsors)
              _row(
                on: v.selected.contains(s.id),
                onTap: () => _toggle(s),
                logo: _logo(s),
                title: s.name,
                tag: s.isMain ? 'ANA' : 'ALT',
              ),
            const SizedBox(height: 6),
            SizedBox(
              height: 38,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  foregroundColor: kAdminOnAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                onPressed: _menu.close,
                child: const Text('TAMAM'),
              ),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => ValueListenableBuilder<StandingsPick>(
        valueListenable: widget.pick,
        builder: (context, v, _) {
          final disabled = v.design == StandingsDesign.classic;
          return MenuAnchor(
            controller: _menu,
            alignmentOffset: const Offset(0, 6),
            style: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(AppAccent.dialogFlat),
              elevation: const WidgetStatePropertyAll(10),
              padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                ),
              ),
            ),
            menuChildren: [_list(box.maxWidth - 12)],
            builder: (context, controller, _) => Opacity(
              opacity: disabled ? 0.45 : 1,
              child: Material(
                color: Colors.transparent,
                child: Ink(
                  decoration: _fieldDecoration(false),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: disabled
                        ? null
                        : () => controller.isOpen
                              ? controller.close()
                              : controller.open(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _summary(v),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Icon(
                            controller.isOpen
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: kAdminMuted,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
