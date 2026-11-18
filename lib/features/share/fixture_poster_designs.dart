part of 'standings_poster_designs.dart';

// ---------------------------------------------------------------------------
// Fikstür afişi: Çapraz ve Hap (puan durumu tasarımlarının çerçevesi)
// ---------------------------------------------------------------------------

/// Yeni fikstür afişlerinin verisi.
class FixturePosterData {
  const FixturePosterData({
    required this.leagueName,
    required this.leagueLogo,
    required this.subtitle,
    required this.results,
    required this.days,
    this.byes = const [],
    this.primary,
    this.secondary,
    this.sponsors = const [],
  });

  final String leagueName;
  final String leagueLogo;

  /// "2026 Sezonu · 5. Hafta" (büyük harfe afiş çevirir).
  final String subtitle;

  /// Haftanın bütün maçları bitti: başlık "MAÇ SONUÇLARI".
  final bool results;

  /// Gün (+ saha) bazında maçlar; [PosterDay.dateText] "21 Kasım Cumartesi".
  final List<PosterDay> days;
  final List<PosterTeam> byes;
  final Color? primary;
  final Color? secondary;
  final List<Sponsor> sponsors;

  FixturePosterData withSponsors(List<Sponsor> list) => FixturePosterData(
    leagueName: leagueName,
    leagueLogo: leagueLogo,
    subtitle: subtitle,
    results: results,
    days: days,
    byes: byes,
    primary: primary,
    secondary: secondary,
    sponsors: list,
  );

  String get title => results ? 'MAÇ\nSONUÇLARI' : 'HAFTANIN\nMAÇLARI';

  int get matchCount => days.fold(0, (n, d) => n + d.matches.length);
}

/// Fikstür ölçüleri. Maçlar sığmazsa genişlik aynı kalır, satırlar alçalır.
class _FixtureSpec {
  const _FixtureSpec({
    required this.dayH,
    required this.rowH,
    required this.gap,
    required this.dayGap,
    required this.mid,
    required this.logo,
    required this.fontSize,
    required this.midSize,
    required this.daySize,
  });

  final double dayH;
  final double rowH;
  final double gap;
  final double dayGap;
  final double mid;
  final double logo;
  final double fontSize;
  final double midSize;
  final double daySize;

  double get byeH => math.max(dayH, logo) + 6;

  double heightFor(FixturePosterData d) {
    if (d.days.isEmpty) return 0;
    return d.days.length * dayH +
        (d.days.length - 1) * dayGap +
        d.matchCount * (rowH + gap) +
        (d.byes.isEmpty ? 0 : dayGap + byeH);
  }

  _FixtureSpec fitTo(double maxH, FixturePosterData d) {
    if (heightFor(d) <= maxH) return this;
    var out = this;
    for (var h = rowH - 1; h >= 14; h--) {
      out = _FixtureSpec(
        dayH: math.max(14, math.min(dayH, (h * 0.62).roundToDouble())),
        rowH: h,
        gap: math.max(2, (h * 0.12).roundToDouble()),
        dayGap: math.max(4, math.min(dayGap, (h * 0.25).roundToDouble())),
        mid: mid,
        logo: math.min(logo, h - 6),
        fontSize: math.min(fontSize, math.max(8, h * 0.42)),
        midSize: math.min(midSize, math.max(9, h * 0.48)),
        daySize: math.min(daySize, math.max(8, h * 0.4)),
      );
      if (out.heightFor(d) <= maxH) break;
    }
    return out;
  }
}

/// Fikstür gövdesi (iki tasarım için): gün başlıkları, maç satırları ve
/// bay geçen takımlar. Takım adları hepsi aynı puntoda.
class _FixtureBody extends StatelessWidget {
  const _FixtureBody({
    required this.data,
    required this.spec,
    required this.width,
    required this.pill,
    this.pal,
  });

  final FixturePosterData data;
  final _FixtureSpec spec;
  final double width;
  final bool pill;

  /// Çapraz renkleri (Hap'ta null).
  final _CrossPalette? pal;

  @override
  Widget build(BuildContext context) {
    final s = spec;
    final ink = pill ? _kPlum : pal!.ink;
    // Yan: [kenar][logo][6][ad] + orta kutu; Hap'ta orta hap iki yana biner.
    final sidePad = pill ? 10.0 + 20.0 : 8.0 + 8.0;
    final nameMax = (width - s.mid) / 2 - sidePad - s.logo - 6;
    final names = [
      for (final d in data.days)
        for (final m in d.matches) ...[
          posterTeamName(m.homeName).trUpper,
          posterTeamName(m.awayName).trUpper,
        ],
    ];
    final nameSize = _uniformNameSize(
      names,
      _rubik(s.fontSize, ink, FontWeight.w600),
      nameMax,
    );
    final nameStyle = _rubik(nameSize, ink, FontWeight.w600);

    final children = <Widget>[];
    for (var k = 0; k < data.days.length; k++) {
      final day = data.days[k];
      if (k > 0) children.add(SizedBox(height: s.dayGap));
      children.add(_dayHeader(day));
      for (final m in day.matches) {
        children.add(SizedBox(height: s.gap));
        children.add(_matchRow(m, nameStyle));
      }
    }
    if (data.byes.isNotEmpty) {
      children.add(SizedBox(height: s.dayGap));
      children.add(_byeRow());
    }
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _dayHeader(PosterDay day) {
    final s = spec;
    final date = Text(
      day.dateText.trUpper,
      maxLines: 1,
      style: pill
          ? _rubik(s.daySize, const Color(0xFFFF7D74), FontWeight.w800, ls: 1.2)
          : GoogleFonts.russoOne(
              fontSize: s.daySize,
              color: Colors.white,
              letterSpacing: 0.8,
              height: 1,
            ),
    );
    final pitch = day.pitchText.trim().isEmpty
        ? null
        : Text(
            day.pitchText.trUpper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: _rubik(
              s.daySize - 1.5,
              pill ? Colors.white.withValues(alpha: 0.8) : pal!.sub,
              pill ? FontWeight.w600 : FontWeight.w700,
              ls: 0.4,
            ),
          );
    return Container(
      height: s.dayH,
      padding: EdgeInsets.symmetric(horizontal: pill ? 6 : 10),
      decoration: pill
          ? null
          : BoxDecoration(
              color: pal!.head,
              borderRadius: BorderRadius.circular(8),
            ),
      child: Row(
        children: [
          date,
          if (pitch != null) ...[
            const SizedBox(width: 8),
            Expanded(child: pitch),
          ],
        ],
      ),
    );
  }

  Widget _side(String name, String logo, bool home, TextStyle style) {
    final s = spec;
    final text = Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: home ? Alignment.centerRight : Alignment.centerLeft,
        child: Text(posterTeamName(name).trUpper, maxLines: 1, style: style),
      ),
    );
    final img = PosterLogo(url: logo, name: name, size: s.logo);
    return Padding(
      padding: pill
          ? EdgeInsets.only(left: home ? 10 : 20, right: home ? 20 : 10)
          : const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisAlignment: home
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: home
            ? [text, const SizedBox(width: 6), img]
            : [img, const SizedBox(width: 6), text],
      ),
    );
  }

  Widget _matchRow(PosterMatch m, TextStyle nameStyle) {
    final s = spec;
    final mid = m.postponed ? 'ERT.' : (m.score ?? m.time);
    final midSize = m.postponed ? s.midSize - 2 : s.midSize;
    final home = _side(m.homeName, m.homeLogo, true, nameStyle);
    final away = _side(m.awayName, m.awayLogo, false, nameStyle);
    if (!pill) {
      final bg = m.postponed
          ? const Color(0xFF6B6F7A)
          : m.score != null
          ? pal!.g2
          : pal!.head;
      return Container(
        height: s.rowH,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(7),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(child: home),
            Container(
              width: s.mid,
              color: bg,
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mid,
                  maxLines: 1,
                  style: GoogleFonts.russoOne(
                    fontSize: midSize,
                    color: Colors.white,
                    letterSpacing: 0.5,
                    height: 1,
                  ),
                ),
              ),
            ),
            Expanded(child: away),
          ],
        ),
      );
    }
    return Container(
      height: s.rowH,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              children: [
                Expanded(child: home),
                SizedBox(width: s.mid - 28),
                Expanded(child: away),
              ],
            ),
          ),
          Center(
            child: Container(
              width: s.mid,
              height: s.rowH,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: m.postponed ? const Color(0xFF8A8FA8) : _kCoral,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  mid,
                  maxLines: 1,
                  style: _rubik(midSize, Colors.white, FontWeight.w800),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _byeRow() {
    final s = spec;
    final label = Text(
      'BAY',
      style: _rubik(
        s.daySize,
        pill ? const Color(0xFFFF7D74) : pal!.sub,
        FontWeight.w800,
        ls: 1,
      ),
    );
    final teams = [
      for (final b in data.byes)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PosterLogo(url: b.logo, name: b.name, size: s.logo - 4),
            const SizedBox(width: 6),
            Text(
              posterTeamName(b.name).trUpper,
              maxLines: 1,
              style: _rubik(
                s.daySize,
                pill ? _kPlum : Colors.white,
                FontWeight.w700,
                ls: 0.5,
              ),
            ),
          ],
        ),
    ];
    final Widget content;
    if (pill) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          label,
          for (final t in teams) ...[
            const SizedBox(width: 7),
            Container(
              padding: const EdgeInsets.fromLTRB(4, 3, 12, 3),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
              ),
              child: t,
            ),
          ],
        ],
      );
    } else {
      content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            label,
            for (final t in teams) ...[const SizedBox(width: 7), t],
          ],
        ),
      );
    }
    return SizedBox(
      height: s.byeH,
      child: Center(
        child: FittedBox(fit: BoxFit.scaleDown, child: content),
      ),
    );
  }
}

/// Yeni fikstür afişi: Çapraz (turnuva renginden şeritler, beyaz kart maçlar).
class FixtureCrossPoster extends StatelessWidget {
  const FixtureCrossPoster({super.key, required this.data});

  final FixturePosterData data;

  _FixtureSpec _spec(PosterStyle st) => _FixtureSpec(
    dayH: st.pick(24, 18),
    rowH: st.pick(40, 28),
    gap: st.pick(6, 4),
    dayGap: st.pick(12, 8),
    mid: st.pick(66, 56),
    logo: st.pick(22, 16),
    fontSize: st.pick(13, 10.5),
    midSize: st.pick(15, 12),
    daySize: st.pick(11.5, 9.5),
  );

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final pal = _CrossPalette.of(data.primary, data.secondary);
    final sp = _SponsorMetrics(st, data.sponsors, pill: false);
    // Başlık "SONUÇLARI" Orbitron'dan geniş (Russo One): biraz küçük.
    const titleScale = 0.95;
    final lv = _crossLevel(
      st,
      sp,
      (_) => _spec(st).heightFor(data),
      titleScale: titleScale,
    );
    return _crossShell(
      st: st,
      pal: pal,
      lv: lv,
      sp: sp,
      header: _crossHeader(
        st,
        pal,
        lv,
        title: data.title,
        titleStyle: GoogleFonts.russoOne(
          color: Colors.white,
          letterSpacing: 1,
          height: 0.98,
        ),
        titleScale: titleScale,
        subtitle: data.subtitle,
        leagueLogo: data.leagueLogo,
        leagueName: data.leagueName,
      ),
      body: (box) => _FixtureBody(
        data: data,
        spec: _spec(st).fitTo(box.maxHeight, data),
        width: box.maxWidth,
        pill: false,
        pal: pal,
      ),
    );
  }
}

/// Yeni fikstür afişi: Hap (lacivert zemin, hap biçimli maç satırları).
class FixturePillPoster extends StatelessWidget {
  const FixturePillPoster({super.key, required this.data});

  final FixturePosterData data;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final spec = _FixtureSpec(
      dayH: st.pick(22, 17),
      rowH: st.pick(40, 28),
      gap: st.pick(7, 4),
      dayGap: st.pick(12, 8),
      mid: st.pick(70, 60),
      logo: st.pick(22, 16),
      fontSize: st.pick(13, 10.5),
      midSize: st.pick(15, 12),
      daySize: st.pick(12, 10),
    );
    return _pillShell(
      context,
      st: st,
      title: data.title,
      titleSize: 34,
      subtitle: data.subtitle,
      leagueLogo: data.leagueLogo,
      leagueName: data.leagueName,
      sp: _SponsorMetrics(st, data.sponsors, pill: true),
      body: (box) => _FixtureBody(
        data: data,
        spec: spec.fitTo(box.maxHeight, data),
        width: box.maxWidth,
        pill: true,
      ),
    );
  }
}
