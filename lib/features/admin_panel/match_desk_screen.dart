import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_accent.dart';
import '../../core/services/app_session.dart';
import '../../core/services/service_locator.dart';
import '../../core/utils/team_colors.dart';
import '../../core/utils/team_name.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_name_band.dart';
import '../../core/widgets/team_crest.dart';
import '../../screens/admin_pending_actions_screen.dart';
import '../admin/services/approval_service.dart';
import '../basketball/screens/basket_standings_view.dart';
import '../match/insights/match_insights.dart';
import '../match/models/match.dart';
import '../match/screens/esame_edit_screen.dart';
import '../match/screens/fixture_screen.dart';
import '../match/screens/match_details_screen.dart';
import '../match/utils/match_clock.dart';
import '../match/utils/match_flow.dart';
import '../match/widgets/match_control_bar.dart';
import '../match/widgets/match_schedule_dialog.dart';
import '../referees/match_referee_picker.dart';
import '../team/screens/groups_screen.dart';
import '../team/screens/tournament_teams_screen.dart';
import '../tournament/screens/formation_tab.dart';
import 'admin_panel_screen.dart';
import 'goal_clip_pending_screen.dart';
import 'key_moment_pending_screen.dart';
import 'match_summary_review_screen.dart';
import 'summary_prep_sheet.dart';
import '../../core/widgets/style_kit.dart';

const _page = Color(0xFF0A1426);
const _pane = Color(0xFF0E1A31);
const _card = Color(0xFF14254A);
const _cardSel = Color(0xFF1B2F56);
const _line = Color(0x1FC0C7D1);
const _txt = Color(0xFFE8EDF5);
const _mut = Color(0xFFA7B3C6);
const _silver = Color(0xFFC0C7D1);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFFBBF24);
const _okText = Color(0xFF86EFAC);
const _warnText = Color(0xFFFDE68A);

const _days = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];
const _months = [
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

String _dayLabel(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

String _s(Map? r, String k) => (r?[k] ?? '').toString().trim();
int _n(Map? r, String k) => (r?[k] as num?)?.toInt() ?? 0;
DateTime? _date(Map r) => DateTime.tryParse(_s(r, 'date'));
String _time(Map r) {
  final t = _s(r, 'time');
  return t.length >= 5 ? t.substring(0, 5) : t;
}

/// Maç Masası: geniş ekranda (yatay tablet, bilgisayar) maç günü tek
/// ekranda. Solda maç sırası, ortada canlı saha (tam ekran sahayla aynı
/// giriş: oyuncuya dokun / fareyle üstüne gel / klavye komutu), sağda maç
/// akışı, otomatik işler ve sıradaki maçın hazırlığı. Yetki ve maç listesi
/// Yönetim Paneli'yle aynı (admin_panel_scope / admin_panel_matches); olay
/// girişi maç detayındaki gibi yalnız yönetimi alan yetkilide açık.
class MatchDeskScreen extends StatefulWidget {
  const MatchDeskScreen({super.key, this.leagueId});

  /// Açılışta seçilecek turnuva (yetki yoksa ilki).
  final String? leagueId;

  /// Masa geniş ekran içindir: tablet ya da bilgisayar.
  static bool fits(BuildContext context) {
    final s = MediaQuery.sizeOf(context);
    return s.width >= 900 || s.shortestSide >= 600;
  }

  /// Web'de yonetim.ligmasasi.com/masa adresiyle açıldı: giriş ve masa web
  /// ekranı olarak gelir; masa geçişsiz açılır, uygulama ana sayfası görünmez.
  static final bool webEntry =
      kIsWeb &&
      Uri.base.pathSegments.isNotEmpty &&
      Uri.base.pathSegments.first == 'masa';

  /// /masa: masa uygulamanın ilk sayfası (giriş sonrası da bu açılır).
  static Route<void> rootRoute() => PageRouteBuilder<void>(
    settings: const RouteSettings(name: 'MatchDeskScreen'),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => const MatchDeskScreen(),
  );

  /// /masa'da masa ilk sayfayken "Uygulamaya geç" (main.dart verir).
  static VoidCallback? onOpenApp;

  static Future<void> open(BuildContext context, {String? leagueId}) =>
      Navigator.of(context).push(
        webEntry
            ? PageRouteBuilder<void>(
                settings: const RouteSettings(name: 'MatchDeskScreen'),
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (_, _, _) => MatchDeskScreen(leagueId: leagueId),
              )
            : MaterialPageRoute<void>(
                settings: const RouteSettings(name: 'MatchDeskScreen'),
                builder: (_) => MatchDeskScreen(leagueId: leagueId),
              ),
      );

  @override
  State<MatchDeskScreen> createState() => _MatchDeskScreenState();
}

class _MatchDeskScreenState extends State<MatchDeskScreen> {
  final _sb = Supabase.instance.client;
  final _kb = LivePitchKeyboard();
  ModalRoute<dynamic>? _route;

  List<({String id, String name})> _scopes = const [];
  String? _leagueId;
  Map<String, dynamic>? _league;
  bool _refOn = true;
  List<Map<String, dynamic>> _rows = const [];
  List<Map<String, dynamic>> _upcoming = const [];

  /// Yakın tarihte maç yoksa (son 3 gün, bugün, gelecek hafta) masa boş
  /// kalmasın: turnuvanın son oynanan maçı sahada gösterilir.
  String? _lastPlayedId;

  /// Üst sekmeler: 0 Maç Günü, 1 Fikstür, 2 Puan Durumu, 3 Takımlar,
  /// 4 Onaylar.
  int _tab = 0;

  /// Turnuvanın bekleyen talepleri (sağda kutu, Onaylar sekmesinde sayı).
  final _approvals = ApprovalService();
  List<PendingAction> _pending = const [];

  /// Video onayları (2026-12-27): onay bekleyen gol videosu, önemli an,
  /// maç özeti sayıları (Onaylar sekmesinin üstünde satırlar).
  ({int goal, int moment, int summary, int prep}) _videoPend = (
    goal: 0,
    moment: 0,
    summary: 0,
    prep: 0,
  );
  Map<String, String> _pendNames = const {};
  bool _pendBusy = false;

  /// Fikstür / Puan Durumu için aktif sezonlar ve seçili sezonun grupları.
  List<({String id, String name})> _seasons = const [];
  String? _seasonId;
  List<({String id, String name})> _groups = const [];
  String? _groupId;
  String? _seasonsFor;
  bool _loading = true;
  String? _error;

  String? _selId;
  Stream<MatchModel>? _matchStream;
  Stream<List<Map<String, dynamic>>>? _eventsStream;
  final Map<String, Map<String, dynamic>> _teams = {};
  final Set<String> _teamLoading = {};
  final Set<String> _teamFailed = {};

  /// Seçili maçın yönetimi bende mi (MatchControlBar).
  bool _hasControl = false;

  /// Seçili maçın puan / önemli an kuralları (OLAY için).
  MatchInsights? _ins;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Web'de sağ tık tarayıcı menüsünü açmasın (sahada sağ tık: olaylar).
    if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
    _loadScope();
    // Masanın kendi başlığı var: turnuva bandı gizlenir (web'de masa tüm
    // pencereyi kullanır, bkz. LeagueSwitchScope.webWide).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _route = ModalRoute.of(context);
      LeagueSwitchScope.setBandHidden(_route, true);
      // İlk sayfa olarak açıldığında adı yok: web'de tam pencere kaydı.
      LeagueSwitchScope.setWebWide(_route, true);
    });
    // Maç durumları (başladı, bitti, esame girildi) yarım dakikada bir.
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _loadMatches());
  }

  @override
  void dispose() {
    _poll?.cancel();
    LeagueSwitchScope.setBandHidden(_route, false);
    LeagueSwitchScope.setWebWide(_route, false);
    if (kIsWeb) unawaited(BrowserContextMenu.enableContextMenu());
    super.dispose();
  }

  // ------------------------------------------------------------ veri

  Future<void> _loadScope() async {
    try {
      final raw = await _sb.rpc('admin_panel_scope');
      final list = <({String id, String name})>[
        for (final r in (raw as List? ?? const []))
          if (r is Map) (id: '${r['league_id']}', name: '${r['name'] ?? ''}'),
      ];
      if (!mounted) return;
      final want = widget.leagueId ?? ActiveTournament.currentLeagueId.value;
      setState(() {
        _scopes = list;
        _leagueId = list.isEmpty
            ? null
            : list.firstWhere((e) => e.id == want, orElse: () => list.first).id;
      });
      await _loadLeague();
      await _loadMatches();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Maçlar yüklenemedi. Bağlantıyı kontrol edin.';
        });
      }
    }
  }

  Future<void> _loadLeague() async {
    final id = _leagueId;
    if (id == null) return;
    try {
      final r = await _sb
          .from('leagues')
          .select(
            'id, name, short_name, logo_url, theme_primary, theme_secondary, '
            'sport, auto_result_news',
          )
          .eq('id', id)
          .maybeSingle();
      var refOn = true;
      try {
        final ss = await _sb
            .from('seasons')
            .select('referees_tracked')
            .eq('league_id', id)
            .eq('is_active', true);
        if (ss.isNotEmpty) {
          refOn = ss.any((x) => x['referees_tracked'] != false);
        }
      } catch (_) {}
      if (!mounted || id != _leagueId) return;
      setState(() {
        _league = r;
        _refOn = refOn;
      });
    } catch (_) {}
  }

  Future<void> _loadMatches() async {
    final id = _leagueId;
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final raw = await _sb.rpc(
        'admin_panel_matches',
        params: {'p_league_id': id, 'p_region_id': null},
      );
      var up = <Map<String, dynamic>>[];
      try {
        final rawUp = await _sb.rpc(
          'admin_panel_upcoming',
          params: {'p_league_id': id, 'p_region_id': null},
        );
        up = [
          for (final r in (rawUp as List? ?? const []))
            if (r is Map) Map<String, dynamic>.from(r),
        ];
      } catch (_) {}
      if (!mounted || id != _leagueId) return;
      final rows = [
        for (final r in (raw as List? ?? const []))
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      String? last;
      if (rows.isEmpty && !up.any((r) => _date(r) != null)) {
        try {
          final l = await _sb
              .from('matches')
              .select('id')
              .eq('league_id', id)
              .eq('status', 'finished')
              .isFilter('deleted_at', null)
              .order('match_date', ascending: false)
              .limit(1);
          if (l.isNotEmpty) last = '${l.first['id']}';
        } catch (_) {}
        if (!mounted || id != _leagueId) return;
      }
      setState(() {
        _rows = rows;
        _upcoming = up;
        _lastPlayedId = last;
        _loading = false;
        _error = null;
      });
      final sel = _selId;
      if (sel == null || (_rowOf(sel) == null && sel != _lastPlayedId)) {
        _select(_defaultSelection());
      }
      unawaited(_loadPending());
      unawaited(_loadVideoPending());
      if (_seasonsFor != id) unawaited(_loadSeasons());
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error ??= 'Maçlar yüklenemedi. Bağlantıyı kontrol edin.';
        });
      }
    }
  }

  Future<void> _loadVideoPending() async {
    final id = _leagueId;
    if (id == null) return;
    Future<int> safe(Future<int> f) => f.catchError((Object _) => 0);
    final r = await Future.wait([
      safe(GoalClipPendingScreen.pendingCount(id)),
      safe(KeyMomentPendingScreen.pendingCount(id)),
      safe(MatchSummaryReviewScreen.pendingCount(id)),
      safe(SummaryPrepListScreen.waitingCount(id)),
    ]);
    if (!mounted || id != _leagueId) return;
    setState(
      () => _videoPend = (goal: r[0], moment: r[1], summary: r[2], prep: r[3]),
    );
  }

  Future<void> _loadPending() async {
    final id = _leagueId;
    if (id == null) return;
    try {
      final list = await _approvals.fetchPendingActions(leagueId: id);
      final names = <String, String>{..._pendNames};
      final teamIds = {
        for (final a in list)
          if (a.teamId.isNotEmpty && !names.containsKey(a.teamId)) a.teamId,
      };
      final playerIds = {
        for (final a in list)
          if (a.playerId != null && !names.containsKey(a.playerId)) a.playerId!,
      };
      if (teamIds.isNotEmpty) {
        final t = await _sb
            .from('teams')
            .select('id, name')
            .inFilter('id', teamIds.toList());
        for (final r in t) {
          names['${r['id']}'] = '${r['name'] ?? ''}';
        }
      }
      if (playerIds.isNotEmpty) {
        final p = await _sb
            .from('players_public')
            .select('id, name, surname')
            .inFilter('id', playerIds.toList());
        for (final r in p) {
          names['${r['id']}'] = '${r['name'] ?? ''} ${r['surname'] ?? ''}'
              .trim();
        }
      }
      if (!mounted || id != _leagueId) return;
      setState(() {
        _pending = list;
        _pendNames = names;
      });
    } catch (_) {}
  }

  Future<void> _loadSeasons() async {
    final id = _leagueId;
    if (id == null) return;
    _seasonsFor = id;
    try {
      final rows = await _sb
          .from('seasons')
          .select('id, name')
          .eq('league_id', id)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('name');
      final list = [
        for (final r in rows) (id: '${r['id']}', name: '${r['name'] ?? ''}'),
      ];
      if (!mounted || id != _leagueId) return;
      setState(() => _seasons = list);
      final keep = list.any((x) => x.id == _seasonId);
      await _useSeason(keep ? _seasonId : list.firstOrNull?.id);
    } catch (_) {
      _seasonsFor = null;
    }
  }

  Future<void> _useSeason(String? seasonId) async {
    if (seasonId == null) return;
    try {
      final rows = await _sb
          .from('groups')
          .select('id, name')
          .eq('season_id', seasonId)
          .isFilter('deleted_at', null)
          .order('name');
      final list = [
        for (final r in rows) (id: '${r['id']}', name: '${r['name'] ?? ''}'),
      ];
      if (!mounted) return;
      setState(() {
        _seasonId = seasonId;
        _groups = list;
        if (!list.any((g) => g.id == _groupId)) _groupId = list.firstOrNull?.id;
      });
    } catch (_) {}
  }

  Map<String, dynamic>? _rowOf(String id) {
    for (final r in _rows) {
      if (_s(r, 'id') == id) return r;
    }
    for (final r in _upcoming) {
      if (_s(r, 'id') == id) return r;
    }
    return null;
  }

  /// Önce canlı maç, sonra bugünün sıradaki maçı, sonra son biten, sonra
  /// ilk ileri tarihli maç.
  String? _defaultSelection() {
    for (final r in _rows) {
      final st = _s(r, 'status');
      if (st == 'live' || st == 'halftime') return _s(r, 'id');
    }
    for (final r in _rows) {
      if (_s(r, 'status') == 'notStarted') return _s(r, 'id');
    }
    final fin = _rows.where((r) => _s(r, 'status') == 'finished').toList();
    if (fin.isNotEmpty) return _s(fin.last, 'id');
    for (final r in _upcoming) {
      if (_date(r) != null) return _s(r, 'id');
    }
    return _lastPlayedId;
  }

  void _select(String? id) {
    if (id == _selId && (_matchStream != null || id == null)) return;
    setState(() {
      _selId = id;
      _hasControl = false;
      _ins = null;
      _matchStream = id == null
          ? null
          : ServiceLocator.matchService.watchMatch(id);
      _eventsStream = id == null
          ? null
          : ServiceLocator.matchService.watchInlineMatchEvents(id);
    });
  }

  Future<void> _pickLeague() async {
    if (_scopes.length < 2) return;
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: _pane,
        title: const Text(
          'Turnuva Seç',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        children: [
          for (final s in _scopes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s.id),
              child: Text(
                s.name,
                style: TextStyle(
                  color: s.id == _leagueId ? Colors.white : _silver,
                  fontWeight: s.id == _leagueId
                      ? FontWeight.w800
                      : FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
    if (id == null || id == _leagueId || !mounted) return;
    setState(() {
      _leagueId = id;
      _league = null;
      _rows = const [];
      _upcoming = const [];
      _lastPlayedId = null;
      _pending = const [];
      _videoPend = (goal: 0, moment: 0, summary: 0, prep: 0);
      _seasons = const [];
      _seasonId = null;
      _groups = const [];
      _groupId = null;
      _seasonsFor = null;
      _loading = true;
      _selId = null;
      _matchStream = null;
      _eventsStream = null;
    });
    await _loadLeague();
    await _loadMatches();
  }

  /// Takım adları, armaları ve renkleri (masada bir kez okunur).
  void _ensureTeams(MatchModel m) {
    final need = [
      for (final t in [m.homeTeamId, m.awayTeamId])
        if (!_teams.containsKey(t) &&
            !_teamLoading.contains(t) &&
            !_teamFailed.contains(t))
          t,
    ];
    if (need.isEmpty) return;
    _teamLoading.addAll(need);
    _sb
        .from('teams')
        .select('id, name, logo_url, first_color, second_color')
        .inFilter('id', need)
        .then((rows) {
          if (!mounted) return;
          setState(() {
            for (final r in rows) {
              _teams['${r['id']}'] = Map<String, dynamic>.from(r);
            }
          });
        })
        .catchError((_) {
          // Okunamadıysa her çizimde yeniden istenmesin (liste satırı yeter).
          _teamFailed.addAll(need);
        })
        .whenComplete(() => _teamLoading.removeAll(need));
  }

  // ------------------------------------------------------------ tema

  Color get _primary =>
      parseHexColor(_league?['theme_primary']?.toString()) ??
      const Color(0xFF13223F);
  Color get _secondary =>
      parseHexColor(_league?['theme_secondary']?.toString()) ?? _silver;
  Color get _accent => AppAccent.fromTournament(_primary, _secondary);
  bool get _isBasketball => _s(_league, 'sport') == 'basketball';

  (String, String) _names(MatchModel m) {
    final r = _rowOf(m.id);
    String pick(String teamId, String key, String def) {
      final v = (_teams[teamId]?['name'] ?? r?[key] ?? '').toString().trim();
      return v.isEmpty ? def : v;
    }

    return (
      pick(m.homeTeamId, 'home', 'Ev Sahibi'),
      pick(m.awayTeamId, 'away', 'Deplasman'),
    );
  }

  (String, String) _logos(MatchModel m) {
    final r = _rowOf(m.id);
    String pick(String teamId, String key) =>
        (_teams[teamId]?['logo_url'] ?? r?[key] ?? '').toString().trim();
    return (pick(m.homeTeamId, 'home_logo'), pick(m.awayTeamId, 'away_logo'));
  }

  MatchSideColors _sides(MatchModel m) {
    final r = _rowOf(m.id);
    final h = _teams[m.homeTeamId], a = _teams[m.awayTeamId];
    return matchSideColors(
      homeFirst: (h?['first_color'] ?? r?['home_color'])?.toString(),
      homeSecond: h?['second_color']?.toString(),
      awayFirst: (a?['first_color'] ?? r?['away_color'])?.toString(),
      awaySecond: a?['second_color']?.toString(),
      fallback: _accent,
    );
  }

  /// Maçtan 1 saat öncesine kadar yönetim alınmaz (maç detayındaki kural).
  bool _beforeWindow(MatchModel m) {
    if (m.status != MatchStatus.notStarted &&
        m.status != MatchStatus.postponed) {
      return false;
    }
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    final t = RegExp(
      r'^(\d{1,2}):(\d{2})',
    ).firstMatch((m.matchTime ?? '').trim());
    if (d == null || t == null) return false;
    final start = DateTime(
      d.year,
      d.month,
      d.day,
      int.parse(t.group(1)!),
      int.parse(t.group(2)!),
    );
    return DateTime.now().isBefore(start.subtract(const Duration(hours: 1)));
  }

  // ------------------------------------------------------------ işlemler

  Future<void> _openDetails(MatchModel m, {int tab = 0}) async {
    final isAdmin = AppSession.of(context).value.isAdmin;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'MatchDetailsScreen'),
        builder: (_) => StyleScope(
          child: MatchDetailsScreen(
            match: m,
            isAdmin: isAdmin,
            initialTabIndex: tab,
          ),
        ),
      ),
    );
    _loadMatches();
  }

  Future<MatchModel?> _model(String id) async {
    try {
      return await ServiceLocator.matchService.watchMatch(id).first;
    } catch (_) {
      return null;
    }
  }

  Future<void> _openEsame(String matchId, bool home, String teamName) async {
    final m = await _model(matchId);
    if (m == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EsameEditScreen(
          match: m,
          teamId: home ? m.homeTeamId : m.awayTeamId,
          teamName: teamName,
          isHome: home,
        ),
      ),
    );
    _loadMatches();
  }

  Future<void> _referee(String matchId) async {
    final m = await _model(matchId);
    if (m == null || !mounted) return;
    await showMatchRefereePicker(context, m);
    _loadMatches();
  }

  Future<void> _schedule(String matchId) async {
    final m = await _model(matchId);
    if (m == null || !mounted) return;
    await showMatchScheduleDialog(
      context,
      match: m,
      onDataChanged: _loadMatches,
    );
  }

  /// Devre adımları (bant düğmesi): başlarken esame uyarısı, bitirirken
  /// skor onayı; kural sunucuda (advance_match_phase).
  Future<void> _runPhase(BuildContext ctx, MatchModel m, String action) async {
    final names = _names(m);
    if (action == 'start') {
      final ok = await confirmStartWithRosters(
        ctx,
        m,
        homeName: names.$1,
        awayName: names.$2,
        onOpenRoster: () => _openDetails(m, tab: 1),
      );
      if (!ok || !ctx.mounted) return;
    } else if (action == 'finish') {
      final ok = await showAdminConfirmDialog(
        context: ctx,
        title: 'Maçı Bitir',
        message: m.isKnockout
            ? 'Skor ${m.homeScore} - ${m.awayScore}'
                  '${m.hasPens ? ' (penaltılar ${m.homePens} - ${m.awayPens})' : ''}'
                  ' olarak kaydedilecek. Onaylıyor musunuz?'
            : 'Skor ${m.homeScore} - ${m.awayScore} olarak kaydedilecek ve '
                  'maç puan durumuna yansıyacak. Onaylıyor musunuz?',
        confirmLabel: 'BİTİR',
        destructive: false,
        icon: Icons.sports_score_rounded,
      );
      if (!ok) return;
    }
    try {
      await ServiceLocator.matchService.advanceMatchPhase(
        matchId: m.id,
        action: action,
      );
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text(e is PostgrestException ? e.message : '$e')),
        );
      }
    }
    _loadMatches();
  }

  Future<void> _moments(
    BuildContext ctx,
    MatchModel m,
    String teamId,
    String playerId,
  ) async {
    final ins = _ins;
    if (ins == null || !ins.rules.enabled) return;
    final names = _names(m);
    await openMatchMoments(
      ctx,
      match: m,
      insights: ins,
      homeName: names.$1,
      awayName: names.$2,
      teamId: teamId,
      playerId: playerId,
    );
  }

  bool _staff(MatchModel m) {
    final s = AppSession.of(context).value;
    return s.isAdmin || s.canManageLeague(m.leagueId) || s.isRegionOwner;
  }

  void _fullScreen(MatchModel m) {
    final names = _names(m), logos = _logos(m), sides = _sides(m);
    final moments = _staff(m) && (_ins?.rules.enabled ?? false);
    openLivePitch(
      context,
      match: m,
      homeName: names.$1,
      awayName: names.$2,
      homeColor: sides.home,
      awayColor: sides.away,
      homeLogo: logos.$1,
      awayLogo: logos.$2,
      onSummary: (ctx) => showMatchDetailPopup(ctx, m),
      onPhase: (ctx, action) => _runPhase(ctx, m, action),
      onOpenRoster: () => _openDetails(m, tab: 1),
      onMoments: moments
          ? (ctx, teamId, playerId) => _moments(ctx, m, teamId, playerId)
          : null,
    );
  }

  // ------------------------------------------------------------ ekran

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _page,
      body: Focus(
        autofocus: true,
        onKeyEvent: (node, e) => _kb.handle(e),
        child: SafeArea(
          child: StreamBuilder<MatchModel>(
            stream: _matchStream,
            builder: (context, ms) {
              final d = ms.data;
              final m = d != null && d.id == _selId ? d : null;
              if (m != null) _ensureTeams(m);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(m),
                  // Ölçü ekranın değil masanın alanı (web'de üstte başka
                  // sayfa açıkken masa dar sütunda kalır).
                  Expanded(
                    child: _tab == 0
                        ? LayoutBuilder(
                            builder: (context, k) => _body(m, k.biggest),
                          )
                        : _tabBody(),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _body(MatchModel? m, Size size) {
    if (size.width < 700 && size.shortestSide < 600) {
      return _message(
        Icons.screen_rotation_rounded,
        'Maç Masası tablet ve bilgisayar içindir',
        'Telefonda maç detayındaki Tam Ekran Saha ile olay girebilirsiniz.',
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _rows.isEmpty && _upcoming.isEmpty) {
      return _message(Icons.cloud_off_rounded, _error!, null);
    }
    if (_leagueId == null) {
      return _message(
        Icons.lock_outline_rounded,
        'Yönetebildiğiniz turnuva yok',
        'Maç Masası turnuva sahibi, bölge sorumlusu ve adminlere açıktır.',
      );
    }
    final center = _centerPane(m);
    final w = size.width;
    if (w >= 1180) {
      final lw = w >= 1360 ? 264.0 : 236.0;
      final rw = w >= 1360 ? 320.0 : 284.0;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _side(left: true, width: lw, child: _queue()),
          Expanded(child: center),
          _side(left: false, width: rw, child: _rightPane(m)),
        ],
      );
    }
    if (w >= 900 || w >= size.height) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _side(left: true, width: 228, child: _queue()),
          Expanded(child: center),
        ],
      );
    }
    // Dikey tablet: maçlar üstte yatay şerit.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: 62, child: _strip()),
        Expanded(child: center),
      ],
    );
  }

  /// Sol (maç listesi) / sağ (maçın akışı) bölme açık mı; cihazda saklanır.
  bool _leftOpen = true;
  bool _rightOpen = true;
  bool _sidesLoaded = false;

  static const _kLeft = 'desk_left_open';
  static const _kRight = 'desk_right_open';

  void _loadSides() {
    if (_sidesLoaded) return;
    _sidesLoaded = true;
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        _leftOpen = p.getBool(_kLeft) ?? true;
        _rightOpen = p.getBool(_kRight) ?? true;
      });
    });
  }

  void _toggleSide(bool left) {
    setState(() => left ? _leftOpen = !_leftOpen : _rightOpen = !_rightOpen);
    final v = left ? _leftOpen : _rightOpen;
    SharedPreferences.getInstance().then(
      (p) => p.setBool(left ? _kLeft : _kRight, v),
    );
  }

  /// Açılıp kapanan yan bölme: kapalıyken ince şerit + ok; açıkken
  /// bölmenin orta kenarında küçük kapatma oku.
  Widget _side({
    required bool left,
    required double width,
    required Widget child,
  }) {
    _loadSides();
    final open = left ? _leftOpen : _rightOpen;
    final icon = (open == left)
        ? Icons.chevron_left_rounded
        : Icons.chevron_right_rounded;
    final tip = left
        ? (open ? 'Maç Listesini Kapat' : 'Maç Listesini Aç')
        : (open ? 'Akışı Kapat' : 'Akışı Aç');
    final toggle = Tooltip(
      message: tip,
      child: Material(
        color: const Color(0xFF1B2A44),
        shape: const CircleBorder(side: BorderSide(color: _line)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _toggleSide(left),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, color: _mut, size: 20),
          ),
        ),
      ),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      width: open ? width : 34,
      decoration: BoxDecoration(
        border: Border(
          left: left ? BorderSide.none : const BorderSide(color: _line),
          right: left ? const BorderSide(color: _line) : BorderSide.none,
        ),
      ),
      child: open
          ? Stack(
              children: [
                // Açılırken genişlik büyürken içerik ezilmesin.
                Positioned.fill(
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: left
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      minWidth: width - 1,
                      maxWidth: width - 1,
                      child: child,
                    ),
                  ),
                ),
                Positioned(
                  bottom: 10,
                  left: left ? null : 6,
                  right: left ? 6 : null,
                  child: toggle,
                ),
              ],
            )
          : Column(
              children: [
                const SizedBox(height: 10),
                toggle,
                const SizedBox(height: 10),
                Expanded(
                  child: RotatedBox(
                    quarterTurns: left ? 3 : 1,
                    child: Center(
                      child: Text(
                        left ? 'MAÇLAR' : 'AKIŞ',
                        style: const TextStyle(
                          color: _mut,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _message(IconData icon, String title, String? sub) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _mut, size: 40),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 6),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _mut, fontSize: 13.5),
            ),
          ],
        ],
      ),
    ),
  );

  // ------------------------------------------------------------ başlık

  Widget _header(MatchModel? m) {
    final s = AppSession.of(context).value;
    final bg = _primary;
    final fg = AppAccent.onColorFor(bg);
    final soft = fg.withValues(alpha: 0.78);
    final name = _s(_league, 'short_name').isNotEmpty
        ? _s(_league, 'short_name')
        : _s(_league, 'name');
    final week = m?.week ?? (m == null ? null : _n(_rowOf(m.id), 'week'));
    final role = s.isAdmin
        ? 'Admin'
        : s.isLeagueOwner
        ? 'Kurucu Başkan'
        : s.isRegionOwner
        ? 'Bölge Sorumlusu'
        : 'Yönetici';
    final person = (s.displayName ?? '').trim();
    return Container(
      height: 60,
      padding: const EdgeInsets.only(left: 6, right: 12),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: _secondary, width: 2)),
      ),
      child: Row(
        children: [
          // /masa ile gelindiyse masa ana ekran: geri yerine uygulamaya geçiş.
          if (Navigator.of(context).canPop() ||
              (MatchDeskScreen.webEntry && MatchDeskScreen.onOpenApp != null))
            IconButton(
              tooltip: MatchDeskScreen.webEntry ? 'Uygulamaya geç' : 'Geri',
              onPressed: () => Navigator.of(context).canPop()
                  ? Navigator.of(context).maybePop()
                  : MatchDeskScreen.onOpenApp?.call(),
              icon: Icon(
                MatchDeskScreen.webEntry
                    ? Icons.phone_android_rounded
                    : Icons.arrow_back_rounded,
                color: fg,
              ),
            ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _scopes.length > 1 ? _pickLeague : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_s(_league, 'logo_url').isNotEmpty)
                    TeamCrest(
                      name: name,
                      logoUrl: _s(_league, 'logo_url'),
                      size: 38,
                    ),
                  const SizedBox(width: 10),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Text(
                          name.isEmpty ? 'Maç Masası' : name.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontWeight: FontWeight.w900,
                            fontSize: 16.5,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        week == null || week == 0
                            ? 'Maç Masası'
                            : 'Maç Masası · $week. Hafta',
                        style: TextStyle(
                          color: soft,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  if (_scopes.length > 1)
                    Icon(Icons.expand_more_rounded, color: soft, size: 20),
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: 28,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: soft.withValues(alpha: 0.35),
          ),
          if (MediaQuery.sizeOf(context).width >= 1380) ...[
            Icon(Icons.calendar_today_rounded, color: soft, size: 15),
            const SizedBox(width: 6),
            Text(
              _dayLabel(DateTime.now()),
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(width: 14),
          ],
          // Üst sekmeler (dar pencerede yana kayar).
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _tabBtn(0, 'Maç Günü', fg),
                  _tabBtn(1, 'Fikstür', fg),
                  _tabBtn(2, 'Puan Durumu', fg),
                  _tabBtn(3, 'Takımlar', fg),
                  _tabBtn(
                    4,
                    'Onaylar',
                    fg,
                    badge:
                        _pending.length +
                        _videoPend.goal +
                        _videoPend.moment +
                        _videoPend.summary +
                        _videoPend.prep,
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Yönetim Paneli',
            onPressed: () =>
                AdminPanelScreen.open(context, leagueId: _leagueId),
            icon: Icon(Icons.dashboard_customize_rounded, color: fg, size: 21),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 17,
            backgroundColor: _accent,
            child: Icon(
              Icons.person_rounded,
              size: 19,
              color: AppAccent.onColorFor(_accent),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (person.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    person,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              Text(
                role,
                style: TextStyle(
                  color: soft,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tabBtn(int i, String label, Color fg, {int badge = 0}) {
    final sel = _tab == i;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _tab = i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: sel ? fg.withValues(alpha: 0.14) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: sel ? fg : fg.withValues(alpha: 0.8),
                  fontWeight: sel ? FontWeight.w900 : FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              if (badge > 0) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _red,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$badge',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ sekmeler

  /// Fikstür, Puan Durumu, Takımlar ve Onaylar: uygulamanın ekranları masanın
  /// ortasında, okunur genişlikte.
  Widget _tabBody() {
    final id = _leagueId;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (id == null) {
      return _message(
        Icons.lock_outline_rounded,
        'Yönetebildiğiniz turnuva yok',
        'Maç Masası turnuva sahibi, bölge sorumlusu ve adminlere açıktır.',
      );
    }
    Widget framed(Widget child, {bool seasonBar = false}) => ColoredBox(
      color: _page,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 1040),
          decoration: const BoxDecoration(
            color: _pane,
            border: Border.symmetric(vertical: BorderSide(color: _line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (seasonBar) _seasonBar(),
              Expanded(child: ClipRect(child: child)),
            ],
          ),
        ),
      ),
    );
    switch (_tab) {
      case 1:
      case 2:
        final sid = _seasonId;
        final gid = _groupId;
        if (sid == null || gid == null) {
          return _seasonsFor == id && _seasons.isEmpty
              ? _message(
                  Icons.event_busy_rounded,
                  'Aktif sezon yok',
                  'Sezonlar Yönetim Paneli\'nden açılır.',
                )
              : const Center(child: CircularProgressIndicator());
        }
        if (_tab == 1) {
          return framed(
            FixtureView(
              key: ValueKey('fx|$sid|$gid'),
              leagueId: id,
              seasonId: sid,
              groupId: gid,
              accent: _accent,
            ),
            seasonBar: true,
          );
        }
        return framed(
          _isBasketball
              ? BasketStandingsView(
                  key: ValueKey('bst|$sid|$gid'),
                  seasonId: sid,
                  groupId: gid,
                  leagueId: id,
                )
              : StandingsView(
                  key: ValueKey('st|$sid|$gid'),
                  leagueId: id,
                  seasonId: sid,
                  groupId: gid,
                ),
          seasonBar: true,
        );
      case 3:
        return framed(
          TournamentTeamsScreen(key: ValueKey('tm|$id'), leagueId: id),
        );
      default:
        return framed(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _videoApprovals(id),
              const Expanded(child: AdminPendingActionsScreen()),
            ],
          ),
        );
    }
  }

  /// Onaylar sekmesinin üstü (2026-12-27): gol videosu, önemli an ve maç
  /// özeti onayları; uygulamadaki ekranlar açılır, dönünce sayılar tazelenir.
  Widget _videoApprovals(String leagueId) {
    Widget row(
      IconData icon,
      Color color,
      String label,
      int count,
      Future<void> Function() open,
    ) => InkWell(
      onTap: () async {
        await open();
        if (mounted) unawaited(_loadVideoPending());
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: _txt,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              count > 0 ? '$count bekliyor' : 'Bekleyen yok',
              style: TextStyle(
                color: count > 0 ? _amber : _mut,
                fontWeight: count > 0 ? FontWeight.w800 : FontWeight.w500,
                fontSize: 13,
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _mut),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text(
            'VİDEO ONAYLARI',
            style: TextStyle(
              color: _mut,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
        ),
        row(
          Icons.sports_soccer_rounded,
          const Color(0xFF22C55E),
          'Gol Videosu Onayı',
          _videoPend.goal,
          () => GoalClipPendingScreen.open(context, leagueId),
        ),
        row(
          Icons.star_rounded,
          _amber,
          'Önemli An Onayı',
          _videoPend.moment,
          () => KeyMomentPendingScreen.open(context, leagueId),
        ),
        row(
          Icons.movie_filter_outlined,
          const Color(0xFFF5B700),
          'Maç Özeti Onayı',
          _videoPend.summary,
          () => MatchSummaryReviewScreen.open(context, leagueId),
        ),
        // 2026-12-31: eksik / onaysız gol ya da oylanmamış an yüzünden özeti
        // bekleyen maçlar (Eksik Golü Bul, Yine De Hazırla).
        row(
          Icons.playlist_add_check_rounded,
          const Color(0xFF38BDF8),
          'Maç Özeti Hazırlığı',
          _videoPend.prep,
          () => SummaryPrepListScreen.open(context, leagueId),
        ),
      ],
    );
  }

  /// Birden çok sezon (kategori) ya da grup varsa seçim satırı.
  Widget _seasonBar() {
    if (_seasons.length <= 1 && _groups.length <= 1) {
      return const SizedBox.shrink();
    }
    Widget pill(String label, bool sel, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: sel ? _accent : _card,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: sel ? AppAccent.onColorFor(_accent) : _silver,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
            ),
          ),
        ),
      ),
    );
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (_seasons.length > 1)
            for (final x in _seasons)
              Center(
                child: pill(x.name, x.id == _seasonId, () => _useSeason(x.id)),
              ),
          if (_seasons.length > 1 && _groups.length > 1)
            const SizedBox(width: 10),
          if (_groups.length > 1)
            for (final g in _groups)
              Center(
                child: pill(
                  g.name,
                  g.id == _groupId,
                  () => setState(() => _groupId = g.id),
                ),
              ),
        ],
      ),
    );
  }

  /// Sağ bölmede bekleyen ilk talep: tek tıkla onay / red.
  List<Widget> _pendingSection() {
    if (_pending.isEmpty) return const [];
    final a = _pending.first;
    final team = _pendNames[a.teamId] ?? '';
    final who =
        a.newPlayerName ?? (a.playerId == null ? null : _pendNames[a.playerId]);
    final jersey = a.jerseyNumber;
    final sub = [
      ?who,
      if (jersey != null) '$jersey numara',
      if ((a.submitterLabel ?? '').isNotEmpty) a.submitterLabel!,
    ].join(' · ');
    return [
      const SizedBox(height: 14),
      _cap(
        'Onay bekleyen · ${_pending.length}',
        trailing: InkWell(
          onTap: () => setState(() => _tab = 4),
          child: Text(
            'Tümü',
            style: TextStyle(
              color: _accent,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
      _box(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              team.isEmpty ? a.typeLabel : '${a.typeLabel} · $team',
              style: const TextStyle(
                color: _txt,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(sub, style: const TextStyle(color: _mut, fontSize: 12.5)),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _accent,
                      foregroundColor: AppAccent.onColorFor(_accent),
                    ),
                    onPressed: _pendBusy ? null : () => _review(a, true),
                    child: const Text(
                      'Onayla',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _txt,
                      side: const BorderSide(color: _line),
                    ),
                    onPressed: _pendBusy ? null : () => _review(a, false),
                    child: const Text(
                      'Reddet',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _review(PendingAction a, bool approve) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? 'Talep onaylansın mı?' : 'Talep reddedilsin mi?'),
        content: Text(a.typeLabel),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(approve ? 'Onayla' : 'Reddet'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _pendBusy = true);
    try {
      if (approve) {
        await _approvals.approveAction(actionId: a.id);
      } else {
        await _approvals.rejectAction(actionId: a.id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(approve ? 'Onaylandı.' : 'Reddedildi.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('İşlem yapılamadı, tekrar deneyin.')),
        );
      }
    } finally {
      if (mounted) setState(() => _pendBusy = false);
    }
    await _loadPending();
  }

  // ------------------------------------------------------------ sol: maçlar

  Widget _cap(String text, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: const TextStyle(
              color: _silver,
              fontWeight: FontWeight.w800,
              fontSize: 11,
              letterSpacing: 1.2,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _chip(String text, {Color fg = _silver, Color? bg, IconData? icon}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg ?? fg.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              text,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w800,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      );

  Widget _teamLine(Map r, bool home, {String? score}) {
    final name = _s(r, home ? 'home' : 'away');
    return Row(
      children: [
        TeamCrest(
          name: name,
          logoUrl: _s(r, home ? 'home_logo' : 'away_logo'),
          size: 22,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            shortTeamName(name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _txt,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
        ),
        if (score != null)
          Text(
            score,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 17,
            ),
          ),
      ],
    );
  }

  /// Esame ve hakem hazırlığı (bugünün maçları).
  List<Widget> _readiness(Map r) {
    final need = _n(r, 'need_xi') == 0 ? 11 : _n(r, 'need_xi');
    final hasXi = r.containsKey('xi_home');
    final ok =
        (_n(r, 'xi_home') >= need ? 1 : 0) + (_n(r, 'xi_away') >= need ? 1 : 0);
    final ref = _s(r, 'referee').isNotEmpty;
    return [
      if (hasXi)
        _chip(
          'Esame $ok/2',
          fg: ok == 2 ? _okText : _warnText,
          icon: ok == 2 ? Icons.check_rounded : Icons.priority_high_rounded,
        ),
      if (_refOn)
        _chip(
          ref ? 'Hakem' : 'Hakem yok',
          fg: ref ? _okText : _warnText,
          icon: ref ? Icons.check_rounded : Icons.priority_high_rounded,
        ),
    ];
  }

  Widget _matchCard(Map r, {required String kind}) {
    final id = _s(r, 'id');
    final sel = id == _selId;
    final st = _s(r, 'status');
    final live = st == 'live' || st == 'halftime';
    final fin = st == 'finished';
    final hs = '${_n(r, 'home_score')}', as = '${_n(r, 'away_score')}';
    final top = <Widget>[
      if (live)
        _chip(
          st == 'halftime' ? 'DEVRE ARASI' : 'CANLI',
          fg: Colors.white,
          bg: st == 'halftime' ? const Color(0xFFB45309) : _red,
        )
      else if (fin)
        _chip('MAÇ SONU', fg: _silver)
      else if (st == 'postponed')
        _chip('ERTELENDİ', fg: _warnText)
      else
        Text(
          _time(r).isEmpty ? 'Saat yok' : _time(r),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 16,
          ),
        ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          [
            if (kind == 'later' && _date(r) != null) _dayLabel(_date(r)!),
            if (_s(r, 'pitch').isNotEmpty) _s(r, 'pitch'),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: _mut, fontSize: 11.5),
        ),
      ),
    ];
    final chips = kind == 'today' && !live && !fin ? _readiness(r) : <Widget>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: sel ? _cardSel : _card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: sel ? _accent : const Color(0x1AC0C7D1),
            width: sel ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _select(id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: top),
                const SizedBox(height: 8),
                _teamLine(r, true, score: live || fin ? hs : null),
                const SizedBox(height: 6),
                _teamLine(r, false, score: live || fin ? as : null),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 5, runSpacing: 5, children: chips),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _queue() {
    final today = _today();
    final live = [
      for (final r in _rows)
        if (_s(r, 'status') == 'live' || _s(r, 'status') == 'halftime') r,
    ];
    final next = [
      for (final r in _rows)
        if (_s(r, 'status') == 'notStarted' || _s(r, 'status') == 'postponed')
          r,
    ];
    final fin = [
      for (final r in _rows)
        if (_s(r, 'status') == 'finished') r,
    ].reversed.toList();
    final later = [
      for (final r in _upcoming)
        if (_date(r) != null && _date(r)!.isAfter(today)) r,
    ];
    final noDate = [
      for (final r in _upcoming)
        if (_date(r) == null) r,
    ];
    final children = <Widget>[
      if (live.isNotEmpty) ...[
        _cap('Canlı · ${live.length}'),
        for (final r in live) _matchCard(r, kind: 'live'),
      ],
      if (_lastPlayedId != null && _selId == _lastPlayedId) ...[
        _cap('Son oynanan'),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'Yakın tarihte maç yok; turnuvanın son maçı ortada.',
            style: TextStyle(color: _mut, fontSize: 12.5),
          ),
        ),
      ],
      _cap(next.isEmpty ? 'Bugün' : 'Bugün · ${next.length} maç'),
      if (next.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Bugün başka maç yok.',
            style: TextStyle(color: _mut, fontSize: 12.5),
          ),
        ),
      for (final r in next) _matchCard(r, kind: 'today'),
      if (later.isNotEmpty) ...[
        const SizedBox(height: 4),
        _cap('Sıradaki maçlar'),
        for (final r in later.take(6)) _matchCard(r, kind: 'later'),
      ],
      if (noDate.isNotEmpty) ...[
        const SizedBox(height: 4),
        _cap('Tarih bekleyen · ${noDate.length}'),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x1AC0C7D1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in noDate)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _schedule(_s(r, 'id')),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        TeamCrest(
                          name: _s(r, 'home'),
                          logoUrl: _s(r, 'home_logo'),
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${shortTeamName(_s(r, 'home'))} – '
                            '${shortTeamName(_s(r, 'away'))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _txt,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.edit_calendar_rounded,
                          size: 16,
                          color: _mut,
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              const Text(
                'Tarih vermek için maça dokunun.',
                style: TextStyle(color: _mut, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
      if (fin.isNotEmpty) ...[
        const SizedBox(height: 10),
        _cap('Son biten'),
        for (final r in fin.take(4)) _matchCard(r, kind: 'finished'),
      ],
    ];
    return Container(
      decoration: const BoxDecoration(
        color: _pane,
        border: Border(right: BorderSide(color: _line)),
      ),
      child: RefreshIndicator(
        onRefresh: _loadMatches,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 16),
          children: children,
        ),
      ),
    );
  }

  /// Dikey tablette maçlar üstte yatay şerit.
  Widget _strip() {
    final all = [
      ..._rows.where(
        (r) => _s(r, 'status') == 'live' || _s(r, 'status') == 'halftime',
      ),
      ..._rows.where(
        (r) =>
            _s(r, 'status') == 'notStarted' || _s(r, 'status') == 'postponed',
      ),
      ..._upcoming.where((r) => _date(r) != null).take(4),
    ];
    return Container(
      color: _pane,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        itemCount: all.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final r = all[i];
          final id = _s(r, 'id');
          final sel = id == _selId;
          final st = _s(r, 'status');
          final live = st == 'live' || st == 'halftime';
          return Material(
            color: sel ? _cardSel : _card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: sel ? _accent : const Color(0x1AC0C7D1),
                width: sel ? 1.6 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _select(id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (live)
                      _chip(
                        'CANLI',
                        fg: Colors.white,
                        bg: st == 'halftime' ? const Color(0xFFB45309) : _red,
                      )
                    else
                      Text(
                        _time(r),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    const SizedBox(width: 8),
                    TeamCrest(
                      name: _s(r, 'home'),
                      logoUrl: _s(r, 'home_logo'),
                      size: 20,
                    ),
                    const SizedBox(width: 4),
                    TeamCrest(
                      name: _s(r, 'away'),
                      logoUrl: _s(r, 'away_logo'),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      live
                          ? '${shortTeamName(_s(r, 'home'))} '
                                '${_n(r, 'home_score')}–${_n(r, 'away_score')} '
                                '${shortTeamName(_s(r, 'away'))}'
                          : '${shortTeamName(_s(r, 'home'))} – '
                                '${shortTeamName(_s(r, 'away'))}',
                      style: const TextStyle(
                        color: _txt,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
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
  }

  // ------------------------------------------------------------ orta: saha

  Widget _centerPane(MatchModel? m) {
    if (_selId == null) {
      return _message(
        Icons.event_available_rounded,
        'Bugün maç yok',
        'Sıradaki maçlar soldaki listede.',
      );
    }
    if (m == null) return const Center(child: CircularProgressIndicator());
    if (_isBasketball) return _basketCenter(m);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: _pitchPanel(m),
    );
  }

  Widget _basketCenter(MatchModel m) {
    final names = _names(m);
    return _message(
      Icons.sports_basketball_rounded,
      '${shortTeamName(names.$1)} ${m.homeScore} – ${m.awayScore} '
          '${shortTeamName(names.$2)}',
      'Basketbol maçında sayı, faul ve periyotlar maç detayından girilir.',
    );
  }

  Widget _pitchPanel(MatchModel m) {
    final s = AppSession.of(context).value;
    // Maç detayındaki kural: olay girişi admin, turnuva sahibi ve maçın
    // gözlemcisinde; o da yalnız yönetim kendisindeyken.
    final canRole =
        s.canManageLeague(m.leagueId) ||
        (m.observerId != null && m.observerId == s.user?.id);
    final live =
        m.status == MatchStatus.live || m.status == MatchStatus.halftime;
    final ended =
        m.status == MatchStatus.finished || m.status == MatchStatus.cancelled;
    final before = _beforeWindow(m);
    final editable = canRole && _hasControl && live;
    final locked = !canRole
        ? 'Yalnız izleme: olay girişi turnuva yöneticisinde.'
        : ended
        ? 'Maç bitti · düzeltmeler Maç Detayı\'ndan.'
        : before
        ? 'Maç yönetimi maç saatinden 1 saat önce açılır.'
        : !_hasControl
        ? 'Olay girmek için önce maçı yönetin.'
        : !live
        ? 'Maç başlayınca olay girilir · Başlama Düdüğü bantta.'
        : null;
    final names = _names(m), logos = _logos(m), sides = _sides(m);
    final staff = _staff(m);
    return MatchInsightsBuilder(
      key: ValueKey('desk_ins_${m.id}'),
      match: m,
      builder: (context, ins) {
        _ins = ins;
        final moments = staff && ins != null && ins.rules.enabled;
        return LivePitchPanel(
          key: ValueKey('desk_pitch_${m.id}'),
          match: m,
          homeName: names.$1,
          awayName: names.$2,
          homeColor: sides.home,
          awayColor: sides.away,
          homeLogo: logos.$1,
          awayLogo: logos.$2,
          editable: editable,
          lockedHint: locked,
          keyboard: _kb,
          toolbar: _toolbar(m, canRole: canRole, before: before, ended: ended),
          onSummary: (ctx) => showMatchDetailPopup(ctx, m),
          onPhase: canRole && _hasControl && !before && !ended
              ? (ctx, action) => _runPhase(ctx, m, action)
              : null,
          onOpenRoster: () => _openDetails(m, tab: 1),
          onFullScreen: editable ? () => _fullScreen(m) : null,
          onMoments: moments
              ? (ctx, teamId, playerId) => _moments(ctx, m, teamId, playerId)
              : null,
        );
      },
    );
  }

  Widget _statusPill(MatchModel m) {
    final (text, fg, bg) = switch (m.status) {
      MatchStatus.live => ('CANLI', Colors.white, _red),
      MatchStatus.halftime => (
        'DEVRE ARASI',
        Colors.white,
        const Color(0xFFB45309),
      ),
      MatchStatus.finished => ('MAÇ SONU', _silver, const Color(0x24C0C7D1)),
      MatchStatus.postponed => (
        'ERTELENDİ',
        _warnText,
        const Color(0x24FBBF24),
      ),
      MatchStatus.cancelled => ('İPTAL', _silver, const Color(0x24C0C7D1)),
      MatchStatus.notStarted => (
        (m.matchTime ?? '').length >= 5
            ? 'BAŞLAMADI · ${m.matchTime!.substring(0, 5)}'
            : 'BAŞLAMADI',
        _silver,
        const Color(0x24C0C7D1),
      ),
    };
    Widget pill(String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w900,
          fontSize: 11.5,
          letterSpacing: 0.6,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    // Canlıyken dakika da yazar ("CANLI 7'"); 20 sn'de bir ilerler.
    if (m.status != MatchStatus.live) return pill(text);
    return MatchClockBuilder(
      match: m,
      builder: (_, minute) => pill(minute == null ? text : '$text $minute'),
    );
  }

  Widget _note(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: _mut, size: 16),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _txt,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    ],
  );

  /// Bandın altındaki şerit: durum, maçı yönetme, saha / hakem, Maç Detayı.
  Widget _toolbar(
    MatchModel m, {
    required bool canRole,
    required bool before,
    required bool ended,
  }) {
    final r = _rowOf(m.id);
    final meta = [
      if (_s(r, 'pitch').isNotEmpty) _s(r, 'pitch'),
      if (_s(r, 'referee').isNotEmpty) 'Hakem ${_s(r, 'referee')}',
    ].join(' · ');
    final Widget control;
    if (!canRole) {
      control = _note(Icons.visibility_outlined, 'Yalnız izleme');
    } else if (ended) {
      control = _note(Icons.flag_rounded, 'Maç bitti');
    } else if (before) {
      control = _note(
        Icons.schedule_rounded,
        'Yönetim maçtan 1 saat önce açılır',
      );
    } else {
      control = MatchControlBar(
        key: ValueKey('desk_ctl_${m.id}'),
        match: m,
        onChanged: (v) {
          if (mounted && v != _hasControl) setState(() => _hasControl = v);
        },
      );
    }
    return Row(
      children: [
        _statusPill(m),
        const SizedBox(width: 10),
        Flexible(
          flex: 3,
          child: Align(alignment: Alignment.centerLeft, child: control),
        ),
        const SizedBox(width: 12),
        if (meta.isNotEmpty)
          Flexible(
            flex: 2,
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: const TextStyle(color: _mut, fontSize: 12.5),
            ),
          ),
        const SizedBox(width: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x40C0C7D1)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => _openDetails(m),
          icon: const Icon(Icons.open_in_new_rounded, size: 16),
          label: const Text(
            'Maç Detayı',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ sağ: akış

  Widget _box(Widget child, {Color? border}) => Container(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border ?? const Color(0x1AC0C7D1)),
    ),
    child: child,
  );

  Widget _rightPane(MatchModel? m) {
    return Container(
      decoration: const BoxDecoration(
        color: _pane,
        border: Border(left: BorderSide(color: _line)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        children: [
          _cap('Maç akışı'),
          _box(
            m == null
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'Soldan bir maç seçin.',
                      style: TextStyle(color: _mut, fontSize: 12.5),
                    ),
                  )
                : StreamBuilder<List<Map<String, dynamic>>>(
                    stream: _eventsStream,
                    builder: (context, es) => _timeline(m, es.data ?? const []),
                  ),
          ),
          const SizedBox(height: 14),
          _cap('Otomatik yapılanlar'),
          _box(_autoList(m)),
          ..._pendingSection(),
          ..._nextSection(m),
        ],
      ),
    );
  }

  Widget _timeline(MatchModel m, List<Map<String, dynamic>> events) {
    const shown = {
      'goal',
      'penalty_missed',
      'yellow_card',
      'red_card',
      'substitution',
      'man_of_the_match',
    };
    final list = [
      for (final e in events)
        if (shown.contains('${e['event_type']}')) e,
    ];
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(
          m.status == MatchStatus.notStarted ||
                  m.status == MatchStatus.postponed
              ? 'Maç başlayınca olaylar burada görünür.'
              : 'Henüz olay yok.',
          style: const TextStyle(color: _mut, fontSize: 12.5),
        ),
      );
    }
    // Skor gol sırasıyla (kendi kalesine gol rakibe yazılır).
    var h = 0, a = 0;
    final after = <int, String>{};
    for (var i = 0; i < list.length; i++) {
      final e = list[i];
      if ('${e['event_type']}' != 'goal') continue;
      final home = '${e['team_id']}' == m.homeTeamId;
      if (home != (e['is_own_goal'] == true)) {
        h++;
      } else {
        a++;
      }
      after[i] = '$h–$a';
    }
    final logos = _logos(m);
    return Column(
      children: [
        for (var i = list.length - 1; i >= 0; i--)
          _eventRow(m, list[i], after[i], logos, first: i == list.length - 1),
      ],
    );
  }

  Widget _eventRow(
    MatchModel m,
    Map<String, dynamic> e,
    String? score,
    (String, String) logos, {
    required bool first,
  }) {
    String full(String? v) => (v ?? '').trim();
    final type = '${e['event_type']}';
    final minute = e['minute'] == null
        ? ''
        : "${e['minute']}${e['added_minute'] == null ? '' : '+${e['added_minute']}'}'";
    final player = full(e['player_name']?.toString());
    final assist = full(e['assist_player_name']?.toString());
    final subIn = full(e['sub_in_player_name']?.toString());
    final home = '${e['team_id']}' == m.homeTeamId;
    final names = _names(m);
    Widget icon;
    String title;
    String sub;
    switch (type) {
      case 'goal':
        icon = const Icon(
          Icons.sports_soccer_rounded,
          size: 17,
          color: Colors.white,
        );
        title = player.isEmpty ? 'Gol' : player;
        sub = [
          if (e['is_own_goal'] == true) 'Kendi kalesine',
          if (e['is_penalty'] == true) 'Penaltı',
          if (assist.isNotEmpty) 'asist $assist',
          ?score,
        ].join(' · ');
      case 'penalty_missed':
        icon = const Icon(
          Icons.close_rounded,
          size: 17,
          color: Color(0xFFF87171),
        );
        title = player;
        sub = 'Kaçan penaltı';
      case 'yellow_card':
      case 'red_card':
        icon = Container(
          width: 11,
          height: 15,
          decoration: BoxDecoration(
            color: type == 'red_card'
                ? const Color(0xFFEF4444)
                : const Color(0xFFFACC15),
            borderRadius: BorderRadius.circular(2),
          ),
        );
        title = player;
        sub = type == 'red_card' ? 'Kırmızı kart' : 'Sarı kart';
      case 'substitution':
        icon = const Icon(
          Icons.swap_horiz_rounded,
          size: 18,
          color: Color(0xFF7DD3FC),
        );
        title = subIn.isEmpty ? 'Değişiklik' : subIn;
        sub = player.isEmpty ? 'Oyuna girdi' : '$player yerine girdi';
      default:
        icon = const Icon(Icons.star_rounded, size: 18, color: _amber);
        title = player;
        sub = 'Maçın oyuncusu';
    }
    final bg = switch (type) {
      'goal' => _accent.withValues(alpha: 0.32),
      'substitution' => const Color(0x2938BDF8),
      'red_card' => const Color(0x29EF4444),
      'yellow_card' => const Color(0x29FACC15),
      _ => const Color(0x1FC0C7D1),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(top: BorderSide(color: Color(0x17C0C7D1))),
      ),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            child: Text(
              minute,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: icon,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _txt,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(sub, style: const TextStyle(color: _mut, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: shortTeamName(home ? names.$1 : names.$2),
            child: TeamCrest(
              name: home ? names.$1 : names.$2,
              logoUrl: home ? logos.$1 : logos.$2,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _autoRow(IconData icon, String title, String sub, {bool on = true}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on
                    ? _accent.withValues(alpha: 0.22)
                    : const Color(0x1FC0C7D1),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 15, color: on ? Colors.white : _mut),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: _txt,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    sub,
                    style: const TextStyle(color: _mut, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _autoList(MatchModel? m) {
    final news = _league?['auto_result_news'] != false;
    final r = m == null ? null : _rowOf(m.id);
    final resultNews = _s(r, 'result_news');
    final finished = m?.status == MatchStatus.finished;
    return Column(
      children: [
        _autoRow(
          Icons.notifications_active_rounded,
          'Gol bildirimi',
          'Her golde oyunculara ve takipçilere gider',
        ),
        _autoRow(
          Icons.sensors_rounded,
          'Canlı skor',
          'Uygulama ve web anında güncellenir',
        ),
        _autoRow(
          Icons.article_rounded,
          'Sonuç haberi',
          !news
              ? 'Bu turnuvada otomatik haber kapalı'
              : finished && resultNews == 'published'
              ? 'Yayında'
              : finished && resultNews == 'pending'
              ? 'Hazır · onay bekliyor'
              : 'Maç bitince otomatik yazılır',
          on: news,
        ),
      ],
    );
  }

  /// Seçili maçtan sonraki ilk maç: esame ve hakem hazırlığı.
  List<Widget> _nextSection(MatchModel? m) {
    Map<String, dynamic>? next;
    final today = [
      for (final r in _rows)
        if (_s(r, 'status') == 'notStarted') r,
    ];
    for (final r in today) {
      if (_s(r, 'id') != m?.id) {
        next = r;
        break;
      }
    }
    if (next == null) {
      for (final r in _upcoming) {
        if (_date(r) != null && _s(r, 'id') != m?.id) {
          next = r;
          break;
        }
      }
    }
    final n = next;
    if (n == null) return const [];
    final id = _s(n, 'id');
    final isToday = n.containsKey('xi_home');
    final need = _n(n, 'need_xi') == 0 ? 11 : _n(n, 'need_xi');
    final homeOk = _n(n, 'xi_home') >= need;
    final awayOk = _n(n, 'xi_away') >= need;
    final ref = _s(n, 'referee');
    Widget check(bool ok, String text, {Widget? action}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 17,
            color: ok ? _okText : _warnText,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: _txt, fontSize: 12.5),
            ),
          ),
          ?action,
        ],
      ),
    );
    Widget small(String label, VoidCallback onTap) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0x24C0C7D1),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onTap,
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
    final when = isToday
        ? _time(n)
        : [
            if (_date(n) != null) _dayLabel(_date(n)!),
            if (_time(n).isNotEmpty) _time(n),
          ].join(' · ');
    return [
      const SizedBox(height: 14),
      _cap('Sıradaki maç'),
      _box(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => _select(id),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        when,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _teamLine(n, true),
                      const SizedBox(height: 5),
                      _teamLine(n, false),
                    ],
                  ),
                ),
              ),
              const Divider(height: 14, color: Color(0x17C0C7D1)),
              if (_refOn)
                check(
                  ref.isNotEmpty,
                  ref.isNotEmpty ? 'Hakem · $ref' : 'Hakem atanmadı',
                  action: ref.isNotEmpty
                      ? null
                      : small('Hakem Ata', () => _referee(id)),
                ),
              if (isToday) ...[
                check(
                  homeOk,
                  '${shortTeamName(_s(n, 'home'))} esamesi'
                  '${homeOk ? ' girildi' : ' yok'}',
                  action: homeOk
                      ? null
                      : small(
                          'Esame Gir',
                          () => _openEsame(id, true, _s(n, 'home')),
                        ),
                ),
                check(
                  awayOk,
                  '${shortTeamName(_s(n, 'away'))} esamesi'
                  '${awayOk ? ' girildi' : ' yok'}',
                  action: awayOk
                      ? null
                      : small(
                          'Esame Gir',
                          () => _openEsame(id, false, _s(n, 'away')),
                        ),
                ),
              ] else
                check(true, 'Esame maç günü girilir'),
            ],
          ),
        ),
      ),
    ];
  }
}
