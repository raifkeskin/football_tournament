import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/error_reporter.dart';
import '../../core/services/instagram_share.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../match/utils/poster_scorers.dart';
import '../sponsors/sponsor.dart';
import '../tournament/models/league_extras.dart';
import '../../core/services/share_log.dart';
import 'fixture_poster.dart';
import 'match_result_poster.dart' show MatchResultPoster, PosterScorer;
import 'poster_design_prefs.dart';
import 'poster_background.dart';
import 'poster_share.dart' show PosterControlRow;
import 'standings_poster_designs.dart';
import 'standings_poster_picker.dart' show PosterSponsorField;

/// Instagram çoklu gönderisinde en çok görsel (Instagram sınırı).
const _kMaxImages = 10;

/// Hafta özeti haberinin Instagram çoklu gönderisi: 1. sayfa haftanın
/// sonuçları (Çapraz fikstür afişi, ertelenen / iptal maçlar "ERT." /
/// "İPT."), ardından biten her maçın Çapraz sonuç afişi (skor + gol
/// atanlar). Hepsi gönderi boyutunda (4:5). En çok 10 sayfa: 9'dan fazla
/// maçta ilk 9 maç seçili gelir, sayfadaki işaretle değiştirilir.
/// Açıklama [caption] (haber metni) panoya kopyalanır.
Future<void> showWeekResultsCarousel(
  BuildContext context, {
  required NewsItem news,
  required String caption,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _WeekCarouselDialog(news: news, caption: caption),
  );
}

class _Data {
  const _Data({
    required this.week,
    required this.matches,
    required this.sponsors,
    required this.images,
    required this.weekNo,
    required this.classicSubtitle,
    this.listDesign = 'cross',
    this.listTpl,
    this.matchDesign = 'cross',
    this.matchTpl,
  });

  final FixturePosterData week;
  final int weekNo;

  /// Klasik sonuç afişinin alt başlığı (sezon · bölge).
  final String classicSubtitle;

  /// Turnuvanın Haftanın Sonuçları / Maç Sonucu tasarımı (Afiş Yönetimi):
  /// 'template' (sunucu tasarımı, [listTpl] / [matchTpl]), 'classic',
  /// 'cross', 'pill'.
  final String listDesign;
  final PosterTemplate? listTpl;
  final String matchDesign;
  final PosterTemplate? matchTpl;

  /// Çapraz dışındaki tasarımlar gönderi oranında (4:5) çizilir.
  bool get crossOnly => listDesign == 'cross' && matchDesign == 'cross';

  /// Sonuç sayfası (haftanın sonuçları).
  Widget weekPoster(FixturePosterData w) => switch (listDesign) {
    'template' when listTpl != null => TemplateListPoster(
      template: listTpl!,
      data: w,
    ),
    'pill' => FixturePillPoster(data: w),
    'classic' => FixturePoster(
      leagueName: w.leagueName,
      leagueLogo: w.leagueLogo,
      subtitle: classicSubtitle,
      weekText: '$weekNo. Hafta Maç Sonuçları',
      days: w.days,
      byes: w.byes,
      sponsors: w.sponsors,
    ),
    _ => FixtureCrossPoster(data: w),
  };

  /// Maçın sonuç afişi.
  Widget matchPoster(MatchCrossData m) => switch (matchDesign) {
    'template' when matchTpl != null => TemplateMatchPoster(
      template: matchTpl!,
      data: m,
    ),
    'classic' => MatchResultPoster(
      leagueName: m.leagueName,
      leagueLogo: m.leagueLogo,
      subtitle: classicSubtitle,
      week: m.week,
      homeName: m.home.name,
      homeLogo: m.home.logo,
      awayName: m.away.name,
      awayLogo: m.away.logo,
      homeScore: m.homeScore ?? 0,
      awayScore: m.awayScore ?? 0,
      homeScorers: m.homeScorers,
      awayScorers: m.awayScorers,
      sponsors: m.sponsors,
    ),
    _ => MatchCrossPoster(data: m),
  };

  /// Biten maçlar (sayfa sırası), maç kimliğiyle.
  final List<(String, MatchCrossData)> matches;
  final List<Sponsor> sponsors;

  /// Çizimden önce yüklenecek resimler.
  final List<String> images;
}

Color? _hex(Object? v) {
  final s = (v ?? '').toString().trim().replaceFirst('#', '');
  if (s.length != 6) return null;
  final n = int.tryParse(s, radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

String _longDate(Object? ymd) {
  final d = DateTime.tryParse((ymd ?? '').toString().trim());
  return d == null ? '' : DateFormat('d MMMM EEEE', 'tr_TR').format(d);
}

String _time(Object? raw) {
  final t = (raw ?? '').toString().trim();
  if (t.isEmpty) return '--.--';
  return (t.length >= 5 ? t.substring(0, 5) : t).replaceAll(':', '.');
}

Future<_Data> _load(NewsItem n) async {
  final db = Supabase.instance.client;
  final week = n.week ?? (n.autoData?['week'] as num?)?.toInt();
  if (week == null || n.seasonId.isEmpty) {
    throw Exception('Haftanın bilgisi yok.');
  }
  final designF = _designs(n.tournamentId);
  final (league, season, groups, rows, sponsors) = await (
    db
        .from('leagues')
        .select('name, logo_url, theme_primary, theme_secondary')
        .eq('id', n.tournamentId)
        .maybeSingle(),
    db.from('seasons').select('name').eq('id', n.seasonId).maybeSingle(),
    db.from('groups').select('id, name, region_id').eq('season_id', n.seasonId),
    db
        .from('matches')
        .select(
          'id, group_id, match_date, match_time, pitch_id, status, '
          'home_team_id, away_team_id, home_score, away_score, '
          'abandon_decision, abandoned_minute',
        )
        .eq('season_id', n.seasonId)
        .eq('week', week)
        .isFilter('deleted_at', null)
        .inFilter('status', ['finished', 'postponed', 'cancelled'])
        .order('match_date')
        .order('match_time'),
    (() async {
      try {
        return (await SponsorFeed.cached(n.tournamentId) ??
                await SponsorFeed.fetch(n.tournamentId))
            .sponsors;
      } catch (_) {
        return const <Sponsor>[];
      }
    })(),
  ).wait;

  final region = (n.regionId ?? '').trim();
  final groupName = <String, String>{};
  final groupRegion = <String, String>{};
  for (final g in groups) {
    final id = (g['id'] ?? '').toString();
    groupName[id] = (g['name'] ?? '').toString().trim();
    groupRegion[id] = (g['region_id'] ?? '').toString();
  }
  final matches = [
    for (final r in rows)
      if (region.isEmpty ||
          groupRegion[(r['group_id'] ?? '').toString()] == region)
        r,
  ];
  if (!matches.any((m) => m['status'] == 'finished')) {
    throw Exception('Haftada biten maç yok.');
  }

  final teamIds = {
    for (final m in matches) ...[
      (m['home_team_id'] ?? '').toString(),
      (m['away_team_id'] ?? '').toString(),
    ],
  }..remove('');
  final pitchIds = {for (final m in matches) (m['pitch_id'] ?? '').toString()}
    ..remove('');
  final finished = [
    for (final m in matches)
      if (m['status'] == 'finished') m,
  ];
  final (teams, pitches, scorers) = await (
    teamIds.isEmpty
        ? Future.value(const <Map<String, dynamic>>[])
        : db
              .from('teams')
              .select('id, name, logo_url')
              .inFilter('id', teamIds.toList()),
    pitchIds.isEmpty
        ? Future.value(const <Map<String, dynamic>>[])
        : db
              .from('pitches')
              .select('id, name')
              .inFilter('id', pitchIds.toList()),
    Future.wait([
      for (final m in finished)
        posterScorers(
          matchId: '${m['id']}',
          seasonId: n.seasonId,
          homeTeamId: '${m['home_team_id']}',
        ).catchError((_) => (const <PosterScorer>[], const <PosterScorer>[])),
    ]),
  ).wait;

  final teamName = <String, String>{};
  final teamLogo = <String, String>{};
  for (final t in teams) {
    final id = (t['id'] ?? '').toString();
    teamName[id] = (t['name'] ?? '').toString().trim();
    teamLogo[id] = (t['logo_url'] ?? '').toString().trim();
  }
  final pitchName = {
    for (final p in pitches)
      (p['id'] ?? '').toString(): (p['name'] ?? '').toString().trim(),
  };

  final leagueName = (league?['name'] ?? '').toString().trim();
  final leagueLogo = (league?['logo_url'] ?? '').toString().trim();
  final primary = _hex(league?['theme_primary']);
  final secondary = _hex(league?['theme_secondary']);
  final seasonName = (season?['name'] ?? '').toString().trim();
  // Tek gruplu sezonda grup adı yazılmaz; bölgeli haberde bölge adı.
  final multiGroup = groups.length > 1;
  final usedGroups = {for (final m in matches) (m['group_id'] ?? '').toString()}
    ..remove('');
  final weekScope = region.isNotEmpty && n.regionName.trim().isNotEmpty
      ? n.regionName.trim()
      : (multiGroup && usedGroups.length == 1
            ? groupName[usedGroups.first] ?? ''
            : '');

  String side(Map m, String key) => (m[key] ?? '').toString();
  // Hükmen / yarıda kalan maç: skor + küçük "HÜKMEN" / "YARIDA KALDI".
  PosterMatch toRow(Map<String, dynamic> m) => PosterMatch.fromRow(
    homeName: teamName[side(m, 'home_team_id')] ?? 'Ev Sahibi',
    awayName: teamName[side(m, 'away_team_id')] ?? 'Deplasman',
    homeLogo: teamLogo[side(m, 'home_team_id')] ?? '',
    awayLogo: teamLogo[side(m, 'away_team_id')] ?? '',
    time: _time(m['match_time']),
    status: m['status']?.toString(),
    homeScore: (m['home_score'] as num?)?.toInt(),
    awayScore: (m['away_score'] as num?)?.toInt(),
    abandonDecision: m['abandon_decision']?.toString(),
    abandonedMinute: (m['abandoned_minute'] as num?)?.toInt(),
  );

  // 1. sayfa: gün + saha bazında (fikstür afişi gibi).
  final days = <String, List<Map<String, dynamic>>>{};
  for (final m in matches) {
    (days['${m['match_date'] ?? ''}|${m['pitch_id'] ?? ''}'] ??= []).add(m);
  }
  final weekData = FixturePosterData(
    leagueName: leagueName,
    leagueLogo: leagueLogo,
    subtitle: [
      seasonName,
      weekScope,
      '$week. Hafta',
    ].where((e) => e.trim().isNotEmpty).join(' · '),
    results: true,
    days: [
      for (final e in days.entries)
        PosterDay(
          dateText: _longDate(e.value.first['match_date']),
          pitchText: pitchName[side(e.value.first, 'pitch_id')] ?? '',
          matches: [for (final m in e.value) toRow(m)],
        ),
    ],
    primary: primary,
    secondary: secondary,
  );

  final pages = <(String, MatchCrossData)>[];
  for (final (i, m) in finished.indexed) {
    final gid = side(m, 'group_id');
    final hs = (m['home_score'] as num?)?.toInt() ?? 0;
    final as = (m['away_score'] as num?)?.toInt() ?? 0;
    pages.add((
      side(m, 'id'),
      MatchCrossData(
        leagueName: leagueName,
        leagueLogo: leagueLogo,
        subtitle: [
          seasonName,
          if (multiGroup) groupName[gid] ?? '',
          '$week. Hafta',
        ].where((e) => e.trim().isNotEmpty).join(' · '),
        dateText: _longDate(m['match_date']),
        pitchText: pitchName[side(m, 'pitch_id')] ?? '',
        home: PosterTeam(
          name: teamName[side(m, 'home_team_id')] ?? 'Ev Sahibi',
          logo: teamLogo[side(m, 'home_team_id')] ?? '',
        ),
        away: PosterTeam(
          name: teamName[side(m, 'away_team_id')] ?? 'Deplasman',
          logo: teamLogo[side(m, 'away_team_id')] ?? '',
        ),
        time: _time(m['match_time']),
        score: '$hs - $as',
        homeScorers: scorers[i].$1,
        awayScorers: scorers[i].$2,
        primary: primary,
        secondary: secondary,
        week: week,
        homeScore: hs,
        awayScore: as,
      ),
    ));
  }

  final (listDesign, listTpl, matchDesign, matchTpl) = await designF;
  return _Data(
    week: weekData,
    weekNo: week,
    classicSubtitle: [
      seasonName,
      weekScope,
    ].where((e) => e.trim().isNotEmpty).join(' · '),
    listDesign: listDesign,
    listTpl: listTpl,
    matchDesign: matchDesign,
    matchTpl: matchTpl,
    matches: pages,
    sponsors: sponsors,
    images: {
      leagueLogo,
      ...teamLogo.values,
      for (final s in sponsors) s.logoUrl.trim(),
    }.where((u) => u.isNotEmpty).toList(),
  );
}

/// Turnuvanın Afiş Yönetimi seçimi: sunucu tasarımı varsa o; yoksa
/// kategorinin varsayılanı (Klasik / Çapraz / Hap); seçim yoksa Çapraz.
Future<(String, PosterTemplate?, String, PosterTemplate?)> _designs(
  String leagueId,
) async {
  Future<(String, PosterTemplate?)> one(
    PosterCategory cat,
    Set<String> coded,
  ) async {
    try {
      final (prefs, tpl) = await (
        PosterDesignPrefs.of(leagueId, cat),
        PosterTemplates.forCategory(leagueId, cat),
      ).wait;
      if (tpl != null) return ('template', tpl);
      final d = prefs.def;
      if (d != null && coded.contains(d)) return (d, null);
      for (final k in prefs.on) {
        if (coded.contains(k)) return (k, null);
      }
    } catch (_) {}
    return ('cross', null);
  }

  final (l, m) = await (
    one(PosterCategory.results, const {'classic', 'cross', 'pill'}),
    one(PosterCategory.matchResult, const {'classic', 'cross'}),
  ).wait;
  return (l.$1, l.$2, m.$1, m.$2);
}

class _WeekCarouselDialog extends StatefulWidget {
  const _WeekCarouselDialog({required this.news, required this.caption});

  final NewsItem news;
  final String caption;

  @override
  State<_WeekCarouselDialog> createState() => _WeekCarouselDialogState();
}

class _WeekCarouselDialogState extends State<_WeekCarouselDialog> {
  static const _style = PosterStyle(format: PosterFormat.post);

  late final Future<_Data> _data = _prepare();
  final _scroll = ScrollController();
  final _sponsorSel = ValueNotifier<Set<String>>({});
  final _keys = <GlobalKey>[];

  /// Gönderiye girecek maç sayfaları (maç kimliği).
  final _picked = <String>{};
  int _page = 0;
  double _pageWidth = 1;
  bool _busy = false;
  String? _error;
  String? _notice;

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  Future<_Data> _prepare() async {
    warmStandingsPosterFonts();
    final d = await _load(widget.news);
    await GoogleFonts.pendingFonts();
    if (mounted) {
      await Future.wait([
        for (final u in d.images)
          precacheImage(NetworkImage(u), context, onError: (_, _) {}),
      ]);
    }
    _sponsorSel.value = {for (final s in d.sponsors) s.id};
    _picked.addAll(d.matches.take(_kMaxImages - 1).map((e) => e.$1));
    _keys.addAll(List.generate(d.matches.length + 1, (_) => GlobalKey()));
    return d;
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final p = (_scroll.offset / _pageWidth).round();
      if (p != _page) setState(() => _page = p);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _sponsorSel.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    setState(() {
      _error = null;
      if (_picked.contains(id)) {
        _picked.remove(id);
      } else if (_picked.length < _kMaxImages - 1) {
        _picked.add(id);
      } else {
        _error =
            'Instagram en çok $_kMaxImages görsel alır: önce başka bir maçı '
            'çıkar.';
      }
    });
  }

  Future<Uint8List> _png(GlobalKey key) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw Exception('Afiş oluşturulamadı.');
    return data.buffer.asUint8List();
  }

  Future<void> _open(_Data d) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await Clipboard.setData(ClipboardData(text: widget.caption));
      final pngs = <Uint8List>[await _png(_keys.first)];
      for (final (i, m) in d.matches.indexed) {
        if (_picked.contains(m.$1)) pngs.add(await _png(_keys[i + 1]));
      }
      ShareLog.about('week_results');
      final r = await InstagramShare.shareMany(pngs);
      if (!mounted) return;
      if (r == 'feed' || r == 'sheet') {
        Navigator.pop(context);
        return;
      }
      if (r == 'gallery') {
        setState(
          () => _notice =
              'Görseller Fotoğraflar\'a kaydedildi. Instagram\'da diğer '
              'görselleri çoklu seçimle ekle, açıklamayı yapıştır.',
        );
        return;
      }
      // Android'de çoklu görseli alan gönderi ekranı yok: diğer sayfalar
      // galeriye kaydedilir, gönderi ekranı ilk sayfayla açılır.
      if (pngs.length > 1) {
        if (!await Gal.hasAccess()) await Gal.requestAccess();
        final stamp = DateTime.now().millisecondsSinceEpoch;
        for (final (i, b) in pngs.skip(1).indexed) {
          await Gal.putImageBytes(b, name: 'ligmasasi_${stamp}_${i + 2}');
        }
      }
      ShareLog.about('week_results');
      final ok = await InstagramShare.share(pngs.first, story: false);
      if (!mounted) return;
      setState(() {
        if (ok) {
          _notice = pngs.length > 1
              ? 'Maç sayfaları galeriye kaydedildi. Instagram gönderisi '
                    'sonuçlar sayfasıyla açıldı: çoklu seçimle diğer '
                    'sayfaları sırayla ekle, açıklamayı yapıştır.'
              : 'Instagram gönderisi açıldı, açıklamayı yapıştır.';
        } else {
          _error = 'Instagram açılamadı.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Hazırlanamadı: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Sponsor> _visible(_Data d) => [
    for (final s in d.sponsors)
      if (_sponsorSel.value.contains(s.id)) s,
  ];

  Widget _badge(String text, {bool gold = false, bool empty = false}) =>
      Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: empty
              ? Colors.black.withValues(alpha: 0.45)
              : gold
              ? const Color(0xFFF2C14E)
              : kAdminAccent,
          border: empty
              ? Border.all(
                  color: Colors.white.withValues(alpha: 0.85),
                  width: 1.5,
                )
              : null,
        ),
        child: Text(
          text,
          style: TextStyle(
            color: gold ? const Color(0xFF0B1430) : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  /// Sayfanın gönderideki sırası (1 = sonuçlar); çıkarılmışsa null.
  int? _order(_Data d, int page) {
    if (page == 0) return 1;
    final id = d.matches[page - 1].$1;
    if (!_picked.contains(id)) return null;
    var n = 1;
    for (final m in d.matches.take(page)) {
      if (_picked.contains(m.$1)) n++;
    }
    return n;
  }

  Widget _pageView(_Data d, int page, double width) {
    final poster = page == 0
        ? d.weekPoster(d.week.withSponsors(_visible(d)))
        : d.matchPoster(d.matches[page - 1].$2.withSponsors(_visible(d)));
    final order = _order(d, page);
    final size = _style.format.size;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Center(
          child: AspectRatio(
            aspectRatio: size.width / size.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FittedBox(
                    child: RepaintBoundary(
                      key: _keys[page],
                      child: SizedBox.fromSize(
                        size: size,
                        child: PosterOptions(style: _style, child: poster),
                      ),
                    ),
                  ),
                ),
                if (order == null)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: Text(
                          'Gönderide yok',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: page == 0
                      ? _badge('1', gold: true)
                      : GestureDetector(
                          onTap: _busy
                              ? null
                              : () => _toggle(d.matches[page - 1].$1),
                          child: order == null
                              ? _badge('', empty: true)
                              : _badge('$order'),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dots(int count) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: i == _page ? 16 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: i == _page ? kAdminAccent : Colors.white24,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
    ],
  );

  Widget _body(_Data d) {
    final pages = d.matches.length + 1;
    final images = _picked.length + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$images görsel',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              TextSpan(
                text: ' · ${_page + 1}. sayfa / $pages  ·  en çok $_kMaxImages',
              ),
            ],
          ),
          style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              _pageWidth = box.maxWidth;
              // Bütün sayfalar çizili kalsın (PNG'ye çevrilirken ekranda
              // olmayan sayfa da hazır): tembel PageView yerine satır.
              return ValueListenableBuilder<Set<String>>(
                valueListenable: _sponsorSel,
                builder: (_, _, _) => SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const PageScrollPhysics(),
                  child: Row(
                    children: [
                      for (var i = 0; i < pages; i++)
                        _pageView(d, i, box.maxWidth),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        _dots(pages),
        if (d.sponsors.isNotEmpty) ...[
          const SizedBox(height: 8),
          PosterControlRow(
            label: 'Sponsorlar',
            child: PosterSponsorField(
              selected: _sponsorSel,
              onChanged: (v) => _sponsorSel.value = v,
              sponsors: d.sponsors,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Text(
                    'Açıklama',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                  Spacer(),
                  Text(
                    'Hafta özeti haberi',
                    style: TextStyle(
                      color: Color(0xFFF2C14E),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                widget.caption,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _ios
              ? 'Açıklama panoya kopyalanır. Instagram açılınca müziği ve '
                    'açıklamayı ekleyip paylaşırsın. Afiş kesilmesin diye '
                    '"Oran"a dokunup 4:5\'i seç.'
              : 'Açıklama panoya kopyalanır. Instagram\'da açıklamayı '
                    'yapıştırarak paylaşırsın. Afiş kesilmesin diye "Oran"a '
                    'dokunup 4:5\'i seç (Instagram kare açar).',
          style: const TextStyle(
            color: kAdminMuted,
            fontSize: 11.5,
            height: 1.35,
          ),
        ),
        if (_notice != null) ...[
          const SizedBox(height: 6),
          Text(_notice!, style: TextStyle(color: kAdminAccent, fontSize: 12.5)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(
            _error!,
            style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12.5),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFF962FBF),
                  Color(0xFFD62976),
                  Color(0xFFFA7E1E),
                ],
              ),
            ),
            child: TextButton(
              onPressed: _busy ? null : () => _open(d),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      'Instagram\'da aç · $images görsel',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.fromLTRB(12, safe.top + 8, 12, safe.bottom + 8),
      child: AdminDialogCloseOverlay(
        onClose: _busy ? null : () => Navigator.pop(context),
        child: Container(
          width: double.infinity,
          height: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: adminDialogDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              const Text(
                'Instagram gönderisi',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'İlk sayfa haftanın sonuçları, sonra her maç ayrı sayfa. '
                'Yana kaydırarak bak; köşedeki işaretle maçı gönderiden '
                'çıkar ya da ekle.',
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder<_Data>(
                  future: _data,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(
                        child: Text(
                          'Hazırlanamadı: ${snap.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFFBBF24)),
                        ),
                      );
                    }
                    if (!snap.hasData) {
                      return Center(
                        child: CircularProgressIndicator(color: kAdminAccent),
                      );
                    }
                    return _body(snap.data!);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Haber detayında hafta özeti: Instagram gönderisindeki sayfalar (önce
/// haftanın sonuçları, maç çoksa birkaç sayfaya bölünür; sonra her maçın
/// sonuç afişi) yana kaydırılarak. Gönderiden biraz basık (boşluklar az).
/// Yüklenemezse [fallback] gösterilir.
class WeekResultsPages extends StatefulWidget {
  const WeekResultsPages({
    super.key,
    required this.news,
    required this.fallback,
    this.topInset = 0,
  });

  final NewsItem news;
  final Widget fallback;

  /// Üstteki bant / durum çubuğu payı.
  final double topInset;

  /// Sayfa ölçüsü (afiş birimi): gönderi genişliği, daha kısa boy.
  static const _size = Size(360, 392);

  /// Sonuç sayfası başına en çok maç.
  static const _perPage = 4;

  static const _topGap = 8.0;

  static double heightFor(double width, double topInset) =>
      topInset +
      _topGap +
      (width - 24).clamp(200.0, 480.0) * _size.height / _size.width +
      44;

  static final _cache = <String, _Data>{};
  static final _pending = <String, Future<_Data?>>{};

  /// Sayfalar çizime hazır mı (veri + fontlar + resimler).
  static bool isReady(NewsItem n) => _cache.containsKey(n.id);

  /// Haber kartının görseli (turnuvanın tasarımıyla, kart oranında); veri
  /// hazır değilse null.
  static Widget? card(NewsItem n) {
    final d = _cache[n.id];
    if (d == null) return null;
    return WeekResultsCardPoster(
      data: d.week,
      design: d.listDesign,
      template: d.listTpl,
      week: d.weekNo,
    );
  }

  /// Veriyi, fontları ve resimleri önceden hazırlar; kapak, detay ve
  /// dokunma anı aynı işi paylaşır (aynı haber için tek yükleme).
  /// Yüklenemezse null.
  static Future<bool> warm(BuildContext context, NewsItem n) async =>
      await _warm(context, n) != null;

  static Future<_Data?> _warm(BuildContext context, NewsItem n) {
    final hit = _cache[n.id];
    if (hit != null) return Future.value(hit);
    return _pending[n.id] ??= () async {
      try {
        warmStandingsPosterFonts();
        final d = await _load(n);
        await GoogleFonts.pendingFonts();
        if (context.mounted) {
          await Future.wait([
            for (final u in d.images)
              precacheImage(NetworkImage(u), context, onError: (_, _) {}),
          ]);
        }
        _cache[n.id] = d;
        return d;
      } catch (_) {
        return null;
      } finally {
        _pending.remove(n.id);
      }
    }();
  }

  @override
  State<WeekResultsPages> createState() => _WeekResultsPagesState();
}

class _WeekResultsPagesState extends State<WeekResultsPages> {
  static const _style = PosterStyle(format: PosterFormat.post);

  _Data? _d;
  bool _failed = false;
  int _page = 0;
  final _pc = PageController();

  @override
  void initState() {
    super.initState();
    _d = WeekResultsPages._cache[widget.news.id];
    _instant = _d != null || _stored.isNotEmpty;
    if (_d == null && _stored.isEmpty) _prepare();
  }

  List<String> get _stored => WeekPosterStore.images(widget.news);

  /// Açılışta hazırsa sayfalar doğrudan görünür; değilse içeri süzülür.
  late final bool _instant;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    final d = await WeekResultsPages._warm(context, widget.news);
    if (!mounted) return;
    setState(() => d == null ? _failed = true : _d = d);
    if (d != null) WeekPosterStore._ensure(context, widget.news, d);
  }

  /// Kayıtlı afiş resimleri: çizim yok, yalnız resim(ler).
  Widget _images(List<String> urls) => ColoredBox(
    color: const Color(0xFF0B1220),
    child: Column(
      children: [
        SizedBox(height: widget.topInset + WeekResultsPages._topGap),
        Expanded(
          child: PageView.builder(
            controller: _pc,
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    urls[i],
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => widget.fallback,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 34),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (urls.length > 1)
                  for (var i = 0; i < urls.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _page ? Colors.white : Colors.white30,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final stored = _stored;
    if (stored.isNotEmpty) return _images(stored);
    final d = _d;
    if (_failed) return widget.fallback;
    // Hazır değilken haberin fotoğrafı / yükleme simgesi gösterilmez:
    // aynı zeminde boş çerçeve; ilk sayfa içine yumuşakça belirir.
    if (d == null) return const ColoredBox(color: Color(0xFF0B1220));
    final weekPages = d.week
        .withSponsors(d.sponsors)
        .pages(WeekResultsPages._perPage);
    final posters = <Widget>[
      for (final w in weekPages) d.weekPoster(w),
      for (final m in d.matches) d.matchPoster(m.$2.withSponsors(d.sponsors)),
    ];
    final count = posters.length;
    final size = d.crossOnly ? WeekResultsPages._size : PosterFormat.post.size;
    return ColoredBox(
      color: const Color(0xFF0B1220),
      child: Column(
        children: [
          SizedBox(height: widget.topInset + WeekResultsPages._topGap),
          Expanded(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: _instant ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 220),
              builder: (_, v, child) => Opacity(opacity: v, child: child),
              child: PageView.builder(
                controller: _pc,
                itemCount: count,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: size.width / size.height,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: FittedBox(
                          child: SizedBox.fromSize(
                            size: size,
                            child: PosterOptions(
                              style: _style,
                              child: posters[i],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Sayfa noktaları; altındaki 34 px'i küpür örter.
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 34),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 16 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _page ? Colors.white : Colors.white30,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Haber kartlarında hafta özetinin kapağı: 1. sayfa (haftanın sonuçları)
/// kırpılmadan kutuya sığar; boşluğu aynı afişin bulanık hâli doldurur.
/// [padding] afişin duracağı alanı daraltır (ör. altta başlık yazısı).
/// Yüklenene kadar / yüklenemezse [fallback].
class WeekResultsCover extends StatefulWidget {
  const WeekResultsCover({
    super.key,
    required this.news,
    required this.fallback,
    this.padding = EdgeInsets.zero,
    this.alignment = Alignment.center,
  });

  final NewsItem news;
  final Widget fallback;
  final EdgeInsets padding;
  final Alignment alignment;

  @override
  State<WeekResultsCover> createState() => _WeekResultsCoverState();
}

class _WeekResultsCoverState extends State<WeekResultsCover>
    with AutomaticKeepAliveClientMixin {
  // Ana sayfa şeridinde sayfa kayınca kart yeniden kurulup resmi baştan
  // yüklemesin (göz kırpma, 2026-12-27).
  @override
  bool get wantKeepAlive => true;

  static const _style = PosterStyle(format: PosterFormat.post);

  /// Kayıtlı resim yokken afiş kartta canlı çizilmez (eski davranış için
  /// true yapılabilir).
  static const _drawLive = false;

  _Data? _d;

  @override
  void initState() {
    super.initState();
    _d = WeekResultsPages._cache[widget.news.id];
    if (_d != null) return;
    if (_stored.isEmpty) {
      _prepare();
      return;
    }
    // Kayıtlı afiş varken veri yalnız eksik kart görselini çizecek yetkili
    // telefonda hazırlanır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && WeekPosterStore.canStore(context, widget.news)) {
        _prepare();
      }
    });
  }

  List<String> get _stored => WeekPosterStore.images(widget.news);

  Future<void> _prepare() async {
    final d = await WeekResultsPages._warm(context, widget.news);
    if (mounted && d != null) {
      setState(() => _d = d);
      WeekPosterStore._ensure(context, widget.news, d);
    }
  }

  /// Telefonda diskte önbellekli (bellekten düşse de anında gelir); web'de
  /// tarayıcı önbelleği.
  static ImageProvider _provider(String url) =>
      kIsWeb ? NetworkImage(url) : CachedNetworkImageProvider(url);

  /// Kart görseli (kart oranında çizilmiş): yazının üstündeki alanı
  /// kenardan kenara doldurur; oran tutmazsa boşluk aynı resmin bulanık
  /// hâli.
  Widget _card(String url) {
    final img = _provider(url);
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Image(image: img, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
        Padding(
          padding: EdgeInsets.only(bottom: widget.padding.bottom),
          child: Align(
            alignment: widget.alignment,
            child: Image(
              image: img,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) {
                final s = _stored;
                return s.isNotEmpty ? _image(s.first) : widget.fallback;
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Kayıtlı afiş: zemin aynı resmin bulanık hâli; afiş kırpılmadan ortada.
  Widget _image(String url) {
    final img = _provider(url);
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Image(image: img, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
        Padding(
          padding: widget.padding,
          child: Align(
            alignment: widget.alignment,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image(
                image: img,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => widget.fallback,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final card = WeekPosterStore.card(widget.news);
    if (card != null) return _card(card);
    final stored = _stored;
    if (stored.isNotEmpty) return _image(stored.first);
    // Kartta afiş her açılışta çizilmez (2026-12-24: kullanıcıda kırpık
    // görünüyordu); kayıtlı resim gelene kadar sade sonuç listesi. Yetkili
    // telefonu afişi arka planda bir kez çizip kaydeder (_prepare).
    if (!_drawLive) return widget.fallback;
    final d = _d;
    if (d == null) return widget.fallback;
    final size = d.listDesign == 'cross'
        ? WeekResultsPages._size
        : PosterFormat.post.size;
    final first = d.week
        .withSponsors(d.sponsors)
        .pages(WeekResultsPages._perPage)
        .first;
    Widget poster() => SizedBox.fromSize(
      size: size,
      child: PosterOptions(style: _style, child: d.weekPoster(first)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // Zemin: afişin bulanık, koyulaştırılmış hâli.
        ClipRect(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: FittedBox(fit: BoxFit.cover, child: poster()),
          ),
        ),
        ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
        Padding(
          padding: widget.padding,
          child: FittedBox(
            fit: BoxFit.contain,
            alignment: widget.alignment,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: poster(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Hafta sonuçları afişi resim olarak bir kez saklanır: yetkili (yönetim
/// paneli olan) telefon afişi ilk gördüğünde çizer, media/news/week_results/
/// altına yükler ve habere bağlar. Sonra herkes (uygulama + web) resmi
/// görür; afiş her açılışta yeniden çizilmez. Sonuçlar değişince sunucu
/// resmi boşaltır, sonraki yetkili açılışında yeniden çizilir.
class WeekPosterStore {
  WeekPosterStore._();

  /// Bu oturumda denenen haberler (tek deneme).
  static final _tried = <String>{};

  /// Yüklendi; habere yansıyana kadar (liste tazelenene dek) bu adresler.
  static final _saved = <String, List<String>>{};
  static final _savedCard = <String, String>{};

  static const _style = PosterStyle(format: PosterFormat.post);

  /// Haberin kayıtlı afiş resimleri (yoksa boş).
  static List<String> images(NewsItem n) {
    if (!n.isWeekResults) return const [];
    if (n.imageUrls.isNotEmpty) return n.imageUrls;
    return _saved[n.id] ?? const [];
  }

  /// Haber kartı görseli (kart oranında, 2026-12-24); yoksa null.
  static String? card(NewsItem n) {
    if (!n.isWeekResults) return null;
    return n.cardImageUrl ?? _savedCard[n.id];
  }

  /// Bu telefon eksik resmi (afiş ya da kart) çizip kaydedebilir mi?
  static bool canStore(BuildContext context, NewsItem n) =>
      !kIsWeb &&
      n.isWeekResults &&
      (images(n).isEmpty || card(n) == null) &&
      AppSession.of(context).value.hasManagementPanel;

  static void _ensure(BuildContext context, NewsItem n, _Data d) {
    if (!canStore(context, n)) return;
    if (!_tried.add(n.id)) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final mq = MediaQuery.of(context);
    // Ekran çizimini bölmesin: bir an sonra.
    Future<void>.delayed(const Duration(seconds: 2), () async {
      try {
        await _save(overlay, mq, n, d);
      } catch (e, st) {
        ErrorReporter.report(e, st, context: 'week_poster_store', detail: n.id);
      }
    });
  }

  static Future<void> _save(
    OverlayState overlay,
    MediaQueryData mq,
    NewsItem n,
    _Data d,
  ) async {
    final sb = Supabase.instance.client;
    final bucket = sb.storage.from('media');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    if (images(n).isEmpty) {
      final ok = await _savePoster(overlay, mq, n, d, bucket, stamp);
      if (!ok) return;
    }
    if (card(n) == null) await _saveCard(overlay, mq, n, d, bucket, stamp);
  }

  static Future<bool> _savePoster(
    OverlayState overlay,
    MediaQueryData mq,
    NewsItem n,
    _Data d,
    StorageFileApi bucket,
    int stamp,
  ) async {
    final (size, pages) = _posterPages(d);
    final urls = <String>[];
    for (var i = 0; i < pages.length; i++) {
      if (!overlay.mounted) return false;
      final png = await _render(overlay, mq, pages[i], size);
      if (png == null) return false;
      final jpg = await FlutterImageCompress.compressWithList(
        png,
        minWidth: 1080,
        minHeight: 1080,
        quality: 88,
        format: CompressFormat.jpeg,
      );
      final path = 'news/week_results/${n.id}_${stamp}_$i.jpg';
      await bucket.uploadBinary(
        path,
        jpg,
        fileOptions: const FileOptions(
          contentType: 'image/jpeg',
          cacheControl: '31536000',
        ),
      );
      urls.add(bucket.getPublicUrl(path));
    }
    final ok = await Supabase.instance.client.rpc(
      'set_week_results_poster',
      params: {'p_news': n.id, 'p_urls': urls, 'p_data': n.autoData},
    );
    if (ok == true) {
      _saved[n.id] = urls;
      return true;
    }
    // Bağlanmadı (sonuç değişti / başkası kaydetti): yüklenenler silinir.
    await bucket.remove([
      for (final u in urls) u.substring(u.indexOf('/media/') + 7),
    ]);
    return false;
  }

  /// Saklanan afiş sayfaları (en çok 5) ve boyutları.
  static (Size, List<Widget>) _posterPages(_Data d) => (
    d.listDesign == 'cross' ? WeekResultsPages._size : PosterFormat.post.size,
    [
      for (final p
          in d.week
              .withSponsors(d.sponsors)
              .pages(WeekResultsPages._perPage)
              .take(5))
        d.weekPoster(p),
    ],
  );

  /// Önizleme / elle yenileme için: hazırlanmış haberin saklanacak afiş
  /// sayfaları; veri hazır değilse null.
  @visibleForTesting
  static (Size, List<Widget>)? posterPagesOf(NewsItem n) {
    final d = WeekResultsPages._cache[n.id];
    return d == null ? null : _posterPages(d);
  }

  /// Haber kartı görseli: turnuvanın afiş tasarımında, kartın oranında
  /// (1080 × 528); kartta kırpılmadan tam sığar.
  static Future<void> _saveCard(
    OverlayState overlay,
    MediaQueryData mq,
    NewsItem n,
    _Data d,
    StorageFileApi bucket,
    int stamp,
  ) async {
    if (!overlay.mounted) return;
    const size = WeekResultsCardPoster.size;
    final png = await _render(
      overlay,
      mq,
      WeekResultsCardPoster(
        data: d.week,
        design: d.listDesign,
        template: d.listTpl,
        week: d.weekNo,
      ),
      size,
    );
    if (png == null) {
      ErrorReporter.report(
        StateError('kart çizilemedi'),
        StackTrace.current,
        context: 'week_poster_store',
        detail: n.id,
      );
      return;
    }
    final jpg = await FlutterImageCompress.compressWithList(
      png,
      minWidth: 1080,
      minHeight: (1080 * size.height / size.width).round(),
      quality: 90,
      format: CompressFormat.jpeg,
    );
    final path = 'news/week_results/${n.id}_${stamp}_kart.jpg';
    await bucket.uploadBinary(
      path,
      jpg,
      fileOptions: const FileOptions(
        contentType: 'image/jpeg',
        cacheControl: '31536000',
      ),
    );
    final url = bucket.getPublicUrl(path);
    final ok = await Supabase.instance.client.rpc(
      'set_week_results_card',
      params: {'p_news': n.id, 'p_url': url, 'p_data': n.autoData},
    );
    if (ok == true) {
      _savedCard[n.id] = url;
    } else {
      await bucket.remove([path]);
    }
  }

  /// Afişi ekran dışında (görünmeden) çizip 1080 px genişlikte PNG döner.
  static Future<Uint8List?> _render(
    OverlayState overlay,
    MediaQueryData mq,
    Widget poster,
    Size size,
  ) async {
    final key = GlobalKey();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -(size.width + 400),
        top: 0,
        child: IgnorePointer(
          child: MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.noScaling),
            // Material: yazılar varsayılan yazı biçimini alır (yoksa her
            // yazının altında sarı çift çizgi çıkıyordu, 2026-12-24).
            child: Material(
              type: MaterialType.transparency,
              child: RepaintBoundary(
                key: key,
                child: SizedBox.fromSize(
                  size: size,
                  child: PosterOptions(style: _style, child: poster),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      // Resimler (önceden yüklendi) ve yazı tipleri otursun.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await WidgetsBinding.instance.endOfFrame;
      final b = key.currentContext?.findRenderObject();
      if (b is! RenderRepaintBoundary) return null;
      final image = await b.toImage(pixelRatio: 1080 / size.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } finally {
      entry.remove();
    }
  }
}
