import 'dart:math' as math;

import 'package:football_tournament/core/utils/season_label.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'poster_look.dart';
import '../../core/services/poster_consent.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/services/image_upload_service.dart';
import '../../core/services/photo_cutouts.dart';
import '../../core/utils/string_utils.dart';
import '../../core/utils/team_colors.dart';
import '../../core/widgets/app_logo.dart';
import 'poster_background.dart';
import 'poster_design_prefs.dart';
import 'poster_share.dart';
import 'poster_v2_kit.dart';
import 'standings_poster_designs.dart'
    show PosterChoices, TemplateData, TemplatePoster, TplPlayer;

/// Bireysel sezon afişi ("Sezon vitrini"): oyuncunun fotoğrafı, sezonun
/// sayıları (maç, gol, asist, maçın oyuncusu) ve Haftanın Enleri'nde
/// aldığı ödüller. Futbolcu yalnız kendi afişini, admin / kurucu başkan /
/// bölge sorumlusu herkesinkini çıkarır.

/// Profilde paylaş ikonu görünsün mü? Yeni özellik: ayar kapalıyken yalnız
/// admin; açıkken futbolcu kendi profilinde, yöneticiler her profilde.
bool canShowPlayerPoster(BuildContext context, String playerId) {
  if (playerId.isEmpty) return false;
  final s = AppSession.of(context).value;
  if (s.isAdmin) return true;
  if (!playerPosterAllowed(s)) return false;
  return s.playerId == playerId || s.isLeagueOwner || s.isRegionOwner;
}

/// Afiş ve "Bu benim" yıldızı bu hesaba açık mı: admin, ayar açıksa
/// herkes, kapalıyken deneme hesapları (player_poster_users).
bool playerPosterAllowed(AppSessionState s) {
  final u = s.user;
  if (u == null || u.isAnonymous) return false;
  if (s.isAdmin || AppSettings.playerPosterEnabled.value) return true;
  return AppSettings.playerPosterUsers.value.contains(u.id);
}

/// Afişteki bir ödül satırı: "HAFTANIN OYUNCUSU" · "2. HAFTA".
class PosterAward {
  const PosterAward({
    required this.title,
    required this.weeks,
    required this.color,
    required this.mark,
  });

  final String title;
  final List<int> weeks;
  final Color color;

  /// Rozetteki kısa işaret ("★", "11").
  final String mark;

  String get weekText {
    final w = [...weeks]..sort();
    final list = '${w.join(', ')}. HAFTA';
    return w.length > 1 ? '×${w.length} · $list' : list;
  }
}

class PlayerPosterData {
  const PlayerPosterData({
    required this.name,
    required this.number,
    required this.teamName,
    required this.teamLogo,
    required this.teamColor,
    required this.leagueName,
    required this.leagueLogo,
    required this.matches,
    required this.goals,
    required this.assists,
    required this.motm,
    required this.awards,
    this.palette,
    this.seasonYear = '',
  });

  final String name;

  /// Forma numarası (afişte gösterilmez; şablon afişler kullanır).
  final String number;
  final String teamName;
  final String teamLogo;
  final Color teamColor;
  final String leagueName;
  final String leagueLogo;
  final int matches;
  final int goals;
  final int assists;
  final int motm;
  final List<PosterAward> awards;

  /// Turnuva renklerinden palet (yoksa lacivert + altın).
  final PosterPalette? palette;

  /// Sezon yılı ("2026"); boşsa yalnız "SEZON".
  final String seasonYear;

  /// "İbrahim" + "AÇAN": son kelime soyad.
  (String, String) get split => _splitName(name);
}

(String, String) _splitName(String name) {
  final w = name.trim().split(RegExp(r'\s+'));
  if (w.length < 2) return ('', name.trUpper);
  return (w.sublist(0, w.length - 1).join(' ').trUpper, w.last.trUpper);
}

/// Profil afişi "Kapak" (turnuva): turnuva renklerinde çizgili zemin,
/// arkada turnuva arması filigranı, ortada fotoğraf, altta ad (soyad büyük),
/// takım ve Maç · Gol · Asist şeridi; en altta Lig Masası bandı. Forma
/// numarası, G+A ve takım sırası yazılmaz.
class PlayerSeasonPoster extends StatelessWidget {
  const PlayerSeasonPoster({
    super.key,
    required this.data,
    this.photo,
    this.frame = const PhotoFrame(),
  });

  final PlayerPosterData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final h = size.height;
    final pal = data.palette ?? PosterPalette.fromColors(null, null);
    final (first, last) = data.split;
    final band = PosterLmBand.heightOf(st);
    final statsH = st.pick(64.0, 54.0);
    final statsBottom = band + st.pick(16.0, 11.0);
    final photoTop = st.pick(74.0, 60.0);
    final photoH = st.pick(h * 0.58, h * 0.6);
    final year = data.seasonYear.trim();
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(pal.bg, Colors.white, 0.06)!,
                    pal.bg,
                    pal.deep,
                  ],
                  stops: const [0, 0.45, 1],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: PosterStripes(color: Colors.white.withValues(alpha: 0.06)),
          ),
          if (data.leagueLogo.isNotEmpty)
            Positioned(
              left: w * 0.11,
              top: photoTop + st.pick(4, 0),
              width: w * 0.78,
              height: w * 0.78,
              child: Opacity(
                opacity: 0.13,
                child: PosterLogo(
                  url: data.leagueLogo,
                  name: data.leagueName,
                  size: w * 0.78,
                ),
              ),
            ),
          if (photo != null)
            // Fotoğraf üst kısmı kenardan kenara kaplar; başlık okunsun
            // diye üstte koyu gölge.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: photoTop + photoH,
              child: PosterFadedPhoto(
                photo: photo!,
                align: frame.align,
                zoom: frame.zoom,
                fadeFrom: 0.78,
                topShade: true,
              ),
            )
          else
            Positioned(
              left: 0,
              right: 0,
              top: photoTop + st.pick(50, 30),
              child: Center(
                child: PosterLogo(
                  url: data.teamLogo,
                  name: data.teamName,
                  size: st.pick(170, 130),
                  shadow: true,
                ),
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            top: st.pick(16, 12),
            child: Row(
              children: [
                PosterLogo(
                  url: data.leagueLogo,
                  name: data.leagueName,
                  size: st.pick(46, 38),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PosterText(
                        data.leagueName.trUpper,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PosterLook.bodyOf(
                          context,
                          posterLabel(st.pick(14.5, 13), spacing: 0.8),
                        ),
                      ),
                      const SizedBox(height: 3),
                      PosterText(
                        year.isEmpty ? 'SEZON' : '$year SEZONU',
                        style: PosterLook.bodyOf(
                          context,
                          posterLabel(
                            st.pick(12.5, 11.5),
                            color: pal.accent,
                            spacing: 1.8,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: statsBottom + statsH + st.pick(12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (first.isNotEmpty)
                  PosterText(
                    first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PosterLook.bodyOf(
                      context,
                      posterLabel(
                        st.pick(28, 23),
                        color: pal.accent,
                        spacing: 2,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                SizedBox(height: st.pick(2, 1)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: PosterText(
                    last,
                    maxLines: 1,
                    style:
                        PosterLook.bodyOf(
                          context,
                          posterDisplay(st.pick(40, 31)),
                        ).copyWith(
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 10),
                          ],
                        ),
                  ),
                ),
                if (data.teamName.isNotEmpty) ...[
                  SizedBox(height: st.pick(7, 5)),
                  Row(
                    children: [
                      PosterLogo(
                        url: data.teamLogo,
                        name: data.teamName,
                        size: st.pick(23, 19),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: PosterText(
                          data.teamName.trUpper,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PosterLook.bodyOf(
                            context,
                            posterLabel(st.pick(14, 12.5), spacing: 0.8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: statsBottom,
            height: statsH,
            child: _StatStrip(
              stats: [
                ('${data.matches}', 'MAÇ'),
                ('${data.goals}', 'GOL'),
                ('${data.assists}', 'ASİST'),
                if (data.motm > 0) ('${data.motm}', 'MAÇIN ADAMI'),
              ],
              background: pal.accent,
              color: pal.onAccent,
            ),
          ),
          const Positioned(left: 0, right: 0, bottom: 0, child: PosterLmBand()),
        ],
      ),
    );
  }
}

/// Sayı şeridi: eşit hücreler, aralarında ince çizgi.
class _StatStrip extends StatelessWidget {
  const _StatStrip({
    required this.stats,
    required this.color,
    this.background,
    this.gradient,
  });

  final List<(String, String)> stats;
  final Color color;
  final Color? background;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final many = stats.length > 3;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        gradient: gradient,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          for (var i = 0; i < stats.length; i++)
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(
                          left: BorderSide(
                            color: color.withValues(alpha: 0.25),
                          ),
                        ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    PosterText(
                      stats[i].$1,
                      style: PosterLook.bodyOf(
                        context,
                        posterDisplay(
                          many ? st.pick(28, 23) : st.pick(32, 26),
                          color: color,
                        ),
                      ),
                    ),
                    SizedBox(height: st.pick(5, 3)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: PosterText(
                          stats[i].$2,
                          maxLines: 1,
                          style: PosterLook.bodyOf(
                            context,
                            posterLabel(
                              st.pick(12, 10.5),
                              color: color,
                              spacing: 1.2,
                            ),
                          ),
                        ),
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

/// Tüm Sezon afişindeki bir turnuva satırı.
class YearPosterLeague {
  const YearPosterLeague({
    required this.name,
    required this.logo,
    required this.matches,
    required this.goals,
    required this.assists,
  });

  final String name;
  final String logo;
  final int matches;
  final int goals;
  final int assists;
}

class YearPosterData {
  const YearPosterData({
    required this.name,
    required this.year,
    required this.teamName,
    required this.teamLogo,
    required this.leagues,
    required this.matches,
    required this.goals,
    required this.assists,
    required this.motm,
  });

  final String name;

  /// Sezon yılı ("2026"); boşsa filigran çıkmaz.
  final String year;

  /// Tüm turnuvalarda aynı takımsa o takım; değilse boş (satır çıkmaz).
  final String teamName;
  final String teamLogo;
  final List<YearPosterLeague> leagues;
  final int matches;
  final int goals;
  final int assists;
  final int motm;
}

/// Profil afişi "Tüm Sezon": turnuvadan bağımsız, Lig Masası renklerinde
/// (koyu yeşil + altın). Arkada yılın büyük yazısı, sayılar tüm turnuvaların
/// toplamı, altta turnuva turnuva döküm.
class PlayerYearPoster extends StatelessWidget {
  const PlayerYearPoster({
    super.key,
    required this.data,
    this.photo,
    this.frame = const PhotoFrame(),
  });

  final YearPosterData data;
  final ImageProvider? photo;
  final PhotoFrame frame;

  static const _gold = Color(0xFFD4AF37);
  static const _goldLight = Color(0xFFE6C35C);

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final size = st.format.size;
    final w = size.width;
    final h = size.height;
    const pal = PosterPalette.lm;
    final (first, last) = _splitName(data.name);
    final band = PosterLmBand.heightOf(st);
    final rows = data.leagues.take(st.isPost ? 2 : 3).toList();
    final rowH = st.pick(28.0, 24.0);
    final rowsH = rows.isEmpty
        ? 0.0
        : rows.length * rowH + (rows.length - 1) * 5;
    final rowsBottom = band + st.pick(10.0, 7.0);
    final statsH = st.pick(64.0, 54.0);
    final statsBottom = rowsBottom + rowsH + (rows.isEmpty ? 0 : 8);
    final year = data.year.trim();
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF14452F),
                    Color(0xFF0B2A1F),
                    Color(0xFF06170F),
                  ],
                  stops: [0, 0.55, 1],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: PosterStripes(
              color: _gold.withValues(alpha: 0.09),
              width: 1,
              gap: 17,
            ),
          ),
          if (year.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              top: st.pick(68, 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: FittedBox(
                  child: PosterText(
                    year,
                    // Yalnız kontur: renk verilmez (foreground ile çakışır).
                    style: PosterLook.bodyOf(
                      context,
                      GoogleFonts.russoOne(
                        fontSize: st.pick(124, 100),
                        height: 1,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 2
                          ..color = _gold.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (photo != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: st.pick(84.0 + h * 0.47, 62.0 + h * 0.42),
              child: PosterFadedPhoto(
                photo: photo!,
                align: frame.align,
                zoom: frame.zoom,
                fadeFrom: 0.78,
                topShade: true,
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            top: st.pick(15, 12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: AppLogo(size: st.pick(44, 36)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LİG MASASI',
                        style: PosterLook.bodyOf(
                          context,
                          posterDisplay(st.pick(16, 14)),
                        ).copyWith(letterSpacing: 1.5),
                      ),
                      const SizedBox(height: 3),
                      PosterText(
                        year.isEmpty
                            ? 'SEZON · TÜM TURNUVALAR'
                            : '$year SEZONU · TÜM TURNUVALAR',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PosterLook.bodyOf(
                          context,
                          posterLabel(
                            st.pick(12.5, 11.5),
                            color: _gold,
                            spacing: 1.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: statsBottom + statsH + st.pick(10, 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (first.isNotEmpty)
                  PosterText(
                    first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PosterLook.bodyOf(
                      context,
                      posterLabel(
                        st.pick(27, 22),
                        color: _gold,
                        spacing: 2,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                SizedBox(height: st.pick(2, 1)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PosterText(
                    last,
                    maxLines: 1,
                    style:
                        PosterLook.bodyOf(
                          context,
                          posterDisplay(st.pick(38, 30)),
                        ).copyWith(
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 10),
                          ],
                        ),
                  ),
                ),
                if (data.teamName.isNotEmpty) ...[
                  SizedBox(height: st.pick(7, 5)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PosterLogo(
                        url: data.teamLogo,
                        name: data.teamName,
                        size: st.pick(22, 18),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: PosterText(
                          data.teamName.trUpper,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PosterLook.bodyOf(
                            context,
                            posterLabel(
                              st.pick(14, 12.5),
                              color: const Color(0xFFE8E2CC),
                              spacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: statsBottom,
            height: statsH,
            child: _StatStrip(
              stats: [
                ('${data.matches}', 'MAÇ'),
                ('${data.goals}', 'GOL'),
                ('${data.assists}', 'ASİST'),
                if (data.motm > 0) ('${data.motm}', 'MAÇIN ADAMI'),
              ],
              color: pal.onAccent,
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_goldLight, Color(0xFFC9A132)],
              ),
            ),
          ),
          if (rows.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: rowsBottom,
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const SizedBox(height: 5),
                    _LeagueRow(row: rows[i], height: rowH),
                  ],
                ],
              ),
            ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: PosterLmBand(color: Color(0xFF06130D)),
          ),
        ],
      ),
    );
  }
}

class _LeagueRow extends StatelessWidget {
  const _LeagueRow({required this.row, required this.height});

  final YearPosterLeague row;
  final double height;

  @override
  Widget build(BuildContext context) {
    final st = PosterOptions.of(context);
    final fs = st.pick(12.5, 11.0);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          PosterLogo(url: row.logo, name: row.name, size: height - 8),
          const SizedBox(width: 7),
          Expanded(
            child: PosterText(
              row.name.trUpper,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PosterLook.bodyOf(context, posterLabel(fs, spacing: 0.4)),
            ),
          ),
          const SizedBox(width: 6),
          PosterText(
            '${row.matches} MAÇ · ${row.goals} GOL · ${row.assists} ASİST',
            maxLines: 1,
            style: PosterLook.bodyOf(
              context,
              posterLabel(fs, color: const Color(0xFFE6C35C)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Oyuncunun yıldızladığı ("Bu benim") maç fotoğrafları, en yeni önde.
Future<List<String>> loadStarredPhotos(String playerId) async {
  try {
    final rows = await Supabase.instance.client
        .from('player_photo_stars')
        .select('created_at, match_media(url)')
        .eq('player_id', playerId)
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        if (r['match_media'] is Map)
          ((r['match_media'] as Map)['url'] ?? '').toString().trim(),
    ].where((u) => u.isNotEmpty).toList();
  } catch (_) {
    return const [];
  }
}

/// Sezon afişindeki bir turnuva (profil kartının bu sezonki turnuvası).
class SeasonPosterEntry {
  const SeasonPosterEntry({
    required this.seasonId,
    required this.leagueName,
    required this.leagueLogo,
    required this.teamId,
    required this.teamName,
    required this.teamLogo,
    required this.matches,
    required this.goals,
    required this.assists,
    required this.motm,
  });

  final String seasonId;
  final String leagueName;
  final String leagueLogo;
  final String teamId;
  final String teamName;
  final String teamLogo;
  final int matches;
  final int goals;
  final int assists;

  /// Maçın oyuncusu (sezonda tutulmuyorsa 0).
  final int motm;
}

/// Sezon afişi penceresi. [entries]: profil kartının bu sezonki turnuvaları
/// (sayılar Özet'tekiyle aynı). [selected]: açılışta gösterilen turnuva;
/// -1 ise Tüm Sezon. Pencerede "Afiş: Turnuva / Tüm 2026" seçimi var; Tüm
/// Sezon turnuvadan bağımsız Lig Masası tasarımıdır.
Future<void> showPlayerSeasonPoster(
  BuildContext context, {
  required String playerId,
  required String name,
  required String number,
  required String photoUrl,
  required List<SeasonPosterEntry> entries,
  int selected = 0,
}) async {
  if (entries.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  final sb = Supabase.instance.client;
  final e = entries[selected >= 0 && selected < entries.length ? selected : 0];
  String? colorHex;
  // Sezon id → (yıl, turnuva id, ana renk, ikinci renk).
  final seasons = <String, (String, String, String?, String?)>{};
  final results = await Future.wait<Object?>([
    loadStarredPhotos(playerId),
    PhotoCutouts.ensureLoaded(),
    PosterConsent.ensureLoaded(),
    () async {
      try {
        final t = await sb
            .from('teams')
            .select('first_color')
            .eq('id', e.teamId)
            .maybeSingle();
        colorHex = t?['first_color']?.toString();
      } catch (_) {}
    }(),
    () async {
      try {
        final rows = await sb
            .from('seasons')
            .select(
              'id, season_year, league_id, '
              'leagues(theme_primary, theme_secondary)',
            )
            .inFilter('id', [for (final x in entries) x.seasonId]);
        for (final r in rows) {
          final l = r['leagues'] as Map?;
          seasons[r['id'].toString()] = (
            seasonSpanOf((r['season_year'] ?? '').toString()),
            (r['league_id'] ?? '').toString(),
            l?['theme_primary']?.toString(),
            l?['theme_secondary']?.toString(),
          );
        }
      } catch (_) {}
    }(),
  ]);
  if (!context.mounted) return;
  final starred = results[0] as List<String>;
  final meta = seasons[e.seasonId];
  final leagueId = meta?.$2;
  final data = PlayerPosterData(
    name: name,
    number: number,
    teamName: e.teamName,
    teamLogo: e.teamLogo,
    teamColor: TeamPalette.of(colorHex, null).primary,
    leagueName: e.leagueName,
    leagueLogo: e.leagueLogo,
    matches: e.matches,
    goals: e.goals,
    assists: e.assists,
    motm: e.motm,
    awards: const [],
    palette: PosterPalette.of(meta?.$3, meta?.$4),
    seasonYear: meta?.$1 ?? '',
  );
  final years = [
    for (final x in entries)
      int.tryParse((seasons[x.seasonId]?.$1 ?? '').split('/').first) ?? 0,
  ].where((y) => y > 0);
  final year = years.isEmpty ? '' : seasonSpan(years.reduce(math.max));
  final sameTeam = entries.every((x) => x.teamId == e.teamId);
  final yearData = YearPosterData(
    name: name,
    year: year,
    teamName: sameTeam ? e.teamName : '',
    teamLogo: sameTeam ? e.teamLogo : '',
    leagues: [
      for (final x in entries)
        YearPosterLeague(
          name: x.leagueName,
          logo: x.leagueLogo,
          matches: x.matches,
          goals: x.goals,
          assists: x.assists,
        ),
    ],
    matches: entries.fold(0, (a, x) => a + x.matches),
    goals: entries.fold(0, (a, x) => a + x.goals),
    assists: entries.fold(0, (a, x) => a + x.assists),
    motm: entries.fold(0, (a, x) => a + x.motm),
  );
  // Profil fotoğrafının dekupesi varsa o; yoksa büyük kopyası.
  final profile = PosterConsent.of(photoUrl);
  final cutout = PosterConsent.of(PhotoCutouts.map.value[profile]);
  final start = cutout.isNotEmpty
      ? cutout
      : profile.isEmpty
      ? ''
      : SupabaseImageUploadService.hdUrl(profile);
  final choices = [
    if (start.isNotEmpty) start,
    ...starred.where((u) => u != start),
  ];
  // Turnuvanın Bireysel Sezon seçimi (turnuva tasarımı seçiliyse o da);
  // yalnız Turnuva afişinde.
  final opts = await PosterChoices.load(
    leagueId,
    PosterCategory.playerSeason,
    const ['classic'],
  ).then((o) => o.codedFirst(const ['classic']));
  if (!context.mounted) return;
  final pick = ValueNotifier(opts.initial);
  final scope = ValueNotifier(selected < 0 ? 'year' : 'league');
  final tpl = opts.template;
  final tplData = TemplateData(
    leagueName: e.leagueName,
    leagueLogo: e.leagueLogo,
    title: 'SEZON KARNESİ',
    player: TplPlayer(
      name: name,
      number: number,
      team: e.teamName,
      teamLogo: e.teamLogo,
    ),
    stats: [
      ('${e.matches}', 'Maç'),
      ('${e.goals}', 'Gol'),
      ('${e.assists}', 'Asist'),
      if (e.motm > 0) ('${e.motm}', 'Maçın Oyuncusu'),
    ],
  );
  final slug = name.toLowerCase().replaceAll(RegExp(r'\s+'), '_');
  try {
    await showPosterPreview(
      lookLeagueId: leagueId,
      context: context,
      title: 'Sezon Afişi',
      fileName: 'sezon_$slug',
      fileNameOf: () =>
          scope.value == 'year' ? 'sezon_tum_$slug' : 'sezon_$slug',
      formats: const [PosterFormat.story, PosterFormat.post],
      imageUrls: [
        for (final x in entries) ...[x.leagueLogo, x.teamLogo],
      ].where((u) => u.isNotEmpty).toSet().toList(),
      controls: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PosterDesignTabs<String>(
            value: scope,
            values: const ['league', 'year'],
            rowLabel: 'Afiş',
            label: (k) => k == 'year'
                ? (year.isEmpty ? 'Tüm Sezon' : 'Tüm $year')
                : 'Turnuva',
          ),
          if (opts.keys.length >= 2)
            ValueListenableBuilder<String>(
              valueListenable: scope,
              builder: (_, k, _) => k == 'year'
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: PosterDesignTabs<String>(
                        value: pick,
                        values: opts.keys,
                        label: (k) => opts.labelOf(k, (_) => 'Kapak'),
                      ),
                    ),
            ),
        ],
      ),
      photoPoster: (photo, frame) => ValueListenableBuilder<String>(
        valueListenable: scope,
        builder: (_, sc, _) => sc == 'year'
            ? PlayerYearPoster(data: yearData, photo: photo, frame: frame)
            : ValueListenableBuilder<String>(
                valueListenable: pick,
                builder: (_, k, _) => k == PosterChoices.tplKey && tpl != null
                    ? TemplatePoster(
                        template: tpl,
                        layout: 'player_season',
                        data: tplData.withPicture(photo),
                      )
                    : PlayerSeasonPoster(
                        data: data,
                        photo: photo,
                        frame: frame,
                      ),
              ),
      ),
      photoUrl: start.isEmpty ? null : start,
      photoChoices: choices,
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: PosterText('Afiş açılamadı: $e')));
  } finally {
    pick.dispose();
    scope.dispose();
  }
}
