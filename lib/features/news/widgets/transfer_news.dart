import 'package:flutter/material.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/team_crest.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/models/league_extras.dart';
import '../news_article.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

// Transfer haberi (not 37): iki takımın renkleri, ortada futbolcunun dekupesi
// (yoksa fotoğrafı, o da yoksa baş harfleri), armalar ve TRANSFER etiketi.

class _Side {
  const _Side(this.name, this.logo, this.color);

  final String name;
  final String logo;
  final Color color;

  static _Side? of(Object? v) {
    if (v is! Map) return null;
    return _Side(
      (v['name'] ?? '').toString(),
      (v['logo'] ?? '').toString(),
      TeamPalette.of(
        v['color']?.toString(),
        v['color2']?.toString(),
      ).background,
    );
  }
}

/// Haber kapağı: listede küçük kare ([compact]) ya da geniş görsel.
class TransferNewsVisual extends StatelessWidget {
  const TransferNewsVisual({
    super.key,
    required this.item,
    this.compact = false,
  });

  final NewsItem item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = item.autoData ?? const {};
    final from = _Side.of(d['from']);
    final to = _Side.of(d['to']) ?? _Side('', '', AppStyle.c(0xFF1E293B));
    final name = (d['name'] ?? '').toString();
    final cutout = (d['cutout'] ?? '').toString();
    final photo = (d['photo'] ?? '').toString();
    final left = from?.color ?? AppStyle.c(0xFF334155);
    final bg = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [left, left, AppStyle.c(0xFF0B1220), to.color, to.color],
          stops: const [0, 0.44, 0.5, 0.56, 1],
        ),
      ),
    );
    Widget player(double h) {
      if (cutout.isNotEmpty) {
        return SizedBox(
          height: h,
          child: WebSafeImage(url: cutout, fit: BoxFit.contain),
        );
      }
      final s = h * 0.62;
      return Container(
        width: s,
        height: s,
        margin: EdgeInsets.only(bottom: h * 0.18),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          color: AppStyle.c(0xFF1E293B),
        ),
        clipBehavior: Clip.antiAlias,
        child: photo.isNotEmpty
            ? WebSafeImage(url: photo, fit: BoxFit.cover)
            : Center(
                child: Text(
                  name
                      .split(RegExp(r'\s+'))
                      .where((w) => w.isNotEmpty)
                      .take(2)
                      .map((w) => w[0])
                      .join()
                      .trUpper,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: s * 0.32,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
      );
    }

    if (compact) {
      return Stack(
        fit: StackFit.expand,
        children: [
          bg,
          Align(alignment: Alignment.bottomCenter, child: player(64)),
        ],
      );
    }
    Widget crest(_Side? s, {required bool faded}) => s == null
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: AppStyle.r(999),
            ),
            child: const Text(
              'SERBEST',
              style: TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
              ),
            ),
          )
        : Opacity(
            opacity: faded ? 0.8 : 1,
            child: SizedBox(
              width: 74,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TeamCrest(
                    name: s.name,
                    logoUrl: s.logo,
                    size: 46,
                    circle: true,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    s.name.trUpper,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      shadows: [Shadow(blurRadius: 6)],
                    ),
                  ),
                ],
              ),
            ),
          );
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight.isFinite ? c.maxHeight : 220.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            bg,
            Align(alignment: Alignment.bottomCenter, child: player(h * 0.82)),
            Positioned(left: 10, top: 10, child: crest(from, faded: true)),
            Positioned(right: 10, top: 10, child: crest(to, faded: false)),
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xC0050810),
                    borderRadius: AppStyle.r(999),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'TRANSFER',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: kAdminAccent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppStyle.c(0x000B1220), AppStyle.c(0xF20B1220)],
                  ),
                ),
                child: Text(
                  name.trUpper,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 1,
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

Future<void> openTransferNews(BuildContext context, NewsItem item) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TransferNewsScreen'),
        builder: (_) => StyleScope(child: TransferNewsScreen(item: item)),
      ),
    );

/// Transfer haberi detayı: büyük görsel, başlık, tarih.
class TransferNewsScreen extends StatelessWidget {
  const TransferNewsScreen({super.key, required this.item});

  final NewsItem item;

  @override
  Widget build(BuildContext context) {
    final d = item.autoData ?? const {};
    final pos = (d['position'] ?? '').toString();
    final body = item.content.contains('\n')
        ? item.content.substring(item.content.indexOf('\n')).trim()
        : '';
    return AdminPageScaffold(
      title: 'Transfer',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          ClipRRect(
            borderRadius: AppStyle.r(18),
            child: SizedBox(height: 300, child: TransferNewsVisual(item: item)),
          ),
          const SizedBox(height: 14),
          Text(
            'TRANSFER',
            style: TextStyle(
              color: kAdminAccent,
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            NewsArticle.headlineOf(item),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (pos.isNotEmpty) pos,
              if (item.leagueName.isNotEmpty) item.leagueName,
              if (body.isNotEmpty) body,
            ].join(' · '),
            style: const TextStyle(color: Colors.white60, fontSize: 13.5),
          ),
        ],
      ),
    );
  }
}
