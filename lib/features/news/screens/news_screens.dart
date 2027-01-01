import '../../videos/video_sections.dart';
import '../../videos/videos.dart' show NewsVideoBox;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';

import '../../../core/services/image_upload_service.dart';
import '../../../core/widgets/picked_image.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/instagram_share.dart';
import '../../../core/services/league_scope.dart';
import '../../../core/services/service_locator.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import '../../../core/widgets/app_logo.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/models/league_extras.dart';
import '../news_article.dart';
import '../widgets/interview_phase_badge.dart';
import '../widgets/interview_visual.dart';
import '../widgets/news_talk_widgets.dart';
import '../widgets/sponsored_news.dart';
import '../widgets/transfer_news.dart';
import '../widgets/result_news_cards.dart';
import '../week_awards.dart';
import '../widgets/week_awards_cards.dart';
import 'news_feed_screen.dart';
import '../polls/poll.dart';
import '../polls/poll_card.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/widgets/admin_page.dart' show kAdminOnAccent;
import '../../share/week_results_carousel.dart';
import '../../auth/signup_gate.dart';
import '../../../core/services/share_log.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

Color get _bg => AppStyle.c(0xFF0F172A);
Color get _card => AppStyle.c(0xFF1E293B);
const _card2 = Color(0xFF162033);
const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);
const _heart = Color(0xFFF87171);

// Gazete küpürü.
const _paper = Color(0xFFEFE6D1);
const _paper2 = Color(0xFFE6DBC2);
const _ink = Color(0xFF1D1A16);
const _ink2 = Color(0xFF5A5246);
const _kickRed = Color(0xFF8A1C1C);
const _amber = Color(0xFFFBBF24);

/// "14:05"
String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

Color _accent() => AppAccent.band;

TextStyle _cond(double size, {Color color = Colors.white}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  height: 1.05,
  color: color,
  fontWeight: FontWeight.w800,
);

/// Liste başlıkları: Keskin'de eğik (paylaşım görselleri değişmez).
TextStyle _listHead(double size, {Color color = Colors.white}) => _cond(
  size,
  color: color,
).copyWith(fontStyle: KeskinBox.on ? FontStyle.italic : FontStyle.normal);

/// "4 gün önce" gibi kısa zaman.
String newsAgo(DateTime? t) {
  if (t == null) return '';
  final d = DateTime.now().difference(t.toLocal());
  if (d.inMinutes < 1) return 'Az önce';
  if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
  if (d.inHours < 24) return '${d.inHours} saat önce';
  if (d.inDays == 1) return 'Dün';
  return '${d.inDays} gün önce';
}

/// Hafta özeti haberinde sayfalar (Instagram gönderisi) gösterilir mi.
bool weekPagesOn(BuildContext context, NewsItem n) =>
    n.isWeekResults &&
    (AppSession.of(context).value.isAdmin ||
        AppSettings.weekCarouselEnabled.value);

Future<void> openNewsDetail(BuildContext context, NewsItem item) async {
  if (item.isSponsored) return openSponsoredNews(context, item);
  if (item.isTransfer) return openTransferNews(context, item);
  // Hafta özeti: sayfalar hazır değilse en çok yarım saniye beklenir; detay
  // ilk sayfayla açılsın, yükleme görünmesin.
  if (weekPagesOn(context, item) &&
      WeekPosterStore.images(item).isEmpty &&
      !WeekResultsPages.isReady(item)) {
    await WeekResultsPages.warm(
      context,
      item,
    ).timeout(const Duration(milliseconds: 500), onTimeout: () => false);
    if (!context.mounted) return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'NewsDetailScreen'),
      builder: (_) => StyleScope(child: NewsDetailScreen(item: item)),
    ),
  );
}

void openNewsList(
  BuildContext context, {
  required String leagueId,
  String? regionId,
  bool pending = false,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'NewsListScreen'),
      builder: (_) => StyleScope(
        child: NewsListScreen(
          leagueId: leagueId,
          regionId: regionId,
          pending: pending,
        ),
      ),
    ),
  );
}

/// Dolu küçük etiket ("MAÇ SONUCU").
class NewsTag extends StatelessWidget {
  const NewsTag(this.text, {super.key, this.small = false});

  final String text;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    final label = Text(
      text,
      style: _listHead(
        small ? 10 : 11.5,
        color: accent.computeLuminance() > 0.35
            ? const Color(0xFF04241A)
            : Colors.white,
      ).copyWith(letterSpacing: 1),
    );
    // Keskin: eğik dolu blok.
    if (KeskinBox.on) {
      return Padding(
        padding: const EdgeInsets.only(left: 3),
        child: KeskinBlock(
          color: accent,
          padding: EdgeInsets.fromLTRB(small ? 7 : 8, 3, small ? 7 : 8, 2),
          child: label,
        ),
      );
    }
    return Container(
      padding: EdgeInsets.fromLTRB(small ? 6 : 7, 3, small ? 6 : 7, 2),
      decoration: BoxDecoration(color: accent, borderRadius: AppStyle.r(5)),
      child: label,
    );
  }
}

/// Haberin görseli: fotoğraf; yoksa maç sonucu / maç gününde takım renkli
/// zemin ve armalar (skor ya da saatle); o da yoksa turnuva logosu.
class NewsVisual extends StatelessWidget {
  const NewsVisual({
    super.key,
    required this.item,
    this.compact = false,
    this.footer,
  });

  final NewsItem item;

  /// Küçük kapak (listede kare).
  final bool compact;

  /// Maç listesi kapağının altına akışta yerleşen içerik (etiket + başlık).
  /// Verilince satırlar başlık ile bu içerik arasında ortalanır; üst ve alt
  /// boşluk eşit olur. Yalnız [hasMatchList] doğruyken kullanılır.
  final Widget? footer;

  /// Kapak, maçları satır satır gösteren hafta özeti / günün maçları mı?
  static bool hasMatchList(NewsItem item) {
    if (item.isWeekAwards || item.isPoll || item.isTransfer) return false;
    if (item.imageUrls.isNotEmpty || item.autoData == null) return false;
    final a = NewsArticle.of(item);
    if (a?.home != null && a?.away != null) return false;
    return item.isWeekResults || item.isDayPreview;
  }

  @override
  Widget build(BuildContext context) {
    // Enler bülteni: kazananların yuvarlak fotoğraflarıyla ortak kapak.
    if (!compact && item.isWeekAwards) {
      return WeekAwardsCover(data: WeekAwards.fromJson(item.autoData!));
    }
    if (item.isPoll) return PollCover(item: item, compact: compact);
    // Transfer: fotoğraf yerine iki takım + dekupe görseli (eski sürümler
    // fotoğrafı görür).
    if (item.isTransfer) {
      return TransferNewsVisual(item: item, compact: compact);
    }
    // Röportaj: konuşan 1–2 kişinin dekupesi ya da takım logoları + mikrofon.
    if (InterviewNewsVisual.handles(item) && item.imageUrls.isEmpty) {
      return InterviewNewsVisual(item: item, compact: compact);
    }
    if (item.imageUrls.isNotEmpty) {
      // Enler / seçim kartları 4:5: geniş kapakta kırpılmasın, ortada tam
      // görünsün.
      if (!compact && (item.isWeekAwards || item.isWeeklyPick)) {
        return ColoredBox(
          color: const Color(0xFF0C1424),
          child: WebSafeImage(url: item.imageUrls.first, fit: BoxFit.contain),
        );
      }
      return WebSafeImage(url: item.imageUrls.first, fit: BoxFit.cover);
    }
    final a = NewsArticle.of(item);
    final d = item.autoData;
    if (a?.home != null && a?.away != null) {
      final home = a!.home!, away = a.away!;
      Widget crest(ArticleTeam t, double s) => t.logo.isEmpty
          ? Icon(Icons.shield_rounded, size: s * 0.8, color: _soft)
          : WebSafeImage(url: t.logo, width: s, height: s, fit: BoxFit.contain);
      final center = a.hs != null
          ? '${a.hs}–${a.as}'
          : (d?['time'] ?? '').toString();
      if (compact) {
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [home.band, away.band]),
          ),
          child: Center(
            child: crest(a.hs != null && a.as! > a.hs! ? away : home, 38),
          ),
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [home.band, AppStyle.c(0xFF0B1220), away.band],
            stops: const [0, 0.5, 1],
          ),
        ),
        child: Align(
          alignment: const Alignment(0, -0.35),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              crest(home, 64),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(center, style: _cond(44)),
              ),
              crest(away, 64),
            ],
          ),
        ),
      );
    }
    if ((item.isWeekResults || item.isDayPreview) && d != null && !compact) {
      // Haftanın bütün maçları (günün maçlarında saatleriyle); sığmazsa
      // satırlar birlikte küçülür.
      final matches = [
        for (final m in (d['matches'] as List? ?? const []))
          if (m is Map) m,
      ];
      final dense = matches.length > 5;
      final week = item.week ?? (d['week'] as num?)?.toInt();
      final leagueLogo = (item.leagueLogoUrl ?? '').trim();
      final title = [
        if (item.leagueName.isNotEmpty) item.leagueName.trUpper,
        if (week != null) '$week. HAFTA',
      ].join(' · ');
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 0.95,
            colors: [Color(0xFF172554), AppStyle.c(0xFF0B1220)],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const _LmPattern(),
            Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                12,
                12,
                footer == null ? 70 : 12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      if (leagueLogo.isNotEmpty) ...[
                        WebSafeImage(
                          url: leagueLogo,
                          width: 24,
                          height: 24,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _cond(13).copyWith(letterSpacing: 0.6),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) => Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: c.maxWidth,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final m in matches)
                                  _WeekLine(m, dense: dense),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (footer != null) ...[const SizedBox(height: 6), footer!],
                ],
              ),
            ),
          ],
        ),
      );
    }
    final logo = (item.leagueLogoUrl ?? '').trim();
    return ColoredBox(
      color: AppStyle.c(0xFF0B1220),
      child: Align(
        alignment: compact ? Alignment.center : const Alignment(0, -0.4),
        child: logo.isEmpty
            ? Icon(
                Icons.newspaper_rounded,
                size: compact ? 26 : 48,
                color: Colors.white38,
              )
            : WebSafeImage(
                url: logo,
                width: compact ? 38 : 76,
                height: compact ? 38 : 76,
                fit: BoxFit.contain,
              ),
      ),
    );
  }
}

/// Hafta özeti kapağının zemini: soluk, eğik Lig Masası arması deseni.
class _LmPattern extends StatelessWidget {
  const _LmPattern();

  static const _tile = 34.0;
  static const _px = 96;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, c) => OverflowBox(
            minWidth: c.maxWidth * 1.6,
            maxWidth: c.maxWidth * 1.6,
            minHeight: c.maxHeight * 1.6,
            maxHeight: c.maxHeight * 1.6,
            child: Transform.rotate(
              angle: -14 * math.pi / 180,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  image: DecorationImage(
                    image: ResizeImage(AssetImage(AppLogo.asset), width: _px),
                    repeat: ImageRepeat.repeat,
                    scale: _px / _tile,
                    opacity: 0.10,
                    alignment: Alignment.topLeft,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekLine extends StatelessWidget {
  const _WeekLine(this.m, {this.dense = false});

  final Map m;

  /// Çok maçlı haftada satırlar sıkışır.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final home = ArticleTeam(m['home'] as Map?);
    final away = ArticleTeam(m['away'] as Map?);
    Widget crest(ArticleTeam t) => SizedBox(
      width: 22,
      height: 22,
      child: t.logo.isEmpty
          ? const Icon(Icons.shield_rounded, size: 18, color: _soft)
          : WebSafeImage(url: t.logo, fit: BoxFit.contain),
    );
    const name = TextStyle(
      color: Colors.white,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 2.5 : 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              home.name,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: name,
            ),
          ),
          const SizedBox(width: 6),
          crest(home),
          Container(
            width: 46,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.symmetric(vertical: 3),
            transform: KeskinBox.on ? Matrix4.skewX(-0.2) : null,
            transformAlignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xD905080F),
              borderRadius: AppStyle.r(6),
              border: Border.all(color: const Color(0x8CC9A44C)),
            ),
            child: Text(
              // Günün maçlarında skor yerine başlama saati.
              m['hs'] == null && m['time'] != null
                  ? m['time'].toString()
                  : '${m['hs'] ?? 0}–${m['as'] ?? 0}',
              textAlign: TextAlign.center,
              style: _cond(16),
            ),
          ),
          crest(away),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              away.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: name,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Haberler ekranı
// ---------------------------------------------------------------------------

/// Turnuvanın tüm haberleri: türe göre süzülür; en yenisi büyük kartla,
/// diğerleri haftaya göre gruplu satırlarla. Dokununca detay açılır.
class NewsListScreen extends StatefulWidget {
  const NewsListScreen({
    super.key,
    required this.leagueId,
    this.regionId,
    this.pending = false,
  });

  final String leagueId;
  final String? regionId;

  /// Onay bekleyen otomatik haberler (sorumlular için).
  final bool pending;

  @override
  State<NewsListScreen> createState() => _NewsListScreenState();
}

class _NewsListScreenState extends State<NewsListScreen> {
  @override
  Widget build(BuildContext context) {
    // Üst bantta turnuva adı, altında küçük puntoyla "Haberler".
    return BandBackPage(
      theme: ActiveTournament.theme.value,
      subtitle: widget.pending ? 'Onay Bekleyen Haberler' : 'Haberler',
      child: Scaffold(
        backgroundColor: _bg,
        body: NewsListBody(
          leagueId: widget.leagueId,
          regionId: widget.regionId,
          pending: widget.pending,
        ),
      ),
    );
  }
}

/// Haber listesinin gövdesi (başlık çubuğu yok): Haberler ekranında ve
/// Turnuva Sayfası'nın Haberler sekmesinde. [seasonId] verilirse yalnız o
/// sezonun haberleri.
class NewsListBody extends StatefulWidget {
  const NewsListBody({
    super.key,
    required this.leagueId,
    this.seasonId,
    this.regionId,
    this.pending = false,
  });

  final String leagueId;
  final String? seasonId;
  final String? regionId;
  final bool pending;

  /// Açılınca detayı açılacak haber (ör. bildirimden gelinen).
  static final focusNewsId = ValueNotifier<String?>(null);

  @override
  State<NewsListBody> createState() => _NewsListBodyState();
}

class _NewsListBodyState extends State<NewsListBody> {
  late final Stream<List<NewsItem>> _stream = ServiceLocator.leagueService
      .watchNewsFeed(leagueId: widget.leagueId, pending: widget.pending);

  List<NewsItem> _last = const [];

  @override
  void initState() {
    super.initState();
    NewsListBody.focusNewsId.addListener(_onFocus);
  }

  @override
  void dispose() {
    NewsListBody.focusNewsId.removeListener(_onFocus);
    super.dispose();
  }

  /// Bekleyen haber listede varsa detayını açar.
  void _onFocus() {
    final id = NewsListBody.focusNewsId.value;
    if (id == null || !mounted) return;
    for (final n in _last) {
      if (n.id == id) {
        NewsListBody.focusNewsId.value = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openNewsDetail(context, n);
        });
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    return StreamBuilder<List<NewsItem>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError && !snap.hasData) {
          return const _Empty('Haberler yüklenemedi.');
        }
        if (!snap.hasData) {
          return Center(child: CircularProgressIndicator(color: accent));
        }
        final polls = pollsVisible(AppSession.of(context).value);
        final items = snap.data!
            .where(
              (n) =>
                  n.liveDrawId == null &&
                  (polls || !n.isPoll) &&
                  LeagueScope.allows(n.tournamentId) &&
                  n.tournamentId == widget.leagueId &&
                  (widget.seasonId == null || n.seasonId == widget.seasonId) &&
                  (widget.regionId == null ||
                      n.regionId == null ||
                      n.regionId == widget.regionId),
            )
            .toList();
        _last = items;
        if (NewsListBody.focusNewsId.value != null) _onFocus();
        return CustomScrollView(
          slivers: [
            if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _Empty(
                  widget.pending
                      ? 'Onay bekleyen haber yok.'
                      : 'Henüz haber yok.',
                ),
              )
            else if (widget.pending) ...[
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              SliverList.list(children: [for (final n in items) _Row(item: n)]),
            ] else ...[
              // Sabit sponsorlu haber ayrı kartla en üstte.
              if (items.first.isSponsored && items.first.pinnedAt != null)
                SliverToBoxAdapter(child: SponsoredNewsCard(item: items.first)),
              ...() {
                final rest =
                    items.first.isSponsored && items.first.pinnedAt != null
                    ? items.skip(1).toList()
                    : items;
                if (rest.isEmpty) return const <Widget>[];
                return [
                  SliverToBoxAdapter(child: _Featured(item: rest.first)),
                  SliverList.list(
                    children: [for (final n in rest.skip(1)) _Row(item: n)],
                  ),
                ];
              }(),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ],
        );
      },
    );
  }
}

class _Featured extends StatelessWidget {
  const _Featured({required this.item});

  final NewsItem item;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (item.week != null) '${item.week}. Hafta',
      newsAgo(item.createdAt),
      if (item.regionName.isNotEmpty) item.regionName,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Material(
        color: KeskinBox.on ? AppStyle.t.surface : _card,
        clipBehavior: Clip.antiAlias,
        // Keskin: sağ üst köşe kesik, çerçevesiz; altta vurgu çizgisi.
        shape: KeskinBox.on
            ? const BeveledRectangleBorder(
                borderRadius: BorderRadius.only(topRight: Radius.circular(18)),
              )
            : RoundedRectangleBorder(
                borderRadius: AppStyle.r(16),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
        child: InkWell(
          onTap: () => openNewsDetail(context, item),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (KeskinBox.on)
                ColoredBox(color: _accent(), child: const SizedBox(height: 3)),
              SizedBox(
                height: 170,
                child: weekPagesOn(context, item)
                    ? WeekResultsCover(
                        news: item,
                        fallback: NewsVisual(item: item),
                        padding: const EdgeInsets.all(8),
                      )
                    : NewsVisual(item: item),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        NewsTag(item.tag),
                        const Spacer(),
                        InterviewPhaseBadge(item),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      NewsArticle.headlineOf(item).trUpper,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: _listHead(22).copyWith(letterSpacing: 0.3),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    NewsTalkSummary(item: item),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item});

  final NewsItem item;

  @override
  Widget build(BuildContext context) {
    final keskin = KeskinBox.on;
    Widget frame(Widget child) => keskin
        // Keskin: kesik köşe + solda vurgu şeridi.
        ? KeskinBox(cut: 12, child: child)
        : Material(
            color: _card2,
            shape: RoundedRectangleBorder(
              borderRadius: AppStyle.r(12),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: child,
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      child: frame(
        InkWell(
          borderRadius: keskin ? null : AppStyle.r(12),
          onTap: () => openNewsDetail(context, item),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: AppStyle.r(9),
                  child: SizedBox(
                    width: 62,
                    height: 62,
                    child: NewsVisual(item: item, compact: true),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          NewsTag(item.tag, small: true),
                          const Spacer(),
                          InterviewPhaseBadge(item, small: true),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        NewsArticle.headlineOf(item).trUpper,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _listHead(16.5).copyWith(letterSpacing: 0.2),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.isPending
                            ? 'Onay bekliyor · saat ${hhmm(item.pendingUntil!)} olunca yayınlanır'
                            : newsAgo(item.createdAt),
                        style: TextStyle(
                          color: item.isPending ? _amber : _muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!item.isPending) NewsTalkSummary(item: item),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: _muted, fontSize: 15),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Haber detayı
// ---------------------------------------------------------------------------

/// Haberin uzun hâli: üstte fotoğraf (ya da takım renkli zemin), altında
/// bantla yapıştırılmış gazete küpürü; altta Maç Detayı, beğen, paylaş.
/// Otomatik haberin düzenleme sonucu ('' = otomatiğe dönüldü;
/// [photos] null = fotoğraflar değişmedi).
typedef AutoNewsEdit = ({
  String headline,
  String article,
  List<String>? photos,
});

/// Otomatik haberi düzenler: manşet ve metin; maç sonu haberinde
/// fotoğraflar da (en fazla 5, telefondan eklenir / çıkarılır). Kaydedilirse
/// yeni değerler döner. Haber detayı ve Haber Yönetimi kullanır.
Future<AutoNewsEdit?> editAutoNews(
  BuildContext context,
  NewsItem n, {
  NewsArticle? current,
  bool? custom,
  List<String>? photos,
}) async {
  final article = current ?? NewsArticle.of(n);
  if (article == null) return null;
  final messenger = ScaffoldMessenger.of(context);
  final withPhotos = n.autoKind == 'match_result';
  final result = await showModalBottomSheet<_HeadlineResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
    ),
    builder: (_) => _HeadlineSheet(
      current: article.headline,
      currentBody: article.paragraphs.join('\n\n'),
      autoBody: NewsArticle.autoBody(n),
      suggestions: NewsArticle.suggestions(n),
      custom:
          custom ??
          ((n.headline ?? '').isNotEmpty || (n.article ?? '').isNotEmpty),
      photos: withPhotos ? (photos ?? n.imageUrls) : null,
      matchId: withPhotos ? n.matchId : null,
    ),
  );
  if (result == null) return null;
  try {
    List<String>? urls;
    final picked = result.photos;
    if (picked != null) {
      urls = <String>[];
      for (final p in picked) {
        if (p is String) {
          urls.add(p);
          continue;
        }
        final url = await SupabaseImageUploadService().uploadImage(
          p as XFile,
          folder: MediaFolder.news,
        );
        if (url == null) {
          throw Exception('Fotoğraf yüklenemedi, tekrar deneyin.');
        }
        urls.add(url);
      }
    }
    await ServiceLocator.leagueService.setNewsHeadline(
      newsId: n.id,
      headline: result.headline,
      article: result.article,
      imageUrls: urls,
    );
    messenger.showSnackBar(const SnackBar(content: Text('Haber kaydedildi.')));
    return (
      headline: result.headline.trim(),
      article: result.article.trim(),
      photos: urls,
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Haber kaydedilemedi: $e')));
    return null;
  }
}

class NewsDetailScreen extends StatefulWidget {
  const NewsDetailScreen({super.key, required this.item});

  final NewsItem item;

  @override
  State<NewsDetailScreen> createState() => _NewsDetailScreenState();
}

class _NewsDetailScreenState extends State<NewsDetailScreen> {
  late bool _liked = widget.item.likedByMe;
  late int _count = widget.item.likeCount;
  bool _busy = false;
  int _page = 0;

  /// En/boy oranı istenmiş fotoğraflar (bir kez sorulur).
  final Set<String> _aspectAsked = {};

  /// Bu ekranda kaydedilen manşet ve metin ('' = otomatiğe dönüldü).
  String? _headline;
  String? _article;

  /// Bu ekranda kaydedilen fotoğraflar (maç sonu haberi).
  List<String>? _urls;

  /// Instagram yüklü mü (Android / iOS).
  late final Future<bool> _ig = InstagramShare.isAvailable();

  /// Onay bekleyen haber bu ekranda yayınlandı mı.
  bool _published = false;
  bool _publishing = false;

  bool get _pending => widget.item.isPending && !_published;

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() => _publishing = true);
    try {
      await ServiceLocator.leagueService.setNewsPublished(
        newsId: widget.item.id,
        isPublished: true,
      );
      if (!mounted) return;
      setState(() => _published = true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Haber yayınlandı.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Yayınlanamadı: $e')));
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  /// Paylaş: görsel + link (önerilen), Instagram hikâyesi, linki kopyala.
  /// Küpürü olmayan ya da onay bekleyen haber doğrudan metin paylaşılır.
  Future<void> _shareMenu(NewsItem n) async {
    // Misafir: paylaşım kayıt ister.
    if (await signupGate(context)) return;
    if (!mounted) return;
    if (_pending || NewsArticle.of(n) == null) return shareNews(n);
    final ig = await _ig;
    if (!mounted) return;
    // Hafta özeti → çoklu gönderi (yetkili; kapı kapalıyken yalnız admin).
    final session = AppSession.of(context).value;
    final carousel =
        n.isWeekResults &&
        session.canSharePosters(n.tournamentId) &&
        (session.isAdmin || AppSettings.weekCarouselEnabled.value);
    Widget option(
      IconData icon,
      Color color,
      String title,
      String sub,
      String value,
    ) => ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        foregroundColor: Colors.white,
        child: Icon(icon, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(sub, style: const TextStyle(color: _muted)),
      onTap: () => Navigator.pop(context, value),
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option(
                Icons.image_outlined,
                const Color(0xFF128C7E),
                'Görsel olarak paylaş',
                'WhatsApp ve diğer uygulamalar · görsel + link',
                'card',
              ),
              if (ig)
                option(
                  Icons.camera_alt_outlined,
                  const Color(0xFFDD2A7B),
                  'Instagram hikâyesi',
                  'Dikey küpür',
                  'story',
                ),
              if (ig && carousel)
                option(
                  Icons.view_carousel_outlined,
                  const Color(0xFF962FBF),
                  'Instagram gönderisi',
                  'Haftanın sonuçları + her maç ayrı sayfa',
                  'carousel',
                ),
              option(
                Icons.link,
                const Color(0xFF475569),
                'Linki kopyala',
                newsLink(n).replaceFirst('https://', ''),
                'link',
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'carousel') {
      final a = _current(n);
      await showWeekResultsCarousel(
        context,
        news: n,
        caption: [
          a.headline.trim(),
          ...a.paragraphs.map((e) => e.trim()),
        ].where((e) => e.isNotEmpty).join('\n\n'),
      );
      return;
    }
    if (choice == 'link') {
      await Clipboard.setData(ClipboardData(text: newsLink(n)));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Link kopyalandı.')));
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'NewsStoryScreen'),
        builder: (_) => _NewsStoryScreen(
          item: n,
          article: _current(n),
          initialPhoto: _page,
          card: choice == 'card',
        ),
      ),
    );
  }

  Future<void> _editHeadline(NewsArticle current) async {
    final n = widget.item;
    final r = await editAutoNews(
      context,
      n,
      current: current,
      custom:
          (_headline ?? n.headline ?? '').isNotEmpty ||
          (_article ?? n.article ?? '').isNotEmpty,
      photos: _urls ?? n.imageUrls,
    );
    if (r == null || !mounted) return;
    setState(() {
      _headline = r.headline;
      _article = r.article;
      if (r.photos != null) {
        _urls = r.photos;
        _page = 0;
      }
    });
  }

  Future<void> _toggleLike() async {
    if (_busy) return;
    final next = !_liked;
    setState(() {
      _busy = true;
      _liked = next;
      _count += next ? 1 : -1;
    });
    try {
      await ServiceLocator.leagueService.setNewsLike(
        newsId: widget.item.id,
        liked: next,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _liked = !next;
        _count += next ? -1 : 1;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Beğeni kaydedilemedi: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Haber; bu ekranda kaydedilen manşet / metinle.
  NewsArticle _current(NewsItem n) {
    var article = NewsArticle.of(n)!;
    if (_headline != null) {
      article = article.withHeadline(
        _headline!.isEmpty ? NewsArticle.suggestions(n).first : _headline!,
      );
    }
    if (_article != null) {
      article = article.withBody(
        _article!.isEmpty ? NewsArticle.autoBody(n) : _article!,
      );
    }
    return article;
  }

  String get _matchId {
    final n = widget.item;
    final id = (n.autoData?['match_id'] ?? '').toString();
    return id.isNotEmpty ? id : (n.matchId ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    final loggedIn = AppSession.of(context).value.user != null;
    final session = AppSession.of(context).value;
    final base = NewsArticle.of(n);
    final article = base == null ? null : _current(n);
    // Hafta sonuçları: afiş yeterli; maç maç gol yazan uzun metin gösterilmez
    // (editör metni yazdıysa o görünür). Paylaşım metni değişmez.
    // Editör metni yoksa hafta sonuçlarında küpür hiç gösterilmez; yalnız
    // afiş.
    final posterOnly =
        article != null &&
        n.isWeekResults &&
        (n.article ?? '').trim().isEmpty &&
        _article == null;
    final shown = article;
    final canEdit =
        base != null &&
        n.autoKind != null &&
        session.canManageRegion(n.tournamentId, n.regionId);
    final top = MediaQuery.paddingOf(context).top;
    final talk = !_pending && n.isPublished && newsTalkOn(context);
    return BandBackPage(
      theme: ActiveTournament.theme.value,
      subtitle: 'Haberler',
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          children: [
            ListView(
              padding: EdgeInsets.zero,
              children: [
                if (article == null) ...[
                  SizedBox(height: top + 56),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: _ownCard(n, loggedIn),
                  ),
                  if (talk) ...[
                    const SizedBox(height: 14),
                    NewsTalkSection(item: n),
                  ],
                ] else ...[
                  _hero(
                    n,
                    top,
                    onEdit: canEdit ? () => _editHeadline(article) : null,
                  ),
                  Transform.translate(
                    offset: const Offset(0, -34),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (posterOnly)
                          const SizedBox(height: 34)
                        // Keskin tasarımlı turnuvada küpür yerine manşet bloğu.
                        else if (KeskinBox.on)
                          _KeskinArticle(
                            item: n,
                            article: shown!,
                            // Düzenleme fotoğrafın üstündeki Düzenle
                            // düğmesinde.
                            onEdit: null,
                          )
                        else
                          _Clipping(
                            item: n,
                            article: shown!,
                            // Düzenleme fotoğrafın üstündeki Düzenle
                            // düğmesinde.
                            onEdit: null,
                          ),
                        // Haber videosu (varsa).
                        NewsVideoBox(
                          newsId: n.id,
                          title: shown?.headline ?? _videoTitle(n.content),
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                          radius: 16,
                        ),
                        // Tribün (tepkiler) ve kapalı duran yorumlar.
                        if (talk) ...[
                          const SizedBox(height: 14),
                          NewsTalkSection(item: n),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 90),
              ],
            ),
            if (article != null)
              Positioned(left: 0, right: 0, bottom: 0, child: _bar(loggedIn)),
          ],
        ),
      ),
    );
  }

  Widget _hero(NewsItem n, double top, {VoidCallback? onEdit}) {
    final urls = _urls ?? n.imageUrls;
    // Yetkili: fotoğrafın sağ üstünde Düzenle (başlık, metin, fotoğraflar).
    final Widget? edit = onEdit == null
        ? null
        : Positioned(
            right: 12,
            top: top + 12,
            child: _HeroEditButton(onTap: onEdit),
          );
    // Hafta özeti: Instagram gönderisindeki sayfalar (sonuçlar + her maç).
    if (weekPagesOn(context, n)) {
      final w = MediaQuery.sizeOf(context).width;
      return SizedBox(
        height: WeekResultsPages.heightFor(w, top),
        child: Stack(
          fit: StackFit.expand,
          children: [
            WeekResultsPages(
              news: n,
              topInset: top,
              fallback: NewsVisual(item: n),
            ),
            ?edit,
          ],
        ),
      );
    }
    // Dikey fotoğraf (ör. Drive'dan gelen dikey takım fotoğrafı): alan 4:5
    // olur, fotoğraf kenardan kenara dolar (yanlarda boşluk kalmaz); yatay
    // fotoğraf bugünkü gibi.
    for (final u in urls) {
      if (webSafeImageAspectCached(u) == null && _aspectAsked.add(u)) {
        webSafeImageAspect(u).then((v) {
          if (v != null && mounted) setState(() {});
        });
      }
    }
    bool tall(String u) => (webSafeImageAspectCached(u) ?? 1.5) < 1;
    final w = MediaQuery.sizeOf(context).width;
    final curTall =
        urls.isNotEmpty && tall(urls[_page.clamp(0, urls.length - 1)]);
    final hero = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      height: curTall ? top + 34 + w * 1.25 : 300 + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (urls.isEmpty)
            NewsVisual(item: n)
          else
            PageView.builder(
              itemCount: urls.length,
              onPageChanged: (i) => setState(() => _page = i),
              // Fotoğraf kırpılmaz (kafalar kesilmesin): tamamı sığar,
              // boşluğu aynı fotoğrafın bulanık hâli doldurur.
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => openNewsGallery(context, urls, i),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: WebSafeImage(url: urls[i], fit: BoxFit.cover),
                    ),
                    ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
                    // Alttaki 34 px'i küpür örter; fotoğraf onun üstünde biter.
                    Padding(
                      padding: EdgeInsets.only(top: top, bottom: 34),
                      child: tall(urls[i])
                          ? WebSafeImage(
                              url: urls[i],
                              fit: BoxFit.cover,
                              // Kafalar kesilmesin: kırpma çoğunlukla alttan.
                              alignment: const Alignment(0, -0.4),
                            )
                          : WebSafeImage(url: urls[i], fit: BoxFit.contain),
                    ),
                  ],
                ),
              ),
            ),
          if (urls.length > 1)
            Positioned(
              // Düzenle düğmesi sağdaysa sayaç solda.
              right: edit == null ? 12 : null,
              left: edit == null ? null : 12,
              top: top + 14,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: AppStyle.r(999),
                  ),
                  child: Text(
                    '${_page + 1}/${urls.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ?edit,
        ],
      ),
    );
    // Keskin: fotoğrafın sağ alt köşesi kesik, altı koyulaşır.
    if (!KeskinBox.on) return hero;
    return ClipPath(
      clipper: _HeroCutClipper(),
      child: Stack(
        children: [
          hero,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 90,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      AppStyle.c(0xFF0B1220).withValues(alpha: 0.85),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Küpürle anlatılamayan haberler kendi kartıyla.
  /// Video oynatıcı başlığı: haber metninin ilk satırı (kısaltılmış).
  static String _videoTitle(String content) {
    final line = content.trim().split('\n').first.trim();
    if (line.isEmpty) return 'Haber Videosu';
    return line.length > 60 ? '${line.substring(0, 60)}…' : line;
  }

  Widget _ownCard(NewsItem n, bool loggedIn) {
    final meta = [
      newsAgo(n.createdAt),
      if (n.regionName.isNotEmpty) n.regionName,
    ].join(' · ');
    void like() => _toggleLike();
    Future<void> share() async {
      if (await signupGate(context)) return;
      await shareNews(n);
    }

    if (n.isPoll) return PollNewsCard(item: n, meta: meta);
    if (n.isDayPreview) {
      return DayPreviewNewsCard(
        item: n,
        meta: meta,
        loggedIn: loggedIn,
        liked: _liked,
        likeCount: _count,
        onToggleLike: like,
        onShare: share,
      );
    }
    if (NewsVideosCard.handles(n)) {
      return NewsVideosCard(
        item: n,
        meta: meta,
        loggedIn: loggedIn,
        liked: _liked,
        likeCount: _count,
        onToggleLike: like,
        onShare: share,
      );
    }
    if (n.isWeekAwards) {
      return WeekAwardsNewsCard(
        item: n,
        // Yeni: tam ekran şimdilik admine (Haftanın Enleri açılınca herkese).
        expandOnTap:
            AppSession.of(context).value.isAdmin ||
            AppSettings.weekAwardsEnabled.value,
        meta: meta,
        loggedIn: loggedIn,
        liked: _liked,
        likeCount: _count,
        onToggleLike: like,
        onShare: share,
      );
    }
    if (n.isWeeklyPick) {
      return WeeklyPickNewsCard(
        item: n,
        meta: meta,
        loggedIn: loggedIn,
        liked: _liked,
        likeCount: _count,
        onToggleLike: like,
        onShare: share,
      );
    }
    // Instagram gönderisi: fotoğraf ve metin.
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: _card, borderRadius: AppStyle.r(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (n.imageUrls.isNotEmpty)
            GestureDetector(
              onTap: () => openNewsGallery(context, n.imageUrls, 0),
              child: AspectRatio(
                aspectRatio: 1,
                child: WebSafeImage(url: n.imageUrls.first, fit: BoxFit.cover),
              ),
            ),
          // Uygulamada çekilen / yüklenen haber videosu (varsa).
          NewsVideoBox(newsId: n.id, title: _videoTitle(n.content)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              n.content,
              style: const TextStyle(color: _soft, fontSize: 14, height: 1.5),
            ),
          ),
          _bar(loggedIn, inline: true),
        ],
      ),
    );
  }

  Widget _bar(bool loggedIn, {bool inline = false}) {
    final accent = _accent();
    final n = widget.item;
    // Onay bekleyen haberde sorumluya "YAYINLA"; diğerleri yalnız görür.
    final approve =
        _pending &&
        AppSession.of(
          context,
        ).value.canManageRegion(n.tournamentId, n.regionId);
    final matchId = approve ? '' : _matchId;
    Widget square(Widget icon, String tip, VoidCallback? onTap) => Tooltip(
      message: tip,
      child: Material(
        color: const Color(0xFF0D1729),
        shape: RoundedRectangleBorder(
          borderRadius: AppStyle.r(12),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: InkWell(
          borderRadius: AppStyle.r(12),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Center(child: icon),
            ),
          ),
        ),
      ),
    );
    final row = Row(
      children: [
        if (matchId.isNotEmpty)
          Expanded(
            child: SizedBox(
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: accent.computeLuminance() > 0.35
                      ? const Color(0xFF04241A)
                      : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
                ),
                onPressed: () => openNewsMatch(context, matchId),
                child: Text(
                  'MAÇ DETAYI →',
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          )
        else if (approve)
          Expanded(
            child: SizedBox(
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _amber,
                  foregroundColor: const Color(0xFF2A1D00),
                  shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
                ),
                onPressed: _publishing ? null : _publish,
                child: const Text(
                  'YAYINLA',
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ),
          )
        else
          const Spacer(),
        const SizedBox(width: 8),
        square(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: _liked ? _heart : Colors.white,
                size: 22,
              ),
              const SizedBox(width: 6),
              Text(
                '$_count',
                style: const TextStyle(
                  color: _soft,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          loggedIn
              ? (_liked ? 'Beğeniyi geri al' : 'Beğen')
              : 'Beğenmek için giriş yap',
          loggedIn ? _toggleLike : null,
        ),
        // Yayındaki haber Instagram hikâyesi olarak paylaşılır.
        if (!_pending && NewsArticle.of(n) != null)
          FutureBuilder<bool>(
            future: _ig,
            builder: (context, snap) => snap.data != true
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: square(
                      ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (b) => const LinearGradient(
                          colors: [
                            Color(0xFFF58529),
                            Color(0xFFDD2A7B),
                            Color(0xFF8134AF),
                          ],
                        ).createShader(b),
                        child: const Icon(Icons.camera_alt_outlined, size: 22),
                      ),
                      'Instagram hikâyesinde paylaş',
                      () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(
                            name: 'NewsStoryScreen',
                          ),
                          builder: (_) => _NewsStoryScreen(
                            item: n,
                            article: _current(n),
                            // Detayda o an görünen fotoğraf seçili gelir.
                            initialPhoto: _page,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        const SizedBox(width: 8),
        square(
          const Icon(Icons.send_outlined, color: Colors.white, size: 21),
          'Paylaş',
          () => _shareMenu(n),
        ),
      ],
    );
    if (inline) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: row,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_bg.withValues(alpha: 0), _bg.withValues(alpha: 0.96)],
          stops: const [0, 0.35],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_pending && n.pendingUntil != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Onay bekliyor · Manşeti düzenleyip yayınlayabilirsin. '
                    'Onaylanmazsa saat ${hhmm(n.pendingUntil!)} olunca '
                    'kendiliğinden yayınlanır.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _amber,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              row,
            ],
          ),
        ),
      ),
    );
  }
}

/// Bantla yapıştırılmış, kenarları yırtık gazete küpürü.
/// Uzatma dakikaları ("70+3"): küpür yazı tipinde artı işareti iri
/// görünür; o işaret küçültülerek yazılır.
TextSpan _plusSpans(String text, TextStyle style) {
  final re = RegExp(r'(?<=\d)\+(?=\d)');
  final spans = <InlineSpan>[];
  var last = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > last) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
    }
    spans.add(
      TextSpan(
        text: '+',
        style: TextStyle(fontSize: (style.fontSize ?? 15) * 0.62),
      ),
    );
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: style, children: spans);
}

/// Keskin haber fotoğrafı: sağ alt köşe eğik kesik.
class _HeroCutClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height - 56)
    ..lineTo(s.width - 48, s.height)
    ..lineTo(0, s.height)
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

/// Keskin tasarımlı turnuvada haber detayı (küpür yerine): eğik etiket,
/// büyük eğik manşet, iki takım şeridi ortasında eğik skor bloğu, sol
/// şeritli özet ve metin. Renkler turnuvanın 1. ve 2. rengi.
class _KeskinArticle extends StatelessWidget {
  const _KeskinArticle({
    required this.item,
    required this.article,
    this.onEdit,
  });

  final NewsItem item;
  final NewsArticle article;
  final VoidCallback? onEdit;

  static const _k = -0.24;

  Widget _skew(Color bg, Widget child, {EdgeInsets? pad}) => Transform(
    alignment: Alignment.center,
    transform: Matrix4.skewX(_k),
    child: ColoredBox(
      color: bg,
      child: Padding(
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.skewX(-_k),
          child: child,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = article;
    final theme = ActiveTournament.theme.value;
    final primary = theme?.primary ?? AppAccent.color.value;
    final secondary = theme?.secondary ?? const Color(0xFFFFD200);
    Color inkOn(Color c) =>
        c.computeLuminance() > 0.45 ? const Color(0xFF0B1220) : Colors.white;
    final t = item.createdAt?.toLocal();
    final date = t == null
        ? ''
        : '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';
    final byline = [
      if (item.leagueName.isNotEmpty) item.leagueName.trUpper,
      if (date.isNotEmpty) date,
    ].join(' · ');
    const body = TextStyle(
      color: Color(0xFFB6C0D2),
      fontSize: 15,
      height: 1.55,
    );
    final home = a.home, away = a.away;
    final center = a.hs != null
        ? '${a.hs}–${a.as ?? 0}'
        : (item.autoData?['time'] ?? '').toString().trim();
    Widget teamCell(String name, Color bg, Color ink, bool right) => Container(
      color: bg,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Text(
        name.trUpper,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: right ? TextAlign.right : TextAlign.left,
        style: _cond(15, color: ink).copyWith(height: 1.0),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: _skew(
              secondary,
              Text(
                a.kicker,
                style: _cond(
                  13,
                  color: inkOn(secondary),
                ).copyWith(letterSpacing: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  a.headline.trUpper,
                  style: _cond(
                    36,
                  ).copyWith(fontStyle: FontStyle.italic, height: 0.98),
                ),
              ),
              if (onEdit != null)
                IconButton(
                  tooltip: 'Haberi Düzenle',
                  onPressed: onEdit,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, color: Colors.white70),
                ),
            ],
          ),
          if (home != null && away != null) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 46,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: teamCell(home.name, primary, inkOn(primary), false),
                  ),
                  if (center.isNotEmpty)
                    _skew(
                      secondary,
                      Center(
                        child: Text(
                          center,
                          style: _cond(
                            26,
                            color: inkOn(secondary),
                          ).copyWith(fontStyle: FontStyle.italic),
                        ),
                      ),
                      pad: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  Expanded(
                    child: teamCell(
                      away.name,
                      AppStyle.c(0xFF1E293B),
                      const Color(0xFFCBD5E1),
                      true,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (a.deck.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: secondary, width: 4)),
              ),
              child: Text(
                a.deck,
                style: const TextStyle(
                  color: Color(0xFFE5E9F2),
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          for (final p in a.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SelectableText.rich(_plusSpans(p, body)),
            ),
          const SizedBox(height: 4),
          Text(
            byline,
            style: _cond(
              12.5,
              color: const Color(0xFF7C8BA8),
            ).copyWith(letterSpacing: 1),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _Clipping extends StatelessWidget {
  const _Clipping({
    required this.item,
    required this.article,
    this.onEdit,
    this.maxParagraphs,
    this.tilt = true,
    this.brand = false,
    this.lineHeight = 1.55,
    this.from = 0,
    this.continued = false,
  });

  final NewsItem item;
  final NewsArticle article;

  /// Metin satır aralığı (hikâyede daha sıkı).
  final double lineHeight;

  /// Hikâyenin 2. sayfası: metnin kaldığı paragraftan devam eder; manşet ve
  /// skor kutusu yoktur.
  final int from;
  final bool continued;

  /// Instagram hikâyesinde üst satırın sağında Lig Masası arması ve adı.
  final bool brand;

  /// Instagram hikâyesinde metnin ilk paragrafları.
  final int? maxParagraphs;

  /// Hafif eğik durur (hikâyede düz).
  final bool tilt;

  /// Sorumluya manşeti düzenleme düğmesi.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final a = article;
    final t = item.createdAt?.toLocal();
    final date = t == null
        ? ''
        : '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';
    // Alt satır: Lig Masası arması · adı · tarih (turnuva adı yazılmaz).
    final byline = ['Lig Masası', if (date.isNotEmpty) date].join(' · ');
    final body = TextStyle(
      fontFamily: 'OldStandard',
      color: _ink,
      fontSize: 15,
      height: lineHeight,
    );
    final paper = ClipPath(
      clipper: _TornClipper(item.id.hashCode),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.4, -0.6),
            radius: 1.3,
            colors: [_paper, _paper2],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    continued ? '${a.kicker} · DEVAMI' : a.kicker,
                    style: _cond(
                      12.5,
                      color: _kickRed,
                    ).copyWith(letterSpacing: 1.6),
                  ),
                ),
                if (brand) ...[
                  Image.asset(AppLogo.asset, width: 22, height: 22),
                  const SizedBox(width: 5),
                  Text(
                    'LİG MASASI',
                    style: _cond(
                      13,
                      color: _ink,
                    ).copyWith(fontStyle: FontStyle.italic, letterSpacing: 0.8),
                  ),
                ],
              ],
            ),
            if (!continued) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      a.headline,
                      style: const TextStyle(
                        fontFamily: 'PlayfairDisplay',
                        fontWeight: FontWeight.w900,
                        color: _ink,
                        fontSize: 27,
                        height: 1.08,
                      ),
                    ),
                  ),
                  if (onEdit != null)
                    IconButton(
                      tooltip: 'Haberi düzenle',
                      onPressed: onEdit,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, color: _ink2),
                    ),
                ],
              ),
              if (a.home != null && a.away != null) ...[
                const SizedBox(height: 12),
                _ScoreBox(
                  article: a,
                  time: (item.autoData?['time'] ?? '').toString(),
                  seed: item.id,
                ),
              ],
              // Maç sonucunda skor kutusu zaten var; skor satırı tekrar yazılmaz.
              if (a.deck.isNotEmpty && a.hs == null) ...[
                const SizedBox(height: 10),
                Text(
                  a.deck,
                  style: const TextStyle(
                    fontFamily: 'OldStandard',
                    fontStyle: FontStyle.italic,
                    color: _ink2,
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Container(height: 1, color: _ink.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            for (final p
                in a.paragraphs
                    .skip(from)
                    .take(maxParagraphs ?? a.paragraphs.length))
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: maxParagraphs == null
                    ? SelectableText.rich(_plusSpans(p, body))
                    : Text.rich(_plusSpans(p, body)),
              ),
            const SizedBox(height: 4),
            Container(height: 1, color: _ink.withValues(alpha: 0.35)),
            const SizedBox(height: 5),
            Row(
              children: [
                Image.asset(AppLogo.asset, width: 15, height: 15),
                const SizedBox(width: 6),
                Text(
                  byline,
                  style: const TextStyle(
                    fontFamily: 'OldStandard',
                    color: _ink2,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    Widget tape(double angle) => Transform.rotate(
      angle: angle,
      child: Container(
        width: 66,
        height: 20,
        decoration: BoxDecoration(
          color: const Color(0xFFF0E8C8).withValues(alpha: 0.6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Transform.rotate(
        angle: tilt ? -0.018 : 0,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Color(0x8C000000),
                    blurRadius: 26,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: paper,
            ),
            Positioned(left: 16, top: -6, child: tape(-0.14)),
            Positioned(right: 16, top: -6, child: tape(0.12)),
          ],
        ),
      ),
    );
  }
}

/// Küpürdeki skor kutusu: armalar ve skor (maç gününde saat).
/// Küpürdeki maç kutusu. Takım adları tam görünsün diye iki düzen; hangisi
/// olduğu habere göre sabit (aynı haber hep aynı düzen, haberler arası
/// karışık): A = logo üstte ad altında, saat ortada; B = takımlar alt alta,
/// saat sağ bölmede.
class _ScoreBox extends StatelessWidget {
  const _ScoreBox({
    required this.article,
    required this.time,
    required this.seed,
  });

  final NewsArticle article;
  final String time;
  final String seed;

  bool get _stacked =>
      seed.codeUnits.fold<int>(0, (a, c) => (a + c) & 0x7fffffff).isOdd;

  String get _center {
    final a = article;
    if (a.hs != null) return '${a.hs}–${a.as}';
    return time.length >= 5 ? time.substring(0, 5) : time;
  }

  /// En uzun kelime satıra sığana kadar küçülen takım adı (iki satıra
  /// kadar; kelime ortadan bölünmez).
  Widget _name(ArticleTeam t, TextAlign align, double size) => LayoutBuilder(
    builder: (context, box) {
      final name = t.name.trUpper;
      var style = _cond(size, color: _ink).copyWith(letterSpacing: 0.3);
      final longest = name
          .split(RegExp(r'\s+'))
          .fold('', (a, w) => w.length > a.length ? w : a);
      final width = (TextPainter(
        text: TextSpan(text: longest, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout()).width;
      if (width > box.maxWidth && box.maxWidth > 0) {
        style = style.copyWith(
          fontSize: (size * box.maxWidth / width).clamp(9.0, size),
        );
      }
      return Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: style.copyWith(height: 1.05),
      );
    },
  );

  static const _big = TextStyle(
    fontFamily: 'PlayfairDisplay',
    fontWeight: FontWeight.w900,
    color: _ink,
    fontSize: 26,
    height: 1,
  );

  @override
  Widget build(BuildContext context) =>
      _stacked ? _rows(context) : _columns(context);

  /// A: logo üstte, ad altında; saat / skor ortada.
  Widget _columns(BuildContext context) {
    final a = article;
    Widget team(ArticleTeam t) => Expanded(
      child: Column(
        children: [
          _crest(t, 36),
          const SizedBox(height: 6),
          _name(t, TextAlign.center, 15),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(border: Border.all(color: _ink, width: 1.5)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          team(a.home!),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Text(_center, style: _big),
          ),
          team(a.away!),
        ],
      ),
    );
  }

  /// B: iki takım alt alta tam adla; saat / skor sağ bölmede.
  Widget _rows(BuildContext context) {
    final a = article;
    Widget team(ArticleTeam t) => Row(
      children: [
        _crest(t, 28),
        const SizedBox(width: 10),
        Expanded(child: _name(t, TextAlign.left, 15)),
      ],
    );
    return Container(
      decoration: BoxDecoration(border: Border.all(color: _ink, width: 1.5)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    team(a.home!),
                    const SizedBox(height: 8),
                    team(a.away!),
                  ],
                ),
              ),
            ),
            Container(
              width: 86,
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: _ink, width: 1.5)),
              ),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(_center, style: _big),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _crest(ArticleTeam t, double size) => SizedBox(
    width: size,
    height: size,
    child: t.logo.isEmpty
        ? Icon(Icons.shield_rounded, size: size * 0.8, color: _ink2)
        : WebSafeImage(url: t.logo, fit: BoxFit.contain),
  );
}

/// Üst ve alt kenarı yırtık kâğıt gibi kesen kırpıcı (haber kimliğine göre
/// sabit: her açılışta aynı yırtık).
class _TornClipper extends CustomClipper<Path> {
  _TornClipper(this.seed);

  final int seed;

  @override
  Path getClip(Size size) {
    final r = math.Random(seed);
    const steps = 34;
    const depth = 5.0;
    final p = Path()..moveTo(0, r.nextDouble() * depth);
    for (var i = 1; i <= steps; i++) {
      p.lineTo(size.width * i / steps, r.nextDouble() * depth);
    }
    for (var i = steps; i >= 0; i--) {
      p.lineTo(size.width * i / steps, size.height - r.nextDouble() * depth);
    }
    return p..close();
  }

  @override
  bool shouldReclip(covariant _TornClipper old) => old.seed != seed;
}

/// Haberi düzenleme: manşet (hazır önerilerle) ve metin; otomatiğe dönüş.
/// (manşet, metin) döndürür; '' = kurallarla yazılan.
typedef _HeadlineResult = ({
  String headline,
  String article,
  List<Object>? photos,
});

class _HeadlineSheet extends StatefulWidget {
  const _HeadlineSheet({
    required this.current,
    required this.currentBody,
    required this.autoBody,
    required this.suggestions,
    required this.custom,
    this.photos,
    this.matchId,
  });

  final String current;

  /// Maç sonu haberinin maçı: "Maç Fotoğraflarından Seç" listesi.
  final String? matchId;
  final String currentBody;

  /// Maç sonu haberi: mevcut fotoğraflar (null = fotoğraf düzenlenmez).
  final List<String>? photos;
  final String autoBody;
  final List<String> suggestions;

  /// Manşet ya da metin elle yazılmış mı.
  final bool custom;

  @override
  State<_HeadlineSheet> createState() => _HeadlineSheetState();
}

class _HeadlineSheetState extends State<_HeadlineSheet> {
  late final _ctrl = TextEditingController(text: _plain(widget.current));
  late final _body = TextEditingController(text: _plain(widget.currentBody));

  /// Fotoğraflar: kayıtlı adres (String) ya da yeni seçilen dosya (XFile).
  late final List<Object> _photos = [...?widget.photos];
  bool _photosChanged = false;
  static const _maxPhotos = 5;

  Future<void> _pickPhotos() async {
    final room = _maxPhotos - _photos.length;
    if (room <= 0) return;
    final files = await ImagePicker().pickMultiImage(
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 82,
      limit: room > 1 ? room : null,
    );
    if (files.isEmpty || !mounted) return;
    setState(() {
      _photos.addAll(files.take(room));
      _photosChanged = true;
    });
  }

  /// "Fotoğraf Ekle": maçın galerisi ya da telefon.
  Future<void> _addPhotoChoice() async {
    final accent = _accent();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      backgroundColor: _card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: accent),
              title: const Text(
                'Maç Fotoğraflarından Seç',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () => Navigator.pop(ctx, 'match'),
            ),
            ListTile(
              leading: Icon(Icons.smartphone_rounded, color: accent),
              title: const Text(
                'Telefondan Seç',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () => Navigator.pop(ctx, 'phone'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'match') await _pickMatchPhotos();
    if (choice == 'phone') await _pickPhotos();
  }

  /// Bu maçın ve iki takımın önceki maçlarının fotoğraflarından seçim.
  Future<void> _pickMatchPhotos() async {
    final id = widget.matchId;
    final room = _maxPhotos - _photos.length;
    if (id == null || room <= 0) return;
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (_) => _MatchPhotoPicker(
        matchId: id,
        room: room,
        taken: {
          for (final p in _photos)
            if (p is String) p,
        },
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      _photos.addAll(picked.take(room));
      _photosChanged = true;
    });
  }

  Widget _photoStrip(Color accent) {
    Widget thumb(Object p, int i) {
      final Widget image = p is String
          ? WebSafeImage(url: p, fit: BoxFit.cover)
          : (kIsWeb
                ? Image.network((p as XFile).path, fit: BoxFit.cover)
                : Image(
                    image: pickedImageProvider(p as XFile),
                    fit: BoxFit.cover,
                  ));
      return Stack(
        children: [
          ClipRRect(
            borderRadius: AppStyle.r(10),
            child: SizedBox(width: 92, height: 92, child: image),
          ),
          if (i == 0)
            Positioned(
              left: 4,
              bottom: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: AppStyle.r(6),
                ),
                child: Text(
                  'KAPAK',
                  style: TextStyle(
                    color: kAdminOnAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          Positioned(
            right: 4,
            top: 4,
            child: Material(
              color: _bg.withValues(alpha: 0.85),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() {
                  _photos.removeAt(i);
                  _photosChanged = true;
                }),
                child: const SizedBox(
                  width: 28,
                  height: 28,
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < _photos.length; i++) ...[
            thumb(_photos[i], i),
            const SizedBox(width: 8),
          ],
          if (_photos.length < _maxPhotos)
            InkWell(
              borderRadius: AppStyle.r(10),
              onTap: widget.matchId == null ? _pickPhotos : _addPhotoChoice,
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: _bg,
                  borderRadius: AppStyle.r(10),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined, color: accent),
                    const SizedBox(height: 4),
                    const Text(
                      'Telefondan Ekle',
                      style: TextStyle(color: _soft, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Satır kırılmasın diye eklenen görünmez işaretler alanda görünmez.
  static String _plain(String s) =>
      s.replaceAll('\u2060', '').replaceAll('\u00A0', ' ');

  @override
  void dispose() {
    _ctrl.dispose();
    _body.dispose();
    super.dispose();
  }

  InputDecoration get _field => InputDecoration(
    filled: true,
    fillColor: _bg,
    counterStyle: const TextStyle(color: _muted),
    border: OutlineInputBorder(
      borderRadius: AppStyle.r(12),
      borderSide: BorderSide.none,
    ),
  );

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: const TextStyle(
        color: _muted,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    final auto = _plain(
      widget.suggestions.isEmpty ? '' : widget.suggestions.first,
    );
    final autoBody = _plain(widget.autoBody);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'HABERİ DÜZENLE',
                  style: _cond(18).copyWith(letterSpacing: 1),
                ),
                const SizedBox(height: 12),
                _label('MANŞET'),
                TextField(
                  controller: _ctrl,
                  maxLength: 140,
                  maxLines: 3,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                  decoration: _field,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in widget.suggestions)
                      ActionChip(
                        label: Text(_plain(s)),
                        labelStyle: const TextStyle(color: _soft, fontSize: 13),
                        backgroundColor: _card2,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                        onPressed: () => setState(() => _ctrl.text = _plain(s)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _label('HABER METNİ · paragraflar arasında boş satır'),
                TextField(
                  controller: _body,
                  maxLength: 4000,
                  minLines: 6,
                  maxLines: 14,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.4,
                  ),
                  decoration: _field,
                ),
                if (widget.photos != null) ...[
                  const SizedBox(height: 12),
                  _label('FOTOĞRAFLAR · en fazla $_maxPhotos, ilki kapak'),
                  _photoStrip(accent),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (widget.custom)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop((
                          headline: '',
                          article: '',
                          photos: _photosChanged ? _photos : null,
                        )),
                        child: const Text(
                          'Otomatiğe dön',
                          style: TextStyle(color: _muted),
                        ),
                      ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: kAdminOnAccent,
                      ),
                      onPressed: () {
                        final t = _ctrl.text.trim();
                        final b = _body.text.trim();
                        // Otomatikle aynıysa elle yazılmış sayılmaz.
                        Navigator.of(context).pop((
                          headline: t == auto ? '' : t,
                          article: b == autoBody ? '' : b,
                          photos: _photosChanged ? _photos : null,
                        ));
                      },
                      child: const Text('Kaydet'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Instagram hikâyesi: 9:16 görsel (fotoğraf + gazete küpürü) önizlenir,
/// "Hikâyede paylaş" ile Instagram'ın hikâye ekranı açılır.
class _NewsStoryScreen extends StatefulWidget {
  const _NewsStoryScreen({
    required this.item,
    required this.article,
    this.initialPhoto = 0,
    this.card = false,
  });

  final NewsItem item;
  final NewsArticle article;
  final int initialPhoto;

  /// true: WhatsApp vb. için 4:5 görsel, altında manşet ve haber linki.
  final bool card;

  @override
  State<_NewsStoryScreen> createState() => _NewsStoryScreenState();
}

class _NewsStoryScreenState extends State<_NewsStoryScreen> {
  final _shot = GlobalKey();
  bool _busy = false;

  /// Uzun haber iki hikâyeye bölünür: görünen sayfa (0 / 1).
  int _page = 0;

  /// Görsel biçimi: küpür (gazete küpürü) ya da tabela (büyük skor). Son
  /// seçim oturum boyunca hatırlanır.
  static bool _lastTabela = false;
  late bool _tabela = _canTabela && _lastTabela;

  /// Tabela yalnız iki takımlı maç haberinde (maç sonucu ya da maç önü).
  bool get _canTabela =>
      widget.article.home != null &&
      widget.article.away != null &&
      (widget.item.isMatchResult || widget.item.isMatchPreview);

  /// Paylaşılacak görsel sayısı (tabela hep tek görsel).
  int get _pages => _tabela ? 1 : _storyPlan().length;

  /// Küpürde gösterilen haber: editörün 3-4 cümlelik özeti; özet yoksa ve
  /// metin tek hikâyeye sığmıyorsa spot; ikisi de yoksa metnin tamamı.
  late final NewsArticle _view = () {
    final a = widget.article;
    final short = a.summary.isNotEmpty
        ? a.summary
        : (a.deck.isNotEmpty && _planFor(a).length > 1 ? a.deck : '');
    return short.isEmpty ? a : a.withBody(short).withDeck('');
  }();

  /// Hikâyede kullanılacak fotoğraf (birden fazlaysa seçilir).
  late int _photo = widget.initialPhoto.clamp(
    0,
    widget.item.imageUrls.isEmpty ? 0 : widget.item.imageUrls.length - 1,
  );

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final boundary =
          _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: 1080 / boundary.size.width,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Görsel oluşturulamadı.');
      ShareLog.about('news', ref: widget.item.id);
      final bytes = data.buffer.asUint8List();
      if (widget.card) {
        final n = widget.item;
        await ShareLog.sheet(
          ShareParams(
            files: [
              XFile.fromData(bytes, mimeType: 'image/png', name: 'haber.png'),
            ],
            fileNameOverrides: const ['haber.png'],
            text: '${widget.article.headline}\n${newsLink(n)}',
          ),
        );
        return;
      }
      final ok = await InstagramShare.share(bytes, story: true);
      if (!ok) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Instagram açılamadı.')),
        );
      } else if (_pages > _page + 1 && mounted) {
        // 1/2 paylaşıldı: sıradaki sayfa hazır.
        setState(() => _page++);
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Instagram\'a aktarılamadı: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.card ? 'Görsel olarak paylaş' : 'Instagram hikâyesi',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_canTabela) _styleChips(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FittedBox(
                  child: RepaintBoundary(
                    key: _shot,
                    child: SizedBox(
                      width: 360,
                      // WhatsApp küpürü haberin boyuna göre uzar (en az
                      // 4:5); tabela WhatsApp'ta 4:5, hikâyede 9:16.
                      height: widget.card ? (_tabela ? 450 : null) : 640,
                      child: _tabela
                          ? _board(n, widget.card ? 450 : 640)
                          : widget.card
                          ? _shareCard(n)
                          : _story(n),
                    ),
                  ),
                ),
              ),
            ),
            if (!widget.card && _pages > 1) _pageChips(),
            if (n.imageUrls.length > 1) _photoPicker(n.imageUrls),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.card
                        ? const Color(0xFF128C7E)
                        : const Color(0xFFDD2A7B),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _busy ? null : _share,
                  icon: Icon(
                    widget.card
                        ? Icons.send_outlined
                        : Icons.camera_alt_outlined,
                  ),
                  label: Text(
                    _busy
                        ? 'Hazırlanıyor…'
                        : (widget.card
                              ? 'PAYLAŞ'
                              : _pages > 1
                              ? 'HİKÂYEDE PAYLAŞ · ${_page + 1}/$_pages'
                              : 'HİKÂYEDE PAYLAŞ'),
                    style: const TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                widget.card
                    ? 'Görsel, manşet ve haberin linkiyle gider.'
                    : _pages > 1
                    ? 'Haber uzun olduğu için $_pages hikâyeye bölündü: '
                          'sırayla paylaş.'
                    : 'Instagram\'da o an açık olan hesaptan paylaşılır.',
                style: const TextStyle(color: _muted, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Görsel biçimi seçimi: Küpür ya da Tabela.
  Widget _styleChips() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final t in const [false, true])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text(t ? 'Tabela' : 'Küpür'),
              selected: _tabela == t,
              onSelected: (_) => setState(() {
                _tabela = t;
                _lastTabela = t;
                _page = 0;
              }),
            ),
          ),
      ],
    ),
  );

  /// Uzun haberde hikâye sayfası seçimi (1/2, 2/2).
  Widget _pageChips() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _pages; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text('${i + 1}/$_pages'),
              selected: _page == i,
              onSelected: (_) => setState(() => _page = i),
            ),
          ),
      ],
    ),
  );

  /// Fotoğraf seçimi: küçük kareler, seçili olan çerçeveli.
  Widget _photoPicker(List<String> urls) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: Text(
            'FOTOĞRAF SEÇ',
            style: TextStyle(
              color: _muted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        SizedBox(
          height: 60,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: urls.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final on = i == _photo;
              return GestureDetector(
                onTap: () => setState(() => _photo = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 80,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: on ? const Color(0xFFDD2A7B) : Colors.white24,
                      width: on ? 2.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: WebSafeImage(url: urls[i], fit: BoxFit.cover),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );

  /// Üstteki fotoğraf: takım fotoğrafı kırpılmaz (kenardaki oyuncular da
  /// görünür); boşluğu aynı fotoğrafın bulanık hâli doldurur.
  Widget _photoHeader(NewsItem n, {Alignment align = Alignment.topCenter}) =>
      n.imageUrls.isEmpty
      ? NewsVisual(item: n)
      : Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: WebSafeImage(url: n.imageUrls[_photo], fit: BoxFit.cover),
            ),
            ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
            Align(
              alignment: align,
              child: WebSafeImage(
                url: n.imageUrls[_photo],
                fit: BoxFit.contain,
              ),
            ),
          ],
        );

  /// Hikâyenin üst bandı: turnuva logosu ve adı ortada (fotoğraf üstünde
  /// okunsun diye koyu geçişli).
  Widget _storyLeague(NewsItem n, {bool tight = false}) {
    final logo = (n.leagueLogoUrl ?? '').trim();
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xAA000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, tight ? 10 : 12, 16, tight ? 4 : 18),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (logo.isNotEmpty) ...[
              WebSafeImage(url: logo, width: 30, height: 30),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                n.leagueName.trUpper,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _cond(
                  16,
                  color: Colors.white,
                ).copyWith(letterSpacing: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Hikâyenin alt satırı: Lig Masası arması ve adı, büyük puntoyla ortada.
  Widget _storyBrand() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Image.asset(AppLogo.asset, width: 30, height: 30),
      const SizedBox(width: 8),
      Text(
        'LİG MASASI',
        style: _cond(
          22,
          color: Colors.white,
        ).copyWith(fontStyle: FontStyle.italic, letterSpacing: 1.2),
      ),
    ],
  );

  /// Alt satır: turnuva logosu ve adı (görselde ayrıca site adresi).
  Widget _footer(NewsItem n, {bool site = false}) {
    final logo = (n.leagueLogoUrl ?? '').trim();
    return Row(
      children: [
        if (logo.isNotEmpty) ...[
          WebSafeImage(url: logo, width: 26, height: 26),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            n.leagueName.trUpper,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _cond(14, color: _soft).copyWith(letterSpacing: 0.8),
          ),
        ),
        if (site)
          Text(
            'ligmasasi.com',
            style: _cond(13, color: _muted).copyWith(letterSpacing: 0.4),
          ),
      ],
    );
  }

  /// WhatsApp görseli: fotoğraf, üzerinde küpür (tüm paragraflar), altta
  /// turnuva. En az 4:5; haber uzunsa görsel aşağı doğru uzar.
  Widget _shareCard(NewsItem n) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0B1220), Color(0xFF0F172A)],
      ),
    ),
    child: Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 190,
          child: _photoHeader(n),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 450),
          child: Padding(
            padding: const EdgeInsets.only(top: 150, bottom: 44),
            child: SizedBox(
              width: 360,
              child: _Clipping(
                item: n,
                article: _view,
                maxParagraphs: _view.paragraphs.length,
                tilt: false,
                brand: true,
              ),
            ),
          ),
        ),
        Positioned(
          left: 18,
          right: 18,
          bottom: 10,
          child: _footer(n, site: true),
        ),
      ],
    ),
  );

  /// Hikâye sayfaları: [başlangıç, bitiş) paragraf aralıkları. Önce tümü tek
  /// sayfaya okunur ölçekte (>= 0,66) sığıyor mu bakılır; sığmıyorsa 2, o da
  /// yetmezse 3 sayfaya bölünür (hepsi okunur kalacak en dengeli yerden).
  /// 3 sayfaya da sığmayan çok uzun haberde sondaki paragraflar atılır.
  List<(int, int)> _storyPlan() => _planFor(_view);

  List<(int, int)> _planFor(NewsArticle a) {
    const baseW = 420.0, pad = 36.0, availW = 320.0, availH = 384.0;
    final tw = baseW - pad;
    double h(String t, TextStyle st) {
      final tp = TextPainter(
        text: _plusSpans(t, st),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
      )..layout(maxWidth: tw);
      return tp.height;
    }

    const body = TextStyle(
      fontFamily: 'OldStandard',
      fontSize: 15,
      height: 1.42,
    );
    final head = h(
      a.headline,
      const TextStyle(
        fontFamily: 'PlayfairDisplay',
        fontWeight: FontWeight.w900,
        fontSize: 27,
        height: 1.08,
      ),
    );
    // Küpürün paragraf dışı yüksekliği: 1. sayfada manşet + skor kutusu.
    var fixed1 = 44.0 + 22 + 6 + head + 21 + 4 + 28 + 10;
    if (a.home != null && a.away != null) fixed1 += 12 + 120;
    if (a.deck.isNotEmpty && a.hs == null) {
      fixed1 += 10 + h(a.deck, body.copyWith(fontStyle: FontStyle.italic));
    }
    final fixed2 = 44.0 + 22 + 21 + 4 + 28 + 10;
    final ph = [for (final p in a.paragraphs) h(p, body) + 9];
    double sum(int from, int to) {
      var t = 0.0;
      for (var i = from; i < to; i++) {
        t += ph[i];
      }
      return t;
    }

    double scale(double fixed, int from, int to) =>
        (availH / (fixed + sum(from, to))).clamp(0.0, availW / baseW);
    const minScale = 0.66;
    final n = ph.length;
    if (n == 0 || scale(fixed1, 0, n) >= minScale) return [(0, n)];
    double sc(int page, int from, int to) =>
        scale(page == 0 ? fixed1 : fixed2, from, to);
    // İki sayfa: ikisi de okunur kalan bölünmeler arasında en büyük ölçek.
    var best2 = -1;
    var bestScale = 0.0;
    for (var k = 1; k < n; k++) {
      final m = math.min(sc(0, 0, k), sc(1, k, n));
      if (m >= minScale && m > bestScale) {
        best2 = k;
        bestScale = m;
      }
    }
    if (best2 > 0) return [(0, best2), (best2, n)];
    // Üç sayfa: aynı ölçüt.
    var b1 = -1, b2 = -1;
    bestScale = 0.0;
    for (var k1 = 1; k1 < n - 1; k1++) {
      for (var k2 = k1 + 1; k2 < n; k2++) {
        final m = math.min(sc(0, 0, k1), math.min(sc(1, k1, k2), sc(1, k2, n)));
        if (m >= minScale && m > bestScale) {
          b1 = k1;
          b2 = k2;
          bestScale = m;
        }
      }
    }
    if (b1 > 0) return [(0, b1), (b1, b2), (b2, n)];
    // Çok uzun: her sayfaya okunur kalacak kadar paragraf, gerisi atılır.
    final out = <(int, int)>[];
    var from = 0;
    for (var page = 0; page < 3 && from < n; page++) {
      var to = from + 1;
      while (to < n && sc(page, from, to + 1) >= minScale) {
        to++;
      }
      out.add((from, to));
      from = to;
    }
    return out;
  }

  /// Tabela: üstte fotoğraf, üzerinde turnuva ve tür etiketi; armalar ve
  /// büyük skor (maç önünde saat), altında takım takım goller, manşet ve
  /// (hikâyede) spot. Hikâye 9:16 (640), WhatsApp 4:5 (450).
  Widget _board(NewsItem n, double height) {
    final a = widget.article;
    final story = height > 500;
    final photoH = story ? 300.0 : 200.0;
    final goals = n.isMatchResult
        ? NewsArticle.goalRows(n)
        : const <({bool home, String minutes, String name, bool og})>[];
    final time = (n.autoData?['time'] ?? '').toString();
    final center = a.hs != null
        ? '${a.hs}–${a.as}'
        : (time.length >= 5 ? time.substring(0, 5) : time);
    final deck = a.deck.isNotEmpty ? a.deck : a.summary;
    const headStyle = TextStyle(
      fontFamily: 'PlayfairDisplay',
      fontWeight: FontWeight.w900,
      color: Colors.white,
      fontSize: 27,
      height: 1.08,
    );
    final headTp = TextPainter(
      text: TextSpan(text: a.headline, style: headStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    final headW = headTp.width;
    headTp.dispose();
    final oneLine = headW <= (360 - 44) * 27 / 18;
    final body = TextStyle(
      fontFamily: AppFonts.body,
      fontWeight: FontWeight.w500,
      color: const Color(0xFFCBD5E1),
      fontSize: 13,
      height: 1.3,
    );

    Widget crest(ArticleTeam t) => SizedBox(
      width: 60,
      height: 60,
      child: t.logo.isEmpty
          ? const Icon(Icons.shield_rounded, size: 50, color: Colors.white54)
          : WebSafeImage(url: t.logo, fit: BoxFit.contain),
    );
    Widget team(ArticleTeam t) => SizedBox(
      width: 104,
      child: Column(
        children: [
          crest(t),
          const SizedBox(height: 7),
          Text(
            t.name.trUpper,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: _cond(
              13,
              color: _soft,
            ).copyWith(letterSpacing: 0.4, height: 1.1),
          ),
        ],
      ),
    );
    Widget goalCol(bool home) => Column(
      crossAxisAlignment: home
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        for (final g in goals)
          if (g.home == home)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (home && g.minutes.isNotEmpty)
                      TextSpan(
                        text: '${g.minutes}  ',
                        style: _cond(13.5, color: _amber),
                      ),
                    TextSpan(text: g.og ? '${g.name} (k.k.)' : g.name),
                    if (!home && g.minutes.isNotEmpty)
                      TextSpan(
                        text: '  ${g.minutes}',
                        style: _cond(13.5, color: _amber),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: home ? TextAlign.left : TextAlign.right,
                style: body,
              ),
            ),
      ],
    );

    final lower = SizedBox(
      width: 360,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                team(a.home!),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        center,
                        style: _cond(
                          a.hs != null ? 64 : 46,
                        ).copyWith(height: 1),
                      ),
                    ),
                  ),
                ),
                team(a.away!),
              ],
            ),
            if (goals.isNotEmpty) ...[
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: goalCol(true)),
                  const SizedBox(width: 14),
                  Expanded(child: goalCol(false)),
                ],
              ),
            ],
            SizedBox(height: story ? 18 : 12),
            // Manşet tek satıra sığacak kadar küçülür; 18 punto altına
            // inecekse iki satırda kalır.
            if (oneLine)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(a.headline, maxLines: 1, style: headStyle),
              )
            else
              Text(a.headline, style: headStyle),
            if (story && deck.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                deck,
                style: body.copyWith(
                  fontSize: 13.5,
                  height: 1.42,
                  color: _muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B1220), Color(0xFF0F172A)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoH,
            // Fotoğraf alta yaslanır: üstteki turnuva adı ve tür etiketi
            // oyuncuların başına değil, fotoğrafın üstündeki boşluğa düşer.
            child: _photoHeader(n, align: Alignment.bottomCenter),
          ),
          // Fotoğrafın altı zemine kararır (skor ve armalar okunur).
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: photoH + 1,
            child: const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.4, 1],
                    colors: [Color(0x000B1220), Color(0xFF0B1220)],
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Column(
              children: [
                _storyLeague(n, tight: true),
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB91C1C),
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x73000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    a.kicker,
                    style: _cond(12.5).copyWith(letterSpacing: 1.6),
                  ),
                ),
                // Armalar fotoğrafın alt kenarına biner.
                SizedBox(height: story ? 150 : 56),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: lower,
                  ),
                ),
                const SizedBox(height: 8),
                _storyBrand(),
                SizedBox(height: story ? 14 : 10),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _story(NewsItem n) {
    final plan = _storyPlan();
    final r = plan[_page.clamp(0, plan.length - 1)];
    return _storyBody(n, r.$1, r.$2, continued: r.$1 > 0);
  }

  Widget _storyBody(NewsItem n, int from, int to, {required bool continued}) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B1220), Color(0xFF0F172A)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 300,
            child: _photoHeader(n),
          ),
          // Üstte ortada turnuva logosu ve adı.
          Positioned(left: 0, right: 0, top: 0, child: _storyLeague(n)),
          Positioned(
            // Yanlarda 20'şer boşluk: kısa haberde küpür kenardan kenara
            // uzamaz, en fazla ekranın ~%90'ı olur.
            left: 20,
            right: 20,
            // Küpür skorun hemen altından başlar (taban genişlik 420: metin
            // daha az satıra yayılır, ölçek büyür).
            top: 200,
            bottom: 56,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: 420,
                child: _Clipping(
                  item: n,
                  article: _view,
                  from: from,
                  maxParagraphs: to - from,
                  continued: continued,
                  lineHeight: 1.42,
                  tilt: false,
                ),
              ),
            ),
          ),
          // Altta ortada Lig Masası arması ve adı (büyük).
          Positioned(left: 18, right: 18, bottom: 12, child: _storyBrand()),
        ],
      ),
    );
  }
}

/// Haber fotoğrafının sağ üstündeki Düzenle düğmesi (yetkili).
class _HeroEditButton extends StatelessWidget {
  const _HeroEditButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.62),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(10, 6, 12, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_rounded, color: Colors.white, size: 16),
              SizedBox(width: 6),
              Text(
                'Düzenle',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Maç sonu haberi için fotoğraf seçimi: bu maçın ve iki takımın aynı
/// turnuvadaki önceki maçlarının fotoğrafları (yeniden eskiye, maç maç).
/// En fazla [room] fotoğraf seçilir; seçilen adresler döner.
class _MatchPhotoPicker extends StatefulWidget {
  const _MatchPhotoPicker({
    required this.matchId,
    required this.room,
    required this.taken,
  });

  final String matchId;
  final int room;

  /// Haberde zaten olan fotoğraflar (seçilemez).
  final Set<String> taken;

  @override
  State<_MatchPhotoPicker> createState() => _MatchPhotoPickerState();
}

class _MatchPhotoPickerState extends State<_MatchPhotoPicker> {
  late final Future<List<Map<String, dynamic>>> _rows = Supabase.instance.client
      .rpc('result_news_photo_choices', params: {'p_match_id': widget.matchId})
      .then((v) => List<Map<String, dynamic>>.from(v as List));
  final _picked = <String>[];

  void _toggle(String url) {
    setState(() {
      if (_picked.remove(url)) return;
      if (_picked.length < widget.room) _picked.add(url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    final h = MediaQuery.sizeOf(context).height;
    return SafeArea(
      child: SizedBox(
        height: h * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Maç Fotoğrafları · ${_picked.length}/${widget.room}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_picked),
                    child: const Text('Ekle'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _rows,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return const Center(
                      child: Text(
                        'Fotoğraflar okunamadı.',
                        style: TextStyle(color: _soft),
                      ),
                    );
                  }
                  final rows = snap.data;
                  if (rows == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (rows.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Bu maçta ve takımların önceki maçlarında '
                          'fotoğraf yok.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _soft),
                        ),
                      ),
                    );
                  }
                  // Maç maç gruplar (sıra sunucudan: önce bu maç, sonra
                  // yeniden eskiye).
                  final groups = <String, List<Map<String, dynamic>>>{};
                  for (final r in rows) {
                    groups.putIfAbsent('${r['match_id']}', () => []).add(r);
                  }
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    children: [
                      for (final g in groups.values) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                          child: Text(
                            _title(g.first),
                            style: const TextStyle(
                              color: _soft,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        GridView.count(
                          crossAxisCount: 3,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            for (final r in g) _tile('${r['url']}', accent),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _title(Map<String, dynamic> r) {
    if (r['is_current'] == true) return 'BU MAÇ';
    final week = r['week'];
    final home = '${r['home_name'] ?? ''}'.trim();
    final away = '${r['away_name'] ?? ''}'.trim();
    final teams = home.isEmpty && away.isEmpty ? '' : '$home – $away';
    final w = week == null ? '' : '$week. HAFTA';
    return [w, teams].where((x) => x.isNotEmpty).join(' · ');
  }

  Widget _tile(String url, Color accent) {
    final taken = widget.taken.contains(url);
    final i = _picked.indexOf(url);
    final on = i >= 0;
    return GestureDetector(
      onTap: taken ? null : () => _toggle(url),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: AppStyle.r(8),
            child: Opacity(
              opacity: taken ? 0.35 : 1,
              child: WebSafeImage(url: url, fit: BoxFit.cover),
            ),
          ),
          if (on)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: AppStyle.r(8),
                border: Border.all(color: accent, width: 3),
              ),
            ),
          if (on || taken)
            Positioned(
              right: 5,
              top: 5,
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: taken ? Colors.black54 : accent,
                  shape: BoxShape.circle,
                ),
                child: taken
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: kAdminOnAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
