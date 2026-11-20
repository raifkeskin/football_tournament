import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
import '../match/widgets/attendance_card.dart';
import '../match/screens/match_details_screen.dart';
import '../tournament/screens/admin_penalty_management_screen.dart';
import '../../screens/admin_pending_actions_screen.dart';
import '../tournament/screens/tournament_hub_screen.dart';
import '../news/widgets/news_talk_widgets.dart';
import '../../core/widgets/youtube_player_page.dart';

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
    if (tag != null && tag.isNotEmpty) _queue(tag);
    bridge.pushOnOpen((url) {
      final t = Uri.tryParse(url)?.queryParameters['n'];
      if (t != null && t.isNotEmpty) _queue(t);
    });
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
    final path = uri.scheme == 'ligmasasi' ? uri.host : uri.path;
    final match = uri.queryParameters['m'];
    if (!path.contains('katilim') || match == null || match.isEmpty) return;
    // Kadro sekmesi açılınca oyuncuya katılım durumu hemen sorulur.
    AttendanceCard.promptMatchId = match;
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
      case 'result':
      case 'schedule':
      case 'reminder':
      case 'live':
      case 'goal':
        if (ref != null) await _openMatch(context, ref);
      // Katılım Durum Sorgulama: Kadro sekmesinde soru yok (oyuncu ana
      // sayfadaki bilet kartından yanıtlar). WhatsApp kişisel bağlantısıyla
      // gelen oyuncuya soru maçın Kadro sekmesinde sorulur; bildirime
      // dokunan kişiyi ise ana sayfada açık bilet kartı karşılar.
      case 'attend':
        if (ref == null) break;
        if (AttendanceCard.promptMatchId == ref) {
          await _openMatch(context, ref, tab: 1);
        } else {
          await _openAttendHome(context, ref);
        }
      // Esame hatırlatması: maçın Kadro sekmesi.
      case 'esame':
        if (ref != null) await _openMatch(context, ref, tab: 1);
      // Hakem atanmadı: maç detayı, Hakem Ata penceresi açık.
      case 'referee':
        if (ref != null) await _openMatch(context, ref, openReferee: true);
      // Gol videosu hazır: golün videosu açılır (Instagram / WhatsApp).
      case 'clip':
        if (ref != null) await _openClip(context, ref);
      case 'news':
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
  static Future<void> _openClip(BuildContext context, String id) async {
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
      await _openMatch(context, id);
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
          builder: (_) => MatchDetailsScreen(
            match: match,
            isAdmin: isAdmin,
            initialTabIndex: tab,
            openRefereePicker: openReferee,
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
