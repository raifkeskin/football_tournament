import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/models/league_extras.dart';
import '../news_article.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

// Sponsorlu haber (not 45): akışta en üstte sarı bantlı kart, ayrı detay
// ekranı (yorum/tepki yok), düğme (site / ara / WhatsApp), görüntülenme ve
// tıklama sayımı (news_sponsor_track).

const _amberBg = Color(0xFFFEF3C7);
const _amberInk = Color(0xFF92400E);
const _amber = Color(0xFFFBBF24);

/// Sponsorlu haber düğmesi: bağlantı türüne göre ad ve ikon.
enum SponsorCta { site, call, whatsapp }

SponsorCta? sponsorCtaOf(String? link) {
  final l = (link ?? '').trim();
  if (l.isEmpty) return null;
  if (l.startsWith('tel:')) return SponsorCta.call;
  if (l.contains('wa.me/')) return SponsorCta.whatsapp;
  return SponsorCta.site;
}

String sponsorCtaLabel(SponsorCta c) => switch (c) {
  SponsorCta.site => 'Siteye Git',
  SponsorCta.call => 'Ara',
  SponsorCta.whatsapp => 'WhatsApp',
};

IconData sponsorCtaIcon(SponsorCta c) => switch (c) {
  SponsorCta.site => Icons.north_east_rounded,
  SponsorCta.call => Icons.call_rounded,
  SponsorCta.whatsapp => Icons.chat_rounded,
};

/// Bu oturumda sayılan görüntülenmeler (aynı haber bir kez).
final Set<String> _viewed = {};

void _track(String newsId, {required bool click}) {
  if (!click && !_viewed.add(newsId)) return;
  Supabase.instance.client
      .rpc(
        'news_sponsor_track',
        params: {'p_news': newsId, 'p_click': click},
      )
      .then((_) {}, onError: (_) {});
}

Future<void> _openCta(NewsItem n) async {
  final uri = Uri.tryParse(n.linkUrl ?? '');
  if (uri == null) return;
  _track(n.id, click: true);
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

String _bodyOf(NewsItem n) {
  final head = (n.headline ?? '').trim();
  var body = n.content.trim();
  if (head.isNotEmpty && body.startsWith(head)) {
    body = body.substring(head.length).trim();
  } else if (head.isEmpty) {
    final nl = body.indexOf('\n');
    body = nl > 0 ? body.substring(nl).trim() : '';
  }
  return body;
}

/// "SPONSORLU · REKLAM" bandı.
class SponsoredBand extends StatelessWidget {
  const SponsoredBand({super.key, required this.item, this.radius = 0});

  final NewsItem item;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: _amberBg,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Row(
      children: [
        const Icon(Icons.campaign_rounded, size: 15, color: _amberInk),
        const SizedBox(width: 6),
        const Text(
          'SPONSORLU · REKLAM',
          style: TextStyle(
            color: _amberInk,
            fontSize: 11.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.1,
          ),
        ),
        const Spacer(),
        if (item.sponsorName.isNotEmpty)
          Flexible(
            child: Text(
              item.sponsorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _amberInk,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    ),
  );
}

class _Logo extends StatelessWidget {
  const _Logo({required this.url, this.size = 44});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: AppStyle.r(10),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: url == null
        ? const Icon(Icons.storefront_rounded, color: Color(0xFF64748B))
        : WebSafeImage(url: url!, fit: BoxFit.contain),
  );
}

class _CtaButton extends StatelessWidget {
  const _CtaButton({required this.item, this.dark = true});

  final NewsItem item;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final c = sponsorCtaOf(item.linkUrl);
    if (c == null) return const SizedBox.shrink();
    return SizedBox(
      height: 46,
      child: FilledButton.icon(
        onPressed: () => _openCta(item),
        style: FilledButton.styleFrom(
          backgroundColor: dark ? AppStyle.c(0xFF0F172A) : kAdminAccent,
          foregroundColor: dark ? Colors.white : kAdminOnAccent,
          shape: RoundedRectangleBorder(
            borderRadius: AppStyle.r(12),
          ),
        ),
        icon: Icon(sponsorCtaIcon(c), size: 18),
        label: Text(
          sponsorCtaLabel(c).toUpperCase(),
          style: const TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
          ),
        ),
      ),
    );
  }
}

/// Akışın en üstündeki sponsorlu kart (beyaz zemin, sarı çerçeve).
class SponsoredNewsCard extends StatefulWidget {
  const SponsoredNewsCard({super.key, required this.item});

  final NewsItem item;

  @override
  State<SponsoredNewsCard> createState() => _SponsoredNewsCardState();
}

class _SponsoredNewsCardState extends State<SponsoredNewsCard> {
  @override
  void initState() {
    super.initState();
    _track(widget.item.id, click: false);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    final img = n.imageUrls.isNotEmpty ? n.imageUrls.first : n.imageUrl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: AppStyle.r(16),
          side: const BorderSide(color: _amber, width: 2),
        ),
        child: InkWell(
          onTap: () => openSponsoredNews(context, n),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SponsoredBand(item: n),
              if (img != null)
                SizedBox(
                  height: 150,
                  child: WebSafeImage(url: img, fit: BoxFit.cover),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _Logo(url: n.sponsorLogo, size: 40),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            NewsArticle.headlineOf(n),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppStyle.c(0xFF0F172A),
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (sponsorCtaOf(n.linkUrl) != null) ...[
                      const SizedBox(height: 10),
                      _CtaButton(item: n),
                    ],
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

Future<void> openSponsoredNews(BuildContext context, NewsItem item) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'SponsoredNewsScreen'),
        builder: (_) => StyleScope(child: SponsoredNewsScreen(item: item)),
      ),
    );

/// Sponsorlu haber detayı: uyarı bandı, görseller, metin, düğme.
class SponsoredNewsScreen extends StatefulWidget {
  const SponsoredNewsScreen({super.key, required this.item});

  final NewsItem item;

  @override
  State<SponsoredNewsScreen> createState() => _SponsoredNewsScreenState();
}

class _SponsoredNewsScreenState extends State<SponsoredNewsScreen> {
  @override
  void initState() {
    super.initState();
    _track(widget.item.id, click: false);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    final imgs = n.imageUrls.isNotEmpty
        ? n.imageUrls
        : [if (n.imageUrl != null) n.imageUrl!];
    final body = _bodyOf(n);
    final hasCta = sponsorCtaOf(n.linkUrl) != null;
    return AdminPageScaffold(
      title: 'Sponsorlu İçerik',
      bottomBar: hasCta ? _CtaButton(item: n, dark: false) : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _amberBg,
              borderRadius: AppStyle.r(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: _amberInk),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    n.sponsorName.isEmpty
                        ? 'Sponsorlu içerik · Bu yazı bir reklamdır.'
                        : 'Sponsorlu içerik · Bu yazı ${n.sponsorName} '
                              'reklamıdır.',
                    style: const TextStyle(
                      color: _amberInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (imgs.isNotEmpty)
            SizedBox(
              height: 210,
              child: PageView(
                children: [
                  for (final u in imgs)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ClipRRect(
                        borderRadius: AppStyle.r(16),
                        child: WebSafeImage(url: u, fit: BoxFit.cover),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Logo(url: n.sponsorLogo, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  n.sponsorName.isEmpty ? n.leagueName : n.sponsorName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            NewsArticle.headlineOf(n),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              height: 1.2,
            ),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(
              body,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 15,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
