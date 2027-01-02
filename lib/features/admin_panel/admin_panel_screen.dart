import 'package:football_tournament/core/services/season_category.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../media_credits/match_crew_sheet.dart';
import '../media_credits/media_credit.dart';
import '../../core/services/app_settings.dart';
import '../../core/services/service_locator.dart';
import '../../core/services/active_tournament.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/admin_page.dart';
import '../../screens/admin_pending_actions_screen.dart';
import '../../core/utils/team_name.dart';
import '../../core/widgets/app_name_band.dart';
import '../match/moments/key_moment_widgets.dart';
import '../match/widgets/match_highlights_section.dart';
import '../match/widgets/match_schedule_dialog.dart';
import '../referees/match_referee_picker.dart';
import '../share/pre_match_video.dart';
import '../videos/videos.dart';
import '../home/widgets/overdue_results_banner.dart';
import '../home/widgets/unassigned_referees_banner.dart';
import 'bulk_assign_screen.dart';
import 'match_desk_screen.dart';
import '../home/widgets/unscheduled_matches_banner.dart';
import '../home/widgets/provisional_players_banner.dart';
import '../fan_link/fan_link_approvals_screen.dart';
import '../identity/ibraz_pending_screen.dart';
import 'clip_reels_screen.dart';
import 'goal_clip_pending_screen.dart';
import 'key_moment_pending_screen.dart';
import 'match_summary_review_screen.dart';
import 'summary_prep_sheet.dart';
import '../news/screens/week_awards_screen.dart';
import '../news/week_awards.dart';
import '../news/polls/poll.dart';
import '../news/polls/poll_card.dart' show pollTimeLeft;
import '../news/polls/poll_editor_screen.dart';
import '../tournament/models/league_extras.dart';
import '../tournament/models/league.dart';
import '../tournament/screens/admin_penalty_management_screen.dart';
import '../news/news_talk.dart';
import '../news/screens/news_screens.dart';
import '../news/widgets/news_talk_widgets.dart';
import '../match/models/match.dart';
import '../match/utils/abandon_decision.dart';
import '../match/screens/esame_edit_screen.dart';
import '../match/widgets/match_control_bar.dart';
import '../match/screens/match_details_screen.dart';
import '../match/screens/admin_fixture_entry_screen.dart';
import '../match/screens/draw_launcher_screen.dart';
import '../news/screens/admin_manage_news_screen.dart';
import '../team/screens/admin_manage_teams_screen.dart';
import '../team/screens/team_squad_screen.dart' show FootballerLicenseScreen;
import '../../core/services/app_accent.dart';
import '../../core/services/menu_v2.dart';
import '../../core/utils/string_utils.dart';
import '../match/utils/postpone_reason.dart';
import '../../core/widgets/match_photo_uploads.dart';
import '../match/widgets/team_photo_picker.dart';
import '../../core/widgets/style_kit.dart';
import '../../core/widgets/team_crest.dart';

/// Menüdeki Yönetim Paneli: admin, kurucu başkan, bölge sorumlusu.
/// Ayar kapalıyken (admin_panel_enabled) yalnız admin görür.
class AdminPanelAccess {
  AdminPanelAccess._();

  static Listenable get changes => AppSettings.adminPanelEnabled;

  static bool visible(AppSessionState s) {
    final u = s.user;
    if (u == null || u.isAnonymous) return false;
    if (s.isAdmin) return true;
    return s.hasManagementPanel && AppSettings.adminPanelEnabled.value;
  }
}

/// Ana sayfada sponsor şeridinin altındaki ince geçiş şeridi.
class AdminPanelStrip extends StatelessWidget {
  const AdminPanelStrip({super.key, this.leagueId});

  /// Ana sayfada seçili turnuva; panel bu turnuvayla açılır.
  final String? leagueId;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF0F2E25),
    child: InkWell(
      onTap: () => AdminPanelScreen.open(context, leagueId: leagueId),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0x5510B981))),
        ),
        child: Row(
          children: [
            Icon(
              Icons.dashboard_customize_rounded,
              size: 16,
              color: _greenText,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Yönetim Panelini aç',
                style: TextStyle(
                  color: _greenText,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: _greenText),
          ],
        ),
      ),
    ),
  );
}

const _bg = Color(0xFF0E1626);
const _card = Color(0xFF1A2436);
const _line = Color(0xFF2B3A57);
const _mid = Color(0xFF94A3B8);
Color get _green => kAdminAccent;
Color get _greenText => AppAccent.light;
const _amber = Color(0xFFFBBF24);
const _red = Color(0xFFF87171);

class _Scope {
  _Scope(this.leagueId, this.name, this.canAll, this.regions);
  final String leagueId;
  final String name;
  final bool canAll;
  final List<(String, String)> regions;
}

/// Yayın linki uygulama içinde oynatılabilir mi (YouTube oEmbed).
enum _Embed { ok, disabled, missing, unknown }

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key, this.leagueId});

  /// Açılışta seçilecek turnuva (ana sayfada seçili olan); yetki yoksa ilki.
  final String? leagueId;

  static Future<void> open(BuildContext context, {String? leagueId}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'AdminPanelScreen'),
          builder: (_) => AdminPanelScreen(leagueId: leagueId),
        ),
      );

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with WidgetsBindingObserver {
  final _sb = Supabase.instance.client;
  static final Map<String, _Embed> _embedCache = {};

  List<_Scope> _scopes = const [];
  _Scope? _scope;
  TournamentTheme? _theme;
  String? _regionId;
  List<Map<String, dynamic>> _matches = const [];

  bool _loading = true;
  String? _error;

  /// Tamamlanan haftalar (Haftanın Enleri sekmesi): hafta, bölge, bülten yayında mı.
  List<({int week, String regionId, String region, String? newsId})> _enler =
      const [];
  String _enlerKey = '';

  /// Turnuvanın son anketleri (Enler sekmesinin üstünde).
  List<NewsItem> _polls = const [];

  /// Yayınlanan bültenlerdeki enler ve Instagram bağlantıları (haber id → enler).
  Map<String, List<({String kind, String title, String url})>> _awardsOf =
      const {};

  /// Yarıda kalan, kararı bekleyen maçlar (panelin en üstünde, her sekmede)
  /// ve takım adları.
  List<MatchModel> _abandoned = const [];
  Map<String, String> _abNames = const {};
  Map<String, String> _abLogos = const {};

  /// Kimlik ibrazı onayı bekleyen kayıt sayısı (yetki alanına göre).
  int _ibrazPending = 0;

  /// Profil bağlama onayı bekleyen talep sayısı (Futbolcu Ol).
  int _fanLinkPending = 0;

  int _penPending = 0, _newsPending = 0, _commentPending = 0;

  /// Onay bekleyen maç özeti (Mac hazırlar; admin / kurucu / bölge onaylar).
  int _summaryPending = 0;

  /// Maç sonu özet hazırlığı (2026-12-31): maç kimliği → eksik / onaysız
  /// gol, oylanmamış an, özet durumu (match_summary_waiting).
  Map<String, SummaryWaiting> _sumPrep = const {};
  int _momentPending = 0;
  int _goalPending = 0;

  /// Kadro ekleme/çıkarma talepleri (takım daveti, takım sorumlusu).
  int _rosterPending = 0;
  String _apKey = '';
  DateTime? _apAt;

  /// Ceza, haber, yorum bekleyen sayıları (seçili turnuva ve bölge).
  /// Sık sorgulanmaz: anahtar değişince ya da 3 dakikada bir.
  Future<void> _loadApprovals({bool force = false}) async {
    final s = _scope;
    if (s == null) return;
    final key = '${s.leagueId}|${_regionId ?? ''}';
    if (!force &&
        key == _apKey &&
        _apAt != null &&
        DateTime.now().difference(_apAt!) < const Duration(minutes: 3)) {
      return;
    }
    _apKey = key;
    _apAt = DateTime.now();
    final region = _regionId;
    final isAdmin = AppSession.of(context).value.isAdmin;
    var pen = 0, news = 0, com = 0;
    try {
      final seasons = await _sb
          .from('seasons')
          .select('id')
          .eq('league_id', s.leagueId)
          .eq('is_active', true)
          .isFilter('deleted_at', null);
      final sids = [for (final r in seasons) '${r['id']}'];
      if (sids.isNotEmpty) {
        final rows = await _sb
            .from('player_penalties')
            .select('id, match_id')
            .inFilter('season_id', sids)
            .eq('status', 'pending');
        if (region == null) {
          pen = rows.length;
        } else {
          // Maçsız elle girilen ceza her bölgede sayılır.
          final mids = [
            for (final r in rows)
              if (r['match_id'] != null) '${r['match_id']}',
          ];
          var inRegion = 0;
          if (mids.isNotEmpty) {
            final ms = await _sb
                .from('matches')
                .select('id, group_id')
                .inFilter('id', mids);
            final gs = await _sb
                .from('groups')
                .select('id, region_id')
                .inFilter('season_id', sids);
            final regionOf = {
              for (final g in gs) '${g['id']}': '${g['region_id'] ?? ''}',
            };
            final matchRegion = {
              for (final m in ms) '${m['id']}': regionOf['${m['group_id']}'],
            };
            inRegion = mids.where((id) => matchRegion[id] == region).length;
          }
          pen = inRegion + (rows.length - mids.length);
        }
      }
    } catch (_) {}
    try {
      final list = await ServiceLocator.leagueService
          .watchNewsFeed(leagueId: s.leagueId, pending: true)
          .first;
      news = list
          .where(
            (x) =>
                x.tournamentId == s.leagueId &&
                (region == null || x.regionId == null || x.regionId == region),
          )
          .length;
    } catch (_) {}
    try {
      com = await NewsTalkService.pendingCount(s.leagueId);
    } catch (_) {}
    var sum = 0;
    try {
      sum = await MatchSummaryReviewScreen.pendingCount(s.leagueId);
    } catch (_) {}
    var moment = 0;
    try {
      moment = await KeyMomentPendingScreen.pendingCount(s.leagueId);
    } catch (_) {}
    var goal = 0;
    try {
      goal = await GoalClipPendingScreen.pendingCount(
        s.leagueId,
        withUnsure: isAdmin,
      );
    } catch (_) {}
    var roster = 0;
    try {
      final me = _sb.auth.currentUser?.id;
      final rows = await _sb
          .from('pending_actions')
          .select('id, submitted_by')
          .eq('league_id', s.leagueId)
          .eq('status', 'pending');
      roster = rows.where((r) => '${r['submitted_by']}' != me).length;
    } catch (_) {}
    if (!mounted || _apKey != key) return;
    setState(() {
      _rosterPending = roster;
      _penPending = pen;
      _newsPending = news;
      _commentPending = com;
      _summaryPending = sum;
      _momentPending = moment;
      _goalPending = goal;
    });
  }

  /// Bütün girişleri tamam olan maçlar özet görünür; dokununca açılır.
  final Set<String> _expanded = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadScope();
    // Canlı skor ve durumlar için ara ara yenilenir.
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _loadMatches());
    MatchPhotoUploads.instance.state.addListener(_onPhotoUpload);
  }

  /// Fotoğraf (takım fotosu, maçtan fotoğraf) arka planda yüklenir: bitince
  /// kart hemen yenilenir.
  void _onPhotoUpload() {
    final s = MatchPhotoUploads.instance.state.value;
    if (s != null && s.finished && mounted) _loadMatches();
  }

  @override
  void dispose() {
    MatchPhotoUploads.instance.state.removeListener(_onPhotoUpload);
    _timer?.cancel();
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Arka plandan dönünce bağlantı hazır olana kadar birkaç kez denenir.
  Timer? _retry;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _retry?.cancel();
      _retry = Timer(const Duration(milliseconds: 800), _reload);
    }
  }

  void _reload() => _scope == null ? _loadScope() : _loadMatches();

  /// Bağlantı hatası: eldeki liste korunur, ham hata gösterilmez; kısa
  /// süre sonra yeniden denenir.
  void _failed() {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = _matches.isEmpty
          ? 'Bağlantı kurulamadı, yeniden deneniyor…'
          : null;
    });
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 4), _reload);
  }

  Future<void> _loadScope() async {
    try {
      final raw = await _sb.rpc('admin_panel_scope');
      final list = <_Scope>[
        for (final r in (raw as List? ?? const []))
          if (r is Map)
            _Scope(
              '${r['league_id']}',
              '${r['name'] ?? ''}',
              r['can_all'] == true,
              [
                for (final g in (r['regions'] as List? ?? const []))
                  if (g is Map) ('${g['id']}', '${g['name'] ?? ''}'),
              ],
            ),
      ];
      if (!mounted) return;
      setState(() {
        _scopes = list;
        _scope = list.isEmpty
            ? null
            : list.firstWhere(
                (e) => e.leagueId == widget.leagueId,
                orElse: () => list.first,
              );
        // Admin ve kurucu "Tümü" ile başlar; bölge sorumlusu kendi (ilk)
        // bölgesine sabitlenir.
        final s = _scope;
        _regionId = s == null ? null : _defaultRegion(s);
      });
      _loadTheme();
      await _loadMatches();
    } catch (_) {
      _failed();
    }
  }

  /// Bantta seçili turnuvanın logosu ve adı (ana sayfadaki gibi).
  Future<void> _loadTheme() async {
    final s = _scope;
    if (s == null) return;
    try {
      final r = await _sb
          .from('leagues')
          .select(
            'id, name, short_name, logo_url, theme_primary, theme_secondary',
          )
          .eq('id', s.leagueId)
          .maybeSingle();
      if (r != null && mounted && _scope == s) {
        setState(() => _theme = TournamentTheme.fromRow(r));
      }
    } catch (_) {}
  }

  /// Seçili turnuva ve bölgedeki bekleyen kimlik ibrazları.
  Future<void> _loadIbraz() async {
    final league = _scope?.leagueId;
    final region = _regionId;
    try {
      final r = await _sb.rpc('ibraz_pending_list');
      final list = await IbrazPendingScreen.scoped(
        [
          for (final e in (r as List? ?? const []))
            Map<String, dynamic>.from(e as Map),
        ],
        leagueId: league,
        regionId: region,
      );
      final n = list.length;
      if (mounted &&
          league == _scope?.leagueId &&
          region == _regionId &&
          n != _ibrazPending) {
        setState(() => _ibrazPending = n);
      }
    } catch (_) {}
  }

  /// Seçili turnuvada onaylanabilecek profil bağlama talepleri.
  Future<void> _loadFanLinks() async {
    final league = _scope?.leagueId;
    try {
      final n = (await FanLinkApprovalsScreen.load(league)).length;
      if (mounted && league == _scope?.leagueId && n != _fanLinkPending) {
        setState(() => _fanLinkPending = n);
      }
    } catch (_) {}
  }

  /// Kart cezası ekranı seçili bölgeyle açılsın diye bölgenin aktif
  /// sezondaki tek grubu (birden çok grup varsa yalnız sezon).
  Future<({String? season, String? group})> _regionGroup() async {
    final s = _scope;
    final region = _regionId;
    if (s == null || region == null) return (season: null, group: null);
    try {
      final seasons = await _sb
          .from('seasons')
          .select('id')
          .eq('league_id', s.leagueId)
          .eq('is_active', true)
          .isFilter('deleted_at', null);
      final sids = [for (final r in seasons) '${r['id']}'];
      if (sids.isEmpty) return (season: null, group: null);
      final gs = await _sb
          .from('groups')
          .select('id, season_id')
          .eq('region_id', region)
          .inFilter('season_id', sids)
          .isFilter('deleted_at', null);
      if (gs.isEmpty) return (season: null, group: null);
      final season = '${gs.first['season_id']}';
      final inSeason = [
        for (final g in gs)
          if ('${g['season_id']}' == season) '${g['id']}',
      ];
      return (
        season: season,
        group: inSeason.length == 1 ? inSeason.first : null,
      );
    } catch (_) {
      return (season: null, group: null);
    }
  }

  /// Turnuvada maç önü haberi otomatik mi (kapalıysa panelde "kapalı" yazar).
  bool _autoPreview = true;

  /// Sezon Medya sekmesi: kapalıysa ilgili alan kartta hiç görünmez.
  bool _liveOn = true, _bcastOn = true, _photoOn = true;

  /// Aktif sezonlardan biri hakem bilgisi tutuyor mu (hepsi kapalıysa HAKEM
  /// hücresi yok, "hazır" için hakem aranmaz).
  bool _refOn = true;

  /// Toplu hakem / saha atama ekranı (kapalıyken yalnız admin).
  bool get _bulkOn =>
      AppSession.of(context).value.isAdmin ||
      AppSettings.bulkAssignEnabled.value;

  /// Geniş ekranda (tablet / bilgisayar): Maç Masası'na geçiş şeridi.
  Widget _deskStrip() => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: _green.withValues(alpha: 0.14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: _green.withValues(alpha: 0.45)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => MatchDeskScreen.open(context, leagueId: _scope?.leagueId),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(Icons.space_dashboard_rounded, color: _greenText, size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Maç Masası · canlı maç, saha ve maç akışı tek ekranda',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: _greenText),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _loadAbandoned() async {
    final s = _scope;
    if (s == null) return;
    try {
      final rows = await _sb
          .from('matches')
          .select(
            '*, home:teams!matches_home_team_id_fkey(name, logo_url), '
            'away:teams!matches_away_team_id_fkey(name, logo_url), '
            'grp:groups(region_id)',
          )
          .eq('league_id', s.leagueId)
          .not('abandoned_minute', 'is', null)
          .isFilter('abandon_decision', null)
          .isFilter('deleted_at', null)
          .order('match_date');
      final list = <MatchModel>[];
      final names = <String, String>{};
      final logos = <String, String>{};
      for (final r in rows) {
        final region = (r['grp'] as Map?)?['region_id']?.toString();
        if (_regionId != null && region != _regionId) continue;
        final m = MatchModel.fromMap(r, r['id'].toString());
        list.add(m);
        names[m.homeTeamId] = ((r['home'] as Map?)?['name'] ?? '').toString();
        names[m.awayTeamId] = ((r['away'] as Map?)?['name'] ?? '').toString();
        logos[m.homeTeamId] = ((r['home'] as Map?)?['logo_url'] ?? '')
            .toString();
        logos[m.awayTeamId] = ((r['away'] as Map?)?['logo_url'] ?? '')
            .toString();
      }
      if (mounted) {
        setState(() {
          _abandoned = list;
          _abNames = names;
          _abLogos = logos;
        });
      }
    } catch (_) {
      // Kart gösterilemezse panelin geri kalanı etkilenmez.
    }
  }

  /// Yarıda kalan maç: karar bekliyor kartı (Karar Ver → karar penceresi).
  Widget _abandonCard(MatchModel m) {
    final home = (_abNames[m.homeTeamId] ?? '').trim();
    final away = (_abNames[m.awayTeamId] ?? '').trim();
    final why = (m.abandonReason ?? '').trim();
    Widget team(String id, String name, int score) => Row(
      children: [
        TeamCrest(name: name, logoUrl: _abLogos[id] ?? '', size: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name.isEmpty ? '—' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
        Text(
          '$score',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _amber.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    "KARAR BEKLİYOR · YARIDA KALDI ${m.abandonedMinute}'",
                    style: const TextStyle(
                      color: _amber,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const Spacer(),
                if (m.week != null)
                  Text(
                    '${m.week}. Hafta',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            team(m.homeTeamId, home, m.homeScore),
            const SizedBox(height: 6),
            team(m.awayTeamId, away, m.awayScore),
            if (why.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Sebep: $why',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
            const SizedBox(height: 4),
            const Text(
              'Karar verilene kadar puan durumuna ve istatistiğe sayılmaz.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _amber,
                  foregroundColor: const Color(0xFF0F172A),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.gavel_rounded, size: 18),
                label: const Text(
                  'Karar Ver',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                onPressed: () async {
                  final saved = await showAbandonDecisionDialog(
                    context,
                    match: m,
                    homeName: home.isEmpty ? 'Ev Sahibi' : home,
                    awayName: away.isEmpty ? 'Deplasman' : away,
                  );
                  if (saved) await _loadMatches();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadMatches() async {
    _loadIbraz();
    _loadAbandoned();
    _loadFanLinks();
    _loadApprovals();
    // Uyarı sekmesindeki kartlar da maç listesiyle birlikte yenilenir.
    OverdueResultsBanner.refresh.value++;
    UnassignedRefereesBanner.refresh.value++;
    UnscheduledMatchesBanner.refresh.value++;
    final s = _scope;
    if (s == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final raw = await _sb.rpc(
        'admin_panel_matches',
        params: {'p_league_id': s.leagueId, 'p_region_id': _regionId},
      );
      final list = [
        for (final r in (raw as List? ?? const []))
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      if (!mounted) return;
      try {
        final lg = await _sb
            .from('leagues')
            .select('auto_preview_news')
            .eq('id', s.leagueId)
            .maybeSingle();
        _autoPreview = lg?['auto_preview_news'] != false;
      } catch (_) {}
      try {
        final ss = await _sb
            .from('seasons')
            .select(
              'live_stream_enabled, broadcaster_enabled, '
              'photographer_enabled, referees_tracked',
            )
            .eq('league_id', s.leagueId)
            .eq('is_active', true);
        if (ss.isNotEmpty) {
          bool any(String k) => ss.any((r) => r[k] != false);
          _liveOn = any('live_stream_enabled');
          _bcastOn = any('broadcaster_enabled');
          _photoOn = any('photographer_enabled');
          _refOn = any('referees_tracked');
        }
      } catch (_) {}
      var prep = _sumPrep;
      try {
        prep = {
          for (final x in await SummaryWaiting.fetch(s.leagueId)) x.matchId: x,
        };
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _matches = list;
        _sumPrep = prep;
        _loading = false;
        _error = null;
      });
      for (final m in list) {
        _checkEmbed(m['youtube_url'] as String?);
      }
      unawaited(_loadWeek());
      await _loadEnler();
    } catch (_) {
      _failed();
    }
  }

  /// Tüm maçları bitmiş (ertelenen / iptal edilenler bekletmez) son haftalar.
  Future<void> _loadEnler({bool force = false}) async {
    final s = _scope;
    if (s == null) return;
    final key = '${s.leagueId}|${_regionId ?? ''}';
    if (!force && key == _enlerKey) return;
    _enlerKey = key;
    unawaited(_loadPolls(s.leagueId));
    try {
      final seasons = await _sb
          .from('seasons')
          .select('id, is_active, start_date')
          .eq('league_id', s.leagueId)
          .isFilter('deleted_at', null)
          .order('start_date', ascending: false);
      if (seasons.isEmpty) return;
      // Birden çok aktif sezon (yaş kategorisi): seçili kategori.
      final season = SeasonCategory.preferActive(s.leagueId, seasons);
      final sid = season['id'].toString();
      final (matches, groups, news) = await (
        _sb
            .from('matches')
            .select('week, status, group_id')
            .eq('season_id', sid)
            .isFilter('deleted_at', null)
            .not('week', 'is', null),
        _sb.from('groups').select('id, region_id').eq('season_id', sid),
        _sb
            .from('news')
            .select('id, week, region_id, auto_data')
            .eq('season_id', sid)
            .eq('auto_kind', 'week_awards'),
      ).wait;
      final regionOfGroup = {
        for (final g in groups) '${g['id']}': '${g['region_id'] ?? ''}',
      };
      final names = {for (final r in s.regions) r.$1: r.$2};
      // (bölge, hafta) → [biten, bekleyen]
      final stat = <(String, int), List<int>>{};
      for (final m in matches) {
        final r = regionOfGroup['${m['group_id']}'] ?? '';
        if (_regionId != null && r != _regionId) continue;
        final e = stat.putIfAbsent((
          r,
          (m['week'] as num).toInt(),
        ), () => [0, 0, 0]);
        final st = '${m['status']}';
        if (st == 'finished') {
          e[0]++;
        } else if (st != 'cancelled' && st != 'postponed') {
          e[1]++;
        }
        // Başlamış maç (biten ya da canlı): yeni hafta oynanıyor mu.
        if (st == 'finished' || st == 'live' || st == 'halftime') e[2]++;
      }
      final published = {
        for (final n in news)
          ('${n['region_id'] ?? ''}', (n['week'] as num?)?.toInt() ?? 0):
              '${n['id']}',
      };
      _awardsOf = {
        for (final n in news)
          '${n['id']}': [
            if (n['auto_data'] is Map)
              for (final x
                  in ((n['auto_data'] as Map)['awards'] as List? ?? const []))
                if (x is Map && AwardKindX.of('${x['kind']}') != null)
                  (
                    kind: '${x['kind']}',
                    title: AwardKindX.of('${x['kind']}')!.full,
                    url: '${x['instagram_url'] ?? ''}',
                  ),
          ],
      };
      final list = [
        for (final e in stat.entries)
          if (e.value[0] > 0 && e.value[1] == 0)
            (
              week: e.key.$2,
              regionId: e.key.$1,
              region: names[e.key.$1] ?? '',
              newsId: published[e.key],
            ),
      ];
      // Yalnız mevcut hafta: her bölgenin en son tamamlanan haftası.
      final latest =
          <
            String,
            ({int week, String regionId, String region, String? newsId})
          >{};
      for (final e in list) {
        final cur = latest[e.regionId];
        if (cur == null || e.week > cur.week) latest[e.regionId] = e;
      }
      // Sonraki hafta oynanmaya başladıysa enler gösterilmez: Enler yalnız
      // haftanın tüm maçları bittikten sonra, yeni hafta başlayana dek.
      latest.removeWhere(
        (r, e) => stat.entries.any(
          (x) => x.key.$1 == r && x.key.$2 > e.week && x.value[2] > 0,
        ),
      );
      if (!mounted) return;
      // Bülten yayınlansa da kart bir sonraki hafta tamamlanana kadar
      // durur: enler buradan düzenlenir.
      setState(() => _enler = [...latest.values]);
    } catch (_) {
      _enlerKey = '';
    }
  }

  bool get _showPolls => canCreatePolls(AppSession.of(context).value);

  Future<void> _loadPolls(String leagueId) async {
    if (!_showPolls) return;
    try {
      final rows = await _sb
          .from('news')
          .select(
            'id, season_id, region_id, week, content, is_published, created_at, '
            'auto_data, poll, seasons!inner(league_id)',
          )
          .eq('auto_kind', 'poll')
          .eq('seasons.league_id', leagueId)
          .order('created_at', ascending: false)
          .limit(6);
      if (!mounted || _scope?.leagueId != leagueId) return;
      setState(
        () => _polls = [
          for (final r in rows)
            if (_regionId == null ||
                r['region_id'] == null ||
                r['region_id'] == _regionId)
              NewsItem(
                id: r['id'].toString(),
                tournamentId: leagueId,
                seasonId: (r['season_id'] ?? '').toString(),
                regionId: r['region_id']?.toString(),
                week: (r['week'] as num?)?.toInt(),
                content: (r['content'] ?? '').toString(),
                isPublished: r['is_published'] == true,
                createdAt: DateTime.tryParse('${r['created_at']}'),
                autoKind: 'poll',
                autoData: r['auto_data'] is Map
                    ? Map<String, dynamic>.from(r['auto_data'] as Map)
                    : null,
                poll: {
                  if (r['poll'] is Map)
                    for (final e in (r['poll'] as Map).entries)
                      if (e.value is num)
                        e.key.toString(): (e.value as num).toInt(),
                },
              ),
        ],
      );
    } catch (_) {}
  }

  Future<void> _newPoll() async {
    final s = _scope;
    if (s == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'PollEditorScreen'),
        builder: (_) =>
            PollEditorScreen(leagueId: s.leagueId, regionId: _regionId),
      ),
    );
    _loadPolls(s.leagueId);
  }

  Widget _pollsCard() {
    final open = _polls.where((p) => PollData.of(p)?.isOpen ?? false).length;
    return _shell(
      head: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Row(
          children: [
            const Icon(Icons.how_to_vote_rounded, color: _amber, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                open == 0 ? 'Anketler' : 'Anketler · $open açık',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
      children: [
        for (final p in _polls)
          Builder(
            builder: (_) {
              final d = PollData.of(p);
              if (d == null) return const SizedBox.shrink();
              final total = PollTally(p.poll, d.options).total;
              final status = d.isOpen
                  ? 'Açık · ${pollTimeLeft(d.closesAt!)} kaldı · $total oy'
                  : 'Kapandı · $total oy';
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => openNewsDetail(context, p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Icon(
                          d.isOpen
                              ? Icons.radio_button_checked_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18,
                          color: d.isOpen ? _amber : _mid,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.question,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                status,
                                style: const TextStyle(
                                  color: _mid,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white38,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        if (_polls.isNotEmpty) const SizedBox(height: 8),
        AdminPrimaryButton(
          label: 'ANKET OLUŞTUR',
          icon: Icons.add_rounded,
          onPressed: _newPoll,
        ),
      ],
    );
  }

  bool get _showEnler =>
      AppSession.of(context).value.isAdmin ||
      AppSettings.weekAwardsEnabled.value;

  Future<void> _openEnler(
    ({int week, String regionId, String region, String? newsId}) e,
  ) async {
    final s = _scope;
    if (s == null) return;
    try {
      final row = await _sb
          .from('leagues')
          .select()
          .eq('id', s.leagueId)
          .single();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'WeekAwardsScreen'),
          builder: (_) => StyleScope(
            child: WeekAwardsScreen(
              tournaments: [League.fromMap(Map<String, dynamic>.from(row))],
              initialLeagueId: s.leagueId,
              initialRegionId: e.regionId.isEmpty ? null : e.regionId,
              initialWeek: e.week,
            ),
          ),
        ),
      );
      _loadEnler(force: true);
    } catch (_) {}
  }

  Widget _enlerCard(
    ({int week, String regionId, String region, String? newsId}) e,
  ) {
    final published = e.newsId != null;
    final awards = published
        ? (_awardsOf[e.newsId] ??
              const <({String kind, String title, String url})>[])
        : const <({String kind, String title, String url})>[];
    final withIg = awards.where((a) => a.url.isNotEmpty).length;
    final title = '${e.week}. hafta${e.region.isEmpty ? '' : ' · ${e.region}'}';
    return _shell(
      border: published ? null : _amber.withValues(alpha: 0.5),
      head: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Row(
          children: [
            const Icon(Icons.military_tech_rounded, color: _amber, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              published ? 'Yayında' : 'Hazırlanmadı',
              style: TextStyle(
                color: published ? _greenText : _amber,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      children: [
        Text(
          published
              ? (AppSession.of(context).value.isAdmin
                    ? 'Bülten yayında. Bir sonraki hafta tamamlanana kadar '
                          'enleri buradan düzenleyebilir, Instagram videosu '
                          'ekleyebilirsin.'
                    : 'Bülten yayında. Bir sonraki hafta tamamlanana kadar '
                          'enlere buradan Instagram videosu ekleyebilirsin '
                          '(o enin 2. sayfası olur).')
              : 'Bu haftanın bütün maçları bitti. Haftanın 11\'ini ve enlerini '
                    'seçip bülten olarak yayınlayabilirsin.',
          style: const TextStyle(color: _mid, fontSize: 13.5, height: 1.4),
        ),
        const SizedBox(height: 10),
        if (!published)
          FilledButton.icon(
            onPressed: () => _openEnler(e),
            icon: const Icon(Icons.military_tech_rounded, size: 18),
            label: const Text('Enleri seç ve yayınla'),
          )
        else ...[
          FilledButton.icon(
            onPressed: () => _openEnler(e),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: Text(
              AppSession.of(context).value.isAdmin
                  ? 'Enleri düzenle'
                  : 'Enleri aç',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: awards.isEmpty
                ? null
                : () => _editInstagram(e.newsId!, awards),
            icon: const Icon(Icons.camera_alt_outlined, size: 18),
            label: Text(
              withIg == 0
                  ? 'Instagram videosu ekle'
                  : 'Instagram videoları · $withIg',
            ),
          ),
        ],
      ],
    );
  }

  /// Yayınlanan bültenin tek değiştirilebilen yeri: Instagram bağlantısı.
  Future<void> _editInstagram(
    String newsId,
    List<({String kind, String title, String url})> awards,
  ) async {
    final saved = await showAdminPopup<String>(
      context: context,
      builder: (_) => _InstagramLinkForm(newsId: newsId, awards: awards),
    );
    if (saved != null) {
      _loadEnler(force: true);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(saved)));
      }
    }
  }

  Future<void> _checkEmbed(String? url) async {
    final u = (url ?? '').trim();
    if (u.isEmpty || _embedCache.containsKey(u)) return;
    if (!u.contains('youtu')) {
      _embedCache[u] = _Embed.unknown;
      return;
    }
    // Web'de tarayıcı engelleyebilir; sonuç alınamazsa uyarı çıkmaz.
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://www.youtube.com/oembed?format=json&url='
              '${Uri.encodeComponent(u)}',
            ),
          )
          .timeout(const Duration(seconds: 8));
      _embedCache[u] = switch (res.statusCode) {
        200 => _Embed.ok,
        401 || 403 => _Embed.disabled,
        404 || 400 => _Embed.missing,
        _ => _Embed.unknown,
      };
    } catch (_) {
      _embedCache[u] = _Embed.unknown;
    }
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- yardım

  bool _isPre(Map m) =>
      m['status'] == 'notStarted' || m['status'] == 'postponed';
  bool _isLive(Map m) => m['status'] == 'live' || m['status'] == 'halftime';
  bool _isPost(Map m) => m['status'] == 'finished';

  int _n(Map m, String k) => (m[k] as num?)?.toInt() ?? 0;

  Future<MatchModel?> _model(String id) async {
    try {
      return await ServiceLocator.matchService.watchMatch(id).first;
    } catch (_) {
      return null;
    }
  }

  /// Maçın onay bekleyen sonuç haberi: haber detayı (onayla / düzenle).
  Future<void> _openResultNews(String matchId) async {
    try {
      final row = await _sb
          .from('news')
          .select('id')
          .eq('match_id', matchId)
          .eq('auto_kind', 'match_result')
          .limit(1)
          .maybeSingle();
      final id = row?['id']?.toString();
      if (id == null) return;
      final item = await ServiceLocator.leagueService.getNewsById(id);
      if (item == null || !mounted) return;
      await openNewsDetail(context, item);
      if (mounted) _loadMatches();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Haber açılamadı.')));
      }
    }
  }

  Future<void> _openMatch(String id, {int tab = 0}) async {
    final m = await _model(id);
    if (m == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'MatchDetailsScreen'),
        builder: (_) => StyleScope(
          child: MatchDetailsScreen(
            match: m,
            isAdmin: AppSession.of(context).value.isAdmin,
            initialTabIndex: tab,
          ),
        ),
      ),
    );
    _loadMatches();
  }

  Future<void> _openEsame(Map row, bool home, {required bool scan}) async {
    final m = await _model('${row['id']}');
    if (m == null || !mounted) return;
    if (!await matchControlGate(context, m) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EsameEditScreen(
          match: m,
          teamId: home ? m.homeTeamId : m.awayTeamId,
          teamName: '${row[home ? 'home' : 'away'] ?? ''}',
          isHome: home,
          autoScan: scan,
        ),
      ),
    );
    _loadMatches();
  }

  // ------------------------------------------- panel içi işlemler

  Future<void> _referee(String id) async {
    if (_bulkOn) return _bulk(BulkAssignKind.referee, id);
    final m = await _model(id);
    if (m == null || !mounted) return;
    await showMatchRefereePicker(context, m);
    _loadMatches();
  }

  /// Toplu atama: turnuvanın maçları, bu maç işaretli gelir.
  Future<void> _bulk(BulkAssignKind kind, String id) async {
    final s = _scope;
    if (s == null) return;
    final changed = await openBulkAssign(
      context,
      leagueId: s.leagueId,
      regionId: _regionId,
      kind: kind,
      preselect: {id},
    );
    if (changed) _loadMatches();
  }

  Future<void> _schedule(String id) async {
    final m = await _model(id);
    if (m == null || !mounted) return;
    await showMatchScheduleDialog(
      context,
      match: m,
      onDataChanged: _loadMatches,
    );
  }

  Future<void> _media(String id, {bool liveLink = false, String? type}) async {
    final m = await _model(id);
    if (m == null || !mounted) return;
    await showMatchMediaAdder(
      context,
      match: m,
      liveLinkOnly: liveLink,
      initialType: type,
      onSuccess: _loadMatches,
    );
  }

  /// Takım fotosu: maçın fotoğraflarından seçim (Telefondan Yükle ile
  /// yükleme penceresi).
  Future<void> _teamPhoto(Map row) async {
    final id = '${row['id']}';
    final m = await _model(id);
    if (m == null || !mounted) return;
    final changed = await showTeamPhotoPicker(
      context,
      matchId: id,
      homeTeamId: m.homeTeamId,
      awayTeamId: m.awayTeamId,
      homeName: '${row['home'] ?? ''}',
      awayName: '${row['away'] ?? ''}',
      onUpload: () => _media(id, type: 'Takım Fotosu'),
    );
    if (changed) _loadMatches();
  }

  Future<void> _interview(Map row) async {
    final ok = await showAddVideoDialog(
      context,
      match: VideoMatchRef(
        id: '${row['id']}',
        homeId: '${row['home_id']}',
        homeName: '${row['home'] ?? ''}',
        awayId: '${row['away_id']}',
        awayName: '${row['away'] ?? ''}',
      ),
    );
    if (ok) _loadMatches();
  }

  Future<void> _clips(Map row) async {
    final m = await _model('${row['id']}');
    if (m == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MatchHighlightReviewPage(
          match: m,
          homeName: '${row['home'] ?? ''}',
          awayName: '${row['away'] ?? ''}',
        ),
      ),
    );
    _loadMatches();
  }

  Future<void> _keyMoments(Map row) async {
    final m = await _model('${row['id']}');
    if (m == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KeyMomentReviewPage(
          match: m,
          homeName: '${row['home'] ?? ''}',
          awayName: '${row['away'] ?? ''}',
        ),
      ),
    );
    _loadMatches();
  }

  /// Kesitler kontrol edildi: bilgisayardaki tam yayın (bekleyen MP4
  /// kalmadıysa) ertesi gün 18:00'i beklemeden silinir.
  Future<void> _markChecked(Map row) async {
    final messenger = ScaffoldMessenger.of(context);
    final waiting = _n(row, 'clips_pending') + _n(row, 'km_pending');
    if (waiting > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Önce onay bekleyen $waiting kesit / anı onaylayın ya da silin.',
          ),
        ),
      );
      return;
    }
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Kesitler Kontrol Edildi',
      message:
          'Gol kesitleri ve önemli anlar kontrol edildi mi? Bilgisayardaki '
          'maç yayını kaydı silinecek. Sonrasında kesit kaydırma ya da yeni '
          'kesit eklemede video yeniden hazırlanamaz.',
      confirmLabel: 'Kontrol Ettim',
      destructive: false,
      icon: Icons.task_alt_rounded,
      cancelLabel: 'Vazgeç',
    );
    if (!ok || !mounted) return;
    try {
      await _sb.rpc('clips_mark_checked', params: {'p_match_id': row['id']});
      _loadMatches();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Kaydedilemedi: ${friendlyErrorText(e)}')),
      );
    }
  }

  Future<void> _poster(Map row) async {
    final m = await _model('${row['id']}');
    if (m == null || !mounted) return;
    await shareMatchPoster(
      context,
      m: m,
      homeName: '${row['home'] ?? ''}',
      awayName: '${row['away'] ?? ''}',
      homeLogo: '${row['home_logo'] ?? ''}',
      awayLogo: '${row['away_logo'] ?? ''}',
    );
  }

  /// Maç öncesi Paylaş: maç önü videosu (admin) ya da maç afişi.
  Future<void> _share(Map row) async {
    final isAdmin = AppSession.of(context).value.isAdmin;
    if (!isAdmin) return _poster(row);
    final pick = await showAdminOptionPicker<String>(
      context: context,
      title: 'Paylaş',
      items: const ['video', 'poster'],
      labelBuilder: (v) => v == 'video' ? 'Maç önü videosu' : 'Maç afişi',
    );
    if (pick == 'video') {
      await openMatchPreviewVideo('${row['id']}');
    } else if (pick == 'poster') {
      await _poster(row);
    }
  }

  void _embedInfo(_Embed e) {
    final (title, body) = switch (e) {
      _Embed.disabled => (
        'Yerleştirme kapalı',
        'Yayıncı YouTube\'da "Yerleştirmeye izin ver" seçeneğini kapatmış; '
            'yayın uygulama içinde oynatılamıyor. YouTube Studio › Video › '
            'Ayrıntılar › Lisans ve Dağıtım bölümünden "Yerleştirmeye izin '
            'ver" işaretlenmeli.',
      ),
      _ => (
        'Video bulunamadı',
        'Link gizli, silinmiş ya da hatalı; yayın uygulama içinde '
            'açılamıyor. Linki kontrol edip yenisiyle değiştirin.',
      ),
    };
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(
          body,
          style: const TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ UI

  /// Uyarı kartlarının bildirdiği sayılar (sonuç, hakem, tarih/stad).
  final Map<String, int> _alerts = {};

  void _setAlert(String key, int n) {
    if (!mounted || _alerts[key] == n) return;
    setState(() => _alerts[key] = n);
  }

  int get _alertTotal =>
      _alerts.values.fold(0, (a, b) => a + b) +
      _abandoned.length +
      (_scope == null
          ? 0
          : _penPending +
                _newsPending +
                _commentPending +
                _ibrazPending +
                _rosterPending +
                _fanLinkPending);

  // ── Hafta Panosu (2027-01-01) ─────────────────────────────────────────
  // Alt menü: 0 Maçlar, 1 Uyarılar (eski ⚠ sekmesi), 2 Enler · Anket,
  // 3 Araçlar (Admin Paneli düğmeleri). Maçlar haftaya göre: Oynanacak
  // (oynanmamış maçı kalan en yakın hafta) / Oynanan (son oynanan hafta).
  int _section = 0;
  bool _sectionPicked = false;
  bool _played = false;
  bool _playedAuto = true;
  int? _weekSel;
  Map<String, dynamic> _wk = const {};
  List<Map<String, dynamic>> _wkMatches = const [];
  bool _wkLoading = true;
  int _wkSeq = 0;

  static const _dayNames = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];
  static const _monthNames = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  static String _todayIst() {
    final n = DateTime.now().toUtc().add(const Duration(hours: 3));
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  Future<void> _loadWeek() async {
    final s = _scope;
    if (s == null) return;
    final seq = ++_wkSeq;
    Future<Map<String, dynamic>> fetch(bool played) async {
      final raw = await _sb.rpc(
        'admin_panel_week',
        params: {
          'p_league_id': s.leagueId,
          'p_region_id': _regionId,
          'p_week': _weekSel,
          'p_played': played,
        },
      );
      return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    }

    try {
      var played = _played;
      var r = await fetch(played);
      // Açılış: bugün maç (ya da canlı maç) yoksa, haftanın son maçından
      // sonraki 2 gün Oynanan açılır (maç sonu işleri için).
      if (_playedAuto && _weekSel == null && !played) {
        final today = _todayIst();
        final hasToday = (r['matches'] as List? ?? const []).any(
          (m) => m is Map && (_isLive(m) || '${m['date']}' == today),
        );
        final end = DateTime.tryParse('${r['played_end'] ?? ''}');
        if (!hasToday &&
            end != null &&
            DateTime.parse(today).difference(end).inDays <= 2) {
          played = true;
          r = await fetch(true);
        }
      }
      if (!mounted || seq != _wkSeq) return;
      final list = [
        for (final m in (r['matches'] as List? ?? const []))
          if (m is Map) Map<String, dynamic>.from(m),
      ];
      setState(() {
        _played = played;
        _playedAuto = false;
        _wk = r;
        _wkMatches = list;
        _wkLoading = false;
      });
      for (final m in list) {
        _checkEmbed(m['youtube_url'] as String?);
      }
      _loadCrew([..._matches, ...list]);
    } catch (_) {
      if (mounted && seq == _wkSeq) setState(() => _wkLoading = false);
    }
  }

  void _goWeek({int? week, bool? played}) {
    setState(() {
      if (played != null) {
        _played = played;
        _playedAuto = false;
      }
      _weekSel = week;
      _wkLoading = true;
    });
    _loadWeek();
  }

  @override
  Widget build(BuildContext context) {
    final live = _matches.where(_isLive).toList();
    final enler = _showEnler
        ? _enler
        : const <
            ({int week, String regionId, String region, String? newsId})
          >[];
    final alerts = _alertTotal;
    // Yarıda kalan maç kararı bekliyorsa panel Uyarılar'la açılır.
    if (!_sectionPicked && _abandoned.isNotEmpty) _section = 1;
    final hasEnler = _showEnler || _showPolls;
    if (_section == 2 && !hasEnler) _section = 0;
    final sc = _scope;
    final regionName = sc != null && sc.regions.length == 1
        ? sc.regions.first.$2
        : '';
    return BandBackPage(
      theme: _theme ?? ActiveTournament.theme.value,
      subtitle: regionName.isEmpty
          ? 'Yönetim Paneli'
          : 'Yönetim Paneli · $regionName',
      homeRight: true,
      onTitleTap: _scopes.length > 1 ? _pickLeague : null,
      child: Scaffold(
        backgroundColor: _bg,
        bottomNavigationBar: sc == null ? null : _bottomNav(alerts, hasEnler),
        body: SafeArea(
          top: false,
          bottom: false,
          child: ColoredBox(
            color: _bg,
            child: Column(
              children: [
                _regionStrip(),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      await _loadApprovals(force: true);
                      await _loadMatches();
                    },
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
                      children: [
                        if (_section == 0 && MatchDeskScreen.fits(context))
                          _deskStrip(),
                        for (final m in live) _liveStrip(m),
                        // Uyarılar (yarıda kalan maçlar, onay bekleyenler,
                        // sonucu girilmeyen maçlar). Kartlar sayılarını
                        // bildirebilsin diye hep kurulu; başka bölümde gizli.
                        Offstage(
                          offstage: _section != 1,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final m in _abandoned) _abandonCard(m),
                              _approvalsCard(),
                              if (_scope != null) ...[
                                OverdueResultsBanner(
                                  key: ValueKey('od|${_scope!.leagueId}'),
                                  leagueId: _scope!.leagueId,
                                  regionId: _regionId,
                                  onCount: (n) => _setAlert('overdue', n),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_error != null)
                          _empty(_error!)
                        else if (_scope == null)
                          _empty('Yönettiğin aktif bir turnuva yok.')
                        else if (_section == 0)
                          ..._weekSection()
                        else if (_section == 1) ...[
                          if (alerts == 0) _empty('Bekleyen uyarı yok.'),
                        ] else if (_section == 2) ...[
                          if (_showPolls)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _pollsCard(),
                            ),
                          for (final e in enler)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _enlerCard(e),
                            ),
                          if (!_showPolls && enler.isEmpty)
                            _empty('Tamamlanan hafta yok.'),
                        ] else
                          ..._toolsSection(),
                      ],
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

  /// Alt menü (yalnız Yönetim Paneli'nde; panel tam sayfa açıldığı için
  /// uygulamanın alt menüsüyle üst üste binmez).
  Widget _bottomNav(int alerts, bool hasEnler) {
    Widget item(int i, String label, Widget icon, {int? count}) {
      final on = _section == i;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() {
            _section = i;
            _sectionPicked = true;
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 26,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      if (count != null && count > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 2),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFACC15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: on ? Colors.white : _mid,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  height: 3,
                  width: 22,
                  decoration: BoxDecoration(
                    color: on ? _green : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Icon ic(int i, IconData d) =>
        Icon(d, size: 23, color: _section == i ? _greenText : _mid);
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0A111E),
        border: Border(top: BorderSide(color: _line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            item(0, 'Maçlar', ic(0, Icons.sports_soccer_rounded)),
            item(
              1,
              'Uyarılar',
              alerts > 0
                  ? _BlinkingBang(
                      color: const Color(0xFFFACC15),
                      blink: _section != 1,
                    )
                  : ic(1, Icons.notifications_none_rounded),
              count: alerts,
            ),
            if (hasEnler)
              item(2, 'Enler · Anket', ic(2, Icons.emoji_events_rounded)),
            item(3, 'Araçlar', ic(3, Icons.grid_view_rounded)),
          ],
        ),
      ),
    );
  }

  /// Canlı maç şeridi (her bölümde en üstte): dokununca maç yönetimi.
  Widget _liveStrip(Map m) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: const Color(0xFF7F1D1D),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openMatch('${m['id']}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: _red,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${m['status'] == 'halftime' ? 'DEVRE ARASI' : 'CANLI'} · '
                  '${shortTeamName('${m['home'] ?? ''}')} '
                  '${m['home_score'] ?? 0} – ${m['away_score'] ?? 0} '
                  '${shortTeamName('${m['away'] ?? ''}')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Maça Git',
                  style: TextStyle(
                    color: Color(0xFF7F1D1D),
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _sectionHead(String t, {Color color = _mid, String? right}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                t,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            if (right != null)
              Text(
                right,
                style: const TextStyle(
                  color: _mid,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      );

  /// Maçlar bölümü: hafta seçici, Oynanacak / Oynanan, özet, afişler,
  /// tarih bekleyen ertelenen maçlar ve güne göre maç kartları (kartlar
  /// eski sekmelerdekiyle aynı: maç öncesi, canlı, maç sonu, ertelenen).
  List<Widget> _weekSection() {
    const known = {'notStarted', 'postponed', 'live', 'halftime', 'finished'};
    final all = [
      for (final m in _wkMatches)
        if (known.contains(m['status'])) m,
    ];
    bool waitingDate(Map m) =>
        m['status'] == 'postponed' && '${m['date'] ?? ''}'.trim().isEmpty;
    final waiting = _played ? const <Map<String, dynamic>>[] : [
      for (final m in all)
        if (waitingDate(m)) m,
    ];
    final shown = [
      for (final m in all)
        if (!waitingDate(m) && (!_played || m['status'] == 'finished')) m,
    ];
    final week = (_wk['week'] as num?)?.toInt();
    final first = (_wk['first'] as num?)?.toInt();
    final last = (_wk['last'] as num?)?.toInt();
    final dates = [
      for (final m in shown)
        ?DateTime.tryParse('${m['date'] ?? ''}'),
    ]..sort();
    String dm(DateTime d) => '${d.day} ${_monthNames[d.month - 1]}';
    final range = dates.isEmpty
        ? ''
        : dates.first == dates.last
        ? dm(dates.first)
        : '${dm(dates.first)} – ${dm(dates.last)}';

    Widget arrow(IconData icon, int? to) => IconButton(
      onPressed: to == null ? null : () => _goWeek(week: to),
      icon: Icon(icon),
      color: Colors.white,
      disabledColor: _line,
      style: IconButton.styleFrom(backgroundColor: _card),
    );
    final weekBar = Row(
      children: [
        arrow(
          Icons.chevron_left_rounded,
          week != null && first != null && week > first ? week - 1 : null,
        ),
        Expanded(
          child: InkWell(
            onTap: _weekSel == null ? null : () => _goWeek(),
            child: Column(
              children: [
                Text(
                  week == null ? 'Hafta yok' : '$week. Hafta',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  _weekSel != null
                      ? 'Bu haftaya dön'
                      : [
                          if (range.isNotEmpty) range,
                          '${shown.length} maç',
                        ].join(' · '),
                  style: TextStyle(
                    color: _weekSel != null ? _greenText : _mid,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        arrow(
          Icons.chevron_right_rounded,
          week != null && last != null && week < last ? week + 1 : null,
        ),
      ],
    );

    Widget seg(String label, bool played) {
      final on = _played == played;
      return Expanded(
        child: GestureDetector(
          onTap: on ? null : () => _goWeek(played: played),
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? const Color(0xFFCBD5E1) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: on ? _bg : const Color(0xFFCBD5E1),
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
          ),
        ),
      );
    }

    final segBar = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF13203A),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [seg('Oynanacak', false), seg('Oynanan', true)]),
    );

    // Özet: hazır / eksik (Oynanacak), tamam / eksik (Oynanan).
    final pre = shown.where(_isPre).toList();
    final fin = shown.where(_isPost).toList();
    final ok = _played
        ? fin.where(_postDone).length
        : pre.where((m) => m['status'] != 'postponed' && _preReady(m)).length;
    final total = _played ? fin.length : pre.length;
    Widget stat(String n, String label, Color c) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              n,
              style: TextStyle(
                color: c,
                fontSize: 20,
                fontWeight: FontWeight.w900,
                height: 1.1,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: _mid, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
    final summary = Row(
      children: [
        stat('$ok', _played ? 'maç tamam' : 'maç hazır', _greenText),
        const SizedBox(width: 8),
        stat('${total - ok}', 'maçta eksik', _amber),
        if (!_played) ...[
          const SizedBox(width: 8),
          stat('${waiting.length}', 'tarih bekliyor', _amber),
        ],
      ],
    );

    // Haftanın afişleri: maç önü (oynanacak) ve sonuç (oynanan) afişleri.
    final posters = [
      for (final m in shown)
        if (_isPost(m))
          (
            'Sonuç Afişi',
            '${shortTeamName('${m['home'] ?? ''}')} '
                '${m['home_score'] ?? 0}–${m['away_score'] ?? 0} '
                '${shortTeamName('${m['away'] ?? ''}')}',
            () => _poster(m),
          )
        else if (m['status'] == 'notStarted')
          (
            'Maç Önü Afişi',
            '${shortTeamName('${m['home'] ?? ''}')} – '
                '${shortTeamName('${m['away'] ?? ''}')}',
            () => _share(m),
          ),
    ];
    final posterStrip = SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: posters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final p = posters[i];
          return Material(
            color: _card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: p.$3,
              child: Container(
                width: 170,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(Icons.image_rounded, color: _greenText, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.$1,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                          Text(
                            p.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _mid, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    Widget card(Map<String, dynamic> m) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: switch (m['status']) {
        'live' || 'halftime' => _liveCard(m),
        'finished' => _postCard(m),
        // Tarih bekleyen ertelenen: eski Sıradaki kartı (Tarih Belirle,
        // Ertelemeyi kaldır); tarihi verilmiş ertelenen maç öncesi kartı.
        _ when waitingDate(m) => _upCard(m),
        _ => _preCard(m),
      },
    );

    final today = _todayIst();
    final days = <Widget>[];
    String? lastDay;
    for (final m in shown) {
      final raw = '${m['date'] ?? ''}'.trim();
      if (raw != lastDay) {
        lastDay = raw;
        final d = DateTime.tryParse(raw);
        final n = shown.where((x) => '${x['date'] ?? ''}'.trim() == raw).length;
        days.add(
          _sectionHead(
            d == null
                ? 'TARİHİ BELİRLENMEMİŞ'
                : '${raw == today ? 'BUGÜN · ' : ''}'
                      '${_dayNames[d.weekday - 1]} ${d.day} '
                      '${_monthNames[d.month - 1]}'
                      .trUpper,
            right: '$n maç',
          ),
        );
      }
      days.add(card(m));
    }

    return [
      weekBar,
      const SizedBox(height: 8),
      segBar,
      const SizedBox(height: 10),
      if (_wkLoading)
        const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator()),
        )
      else ...[
        if (total > 0 || waiting.isNotEmpty) summary,
        if (posters.isNotEmpty) ...[
          _sectionHead('HAFTANIN AFİŞLERİ'),
          posterStrip,
        ],
        if (waiting.isNotEmpty) ...[
          _sectionHead(
            'ERTELENEN MAÇLAR · TARİH BEKLİYOR (${waiting.length})',
            color: _amber,
          ),
          for (final m in waiting) card(m),
        ],
        ...days,
        if (shown.isEmpty && waiting.isEmpty)
          _empty(
            _played ? 'Bu haftada oynanan maç yok.' : 'Bu haftada maç yok.',
          ),
      ],
    ];
  }

  /// Araçlar: Admin Paneli'ndeki yönetim ekranları (aynı yetki kuralları;
  /// ekranların kendisi de yetkiyi ayrıca denetler).
  List<Widget> _toolsSection() {
    final s = AppSession.of(context).value;
    Widget tool(
      IconData icon,
      Color color,
      String title,
      String sub,
      VoidCallback onTap,
    ) => InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(sub, style: const TextStyle(color: _mid, fontSize: 12)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _mid),
          ],
        ),
      ),
    );
    void push(String name, Widget Function() b) => Navigator.push(
      context,
      MaterialPageRoute(
        settings: RouteSettings(name: name),
        builder: (_) => b(),
      ),
    );
    return [
      _sectionHead('YÖNETİM'),
      tool(
        Icons.shield_rounded,
        const Color(0xFF0D9488),
        'Takım Yönetimi',
        'Takımlar, kadrolar, logolar',
        () => push(
          'AdminManageTeamsScreen',
          () => const AdminManageTeamsScreen(),
        ),
      ),
      tool(
        Icons.assignment_ind_rounded,
        const Color(0xFF4F46E5),
        'Lisans Yönetimi',
        'Futbolcu lisansları',
        () => push(
          'FootballerLicenseScreen',
          () => const FootballerLicenseScreen(),
        ),
      ),
      if (s.hasManagementPanel)
        tool(
          Icons.calendar_month_rounded,
          const Color(0xFF2563EB),
          'Fikstür Planlama',
          'Tarih, saat, saha ve elle maç girişi',
          () => push(
            'AdminFixtureEntryScreen',
            () => const AdminFixtureEntryScreen(),
          ),
        ),
      if (s.isAdmin || s.isLeagueOwner || s.isRegionOwner)
        tool(
          Icons.casino_rounded,
          const Color(0xFF1D4ED8),
          'Fikstür Kurası',
          'Fikstürsüz sezonda canlı kura',
          () => DrawLauncherScreen.open(context),
        ),
      tool(
        Icons.gavel_rounded,
        const Color(0xFFDC2626),
        'Ceza Yönetimi',
        'Kart ve disiplin cezaları',
        () => push(
          'AdminPenaltyManagementScreen',
          () => const AdminPenaltyManagementScreen(),
        ),
      ),
      tool(
        Icons.newspaper_rounded,
        const Color(0xFFE11D48),
        'Haber Yönetimi',
        'Haber yaz, düzenle, onayla',
        () => push(
          'AdminManageNewsScreen',
          () => const AdminManageNewsScreen(),
        ),
      ),
      if (MatchDeskScreen.fits(context)) ...[
        _sectionHead('MAÇ ARAÇLARI'),
        tool(
          Icons.space_dashboard_rounded,
          const Color(0xFF15803D),
          'Maç Masası',
          'Canlı maç, saha ve maç akışı tek ekranda',
          () => MatchDeskScreen.open(context, leagueId: _scope?.leagueId),
        ),
      ],
    ];
  }

  /// Maç durumu satırı (panel_postpone_enabled; kapalıyken yalnız admin):
  /// oynanacak maçta Ertele / İptal et; ertelenen maçta Tarih Belirle (tarihi
  /// varsa Tarihi değiştir) / Ertelemeyi kaldır. Yetki fikstürdeki uzun basma
  /// menüsüyle aynı; panelde zaten yalnız yetkili olunan maçlar listelenir.
  Widget _statusRow(Map m) {
    final s = AppSession.of(context).value;
    if (!PanelPostpone.on(isAdmin: s.isAdmin)) return const SizedBox.shrink();
    final st = '${m['status']}';
    if (st != 'notStarted' && st != 'postponed') {
      return const SizedBox.shrink();
    }
    final undated = '${m['date'] ?? ''}'.trim().isEmpty;
    final id = '${m['id']}';
    Widget btn(
      String label,
      IconData icon,
      Color color,
      VoidCallback onTap, {
      bool filled = false,
    }) {
      final text = FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
        ),
      );
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      );
      return Expanded(
        child: SizedBox(
          height: 40,
          child: filled
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: AppAccent.onColorFor(color),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: shape,
                  ),
                  onPressed: onTap,
                  icon: Icon(icon, size: 18),
                  label: text,
                )
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color.withValues(alpha: 0.6)),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: shape,
                  ),
                  onPressed: onTap,
                  icon: Icon(icon, size: 18),
                  label: text,
                ),
        ),
      );
    }

    final buttons = st == 'postponed'
        ? [
            btn(
              undated ? 'Tarih Belirle' : 'Tarihi değiştir',
              Icons.event_rounded,
              undated ? _green : Colors.white70,
              () => _schedule(id),
              filled: undated,
            ),
            const SizedBox(width: 8),
            btn(
              'Ertelemeyi kaldır',
              Icons.undo_rounded,
              Colors.white70,
              () => _restoreMatch(m),
            ),
          ]
        : [
            // Tarih / saat / saha penceresi (Maç Saati hücresiyle aynı).
            btn(
              'Saat',
              Icons.schedule_rounded,
              Colors.white70,
              () => _schedule(id),
            ),
            const SizedBox(width: 8),
            btn(
              'Ertele',
              Icons.event_busy_rounded,
              _amber,
              () => _postponeMatch(m),
            ),
            const SizedBox(width: 8),
            btn('İptal et', Icons.block_rounded, _red, () => _cancelMatch(m)),
          ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'MAÇ DURUMU',
            style: TextStyle(
              color: _mid,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Row(children: buttons),
        ],
      ),
    );
  }

  /// Ertele: yeni tarih belli mi sorulur. Maç önce tarihsiz ertelenir (o an
  /// bildirim gitmez); tarih belliyse ardından tarih / saat / saha penceresi
  /// açılır, vazgeçilirse maç tarih bekleyenlerde kalır. Alttaki uyarıdan
  /// geri alınabilir.
  Future<void> _postponeMatch(Map row) async {
    final id = '${row['id']}';
    final messenger = ScaffoldMessenger.of(context);
    final choice = await _askPostpone(row);
    if (choice == null || !mounted) return;
    final (dateMode, why) = choice;
    final prevDate = '${row['date'] ?? ''}'.trim();
    final prevTime = '${row['time'] ?? ''}'.trim();
    try {
      await ServiceLocator.matchService.setMatchSchedulingStatus(
        matchId: id,
        status: MatchStatus.postponed,
        clearDate: true,
        postponeReason: why.reason,
        postponeNote: why.note,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Maç ertelenemedi: $e')));
      return;
    }
    if (dateMode == 'dated' && mounted) {
      final m = await _model(id);
      if (m != null && mounted) {
        await showMatchScheduleDialog(context, match: m, onDataChanged: () {});
      }
    }
    await _loadMatches();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Maç ertelendi'),
        action: SnackBarAction(
          label: 'GERİ AL',
          onPressed: () async {
            try {
              await ServiceLocator.matchService.setMatchSchedulingStatus(
                matchId: id,
                status: MatchStatus.notStarted,
                matchDate: prevDate.isEmpty ? null : prevDate,
                matchTime: prevTime.isEmpty ? null : prevTime,
              );
              if (mounted) await _loadMatches();
            } catch (_) {}
          },
        ),
      ),
    );
  }

  /// "Maçı Ertele" penceresi: ('dated' | 'undated', neden) ya da
  /// vazgeçilirse null.
  Future<(String, PostponeReason)?> _askPostpone(Map row) {
    var dated = true;
    var reason = const PostponeReason(null, null);
    return showModalBottomSheet<(String, PostponeReason)>(
      context: context,
      backgroundColor: const Color(0xFF13203A),
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          Widget opt(bool v, String title, String sub) {
            final on = dated == v;
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Material(
                color: _card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: on ? _green : _line,
                    width: on ? 1.5 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setSt(() => dated = v),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          on
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: on ? _green : _mid,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                sub,
                                style: const TextStyle(
                                  color: _mid,
                                  fontSize: 12.5,
                                ),
                              ),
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

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Maçı Ertele',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${row['home'] ?? ''} – ${row['away'] ?? ''}',
                    style: const TextStyle(color: _mid, fontSize: 13),
                  ),
                  opt(
                    true,
                    'Yeni tarih belli',
                    'Erteleyince tarih, saat ve saha penceresi açılır.',
                  ),
                  opt(
                    false,
                    'Tarih sonra belirlenecek',
                    'Maç Sıradaki sekmesinde tarih bekleyenlerde durur.',
                  ),
                  const SizedBox(height: 14),
                  PostponeReasonPicker(onChanged: (r) => reason = r),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white70,
                              side: const BorderSide(color: _line),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text(
                              'VAZGEÇ',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: _amber,
                              foregroundColor: const Color(0xFF1A1405),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx, (
                              dated ? 'dated' : 'undated',
                              reason,
                            )),
                            child: const Text(
                              'ERTELE',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// İptal et: kırmızı onay; oynanmamış sayılır. Alttaki uyarıdan geri
  /// alınabilir (iptal edilen maç panelde listelenmez).
  Future<void> _cancelMatch(Map row) async {
    final id = '${row['id']}';
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Maçı İptal Et',
      message:
          '${row['home'] ?? ''} – ${row['away'] ?? ''} iptal edilsin mi? '
          'Oynanmamış sayılır; puan durumuna ve istatistiğe yansımaz.',
      confirmLabel: 'İPTAL ET',
      cancelLabel: 'VAZGEÇ',
      icon: Icons.block_rounded,
    );
    if (!ok) return;
    try {
      await ServiceLocator.matchService.setMatchSchedulingStatus(
        matchId: id,
        status: MatchStatus.cancelled,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Maç iptal edilemedi: $e')),
      );
      return;
    }
    await _loadMatches();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Maç iptal edildi'),
        action: SnackBarAction(
          label: 'GERİ AL',
          onPressed: () async {
            try {
              await ServiceLocator.matchService.setMatchSchedulingStatus(
                matchId: id,
                status: MatchStatus.notStarted,
              );
              if (mounted) await _loadMatches();
            } catch (_) {}
          },
        ),
      ),
    );
  }

  /// Ertelemeyi kaldır: maç yeniden oynanacak (tarihi varsa o gün).
  Future<void> _restoreMatch(Map row) async {
    final id = '${row['id']}';
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ServiceLocator.matchService.setMatchSchedulingStatus(
        matchId: id,
        status: MatchStatus.notStarted,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Değiştirilemedi: $e')));
      return;
    }
    await _loadMatches();
    if (!mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Erteleme kaldırıldı · maç oynanacak')),
    );
  }

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Text(
      t,
      textAlign: TextAlign.center,
      style: const TextStyle(color: _mid),
    ),
  );

  Widget _regionStrip() {
    final s = _scope;
    if (s == null || s.regions.length < 2) return const SizedBox.shrink();
    final chips = <(String?, String)>[
      if (s.canAll) (null, 'Tümü'),
      for (final r in s.regions) (r.$1, r.$2),
    ];
    Widget tab((String?, String) c, {required bool stretch}) {
      final on = _regionId == c.$1;
      final t = InkWell(
        onTap: on
            ? null
            : () {
                setState(() {
                  _regionId = c.$1;
                  _weekSel = null;
                  _loading = true;
                });
                _loadMatches();
              },
        child: Container(
          height: 38,
          padding: EdgeInsets.symmetric(horizontal: stretch ? 4 : 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? const Color(0x1FFFFFFF) : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: on ? Colors.white : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Text(
            c.$2,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: on ? Colors.white : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
      return stretch ? Expanded(child: t) : t;
    }

    // Bölge seçimi üst bandın devamı: bant renkleriyle (tek bölgede yok).
    final th = _theme ?? ActiveTournament.theme.value;
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          gradient: th == null
              ? null
              : LinearGradient(
                  colors: [th.primaryDark, th.primary, th.primaryDark],
                ),
          color: th == null ? const Color(0xFF14532D) : null,
        ),
        child: chips.length <= 4
            ? Row(children: [for (final c in chips) tab(c, stretch: true)])
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [for (final c in chips) tab(c, stretch: false)],
                ),
              ),
      ),
    );
  }

  /// Bekleyen onaylar: kapanır/açılır kart; satırlar ilgili ekrana götürür.
  Widget _approvalsCard() {
    final s = _scope;
    final total =
        _penPending +
        _newsPending +
        _commentPending +
        _ibrazPending +
        _summaryPending +
        _momentPending +
        _goalPending +
        _rosterPending +
        _fanLinkPending +
        (_alerts['referee'] ?? 0) +
        (_alerts['schedule'] ?? 0) +
        (_alerts['provisional'] ?? 0);
    if (s == null) return const SizedBox.shrink();
    Widget row(
      IconData icon,
      Color color,
      String title,
      int n,
      Future<void> Function() go,
    ) {
      if (n == 0) return const SizedBox.shrink();
      return InkWell(
        onTap: () async {
          await go();
          if (mounted) {
            _loadApprovals(force: true);
            _loadIbraz();
            _loadFanLinks();
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: _line)),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(minWidth: 24),
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: _mid, size: 20),
            ],
          ),
        ),
      );
    }

    // Satır kartları sayılarını bildirebilsin diye hep kurulu; sayı yoksa
    // kart gizli.
    return Offstage(
      offstage: total == 0,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            // 2026-12-26: ⚠ sekmesindeki her satır zaten bekleyen iş;
            // "Bekleyen Onaylar" başlığı / aç-kapa kaldırıldı, satırlar hep açık.
            // İlk satırın üst çizgisi kart çerçevesiyle çakışmasın diye 1 px yukarı.
            Transform.translate(
              offset: const Offset(0, -1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row(
                    Icons.gavel_rounded,
                    const Color(0xFFEF4444),
                    'Kart cezası onayı',
                    _penPending,
                    () async {
                      final g = await _regionGroup();
                      if (!mounted) return;
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(
                            name: 'AdminPenaltyManagementScreen',
                          ),
                          builder: (_) => AdminPenaltyManagementScreen(
                            initialLeagueId: s.leagueId,
                            initialSeasonId: g.season,
                            initialGroupId: g.group,
                          ),
                        ),
                      );
                    },
                  ),
                  row(
                    Icons.article_outlined,
                    const Color(0xFF3B82F6),
                    'Haber onayı',
                    _newsPending,
                    () async => openNewsList(
                      context,
                      leagueId: s.leagueId,
                      pending: true,
                    ),
                  ),
                  row(
                    Icons.chat_bubble_outline_rounded,
                    const Color(0xFF8B5CF6),
                    'Yorum onayı',
                    _commentPending,
                    () => NewsCommentReviewScreen.open(context, s.leagueId),
                  ),
                  row(
                    Icons.badge_outlined,
                    const Color(0xFFF97316),
                    'Kimlik ibraz onayı',
                    _ibrazPending,
                    () => IbrazPendingScreen.open(
                      context,
                      leagueId: s.leagueId,
                      regionId: _regionId,
                    ),
                  ),
                  row(
                    Icons.movie_filter_outlined,
                    const Color(0xFFF5B700),
                    'Maç özeti onayı',
                    _summaryPending,
                    () => MatchSummaryReviewScreen.open(context, s.leagueId),
                  ),
                  // 2026-12-31: gol ve önemli an onayı videoları sırayla
                  // açar (Reels tipi tam ekran); onaylanmadan özet hazırlanmaz.
                  row(
                    Icons.sports_soccer_rounded,
                    const Color(0xFF22C55E),
                    'Gol onayı',
                    _goalPending,
                    () => ClipReelsScreen.openLeague(
                      context,
                      leagueId: s.leagueId,
                      kind: ClipReelKind.goal,
                    ),
                  ),
                  row(
                    Icons.star_rounded,
                    kAdminAmber,
                    'Önemli an onayı',
                    _momentPending,
                    () => ClipReelsScreen.openLeague(
                      context,
                      leagueId: s.leagueId,
                      kind: ClipReelKind.moment,
                    ),
                  ),
                  row(
                    Icons.group_add_outlined,
                    const Color(0xFF22C55E),
                    'Kadro talebi onayı',
                    _rosterPending,
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: const RouteSettings(
                          name: 'AdminPendingActionsScreen',
                        ),
                        builder: (_) => AdminPendingActionsScreen(),
                      ),
                    ),
                  ),
                  row(
                    Icons.link_rounded,
                    const Color(0xFF38BDF8),
                    'Profil bağlama onayı',
                    _fanLinkPending,
                    () => FanLinkApprovalsScreen.open(
                      context,
                      leagueId: s.leagueId,
                    ),
                  ),
                  UnassignedRefereesBanner(
                    key: ValueKey('ur|${s.leagueId}'),
                    leagueId: s.leagueId,
                    regionId: _regionId,
                    compact: true,
                    onCount: (n) => _setAlert('referee', n),
                  ),
                  UnscheduledMatchesBanner(
                    key: ValueKey('us|${s.leagueId}'),
                    leagueId: s.leagueId,
                    regionId: _regionId,
                    compact: true,
                    onCount: (n) => _setAlert('schedule', n),
                  ),
                  ProvisionalPlayersBanner(
                    key: ValueKey('pp|${s.leagueId}'),
                    leagueId: s.leagueId,
                    regionId: _regionId,
                    compact: true,
                    onCount: (n) => _setAlert('provisional', n),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _defaultRegion(_Scope s) =>
      !s.canAll && s.regions.isNotEmpty ? s.regions.first.$1 : null;

  Future<void> _pickLeague() async {
    final known = {
      for (final l in ActiveTournament.myLeagues.value) l.id: l.logoUrl,
    };
    final id = await showBandLeagueList(
      items: [
        for (final e in _scopes)
          LeagueChoice(
            id: e.leagueId,
            name: e.name,
            logoUrl: known[e.leagueId] ?? '',
          ),
      ],
      selectedId: _scope?.leagueId,
    );
    if (id == null || id == _scope?.leagueId) return;
    final picked = _scopes.firstWhere((e) => e.leagueId == id);
    setState(() {
      _scope = picked;
      _regionId = _defaultRegion(picked);
      _weekSel = null;
      _loading = true;
      _theme = null;
    });
    _loadTheme();
    _loadMatches();
    // Tek seçim: ana sayfa (bant, Fikstür, Puan Durumu…) da bu turnuvaya
    // geçer; panelden dönünce aynı turnuva açık kalır.
    if (ActiveTournament.currentLeagueId.value != id) {
      unawaited(ActiveTournament.choose(id));
    }
  }

  Widget _shell({
    required Widget head,
    required List<Widget> children,
    Color? border,
  }) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: border ?? _line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    ),
  );

  static Color? _hex(Object? v) {
    final t = '${v ?? ''}'.trim().replaceFirst('#', '');
    if (t.length != 6) return null;
    final n = int.tryParse(t, radix: 16);
    return n == null ? null : Color(0xFF000000 | n);
  }

  Widget _logo(String? url, String name, Color? color) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join()
        .trUpper;
    final u = (url ?? '').trim();
    final fallback = Text(
      initials,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
    );
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black26,
        border: Border.all(color: color ?? Colors.white24, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: u.isEmpty
          ? fallback
          : Image.network(
              u,
              width: 56,
              height: 56,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }

  /// Maç detayı gibi başlık: takım renkleri geçişi, logolar, ortada saat
  /// (canlıda / maç sonunda skor).
  Widget _head(
    Map m, {
    String? right,
    Color? rightColor,
    bool score = false,
    VoidCallback? onTap,
    bool compact = false,
  }) {
    final region = (m['region'] as String?) ?? '';
    final d = DateTime.tryParse('${m['date'] ?? ''}');
    const days = [
      'Pazartesi',
      'Salı',
      'Çarşamba',
      'Perşembe',
      'Cuma',
      'Cumartesi',
      'Pazar',
    ];
    const months = [
      'Ocak',
      'Şubat',
      'Mart',
      'Nisan',
      'Mayıs',
      'Haziran',
      'Temmuz',
      'Ağustos',
      'Eylül',
      'Ekim',
      'Kasım',
      'Aralık',
    ];
    final rawTime = '${m['time'] ?? ''}';
    final time = rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime;
    final dateText = d == null
        ? 'Tarih yok'
        : '${d.day} ${months[d.month - 1]} · ${days[d.weekday - 1]}';
    final hc = _hex(m['home_color']) ?? const Color(0xFF334155);
    final ac = _hex(m['away_color']) ?? const Color(0xFF334155);
    final week = m['week'];
    final tag = [
      if (region.isNotEmpty) region,
      if (week != null) '$week. Hafta',
    ].join(' · ').trUpper;
    Widget side(bool home) {
      final name = shortTeamName('${m[home ? 'home' : 'away'] ?? '-'}');
      return Expanded(
        child: Column(
          children: [
            _logo(
              m[home ? 'home_logo' : 'away_logo'] as String?,
              name,
              home ? hc : ac,
            ),
            const SizedBox(height: 6),
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    }

    final head = Container(
      padding: EdgeInsets.fromLTRB(10, compact ? 8 : 12, 10, compact ? 8 : 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(hc, _card, 0.55)!,
            _card,
            Color.lerp(ac, _card, 0.55)!,
          ],
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              if (tag.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xCC172554),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tag,
                    style: const TextStyle(
                      color: Color(0xFF93C5FD),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              const Spacer(),
              if (right != null)
                Text(
                  right,
                  style: TextStyle(
                    color: rightColor ?? _mid,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              // Üst banda dokununca maç detayı açılır; soluk ok yalnız bunu
              // hatırlatır.
              if (onTap != null) ...[
                if (right != null) const SizedBox(width: 10),
                const Text(
                  'Maç detayı ›',
                  style: TextStyle(
                    color: Color(0xB3FFFFFF),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: compact ? 4 : 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              side(true),
              SizedBox(
                width: 104,
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    Text(
                      score
                          ? '${m['home_score'] ?? 0} – ${m['away_score'] ?? 0}'
                          : (time.isEmpty ? '–' : time),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dateText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFE2E8F0),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              side(false),
            ],
          ),
          if ((m['pitch'] ?? '').toString().trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '${m['pitch']}',
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
            ),
          ],
        ],
      ),
    );
    return onTap == null ? head : InkWell(onTap: onTap, child: head);
  }

  /// Kontrol satırı: durum işareti, metin, sağda eylem.
  Widget _row(String state, String text, {String? sub, Widget? trailing}) {
    final (mark, color) = switch (state) {
      'ok' => ('✓', _greenText),
      'warn' => ('!', _amber),
      'bad' => ('!', _red),
      _ => ('○', _mid),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            child: Text(
              mark,
              style: TextStyle(color: color, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: text,
                children: [
                  if (sub != null)
                    TextSpan(
                      text: ' · $sub',
                      style: const TextStyle(color: _mid),
                    ),
                ],
              ),
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _link(String label, VoidCallback onTap, {Color? color}) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: color ?? _greenText,
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      visualDensity: VisualDensity.compact,
    ),
    onPressed: onTap,
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
  );

  Widget _streamRow(Map m, {required String okText}) {
    final url = ((m['youtube_url'] as String?) ?? '').trim();
    final id = '${m['id']}';
    if (url.isEmpty) {
      return _row(
        'warn',
        'Yayın linki yok',
        trailing: _link('Ekle', () => _media(id, liveLink: true)),
      );
    }
    final e = _embedCache[url];
    if (e == _Embed.disabled || e == _Embed.missing) {
      return _row(
        'bad',
        'Yayın eklendi ama izlenemiyor',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Neden izlenemiyor',
              onPressed: () => _embedInfo(e!),
              icon: const Icon(Icons.info_outline_rounded, color: _red),
            ),
            _link('Değiştir', () => _media(id, liveLink: true), color: _red),
          ],
        ),
      );
    }
    return _row(e == null ? 'none' : 'ok', okText);
  }

  Widget _primary(String label, IconData icon, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SizedBox(
      height: 48,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _green,
          foregroundColor: const Color(0xFF04130D),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
      ),
    ),
  );

  /// Tamamlanmış maç: başlık + tek satır özet; "Ayrıntı" ile açılır.
  Widget _summary(Map m, Widget head, String text, {Widget? extra}) {
    final id = '${m['id']}';
    return _shell(
      head: head,
      children: [
        _row(
          'ok',
          text,
          trailing: _link('Ayrıntı', () => setState(() => _expanded.add(id))),
        ),
        ?extra,
      ],
    );
  }

  bool _streamOk(Map m) {
    final url = ((m['youtube_url'] as String?) ?? '').trim();
    if (url.isEmpty) return false;
    final e = _embedCache[url];
    return e != _Embed.disabled && e != _Embed.missing;
  }

  /// Sıradaki maç: tarih/saat, hafta, saha ve hakem bilgisi; dokununca detay.
  Widget _upCard(Map m) {
    final id = '${m['id']}';
    final pitch = '${m['pitch'] ?? ''}'.trim();
    final ref = '${m['referee'] ?? ''}'.trim();
    final undated = '${m['date'] ?? ''}'.trim().isEmpty;
    Widget info(IconData i, String t, {bool warn = false}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(i, size: 16, color: warn ? _amber : _mid),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t,
              style: TextStyle(
                color: warn ? _amber : Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    final postponed = m['status'] == 'postponed';
    // Erteleme nedeni (not 38).
    final why = postponed
        ? postponeReasonLabel(
            m['postpone_reason']?.toString(),
            m['postpone_note']?.toString(),
          )
        : null;
    // Tarihsiz ertelenen maç: yeni tarih verilene kadar saha/hakem satırları
    // gösterilmez.
    if (postponed && undated) {
      return _shell(
        head: _head(
          m,
          right: 'ERTELENDİ',
          rightColor: _amber,
          onTap: () => _openMatch(id),
          compact: true,
        ),
        children: [
          if (why != null) info(Icons.help_outline_rounded, 'Neden: $why'),
          info(
            Icons.event_busy_rounded,
            PanelPostpone.on(isAdmin: AppSession.of(context).value.isAdmin)
                ? 'Yeni tarih belirlenmedi · tarih verince maç günü '
                      'panelde görünür'
                : 'Yeni tarih belirlenmedi · fikstürden tarih verince maç '
                      'günü panelde görünür',
            warn: true,
          ),
          _statusRow(m),
        ],
      );
    }
    return _shell(
      head: _head(
        m,
        right: postponed ? 'ERTELENEN MAÇ' : null,
        rightColor: _amber,
        onTap: () => _openMatch(id),
        compact: true,
      ),
      children: [
        if (why != null)
          info(Icons.help_outline_rounded, 'Erteleme nedeni: $why'),
        if (undated)
          info(Icons.event_busy_rounded, 'Tarih/saat girilmemiş', warn: true),
        info(
          Icons.place_outlined,
          pitch.isEmpty ? 'Saha belirlenmedi' : pitch,
          warn: pitch.isEmpty,
        ),
        if (_refOn)
          info(
            Icons.sports_rounded,
            ref.isEmpty ? 'Hakem atanmadı' : ref,
            warn: ref.isEmpty,
          ),
        _statusRow(m),
      ],
    );
  }

  /// Maç öncesi hazır mı (esame, hakem, saha, saat, yayın).
  bool _preReady(Map m) {
    final need = _n(m, 'need_xi');
    return _n(m, 'xi_home') >= need &&
        _n(m, 'xi_away') >= need &&
        (((m['referee'] as String?) ?? '').trim().isNotEmpty || !_refOn) &&
        ((m['pitch'] as String?) ?? '').trim().isNotEmpty &&
        '${m['time'] ?? ''}'.isNotEmpty &&
        (!_liveOn || _streamOk(m));
  }

  /// Maç sonu işleri tamam mı (fotoğraf, kesit, an, haber, maçın oyuncusu).
  bool _postDone(Map m) {
    final hasStream = ((m['youtube_url'] as String?) ?? '').trim().isNotEmpty;
    return m['photo_home'] == true &&
        m['photo_away'] == true &&
        _n(m, 'moments') > 0 &&
        (_n(m, 'clips') > 0 || !hasStream) &&
        _n(m, 'km_pending') == 0 &&
        m['result_news'] == 'published' &&
        (m['motm'] == true || m['motm_tracked'] == false);
  }

  Widget _preCard(Map m) {
    final id = '${m['id']}';
    final referee = ((m['referee'] as String?) ?? '').trim();
    final pitch = ((m['pitch'] as String?) ?? '').trim();
    final postponed = m['status'] == 'postponed';
    final ready = _preReady(m);
    if (ready && !_expanded.contains(id)) {
      return _summary(
        m,
        _head(m, right: 'HAZIR ✓', rightColor: _greenText),
        'Esame, hakem, yayın, saat ve saha tamam',
        extra: _statusRow(m),
      );
    }
    final isAdmin = AppSession.of(context).value.isAdmin;
    final url = ((m['youtube_url'] as String?) ?? '').trim();
    final emb = url.isEmpty ? null : _embedCache[url];
    final broken = emb == _Embed.disabled || emb == _Embed.missing;
    final time = '${m['time'] ?? ''}'.trim();
    final news = m['preview_news'] == true;
    final newsCell = _cell(
      'MAÇ ÖNÜ HABERİ',
      news ? 'ok' : 'none',
      news
          ? 'Yayında'
          : (_autoPreview ? 'Otomatik · maç günü 09:00' : 'Otomatik kapalı'),
      news ? null : 'Oluştur',
      news ? null : () => _createPreviewNews(id),
    );
    return _shell(
      head: _head(
        m,
        right: postponed ? 'ERTELENEN MAÇ' : null,
        rightColor: _amber,
        onTap: () => _openMatch(id),
        compact: true,
      ),
      children: [
        _esameBand(m),
        ..._mediaRows([
          [
            if (_liveOn)
              _cell(
                'YAYIN LİNKİ',
                url.isEmpty ? 'warn' : (broken ? 'bad' : 'ok'),
                url.isEmpty ? 'Yok' : (broken ? 'İzlenemiyor' : 'Eklendi'),
                url.isEmpty ? 'Ekle' : 'Değiştir',
                () => _media(id, liveLink: true),
                color: broken ? _red : _greenText,
              ),
            if (_bcastOn) _crewCell(m, MediaCreditKind.broadcast),
          ],
          [
            if (_refOn)
              _cell(
                'HAKEM',
                referee.isEmpty ? 'warn' : 'ok',
                referee.isEmpty ? 'Atanmadı' : referee,
                referee.isEmpty ? 'Ata' : 'Değiştir',
                () => _referee(id),
              ),
            if (_photoOn) _crewCell(m, MediaCreditKind.photo),
          ],
        ]),
        _pairDivider(),
        _pair(
          _cell(
            'MAÇ SAATİ',
            time.isEmpty ? 'warn' : 'ok',
            time.isEmpty ? 'Belirlenmedi' : time,
            'Değiştir',
            () => _schedule(id),
          ),
          _cell(
            'SAHA',
            pitch.isEmpty ? 'warn' : 'ok',
            pitch.isEmpty ? 'Belirlenmedi' : pitch,
            _bulkOn && pitch.isEmpty ? 'Ata' : 'Değiştir',
            () => _bulkOn ? _bulk(BulkAssignKind.pitch, id) : _schedule(id),
          ),
        ),
        _pairDivider(),
        // Ertelenen maçın afişi yalnız admin: diğerlerinde yalnız haber.
        if (postponed && !isAdmin)
          newsCell
        else
          _pair(
            newsCell,
            _cell(
              isAdmin ? 'MAÇ ÖNÜ AFİŞ / VİDEO' : 'MAÇ ÖNÜ AFİŞİ',
              'none',
              isAdmin ? 'Afiş / Video' : 'Afiş',
              'Paylaş',
              () => _share(m),
            ),
          ),
        _primary('Maçı Yönet', Icons.sports_rounded, () => _openMatch(id)),
        _statusRow(m),
      ],
    );
  }

  /// Satırlar (1-2 hücre): boş satır atlanır, tek hücre tam genişlik olur.
  List<Widget> _mediaRows(List<List<Widget>> rows) => [
    for (final r in rows)
      if (r.isNotEmpty) ...[
        _pairDivider(),
        r.length == 1 ? r.first : _pair(r[0], r[1]),
      ],
  ];

  /// Maç önü haberini elle oluşturur (otomatik kapalı ya da vakit gelmemiş).
  Future<void> _createPreviewNews(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc('create_preview_news', params: {'p_match_id': id});
      messenger.showSnackBar(
        const SnackBar(content: Text('Maç önü haberi oluşturuldu.')),
      );
      _loadMatches();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Haber oluşturulamadı.')),
      );
    }
  }

  // ---- Medya ekibi (yayıncı / fotoğrafçı) ----

  /// Maç → o maçta görünen kişi adları (tür başına).
  Map<String, Map<MediaCreditKind, List<String>>> _crew = {};

  Future<void> _loadCrew(List<Map<String, dynamic>> list) async {
    final s = _scope;
    if (s == null || list.isEmpty) return;
    try {
      final pool = await MediaCreditFeed.fetch(s.leagueId);
      final rows = await _sb
          .from('matches')
          .select('id, media_crew_custom, match_media_crew(credit_id)')
          .inFilter('id', [for (final m in list) '${m['id']}']);
      final out = <String, Map<MediaCreditKind, List<String>>>{};
      for (final r in rows) {
        final crew = (
          custom: r['media_crew_custom'] == true,
          ids: {
            for (final x in (r['match_media_crew'] as List? ?? const []))
              (x as Map)['credit_id'].toString(),
          },
        );
        out['${r['id']}'] = {
          for (final k in MediaCreditKind.values)
            k: [for (final c in MatchMediaCrew.resolve(pool, crew, k)) c.name],
        };
      }
      if (mounted) setState(() => _crew = out);
    } catch (_) {}
  }

  Future<void> _editCrew(String id, MediaCreditKind kind) async {
    final m = await _model(id);
    if (m == null || !mounted) return;
    await showMatchCrewSheet(context, m, kind: kind);
    _loadMatches();
  }

  Widget _crewCell(Map m, MediaCreditKind kind) {
    final id = '${m['id']}';
    final names = _crew[id]?[kind] ?? const <String>[];
    return _cell(
      kind.label.trUpper,
      names.isEmpty ? 'warn' : 'ok',
      names.isEmpty ? 'Atanmadı' : names.join(', '),
      names.isEmpty ? 'Ata' : 'Değiştir',
      () => _editCrew(id, kind),
    );
  }

  // ---- Maç öncesi: esame bandı ve çift satırlar ----

  static const _hair = Color(0x14FFFFFF);

  Widget _pairDivider() => const Divider(height: 1, thickness: 1, color: _hair);

  /// Sığdığı kadar yan yana: dar ekran ya da büyük yazıda alt alta geçer.
  Widget _pair(Widget a, Widget b) => LayoutBuilder(
    builder: (context, c) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (c.maxWidth >= 300 * scale) {
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: a),
              const VerticalDivider(width: 1, thickness: 1, color: _hair),
              Expanded(child: b),
            ],
          ),
        );
      }
      return Column(children: [a, _pairDivider(), b]);
    },
  );

  /// Etiket + durum + (sağda) eylem yazısı; hücrenin tamamına dokunulur.
  Widget _cell(
    String label,
    String state,
    String value,
    String? action,
    VoidCallback? onTap, {
    Color? color,
  }) {
    final (mark, mc) = switch (state) {
      'ok' => ('✓ ', _greenText),
      'warn' => ('! ', _amber),
      'bad' => ('! ', _red),
      _ => ('○ ', _mid),
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: _mid,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      text: mark,
                      style: TextStyle(color: mc, fontWeight: FontWeight.w900),
                      children: [
                        TextSpan(
                          text: value,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: 6),
              Text(
                action,
                style: TextStyle(
                  color: color ?? _greenText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// İki takımın esame durumu tek bantta; her yarı kendi takımının esamesini
  /// açar (girilmişse düzenleme, eksikse giriş).
  Widget _esameBand(Map m) {
    final need = _n(m, 'need_xi');
    Widget half(bool home) {
      final xi = _n(m, home ? 'xi_home' : 'xi_away');
      final name = shortTeamName('${m[home ? 'home' : 'away'] ?? ''}');
      final done = xi >= need;
      return _cell(
        name.trUpper,
        done ? 'ok' : 'warn',
        done ? 'Esame $xi/$need' : (xi == 0 ? 'Esame yok' : 'İlk 11 $xi/$need'),
        done ? 'Düzenle' : 'Ekle',
        () => _openEsame(m, home, scan: false),
      );
    }

    return _pair(half(true), half(false));
  }

  Widget _liveCard(Map m) {
    final id = '${m['id']}';
    final mine = m['controller_me'] == true;
    final who = (m['controller'] as String?) ?? '';
    final half = m['status'] == 'halftime';
    return _shell(
      border: _green,
      head: _head(
        m,
        right: half ? 'DEVRE ARASI' : '● CANLI',
        rightColor: half ? _amber : _red,
        score: true,
        onTap: () => _openMatch('${m['id']}'),
      ),
      children: [
        _row(
          mine ? 'ok' : (who.isEmpty ? 'warn' : 'none'),
          mine
              ? 'Yönetim sende'
              : who.isEmpty
              ? 'Yönetim boşta'
              : 'Yöneten',
          sub: mine || who.isEmpty ? null : who,
        ),
        _streamRow(m, okText: 'Yayın açık'),
        _primary(
          mine ? 'Maça git · olay gir' : 'Maçı aç · yönetimi al',
          mine ? Icons.sports_soccer_rounded : Icons.sports_rounded,
          () => _openMatch(id, tab: 1),
        ),
      ],
    );
  }

  /// Maç özeti satırı (2026-12-31): eksik / onaysız gol ya da oylanmamış an
  /// varken "Özeti Hazırla" (uyarı + Eksik Golü Bul + Yine De Hazırla).
  Widget _summaryPrepRow(Map m, SummaryWaiting w) {
    Future<void> open() async {
      final s = _scope;
      if (s == null) return;
      final changed = await showSummaryPrepSheet(
        context,
        matchId: '${m['id']}',
        leagueId: s.leagueId,
        home: '${m['home'] ?? ''}',
        away: '${m['away'] ?? ''}',
      );
      if (changed && mounted) _loadMatches();
    }

    final detail = _link('Ayrıntı', open);
    return switch (w.summary) {
      'approved' => _row('ok', 'Maç özeti onaylandı'),
      'pending' => _row('warn', 'Maç özeti onay bekliyor', trailing: detail),
      'regenerate' => _row('none', 'Maç özeti hazırlanıyor', trailing: detail),
      _ when w.finding => _row('none', 'Eksik gol aranıyor…', trailing: detail),
      _ when w.needsAction => _row(
        'warn',
        'Maç özeti bekliyor',
        sub: w.issueText,
        trailing: _link('Özeti Hazırla', open),
      ),
      _ => _row('none', 'Maç özeti hazırlanıyor', trailing: detail),
    };
  }

  Widget _postCard(Map m) {
    final id = '${m['id']}';
    final ph = m['photo_home'] == true, pa = m['photo_away'] == true;
    final moments = _n(m, 'moments');
    final videos = _n(m, 'videos');
    final clips = _n(m, 'clips');
    final clipsPending = _n(m, 'clips_pending');
    final km = _n(m, 'km');
    final kmPending = _n(m, 'km_pending');
    final showMoments = m['moments_on'] == true || km + kmPending > 0;
    final checked = m['clips_checked'] == true;
    // Sezonda Maçın Adamı tutulmuyorsa satır gösterilmez, tamam sayılır.
    final motmTracked = m['motm_tracked'] != false;
    final clip = m['clip_status'] as String?;
    final news = m['result_news'] as String?;
    final motm = m['motm'] == true;
    final hasStream = ((m['youtube_url'] as String?) ?? '').trim().isNotEmpty;
    final done = _postDone(m);
    if (done && !_expanded.contains(id)) {
      return _summary(
        m,
        _head(m, right: 'TAMAM ✓', rightColor: _greenText, score: true),
        'Fotoğraflar, kesitler, haber ve maçın oyuncusu tamam',
      );
    }
    Widget tile(String title, String sub, String state, VoidCallback onTap) {
      final (bg, fg) = switch (state) {
        'ok' => (const Color(0xFF0F2E25), const Color(0xFF6EE7B7)),
        'bad' => (const Color(0xFF2A1416), const Color(0xFFFCA5A5)),
        'none' => (const Color(0xFF243044), _mid),
        _ => (const Color(0xFF2A1D0B), _amber),
      };
      return Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Tek satır: yazı büyükse (%120) sığacak kadar küçülür.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    sub,
                    maxLines: 1,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget row(List<Widget> items) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: items[i]),
          ],
        ],
      ),
    );

    Widget pair(Widget a, Widget? b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: a),
          const SizedBox(width: 8),
          Expanded(child: b ?? const SizedBox.shrink()),
        ],
      ),
    );

    return _shell(
      head: _head(
        m,
        right: 'MAÇ SONU',
        rightColor: Colors.white,
        score: true,
        onTap: () => _openMatch(id),
      ),
      children: [
        const SizedBox(height: 6),
        // İki sütunlu kutular; yükseklik yazı boyutuna göre (yazı %120'de de
        // taşmaz). Gol kesitleri ile önemli anlar yan yana.
        pair(
          tile(
            'Takım fotosu',
            ph && pa
                ? 'İki takım ✓'
                : '${ph ? '✓' : '✗'} ev · ${pa ? '✓' : '✗'} dep',
            ph && pa ? 'ok' : 'warn',
            // Maçta fotoğraf varsa aralarından seçilir; yoksa yükleme.
            () => moments > 0 || ph || pa
                ? _teamPhoto(m)
                : _media(id, type: 'Takım Fotosu'),
          ),
          tile(
            'Maçtan fotoğraflar',
            moments == 0 ? 'Yok · Ekle' : '$moments fotoğraf',
            moments == 0 ? 'warn' : 'ok',
            () => _media(id, type: 'Önemli An'),
          ),
        ),
        const SizedBox(height: 8),
        // Gol kesitleri, önemli anlar ve röportajlar tek satırda.
        row([
          tile(
            'Gol kesitleri',
            clips > 0 || clipsPending > 0
                ? [
                    if (clips > 0) '$clips ✓',
                    if (clipsPending > 0) '$clipsPending ✗',
                  ].join('  ')
                : !hasStream
                ? 'Yayın yok'
                : switch (clip) {
                    'failed' => 'Taranamadı',
                    'retry' => 'Yeniden denenecek',
                    'running' => 'Taranıyor…',
                    'pending' => 'Sırada',
                    _ => 'Yok · Bul',
                  },
            clipsPending > 0
                ? 'warn'
                : clips > 0
                ? 'ok'
                : clip == 'failed'
                ? 'bad'
                : 'warn',
            () => _clips(m),
          ),
          if (showMoments)
            tile(
              'Önemli anlar',
              km + kmPending == 0
                  ? 'Yok'
                  : [
                      if (km > 0) '$km ✓',
                      if (kmPending > 0) '$kmPending ✗',
                    ].join('  '),
              kmPending > 0
                  ? 'warn'
                  : km > 0
                  ? 'ok'
                  : 'none',
              () => _keyMoments(m),
            ),
          tile(
            'Röportajlar',
            videos == 0 ? 'Yok · Ekle' : '$videos video',
            videos == 0 ? 'none' : 'ok',
            () => _interview(m),
          ),
        ]),
        // Kontrol edilince (elle ya da hepsi onaylıysa 1 saat sonra
        // otomatik) satır kalkar.
        if (hasStream && (clips > 0 || km > 0) && !checked)
          _row(
            checked ? 'ok' : 'warn',
            checked
                ? 'Kesitler kontrol edildi'
                : clipsPending + kmPending > 0
                ? 'Kesitler kontrol bekliyor · ${clipsPending + kmPending} onaysız'
                : 'Kesitler kontrol bekliyor',
            trailing: checked
                ? null
                : _link('Kontrol Ettim', () => _markChecked(m)),
          ),
        if (hasStream && _sumPrep[id] != null)
          _summaryPrepRow(m, _sumPrep[id]!),
        const SizedBox(height: 6),
        _row(
          news == 'published'
              ? 'ok'
              : news == 'pending'
              ? 'warn'
              : 'none',
          news == 'published'
              ? 'Maç sonucu haberi yayında'
              : news == 'pending'
              ? 'Maç sonucu haberi onay bekliyor'
              : news == 'off'
              ? 'Otomatik maç sonucu haberi kapalı'
              : 'Maç sonucu haberi yok',
          trailing: news == 'pending'
              ? _link('Gör', () => _openResultNews(id))
              : null,
        ),
        if (motmTracked)
          _row(
            motm ? 'ok' : 'warn',
            motm ? 'Maçın oyuncusu seçildi' : 'Maçın oyuncusu seçilmedi',
            trailing: motm ? null : _link('Seç', () => _openMatch(id, tab: 1)),
          ),
        if (hasStream) _streamRow(m, okText: 'Yayın kaydı izlenebilir'),
        _row(
          'none',
          'Sonuç afişi',
          trailing: _link('Paylaş', () => _poster(m)),
        ),
      ],
    );
  }
}

/// Yayınlanan bültendeki her en için Instagram gönderisi / Reels bağlantısı
/// (bültenin tek değiştirilebilen yeri; enin kartının 2. sayfası olur).
class _InstagramLinkForm extends StatefulWidget {
  const _InstagramLinkForm({required this.newsId, required this.awards});

  final String newsId;
  final List<({String kind, String title, String url})> awards;

  @override
  State<_InstagramLinkForm> createState() => _InstagramLinkFormState();
}

class _InstagramLinkFormState extends State<_InstagramLinkForm> {
  late final Map<String, TextEditingController> _c = {
    for (final a in widget.awards) a.kind: TextEditingController(text: a.url),
  };
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final changes = <String, String>{};
    for (final a in widget.awards) {
      final v = _c[a.kind]!.text.trim();
      if (v == a.url) continue;
      if (v.isNotEmpty && !isInstagramPostUrl(v)) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '${a.title}: Instagram gönderisi ya da Reels bağlantısı gir.',
            ),
          ),
        );
        return;
      }
      changes[a.kind] = v.isEmpty
          ? ''
          : (v.startsWith('http') ? v : 'https://$v').split('?').first;
    }
    if (changes.isEmpty) {
      nav.pop();
      return;
    }
    setState(() => _saving = true);
    try {
      for (final e in changes.entries) {
        await Supabase.instance.client.rpc(
          'set_week_award_instagram',
          params: {
            'p_news_id': widget.newsId,
            'p_kind': e.key,
            'p_url': e.value,
          },
        );
      }
      nav.pop('Instagram videoları kaydedildi.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final msg = e is PostgrestException ? e.message : '$e';
      messenger.showSnackBar(SnackBar(content: Text('Kaydedilemedi: $msg')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminDialogCloseOverlay(
      onClose: _saving ? null : () => Navigator.of(context).pop(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AdminDialogHeader(
            icon: Icons.camera_alt_outlined,
            title: 'Instagram Videoları',
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminFieldGroup(
                    children: [
                      for (final a in widget.awards)
                        AdminFieldRow(
                          icon: Icons.link_rounded,
                          label: a.title,
                          child: TextField(
                            controller: _c[a.kind],
                            enabled: !_saving,
                            keyboardType: TextInputType.url,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                            cursorColor: kAdminAccent,
                            decoration: adminInlineInputDecoration(
                              hint: 'instagram.com/reel/…',
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      'Gönderi ya da Reels bağlantısı. Eklenen video, enin '
                      'kartının 2. sayfası olarak gösterilir. Boş bırakıp '
                      'kaydedersen kaldırılır.',
                      style: TextStyle(color: kAdminMuted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: AdminPrimaryButton(
              label: 'Kaydet',
              busy: _saving,
              onPressed: _saving ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}

/// Panel uyarı sekmesinin yanıp sönen ünlemi.
class _BlinkingBang extends StatefulWidget {
  const _BlinkingBang({required this.color, required this.blink});

  final Color color;
  final bool blink;

  @override
  State<_BlinkingBang> createState() => _BlinkingBangState();
}

class _BlinkingBangState extends State<_BlinkingBang>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.priority_high_rounded,
      size: 18,
      color: widget.color,
    );
    if (!widget.blink) return icon;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.25, end: 1).animate(_c),
      child: icon,
    );
  }
}
