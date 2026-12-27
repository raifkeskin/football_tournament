part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Biçimli tasarımların (Dalga, Forma, Bölme) genel türleri: Krallık, Takım
// Sonucu, Kadro / Diziliş, Maçın Oyuncusu, Bireysel Sezon, Cezalılar, Anket.
// Çerçeve (başlık, hafta, turnuva logosu, uygulama logosu) ailenin
// gövdesinden; içerik burada, ailenin görünümüyle (Dalga: beyaz kartlar,
// Forma: zemin üstünde çizgili satırlar, Bölme: vurgu kutuları).
// ---------------------------------------------------------------------------

/// Biçimli tasarımın genel türleri.
const kStyledMoreKinds = {
  'king',
  'team_result',
  'lineup',
  'motm',
  'player_season',
  'suspended',
  'poll',
  'playoff',
};

class _StyledMore extends StatelessWidget {
  const _StyledMore({required this.s});

  final _StyledCtx s;

  /// Beyaz kartlı görünüm (Dalga, Çapraz).
  bool get _dalga =>
      s.t.look != 'forma' && s.t.look != 'bolme' && s.t.look != 'hap';
  bool get _bolme => s.t.look == 'bolme';

  /// Hap: yuvarlak uçlu satırlar, mercan vurgu.
  bool get _hap => s.t.look == 'hap';
  double get u => s.u;
  _SPal get p => s.pal;

  /// Satır yazısı: Dalga'da beyaz kart üstünde koyu, diğerlerinde beyaz.
  Color get _ink => _dalga ? p.card : Colors.white;
  Color get _muted => _dalga
      ? p.card.withValues(alpha: 0.62)
      : Colors.white.withValues(alpha: 0.66);
  Color get _line => _dalga
      ? p.card.withValues(alpha: 0.12)
      : Colors.white.withValues(alpha: 0.2);

  /// Sıra numarası rengi.
  Color get _markInk => _dalga ? p.base : p.accent;

  /// Tek maç (Hap ailesinin maç öncesi / maç sonucu): gün bandı, iki takım
  /// + saat / skor, goller.
  Widget _single() {
    final m = s.d.match;
    if (m == null) return const SizedBox.shrink();
    Widget side(PosterTeam t) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        s.logo(t.logo, t.name, 104 * u),
        SizedBox(height: 10 * u),
        SizedBox(
          height: 44 * u,
          child: Align(
            alignment: Alignment.topCenter,
            child: s.fit(
              s.team(t.name),
              s.body(18 * u, _ink, h: 1.05),
              lines: 2,
              align: TextAlign.center,
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        _dayBand(m.dateText, m.pitchText),
        SizedBox(height: 18 * u),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: side(m.home)),
            Padding(
              padding: EdgeInsets.only(top: 30 * u),
              child: Column(
                children: [
                  Text(
                    s.midLabel,
                    textScaler: TextScaler.noScaling,
                    style: s.body(12 * u, p.soft, ls: 2.5 * u),
                  ),
                  SizedBox(height: 6 * u),
                  _chip(s.mid, 36 * u, padX: 14),
                ],
              ),
            ),
            Expanded(child: side(m.away)),
          ],
        ),
        if (s.isResult) ...[
          SizedBox(height: 14 * u),
          Flexible(child: s.scorers(Colors.white, p.accent)),
        ],
        const Spacer(flex: 2),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => switch (s.kind) {
    'match' || 'result' => _single(),
    'king' => _king(),
    'team_result' => _teamResult(),
    'lineup' => _lineup(),
    'motm' || 'player_season' => _player(),
    'poll' => _poll(),
    'playoff' => _bracket(),
    _ => _rowsBox(s.d.more?.rows ?? const []),
  };

  /// Play-Off ağacı ailenin görünümüyle: Dalga / Çapraz beyaz kart, Forma
  /// zemin üstünde sol şeritli satır, Bölme koyu kutu + vurgu üst çizgi,
  /// Hap yuvarlak kutu + mercan.
  Widget _bracket() {
    final b = s.d.more?.bracket;
    if (b == null) return const SizedBox.shrink();
    final forma = s.t.look == 'forma';
    final white = Colors.white;
    final BoxDecoration card;
    BoxDecoration? fin;
    if (_dalga) {
      card = BoxDecoration(
        color: white,
        borderRadius: BorderRadius.circular(12 * u),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 18 * u,
            offset: Offset(0, 6 * u),
          ),
        ],
      );
      fin = card.copyWith(
        border: Border.all(color: p.accent, width: 3 * u),
      );
    } else if (_hap) {
      card = BoxDecoration(
        color: p.l3,
        borderRadius: BorderRadius.circular(22 * u),
      );
      fin = card.copyWith(
        border: Border.all(color: p.accent, width: 2.6 * u),
      );
    } else if (_bolme) {
      card = BoxDecoration(
        color: p.navy,
        border: Border(
          top: BorderSide(color: p.accent, width: 4 * u),
        ),
      );
      fin = BoxDecoration(
        color: p.navy,
        border: Border.all(color: p.accent, width: 3 * u),
      );
    } else {
      // Forma: zemin üstünde yarı saydam satır + sol vurgu şeridi.
      card = BoxDecoration(
        color: white.withValues(alpha: 0.07),
        border: Border(
          left: BorderSide(color: p.accent, width: 5 * u),
        ),
      );
      fin = BoxDecoration(
        color: p.accent.withValues(alpha: 0.16),
        border: Border(
          left: BorderSide(color: p.accent, width: 5 * u),
        ),
      );
    }
    return _PosterBracketView(
      b: b,
      u: u,
      skin: _BracketSkin(
        card: card,
        finalCard: fin,
        ink: _ink,
        muted: _muted,
        divider: _line,
        line: white.withValues(alpha: 0.5),
        lineWin: p.accent,
        accent: p.accent,
        name: (sz, c) => _hap
            ? s.body(sz, c, w: FontWeight.w800, ls: 0.3 * u)
            : s.disp(sz, c, ls: 0.3 * u),
        head: (sz, c) => s.disp(sz, c, ls: 2 * u),
        small: (sz, c) => s.body(sz, c, ls: 0.8 * u),
        headInk: _bolme || _hap ? (_hap ? white : p.navy) : p.accent,
        headBox: _bolme
            ? BoxDecoration(color: p.accent)
            : _hap
            ? BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(999),
              )
            : null,
        seedBg: _dalga ? p.base : p.accent,
        seedInk: _dalga ? white : (_hap ? white : p.navy),
        ok: _dalga ? const Color(0xFF15803D) : const Color(0xFF4ADE80),
        tagInk: _dalga ? const Color(0xFFDC2626) : const Color(0xFFF87171),
        onBg: white,
        onBgMuted: forma || _bolme ? p.soft : white.withValues(alpha: 0.8),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Ortak parçalar
  // -------------------------------------------------------------------------

  /// Dalga'da beyaz kart; diğerlerinde çıplak.
  Widget _panel(Widget child) => !_dalga
      ? child
      : Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16 * u),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 26 * u,
                offset: Offset(0, 10 * u),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        );

  /// Vurgu kutusu (skor, değer, saat).
  Widget _chip(String text, double size, {double padX = 10}) => Container(
    padding: EdgeInsets.fromLTRB(padX * u, size * 0.2, padX * u, size * 0.14),
    decoration: BoxDecoration(
      color: p.accent,
      borderRadius: BorderRadius.circular(_hap ? 999 : (_dalga ? 8 * u : 0)),
    ),
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      textScaler: TextScaler.noScaling,
      style: s.disp(size, _hap ? Colors.white : p.navy),
    ),
  );

  /// Gün bandı (tarih + saha).
  Widget _dayBand(String date, String pitch) {
    if (date.trim().isEmpty && pitch.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: EdgeInsets.fromLTRB(12 * u, 8 * u, 12 * u, 7 * u),
      decoration: BoxDecoration(
        color: p.navy,
        borderRadius: BorderRadius.circular(_hap ? 999 : (_dalga ? 9 * u : 0)),
        border: s.t.look == 'forma'
            ? Border(
                left: BorderSide(color: p.accent, width: 5 * u),
              )
            : null,
      ),
      child: s.dayRow(
        date,
        pitch,
        s.disp(16 * u, Colors.white, ls: 0.6 * u),
        s.body(15 * u, p.accent, ls: 0.6 * u),
      ),
    );
  }

  /// Fotoğraf; yoksa takım arması (soluk zeminde).
  Widget _photo({
    ImageProvider? image,
    String url = '',
    String logo = '',
    String name = '',
    required double w,
    required double h,
  }) {
    final src = url.trim();
    final Widget fill = image != null
        ? Image(
            image: image,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          )
        : src.isNotEmpty
        ? Image.network(
            src,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          )
        : Center(child: s.logo(logo, name, math.min(w, h) * 0.6));
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(
          _hap ? 22 * u : (_dalga ? 16 * u : 0),
        ),
        border: _hap
            ? null
            : _dalga
            ? Border.all(color: Colors.white, width: 4 * u)
            : Border(
                bottom: BorderSide(color: p.accent, width: 6 * u),
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: fill,
    );
  }

  /// Sığmazsa bütünüyle küçülür; dikeyde ortalı.
  Widget _fitBox(Widget child) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: SizedBox(width: box.maxWidth, child: child),
    ),
  );

  /// "Ali Can Yılmaz" → ("Ali Can", "YILMAZ").
  (String, String) _split(String name) {
    final w = name.trim().split(RegExp(r'\s+'));
    if (w.length < 2) return ('', name.trim().trUpper);
    return (w.sublist(0, w.length - 1).join(' '), w.last.trUpper);
  }

  /// Ad (küçük) + soyad (iri) + takım satırı; zemin üstünde.
  Widget _nameBlock({
    required String name,
    String number = '',
    String team = '',
    String teamLogo = '',
    double big = 46,
    Widget? extra,
  }) {
    final (first, last) = _split(name);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (number.trim().isNotEmpty) ...[
          Text(
            number.trim(),
            textScaler: TextScaler.noScaling,
            style: s.disp(30 * u, p.accent),
          ),
          SizedBox(height: 4 * u),
        ],
        if (first.isNotEmpty)
          s.fit(first.trUpper, s.body(20 * u, Colors.white, ls: 0.6 * u)),
        // Soyad tek kelime: bölünmez, sığmazsa küçülür.
        s.fit(last, s.disp(big * u, Colors.white, h: 1.05)),
        if (team.trim().isNotEmpty) ...[
          SizedBox(height: 10 * u),
          Row(
            children: [
              s.logo(teamLogo, team, 28 * u),
              SizedBox(width: 8 * u),
              Expanded(
                child: s.fit(
                  s.team(team),
                  s.body(15 * u, p.soft, w: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
        ?extra,
      ],
    );
  }

  /// Sayı kutuları (GOL 2 · ASİST 1 …).
  Widget _stats(List<(String, String)> stats, {double h = 88}) {
    if (stats.isEmpty) return const SizedBox.shrink();
    Widget box((String, String) x) {
      final (v, unit) = x;
      final valueInk = _hap
          ? p.accent
          : (_dalga ? p.base : (_bolme ? p.navy : p.accent));
      final unitInk = _dalga
          ? p.card.withValues(alpha: 0.7)
          : (_bolme ? p.navy : Colors.white.withValues(alpha: 0.8));
      return Container(
        height: h * u,
        padding: EdgeInsets.symmetric(horizontal: 6 * u),
        decoration: BoxDecoration(
          color: _hap
              ? Colors.white.withValues(alpha: 0.08)
              : (_dalga ? Colors.white : (_bolme ? p.accent : p.navy)),
          borderRadius: BorderRadius.circular(
            _hap ? 22 * u : (_dalga ? 12 * u : 0),
          ),
          border: s.t.look == 'forma'
              ? Border(
                  top: BorderSide(color: p.accent, width: 4 * u),
                )
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  v,
                  textScaler: TextScaler.noScaling,
                  style: s.disp(38 * u, valueInk),
                ),
              ),
            ),
            SizedBox(height: 4 * u),
            s.fit(
              unit.trUpper,
              s.body(12 * u, unitInk, ls: 1.2 * u),
              align: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        for (final (i, x) in stats.take(4).indexed) ...[
          if (i > 0) SizedBox(width: 10 * u),
          Expanded(child: box(x)),
        ],
      ],
    );
  }

  /// Satır listesi (cezalı, anket seçeneği, krallıkta 2. ve sonrası).
  /// Satır çoksa alçalır; hikâyede biraz büyür.
  Widget _rows(List<TplRow> rows, {bool bars = false}) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final anyImage = rows.any((r) => r.image.trim().isNotEmpty);
    final anyMark = rows.any((r) => r.mark.trim().isNotEmpty);
    final anySub = rows.any((r) => r.sub.trim().isNotEmpty);
    return LayoutBuilder(
      builder: (context, box) {
        // Satır çoksa alt satır (takım, neden) kalkar, satır alçalır.
        var natural = bars ? 62.0 : (anySub ? 54.0 : 44.0);
        var k = _shrink(rows.length * natural, box.maxHeight, u, max: s.grow);
        final compact = anySub && !bars && k < 0.75;
        if (compact) {
          natural = 40;
          k = _shrink(rows.length * natural, box.maxHeight, u, max: s.grow);
        }
        final rowH = natural * u * k;
        Widget row(int i, TplRow r) {
          final texts = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              s.fit(
                r.title.trUpper,
                s.body(17 * u * k, _ink, w: FontWeight.w700),
              ),
              if (!compact && r.sub.trim().isNotEmpty) ...[
                SizedBox(height: 2 * u * k),
                s.fit(
                  r.sub.trUpper,
                  s.body(12.5 * u * k, _muted, w: FontWeight.w600),
                ),
              ],
              if (bars && r.share != null) ...[
                SizedBox(height: 5 * u * k),
                ClipRRect(
                  borderRadius: BorderRadius.circular(_dalga ? 4 * u : 0),
                  child: SizedBox(
                    height: 6 * u * k,
                    child: Stack(
                      children: [
                        Positioned.fill(child: ColoredBox(color: _line)),
                        FractionallySizedBox(
                          widthFactor: r.share!.clamp(0.0, 1.0),
                          child: ColoredBox(color: _dalga ? p.base : p.accent),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
          return Container(
            height: rowH,
            padding: EdgeInsets.symmetric(
              horizontal: (_dalga || _hap ? 14 : 2) * u,
            ),
            decoration: BoxDecoration(
              color: _hap
                  ? Colors.white.withValues(alpha: i.isEven ? 0.09 : 0.05)
                  : (_dalga && i.isOdd
                        ? Color.lerp(Colors.white, p.base, 0.06)
                        : null),
              borderRadius: _hap ? BorderRadius.circular(rowH / 2) : null,
              border: _dalga || _hap
                  ? null
                  : Border(
                      bottom: BorderSide(color: _line, width: 1 * u),
                    ),
            ),
            child: Row(
              children: [
                if (anyMark)
                  SizedBox(
                    width: 30 * u,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        r.mark,
                        maxLines: 1,
                        softWrap: false,
                        textScaler: TextScaler.noScaling,
                        style: s.disp(22 * u * k, _markInk),
                      ),
                    ),
                  ),
                if (anyMark) SizedBox(width: 6 * u),
                if (anyImage) ...[
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 40 * u * k,
                      child: r.image.trim().isEmpty
                          ? ColoredBox(color: _line)
                          : Image.network(
                              r.image.trim(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  ColoredBox(color: _line),
                            ),
                    ),
                  ),
                  SizedBox(width: 10 * u),
                ],
                Expanded(child: texts),
                if (r.value.trim().isNotEmpty) ...[
                  SizedBox(width: 10 * u),
                  _chip(r.value.trim(), 18 * u * k, padX: 8),
                ],
              ],
            ),
          );
        }

        return _fitList(
          box,
          _panel(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final (i, r) in rows.indexed) row(i, r)],
            ),
          ),
        );
      },
    );
  }

  Widget _rowsBox(List<TplRow> rows) =>
      Align(alignment: Alignment.topCenter, child: _rows(rows));

  // -------------------------------------------------------------------------
  // Türler
  // -------------------------------------------------------------------------

  /// Maçın Oyuncusu / Bireysel Sezon: fotoğraf + ad + sayılar.
  Widget _player() {
    final x = s.d.more;
    final pl = x?.player;
    if (x == null || pl == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final statsH = x.stats.isEmpty ? 0.0 : 88 * u + 18 * u;
        final heroH = math.max(
          120 * u,
          math.min(box.maxHeight - statsH, 330 * u * s.grow),
        );
        final photoW = math.min(box.maxWidth * 0.44, heroH * 0.82);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Spacer(),
            SizedBox(
              height: heroH,
              child: Row(
                children: [
                  _photo(
                    image: x.picture,
                    logo: pl.teamLogo,
                    name: pl.team,
                    w: photoW,
                    h: heroH,
                  ),
                  SizedBox(width: 18 * u),
                  Expanded(
                    child: _fitBox(
                      _nameBlock(
                        name: pl.name,
                        number: pl.number,
                        team: pl.team,
                        teamLogo: pl.teamLogo,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (x.stats.isNotEmpty) ...[
              SizedBox(height: 18 * u),
              _stats(x.stats),
            ],
            const Spacer(),
          ],
        );
      },
    );
  }

  /// Takım sonucu: iki takım + skor, maçın oyuncusu, takımın sayıları.
  Widget _teamResult() {
    final x = s.d.more;
    final m = s.d.match ?? x?.match;
    if (m == null) return const SizedBox.shrink();
    Widget side(PosterTeam t) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        s.logo(t.logo, t.name, 96 * u),
        SizedBox(height: 10 * u),
        SizedBox(
          height: 42 * u,
          child: Align(
            alignment: Alignment.topCenter,
            child: s.fit(
              s.team(t.name),
              s.body(17 * u, _ink, h: 1.05),
              lines: 2,
              align: TextAlign.center,
            ),
          ),
        ),
      ],
    );
    final score = Padding(
      padding: EdgeInsets.symmetric(vertical: 18 * u, horizontal: 12 * u),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: side(m.home)),
          Padding(
            padding: EdgeInsets.only(top: 26 * u),
            child: _chip(s.mid, 40 * u, padX: 12),
          ),
          Expanded(child: side(m.away)),
        ],
      ),
    );
    const motmPrefix = 'MAÇIN OYUNCUSU:';
    final info = m.dateText.trim();
    final motm = info.startsWith(motmPrefix)
        ? info.substring(motmPrefix.length).trim()
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        _panel(score),
        if (motm.isNotEmpty) ...[
          SizedBox(height: 16 * u),
          Row(
            children: [
              Container(
                color: p.navy,
                padding: EdgeInsets.fromLTRB(10 * u, 7 * u, 10 * u, 6 * u),
                child: Text(
                  'MAÇIN OYUNCUSU',
                  textScaler: TextScaler.noScaling,
                  style: s.body(12 * u, p.accent, ls: 1.5 * u),
                ),
              ),
              SizedBox(width: 12 * u),
              Expanded(
                child: s.fit(motm.trUpper, s.disp(22 * u, Colors.white)),
              ),
            ],
          ),
        ],
        if (x != null && x.stats.isNotEmpty) ...[
          SizedBox(height: 16 * u),
          _stats(x.stats, h: 80),
        ],
        const Spacer(flex: 2),
      ],
    );
  }

  /// Maç kadroları: iki takım başlığı, gün bandı, iki sütun ilk 11.
  Widget _lineup() {
    final x = s.d.more;
    final m = s.d.match ?? x?.match;
    if (x == null || m == null) return const SizedBox.shrink();
    Widget head(PosterTeam t, bool right) {
      final name = Expanded(
        child: s.fit(
          s.team(t.name),
          s.body(16 * u, _ink, h: 1.05),
          lines: 2,
          align: right ? TextAlign.right : TextAlign.left,
        ),
      );
      final logo = s.logo(t.logo, t.name, 44 * u);
      return Expanded(
        child: Row(
          children: right
              ? [name, SizedBox(width: 8 * u), logo]
              : [logo, SizedBox(width: 8 * u), name],
        ),
      );
    }

    final top = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: (_dalga ? 12 : 0) * u,
        vertical: (_dalga ? 10 : 0) * u,
      ),
      child: Row(
        children: [
          head(m.home, true),
          SizedBox(width: 10 * u),
          _chip(s.mid, 22 * u, padX: 8),
          SizedBox(width: 10 * u),
          head(m.away, false),
        ],
      ),
    );
    final n = math.max(1, math.max(x.rows.length, x.rowsAway.length));
    Widget col(List<TplRow> rows) => LayoutBuilder(
      builder: (context, box) {
        final rowH = math.min(36 * u * s.grow, box.maxHeight / n);
        final k = rowH / (36 * u);
        return _fitList(
          box,
          _panel(
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, r) in rows.indexed)
                  Container(
                    height: rowH,
                    padding: EdgeInsets.symmetric(
                      horizontal: (_dalga || _hap ? 8 : 0) * u,
                    ),
                    decoration: BoxDecoration(
                      color: _hap
                          ? Colors.white.withValues(
                              alpha: i.isEven ? 0.09 : 0.05,
                            )
                          : (_dalga && i.isOdd
                                ? Color.lerp(Colors.white, p.base, 0.06)
                                : null),
                      borderRadius: _hap
                          ? BorderRadius.circular(rowH / 2)
                          : null,
                      border: _dalga || _hap
                          ? null
                          : Border(
                              bottom: BorderSide(color: _line, width: 1 * u),
                            ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28 * u,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              r.mark,
                              maxLines: 1,
                              softWrap: false,
                              textScaler: TextScaler.noScaling,
                              style: s.disp(17 * u * k, _markInk),
                            ),
                          ),
                        ),
                        SizedBox(width: 6 * u),
                        Expanded(
                          child: s.fit(
                            r.title.trUpper,
                            s.body(17 * u * k, _ink, w: FontWeight.w600),
                          ),
                        ),
                        if (r.value.trim().isNotEmpty) ...[
                          SizedBox(width: 4 * u),
                          _chip(r.value.trim(), 12 * u * k, padX: 4),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(top),
        // Bölme'de gün bandı başlık şeridinin altında zaten var.
        if (!_bolme) ...[
          SizedBox(height: 10 * u),
          _dayBand(m.dateText, m.pitchText),
        ],
        SizedBox(height: 12 * u),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: col(x.rows)),
              SizedBox(width: 12 * u),
              Expanded(child: col(x.rowsAway)),
            ],
          ),
        ),
      ],
    );
  }

  /// Anket: soru + yüzdeli satırlar.
  Widget _poll() {
    final x = s.d.more;
    if (x == null) return const SizedBox.shrink();
    final q = s.sub.season;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (q.isNotEmpty) ...[
          s.fit(q, s.body(19 * u, Colors.white, w: FontWeight.w700), lines: 2),
          SizedBox(height: 14 * u),
        ],
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: _rows(x.rows, bars: true),
          ),
        ),
      ],
    );
  }

  /// Krallık: lider büyük (fotoğraf + ad + sayı), diğerleri satır.
  Widget _king() {
    final king = s.d.king;
    if (king == null || king.rows.isEmpty) return const SizedBox.shrink();
    final lead = king.rows.first;
    final unit = king.unit.trim().trUpper;
    final rest = [
      for (final r in king.rows.skip(1))
        TplRow(
          mark: '${r.rank}.',
          title: r.name,
          sub: posterTeamName(r.team),
          value: unit.isEmpty ? '${r.value}' : '${r.value} $unit',
          image: PosterConsent.of(r.photoUrl).trim().isNotEmpty
              ? PosterConsent.of(r.photoUrl)
              : r.teamLogo,
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final leadH = rest.isEmpty
            ? math.min(box.maxHeight, 320 * u * s.grow)
            : math.min(
                box.maxHeight * (rest.length > 5 ? 0.36 : 0.44),
                230 * u * s.grow,
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: leadH,
              child: Row(
                children: [
                  _photo(
                    url: PosterConsent.of(lead.photoUrl),
                    logo: lead.teamLogo,
                    name: lead.team,
                    w: leadH * 0.78,
                    h: leadH,
                  ),
                  SizedBox(width: 16 * u),
                  Expanded(
                    child: _fitBox(
                      _nameBlock(
                        name: lead.name,
                        team: lead.team,
                        teamLogo: lead.teamLogo,
                        big: 40,
                        extra: Padding(
                          padding: EdgeInsets.only(top: 10 * u),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _chip('${lead.value}', 44 * u, padX: 12),
                              if (unit.isNotEmpty) ...[
                                SizedBox(width: 10 * u),
                                Flexible(
                                  child: Padding(
                                    padding: EdgeInsets.only(bottom: 6 * u),
                                    child: s.fit(
                                      unit,
                                      s.body(18 * u, Colors.white, ls: 1.5 * u),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (rest.isNotEmpty) ...[
              SizedBox(height: 16 * u),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _rows(rest),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
