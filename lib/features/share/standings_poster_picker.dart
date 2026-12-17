import 'package:flutter/foundation.dart';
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
    this.designs = const [
      StandingsDesign.classic,
      StandingsDesign.cross,
      StandingsDesign.pill,
    ],
    this.templateLabel = '',
  });

  /// Turnuva tasarımının adı (ör. Arena).
  final String templateLabel;

  final ValueNotifier<StandingsPick> pick;
  final List<Sponsor> sponsors;

  /// Gösterilecek tasarımlar (tek maç afişinde Klasik / Çapraz).
  final List<StandingsDesign> designs;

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
          // Tek tasarım (turnuvanın afiş ailesi): seçici gösterilmez.
          if (designs.length > 1)
            PosterControlRow(
              label: 'Tasarım',
              child: Row(
                children: [
                  for (final d in designs) ...[
                    if (d != designs.first) const SizedBox(width: 8),
                    _segment(
                      d == StandingsDesign.template && templateLabel.isNotEmpty
                          ? templateLabel
                          : d.label,
                      v.design == d,
                      () {
                        pick.value = v.copyWith(design: d);
                        StandingsPick.saveDesign(d, prefKey);
                      },
                    ),
                  ],
                ],
              ),
            ),
          if (sponsors.isNotEmpty) ...[
            const SizedBox(height: 8),
            PosterControlRow(
              label: 'Sponsorlar',
              child: PosterSponsorField(
                selected: _PickSelection(pick),
                onChanged: (v) => pick.value = pick.value.copyWith(selected: v),
                sponsors: sponsors,
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Puan durumu seçiminin yalnız sponsor kısmı (ortak sponsor alanı için).
class _PickSelection implements ValueListenable<Set<String>> {
  _PickSelection(this.pick);

  final ValueListenable<StandingsPick> pick;

  @override
  Set<String> get value => pick.value.selected;

  @override
  void addListener(VoidCallback l) => pick.addListener(l);

  @override
  void removeListener(VoidCallback l) => pick.removeListener(l);
}

/// "Tümü · 5 sponsor" özet alanı; dokununca altında onay kutulu liste
/// açılır (en üstte Tümü). Puan durumu, fikstür ve maç afişi ortak.
class PosterSponsorField extends StatefulWidget {
  const PosterSponsorField({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.sponsors,
  });

  /// Afişte gösterilecek sponsorların id'leri.
  final ValueListenable<Set<String>> selected;
  final ValueChanged<Set<String>> onChanged;
  final List<Sponsor> sponsors;

  @override
  State<PosterSponsorField> createState() => _SponsorFieldState();
}

class _SponsorFieldState extends State<PosterSponsorField> {
  final _menu = MenuController();

  String _summary(Set<String> selected) {
    final n = widget.sponsors.where((s) => selected.contains(s.id)).length;
    final all = widget.sponsors.length;
    if (n == all) return 'Tümü · $all sponsor';
    if (n == 0) return 'Sponsor gösterilmiyor';
    return '$n / $all sponsor';
  }

  void _toggle(Sponsor s) {
    final next = {...widget.selected.value};
    next.contains(s.id) ? next.remove(s.id) : next.add(s.id);
    widget.onChanged(next);
  }

  void _toggleAll() {
    final v = widget.selected.value;
    final allOn = widget.sponsors.every((s) => v.contains(s.id));
    widget.onChanged(
      allOn ? <String>{} : {for (final s in widget.sponsors) s.id},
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

  Widget _list(double width) => ValueListenableBuilder<Set<String>>(
    valueListenable: widget.selected,
    builder: (context, v, _) {
      final allOn = widget.sponsors.every((s) => v.contains(s.id));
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
                on: v.contains(s.id),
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
      builder: (context, box) => ValueListenableBuilder<Set<String>>(
        valueListenable: widget.selected,
        builder: (context, v, _) {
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
              opacity: 1,
              child: Material(
                color: Colors.transparent,
                child: Ink(
                  decoration: _fieldDecoration(false),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => controller.isOpen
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
