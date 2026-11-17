import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../sponsors/sponsor.dart';
import 'standings_poster_designs.dart';

const _kPrefDesign = 'standings_poster_design';

/// Puan durumu afiş penceresindeki seçim: tasarım ve gösterilecek
/// sponsorlar ([all] ise hepsi, değilse [selected] id'leri).
class StandingsPick {
  const StandingsPick({
    required this.design,
    this.all = true,
    this.selected = const {},
  });

  final StandingsDesign design;
  final bool all;
  final Set<String> selected;

  StandingsPick copyWith({
    StandingsDesign? design,
    bool? all,
    Set<String>? selected,
  }) => StandingsPick(
    design: design ?? this.design,
    all: all ?? this.all,
    selected: selected ?? this.selected,
  );

  List<Sponsor> visible(List<Sponsor> sponsors) => all
      ? sponsors
      : [
          for (final s in sponsors)
            if (selected.contains(s.id)) s,
        ];

  /// Bu cihazda son seçilen tasarım (yoksa Çapraz).
  static Future<StandingsDesign> savedDesign() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_kPrefDesign);
      return v == null ? StandingsDesign.cross : StandingsDesign.parse(v);
    } catch (_) {
      return StandingsDesign.cross;
    }
  }

  static void saveDesign(StandingsDesign d) {
    SharedPreferences.getInstance()
        .then((p) => p.setString(_kPrefDesign, d.name))
        .catchError((_) => true);
  }
}

/// Afiş penceresinin üstündeki seçimler: Klasik / Çapraz / Hap; yeni
/// tasarımlarda sponsorlar Hepsi / Seçimli ve seçimliyse işaretlenen
/// sponsorların listesi.
class StandingsPosterControls extends StatelessWidget {
  const StandingsPosterControls({
    super.key,
    required this.pick,
    required this.sponsors,
  });

  final ValueNotifier<StandingsPick> pick;
  final List<Sponsor> sponsors;

  Widget _segment(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: selected
            ? kAdminAccent.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.04),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected
                ? kAdminAccent
                : Colors.white.withValues(alpha: 0.12),
          ),
        ),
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
    );
  }

  Widget _check(Sponsor s, bool on, VoidCallback onTap) {
    return Material(
      color: on
          ? kAdminAccent.withValues(alpha: 0.12)
          : Colors.white.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 18,
                color: on ? kAdminAccent : Colors.white54,
              ),
              const SizedBox(width: 6),
              Text(
                s.name,
                style: TextStyle(
                  color: on ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                s.isMain ? 'Ana' : 'Alt',
                style: const TextStyle(color: kAdminMuted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StandingsPick>(
      valueListenable: pick,
      builder: (context, v, _) {
        void setDesign(StandingsDesign d) {
          pick.value = v.copyWith(design: d);
          StandingsPick.saveDesign(d);
        }

        final showSponsors =
            sponsors.isNotEmpty && v.design != StandingsDesign.classic;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final d in StandingsDesign.values) ...[
                  if (d.index > 0) const SizedBox(width: 8),
                  _segment(d.label, v.design == d, () => setDesign(d)),
                ],
              ],
            ),
            if (showSponsors) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  _segment(
                    'Tüm sponsorlar',
                    v.all,
                    () => pick.value = v.copyWith(all: true),
                  ),
                  const SizedBox(width: 8),
                  _segment(
                    'Seçimli',
                    !v.all,
                    () => pick.value = v.copyWith(
                      all: false,
                      // İlk geçişte hepsi işaretli gelir; kullanıcı kaldırır.
                      selected: v.selected.isEmpty
                          ? {for (final s in sponsors) s.id}
                          : v.selected,
                    ),
                  ),
                ],
              ),
              if (!v.all) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in sponsors)
                      _check(s, v.selected.contains(s.id), () {
                        final next = {...v.selected};
                        next.contains(s.id)
                            ? next.remove(s.id)
                            : next.add(s.id);
                        pick.value = v.copyWith(selected: next);
                      }),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }
}
