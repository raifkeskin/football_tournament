import 'dart:math' as math;

import '../../basketball/basketball_redirect.dart';
import '../../basketball/screens/basket_match_screen.dart';
import '../widgets/quick_event_entry.dart';
import '../../../core/utils/friendly_error.dart';
import '../widgets/quick_score_dialog.dart';
import '../../../core/services/active_tournament.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../auth/signup_gate.dart';
import '../widgets/match_summary_band.dart';
import '../match_share.dart';

import '../../player/widgets/player_card.dart';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../tournament/models/age_rules.dart';

import 'package:flutter/foundation.dart' show kIsWeb, mapEquals;
import 'package:url_launcher/url_launcher.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../tournament/models/league_extras.dart';
import '../models/match.dart';
import '../widgets/match_control_bar.dart';
import '../widgets/penalty_badge.dart';
import '../widgets/shootout_board.dart';
import 'esame_edit_screen.dart';
import '../models/match_media.dart';
import '../../team/models/team.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/dashed_border.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/photo_save.dart';
import '../widgets/match_schedule_dialog.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/image_upload_service.dart';
import '../../tournament/services/interfaces/i_league_service.dart';
import '../services/interfaces/i_match_service.dart';
import '../../team/services/interfaces/i_team_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/match_photo_uploads.dart';
import 'admin_match_event_screen.dart';
import 'broadcast_sheet_screen.dart';
import '../../tournament/screens/formation_tab.dart';
import '../../share/poster_background.dart';
import '../../sponsors/sponsor.dart';
import '../../share/player_season_poster.dart';
import '../../share/duo_lineup_poster.dart';
import '../../share/lineup_poster.dart';
import '../../share/match_poster.dart';
import '../../share/kapisma/kapisma_service.dart';
import '../../share/match_duo_posters.dart' show DuoPhotoChoice;
import '../../share/match_poster_designs.dart';
import '../../share/match_day_team_open.dart';
import '../../share/team_result_poster.dart' show openTeamResultPoster;
import '../insights/insight_widgets.dart';
import '../insights/match_insights.dart';
import '../../share/match_result_poster.dart';
import '../../share/match_result_share.dart';
import '../../share/fixture_poster.dart' show PosterTeam;
import '../../share/standings_poster_designs.dart';
import '../../share/poster_share.dart';
import '../../share/pre_match_video.dart';
import '../../share/squad_poster.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/team_kits.dart';
import '../../../core/widgets/pitch_token_style.dart';

import 'package:football_tournament/core/widgets/picked_image.dart';

import '../../../core/services/photo_cutouts.dart';
import '../utils/match_clock.dart';
import '../utils/match_flow.dart';
import '../utils/minute_label.dart';
import '../utils/poster_scorers.dart';
import '../widgets/minute_input_dialog.dart';
import '../services/match_detail_bundle.dart';
import '../services/match_highlight_service.dart';
import '../widgets/match_highlights_section.dart';
import '../widgets/team_photo_picker.dart';
import '../moments/key_moment_service.dart';
import '../moments/key_moment_widgets.dart';
import '../summary/match_summary_strip.dart';
import '../stats/match_stats.dart';
import '../../videos/video_sections.dart';
import '../../videos/videos.dart';
import '../../media_credits/media_credit.dart';
import '../../media_credits/media_credit_card.dart';
import '../widgets/youtube_find_sheet.dart';
import '../../referees/match_referee_picker.dart';
import '../../referees/referee_service.dart';
import '../widgets/match_info_card.dart';
import '../widgets/match_weather.dart';
import '../services/youtube_autolink_service.dart';
import '../../team/screens/team_squad_screen.dart';

import 'package:football_tournament/core/widgets/admin_page.dart';
import 'package:football_tournament/core/widgets/admin_form.dart';

import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/match_event_icons.dart';
import '../../../core/services/video_link.dart';
import '../../../core/widgets/youtube_player_page.dart'
    show openYoutubeClip, openYoutubeInApp, prefetchYoutubeEmbeddable;
import '../utils/season_match_settings.dart';
import '../../team/screens/groups_screen.dart' show StandingsView;
import '../../../core/services/app_accent.dart';

import 'package:football_tournament/core/utils/db_error_text.dart';

import '../utils/postpone_reason.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';
import '../../share/poster_design_prefs.dart';
import '../../share/poster_round.dart';

// --- YARDIMCI WIDGETLAR ---

/// Çift sarıdan ihraç: arkada sarı, önde kırmızı kart.
/// Maç akışının ortasındaki dikey çizgi parçası.
class _TimelineLine extends StatelessWidget {
  const _TimelineLine();

  @override
  Widget build(BuildContext context) {
    return Container(width: 2, color: Colors.white.withValues(alpha: 0.1));
  }
}

/// Kaçan penaltı: soluk top, üzerinde kırmızı çarpı.
class _MissedPenaltyIcon extends StatelessWidget {
  const _MissedPenaltyIcon();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        alignment: Alignment.center,
        children: [
          BallIcon(tint: BallTint.grey),
          Icon(Icons.close_rounded, size: 20, color: Colors.redAccent),
        ],
      ),
    );
  }
}

/// VAR ile iptal edilen gol: soluk top, sağ altında kırmızı X rozeti.
class _CancelledGoalIcon extends StatelessWidget {
  const _CancelledGoalIcon({this.base = const BallIcon(tint: BallTint.grey)});

  /// İptal edilen olayın soluk ikonu (varsayılan top; kartta kart).
  final Widget base;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          base,
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                shape: BoxShape.circle,
                border: Border.all(color: AppStyle.c(0xFF0F172A), width: 1),
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 8,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Penaltı golü: top, altında "P" rozeti.
class _PenaltyGoalIcon extends StatelessWidget {
  const _PenaltyGoalIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const BallIcon(),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              decoration: BoxDecoration(
                color: Colors.amber,
                borderRadius: AppStyle.r(3),
              ),
              child: const Text(
                'P',
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SecondYellowCardIcon extends StatelessWidget {
  const _SecondYellowCardIcon();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 19,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: Transform.rotate(
              angle: -0.2,
              child: const RefereeCardIcon.yellow(height: 15),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Transform.rotate(
              angle: 0.15,
              child: const RefereeCardIcon.red(height: 15),
            ),
          ),
        ],
      ),
    );
  }
}

/// Maç detayı üst bandı: logo üstte, takım adı altında ortalı (2 satır).
class _TeamInfo extends StatelessWidget {
  final String name;
  final String logoUrl;
  final String teamId;
  final String seasonId;
  final String? firstColor;
  final String? secondColor;

  const _TeamInfo({
    required this.name,
    required this.logoUrl,
    required this.teamId,
    required this.seasonId,
    this.firstColor,
    this.secondColor,
  });

  @override
  Widget build(BuildContext context) {
    // Logoya / ada dokununca takımın sayfası (kadro, fikstür, istatistik).
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: teamId.isEmpty
          ? null
          : () async {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'TeamSquadScreen'),
                  builder: (_) => StyleScope(
                    child: TeamSquadScreen(
                      teamId: teamId,
                      tournamentId: seasonId,
                      teamName: name,
                      teamLogoUrl: logoUrl,
                      initialFirstColor: firstColor,
                      initialSecondColor: secondColor,
                    ),
                  ),
                ),
              );
            },
      child: _content(),
    );
  }

  Widget _content() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Şeffaf logolar kırpılmadan, çerçevesiz gösterilir.
        WebSafeImage(
          url: logoUrl,
          // Her sekmede aynı boy (Diziliş'te küçülmez).
          width: 46,
          height: 46,
          fit: BoxFit.contain,
          fallbackIconSize: 24,
        ),
        const SizedBox(height: 3),
        Text(
          shortTeamName(name),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            // 700: uzun adlar da okunur kalsın.
            fontWeight: FontWeight.w700,
            fontSize: 14,
            height: 1.15,
            letterSpacing: 0.2,
            shadows: [
              Shadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 2)),
              Shadow(color: Colors.black87, blurRadius: 3),
            ],
          ),
        ),
      ],
    );
  }
}

/// Skorun üstünde: canlı dakika, İY veya MS (koyu kapsül).
class _MatchPhaseLabel extends StatelessWidget {
  const _MatchPhaseLabel({required this.match});

  final MatchModel match;

  @override
  Widget build(BuildContext context) {
    return MatchClockBuilder(
      match: match,
      builder: (context, liveMinute) {
        final (String? text, Color color) = switch (match.status) {
          MatchStatus.live when match.shootout != null => (
            'PENALTILAR',
            const Color(0xFFFBBF24),
          ),
          MatchStatus.live => (liveMinute ?? 'CANLI', const Color(0xFFF87171)),
          MatchStatus.halftime => ('İY', const Color(0xFFFBBF24)),
          // Yarıda kalan maçın kararı.
          MatchStatus.finished when match.abandonDecision == 'hukmen' => (
            'HÜKMEN',
            const Color(0xFFFBBF24),
          ),
          MatchStatus.finished when match.abandonDecision == 'tescil' => (
            'MS · TESCİL',
            const Color(0xFF10B981),
          ),
          // Uzatmada biten eleme maçı (penaltıya kalmadan).
          MatchStatus.finished
              when match.extraTimeAt != null && !match.hasPens =>
            ('MS · UZATMADA', const Color(0xFF10B981)),
          MatchStatus.finished => ('MS', const Color(0xFF10B981)),
          // Yeni güne alınmış ertelenen maç: "Ertelenen Maç".
          MatchStatus.postponed => (
            match.isRescheduled ? 'ERTELENEN MAÇ' : 'ERTELENDİ',
            Colors.white70,
          ),
          MatchStatus.cancelled when match.isAbandoned => (
            switch (match.abandonDecision) {
              'cift_hukmen' => 'ÇİFT HÜKMEN',
              'tekrar' => 'YENİDEN OYNANACAK',
              _ => 'YARIDA KALDI',
            },
            const Color(0xFFFBBF24),
          ),
          MatchStatus.cancelled => ('İPTAL', Colors.white70),
          // Ertelenip yeni tarih verilmiş maç (sunucu notStarted yapar).
          MatchStatus.notStarted when match.wasPostponed => (
            'ERTELEME MAÇI',
            Colors.white70,
          ),
          MatchStatus.notStarted => (null, Colors.transparent),
        };
        if (text == null) return const SizedBox.shrink();
        const shadows = [
          Shadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 2)),
        ];
        // Koyu kapsül: beyaz kalın yazı + durum noktası (canlıda kırmızı,
        // yanıp söner). Forma rengi ne olursa olsun okunur.
        final pill =
            match.status == MatchStatus.live ||
            match.status == MatchStatus.halftime ||
            match.status == MatchStatus.finished;
        // Kapsülsüz durum (ERTELENEN MAÇ…): dar sütunda harf ortasından
        // bölünmesin; kelimeler alt alta, sığmazsa yazı küçülür.
        // Ertelemede neden (not 38) etiketin altında küçük yazı.
        // Yarıda kalan maçta durduğu dakika (sebep maç akışında).
        final why = match.status == MatchStatus.postponed
            ? postponeReasonLabel(match.postponeReason, match.postponeNote)
            : match.abandonPending
            ? "${match.abandonedMinute}. dakika"
            : null;
        final Widget label = !pill
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      text.split(' ').join('\n'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        height: 1.15,
                        shadows: shadows,
                      ),
                    ),
                    if (why != null)
                      Text(
                        why,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFFBBF24),
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                          height: 1.3,
                          shadows: shadows,
                        ),
                      ),
                  ],
                ),
              )
            : Container(
                padding: const EdgeInsets.fromLTRB(9, 1, 11, 1),
                decoration: BoxDecoration(
                  color: const Color(0xD1080C14),
                  borderRadius: AppStyle.r(99),
                  border: Border.all(color: const Color(0x47FFFFFF)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (match.status == MatchStatus.live &&
                        match.shootout == null)
                      const _LiveDot(size: 9)
                    else
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: text.length > 6 ? 13 : 15,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ],
                ),
              );
        // Hızlı skorla bitti, olaylar sonradan girilecek.
        if (match.status != MatchStatus.finished || !match.detailsPending) {
          return label;
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            label,
            const SizedBox(height: 3),
            const Text(
              'Maç detayları işleniyor...',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white70,
                fontStyle: FontStyle.italic,
                fontWeight: FontWeight.w600,
                fontSize: 11,
                shadows: shadows,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Yetkililere görünen maç akışı düğmesi (başlama düdüğü → İY → 2. yarı →
/// maç sonu). Son adımı geri alma, alttaki menü düğmesindedir.
enum _FlowPart { next, tools }

class _MatchFlowBar extends StatefulWidget {
  const _MatchFlowBar({
    required this.match,
    required this.onAction,
    this.part = _FlowPart.next,
    this.canUndo = false,
  });

  final MatchModel match;
  final Future<void> Function(String action) onAction;

  /// Başlıkta yalnız sıradaki adım; alt satırda Geri Al + Sayaç.
  final _FlowPart part;

  /// "Geri Al": son devre adımını geri alır (admin ve kurucu başkan).
  final bool canUndo;

  @override
  State<_MatchFlowBar> createState() => _MatchFlowBarState();
}

class _MatchFlowBarState extends State<_MatchFlowBar> {
  bool _busy = false;

  Future<void> _run(String action) async {
    setState(() => _busy = true);
    try {
      await widget.onAction(action);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final next = nextMatchFlowStep(m);
    final undo =
        widget.canUndo &&
        m.status != MatchStatus.notStarted &&
        m.status != MatchStatus.postponed;
    // Sayaç yanlışlıkla sıfırlanırsa dakikayı elle düzeltme (admin + kurucu).
    final clock =
        widget.canUndo &&
        m.status == MatchStatus.live &&
        m.kickoffAt != null &&
        m.extraTimeAt == null &&
        m.shootout == null;
    final header = widget.part == _FlowPart.next;
    if (header ? next == null : (!undo && !clock)) {
      return const SizedBox.shrink();
    }

    Widget pill({
      required String label,
      required IconData icon,
      required Color color,
      required VoidCallback? onTap,
      bool outlined = false,
    }) => SizedBox(
      height: header ? 32 : 40,
      child: Material(
        color: outlined ? Colors.white.withValues(alpha: 0.06) : color,
        shape: StadiumBorder(
          side: outlined
              ? const BorderSide(color: Colors.white24, width: 1.5)
              // Başlıkta beyaz kenar: forma rengiyle karışmaz.
              : const BorderSide(color: Color(0xD9FFFFFF), width: 1.5),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: _busy ? null : onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: header ? 10 : 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_busy && !outlined)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  Icon(icon, size: header ? 16 : 18, color: Colors.white),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: header ? 12.5 : 14,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (header) {
      // Orta sütun dar (118): düğme yazının uzunluğu kadar genişler, sığmazsa
      // bütün olarak küçülür — harfler kenar çizgisinin üstüne taşmaz.
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: pill(
          label: next!.label,
          icon: next.icon,
          color: next.color,
          onTap: () => _run(next.action),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (undo)
          pill(
            label: 'Geri Al',
            icon: Icons.undo_rounded,
            color: Colors.transparent,
            outlined: true,
            onTap: () => _run('undo'),
          ),
        if (clock) ...[
          if (undo) const SizedBox(width: 8),
          pill(
            label: 'Sayaç',
            icon: Icons.timer_outlined,
            color: Colors.transparent,
            outlined: true,
            onTap: () => _run('clock'),
          ),
        ],
      ],
    );
  }
}

class MatchDetailsScreen extends StatefulWidget {
  final MatchModel match;
  final bool isAdmin;
  final int initialTabIndex;

  /// "Hakem atanmadı" bildirimi / uyarısından: açılınca Hakem Ata penceresi.
  final bool openRefereePicker;
  const MatchDetailsScreen({
    super.key,
    required this.match,
    this.isAdmin = false,
    this.initialTabIndex = 0,
    this.openRefereePicker = false,
  });

  @override
  State<MatchDetailsScreen> createState() =>
      // Basketbol turnuvası: basketbol maç ekranı (futbol ekranı kurulmaz).
      // ignore: no_logic_in_create_state
      ActiveTournament.isBasketball(match.leagueId)
      ? BasketballRedirect<MatchDetailsScreen>(
          (w) => BasketMatchScreen(match: w.match),
        )
      : _MatchDetailsScreenState();
}

class _MatchDetailsScreenState extends State<MatchDetailsScreen>
    with SingleTickerProviderStateMixin {
  final ITeamService _teamService = ServiceLocator.teamService;
  final IMatchService _matchService = ServiceLocator.matchService;
  final ILeagueService _leagueService = ServiceLocator.leagueService;

  late TabController _tabController;

  /// İstatistik sekmesi (Detay ile Kadro arasında): admin her zaman; turnuva / bölge
  /// sorumlusu sezonda 'stats' kalemi açıksa (paket ya da elle).
  bool _statsTab = false;

  int get _tabCount =>
      (_hasStandings ? 6 : 5) - (_lineupInRoster ? 1 : 0) + (_statsTab ? 1 : 0);

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  /// Sekme sayısı değişince denetleyici yeniden kurulur (seçili sekme kalır).
  void _rebuildTabs() {
    final old = _tabController;
    // Sekme Detay'ın sağına girer: Kadro ve sonrası bir kayar.
    final i = _statsTab && old.index >= 2 ? old.index + 1 : old.index;
    _tabController = TabController(
      length: _tabCount,
      vsync: this,
      initialIndex: i.clamp(0, _tabCount - 1),
    )..addListener(_onTabChanged);
    old.removeListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Son çizimdeki takım adları (esame uyarısı için).
  (String, String) _names = ('Ev Sahibi', 'Deplasman');

  /// Bilgi sekmesi hariç sekme numarası (Detay=0, Kadro=1, Medya=2);
  /// Bilgi'de -1, İstatistik'te 99 (Detay'ın sağında, numaraları kaydırmaz).
  int get _tab {
    final raw = _tabController.index - 1;
    if (!_statsTab || raw < 1) return raw;
    return raw == 1 ? 99 : raw - 1;
  }

  /// Dış sekme numarasından (Detay=0) denetleyici sırası.
  int _physical(int logical) =>
      logical + 1 + (_statsTab && logical >= 1 ? 1 : 0);

  /// Yeni özellik: diziliş Kadro sekmesinin üstünde, Diziliş sekmesi yok
  /// (admin her zaman; ekran açılışında bir kez belirlenir).
  late final bool _lineupInRoster =
      widget.isAdmin || AppSettings.lineupInRosterEnabled.value;
  ModalRoute<dynamic>? _bandRoute;

  /// Gruplu maçta 5. sekme: canlı puan durumu.
  late final bool _hasStandings = (widget.match.groupId ?? '')
      .trim()
      .isNotEmpty;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_regionOwnerChecked) {
      _regionOwnerChecked = true;
      _checkRegionOwner();
    }
    final route = ModalRoute.of(context);
    if (route == _bandRoute) return;
    if (_bandRoute != null) {
      LeagueSwitchScope.setBandHidden(_bandRoute, false);
    }
    _bandRoute = route;
    LeagueSwitchScope.setBandHidden(route, true);
  }

  @override
  void initState() {
    super.initState();
    // 0: Bilgi (kâğıt ikonu); ekran Detay ile açılır, dışarıdan gelen
    // sekme numarası Detay=0 sayılır.
    final session = context
        .getInheritedWidgetOfExactType<AppSession>()
        ?.notifier
        ?.value;
    final m0 = widget.match;
    _statsTab =
        (session?.isAdmin ?? false) ||
        ((session?.canSharePosters(m0.leagueId) ?? false) &&
            MatchStatsService.cachedSeasonOn(m0.seasonId) == true);
    _tabController = TabController(
      length: _tabCount,
      vsync: this,
      initialIndex: _physical(widget.initialTabIndex).clamp(0, _tabCount - 1),
    );
    _tabController.addListener(_onTabChanged);
    if (!_statsTab &&
        (session?.canSharePosters(m0.leagueId) ?? false) &&
        MatchStatsService.cachedSeasonOn(m0.seasonId) == null) {
      MatchStatsService.seasonOn(m0.seasonId).then((on) {
        if (!mounted || !on || _statsTab) return;
        setState(() {
          _statsTab = true;
          _rebuildTabs();
        });
      });
    }
    // Maç, olaylar, esame, kadrolar, medya ve sezon ayarları tek istekte;
    // aşağıdaki akışların ilk okumaları bu cevabı bekler.
    final isAdmin =
        context
            .getInheritedWidgetOfExactType<AppSession>()
            ?.notifier
            ?.value
            .isAdmin ??
        false;
    if (MatchDetailBundle.enabled(isAdmin: isAdmin)) {
      MatchDetailBundle.start(widget.match.id, widget.match.seasonId);
    }
    _matchStream = _matchService.watchMatch(widget.match.id);
    YoutubeAutolinkService()
        .isEnabled(widget.match.leagueId)
        .then((on) {
          if (mounted && on) setState(() => _youtubeLive = true);
        })
        .catchError((_) {});
    _teamsStream = _teamService.watchSeasonTeams(widget.match.seasonId);
    // Maçın adamı tutulmayan sezonda (motm_tracked) yıldız/öneri gizli.
    if (SeasonMotm.cached(widget.match.seasonId) == null) {
      SeasonMotm.tracked(widget.match.seasonId).then((v) {
        if (mounted && !v) setState(() {});
      });
    }
    _pitchesStream = _leagueService.watchPitches();
    _prefetchLineups(widget.match);
    if (widget.openRefereePicker) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openRefereePicker(widget.match);
      });
    }
  }

  Future<void> _openRefereePicker(MatchModel m) async {
    final saved = await showMatchRefereePicker(context, m);
    if (saved && mounted) _triggerRefresh();
  }

  /// Hakem Ata: özellik açıksa (kapalıyken admin), başlamamış maçta.
  bool _canAssignReferees(MatchModel m) =>
      RefereeService.enabledFor(AppSession.of(context).value) &&
      SeasonMatchSettings.cached(m.seasonId)?.refereesTracked != false &&
      (m.status == MatchStatus.notStarted || m.status == MatchStatus.postponed);

  bool _regionOwnerChecked = false;

  /// Maçın bölgesinin sorumlusu mu (Medya sekmesindeki menü için).
  bool _matchRegionOwner = false;

  /// Bitmiş maçta "Maç Detayı Gir": alttaki hızlı giriş çubuğu açık mı.
  bool _detailEntry = false;

  void _checkRegionOwner() {
    final session = AppSession.of(context).value;
    final m = widget.match;
    final groupId = (m.groupId ?? '').trim();
    if (groupId.isEmpty || session.regionsInSeason(m.seasonId).isEmpty) {
      return;
    }
    Supabase.instance.client
        .from('groups')
        .select('region_id')
        .eq('id', groupId)
        .maybeSingle()
        .then((row) {
          final regionId = row?['region_id']?.toString();
          if (mounted && session.ownedRegions.any((r) => r.id == regionId)) {
            setState(() => _matchRegionOwner = true);
          }
        })
        .catchError((_) {});
  }

  // Akışlar bir kez kurulur; sekme değişimi gibi yeniden çizimlerde
  // baştan bağlanıp veri beklenmez.
  late final Stream<MatchModel> _matchStream;
  late final Stream<List<Team>> _teamsStream;
  late final Stream<List<Pitch>> _pitchesStream;

  /// Kadrolar sekmesine basılmadan önce oyuncu ve kadro verisini arka planda
  /// çekip servis önbelleğine alır; sekme açıldığında veri hazır olur.
  void _prefetchLineups(MatchModel m) {
    if (m.id.isEmpty || m.seasonId.isEmpty) return;
    for (final teamId in {m.homeTeamId, m.awayTeamId}) {
      if (teamId.isEmpty) continue;
      _teamService
          .watchPlayers(teamId: teamId, tournamentId: m.seasonId, matchId: m.id)
          .last
          .ignore();
    }
    _matchService.watchMatchRosters(m.id, m.homeTeamId).first.ignore();
  }

  int _refreshKey = 0;

  /// Maçın yönetimi bende mi (MatchControlBar). Olay girişi, devreler,
  /// penaltı atışları ve skor yalnız yönetende açık.
  bool _hasControl = false;

  /// Maça yayın linki eklenmiş mi; skorun üstündeki yayın butonu açık mı.
  bool _hasStream = false;

  /// Maç yayın linki (Canlı Yayın düğmesi popup'ta açar).
  String? _streamUrl;

  /// "Maçı yönet" şeridi maç saatinden 1 saat önce açılır; o ana kadar
  /// ekran bir kez yenilenir.
  Timer? _controlOpenTimer;

  static DateTime? _scheduledStart(MatchModel m) {
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    if (d == null) return null;
    final t = RegExp(
      r'^(\d{1,2}):(\d{2})',
    ).firstMatch((m.matchTime ?? '').trim());
    if (t == null) return null;
    return DateTime(
      d.year,
      d.month,
      d.day,
      int.parse(t.group(1)!),
      int.parse(t.group(2)!),
    );
  }

  /// Başlamamış maçta yönetim saatinden önce mi (maçtan 1 saat öncesine
  /// kadar). Saat bilinmiyorsa kısıt yok.
  bool _beforeControlWindow(MatchModel m) {
    if (m.status != MatchStatus.notStarted &&
        m.status != MatchStatus.postponed) {
      return false;
    }
    final start = _scheduledStart(m);
    if (start == null) return false;
    final opens = start.subtract(const Duration(hours: 1));
    final wait = opens.difference(DateTime.now());
    if (wait <= Duration.zero) return false;
    if (_controlOpenTimer == null && wait < const Duration(days: 1)) {
      _controlOpenTimer = Timer(wait + const Duration(seconds: 1), () {
        _controlOpenTimer = null;
        if (mounted) setState(() {});
      });
    }
    return true;
  }

  /// Golleri afiş için takım tarafına göre toplar: "Kaya 12' 58'",
  /// dakikasız sezonda "Kaya ×2". Kendi kalesine gol rakip tarafa yazılır.

  /// Tek maç afişi. Maç bittiyse Maç Sonucu (skor, gol atanlar), değilse
  /// Maç Afişi (saha, tarih, saat). Gönderi ve hikâye boyutunda.
  ///
  /// Takım sorumlusu (kendi takımı) ve admin (iki takım) önce seçer: maç
  /// öncesinde Maç Afişi / Takım Afişi (Sana Özel'deki takım fotoğraflı
  /// afiş), maç bitince Maç Sonucu / Takım Sonucu. Sorumlunun takımı
  /// kendiliğinden gelir, takım seçmez.
  Future<void> _shareMatchPoster({
    required MatchModel m,
    required String homeName,
    required String awayName,
    required String homeLogo,
    required String awayLogo,
  }) async {
    Future<void> matchPoster() => shareMatchPoster(
      context,
      m: m,
      homeName: homeName,
      awayName: awayName,
      homeLogo: homeLogo,
      awayLogo: awayLogo,
    );
    final s = AppSession.of(context).value;
    final pre = m.status == MatchStatus.notStarted;
    final fin = m.status == MatchStatus.finished;
    final teams = <(String, String)>[
      if (s.isAdmin || s.managesTeam(m.seasonId, m.homeTeamId))
        (m.homeTeamId, homeName),
      if (s.isAdmin || s.managesTeam(m.seasonId, m.awayTeamId))
        (m.awayTeamId, awayName),
    ];
    if ((!pre && !fin) || teams.isEmpty) return matchPoster();
    final teamLabel = fin ? 'Takım Sonucu' : 'Takım Afişi';
    final pick = await showAdminOptionPicker<String>(
      context: context,
      title: 'Hangi Afiş?',
      items: ['', for (final t in teams) t.$1],
      labelBuilder: (id) => id.isEmpty
          ? (fin ? 'Maç Sonucu' : 'Maç Afişi')
          : teams.length == 1
          ? teamLabel
          : '$teamLabel · ${posterTeamName(teams.firstWhere((t) => t.$1 == id).$2)}',
    );
    if (!mounted || pick == null) return;
    if (pick.isEmpty) return matchPoster();
    final messenger = ScaffoldMessenger.of(context);
    final ok = fin
        ? await openTeamResultPoster(
            context,
            leagueId: m.leagueId,
            matchId: m.id,
            teamId: pick,
            week: m.week,
            homeId: m.homeTeamId,
            awayId: m.awayTeamId,
            homeName: homeName,
            awayName: awayName,
            homeLogo: homeLogo,
            awayLogo: awayLogo,
            homeScore: m.homeScore,
            awayScore: m.awayScore,
          )
        : await openMatchDayTeamPoster(
            context,
            leagueId: m.leagueId,
            seasonId: m.seasonId,
            teamId: pick,
            week: m.week,
            cupName: m.cupName,
            cupRound: m.cupRound,
            date: DateTime.tryParse((m.matchDate ?? '').trim()),
            time: () {
              final t = (m.matchTime ?? '').trim();
              return t.length >= 5 ? t.substring(0, 5) : t;
            }(),
            pitch: (m.pitchName ?? '').trim(),
            pitchId: m.pitchId,
            homeName: homeName,
            homeLogo: homeLogo,
            awayName: awayName,
            awayLogo: awayLogo,
          );
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Afiş açılamadı, tekrar dene.')),
      );
    }
  }

  void _triggerRefresh() {
    if (mounted) {
      setState(() => _refreshKey++);
    }
  }

  /// Turnuvada "YouTube canlı yayın" açık mı (menüde "Yayını Bul" için).
  bool _youtubeLive = false;

  /// Medya sekmesinde çoklu silme: null kapalı, aksi hâlde seçili medya id'leri.
  final _photoSelection = ValueNotifier<Set<String>?>(null);

  /// Seçili fotoğrafları onayla siler.
  Future<void> _deleteSelectedPhotos() async {
    final ids = _photoSelection.value ?? const <String>{};
    if (ids.isEmpty) return;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Fotoğrafları Sil',
      message: ids.length == 1
          ? 'Seçili fotoğraf kalıcı olarak silinecek. Emin misiniz?'
          : 'Seçili ${ids.length} fotoğraf kalıcı olarak silinecek. '
                'Emin misiniz?',
      confirmLabel: 'ONAYLA',
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    var deleted = 0;
    try {
      for (final id in ids) {
        await ServiceLocator.matchService.deleteMatchMedia(id);
        deleted++;
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            deleted == 1 ? 'Fotoğraf silindi.' : '$deleted fotoğraf silindi.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Silinemedi: $e')));
    }
    _photoSelection.value = null;
    _triggerRefresh();
  }

  /// Medya sekmesindeki menüde "Canlı Yayını Kaldır" için.
  late final Stream<List<MatchMediaModel>> _fabMediaStream = ServiceLocator
      .matchService
      .watchMatchMedia(widget.match.id);

  /// Maçın canlı yayın linkini (linklerini) onayla kaldırır.
  Future<void> _removeLiveStream(List<MatchMediaModel> links) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Canlı Yayını Kaldır',
      message: 'Maçın canlı yayın linki kaldırılacak. Onaylıyor musunuz?',
      confirmLabel: 'KALDIR',
      destructive: true,
      icon: Icons.live_tv_rounded,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final l in links) {
        await ServiceLocator.matchService.deleteMatchMedia(l.id);
      }
      _triggerRefresh();
      messenger.showSnackBar(
        const SnackBar(content: Text('Canlı yayın linki kaldırıldı.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Kaldırılamadı: $e')));
    }
  }

  @override
  void dispose() {
    LeagueSwitchScope.setBandHidden(_bandRoute, false);
    _photoSelection.dispose();
    _controlOpenTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  String _friendlyLoadError(Object? error) {
    final s = (error ?? '').toString();
    final lower = s.toLowerCase();
    if (lower.contains('permission-denied')) {
      return 'Yetki hatası. Giriş yapıldı mı ve kullanıcı yetkisi doğru mu kontrol edin.\n\n$s';
    }
    if (lower.contains('requires an index') ||
        lower.contains('failed-precondition')) {
      return 'Sorgu için Firestore index gerekli olabilir.\n\n$s';
    }
    if (lower.contains('unavailable') || lower.contains('network')) {
      return 'Bağlantı hatası. İnternet bağlantısını kontrol edin.\n\n$s';
    }
    return s;
  }

  Future<void> _openPitchLocation(
    BuildContext context,
    String rawLocation,
  ) async {
    if (rawLocation.isEmpty) return;
    final uri = Uri.tryParse(rawLocation);
    if (uri == null || uri.scheme.isEmpty) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Konum linki geçersiz.')));
      return;
    }

    try {
      final can = await canLaunchUrl(uri);
      if (!can) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Link açılamadı.')));
        return;
      }
      final ok = await launchUrl(
        uri,
        mode: LaunchMode.externalNonBrowserApplication,
      );
      if (!ok) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Link açılamadı.')));
      }
    }
  }

  static const _hdrShadow = [
    Shadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 2)),
  ];

  /// Başlamamış maç, skor yerinde: büyük saat, altında tarih ve gün.
  Widget _kickoffBlock(MatchModel m) {
    final time = _kickoffTime(m);
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          time ?? '–',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 27,
            height: 1.1,
            fontFeatures: [FontFeature.tabularFigures()],
            shadows: _hdrShadow,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          d == null
              ? 'Tarih Belirlenmedi'
              : DateFormat('d MMMM y', 'tr_TR').format(d),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            shadows: _hdrShadow,
          ),
        ),
        if (d != null)
          Text(
            DateFormat('EEEE', 'tr_TR').format(d),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              shadows: _hdrShadow,
            ),
          ),
        MatchWeatherHeaderLine(matchId: m.id, shadows: _hdrShadow),
      ],
    );
  }

  /// Bilgi sekmesi: sahanın adı ve konum linki sahalar listesinden.
  Widget _infoTab(MatchModel m) {
    final pitchId = (m.pitchId ?? '').trim();
    return StreamBuilder<List<Pitch>>(
      stream: _pitchesStream,
      builder: (context, snap) {
        Pitch? pitch;
        for (final p in snap.data ?? const <Pitch>[]) {
          if (p.id == pitchId) {
            pitch = p;
            break;
          }
        }
        final location = (pitch?.location ?? '').trim();
        return MatchInfoTab(
          match: m,
          pitchName: pitch?.name,
          onDirections: location.isEmpty
              ? null
              : () => _openPitchLocation(context, location),
        );
      },
    );
  }

  /// Bandın alt satırı: ortalı stad ve haritaya götüren "Yol tarifi ›".
  /// (Tarih/saat başlamamış maçta ortada, başlamışta üst çubukta.)
  Widget _headerFooter(MatchModel m) {
    const small = TextStyle(
      color: Colors.white,
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      shadows: _hdrShadow,
    );
    final pitchId = (m.pitchId ?? '').trim();
    return SizedBox(
      height: 18,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (pitchId.isNotEmpty)
            Flexible(
              child: StreamBuilder<List<Pitch>>(
                stream: _pitchesStream,
                builder: (context, snap) {
                  Pitch? pitch;
                  for (final p in snap.data ?? const <Pitch>[]) {
                    if (p.id == pitchId) {
                      pitch = p;
                      break;
                    }
                  }
                  final name = pitch?.name ?? (m.pitchName ?? '').trim();
                  final location = (pitch?.location ?? '').trim();
                  if (name.isEmpty) return const SizedBox.shrink();
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        size: 12,
                        color: Colors.white70,
                      ),
                      const SizedBox(width: 2),
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ),
                      if (location.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () => _openPitchLocation(context, location),
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 1),
                            child: Text(
                              'Yol tarifi ›',
                              style: TextStyle(
                                color: AppAccent.light,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                shadows: _hdrShadow,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  /// "6 Ekim 2026 Pazartesi" (kısaltmasız); tarih yoksa null.
  String? _fullDate(MatchModel m) {
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    if (d == null) return null;
    return DateFormat('d MMMM y EEEE', 'tr_TR').format(d);
  }

  /// "20:00"; saat girilmemişse null.
  String? _kickoffTime(MatchModel m) {
    final t = (m.matchTime ?? '').trim();
    if (t.isEmpty || t == 'null') return null;
    return t;
  }

  /// Alt sol köşe: "6 Ekim 2026 Pazartesi · 22:00".
  String _dateTimeLine(MatchModel m) {
    final date = _fullDate(m) ?? 'Tarih Belirlenmedi';
    final time = _kickoffTime(m);
    return time == null ? date : '$date · $time';
  }

  Future<void> _setDetailsPending(MatchModel match, bool pending) async {
    try {
      await _matchService.setDetailsPending(match.id, pending);
      _triggerRefresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hata: ${dbErrorText(e)}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Widget? _buildTabFab({
    required MatchModel match,
    required int tabIndex,
    bool canUndo = false,
    bool canQuickScore = false,
    bool canControl = true,
    bool scheduleOnly = false,
    bool beforeWindow = false,
    String homeName = '',
    String awayName = '',
  }) {
    if (tabIndex == 1 || tabIndex == 3 || tabIndex == 99) return null;
    // İptal maçta işlem yok (iptali kaldırmak fikstürdeki maç menüsünde).
    if (match.status == MatchStatus.cancelled) return null;

    if (tabIndex == 0) {
      // Bitmiş maçta admin / kurucu başkan: hızlı skorla bitirilen maçın
      // olaylarını sonradan girer, skoru düzeltir.
      if (match.status == MatchStatus.finished) {
        if (!canQuickScore) return null;
        return _SpeedDialFab(
          key: ValueKey('fab_finished_${match.detailsPending}_$_detailEntry'),
          actions: [
            _SpeedDialAction(
              label: _detailEntry ? 'Detay Girişini Kapat' : 'Maç Detayı Gir',
              icon: _detailEntry
                  ? Icons.close_rounded
                  : Icons.edit_note_rounded,
              onTap: () => setState(() => _detailEntry = !_detailEntry),
            ),
            _SpeedDialAction(
              label: 'Skoru Düzelt',
              icon: Icons.scoreboard_outlined,
              onTap: () => showQuickScoreDialog(
                context,
                match: match,
                homeName: homeName,
                awayName: awayName,
                onSaved: _triggerRefresh,
              ),
            ),
            if (match.detailsPending)
              _SpeedDialAction(
                label: 'Detaylar Tamamlandı',
                icon: Icons.task_alt_rounded,
                onTap: () => _setDetailsPending(match, false),
              ),
          ],
        );
      }
      // Canlı maçta menü yok: olaylar alttaki hızlı girişten, devre ve Geri
      // Al skorun altındaki butonlardan; düzeltme olaya uzun basarak.
      if (match.status == MatchStatus.live ||
          match.status == MatchStatus.halftime) {
        return null;
      }
      // Maçın bölge sorumlusu yalnızca tarih, saat ve stadı girer.
      if (scheduleOnly) {
        return _SpeedDialFab(
          key: const ValueKey('fab_schedule'),
          actions: [
            if (_canAssignReferees(match))
              _SpeedDialAction(
                label: 'Hakem Ata',
                icon: Icons.sports_rounded,
                onTap: () => _openRefereePicker(match),
              ),
            _SpeedDialAction(
              label: 'Tarih Gir / Stad Seç',
              icon: Icons.edit_calendar_rounded,
              onTap: () => _openScheduleDialog(match),
            ),
          ],
        );
      }
      // Maçı başka sorumlu yönetirken giriş menüsü yerine kilitli düğme:
      // dokununca "Maçı X yönetiyor, devralmak ister misiniz?".
      if (!canControl) {
        if (beforeWindow ||
            !(match.status == MatchStatus.live ||
                match.status == MatchStatus.halftime)) {
          return null;
        }
        return FloatingActionButton(
          heroTag: 'fab_locked_${match.id}',
          backgroundColor: AppStyle.c(0xFF334155),
          foregroundColor: Colors.white,
          onPressed: () => askMatchTakeover(context, match.id),
          child: const Icon(Icons.lock_outline_rounded),
        );
      }
      // Skor ve olay girişi "Maçı yönet" şeridiyle birlikte (maçtan 1 saat
      // önce) açılır; öncesinde yalnız tarih girişi.
      return _SpeedDialFab(
        key: ValueKey('fab_detail_${beforeWindow}_$_detailEntry'),
        actions: [
          if (!beforeWindow &&
              canQuickScore &&
              match.status != MatchStatus.postponed &&
              match.status != MatchStatus.cancelled)
            _SpeedDialAction(
              label: 'Hızlı Skor Girişi',
              icon: Icons.scoreboard_outlined,
              onTap: () => showQuickScoreDialog(
                context,
                match: match,
                homeName: homeName,
                awayName: awayName,
                onSaved: _triggerRefresh,
              ),
            ),
          if (!beforeWindow)
            _SpeedDialAction(
              label: _detailEntry ? 'Detay Girişini Kapat' : 'Maç Detayı Gir',
              icon: _detailEntry
                  ? Icons.close_rounded
                  : Icons.edit_note_rounded,
              onTap: () => setState(() => _detailEntry = !_detailEntry),
            ),
          if (_canAssignReferees(match))
            _SpeedDialAction(
              label: 'Hakem Ata',
              icon: Icons.sports_rounded,
              onTap: () => _openRefereePicker(match),
            ),
          _SpeedDialAction(
            label: 'Tarih Gir / Stad Seç',
            icon: Icons.edit_calendar_rounded,
            onTap: () => _openScheduleDialog(match),
          ),
        ],
      );
    }

    if (tabIndex == 2) {
      return ValueListenableBuilder<Set<String>?>(
        valueListenable: _photoSelection,
        builder: (context, selected, _) => selected != null
            ? _selectionFab(selected.length)
            : StreamBuilder<List<MatchMediaModel>>(
                stream: _fabMediaStream,
                builder: (context, snap) {
                  final all = snap.data ?? const <MatchMediaModel>[];
                  final links = [
                    for (final m in all)
                      if (m.mediaType == kMediaLiveLink) m,
                  ];
                  final hasPhotos = all.any((m) => m.isPhoto);
                  final dial = _SpeedDialFab(
                    key: const ValueKey('fab_highlights'),
                    actions: [
                      _SpeedDialAction(
                        label: 'Medya Ekle',
                        icon: Icons.perm_media_rounded,
                        onTap: () =>
                            _openHighlightMediaAdder(match, _triggerRefresh),
                      ),
                      if (links.isEmpty)
                        _SpeedDialAction(
                          label: 'Yayın Linki Ekle',
                          icon: Icons.live_tv_rounded,
                          onTap: () => _openHighlightMediaAdder(
                            match,
                            _triggerRefresh,
                            type: kMediaLiveLink,
                          ),
                        ),
                      if (links.isEmpty && _youtubeLive)
                        _SpeedDialAction(
                          label: 'YouTube\'da Yayını Bul',
                          icon: Icons.travel_explore_rounded,
                          onTap: () => showYoutubeFindSheet(
                            context: context,
                            matchId: match.id,
                            onAttached: _triggerRefresh,
                            onManual: () => _openHighlightMediaAdder(
                              match,
                              _triggerRefresh,
                              type: kMediaLiveLink,
                            ),
                          ),
                        ),
                      if (links.isNotEmpty)
                        _SpeedDialAction(
                          label: 'Canlı Yayını Kaldır',
                          icon: Icons.tv_off_rounded,
                          onTap: () => _removeLiveStream(links),
                        ),
                    ],
                  );
                  // Silme yetkisi (bölge sorumlusu hariç) ve fotoğraf varsa çöp
                  // kutusu; yalnız Fotoğraflar alt sekmesinde.
                  if (scheduleOnly || !hasPhotos) return dial;
                  return ValueListenableBuilder<int>(
                    valueListenable: _mediaShownSection,
                    builder: (context, shown, _) => shown != 1
                        ? dial
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: 4,
                                  right: 10,
                                ),
                                child: FloatingActionButton(
                                  heroTag: 'media_delete',
                                  tooltip: 'Fotoğraf sil',
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  onPressed: () {
                                    _mediaSectionByMatch[match.id] = 1;
                                    _photoSelection.value = <String>{};
                                  },
                                  child: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                ),
                              ),
                              Flexible(child: dial),
                            ],
                          ),
                  );
                },
              ),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;

    return StreamBuilder<MatchModel>(
      stream: _matchStream,
      initialData: widget.match,
      builder: (context, matchSnap) {
        if (matchSnap.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('Maç Detayı')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Maç verisi yüklenemedi.\n\n${_friendlyLoadError(matchSnap.error)}',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        final m = matchSnap.data ?? widget.match;

        // Maç detayındaki yetkiler: admin, turnuva sahibi ve maçın gözlemcisi.
        final bool canManageLeague = session.canManageLeague(m.leagueId);
        final bool isSuperAdmin =
            canManageLeague ||
            (m.observerId != null && m.observerId == session.user?.id);
        // Bitmiş / iptal maçta yönetim kilidi yok (düzeltmeler serbest).
        // Maçtan 1 saat öncesine kadar yönetim şeridi ve maç akışı görünmez;
        // gözlemci atama, erteleme gibi işlemler açık kalır.
        final bool beforeWindow = _beforeControlWindow(m);
        final bool needsControl =
            isSuperAdmin &&
            !beforeWindow &&
            m.status != MatchStatus.finished &&
            m.status != MatchStatus.cancelled;
        final bool canControl = isSuperAdmin && (!needsControl || _hasControl);
        final ctl = MatchControlBar(
          key: ValueKey('ctl_${m.id}'),
          match: m,
          onChanged: (v) {
            if (mounted && v != _hasControl) {
              setState(() => _hasControl = v);
            }
          },
        );
        // Bitmiş/iptal maçta "Geri Al" üst çubukta (sekmelerin üstünde
        // ayrı satır açılmasın).
        final bool ended =
            m.status == MatchStatus.finished ||
            m.status == MatchStatus.cancelled;
        final bool managesHome =
            session.managesTeam(m.seasonId, m.homeTeamId) ||
            session.teamId == m.homeTeamId;
        final bool managesAway =
            session.managesTeam(m.seasonId, m.awayTeamId) ||
            session.teamId == m.awayTeamId;
        // Maç afişi: girişli herkes (taraftar dahil); misafir kayıt penceresi.
        final PosterAccess posterAccess = loggedInPosterAccess(context);
        // Dizilişte oyuna giren oyuncu yalnız canlı maçta ve yalnız
        // yetkiliye (admin, kurucu, gözlemci, takım sorumlusu) sahada
        // görünür; diğerleri ve maç bitince herkes ilk 11'i görür.
        final bool showLiveSubs =
            (isSuperAdmin || managesHome || managesAway) &&
            (m.status == MatchStatus.live || m.status == MatchStatus.halftime);
        // Yetkili ama maçı başkası yönetiyor: giriş denemesinde devir sorusu.
        final VoidCallback? lockedEdit =
            isSuperAdmin &&
                needsControl &&
                !canControl &&
                !beforeWindow &&
                (m.status == MatchStatus.live ||
                    m.status == MatchStatus.halftime)
            ? () => askMatchTakeover(context, m.id)
            : null;
        // Diziliş: maç başlamadan yetkililer ve takım sorumlusu; başladıktan
        // sonra admin, kurucu başkan ve maçı yöneten (diğerleri yalnız bakar).
        // Maçı yöneten (olay giren) yetkili de "Dizilişi Düzenle" ile
        // dizilişi değiştirir (sunucu: can_manage_match).
        final liveControl = isSuperAdmin && canControl;
        // Canlı maçta yalnız yöneten (admin / kurucu dahil, önce devralır).
        final bool canEditHome = _beforeKickoff(m)
            ? isSuperAdmin || managesHome
            : needsControl
            ? liveControl
            : canManageLeague || liveControl;
        final bool canEditAway = _beforeKickoff(m)
            ? isSuperAdmin || managesAway
            : needsControl
            ? liveControl
            : canManageLeague || liveControl;

        return StreamBuilder<List<Team>>(
          stream: _teamsStream,
          builder: (context, teamsSnap) {
            if (teamsSnap.hasError) {
              return Scaffold(
                appBar: AppBar(title: const Text('Maç Detayı')),
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Takım verileri yüklenemedi.\n\n${_friendlyLoadError(teamsSnap.error)}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            }
            final Map<String, String> logoMap = {};
            final Map<String, String> nameMap = {};
            Team? homeTeam, awayTeam;
            if (teamsSnap.hasData) {
              for (final team in teamsSnap.data!) {
                logoMap[team.id] = team.logoUrl;
                nameMap[team.id] = team.name;
                if (team.id == m.homeTeamId) homeTeam = team;
                if (team.id == m.awayTeamId) awayTeam = team;
              }
            }
            final sides = matchSideColors(
              homeFirst: homeTeam?.firstColor,
              homeSecond: homeTeam?.secondColor,
              awayFirst: awayTeam?.firstColor,
              awaySecond: awayTeam?.secondColor,
              fallback:
                  ActiveTournament.theme.value?.primary ??
                  const Color(0xFF064E3B),
            );

            final homeLogo = (logoMap[m.homeTeamId] ?? '').trim();
            final awayLogo = (logoMap[m.awayTeamId] ?? '').trim();
            final homeName = (nameMap[m.homeTeamId] ?? '').trim().isEmpty
                ? 'Ev Sahibi'
                : (nameMap[m.homeTeamId] ?? '').trim();
            final awayName = (nameMap[m.awayTeamId] ?? '').trim().isEmpty
                ? 'Deplasman'
                : (nameMap[m.awayTeamId] ?? '').trim();
            _names = (homeName, awayName);
            // Başlamamış maçta ortada skor yerine maç saati ve tarihi.
            final showKickoff = m.status == MatchStatus.notStarted;

            return Scaffold(
              extendBodyBehindAppBar: true,
              backgroundColor: AppStyle.c(0xFF0F172A),
              appBar: AppBar(
                toolbarHeight: 44,
                // Başlamış/bitmiş maçta tarih ve saat üst çubukta ortalı.
                centerTitle: true,
                // Yayın düğmesi geri/paylaş düğmeleriyle aynı satırda.
                title: _hasStream
                    ? _LiveWatchButton(
                        live:
                            m.status == MatchStatus.live ||
                            m.status == MatchStatus.halftime,
                        onTap: () {
                          final url = _streamUrl;
                          if (url == null) return;
                          // Yayın tam sayfa oynatıcıda (kullanıcı tercihi).
                          openYoutubeInApp(context, url, fullscreen: true);
                        },
                      )
                    : showKickoff
                    ? null
                    : Text(
                        _dateTimeLine(m),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                          shadows: _hdrShadow,
                        ),
                      ),
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                // Maç afişi (öncesi ve sonucu): admin, turnuva sahibi ve
                // maçtaki takımların sorumluları.
                actions: [
                  if (ended && canControl && canManageLeague && !beforeWindow)
                    IconButton(
                      tooltip: 'Son adımı geri al',
                      icon: const Icon(Icons.undo_rounded, color: Colors.white),
                      onPressed: () => _runPhaseAction(m, 'undo'),
                    ),
                  // Canlı yayın kağıdı (spiker): admin, kurucu, bölge
                  // sorumlusu; maç öncesi, canlı ve sonrası.
                  if (session.canSharePosters(m.leagueId) &&
                      m.status != MatchStatus.cancelled)
                    IconButton(
                      tooltip: 'Yayın Kağıdı',
                      icon: const Icon(
                        Icons.mic_none_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => BroadcastSheetScreen.open(
                        context,
                        match: m,
                        homeName: homeName,
                        awayName: awayName,
                        homeColor: sides.home,
                        awayColor: sides.away,
                      ),
                    ),
                  // Maç önü Reels videosu: admin, kurucu, bölge sorumlusu.
                  if (session.canSharePosters(m.leagueId) &&
                      m.status == MatchStatus.notStarted)
                    IconButton(
                      tooltip: 'Maç önü videosu',
                      icon: const Icon(
                        Icons.movie_creation_outlined,
                        color: Colors.white,
                      ),
                      onPressed: () => openMatchPreviewVideo(m.id),
                    ),
                  // Maçı Paylaş (link): herkese, her maçta. Uygulaması olanda
                  // maç detayı, olmayanda ligmasasi.com/mac sayfası açılır.
                  IconButton(
                    tooltip: 'Maçı Paylaş',
                    icon: const Icon(Icons.share_rounded, color: Colors.white),
                    onPressed: () => shareMatchLink(
                      context,
                      matchId: m.id,
                      homeName: homeName,
                      awayName: awayName,
                      homeScore:
                          m.status == MatchStatus.finished ||
                              m.status == MatchStatus.live ||
                              m.status == MatchStatus.halftime
                          ? m.homeScore
                          : null,
                      awayScore:
                          m.status == MatchStatus.finished ||
                              m.status == MatchStatus.live ||
                              m.status == MatchStatus.halftime
                          ? m.awayScore
                          : null,
                    ),
                  ),
                  // Ertelenen / iptal edilen maçın afişi yalnız admin.
                  // Misafir düğmeyi görür → kayıt penceresi.
                  if (posterAccess != PosterAccess.hidden &&
                      (session.isAdmin ||
                          (m.status != MatchStatus.postponed &&
                              m.status != MatchStatus.cancelled)))
                    IconButton(
                      tooltip: m.status == MatchStatus.finished
                          ? 'Maç sonucunu paylaş'
                          : 'Maç afişini paylaş',
                      icon: const Icon(
                        Icons.ios_share_rounded,
                        color: Colors.white,
                      ),
                      onPressed: posterAccess == PosterAccess.signup
                          ? () => signupGate(context, kind: GateKind.poster)
                          : () => _shareMatchPoster(
                              m: m,
                              homeName: homeName,
                              awayName: awayName,
                              homeLogo: homeLogo,
                              awayLogo: awayLogo,
                            ),
                    ),
                ],
              ),
              // Maçın bölge sorumlusu Maç sekmesinde tarih girişini, Medya
              // sekmesinde medya menüsünü görür.
              floatingActionButton:
                  _tab == 0 &&
                      isSuperAdmin &&
                      canControl &&
                      (m.status == MatchStatus.live ||
                          m.status == MatchStatus.halftime) &&
                      (AppSession.of(context).value.isAdmin ||
                          AppSettings.livePitchEnabled.value)
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: FloatingActionButton.extended(
                        heroTag: 'fab_live_pitch_${m.id}',
                        backgroundColor: kAdminAccent,
                        foregroundColor: Colors.white,
                        onPressed: () => _openLivePitchFromDetail(
                          m,
                          homeName,
                          awayName,
                          sides.home,
                          sides.away,
                          homeLogo,
                          awayLogo,
                        ),
                        icon: const Icon(Icons.fullscreen_rounded),
                        label: const Text(
                          'Tam Ekran Saha',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    )
                  : !(isSuperAdmin ||
                        (_matchRegionOwner && (_tab == 0 || _tab == 2)))
                  ? null
                  : _buildTabFab(
                      match: m,
                      tabIndex: _tab,
                      scheduleOnly: !isSuperAdmin,
                      beforeWindow: beforeWindow,
                      canUndo: canManageLeague,
                      canQuickScore: canManageLeague,
                      canControl: canControl,
                      homeName: homeName,
                      awayName: awayName,
                    ),
              // Canlı maçta yöneten yetkiliye hızlı olay girişi (Detay);
              // bitmiş maçta ☰ › Maç Detayı Gir ile açılır.
              bottomNavigationBar:
                  _tab == 0 &&
                      ((isSuperAdmin &&
                              canControl &&
                              (m.status == MatchStatus.live ||
                                  m.status == MatchStatus.halftime)) ||
                          // Menüyü görebilen açar; canlıda zaten açık.
                          _detailEntry)
                  ? MatchInsightsBuilder(
                      key: ValueKey('quick_insights_${m.id}'),
                      match: m,
                      builder: (context, insights) => _keepInsights(
                        insights,
                        QuickEventBarLive(
                          match: m,
                          homeName: homeName,
                          awayName: awayName,
                          homeColor: sides.home,
                          awayColor: sides.away,
                          onMoment: insights == null || !insights.rules.enabled
                              ? null
                              : (teamId) => openMatchMoments(
                                  context,
                                  match: m,
                                  insights: insights,
                                  homeName: homeName,
                                  awayName: awayName,
                                  teamId: teamId,
                                ),
                        ),
                      ),
                    )
                  : null,
              body: Column(
                children: [
                  // Alt köşeleri yuvarlak, gölgeli bant: içerikten net ayrılır.
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        bottom: AppStyle.rad(26),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 18,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        // Takım renkleri kenarlardan ortaya koyulaşır; saha çizgileri + alt şerit.
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _MatchHeaderPainter(sides),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.only(
                            // Takım bloğu üst çubuktaki turnuva bandının
                            // (44px) hemen altından başlar.
                            // Yayın varken tarih satırı Canlı Yayın
                            // düğmesine yaklaşır.
                            top:
                                MediaQuery.of(context).padding.top +
                                (_hasStream && !showKickoff ? 44 : 50),
                          ),
                          // Bant her sekmede aynı boyda (Diziliş'te de
                          // küçülmez). Altta iki uç: solda tarih/saat
                          // (başlamamış maçta ortada), sağda stad + yol
                          // tarifi.
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
                            child: Column(
                              children: [
                                // Yayın düğmesi üst çubukta; başlamış maçın
                                // tarihi o zaman skorun üstüne iner.
                                if (_hasStream && !showKickoff)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Transform.translate(
                                      offset: const Offset(0, -7),
                                      child: Text(
                                        _dateTimeLine(m),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.3,
                                          shadows: _hdrShadow,
                                        ),
                                      ),
                                    ),
                                  ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  // Üstten hizalı: isimler kaç satır olursa olsun
                                  // skor logolarla aynı hizada kalır.
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: _TeamInfo(
                                        name: homeName,
                                        logoUrl: homeLogo,
                                        teamId: m.homeTeamId,
                                        seasonId: m.seasonId,
                                        firstColor: homeTeam?.firstColor,
                                        secondColor: homeTeam?.secondColor,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 118,
                                      child: Padding(
                                        padding: EdgeInsets.only(
                                          top: showKickoff ? 24 : 0,
                                        ),
                                        child: showKickoff
                                            // Başlamamış maçta da sıradaki adım
                                            // (Başlama Düdüğü) görünür.
                                            ? Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  _kickoffBlock(m),
                                                  if (canControl &&
                                                      !beforeWindow &&
                                                      !ended)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                            top: 6,
                                                          ),
                                                      child: _MatchFlowBar(
                                                        match: m,
                                                        part: _FlowPart.next,
                                                        canUndo:
                                                            canManageLeague,
                                                        onAction: (action) =>
                                                            _runPhaseAction(
                                                              m,
                                                              action,
                                                            ),
                                                      ),
                                                    ),
                                                ],
                                              )
                                            // Skor logoların hizasında; dakika / durum
                                            // kapsülü skorun altında.
                                            : Column(
                                                children: [
                                                  // Dakika / durum kapsülü
                                                  // skorun üstünde ayrı satır:
                                                  // hiçbir yazı boyutunda skorla
                                                  // üst üste binmez. Kapsül
                                                  // sütundan geniş olabilir
                                                  // ("MS · UZATMADA"), ortalanır.
                                                  ConstrainedBox(
                                                    constraints:
                                                        const BoxConstraints(
                                                          minHeight: 20,
                                                        ),
                                                    // Görünmez kopya satırın
                                                    // yüksekliğini verir; asıl
                                                    // kapsül üstte, sütundan
                                                    // taşabilir.
                                                    child: Stack(
                                                      clipBehavior: Clip.none,
                                                      alignment: Alignment
                                                          .bottomCenter,
                                                      children: [
                                                        Visibility(
                                                          visible: false,
                                                          maintainSize: true,
                                                          maintainAnimation:
                                                              true,
                                                          maintainState: true,
                                                          child:
                                                              _MatchPhaseLabel(
                                                                match: m,
                                                              ),
                                                        ),
                                                        Positioned(
                                                          left: -48,
                                                          right: -48,
                                                          bottom: 0,
                                                          child: Center(
                                                            child:
                                                                _MatchPhaseLabel(
                                                                  match: m,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(height: 5),
                                                  if (KeskinBox.on)
                                                    KeskinBlock(
                                                      color: kAdminAccent,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 12,
                                                            vertical: 0,
                                                          ),
                                                      child: Text(
                                                        "${m.homeScore} - ${m.awayScore}",
                                                        style: TextStyle(
                                                          fontFamily:
                                                              'BarlowCondensed',
                                                          fontStyle:
                                                              FontStyle.italic,
                                                          color: AppStyle
                                                              .t
                                                              .onAccent,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          fontSize: 30,
                                                        ),
                                                      ),
                                                    )
                                                  else
                                                    Text(
                                                      "${m.homeScore} - ${m.awayScore}",
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 27,
                                                        shadows: _hdrShadow,
                                                      ),
                                                    ),
                                                  if (m.hasPens)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                            bottom: 3,
                                                          ),
                                                      child: Row(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        children: [
                                                          PenaltyBadge(
                                                            m.homePens!,
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          PenaltyBadge(
                                                            m.awayPens!,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  // Sıradaki adım (Maçı Bitir
                                                  // vb.) skorun altında.
                                                  if (canControl &&
                                                      !beforeWindow &&
                                                      !ended)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                            top: 6,
                                                          ),
                                                      child: _MatchFlowBar(
                                                        match: m,
                                                        part: _FlowPart.next,
                                                        canUndo:
                                                            canManageLeague,
                                                        onAction: (action) =>
                                                            _runPhaseAction(
                                                              m,
                                                              action,
                                                            ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                      ),
                                    ),
                                    Expanded(
                                      child: _TeamInfo(
                                        name: awayName,
                                        logoUrl: awayLogo,
                                        teamId: m.awayTeamId,
                                        seasonId: m.seasonId,
                                        firstColor: awayTeam?.firstColor,
                                        secondColor: awayTeam?.secondColor,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                _headerFooter(m),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        Column(
                          children: [
                            // Tek satır: solda yönetim rozeti, sağda küçük
                            // devre / Geri Al butonları (akışa yer kalsın).
                            if (needsControl ||
                                (canControl && !beforeWindow && !ended))
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  0,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (needsControl)
                                      Flexible(
                                        fit: canControl
                                            ? FlexFit.loose
                                            : FlexFit.tight,
                                        // Yönetiyorken tek sıra: dar
                                        // ekranda rozet küçülür, alta inmez.
                                        child: canControl
                                            ? FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: ctl,
                                              )
                                            : ctl,
                                      ),
                                    if (canControl &&
                                        !beforeWindow &&
                                        !ended) ...[
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: _MatchFlowBar(
                                            match: m,
                                            part: _FlowPart.tools,
                                            canUndo: canManageLeague,
                                            onAction: (action) =>
                                                _runPhaseAction(m, action),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            if (m.shootout != null &&
                                (isSuperAdmin || m.shootout!.isNotEmpty))
                              ShootoutBoard(
                                match: m,
                                homeName: homeName,
                                awayName: awayName,
                                canEdit:
                                    canControl && m.status == MatchStatus.live,
                                onKick: (home, scored) =>
                                    _shootoutKick(m, home, scored),
                              ),
                            _LiveStreamPanel(
                              key: ValueKey('live_${m.id}_$_refreshKey'),
                              matchId: m.id,
                              onAvailable: (url, title) {
                                // Gömme izni önceden sorulur; düğmeye
                                // basınca popup hemen açılır.
                                if (url != null) prefetchYoutubeEmbeddable(url);
                                if (url != _streamUrl) {
                                  setState(() {
                                    _streamUrl = url;
                                    _hasStream = url != null;
                                  });
                                }
                              },
                            ),
                            // Bitmiş maçın onaylı özeti: yayın panelinin
                            // eski yerinde dar bant; dokununca tam sayfa.
                            if (m.status == MatchStatus.finished)
                              MatchSummaryBand(
                                key: ValueKey('ozet_${m.id}'),
                                matchId: m.id,
                              ),
                            // Tam genişlikte sekme satırı: başlığın altında
                            // ayrı bir şerit, seçili sekmenin altı çizili.
                            Container(
                              height: 42,
                              margin: const EdgeInsets.only(top: 6),
                              decoration: BoxDecoration(
                                color: AppStyle.c(0xFF111A2E),
                                border: Border(
                                  bottom: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.08),
                                  ),
                                ),
                              ),
                              child: LayoutBuilder(
                                builder: (context, box) {
                                  const infoW = 46.0;
                                  final tabW =
                                      (box.maxWidth - infoW) /
                                      (_tabController.length - 1);
                                  return TabBar(
                                    controller: _tabController,
                                    dividerColor: Colors.transparent,
                                    indicatorSize: TabBarIndicatorSize.tab,
                                    indicatorColor: kAdminAccent,
                                    indicatorWeight: 3,
                                    // Keskin: seçili sekme turnuva renginde
                                    // dolu paralelkenar.
                                    indicator: KeskinBox.on
                                        ? ShapeDecoration(
                                            color: kAdminAccent,
                                            shape: const BeveledRectangleBorder(
                                              borderRadius: BorderRadius.only(
                                                topRight: Radius.circular(9),
                                                bottomLeft: Radius.circular(9),
                                              ),
                                            ),
                                          )
                                        : null,
                                    indicatorPadding: KeskinBox.on
                                        ? const EdgeInsets.symmetric(
                                            horizontal: 3,
                                            vertical: 6,
                                          )
                                        : EdgeInsets.zero,
                                    labelColor: KeskinBox.on
                                        ? AppStyle.t.onAccent
                                        : Colors.white,
                                    unselectedLabelColor: Colors.white60,
                                    overlayColor: WidgetStateProperty.all(
                                      Colors.transparent,
                                    ),
                                    // Bilgi ikonu dar; diğerleri kalan genişliği
                                    // eşit paylaşır.
                                    isScrollable: true,
                                    tabAlignment: TabAlignment.start,
                                    labelPadding: EdgeInsets.zero,
                                    labelStyle: const TextStyle(
                                      fontFamily: 'Batangas',
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11.5,
                                    ),
                                    unselectedLabelStyle: const TextStyle(
                                      fontFamily: 'Batangas',
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                    tabs: [
                                      const SizedBox(
                                        width: infoW,
                                        child: Tab(
                                          height: 42,
                                          child: Tooltip(
                                            message: 'Maç bilgisi',
                                            child: Icon(
                                              Icons.description_outlined,
                                              size: 21,
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: tabW,
                                        child: const _IconTab(
                                          icon: Icons.schedule_rounded,
                                          label: 'Detay',
                                        ),
                                      ),
                                      if (_statsTab)
                                        SizedBox(
                                          width: tabW,
                                          child: const _IconTab(
                                            icon: Icons.bar_chart_rounded,
                                            label: 'İstatistik',
                                          ),
                                        ),
                                      SizedBox(
                                        width: tabW,
                                        child: const _IconTab(
                                          icon: Icons.groups_rounded,
                                          label: 'Kadro',
                                        ),
                                      ),
                                      SizedBox(
                                        width: tabW,
                                        child: const _IconTab(
                                          icon:
                                              Icons.play_circle_outline_rounded,
                                          label: 'Medya',
                                        ),
                                      ),
                                      if (!_lineupInRoster)
                                        SizedBox(
                                          width: tabW,
                                          child: const _IconTab(
                                            icon: Icons.sports_soccer_rounded,
                                            label: 'Diziliş',
                                          ),
                                        ),
                                      if (_hasStandings)
                                        SizedBox(
                                          width: tabW,
                                          child: _IconTab(
                                            icon: Icons
                                                .format_list_numbered_rounded,
                                            label: 'Puan',
                                            // Maç oynanırken kırmızı nokta yanıp
                                            // söner.
                                            live:
                                                m.status == MatchStatus.live ||
                                                m.status ==
                                                    MatchStatus.halftime,
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            Expanded(
                              child: Container(
                                color: Colors.transparent,
                                child: TabBarView(
                                  controller: _tabController,
                                  children: [
                                    _infoTab(m),
                                    _DetailTab(
                                      match: m,
                                      homeColor: sides.home,
                                      awayColor: sides.away,
                                    ),
                                    if (_statsTab)
                                      MatchStatsTab(
                                        match: m,
                                        homeName: homeName,
                                        awayName: awayName,
                                        isAdmin: isSuperAdmin,
                                        homeColor: sides.home,
                                        awayColor: sides.away,
                                      ),

                                    _LineupTab(
                                      match: m,
                                      isSuperAdmin: isSuperAdmin,
                                      homeName: homeName,
                                      awayName: awayName,
                                      lineupOnTop: _lineupInRoster,
                                      homeColor: sides.home,
                                      awayColor: sides.away,
                                      homeLogo: homeLogo,
                                      awayLogo: awayLogo,
                                      canEditHome: canEditHome,
                                      canEditAway: canEditAway,
                                      canShareHome: isSuperAdmin || managesHome,
                                      canShareAway: isSuperAdmin || managesAway,
                                      // Canlı maçta yöneten yetkili dizilişteki
                                      // oyuncuya dokunarak olay ekler.
                                      canAddEvents:
                                          isSuperAdmin &&
                                          canControl &&
                                          (m.status == MatchStatus.live ||
                                              m.status == MatchStatus.halftime),
                                      showLiveSubs: showLiveSubs,
                                      onLockedEdit: lockedEdit,
                                      onPhase: canControl
                                          ? (ctx, action) =>
                                                _runPhaseAction(m, action, ctx)
                                          : null,
                                      onOpenRoster: _openRosterTab,
                                    ),

                                    _HighlightsTab(
                                      key: ValueKey(_refreshKey),
                                      match: m,
                                      selection: _photoSelection,
                                      isSuperAdmin: isSuperAdmin,
                                      onDataChanged: _triggerRefresh,
                                      homeName: homeName,
                                      awayName: awayName,
                                    ),
                                    if (!_lineupInRoster)
                                      FormationTab(
                                        match: m,
                                        homeName: homeName,
                                        awayName: awayName,
                                        homeColor: sides.home,
                                        awayColor: sides.away,
                                        canEditHome: canEditHome,
                                        canEditAway: canEditAway,
                                        canShareHome:
                                            isSuperAdmin || managesHome,
                                        canShareAway:
                                            isSuperAdmin || managesAway,
                                        // Sorumlu kendi takımıyla açar.
                                        onShare: (teamId) => shareLineupPoster(
                                          context,
                                          match: m,
                                          homeName: homeName,
                                          awayName: awayName,
                                          teamId: teamId,
                                          singleTeam: true,
                                        ),
                                        showSubs: showLiveSubs,
                                        initialTeam:
                                            !isSuperAdmin &&
                                                managesAway &&
                                                !managesHome
                                            ? 1
                                            : 0,
                                      ),
                                    if (_hasStandings)
                                      StandingsView(
                                        leagueId: m.leagueId,
                                        seasonId: m.seasonId,
                                        groupId: m.groupId ?? '',
                                        includeLive: true,
                                        highlightTeamIds: {
                                          m.homeTeamId,
                                          m.awayTeamId,
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// "Geri Al" onayı: hangi adımın geri alınacağı; dakika sayacı
  /// sıfırlanacaksa açıkça uyarılır.
  String _undoMessage(MatchModel m) {
    final minute = MatchClock.liveMinute(m);
    final now = minute == null ? '' : ' (şu an $minute)';
    if (m.status == MatchStatus.finished) {
      return 'Maç bitmemiş sayılır ve oynanıyor durumuna döner. Dakika '
          'sayacı değişmez.';
    }
    if (m.status == MatchStatus.live && m.shootout != null) {
      return 'Penaltı atışları silinir. Dakika sayacı değişmez.';
    }
    if (m.status == MatchStatus.live && m.extraTimeAt != null) {
      return 'Uzatma başlangıcı geri alınır; uzatma dakika sayacı '
          'sıfırlanır.';
    }
    if (m.status == MatchStatus.live && m.secondHalfAt != null) {
      return '⚠️ Maç devre arasına döner ve İKİNCİ YARI DAKİKA SAYACI '
          'SIFIRLANIR$now. İkinci yarıyı yeniden başlatınca sayaç baştan '
          'başlar.';
    }
    if (m.status == MatchStatus.halftime) {
      return 'Devre arası geri alınır; ilk yarı kaldığı dakikadan devam '
          'eder.';
    }
    if (m.status == MatchStatus.live) {
      return '⚠️ Maç "Başlamadı" durumuna döner ve DAKİKA SAYACI '
          'SIFIRLANIR$now. Maçı yeniden başlatınca sayaç 0. dakikadan '
          'başlar.';
    }
    return 'Maç bir önceki aşamaya döner.';
  }

  /// Akış adımını uygular; maç sonu için skor onayı ister.
  /// Alttaki olay çubuğunun puan bilgisi (tam ekrandaki OLAY için).
  MatchInsights? _barInsights;

  Widget _keepInsights(MatchInsights? i, Widget w) {
    _barInsights = i;
    return w;
  }

  /// Detay'daki yüzen düğme: tam ekran yatay saha (hızlı olay girişi).
  void _openLivePitchFromDetail(
    MatchModel m,
    String homeName,
    String awayName,
    Color homeColor,
    Color awayColor,
    String homeLogo,
    String awayLogo,
  ) {
    final s = AppSession.of(context).value;
    final staff = s.isAdmin || s.canManageLeague(m.leagueId) || s.isRegionOwner;
    openLivePitch(
      context,
      match: m,
      homeName: homeName,
      awayName: awayName,
      homeColor: homeColor,
      awayColor: awayColor,
      onSummary: (ctx) => showMatchDetailPopup(ctx, m),
      onPhase: (ctx, action) => _runPhaseAction(m, action, ctx),
      onOpenRoster: _openRosterTab,
      homeLogo: homeLogo,
      awayLogo: awayLogo,
      controlled:
          m.status == MatchStatus.live || m.status == MatchStatus.halftime,
      onMoments: !staff
          ? null
          : (ctx, teamId, playerId) async {
              final ins = _barInsights;
              if (ins == null || !ins.rules.enabled) return;
              await openMatchMoments(
                ctx,
                match: m,
                insights: ins,
                homeName: homeName,
                awayName: awayName,
                teamId: teamId,
                playerId: playerId,
              );
            },
    );
  }

  /// Kadro sekmesine geçer (esame girişi orada).
  void _openRosterTab() {
    final i = _physical(1);
    if (_tabController.length > i) _tabController.animateTo(i);
  }

  Future<void> _runPhaseAction(
    MatchModel m,
    String action, [
    BuildContext? from,
  ]) async {
    // Tam ekrandan çağrılınca pencereler oranın üstünde açılır.
    final context = from ?? this.context;
    if (action == 'clock') return _setClock(m);
    if (action == 'start') {
      final ok = await confirmStartWithRosters(
        context,
        m,
        homeName: _names.$1,
        awayName: _names.$2,
        onOpenRoster: from == null ? _openRosterTab : null,
      );
      if (!ok || !mounted || !context.mounted) return;
    }
    if (action == 'undo') {
      // Önce ne geri alınacağı: son olay (saat değişmez) ya da aşama.
      Map<String, dynamic>? pv;
      try {
        pv = Map<String, dynamic>.from(
          await Supabase.instance.client.rpc(
                'match_undo_preview',
                params: {'p_match_id': m.id},
              )
              as Map,
        );
      } catch (_) {}
      if (!mounted || !context.mounted) return;
      final event = pv?['kind'] == 'event';
      final resets = pv?['resets_clock'] == true;
      final label = pv?['label']?.toString();
      final ok = await showAdminConfirmDialog(
        context: context,
        title: event
            ? 'Son Olayı Geri Al'
            : resets
            ? 'Maç Saati Sıfırlanacak'
            : 'Son Adımı Geri Al',
        message: label == null
            ? _undoMessage(m)
            : event
            ? '$label silinecek. Maç saati ve durumu değişmez.'
            : '$label${resets ? '. Emin misiniz?' : '.'}',
        confirmLabel: 'GERİ AL',
        destructive: !event,
        icon: Icons.undo_rounded,
      );
      if (!ok) return;
    } else if (action == 'finish') {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: action == 'finish' ? 'Maçı Bitir' : 'Son Adımı Geri Al',
        message: action == 'finish'
            ? (m.isKnockout
                  ? 'Skor ${m.homeScore} - ${m.awayScore}'
                        '${m.hasPens ? ' (penaltılar ${m.homePens} - ${m.awayPens})' : ''}'
                        ' olarak kaydedilecek. Onaylıyor musunuz?'
                  : 'Skor ${m.homeScore} - ${m.awayScore} olarak kaydedilecek ve '
                        'maç puan durumuna yansıyacak. Onaylıyor musunuz?')
            : _undoMessage(m),
        confirmLabel: action == 'finish' ? 'BİTİR' : 'GERİ AL',
        destructive: action == 'undo',
        icon: action == 'finish'
            ? Icons.sports_score_rounded
            : Icons.undo_rounded,
      );
      if (!ok) return;
    }
    try {
      await _matchService.advanceMatchPhase(matchId: m.id, action: action);
    } catch (e) {
      if (!mounted || !context.mounted) return;
      final msg = e is PostgrestException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Canlı sayacı elle düzeltir: girilen dakika şu an olacak şekilde
  /// başlama ya da 2. yarı saati kaydırılır (match_set_clock).
  Future<void> _setClock(MatchModel m) async {
    await MatchClock.ensureLoaded();
    if (!mounted) return;
    final period = MatchClock.periodOf(m.seasonId);
    final now = MatchClock.liveMinuteParts(m);
    final v = await showMinuteInputDialog(
      context,
      title: 'Sayacı Düzelt',
      minute: now?.minute,
      added: now?.added,
      hint: m.secondHalfAt == null
          ? '1. yarı · şu an kaçıncı dakikadayız?'
          : '2. yarı · ${period + 1}. dakikadan başlar',
    );
    if (v == null || !mounted) return;
    try {
      await Supabase.instance.client.rpc(
        'match_set_clock',
        params: {'p_match_id': m.id, 'p_minute': v.minute + (v.added ?? 0)},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sayaç ${minuteLabel(v.minute, v.added)} olarak düzeltildi.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e is PostgrestException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Penaltı atışı ekler; [home] null ise son atışı geri alır.
  Future<void> _shootoutKick(MatchModel m, bool? home, bool scored) async {
    try {
      await _matchService.shootoutKick(
        matchId: m.id,
        home: home,
        scored: scored,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e is PostgrestException ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Tarih, saat ve stad (Fikstür'deki Maçı Düzenle penceresi).
  void _openScheduleDialog(MatchModel m) => showMatchScheduleDialog(
    context,
    match: m,
    onDataChanged: _triggerRefresh,
  );

  Future<void> _openHighlightMediaAdder(
    MatchModel matchModel,
    VoidCallback onSuccess, {
    String? type,
  }) async {
    // Fotoğraflar sekmesinde bir takım (ya da Karışık) seçiliyse pencere
    // "Maçtan Fotoğraflar" ve o takım seçili açılır.
    final filter = type == null && _mediaShownSection.value == 1
        ? _photoTeamByMatch[matchModel.id]
        : null;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => _MediaAdderDialog(
        match: matchModel,
        onSuccess: onSuccess,
        liveLinkOnly: type == kMediaLiveLink,
        initialType: filter == null ? null : 'Önemli An',
        initialPhotoTeamId: filter == _kMixedPhotos ? null : filter,
      ),
    );
  }

  /// Seçim modunda: Vazgeç + "Sil (n)".
  Widget _selectionFab(int count) => Padding(
    padding: const EdgeInsets.only(right: 4, bottom: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.extended(
          heroTag: 'media_select_cancel',
          backgroundColor: AppStyle.c(0xFF334155),
          foregroundColor: Colors.white,
          onPressed: () => _photoSelection.value = null,
          icon: const Icon(Icons.close_rounded),
          label: const Text('Vazgeç'),
        ),
        const SizedBox(width: 10),
        FloatingActionButton.extended(
          heroTag: 'media_select_delete',
          backgroundColor: count == 0
              ? const Color(0xFF7F1D1D)
              : const Color(0xFFDC2626),
          foregroundColor: Colors.white,
          onPressed: count == 0 ? null : _deleteSelectedPhotos,
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text(count == 0 ? 'Seçin' : 'Sil ($count)'),
        ),
      ],
    ),
  );
}

class _MediaAdderDialog extends StatefulWidget {
  final MatchModel match;
  final VoidCallback onSuccess;

  /// Menüdeki "Yayın Linki Ekle": yalnız YouTube yayın linki girilir.
  final bool liveLinkOnly;
  const _MediaAdderDialog({
    required this.match,
    required this.onSuccess,
    this.liveLinkOnly = false,
    this.initialType,
    this.initialPhotoTeamId,
  });

  /// Açılışta seçili medya türü (ör. panelden "Önemli An").
  final String? initialType;

  /// "Maçtan Fotoğraflar"ın açılıştaki takımı (null: Karışık).
  final String? initialPhotoTeamId;

  @override
  State<_MediaAdderDialog> createState() => _MediaAdderDialogState();
}

class _MediaAdderDialogState extends State<_MediaAdderDialog> {
  late String _selectedType = widget.liveLinkOnly
      ? kMediaLiveLink
      : (widget.initialType ?? 'Takım Fotosu');

  /// Maçta "Maçın Adamı" fotoğrafı var mı (tek olur; varsa listede yok).
  bool _hasManOfMatch = false;

  /// Takım Fotosu eklenebilecek taraflar (true = ev sahibi). Her takımın
  /// maçta tek takım fotoğrafı olur; eklenen takım listeden çıkar.
  List<bool> _freeSides = const [true, false];
  final _urlCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  /// Takım Fotosu'nun takımı; varsayılan yok, yanlış takıma gitmesin diye
  /// her yüklemede seçilir.
  bool? _isHomeTeam;

  /// "Maçtan Fotoğraflar"ın takımı; '' = Karışık (iki takım birden).
  late String _photoTeamId = widget.initialPhotoTeamId ?? '';

  /// Seçilen görseller (galeriden çoklu seçim).
  List<XFile> _pickedFiles = const [];
  bool _isUploading = false;

  /// Takım Fotosu seçiminde gösterilen takım adları.
  String _homeName = 'Ev Sahibi';
  String _awayName = 'Deplasman';

  /// Maçtaki fotoğraf sayısı (sınır göstergesi ve kontrolü için).
  late final Stream<List<MatchMediaModel>> _mediaStream = ServiceLocator
      .matchService
      .watchMatchMedia(widget.match.id);
  int _photoCount = 0;

  /// YouTube'a yapıştırılacak yayın başlığı (takım adları yüklenince dolar).
  String _broadcastTitle = '';

  @override
  void initState() {
    super.initState();
    final m = widget.match;
    _broadcastTitle = [
      if (m.week != null) '${m.week}. Hafta',
      broadcastCode(m.id),
    ].join(' | ');
    Supabase.instance.client
        .from('teams')
        .select('id, name')
        .inFilter('id', [m.homeTeamId, m.awayTeamId])
        .then((rows) {
          final name = {for (final r in rows) r['id']: '${r['name'] ?? ''}'};
          final home = shortTeamName(name[m.homeTeamId] ?? '');
          final away = shortTeamName(name[m.awayTeamId] ?? '');
          if (!mounted || home.isEmpty || away.isEmpty) return;
          setState(() {
            _broadcastTitle = '$home - $away | $_broadcastTitle';
            _homeName = home;
            _awayName = away;
          });
        })
        .catchError((_) {});
  }

  /// Canlı yayın linki seçiliyken: turnuva kanalındaki yayının başlığına
  /// yazılırsa link kendiliğinden eklenir.
  Widget _autoLinkHint() {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: kAdminAccent.withValues(alpha: 0.08),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: kAdminAccent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Otomatik eklensin',
                  style: TextStyle(
                    color: AppAccent.light,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Yayını turnuvanın YouTube kanalında bu başlıkla açın; '
                  'link birkaç dakika içinde kendiliğinden eklenir.',
                  style: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  _broadcastTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Başlığı kopyala',
            icon: Icon(Icons.copy_rounded, color: AppAccent.light),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _broadcastTitle));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Yayın başlığı kopyalandı.')),
              );
            },
          ),
        ],
      ),
    );
  }

  bool get _isUrlType =>
      _selectedType == kMediaLiveLink ||
      _selectedType == kMediaAlbumLink ||
      _selectedType == kMediaVideoLink;

  /// Seçilebilen türler; yayın linki menüdeki ayrı düğmeden eklenir.
  List<String> get _types => [
    if (_freeSides.isNotEmpty) 'Takım Fotosu',
    'Önemli An',
    if (!_hasManOfMatch) 'Maçın Adamı',
    kMediaVideoLink,
  ];

  static IconData _typeIcon(String t) => switch (t) {
    kMediaLiveLink => Icons.live_tv_rounded,
    kMediaAlbumLink => Icons.photo_library_outlined,
    kMediaVideoLink => Icons.smart_display_outlined,
    'Takım Fotosu' => Icons.groups_outlined,
    'Önemli An' => Icons.bolt_rounded,
    'Maçın Adamı' => Icons.star_outline_rounded,
    _ => Icons.perm_media_outlined,
  };

  Widget _inputRow({
    required IconData icon,
    required String label,
    required TextEditingController controller,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return AdminFieldRow(
      icon: icon,
      label: label,
      child: TextField(
        controller: controller,
        enabled: !_isUploading,
        maxLines: maxLines,
        minLines: 1,
        keyboardType: keyboardType,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        decoration: adminInlineInputDecoration(hint: hint),
      ),
    );
  }

  /// "Fotoğraflar 7 / 20" göstergesi; sınır dolunca kırmızı.
  Widget _photoCounter(int count, int limit) {
    final full = limit > 0 && count >= limit;
    final color = full ? const Color(0xFFF87171) : const Color(0xFF10B981);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: AppStyle.r(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.photo_outlined, size: 18, color: color),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Bu maçın fotoğrafları',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                limit == 0 ? '$count · sınırsız' : '$count / $limit',
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (limit > 0) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: AppStyle.r(4),
              child: LinearProgressIndicator(
                value: limit == 0 ? 1 : (count / limit).clamp(0, 1).toDouble(),
                minHeight: 5,
                color: color,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ],
          if (full && !_isUrlType) ...[
            const SizedBox(height: 8),
            const Text(
              'Fotoğraf sınırı doldu. Yeni fotoğraf için önce birini silin.',
              style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MatchMediaModel>>(
      stream: _mediaStream,
      builder: (context, snap) {
        final all = snap.data ?? const <MatchMediaModel>[];
        _photoCount =
            all.where((m) => m.isPhoto).length +
            MatchPhotoUploads.instance.pendingFor(widget.match.id);
        _hasManOfMatch = all.any((m) => m.mediaType == 'Maçın Adamı');
        final m = widget.match;
        final done = {
          for (final x in all)
            if (x.mediaType == 'Takım Fotosu') x.teamId,
        };
        _freeSides = [
          if (!done.contains(m.homeTeamId)) true,
          if (!done.contains(m.awayTeamId)) false,
        ];
        if (!_isUploading) {
          // İki takımın da fotoğrafı var: tür Önemli An'a geçer.
          if (_selectedType == 'Takım Fotosu' && _freeSides.isEmpty) {
            _selectedType = 'Önemli An';
          }
          // Tek takım kaldı: o seçili gelir; eklenmiş takım seçili kalmaz.
          if (_freeSides.length == 1) {
            _isHomeTeam = _freeSides.single;
          } else if (_isHomeTeam != null && !_freeSides.contains(_isHomeTeam)) {
            _isHomeTeam = null;
          }
        }
        return _buildDialog(context);
      },
    );
  }

  Widget _buildDialog(BuildContext context) {
    final isLink = _isUrlType;
    final isAlbum = _selectedType == kMediaAlbumLink;
    final isVideo = _selectedType == kMediaVideoLink;
    final limit = AppSettings.matchPhotoLimit.value;
    final full = !isLink && limit > 0 && _photoCount >= limit;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: AdminDialogCloseOverlay(
        onClose: _isUploading ? null : () => Navigator.pop(context),
        child: Container(
          decoration: adminDialogDecoration(),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminDialogHeader(
                  icon: widget.liveLinkOnly
                      ? Icons.live_tv_rounded
                      : Icons.perm_media_outlined,
                  title: widget.liveLinkOnly
                      ? 'Yayın Linki Ekle'
                      : 'Medya Ekle',
                ),
                const SizedBox(height: 18),
                if (!widget.liveLinkOnly) ...[
                  _photoCounter(_photoCount, limit),
                  const SizedBox(height: 12),
                ],
                AdminFieldGroup(
                  children: [
                    if (!widget.liveLinkOnly)
                      AdminSelectRow(
                        icon: _typeIcon(_selectedType),
                        label: 'Medya Türü',
                        value: mediaTypeLabel(_selectedType),
                        placeholder: 'Seçin',
                        onTap: _isUploading
                            ? null
                            : () async {
                                final v = await showAdminOptionPicker<String>(
                                  context: context,
                                  title: 'Medya Türü',
                                  items: _types,
                                  labelBuilder: mediaTypeLabel,
                                  selected: _selectedType,
                                );
                                if (v != null && mounted) {
                                  setState(() {
                                    _selectedType = v;
                                    _pickedFiles = const [];
                                  });
                                }
                              },
                      ),
                    if (isLink)
                      _inputRow(
                        icon: Icons.link_rounded,
                        label: isAlbum
                            ? 'Albüm Linki'
                            : isVideo
                            ? 'Video Linki'
                            : 'YouTube Linki',
                        controller: _urlCtrl,
                        hint: isAlbum
                            ? 'Drive veya Google Fotoğraflar linki'
                            : isVideo
                            ? 'YouTube, Instagram, halısaha sitesi…'
                            : 'https://youtube.com/...',
                        keyboardType: TextInputType.url,
                      )
                    else
                      AdminFieldRow(
                        icon: Icons.image_outlined,
                        label: 'Görsel',
                        onTap: _isUploading
                            ? null
                            : () async {
                                // Sınırsızda (0) üst sınır yok.
                                final room = limit == 0
                                    ? 1000
                                    : limit - _photoCount;
                                if (room <= 0) return;
                                final messenger = ScaffoldMessenger.of(context);
                                // Maçın Adamı ve Takım Fotosu tek fotoğraf.
                                if (_selectedType == 'Maçın Adamı' ||
                                    _selectedType == 'Takım Fotosu') {
                                  final one = await ImagePicker().pickImage(
                                    source: ImageSource.gallery,
                                    imageQuality: 85,
                                  );
                                  if (one == null || !mounted) return;
                                  setState(() => _pickedFiles = [one]);
                                  return;
                                }
                                // Çoklu seçim; her seçim öncekilere EKLENİR
                                // (Android seçicisi tek seferde en çok 100
                                // fotoğraf seçtirir). Aynı fotoğraf bir kez.
                                final have = _pickedFiles.length;
                                final left = room - have;
                                if (left <= 0) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Sınır doldu: en çok $room fotoğraf '
                                        'eklenebilir.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                final picked = await ImagePicker()
                                    .pickMultiImage(
                                      imageQuality: 85,
                                      limit: left > 1 && limit > 0
                                          ? left
                                          : null,
                                    );
                                if (picked.isEmpty || !mounted) return;
                                final seen = <String>{};
                                final merged = <XFile>[];
                                for (final f in [..._pickedFiles, ...picked]) {
                                  int size = 0;
                                  try {
                                    size = await f.length();
                                  } catch (_) {}
                                  if (seen.add('${f.name}|$size')) {
                                    merged.add(f);
                                  }
                                }
                                if (!mounted) return;
                                final added = merged.length - have;
                                setState(
                                  () =>
                                      _pickedFiles = merged.take(room).toList(),
                                );
                                if (merged.length > room) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Sınır nedeniyle $room fotoğraf '
                                        'alındı.',
                                      ),
                                    ),
                                  );
                                } else if (added < picked.length) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${picked.length - added} fotoğraf '
                                        'zaten seçiliydi.',
                                      ),
                                    ),
                                  );
                                }
                              },
                        trailing: _pickedFiles.length > 1 && !_isUploading
                            ? IconButton(
                                tooltip: 'Seçimi temizle',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    setState(() => _pickedFiles = const []),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white54,
                                ),
                              )
                            : const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white54,
                              ),
                        child: Text(
                          _pickedFiles.isEmpty
                              ? (_selectedType == 'Maçın Adamı' ||
                                        _selectedType == 'Takım Fotosu'
                                    ? 'Galeriden bir fotoğraf seçin'
                                    : 'Galeriden seçin (birden çok seçilebilir)')
                              : _pickedFiles.length > 1 && limit > 0
                              ? '${_pickedFiles.length} seçildi · '
                                    '${(limit - _photoCount - _pickedFiles.length).clamp(0, 1 << 20)} hak kaldı · eklemek için dokun'
                              : _pickedFiles.length > 1
                              ? '${_pickedFiles.length} seçildi · eklemek için dokun'
                              : '${_pickedFiles.length} fotoğraf seçildi',
                          style: TextStyle(
                            color: _pickedFiles.isEmpty
                                ? Colors.white38
                                : Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (_selectedType == 'Takım Fotosu')
                      AdminSelectRow(
                        icon: Icons.shield_outlined,
                        label: 'Takım',
                        value: _isHomeTeam == null
                            ? null
                            : (_isHomeTeam! ? _homeName : _awayName),
                        placeholder: 'Seçin',
                        // Diğer takımın fotoğrafı eklendiyse seçim kilitli.
                        locked: _freeSides.length == 1,
                        onTap: _isUploading || _freeSides.length < 2
                            ? null
                            : () async {
                                final v = await showAdminOptionPicker<bool>(
                                  context: context,
                                  title: 'Takım',
                                  items: _freeSides,
                                  labelBuilder: (h) =>
                                      h ? _homeName : _awayName,
                                  selected: _isHomeTeam,
                                );
                                if (v != null && mounted) {
                                  setState(() => _isHomeTeam = v);
                                }
                              },
                      ),
                    if (_selectedType == 'Önemli An')
                      AdminSelectRow(
                        icon: Icons.shield_outlined,
                        label: 'Takım',
                        value: _photoTeamLabel(_photoTeamId),
                        placeholder: 'Karışık (iki takım)',
                        onTap: _isUploading
                            ? null
                            : () async {
                                final m = widget.match;
                                final v = await showAdminOptionPicker<String>(
                                  context: context,
                                  title: 'Takım',
                                  items: [
                                    '',
                                    if (m.homeTeamId.isNotEmpty) m.homeTeamId,
                                    if (m.awayTeamId.isNotEmpty) m.awayTeamId,
                                  ],
                                  labelBuilder: _photoTeamLabel,
                                  selected: _photoTeamId,
                                );
                                if (v != null && mounted) {
                                  setState(() => _photoTeamId = v);
                                }
                              },
                      ),
                    _inputRow(
                      icon: Icons.notes_rounded,
                      label: 'Açıklama (İsteğe Bağlı)',
                      controller: _descCtrl,
                      hint: 'Kısa bir açıklama',
                      maxLines: 2,
                    ),
                  ],
                ),
                if (_selectedType == kMediaLiveLink) _autoLinkHint(),
                if (isAlbum || isVideo) ...[
                  const SizedBox(height: 10),
                  Text(
                    isAlbum
                        ? 'Albüm paylaşımı "Bağlantıya sahip herkes · '
                              'Görüntüleyen" olmalı; yoksa her izleyici erişim '
                              'izni ister.'
                        : 'Gol, pozisyon ya da röportaj videosu; her klip '
                              'ayrı link. YouTube uygulamada oynar, diğerleri '
                              '(Sosyal Halısaha vb.) uygulama içi tarayıcıda '
                              'açılır. Halısaha siteleri videoları bir süre '
                              'sonra silebilir.',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12.5,
                    ),
                  ),
                ],
                if (!isLink && _pickedFiles.length == 1) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: AppStyle.r(16),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Image(
                        image: pickedImageProvider(_pickedFiles.first),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ],
                if (!isLink && _pickedFiles.length > 1) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pickedFiles.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ClipRRect(
                        borderRadius: AppStyle.r(10),
                        child: SizedBox(
                          width: 84,
                          child: Image(
                            image: pickedImageProvider(_pickedFiles[i]),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                AdminPrimaryButton(
                  label: 'KAYDET',
                  busy: _isUploading,
                  onPressed: full ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _photoTeamLabel(String id) => id == widget.match.homeTeamId
      ? _homeName
      : id == widget.match.awayTeamId
      ? _awayName
      : 'Karışık (iki takım)';

  Future<void> _save() async {
    final m = widget.match;
    final desc = _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim();
    if (_selectedType == 'Takım Fotosu' &&
        (_isHomeTeam == null || !_freeSides.contains(_isHomeTeam))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Takımı seçin.')));
      return;
    }
    final teamId = _selectedType == 'Takım Fotosu'
        ? (_isHomeTeam! ? m.homeTeamId : m.awayTeamId)
        : (_selectedType == 'Önemli An' && _photoTeamId.isNotEmpty
              ? _photoTeamId
              : null);
    MatchMediaModel media(String url) => MatchMediaModel(
      id: '',
      matchId: m.id,
      mediaType: _selectedType,
      url: url,
      description: desc,
      teamId: teamId,
      createdAt: DateTime.now(),
    );
    void snack(String text, {Color? color}) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
    }

    if (_isUrlType) {
      final finalUrl = _urlCtrl.text.trim();
      final uri = Uri.tryParse(finalUrl);
      if (finalUrl.isEmpty ||
          uri == null ||
          !(uri.scheme == 'http' || uri.scheme == 'https')) {
        snack(
          _selectedType == kMediaAlbumLink
              ? 'Lütfen geçerli bir albüm linki girin (https://...).'
              : _selectedType == kMediaVideoLink
              ? 'Lütfen geçerli bir video linki girin (https://...).'
              : 'Lütfen geçerli bir yayın linki girin.',
        );
        return;
      }
      setState(() => _isUploading = true);
      try {
        await ServiceLocator.matchService.addMatchMedia(media(finalUrl));
        if (!mounted) return;
        Navigator.pop(context);
        widget.onSuccess();
        snack('Medya başarıyla eklendi.', color: Colors.green);
      } catch (e) {
        snack(
          e is PostgrestException ? e.message : 'Kayıt Hatası: $e',
          color: Colors.red,
        );
      } finally {
        if (mounted && _isUploading) setState(() => _isUploading = false);
      }
      return;
    }

    final limit = AppSettings.matchPhotoLimit.value;
    if (limit > 0 && _photoCount >= limit) {
      snack('Bu maç için fotoğraf sınırı ($limit) doldu.');
      return;
    }
    if (_pickedFiles.isEmpty) {
      snack('Lütfen en az bir görsel seçin.');
      return;
    }
    // Sınırsızda (0) hepsi; sınırlıda kalan yer kadar.
    final files = limit > 0
        ? _pickedFiles.take((limit - _photoCount).clamp(0, 1 << 20)).toList()
        : _pickedFiles.toList();
    // Yükleme arka planda sürer (pencere hemen kapanır; ilerleme altta
    // şeritte görünür, bkz. MatchPhotoUploads).
    MatchPhotoUploads.instance.add(
      files,
      matchId: m.id,
      mediaType: _selectedType,
      description: desc,
      teamId: teamId,
    );
    // Ekleme sonrası Fotoğraflar sekmesi açık kalır.
    _mediaSectionByMatch[m.id] = 1;
    Navigator.pop(context);
    widget.onSuccess();
  }
}

class _SpeedDialAction {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _SpeedDialAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });
}

class _SpeedDialFab extends StatefulWidget {
  final List<_SpeedDialAction> actions;

  const _SpeedDialFab({super.key, required this.actions});

  @override
  State<_SpeedDialFab> createState() => _SpeedDialFabState();
}

class _SpeedDialFabState extends State<_SpeedDialFab> {
  bool _open = false;

  void _toggle() {
    setState(() => _open = !_open);
  }

  void _close() {
    if (!_open) return;
    setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;

    return Stack(
      alignment: Alignment.bottomRight,
      children: [
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.shrink(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 4, bottom: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Takım ekranındaki "İşlemler" listesi gibi: ikon ve yazı tek
              // satır, satırın tamamı dokunulabilir.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.92, end: 1.0).animate(a),
                    alignment: Alignment.bottomRight,
                    child: c,
                  ),
                ),
                child: !_open
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: AppStyle.c(0xFF1E293B),
                          elevation: 10,
                          shape: RoundedRectangleBorder(
                            borderRadius: AppStyle.r(14),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.10),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ConstrainedBox(
                            // Takım adı + işlem tek satıra sığsın.
                            constraints: BoxConstraints(
                              minWidth: 220,
                              maxWidth: math.min(
                                360,
                                MediaQuery.sizeOf(context).width - 40,
                              ),
                            ),
                            child: IntrinsicWidth(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SizedBox(height: 6),
                                  for (final a in actions)
                                    InkWell(
                                      onTap: () {
                                        _close();
                                        a.onTap();
                                      },
                                      child: SizedBox(
                                        height: 48,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                a.icon,
                                                size: 20,
                                                color: kAdminAccent,
                                              ),
                                              const SizedBox(width: 12),
                                              Flexible(
                                                child: Text(
                                                  a.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 6),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              SizedBox(
                width: 46,
                height: 46,
                child: FittedBox(
                  child: FloatingActionButton(
                    heroTag: 'speed_main',
                    onPressed: _toggle,
                    tooltip: _open ? 'Kapat' : 'İşlemler',
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      transitionBuilder: (c, a) =>
                          RotationTransition(turns: a, child: c),
                      child: Icon(
                        _open ? Icons.close_rounded : Icons.menu_rounded,
                        key: ValueKey(_open),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// --- TAB İÇERİKLERİ ---

class _HighlightsTab extends StatefulWidget {
  final MatchModel match;
  final ValueNotifier<Set<String>?> selection;
  final bool isSuperAdmin;
  final VoidCallback onDataChanged;
  final String homeName;
  final String awayName;
  const _HighlightsTab({
    super.key,
    required this.match,
    required this.selection,
    required this.isSuperAdmin,
    required this.onDataChanged,
    required this.homeName,
    required this.awayName,
  });

  @override
  State<_HighlightsTab> createState() => _HighlightsTabState();
}

class _HighlightsTabState extends State<_HighlightsTab>
    with AutomaticKeepAliveClientMixin {
  late final Stream<List<MatchMediaModel>> _mediaStream = ServiceLocator
      .matchService
      .watchMatchMedia(widget.match.id);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _HighlightsTabView(
      match: widget.match,
      selection: widget.selection,
      isSuperAdmin: widget.isSuperAdmin,
      onDataChanged: widget.onDataChanged,
      mediaStream: _mediaStream,
      homeName: widget.homeName,
      awayName: widget.awayName,
    );
  }
}

/// Maç fotoğrafları: takım filtresi + 3 sütunlu ızgara (yalnızca ekrana
/// gelen küçük resimler yüklenir), dokununca kaydırmalı tam ekran galeri.
/// Yayın linki burada listelenmez; skorun altında gösterilir.
class _HighlightsTabView extends StatefulWidget {
  final MatchModel match;

  /// Çoklu silme seçimi (null: kapalı); menüdeki çöp kutusu açar.
  final ValueNotifier<Set<String>?> selection;
  final bool isSuperAdmin;
  final VoidCallback onDataChanged;
  final Stream<List<MatchMediaModel>> mediaStream;
  final String homeName;
  final String awayName;
  const _HighlightsTabView({
    required this.match,
    required this.selection,
    required this.isSuperAdmin,
    required this.onDataChanged,
    required this.mediaStream,
    required this.homeName,
    required this.awayName,
  });

  @override
  State<_HighlightsTabView> createState() => _HighlightsTabViewState();
}

/// Medya alt sekmesi maç başına hatırlanır: ekleme sonrası sekme yeniden
/// kurulunca (ör. fotoğraf eklendi) Gol Videoları'na dönmez.
final Map<String, int> _mediaSectionByMatch = {};

/// Medya sekmesinde o an görünen alt sekme (0 Gol Videoları, 1 Fotoğraflar,
/// 2 Röportajlar);
/// fotoğraf silme düğmesi yalnız Fotoğraflar'da görünür.
final _mediaShownSection = ValueNotifier<int>(0);

/// Fotoğraflar sekmesindeki takım süzgeci maç başına (null: Tümü,
/// [_kMixedPhotos]: takımsız). "Medya Ekle" bu takımla açılır.
final Map<String, String?> _photoTeamByMatch = {};
const _kMixedPhotos = '_mixed';

class _HighlightsTabViewState extends State<_HighlightsTabView> {
  /// null: tümü; [_kMixedPhotos]: takımsız; aksi hâlde takım id'si.
  String? get _teamFilter => _photoTeamByMatch[widget.match.id];
  set _teamFilter(String? v) => _photoTeamByMatch[widget.match.id] = v;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_onSelection);
    KeyMomentService.changes.addListener(_onSelection);
    if (widget.match.status == MatchStatus.finished) {
      KeyMomentService.fetch(widget.match.id).catchError((_) => <KeyMoment>[]);
    }
  }

  @override
  void dispose() {
    widget.selection.removeListener(_onSelection);
    KeyMomentService.changes.removeListener(_onSelection);
    super.dispose();
  }

  void _onSelection() {
    if (mounted) setState(() {});
  }

  void _toggleSelect(String id) {
    final cur = widget.selection.value;
    if (cur == null) return;
    final next = {...cur};
    if (!next.remove(id)) next.add(id);
    widget.selection.value = next;
  }

  /// Alt sekme: 0 Gol Videoları, 1 Fotoğraflar (null: içeriğe göre).
  int? get _section => _mediaSectionByMatch[widget.match.id];
  set _section(int? v) {
    if (v == null) {
      _mediaSectionByMatch.remove(widget.match.id);
    } else {
      _mediaSectionByMatch[widget.match.id] = v;
    }
  }

  /// [moments]: Anlar sekmesi görünsün mü ve etiketteki sayı (onaylı an;
  /// yalnız bekleyen varsa sayısız). [staff]: Goller ve Anlar sekmeleri
  /// yalnız admin, kurucu ve bölge sorumlusuna görünür; diğerleri gollere ve
  /// anlara Detay'daki maç özeti şeridinden ulaşır.
  Widget _sectionSwitch(
    int selected,
    int photoCount, {
    ({int approved})? moments,
    bool staff = false,
  }) {
    final accent = ActiveTournament.theme.value?.secondary ?? kAdminAccent;
    Widget item(int i, IconData icon, String label) {
      final on = selected == i;
      return Expanded(
        child: GestureDetector(
          onTap: () async {
            // Misafir: Fotoğraflar kayıt ister (gol videoları oynatıcıda
            // kayıt ister).
            if (i != 0 && await signupGate(context, kind: GateKind.media)) {
              return;
            }
            if (mounted) setState(() => _section = i);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: on ? accent : Colors.transparent,
              borderRadius: AppStyle.r(10),
            ),
            // Dört sekmede dar ekranda yazı sığmazsa küçülür.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: on ? onColorOf(accent) : Colors.white60,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: on ? onColorOf(accent) : Colors.white60,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.3),
          borderRadius: AppStyle.r(12),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            if (staff) item(0, Icons.movie_outlined, 'Goller'),
            if (staff && moments != null)
              item(
                3,
                Icons.star_outline_rounded,
                moments.approved == 0 ? 'Anlar' : 'Anlar (${moments.approved})',
              ),
            item(
              1,
              Icons.photo_outlined,
              photoCount == 0 ? 'Fotoğraflar' : 'Fotoğraf ($photoCount)',
            ),
            item(2, Icons.mic_none_rounded, 'Röportaj'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MatchMediaModel>>(
      stream: widget.mediaStream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Hata: ${snap.error}'));
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final all = snap.data ?? const <MatchMediaModel>[];
        final albums = [
          for (final m in all)
            if (m.mediaType == kMediaAlbumLink && m.url.trim().isNotEmpty) m,
        ];
        final videos = [
          for (final m in all)
            if (m.mediaType == kMediaVideoLink && m.url.trim().isNotEmpty) m,
        ];
        final photos = all.where((m) => m.isPhoto).toList()
          ..sort(
            (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
              a.createdAt ?? DateTime(0),
            ),
          );
        final session = AppSession.of(context).value;
        // YZ yalnız maç yayınını tarar; yayın linki yoksa kart çıkmaz.
        final hasStream = all.any(
          (m) => m.mediaType == 'Maç Yayın Linki' && m.url.trim().isNotEmpty,
        );
        // Önemli anlar (Anlar sekmesi yalnız an varsa; kullanıcı onaylıları,
        // maçı yöneten bekleyenleri de görür).
        final moments =
            KeyMomentService.cached(widget.match.id) ?? const <KeyMoment>[];
        final canReviewMoments =
            session.canManageLeague(widget.match.leagueId) ||
            session.regionsInSeason(widget.match.seasonId).isNotEmpty;
        // Goller / Anlar sekmeleri yalnız yetkiliye (admin, kurucu, bölge
        // sorumlusu); diğerleri Fotoğraf ve Röportaj görür.
        final staff = canReviewMoments;
        // Varsayılan (yetkili): yayın ya da video varsa Gol Videoları.
        var section = !staff
            ? (_section == 2 ? 2 : 1)
            : _section ??
                  (hasStream || videos.isNotEmpty || photos.isEmpty ? 0 : 1);
        if (section == 3 && moments.isEmpty) section = 0;
        if (_mediaShownSection.value != section) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _mediaShownSection.value = section,
          );
        }
        final switcher = _sectionSwitch(
          section,
          photos.length,
          moments: moments.isEmpty
              ? null
              : (approved: moments.where((m) => m.isApproved).length),
          staff: staff,
        );
        // Misafir: fotoğraf ve röportaj kayıt ister.
        if (isGuest(context) && (section == 1 || section == 2)) {
          return Column(
            children: [
              switcher,
              Expanded(child: _guestLock(section == 1)),
            ],
          );
        }
        if (section == 3) {
          return Column(
            children: [
              switcher,
              Expanded(
                child: KeyMomentsView(
                  match: widget.match,
                  moments: moments,
                  homeName: widget.homeName,
                  awayName: widget.awayName,
                  canReview: canReviewMoments,
                ),
              ),
            ],
          );
        }
        if (section == 2) {
          final m = widget.match;
          return Column(
            children: [
              switcher,
              Expanded(
                child: MatchInterviewsView(
                  match: VideoMatchRef(
                    id: m.id,
                    homeId: m.homeTeamId,
                    homeName: widget.homeName,
                    awayId: m.awayTeamId,
                    awayName: widget.awayName,
                  ),
                  canManage: canManageVideos(session, m.leagueId, m.seasonId),
                ),
              ),
            ],
          );
        }
        if (section == 0) {
          return Column(
            children: [
              switcher,
              Expanded(
                child: ListView(
                  // Altta sağdaki menü düğmesi son kartı örtmesin.
                  padding: const EdgeInsets.only(bottom: 104),
                  children: [
                    MatchHighlightsStrip(
                      match: widget.match,
                      homeName: widget.homeName,
                      awayName: widget.awayName,
                      hasStream: hasStream,
                      canReview:
                          session.canManageLeague(widget.match.leagueId) ||
                          session
                              .regionsInSeason(widget.match.seasonId)
                              .isNotEmpty,
                      trailing: [
                        for (final v in videos) _albumCard(context, v),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        // Yetkili: takım fotosu seçilmemişse kısa yol şeridi.
        final teamPhotoOf = {
          for (final p in photos)
            if (p.mediaType == 'Takım Fotosu' && p.teamId != null) p.teamId!,
        };
        final missingTeams = [
          for (final t in [widget.match.homeTeamId, widget.match.awayTeamId])
            if (t.isNotEmpty && !teamPhotoOf.contains(t)) t,
        ];
        final header = <Widget>[
          switcher,
          for (final a in albums) _albumCard(context, a),
          if (staff && photos.isNotEmpty && missingTeams.isNotEmpty)
            _teamPhotoBanner(missingTeams),
        ];
        final m = widget.match;
        bool isTeam(MatchMediaModel p) =>
            p.teamId == m.homeTeamId || p.teamId == m.awayTeamId;
        final homeCount = photos.where((p) => p.teamId == m.homeTeamId).length;
        final awayCount = photos.where((p) => p.teamId == m.awayTeamId).length;
        final mixedCount = photos.length - homeCount - awayCount;
        // Süzgeç yalnız takımlı fotoğraf varsa; fotoğrafı olmayan takım
        // (ve boş Karışık) gösterilmez.
        final showFilter = homeCount > 0 || awayCount > 0;
        // Süzgeçteki seçim bu maçın takımı değilse (eski kayıt) ya da o
        // seçimde fotoğraf kalmadıysa (sekmesi gizli) Tümü.
        final f = _teamFilter;
        final filter =
            !showFilter ||
                (f == _kMixedPhotos && mixedCount == 0) ||
                (f == m.homeTeamId && homeCount == 0) ||
                (f == m.awayTeamId && awayCount == 0)
            ? null
            : f == null ||
                  f == _kMixedPhotos ||
                  f == m.homeTeamId ||
                  f == m.awayTeamId
            ? f
            : null;
        final shown = filter == null
            ? photos
            : filter == _kMixedPhotos
            ? photos.where((p) => !isTeam(p)).toList()
            : photos.where((p) => p.teamId == filter).toList();
        final filterBar = !showFilter
            ? null
            : SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  children: [
                    _filterChip('Tümü', photos.length, null),
                    if (m.homeTeamId.isNotEmpty && homeCount > 0)
                      _filterChip(
                        shortTeamName(widget.homeName),
                        homeCount,
                        m.homeTeamId,
                      ),
                    if (m.awayTeamId.isNotEmpty && awayCount > 0)
                      _filterChip(
                        shortTeamName(widget.awayName),
                        awayCount,
                        m.awayTeamId,
                      ),
                    if (mixedCount > 0)
                      _filterChip('Karışık', mixedCount, _kMixedPhotos),
                  ],
                ),
              );
        if (photos.isEmpty) {
          return Column(
            children: [
              ...header,
              ?filterBar,
              const Expanded(
                child: Center(
                  child: Text(
                    'Henüz fotoğraf eklenmedi.',
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            ...header,
            // Seçim: tek tek dokunarak ya da "Tümünü Seç"; seçilenler
            // indirilir (yalnız admin, yalnız uygulamada) ya da silinir (alt
            // düğmeler). Seçim kapalıyken admin "Seç ve İndir" ile açar.
            if (widget.selection.value != null && shown.isNotEmpty)
              _selectBar(shown, canDownload: !kIsWeb && session.isAdmin)
            else if (!kIsWeb && session.isAdmin && shown.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                  child: _photoToolButton(
                    onPressed: _bulkBusy
                        ? null
                        : () => widget.selection.value = <String>{},
                    icon: const Icon(Icons.checklist_rounded, size: 19),
                    label: 'Seç ve İndir (${shown.length})',
                  ),
                ),
              ),
            ?filterBar,
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        filter == _kMixedPhotos
                            ? 'Karışık fotoğraf yok.'
                            : 'Bu takım için fotoğraf yok.',
                        style: const TextStyle(color: Colors.white60),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(2, 6, 2, 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _tile(context, shown, i),
                    ),
            ),
          ],
        );
      },
    );
  }

  bool _bulkBusy = false;
  int _bulkDone = 0;

  /// Seçim modunda ızgaranın üstü: Tümünü Seç / Seçimi Kaldır, seçili sayısı
  /// ve (admin, uygulama) seçilenleri indirme.
  Widget _selectBar(List<MatchMediaModel> shown, {required bool canDownload}) {
    final sel = widget.selection.value ?? const <String>{};
    final ids = {for (final m in shown) m.id};
    final allOn = ids.isNotEmpty && ids.every(sel.contains);
    final picked = [
      for (final m in shown)
        if (sel.contains(m.id)) m,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
      // İki düğme en çok yarı yarıya; dar ekranda / büyük yazıda yazı
      // kısalır, satır taşmaz. Seçili sayısı İndir düğmesinde; indirme yoksa
      // (silme seçimi) sağda yazılır.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: _photoToolButton(
              onPressed: _bulkBusy
                  ? null
                  : () => widget.selection.value = allOn
                        ? (Set<String>.of(sel)..removeAll(ids))
                        : {...sel, ...ids},
              icon: Icon(
                allOn
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 19,
              ),
              label: allOn ? 'Seçimi Kaldır' : 'Tümünü Seç',
              tonal: false,
            ),
          ),
          const SizedBox(width: 10),
          if (!canDownload)
            Text(
              '${sel.length} seçili',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            Flexible(
              child: _photoToolButton(
                filled: true,
                onPressed: _bulkBusy || picked.isEmpty
                    ? null
                    : () async {
                        await _downloadAll(picked);
                        if (mounted) widget.selection.value = null;
                      },
                icon: _bulkBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white70,
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 19),
                label: _bulkBusy
                    ? 'İndiriliyor $_bulkDone / ${picked.length.clamp(0, 100)}'
                    : 'İndir (${picked.length})',
              ),
            ),
        ],
      ),
    );
  }

  /// Fotoğraflar sekmesinin araç düğmeleri (Seç ve İndir, Tümünü Seç,
  /// İndir): tema renginde, kalın ve 40 px yüksek; koyu zeminde okunur.
  /// [filled]: dolu vurgu (asıl işlem); [tonal]: açık vurgu zemini; ikisi de
  /// değilse beyaz çerçeveli.
  Widget _photoToolButton({
    required VoidCallback? onPressed,
    required Widget icon,
    required String label,
    bool filled = false,
    bool tonal = true,
  }) {
    final accent = kAdminAccent;
    final Color fg;
    final Color bg;
    final Color border;
    if (filled) {
      fg = onPressed == null ? Colors.white54 : kAdminOnAccent;
      bg = onPressed == null ? const Color(0xFF334155) : accent;
      border = Colors.transparent;
    } else if (tonal) {
      fg = onPressed == null ? Colors.white54 : Colors.white;
      bg = accent.withValues(alpha: 0.22);
      border = accent.withValues(alpha: 0.7);
    } else {
      fg = onPressed == null ? Colors.white54 : Colors.white;
      bg = Colors.white.withValues(alpha: 0.06);
      border = Colors.white.withValues(alpha: 0.35);
    }
    return SizedBox(
      height: 40,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          disabledForegroundColor: fg,
          backgroundColor: bg,
          disabledBackgroundColor: bg,
          iconColor: fg,
          disabledIconColor: fg,
          side: BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
        icon: icon,
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  /// Görünen fotoğrafları sırayla galeriye kaydeder (en çok 100).
  Future<void> _downloadAll(List<MatchMediaModel> list) async {
    final messenger = ScaffoldMessenger.of(context);
    final items = list.take(100).toList();
    setState(() {
      _bulkBusy = true;
      _bulkDone = 0;
    });
    var failed = 0;
    try {
      if (!await Gal.hasAccess(toAlbum: false)) {
        await Gal.requestAccess(toAlbum: false);
      }
      final stamp = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < items.length; i++) {
        if (!mounted) return;
        try {
          final res = await http.get(Uri.parse(items[i].url));
          if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
          await Gal.putImageBytes(res.bodyBytes, name: 'ligmasasi_${stamp}_$i');
        } catch (_) {
          failed++;
        }
        if (mounted) setState(() => _bulkDone = i + 1);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            failed == 0
                ? '${items.length} fotoğraf galeriye kaydedildi.'
                : '${items.length - failed} fotoğraf kaydedildi, '
                      '$failed indirilemedi.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğraflar kaydedilemedi.')),
      );
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  Widget _filterChip(String label, int count, String? teamId) {
    final f = _teamFilter;
    final m = widget.match;
    final cur =
        f == null ||
            f == _kMixedPhotos ||
            f == m.homeTeamId ||
            f == m.awayTeamId
        ? f
        : null;
    final on = cur == teamId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: on,
        onSelected: (_) => setState(() => _teamFilter = teamId),
        label: Text('$label ($count)'),
        labelStyle: TextStyle(
          color: on ? Colors.white : Colors.white70,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
        selectedColor: const Color(0xFFC8102E),
        backgroundColor: AppStyle.c(0xFF1E293B),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  /// Turnuvanın kendi albümü: dokununca Drive / Google Fotoğraflar açılır.
  /// Yönetici uzun basarak kaldırabilir.
  Widget _albumCard(BuildContext context, MatchMediaModel album) {
    final desc = (album.description ?? '').trim();
    final isVideo = album.mediaType == kMediaVideoLink;
    final platform = isVideo ? videoPlatformName(album.url) : null;
    final accent = isVideo ? const Color(0xFFF472B6) : const Color(0xFFFBBF24);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: AppStyle.c(0xFF1E293B),
        borderRadius: AppStyle.r(14),
        child: InkWell(
          borderRadius: AppStyle.r(14),
          onTap: () async {
            // Misafir: fotoğraf albümü kayıt ister (video / röportaj açık).
            if ((!isVideo && await signupGate(context, kind: GateKind.media)) ||
                !context.mounted) {
              return;
            }
            if (isVideo) {
              await openMatchVideo(context, album.url);
              return;
            }
            final uri = Uri.tryParse(album.url.trim());
            if (uri == null) return;
            try {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            } catch (_) {}
          },
          onLongPress: widget.isSuperAdmin
              ? () => _confirmRemoveAlbum(context, album)
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: AppStyle.r(10),
                  ),
                  child: Icon(
                    isVideo
                        ? Icons.smart_display_outlined
                        : Icons.photo_library_outlined,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isVideo
                            ? (platform == null ? 'Video' : '$platform Videosu')
                            : 'Tüm Fotoğraflar',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        desc.isNotEmpty
                            ? desc
                            : isVideo
                            ? 'Maç videosu'
                            : 'Maçın fotoğraf albümü',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  isVideo ? videoWatchLabel(album.url) : 'Albümü Aç',
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Icon(
                  platform == 'YouTube'
                      ? Icons.play_arrow_rounded
                      : Icons.open_in_new_rounded,
                  size: 16,
                  color: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmRemoveAlbum(
    BuildContext context,
    MatchMediaModel album,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AppStyle.c(0xFF1E293B),
        title: Text(
          album.mediaType == kMediaVideoLink
              ? 'Video linki kaldırılsın mı?'
              : 'Albüm linki kaldırılsın mı?',
          style: const TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Asıl içerik silinmez, yalnızca maçtaki bağlantı kalkar.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ServiceLocator.matchService.deleteMatchMedia(album.id);
      widget.onDataChanged();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Kaldırılamadı: $e')));
      }
    }
  }

  /// Takım fotosu seçebilir mi (sunucuda owns_match: admin, kurucu, bölge
  /// sorumlusu).
  bool get _canSetTeamPhoto {
    final session = AppSession.of(context).value;
    final m = widget.match;
    return session.canManageLeague(m.leagueId) ||
        session.regionsInSeason(m.seasonId).isNotEmpty;
  }

  Future<void> _openTeamPhotoPicker({String? teamId}) async {
    final m = widget.match;
    final changed = await showTeamPhotoPicker(
      context,
      matchId: m.id,
      homeTeamId: m.homeTeamId,
      awayTeamId: m.awayTeamId,
      homeName: widget.homeName,
      awayName: widget.awayName,
      initialTeamId: teamId,
      onUpload: () => showMatchMediaAdder(
        context,
        match: m,
        initialType: 'Takım Fotosu',
        onSuccess: widget.onDataChanged,
      ),
    );
    if (changed && mounted) widget.onDataChanged();
  }

  /// Fotoğraf sekmesinin üstünde (yetkili): takım fotosu seçilmemiş takım
  /// varsa kısa yol.
  Widget _teamPhotoBanner(List<String> missing) {
    final m = widget.match;
    final accent = kAdminAccent;
    final names = [
      for (final t in missing)
        shortTeamName(t == m.homeTeamId ? widget.homeName : widget.awayName),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Material(
        color: const Color(0xFF2A1D0B),
        borderRadius: AppStyle.r(12),
        child: InkWell(
          borderRadius: AppStyle.r(12),
          onTap: () => _openTeamPhotoPicker(
            teamId: missing.length == 1 ? missing.first : null,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
            child: Row(
              children: [
                const Icon(
                  Icons.groups_rounded,
                  size: 20,
                  color: Color(0xFFFBBF24),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Takım fotosu seçilmedi: ${names.join(', ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFDE68A),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: AppStyle.r(9),
                  ),
                  child: Text(
                    'Takım Fotosu Seç',
                    style: TextStyle(
                      color: onColorOf(accent),
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Misafir: fotoğraf / röportaj yerine kayıt çağrısı.
  Widget _guestLock(bool photos) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            photos ? Icons.photo_library_outlined : Icons.mic_none_rounded,
            size: 40,
            color: Colors.white38,
          ),
          const SizedBox(height: 12),
          Text(
            photos
                ? 'Maç fotoğraflarını görmek için kayıt olun.'
                : 'Röportajları izlemek için kayıt olun.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kAdminAccent,
              foregroundColor: onColorOf(kAdminAccent),
            ),
            onPressed: () => signupGate(context, kind: GateKind.media),
            child: const Text('Kayıt Ol'),
          ),
        ],
      ),
    ),
  );

  /// Uzun basma (yetkili): takım fotosu yap / kaldır, sil.
  Future<void> _photoMenu(BuildContext context, MatchMediaModel media) async {
    final m = widget.match;
    final isTeam = media.mediaType == 'Takım Fotosu';
    final motm = media.mediaType == 'Maçın Adamı';
    final sides = [
      if (m.homeTeamId.isNotEmpty) (m.homeTeamId, widget.homeName),
      if (m.awayTeamId.isNotEmpty) (m.awayTeamId, widget.awayName),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppStyle.c(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            if (!motm)
              for (final (id, name) in sides)
                if (!(isTeam && media.teamId == id))
                  ListTile(
                    leading: const Icon(
                      Icons.groups_rounded,
                      color: Color(0xFFFBBF24),
                    ),
                    title: Text(
                      '${shortTeamName(name)} Takım Fotosu Yap',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onTap: () => Navigator.pop(ctx, 'team:$id'),
                  ),
            if (isTeam)
              ListTile(
                leading: const Icon(
                  Icons.group_off_rounded,
                  color: Colors.white70,
                ),
                title: const Text(
                  'Takım Fotosundan Çıkar',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, 'clear'),
              ),
            if (widget.isSuperAdmin)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFFCA5A5),
                ),
                title: const Text(
                  'Sil',
                  style: TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    if (action == 'delete') {
      await _confirmDelete(context, media);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (action == 'clear') {
        await clearMatchTeamPhoto(media.id);
        messenger.showSnackBar(
          const SnackBar(content: Text('Takım fotosundan çıkarıldı.')),
        );
      } else {
        final teamId = action.substring('team:'.length);
        await setMatchTeamPhoto(
          matchId: m.id,
          mediaId: media.id,
          teamId: teamId,
        );
        final name = teamId == m.homeTeamId ? widget.homeName : widget.awayName;
        messenger.showSnackBar(
          SnackBar(
            content: Text('${shortTeamName(name)} takım fotosu seçildi.'),
          ),
        );
      }
      if (mounted) widget.onDataChanged();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Kaydedilemedi: $e')));
    }
  }

  static IconData? _badgeIcon(String type) => switch (type) {
    'Maçın Adamı' => Icons.star_rounded,
    'Önemli An' => Icons.bolt_rounded,
    'Takım Fotosu' => Icons.groups_rounded,
    _ => null,
  };

  Widget _tile(BuildContext context, List<MatchMediaModel> list, int i) {
    final media = list[i];
    final badge = _badgeIcon(media.mediaType);
    final selection = widget.selection.value;
    final selected = selection?.contains(media.id) ?? false;
    return GestureDetector(
      onTap: selection != null
          ? () => _toggleSelect(media.id)
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: 'PhotoGalleryScreen'),
                builder: (_) => _PhotoGalleryScreen(
                  photos: list,
                  initialIndex: i,
                  leagueId: widget.match.leagueId,
                  matchId: widget.match.id,
                ),
              ),
            ),
      onLongPress: selection != null
          ? null
          : _canSetTeamPhoto && media.mediaType != 'Maçın Adamı'
          ? () => _photoMenu(context, media)
          : widget.isSuperAdmin
          ? () => _confirmDelete(context, media)
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: AppStyle.c(0xFF1E293B),
            child: WebSafeImage(
              url: media.url,
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              fallbackIconSize: 22,
            ),
          ),
          if (badge != null)
            Positioned(
              left: 5,
              top: 5,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: Icon(badge, size: 13, color: const Color(0xFFFBBF24)),
              ),
            ),
          if (selection != null) ...[
            if (selected)
              ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? const Color(0xFFDC2626)
                      : Colors.black.withValues(alpha: 0.35),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: selected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: Colors.white,
                      )
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    MatchMediaModel media,
  ) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Fotoğrafı Sil',
      message: 'Bu fotoğraf kalıcı olarak silinecek. Emin misiniz?',
    );

    if (ok == true) {
      await ServiceLocator.matchService.deleteMatchMedia(media.id);

      if (context.mounted) {
        widget.onDataChanged();
      }
    }
  }
}

/// Tam ekran galeri: sağa-sola kaydırma, yakınlaştırma, "3 / 24" sayacı ve
/// varsa açıklama.
class _PhotoGalleryScreen extends StatefulWidget {
  const _PhotoGalleryScreen({
    required this.photos,
    required this.initialIndex,
    required this.leagueId,
    required this.matchId,
  });

  final List<MatchMediaModel> photos;
  final int initialIndex;
  final String leagueId;
  final String matchId;

  @override
  State<_PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<_PhotoGalleryScreen> {
  bool _downloading = false;

  /// Fotoğrafı telefonun galerisine kaydeder (web'de indirir); tarayıcı
  /// açılmaz.
  Future<void> _download(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _downloading = true);
    try {
      await savePhotoToGallery(url, messenger);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  /// Not 26: Drive'dan gelen fotoğrafın orijinali (yüksek çözünürlük).
  /// İşlev dosyayı bağlantıyla indirilebilir yapar; indirme Google'dan.
  Future<void> _downloadOriginal(MatchMediaModel photo) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _downloading = true);
    try {
      final r = await Supabase.instance.client.functions.invoke(
        'drive-original',
        body: {'media_id': photo.id},
      );
      final url = r.data is Map ? (r.data as Map)['url']?.toString() : null;
      if (url == null || url.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Orijinal fotoğraf bulunamadı.')),
        );
        return;
      }
      if (kIsWeb) {
        // Tarayıcıda Drive indirmesi yeni sekmede (CORS).
        await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
      } else {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Yüksek çözünürlüklü fotoğraf indiriliyor…'),
          ),
        );
        await savePhotoToGallery(url, messenger);
      }
    } on FunctionException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e.status == 410
                ? 'Orijinal fotoğraf Drive\'dan kaldırılmış.'
                : 'Orijinal indirilemedi.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Orijinal indirilemedi.')),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  late final PageController _page = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  /// "Bu benim": giriş yapmış futbolcunun yıldızladığı fotoğraflar (sezon
  /// afişinde seçilebilir). Yeni özellik: ayar kapalıyken yalnız admin.
  final _starred = <String>{};
  String? _me;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStars());
  }

  Future<void> _loadStars() async {
    if (!mounted) return;
    final s = AppSession.of(context).value;
    final me = (s.playerId ?? '').trim();
    if (me.isEmpty || !playerPosterAllowed(s)) {
      return;
    }
    setState(() => _me = me);
    try {
      final rows = await Supabase.instance.client
          .from('player_photo_stars')
          .select('media_id')
          .eq('player_id', me)
          .inFilter('media_id', [for (final p in widget.photos) p.id]);
      if (!mounted) return;
      setState(() {
        _starred.addAll([for (final r in rows) r['media_id'].toString()]);
      });
    } catch (_) {}
  }

  Future<void> _toggleStar(String mediaId) async {
    final me = _me;
    if (me == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final on = !_starred.contains(mediaId);
    setState(() => on ? _starred.add(mediaId) : _starred.remove(mediaId));
    try {
      final t = Supabase.instance.client.from('player_photo_stars');
      if (on) {
        await t.insert({'player_id': me, 'media_id': mediaId});
      } else {
        await t.delete().eq('player_id', me).eq('media_id', mediaId);
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            on
                ? 'Fotoğrafların arasına eklendi; sezon afişinde seçebilirsin.'
                : 'Fotoğraflarından çıkarıldı.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => on ? _starred.remove(mediaId) : _starred.add(mediaId));
      messenger.showSnackBar(
        const SnackBar(content: Text('Kaydedilemedi, tekrar dene.')),
      );
    }
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.photos[_index];
    final caption = [
      if (current.mediaType != 'Diğer') mediaTypeLabel(current.mediaType),
      if ((current.description ?? '').isNotEmpty) current.description!,
    ].join(' · ');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          '${_index + 1} / ${widget.photos.length}',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        actions: [
          if (_me != null)
            IconButton(
              tooltip: _starred.contains(current.id)
                  ? 'Bu ben değilim'
                  : 'Bu benim',
              icon: Icon(
                _starred.contains(current.id)
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: _starred.contains(current.id)
                    ? const Color(0xFFFACC15)
                    : Colors.white,
              ),
              onPressed: () => _toggleStar(current.id),
            ),
          if (current.driveFileId != null)
            IconButton(
              tooltip: 'Orijinali İndir (yüksek çözünürlük)',
              icon: const Icon(Icons.hd_rounded),
              onPressed: _downloading ? null : () => _downloadOriginal(current),
            ),
          IconButton(
            tooltip: 'İndir',
            icon: _downloading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded),
            onPressed: _downloading ? null : () => _download(current.url),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _page,
              itemCount: widget.photos.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => InteractiveViewer(
                maxScale: 4,
                child: Center(
                  child: WebSafeImage(
                    url: widget.photos[i].url,
                    width: double.infinity,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Center(
                      child: Text(
                        caption,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                // Fotoğrafçı kredisi: ızgarada değil, yalnız büyük görünümde.
                MediaCreditChip(
                  leagueId: widget.leagueId,
                  kind: MediaCreditKind.photo,
                  matchId: widget.matchId,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Maçın yayın linkini izler ve [onAvailable] ile bildirir (Canlı Yayın
/// düğmesi ona göre görünür, yayın popup'ta açılır). Yer kaplamaz.
class _LiveStreamPanel extends StatefulWidget {
  final String matchId;
  final void Function(String? url, String? title) onAvailable;
  const _LiveStreamPanel({
    super.key,
    required this.matchId,
    required this.onAvailable,
  });

  @override
  State<_LiveStreamPanel> createState() => _LiveStreamPanelState();
}

class _LiveStreamPanelState extends State<_LiveStreamPanel> {
  late final Stream<List<MatchMediaModel>> _mediaStream = ServiceLocator
      .matchService
      .watchMatchMedia(widget.matchId);
  String? _reported = '';

  void _report(String? url, String? title) {
    if (_reported == url) return;
    _reported = url;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onAvailable(url, title);
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<MatchMediaModel>>(
      stream: _mediaStream,
      builder: (context, snap) {
        final stream = (snap.data ?? const <MatchMediaModel>[])
            .where(
              (m) =>
                  m.mediaType == 'Maç Yayın Linki' && m.url.trim().isNotEmpty,
            )
            .firstOrNull;
        if (snap.hasData) {
          final desc = (stream?.description ?? '').trim();
          _report(stream?.url.trim(), desc.isEmpty ? null : desc);
        }
        return const SizedBox.shrink();
      },
    );
  }
}

/// Skor tabelasının üstünde yayın butonu: maç başlamadan "Canlı Yayın",
/// maç oynanırken yanıp sönen kırmızı noktalı "CANLI İZLE".
class _LiveWatchButton extends StatefulWidget {
  const _LiveWatchButton({required this.live, required this.onTap});

  final bool live;
  final VoidCallback onTap;

  @override
  State<_LiveWatchButton> createState() => _LiveWatchButtonState();
}

class _LiveWatchButtonState extends State<_LiveWatchButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.live) _blink.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _LiveWatchButton old) {
    super.didUpdateWidget(old);
    if (widget.live && !_blink.isAnimating) {
      _blink.repeat(reverse: true);
    } else if (!widget.live && _blink.isAnimating) {
      _blink.stop();
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    final color = live ? const Color(0xFFEF4444) : Colors.white;
    return Material(
      color: color.withValues(alpha: live ? 0.18 : 0.10),
      shape: StadiumBorder(
        side: BorderSide(color: color.withValues(alpha: live ? 0.7 : 0.35)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (live)
                FadeTransition(
                  opacity: Tween(begin: 1.0, end: 0.25).animate(_blink),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                )
              else
                const Icon(
                  Icons.live_tv_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              const SizedBox(width: 6),
              Text(
                live ? 'CANLI İZLE' : 'Canlı Yayın',
                style: TextStyle(
                  color: live ? const Color(0xFFFECACA) : Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5,
                  letterSpacing: live ? 0.6 : 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LineupTab extends StatefulWidget {
  final MatchModel match;

  /// Admin, turnuva sahibi ve maç gözlemcisi: esame her zaman açık.
  final bool isSuperAdmin;
  final String homeName;
  final String awayName;

  const _LineupTab({
    required this.match,
    required this.isSuperAdmin,
    required this.homeName,
    required this.awayName,
    this.lineupOnTop = false,
    this.homeColor,
    this.awayColor,
    this.canEditHome = false,
    this.canEditAway = false,
    this.canShareHome = false,
    this.canShareAway = false,
    this.canAddEvents = false,
    this.showLiveSubs = false,
    this.onLockedEdit,
    this.homeLogo = '',
    this.awayLogo = '',
    this.onPhase,
    this.onOpenRoster,
  });

  /// Tam ekranda maç akışı düğmesi (İY / 2. yarı / maç sonu).
  final Future<void> Function(BuildContext context, String action)? onPhase;

  /// Tam ekrandaki "Esame Gir": Kadro sekmesine geçer.
  final VoidCallback? onOpenRoster;

  /// Logolu takım seçici (Kadro içi dizilişle birlikte).
  final String homeLogo;
  final String awayLogo;

  /// Diziliş listenin üstünde: VS'de tam saha, takımda yarım saha (ilk 11
  /// girilmemişse saha yok). Kapalıyken diziliş ayrı sekmede.
  final bool lineupOnTop;
  final Color? homeColor;
  final Color? awayColor;
  final bool canEditHome;
  final bool canEditAway;
  final bool canShareHome;
  final bool canShareAway;

  /// Canlı maçta yöneten yetkili: sahadaki oyuncuya dokununca olay seçilir.
  final bool canAddEvents;

  /// Canlı maçta admin / kurucu / takım sorumlusu: dizilişte giren oyuncu.
  final bool showLiveSubs;

  /// Canlı maçta yetkili ama yönetim başkasında: sahaya dokunma / Tam ekran
  /// "Maçı X yönetiyor, devralmak ister misiniz?" sorar.
  final VoidCallback? onLockedEdit;

  @override
  State<_LineupTab> createState() => _LineupTabState();
}

/// Kadrolar sekmesindeki esame giriş bilgisi.
class _RosterInfoNote extends StatelessWidget {
  const _RosterInfoNote({required this.hours});

  /// Turnuvanın esame açılış süresi (leagues.roster_open_hours).
  final int hours;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.10),
        borderRadius: AppStyle.r(12),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: Color(0xFFF59E0B),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hours == 0
                  ? 'Takım sorumluları, kendi takımlarının esamesini maç '
                        'saatinde kendi takım sekmelerinde sağ alttaki menüden "Esame Girişi" ile girebilir. '
                        'Bu saatten önce menüde açılış saati görünür.'
                  : 'Takım sorumluları, kendi takımlarının esamesini maç '
                        'saatinden $hours saat önce kendi takım sekmelerinde sağ '
                        'alttaki menüden "Esame Girişi" ile girebilir. Bu '
                        'saatten önce menüde açılış saati görünür.',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Takım sorumlusu esameyi yalnız maç başlamadan girer (ertelenen maç da
/// başlamamış sayılır); admin ve turnuva/bölge sorumlusu için sınır yok.
bool _beforeKickoff(MatchModel m) =>
    m.status == MatchStatus.notStarted || m.status == MatchStatus.postponed;

int _jerseyValue(String? n) => int.tryParse((n ?? '').trim()) ?? 999;

/// Takım sorumlusunun esameyi girebileceği an: maç saatinden [hours] saat
/// önce. Maç tarih/saati Türkiye saatidir (UTC+3). Tarih/saat yoksa null.
DateTime? _rosterOpenAt(MatchModel m, int hours) {
  final d = DateTime.tryParse((m.matchDate ?? '').trim());
  final t = RegExp(
    r'^(\d{1,2}):(\d{2})',
  ).firstMatch((m.matchTime ?? '').trim());
  if (d == null || t == null) return null;
  final kickoff = DateTime.utc(
    d.year,
    d.month,
    d.day,
    int.parse(t.group(1)!),
    int.parse(t.group(2)!),
  ).subtract(const Duration(hours: 3));
  // Maç günü 00:00'dan açık; turnuva süresi daha erkense o (sunucu
  // match_roster_open_at ile aynı).
  final byHours = kickoff.subtract(Duration(hours: hours));
  final dayStart = DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).subtract(const Duration(hours: 3));
  return byHours.isBefore(dayStart) ? byHours : dayStart;
}

class _LineupTabState extends State<_LineupTab>
    with AutomaticKeepAliveClientMixin {
  static const _green = Color(0xFF10B981);
  static const _blue = Color(0xFF3B82F6);

  // Sekmeler arası geçişte kadro yeniden yüklenmesin.
  @override
  bool get wantKeepAlive => true;

  /// Kadro üstündeki diziliş: ekran açılışında hep açık.
  bool _pitchOpen = true;
  void _togglePitch() => setState(() => _pitchOpen = !_pitchOpen);

  /// Esame açılış anında ekranı yeniler (sayfa açıkken süre dolarsa).
  Timer? _openTimer;
  DateTime? _openTimerAt;

  /// Turnuvanın esame açılış süresi (saat); yüklenene kadar varsayılan 1.
  int _openHours = 1;

  /// Sezonun ilk oyuncu sayısı (11, halı sahada 7-8); paylaşım için gerekli.
  int _startingCount = 11;

  /// Maçın bölgesinin sorumlusu mu (bölge sorumlusu esameyi maç başladıktan
  /// sonra da düzenler; admin, kurucu başkan ve gözlemci gibi).
  bool _regionOwner = false;
  bool _regionChecked = false;

  bool get _isStaff => widget.isSuperAdmin || _regionOwner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_regionChecked) return;
    _regionChecked = true;
    // Takım sorumlusu kadro sekmesini kendi takımında açar.
    final m0 = widget.match;
    if (!widget.isSuperAdmin) {
      if (_managesTeam(m0.homeTeamId)) {
        _view = m0.homeTeamId;
      } else if (_managesTeam(m0.awayTeamId)) {
        _view = m0.awayTeamId;
      }
    }
    final session = AppSession.of(context).value;
    final m = widget.match;
    final groupId = (m.groupId ?? '').trim();
    if (widget.isSuperAdmin ||
        groupId.isEmpty ||
        session.regionsInSeason(m.seasonId).isEmpty) {
      return;
    }
    Supabase.instance.client
        .from('groups')
        .select('region_id')
        .eq('id', groupId)
        .maybeSingle()
        .then((row) {
          final regionId = row?['region_id']?.toString();
          if (mounted && session.canManageRegion(m.leagueId, regionId)) {
            setState(() => _regionOwner = true);
          }
        })
        .catchError((_) {});
  }

  /// Takım başına esame akışı (aynı maç akışından süzülür).
  final Map<String, Stream<List<MatchRosterModel>>> _rosterStreams = {};

  @override
  void initState() {
    super.initState();
    _loadOpenHours();
  }

  Future<void> _loadOpenHours() async {
    Supabase.instance.client
        .from('seasons')
        .select('starting_player_count')
        .eq('id', widget.match.seasonId)
        .maybeSingle()
        .then((row) {
          final n = (row?['starting_player_count'] as num?)?.toInt();
          if (n != null && n > 0 && n != _startingCount && mounted) {
            setState(() => _startingCount = n);
          }
        })
        .catchError((_) {});
    try {
      final row = await Supabase.instance.client
          .from('leagues')
          .select('roster_open_hours')
          .eq('id', widget.match.leagueId)
          .maybeSingle();
      final h = (row?['roster_open_hours'] as num?)?.toInt();
      if (h != null && h != _openHours && mounted) {
        setState(() => _openHours = h);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _openTimer?.cancel();
    super.dispose();
  }

  void _scheduleOpen(DateTime? openAt) {
    if (openAt == _openTimerAt) return;
    _openTimer?.cancel();
    _openTimerAt = openAt;
    if (openAt == null) return;
    final wait = openAt.difference(DateTime.now().toUtc());
    if (wait.isNegative) return;
    _openTimer = Timer(wait + const Duration(seconds: 1), () {
      if (mounted) setState(() {});
    });
  }

  /// Takım sorumlusu bu takımın sorumlusu mu (yetkili rolleri hariç).
  bool _managesTeam(String teamId) {
    final session = AppSession.of(context).value;
    return session.managesTeam(widget.match.seasonId, teamId) ||
        (session.teamId != null && session.teamId == teamId);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final m = widget.match;
    return MatchInsightsBuilder(
      match: m,
      builder: (context, insights) {
        _insights = insights;
        return _body(context, m);
      },
    );
  }

  /// Olay ikonları ve futbolcu puanı (yeni özellik; kapalıysa null).
  MatchInsights? _insights;

  Future<void> _openMoments(MatchModel m, MatchInsights insights) =>
      openMatchMoments(
        context,
        match: m,
        insights: insights,
        homeName: widget.homeName,
        awayName: widget.awayName,
      );

  Widget _body(BuildContext context, MatchModel m) {
    final insights = _insights;
    final top = widget.lineupOnTop;
    final list = ListView(
      padding: EdgeInsets.fromLTRB(12, top ? 8 : 12, 12, 90),
      children: [
        // Esame bilgisi: düzenleme yetkisi olanlara (yetkililer ve maçın
        // takım sorumluları) gösterilir.
        // Maç başladıktan sonra esame girilmediği için uyarı da çıkmaz;
        // esame açıldıktan sonra da gösterilmez.
        if (_beforeKickoff(m) &&
            (_rosterOpenAt(m, _openHours)?.isAfter(DateTime.now().toUtc()) ??
                false) &&
            (widget.isSuperAdmin ||
                _managesTeam(m.homeTeamId) ||
                _managesTeam(m.awayTeamId))) ...[
          _RosterInfoNote(hours: _openHours),
          const SizedBox(height: 10),
        ],
        // Katılım anketi maç detayında görünmez: takım sorumlusu ana
        // sayfadan yönetir, oyuncu (bildirimden ya da WhatsApp
        // bağlantısından gelse de) ana sayfadaki bilet kartından yanıtlar.
        if (!top) ...[_viewSwitch(m), const SizedBox(height: 10)],
        // Diziliş listenin üstünde (ilk 11 yoksa çizilmez).
        if (widget.lineupOnTop) ...[
          if (_view == null)
            VsFormationPitch(
              match: m,
              homeColor: widget.homeColor,
              awayColor: widget.awayColor,
              onPlayerTap: _pitchTap(m, editing: false),
              collapsed: !_pitchOpen,
              onToggleCollapsed: _togglePitch,
              onFullscreen: _fullscreen(m),
              showSubs: widget.showLiveSubs,
            )
          else
            FormationTab(
              key: ValueKey('formation_$_view'),
              match: m,
              homeName: widget.homeName,
              awayName: widget.awayName,
              homeColor: widget.homeColor,
              awayColor: widget.awayColor,
              canEditHome: widget.canEditHome,
              canEditAway: widget.canEditAway,
              canShareHome: widget.canShareHome,
              canShareAway: widget.canShareAway,
              onShare: (teamId) => shareLineupPoster(
                context,
                match: m,
                homeName: widget.homeName,
                awayName: widget.awayName,
                teamId: teamId,
                singleTeam: true,
              ),
              embedded: true,
              collapsed: !_pitchOpen,
              onToggleCollapsed: _togglePitch,
              onFullscreen: _fullscreen(m),
              showSubs: widget.showLiveSubs,
              singleTeam: true,
              initialTeam: _view == m.homeTeamId ? 0 : 1,
              onPlayerTap: _pitchTap(
                m,
                editing: _view == m.homeTeamId
                    ? widget.canEditHome
                    : widget.canEditAway,
              ),
            ),
          const SizedBox(height: 8),
        ],
        if (_view == null) ...[
          // VS: iki ilk 11 yan yana, altında iki takımın yedekleri yan yana;
          // takım adına dokununca o takım açılır.
          if (top) ...[
            const SizedBox(height: 10),
            _rosterBand(title: 'KADROLAR'),
            const SizedBox(height: 2),
          ],
          _vsRow(m, head: false, only: 'xi'),
          // İki takımın da kadrosu yoksa yalnız "Kadro girilmemiş." kalır;
          // YEDEKLER bandı ve yedek satırı çizilmez.
          StreamBuilder<List<MatchRosterModel>>(
            stream: _rosterStream(m.homeTeamId),
            initialData: _rosterLast[m.homeTeamId],
            builder: (context, home) => StreamBuilder<List<MatchRosterModel>>(
              stream: _rosterStream(m.awayTeamId),
              initialData: _rosterLast[m.awayTeamId],
              builder: (context, away) {
                final none =
                    (home.data?.isEmpty ?? false) &&
                    (away.data?.isEmpty ?? false);
                if (none) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (top) ...[
                      const SizedBox(height: 10),
                      _rosterBand(title: 'YEDEKLER'),
                      const SizedBox(height: 2),
                    ] else
                      const SizedBox(height: 12),
                    _vsRow(m, head: false, only: 'bench', benchHeader: !top),
                  ],
                );
              },
            ),
          ),
        ] else
          // Tek takım: kadro ve yedekler yan yana.
          _TeamLineupColumn(
            key: ValueKey(_view),
            match: m,
            teamId: _view!,
            color: _view == m.homeTeamId ? _green : _blue,
            // Olay ikonlarıyla tek takım tam genişlik liste.
            sideBySide: insights == null,
            insights: insights,
          ),
      ],
    );
    return Stack(
      children: [
        if (top)
          // Logolu seçici sekmelerin hemen altında sabit; liste altında kayar.
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: _logoSwitch(m),
              ),
              Expanded(child: list),
            ],
          )
        else
          list,
        Positioned(right: 16, bottom: 16, child: _lineupFab(m)),
      ],
    );
  }

  /// Tam ekran yatay saha (hızlı olay girişi): olay girebilen yetkiliye;
  /// yeni özellik, admin dışında ayar açıksa.
  VoidCallback? _fullscreen(MatchModel m) {
    if (!widget.canAddEvents && widget.onLockedEdit == null) return null;
    if (!AppSession.of(context).value.isAdmin &&
        !AppSettings.livePitchEnabled.value) {
      return null;
    }
    if (!widget.canAddEvents) return widget.onLockedEdit;
    return () => openLivePitch(
      context,
      match: m,
      homeName: widget.homeName,
      awayName: widget.awayName,
      homeColor: widget.homeColor,
      awayColor: widget.awayColor,
      onSummary: (ctx) => showMatchDetailPopup(ctx, m),
      onPhase: widget.onPhase,
      onOpenRoster: widget.onOpenRoster,
      homeLogo: widget.homeLogo,
      awayLogo: widget.awayLogo,
      controlled:
          m.status == MatchStatus.live || m.status == MatchStatus.halftime,
      onMoments: _momentsAction(m) == null
          ? null
          : (ctx, teamId, playerId) async {
              final ins = _insights;
              if (ins == null) return;
              await openMatchMoments(
                ctx,
                match: m,
                insights: ins,
                homeName: widget.homeName,
                awayName: widget.awayName,
                teamId: teamId,
                playerId: playerId,
              );
            },
    );
  }

  /// Sahadaki oyuncuya dokunma: canlı maçta yöneten yetkiliye olay seçimi
  /// (iki dokunuş); maç başlamadan düzenleyen dokunarak yer değiştirir
  /// (null); diğer durumlarda oyuncu kartı.
  void Function(String, String, String, String)? _pitchTap(
    MatchModel m, {
    required bool editing,
  }) {
    if (widget.canAddEvents) {
      return (teamId, playerId, name, number) => showPlayerQuickEvent(
        context,
        match: m,
        teamId: teamId,
        playerId: playerId,
        playerName: name,
        number: number,
        homeName: widget.homeName,
        awayName: widget.awayName,
        teamColor: teamId == m.homeTeamId ? widget.homeColor : widget.awayColor,
      );
    }
    final locked = widget.onLockedEdit;
    if (locked != null) return (_, _, _, _) => locked();
    if (editing && _beforeKickoff(m)) return null;
    return (teamId, playerId, name, number) =>
        showPlayerCard(context, playerKey: playerId, number: number);
  }

  /// VS'de ilk 11 ile yedekler arasında tam genişlik bant: ortada
  /// YEDEKLER, iki yanda takım renginde çizgi.
  Widget _rosterBand({required String title}) {
    Widget line(Color c) => Expanded(
      child: Container(
        height: 3,
        decoration: BoxDecoration(color: c, borderRadius: AppStyle.r(3)),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0B1220),
        borderRadius: AppStyle.r(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          line(widget.homeColor ?? _green),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              title,
              style: TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
            ),
          ),
          line(widget.awayColor ?? _blue),
        ],
      ),
    );
  }

  Widget _vsRow(
    MatchModel m, {
    required bool head,
    required String only,
    bool benchHeader = true,
  }) {
    Widget col(String name, Color color, String teamId) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (head) _columnHead(name, color, teamId),
          _TeamLineupColumn(
            match: m,
            teamId: teamId,
            color: color,
            only: only,
            insights: _insights,
            benchHeader: benchHeader,
          ),
        ],
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          col(widget.homeName, _green, m.homeTeamId),
          Container(
            width: 1,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: Colors.white.withValues(alpha: 0.08),
          ),
          col(widget.awayName, _blue, m.awayTeamId),
        ],
      ),
    );
  }

  /// Sağ alt köşe. Takım sekmesinde menü: esame girişi/düzenleme ve kadro
  /// afişi. VS'de yetkililere (admin, kurucu başkan, bölge sorumlusu) iki
  /// takımın esamesi ve paylaş menüsü; diğerlerine yalnız paylaş (iki
  /// takımın da ilk oyuncuları tamamsa).
  Widget _lineupFab(MatchModel m) {
    final session = AppSession.of(context).value;
    final view = _view;
    if (view == null && (session.canManageLeague(m.leagueId) || _regionOwner)) {
      return _vsStaffFab(m);
    }
    if (view == null) {
      final canShare =
          session.canManageLeague(m.leagueId) ||
          _managesTeam(m.homeTeamId) ||
          _managesTeam(m.awayTeamId);
      if (!canShare) return const SizedBox.shrink();
      return StreamBuilder<List<MatchRosterModel>>(
        stream: _rosterStream(m.homeTeamId),
        builder: (context, home) => StreamBuilder<List<MatchRosterModel>>(
          stream: _rosterStream(m.awayTeamId),
          builder: (context, away) {
            int xi(AsyncSnapshot<List<MatchRosterModel>> s) =>
                (s.data ?? const []).where((r) => r.isStarting).length;
            if (xi(home) < _startingCount || xi(away) < _startingCount) {
              return const SizedBox.shrink();
            }
            return FloatingActionButton(
              heroTag: 'vs_share_${m.id}',
              backgroundColor: kAdminAccent,
              foregroundColor: const Color(0xFF04130D),
              tooltip: 'Kadro afişini paylaş',
              onPressed: _shareFromVs,
              child: const Icon(Icons.ios_share_rounded),
            );
          },
        ),
      );
    }

    // Esame: maç başlamadan eskisi gibi (yetkililer her zaman, takım
    // sorumlusu açılış saatinden itibaren); başladıktan sonra yalnız admin
    // ve kurucu başkan.
    final managesThis = !_isStaff && _managesTeam(view);
    // Ertelenip yeni tarihi girilmemiş maçta esame açılmaz.
    final openAt = m.awaitingNewDate ? null : _rosterOpenAt(m, _openHours);
    if (managesThis) _scheduleOpen(openAt);
    final started = !_beforeKickoff(m);
    final managerOpen =
        managesThis &&
        !started &&
        openAt != null &&
        !DateTime.now().toUtc().isBefore(openAt);
    final locked = managesThis && !started && !managerOpen;
    final canEsame = started
        ? session.canManageLeague(m.leagueId)
        : (_isStaff || managerOpen);
    final canShare = session.canManageLeague(m.leagueId) || _managesTeam(view);
    final actions = <_SpeedDialAction>[
      ?_momentsAction(m),
      if (canEsame)
        _SpeedDialAction(
          label: started ? 'Esameyi Düzenle' : 'Esame Girişi',
          icon: Icons.edit_note_rounded,
          onTap: () => _showRosterEditSheet(context, view),
        )
      else if (locked)
        _SpeedDialAction(
          label: openAt == null
              ? 'Esame kapalı'
              : "Esame ${DateFormat('HH:mm').format(openAt.add(const Duration(hours: 3)))}'de açılır",
          icon: Icons.lock_clock_rounded,
          onTap: () {},
        ),
    ];
    if (!canShare) {
      if (actions.isEmpty) return const SizedBox.shrink();
      return _SpeedDialFab(key: ValueKey('lineup_fab_$view'), actions: actions);
    }
    // Afiş yalnız ilk 11 tamamlanınca (VS görünümüyle aynı kural).
    return StreamBuilder<List<MatchRosterModel>>(
      stream: _rosterStream(view),
      initialData: _rosterLast[view],
      builder: (context, snap) {
        final xi = (snap.data ?? const []).where((r) => r.isStarting).length;
        final all = [
          ...actions,
          if (xi >= _startingCount)
            _SpeedDialAction(
              label: 'Kadro Afişini Paylaş',
              icon: Icons.ios_share_rounded,
              onTap: () => _shareLineup(view, singleTeam: true),
            ),
        ];
        if (all.isEmpty) return const SizedBox.shrink();
        return _SpeedDialFab(key: ValueKey('lineup_fab_$view'), actions: all);
      },
    );
  }

  /// Olay ekle (puana etki eden anlar): yetkiliye, maç bittikten sonra.
  /// Canlı maçta alttaki takım butonlarında (OLAY).
  _SpeedDialAction? _momentsAction(MatchModel m) {
    final insights = _insights;
    // Admin, kurucu başkan ve bölge sorumlusu (kayıt: can_manage_match).
    final s = AppSession.of(context).value;
    final staff = s.isAdmin || s.canManageLeague(m.leagueId) || s.isRegionOwner;
    // Maç sırasında da (puanlar anlık değişir) ve bittikten sonra.
    final playing =
        m.status == MatchStatus.live ||
        m.status == MatchStatus.halftime ||
        m.status == MatchStatus.finished;
    // Sezonda futbolcu puanı kapalıysa olay girişi yok.
    if (insights == null || !insights.rules.enabled || !staff || !playing) {
      return null;
    }
    return _SpeedDialAction(
      label: insights.moments.isEmpty
          ? 'Olay ekle'
          : 'Olay ekle (${insights.moments.length})',
      icon: Icons.add_circle_outline_rounded,
      onTap: () => _openMoments(m, insights),
    );
  }

  /// VS'de yetkililerin menüsü: takımlar esameyi giremediyse iki takımın
  /// esamesi buradan girilir (maç başladıktan sonra yalnız admin ve kurucu
  /// başkan, takım sekmesindeki kuralla aynı).
  Widget _vsStaffFab(MatchModel m) {
    final session = AppSession.of(context).value;
    final started = !_beforeKickoff(m);
    final canEsame = started ? session.canManageLeague(m.leagueId) : true;
    return StreamBuilder<List<MatchRosterModel>>(
      stream: _rosterStream(m.homeTeamId),
      builder: (context, home) => StreamBuilder<List<MatchRosterModel>>(
        stream: _rosterStream(m.awayTeamId),
        builder: (context, away) {
          int xi(AsyncSnapshot<List<MatchRosterModel>> s) =>
              (s.data ?? const []).where((r) => r.isStarting).length;
          bool has(AsyncSnapshot<List<MatchRosterModel>> s) =>
              (s.data ?? const []).isNotEmpty;
          String label(String name, bool exists) =>
              '${shortTeamName(name)} · ${exists ? 'Esameyi Düzenle' : 'Esame Girişi'}';
          final actions = <_SpeedDialAction>[
            ?_momentsAction(m),
            if (canEsame) ...[
              _SpeedDialAction(
                label: label(widget.homeName, has(home)),
                icon: Icons.edit_note_rounded,
                onTap: () => _showRosterEditSheet(context, m.homeTeamId),
              ),
              _SpeedDialAction(
                label: label(widget.awayName, has(away)),
                icon: Icons.edit_note_rounded,
                onTap: () => _showRosterEditSheet(context, m.awayTeamId),
              ),
            ],
            if (xi(home) >= _startingCount && xi(away) >= _startingCount)
              _SpeedDialAction(
                label: 'Kadro Afişini Paylaş',
                icon: Icons.ios_share_rounded,
                onTap: _shareFromVs,
              ),
          ];
          if (actions.isEmpty) return const SizedBox.shrink();
          return _SpeedDialFab(
            key: ValueKey('lineup_fab_vs_${m.id}'),
            actions: actions,
          );
        },
      ),
    );
  }

  Stream<List<MatchRosterModel>> _rosterStream(String teamId) =>
      _rosterStreams.putIfAbsent(
        teamId,
        () => ServiceLocator.matchService
            .watchMatchRosters(widget.match.id, teamId)
            .map((v) => _rosterLast[teamId] = v)
            .asBroadcastStream(),
      );

  /// Akışların son değeri: sonradan dinleyen (ör. YEDEKLER bandı) beklemesin.
  final _rosterLast = <String, List<MatchRosterModel>>{};

  /// VS'den paylaşım: iki takımın kadro afişleri (Kadro, Diziliş ve
  /// turnuva tasarımı).
  Future<void> _shareFromVs() => shareLineupPoster(
    context,
    match: widget.match,
    homeName: widget.homeName,
    awayName: widget.awayName,
    teamId: widget.match.homeTeamId,
    bothTeams: true,
  );

  /// Seçili görünüm: null iki takım yan yana (VS), değilse o takımın id'si.
  String? _view;

  /// Üstte Ev sahibi · VS · Deplasman sekmeleri (Diziliş'teki gibi).
  Widget _viewSwitch(MatchModel m) {
    Widget tab(String? id, Widget child, Color color) {
      final on = _view == id;
      return InkWell(
        borderRadius: AppStyle.r(10),
        onTap: () => setState(() => _view = id),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: on ? AppStyle.c(0xFF1E293B) : Colors.transparent,
            borderRadius: AppStyle.r(10),
            border: on ? Border.all(color: color, width: 1.5) : null,
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              color: on ? Colors.white : Colors.white60,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
            child: child,
          ),
        ),
      );
    }

    Widget team(String name, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            shortTeamName(name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0F172A),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: tab(m.homeTeamId, team(widget.homeName, _green), _green),
          ),
          const SizedBox(width: 4),
          SizedBox(
            width: 56,
            child: tab(
              null,
              const Text('VS', style: TextStyle(letterSpacing: 0.5)),
              Colors.white54,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: tab(m.awayTeamId, team(widget.awayName, _blue), _blue),
          ),
        ],
      ),
    );
  }

  /// İnce logolu seçici: Ev · Ev VS Dep · Dep. Seçili parça takım rengiyle
  /// dolar (VS'de iki rengin geçişi).
  Widget _logoSwitch(MatchModel m) {
    final hc = widget.homeColor ?? _green;
    final ac = widget.awayColor ?? _blue;
    Widget logo(String url) => WebSafeImage(
      url: url,
      width: 22,
      height: 22,
      fit: BoxFit.contain,
      fallbackIconSize: 14,
    );
    Widget seg(String? id, int flex, Widget child, Decoration on) {
      final sel = _view == id;
      return Expanded(
        flex: flex,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _view = id),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 32,
            alignment: Alignment.center,
            decoration: sel ? on : const BoxDecoration(),
            child: Opacity(opacity: sel ? 1 : 0.7, child: child),
          ),
        ),
      );
    }

    final r = AppStyle.r(9);
    final light =
        _view == null &&
        (hc.computeLuminance() + ac.computeLuminance()) / 2 > 0.55;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0B1220),
        borderRadius: AppStyle.r(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          seg(
            m.homeTeamId,
            2,
            logo(widget.homeLogo),
            BoxDecoration(color: hc, borderRadius: r),
          ),
          const SizedBox(width: 4),
          seg(
            null,
            3,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                logo(widget.homeLogo),
                const SizedBox(width: 6),
                Text(
                  'VS',
                  style: TextStyle(
                    color: light ? AppStyle.c(0xFF0F172A) : Colors.white,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 6),
                logo(widget.awayLogo),
              ],
            ),
            BoxDecoration(
              gradient: LinearGradient(colors: [hc, ac]),
              borderRadius: r,
            ),
          ),
          const SizedBox(width: 4),
          seg(
            m.awayTeamId,
            2,
            logo(widget.awayLogo),
            BoxDecoration(color: ac, borderRadius: r),
          ),
        ],
      ),
    );
  }

  /// VS görünümünde sütun başlığı: takım adı; dokununca o takım açılır.
  Widget _columnHead(String name, Color color, String teamId) {
    return InkWell(
      borderRadius: AppStyle.r(8),
      onTap: () => setState(() => _view = teamId),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: AppStyle.r(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                shortTeamName(name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }

  Future<void> _shareLineup(String teamId, {bool singleTeam = false}) =>
      shareLineupPoster(
        context,
        match: widget.match,
        homeName: widget.homeName,
        awayName: widget.awayName,
        teamId: teamId,
        singleTeam: singleTeam,
      );

  Future<void> _showRosterEditSheet(BuildContext context, String teamId) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EsameEditScreen(
          match: widget.match,
          teamId: teamId,
          teamName: teamId == widget.match.homeTeamId
              ? widget.homeName
              : widget.awayName,
          isHome: teamId == widget.match.homeTeamId,
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(this.context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Esame kaydedildi.'),
            duration: Duration(seconds: 2),
          ),
        );
    }
  }
}

/// Tek takımın esamesi: İlk 11 ve Yedekler, önce mevki sonra forma
/// numarasına göre sıralı; sıkı satırlarla tüm ilk 11 tek ekrana sığar.
class _TeamLineupColumn extends StatefulWidget {
  const _TeamLineupColumn({
    super.key,
    required this.match,
    required this.teamId,
    required this.color,
    this.sideBySide = false,
    this.only,
    this.insights,
    this.benchHeader = true,
  });

  final MatchModel match;
  final String teamId;
  final Color color;

  /// VS yedeklerinde sütun başlığı (bant varken gizli).
  final bool benchHeader;

  /// Verilirse satırlar olay ikonları ve puanla, sabit yükseklikte çizilir
  /// (yan yana görünümde iki takımın satırları hizalı kalır).
  final MatchInsights? insights;

  /// Tek takım görünümü: kadro solda, yedekler sağda.
  final bool sideBySide;

  /// VS görünümü: yalnız 'xi' (ilk oyuncular) ya da 'bench' (yedekler).
  final String? only;

  @override
  State<_TeamLineupColumn> createState() => _TeamLineupColumnState();
}

/// Maç geneli puan panosu: her kadro sütunu kendi takımının puanlarını
/// bildirir; en yüksek puanlı tek oyuncu maçın oyuncusu olur.
class _MotmBoard {
  _MotmBoard._();

  static final _boards =
      <String, ValueNotifier<Map<String, Map<String, double>>>>{};

  static ValueNotifier<Map<String, Map<String, double>>> of(String matchId) =>
      _boards.putIfAbsent(matchId, () => ValueNotifier(const {}));

  static void report(String matchId, String teamId, Map<String, double> r) {
    final b = of(matchId);
    if (mapEquals(b.value[teamId], r)) return;
    // Çizim sırasında bildirim olmasın.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mapEquals(b.value[teamId], r)) return;
      b.value = {...b.value, teamId: Map.of(r)};
    });
  }

  /// Elle girilen "Maçın Adamı" varsa o; yoksa (yalnız admin) iki takımın
  /// puanı da biliniyorsa en yüksek puan. Eşitlikte gol, sonra asist sayısı.
  static String? pick(String matchId, MatchInsights ins, {bool auto = false}) {
    for (final e in ins.marks.entries) {
      if (e.value.motm && e.key.isNotEmpty) return e.key;
    }
    if (!auto || !ins.ratingsOn) return null;
    final teams = of(matchId).value;
    final m = ins.match;
    if (!teams.containsKey(m.homeTeamId) || !teams.containsKey(m.awayTeamId)) {
      return null;
    }
    String? best;
    (double, int, int)? key;
    for (final t in teams.values) {
      for (final e in t.entries) {
        final p = ins.of(e.key);
        final k = (
          e.value,
          p.goals.length + p.penGoals.length,
          p.assists.length,
        );
        final better =
            key == null ||
            k.$1 > key.$1 ||
            (k.$1 == key.$1 &&
                (k.$2 > key.$2 || (k.$2 == key.$2 && k.$3 > key.$3)));
        if (better) {
          best = e.key;
          key = k;
        }
      }
    }
    return best;
  }
}

/// Takımın maçtaki puanları (oyuncu id → puan); Kadro ve Detay aynı hesap.
/// Hat: ilk 11'de sahadaki kaleci 0, diğerleri mevkisi.
Map<String, double> _teamRatings({
  required MatchModel match,
  required String teamId,
  required List<MatchRosterModel> rosters,
  required Map<String, PlayerModel> byId,
  required MatchInsights ins,
}) {
  final ids = starterIdsInFormationOrder(
    starters: rosters.where((r) => r.isStarting).toList(),
    players: byId,
    formation: teamId == match.homeTeamId
        ? match.homeFormation
        : match.awayFormation,
  );
  final gkId = ids.isEmpty ? null : ids.first;
  final out = <String, double>{};
  for (final r in rosters) {
    final p = byId[r.playerId];
    final l = positionLineOf(p?.mainPosition, p?.position);
    final v = ins.ratingFor(
      playerId: r.playerId,
      teamId: teamId,
      starter: r.isStarting,
      line: r.isStarting && r.playerId == gkId ? 0 : (l == 0 ? 1 : l),
    );
    if (v != null) out[r.playerId] = v;
  }
  return out;
}

/// Detay akışının sonunda (yalnız admin): puandan otomatik maçın oyuncusu.
/// Her takım kendi puanını panoya bildirir; seçilen oyuncu hangi takımdansa
/// satırı o çizer.
class _AutoMotmRow extends StatelessWidget {
  const _AutoMotmRow({required this.match});

  final MatchModel match;

  @override
  Widget build(BuildContext context) => MatchInsightsBuilder(
    match: match,
    builder: (context, ins) {
      if (ins == null || !ins.ratingsOn) return const SizedBox.shrink();
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _AutoMotmTeam(match: match, teamId: match.homeTeamId, ins: ins),
          _AutoMotmTeam(match: match, teamId: match.awayTeamId, ins: ins),
        ],
      );
    },
  );
}

class _AutoMotmTeam extends StatefulWidget {
  const _AutoMotmTeam({
    required this.match,
    required this.teamId,
    required this.ins,
  });

  final MatchModel match;
  final String teamId;
  final MatchInsights ins;

  @override
  State<_AutoMotmTeam> createState() => _AutoMotmTeamState();
}

class _AutoMotmTeamState extends State<_AutoMotmTeam> {
  bool _saving = false;

  /// Puandan gelen maçın oyuncusu elle seçilmiş gibi kaydedilir (yalnız
  /// admin; bildirim ya da haber gitmez). Kayıttan sonra satır normal
  /// "Maçın Adamı" olayı olarak herkese görünür.
  Future<void> _approve(String playerId, String name) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Maçın Oyuncusu',
      message:
          '$name puana göre maçın oyuncusu. Maçın adamı olarak kaydedilsin '
          'mi? Bildirim gönderilmez.',
      confirmLabel: 'KAYDET',
      destructive: false,
      icon: Icons.star_rounded,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await ServiceLocator.matchService.addMatchEvent(
        MatchEvent(
          id: '',
          matchId: widget.match.id,
          leagueId: widget.match.leagueId,
          teamId: widget.teamId,
          eventType: 'man_of_the_match',
          // Maçın adamının dakikası yoktur (sona sıralanır).
          minute: 999,
          eventName: name,
          playerId: playerId,
        ),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Maçın adamı kaydedildi.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Kaydedilemedi: ${friendlyErrorText(e)}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  late final Stream<List<PlayerModel>> _players = ServiceLocator.teamService
      .watchPlayers(
        teamId: widget.teamId,
        tournamentId: widget.match.seasonId,
        matchId: widget.match.id,
      );
  late final Stream<List<MatchRosterModel>> _rosters = ServiceLocator
      .matchService
      .watchMatchRosters(widget.match.id, widget.teamId);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PlayerModel>>(
      stream: _players,
      builder: (context, ps) => StreamBuilder<List<MatchRosterModel>>(
        stream: _rosters,
        builder: (context, rs) {
          if (!ps.hasData || !rs.hasData) return const SizedBox.shrink();
          final byId = {for (final p in ps.data!) p.id: p};
          final ratings = _teamRatings(
            match: widget.match,
            teamId: widget.teamId,
            rosters: rs.data!,
            byId: byId,
            ins: widget.ins,
          );
          _MotmBoard.report(widget.match.id, widget.teamId, ratings);
          return ValueListenableBuilder(
            valueListenable: _MotmBoard.of(widget.match.id),
            builder: (context, _, _) {
              final id = _MotmBoard.pick(
                widget.match.id,
                widget.ins,
                auto: true,
              );
              final rating = ratings[id];
              if (id == null || rating == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: InkWell(
                    borderRadius: AppStyle.r(20),
                    onTap: () => showPlayerCard(context, playerKey: id),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                      decoration: BoxDecoration(
                        color: const Color(0x1FFBBF24),
                        borderRadius: AppStyle.r(20),
                        border: Border.all(color: const Color(0x66FBBF24)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFFBBF24),
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Maçın Oyuncusu',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            byId[id]?.name ?? '-',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(width: 8),
                          RatingBadge(value: rating, best: true),
                          if (AppSession.of(
                            context,
                          ).value.canManageLeague(widget.match.leagueId)) ...[
                            const SizedBox(width: 6),
                            SizedBox(
                              height: 28,
                              child: FilledButton(
                                onPressed: _saving
                                    ? null
                                    : () => _approve(id, byId[id]?.name ?? ''),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFFBBF24),
                                  foregroundColor: const Color(0xFF1F1500),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppStyle.r(14),
                                  ),
                                ),
                                child: const Text(
                                  'Onayla',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _TeamLineupColumnState extends State<_TeamLineupColumn> {
  // Akışlar bir kez kurulur; üst widget yeniden çizildiğinde (ör. oyuncular
  // yüklendiğinde) kadro akışı baştan başlamaz.
  late Stream<List<PlayerModel>> _playersStream;
  late Stream<List<MatchRosterModel>> _rostersStream;

  MatchModel get match => widget.match;
  String get teamId => widget.teamId;
  Color get color => widget.color;

  late ValueNotifier<Map<String, Map<String, double>>> _board;

  void _onBoard() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _board = _MotmBoard.of(widget.match.id)..addListener(_onBoard);
    _subscribe();
  }

  @override
  void dispose() {
    _board.removeListener(_onBoard);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _TeamLineupColumn old) {
    super.didUpdateWidget(old);
    if (old.match.id != widget.match.id ||
        old.match.seasonId != widget.match.seasonId ||
        old.teamId != widget.teamId) {
      _subscribe();
    }
  }

  /// Sezonun kontenjan kuralları (sezon başına bir kez okunur).
  static final _ageRulesCache = <String, AgeRules>{};
  AgeRules _ageRules = const AgeRules();

  Future<void> _loadAgeRules() async {
    final sid = widget.match.seasonId;
    final cached = _ageRulesCache[sid];
    if (cached != null) {
      _ageRules = cached;
      return;
    }
    try {
      final row = await Supabase.instance.client
          .from('seasons')
          .select('age_rules')
          .eq('id', sid)
          .maybeSingle();
      final rules = AgeRules.fromJson(row?['age_rules']);
      _ageRulesCache[sid] = rules;
      if (mounted && sid == widget.match.seasonId) {
        setState(() => _ageRules = rules);
      }
    } catch (_) {}
  }

  /// Maç günü kontenjanına sayılan oyuncunun doğum yılı; değilse null.
  String? _quotaYear(PlayerModel? p) {
    if (p == null || !_ageRules.hasMatchLimits) return null;
    final year = AgeRules.birthYearOf(p.birthDate);
    final isGk = (p.mainPosition ?? '').trim() == 'Kaleci';
    return _ageRules.isMatchQuota(birthYear: year, isGk: isGk) ? '$year' : null;
  }

  void _subscribe() {
    _loadAgeRules();
    _playersStream = ServiceLocator.teamService.watchPlayers(
      teamId: widget.teamId,
      tournamentId: widget.match.seasonId,
      matchId: widget.match.id,
    );
    _rostersStream = ServiceLocator.matchService.watchMatchRosters(
      widget.match.id,
      widget.teamId,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PlayerModel>>(
      stream: _playersStream,
      builder: (context, playerSnap) {
        final byId = {
          for (final p in playerSnap.data ?? const <PlayerModel>[]) p.id: p,
        };
        return StreamBuilder<List<MatchRosterModel>>(
          stream: _rostersStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Kadro yüklenemedi: ${snapshot.error}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              );
            }
            final rosters = snapshot.data ?? const <MatchRosterModel>[];
            if (rosters.isEmpty) {
              // Esame yoksa uyarı bir kez (ilk 11 bölümünde) görünür.
              if (widget.only == 'bench') return const SizedBox.shrink();
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Kadro girilmemiş.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              );
            }

            String jerseyOf(MatchRosterModel r) =>
                (r.jerseyNumber ?? byId[r.playerId]?.number ?? '').trim();
            int lineOf(MatchRosterModel r) {
              final p = byId[r.playerId];
              return positionLineOf(p?.mainPosition, p?.position);
            }

            // Önce mevki (Kaleci → Defans → Orta Saha → Forvet), sonra numara.
            int order(MatchRosterModel a, MatchRosterModel b) {
              final c = lineOf(a).compareTo(lineOf(b));
              if (c != 0) return c;
              return _jerseyValue(
                jerseyOf(a),
              ).compareTo(_jerseyValue(jerseyOf(b)));
            }

            // İlk 11: oyuncunun kayıtlı mevkisi değil, o maçın diziliş
            // sahasındaki sırası (kaleci → defans → orta saha → forvet).
            final starterRosters = rosters.where((r) => r.isStarting).toList();
            final formationIds = starterIdsInFormationOrder(
              starters: starterRosters,
              players: byId,
              formation: teamId == match.homeTeamId
                  ? match.homeFormation
                  : match.awayFormation,
            );
            final starterById = {for (final r in starterRosters) r.playerId: r};
            // Esame sırası kayıtlıysa İlk 11 ve yedekler esamedeki sırayla
            // (forma numarasına göre değil); eski kayıtlarda diziliş/mevki.
            final hasOrder =
                rosters.isNotEmpty && rosters.every((r) => r.listOrder != null);
            int byList(MatchRosterModel a, MatchRosterModel b) =>
                a.listOrder!.compareTo(b.listOrder!);
            final starters = hasOrder
                ? (starterRosters..sort(byList))
                : [
                    for (final id in formationIds)
                      if (starterById[id] != null) starterById[id]!,
                  ];
            final gkId = formationIds.isEmpty ? null : formationIds.first;
            // Kaleci her zaman İlk 11'in başında.
            final gkAt = starters.indexWhere((r) => r.playerId == gkId);
            if (gkAt > 0) starters.insert(0, starters.removeAt(gkAt));
            final subs = rosters.where((r) => !r.isStarting).toList()
              ..sort(hasOrder ? byList : order);

            final ins = widget.insights;
            // Puandan otomatik yıldız: olay ikonlarını/puanı görenler.
            final motm =
                ins == null || SeasonMotm.cached(match.seasonId) == false
                ? null
                : _MotmBoard.pick(match.id, ins, auto: true);
            final ratings = ins == null
                ? const <String, double>{}
                : _teamRatings(
                    match: match,
                    teamId: teamId,
                    rosters: rosters,
                    byId: byId,
                    ins: ins,
                  );
            // Maçın oyuncusu (yıldız): iki takım, ilk 11 ve yedekler dahil
            // tek oyuncu; her sütun kendi puanlarını maç panosuna bildirir.
            if (ins != null) _MotmBoard.report(match.id, teamId, ratings);

            // Oyundan çıkan, kırmızı kart ya da iki sarı gören: soluk (bu
            // oyunculara gol/kart/değişiklik girilmez).
            // Halısahada çıkıp tekrar giren oyuncu sahada sayılır.
            final onPitch = {
              for (final r in rosters)
                if (r.isStarting) r.playerId,
            };
            for (final (o, i) in ins?.subs ?? const <(String, String)>[]) {
              onPitch
                ..remove(o)
                ..add(i);
            }
            bool gone(String id) {
              final k = ins?.of(id);
              return k != null &&
                  ((k.subbedOut && !onPitch.contains(id)) ||
                      k.reds.isNotEmpty ||
                      k.yellows.length >= 2);
            }

            List<Widget> rows(List<MatchRosterModel> list, {bool xi = false}) {
              return [
                for (final r in list)
                  Opacity(
                    opacity: gone(r.playerId) ? 0.45 : 1,
                    child: _row(
                      playerId: r.playerId,
                      jersey: jerseyOf(r),
                      name: byId[r.playerId]?.name ?? '-',
                      // VS'de dar sütunda ismi kapatır; yalnız tek takımda.
                      quotaYear: widget.only != null
                          ? null
                          : _quotaYear(byId[r.playerId]),
                      // İlk 11'de kaleci: sahadaki kaleci; yedeklerde mevki.
                      line: xi ? (r.playerId == gkId ? 0 : 1) : lineOf(r),
                      isCaptain: r.isCaptain,
                      rating: ratings[r.playerId],
                      best: ins != null && motm == r.playerId,
                    ),
                  ),
              ];
            }

            if (widget.only == 'xi') {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows(starters, xi: true),
              );
            }
            if (widget.only == 'bench') {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.benchHeader) _section('YEDEKLER'),
                  if (subs.isEmpty)
                    const Text(
                      '-',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38),
                    ),
                  ...rows(subs),
                ],
              );
            }
            if (widget.sideBySide) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _section('KADRO'),
                          ...rows(starters, xi: true),
                        ],
                      ),
                    ),
                    Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _section('YEDEKLER'),
                          if (subs.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Yedek yok.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ...rows(subs),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...rows(starters, xi: true),
                if (subs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _section('YEDEKLER'),
                  ...rows(subs),
                ],
              ],
            );
          },
        );
      },
    );
  }

  /// Bölüm başlığı: VS'deki YEDEKLER bandı gibi koyu bant, iki yanda
  /// takım renginde çizgi.
  Widget _section(String title) {
    Widget line() => Expanded(
      child: Container(
        height: 3,
        decoration: BoxDecoration(color: color, borderRadius: AppStyle.r(3)),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF0B1220),
        borderRadius: AppStyle.r(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          line(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
            ),
          ),
          line(),
        ],
      ),
    );
  }

  Widget _row({
    required String playerId,
    required String jersey,
    required String name,
    required int line,
    String? quotaYear,
    bool isCaptain = false,
    double? rating,
    bool best = false,
  }) {
    final isGk = line == 0;
    final badge = isGk ? const Color(0xFFF59E0B) : color;
    final ins = widget.insights;
    // İsme dokununca oyuncu kartı açılır.
    return Builder(
      builder: (context) => InkWell(
        borderRadius: AppStyle.r(8),
        onTap: playerId.trim().isEmpty
            ? null
            : () =>
                  showPlayerCard(context, playerKey: playerId, number: jersey),
        child: ins == null
            ? _rowBody(jersey, name, badge, isCaptain, quotaYear)
            : _insightRow(
                jersey,
                name,
                badge,
                isCaptain,
                quotaYear,
                ins.of(playerId),
                rating,
                best,
              ),
      ),
    );
  }

  /// Olaylı satır: sabit yükseklik, altta ince ayırıcı; adın altında
  /// gol/değişiklik/kart, sağda puan.
  Widget _insightRow(
    String jersey,
    String name,
    Color badge,
    bool isCaptain,
    String? quotaYear,
    PlayerMarks marks,
    double? rating,
    bool best,
  ) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badge.withValues(alpha: 0.2),
              borderRadius: AppStyle.r(7),
            ),
            child: Text(
              jersey.isEmpty ? '-' : jersey,
              style: TextStyle(
                color: badge,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    if (quotaYear != null) ...[
                      const SizedBox(width: 6),
                      _QuotaYearTag(quotaYear),
                    ],
                    if (isCaptain) ...[
                      const SizedBox(width: 5),
                      const CaptainBadge(size: 14),
                    ],
                  ],
                ),
                if (marks.hasLineEvents) ...[
                  const SizedBox(height: 3),
                  PlayerEventLine(marks: marks),
                ],
              ],
            ),
          ),
          if (rating != null) ...[
            const SizedBox(width: 6),
            RatingBadge(value: rating, best: best),
          ],
        ],
      ),
    );
  }

  Widget _rowBody(
    String jersey,
    String name,
    Color badge,
    bool isCaptain,
    String? quotaYear,
  ) {
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badge.withValues(alpha: 0.2),
              borderRadius: AppStyle.r(7),
            ),
            child: Text(
              jersey.isEmpty ? '-' : jersey,
              style: TextStyle(
                color: badge,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
          if (quotaYear != null) ...[
            const SizedBox(width: 6),
            _QuotaYearTag(quotaYear),
          ],
          if (isCaptain) ...[
            const SizedBox(width: 5),
            const CaptainBadge(size: 14),
          ],
        ],
      ),
    );
  }
}

/// Kadroda kontenjan oyuncusunun doğum yılı (sarı küçük etiket).
class _QuotaYearTag extends StatelessWidget {
  const _QuotaYearTag(this.year);

  final String year;

  static const _gold = Color(0xFFFBBF24);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: 0.16),
        borderRadius: AppStyle.r(5),
        border: Border.all(color: _gold.withValues(alpha: 0.55)),
      ),
      child: Text(
        year,
        style: const TextStyle(
          color: _gold,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// DETAY TABI (MAÇ AKIŞI)
// -----------------------------------------------------------------------------

/// Detay sekmesinin olay akışı açılır pencerede (tam ekran sahadan).
Future<void> showMatchDetailPopup(BuildContext context, MatchModel match) {
  final size = MediaQuery.sizeOf(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: AppStyle.c(0xFF0F172A),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: AppStyle.r(16)),
      child: SizedBox(
        width: 620,
        height: size.height * 0.9,
        child: Stack(
          children: [
            Positioned.fill(child: _DetailTab(match: match)),
            Positioned(
              right: 6,
              top: 6,
              child: IconButton.filledTonal(
                tooltip: 'Kapat',
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DetailTab extends StatefulWidget {
  final MatchModel match;

  /// Gol satırındaki mini skorda golü atan takımın rengi.
  final Color? homeColor;
  final Color? awayColor;
  const _DetailTab({required this.match, this.homeColor, this.awayColor});

  @override
  State<_DetailTab> createState() => _DetailTabState();
}

class _DetailTabState extends State<_DetailTab>
    with AutomaticKeepAliveClientMixin {
  late final Stream<List<Map<String, dynamic>>> _eventsStream = ServiceLocator
      .matchService
      .watchInlineMatchEvents(widget.match.id);
  late final Future<SeasonMatchSettings> _settingsFuture =
      SeasonMatchSettings.of(widget.match.seasonId);

  /// Onaylı YZ gol kesitleri, maç olayına göre (gol satırında video ikonu).
  late Map<String, MatchHighlight> _clips = _clipsByEvent(
    MatchHighlightService.cached(widget.match.id),
  );

  /// Onaylı önemli anlar (akışta dakika sırasıyla, "ÖNEMLİ AN" alt satırıyla).
  late List<KeyMoment> _moments = _approvedMoments(
    KeyMomentService.cached(widget.match.id),
  );

  /// Maçın bölgesinin sorumlusu mu (olaya uzun basınca düzenle/sil).
  bool _regionOwner = false;

  @override
  void initState() {
    super.initState();
    MatchHighlightService.changes.addListener(_onClipsChanged);
    KeyMomentService.changes.addListener(_onMomentsChanged);
    if (widget.match.status == MatchStatus.finished) {
      MatchHighlightService.fetch(
        widget.match.id,
      ).then((_) => _onClipsChanged()).catchError((_) {});
      KeyMomentService.fetch(widget.match.id).catchError((_) => <KeyMoment>[]);
    }
  }

  @override
  void dispose() {
    MatchHighlightService.changes.removeListener(_onClipsChanged);
    KeyMomentService.changes.removeListener(_onMomentsChanged);
    super.dispose();
  }

  static List<KeyMoment> _approvedMoments(List<KeyMoment>? l) => [
    for (final m in l ?? const <KeyMoment>[])
      if (m.isApproved && m.minute != null && m.teamId != null) m,
  ];

  void _onMomentsChanged() {
    if (!mounted) return;
    setState(
      () =>
          _moments = _approvedMoments(KeyMomentService.cached(widget.match.id)),
    );
  }

  bool _regionChecked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_regionChecked) return;
    _regionChecked = true;
    final session = AppSession.of(context).value;
    final m = widget.match;
    final groupId = (m.groupId ?? '').trim();
    if (groupId.isEmpty || session.regionsInSeason(m.seasonId).isEmpty) {
      return;
    }
    Supabase.instance.client
        .from('groups')
        .select('region_id')
        .eq('id', groupId)
        .maybeSingle()
        .then((row) {
          final regionId = row?['region_id']?.toString();
          if (mounted && session.ownedRegions.any((r) => r.id == regionId)) {
            setState(() => _regionOwner = true);
          }
        })
        .catchError((_) {});
  }

  static Map<String, MatchHighlight> _clipsByEvent(List<MatchHighlight>? l) => {
    for (final h in l ?? const <MatchHighlight>[])
      if (h.isApproved && h.matchEventId != null) h.matchEventId!: h,
  };

  void _onClipsChanged() {
    if (!mounted) return;
    setState(
      () =>
          _clips = _clipsByEvent(MatchHighlightService.cached(widget.match.id)),
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _DetailTabView(
      match: widget.match,
      eventsStream: _eventsStream,
      settingsFuture: _settingsFuture,
      clips: _clips,
      moments: _moments,
      regionOwner: _regionOwner,
      homeColor: widget.homeColor,
      awayColor: widget.awayColor,
    );
  }
}

class _DetailTabView extends StatelessWidget {
  final MatchModel match;
  final Stream<List<Map<String, dynamic>>> eventsStream;
  final Future<SeasonMatchSettings> settingsFuture;
  final Map<String, MatchHighlight> clips;

  /// Onaylı önemli anlar (dakikalı, takımı belli).
  final List<KeyMoment> moments;
  final bool regionOwner;
  final Color? homeColor;
  final Color? awayColor;
  const _DetailTabView({
    required this.match,
    required this.eventsStream,
    required this.settingsFuture,
    this.clips = const {},
    this.moments = const [],
    this.regionOwner = false,
    this.homeColor,
    this.awayColor,
  });

  String _friendlyLoadError(Object? error) {
    final s = (error ?? '').toString();
    final lower = s.toLowerCase();
    if (lower.contains('permission-denied')) {
      return 'Yetki hatası. Giriş yapıldı mı ve kullanıcı yetkisi doğru mu kontrol edin.\n\n$s';
    }
    if (lower.contains('requires an index') ||
        lower.contains('failed-precondition')) {
      return 'Sorgu için Firestore index gerekli olabilir.\n\n$s';
    }
    if (lower.contains('unavailable') || lower.contains('network')) {
      return 'Bağlantı hatası. İnternet bağlantısını kontrol edin.\n\n$s';
    }
    return s;
  }

  int _readMinute(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    final s = v.toString().replaceAll('\u0000', '').trim();
    return int.tryParse(s) ??
        double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
        0;
  }

  String _readString(dynamic v) => (v ?? '').toString().trim();

  Map<String, dynamic> _asMap(dynamic v) =>
      (v is Map) ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  List<Map<String, dynamic>> _fallbackSystemStory(int period) {
    // Yarıda kalan maç: girilmiş olaylar + durduğu an, sebebi ve kararı (en
    // sonda), kararı ne olursa olsun.
    if (match.decidedUnplayed) {
      final note = (match.abandonNote ?? '').trim();
      return <Map<String, dynamic>>[
        {'minute': 0, 'type': 'status', 'title': 'Maç Oynanmadı'},
        {
          'minute': 1,
          'type': 'status',
          'title': [
            match.abandonDecisionText('ev sahibi', 'deplasman'),
            if (note.isNotEmpty) note,
          ].join(' · '),
        },
      ];
    }
    if (match.isAbandoned) {
      final at = match.abandonedMinute!;
      final why = (match.abandonReason ?? '').trim();
      final note = (match.abandonNote ?? '').trim();
      return <Map<String, dynamic>>[
        {'minute': 0, 'type': 'status', 'title': 'Maç Başladı'},
        if (at > period)
          {'minute': period, 'type': 'status', 'title': 'İlk Yarı Bitti'},
        {
          'minute': 100000,
          'type': 'status',
          'title': [
            'Maç $at. dakikada yarıda kaldı',
            if (why.isNotEmpty) why,
          ].join(' · '),
        },
        {
          'minute': 100001,
          'type': 'status',
          'title': [
            match.abandonDecisionText('ev sahibi', 'deplasman'),
            if (note.isNotEmpty) note,
          ].join(' · '),
        },
      ];
    }
    switch (match.status) {
      case MatchStatus.notStarted:
        return <Map<String, dynamic>>[
          {
            'minute': 0,
            'type': 'status',
            'title': match.wasPostponed
                ? 'Erteleme Maçı · Henüz Başlamadı'
                : 'Maç Henüz Başlamadı',
          },
        ];
      case MatchStatus.postponed:
        return <Map<String, dynamic>>[
          {
            'minute': 0,
            'type': 'status',
            'title': match.isRescheduled
                ? 'Ertelenen Maç · Henüz Başlamadı'
                : 'Maç Ertelendi',
          },
        ];
      case MatchStatus.cancelled:
        return <Map<String, dynamic>>[
          {'minute': 0, 'type': 'status', 'title': 'Maç İptal Edildi'},
        ];
      case MatchStatus.live:
        return <Map<String, dynamic>>[
          {'minute': 0, 'type': 'status', 'title': 'Maç Başladı'},
          // 2. yarı oynanıyorsa ilk yarı bitmiştir.
          if (match.secondHalfAt != null)
            {'minute': period, 'type': 'status', 'title': 'İlk Yarı Bitti'},
        ];
      case MatchStatus.halftime:
        return <Map<String, dynamic>>[
          {'minute': 0, 'type': 'status', 'title': 'Maç Başladı'},
          {'minute': period, 'type': 'status', 'title': 'İlk Yarı Bitti'},
        ];
      case MatchStatus.finished:
        // Detaylar işlenirken akış boş: 0-0 ilk yarı / eksik golle sonuç
        // satırı yanıltıyor; yalnız girilmiş olaylar görünür.
        if (match.detailsPending) return const <Map<String, dynamic>>[];
        return <Map<String, dynamic>>[
          {'minute': 0, 'type': 'status', 'title': 'Maç Başladı'},
          {'minute': period, 'type': 'status', 'title': 'İlk Yarı Bitti'},
          // Uzatma golleri ve maçın adamından sonra, akışın en sonunda.
          {
            'minute': 100000,
            'type': 'status',
            'title': 'Maç Sonucu  ${match.homeScore} - ${match.awayScore}',
          },
        ];
    }
  }

  // Hava durumu başlıkta tek satır, ayrıntısı en alttaki Maç bilgisi kartında.
  @override
  Widget build(BuildContext context) => _events(context);

  Widget _events(BuildContext context) {
    return FutureBuilder<SeasonMatchSettings>(
      future: settingsFuture,
      initialData: SeasonMatchSettings.cached(match.seasonId),
      builder: (context, settingsSnap) {
        final settings = settingsSnap.data;
        if (settings == null) {
          return const Center(child: CircularProgressIndicator());
        }
        // Dakika tutulmayan sezonda (halısaha) zaman çizelgesi yerine
        // takımların altında golcüler listelenir.
        if (!settings.tracksGoalMinutes) {
          return _MinutelessSummary(
            match: match,
            eventsStream: eventsStream,
            clips: clips,
            regionOwner: regionOwner,
          );
        }
        return _buildFlow(context, settings.periodMinutes);
      },
    );
  }

  Widget _buildFlow(BuildContext context, int period) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: eventsStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Maç akışı yüklenemedi.\n\n${_friendlyLoadError(snap.error)}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final raw = snap.data ?? const <Map<String, dynamic>>[];

        final systemStory = _fallbackSystemStory(period);
        final List<Map<String, dynamic>> normalized = raw
            .map((e) => _asMap(e))
            .toList();

        // Bitmiş maçta listedeki gol sayısı skorla tutmuyorsa olaylar bir kez
        // yeniden okunur (maç bitmeden hemen önce girilen gol bu cihaza
        // ulaşmadıysa). Canlı maçta yapılmaz: gol anında herkes yeniden
        // okumasın.
        if (match.status == MatchStatus.finished && !match.detailsPending) {
          final goals = normalized.where((e) {
            final type = _readString(e['event_type']).isNotEmpty
                ? _readString(e['event_type'])
                : _readString(e['type']);
            return type == 'goal';
          }).length;
          _recheckGoalsIfMismatch(match, goals);
        }

        // İlk yarı skoru (dakikası devre süresini geçmeyen goller; uzatma
        // dakikası girilen gol de ilk yarıya sayılır). Maç sonucu gibi
        // "İlk Yarı Bitti" satırının yanında yazılır.
        var htHome = 0;
        var htAway = 0;
        for (final e in normalized) {
          final type = _readString(e['event_type']).isNotEmpty
              ? _readString(e['event_type'])
              : _readString(e['type']);
          if (type != 'goal' || e['minute'] == null) continue;
          if (_readMinute(e['minute']) > period) continue;
          final team = _readString(e['team_id']).isNotEmpty
              ? _readString(e['team_id'])
              : _readString(e['teamId']);
          final own = e['is_own_goal'] == true || e['isOwnGoal'] == true;
          final forHome = (team == match.homeTeamId) != own;
          if (forHome) {
            htHome++;
          } else {
            htAway++;
          }
        }
        for (final st in systemStory) {
          if (st['title'] == 'İlk Yarı Bitti') {
            st['title'] = 'İlk Yarı Bitti  $htHome - $htAway';
          }
        }

        String pickType(Map<String, dynamic> e) {
          return _readString(e['type']).isNotEmpty
              ? _readString(e['type'])
              : _readString(e['eventType']).isNotEmpty
              ? _readString(e['eventType'])
              : _readString(e['event_type']);
        }

        String pickTitle(Map<String, dynamic> e) {
          final a = _readString(e['playerName']);
          if (a.isNotEmpty) return a;
          final b = _readString(e['player_name']);
          if (b.isNotEmpty) return b;
          final c = _readString(e['title']);
          if (c.isNotEmpty) return c;
          final d = _readString(e['event_name']);
          if (d.isNotEmpty) return d;
          return _readString(e['eventType']).isNotEmpty
              ? _readString(e['eventType'])
              : _readString(e['event_type']);
        }

        String pickTeamId(Map<String, dynamic> e) {
          final a = _readString(e['teamId']);
          if (a.isNotEmpty) return a;
          return _readString(e['team_id']);
        }

        bool isSystem(Map<String, dynamic> e) {
          final t = pickType(e);
          final et = _readString(e['eventType']).isNotEmpty
              ? _readString(e['eventType'])
              : _readString(e['event_type']);
          if (t == 'status' || t == 'system') return true;
          if (et == 'status' || et == 'system') return true;
          if (pickTeamId(e).isEmpty && pickTitle(e).isNotEmpty) return true;
          return false;
        }

        if (normalized.isEmpty) {
          normalized.addAll(systemStory);
        } else {
          final existingTitleKeys = normalized
              .map((e) => pickTitle(e).toLowerCase())
              .where((s) => s.isNotEmpty)
              .toSet();
          for (final s in systemStory) {
            final key = pickTitle(s).toLowerCase();
            if (key.isNotEmpty && !existingTitleKeys.contains(key)) {
              normalized.add(s);
            }
          }
        }

        // Onaylı önemli anlar akışa dakikasıyla girer (olay değildir:
        // uzun basınca düzenle/sil açılmaz).
        for (final km in moments) {
          // Kırmızı kart / kaçan penaltı maçta olay olarak da var: video o
          // satıra bağlanır (ayrı satır açılmaz).
          if (km.isEventType) {
            final types = km.type == 'red'
                ? const {'red_card', 'yellow_card'}
                : const {'penalty_missed'};
            Map<String, dynamic>? hit;
            for (final e in normalized) {
              if (e['_moment'] != null) continue;
              if (!types.contains(pickType(e))) continue;
              if (_readMinute(e['minute']) != km.minute) continue;
              if (km.teamId != null && pickTeamId(e) != km.teamId) continue;
              final pid = _readString(e['player_id']).isNotEmpty
                  ? _readString(e['player_id'])
                  : _readString(e['playerId']);
              if (km.playerId != null && pid.isNotEmpty && pid != km.playerId) {
                continue;
              }
              hit = e;
              break;
            }
            if (hit != null) {
              hit['_moment'] = km;
              continue;
            }
          }
          normalized.add({
            'id': km.id,
            'type': 'key_moment',
            'minute': km.minute,
            'added_minute': km.addedMinute,
            'team_id': km.teamId,
            'player_id': km.playerId,
            // Oyuncu bilinmiyorsa takım adı.
            'player_name': km.playerName ?? km.teamName ?? km.typeLabel,
            '_moment': km,
          });
        }

        normalized.sort((a, b) {
          final am = _readMinute(a['minute']);
          final bm = _readMinute(b['minute']);
          if (am != bm) return am.compareTo(bm);
          // Aynı dakikada uzatma (30+2') sonra gelir. Devre sonu satırı
          // ("İlk Yarı Bitti") o dakikanın olaylarından ve uzatmasından
          // sonra: 30'da görülen kart ilk yarıda kalır.
          int added(Map<String, dynamic> e) =>
              isSystem(e) && am > 0 ? 1000 : (readAddedMinute(e) ?? 0);
          final aa = added(a);
          final ba = added(b);
          if (aa != ba) return aa.compareTo(ba);
          final at = pickType(a);
          final bt = pickType(b);
          return at.compareTo(bt);
        });

        // Her golden sonra oluşan skor (gol satırında dakikanın altında).
        final goalScores = Map<Map<String, dynamic>, (int, int)>.identity();
        var runHome = 0;
        var runAway = 0;
        for (final e in normalized) {
          if (isSystem(e) || pickType(e) != 'goal') continue;
          final own = e['is_own_goal'] == true || e['isOwnGoal'] == true;
          if ((pickTeamId(e) == match.homeTeamId) != own) {
            runHome++;
          } else {
            runAway++;
          }
          goalScores[e] = (runHome, runAway);
        }

        String pickPlayerId(Map<String, dynamic> e) {
          final a = _readString(e['player_id']);
          if (a.isNotEmpty) return a;
          return _readString(e['playerId']);
        }

        // Aynı oyuncunun maçtaki ikinci sarısı "çift sarıdan ihraç" gösterilir.
        final secondYellows = <Map<String, dynamic>>{};
        final yellowSeen = <String>{};
        for (final e in normalized) {
          if (pickType(e) != 'yellow_card') continue;
          final pid = pickPlayerId(e);
          final key = pid.isNotEmpty
              ? pid
              : '${pickTeamId(e)}|${pickTitle(e).toLowerCase()}';
          if (!yellowSeen.add(key)) secondYellows.add(e);
        }

        // Elle seçilmemişse akışın sonunda puandan maçın oyuncusu (puanı
        // görenler; Onayla yalnız ligi yönetenler).
        final autoMotm =
            match.status == MatchStatus.finished &&
            SeasonMotm.cached(match.seasonId) != false &&
            !normalized.any((e) => pickType(e) == 'man_of_the_match');
        return ListView.separated(
          // Altta sağdaki menü düğmesi son satırları örtmesin.
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 104),
          // 0: Maç Özeti şeridi (klip yoksa yer kaplamaz), sonra akış.
          itemCount: normalized.length + (autoMotm ? 1 : 0) + 1,
          separatorBuilder: (_, i) => i == 0
              ? const SizedBox.shrink()
              : const SizedBox(
                  height: 2,
                  child: Center(child: _TimelineLine()),
                ),
          itemBuilder: (context, index) {
            if (index == 0) return MatchSummaryStrip(match: match);
            final i = index - 1;
            if (i == normalized.length) return _AutoMotmRow(match: match);
            final e = normalized[i];
            final type = secondYellows.contains(e)
                ? 'second_yellow'
                : pickType(e);
            final title = pickTitle(e);
            final minute = _readMinute(e['minute']);
            final teamId = pickTeamId(e);
            final system = isSystem(e);

            final subIn = _readString(e['subInPlayerName']).isNotEmpty
                ? _readString(e['subInPlayerName'])
                : _readString(e['sub_in_player_name']);
            final assist = _readString(e['assistPlayerName']).isNotEmpty
                ? _readString(e['assistPlayerName'])
                : _readString(e['assist_player_name']);
            final isOwnGoal =
                (e['isOwnGoal'] as bool?) ??
                (e['is_own_goal'] as bool?) ??
                false;
            final isPenalty =
                (e['isPenalty'] as bool?) ??
                (e['is_penalty'] as bool?) ??
                false;

            String displayTitle() {
              if (type == 'substitution') {
                return title.isEmpty ? 'Değişiklik' : title;
              }
              if (type == 'goal' || type == 'goal_cancelled') {
                // Penaltı ikonda (P rozeti) belli; adın yanına yazılmaz.
                // Kendi kalesine: adın altında soluk alt satırda yazılır.
                return title.isEmpty ? 'Gol' : title;
              }
              return title;
            }

            // Kendi kalesine gol, golün yazıldığı (rakip) takım tarafında.
            final anyGoal = type == 'goal' || type == 'goal_cancelled';
            final sideTeamId = anyGoal && isOwnGoal
                ? (teamId == match.homeTeamId
                      ? match.awayTeamId
                      : match.homeTeamId)
                : teamId;
            final keyMoment = e['_moment'] is KeyMoment
                ? e['_moment'] as KeyMoment
                : null;
            final eventId = system || pickType(e) == 'key_moment'
                ? ''
                : _readString(e['id']);
            String? idOf(String snake, String camel) {
              final s = _readString(e[snake]).isNotEmpty
                  ? _readString(e[snake])
                  : _readString(e[camel]);
              return s.isEmpty ? null : s;
            }

            return _DetailEventTile(
              eventId: eventId,
              score: type == 'goal' ? goalScores[e] : null,
              homeColor: homeColor,
              awayColor: awayColor,
              // Uzun basınca açılan düzenleme formu için olayın ham hali.
              event: eventId.isEmpty
                  ? null
                  : MatchEvent(
                      id: eventId,
                      matchId: match.id,
                      teamId: teamId,
                      eventType: pickType(e),
                      minute: minute,
                      addedMinute: readAddedMinute(e),
                      eventName: title,
                      playerId: idOf('player_id', 'playerId'),
                      assistPlayerId: idOf(
                        'assist_player_id',
                        'assistPlayerId',
                      ),
                      subInPlayerId: idOf('sub_in_player_id', 'subInPlayerId'),
                      isOwnGoal: isOwnGoal,
                      isPenalty: isPenalty,
                    ),
              clip: type == 'goal' ? clips[eventId] : null,
              moment: keyMoment,
              regionOwner: regionOwner,
              isPenalty: type == 'goal' && isPenalty,
              isOwnGoal: type == 'goal' && isOwnGoal,
              match: match,
              minute: minute,
              addedMinute: system ? null : readAddedMinute(e),
              fullTime: period * 2,
              type: type,
              title: displayTitle(),
              // Asist, gol atanın altında daha küçük ve soluk gösterilir.
              subtitle: type == 'goal_cancelled'
                  ? 'VAR · Gol iptal'
                  : type == 'red_card_cancelled'
                  ? 'VAR · Kart iptal'
                  : type == 'goal' && isOwnGoal
                  ? 'Kendi Kalesine'
                  : type == 'goal' && assist.isNotEmpty
                  ? assist
                  : type == 'second_yellow'
                  ? 'Çift sarıdan ihraç'
                  : type == 'penalty_missed'
                  ? 'Penaltı kaçtı'
                  : type == 'key_moment' && keyMoment != null
                  ? keyMoment.typeLabel
                  : null,
              subInName: type == 'substitution' ? subIn : '',
              teamId: sideTeamId,
              homeTeamId: match.homeTeamId,
              system: system,
              playerId: pickPlayerId(e),
            );
          },
        );
      },
    );
  }
}

/// Dakika tutulmayan sezonun (halısaha) maç detayı: zaman çizelgesi yok;
/// golcüler ve kartlar her takımın altında listelenir.
class _MinutelessSummary extends StatelessWidget {
  const _MinutelessSummary({
    required this.match,
    required this.eventsStream,
    this.clips = const {},
    this.regionOwner = false,
  });

  /// Maçın bölge sorumlusu da olayları düzenler/siler.
  final bool regionOwner;

  final MatchModel match;
  final Stream<List<Map<String, dynamic>>> eventsStream;

  /// Onaylı YZ gol kesitleri (olay id'sine göre); golcü satırında oynatılır.
  final Map<String, MatchHighlight> clips;

  static const _muted = Color(0xFF94A3B8);

  static String _str(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: eventsStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Text('Maç olayları yüklenemedi.\n${snap.error}'),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final events = [
          for (final e in snap.data!) Map<String, dynamic>.from(e),
        ];
        // Girildiği sırayla (dakika yok); aynı oyuncunun golleri tek satırda.
        events.sort(
          (a, b) => _str(a['created_at']).compareTo(_str(b['created_at'])),
        );

        final goals = {
          match.homeTeamId: <String, _SummaryRow>{},
          match.awayTeamId: <String, _SummaryRow>{},
        };
        final cards = {
          match.homeTeamId: <String, _SummaryRow>{},
          match.awayTeamId: <String, _SummaryRow>{},
        };
        String? motm;
        String motmId = '';
        for (final e in events) {
          final type = _str(e['event_type']).isNotEmpty
              ? _str(e['event_type'])
              : _str(e['type']);
          final teamId = _str(e['team_id']);
          final playerId = _str(e['player_id']);
          final name = _str(e['player_name']).isNotEmpty
              ? _str(e['player_name'])
              : _str(e['event_name']);
          final ownGoal = e['is_own_goal'] == true;
          if (type == 'goal') {
            // Kendi kalesine gol, golün yazıldığı (rakip) takımın altında.
            final side = ownGoal
                ? (teamId == match.homeTeamId
                      ? match.awayTeamId
                      : match.homeTeamId)
                : teamId;
            final row = goals[side]?.putIfAbsent(
              '${ownGoal ? 'og' : ''}|${playerId.isEmpty ? name : playerId}',
              () => _SummaryRow(name, playerId, ownGoal: ownGoal),
            );
            row?.count++;
            row?.events.add(e);
            final assist = _str(e['assist_player_name']);
            if (assist.isNotEmpty) row?.assists.add(assist);
            if (e['is_penalty'] == true) row?.penalties++;
            final clip = clips[_str(e['id'])];
            if (clip != null) row?.clips.add(clip);
          } else if (type == 'yellow_card' || type == 'red_card') {
            final row = cards[teamId]?.putIfAbsent(
              playerId.isEmpty ? name : playerId,
              () => _SummaryRow(name, playerId),
            );
            row?.events.add(e);
            if (type == 'red_card') {
              row?.reds++;
            } else {
              row?.yellows++;
            }
          } else if (type == 'man_of_the_match') {
            motm = name;
            motmId = playerId;
          }
        }

        final session = AppSession.of(context).value;
        final canEdit =
            session.canManageLeague(match.leagueId) ||
            regionOwner ||
            (match.observerId != null && match.observerId == session.user?.id);
        final hasCards = cards.values.any((m) => m.isNotEmpty);
        final hasGoals = goals.values.any((m) => m.isNotEmpty);
        return ListView(
          // Altta sağdaki menü düğmesi son satırları örtmesin.
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 104),
          children: [
            MatchSummaryStrip(match: match),
            // Gol yoksa bölüm hiç çıkmaz ("Gol yok" yazılmaz).
            if (hasGoals)
              _section(
                context,
                goals[match.homeTeamId]!.values.toList(),
                goals[match.awayTeamId]!.values.toList(),
                goal: true,
                canEdit: canEdit,
              ),
            if (hasCards)
              _section(
                context,
                cards[match.homeTeamId]!.values.toList(),
                cards[match.awayTeamId]!.values.toList(),
                canEdit: canEdit,
              ),
            if (motm != null)
              _card(
                child: InkWell(
                  onTap: motmId.isEmpty
                      ? null
                      : () => showPlayerCard(context, playerKey: motmId),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: Color(0xFFFBBF24),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Maçın Adamı',
                        style: TextStyle(color: _muted, fontSize: 12.5),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          motm,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Satıra dokununca: oyuncunun golleri / kartları tek tek; her biri
  /// olay formuyla düzenlenir (asist, penaltı…) ya da silinir.
  Future<void> _openRowEvents(
    BuildContext context,
    _SummaryRow r,
    bool goal,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showModalBottomSheet<(String, Map<String, dynamic>)>(
      context: context,
      backgroundColor: AppStyle.c(0xFF111A2E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                r.name.isEmpty ? (goal ? 'Gol' : 'Kart') : r.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < r.events.length; i++)
                Builder(
                  builder: (_) {
                    final e = r.events[i];
                    final type = _str(e['event_type']);
                    final assist = _str(e['assist_player_name']);
                    final label = goal
                        ? [
                            r.events.length > 1 ? '${i + 1}. gol' : 'Gol',
                            if (e['is_penalty'] == true) 'penaltı',
                            if (e['is_own_goal'] != true)
                              assist.isEmpty ? 'asist yok' : 'Asist: $assist',
                          ].join(' · ')
                        : type == 'red_card'
                        ? 'Kırmızı kart'
                        : 'Sarı kart';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: AppStyle.c(0xFF1E293B),
                        borderRadius: AppStyle.r(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              label,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => Navigator.pop(ctx, ('edit', e)),
                            icon: const Icon(Icons.edit_rounded, size: 18),
                            label: const Text(
                              'DÜZENLE',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Sil',
                            onPressed: () => Navigator.pop(ctx, ('delete', e)),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFF87171),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              if (r.playerId.isNotEmpty)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, ('card', const {})),
                  child: const Text('Oyuncu kartını aç'),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    final (action, e) = picked;
    try {
      switch (action) {
        case 'card':
          showPlayerCard(context, playerKey: r.playerId);
        case 'edit':
          await showDialog<void>(
            context: context,
            builder: (_) => AdminMatchEventScreen(
              match: match,
              event: MatchEvent.fromMap(e, _str(e['id'])),
            ),
          );
        case 'delete':
          final ok = await showAdminConfirmDialog(
            context: context,
            title: 'Olayı sil',
            message: '${r.name.isEmpty ? 'Olay' : r.name} kaydı silinsin mi?',
          );
          if (!ok) return;
          await ServiceLocator.matchService.deleteMatchEvent(_str(e['id']));
          messenger.showSnackBar(
            const SnackBar(content: Text('Olay silindi.')),
          );
      }
    } catch (err) {
      messenger.showSnackBar(SnackBar(content: Text('Hata: $err')));
    }
  }

  Widget _card({required Widget child}) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.7),
      borderRadius: AppStyle.r(16),
      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
    ),
    child: child,
  );

  Widget _section(
    BuildContext context,
    List<_SummaryRow> home,
    List<_SummaryRow> away, {
    String emptyHome = '',
    String emptyAway = '',
    bool goal = false,
    bool canEdit = false,
  }) {
    Widget column(List<_SummaryRow> rows, bool end, String empty) {
      if (rows.isEmpty) {
        return Text(
          empty,
          textAlign: end ? TextAlign.right : TextAlign.left,
          style: const TextStyle(color: _muted, fontSize: 12.5),
        );
      }
      return Column(
        crossAxisAlignment: end
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          for (final r in rows)
            InkWell(
              // Yetkili: oyuncunun olayları tek tek düzenlenir (asist
              // eklemek gibi); diğerleri oyuncu kartını açar.
              onTap: canEdit && r.events.isNotEmpty
                  ? () => _openRowEvents(context, r, goal)
                  : r.playerId.isEmpty
                  ? null
                  : () => showPlayerCard(context, playerKey: r.playerId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _rowContent(r, end, goal),
              ),
            ),
        ],
      );
    }

    // Başlık yok; takımlar zaman çizgisindeki gibi ortadaki ince çizgiyle
    // ayrılır.
    return _card(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: column(home, false, emptyHome)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: _TimelineLine(),
            ),
            Expanded(child: column(away, true, emptyAway)),
          ],
        ),
      ),
    );
  }

  /// Gol: 1-2 golde top ikonu tekrarlanır, 3 ve üstünde "⚽ ×3".
  /// Kart: sarı/kırmızı kart ikonları.
  Widget _rowContent(_SummaryRow r, bool end, bool goal) {
    final icons = <Widget>[];
    if (goal) {
      Widget ball() => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 1),
        child: BallIcon(size: 14),
      );
      if (r.count <= 2) {
        for (var i = 0; i < r.count; i++) {
          icons.add(ball());
        }
      } else {
        icons
          ..add(ball())
          ..add(
            Text(
              '×${r.count}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          );
      }
    } else {
      Widget card(Color c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1.5),
        child: RefereeCardIcon(color: c, height: 14),
      );
      for (var i = 0; i < r.yellows; i++) {
        icons.add(card(const Color(0xFFFACC15)));
      }
      for (var i = 0; i < r.reds; i++) {
        icons.add(card(const Color(0xFFEF4444)));
      }
    }
    // Birden fazla gol: penaltıdan bağımsız yalnız sayı, ör. "Ali (2)".
    final suffix = !goal
        ? ''
        : r.ownGoal
        ? ' (K.K.)'
        : '';
    final title = Text(
      '${r.name.isEmpty ? '-' : r.name}$suffix',
      overflow: TextOverflow.ellipsis,
      textAlign: end ? TextAlign.right : TextAlign.left,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
    );
    // Asist, golcünün altında küçük ve soluk.
    final Widget nameText = goal && r.assists.isNotEmpty
        ? Column(
            crossAxisAlignment: end
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              title,
              Text(
                'Asist: ${r.assists.join(', ')}',
                overflow: TextOverflow.ellipsis,
                textAlign: end ? TextAlign.right : TextAlign.left,
                style: const TextStyle(color: _muted, fontSize: 11.5),
              ),
            ],
          )
        : title;
    final iconRow = Row(mainAxisSize: MainAxisSize.min, children: icons);
    final clipButtons = [
      for (final c in r.clips)
        Builder(
          builder: (context) => InkWell(
            customBorder: const CircleBorder(),
            onTap: () => openYoutubeClip(
              context,
              videoId: c.videoId,
              startSec: c.startSec,
              endSec: c.endSec,
              clipUrl: c.clipUrl,
              storyUrl: c.storyUrl,
              title: r.name.isEmpty ? 'Gol' : r.name,
            ),
            child: Padding(
              padding: EdgeInsets.all(2),
              child: Icon(
                Icons.play_circle_fill_rounded,
                size: 20,
                color: kAdminAccent,
              ),
            ),
          ),
        ),
    ];
    // Video varsa isim kalan tüm genişliği kullanır, ikon orta çizgi
    // tarafına yaslanır (ev sahibinde sağda, deplasmanda solda).
    final Widget name = clipButtons.isEmpty
        ? Flexible(child: nameText)
        : Expanded(child: nameText);
    return Row(
      mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: end
          ? [...clipButtons, name, const SizedBox(width: 6), iconRow]
          : [iconRow, const SizedBox(width: 6), name, ...clipButtons],
    );
  }
}

class _SummaryRow {
  _SummaryRow(this.name, this.playerId, {this.ownGoal = false});

  final String name;
  final String playerId;
  final bool ownGoal;
  final clips = <MatchHighlight>[];

  /// Satırdaki olaylar (girildiği sırayla) ve gollerin asistçileri.
  final events = <Map<String, dynamic>>[];
  final assists = <String>[];
  int count = 0;
  int penalties = 0;
  int yellows = 0;
  int reds = 0;
}

class _DetailEventTile extends StatelessWidget {
  /// Dolu ise yetkili kullanıcı uzun basarak olayı silebilir.
  final String eventId;
  final MatchEvent? event;
  final MatchModel match;

  /// Penaltı golü: top yerine penaltı noktası ikonu.
  final bool isPenalty;

  /// Kendi kalesine gol: kırmızı top ikonu.
  final bool isOwnGoal;
  final int minute;

  /// Uzatma dakikası (30+2'); yoksa null.
  final int? addedMinute;

  /// Normal maç süresi (2 devre); aşan dakika "60+4'" gösterilir.
  final int fullTime;
  final String type;
  final String title;
  final String? subtitle;

  /// Oyuncu değişikliğinde giren oyuncu; [title] çıkan oyuncudur.
  final String subInName;
  final String teamId;
  final String homeTeamId;
  final bool system;

  /// Dolu ise satıra dokununca oyuncu kartı açılır.
  final String playerId;

  /// Onaylı YZ gol kesiti; varsa gol satırında video ikonu çıkar.
  final MatchHighlight? clip;

  /// Önemli an: 'key_moment' satırında tür ikonu + renkli alt satır; kırmızı
  /// kart / kaçan penaltı olay satırında yalnız oynat şeridi.
  final KeyMoment? moment;

  bool get momentRow => moment != null && type == 'key_moment';

  /// Önemli an rozeti: önemli an satırı ve önemli anı olan kırmızı kart /
  /// kaçan penaltı satırı aynı görünür (alt satırda tür yazısı).
  bool get pillRow => moment != null && type != 'goal';

  /// Maçın bölge sorumlusu (turnuva sorumlusu) da olayı düzenler/siler.
  final bool regionOwner;

  /// Golden sonra oluşan skor (ev, deplasman); yalnız gol satırında.
  final (int, int)? score;
  final Color? homeColor;
  final Color? awayColor;
  const _DetailEventTile({
    required this.eventId,
    this.score,
    this.homeColor,
    this.awayColor,
    this.event,
    this.clip,
    this.moment,
    this.regionOwner = false,
    required this.match,
    this.isPenalty = false,
    this.isOwnGoal = false,
    required this.minute,
    this.addedMinute,
    required this.fullTime,
    required this.type,
    required this.title,
    this.subtitle,
    this.subInName = '',
    required this.teamId,
    required this.homeTeamId,
    required this.system,
    this.playerId = '',
  });

  Widget _systemIcon(String title) {
    final t = title.toLowerCase();
    if (t.contains('başla')) {
      return const Icon(Icons.play_arrow_rounded);
    }
    if (t.contains('devre') || t.contains('yarı')) {
      return const Icon(Icons.timelapse_rounded);
    }
    if (t.contains('bitti') || t.contains('son') || t.contains('sonuç')) {
      return const Icon(Icons.flag_rounded);
    }
    return const Icon(Icons.info_outline);
  }

  /// Değişiklik: giren oyuncu (yeşil ▲) üstte, çıkan oyuncu (kırmızı ▼)
  /// altında soluk.
  Widget _substitutionBlock(bool isHome) {
    Widget line(String name, bool isIn) {
      final arrow = Icon(
        isIn ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
        size: 14,
        color: isIn ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
      );
      final text = Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            name,
            maxLines: 1,
            style: isIn
                ? const TextStyle(
                    fontSize: 13,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                  )
                : const TextStyle(
                    fontSize: 12,
                    height: 1.15,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w500,
                  ),
          ),
        ),
      );
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: isHome
            ? [arrow, const SizedBox(width: 4), text]
            : [text, const SizedBox(width: 4), arrow],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isHome
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        line(subInName, true),
        line(title.isEmpty ? '-' : title, false),
      ],
    );
  }

  Widget _titleBlock(CrossAxisAlignment align, {String? state}) {
    if (type == 'substitution' && subInName.isNotEmpty) {
      return _substitutionBlock(align == CrossAxisAlignment.start);
    }
    final sub = (subtitle ?? '').trim();
    // VAR ile iptal edilen gol: ad soluk ve üstü çizili.
    final cancelled = type == 'goal_cancelled' || type == 'red_card_cancelled';
    // Ad tek satırda tam görünür (Kadro sekmesindeki gibi); yalnız sığmayan
    // çok uzun ad, alana sığacak kadar küçülür.
    final wrapName = clip != null && type == 'goal';
    final nameText = Text(
      title.isEmpty ? '-' : title,
      maxLines: wrapName ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align == CrossAxisAlignment.end
          ? TextAlign.right
          : TextAlign.left,
      style: TextStyle(
        fontSize: 13,
        height: 1.15,
        fontWeight: FontWeight.w700,
        color: cancelled ? const Color(0xFF94A3B8) : null,
        decoration: cancelled ? TextDecoration.lineThrough : null,
        decorationColor: const Color(0xFFDC2626),
        decorationThickness: 2,
      ),
    );
    final name = wrapName
        ? nameText
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: align == CrossAxisAlignment.end
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Text(
              title.isEmpty ? '-' : title,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: cancelled ? const Color(0xFF94A3B8) : null,
                decoration: cancelled ? TextDecoration.lineThrough : null,
                decorationColor: const Color(0xFFDC2626),
                decorationThickness: 2,
              ),
            ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [
        name,
        // Yalnız admin / turnuva sorumlusu: gol videosunun durumu.
        if (state != null)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              state,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                height: 1.15,
                color: Color(0xFFF59E0B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (sub.isNotEmpty)
          Text(
            sub,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: momentRow ? 10 : 11,
              height: 1.15,
              color: cancelled
                  ? const Color(0xFFF87171)
                  : momentRow
                  ? keyMomentColor(moment!.typeColor)
                  : const Color(0xFF94A3B8),
              fontWeight: cancelled || momentRow
                  ? FontWeight.w800
                  : FontWeight.w500,
              letterSpacing: momentRow ? 0.6 : null,
            ),
          ),
      ],
    );
  }

  /// Gol kesitini oynatan geniş şerit: satırın dış kenarında (ev sahibinde en
  /// solda, deplasmanda en sağda) durur, oyuncu adından ayrıdır; böylece
  /// oynat düğmesine basarken oyuncu kartı açılmaz.
  Widget _clipStrip() {
    final km = moment;
    if (km != null) {
      return Builder(
        builder: (context) => Material(
          color: keyMomentColor(km.typeColor).withValues(alpha: 0.16),
          child: InkWell(
            onTap: () => playKeyMoment(context, km),
            child: SizedBox(
              width: 38,
              child: Center(
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 26,
                  color: keyMomentColor(km.typeColor),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final c = clip!;
    return Builder(
      builder: (context) => Material(
        color: kAdminAccent.withValues(alpha: 0.18),
        child: InkWell(
          onTap: () => openYoutubeClip(
            context,
            videoId: c.videoId,
            startSec: c.startSec,
            endSec: c.endSec,
            clipUrl: c.clipUrl,
            storyUrl: c.storyUrl,
            title: title.isEmpty ? 'Gol' : "$minute' $title",
          ),
          child: SizedBox(
            width: 38,
            child: Center(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 26,
                color: AppAccent.light,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Önemli an satırı: takım tarafında, sütunu kaplayan alçak rozet (gol
  /// kartından alçak ve farklı): dış kenarda oynat, adın yanında tür ikonu,
  /// altında küçük tür yazısı.
  Widget _momentPill({required bool home, required Widget icon}) {
    final km = moment!;
    final c = keyMomentColor(km.typeColor);
    final play = Builder(
      builder: (context) => Material(
        color: c.withValues(alpha: 0.18),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => playKeyMoment(context, km),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(Icons.play_arrow_rounded, size: 19, color: c),
          ),
        ),
      ),
    );
    final align = home ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final name = Flexible(
      child: Text(
        title.isEmpty ? '-' : title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: home ? TextAlign.right : TextAlign.left,
        style: const TextStyle(
          fontSize: 12,
          height: 1.15,
          fontWeight: FontWeight.w600,
          color: Color(0xFFE2E8F0),
        ),
      ),
    );
    final texts = Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: align,
        children: [
          Row(
            mainAxisAlignment: home
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: home
                ? [name, const SizedBox(width: 4), icon]
                : [icon, const SizedBox(width: 4), name],
          ),
          Text(
            (momentRow ? (subtitle ?? km.typeLabel) : km.typeLabel).trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: c,
            ),
          ),
        ],
      ),
    );
    return DashedBorder(
      color: c.withValues(alpha: 0.8),
      radius: 19,
      strokeWidth: 1.3,
      dash: 5,
      gap: 3,
      child: Container(
        height: 38,
        padding: home
            ? const EdgeInsets.fromLTRB(4, 0, 10, 0)
            : const EdgeInsets.fromLTRB(10, 0, 4, 0),
        decoration: BoxDecoration(
          color: AppStyle.c(0xFF0F172A),
          borderRadius: AppStyle.r(19),
        ),
        child: Row(
          children: home
              ? [play, const SizedBox(width: 6), texts]
              : [texts, const SizedBox(width: 6), play],
        ),
      ),
    );
  }

  /// Gol satırı kart olur: dış kenarında tüm yüksekliği kaplayan oynat şeridi.
  Widget _clipCard({required bool home, required Widget content}) {
    final strip = _clipStrip();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF131D33),
        borderRadius: AppStyle.r(10),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: home
              ? [
                  strip,
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                      child: content,
                    ),
                  ),
                ]
              : [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                      child: content,
                    ),
                  ),
                  strip,
                ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isHome = teamId == homeTeamId;
    // Gol videosu durumu yalnız admin ve turnuva sorumlularına.
    String? clipState;
    if (type == 'goal' && eventId.isNotEmpty) {
      final s = AppSession.of(context).value;
      if (s.isAdmin || s.canManageLeague(match.leagueId) || regionOwner) {
        clipState = goalClipStateLabel(
          MatchHighlightService.cached(
            match.id,
          )?.where((h) => h.matchEventId == eventId).firstOrNull,
          scorerKnown: playerId.isNotEmpty || isOwnGoal,
        );
      }
    }
    // Maçın adamının dakikası yoktur.
    final String min = type == 'man_of_the_match'
        ? ''
        : minuteLabel(minute, addedMinute, fullTime: fullTime);

    Widget icon;
    if (system) {
      icon = _systemIcon(title);
    } else {
      switch (type) {
        case 'goal':
          // Video kartında isme yer açmak için top küçük.
          final ballSize = clip != null ? 13.0 : 18.0;
          icon = isOwnGoal
              ? BallIcon(size: ballSize, tint: BallTint.red)
              : isPenalty
              ? const _PenaltyGoalIcon()
              : BallIcon(size: ballSize);
          break;
        case 'yellow_card':
          icon = const RefereeCardIcon.yellow();
          break;
        case 'red_card':
          icon = const RefereeCardIcon.red();
          break;
        case 'second_yellow':
          icon = const _SecondYellowCardIcon();
          break;
        case 'substitution':
          // Giren/çıkan okları yeterli; ayrıca ikon gösterilmez.
          icon = const SizedBox.shrink();
          break;
        case 'penalty_missed':
          icon = const _MissedPenaltyIcon();
          break;
        case 'man_of_the_match':
          icon = const Icon(Icons.star_rounded, size: 18, color: Colors.amber);
          break;
        case 'goal_cancelled':
          icon = const _CancelledGoalIcon();
          break;
        case 'key_moment':
          final km = moment;
          icon = km == null
              ? const Icon(Icons.star_rounded, size: 16)
              : KeyMomentIcon(
                  icon: km.typeIcon,
                  color: keyMomentColor(km.typeColor),
                  size: 15,
                );
          break;
        case 'red_card_cancelled':
          icon = const _CancelledGoalIcon(
            base: Center(child: RefereeCardIcon.grey()),
          );
          break;
        default:
          icon = const Icon(Icons.info_outline, size: 18);
      }
    }

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: system
          ? Row(
              children: [
                Expanded(
                  child: Divider(
                    color: Colors.white.withValues(alpha: 0.12),
                    height: 1,
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    // Opak: ortadaki çizgi rozetin içinden görünmesin.
                    color: const Color(0xFF1A2335),
                    borderRadius: AppStyle.r(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    // Durum satırlarında (başladı, ilk yarı, sonuç) dakika yok.
                    children: [
                      IconTheme(
                        data: const IconThemeData(
                          size: 13,
                          color: Colors.white60,
                        ),
                        child: icon,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        title.isEmpty ? '-' : title,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Colors.white70,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Divider(
                    color: Colors.white.withValues(alpha: 0.12),
                    height: 1,
                  ),
                ),
              ],
            )
          // Ortada dakika rozeti; ev sahibi olayları solda (dakikaya
          // yaslı), deplasman olayları sağda. Satırlar eşit aralıklı:
          // tek satırlı olay da iki satırlık (asistli gol, değişiklik)
          // boyunda.
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 34),
              child: Row(
                children: [
                  Expanded(
                    child: isHome
                        ? (pillRow
                              ? _momentPill(home: true, icon: icon)
                              : clip != null || moment != null
                              ? _clipCard(
                                  home: true,
                                  content: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Flexible(
                                        child: _titleBlock(
                                          CrossAxisAlignment.end,
                                          state: clipState,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      icon,
                                    ],
                                  ),
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Flexible(
                                      child: _titleBlock(
                                        CrossAxisAlignment.end,
                                        state: clipState,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    icon,
                                  ],
                                ))
                        : const SizedBox.shrink(),
                  ),
                  // Rozetle iki yandaki yazı arasında az boşluk; dar tutulur
                  // ki oyuncu adlarına yer kalsın.
                  SizedBox(
                    width: 44,
                    child: Center(
                      child: score == null
                          ? _minuteBadge(min)
                          // Skor dakikanın altında; satır boyu (34) değişmez.
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _minuteBadge(min),
                                _GoalScoreChip(
                                  home: score!.$1,
                                  away: score!.$2,
                                  homeScored: isHome,
                                  homeColor: homeColor,
                                  awayColor: awayColor,
                                ),
                              ],
                            ),
                    ),
                  ),
                  Expanded(
                    child: isHome
                        ? const SizedBox.shrink()
                        : (pillRow
                              ? _momentPill(home: false, icon: icon)
                              : clip != null || moment != null
                              ? _clipCard(
                                  home: false,
                                  content: Row(
                                    children: [
                                      icon,
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: _titleBlock(
                                          CrossAxisAlignment.start,
                                          state: clipState,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Row(
                                  children: [
                                    icon,
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: _titleBlock(
                                        CrossAxisAlignment.start,
                                        state: clipState,
                                      ),
                                    ),
                                  ],
                                )),
                  ),
                ],
              ),
            ),
    );
    // Akışın ortasından geçen dikey çizgi (rozetler üstünde durur).
    final tile = Stack(
      children: [
        const Positioned.fill(child: Center(child: _TimelineLine())),
        content,
      ],
    );
    final session = AppSession.of(context).value;
    // Olay girebilenler (admin, turnuva sahibi, bölge sorumlusu, gözlemci)
    // düzenleyip silebilir.
    final canDelete =
        eventId.isNotEmpty &&
        (session.canManageLeague(match.leagueId) ||
            regionOwner ||
            (match.observerId != null && match.observerId == session.user?.id));
    if (playerId.isEmpty && !canDelete) return tile;
    return InkWell(
      borderRadius: AppStyle.r(12),
      onTap: playerId.isEmpty
          ? null
          : (type == 'substitution' && (event?.subInPlayerId ?? '').isNotEmpty)
          ? () => _openSubstitution(context)
          : () => showPlayerCard(context, playerKey: playerId),
      onLongPress: canDelete ? () => _confirmDelete(context) : null,
      child: tile,
    );
  }

  /// Değişiklik: giren ve çıkan oyuncu ortada açılan pencerede; hangisine
  /// dokunulursa onun kartı açılır.
  Future<void> _openSubstitution(BuildContext context) async {
    final inId = event!.subInPlayerId!;
    final outId = playerId;
    final color = teamId == homeTeamId ? homeColor : awayColor;
    final minuteText = addedMinute != null && addedMinute! > 0
        ? "$minute+$addedMinute'"
        : "$minute'";
    final photos = Supabase.instance.client
        .from('players')
        .select('id, photo_url')
        .inFilter('id', [inId, outId]);
    final picked = await showAdminPopup<String>(
      context: context,
      builder: (ctx) => AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(ctx),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: photos,
          builder: (ctx, snap) {
            final photo = {
              for (final r in snap.data ?? const <Map<String, dynamic>>[])
                r['id'].toString(): (r['photo_url'] ?? '').toString(),
            };
            Widget row(String id, String name, bool isIn) {
              final c = isIn
                  ? const Color(0xFF22C55E)
                  : const Color(0xFFEF4444);
              final played = isIn
                  ? (fullTime - minute).clamp(0, fullTime)
                  : minute;
              final url = photo[id] ?? '';
              final initials = name
                  .split(RegExp(r'\s+'))
                  .where((e) => e.isNotEmpty)
                  .take(2)
                  .map((e) => e.characters.first)
                  .join()
                  .toUpperCase();
              return Material(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: AppStyle.r(14),
                child: InkWell(
                  borderRadius: AppStyle.r(14),
                  onTap: () => Navigator.pop(ctx, id),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        Container(
                          width: 58,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.13),
                            borderRadius: AppStyle.r(10),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                isIn
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                color: c,
                                size: 18,
                              ),
                              Text(
                                isIn ? 'GİRDİ' : 'ÇIKTI',
                                style: TextStyle(
                                  color: c,
                                  fontSize: 10.5,
                                  letterSpacing: 0.6,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        ClipOval(
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: url.isNotEmpty
                                ? WebSafeImage(
                                    url: url,
                                    width: 44,
                                    height: 44,
                                    fit: BoxFit.cover,
                                  )
                                : ColoredBox(
                                    color: color ?? kAdminAccent,
                                    child: Center(
                                      child: Text(
                                        initials,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.isEmpty ? '-' : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '$played dk oynadı',
                                style: const TextStyle(
                                  color: kAdminMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: kAdminMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminDialogHeader(
                  icon: Icons.swap_vert_rounded,
                  title: 'Oyuncu Değişikliği',
                  subtitle: minuteText,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                  child: Column(
                    children: [
                      row(inId, subInName, true),
                      const SizedBox(height: 8),
                      row(outId, title, false),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: Text(
                    'Kartını görmek istediğin oyuncuya dokun',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kAdminAccent, fontSize: 12),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (picked != null && context.mounted) {
      await showPlayerCard(context, playerKey: picked);
    }
  }

  /// Ortadaki dakika rozeti; maçın adamında dakika yerine yıldız. Gol
  /// dakikası yeşil zeminde beyaz, diğer olaylar beyaz zeminde koyu yazı.
  Widget _minuteBadge(String min) {
    if (pillRow) {
      // Önemli an: kesik çizgili halka (gol rozetiyle karışmasın).
      final c = keyMomentColor(moment!.typeColor);
      return DashedBorder(
        color: c,
        radius: 13,
        strokeWidth: 1.4,
        dash: 3,
        gap: 2.5,
        child: Container(
          constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: AppStyle.c(0xFF0F172A),
            shape: BoxShape.rectangle,
            borderRadius: BorderRadius.all(AppStyle.rad(13)),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              min,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: c,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      );
    }
    final goal = type == 'goal';
    final fg = goal ? Colors.white : AppStyle.c(0xFF0F172A);
    // Sabit boy: 2 haneli dakika sığar, satır genişliğine yayılmaz;
    // 60+4' gibi uzatma dakikası için biraz genişleyebilir.
    return Container(
      constraints: const BoxConstraints(minWidth: 34, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: goal ? const Color(0xFF10B981) : Colors.white,
        borderRadius: AppStyle.r(999),
      ),
      child: min.isEmpty
          ? Icon(Icons.star_rounded, size: 12, color: fg)
          // widthFactor 1: rozet yazı kadar (en az minWidth), yazı ortada.
          : Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                min,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
    );
  }

  /// Olaya uzun basınca açılan işlem popup'ı (sağ üstte X ile kapanır):
  /// golde "VAR: Gol İptali", kırmızı kartta "VAR: Kart İptali", VAR ile
  /// iptal edilmiş golde "İptali geri al"; her olayda "Sil".
  Future<void> _confirmDelete(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final session = AppSession.of(context).value;
    final who = title.isEmpty ? 'Olay' : title;
    final subject = type == 'man_of_the_match'
        ? who
        : '${minuteLabel(minute, addedMinute, fullTime: fullTime)} $who';
    // Gol iptali skor tetikleyicisi canlı DB'ye uygulanana kadar yalnız admin.
    final canVarGoal = type == 'goal' && session.isAdmin;
    final canVarCard = type == 'red_card';
    // Düzenleme: olay giriş formu kayıtlı değerlerle açılır.
    final canEdit = !system && event != null;
    final (IconData icon, String kind) = switch (type) {
      'goal' => (Icons.sports_soccer, 'Gol'),
      'goal_cancelled' => (Icons.tv_off_rounded, 'VAR ile iptal edilen gol'),
      'red_card' => (Icons.rectangle, 'Kırmızı kart'),
      'red_card_cancelled' => (
        Icons.tv_off_rounded,
        'VAR ile iptal edilen kart',
      ),
      'yellow_card' => (Icons.rectangle, 'Sarı kart'),
      'second_yellow' => (Icons.rectangle, 'Çift sarıdan ihraç'),
      'substitution' => (Icons.swap_vert_rounded, 'Oyuncu değişikliği'),
      'penalty_missed' => (Icons.sports_soccer, 'Kaçan penaltı'),
      'man_of_the_match' => (Icons.star_rounded, 'Maçın adamı'),
      _ => (Icons.event_note_rounded, 'Maç olayı'),
    };

    Widget action(
      BuildContext ctx,
      String value,
      String label,
      IconData icon,
      Color bg, {
      Color fg = Colors.white,
    }) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SizedBox(
        height: 48,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
          ),
          onPressed: () => Navigator.pop(ctx, value),
          icon: Icon(icon, size: 20),
          label: Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
        ),
      ),
    );

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: AdminDialogCloseOverlay(
          onClose: () => Navigator.pop(ctx),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: adminDialogDecoration(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminDialogHeader(icon: icon, title: subject, subtitle: kind),
                const SizedBox(height: 6),
                if (canEdit)
                  action(
                    ctx,
                    'edit',
                    'DÜZENLE',
                    Icons.edit_rounded,
                    kAdminAccent,
                  ),
                if (canVarGoal)
                  action(
                    ctx,
                    'var',
                    'VAR: GOL İPTALİ',
                    Icons.tv_off_rounded,
                    kAdminAmber,
                    fg: AppStyle.c(0xFF0F172A),
                  ),
                if (canVarCard)
                  action(
                    ctx,
                    'var',
                    'VAR: KART İPTALİ',
                    Icons.tv_off_rounded,
                    kAdminAmber,
                    fg: AppStyle.c(0xFF0F172A),
                  ),
                if (type == 'goal_cancelled')
                  action(
                    ctx,
                    'restore',
                    'İPTALİ GERİ AL',
                    Icons.undo_rounded,
                    kAdminAccent,
                  ),
                action(
                  ctx,
                  'delete',
                  'SİL',
                  Icons.delete_outline_rounded,
                  const Color(0xFFDC2626),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;

    final svc = ServiceLocator.matchService;
    try {
      switch (choice) {
        case 'var':
          final goal = type == 'goal';
          final ok = await showVarConfirmDialog(
            context,
            title: goal ? 'VAR: Gol İptali' : 'VAR: Kart İptali',
            subject: subject,
            message: goal
                ? 'Bu gol iptal edilecek. Skor güncellenir ve maçı takip '
                      'edenlere bildirim gider.'
                : 'Bu kırmızı kart iptal edilecek; karttan doğan ceza da '
                      'kaldırılır.',
          );
          if (!ok) return;
          if (goal) {
            await svc.setGoalCancelled(eventId, cancelled: true);
          } else {
            await svc.cancelRedCard(eventId);
          }
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                goal
                    ? 'Gol VAR kararıyla iptal edildi.'
                    : 'Kart VAR kararıyla iptal edildi.',
              ),
            ),
          );
        case 'edit':
          await showDialog<void>(
            context: context,
            builder: (_) => AdminMatchEventScreen(match: match, event: event),
          );
        case 'restore':
          await svc.setGoalCancelled(eventId, cancelled: false);
          messenger.showSnackBar(
            const SnackBar(content: Text('Gol yeniden geçerli.')),
          );
        case 'delete':
          final ok = await showAdminConfirmDialog(
            context: context,
            title: 'Olayı sil',
            message: '$subject kaydı silinsin mi?',
          );
          if (!ok) return;
          await svc.deleteMatchEvent(eventId);
          messenger.showSnackBar(
            const SnackBar(content: Text('Olay silindi.')),
          );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
      );
    }
  }
}

/// Maç başlığının zemini: sol kenar ev sahibi, sağ kenar deplasman rengi,
/// ortaya doğru koyu zemine geçer. Üstte silik saha çizgileri, okunurluk için
/// koyu perde ve altta iki takımın diğer renklerinden ince şerit.
class _MatchHeaderPainter extends CustomPainter {
  const _MatchHeaderPainter(this.sides);

  final MatchSideColors sides;

  static const _stripe = 4.0;
  static Color get _dark => AppStyle.c(0xFF0F172A);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height - _stripe;
    final rect = Rect.fromLTWH(0, 0, w, h);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          // Hafif eğik geçiş (yaklaşık 15°).
          begin: const Alignment(-1, -0.27),
          end: const Alignment(1, 0.27),
          colors: [
            sides.home,
            Color.lerp(sides.home, _dark, 0.55)!,
            _dark,
            Color.lerp(sides.away, _dark, 0.55)!,
            sides.away,
          ],
          stops: const [0.0, 0.3, 0.5, 0.7, 1.0],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.35),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.35),
          ],
          stops: const [0.0, 0.4, 1.0],
        ).createShader(rect),
    );

    // Saha çizgileri kaldırıldı: bantta yazı ve logoların arkasından
    // geçiyordu.

    canvas.drawRect(
      Rect.fromLTWH(0, h, w / 2, _stripe),
      Paint()..color = sides.homeStripe,
    );
    canvas.drawRect(
      Rect.fromLTWH(w / 2, h, w / 2, _stripe),
      Paint()..color = sides.awayStripe,
    );
  }

  @override
  bool shouldRepaint(_MatchHeaderPainter old) => old.sides != sides;
}

/// Esame veya diziliş afişini hazırlayıp önizleme/paylaşım popup'ını açar.
/// [kind] verilmezse ('Esame' / 'Diziliş') kullanıcıya sorulur.
/// Kadro / Diziliş afiş tasarımları (Yönetim Paneli › Afiş Yönetimi ›
/// Kadro / Diziliş kategorisi; anahtarlar enum adları).
enum LineupPosterDesign {
  duoList('İki Takım · Liste', 'İki takımın ilk 11\'i karşılıklı'),
  duoPitch('İki Takım · Saha', 'İki takım aynı sahada'),
  list('Esame', 'Takımın ilk 11\'i ve yedekleri'),
  pitch('Diziliş', 'Takımın ilk 11\'i sahada'),
  split('Kadro + Saha', 'Solda ilk 11, sağda saha'),
  bigList('Büyük Liste', 'Büyük satırlı ilk 11');

  const LineupPosterDesign(this.label, this.hint);

  final String label;
  final String hint;

  bool get duo => this == duoList || this == duoPitch;

  /// Yeni tek takım tasarımları: yalnız tek takım penceresinde, sunucu
  /// anahtarıyla (lineup_posters_v2_enabled; admin her zaman).
  bool get v2 => this == split || this == bigList;
}

Future<void> shareLineupPoster(
  BuildContext context, {
  required MatchModel match,
  required String homeName,
  required String awayName,
  required String teamId,
  String? kind,
  bool singleTeam = false,
  bool bothTeams = false,
}) async {
  // Tek takımın görünümünden (takım sekmesi): yalnız o takımın Diziliş ve
  // Esame afişleri; iki takımlı ve turnuva tasarımları VS görünümünde.
  bool v2Visible() {
    try {
      if (AppSession.of(context).value.isAdmin) return true;
    } catch (_) {}
    return AppSettings.lineupPostersV2Enabled.value;
  }

  final single = singleTeam
      ? [
          LineupPosterDesign.pitch.name,
          LineupPosterDesign.list.name,
          if (v2Visible()) ...[
            LineupPosterDesign.split.name,
            LineupPosterDesign.bigList.name,
          ],
        ]
      : null;
  // Diziliş sekmesinden saha, Esame'den liste tasarımları; turnuvanın
  // kategori seçimi (açık tasarımlar, varsayılan) uygulanır.
  final all = switch (kind) {
    'Diziliş' => const [LineupPosterDesign.duoPitch, LineupPosterDesign.pitch],
    'Esame' => const [LineupPosterDesign.duoList, LineupPosterDesign.list],
    _ => [
      for (final d in LineupPosterDesign.values)
        if (!d.v2) d,
    ],
  };
  // Turnuva tasarımı (seçiliyse) iki takımlı afiş olarak listede.
  final opts = single == null || bothTeams
      ? await PosterChoices.load(match.leagueId, PosterCategory.lineup, [
          for (final d in all) d.name,
        ])
      : null;
  if (!context.mounted) return;
  final tpl = opts?.template;
  // Rakibin ilk 11'i eksikse iki takımlı tasarımlar (turnuva tasarımı dahil)
  // sunulmaz: seçili takımın 11'i tamsa kendi afişi her zaman alınabilir.
  // Turnuvada yalnız iki takımlı tasarım açıksa tek takım tasarımına düşülür.
  bool isDuo(String k) =>
      k == PosterChoices.tplKey || LineupPosterDesign.values.byName(k).duo;
  // İki takımın göründüğü VS'den: turnuvanın kategori seçiminden bağımsız
  // iki takımlı afişlerin hepsi (turnuva tasarımı varsa başta).
  var keys = bothTeams
      ? [
          if (tpl != null) PosterChoices.tplKey,
          LineupPosterDesign.duoList.name,
          LineupPosterDesign.duoPitch.name,
        ]
      : single ?? opts!.keys;
  if (!bothTeams && keys.any(isDuo)) {
    final opponentId = teamId == match.homeTeamId
        ? match.awayTeamId
        : match.homeTeamId;
    if (!await _startersComplete(match, opponentId)) {
      keys = keys.where((k) => !isDuo(k)).toList();
      if (keys.isEmpty) {
        keys = [
          for (final d in all)
            if (!d.duo) d.name,
        ];
      }
    }
    if (!context.mounted) return;
  }
  final String? key = keys.length == 1
      ? keys.first
      : await showAdminOptionPicker<String>(
          context: context,
          title: 'Kadroyu Paylaş',
          items: keys,
          labelBuilder: (k) => k == PosterChoices.tplKey
              ? '${tpl?.name ?? 'Turnuva'} (İki takım, turnuva tasarımı)'
              : () {
                  final d = LineupPosterDesign.values.byName(k);
                  return '${d.label} (${d.hint})';
                }(),
          emptyText: '',
        );
  if (key == null || !context.mounted) return;
  final useTpl = key == PosterChoices.tplKey && tpl != null;
  final design = useTpl
      ? LineupPosterDesign.duoList
      : LineupPosterDesign.values.byName(key);
  await PitchTokenStylePref.load();
  if (!context.mounted) return;
  // Profil görünümünde dekupesi olan oyuncu afişte de dekupe çıkar.
  final useCutouts =
      !design.duo &&
      PitchTokenStylePref.notifier.value == PitchTokenStyle.photo &&
      PhotoCutouts.visible(context);
  if (useCutouts) await PhotoCutouts.ensureLoaded();
  if (!context.mounted) return;
  final cutouts = useCutouts
      ? PhotoCutouts.map.value
      : const <String, String>{};
  final messenger = ScaffoldMessenger.of(context);

  final LineupPosterData data;
  DuoLineupData? duo;
  if (design.duo) {
    final home = await _lineupPosterData(
      match: match,
      homeName: homeName,
      awayName: awayName,
      teamId: match.homeTeamId,
      cutouts: cutouts,
      messenger: messenger,
    );
    if (home == null) return;
    final away = await _lineupPosterData(
      match: match,
      homeName: homeName,
      awayName: awayName,
      teamId: match.awayTeamId,
      cutouts: cutouts,
      messenger: messenger,
    );
    if (away == null) return;
    data = home.$1;
    duo = DuoLineupData(home: home.$1, away: away.$1, seasonName: home.$2);
  } else {
    final one = await _lineupPosterData(
      match: match,
      homeName: homeName,
      awayName: awayName,
      teamId: teamId,
      cutouts: cutouts,
      messenger: messenger,
    );
    if (one == null) return;
    data = one.$1;
  }
  if (!context.mounted) return;
  final slug = duo == null
      ? data.teamName.replaceAll(RegExp(r'\s+'), '_')
      : '${duo.home.teamName}_${duo.away.teamName}'.replaceAll(
          RegExp(r'\s+'),
          '_',
        );
  final pair = duo;
  await showPosterPreview(
    context: context,
    fileName: switch (design) {
      LineupPosterDesign.list => 'esame_$slug',
      LineupPosterDesign.pitch => 'dizilis_$slug',
      LineupPosterDesign.split || LineupPosterDesign.bigList => 'kadro_$slug',
      _ => 'kadrolar_$slug',
    },
    formats: pair == null
        ? const [PosterFormat.story]
        : const [PosterFormat.post, PosterFormat.story],
    imageUrls: [
      data.teamLogo,
      data.opponentLogo,
      data.leagueLogo,
      if (design == LineupPosterDesign.pitch)
        for (final pl in data.starters)
          if ((pl.cutoutUrl ?? '').isNotEmpty) pl.cutoutUrl!,
    ],
    leagueId: match.leagueId,
    poster: switch (design) {
      _ when useTpl => TemplatePoster(
        template: tpl,
        layout: 'lineup',
        data: _lineupTemplateData(pair!),
      ),
      LineupPosterDesign.list => LineupListPoster(data: data),
      LineupPosterDesign.pitch => LineupPitchPoster(data: data),
      LineupPosterDesign.split => LineupSplitPoster(data: data),
      LineupPosterDesign.bigList => LineupBigListPoster(data: data),
      LineupPosterDesign.duoList => DuoMirrorPoster(data: pair!),
      LineupPosterDesign.duoPitch => DuoPitchPoster(data: pair!),
    },
  );
}

/// İki takımlı kadro afişinin turnuva tasarımı verisi: takımlar, ilk 11'ler
/// (numara + ad), maç bilgisi.
TemplateData _lineupTemplateData(DuoLineupData duo) {
  final h = duo.home, a = duo.away;
  List<TplRow> rows(LineupPosterData t) => [
    for (final p in t.starters)
      TplRow(
        mark: p.number ?? '',
        title: [
          p.firstName,
          p.lastName,
        ].where((e) => e.trim().isNotEmpty).join(' '),
        value: p.isCaptain ? 'K' : '',
      ),
  ];
  return TemplateData(
    leagueName: h.leagueName,
    leagueLogo: h.leagueLogo,
    title: 'MAÇ KADROLARI',
    subtitle: posterSubtitle(
      season: duo.seasonName,
      week: h.week,
      cupName: h.cupName,
      cupRound: h.cupRound,
    ),
    match: MatchCrossData(
      leagueName: h.leagueName,
      leagueLogo: h.leagueLogo,
      subtitle: '',
      dateText: posterDate(h.matchDate),
      pitchText: h.pitchName,
      home: PosterTeam(name: h.teamName, logo: h.teamLogo),
      away: PosterTeam(name: a.teamName, logo: a.teamLogo),
      time: h.timeText,
    ),
    rows: rows(h),
    rowsAway: rows(a),
  );
}

/// Takımın bu maçtaki ilk 11'i (sezonun ilk oyuncu sayısı) tam mı; sunucudan
/// taze okunur. Okunamazsa `true`: afiş verisi hazırlanırken yine denetlenir.
Future<bool> _startersComplete(MatchModel m, String teamId) async {
  try {
    final db = Supabase.instance.client;
    final res = await Future.wait<List<dynamic>>([
      db
          .from('match_rosters')
          .select('id')
          .eq('match_id', m.id)
          .eq('team_id', teamId)
          .eq('is_starting', true),
      db.from('seasons').select('starting_player_count').eq('id', m.seasonId),
    ]);
    final season = res[1];
    final need = season.isEmpty
        ? 11
        : ((season.first as Map)['starting_player_count'] as num?)?.toInt() ??
              11;
    return res[0].length >= need;
  } catch (_) {
    return true;
  }
}

/// Bir takımın maç kadrosu afiş verisi ve sezon adı; kadro eksikse ya da
/// okunamazsa uyarı gösterip null.
Future<(LineupPosterData, String)?> _lineupPosterData({
  required MatchModel match,
  required String homeName,
  required String awayName,
  required String teamId,
  required Map<String, String> cutouts,
  required ScaffoldMessengerState messenger,
}) async {
  final m = match;
  final isHome = teamId == m.homeTeamId;
  final opponentId = isHome ? m.awayTeamId : m.homeTeamId;

  final LineupPosterData data;
  var seasonName = '';
  try {
    final db = Supabase.instance.client;
    final results = await Future.wait([
      ServiceLocator.teamService
          .watchPlayers(teamId: teamId, tournamentId: m.seasonId, matchId: m.id)
          .first,
      ServiceLocator.matchService.watchMatchRosters(m.id, teamId).first,
      db
          .from('teams')
          .select('id, name, logo_url, first_color, second_color, jersey_style')
          .inFilter('id', [teamId, opponentId]),
      db.from('leagues').select('name, logo_url').eq('id', m.leagueId),
      db
          .from('seasons')
          .select('name, starting_player_count')
          .eq('id', m.seasonId),
    ]);
    final players = {for (final p in results[0] as List<PlayerModel>) p.id: p};
    final rosters = results[1] as List<MatchRosterModel>;
    final teams = {
      for (final r in results[2] as List) (r as Map)['id'].toString(): r,
    };
    final leagueRows = results[3] as List;
    final league = leagueRows.isEmpty ? null : leagueRows.first as Map;

    final seasonRows = results[4] as List;
    if (seasonRows.isNotEmpty) {
      seasonName = ((seasonRows.first as Map)['name'] ?? '').toString().trim();
    }
    final need = seasonRows.isEmpty
        ? 11
        : ((seasonRows.first as Map)['starting_player_count'] as num?)
                  ?.toInt() ??
              11;

    // Eksik kadronun afişi çıkmaz (Kadro ve Diziliş sekmesi aynı kural).
    final starters = rosters.where((r) => r.isStarting).toList();
    if (starters.length < need) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${shortTeamName(isHome ? homeName : awayName)} esamesi eksik: '
            'ilk $need oyuncunun tamamı seçilmeli '
            '(şu an ${starters.length} / $need).',
          ),
        ),
      );
      return null;
    }
    String jersey(MatchRosterModel r) =>
        (r.jerseyNumber ?? players[r.playerId]?.number ?? '').trim();
    PosterPlayer toPoster(MatchRosterModel r) => PosterPlayer.fromFullName(
      players[r.playerId]?.name ?? '-',
      number: jersey(r),
      isCaptain: r.isCaptain,
      cutoutUrl: cutouts[(players[r.playerId]?.photoUrl ?? '').trim()],
    );
    final byId = {for (final r in rosters) r.playerId: r};
    final layout = formationLinesFor(
      starters: starters,
      players: players,
      formation: isHome ? m.homeFormation : m.awayFormation,
    );
    final subs = rosters.where((r) => !r.isStarting).toList()
      ..sort(
        (a, b) => _jerseyValue(jersey(a)).compareTo(_jerseyValue(jersey(b))),
      );
    final team = teams[teamId];
    final opp = teams[opponentId];
    data = LineupPosterData(
      // Maç detayı bandındaki kısa ad ("Masterler" vb. olmadan).
      teamName: shortTeamName(isHome ? homeName : awayName),
      teamLogo: (team?['logo_url'] ?? '').toString().trim(),
      opponentName: shortTeamName(isHome ? awayName : homeName),
      opponentLogo: (opp?['logo_url'] ?? '').toString().trim(),
      isHome: isHome,
      leagueName: (league?['name'] ?? '').toString(),
      leagueLogo: (league?['logo_url'] ?? '').toString().trim(),
      week: m.week,
      cupName: m.cupName,
      cupRound: m.cupRound,
      matchDate: m.matchDate ?? '',
      timeText: (m.matchTime ?? '').trim(),
      pitchName: (m.pitchName ?? '').trim(),
      palette: TeamPalette.of(
        team?['first_color']?.toString(),
        team?['second_color']?.toString(),
      ),
      formation: layout?.formation ?? '',
      lines: [
        for (final line in layout?.lines ?? const <List<String>>[])
          [
            for (final id in line)
              if (byId[id] != null) toPoster(byId[id]!),
          ],
      ],
      subs: [for (final r in subs) toPoster(r)],
      tokenStyle: PitchTokenStylePref.notifier.value,
      jerseyPattern: jerseyPatternOf(team?['jersey_style']?.toString()),
      opponentPalette: opp == null
          ? null
          : TeamPalette.of(
              opp['first_color']?.toString(),
              opp['second_color']?.toString(),
            ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Kadro bilgisi okunamadı: $e')),
    );
    return null;
  }
  return (data, seasonName);
}

/// Sekme: üstte ikon, altında kısa ad; [live] ise ikonun köşesinde yanıp
/// sönen kırmızı nokta.
class _IconTab extends StatelessWidget {
  const _IconTab({required this.icon, required this.label, this.live = false});

  final IconData icon;
  final String label;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 42,
      iconMargin: const EdgeInsets.only(bottom: 1),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(icon, size: 17),
          if (live) const Positioned(top: -2, right: -6, child: _LiveDot()),
        ],
      ),
      text: label,
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot({this.size = 8});

  final double size;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.25, end: 1).animate(_blink),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444),
          shape: BoxShape.circle,
          border: Border.all(color: AppStyle.c(0xFF111A2E), width: 1.5),
        ),
      ),
    );
  }
}

/// Olay ekle: puana etki eden anlar. [teamId] verilirse (canlı maçta alttaki
/// takım butonu) futbolcu listesi yalnız o takımdan.
Future<void> openMatchMoments(
  BuildContext context, {
  required MatchModel match,
  required MatchInsights insights,
  required String homeName,
  required String awayName,
  String? teamId,
  String? playerId,
}) async {
  final m = match;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final client = Supabase.instance.client;
    final rows = await client
        .from('match_rosters')
        .select(
          'player_id, team_id, jersey_number, is_starting, pos_x, '
          'players(name, surname, main_position, sub_position)',
        )
        .eq('match_id', m.id);
    // O an sahadakiler (olay kuralıyla aynı veritabanı hesabı).
    final pitch = <String>{};
    for (final t in [m.homeTeamId, m.awayTeamId]) {
      try {
        final ids = await client.rpc(
          'match_on_pitch_at',
          params: {'p_match_id': m.id, 'p_team_id': t, 'p_minute': null},
        );
        if (ids is List) pitch.addAll(ids.map((e) => '$e'));
      } catch (_) {}
    }
    int lineOf(Map r) {
      final p = r['players'];
      if (p is! Map) return -1;
      final a = '${p['main_position'] ?? ''}'.trim();
      final b = '${p['sub_position'] ?? ''}'.trim();
      if (a.isEmpty && b.isEmpty) return -1;
      return positionLineOf(a, b);
    }

    // Sahadaki kaleci: mevkisi kaleci olan; yoksa esamede kaleci olarak
    // seçilen (pos_x = 0) ve hâlâ sahada olan.
    final keepers = <String>{};
    for (final t in [m.homeTeamId, m.awayTeamId]) {
      final team = rows.where(
        (r) => '${r['team_id']}' == t && pitch.contains('${r['player_id']}'),
      );
      final byPos = team.where((r) => lineOf(r) == 0).toList();
      final pick = byPos.length == 1
          ? byPos
          : team.where((r) => r['pos_x'] == 0).toList();
      if (pick.length == 1) keepers.add('${pick.first['player_id']}');
    }
    String name(Map r) {
      final p = r['players'];
      if (p is! Map) return '-';
      return '${p['name'] ?? ''} ${p['surname'] ?? ''}'.trim();
    }

    final players =
        [
          for (final r in rows)
            MomentPlayer(
              id: '${r['player_id']}',
              name: name(r),
              number: '${r['jersey_number'] ?? ''}',
              teamId: '${r['team_id']}',
              teamName: shortTeamName(
                r['team_id'] == m.homeTeamId ? homeName : awayName,
              ),
              line: keepers.contains('${r['player_id']}') ? 0 : lineOf(r),
              onPitch: pitch.isEmpty || pitch.contains('${r['player_id']}'),
              keeper: keepers.contains('${r['player_id']}'),
            ),
        ]..sort((a, b) {
          final t = (a.teamId == m.homeTeamId ? 0 : 1).compareTo(
            b.teamId == m.homeTeamId ? 0 : 1,
          );
          return t != 0
              ? t
              : _jerseyValue(a.number).compareTo(_jerseyValue(b.number));
        });
    if (!context.mounted) return;
    if (players.every((p) => teamId != null && p.teamId != teamId)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Önce esame (kadro) girilmeli.')),
      );
      return;
    }
    final live = MatchClock.liveMinuteParts(m);
    await showMomentSheet(
      context: context,
      match: m,
      insights: insights,
      players: players,
      minute: live?.minute,
      teamId: teamId,
      playerId: playerId,
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Kadro okunamadı: $e')));
  }
}

Future<(List<PosterScorer>, List<PosterScorer>)> _posterScorers(MatchModel m) =>
    posterScorers(
      matchId: m.id,
      seasonId: m.seasonId,
      homeTeamId: m.homeTeamId,
    );

Color? _posterHex(Object? v) {
  final s = (v ?? '').toString().trim().replaceFirst('#', '');
  if (s.length != 6) return null;
  final n = int.tryParse(s, radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// Maç öncesi iki fotoğraflı afişlerin hazır fotoğrafları. Takım
/// fotoğrafları maç tarihine göre en yeniden eskiye; tekli fotoğraflarda
/// önce takım sorumlusu, sonra fotoğrafı olan aktif oyuncular (fotoğraf
/// izni olmayanın fotoğrafı zaten boştur).
Future<MatchDuoChoices> _matchDuoChoices(MatchModel m) async {
  final db = Supabase.instance.client;
  final ids = [m.homeTeamId, m.awayTeamId];
  final team = {for (final id in ids) id: <(String, String, DuoPhotoChoice)>[]};
  final solo = {for (final id in ids) id: <DuoPhotoChoice>[]};
  final people = {for (final id in ids) id: <DuoPhotoChoice>[]};
  KapismaData? kapisma;
  await Future.wait([
    () async {
      kapisma = await KapismaService.load(
        matchId: m.id,
        seasonId: m.seasonId,
        homeTeamId: m.homeTeamId,
        awayTeamId: m.awayTeamId,
      );
    }(),
    () async {
      try {
        final rows = await db
            .from('match_media')
            .select('url, team_id, created_at, matches(match_date)')
            .inFilter('team_id', ids)
            .eq('media_type', 'Takım Fotosu');
        for (final r in rows) {
          final url = (r['url'] ?? '').toString().trim();
          final tid = (r['team_id'] ?? '').toString();
          if (url.isEmpty || !team.containsKey(tid)) continue;
          final match = r['matches'] is Map ? r['matches'] as Map : const {};
          final day = (match['match_date'] ?? '').toString();
          final d = DateTime.tryParse(day);
          team[tid]!.add((
            day,
            (r['created_at'] ?? '').toString(),
            DuoPhotoChoice(
              url,
              label: d == null ? '' : DateFormat('d MMM', 'tr_TR').format(d),
            ),
          ));
        }
      } catch (_) {
        // Takım fotoğrafları gelmezse telefondan seçilir.
      }
    }(),
    () async {
      try {
        final rows = await db.rpc(
          'match_poster_managers',
          params: {'p_season_id': m.seasonId, 'p_team_ids': ids},
        );
        for (final r in rows as List) {
          final tid = (r['team_id'] ?? '').toString();
          final photo = (r['photo_url'] ?? '').toString().trim();
          if (photo.isEmpty || !solo.containsKey(tid)) continue;
          solo[tid]!.add(
            DuoPhotoChoice(
              SupabaseImageUploadService.hdUrl(photo),
              label: (r['name'] ?? '').toString(),
            ),
          );
        }
      } catch (_) {
        // Sorumlu fotoğrafı yoksa oyuncular.
      }
    }(),
    () async {
      try {
        final rows = await db
            .from('season_team_players')
            .select('team_id, players(name, surname, photo_url)')
            .eq('season_id', m.seasonId)
            .eq('is_active', true)
            .inFilter('team_id', ids);
        for (final r in rows) {
          final tid = (r['team_id'] ?? '').toString();
          final p = r['players'] is Map ? r['players'] as Map : const {};
          final photo = (p['photo_url'] ?? '').toString().trim();
          if (photo.isEmpty || !people.containsKey(tid)) continue;
          people[tid]!.add(
            DuoPhotoChoice(
              SupabaseImageUploadService.hdUrl(photo),
              label: '${p['name'] ?? ''} ${p['surname'] ?? ''}'.trim(),
            ),
          );
        }
      } catch (_) {
        // Oyuncu fotoğrafları gelmezse telefondan seçilir.
      }
    }(),
  ]);
  List<DuoPhotoChoice> teamOf(String id) {
    final list = team[id]!
      ..sort((a, b) {
        final c = b.$1.compareTo(a.$1);
        return c != 0 ? c : b.$2.compareTo(a.$2);
      });
    final seen = <String>{};
    return [
      for (final e in list)
        if (seen.add(e.$3.url)) e.$3,
    ];
  }

  List<DuoPhotoChoice> soloOf(String id) {
    final list = people[id]!..sort((a, b) => a.label.compareTo(b.label));
    final seen = <String>{};
    return [
      for (final c in [...solo[id]!, ...list])
        if (seen.add(c.url)) c,
    ];
  }

  return MatchDuoChoices(
    teamHome: teamOf(m.homeTeamId),
    teamAway: teamOf(m.awayTeamId),
    soloHome: soloOf(m.homeTeamId),
    soloAway: soloOf(m.awayTeamId),
    kapisma: kapisma,
    seasonId: m.seasonId,
    homeTeamId: m.homeTeamId,
    awayTeamId: m.awayTeamId,
  );
}

/// Maç afişi / sonuç afişi paylaşımı (maç detayı ve Yönetim Paneli).
Future<void> shareMatchPoster(
  BuildContext context, {
  required MatchModel m,
  required String homeName,
  required String awayName,
  required String homeLogo,
  required String awayLogo,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  String leagueName = '', leagueLogo = '', groupName = '', seasonName = '';
  Color? themePrimary, themeSecondary;
  var homeScorers = <PosterScorer>[], awayScorers = <PosterScorer>[];
  var pitchName = (m.pitchName ?? '').trim();
  try {
    final db = Supabase.instance.client;
    final league = await db
        .from('leagues')
        .select('name, logo_url, theme_primary, theme_secondary')
        .eq('id', m.leagueId)
        .maybeSingle();
    leagueName = (league?['name'] ?? '').toString().trim();
    leagueLogo = (league?['logo_url'] ?? '').toString().trim();
    themePrimary = _posterHex(league?['theme_primary']);
    themeSecondary = _posterHex(league?['theme_secondary']);
    final season = await db
        .from('seasons')
        .select('name')
        .eq('id', m.seasonId)
        .maybeSingle();
    seasonName = (season?['name'] ?? '').toString().trim();
    if (m.status == MatchStatus.finished) {
      (homeScorers, awayScorers) = await _posterScorers(m);
    }
    final gid = (m.groupId ?? '').trim();
    if (gid.isNotEmpty) {
      // Tek gruplu sezonda grup adı turnuva adıyla aynı; başlıkta tekrar
      // etmesin.
      final groups = await db
          .from('groups')
          .select('id, name')
          .eq('season_id', m.seasonId);
      if (groups.length > 1) {
        for (final g in groups) {
          if (g['id'] == gid) groupName = (g['name'] ?? '').toString().trim();
        }
      }
    }
    final pid = (m.pitchId ?? '').trim();
    if (pitchName.isEmpty && pid.isNotEmpty) {
      final pitch = await db
          .from('pitches')
          .select('name')
          .eq('id', pid)
          .maybeSingle();
      pitchName = (pitch?['name'] ?? '').toString().trim();
    }
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Maç bilgisi okunamadı: $e')),
    );
    return;
  }
  if (!context.mounted) return;

  final date = DateTime.tryParse((m.matchDate ?? '').trim());
  final rawTime = (m.matchTime ?? '').trim();
  final slug = '${homeName}_$awayName'.replaceAll(RegExp(r'\s+'), '_');
  final finished = m.status == MatchStatus.finished;
  // Eleme maçında Maç Sonucu afişinin alt satırı kupa adı ("Şampiyonluk
  // Kupası"); tur adı kırmızı bantta hafta yerine.
  final cupLine = posterCupTitle(cupName: m.cupName, cupRound: m.cupRound);
  // Çapraz tek maç afişi (Haftanın Maçları çerçevesi): admin ya da sunucu
  // anahtarı açık. Kapalıyken eski afişler aynen.
  final crossOn =
      AppSession.of(context).value.isAdmin ||
      AppSettings.matchCrossPosterEnabled.value;
  MatchCrossData? crossData;
  if (crossOn) {
    warmStandingsPosterFonts();
    final t = rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime;
    crossData = MatchCrossData(
      leagueName: leagueName,
      leagueLogo: leagueLogo,
      // Eleme maçında "Şampiyonluk Kupası · 1. Tur" (sezon/grup yazılmaz).
      subtitle: posterSubtitle(
        season: seasonName,
        group: groupName,
        week: m.week,
        cupName: m.cupName,
        cupRound: m.cupRound,
      ),
      dateText: date == null
          ? ''
          : DateFormat('d MMMM EEEE', 'tr_TR').format(date),
      pitchText: pitchName,
      home: PosterTeam(name: homeName, logo: homeLogo),
      away: PosterTeam(name: awayName, logo: awayLogo),
      time: t.isEmpty ? '--.--' : t.replaceAll(':', '.'),
      score: finished ? '${m.homeScore} - ${m.awayScore}' : null,
      homeScorers: homeScorers,
      awayScorers: awayScorers,
      primary: themePrimary,
      secondary: themeSecondary,
      week: m.week,
      cupName: m.cupName,
      cupRound: m.cupRound,
      homeScore: finished ? m.homeScore : null,
      awayScore: finished ? m.awayScore : null,
    );
  }
  if (finished && crossData != null) {
    final data = crossData;
    var sponsors = const <Sponsor>[];
    final photos = <String>[];
    var caption = '';
    final db = Supabase.instance.client;
    await Future.wait([
      () async {
        try {
          sponsors =
              (await SponsorFeed.cached(m.leagueId) ??
                      await SponsorFeed.fetch(m.leagueId))
                  .sponsors;
        } catch (_) {
          // Okunamazsa afiş sponsorsuz.
        }
      }(),
      // Maçın fotoğrafları (link türleri hariç): fotoğraflı tasarımların
      // zemini ve Instagram gönderisinin diğer görselleri.
      () async {
        try {
          final rows = await db
              .from('match_media')
              .select('url, media_type')
              .eq('match_id', m.id)
              .order('created_at');
          for (final r in rows) {
            final type = (r['media_type'] ?? '').toString();
            final url = (r['url'] ?? '').toString().trim();
            if (url.isEmpty ||
                type == kMediaLiveLink ||
                type == kMediaAlbumLink ||
                type == kMediaVideoLink ||
                photos.contains(url)) {
              continue;
            }
            photos.add(url);
          }
        } catch (_) {
          // Fotoğraflar gelmezse fotoğraflı tasarım varsayılan zeminle.
        }
      }(),
      // Gönderi açıklaması: maç sonu haberi (başlık + metin).
      () async {
        try {
          final n = await db
              .from('news')
              .select('headline, article, content')
              .eq('match_id', m.id)
              .eq('auto_kind', 'match_result')
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          if (n != null) {
            final head = (n['headline'] ?? '').toString().trim();
            final body =
                ((n['article'] ?? '').toString().trim().isNotEmpty
                        ? n['article']
                        : n['content'] ?? '')
                    .toString()
                    .trim();
            caption = [head, body].where((e) => e.isNotEmpty).join('\n\n');
          }
        } catch (_) {
          // Haber yoksa skor satırı.
        }
      }(),
    ]);
    if (caption.isEmpty) {
      caption =
          '$homeName ${m.homeScore}-${m.awayScore} $awayName'
          '${leagueName.isEmpty ? '' : '\n$leagueName'}';
    }
    // Turnuvanın seçtiği afiş tasarımı (varsa listede ilk ve seçili).
    final (tpl, prefs) = await (
      PosterTemplates.forCategory(m.leagueId, PosterCategory.matchResult),
      PosterDesignPrefs.of(m.leagueId, PosterCategory.matchResult),
    ).wait;
    if (!context.mounted) return;
    await showMatchResultShare(
      context: context,
      data: data,
      prefs: prefs,
      template: tpl == null
          ? null
          : (sp) =>
                TemplateMatchPoster(template: tpl, data: data.withSponsors(sp)),
      templateName: tpl?.name ?? '',
      sponsors: sponsors,
      photos: photos,
      caption: caption,
      fileSlug: slug,
      leagueId: m.leagueId,
      imageUrls: [leagueLogo, homeLogo, awayLogo],
      classic: (sp) => MatchResultPoster(
        sponsors: sp,
        leagueName: leagueName,
        leagueLogo: leagueLogo,
        subtitle: cupLine.isNotEmpty
            ? cupLine
            : [groupName, seasonName].where((e) => e.isNotEmpty).join(' · '),
        week: m.week,
        cupRound: m.cupRound,
        homeName: homeName,
        homeLogo: homeLogo,
        awayName: awayName,
        awayLogo: awayLogo,
        homeScore: m.homeScore,
        awayScore: m.awayScore,
        homeScorers: homeScorers,
        awayScorers: awayScorers,
      ),
    );
    return;
  }
  if (finished) {
    await showPosterPreview(
      context: context,
      title: 'Maç Sonucunu Paylaş',
      fileName: 'mac_sonucu_$slug',
      imageUrls: [leagueLogo, homeLogo, awayLogo],
      leagueId: m.leagueId,
      kind: PosterKind.match,
      formats: const [PosterFormat.post, PosterFormat.story],
      scorersOption: true,
      poster: MatchResultPoster(
        leagueName: leagueName,
        leagueLogo: leagueLogo,
        subtitle: cupLine.isNotEmpty
            ? cupLine
            : [groupName, seasonName].where((e) => e.isNotEmpty).join(' · '),
        week: m.week,
        cupRound: m.cupRound,
        homeName: homeName,
        homeLogo: homeLogo,
        awayName: awayName,
        awayLogo: awayLogo,
        homeScore: m.homeScore,
        awayScore: m.awayScore,
        homeScorers: homeScorers,
        awayScorers: awayScorers,
      ),
    );
    return;
  }
  final dayName = date == null ? '' : DateFormat('EEEE', 'tr_TR').format(date);
  final dateText = date == null
      ? ''
      : DateFormat('dd.MM.yyyy', 'tr_TR').format(date);
  final timeText = rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime;
  final session = AppSession.of(context).value;
  final designs =
      session.isAdmin || AppSettings.matchPosterDesignsEnabled.value;
  // Takım afişleri için renkler ve forma deseni.
  final kits = <String, Map<String, dynamic>>{};
  if (designs) {
    try {
      final rows = await Supabase.instance.client
          .from('teams')
          .select('id, first_color, second_color, jersey_style')
          .inFilter('id', [m.homeTeamId, m.awayTeamId]);
      for (final r in rows) {
        kits[r['id'].toString()] = Map<String, dynamic>.from(r);
      }
    } catch (_) {
      // Renkler okunamazsa varsayılan renklerle çizilir.
    }
    if (!context.mounted) return;
  }
  // Sorumlular afişi: sunucudaki anahtarla açılır (kapalıyken kimse
  // görmez, admin dahil).
  final managersOn = designs && AppSettings.matchPosterManagersEnabled.value;
  // Turnuvanın sponsorları (Sorumlular dışındaki tasarımlarda beyaz bant;
  // anahtar kapalıyken yalnız admin).
  var sponsors = const <Sponsor>[];
  if (designs &&
      (session.isAdmin || AppSettings.matchPosterSponsorsEnabled.value)) {
    // Cihazdaki son liste (ana sayfa şeridi günceller); yoksa sunucudan.
    try {
      sponsors =
          (await SponsorFeed.cached(m.leagueId) ??
                  await SponsorFeed.fetch(m.leagueId))
              .sponsors;
    } catch (_) {
      // Okunamazsa afiş sponsorsuz.
    }
    if (!context.mounted) return;
  }
  final managers = <String, PosterManager>{};
  if (managersOn) {
    try {
      final rows = await Supabase.instance.client.rpc(
        'match_poster_managers',
        params: {
          'p_season_id': m.seasonId,
          'p_team_ids': [m.homeTeamId, m.awayTeamId],
        },
      );
      for (final r in rows as List) {
        managers[r['team_id'].toString()] = PosterManager(
          name: (r['name'] ?? '').toString(),
          photo: (r['photo_url'] ?? '').toString(),
        );
      }
    } catch (_) {
      // Okunamazsa afiş armalarla çizilir.
    }
    if (!context.mounted) return;
  }
  // Yeni pencerede iki fotoğraflı tasarımların hazır fotoğrafları: takım
  // fotoğrafları (en yeni maçınki başta) ve tekli (sorumlu + fotoğraflı
  // oyuncular).
  MatchDuoChoices? duo;
  if (crossOn && designs) {
    duo = await _matchDuoChoices(m);
    if (!context.mounted) return;
  }
  PosterSide side(String id, String name, String logo) => PosterSide.of(
    id: id,
    name: name,
    logo: logo,
    firstHex: kits[id]?['first_color']?.toString(),
    secondHex: kits[id]?['second_color']?.toString(),
    jerseyStyle: kits[id]?['jersey_style']?.toString(),
  );
  final (tpl, prefs) = await (
    crossData == null
        ? Future<PosterTemplate?>.value()
        : PosterTemplates.forCategory(m.leagueId, PosterCategory.matchDay),
    PosterDesignPrefs.of(m.leagueId, PosterCategory.matchDay),
  ).wait;
  // Turnuvanın afiş ailesinin görünüşü (aile seçilmemişse null).
  final look = designs
      ? await posterLookForLeague(
          m.leagueId,
          primary: themePrimary,
          secondary: themeSecondary,
        )
      : null;
  if (!context.mounted) return;
  await showMatchPosterShare(
    context: context,
    prefs: prefs,
    look: look,
    fileSlug: slug,
    template: tpl == null
        ? null
        : (sp) => TemplateMatchPoster(
            template: tpl,
            data: crossData!.withSponsors(sp),
          ),
    templateName: tpl?.name ?? '',
    leagueId: m.leagueId,
    imageUrls: const [],
    designsEnabled: designs,
    managersEnabled: managersOn,
    sponsors: sponsors,
    cross: crossData == null
        ? null
        : (sp) => MatchCrossPoster(data: crossData!.withSponsors(sp)),
    info: MatchPosterInfo(
      leagueName: leagueName,
      leagueLogo: leagueLogo,
      week: m.week,
      cupName: m.cupName,
      cupRound: m.cupRound,
      home: side(m.homeTeamId, homeName, homeLogo),
      away: side(m.awayTeamId, awayName, awayLogo),
      pitchName: pitchName,
      dayName: dayName,
      dateText: dateText,
      timeText: timeText,
      homeManager: managers[m.homeTeamId],
      awayManager: managers[m.awayTeamId],
      longDateText: date == null
          ? ''
          : DateFormat('d MMMM EEEE', 'tr_TR').format(date),
    ),
    duo: duo,
    classic: (sp) => MatchPoster(
      sponsors: sp,
      leagueName: leagueName,
      leagueLogo: leagueLogo,
      groupName: groupName,
      week: m.week,
      cupName: m.cupName,
      cupRound: m.cupRound,
      homeName: homeName,
      homeLogo: homeLogo,
      awayName: awayName,
      awayLogo: awayLogo,
      pitchName: pitchName,
      dayName: dayName,
      dateText: dateText,
      timeText: timeText,
    ),
  );
}

/// Maç medyası ekleme penceresi (Yönetim Paneli için): takım fotosu,
/// önemli an, yayın linki ([liveLinkOnly]).
Future<void> showMatchMediaAdder(
  BuildContext context, {
  required MatchModel match,
  required VoidCallback onSuccess,
  bool liveLinkOnly = false,
  String? initialType,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _MediaAdderDialog(
    match: match,
    onSuccess: onSuccess,
    liveLinkOnly: liveLinkOnly,
    initialType: initialType,
  ),
);

/// Gol satırında dakikanın altındaki mini skorbord: tek belirgin çerçeve,
/// ortada soluk "-"; golü atan takımın sayısı beyaz ve altı takım renginde.
class _GoalScoreChip extends StatelessWidget {
  const _GoalScoreChip({
    required this.home,
    required this.away,
    required this.homeScored,
    this.homeColor,
    this.awayColor,
  });

  final int home;
  final int away;
  final bool homeScored;
  final Color? homeColor;
  final Color? awayColor;

  Widget _cell(int v, bool on, Color? color) => Container(
    constraints: const BoxConstraints(minWidth: 13),
    height: 10,
    padding: const EdgeInsets.symmetric(horizontal: 2),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: on ? const Color(0xFF273449) : null,
      border: Border(
        bottom: BorderSide(
          color: on ? (color ?? kAdminAccent) : Colors.transparent,
          width: 2,
        ),
      ),
    ),
    child: Text(
      '$v',
      style: TextStyle(
        fontSize: 9.5,
        height: 1,
        fontWeight: FontWeight.w900,
        color: on ? Colors.white : const Color(0xFF94A3B8),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 12,
      decoration: BoxDecoration(
        color: const Color(0xFF162033),
        borderRadius: AppStyle.r(3),
        border: Border.all(color: const Color(0xFF94A3B8)),
      ),
      child: ClipRRect(
        borderRadius: AppStyle.r(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _cell(home, homeScored, homeColor),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 1),
              child: Text(
                '-',
                style: TextStyle(
                  fontSize: 9,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
            ),
            _cell(away, !homeScored, awayColor),
          ],
        ),
      ),
    );
  }
}

/// Bitmiş maçta gol listesi skorla tutmuyorsa olayları bir kez yeniden okur.
/// Maç + skor başına en çok bir kez: skoru elle girilip golü işlenmemiş
/// maçta (olay yok) da döngüye girmez.
final Set<String> _goalRecheckDone = {};

void _recheckGoalsIfMismatch(MatchModel match, int goals) {
  if (goals == match.homeScore + match.awayScore) return;
  if (!_goalRecheckDone.add(
    '${match.id}|${match.homeScore}-${match.awayScore}',
  )) {
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => ServiceLocator.matchService.refreshMatchEvents(match.id),
  );
}
