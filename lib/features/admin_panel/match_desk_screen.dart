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
import '../../core/widgets/edge_toggle_strip.dart';
import '../../core/widgets/team_crest.dart';
import '../../screens/admin_pending_actions_screen.dart';
import '../admin/services/approval_service.dart';
import '../basketball/screens/basket_standings_view.dart';
import '../match/insights/match_insights.dart';
import '../match/models/match.dart';
import '../match/screens/fixture_screen.dart';
import '../match/screens/match_details_screen.dart';
import '../match/utils/match_flow.dart';
import '../match/widgets/match_control_bar.dart';
import '../team/screens/groups_screen.dart';
import '../team/screens/team_squad_screen.dart';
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

  /// Listeden maç seçildi: sahanın yanında açılan liste kapanır, yedekler
  /// yeniden görünür.
  void _pick(String id) {
    if (_listOpen) setState(() => _listOpen = false);
    _select(id);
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
      controlled: true,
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
    final w = size.width;
    final wide = w >= 900 || w >= size.height;
    final listW = w >= 1360 ? 256.0 : 228.0;
    _wide = wide;
    final center = _centerPane(m);
    if (wide && _pitchShown(m)) {
      // Sol sütun tek: üstte ev sahibi yedekleri, altta Maçlar düğmesi
      // (saha bileşeninde). Maçlar açılınca liste sütunun tamamını kaplar;
      // yedekler yanında ayrı sütun olarak kalmaz.
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_listOpen)
            _side(
              width: listW,
              open: true,
              onTap: () => setState(() => _listOpen = false),
              child: _queue(),
            ),
          Expanded(child: center),
        ],
      );
    }
    // Saha yokken (maç yok / basketbol) solda bugünün maçları.
    if (wide) {
      _loadSides();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _side(
            width: listW,
            open: _leftOpen,
            onTap: _toggleSide,
            child: _queue(),
          ),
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

  /// Sol bölme (bugünün maçları) açık mı; cihazda saklanır.
  bool _leftOpen = true;
  bool _sidesLoaded = false;

  static const _kLeft = 'desk_left_open';

  void _loadSides() {
    if (_sidesLoaded) return;
    _sidesLoaded = true;
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() => _leftOpen = p.getBool(_kLeft) ?? true);
    });
  }

  void _toggleSide() {
    setState(() => _leftOpen = !_leftOpen);
    final v = _leftOpen;
    SharedPreferences.getInstance().then((p) => p.setBool(_kLeft, v));
  }

  /// Yatay masada sahanın solunda maç listesi açık mı (yedeklerin
  /// altındaki Maçlar düğmesi açar; maç seçilince kapanır).
  bool _listOpen = false;

  /// Son çizimde yatay düzen mi (Maçlar düğmesi yalnız yatayda).
  bool _wide = true;

  /// Ortada saha çiziliyor mu (seçili futbol maçı).
  bool _pitchShown(MatchModel? m) =>
      _selId != null && m != null && !_isBasketball;

  /// Açılıp kapanan sol bölme: sağ kenarında boydan boya ince şerit, oku
  /// altta; şeridin neresine dokunulursa bölme açılır / kapanır.
  Widget _side({
    required double width,
    required bool open,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(right: BorderSide(color: _line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            width: open ? width : 0,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: width,
                maxWidth: width,
                child: child,
              ),
            ),
          ),
          EdgeToggleStrip(
            open: open,
            left: true,
            label: 'MAÇLAR',
            tooltip: open ? 'Maç Listesini Kapat' : 'Maç Listesini Aç',
            color: _mut,
            background: _pane,
            onTap: onTap,
          ),
        ],
      ),
    );
  }

  /// Yedeklerin altında maç listesini açan düğme; [open]: yedek sütunu
  /// açık (kapalıyken dar şerit genişliğinde yalnız simge).
  Widget _matchesButton(bool open) {
    final others = [
      for (final r in _rows)
        if (_s(r, 'id') != _selId) r,
    ];
    final live = others.any(
      (r) => _s(r, 'status') == 'live' || _s(r, 'status') == 'halftime',
    );
    final icon = Stack(
      clipBehavior: Clip.none,
      children: [
        const Icon(Icons.view_list_rounded, color: _txt, size: 20),
        if (live)
          Positioned(
            right: -3,
            top: -2,
            child: Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: _red,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
    return Tooltip(
      message: 'Maç Listesini Aç',
      child: Material(
        color: _pane,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _listOpen = true),
          child: SizedBox(
            height: 44,
            child: open
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        icon,
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'MAÇLAR',
                            maxLines: 1,
                            style: TextStyle(
                              color: _txt,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                        if (_rows.isNotEmpty)
                          Text(
                            '${_rows.length}',
                            style: const TextStyle(
                              color: _mut,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: _mut,
                          size: 20,
                        ),
                      ],
                    ),
                  )
                : Center(child: icon),
          ),
        ),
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
          onTap: () => _pick(id),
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
      if (fin.isNotEmpty) ...[
        const SizedBox(height: 10),
        _cap('Biten'),
        for (final r in fin) _matchCard(r, kind: 'finished'),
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
      ..._rows.where((r) => _s(r, 'status') == 'finished'),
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
              onTap: () => _pick(id),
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
        'Maç Masası yalnız günün maçlarını gösterir.',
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
          bandAction: _bandControl(
            m,
            canRole: canRole,
            before: before,
            ended: ended,
          ),
          onSummary: (ctx) => showMatchDetailPopup(ctx, m),
          onPhase: canRole && _hasControl && !before && !ended
              ? (ctx, action) => _runPhase(ctx, m, action)
              : null,
          onOpenRoster: () => _openDetails(m, tab: 1),
          onFullScreen: editable ? () => _fullScreen(m) : null,
          venue: [
            if (_s(_rowOf(m.id), 'pitch').isNotEmpty) _s(_rowOf(m.id), 'pitch'),
            if (_s(_rowOf(m.id), 'referee').isNotEmpty)
              'Hakem ${_s(_rowOf(m.id), 'referee')}',
          ].join(' · '),
          onTeamTap: (teamId) => _openTeam(m, teamId),
          onDetails: () => _openDetails(m),
          homeBenchFooter: _wide ? _matchesButton : null,
          hideHomeBench: _wide && _listOpen,
          onMoments: moments
              ? (ctx, teamId, playerId) => _moments(ctx, m, teamId, playerId)
              : null,
        );
      },
    );
  }

  /// Maçı yönetme düğmesi skor bandının sağında, maç akışı düğmesinin
  /// altında (ayrı şerit yok; sahaya yer kalır).
  Widget Function(double height)? _bandControl(
    MatchModel m, {
    required bool canRole,
    required bool before,
    required bool ended,
  }) {
    if (!canRole || ended || before) return null;
    return (h) => MatchControlBar(
      key: ValueKey('desk_ctl_${m.id}'),
      match: m,
      compact: true,
      height: h,
      onChanged: (v) {
        if (mounted && v != _hasControl) setState(() => _hasControl = v);
      },
    );
  }

  void _openTeam(MatchModel m, String teamId) {
    final home = teamId == m.homeTeamId;
    final names = _names(m), logos = _logos(m);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => StyleScope(
          child: TeamSquadScreen(
            teamId: teamId,
            tournamentId: m.seasonId,
            teamName: home ? names.$1 : names.$2,
            teamLogoUrl: home ? logos.$1 : logos.$2,
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ sağ: akış
}
