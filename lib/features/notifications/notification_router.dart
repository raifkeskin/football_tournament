import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../invite/team_invite.dart';
import '../news/screens/news_screens.dart';

import '../../core/push/push_bridge_stub.dart'
    if (dart.library.js_interop) '../../core/push/push_bridge_web.dart'
    as bridge;
import '../../core/push/native_push.dart';
import '../../core/services/app_session.dart';
import '../match/models/match.dart';
import '../../core/push/attend_push.dart';
import '../home/widgets/attendance_home_card.dart';
import '../home/widgets/home_dashboard.dart';
import '../home/screens/main_navigator.dart';
import '../../core/services/active_tournament.dart';
import '../match/screens/match_details_screen.dart';
import '../match/services/match_summary_service.dart';
import '../match/widgets/match_summary_band.dart' show openMatchSummary;
import '../admin_panel/admin_panel_screen.dart';
import '../admin_panel/match_desk_screen.dart';
import '../admin_panel/match_summary_review_screen.dart';
import '../tournament/screens/admin_penalty_management_screen.dart';
import '../../screens/admin_pending_actions_screen.dart';
import '../tournament/screens/tournament_hub_screen.dart';
import '../news/widgets/news_talk_widgets.dart';
import '../../core/widgets/youtube_player_page.dart';
import '../player/widgets/player_card.dart';
import '../fan_link/fan_match_invite_screen.dart';
import '../user_clips/my_clips_screen.dart';
import '../../core/widgets/style_kit.dart';
import '../tournament/kura/kura_screen.dart';

/// Bildirimin açtığı ekran: maç bildirimleri maç detayını, haber Turnuva
/// Sayfası'nın Haberler sekmesini, onay bekleyen ceza ceza onaylarını açar.
/// Uygulama içi listeden ve telefon bildiriminden (`/?n=<tür>-<id>`) aynı yol.
class NotificationRouter {
  NotificationRouter._();

  /// Telefon bildiriminden gelen, ana ekran hazır olunca açılacak hedef.
  static final pending = ValueNotifier<({String kind, String? ref})?>(null);

  /// Açılış adresindeki ve açıkken gelen bildirim tıklamalarını dinler.
  static void init() {
    if (!kIsWeb) {
      // ligmasasi://katilim?m=<maç>: katılım sayfasındaki "Lig Masası'nı aç";
      // ligmasasi.com/haber/<id>: paylaşılan haber.
      // Açılışta gelen bağlantı da bu akıştan gelir.
      AppLinks().uriLinkStream.listen(_openLink, onError: (_) {});
    }
    // Bildirim düğmesiyle katılım cevabı verildi: ana sayfa kartı yenilensin.
    AttendPush.onAnswered = () => AttendanceHomeCard.refresh.value++;
    if (NativePush.supported) {
      // Uygulama (Android/iOS): FCM bildirimine basılınca.
      NativePush.setOpenHandler((url) {
        final t = Uri.tryParse(url)?.queryParameters['n'];
        if (t != null && t.isNotEmpty) _queue(t);
      });
      return;
    }
    if (!kIsWeb) return;
    final tag = Uri.base.queryParameters['n'];
    if (tag != null && tag.isNotEmpty) {
      _queue(tag);
    }
    bridge.pushOnOpen((url) {
      final t = Uri.tryParse(url)?.queryParameters['n'];
      if (t != null && t.isNotEmpty) _queue(t);
    });
  }

  /// Maç Masası (yonetim.ligmasasi.com/masa): yetkisi olana geniş ekranda.
  static Future<void> _openDesk(BuildContext context) async {
    // /masa: masa hemen açılır (ana sayfa görünmesin); yetkisi olmayana masa
    // "Yönetebildiğiniz turnuva yok" der.
    if (MatchDeskScreen.webEntry) {
      await MatchDeskScreen.open(
        context,
        leagueId: ActiveTournament.currentLeagueId.value,
      );
      return;
    }
    // Girişten hemen sonra roller yükleniyor olabilir: kısa bir süre beklenir.
    final ctl = AppSession.of(context);
    for (var i = 0; i < 25 && ctl.value.isLoading; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!context.mounted) return;
    final s = ctl.value;
    if (!AdminPanelAccess.visible(s)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Maç Masası turnuva sahibi, bölge sorumlusu ve adminlere açıktır.',
          ),
        ),
      );
      return;
    }
    await MatchDeskScreen.open(
      context,
      leagueId: ActiveTournament.currentLeagueId.value,
    );
  }

  static void _openLink(Uri uri) {
    // Paylaşılan haber: ligmasasi.com/haber/<id> ya da ligmasasi://haber/<id>.
    final segs = [
      if (uri.scheme == 'ligmasasi') uri.host,
      ...uri.pathSegments,
    ].where((x) => x.isNotEmpty).toList();
    if (segs.length >= 2 && segs.first == 'haber') {
      _queue('news-${segs[1]}');
      return;
    }
    // Takım daveti: ligmasasi.com/davet/<kod> ya da ligmasasi://davet/<kod>.
    if (segs.length >= 2 && segs.first == 'davet') {
      _queue('davet-${segs[1]}');
      return;
    }
    // Paylaşılan maç özeti: ligmasasi.com/ozet/<maç> ya da ligmasasi://ozet/<maç>.
    if (segs.length >= 2 && segs.first == 'ozet') {
      _queue('ozet-${segs[1]}');
      return;
    }
    // Paylaşılan maç: ligmasasi.com/mac/<maç> ya da ligmasasi://mac/<maç>.
    if (segs.length >= 2 && segs.first == 'mac') {
      _queue('mac-${segs[1]}');
      return;
    }
    // Kişiye özel davet: ligmasasi.com/p/<kod> ya da ligmasasi://p/<kod>.
    if (segs.length >= 2 && segs.first == 'p') {
      _queue('invite-${segs[1]}');
      return;
    }
    final path = uri.scheme == 'ligmasasi' ? uri.host : uri.path;
    final match = uri.queryParameters['m'];
    if (!path.contains('katilim') || match == null || match.isEmpty) return;
    // Katılım bağlantısı (WhatsApp): bildirimdeki gibi ana sayfada açık
    // bilet kartı karşılar.
    _queue('attend-$match');
  }

  static void _queue(String tag) {
    final i = tag.indexOf('-');
    final kind = i < 0 ? tag : tag.substring(0, i);
    final ref = i < 0 ? null : tag.substring(i + 1);
    pending.value = (kind: kind, ref: ref);
  }

  static Future<void> open(
    BuildContext context,
    String kind,
    String? ref,
  ) async {
    switch (kind) {
      case 'desk':
        await _openDesk(context);
        return;
      case 'result':
      case 'schedule':
      case 'reminder':
      case 'live':
      case 'goal':
        if (ref != null) await _openMatch(context, ref);
      // Katılım Durum Sorgulama (bildirim ya da WhatsApp bağlantısı):
      // Kadro sekmesinde soru yok; ana sayfada açık bilet kartı karşılar.
      case 'attend':
        if (ref != null) await _openAttendHome(context, ref);
      // Esame hatırlatması: maçın Kadro sekmesi.
      case 'esame':
        if (ref != null) await _openMatch(context, ref, tab: 1);
      // Hakem atanmadı: maç detayı, Hakem Ata penceresi açık.
      case 'referee':
        if (ref != null) await _openMatch(context, ref, openReferee: true);
      // Gol videosu hazır: golün videosu açılır (Instagram / WhatsApp).
      case 'clip':
        if (ref != null) await _openClip(context, ref);
      // Takım daveti linki: misafirse futbolcu kaydı, girişliyse katılım.
      case 'davet':
        if (ref != null) await TeamInvites.openLink(context, ref);
      // Takım daveti bildirimi (kadroya eklendin / onayda): takımın kadrosu.
      case 'teaminv':
        if (ref != null) await TeamInvites.openTeam(context, ref);
      // Paylaşılan maç linki (Maçı Paylaş): maç detayı.
      case 'mac':
        if (ref != null) await _openMatch(context, ref);
      // Paylaşılan maç özeti linki: özet oynatıcısı (misafire kayıt
      // penceresi); özet yoksa / açılamazsa maç detayı.
      case 'ozet':
        if (ref != null) await _openSummary(context, ref);
      // Maç özeti onay bekliyor (admin / turnuva sorumlusu): maçın
      // turnuvasının özet onay ekranı.
      case 'summary':
        if (ref != null) await _openSummaryReview(context, ref);
      // Kişiye özel davet linki: golü varsa gol videosu, yoksa futbolcu kartı.
      case 'invite':
        if (ref != null) await _openInvite(context, ref);
      // Canlı kura başladı (kura-<id>): kura ekranı.
      case 'kura':
        if (ref != null) await KuraScreen.open(context, ref);
      // Habere yorum / tepki (newsreact-…) bildirimi: haberin detayı.
      case 'news':
      case 'newsreact':
        if (ref != null) await _openNews(context, ref);
      // Onaya düşen otomatik haber: turnuvanın onay bekleyen haberleri.
      case 'newsreview':
        if (ref != null) await _openNewsReview(context, ref);
      // Onaya düşen yorum: turnuvanın onay bekleyen yorumları.
      case 'newscomment':
        if (ref != null) await NewsCommentReviewScreen.open(context, ref);
      // Kadro talebi, etiketsiz Instagram gönderisi (approval-ig…) ve
      // yayın linki uyuşmazlığı (yt-conflict-…) Bekleyen Onaylar'da.
      case 'approval':
      case 'yt':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'AdminPendingActionsScreen'),
            builder: (_) => const AdminPendingActionsScreen(),
          ),
        );
      // Not 40: Taraftar Eşleşmeleri'nden davet → "Bu profil senin mi?".
      case 'fanmatch':
        if (ref != null) await FanMatchInviteScreen.open(context, ref);
      // Maçtan Kesit Al: kesit hazır / arşivden geldi → Kesitlerim.
      case 'ukesit':
        await MyClipsScreen.open(context);
      case 'penalty':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'AdminPenaltyManagementScreen'),
            builder: (_) => const AdminPenaltyManagementScreen(),
          ),
        );
    }
  }

  /// Katılım bildirimine dokunuldu: açık sayfalar kapanır, Ana Sayfa'ya
  /// geçilir, maç başka turnuvadaysa o turnuva seçilir; bilet kartı açık
  /// gelir (cevap verilmişse de değiştirebilsin) ve sayfa en üste kayar.
  static Future<void> _openAttendHome(
    BuildContext context,
    String matchId,
  ) async {
    final home = ModalRoute.of(context);
    if (home != null) Navigator.of(context).popUntil((r) => r == home);
    MainNavigator.tabRequest.value = 0;
    try {
      final row = await Supabase.instance.client
          .from('matches')
          .select('league_id')
          .eq('id', matchId)
          .maybeSingle();
      final league = (row?['league_id'] ?? '').toString();
      if (league.isNotEmpty &&
          league != ActiveTournament.currentLeagueId.value) {
        await ActiveTournament.choose(league);
      }
    } catch (_) {
      // Turnuva okunamadı: seçili turnuvanın kartı gösterilir.
    }
    AttendanceHomeCard.expanded.value = true;
    AttendanceHomeCard.refresh.value++;
    // Ana sayfa çizildikten sonra en üste (bilet kartı görünsün).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => HomeDashboard.scrollTop.value++,
    );
  }

  /// Gol videosu: [id] gol kesitinin kimliği (eski bildirimlerde maçın
  /// kimliği; o zaman maç detayı açılır).
  /// Davet linki (`invite_page`): futbolcunun en son gol videosu, okunamazsa
  /// ya da golü yoksa futbolcu kartı (misafirde kart kayıt penceresiyle açılır).
  static Future<void> _openInvite(BuildContext context, String code) async {
    Map? d;
    try {
      final r = await Supabase.instance.client.rpc(
        'invite_page',
        params: {'p_code': code},
      );
      if (r is Map) d = r;
    } catch (_) {}
    if (!context.mounted || d == null) return;
    final pid = (d['player_id'] ?? '').toString();
    Future<void> card() async {
      if (pid.isNotEmpty && context.mounted) {
        await showPlayerCard(context, playerKey: pid);
      }
    }

    final goal = d['goal'];
    final hid = goal is Map ? (goal['highlight_id'] ?? '').toString() : '';
    if (hid.isEmpty) return card();
    await _openClip(context, hid, orElse: card);
  }

  /// Gol videosunu açar. Video okunamazsa [orElse], o da yoksa maç detayı
  /// (bildirimde ref maç da olabilir).
  static Future<void> _openClip(
    BuildContext context,
    String id, {
    Future<void> Function()? orElse,
  }) async {
    Map<String, dynamic>? row;
    try {
      row = await Supabase.instance.client
          .from('match_highlights')
          .select(
            'video_id, start_sec, end_sec, clip_url, story_url, '
            'players(name, surname)',
          )
          .eq('id', id)
          .maybeSingle();
    } catch (_) {}
    if (!context.mounted) return;
    final vid = (row?['video_id'] ?? '').toString();
    if (row == null || vid.isEmpty) {
      if (orElse != null) {
        await orElse();
      } else {
        await _openMatch(context, id);
      }
      return;
    }
    final p = row['players'] as Map?;
    final name = [
      (p?['name'] ?? '').toString().trim(),
      (p?['surname'] ?? '').toString().trim(),
    ].where((e) => e.isNotEmpty).join(' ');
    await openYoutubeClip(
      context,
      videoId: vid,
      startSec: (row['start_sec'] as num?)?.toInt() ?? 0,
      endSec: (row['end_sec'] as num?)?.toInt() ?? 0,
      title: name.isEmpty ? 'Gol' : name,
      clipUrl: row['clip_url']?.toString(),
      storyUrl: row['story_url']?.toString(),
    );
  }

  static Future<void> _openNewsReview(BuildContext context, String id) async {
    final row = await Supabase.instance.client
        .from('news')
        .select('seasons(league_id)')
        .eq('id', id)
        .maybeSingle();
    final leagueId = ((row?['seasons'] as Map?)?['league_id'] ?? '').toString();
    if (!context.mounted || leagueId.isEmpty) return;
    openNewsList(context, leagueId: leagueId, pending: true);
  }

  /// Haberin turnuva sayfası, Haberler sekmesi; haber açık gelir.
  static Future<void> _openNews(BuildContext context, String id) async {
    final row = await Supabase.instance.client
        .from('news')
        .select('season_id, region_id, seasons(league_id)')
        .eq('id', id)
        .maybeSingle();
    final leagueId = ((row?['seasons'] as Map?)?['league_id'] ?? '').toString();
    if (!context.mounted || leagueId.isEmpty) return;
    NewsListBody.focusNewsId.value = id;
    await TournamentHubScreen.open(
      context,
      leagueId: leagueId,
      seasonId: row?['season_id']?.toString(),
      regionId: row?['region_id']?.toString(),
      initialTab: TournamentHubTab.news,
    );
  }

  static Future<void> _openSummaryReview(
    BuildContext context,
    String matchId,
  ) async {
    String? league;
    try {
      final row = await Supabase.instance.client
          .from('matches')
          .select('league_id')
          .eq('id', matchId)
          .maybeSingle();
      league = row?['league_id']?.toString();
    } catch (_) {}
    league ??= ActiveTournament.currentLeagueId.value;
    if (league == null || league.isEmpty || !context.mounted) return;
    await MatchSummaryReviewScreen.open(context, league);
  }

  static Future<void> _openSummary(BuildContext context, String matchId) async {
    final s = await MatchSummaryService.load(matchId);
    if (!context.mounted) return;
    if (s == null) return _openMatch(context, matchId);
    await openMatchSummary(context, s);
  }

  static Future<void> _openMatch(
    BuildContext context,
    String id, {
    int tab = 0,
    bool openReferee = false,
  }) async {
    final isAdmin = AppSession.of(context).value.isAdmin;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final row = await Supabase.instance.client
          .from('matches')
          .select('*, pitches(name)')
          .eq('id', id)
          .maybeSingle();
      if (row == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Bu maç artık bulunamadı.')),
        );
        return;
      }
      final match = MatchModel.fromMap(
        Map<String, dynamic>.from(row)
          ..['pitch_name'] = (row['pitches'] as Map?)?['name'],
        id,
      );
      await nav.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'MatchDetailsScreen'),
          builder: (_) => StyleScope(
            child: MatchDetailsScreen(
              match: match,
              isAdmin: isAdmin,
              initialTabIndex: tab,
              openRefereePicker: openReferee,
            ),
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Maç açılamadı. Lütfen tekrar deneyin.')),
      );
    }
  }
}
