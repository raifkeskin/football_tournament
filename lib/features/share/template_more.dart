part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Şablon afişlerin genel türleri: Takım Sonucu, Kadro / Diziliş, Oyuncu Maç
// Afişi, Bireysel Sezon, Cezalılar, Anket. Sunucudaki tasarım bu türlerin
// yerleşimini (`spec.layouts.<tür>`) verir; alanlar genel:
//   player        oyuncu fotoğrafı + adı + takımı
//   player_photo  yalnız fotoğraf (penceredeki seçili fotoğraf)
//   player_name   yalnız ad (ve numara)
//   rows          satır listesi (side: away → ikinci liste, kadroda deplasman)
//   stats         sayı kutuları (GOL 2 · ASİST 1 …)
// Tek maç alanları (team / score / vs / info / scorers) ve ortak alanlar
// (head / logo / title / text / image / photo / brand) burada da çalışır.
// ---------------------------------------------------------------------------

/// Şablon listesinin satırı (kadro oyuncusu, cezalı, anket seçeneği…).
@immutable
class TplRow {
  const TplRow({
    required this.title,
    this.sub = '',
    this.value = '',
    this.mark = '',
    this.image = '',
    this.share,
  });

  final String title;

  /// Alt satır (takım, ceza nedeni…).
  final String sub;

  /// Sağdaki değer ("2 MAÇ", "%45").
  final String value;

  /// Soldaki kısa işaret (sıra, forma numarası).
  final String mark;

  /// Yuvarlak görsel (fotoğraf / logo).
  final String image;

  /// 0–1 çubuk (anket yüzdesi); null: çubuk yok.
  final double? share;
}

/// Şablon oyuncusu.
@immutable
class TplPlayer {
  const TplPlayer({
    required this.name,
    this.number = '',
    this.team = '',
    this.teamLogo = '',
  });

  final String name;
  final String number;
  final String team;
  final String teamLogo;
}

/// Genel şablon afişin verisi.
@immutable
class TemplateData {
  const TemplateData({
    required this.leagueName,
    required this.leagueLogo,
    required this.title,
    this.subtitle = '',
    this.primary,
    this.secondary,
    this.sponsors = const [],
    this.match,
    this.player,
    this.picture,
    this.rows = const [],
    this.rowsAway = const [],
    this.stats = const [],
    this.bracket,
  });

  final String leagueName;
  final String leagueLogo;
  final String title;
  final String subtitle;
  final Color? primary;
  final Color? secondary;
  final List<Sponsor> sponsors;
  final MatchCrossData? match;
  final TplPlayer? player;

  /// Penceredeki seçili fotoğraf (oyuncu / takım fotoğrafı).
  final ImageProvider? picture;
  final List<TplRow> rows;
  final List<TplRow> rowsAway;

  /// (değer, birim): ("2", "GOL").
  final List<(String, String)> stats;

  /// Play-Off afişinin ağacı (`playoff` türü).
  final PosterBracket? bracket;

  TemplateData withPicture(ImageProvider? p) => TemplateData(
    leagueName: leagueName,
    leagueLogo: leagueLogo,
    title: title,
    subtitle: subtitle,
    primary: primary,
    secondary: secondary,
    sponsors: sponsors,
    match: match,
    player: player,
    picture: p,
    rows: rows,
    rowsAway: rowsAway,
    stats: stats,
    bracket: bracket,
  );
}

/// Genel şablon afişi: [layout] tasarımdaki yerleşim (`team_result`,
/// `lineup`, `motm`, `player_season`, `suspended`, `poll`).
class TemplatePoster extends StatelessWidget {
  const TemplatePoster({
    super.key,
    required this.template,
    required this.layout,
    required this.data,
  });

  final PosterTemplate template;
  final String layout;
  final TemplateData data;

  @override
  Widget build(BuildContext context) => _TplPoster(
    t: template,
    kind: layout,
    d: _TplData(
      leagueName: data.leagueName,
      leagueLogo: data.leagueLogo,
      title: data.title,
      subtitle: data.subtitle,
      primary: data.primary,
      secondary: data.secondary,
      sponsors: data.sponsors,
      match: data.match,
      more: data,
    ),
  );
}

/// Oyuncu fotoğrafı; yoksa takım arması.
class _TplPicture extends StatelessWidget {
  const _TplPicture({required this.pal, required this.d, required this.radius});

  final _TplPalette pal;
  final TemplateData d;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = d.picture;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: p != null
          ? Image(
              image: p,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            )
          : LayoutBuilder(
              builder: (context, box) {
                final pl = d.player;
                return Center(
                  child: PosterLogo(
                    url: pl?.teamLogo ?? d.leagueLogo,
                    name: pl?.team ?? d.leagueName,
                    size: math.min(box.maxWidth, box.maxHeight) * 0.7,
                    shadow: true,
                  ),
                );
              },
            ),
    );
  }
}

/// Oyuncunun adı (soyadı büyük) ve takımı.
class _TplPlayerName extends StatelessWidget {
  const _TplPlayerName({
    required this.t,
    required this.pal,
    required this.player,
    this.align = TextAlign.center,
  });

  final PosterTemplate t;
  final _TplPalette pal;
  final TplPlayer player;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final parts = player.name.trim().split(RegExp(r'\s+'));
    final last = parts.isEmpty ? '' : parts.last;
    final first = parts.length > 1
        ? parts.sublist(0, parts.length - 1).join(' ')
        : '';
    final cross = switch (align) {
      TextAlign.left => CrossAxisAlignment.start,
      TextAlign.right => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final team = player.team.trim();
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: cross,
          children: [
            if (first.isNotEmpty)
              SizedBox(
                height: h * 0.24,
                width: box.maxWidth,
                child: _FitText(
                  first.trUpper,
                  style: t.style(16, pal.ink.withValues(alpha: 0.85)),
                  maxSize: h * 0.22,
                  align: align,
                ),
              ),
            SizedBox(
              height: h * 0.42,
              width: box.maxWidth,
              child: _FitText(
                [
                  if (player.number.trim().isNotEmpty) player.number.trim(),
                  last.trUpper,
                ].join('  '),
                style: t.style(34, pal.accent).copyWith(letterSpacing: 1),
                maxSize: h * 0.4,
                align: align,
              ),
            ),
            if (team.isNotEmpty)
              SizedBox(
                height: h * 0.22,
                width: box.maxWidth,
                child: Row(
                  mainAxisAlignment: switch (align) {
                    TextAlign.left => MainAxisAlignment.start,
                    TextAlign.right => MainAxisAlignment.end,
                    _ => MainAxisAlignment.center,
                  },
                  children: [
                    if (player.teamLogo.isNotEmpty) ...[
                      PosterLogo(
                        url: player.teamLogo,
                        name: team,
                        size: h * 0.2,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: _FitText(
                        posterTeamName(team).trUpper,
                        style: _cond(
                          12,
                          pal.ink.withValues(alpha: 0.75),
                          w: FontWeight.w700,
                          ls: 1.2,
                        ),
                        maxSize: h * 0.16,
                        align: TextAlign.left,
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

/// Fotoğraf + ad bandı (fotoğrafın alt kısmına biner).
class _TplPlayerZone extends StatelessWidget {
  const _TplPlayerZone({
    required this.t,
    required this.pal,
    required this.d,
    required this.radius,
  });

  final PosterTemplate t;
  final _TplPalette pal;
  final TemplateData d;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final pl = d.player;
    return LayoutBuilder(
      builder: (context, box) {
        final nameH = box.maxHeight * 0.3;
        return Stack(
          children: [
            Positioned.fill(
              bottom: nameH * 0.45,
              child: _TplPicture(pal: pal, d: d, radius: radius),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: nameH * 0.45,
              height: nameH,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [pal.bg.withValues(alpha: 0), pal.bg],
                  ),
                ),
              ),
            ),
            if (pl != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: nameH,
                child: _TplPlayerName(t: t, pal: pal, player: pl),
              ),
          ],
        );
      },
    );
  }
}

/// Satır listesi: satır sayısına göre alçalır, yazı küçülür (alanından
/// taşmaz). [right]: sağa yaslı (kadroda deplasman).
class _TplRows extends StatelessWidget {
  const _TplRows({
    required this.t,
    required this.pal,
    required this.rows,
    this.right = false,
  });

  final PosterTemplate t;
  final _TplPalette pal;
  final List<TplRow> rows;
  final bool right;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final anyImage = rows.any((r) => r.image.trim().isNotEmpty);
    final anyMark = rows.any((r) => r.mark.trim().isNotEmpty);
    final anySub = rows.any((r) => r.sub.trim().isNotEmpty);
    return LayoutBuilder(
      builder: (context, box) {
        final n = rows.length;
        final rowH = math
            .min(anySub ? 52.0 : 40.0, box.maxHeight / n)
            .floorToDouble();
        final font = math.max(
          6.0,
          math.min(16.0, rowH * (anySub ? 0.34 : 0.44)),
        );
        final img = rowH * 0.74;
        Widget row(TplRow r) {
          final align = right ? TextAlign.right : TextAlign.left;
          final texts = Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: right
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: font * 1.2,
                  child: _FitText(
                    r.title.trUpper,
                    style: t.style(font, pal.ink),
                    maxSize: font,
                    minSize: 5,
                    align: align,
                  ),
                ),
                if (r.sub.trim().isNotEmpty)
                  SizedBox(
                    height: font * 0.95,
                    child: _FitText(
                      r.sub.trUpper,
                      style: _cond(
                        font * 0.7,
                        pal.ink.withValues(alpha: 0.7),
                        w: FontWeight.w700,
                        ls: 0.6,
                      ),
                      maxSize: font * 0.72,
                      minSize: 4,
                      align: align,
                    ),
                  ),
              ],
            ),
          );
          final children = <Widget>[
            if (anyMark)
              SizedBox(
                width: font * 2,
                child: Text(
                  r.mark,
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: t.style(font, pal.accent),
                ),
              ),
            if (anyImage) ...[
              ClipOval(
                child: SizedBox.square(
                  dimension: img,
                  child: r.image.trim().isEmpty
                      ? ColoredBox(color: pal.accent.withValues(alpha: 0.18))
                      : Image.network(
                          r.image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: pal.accent.withValues(alpha: 0.18),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
            ] else
              const SizedBox(width: 4),
            texts,
            if (r.value.trim().isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                r.value,
                textScaler: TextScaler.noScaling,
                style: t.style(font * 1.05, pal.accent),
              ),
            ],
            const SizedBox(width: 4),
          ];
          final share = r.share;
          return Container(
            height: rowH,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: pal.accent.withValues(alpha: 0.28),
                  width: 0.6,
                ),
              ),
            ),
            child: Stack(
              children: [
                if (share != null)
                  Positioned.fill(
                    top: rowH * 0.12,
                    bottom: rowH * 0.12,
                    child: FractionallySizedBox(
                      alignment: right
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      widthFactor: share.clamp(0.0, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: pal.accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                Row(children: right ? children.reversed.toList() : children),
              ],
            ),
          );
        }

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [for (final r in rows) row(r)],
        );
      },
    );
  }
}

/// Sayı kutuları: büyük sayı, altında birim.
class _TplStats extends StatelessWidget {
  const _TplStats({required this.t, required this.pal, required this.stats});

  final PosterTemplate t;
  final _TplPalette pal;
  final List<(String, String)> stats;

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final w = box.maxWidth / stats.length;
        return Row(
          children: [
            for (final (i, (v, unit)) in stats.indexed)
              Container(
                width: w,
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(
                          left: BorderSide(
                            color: pal.accent.withValues(alpha: 0.35),
                            width: 0.8,
                          ),
                        ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: h * 0.55,
                      width: w - 8,
                      child: _FitText(
                        v,
                        style: t.style(30, pal.accent),
                        maxSize: h * 0.5,
                      ),
                    ),
                    SizedBox(
                      height: h * 0.25,
                      width: w - 8,
                      child: _FitText(
                        unit.trUpper,
                        style: _cond(
                          11,
                          pal.ink.withValues(alpha: 0.8),
                          w: FontWeight.w700,
                          ls: 1.2,
                        ),
                        maxSize: h * 0.2,
                        maxLines: 2,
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

/// Bir kategorinin afiş penceresindeki tasarımları: turnuva tasarımı
/// (`template`, kategoride seçiliyse) + kodla çizilenler; turnuvanın seçimi
/// uygulanmış, varsayılan başta.
@immutable
class PosterChoices {
  const PosterChoices._(this.keys, this.template, this.initial);

  /// Penceredeki tasarım anahtarları (`template` turnuva tasarımı).
  final List<String> keys;
  final PosterTemplate? template;

  /// Açılışta seçili tasarım.
  final String initial;

  static const tplKey = 'template';

  /// [coded]: kategorinin kodla çizilen tasarımları; [saved]: bu cihazda son
  /// seçilen (turnuva tasarımı ya da varsayılan yoksa açılır).
  static Future<PosterChoices> load(
    String? leagueId,
    PosterCategory cat,
    List<String> coded, {
    String? saved,
  }) async {
    final (tpl, prefs) = await (
      PosterTemplates.forCategory(leagueId, cat),
      PosterDesignPrefs.of(leagueId, cat),
    ).wait;
    final keys = prefs.apply([if (tpl != null) tplKey, ...coded], (k) => k);
    final fallback = tpl != null && keys.contains(tplKey)
        ? tplKey
        : (saved != null && keys.contains(saved) ? saved : keys.first);
    return PosterChoices._(keys, tpl, prefs.initial(keys, fallback, (k) => k));
  }

  /// Yeni (v2) afişler: kodla çizilen tasarım hep ilk ve açılışta seçili,
  /// turnuva tasarımı varsa ikinci sekme; turnuvanın gizleme seçimi
  /// kodlu tasarımı gizleyemez.
  PosterChoices codedFirst(List<String> coded) => PosterChoices._(
    [...coded, if (template != null) tplKey],
    template,
    coded.first,
  );

  /// Seçeneğin adı: turnuva tasarımında tasarımın adı, diğerlerinde [label].
  String labelOf(String key, String Function(String) label) =>
      key == tplKey ? (template?.name ?? 'Turnuva') : label(key);
}
