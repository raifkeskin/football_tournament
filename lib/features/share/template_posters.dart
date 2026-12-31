part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Şablon afişler (turnuva tasarımı)
//
// Tasarım sunucudan gelir (`poster_templates.spec`): renkler, yazı tipi,
// zemin (ışınlar / çerçeve / görsel) ve her afiş türü + boyut için
// "alanlar". Uygulama yazıları yalnız kendi alanına yazar: sığmayan ad
// alt satıra iner ya da küçülür, alanından taşmaz. Yeni tasarım (yeni zemin
// görseli + alan yerleşimi) sürüm gerektirmeden eklenir.
// ---------------------------------------------------------------------------

/// Bir şablon alanı: [type] neyin çizileceği, [rect] tuvale göre oran
/// (sol, üst, genişlik, yükseklik; 0–1).
@immutable
class PosterZone {
  const PosterZone(
    this.type,
    this.rect, {
    this.side,
    this.align,
    this.text = '',
    this.url = '',
    this.radius = 0,
    this.style = '',
  });

  final String type;
  final Rect rect;

  /// `team` alanında `home` / `away`.
  final String? side;

  /// `left` / `center` / `right` (varsayılan ortalı).
  final String? align;

  /// `text` alanının sabit yazısı (ör. slogan).
  final String text;

  /// `image` alanının görseli (süs, kupa, dekupe…).
  final String url;

  /// `photo` / `image` alanının köşesi (oran değil, piksel; 999 = daire).
  final double radius;

  /// Alanın görünümü (ör. `king`: `card` kartlı liste, `title`: `gold`
  /// altın yazı). Eski sürümler okumaz, varsayılanı çizer.
  final String style;

  static PosterZone? parse(Object? raw) {
    if (raw is! Map) return null;
    final r = raw['rect'];
    if (r is! List || r.length != 4) return null;
    final n = [for (final v in r) (v is num) ? v.toDouble() : 0.0];
    return PosterZone(
      '${raw['type'] ?? ''}',
      Rect.fromLTWH(n[0], n[1], n[2], n[3]),
      side: raw['side']?.toString(),
      align: raw['align']?.toString(),
      text: (raw['text'] ?? '').toString(),
      url: (raw['url'] ?? '').toString().trim(),
      radius: (raw['radius'] is num) ? (raw['radius'] as num).toDouble() : 0,
      style: (raw['style'] ?? '').toString().trim(),
    );
  }
}

/// Sunucudaki afiş tasarımı.
@immutable
class PosterTemplate {
  const PosterTemplate({
    required this.key,
    required this.name,
    required this.font,
    required this.bg,
    required this.accent,
    required this.ink,
    required this.layouts,
    this.rays = false,
    this.frame = false,
    this.image = '',
    this.imageStory = '',
    this.imagePost = '',
    this.second = const Color(0xFF2D8CFF),
    this.useTheme = true,
    this.photo = false,
    this.photoDim = 0.55,
    this.look = '',
  });

  final String key;
  final String name;

  /// Google Fonts aile adı (ör. "Oswald").
  final String font;
  final Color bg;
  final Color accent;
  final Color ink;
  final bool rays;
  final bool frame;

  /// Zemin görseli (boş: düz renk + ışınlar).
  final String image;

  /// Boyuta özel zemin (boşsa [image]); eski sürümler yalnız [image] okur.
  final String imageStory;
  final String imagePost;

  /// İkinci vurgu (kartlı krallıkta sayılar, kenar ışığı).
  final Color second;

  String imageFor(PosterFormat f) {
    final x = f == PosterFormat.post ? imagePost : imageStory;
    return x.isNotEmpty ? x : image;
  }

  /// true: turnuva renkleri seçiliyse zemin ve vurgu onlardan.
  final bool useTheme;

  /// Zeminde turnuvanın afiş fotoğrafı (Afiş Yönetimi; yoksa stadyum).
  final bool photo;

  /// Fotoğrafın üstündeki zemin rengi örtüsü (0: yok, 1: fotoğraf görünmez).
  final double photoDim;

  /// Biçimli tasarım ([kStyledTemplateStyles]: dalga, forma, bolme); boşsa
  /// alanlarla çizilir.
  final String look;

  bool get styled => kStyledTemplateStyles.contains(look);

  /// Afiş türü ([kTemplateLayouts]) → `post` / `story` → alanlar.
  final Map<String, Map<String, List<PosterZone>>> layouts;

  List<PosterZone> zones(String kind, PosterFormat f) {
    final k = layouts[kind] ?? const {};
    return k[f == PosterFormat.post ? 'post' : 'story'] ??
        k['post'] ??
        k['story'] ??
        const [];
  }

  /// En az bir afiş türü olan tasarım geçerli. Eski sürümler üç türün
  /// (match / result / list) hepsini ister; yalnız yeni türleri olan
  /// tasarımı görmezler.
  bool get isValid => key.isNotEmpty && kTemplateLayouts.any((k) => has(k));

  /// [kind] yerleşimi var mı.
  bool has(String kind) =>
      (layouts[kind] ?? const {}).values.any((z) => z.isNotEmpty);

  static Color? _hex(Object? v) {
    final s = (v ?? '').toString().trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return null;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
  }

  static PosterTemplate? parse(String key, String name, Object? spec) {
    if (spec is! Map) return null;
    final colors = spec['colors'] is Map ? spec['colors'] as Map : const {};
    final bgSpec = spec['background'] is Map
        ? spec['background'] as Map
        : const {};
    final layouts = <String, Map<String, List<PosterZone>>>{};
    // Biçimli tasarımlar `layouts_v3`'te (bütün türler; 2. aşamadaki test
    // sürümleri `layouts_v2`'deki 4 türü okur): eski sürümler okumaz, görmez.
    // Çapraz / Hap ailelerinin eksik türleri `layouts_v4`'te (APK 465 ve
    // öncesi bu görünümleri bilmez, okumaz).
    // Play-Off afişi (`playoff`) `layouts_v5`'te: önceki sürümler okumaz.
    final raw =
        spec['layouts_v5'] ??
        spec['layouts_v4'] ??
        spec['layouts_v3'] ??
        spec['layouts_v2'] ??
        spec['layouts'];
    if (raw is Map) {
      for (final k in raw.entries) {
        if (k.value is! Map) continue;
        final byFormat = <String, List<PosterZone>>{};
        for (final f in (k.value as Map).entries) {
          if (f.value is! List) continue;
          byFormat['${f.key}'] = [
            for (final z in f.value as List) ?PosterZone.parse(z),
          ];
        }
        layouts['${k.key}'] = byFormat;
      }
    }
    final t = PosterTemplate(
      key: key,
      name: name.trim().isEmpty ? key : name.trim(),
      font: (spec['font'] ?? 'Oswald').toString(),
      bg: _hex(colors['bg']) ?? const Color(0xFF0A1A33),
      accent: _hex(colors['accent']) ?? const Color(0xFFE0B341),
      ink: _hex(colors['ink']) ?? Colors.white,
      rays: bgSpec['rays'] == true,
      frame: bgSpec['frame'] == true,
      image: (bgSpec['image'] ?? '').toString().trim(),
      imageStory: (bgSpec['image_story'] ?? '').toString().trim(),
      imagePost: (bgSpec['image_post'] ?? '').toString().trim(),
      second: _hex(colors['second']) ?? const Color(0xFF2D8CFF),
      useTheme: spec['use_theme'] != false,
      photo: bgSpec['photo'] == true,
      photoDim: (bgSpec['photo_dim'] is num)
          ? (bgSpec['photo_dim'] as num).toDouble().clamp(0.0, 1.0)
          : 0.55,
      layouts: layouts,
      look: (spec['style'] ?? '').toString().trim(),
    );
    return t.isValid ? t : null;
  }

  /// Yazı tipini indirmeye başlatır (afiş penceresi bekler).
  void warm() {
    for (final w in const [FontWeight.w400, FontWeight.w500, FontWeight.w700]) {
      try {
        GoogleFonts.getFont(font, fontWeight: w);
      } catch (_) {
        // Bilinmeyen aile: Oswald'a düşer.
      }
    }
  }

  TextStyle style(double size, Color color, {FontWeight w = FontWeight.w700}) {
    try {
      return GoogleFonts.getFont(
        font,
        fontSize: size,
        color: color,
        fontWeight: w,
        height: 1.08,
      );
    } catch (_) {
      return GoogleFonts.oswald(
        fontSize: size,
        color: color,
        fontWeight: w,
        height: 1.08,
      );
    }
  }
}

/// Şablonun bilinen afiş türleri.
const kTemplateLayouts = [
  'match',
  'result',
  'list',
  'standings',
  'king',
  'team_result',
  'lineup',
  'motm',
  'player_season',
  'suspended',
  'poll',
  'playoff',
];

/// Yerleşik Arena tasarımı (sunucuya ulaşılamazsa da çalışsın diye; aynı
/// tanım `poster_templates` tablosunda da var).
const Map<String, Object> kArenaTemplateSpec = {
  'font': 'Oswald',
  'colors': {'bg': '#0A1A33', 'accent': '#E0B341', 'ink': '#FFFFFF'},
  'background': {'rays': true, 'frame': true},
  'use_theme': true,
  'layouts': {
    'match': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.045, 0.86, 0.19],
        },
        {
          'type': 'team',
          'side': 'home',
          'rect': [0.09, 0.25, 0.82, 0.215],
        },
        {
          'type': 'vs',
          'rect': [0.43, 0.475, 0.14, 0.09],
        },
        {
          'type': 'team',
          'side': 'away',
          'rect': [0.09, 0.575, 0.82, 0.215],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.8, 0.86, 0.065],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.06, 0.86, 0.16],
        },
        {
          'type': 'team',
          'side': 'home',
          'rect': [0.09, 0.25, 0.82, 0.2],
        },
        {
          'type': 'vs',
          'rect': [0.43, 0.465, 0.14, 0.065],
        },
        {
          'type': 'team',
          'side': 'away',
          'rect': [0.09, 0.545, 0.82, 0.2],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.79, 0.86, 0.05],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'result': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.045, 0.86, 0.19],
        },
        {
          'type': 'team',
          'side': 'home',
          'rect': [0.05, 0.26, 0.3, 0.3],
        },
        {
          'type': 'score',
          'rect': [0.37, 0.32, 0.26, 0.13],
        },
        {
          'type': 'team',
          'side': 'away',
          'rect': [0.65, 0.26, 0.3, 0.3],
        },
        {
          'type': 'scorers',
          'rect': [0.09, 0.585, 0.82, 0.19],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.8, 0.86, 0.065],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.06, 0.86, 0.16],
        },
        {
          'type': 'team',
          'side': 'home',
          'rect': [0.05, 0.27, 0.3, 0.3],
        },
        {
          'type': 'score',
          'rect': [0.37, 0.335, 0.26, 0.1],
        },
        {
          'type': 'team',
          'side': 'away',
          'rect': [0.65, 0.27, 0.3, 0.3],
        },
        {
          'type': 'scorers',
          'rect': [0.09, 0.6, 0.82, 0.17],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.8, 0.86, 0.05],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'standings': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.035, 0.86, 0.17],
        },
        {
          'type': 'table',
          'rect': [0.06, 0.215, 0.88, 0.665],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.14],
        },
        {
          'type': 'table',
          'rect': [0.06, 0.205, 0.88, 0.67],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'king': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.035, 0.86, 0.17],
        },
        {
          'type': 'king',
          'rect': [0.07, 0.22, 0.86, 0.655],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.14],
        },
        {
          'type': 'king',
          'rect': [0.07, 0.21, 0.86, 0.665],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'list': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.04, 0.86, 0.18],
        },
        {
          'type': 'list',
          'rect': [0.07, 0.235, 0.86, 0.64],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.15],
        },
        {
          'type': 'list',
          'rect': [0.07, 0.215, 0.86, 0.66],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'team_result': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.04, 0.86, 0.18],
        },
        {
          'type': 'team',
          'rect': [0.05, 0.25, 0.3, 0.28],
          'side': 'home',
        },
        {
          'type': 'score',
          'rect': [0.37, 0.3, 0.26, 0.13],
        },
        {
          'type': 'team',
          'rect': [0.65, 0.25, 0.3, 0.28],
          'side': 'away',
        },
        {
          'type': 'stats',
          'rect': [0.08, 0.57, 0.84, 0.13],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.74, 0.86, 0.065],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.06, 0.86, 0.15],
        },
        {
          'type': 'team',
          'rect': [0.05, 0.26, 0.3, 0.26],
          'side': 'home',
        },
        {
          'type': 'score',
          'rect': [0.37, 0.31, 0.26, 0.1],
        },
        {
          'type': 'team',
          'rect': [0.65, 0.26, 0.3, 0.26],
          'side': 'away',
        },
        {
          'type': 'stats',
          'rect': [0.08, 0.58, 0.84, 0.1],
        },
        {
          'type': 'info',
          'rect': [0.07, 0.72, 0.86, 0.05],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'lineup': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.03, 0.86, 0.15],
        },
        {
          'type': 'team',
          'rect': [0.05, 0.19, 0.4, 0.13],
          'side': 'home',
        },
        {
          'type': 'vs',
          'rect': [0.44, 0.215, 0.12, 0.07],
        },
        {
          'type': 'team',
          'rect': [0.55, 0.19, 0.4, 0.13],
          'side': 'away',
        },
        {
          'type': 'rows',
          'rect': [0.05, 0.34, 0.43, 0.54],
        },
        {
          'type': 'rows',
          'rect': [0.52, 0.34, 0.43, 0.54],
          'side': 'away',
          'align': 'right',
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.9, 1.0, 0.045],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.12],
        },
        {
          'type': 'team',
          'rect': [0.05, 0.18, 0.4, 0.12],
          'side': 'home',
        },
        {
          'type': 'vs',
          'rect': [0.44, 0.205, 0.12, 0.06],
        },
        {
          'type': 'team',
          'rect': [0.55, 0.18, 0.4, 0.12],
          'side': 'away',
        },
        {
          'type': 'rows',
          'rect': [0.05, 0.32, 0.43, 0.55],
        },
        {
          'type': 'rows',
          'rect': [0.52, 0.32, 0.43, 0.55],
          'side': 'away',
          'align': 'right',
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'motm': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.03, 0.86, 0.15],
        },
        {
          'type': 'player',
          'rect': [0.12, 0.19, 0.76, 0.53],
        },
        {
          'type': 'stats',
          'rect': [0.1, 0.74, 0.8, 0.11],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.12],
        },
        {
          'type': 'player',
          'rect': [0.08, 0.18, 0.84, 0.55],
        },
        {
          'type': 'stats',
          'rect': [0.1, 0.75, 0.8, 0.09],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'player_season': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.03, 0.86, 0.15],
        },
        {
          'type': 'player',
          'rect': [0.12, 0.19, 0.76, 0.53],
        },
        {
          'type': 'stats',
          'rect': [0.1, 0.74, 0.8, 0.11],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.12],
        },
        {
          'type': 'player',
          'rect': [0.08, 0.18, 0.84, 0.55],
        },
        {
          'type': 'stats',
          'rect': [0.1, 0.75, 0.8, 0.09],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'suspended': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.035, 0.86, 0.17],
        },
        {
          'type': 'rows',
          'rect': [0.07, 0.22, 0.86, 0.66],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.14],
        },
        {
          'type': 'rows',
          'rect': [0.07, 0.21, 0.86, 0.67],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'poll': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.035, 0.86, 0.17],
        },
        {
          'type': 'rows',
          'rect': [0.07, 0.22, 0.86, 0.66],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.14],
        },
        {
          'type': 'rows',
          'rect': [0.07, 0.21, 0.86, 0.67],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
    'playoff': {
      'post': [
        {
          'type': 'head',
          'rect': [0.07, 0.035, 0.86, 0.17],
        },
        {
          'type': 'bracket',
          'rect': [0.05, 0.225, 0.9, 0.65],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.05],
        },
      ],
      'story': [
        {
          'type': 'head',
          'rect': [0.07, 0.05, 0.86, 0.14],
        },
        {
          'type': 'bracket',
          'rect': [0.05, 0.25, 0.9, 0.58],
        },
        {
          'type': 'brand',
          'rect': [0.0, 0.89, 1.0, 0.035],
        },
      ],
    },
  },
};

final PosterTemplate kArenaTemplate = PosterTemplate.parse(
  'arena',
  'Arena',
  kArenaTemplateSpec,
)!;

/// Turnuvanın seçili afiş tasarımı ve tasarım kataloğu (sunucudan).
class PosterTemplates {
  PosterTemplates._();

  static final Map<String, PosterTemplate?> _byLeague = {};
  static List<PosterTemplate>? _catalog;

  static PosterTemplate? _fromRow(Map row) {
    final key = (row['key'] ?? '').toString();
    final t = PosterTemplate.parse(
      key,
      (row['name'] ?? '').toString(),
      row['spec'],
    );
    if (t != null) return t;
    return key == 'arena' ? kArenaTemplate : null;
  }

  /// Turnuvanın seçtiği tasarım; seçilmemişse ya da okunamazsa null (son
  /// bilinen değer). Her afişte taze okunur (küçük sorgu).
  static Future<PosterTemplate?> forLeague(String? leagueId) async {
    final lid = (leagueId ?? '').trim();
    if (lid.isEmpty) return null;
    try {
      final row = await Supabase.instance.client
          .from('leagues')
          .select('poster_template, poster_templates(key, name, spec)')
          .eq('id', lid)
          .maybeSingle();
      final key = (row?['poster_template'] ?? '').toString().trim();
      PosterTemplate? t;
      if (key.isNotEmpty) {
        final spec = row?['poster_templates'];
        t = spec is Map ? _fromRow(spec) : null;
        if (t == null && key == 'arena') t = kArenaTemplate;
      }
      _byLeague[lid] = t;
      t?.warm();
      return t;
    } catch (e) {
      debugPrint('Afiş tasarımı okunamadı: $e');
      return _byLeague[lid];
    }
  }

  /// [cat] kategorisinin turnuva tasarımı: kategoride seçilmiş tasarım (yoksa
  /// turnuvanın genel tasarımı). Kategori şablonu kapattıysa ya da tasarımda
  /// bu afiş türü yoksa null.
  static Future<PosterTemplate?> forCategory(
    String? leagueId,
    PosterCategory cat,
  ) async {
    final layout = cat.layout;
    if (layout == null) return null;
    final prefs = await PosterDesignPrefs.of(leagueId, cat);
    if (!prefs.allows('template')) return null;
    PosterTemplate? t;
    final key = prefs.tpl;
    if (key != null) {
      t = await byKey(key);
    }
    t ??= await forLeague(leagueId);
    if (t == null || !t.has(layout)) return null;
    t.warm();
    return t;
  }

  static final Map<String, PosterTemplate?> _byKey = {};

  /// Tek tasarım (anahtarıyla); okunamazsa son bilinen.
  static Future<PosterTemplate?> byKey(String key) async {
    try {
      final row = await Supabase.instance.client
          .from('poster_templates')
          .select('key, name, spec')
          .eq('key', key)
          .maybeSingle();
      final t = row == null ? null : _fromRow(row);
      _byKey[key] = t;
      return t;
    } catch (e) {
      debugPrint('Afiş tasarımı okunamadı: $e');
      return _byKey[key] ?? (key == 'arena' ? kArenaTemplate : null);
    }
  }

  /// Seçilebilir tasarımlar (herkese açık + bu turnuvaya özel).
  static Future<List<PosterTemplate>> catalog(String leagueId) async {
    try {
      final rows = await Supabase.instance.client
          .from('poster_templates')
          .select('key, name, spec, league_id')
          .eq('active', true)
          .or('league_id.is.null,league_id.eq.$leagueId')
          .order('sort')
          .order('name');
      final list = [for (final r in rows) ?_fromRow(r)];
      _catalog = list;
      for (final t in list) {
        t.warm();
      }
      return list;
    } catch (e) {
      debugPrint('Afiş tasarımları okunamadı: $e');
      return _catalog ?? [kArenaTemplate];
    }
  }

  /// Turnuvanın tasarımını kaydeder (null: tasarım yok, eski afişler).
  static Future<void> select(String leagueId, String? key) async {
    await Supabase.instance.client
        .from('leagues')
        .update({'poster_template': key})
        .eq('id', leagueId);
    _byLeague.remove(leagueId);
  }
}

/// Şablonun renkleri: turnuva renkleri seçiliyse zemin ana renkten
/// (yazılar okunsun diye koyulaştırılır), vurgu ikinci renkten.
class _TplPalette {
  const _TplPalette(this.bg, this.accent, this.ink);

  final Color bg;
  final Color accent;
  final Color ink;

  static _TplPalette of(PosterTemplate t, Color? primary, Color? secondary) {
    if (!t.useTheme || primary == null) {
      return _TplPalette(t.bg, t.accent, t.ink);
    }
    var bg = primary;
    var k = 0.0;
    while (bg.computeLuminance() > 0.06 && k < 0.85) {
      k += 0.1;
      bg = Color.lerp(primary, Colors.black, k)!;
    }
    var accent = secondary ?? t.accent;
    // Vurgu zeminde seçilmiyorsa (ör. koyu ikinci renk) açılır.
    var a = 0.0;
    while (_contrast(accent, bg) < 3 && a < 0.9) {
      a += 0.15;
      accent = Color.lerp(secondary ?? t.accent, Colors.white, a)!;
    }
    return _TplPalette(bg, accent, Colors.white);
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = math.max(la, lb), lo = math.min(la, lb);
    return (hi + 0.05) / (lo + 0.05);
  }
}

/// Şablon afişin zemini: düz renk, ışınlar, kenar ışığı, çerçeve, görsel.
class _TplBackground extends StatelessWidget {
  const _TplBackground({required this.t, required this.pal});

  final PosterTemplate t;
  final _TplPalette pal;

  @override
  Widget build(BuildContext context) {
    final image = t.imageFor(PosterOptions.of(context).format);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: pal.bg),
        if (t.photo) ...[
          Image(image: PosterBackground.photoOf(context), fit: BoxFit.cover),
          ColoredBox(color: pal.bg.withValues(alpha: t.photoDim)),
        ],
        if (image.isNotEmpty)
          Opacity(
            opacity: 0.9,
            child: Image.network(
              image,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        if (t.rays) CustomPaint(painter: _RaysPainter(pal.accent, pal.bg)),
        if (t.frame)
          Padding(
            padding: const EdgeInsets.all(9),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: pal.accent.withValues(alpha: 0.55),
                  width: 0.8,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Stadyum ışığı: merkezden yayılan ince ışınlar, kenarlara doğru koyulaşır.
class _RaysPainter extends CustomPainter {
  _RaysPainter(this.accent, this.bg);

  final Color accent;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.46);
    final r = size.longestSide * 1.2;
    final ray = Paint()..color = accent.withValues(alpha: 0.10);
    const n = 30;
    for (var i = 0; i < n; i++) {
      final a0 = i * 2 * math.pi / n;
      final a1 = a0 + 2 * math.pi / n / 3;
      final p = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + r * math.cos(a0), c.dy + r * math.sin(a0))
        ..lineTo(c.dx + r * math.cos(a1), c.dy + r * math.sin(a1))
        ..close();
      canvas.drawPath(p, ray);
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.08),
          radius: 0.95,
          colors: [bg.withValues(alpha: 0), bg.withValues(alpha: 0.55), bg],
          stops: const [0, 0.5, 0.92],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RaysPainter old) => old.accent != accent || old.bg != bg;
}

/// Kutusuna sığan en büyük puntoyla yazı: önce [maxLines] satıra bölerek,
/// sığmazsa küçülerek ([minSize]'a kadar; yine sığmazsa kısaltılır).
class _FitText extends StatelessWidget {
  const _FitText(
    this.text, {
    required this.style,
    required this.maxSize,
    this.minSize = 8,
    this.maxLines = 1,
    this.align = TextAlign.center,
  });

  final String text;
  final TextStyle style;
  final double maxSize;
  final double minSize;
  final int maxLines;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        var size = maxSize;
        while (size > minSize) {
          final tp = TextPainter(
            text: TextSpan(
              text: text,
              style: style.copyWith(fontSize: size),
            ),
            textDirection: TextDirection.ltr,
            textAlign: align,
            maxLines: maxLines,
            textScaler: TextScaler.noScaling,
          )..layout(maxWidth: box.maxWidth);
          final fits =
              !tp.didExceedMaxLines &&
              tp.height <= box.maxHeight + 0.5 &&
              _wordsFit(tp, size, box.maxWidth);
          tp.dispose();
          if (fits) break;
          size -= 0.5;
        }
        return Text(
          text,
          textAlign: align,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textScaler: TextScaler.noScaling,
          style: style.copyWith(fontSize: size),
        );
      },
    );
  }

  /// Tek kelime satıra sığmıyorsa (heceden bölünürdü) küçült.
  bool _wordsFit(TextPainter _, double size, double width) {
    for (final w in text.split(RegExp(r'\s+'))) {
      if (w.isEmpty) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: w,
          style: style.copyWith(fontSize: size),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        textScaler: TextScaler.noScaling,
      )..layout();
      final ok = tp.width <= width + 0.5;
      tp.dispose();
      if (!ok) return false;
    }
    return true;
  }
}

/// Şablon afişin ortak verisi (tek maç ya da hafta listesi).
class _TplData {
  const _TplData({
    required this.leagueName,
    required this.leagueLogo,
    required this.title,
    required this.subtitle,
    required this.primary,
    required this.secondary,
    required this.sponsors,
    this.match,
    this.list,
    this.table,
    this.king,
    this.more,
  });

  final String leagueName;
  final String leagueLogo;
  final String title;
  final String subtitle;
  final Color? primary;
  final Color? secondary;
  final List<Sponsor> sponsors;
  final MatchCrossData? match;
  final FixturePosterData? list;
  final List<StandingEntry>? table;
  final KingPosterData? king;

  /// Genel türlerin verisi (oyuncu, satırlar, sayılar, fotoğraf).
  final TemplateData? more;
}

/// Tek maç afişi (maç öncesi / maç sonucu) seçili tasarımla.
class TemplateMatchPoster extends StatelessWidget {
  const TemplateMatchPoster({
    super.key,
    required this.template,
    required this.data,
  });

  final PosterTemplate template;
  final MatchCrossData data;

  @override
  Widget build(BuildContext context) => _TplPoster(
    t: template,
    kind: data.result ? 'result' : 'match',
    d: _TplData(
      leagueName: data.leagueName,
      leagueLogo: data.leagueLogo,
      title: data.result ? 'MAÇ SONUCU' : 'MAÇ GÜNÜ',
      subtitle: data.subtitle,
      primary: data.primary,
      secondary: data.secondary,
      sponsors: data.sponsors,
      match: data,
    ),
  );
}

/// Haftanın maçları / maç sonuçları afişi seçili tasarımla.
class TemplateListPoster extends StatelessWidget {
  const TemplateListPoster({
    super.key,
    required this.template,
    required this.data,
  });

  final PosterTemplate template;
  final FixturePosterData data;

  @override
  Widget build(BuildContext context) => _TplPoster(
    t: template,
    kind: 'list',
    d: _TplData(
      leagueName: data.leagueName,
      leagueLogo: data.leagueLogo,
      title: data.results ? 'MAÇ SONUÇLARI' : 'HAFTANIN MAÇLARI',
      subtitle: data.subtitle,
      primary: data.primary,
      secondary: data.secondary,
      sponsors: data.sponsors,
      list: data,
    ),
  );
}

/// Puan durumu afişi seçili tasarımla.
class TemplateStandingsPoster extends StatelessWidget {
  const TemplateStandingsPoster({
    super.key,
    required this.template,
    required this.data,
  });

  final PosterTemplate template;
  final StandingsPosterData data;

  @override
  Widget build(BuildContext context) => _TplPoster(
    t: template,
    kind: 'standings',
    d: _TplData(
      leagueName: data.leagueName,
      leagueLogo: data.leagueLogo,
      title: 'PUAN DURUMU',
      subtitle: data.subtitle,
      primary: data.primary,
      secondary: data.secondary,
      sponsors: data.sponsors,
      table: data.rows,
    ),
  );
}

/// Gol / asist krallığı afişi seçili tasarımla.
class TemplateKingPoster extends StatelessWidget {
  const TemplateKingPoster({
    super.key,
    required this.template,
    required this.data,
    this.primary,
    this.secondary,
  });

  final PosterTemplate template;
  final KingPosterData data;
  final Color? primary;
  final Color? secondary;

  @override
  Widget build(BuildContext context) => _TplPoster(
    t: template,
    kind: 'king',
    d: _TplData(
      leagueName: data.leagueName,
      leagueLogo: data.leagueLogo,
      title: data.title.trUpper,
      subtitle: data.subtitle,
      primary: primary,
      secondary: secondary,
      sponsors: const [],
      king: data,
    ),
  );
}

class _TplPoster extends StatelessWidget {
  const _TplPoster({required this.t, required this.kind, required this.d});

  final PosterTemplate t;
  final String kind;
  final _TplData d;

  @override
  Widget build(BuildContext context) {
    if (t.styled) return _StyledPoster(t: t, kind: kind, d: d);
    final st = PosterOptions.of(context);
    final size = _posterArea(context, st.format.size);
    final pal = _TplPalette.of(t, d.primary, d.secondary);
    // Sponsor bandı altta; alanlar kalan yüksekliğe yerleşir.
    final spH = d.sponsors.isEmpty
        ? 0.0
        : PosterSponsorBand.heightOf(st, d.sponsors) + st.pick(26, 18);
    final area = Size(size.width, size.height - spH);
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: _TplBackground(t: t, pal: pal),
          ),
          for (final z in t.zones(kind, st.format))
            Positioned(
              left: z.rect.left * area.width,
              top: z.rect.top * area.height,
              width: z.rect.width * area.width,
              height: z.rect.height * area.height,
              child: _zone(z, st, pal),
            ),
          if (d.sponsors.isNotEmpty)
            Positioned(
              left: st.pick(18, 14),
              right: st.pick(18, 14),
              bottom: st.pick(18, 12),
              child: PosterSponsorBand(sponsors: d.sponsors),
            ),
        ],
      ),
    );
  }

  Widget _zone(PosterZone z, PosterStyle st, _TplPalette pal) {
    final m = d.match;
    switch (z.type) {
      case 'head':
        return _TplHead(t: t, pal: pal, d: d);
      case 'team':
        if (m == null) return const SizedBox.shrink();
        final home = z.side != 'away';
        return _TplTeam(t: t, pal: pal, team: home ? m.home : m.away);
      case 'vs':
        return _TplVs(t: t, pal: pal);
      case 'score':
        if (m == null) return const SizedBox.shrink();
        return _TplScore(t: t, pal: pal, data: m);
      case 'scorers':
        if (m == null || !st.showScorers) return const SizedBox.shrink();
        return _TplScorers(pal: pal, data: m);
      case 'info':
        if (m == null) return const SizedBox.shrink();
        return _TplInfo(t: t, pal: pal, data: m);
      case 'list':
        if (d.list == null) return const SizedBox.shrink();
        return _TplList(t: t, pal: pal, data: d.list!);
      case 'brand':
        return const Center(child: _AppMark(size: 13, fontSize: 10));
      case 'table':
        if (d.table == null) return const SizedBox.shrink();
        return _TplTable(t: t, pal: pal, rows: d.table!);
      case 'bracket':
        final br = d.more?.bracket;
        if (br == null) return const SizedBox.shrink();
        return _TplBracket(t: t, pal: pal, b: br);
      case 'king':
        if (d.king == null) return const SizedBox.shrink();
        if (z.style == 'card') {
          return _TplKingCards(t: t, pal: pal, data: d.king!);
        }
        return _TplKing(t: t, pal: pal, data: d.king!);
      case 'photo':
        return _TplPhoto(radius: z.radius);
      case 'player':
        final x = d.more;
        if (x == null) return const SizedBox.shrink();
        return _TplPlayerZone(t: t, pal: pal, d: x, radius: z.radius);
      case 'player_photo':
        final x = d.more;
        if (x == null) return const SizedBox.shrink();
        return _TplPicture(pal: pal, d: x, radius: z.radius);
      case 'player_name':
        final pl = d.more?.player;
        if (pl == null) return const SizedBox.shrink();
        return _TplPlayerName(
          t: t,
          pal: pal,
          player: pl,
          align: _align(z.align),
        );
      case 'rows':
        final x = d.more;
        if (x == null) return const SizedBox.shrink();
        final away = z.side == 'away';
        return _TplRows(
          t: t,
          pal: pal,
          rows: away ? x.rowsAway : x.rows,
          right: z.align == 'right',
        );
      case 'stats':
        final x = d.more;
        if (x == null) return const SizedBox.shrink();
        return _TplStats(t: t, pal: pal, stats: x.stats);
      case 'image':
        if (z.url.isEmpty) return const SizedBox.shrink();
        return ClipRRect(
          borderRadius: BorderRadius.circular(z.radius),
          child: Image.network(
            z.url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        );
      case 'logo':
        return LayoutBuilder(
          builder: (context, box) => Center(
            child: PosterLogo(
              url: d.leagueLogo,
              name: d.leagueName,
              size: math.min(box.maxWidth, box.maxHeight),
            ),
          ),
        );
      case 'title':
        if (z.style == 'gold') {
          return _TplGoldTitle(t: t, pal: pal, text: d.title, z: z);
        }
        return LayoutBuilder(
          builder: (context, box) => _FitText(
            d.title,
            style: t.style(20, pal.accent).copyWith(letterSpacing: 2),
            maxSize: box.maxHeight * 0.8,
            align: _align(z.align),
          ),
        );
      case 'text':
        if (z.text.trim().isEmpty) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, box) => _FitText(
            z.text.trim().trUpper,
            style: t.style(20, pal.ink).copyWith(letterSpacing: 1.2),
            maxSize: box.maxHeight * 0.8,
            maxLines: 2,
            align: _align(z.align),
          ),
        );
    }
    return const SizedBox.shrink();
  }
}

TextAlign _align(String? a) => switch (a) {
  'left' => TextAlign.left,
  'right' => TextAlign.right,
  _ => TextAlign.center,
};

/// Turnuvanın afiş fotoğrafı (yoksa stadyum) alanı doldurur.
class _TplPhoto extends StatelessWidget {
  const _TplPhoto({required this.radius});

  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image(
      image: PosterBackground.photoOf(context),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    ),
  );
}

/// Puan durumu tablosu: # TAKIM O G B M AV P. Takım çoksa satırlar alçalır,
/// yazılar küçülür (alanından taşmaz). Lider vurgulu.
class _TplTable extends StatelessWidget {
  const _TplTable({required this.t, required this.pal, required this.rows});

  final PosterTemplate t;
  final _TplPalette pal;
  final List<StandingEntry> rows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final n = rows.length;
        final headH = math.min(26.0, box.maxHeight * 0.06).floorToDouble();
        final rowH = n == 0
            ? 30.0
            : math.min(44.0, (box.maxHeight - headH) / n).floorToDouble();
        // Punto genişliğe göre de sınırlı: takım adına en az %45 kalır
        // (az takımda satır yüksek olsa da sayılar sütunları büyümez).
        final w = box.maxWidth;
        final byWidth = (w * 0.55 - math.min(rowH * 0.62, 28) - 8) / 14;
        final font = math.max(
          6.0,
          math.min(math.min(15.0, rowH * 0.42), byWidth),
        );
        final logo = math.max(8.0, math.min(rowH * 0.62, font * 2.4));
        final colW = font * 1.9;
        final head = _cond(
          math.max(6, headH * 0.5),
          pal.accent,
          w: FontWeight.w800,
          ls: 1,
        );
        Widget cell(String v, TextStyle st, {double? w}) => SizedBox(
          width: w ?? colW,
          child: Text(
            v,
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: st,
          ),
        );
        // Sayı sütunları: O G B M AV P.
        List<Widget> nums(StandingEntry e, TextStyle st, TextStyle pts) => [
          cell('${e.played}', st),
          cell('${e.won}', st),
          cell('${e.drawn}', st),
          cell('${e.lost}', st),
          cell('${e.goalDiff > 0 ? '+' : ''}${e.goalDiff}', st, w: colW * 1.2),
          cell('${e.points}', pts, w: colW * 1.2),
        ];
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: headH,
              child: Row(
                children: [
                  cell('#', head, w: colW),
                  SizedBox(width: logo + 8),
                  Expanded(child: Text('TAKIM', style: head)),
                  for (final (i, h) in ['O', 'G', 'B', 'M', 'AV', 'P'].indexed)
                    cell(h, head, w: i >= 4 ? colW * 1.2 : colW),
                ],
              ),
            ),
            for (final (i, e) in rows.indexed)
              Container(
                height: rowH,
                decoration: BoxDecoration(
                  color: i == 0 ? pal.accent.withValues(alpha: 0.16) : null,
                  border: Border(
                    top: BorderSide(
                      color: pal.accent.withValues(alpha: 0.28),
                      width: 0.6,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    cell(
                      '${i + 1}',
                      t.style(font, i == 0 ? pal.accent : pal.ink),
                      w: colW,
                    ),
                    PosterLogo(url: e.logo, name: e.name, size: logo),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FitText(
                        posterTeamName(e.name).trUpper,
                        style: t.style(font, pal.ink),
                        maxSize: font,
                        minSize: 5,
                        align: TextAlign.left,
                      ),
                    ),
                    ...nums(
                      e,
                      _cond(font * 0.95, pal.ink.withValues(alpha: 0.85)),
                      t.style(font * 1.05, pal.accent),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Krallık listesi: lider büyük (fotoğraf + ad + sayı), diğerleri satır.
class _TplKing extends StatelessWidget {
  const _TplKing({required this.t, required this.pal, required this.data});

  final PosterTemplate t;
  final _TplPalette pal;
  final KingPosterData data;

  @override
  Widget build(BuildContext context) {
    final rows = data.rows;
    if (rows.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final leadH = (box.maxHeight * 0.36).floorToDouble();
        final rest = rows.skip(1).toList();
        final rowH = rest.isEmpty
            ? 0.0
            : math
                  .min(40.0, (box.maxHeight - leadH - 8) / rest.length)
                  .floorToDouble();
        final font = math.max(6.0, math.min(15.0, rowH * 0.42));
        final lead = rows.first;
        final (first, last) = lead.split;
        Widget photo(KingRow r, double size) => ClipOval(
          child: SizedBox.square(
            dimension: size,
            child: r.photoUrl.trim().isEmpty
                ? ColoredBox(
                    color: pal.accent.withValues(alpha: 0.2),
                    child: Icon(
                      Icons.person_rounded,
                      size: size * 0.7,
                      color: pal.ink.withValues(alpha: 0.6),
                    ),
                  )
                : Image.network(
                    r.photoUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        ColoredBox(color: pal.accent.withValues(alpha: 0.2)),
                  ),
          ),
        );
        return Column(
          children: [
            SizedBox(
              height: leadH,
              child: Row(
                children: [
                  photo(lead, leadH * 0.92),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (first.isNotEmpty)
                          SizedBox(
                            height: leadH * 0.16,
                            child: _FitText(
                              first.trUpper,
                              style: t.style(14, pal.ink.withValues(alpha: .8)),
                              maxSize: leadH * 0.14,
                              align: TextAlign.left,
                            ),
                          ),
                        SizedBox(
                          height: leadH * 0.26,
                          child: _FitText(
                            last,
                            style: t.style(30, pal.ink),
                            maxSize: leadH * 0.24,
                            align: TextAlign.left,
                          ),
                        ),
                        SizedBox(
                          height: leadH * 0.14,
                          child: _FitText(
                            posterTeamName(lead.team).trUpper,
                            style: _cond(12, pal.ink.withValues(alpha: 0.7)),
                            maxSize: leadH * 0.11,
                            align: TextAlign.left,
                          ),
                        ),
                        SizedBox(height: leadH * 0.04),
                        Text(
                          '${lead.value} ${data.unit.trUpper}',
                          textScaler: TextScaler.noScaling,
                          style: t.style(leadH * 0.18, pal.accent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final r in rest)
              Container(
                height: rowH,
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: pal.accent.withValues(alpha: 0.28),
                      width: 0.6,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: font * 2.2,
                      child: Text(
                        '${r.rank}',
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: t.style(font, pal.accent),
                      ),
                    ),
                    photo(r, rowH * 0.78),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FitText(
                        r.name.trUpper,
                        style: t.style(font, pal.ink),
                        maxSize: font,
                        minSize: 5,
                        align: TextAlign.left,
                      ),
                    ),
                    PosterLogo(url: r.teamLogo, name: r.team, size: rowH * 0.6),
                    SizedBox(
                      width: font * 3,
                      child: Text(
                        '${r.value}',
                        textAlign: TextAlign.right,
                        textScaler: TextScaler.noScaling,
                        style: t.style(font * 1.15, pal.ink),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TplHead extends StatelessWidget {
  const _TplHead({required this.t, required this.pal, required this.d});

  final PosterTemplate t;
  final _TplPalette pal;
  final _TplData d;

  @override
  Widget build(BuildContext context) {
    final sub = d.subtitle.trim().trUpper;
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final logo = (h * 0.36).clamp(18.0, 64.0);
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PosterLogo(url: d.leagueLogo, name: d.leagueName, size: logo),
            SizedBox(height: h * 0.04),
            SizedBox(
              height: h * 0.22,
              width: box.maxWidth,
              child: _FitText(
                d.leagueName.trim().trUpper,
                style: t.style(20, pal.ink).copyWith(letterSpacing: 2.5),
                maxSize: h * 0.2,
              ),
            ),
            SizedBox(height: h * 0.04),
            SizedBox(
              height: h * 0.12,
              child: Row(
                children: [
                  Expanded(child: Container(height: 0.8, color: pal.accent)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      d.title,
                      textScaler: TextScaler.noScaling,
                      style: t
                          .style(h * 0.1, pal.accent)
                          .copyWith(letterSpacing: 2.5),
                    ),
                  ),
                  Expanded(child: Container(height: 0.8, color: pal.accent)),
                ],
              ),
            ),
            if (sub.isNotEmpty)
              SizedBox(
                height: h * 0.11,
                width: box.maxWidth,
                child: _FitText(
                  sub,
                  style: _cond(
                    10,
                    pal.ink.withValues(alpha: 0.75),
                    w: FontWeight.w700,
                    ls: 1.5,
                  ),
                  maxSize: h * 0.085,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TplTeam extends StatelessWidget {
  const _TplTeam({required this.t, required this.pal, required this.team});

  final PosterTemplate t;
  final _TplPalette pal;
  final PosterTeam team;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final logo = math.min(box.maxHeight * 0.48, box.maxWidth * 0.55);
        final nameH = box.maxHeight - logo - 6;
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PosterLogo(
              url: team.logo,
              name: team.name,
              size: logo,
              shadow: true,
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: nameH,
              width: box.maxWidth,
              child: Align(
                alignment: Alignment.topCenter,
                child: _FitText(
                  posterTeamName(team.name).trUpper,
                  style: t.style(20, pal.ink).copyWith(letterSpacing: 0.8),
                  maxSize: math.min(24, nameH * 0.5),
                  minSize: 7,
                  maxLines: 3,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TplVs extends StatelessWidget {
  const _TplVs({required this.t, required this.pal});

  final PosterTemplate t;
  final _TplPalette pal;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final s = math.min(box.maxWidth, box.maxHeight) * 0.72;
        return Center(
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: s,
              height: s,
              color: pal.accent,
              alignment: Alignment.center,
              child: Transform.rotate(
                angle: -math.pi / 4,
                child: Text(
                  'VS',
                  textScaler: TextScaler.noScaling,
                  style: t.style(s * 0.45, pal.bg),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Skor yatay ve çerçevesiz: "3 – 2".
class _TplScore extends StatelessWidget {
  const _TplScore({required this.t, required this.pal, required this.data});

  final PosterTemplate t;
  final _TplPalette pal;
  final MatchCrossData data;

  @override
  Widget build(BuildContext context) {
    final parts = (data.score ?? '').split('-').map((e) => e.trim()).toList();
    final h = data.homeScore?.toString() ?? (parts.isNotEmpty ? parts[0] : '');
    final a = data.awayScore?.toString() ?? (parts.length > 1 ? parts[1] : '');
    final style = t.style(60, pal.ink);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(h, textScaler: TextScaler.noScaling, style: style),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '–',
              textScaler: TextScaler.noScaling,
              style: style.copyWith(color: pal.accent),
            ),
          ),
          Text(a, textScaler: TextScaler.noScaling, style: style),
        ],
      ),
    );
  }
}

class _TplScorers extends StatelessWidget {
  const _TplScorers({required this.pal, required this.data});

  final _TplPalette pal;
  final MatchCrossData data;

  @override
  Widget build(BuildContext context) {
    if (data.homeScorers.isEmpty && data.awayScorers.isEmpty) {
      return const SizedBox.shrink();
    }
    final st = PosterOptions.of(context);
    final ink = pal.ink.withValues(alpha: 0.88);
    Widget col(List<PosterScorer> list, TextAlign align) => Text.rich(
      TextSpan(
        children: [
          for (final (i, s) in list.indexed) ...[
            if (i > 0) const TextSpan(text: '\n'),
            TextSpan(text: s.name),
            ...posterScorerTail(s, st, size: 12, ballColor: ink),
          ],
        ],
      ),
      textAlign: align,
      textScaler: TextScaler.noScaling,
      style: _cond(
        12,
        pal.ink.withValues(alpha: 0.88),
        w: FontWeight.w600,
        height: 1.35,
      ),
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topCenter,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 130, child: col(data.homeScorers, TextAlign.right)),
            Container(
              width: 0.8,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              color: pal.accent.withValues(alpha: 0.6),
            ),
            SizedBox(width: 130, child: col(data.awayScorers, TextAlign.left)),
          ],
        ),
      ),
    );
  }
}

class _TplInfo extends StatelessWidget {
  const _TplInfo({required this.t, required this.pal, required this.data});

  final PosterTemplate t;
  final _TplPalette pal;
  final MatchCrossData data;

  @override
  Widget build(BuildContext context) {
    final parts = [
      data.dateText.trim().trUpper,
      if (!data.result) data.time.trim(),
      data.pitchText.trim().trUpper,
    ].where((e) => e.isNotEmpty && e != '--.--').join('  ·  ');
    if (parts.isEmpty) return const SizedBox.shrink();
    return Container(
      decoration: BoxDecoration(
        border: Border.symmetric(
          horizontal: BorderSide(color: pal.accent, width: 0.8),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      alignment: Alignment.center,
      child: _FitText(
        parts,
        style: _cond(13, pal.ink, w: FontWeight.w700, ls: 1),
        maxSize: 13,
        minSize: 7,
      ),
    );
  }
}

/// Hafta listesi: gün başlıkları + maç satırları; maç çoksa satırlar
/// alçalır, yazılar küçülür (alanından taşmaz).
class _TplList extends StatelessWidget {
  const _TplList({required this.t, required this.pal, required this.data});

  final PosterTemplate t;
  final _TplPalette pal;
  final FixturePosterData data;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final days = data.days.where((d) => d.matches.isNotEmpty).toList();
        final n = data.matchCount;
        final byes = data.byes.isNotEmpty;
        // Gün başlığı satırın ~%45'i; bay satırı bir gün başlığı kadar.
        final units = n + (days.length + (byes ? 1 : 0)) * 0.45;
        final rowH = units == 0
            ? 30.0
            : math.min(46.0, box.maxHeight / units).floorToDouble();
        final dayH = (rowH * 0.45).floorToDouble();
        final logo = math.max(8.0, rowH * 0.48);
        final name = math.max(6.0, math.min(15.0, rowH * 0.36));
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final day in days) ...[
              SizedBox(
                height: dayH,
                child: _FitText(
                  [
                    day.dateText.trim().trUpper,
                    day.pitchText.trim().trUpper,
                  ].where((e) => e.isNotEmpty).join('  ·  '),
                  style: _cond(10, pal.accent, w: FontWeight.w800, ls: 1.5),
                  maxSize: dayH * 0.72,
                  minSize: 5,
                ),
              ),
              for (final (i, m) in day.matches.indexed)
                Container(
                  height: rowH,
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : Border(
                            top: BorderSide(
                              color: pal.accent.withValues(alpha: 0.3),
                              width: 0.6,
                            ),
                          ),
                  ),
                  child: _row(m, logo, name),
                ),
            ],
            if (byes)
              SizedBox(
                height: dayH,
                child: _FitText(
                  'BAY: ${data.byes.map((b) => posterTeamName(b.name).trUpper).join(', ')}',
                  style: _cond(10, pal.ink.withValues(alpha: 0.75), ls: 1),
                  maxSize: dayH * 0.72,
                  minSize: 5,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _row(PosterMatch m, double logo, double name) {
    final mid = m.postponed ? m.offLong : (m.score ?? m.time);
    final style = t.style(name, pal.ink).copyWith(letterSpacing: 0.4);
    final midStyle = t.style(
      name * 1.25,
      m.score != null ? pal.ink : pal.accent,
    );
    Widget team(String n, String url, bool home) => Expanded(
      child: Row(
        children: [
          if (!home) ...[
            PosterLogo(url: url, name: n, size: logo),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: _FitText(
              posterTeamName(n).trUpper,
              style: style,
              maxSize: name,
              minSize: 5,
              maxLines: 2,
              align: home ? TextAlign.right : TextAlign.left,
            ),
          ),
          if (home) ...[
            const SizedBox(width: 7),
            PosterLogo(url: url, name: n, size: logo),
          ],
        ],
      ),
    );
    return Row(
      children: [
        team(m.homeName, m.homeLogo, true),
        SizedBox(
          width: name * 4.6,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _scoreWithTag(
                Text(
                  mid.replaceAll(' - ', ' – '),
                  textScaler: TextScaler.noScaling,
                  style: midStyle,
                ),
                m.postponed ? null : m.tag,
                midStyle,
              ),
            ),
          ),
        ),
        team(m.awayName, m.awayLogo, false),
      ],
    );
  }
}

/// Arena: Play-Off ağacı (zemin koyu, vurgu altın / turnuva rengi).
class _TplBracket extends StatelessWidget {
  const _TplBracket({required this.t, required this.pal, required this.b});

  final PosterTemplate t;
  final _TplPalette pal;
  final PosterBracket b;

  @override
  Widget build(BuildContext context) {
    final u = PosterOptions.of(context).format.size.width / 540;
    final card = Color.lerp(pal.bg, Colors.white, 0.08)!;
    return _PosterBracketView(
      b: b,
      u: u,
      skin: _BracketSkin(
        card: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(8 * u),
          border: Border.all(
            color: pal.accent.withValues(alpha: 0.35),
            width: 1.4 * u,
          ),
        ),
        ink: pal.ink,
        muted: pal.ink.withValues(alpha: 0.6),
        divider: pal.ink.withValues(alpha: 0.12),
        line: pal.accent.withValues(alpha: 0.45),
        lineWin: pal.accent,
        accent: pal.accent,
        name: (sz, c) => t.style(sz, c, w: FontWeight.w500),
        head: (sz, c) =>
            t.style(sz, c, w: FontWeight.w700).copyWith(letterSpacing: 2 * u),
        small: (sz, c) => _cond(sz, c, w: FontWeight.w700, ls: 0.8 * u),
        headInk: pal.accent,
        onBg: pal.ink,
        onBgMuted: pal.ink.withValues(alpha: 0.7),
      ),
    );
  }
}

/// Altın yazı (krallık başlığı): vurgu renginden parlak → koyu geçiş,
/// altında gölge.
class _TplGoldTitle extends StatelessWidget {
  const _TplGoldTitle({
    required this.t,
    required this.pal,
    required this.text,
    required this.z,
  });

  final PosterTemplate t;
  final _TplPalette pal;
  final String text;
  final PosterZone z;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        Widget label(Color c) => _FitText(
          text,
          style: t.style(20, c).copyWith(letterSpacing: 1.5),
          maxSize: box.maxHeight * 0.86,
          align: _align(z.align),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.translate(
              offset: Offset(0, box.maxHeight * 0.05),
              child: label(Colors.black.withValues(alpha: 0.65)),
            ),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => _goldGradient(pal.accent).createShader(r),
              child: label(Colors.white),
            ),
          ],
        );
      },
    );
  }
}

LinearGradient _goldGradient(Color c) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [
    Color.lerp(c, Colors.white, 0.8)!,
    c,
    Color.lerp(c, Colors.black, 0.12)!,
    Color.lerp(c, Colors.black, 0.4)!,
  ],
  stops: const [0, 0.45, 0.75, 1],
);

/// Krallık listesi kartlarla: lider kartı büyük ve altın çerçeveli; her
/// kartta sıra, dekupe (yoksa daire) fotoğraf, ad, takım logosu + adı, sağdaki
/// eğik panelde sayı ve "N maçta".
class _TplKingCards extends StatelessWidget {
  const _TplKingCards({required this.t, required this.pal, required this.data});

  final PosterTemplate t;
  final _TplPalette pal;
  final KingPosterData data;

  @override
  Widget build(BuildContext context) {
    final rows = data.rows.take(5).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        // Lider kartı 1,5 satır; kartlar arası 0,13 satır.
        final n = rows.length;
        final rowH = math
            .min(box.maxHeight / (1.5 + (n - 1) * 1.13), box.maxHeight / 6)
            .floorToDouble();
        final gap = (rowH * 0.13).floorToDouble();
        return Column(
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) SizedBox(height: gap),
              SizedBox(
                height: i == 0 ? (rowH * 1.5).floorToDouble() : rowH,
                width: box.maxWidth,
                child: _KingCard(
                  t: t,
                  pal: pal,
                  row: rows[i],
                  unit: data.unit,
                  leader: i == 0,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _KingCard extends StatelessWidget {
  const _KingCard({
    required this.t,
    required this.pal,
    required this.row,
    required this.unit,
    required this.leader,
  });

  final PosterTemplate t;
  final _TplPalette pal;
  final KingRow row;
  final String unit;
  final bool leader;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final r = h * (leader ? 0.093 : 0.115);
        final second = t.second;
        final panelX = w * (leader ? 0.774 : 0.802);
        final slant = w * 0.034;
        final textX = w * 0.331;
        final textW = panelX - textX - w * 0.018;
        final light = Color.lerp(second, Colors.white, 0.75)!;
        final (first, last) = row.split;
        final name = [first, last].where((e) => e.isNotEmpty).join(' ');
        final logo = h * (leader ? 0.2 : 0.25);
        final shadow = [
          Shadow(
            color: Colors.black.withValues(alpha: 0.7),
            offset: Offset(0, h * 0.012),
            blurRadius: h * 0.02,
          ),
        ];
        Widget valueText(String s, double size) => ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (b) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(second, Colors.white, 0.5)!,
              second,
              Color.lerp(second, Colors.black, 0.15)!,
            ],
          ).createShader(b),
          child: Text(
            s,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: t.style(size, Colors.white),
          ),
        );
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(r),
            boxShadow: [
              BoxShadow(
                color: (leader ? pal.accent : second).withValues(
                  alpha: leader ? 0.55 : 0.4,
                ),
                blurRadius: h * (leader ? 0.12 : 0.1),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(r),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Gövde.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: leader
                          ? [
                              Color.lerp(pal.bg, second, 0.55)!,
                              Color.lerp(pal.bg, second, 0.3)!,
                              Color.lerp(pal.bg, second, 0.08)!,
                            ]
                          : [
                              Color.lerp(pal.bg, second, 0.14)!,
                              Color.lerp(pal.bg, Colors.black, 0.2)!,
                            ],
                    ),
                  ),
                ),
                // Üstten hafif parlaklık.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.center,
                      colors: [
                        Colors.white.withValues(alpha: 0.1),
                        Colors.white.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                // Sağdaki eğik panel.
                CustomPaint(
                  painter: _KingPanelPainter(
                    x: panelX,
                    slant: slant,
                    top: Color.lerp(pal.bg, Colors.black, leader ? 0.45 : 0.1)!,
                    bottom: Color.lerp(pal.bg, second, leader ? 0.06 : 0.18)!,
                    edge: Color.lerp(second, Colors.white, 0.15)!,
                    edgeW: h * (leader ? 0.017 : 0.019),
                  ),
                ),
                // Fotoğraf: dekupe alta yaslı, yoksa daire.
                Positioned(
                  left: w * 0.19 - h * 0.6,
                  width: h * 1.2,
                  top: row.cutoutUrl.isEmpty ? 0 : h * 0.06,
                  bottom: row.cutoutUrl.isEmpty ? 0 : h * 0.01,
                  child: row.cutoutUrl.isNotEmpty
                      ? Image.network(
                          row.cutoutUrl,
                          fit: BoxFit.contain,
                          alignment: Alignment.bottomCenter,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        )
                      : Center(child: _roundPhoto(h * 0.78)),
                ),
                // Sıra.
                Positioned(
                  left: 0,
                  width: w * 0.112,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: leader
                        ? ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (b) =>
                                _goldGradient(pal.accent).createShader(b),
                            child: Text(
                              '${row.rank}',
                              textScaler: TextScaler.noScaling,
                              style: t.style(h * 0.5, Colors.white),
                            ),
                          )
                        : Text(
                            '${row.rank}',
                            textScaler: TextScaler.noScaling,
                            style: t
                                .style(h * 0.5, Colors.white)
                                .copyWith(shadows: shadow),
                          ),
                  ),
                ),
                // Ayraç.
                Positioned(
                  left: w * 0.303,
                  top: h * 0.18,
                  bottom: h * 0.18,
                  width: math.max(1, h * 0.01),
                  child: ColoredBox(
                    color: Color.lerp(
                      second,
                      Colors.white,
                      0.35,
                    )!.withValues(alpha: 0.8),
                  ),
                ),
                // Ad + takım.
                Positioned(
                  left: textX,
                  width: textW,
                  top: h * 0.08,
                  bottom: h * 0.08,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (leader)
                        SizedBox(
                          height: h * 0.18,
                          child: _FitText(
                            '${unit.trUpper} KRALI',
                            style: t.style(14, second),
                            maxSize: h * 0.16,
                            minSize: 4,
                            align: TextAlign.left,
                          ),
                        ),
                      SizedBox(
                        height: h * (leader ? 0.3 : 0.38),
                        child: _FitText(
                          name,
                          style: t
                              .style(20, Colors.white)
                              .copyWith(shadows: shadow),
                          maxSize: h * (leader ? 0.27 : 0.33),
                          minSize: 4,
                          align: TextAlign.left,
                        ),
                      ),
                      SizedBox(height: h * 0.03),
                      SizedBox(
                        height: logo,
                        child: Row(
                          children: [
                            PosterLogo(
                              url: row.teamLogo,
                              name: row.team,
                              size: logo,
                            ),
                            SizedBox(width: h * 0.08),
                            Expanded(
                              child: _FitText(
                                posterTeamName(row.team).trUpper,
                                style: _cond(
                                  12,
                                  Colors.white.withValues(alpha: 0.92),
                                ),
                                maxSize: h * (leader ? 0.13 : 0.18),
                                minSize: 4,
                                align: TextAlign.left,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Sayı + maç.
                Positioned(
                  left: panelX + slant * 0.25,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FittedBox(
                        child: valueText(
                          '${row.value}',
                          h * (leader ? 0.42 : 0.5),
                        ),
                      ),
                      if (leader)
                        Text(
                          unit.trUpper,
                          textScaler: TextScaler.noScaling,
                          style: t.style(h * 0.14, second),
                        ),
                      if (row.matches > 0)
                        FittedBox(
                          child: Text(
                            '${row.matches} maçta',
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: t.style(
                              h * (leader ? 0.12 : 0.17),
                              light,
                              w: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Çerçeve.
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(r),
                    border: Border.all(
                      color: leader
                          ? pal.accent
                          : Color.lerp(second, Colors.white, 0.75)!,
                      width: h * (leader ? 0.021 : 0.019),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _roundPhoto(double size) => ClipOval(
    child: SizedBox.square(
      dimension: size,
      child: row.photoUrl.trim().isEmpty
          ? ColoredBox(
              color: pal.accent.withValues(alpha: 0.2),
              child: Icon(
                Icons.person_rounded,
                size: size * 0.7,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            )
          : Image.network(
              row.photoUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  ColoredBox(color: pal.accent.withValues(alpha: 0.2)),
            ),
    ),
  );
}

/// Kartın sağındaki eğik panel ve kenar çizgisi.
class _KingPanelPainter extends CustomPainter {
  _KingPanelPainter({
    required this.x,
    required this.slant,
    required this.top,
    required this.bottom,
    required this.edge,
    required this.edgeW,
  });

  final double x;
  final double slant;
  final Color top;
  final Color bottom;
  final Color edge;
  final double edgeW;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(x + slant, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(x, size.height)
      ..close();
    canvas.drawPath(
      p,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(Offset.zero & size),
    );
    canvas.drawLine(
      Offset(x + slant, 0),
      Offset(x, size.height),
      Paint()
        ..color = edge
        ..strokeWidth = edgeW,
    );
  }

  @override
  bool shouldRepaint(_KingPanelPainter o) =>
      o.x != x || o.top != top || o.bottom != bottom || o.edge != edge;
}
