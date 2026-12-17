import 'package:flutter/material.dart';

import '../../../core/widgets/admin_page.dart';

/// Gol / önemli an MP4 bandı (leagues.clip_band). null = Mevcut (B).
/// Yeni bantlar turnuvanın ana ve ikinci rengini kullanır; video üretimi
/// bilgisayarda (tools/goal_clips/clip_bands.py) bu seçimi okur.
enum ClipBand {
  mevcut(null, 'Mevcut', 'Yeşil gol bandı, üstte takım renkleri.'),
  serit(
    'serit',
    'Şerit',
    'Çapraz bant turnuvanın ana renginde, kenarlarda ikinci renk şerit, '
        'uçta turnuva logosu.',
  ),
  tabela(
    'tabela',
    'Yayın Tabelası',
    'TV alt yazısı gibi kart: başlıkta turnuva, solda dakika bloğu, '
        'sağda oyuncu, asist ve skor. Üst bölüm turnuvanın renginde.',
  ),
  devdakika(
    'devdakika',
    'Dev Dakika',
    'Afiş havası: dev dakika, yanında GOL! damgası, büyük oyuncu adı.',
  );

  const ClipBand(this.db, this.label, this.description);

  final String? db;
  final String label;
  final String description;

  String get asset => 'assets/images/clip_band_$name.jpg';

  static ClipBand parse(Object? v) {
    final s = (v ?? '').toString().trim();
    for (final b in values) {
      if (b.db == s) return b;
    }
    return mevcut;
  }
}

/// Turnuva formundaki Video Bandı seçimi: dört küçük önizleme.
class ClipBandPicker extends StatelessWidget {
  const ClipBandPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final ClipBand value;
  final ValueChanged<ClipBand> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 8.0;
        final w = ((c.maxWidth - gap) / 2).floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final b in ClipBand.values)
              SizedBox(
                width: w,
                child: Semantics(
                  selected: b == value,
                  button: true,
                  label: b.label,
                  child: GestureDetector(
                    onTap: enabled ? () => onChanged(b) : null,
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: b == value
                                  ? kAdminAccent
                                  : Colors.white24,
                              width: b == value ? 2.5 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.all(2),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: AspectRatio(
                              aspectRatio: 360 / 254,
                              child: Image.asset(b.asset, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          b.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: b == value ? Colors.white : Colors.white70,
                            fontSize: 13,
                            fontWeight: b == value
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
