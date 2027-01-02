import 'package:football_tournament/core/theme/app_fonts.dart';

import '../../identity/my_identity.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../../basketball/widgets/basket_home_sections.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/push/push_prompt.dart';
import '../../../core/services/league_photos.dart';
import '../../../core/services/data_versions.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/global_filter.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/photo_cutouts.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_name_band.dart' show whiteBandActive;
import '../../../core/widgets/web_safe_image.dart';
import '../../match/widgets/match_weather.dart';
import '../../match/models/match.dart';
import '../../match/screens/fixture_screen.dart' show shareFixturePoster;
import '../../match/utils/match_clock.dart';
import '../../match/services/supabase/supabase_match_service.dart';
import '../../match/screens/match_details_screen.dart';
import '../../player/widgets/player_card.dart';
import '../../team/widgets/roster_offer_card.dart';
import '../../team/models/team.dart';
import '../../team/screens/team_squad_screen.dart';
import '../../team/utils/standings.dart';
import '../../tournament/models/league.dart';
import '../../tournament/screens/admin_penalty_management_screen.dart';
import '../../tournament/screens/tournament_hub_screen.dart';
import 'home_news_card.dart';
import 'home_news_strip.dart';
import '../../news/news_talk.dart';
import '../../news/screens/news_screens.dart';
import '../../news/widgets/news_talk_widgets.dart';
import '../../tournament/models/league_extras.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/home_order.dart';
import '../../../core/services/view_as.dart';
import 'home_order_screen.dart';
import '../../follows/follow_teams_sheet.dart';
import '../../../core/services/follows.dart';
import '../../tournament_records/tournament_records.dart';
import '../../match/widgets/week_summaries_card.dart';
import '../../week_goals/week_goals_strip.dart';
import '../../../core/services/menu_v2.dart';
import 'attendance_home_card.dart';
import 'notif_invite_banner.dart';
import '../../admin_panel/admin_panel_screen.dart';
import '../../match/screens/esame_edit_screen.dart';
import '../../match/widgets/match_control_bar.dart';
import '../../match/widgets/attendance_card.dart';
import 'my_todo.dart';
import 'my_week_card.dart';
import 'team_summary_home_card.dart';
import '../../team/widgets/season_status.dart';
import '../../follows/follow_list_screen.dart';
import 'home_section_header.dart';
import 'season_strip.dart';
import 'season_health_card.dart';
import '../screens/main_navigator.dart';
import 'overdue_results_banner.dart';
import 'postponed_matches_card.dart';
import 'referee_home_card.dart';
import 'unassigned_referees_banner.dart';
import 'unscheduled_matches_banner.dart';
import '../../sponsors/sponsor_strip.dart';
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../../identity/verify_prompt_chip.dart';
import '../../../core/utils/team_name.dart';
import '../../tournament/widgets/server_bracket_view.dart'
    show playoffSideName, playoffSideCandidates;
import '../../../core/push/notification_prefs.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/utils/string_utils.dart';
import '../../pro_scores/pro_scores.dart';
import '../../pro_scores/pro_standings.dart';
import '../../invite/invite_friend.dart';
import '../../../core/services/season_category.dart';
import '../../match/utils/postpone_reason.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';
import '../../tournament/kura/kura_live_band.dart';

/// Yeni tasarımın renk sistemi: temel renkler sabit, turnuva yalnızca ana ve
/// vurgu rengini getirir, durum renkleri her turnuvada aynı.
class DashColors {
  DashColors._();

  static Color get ground => AppStyle.c(0xFF0F172A);
  static Color get surface => AppStyle.c(0xFF1E293B);
  static const raised = Color(0xFF273449);
  static const line = Color(0xFF2A3446);
  static const text = Color(0xFFF8FAFC);
  static const muted = Color(0xFF94A3B8);

  static const live = Color(0xFFEF4444);
  static const finished = Color(0xFF64748B);
  static const yellow = Color(0xFFFACC15);
  static const red = Color(0xFFDC2626);

  /// Turnuvanın vurgu rengi (tema yoksa yeşil).
  static Color accent() => AppAccent.band;

  /// Turnuvanın ana rengi (tema yoksa koyu yeşil).
  static Color primary() =>
      ActiveTournament.theme.value?.primary ?? const Color(0xFF064E3B);

  /// Vurgu renginin üstündeki yazı rengi (açık vurguda koyu yazı).
  static Color onAccent() =>
      accent().computeLuminance() > 0.45 ? AppStyle.c(0xFF0B1220) : text;
}

TextStyle _barlow({
  double size = 14,
  FontWeight weight = FontWeight.w500,
  Color color = DashColors.text,
  double? spacing,
  double? height,
}) => TextStyle(
  fontFamily: AppFonts.body,
  fontSize: size,
  fontWeight: weight,
  color: color,
  letterSpacing: spacing,
  height: height,
);

TextStyle _condensed({
  double size = 20,
  Color color = Colors.white,
  bool italic = false,
}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontWeight: FontWeight.w800,
  fontStyle: italic ? FontStyle.italic : FontStyle.normal,
  fontSize: size,
  color: color,
  height: 1.1,
);

String _trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/// Logosu olmayan takımın rozetindeki kısaltma (ilk kelimeden 3 harf).
String teamInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  final first = _trUpper(words.first);
  return first.length <= 3 ? first : first.substring(0, 3);
}

/// Takım rozeti: logo varsa logo, yoksa takım renginde baş harfler.
class TeamBadge extends StatelessWidget {
  const TeamBadge({
    super.key,
    required this.name,
    this.logoUrl = '',
    this.color,
    this.size = 28,
  });

  final String name;
  final String logoUrl;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (logoUrl.trim().isNotEmpty) {
      return SizedBox(
        width: size,
        height: size,
        child: WebSafeImage(
          url: logoUrl,
          width: size,
          height: size,
          fit: BoxFit.contain,
          isCircle: true,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color ?? const Color(0xFF475569),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.25),
          width: 1.5,
        ),
      ),
      child: Text(
        teamInitials(name),
        style: _condensed(size: size * 0.36),
        maxLines: 1,
      ),
    );
  }
}

/// Maçı henüz oluşmamış Play-Off eşleşmesi (bir taraf bekleniyor):
/// "GOP Autur – Yıldız / Aras galibi".
class _PoTie {
  const _PoTie(this.cup, this.round, this.sides);
  final String cup;
  final String round;

  /// Her taraf: bilinen takım (name/short/logo) ya da {hint, from: [...]}.
  final List<Map<String, dynamic>> sides;
}

class _TeamInfo {
  const _TeamInfo({
    required this.id,
    required this.name,
    required this.logoUrl,
    this.color,
    this.groupId,
  });

  final String id;
  final String name;
  final String logoUrl;
  final Color? color;
  final String? groupId;

  static Color? _hex(dynamic v) {
    final s = (v ?? '').toString().trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return null;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
  }
}

/// Gol / asist listesindeki oyuncu.
class _Scorer {
  _Scorer(this.playerId, this.name, this.teamId, this.photoUrl);
  final String playerId;
  final String name;
  final String teamId;
  final String photoUrl;
  int goals = 0;

  /// Sezonda oynadığı maç (krallık eşitliğinde az olan önde).
  int apps = 0;

  /// Cezalı listesinde: verilen toplam ceza maçı (goals = kalan).
  int total = 0;
}

/// Panonun tek seferde okunan verisi.
class _DashData {
  _DashData({
    required this.seasonId,
    required this.seasonName,
    required this.openHours,
    required this.teams,
    required this.groups,
    required this.groupRegion,
    required this.groupRegionId,
    required this.matches,
    required this.myTeamIds,
    required this.scorers,
    required this.assisters,
    required this.suspended,
    required this.totalGoals,
    required this.activePenaltyMatches,
    required this.pendingPenalties,
    required this.pendingPenaltyMatchIds,
  });

  final String seasonId;
  final String seasonName;
  final int openHours;
  final Map<String, _TeamInfo> teams;
  final Map<String, String> groups; // id -> ad
  final Map<String, String> groupRegion; // grup id -> bölge adı
  final Map<String, String> groupRegionId; // grup id -> bölge id
  final List<MatchModel> matches;
  final Set<String> myTeamIds;
  final List<_Scorer> scorers;
  final List<_Scorer> assisters;

  /// Cezası süren oyuncular (goals = kalan maç, total = toplam ceza).
  final List<_Scorer> suspended;
  final int totalGoals;

  /// Oyuncunun süren cezası (kalan maç); yoksa 0.
  final int activePenaltyMatches;

  /// Yöneticinin onayını bekleyen ceza sayısı.
  final int pendingPenalties;

  /// Onay bekleyen cezaların maçları (grup bazında sayı için; maçsız elle
  /// girilen cezada null).
  final List<String?> pendingPenaltyMatchIds;
}

/// Yeni ana sayfa panosu (önizleme kanalı). Oyuncu ve takım sorumlusu için
/// sıradaki maç + esame durumu; misafir ve takımı olmayanlar için turnuva
/// özeti ve "Takımımı takip et".
class HomeDashboard extends StatefulWidget {
  const HomeDashboard({
    super.key,
    required this.league,
    required this.onOpenMenu,
  });

  final League league;
  final VoidCallback onOpenMenu;

  /// Açılış ekranı görünürken çağrılır: pano verisi (cihazdaki hal + sunucu
  /// eşitlemesi) ve görselleri belleğe alınır; pano ilk karede dolu çizilir.
  static Future<void> warmUp(
    BuildContext context,
    League league,
    AppSessionState session,
  ) async {
    final key = 'dash_cache_${league.id}_${session.user?.id ?? 'guest'}';
    final prefs = await SharedPreferences.getInstance();
    _HomeDashboardState._followedCache[league.id] = prefs.getString(
      'followed_team_${league.id}',
    );
    if (_HomeDashboardState._memCache[key] == null) {
      try {
        final raw = prefs.getString(key);
        if (raw != null) {
          _HomeDashboardState._memCache[key] = Map<String, dynamic>.from(
            jsonDecode(raw) as Map,
          );
        }
      } catch (_) {}
    }
    try {
      await _HomeDashboardState._sync(key, league.id, session);
    } catch (_) {
      // Bağlantı yoksa cihazdaki hal gösterilir; pano sonra yeniden dener.
    }
    final raw = _HomeDashboardState._memCache[key];
    if (!context.mounted) return;
    final urls = <String>{
      league.logoUrl,
      for (final r in (raw?['season_teams'] as List? ?? const []))
        ((r['teams'] as Map?)?['logo_url'] ?? '').toString(),
      // Gol/asist krallığı fotoğrafları (yalnız ilk sıralar görünür).
      for (final e in (raw?['events'] as List? ?? const []).take(40)) ...[
        ((e['scorer'] as Map?)?['photo_url'] ?? '').toString(),
        ((e['assister'] as Map?)?['photo_url'] ?? '').toString(),
      ],
    }..removeWhere((u) => u.trim().isEmpty);
    await Future.wait([for (final u in urls) precacheWebSafeImage(context, u)]);
  }

  /// Artırılınca ana sayfa en üste kayar (ör. katılım bildirimine
  /// dokunulunca bilet kartı görünsün).
  static final scrollTop = ValueNotifier<int>(0);

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  String? _poTiesSeason;
  List<_PoTie> _poTies = const [];

  /// Yayındaki ağaçlarda tek tarafı belli, maçı oluşmamış eşleşmeler.
  void _loadPoTies(String seasonId) {
    if (_poTiesSeason == seasonId) return;
    _poTiesSeason = seasonId;
    () async {
      final out = <_PoTie>[];
      try {
        final db = Supabase.instance.client;
        final rows = await db
            .from('playoff_brackets')
            .select('id, name')
            .eq('season_id', seasonId)
            .eq('status', 'published');
        for (final r in rows) {
          final res = await db.rpc('playoff_view', params: {'p_id': r['id']});
          if (res == null) continue;
          final v = Map<String, dynamic>.from(
            res is String ? jsonDecode(res) as Map : res as Map,
          );
          final titles = <int, String>{
            for (final c in (v['columns'] as List? ?? const []))
              if (c is Map)
                (c['stage'] as num?)?.toInt() ?? -1: (c['title'] ?? '')
                    .toString(),
          };
          for (final n in (v['nodes'] as List? ?? const [])) {
            if (n is! Map || n['type'] != 'tie' || n['done'] == true) continue;
            if ((n['legs'] as List? ?? const []).isNotEmpty) continue;
            final sides = [
              for (final x in (n['sides'] as List? ?? const []))
                if (x is Map) Map<String, dynamic>.from(x),
            ];
            if (sides.length != 2 || !sides.any((x) => x['name'] != null)) {
              continue;
            }
            out.add(
              _PoTie(
                (r['name'] ?? '').toString().trim(),
                (n['title'] ?? titles[(n['stage'] as num?)?.toInt()] ?? '')
                    .toString(),
                [
                  for (final (i, x) in sides.indexed)
                    x['name'] != null
                        ? x
                        : {
                            ...x,
                            'from': playoffSideCandidates(
                              v,
                              n['id'].toString(),
                              i,
                            ),
                          },
                ],
              ),
            );
          }
        }
      } catch (_) {
        return;
      }
      if (mounted && _poTiesSeason == seasonId) {
        setState(() => _poTies = out);
      }
    }();
  }

  /// Basketbol turnuvası: puan durumu / liderler basketbol sürümü, esame
  /// şeridi yok, özette "Sayı".
  bool get _basket =>
      widget.league.isBasketball ||
      ActiveTournament.isBasketball(widget.league.id);

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Pano verisinin ham hali (sorgu sonuçları) bellekte ve cihazda
  /// saklanır: ekran açılınca önce saklanan hal anında görünür, taze veri
  /// arkadan gelip sessizce yerine geçer (bekleme ekranı / boş yazı yok).
  static final Map<String, Map<String, dynamic>> _memCache = {};

  /// Son sunucu okumasının zamanı: ana sayfaya kısa süre içinde dönülünce
  /// (sekme değişimi vb.) tüm sezon verisi yeniden indirilmez. Aşağı çekip
  /// yenileme her zaman sunucudan okur.
  static final Map<String, DateTime> _fetchedAt = {};

  /// Turnuva başına takip edilen takım (cihaz ayarı), bellekte.
  static final Map<String, String?> _followedCache = {};
  static const _freshFor = Duration(minutes: 2);
  static const _recheckEvery = Duration(minutes: 5);

  /// Bu cihazda maç değişince (ör. tarih girildi) saklanan pano bayatlar.
  static final StreamSubscription<String> _localWrites = SupabaseMatchService
      .localChanges
      .listen((_) {
        _fetchedAt.clear();
        DataVersions.forget();
      });
  StreamSubscription<String>? _localSub;
  Timer? _localDebounce;

  _DashData? _data;
  bool _failed = false;

  /// Sunucudan en az bir kez yanıt geldi mi (boş durum yazısı ancak o zaman).
  bool _loadedOnce = false;
  String? _loadedFor;
  String? _followedTeamId;

  /// Birden fazla gruplu sezonda karşılamanın sağındaki seçiciyle seçilen
  /// grup (null: kişinin grubu, o da yoksa ilk grup).
  String? _pickedGroupId;

  /// Cihazdaki takip DB'ye taşındı mı (bu ekranda bir kez).
  bool _followSynced = false;
  Timer? _tick;

  final _scroll = ScrollController();

  /// Takip Ettiklerim kartı açık mı (ilk 2 maç yerine tümü).
  bool _followAll = false;

  void _toTop() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    HomeDashboard.scrollTop.addListener(_toTop);
    SeasonCategory.chosen.addListener(_onCategory);
    Follows.teams.addListener(_onFollowsChanged);
    HomeOrder.changes.addListener(_onOrder);
    HomeOrder.defaultOrder.addListener(_onOrder);
    Follows.load();
    _readFollowCardHidden();
    // Turnuva seçicinin sezon/bölge penceresinde seçilen bölge.
    _pickedGroupId = GlobalFilter.groupId.value;
    GlobalFilter.groupId.addListener(_onGlobalGroup);
    // Birden çok kategorili turnuvada futbolcu kendi kategorisiyle açılır.
    SeasonCategory.activeOf(widget.league.id).then((_) {
      if (!mounted) return;
      SeasonCategory.ensureDefault(
        widget.league.id,
        AppSession.of(context).value.playerId,
      );
    });
    _localWrites;
    // Başka ekranda değişen maç ana sayfada hemen görünsün.
    _localSub = SupabaseMatchService.localChanges.listen((_) {
      _localDebounce?.cancel();
      _localDebounce = Timer(const Duration(milliseconds: 600), () {
        final key = _loadedFor;
        if (!mounted || key == null) return;
        unawaited(
          _revalidate(AppSession.of(context).value, key, fromDisk: false),
        );
      });
    });
    // Geri sayım ve canlı durum dakikada bir yenilensin. Maç günü (canlı ya
    // da 3 saat içinde başlayacak maç varken) sunucu da sorulur: başka
    // cihazdan başlatılan / geri alınan maç ekranda eski kalmasın (sürüm
    // aynıysa tek küçük istek).
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {});
      final key = _loadedFor;
      // Diğer zamanlarda 5 dakikada bir (başka cihazdan girilen tarih vb.).
      final at = key == null ? null : _fetchedAt[key];
      final stale =
          at == null || DateTime.now().difference(at) >= _recheckEvery;
      if (key != null && (_isMatchTime(_memCache[key]) || stale)) {
        unawaited(
          _revalidate(AppSession.of(context).value, key, fromDisk: false),
        );
      }
    });
  }

  /// Canlı maç bitti / skor değişti: pano (krallık, puan durumu) kısa
  /// süre sonra tazelenir.
  void _onLiveEnded() {
    _localDebounce?.cancel();
    _localDebounce = Timer(const Duration(seconds: 2), () {
      final key = _loadedFor;
      if (!mounted || key == null) return;
      unawaited(
        _revalidate(AppSession.of(context).value, key, fromDisk: false),
      );
    });
  }

  void _onGlobalGroup() {
    final g = GlobalFilter.groupId.value;
    if (!mounted || g == null || g == _pickedGroupId) return;
    setState(() => _pickedGroupId = g);
  }

  /// Kategori (+40 / +47) değişince pano o sezonla yeniden yüklenir.
  void _onCategory() {
    if (!mounted) return;
    setState(() => _loadedFor = null);
  }

  @override
  void dispose() {
    SeasonCategory.chosen.removeListener(_onCategory);
    GlobalFilter.groupId.removeListener(_onGlobalGroup);
    HomeDashboard.scrollTop.removeListener(_toTop);
    Follows.teams.removeListener(_onFollowsChanged);
    HomeOrder.changes.removeListener(_onOrder);
    HomeOrder.defaultOrder.removeListener(_onOrder);
    _scroll.dispose();
    _tick?.cancel();
    _localSub?.cancel();
    _localDebounce?.cancel();
    super.dispose();
  }

  void _onOrder() {
    if (mounted) setState(() {});
  }

  String get _followKey => 'followed_team_${widget.league.id}';

  /// "Takımlarını Takip Et" kartı ✕ ile 30 gün gizlenir (tüm turnuvalar).
  static const _followCardHideKey = 'follow_card_hidden_until';
  static bool? _followCardHiddenCache;
  bool _followCardHidden = _followCardHiddenCache ?? true;

  Future<void> _readFollowCardHidden() async {
    try {
      final p = await SharedPreferences.getInstance();
      final until = p.getInt(_followCardHideKey) ?? 0;
      _followCardHiddenCache = DateTime.now().millisecondsSinceEpoch < until;
    } catch (_) {
      _followCardHiddenCache = false;
    }
    if (mounted && _followCardHidden != _followCardHiddenCache) {
      setState(() => _followCardHidden = _followCardHiddenCache!);
    }
  }

  Future<void> _hideFollowCard() async {
    setState(() => _followCardHidden = true);
    _followCardHiddenCache = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(
        _followCardHideKey,
        DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  void _onFollowsChanged() {
    if (!mounted) return;
    setState(() {});
    // Takipten çıkarılan eski tek takım kaydı (cihaz) karttan da kalkar.
    final cur = _followedTeamId;
    if (cur != null && !Follows.teams.value.contains(cur)) {
      SharedPreferences.getInstance().then((prefs) {
        final v = prefs.getString(_followKey);
        if (!mounted || v == _followedTeamId) return;
        _followedCache[widget.league.id] = v;
        setState(() => _followedTeamId = v);
      });
    }
  }

  /// Bu turnuvada takip edilen takımlar: Takip Listem (yıldız) + eski tek
  /// takım seçimi (cihazda).
  Set<String> _followedHere(_DashData d) => {
    ?_followedTeamId,
    ...Follows.teams.value,
  }.where(d.teams.containsKey).toSet();

  String _cacheKey(AppSessionState session) {
    final cat = SeasonCategory.of(widget.league.id);
    return 'dash_cache_${widget.league.id}_${session.user?.id ?? 'guest'}'
        '${cat == null ? '' : '_$cat'}';
  }

  void _ensureLoaded(AppSessionState session) {
    final key = _cacheKey(session);
    if (_loadedFor == key) return;
    _loadedFor = key;
    final mem = _memCache[key];
    _data = mem == null ? null : _build(mem, session);
    // Açılışta okunan takip edilen takım: kart ilk karede yerinde.
    if (_followedCache.containsKey(widget.league.id)) {
      _followedTeamId = _followedCache[widget.league.id];
    }
    final at = _fetchedAt[key];
    if (mem != null &&
        at != null &&
        DateTime.now().difference(at) < _freshFor &&
        !_isMatchTime(mem)) {
      _loadedOnce = true;
      scheduleMicrotask(() async {
        final prefs = await SharedPreferences.getInstance();
        final followed = prefs.getString(_followKey);
        if (mounted && followed != _followedTeamId) {
          setState(() => _followedTeamId = followed);
        }
      });
      return;
    }
    // Çizim bittikten sonra (build içinde setState olmasın).
    scheduleMicrotask(() => _revalidate(session, key, fromDisk: mem == null));
  }

  Future<void> _refresh() async {
    OverdueResultsBanner.refresh.value++;
    UnassignedRefereesBanner.refresh.value++;
    UnscheduledMatchesBanner.refresh.value++;
    RefereeHomeCard.refresh.value++;
    AttendanceHomeCard.refresh.value++;
    final session = AppSession.of(context).value;
    await _revalidate(session, _cacheKey(session), fromDisk: false);
  }

  Future<void> _revalidate(
    AppSessionState session,
    String key, {
    required bool fromDisk,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    _followedTeamId = prefs.getString(_followKey);
    // Takip Ettiklerim açıkken cihazdaki eski "Takımımı takip et" kaydı bir
    // kez Takip Listem'e taşınır; sonra tek kaynak Takip Listem.
    final legacy = _followedTeamId;
    if (legacy != null && _followCardOn(session) && session.user != null) {
      final ok = await Follows.set(
        FollowKind.team,
        legacy,
        follow: true,
        leagueId: widget.league.id,
      );
      if (ok) {
        await prefs.remove(_followKey);
        _followedTeamId = null;
      }
    }
    _followedCache[widget.league.id] = _followedTeamId;
    // Cihazda kalmış eski takip bir kez DB'ye taşınır (bildirim gitsin).
    final followed = _followedTeamId;
    if (followed != null && !_followSynced) {
      _followSynced = true;
      unawaited(
        NotificationPrefsService.setFollowedTeam(
          widget.league.id,
          followed,
        ).catchError((Object _) {}),
      );
    }
    if (fromDisk && _data == null) {
      try {
        final raw = prefs.getString(key);
        if (raw != null) {
          final cached = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          _memCache[key] = cached;
          if (mounted && _loadedFor == key) {
            setState(() => _data = _build(cached, session));
          }
        }
      } catch (_) {}
    }
    try {
      final raw = await _sync(key, widget.league.id, session);
      if (raw == null) {
        if (mounted && _loadedFor == key) setState(() => _loadedOnce = true);
        return;
      }
      if (mounted && _loadedFor == key) {
        setState(() {
          _data = _build(raw, session);
          _failed = false;
          _loadedOnce = true;
        });
      }
    } catch (e) {
      debugPrint('Pano yüklenemedi: $e');
      if (mounted) {
        setState(() {
          _failed = true;
          _loadedOnce = true;
        });
      }
    }
  }

  /// Canlı maç var ya da bir maç 3 saat içinde başlıyor / başladı: veri
  /// sık değişir, önbellek taze sayılmaz.
  static bool _isMatchTime(Map<String, dynamic>? raw) {
    final now = DateTime.now();
    for (final m in (raw?['matches'] as List? ?? const [])) {
      if (m is! Map) continue;
      final status = (m['status'] ?? '').toString();
      if (status == 'live' || status == 'halftime') return true;
      if (status != 'notStarted') continue;
      final date = DateTime.tryParse('${m['match_date'] ?? ''}');
      final time = '${m['match_time'] ?? ''}';
      if (date == null || time.length < 5) continue;
      final hm = time.substring(0, 5).split(':');
      final start = DateTime(
        date.year,
        date.month,
        date.day,
        int.tryParse(hm[0]) ?? 0,
        int.tryParse(hm.length > 1 ? hm[1] : '') ?? 0,
      );
      if (start.difference(now).inMinutes.abs() <= 180) return true;
    }
    return false;
  }

  /// Saklanan ham verinin biçim sürümü; [_fetchRaw] neyi okuduğu değişince
  /// artırılır, telefondaki eski kopya bir kez yeniden indirilir.
  /// 2: gol/asist liderlerinin aktif takımı (susp_roster).
  /// 3: liderlerin oynadığı maç sayısı (leader_apps; krallık eşitliği).
  static const _rawVersion = 3;

  /// Sunucuyla eşitler: sürüm saklanan veriyle aynıysa (açılışta tek küçük
  /// istek) null döner; değilse veriyi indirip saklar ve döndürür.
  static Future<Map<String, dynamic>?> _sync(
    String key,
    String leagueId,
    AppSessionState session,
  ) async {
    final scopes = _versionScopes(_memCache[key]);
    // Eski biçimde saklanmış kopya (ör. liderlerin güncel takımı yok) sürüm
    // aynı olsa da yeniden indirilir.
    final sameShape = _memCache[key]?['raw_v'] == _rawVersion;
    if (_memCache[key] != null &&
        sameShape &&
        await VersionedCache.unchanged(key, scopes)) {
      _fetchedAt[key] = DateTime.now();
      return null;
    }
    // Sürüm, veriyle aynı anda istenir (fazladan tur yok).
    final stampF = DataVersions.stamp(scopes);
    final raw = await _fetchRaw(leagueId, session);
    final stamp = await stampF;
    // Sezon değiştiyse (yeni sezon) damga yeni sezona göre alınır.
    final fresh = _versionScopes(raw);
    final savedStamp = _sameScopes(fresh, scopes)
        ? stamp
        : await DataVersions.stamp(fresh);
    // Yalnızca damga saklanır (veri zaten panonun kendi önbelleğinde).
    unawaited(VersionedCache.save(key, true, savedStamp));
    _memCache[key] = raw;
    _fetchedAt[key] = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(raw));
    } catch (_) {}
    return raw;
  }

  /// Panonun bağlı olduğu veri sürümleri: sezonun verisi + genel tablolar.
  static List<String> _versionScopes(Map<String, dynamic>? raw) {
    final season = raw?['season'];
    final id = season is Map ? season['id']?.toString() : null;
    return [
      if (id != null) 'season:$id',
      'seasons',
      'teams',
      'leagues',
      'players',
      'pitches',
    ];
  }

  static bool _sameScopes(List<String> a, List<String> b) =>
      a.length == b.length && a.every(b.contains);

  /// Sorgular: sezon (1 tur), ardından geri kalan her şey paralel (1 tur).
  static Future<Map<String, dynamic>> _fetchRaw(
    String leagueId,
    AppSessionState session,
  ) async {
    // Birden çok aktif sezon (yaş kategorisi) varsa seçili kategori.
    final cat = SeasonCategory.of(leagueId);
    final seasons = cat != null
        ? await _sb
              .from('seasons')
              .select('id, name, is_active, start_date')
              .eq('id', cat)
              .limit(1)
        : await _sb
              .from('seasons')
              .select('id, name, is_active, start_date')
              .eq('league_id', leagueId)
              .isFilter('deleted_at', null)
              .order('is_active', ascending: false)
              .order('start_date', ascending: false)
              .order('name')
              .limit(1);
    if (seasons.isEmpty) return {'season': null};
    final season = seasons.first;
    final seasonId = season['id'].toString();
    final playerId = session.playerId ?? '';
    final isOwner =
        session.isAdmin || session.ownedLeagueIds.contains(leagueId);

    Future<List<dynamic>> none() async => const [];
    // Turnuvanın fotoğraf haritası verilerle aynı anda (cihaz kopyası varsa
    // sorgusuz).
    final photosF = LeaguePhotos.ensure(leagueId);
    final r = await Future.wait<dynamic>([
      _sb
          .from('season_teams')
          .select('team_id, group_id, teams(id, name, logo_url, first_color)')
          .eq('season_id', seasonId),
      _sb
          .from('groups')
          .select('id, name, region_id, season_regions(name)')
          .eq('season_id', seasonId),
      _sb.from('matches').select('*, pitches(name)').eq('season_id', seasonId),
      _sb
          .from('match_events')
          .select(
            'match_id, player_id, assist_player_id, team_id, is_own_goal, '
            'scorer:players!match_events_player_id_fkey(name, surname, photo_url, photo_league_id), '
            'assister:players!match_events_assist_player_id_fkey(name, surname, photo_url, photo_league_id)',
          )
          .eq('season_id', seasonId)
          .eq('event_type', 'goal'),
      _sb
          .from('leagues')
          .select('roster_open_hours')
          .eq('id', leagueId)
          .maybeSingle(),
      playerId.isEmpty
          ? none()
          : _sb
                .from('season_team_players')
                .select('team_id')
                .eq('season_id', seasonId)
                .eq('player_id', playerId)
                .eq('is_active', true),
      playerId.isEmpty
          ? none()
          : _sb
                .from('player_penalties')
                .select('remaining_matches, match_count')
                .eq('season_id', seasonId)
                .eq('player_id', playerId)
                .eq('status', 'approved')
                .eq('is_active', true),
      isOwner
          ? _sb
                .from('player_penalties')
                .select('id, match_id')
                .eq('season_id', seasonId)
                .eq('status', 'pending')
          : none(),
      // Süren onaylı cezalar (ana sayfada "Cezalılar").
      _sb
          .from('player_penalties')
          .select(
            'player_id, remaining_matches, match_count, '
            'players(name, surname, photo_url, photo_league_id)',
          )
          .eq('season_id', seasonId)
          .eq('status', 'approved')
          .eq('is_active', true),
    ]);
    final suspended = (r[8] as List?) ?? const [];
    // Turnuva fotoğrafı: gol/asist liderlerinde ve cezalılarda yalnız bu
    // turnuvanın fotoğrafı, yoksa kişinin kendi fotoğrafı.
    await photosF;
    void leaguePhoto(Object? m, Object? playerId) {
      if (m is! Map) return;
      m['photo_url'] = LeaguePhotos.pick(
        (playerId ?? '').toString(),
        url: m['photo_url']?.toString(),
        urlLeagueId: m['photo_league_id']?.toString(),
        leagueId: leagueId,
      );
    }

    for (final e in (r[3] as List?) ?? const []) {
      if (e is! Map) continue;
      leaguePhoto(e['scorer'], e['player_id']);
      leaguePhoto(e['assister'], e['assist_player_id']);
    }
    for (final x in suspended) {
      if (x is Map) leaguePhoto(x['players'], x['player_id']);
    }
    // Cezalıların ve gol/asist liderlerinin bugünkü (aktif) takımı: transfer
    // olan oyuncu eski takımıyla görünmesin.
    final rosterIds = <String>{
      for (final x in suspended) x['player_id'].toString(),
      for (final e in (r[3] as List? ?? const [])) ...[
        (e['player_id'] ?? '').toString(),
        (e['assist_player_id'] ?? '').toString(),
      ],
    }..remove('');
    var suspRoster = const <dynamic>[];
    var leaderApps = const <dynamic>[];
    if (rosterIds.isNotEmpty) {
      Future<List<dynamic>> safe(Future<dynamic> f) async {
        try {
          return ((await f) as List?) ?? const [];
        } catch (_) {
          return const [];
        }
      }

      // Aktif takım + liderlerin oynadığı maç sayısı aynı turda.
      (suspRoster, leaderApps) = await (
        safe(
          _sb
              .from('season_team_players')
              .select('player_id, team_id')
              .eq('season_id', seasonId)
              .eq('is_active', true),
        ),
        safe(_sb.rpc('season_leader_matches', params: {'p_season': seasonId})),
      ).wait;
    }
    return {
      'raw_v': _rawVersion,
      'season': season,
      'season_teams': r[0],
      'groups': r[1],
      'matches': r[2],
      'events': r[3],
      'open_hours': (r[4] as Map?)?['roster_open_hours'],
      'my_player_teams': r[5],
      'my_penalties': r[6],
      'pending': (r[7] as List).length,
      'pending_rows': r[7],
      'suspended': suspended,
      'susp_roster': suspRoster,
      'leader_apps': leaderApps,
    };
  }

  /// Ham veriden pano modeli (önbellekten de aynı yol).
  _DashData? _build(Map<String, dynamic> raw, AppSessionState session) {
    final season = raw['season'] as Map?;
    if (season == null) return null;
    final seasonId = season['id'].toString();

    // Gruplu sezonda gruba atanmamış takım (sezona kayıtlı ama oynamıyor)
    // sayılmaz.
    final hasGroups = (raw['groups'] as List? ?? const []).isNotEmpty;
    final teams = <String, _TeamInfo>{};
    for (final r in (raw['season_teams'] as List? ?? const [])) {
      final t = (r['teams'] as Map?) ?? const {};
      final id = (r['team_id'] ?? '').toString();
      if (id.isEmpty) continue;
      if (hasGroups && r['group_id'] == null) continue;
      teams[id] = _TeamInfo(
        id: id,
        name: (t['name'] ?? '').toString(),
        logoUrl: (t['logo_url'] ?? '').toString(),
        color: _TeamInfo._hex(t['first_color']),
        groupId: r['group_id']?.toString(),
      );
    }

    final groups = <String, String>{};
    final groupRegion = <String, String>{};
    final groupRegionId = <String, String>{};
    for (final g in (raw['groups'] as List? ?? const [])) {
      final id = g['id'].toString();
      final rid = g['region_id']?.toString();
      if (rid != null && rid.isNotEmpty) groupRegionId[id] = rid;
      groups[id] = (g['name'] ?? '').toString();
      final region = (g['season_regions'] as Map?)?['name'];
      if (region != null) groupRegion[id] = region.toString();
    }

    final matches = <MatchModel>[
      for (final m in (raw['matches'] as List? ?? const []))
        MatchModel.fromMap(
          Map<String, dynamic>.from(m as Map)
            ..['pitch_name'] = (m['pitches'] as Map?)?['name'],
          m['id'].toString(),
        ),
    ];

    // Oyuncunun sezondaki aktif takımı (transfer sonrası yeni takım).
    final curTeam = <String, String>{
      for (final r in (raw['susp_roster'] as List? ?? const []))
        r['player_id'].toString(): r['team_id'].toString(),
    };
    final scorerMap = <String, _Scorer>{};
    final assistMap = <String, _Scorer>{};
    var totalGoals = 0;
    void bump(Map<String, _Scorer> into, String pid, Map? p, String teamId) {
      if (pid.isEmpty) return;
      teamId = curTeam[pid] ?? teamId;
      into
          .putIfAbsent(
            pid,
            () => _Scorer(
              pid,
              '${p?['name'] ?? ''} ${p?['surname'] ?? ''}'.trim(),
              teamId,
              (p?['photo_url'] ?? '').toString(),
            ),
          )
          .goals++;
    }

    // Ertelenen / iptal maçların golleri sayılmaz.
    final unplayed = {
      for (final m in (raw['matches'] as List? ?? const []))
        if (m['status'] == 'cancelled' || m['status'] == 'postponed')
          (m['id'] ?? '').toString(),
    };
    for (final e in (raw['events'] as List? ?? const [])) {
      if (unplayed.contains((e['match_id'] ?? '').toString())) continue;
      totalGoals++;
      if (e['is_own_goal'] == true) continue;
      final team = (e['team_id'] ?? '').toString();
      bump(scorerMap, (e['player_id'] ?? '').toString(), e['scorer'], team);
      bump(
        assistMap,
        (e['assist_player_id'] ?? '').toString(),
        e['assister'],
        team,
      );
    }
    // Krallık eşitliği (İstatistik ekranıyla aynı): az maç oynayan →
    // takımı puan tablosunda üstte olan → ada göre. Tek 1. olur.
    final apps = <String, int>{
      for (final r in (raw['leader_apps'] as List? ?? const []))
        (r['player_id'] ?? '').toString(): (r['matches'] as num?)?.toInt() ?? 0,
    };
    for (final s in [...scorerMap.values, ...assistMap.values]) {
      s.apps = apps[s.playerId] ?? 0;
    }
    final teamPos = _teamPositions(matches, teams);
    List<_Scorer> ranked(Map<String, _Scorer> m) =>
        m.values.toList()..sort((a, b) {
          var c = b.goals.compareTo(a.goals);
          if (c != 0) return c;
          c = a.apps.compareTo(b.apps);
          if (c != 0) return c;
          c = (teamPos[a.teamId] ?? 999).compareTo(teamPos[b.teamId] ?? 999);
          return c != 0 ? c : a.name.compareTo(b.name);
        });

    // Kişinin bu sezondaki takım(lar)ı: oyuncu kaydı + sorumlusu olduğu.
    final myTeams = <String>{
      for (final m in session.managedTeams)
        if (m.seasonId == seasonId) m.teamId,
      if (session.teamId != null && teams.containsKey(session.teamId))
        session.teamId!,
      for (final r in (raw['my_player_teams'] as List? ?? const []))
        r['team_id'].toString(),
    };
    final suspTeam = <String, String>{
      for (final r in (raw['susp_roster'] as List? ?? const []))
        r['player_id'].toString(): r['team_id'].toString(),
    };
    final suspended = <_Scorer>[];
    for (final r in (raw['suspended'] as List? ?? const [])) {
      final pl = (r['players'] as Map?) ?? const {};
      final pid = r['player_id'].toString();
      final total = (r['match_count'] as num?)?.toInt() ?? 0;
      final left = (r['remaining_matches'] as num?)?.toInt() ?? total;
      if (left <= 0) continue;
      suspended.add(
        _Scorer(
            pid,
            [
              (pl['name'] ?? '').toString().trim(),
              (pl['surname'] ?? '').toString().trim(),
            ].where((e) => e.isNotEmpty).join(' '),
            suspTeam[pid] ?? '',
            (pl['photo_url'] ?? '').toString(),
          )
          ..goals = left
          ..total = total,
      );
    }
    suspended.sort((a, b) => b.goals.compareTo(a.goals));
    var activePenalty = 0;
    for (final p in (raw['my_penalties'] as List? ?? const [])) {
      activePenalty +=
          ((p['remaining_matches'] ?? p['match_count']) as num?)?.toInt() ?? 0;
    }

    // Turnuva özeti: gol sayısı oynanmış maçların skorlarından (hızlı skor
    // girişiyle olaysız kaydedilen maçlar da sayılsın).
    var scoreGoals = 0;
    for (final m in matches) {
      if (m.status == MatchStatus.finished) {
        scoreGoals += m.homeScore + m.awayScore;
      }
    }
    if (scoreGoals > totalGoals) totalGoals = scoreGoals;

    return _DashData(
      seasonId: seasonId,
      seasonName: (season['name'] ?? '').toString(),
      openHours: (raw['open_hours'] as num?)?.toInt() ?? 1,
      teams: teams,
      groups: groups,
      groupRegion: groupRegion,
      groupRegionId: groupRegionId,
      matches: matches,
      myTeamIds: myTeams,
      scorers: ranked(scorerMap),
      assisters: ranked(assistMap),
      suspended: suspended,
      totalGoals: totalGoals,
      activePenaltyMatches: activePenalty,
      pendingPenalties: (raw['pending'] as num?)?.toInt() ?? 0,
      pendingPenaltyMatchIds: [
        for (final p in (raw['pending_rows'] as List? ?? const []))
          (p as Map)['match_id']?.toString(),
      ],
    );
  }

  // ---- Yardımcılar ----------------------------------------------------

  /// Maç başlangıcı (Türkiye saati, UTC+3) UTC olarak.
  static DateTime? _kickoff(MatchModel m) {
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    final t = RegExp(
      r'^(\d{1,2}):(\d{2})',
    ).firstMatch((m.matchTime ?? '').trim());
    if (d == null) return null;
    final h = t == null ? 0 : int.parse(t.group(1)!);
    final min = t == null ? 0 : int.parse(t.group(2)!);
    return DateTime.utc(
      d.year,
      d.month,
      d.day,
      h,
      min,
    ).subtract(const Duration(hours: 3));
  }

  /// Yeni tarihli, bitmemiş erteleme maçı (oynanınca karttan çıkar).
  static bool _isOpenMakeUp(MatchModel m) =>
      m.status == MatchStatus.notStarted ||
      m.status == MatchStatus.live ||
      m.status == MatchStatus.halftime;

  static bool _isLive(MatchModel m) =>
      m.status == MatchStatus.live || m.status == MatchStatus.halftime;

  static const _days = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
  static const _monthsLong = [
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
  static const _daysLong = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];

  static DateTime _tr(DateTime utc) => utc.add(const Duration(hours: 3));

  String _countdown(DateTime kickoffUtc) {
    final d = kickoffUtc.difference(DateTime.now().toUtc());
    if (d.isNegative) return 'Başladı';
    if (d.inDays >= 1) return '${d.inDays}g ${d.inHours % 24}s kaldı';
    if (d.inHours >= 1) return '${d.inHours}s ${d.inMinutes % 60}dk kaldı';
    return '${d.inMinutes}dk kaldı';
  }

  /// Takım logosuna / satırına dokununca takımın sayfası.
  Future<void> _openTeam(
    String seasonId,
    String id,
    String name,
    String logo,
  ) async {
    if (id.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => StyleScope(
          child: TeamSquadScreen(
            teamId: id,
            tournamentId: seasonId,
            teamName: name,
            teamLogoUrl: logo,
          ),
        ),
      ),
    );
  }

  void _openMatch(MatchModel m, {int tab = 0}) {
    final isAdmin = AppSession.of(context).value.isAdmin;
    Navigator.of(context).push(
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
  }

  /// Takım sorumlusu: esameyi kağıttan okut ya da elle gir.
  Future<void> _esameChoice(
    MatchModel m,
    String teamId,
    String teamName,
  ) async {
    Widget option({
      required IconData icon,
      required String title,
      required String sub,
      required bool scan,
      required BuildContext ctx,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scan
            ? DashColors.accent().withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: AppStyle.r(16),
        child: InkWell(
          borderRadius: AppStyle.r(16),
          onTap: () => Navigator.of(ctx).pop(scan),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Icon(icon, color: scan ? DashColors.accent() : Colors.white70),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: _barlow(size: 16, weight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        style: _barlow(size: 12.5, color: DashColors.muted),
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
    final scan = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: DashColors.surface,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Esameyi nasıl gireceksin?',
                style: _barlow(size: 18, weight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                [teamName, ?m.matchTime].join(' · '),
                style: _barlow(size: 13, color: DashColors.muted),
              ),
              const SizedBox(height: 14),
              option(
                icon: Icons.document_scanner_outlined,
                title: 'Kağıttan okut',
                sub:
                    'Esame kağıdının fotoğrafını çek, liste kendiliğinden dolsun',
                scan: true,
                ctx: ctx,
              ),
              option(
                icon: Icons.edit_note_rounded,
                title: 'Elle gir',
                sub: 'Kadrodan seç; ankete evet diyenler ayrı sekmede',
                scan: false,
                ctx: ctx,
              ),
            ],
          ),
        ),
      ),
    );
    if (scan == null || !mounted) return;
    if (!await matchControlGate(context, m) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EsameEditScreen(
          match: m,
          teamId: teamId,
          teamName: teamName,
          isHome: teamId == m.homeTeamId,
          autoScan: scan,
        ),
      ),
    );
  }

  /// Takım sorumlusu: katılım anketi (yanıtlar, WhatsApp bağlantıları).
  Future<void> _pollSheet(
    MatchModel m,
    String teamId,
    String teamName,
    String rivalName,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DashColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: AttendanceCard(
              match: m,
              teamId: teamId,
              teamName: teamName,
              rivalName: rivalName,
            ),
          ),
        ),
      ),
    );
    AttendanceHomeCard.refresh.value++;
  }

  Future<void> _pickFollowedTeam(_DashData data) async {
    final list = data.teams.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DashColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Takımını seç',
                  style: _barlow(size: 18, weight: FontWeight.w800),
                ),
              ),
              for (final t in list)
                ListTile(
                  leading: TeamBadge(
                    name: t.name,
                    logoUrl: t.logoUrl,
                    color: t.color,
                    size: 34,
                  ),
                  title: Text(t.name, style: _barlow(weight: FontWeight.w700)),
                  subtitle: t.groupId == null || data.groups.length < 2
                      ? null
                      : Text(
                          data.groups[t.groupId] ?? '',
                          style: _barlow(size: 12, color: DashColors.muted),
                        ),
                  trailing: t.id == _followedTeamId
                      ? Icon(Icons.check_rounded, color: DashColors.accent())
                      : null,
                  onTap: () => Navigator.pop(ctx, t.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_followKey, picked);
    } catch (_) {}
    if (mounted) setState(() => _followedTeamId = picked);
    // Bildirim için DB'ye de (misafire cihaza bağlı isimsiz oturum açılır).
    unawaited(
      NotificationPrefsService.setFollowedTeam(
        widget.league.id,
        picked,
        ensureSession: true,
      ).catchError((Object _) {}),
    );
    // İlk takipte bir kez "Bildirimlere izin ver".
    if (mounted) {
      unawaited(PushPrompt.maybeShow(context, PushPromptReason.follow));
    }
  }

  // ---- Görünüm --------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    _ensureLoaded(session);
    final data = _data;
    final top = MediaQuery.paddingOf(context).top;
    HomeOrder.ensureFor(Me.id);
    final parts = data == null ? null : _body(session, data);
    Widget pad(Widget w) =>
        Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 0), child: w);
    final Widget content;
    if (data != null) {
      content = const SizedBox.shrink();
    } else if (!_loadedOnce) {
      // İlk yükleme: yazı yerine iskelet (sonradan değişen metin yok).
      content = _skeleton();
    } else if (_failed) {
      content = _message('Veriler yüklenemedi. Aşağı çekip yenileyin.');
    } else {
      content = _message('Bu turnuvada henüz sezon yok.');
    }
    // Sponsor şeridi sabit (menü bantta); selamlama içerikle kayar.
    return Column(
      children: [
        SizedBox(height: top),
        // Çok bölgeli sezon: bandın hemen altında bölge şeridi (sezon
        // seçimi bantta turnuva adının altında).
        _seasonStrip(data),
        // Bandın hemen altında dönen sponsor şeridi (sponsor yoksa boş).
        SponsorStrip(leagueId: widget.league.id),
        // Profesyonel lig skorları: kayan şerit (admin; açılınca herkes).
        // Menüdeki "Profesyonel Ligler" anahtarı kapanınca şerit anında kalkar.
        ListenableBuilder(
          listenable: Listenable.merge([
            AppSettings.proScoresEnabled,
            ProStandings.shown,
          ]),
          builder: (context, _) =>
              ProStandings.shown.value &&
                  ProScores.visibleFor(AppSession.of(context).value)
              ? const ProScoresTicker()
              : const SizedBox.shrink(),
        ),
        // Yönetim Paneli'ne geçiş: sponsor şeridinin altında ince şerit.
        ListenableBuilder(
          listenable: AdminPanelAccess.changes,
          builder: (context, _) {
            final session = AppSession.of(context).value;
            if (!AdminPanelAccess.visible(session)) {
              return const SizedBox.shrink();
            }
            // Açılışta panel artık kendiliğinden açılmaz: herkes Ana
            // Sayfa ile başlar (panel menüden / şeritten).
            // Yeni menüde Yönetim Paneli menüde düğme: şerit yok.
            if (MenuV2.on(isAdmin: session.isAdmin)) {
              return const SizedBox.shrink();
            }
            return AdminPanelStrip(leagueId: widget.league.id);
          },
        ),
        Expanded(
          child: RefreshIndicator(
            color: DashColors.accent(),
            onRefresh: _refresh,
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _greetingFor(session, data),
                // Planlı / süren canlı kura: selamlamanın hemen altında
                // (geri sayım, sonra yanıp sönen CANLI · İzle).
                KuraHomeBand(leagueId: widget.league.id),
                // Bugünün maçları: selamlamanın altında yana kaydırılan
                // kartlar (maç yoksa yer kaplamaz).
                if (data != null) _todayStrip(data),
                // Selamlamanın altında: Arkadaşını Davet Et (✕ 30 gün),
                // takımını seç / takip ettiğin takım, misafire "Bu turnuvada
                // oynuyor musun?" (✕ 10 gün). Aralarında standart 12 boşluk.
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (InviteFriend.visible(session))
                        const InviteFriendStrip(),
                      if (data != null && _showFollowCard(session, data))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _followCard(data),
                        ),
                      // Takım sorumlusunun kadro isteği (oyuncu onaylar).
                      const RosterOfferCard(),
                      ClaimProfileCard(seasonId: data?.seasonId),
                      // Takım sorumlusuna: telefon / uygulama / kimlik özeti.
                      TeamSummaryHomeCard(seasonId: data?.seasonId),
                      // Kurucu başkan / bölge sorumlusu / admin: sezonun
                      // takımlarında telefon / uygulama / kimlik oranları.
                      SeasonSummaryHomeCard(
                        leagueId: widget.league.id,
                        seasonId: data?.seasonId,
                      ),
                    ],
                  ),
                ),
                // Yönetim Paneli açık olanlarda bu uyarılar panelde gösterilir.
                if (!AdminPanelAccess.visible(session)) ...[
                  OverdueResultsBanner(
                    leagueId: widget.league.id,
                    regionId: data == null ? null : _selectedRegion(data),
                  ),
                  UnassignedRefereesBanner(
                    leagueId: widget.league.id,
                    regionId: data == null ? null : _selectedRegion(data),
                  ),
                  UnscheduledMatchesBanner(
                    leagueId: widget.league.id,
                    regionId: data == null ? null : _selectedRegion(data),
                  ),
                ],
                // Sana Özel "!" sekmesi açıksa kimlik ve sağlık beyanı orada.
                if (session.playerId != null && !MyTodo.on(session))
                  const HomeIdentityCard(),
                if (session.playerId != null &&
                    SeasonHealthCard.enabledFor(session) &&
                    !MyTodo.on(session))
                  const SeasonHealthCard(),
                const RefereeHomeCard(),
                NotifInviteBanner(
                  leagueId: widget.league.id,
                  leagueName: widget.league.name,
                ),
                // Katılım kartı kaldırıldı: anket Sana Özel'deki Anket
                // düğmesinden yanıtlanır.
                // Uyarılar (ceza, onay bekleyenler) sabit: kartların üstünde.
                if (parts != null && parts.fixed.isNotEmpty)
                  pad(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: parts.fixed,
                    ),
                  ),
                if (data != null) const HomeOrderTip(),
                // Kartlar kişinin sırasıyla (düzenlemediyse varsayılan sıra).
                ..._orderedCards(session, data, parts, content, pad),
                if (data != null) const HomeOrderEditLink(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Ana sayfa kartları [HomeOrder.effective] sırasıyla. Veri gelmeden
  /// iskelet ilk veri kartının yerinde durur.
  List<Widget> _orderedCards(
    AppSessionState session,
    _DashData? data,
    ({List<Widget> fixed, Map<String, Widget> cards})? parts,
    Widget content,
    Widget Function(Widget) pad,
  ) {
    final outer = <String, Widget>{
      if (session.playerId != null && MyWeekCard.enabledFor(session))
        'sana_ozel': MyWeekCard(
          leagueId: widget.league.id,
          nextActions: (id, homeId, awayId) =>
              _nextActions(session, data, id, homeId, awayId),
        ),
      'mac_ozetleri': WeekSummariesCard(
        leagueId: widget.league.id,
        groupIds: data == null ? null : _regionGroups(data),
      ),
      'gol_videolari': WeekGoalsStrip(
        leagueId: widget.league.id,
        groupIds: data == null ? null : _regionGroups(data),
      ),
      'enler': TournamentInfoCard(
        seasonId: data?.seasonId,
        leagueName: widget.league.name,
        regionId: data == null ? null : _selectedRegion(data),
      ),
    };
    const outerKeys = {'sana_ozel', 'mac_ozetleri', 'gol_videolari', 'enler'};
    final out = <Widget>[];
    var placed = false;
    var pairedKings = false;
    for (final k in HomeOrder.effective) {
      if (outerKeys.contains(k)) {
        final w = outer[k];
        if (w != null) out.add(KeyedSubtree(key: ValueKey('hc_$k'), child: w));
        continue;
      }
      if (parts != null) {
        // Tablette Gol ve Asist Krallığı yan yana (ilki gelince ikisi).
        if (_wide && (k == 'krallik' || k == 'asist')) {
          if (k == 'asist' && pairedKings) continue;
          final g = parts.cards['krallik'];
          final a = parts.cards['asist'];
          if (g != null &&
              a != null &&
              HomeOrder.effective.contains('asist') &&
              HomeOrder.effective.contains('krallik')) {
            pairedKings = true;
            out.add(
              KeyedSubtree(
                key: const ValueKey('hc_krallik_asist'),
                child: pad(
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: g),
                      const SizedBox(width: 12),
                      Expanded(child: a),
                    ],
                  ),
                ),
              ),
            );
            continue;
          }
        }
        final w = parts.cards[k];
        if (w != null) {
          out.add(KeyedSubtree(key: ValueKey('hc_$k'), child: pad(w)));
        }
      } else if (!placed) {
        out.add(content);
        placed = true;
      }
    }
    if (parts == null && !placed) out.add(content);
    return out;
  }

  Widget _skeleton() {
    Widget block(double h) => Container(
      height: h,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: DashColors.surface,
        borderRadius: AppStyle.r(16),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
      child: Column(
        children: [block(190), block(84), block(56), block(56), block(150)],
      ),
    );
  }

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: _barlow(color: DashColors.muted),
    ),
  );

  /// Yeni ana sayfa: futbolcunun "Bu hafta sen" kartı görünürken selamlama
  /// ince satıra iner (ad ve fotoğraf kartın şeridinde); kart yokken bugünkü
  /// selamlama.
  Widget _greetingFor(AppSessionState session, _DashData? data) {
    final loggedIn = session.user != null && !session.user!.isAnonymous;
    if (!loggedIn ||
        session.playerId == null ||
        !HomeV2.on(isAdmin: session.isAdmin, uid: session.user?.id)) {
      return _greeting(session, data);
    }
    return ValueListenableBuilder<String?>(
      valueListenable: MyWeekCard.shownFor,
      builder: (context, shown, _) => shown == widget.league.id
          ? _slimGreeting(session, data)
          : _greeting(session, data),
    );
  }

  Widget _seasonStrip(_DashData? d) {
    final g = d == null ? null : _groupId(d);
    final mine = d == null ? null : _myGroupId(d);
    final ids = d == null
        ? <String>[]
        : (d.groups.keys.toList()..sort(
            (a, b) => d.groups[a]!.toLowerCase().compareTo(
              d.groups[b]!.toLowerCase(),
            ),
          ));
    return SeasonStrip(
      leagueId: widget.league.id,
      currentGroup: g,
      groups: [
        for (final id in ids)
          SeasonStripGroup(
            id: id,
            label: d!.groupRegion[id] ?? d.groups[id]!,
            teams: d.teams.values.where((t) => t.groupId == id).length,
            mine: id == mine,
          ),
      ],
      onGroup: (id) {
        if (mounted) setState(() => _pickedGroupId = id);
      },
    );
  }

  /// İnce selamlama: sezon (tek grupta bölge), grup seçici, kimlik çipi ve
  /// cevaplanan katılımın küçük ikonu (eskiden fotoğrafın durduğu yerde).
  Widget _slimGreeting(AppSessionState session, _DashData? data) {
    final group = data == null ? null : _groupId(data);
    final multi = data != null && data.groups.length > 1;
    // Sezon şeridi kapısı açıkken sezon adı yazılmaz (bant/şerit gösterir);
    // şerit görünüyorsa grup seçimi de şeritte. Satırda başka bir şey
    // kalmazsa satır hiç çizilmez (Bu hafta sen bandın altından başlar).
    final stripGate = SeasonStrip.gateOn(session);
    final stripShown = SeasonStrip.shows(session, data?.groups.length ?? 0);
    final groupHere = multi && group != null && !stripShown;
    if (stripGate) {
      return ListenableBuilder(
        listenable: Listenable.merge([
          AttendanceHomeCard.answered,
          IdentityService.changes,
          IdentityAccess.changes,
          SeasonCategory.changes,
        ]),
        builder: (context, _) {
          final pid = (session.playerId ?? '').trim();
          final verify =
              !kIsWeb &&
              pid.isNotEmpty &&
              IdentityAccess.visible(session) &&
              IdentityService.cached(pid) == false;
          // Katılım yanıtı Sana Özel kartında yazıyor; kısa yol ikonu
          // yalnız o kart kapalıysa (sorumlu anketi maç kartında görür).
          final answered = MyWeekCard.enabledFor(session)
              ? null
              : AttendanceHomeCard.answered.value;
          final region = group != null && !multi
              ? data!.groupRegion[group] ?? ''
              : '';
          if (!groupHere && !verify && answered == null && region.isEmpty) {
            // Bugünün maç kartları varsa onlar bandın hemen altından başlar.
            final today = data != null && _todayMatches(data).isNotEmpty;
            return SizedBox(height: today ? 0 : 10);
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    region,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _barlow(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                ),
                if (groupHere) ...[
                  const SizedBox(width: 10),
                  _groupPicker(data, group),
                ],
                if (verify) ...[
                  const SizedBox(width: 10),
                  VerifyPromptChip(session: session),
                ],
                if (answered != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: _attendanceIcon(answered),
                  ),
              ],
            ),
          );
        },
      );
    }
    final sub = [
      if (data != null && data.seasonName.isNotEmpty) data.seasonName,
      if (group != null && !multi) data!.groupRegion[group] ?? '',
    ].where((s) => s.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            DashColors.primary(),
            DashColors.ground.withValues(alpha: 0),
          ],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _barlow(
                size: 12.5,
                weight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
          ),
          if (multi && group != null) ...[
            const SizedBox(width: 10),
            _groupPicker(data, group),
          ],
          const SizedBox(width: 10),
          VerifyPromptChip(session: session),
          ValueListenableBuilder<String?>(
            valueListenable: AttendanceHomeCard.answered,
            builder: (_, status, _) =>
                status == null || MyWeekCard.enabledFor(session)
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: _attendanceIcon(status),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _greeting(AppSessionState session, _DashData? data) {
    final loggedIn = session.user != null && !session.user!.isAnonymous;
    final fullName = (session.displayName ?? '').trim();
    final group = data == null ? null : _groupId(data);
    // Birden fazla grup varsa grup sağdaki seçicide; altta yalnız sezon.
    // Sezon şeridi görünüyorsa bölge seçimi orada: burada tekrar edilmez.
    final multi = data != null && data.groups.length > 1;
    final groupHere =
        multi &&
        group != null &&
        !SeasonStrip.shows(session, data.groups.length);
    final sub = !loggedIn
        ? ''
        : [
            if (data != null && data.seasonName.isNotEmpty) data.seasonName,
            // Tek grupta grup adı yazılmaz; bölge varsa bölge yazılır.
            if (group != null && !multi) data!.groupRegion[group] ?? '',
          ].where((s) => s.isNotEmpty).join(' · ');
    // Yalnız bilgi satırı: ad ve sezon tek satırda, dar.
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 7, 16, 7),
      // Beyaz Bant: altında turnuva rengi geçişi yok (düz zemin).
      decoration: whiteBandActive()
          ? null
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  DashColors.primary(),
                  DashColors.ground.withValues(alpha: 0),
                ],
              ),
            ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: loggedIn && fullName.isNotEmpty
                        ? 'Merhaba, $fullName'
                        : 'Hoş geldin',
                    style: _barlow(size: 14, weight: FontWeight.w800),
                  ),
                  if (sub.isNotEmpty)
                    TextSpan(
                      text: '  ·  $sub',
                      style: _barlow(size: 12, color: Colors.white70),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Çok gruplu sezonda rozet grup seçicinin altında.
          if (groupHere) ...[
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _groupPicker(data, group),
                if (loggedIn) ...[
                  const SizedBox(height: 8),
                  VerifyPromptChip(session: session),
                ],
              ],
            ),
          ] else if (loggedIn) ...[
            const SizedBox(width: 10),
            VerifyPromptChip(session: session),
          ],
          // Katılım sorguları yanıtlandıysa kart yerine küçük ikon.
          if (loggedIn && !MyWeekCard.enabledFor(session))
            ValueListenableBuilder<String?>(
              valueListenable: AttendanceHomeCard.answered,
              builder: (_, status, _) => status == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: _attendanceIcon(status),
                    ),
            ),
          // Profile kısayol: sağda profil fotoğrafı (yoksa baş harfler).
          if (loggedIn && MyWeekCard.enabledFor(session)) ...[
            const SizedBox(width: 10),
            _profileShortcut(session, fullName),
          ],
        ],
      ),
    );
  }

  /// Yanıtlanmış katılım sorgusu: yeşil (geliyor) ya da kırmızı (gelemiyor)
  /// tikli ikon; dokununca katılım kartı açılır/kapanır.
  Widget _attendanceIcon(String status) {
    final yes = status == 'yes';
    final c = yes ? const Color(0xFF10B981) : const Color(0xFFF87171);
    return Semantics(
      button: true,
      label: yes ? 'Katılım: geliyorsun' : 'Katılım: gelemiyorsun',
      child: GestureDetector(
        onTap: () => AttendanceHomeCard.expanded.value =
            !AttendanceHomeCard.expanded.value,
        child: ValueListenableBuilder<bool>(
          valueListenable: AttendanceHomeCard.expanded,
          builder: (_, open, _) => SizedBox(
            width: 44,
            height: 40,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.withValues(alpha: open ? 0.3 : 0.15),
                    border: Border.all(color: c.withValues(alpha: 0.7)),
                  ),
                  child: Icon(Icons.how_to_reg_rounded, color: c, size: 21),
                ),
                Positioned(
                  right: 0,
                  top: -2,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: DashColors.ground, width: 1.5),
                    ),
                    child: Icon(
                      yes ? Icons.check_rounded : Icons.close_rounded,
                      size: 11,
                      color: const Color(0xFF04211A),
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

  Widget _profileShortcut(AppSessionState session, String name) {
    final photo = (session.photoUrl ?? '').trim();
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.isEmpty
        ? '?'
        : (words.length == 1
                  ? words.first.characters.first
                  : '${words.first.characters.first}${words.last.characters.first}')
              .replaceAll('i', 'İ')
              .trUpper;
    return Semantics(
      button: true,
      label: 'Profilim',
      child: GestureDetector(
        onTap: () => MainNavigator.tabRequest.value = MainNavigator.profileTab,
        child: Container(
          width: 32,
          height: 32,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: DashColors.raised,
            border: Border.all(color: DashColors.accent(), width: 2),
          ),
          alignment: Alignment.center,
          child: photo.isEmpty
              ? Text(
                  initials,
                  style: _barlow(size: 12, weight: FontWeight.w800),
                )
              : WebSafeImage(url: photo, fit: BoxFit.cover),
        ),
      ),
    );
  }

  /// Grup seçici: dokununca grupların listesi açılır; seçilen grubun özeti
  /// (bu hafta, puan durumu, geçen hafta) gösterilir.
  Widget _groupPicker(_DashData d, String current) {
    final ids = d.groups.keys.toList()
      ..sort(
        (a, b) =>
            d.groups[a]!.toLowerCase().compareTo(d.groups[b]!.toLowerCase()),
      );
    final keskin = KeskinBox.on;
    return Builder(
      builder: (ctx) => Material(
        // Keskin: seçici turnuva renginde eğik blok gibi dolu.
        color: keskin
            ? DashColors.accent()
            : Colors.white.withValues(alpha: 0.12),
        borderRadius: AppStyle.r(16),
        child: InkWell(
          borderRadius: AppStyle.r(16),
          onTap: () async {
            final box = ctx.findRenderObject() as RenderBox?;
            final overlay =
                Navigator.of(ctx).overlay?.context.findRenderObject()
                    as RenderBox?;
            if (box == null || overlay == null) return;
            final at = box.localToGlobal(
              box.size.bottomRight(Offset.zero),
              ancestor: overlay,
            );
            final picked = await showMenu<String>(
              context: ctx,
              color: DashColors.surface,
              shape: RoundedRectangleBorder(borderRadius: AppStyle.r(14)),
              position: RelativeRect.fromRect(
                Rect.fromLTWH(at.dx, at.dy + 4, 0, 0),
                Offset.zero & overlay.size,
              ),
              items: [
                for (final id in ids)
                  PopupMenuItem<String>(
                    value: id,
                    child: Row(
                      children: [
                        Icon(
                          id == current
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 18,
                          color: id == current ? Colors.white : Colors.white38,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          d.groups[id]!,
                          style: _barlow(size: 14, weight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            );
            if (picked != null && mounted) {
              setState(() => _pickedGroupId = picked);
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(
                    keskin
                        ? trUpper(d.groups[current] ?? '')
                        : d.groups[current] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _barlow(
                      size: 13,
                      weight: FontWeight.w800,
                      color: keskin ? AppStyle.t.onAccent : DashColors.text,
                    ),
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: keskin ? AppStyle.t.onAccent : Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Özetin grubu: seçilen grup, yoksa sorumlu olduğu bölgenin grubu, yoksa
  /// kişinin grubu, o da yoksa ilk grup (gruplar karışmasın; her grubun
  /// haftası farklı olabilir).
  /// Ana sayfada seçili bölge (bölgesiz turnuvada null).
  String? _selectedRegion(_DashData d) {
    final g = _groupId(d);
    return g == null ? null : d.groupRegionId[g];
  }

  /// Seçili bölgenin grupları (Haftanın Golleri süzmesi); bölge yoksa null.
  Set<String>? _regionGroups(_DashData d) {
    final r = _selectedRegion(d);
    if (r == null) return null;
    return {
      for (final e in d.groupRegionId.entries)
        if (e.value == r) e.key,
    };
  }

  String? _groupId(_DashData d) {
    final picked = _pickedGroupId;
    if (picked != null && d.groups.containsKey(picked)) return picked;
    final region = _regionGroupId(d);
    if (region != null) return region;
    final mine = _myGroupId(d);
    if (mine != null) return mine;
    if (d.groups.isEmpty) return null;
    final ids = d.groups.keys.toList()
      ..sort(
        (a, b) =>
            d.groups[a]!.toLowerCase().compareTo(d.groups[b]!.toLowerCase()),
      );
    return ids.first;
  }

  /// Bölge sorumlusunun bu sezondaki ilk bölgesinin grubu.
  String? _regionGroupId(_DashData d) {
    final regions = AppSession.of(context).value.regionsInSeason(d.seasonId)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final r in regions) {
      final ids =
          [
            for (final e in d.groupRegionId.entries)
              if (e.value == r.id && d.groups.containsKey(e.key)) e.key,
          ]..sort(
            (a, b) => d.groups[a]!.toLowerCase().compareTo(
              d.groups[b]!.toLowerCase(),
            ),
          );
      if (ids.isNotEmpty) return ids.first;
    }
    return null;
  }

  /// Kişinin (ya da takip ettiği takımın) grubu.
  String? _myGroupId(_DashData d) {
    for (final id in [...d.myTeamIds, ..._followedHere(d)]) {
      final g = d.teams[id]?.groupId;
      if (g != null) return g;
    }
    return null;
  }

  ({List<Widget> fixed, Map<String, Widget> cards}) _body(
    AppSessionState session,
    _DashData d,
  ) {
    final focusTeams = d.myTeamIds.isNotEmpty ? d.myTeamIds : _followedHere(d);
    final groupFilter = _groupId(d);
    // Bölüm bağlantıları: Turnuva Sayfası, kişinin grubu (yoksa ilk grup).
    void openHub(TournamentHubTab tab, {int? week, String? stats}) =>
        TournamentHubScreen.open(
          context,
          leagueId: widget.league.id,
          seasonId: d.seasonId,
          groupId: groupFilter ?? d.groups.keys.firstOrNull,
          initialTab: tab,
          initialWeek: week,
          initialStats: stats,
        );

    final sorted = [...d.matches]
      ..sort((a, b) {
        final ka = _kickoff(a), kb = _kickoff(b);
        if (ka == null || kb == null) {
          return (a.week ?? 0).compareTo(b.week ?? 0);
        }
        return ka.compareTo(kb);
      });
    bool inGroup(MatchModel m) =>
        groupFilter == null || m.groupId == groupFilter;

    // Sıradaki maç: odak takımın bitmemiş ilk maçı. Ertelenen maç yeni
    // tarihi gelecekte değilse (tarihsiz / geçmiş haftada kalmış) atlanır:
    // kartta tarihi yaklaşan en yakın maç görünür.
    final nowUtc = DateTime.now().toUtc();
    MatchModel? nextFor(Set<String?> teams) {
      for (final m in sorted) {
        if (m.status == MatchStatus.finished ||
            m.status == MatchStatus.cancelled) {
          continue;
        }
        if (m.status == MatchStatus.postponed) {
          final k = _kickoff(m);
          if (k == null || k.isBefore(nowUtc)) continue;
        }
        if (teams.contains(m.homeTeamId) || teams.contains(m.awayTeamId)) {
          return m;
        }
      }
      return null;
    }

    final next = nextFor(focusTeams);

    // Takip Ettiklerim (kapı follow_card_enabled): sıradaki maç kartı
    // yalnız futbolcu olmayan takım sorumlusuna (kendi takımı); takip
    // edilen takımların canlı / sıradaki maçları ayrı kartta.
    final followCard = _followCardOn(session);
    final managedHere = <String?>{
      for (final mt in session.managedTeams)
        if (mt.seasonId == d.seasonId) mt.teamId,
    };
    final mgrNext = followCard && session.playerId == null
        ? nextFor(managedHere)
        : null;
    final followedTeams = followCard
        ? ({..._followedHere(d)}..removeAll(d.myTeamIds))
        : <String>{};
    final followMatches = <MatchModel>[];
    if (followCard) {
      final seen = <String>{};
      for (final t in followedTeams) {
        final m = nextFor({t});
        if (m != null && seen.add(m.id)) followMatches.add(m);
      }
      followMatches.sort((a, b) {
        final la = _isLive(a), lb = _isLive(b);
        if (la != lb) return la ? -1 : 1;
        final ka = _kickoff(a), kb = _kickoff(b);
        if (ka == null || kb == null) return ka == null ? 1 : -1;
        return ka.compareTo(kb);
      });
    }

    // Bu hafta: canlı ya da oynanmamış maçı olan ilk hafta. Ertelenen /
    // iptal edilen maç haftayı açık tutmaz (yoksa pano o haftada kalırdı).
    final openWeeks = sorted
        .where(
          (m) =>
              m.status != MatchStatus.finished &&
              m.status != MatchStatus.postponed &&
              m.status != MatchStatus.cancelled &&
              // Yeni tarihli erteleme maçı eski haftasını açık tutmaz.
              !m.wasPostponed &&
              inGroup(m),
        )
        .map((m) => m.week ?? 0)
        .toList();
    final thisWeek = openWeeks.isEmpty
        ? null
        : openWeeks.reduce((a, b) => a < b ? a : b);
    final thisWeekMatches = thisWeek == null
        ? const <MatchModel>[]
        : sorted.where((m) => m.week == thisWeek && inGroup(m)).toList();

    // Play-Off: ligin son haftası bitince (ya da bu hafta yalnız Play-Off
    // maçlarıysa) "Bu Hafta" yerine kupa · tur başlıklı Play-Off kartı:
    // oynanmamış eşleşmeler + son 3 günde biten maçlar.
    bool isPo(MatchModel m) =>
        m.isKnockout && (m.cupRound ?? '').trim().isNotEmpty;
    final poAll = sorted.where((m) => isPo(m) && inGroup(m)).toList();
    final regular = sorted.where((m) => !isPo(m) && inGroup(m)).toList();
    final lastReg = regular.isEmpty
        ? null
        : regular.map((m) => m.week ?? 0).reduce((a, b) => a > b ? a : b);
    final lastRegDone =
        lastReg != null &&
        regular
            .where((m) => (m.week ?? 0) == lastReg)
            .every(
              (m) =>
                  m.status == MatchStatus.finished ||
                  m.status == MatchStatus.cancelled,
            );
    final poMode =
        poAll.isNotEmpty &&
        (lastRegDone ||
            (thisWeekMatches.isNotEmpty && thisWeekMatches.every(isPo)));
    var poMatches = const <MatchModel>[];
    if (poMode) {
      _loadPoTies(d.seasonId);
      final since = nowUtc.subtract(const Duration(days: 3));
      poMatches = [
        for (final m in poAll)
          if (m.status != MatchStatus.finished &&
                  m.status != MatchStatus.cancelled ||
              m.status == MatchStatus.finished &&
                  (_kickoff(m)?.isAfter(since) ?? false))
            m,
      ];
      if (poMatches.isEmpty) {
        final last = poAll
            .map((m) => m.week ?? 0)
            .reduce((a, b) => a > b ? a : b);
        poMatches = [
          for (final m in poAll)
            if ((m.week ?? 0) == last) m,
        ];
      }
      // Tur sırası (hafta), sonra kupa; aynı tur başlığı altında.
      poMatches = [...poMatches]
        ..sort((a, b) {
          final w = (a.week ?? 0).compareTo(b.week ?? 0);
          if (w != 0) return w;
          return (a.cupName ?? '').compareTo(b.cupName ?? '');
        });
    }

    // Geçen hafta: bu haftadan önceki, bitmiş maçı olan son hafta (bu
    // haftanın biten maçları yukarıda zaten görünür; aynı hafta iki kez
    // gösterilmez).
    final finishedWeeks = sorted
        .where(
          (m) =>
              m.status == MatchStatus.finished &&
              inGroup(m) &&
              (thisWeek == null || (m.week ?? 0) < thisWeek),
        )
        .map((m) => m.week ?? 0)
        .toList();
    final lastWeek = finishedWeeks.isEmpty
        ? null
        : finishedWeeks.reduce((a, b) => a > b ? a : b);
    final lastWeekMatches = lastWeek == null
        ? const <MatchModel>[]
        : sorted
              .where(
                (m) =>
                    m.week == lastWeek &&
                    inGroup(m) &&
                    m.status != MatchStatus.postponed,
              )
              .toList()
              .reversed
              .toList();

    // Ertelenen maçlar (bu haftanınkiler Bu Hafta'da görünür): haftasına
    // göre ayrı başlık altında.
    // Yeni tarihi girilmiş, henüz oynanmamış erteleme maçları da kartta
    // kalır (oynanınca çıkar); afişleri karttan alınır.
    // Erteleme maçları kartı: yeni tarihli erteleme maçı, maç gününden 3 gün
    // önce görünür, 1 gün sonra kalkar (canlı ve biten maç da kartta kalır).
    final today = DateUtils.dateOnly(DateTime.now());
    final makeUpNow = <MatchModel>[
      for (final m in sorted)
        if (m.wasPostponed &&
            inGroup(m) &&
            m.status != MatchStatus.cancelled &&
            m.status != MatchStatus.postponed)
          if (DateTime.tryParse(m.matchDate ?? '') case final day?)
            if (DateUtils.dateOnly(day).difference(today).inDays
                case >= -1 && <= 3)
              m,
    ];
    final makeUpNowIds = {for (final m in makeUpNow) m.id};
    final postponedByWeek = <int, List<MatchModel>>{};
    final makeUps = <MatchModel>[];
    for (final m in sorted) {
      final makeUp = m.wasPostponed && _isOpenMakeUp(m);
      if ((m.status != MatchStatus.postponed && !makeUp) || !inGroup(m)) {
        continue;
      }
      if (thisWeek != null && m.week == thisWeek) continue;
      if (makeUp && (m.matchDate ?? '').isNotEmpty) makeUps.add(m);
      // Erteleme maçları kartındaki maç aşağıdaki listede tekrar etmez.
      if (makeUpNowIds.contains(m.id)) continue;
      postponedByWeek.putIfAbsent(m.week ?? 0, () => []).add(m);
    }
    final postponedWeeks = postponedByWeek.keys.toList()..sort();

    final hasOwnTeam = d.myTeamIds.isNotEmpty;
    // Birden fazla grup varsa krallıklar yalnız seçili grubun takımlarından.
    List<_Scorer> leadersInGroup(List<_Scorer> list) =>
        d.groups.length > 1 && groupFilter != null
        ? [
            for (final p in list)
              if (d.teams[p.teamId]?.groupId == groupFilter) p,
          ]
        : list;
    final scorers = leadersInGroup(d.scorers);
    final assisters = leadersInGroup(d.assisters);
    final suspendedHere = leadersInGroup(d.suspended);
    // Birden fazla grup varsa yalnız seçili grubun maçlarından doğan
    // cezalar (maçsız elle girilen ceza her grupta sayılır).
    final matchGroup = {for (final m in d.matches) m.id: m.groupId};
    final pendingHere = d.groups.length > 1 && groupFilter != null
        ? d.pendingPenaltyMatchIds
              .where((id) => id == null || matchGroup[id] == groupFilter)
              .length
        : d.pendingPenalties;
    final isOwner =
        session.isAdmin || session.ownedLeagueIds.contains(widget.league.id);

    // Turnuva özeti yan menüde de (yeni menü) görünür.
    HomeSummary.publish((
      leagueId: widget.league.id,
      season: d.seasonName,
      week: thisWeek,
      teams: d.teams.length,
      matches: d.matches.where((m) => m.status == MatchStatus.finished).length,
      goals: d.totalGoals,
      live: d.matches.where(_isLive).length,
    ));
    final menuV2 = MenuV2.on(isAdmin: session.isAdmin);

    // Sabit uyarılar (ceza, onay bekleyenler) kartların üstünde; kartlar
    // kişinin / varsayılan sırasıyla (HomeOrder).
    final siradaki = <Widget>[
      if (!hasOwnTeam && !menuV2) ...[
        _summaryCard(d, thisWeek, showFollow: true),
        const SizedBox(height: 12),
      ],
      if (mgrNext != null) ...[
        _nextMatchCard(session, d, mgrNext, title: 'TAKIMININ MAÇI'),
        const SizedBox(height: 12),
      ],
      // Futbolcu sıradaki maçlarını Bu hafta sen › BU HAFTA'da görür.
      if (!followCard &&
          next != null &&
          !(session.playerId != null &&
              MyWeekCard.enabledFor(session) &&
              MyWeekCard.upcomingFor(session))) ...[
        _nextMatchCard(session, d, next),
        const SizedBox(height: 12),
      ],
    ];
    return (
      fixed: <Widget>[
        if (d.activePenaltyMatches > 0) ...[
          _alert('Cezalısın: ${d.activePenaltyMatches} maç daha oynayamazsın.'),
          const SizedBox(height: 12),
        ],
        // Turnuva çipli kimlik istiyorsa: oyuncuya ve takım sorumlusuna uyarı.
        if (session.user != null)
          FutureBuilder<Map<String, dynamic>>(
            future: IdentityService.myWarnings(),
            builder: (context, snap) {
              final w = snap.data ?? const <String, dynamic>{};
              final mine = [
                for (final x in (w['player'] as List? ?? const []))
                  if ('${x['league']}' == widget.league.name) x,
              ];
              final teams = [
                for (final x in (w['teams'] as List? ?? const []))
                  if ('${x['league']}' == widget.league.name) x,
              ];
              if (mine.isEmpty && teams.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (mine.isNotEmpty) ...[
                    _alert(
                      'Mavi tik gerekli: ${widget.league.name} turnuvasında '
                      'kimliği çipli okutulmayan oyuncu esameye yazılamaz. '
                      'Kimliğini okutmak için takım sorumlunla görüş.',
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final t in teams) ...[
                    _alert(
                      '${t['team']}: ${(t['players'] as List).length} '
                      'oyuncunun mavi tiki yok '
                      '(${(t['players'] as List).take(3).join(', ')}'
                      '${(t['players'] as List).length > 3 ? '…' : ''}). '
                      'Esameye yazılamazlar; kadrodan kimlik okutun.',
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              );
            },
          ),
        // Yönetim Paneli açık olanlarda onay uyarıları panelde gösterilir.
        if (!AdminPanelAccess.visible(session) &&
            isOwner &&
            pendingHere > 0) ...[
          // Dokununca ceza onayları ekranı, ana sayfada seçili turnuva,
          // sezon ve grupla süzülmüş olarak.
          _alert(
            '$pendingHere kart cezası onayını bekliyor. '
            'Onaylamak için dokun.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(
                  name: 'AdminPenaltyManagementScreen',
                ),
                builder: (_) => AdminPenaltyManagementScreen(
                  initialLeagueId: widget.league.id,
                  initialSeasonId: d.seasonId,
                  initialGroupId: d.groups.length > 1 ? groupFilter : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        // Onay bekleyen otomatik haberler: admin, kurucu başkan, bölge
        // sorumlusu (yeni haber ekranları kapalı olsa da).
        if (!AdminPanelAccess.visible(session) &&
            (session.panelLeagueIds?.contains(widget.league.id) ?? true))
          StreamBuilder<List<NewsItem>>(
            stream: ServiceLocator.leagueService.watchNewsFeed(
              leagueId: widget.league.id,
              pending: true,
            ),
            builder: (context, snap) {
              final n = (snap.data ?? const <NewsItem>[])
                  .where((x) => x.tournamentId == widget.league.id)
                  .length;
              if (n == 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _alert(
                  '$n haber onayını bekliyor. Manşeti düzenleyip '
                  'yayınlamak için dokun.',
                  onTap: () => openNewsList(
                    context,
                    leagueId: widget.league.id,
                    pending: true,
                  ),
                ),
              );
            },
          ),
        // Onay bekleyen yorumlar (haber sorumluları).
        if (!AdminPanelAccess.visible(session) &&
            (session.panelLeagueIds?.contains(widget.league.id) ?? true))
          FutureBuilder<int>(
            future: NewsTalkService.pendingCount(widget.league.id),
            builder: (context, snap) {
              final n = snap.data ?? 0;
              if (n == 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _alert(
                  '$n yorum onayını bekliyor. İncelemek için dokun.',
                  onTap: () =>
                      NewsCommentReviewScreen.open(context, widget.league.id),
                ),
              );
            },
          ),
      ],
      cards: <String, Widget>{
        if (siradaki.isNotEmpty)
          'siradaki': Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: siradaki,
            ),
          ),
        'takip': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (followMatches.isNotEmpty) ...[
              _followingCard(d, followMatches, followedTeams, openHub),
              const SizedBox(height: 12),
            ],
          ],
        ),
        'haberler': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Son dakika haber kartı (mevcut bileşen).
            // Yalnız bu turnuvanın ve kişinin bölgesinin haberleri.
            // Yeni haberler (Kart Akışı) açılana dek yalnız admin görür.
            if (session.isAdmin || AppSettings.newsScreenEnabled.value)
              HomeNewsStrip(
                leagueId: widget.league.id,
                regionId: groupFilter == null
                    ? null
                    : d.groupRegionId[groupFilter],
              )
            else
              HomeNewsCard(
                // Panelin kendi kenar boşluğu var; kart diğerleriyle aynı genişlikte.
                inset: 0,
                leagueId: widget.league.id,
                regionId: groupFilter == null
                    ? null
                    : d.groupRegionId[groupFilter],
              ),
          ],
        ),
        'bu_hafta': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (makeUpNow.isNotEmpty)
              _section(
                'ERTELEME MAÇLARI',
                'Fikstür',
                // Fikstürde erteleme maçı kendi haftasında (ayrı sayfa yok).
                () => openHub(
                  TournamentHubTab.fixture,
                  week: makeUpNow.first.week,
                ),
                [
                  for (var i = 0; i < makeUpNow.length; i++) ...[
                    if (i == 0 ||
                        makeUpNow[i].matchDate != makeUpNow[i - 1].matchDate)
                      _poGroupHead(_dayLabel(makeUpNow[i].matchDate)),
                    _matchRow(d, makeUpNow[i], focusTeams),
                  ],
                ],
              ),
            // Play-off: her kupa ayrı kartta. Kupada tek tur varsa başlık
            // "ŞAMPİYONLUK KUPASI · 1. TUR"; birden fazla turda başlık kupa
            // adı, turlar kart içinde ara başlık.
            if (poMode)
              for (final cup in _poByCup(poMatches))
                _section(
                  cup.rounds.length == 1
                      ? '${cup.name} · ${cup.rounds.first}'.trUpper
                      : cup.name.trUpper,
                  'Ağaç',
                  () => openHub(TournamentHubTab.playoff),
                  [
                    for (var i = 0; i < cup.items.length; i++) ...[
                      if (cup.rounds.length > 1 &&
                          (i == 0 ||
                              _poRound(cup.items[i]) !=
                                  _poRound(cup.items[i - 1])))
                        _poGroupHead(_poRound(cup.items[i])),
                      switch (cup.items[i]) {
                        final MatchModel m => _matchRow(d, m, focusTeams),
                        final _PoTie t => _poTieRow(
                          t,
                          () => openHub(TournamentHubTab.playoff),
                        ),
                        _ => const SizedBox.shrink(),
                      },
                    ],
                  ],
                )
            else if (thisWeekMatches.isNotEmpty)
              _section(
                'BU HAFTA · $thisWeek. HAFTA',
                'Fikstür',
                // Fikstür kartın haftasıyla açılır (geçmiş haftada ertelenen
                // maç olsa da).
                () => openHub(TournamentHubTab.fixture, week: thisWeek),
                [for (final m in thisWeekMatches) _matchRow(d, m, focusTeams)],
                pairs: true,
              ),
          ],
        ),
        'ertelenen': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Önceki haftalarda ertelenen maçlar tek kartta: kapalı başlar,
            // dokununca haftalarına göre açılır.
            if (_v2 && postponedWeeks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: PostponedMatchesCard(
                  key: ValueKey('postponed|${d.seasonId}|$groupFilter'),
                  // Tarihi belli erteleme maçlarının fikstür afişi
                  // (Fikstür › Erteleme Maçları ile aynı afiş).
                  onPoster:
                      makeUps.isEmpty ||
                          !session.canSharePosters(widget.league.id)
                      ? null
                      : () => shareFixturePoster(
                          context,
                          seasonId: d.seasonId,
                          league: widget.league,
                          groupName: d.groups.length > 1
                              ? (d.groups[groupFilter] ?? '')
                              : '',
                          week: kMakeUpWeek,
                          matches: makeUps,
                          teamNameById: {
                            for (final t in d.teams.values) t.id: t.name,
                          },
                          teamLogoById: {
                            for (final t in d.teams.values) t.id: t.logoUrl,
                          },
                        ),
                  weeks: [
                    for (final w in postponedWeeks)
                      PostponedWeek(
                        week: w,
                        rows: [
                          for (final m in postponedByWeek[w]!)
                            _matchRow(d, m, focusTeams),
                        ],
                      ),
                  ],
                  // Fikstür ertelenen maçın ilk haftasıyla açılır.
                  onOpenFixture: () {
                    final week = postponedWeeks.firstWhere(
                      (w) => w > 0,
                      orElse: () => 0,
                    );
                    openHub(
                      TournamentHubTab.fixture,
                      week: week > 0 ? week : null,
                    );
                  },
                ),
              )
            else
              for (final w in postponedWeeks)
                _section(
                  [
                    postponedByWeek[w]!.length > 1
                        ? 'ERTELENEN MAÇLAR'
                        : 'ERTELENEN MAÇ',
                    if (w > 0) '$w. HAFTA',
                  ].join(' · '),
                  'Fikstür',
                  () =>
                      openHub(TournamentHubTab.fixture, week: w > 0 ? w : null),
                  [
                    for (final m in postponedByWeek[w]!)
                      _matchRow(d, m, focusTeams),
                  ],
                ),
          ],
        ),
        'puan': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if ((groupFilter != null || d.groups.isNotEmpty) && !_basket)
              _section(
                'PUAN DURUMU',
                'Tamamı',
                () => openHub(TournamentHubTab.standings),
                [
                  _miniStandings(
                    d,
                    groupFilter ?? d.groups.keys.first,
                    focusTeams,
                  ),
                ],
              ),
            if ((groupFilter != null || d.groups.isNotEmpty) && _basket) ...[
              _sectionHeader(
                'PUAN DURUMU',
                'Tamamı',
                () => openHub(TournamentHubTab.standings),
              ),
              if (_basket)
                BasketHomeStandings(
                  key: ValueKey(
                    'bhs|${d.seasonId}|${groupFilter ?? d.groups.keys.first}',
                  ),
                  seasonId: d.seasonId,
                  groupId: groupFilter ?? d.groups.keys.first,
                  focusTeams: focusTeams,
                )
              else
                _miniStandings(
                  d,
                  groupFilter ?? d.groups.keys.first,
                  focusTeams,
                ),
            ],
          ],
        ),
        'krallik': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_basket)
              BasketHomeLeaders(
                key: ValueKey('bhl|${d.seasonId}|$groupFilter'),
                seasonId: d.seasonId,
                groupId: groupFilter,
                header: _sectionHeader(
                  'SAYI KRALLIĞI',
                  'İstatistik',
                  () => openHub(TournamentHubTab.stats),
                ),
              ),
            if (scorers.isNotEmpty)
              _section(
                'GOL KRALLIĞI',
                'İstatistik',
                () => openHub(TournamentHubTab.stats, stats: 'gol'),
                [_leaders(d, scorers, 'gol')],
              ),
          ],
        ),
        'asist': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (assisters.isNotEmpty)
              _section(
                'ASİST KRALLIĞI',
                'İstatistik',
                () => openHub(TournamentHubTab.stats, stats: 'asist'),
                [_leaders(d, assisters, 'asist')],
              ),
          ],
        ),
        'cezalilar': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (suspendedHere.isNotEmpty)
              _section(
                'CEZALILAR',
                'İstatistik',
                () => openHub(TournamentHubTab.stats, stats: 'disiplin'),
                [_leaders(d, suspendedHere, 'maç', limit: 5, penalty: true)],
              ),
          ],
        ),
        'gecen_hafta': Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Play-Off başladıysa yalnız Play-Off kartı (lig haftası yok).
            if (lastWeekMatches.isNotEmpty && !poMode)
              _section(
                'GEÇEN HAFTA · $lastWeek. HAFTA',
                'Sonuçlar',
                () => openHub(TournamentHubTab.fixture, week: lastWeek),
                [
                  for (final m in lastWeekMatches.take(4))
                    _matchRow(d, m, focusTeams),
                ],
                pairs: true,
              ),
          ],
        ),
      },
    );
  }

  bool get _v2 {
    final s = AppSession.of(context).value;
    return HomeV2.on(isAdmin: s.isAdmin, uid: s.user?.id);
  }

  /// Bölüm: yeni ana sayfada başlık bandı ve içerik tek kart (boşluk yalnız
  /// kartlar arasında); eskisinde başlık + ayrı kartlar.
  /// "Cumartesi 26 Aralık" (bugün / yarın / dün yazılır).
  static String _dayLabel(String? date) {
    final d = DateTime.tryParse(date ?? '');
    if (d == null) return '';
    final diff = DateUtils.dateOnly(
      d,
    ).difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final name = switch (diff) {
      0 => 'Bugün',
      1 => 'Yarın',
      -1 => 'Dün',
      _ => _daysLong[d.weekday - 1],
    };
    return '$name ${d.day} ${_monthsLong[d.month - 1]}';
  }

  /// Play-Off kartında kupa · tur başlığı ("ŞAMPİYONLUK KUPASI · 1. TUR").
  /// Play-off maçlarını kupaya böler (sıra korunur: önce oynanacak tur).
  static String _poRound(Object o) => switch (o) {
    final MatchModel m => (m.cupRound ?? '').trim(),
    final _PoTie t => t.round.trim(),
    _ => '',
  };

  /// Kupa kartları: maçlar + maçı oluşmamış eşleşmeler (turunun son
  /// maçından sonra; turu kartta yoksa sonda).
  List<({String name, List<String> rounds, List<Object> items})> _poByCup(
    List<MatchModel> ms,
  ) {
    final byCup = <String, List<Object>>{};
    for (final m in ms) {
      (byCup[(m.cupName ?? '').trim()] ??= []).add(m);
    }
    for (final t in _poTies) {
      final list = byCup[t.cup];
      if (list == null) continue;
      final at = list.lastIndexWhere((o) => _poRound(o) == t.round.trim());
      if (at < 0) {
        list.add(t);
      } else {
        list.insert(at + 1, t);
      }
    }
    return [
      for (final e in byCup.entries)
        (
          name: e.key.isEmpty ? 'Play-Off' : e.key,
          rounds: [for (final r in e.value.map(_poRound).toSet()) r],
          items: e.value,
        ),
    ];
  }

  /// Maçı oluşmamış eşleşme satırı: maç satırıyla aynı düzen; bekleyen
  /// tarafta adayların armaları ve "Yıldız / Aras galibi".
  Widget _poTieRow(_PoTie t, VoidCallback onTap) {
    Widget side(Map<String, dynamic> s, {required bool end}) {
      final known = s['name'] != null;
      final from = known
          ? const <Map<String, dynamic>>[]
          : (s['from'] as List? ?? const []).cast<Map<String, dynamic>>();
      final Widget crest = known
          ? TeamBadge(
              name: playoffSideName(s),
              logoUrl: (s['logo'] ?? '').toString(),
            )
          : SizedBox(
              width: from.isEmpty ? 0 : 22.0 + 12 * (from.length - 1),
              height: 22,
              child: Stack(
                children: [
                  for (final (i, c) in from.indexed)
                    Positioned(
                      left: 12.0 * i,
                      child: TeamBadge(
                        name: playoffSideName(c),
                        logoUrl: (c['logo'] ?? '').toString(),
                        size: 22,
                      ),
                    ),
                ],
              ),
            );
      final text = Flexible(
        child: Text(
          known ? playoffSideName(s) : (s['hint'] ?? '').toString(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: end ? TextAlign.right : TextAlign.left,
          style: _barlow(
            size: known ? 12 : 11,
            weight: FontWeight.w700,
            color: known ? DashColors.text : DashColors.muted,
          ).copyWith(height: 1.15),
        ),
      );
      return Expanded(
        child: Row(
          mainAxisAlignment: end
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: end
              ? [text, const SizedBox(width: 8), crest]
              : [crest, const SizedBox(width: 8), text],
        ),
      );
    }

    final row = Row(
      children: [
        side(t.sides[0], end: true),
        SizedBox(
          width: 68,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('–', style: _condensed(size: 20)),
              Text(
                'Tarih belirlenmedi',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: _barlow(
                  size: 9,
                  weight: FontWeight.w700,
                  color: DashColors.muted.withValues(alpha: 0.7),
                ).copyWith(height: 1.1),
              ),
            ],
          ),
        ),
        side(t.sides[1], end: false),
      ],
    );
    return Material(
      color: _v2 ? Colors.transparent : DashColors.surface,
      borderRadius: _v2 ? null : AppStyle.r(16),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: row,
        ),
      ),
    );
  }

  Widget _poGroupHead(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
    child: Text(
      label.trUpper,
      style: TextStyle(
        color: AppAccent.band,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );

  /// Tablet / geniş ekran: bazı kartlar yan yana, maçlar iki sütun.
  bool get _wide => MediaQuery.sizeOf(context).width >= 700;

  /// Geniş ekranda satırları ikişer ikişer yan yana dizer.
  List<Widget> _pairRows(List<Widget> body) {
    if (!_wide || body.length < 2) return body;
    final line = Colors.white.withValues(alpha: KeskinBox.on ? 0.09 : 0.06);
    return [
      for (var i = 0; i < body.length; i += 2)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: body[i]),
              VerticalDivider(width: 1, thickness: 1, color: line),
              Expanded(
                child: i + 1 < body.length
                    ? body[i + 1]
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _section(
    String title,
    String action,
    VoidCallback onTap,
    List<Widget> body, {
    bool pairs = false,
  }) {
    if (pairs) body = _pairRows(body);
    if (!_v2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_sectionHeader(title, action, onTap), ...body],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: ClipRRect(
        borderRadius: AppStyle.r(14),
        child: ColoredBox(
          // Keskin: kutu yok, satırlar zeminde (başlığın altında vurgu çizgisi).
          color: KeskinBox.on ? Colors.transparent : DashColors.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeSectionHeader(
                title: title,
                action: action,
                onTap: onTap,
                topGap: 0,
                attached: true,
              ),
              for (var i = 0; i < body.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: Colors.white.withValues(
                      alpha: KeskinBox.on ? 0.09 : 0.06,
                    ),
                  ),
                body[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  bool _followCardOn(AppSessionState s) =>
      s.isAdmin || AppSettings.followCardEnabled.value;

  /// TAKİP ETTİKLERİM: takip edilen takımların canlı / sıradaki maçları
  /// (canlı üstte) "Bu hafta sen" kutularıyla; ilk 2 maç, fazlası
  /// "+ N Maç Daha" ile açılır.
  Widget _followingCard(
    _DashData d,
    List<MatchModel> list,
    Set<String> followed,
    void Function(TournamentHubTab tab, {int? week}) openHub,
  ) {
    const first = 2;
    final rest = list.length - first;
    final shown = _followAll || rest <= 0 ? list : list.take(first);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: _section(
        'TAKİP ETTİKLERİM',
        'Takip Listem',
        () => FollowListScreen.open(context),
        [
          const SizedBox(height: 6),
          for (final m in shown) _followTile(d, m, followed),
          if (rest > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
              child: Material(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: AppStyle.r(12),
                child: InkWell(
                  borderRadius: AppStyle.r(12),
                  onTap: () => setState(() => _followAll = !_followAll),
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: AppStyle.r(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _followAll ? 'Daha Az Göster' : '+ $rest Maç Daha',
                          style: _condensed(size: 16),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _followAll
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 20,
                          color: DashColors.text,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// Takip kartındaki maç kutusu: gün etiketi (CANLI / BUGÜN / gün),
  /// turnuva adı, hafta · saha; ortada saat + tarih ya da canlı skor.
  /// Takip edilen takımın adı beyaz, rakibinki soluk.
  Widget _followTile(_DashData d, MatchModel m, Set<String> followed) {
    final accent = DashColors.accent();
    final home = d.teams[m.homeTeamId];
    final away = d.teams[m.awayTeamId];
    final live = _isLive(m);
    final kickoff = _kickoff(m);
    final t = kickoff == null ? null : _tr(kickoff);
    final nowTr = _tr(DateTime.now().toUtc());
    final today =
        t != null &&
        t.year == nowTr.year &&
        t.month == nowTr.month &&
        t.day == nowTr.day;
    final postponed = m.status == MatchStatus.postponed;

    final String chip;
    final Color chipBg, chipFg;
    if (live) {
      chip = 'CANLI';
      chipBg = DashColors.live;
      chipFg = Colors.white;
    } else if (postponed) {
      // Neden varsa çipte (ör. ERTELENDİ · HAVA DURUMU).
      final why = postponeReasonLabel(m.postponeReason, m.postponeNote);
      chip = why == null ? 'ERTELENDİ' : 'ERTELENDİ · ${why.trUpper}';
      chipBg = DashColors.yellow.withValues(alpha: 0.16);
      chipFg = DashColors.yellow;
    } else if (today) {
      chip = 'BUGÜN';
      chipBg = accent.withValues(alpha: 0.18);
      chipFg = accent;
    } else {
      chip = t == null ? 'TARİH YOK' : _trUpper(_days[t.weekday - 1]);
      chipBg = Colors.white.withValues(alpha: 0.10);
      chipFg = const Color(0xFFE2E8F0);
    }

    final info = [
      if (m.week != null) '${m.week}. hafta',
      if ((m.pitchName ?? '').isNotEmpty) m.pitchName!,
    ].join(' · ');

    final hasTime = RegExp(
      r'^\d{1,2}:\d{2}',
    ).hasMatch((m.matchTime ?? '').trim());
    // Canlı: üstte CANLI çipi, skorun altında dakika (1C düzeni).
    final Widget center = live
        ? _LiveScore(
            match: m,
            onEnded: _onLiveEnded,
            builder: (h, a) =>
                _scoreWithMinute(m, h, a, null, size: 28, fallback: '● CANLI'),
            matchBuilder: (lm, h, a) => MatchClockBuilder(
              match: lm,
              builder: (_, minute) => _scoreWithMinute(
                lm,
                h,
                a,
                minute,
                size: 28,
                fallback: '● CANLI',
              ),
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                hasTime ? m.matchTime!.substring(0, 5) : '–',
                style: _condensed(size: 28),
              ),
              const SizedBox(height: 2),
              Text(
                t == null
                    ? 'Tarih belirlenmedi'
                    : '${t.day} ${_monthsLong[t.month - 1]}',
                maxLines: 1,
                style: _barlow(
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: DashColors.muted,
                ),
              ),
            ],
          );

    Widget side(_TeamInfo? team, String? id, {required bool end}) {
      final bright = followed.contains(id);
      final name = Flexible(
        child: Text(
          team == null ? '-' : _trUpper(shortTeamName(team.name)),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: end ? TextAlign.right : TextAlign.left,
          style: _condensed(
            size: 15,
            color: bright ? Colors.white : const Color(0xFF9FB0C8),
          ).copyWith(height: 1.05),
        ),
      );
      final badge = TeamBadge(
        name: team?.name ?? '?',
        logoUrl: team?.logoUrl ?? '',
        color: team?.color,
      );
      return Expanded(
        child: Row(
          mainAxisAlignment: end
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: end
              ? [name, const SizedBox(width: 8), badge]
              : [badge, const SizedBox(width: 8), name],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: AppStyle.r(16),
        child: InkWell(
          borderRadius: AppStyle.r(16),
          onTap: () => _openMatch(m),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 13),
            decoration: BoxDecoration(
              borderRadius: AppStyle.r(16),
              border: Border.all(
                width: 1.5,
                color: live
                    ? DashColors.live
                    : today
                    ? accent
                    : Colors.transparent,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: AppStyle.r(7),
                      ),
                      child: Text(
                        chip,
                        style: _condensed(
                          size: 13,
                          color: chipFg,
                        ).copyWith(letterSpacing: 0.6),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _trUpper(widget.league.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _condensed(
                          size: 14,
                          color: accent,
                        ).copyWith(letterSpacing: 0.4),
                      ),
                    ),
                  ],
                ),
                if (info.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    info,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _barlow(size: 12.5, color: const Color(0xFFA7B3C8)),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    side(home, m.homeTeamId, end: false),
                    SizedBox(width: 92, child: Center(child: center)),
                    side(away, m.awayTeamId, end: true),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Yeni ana sayfada bölüm kartının içinde: zemin ve köşe yok.
  Widget _card({required Widget child, EdgeInsets? padding, Color? border}) =>
      _v2
      ? Padding(padding: padding ?? const EdgeInsets.all(12), child: child)
      : Container(
          padding: padding ?? const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: DashColors.surface,
            borderRadius: AppStyle.r(16),
            border: border == null ? null : Border.all(color: border),
          ),
          child: child,
        );

  Widget _sectionHeader(String title, String action, VoidCallback onTap) {
    // Yeni ana sayfa: turnuva renginde şeritli başlık.
    final s = AppSession.of(context).value;
    if (HomeV2.on(isAdmin: s.isAdmin, uid: s.user?.id)) {
      return HomeSectionHeader(title: title, action: action, onTap: onTap);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 0, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: _barlow(
                size: 13,
                weight: FontWeight.w800,
                color: DashColors.muted,
                spacing: 0.6,
              ),
            ),
          ),
          InkWell(
            onTap: onTap,
            borderRadius: AppStyle.r(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                '$action ›',
                style: _barlow(
                  size: 12,
                  weight: FontWeight.w700,
                  color: DashColors.accent(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _alert(String text, {VoidCallback? onTap}) {
    final box = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: DashColors.live.withValues(alpha: 0.12),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: DashColors.live.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 17,
            decoration: BoxDecoration(
              color: DashColors.red,
              borderRadius: AppStyle.r(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: _barlow(size: 13, weight: FontWeight.w700, height: 1.3),
            ),
          ),
          if (onTap != null)
            const Icon(Icons.chevron_right_rounded, color: Colors.white70),
        ],
      ),
    );
    if (onTap == null) return box;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(borderRadius: AppStyle.r(14), onTap: onTap, child: box),
    );
  }

  Widget _summaryCard(_DashData d, int? week, {required bool showFollow}) {
    final finished = d.matches
        .where((m) => m.status == MatchStatus.finished)
        .length;
    final logo = widget.league.logoUrl.trim();
    final followed = _followedTeamId == null ? null : d.teams[_followedTeamId];
    Widget stat(String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: AppStyle.r(12),
        ),
        child: Column(
          children: [
            Text(value, style: _condensed(size: 22)),
            const SizedBox(height: 2),
            Text(label, style: _barlow(size: 11, color: DashColors.muted)),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: AppStyle.r(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.75],
          colors: [DashColors.primary(), DashColors.surface],
        ),
        border: Border.all(color: DashColors.accent().withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TeamBadge(
                name: widget.league.name,
                logoUrl: logo,
                color: DashColors.accent(),
                size: 52,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.league.name,
                      style: _barlow(size: 16, weight: FontWeight.w800),
                    ),
                    // Hafta yazılmaz: gruplar farklı haftada olabilir.
                    if (d.seasonName.isNotEmpty)
                      Text(
                        d.seasonName,
                        style: _barlow(size: 12, color: Colors.white70),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              stat('${d.teams.length}', 'Takım'),
              const SizedBox(width: 8),
              stat('$finished', 'Maç'),
              const SizedBox(width: 8),
              stat('${d.totalGoals}', _basket ? 'Sayı' : 'Gol'),
            ],
          ),
          if (showFollow) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 44,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DashColors.accent(),
                  foregroundColor: DashColors.onAccent(),
                  shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
                ),
                onPressed: () => _pickFollowedTeam(d),
                child: Text(
                  followed == null
                      ? 'Takımımı takip et'
                      : 'Takip: ${followed.name} · değiştir',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _barlow(
                    size: 13,
                    weight: FontWeight.w800,
                    color: DashColors.onAccent(),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// "Takımlarını Takip Et" kartı: kendi takımı olmayan (taraftar, misafir)
  /// bu turnuvada hiç takım takip etmiyorsa. Takip edince kaybolur
  /// (takipler Takip Listem'de); ✕ ile 30 gün gizlenir. Futbolcu profili
  /// olan ve panel yetkilisi görmez.
  bool _showFollowCard(AppSessionState session, _DashData d) =>
      MenuV2.on(isAdmin: session.isAdmin) &&
      Follows.visible(context) &&
      !_followCardHidden &&
      d.myTeamIds.isEmpty &&
      session.playerId == null &&
      !AdminPanelAccess.visible(session) &&
      _followedHere(d).isEmpty;

  Future<void> _openFollowTeams(_DashData d) => FollowTeamsSheet.open(
    context,
    leagueId: widget.league.id,
    teams: [
      for (final t in d.teams.values) (id: t.id, name: t.name, logo: t.logoUrl),
    ],
  );

  /// Yeni menü: kendi takımı olmayanın takım seçimi (özet kartının yerine
  /// ince kart). Seçilince takımın adı ve "Değiştir".
  Widget _followCard(_DashData d) {
    final accent = DashColors.accent();
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: AppStyle.r(14),
        onTap: () => _openFollowTeams(d),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
          decoration: BoxDecoration(
            color: DashColors.surface,
            borderRadius: AppStyle.r(14),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Icon(Icons.star_rounded, color: accent, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Takımları Takip Et',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _barlow(size: 14, weight: FontWeight.w800),
                    ),
                    Text(
                      'Maçları burada öne çıksın, bildirim gelsin',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _barlow(size: 11.5, color: DashColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: AppStyle.r(999),
                ),
                child: Text(
                  'Seç',
                  style: _barlow(
                    size: 12.5,
                    weight: FontWeight.w800,
                    color: DashColors.onAccent(),
                  ),
                ),
              ),
              IconButton(
                onPressed: _hideFollowCard,
                tooltip: 'Kapat',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.close_rounded,
                  color: DashColors.muted,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Sıradaki maçın esame durumu ve sorumlusu olunan takım (Sıradaki Maç
  /// kartı ve Bu hafta sen'in BU HAFTA sekmesi ortak).
  ({
    String esame,
    bool esameOpen,
    String? managedTeamId,
    String myName,
    String rivalName,
  })
  _esameInfo(AppSessionState session, _DashData d, MatchModel m) =>
      _esameInfoFor(
        session,
        m,
        openHours: d.openHours,
        homeName: d.teams[m.homeTeamId]?.name ?? '',
        awayName: d.teams[m.awayTeamId]?.name ?? '',
        mine: d.myTeamIds.contains,
      );

  /// [_esameInfo]'nun turnuva verisinden bağımsız hali (seçili turnuva
  /// dışındaki maç da aynı kuralla).
  ({
    String esame,
    bool esameOpen,
    String? managedTeamId,
    String myName,
    String rivalName,
  })
  _esameInfoFor(
    AppSessionState session,
    MatchModel m, {
    required int openHours,
    required String homeName,
    required String awayName,
    required bool Function(String teamId) mine,
  }) {
    final kickoff = _kickoff(m);
    final hasTime = RegExp(
      r'^\d{1,2}:\d{2}',
    ).hasMatch((m.matchTime ?? '').trim());
    // Esame maç günü 00:00'dan (TR) açık; turnuva süresi daha erkense o.
    DateTime? openAt;
    if (kickoff != null && hasTime) {
      final byHours = kickoff.subtract(Duration(hours: openHours));
      final local = kickoff.add(const Duration(hours: 3));
      final dayStart = DateTime.utc(
        local.year,
        local.month,
        local.day,
      ).subtract(const Duration(hours: 3));
      openAt = byHours.isBefore(dayStart) ? byHours : dayStart;
    }
    final now = DateTime.now().toUtc();
    // Sorumlusu olunan takım (iki takımın da sorumlusuysa ev sahibi).
    final managedTeamId =
        mine(m.homeTeamId) && session.managesTeam(m.seasonId, m.homeTeamId)
        ? m.homeTeamId
        : mine(m.awayTeamId) && session.managesTeam(m.seasonId, m.awayTeamId)
        ? m.awayTeamId
        : null;
    final myName = managedTeamId == m.homeTeamId ? homeName : awayName;
    final rivalName = managedTeamId == m.homeTeamId ? awayName : homeName;

    String esame;
    var esameOpen = false;
    if (m.awaitingNewDate) {
      esame = 'Maç ertelendi; yeni tarih girilince esame açılır';
    } else if (openAt == null) {
      esame = 'Maç saati belli olunca esame zamanı görünür';
    } else if (now.isBefore(openAt)) {
      final t = _tr(openAt);
      esame =
          'Esame ${_days[t.weekday - 1]} ${DateFormat('HH:mm').format(t)}\'de açılır';
    } else {
      esameOpen = true;
      esame = '';
    }
    return (
      esame: esame,
      esameOpen: esameOpen,
      managedTeamId: managedTeamId,
      myName: myName,
      rivalName: rivalName,
    );
  }

  Widget _nextMatchCard(
    AppSessionState session,
    _DashData d,
    MatchModel m, {
    String title = 'SIRADAKİ MAÇIN',
  }) {
    final home = d.teams[m.homeTeamId];
    final away = d.teams[m.awayTeamId];
    final kickoff = _kickoff(m);
    final live = _isLive(m);
    final hasTime = RegExp(
      r'^\d{1,2}:\d{2}',
    ).hasMatch((m.matchTime ?? '').trim());
    final info = _esameInfo(session, d, m);
    final esame = info.esame;
    final esameOpen = info.esameOpen;
    final managedTeamId = info.managedTeamId;
    final managesThis = managedTeamId != null;
    final myName = info.myName;
    final rivalName = info.rivalName;
    // Alt bölüm (Esame + anket, esame açılış saati) yalnız takım
    // sorumlusuna; futbolcu ve taraftar görmez.
    final showBottom = managesThis;

    Widget side(_TeamInfo? t) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: t == null
            ? null
            : () => _openTeam(m.seasonId, t.id, t.name, t.logoUrl),
        child: Column(
          children: [
            TeamBadge(
              name: t?.name ?? '?',
              logoUrl: t?.logoUrl ?? '',
              color: t?.color,
              size: 52,
            ),
            const SizedBox(height: 6),
            Text(
              t?.name ?? '-',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _barlow(size: 13, weight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );

    final accent = DashColors.accent();
    final kTr = kickoff == null ? null : _tr(kickoff);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: AppStyle.r(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0, 0.8],
          colors: [DashColors.primary(), DashColors.surface],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$title${m.week == null ? '' : ' · ${m.week}. HAFTA'}',
                  style: _barlow(
                    size: 12,
                    weight: FontWeight.w800,
                    color: accent,
                    spacing: 0.6,
                  ),
                ),
              ),
              if (live)
                _pill('● CANLI', DashColors.live)
              else if (kickoff != null)
                _pill(
                  _countdown(kickoff),
                  Colors.white.withValues(alpha: 0.12),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              side(home),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openMatch(m),
                child: SizedBox(
                  width: 92,
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      // Canlı: CANLI üstteki hapta, dakika skorun altında.
                      if (live)
                        _LiveScore(
                          match: m,
                          onEnded: _onLiveEnded,
                          builder: (h, a) => Text(
                            '$h – $a',
                            style: _condensed(size: 30, color: Colors.white),
                          ),
                          matchBuilder: (lm, h, a) => MatchClockBuilder(
                            match: lm,
                            builder: (_, minute) => _scoreWithMinute(
                              lm,
                              h,
                              a,
                              minute,
                              size: 30,
                              color: Colors.white,
                            ),
                          ),
                        )
                      else if (hasTime)
                        Text(
                          m.matchTime!.substring(0, 5),
                          style: _condensed(size: 30, color: accent),
                        )
                      else
                        Text('–', style: _condensed(size: 30)),
                      Text(
                        kTr == null
                            ? 'Tarih belirlenmedi'
                            : _daysLong[kTr.weekday - 1],
                        textAlign: TextAlign.center,
                        style: _barlow(size: 12, color: DashColors.muted),
                      ),
                      // Tarih (ör. 6 Ekim 2026): hafta numarası tarihi söylemez.
                      if (kTr != null)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '${kTr.day} ${_monthsLong[kTr.month - 1]} ${kTr.year}',
                            maxLines: 1,
                            style: _barlow(
                              size: 12,
                              weight: FontWeight.w700,
                              color: DashColors.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              side(away),
            ],
          ),
          if ((m.pitchName ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.place_outlined,
                  size: 15,
                  color: DashColors.muted,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    m.pitchName!,
                    overflow: TextOverflow.ellipsis,
                    style: _barlow(size: 12, color: DashColors.muted),
                  ),
                ),
              ],
            ),
          ],
          // Takımlara logodan gidilir; maçın kendisine buradan / ortadaki
          // saat bloğundan.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openMatch(m),
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Maç detayı ›',
                textAlign: TextAlign.center,
                style: _barlow(
                  size: 12.5,
                  weight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ),
          if (showBottom) ...[
            const SizedBox(height: 12),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
            const SizedBox(height: 10),
          ],
          if (managesThis) ...[
            // Takım sorumlusu: Esame (açılınca etkin) + katılım anketi.
            Row(
              children: [
                if (!m.awaitingNewDate)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _cardButton(
                        label: 'Esame',
                        icon: esameOpen
                            ? Icons.assignment_outlined
                            : Icons.lock_clock_rounded,
                        accent: accent,
                        onPressed: esameOpen
                            ? () => _esameChoice(m, managedTeamId, myName)
                            : null,
                      ),
                    ),
                  ),
                // Anket kapanınca bu düğme kalkar, Esame tam genişliğe yayılır.
                _HomePollButton(
                  key: ValueKey('poll-${m.id}-$managedTeamId'),
                  matchId: m.id,
                  teamId: managedTeamId,
                  accent: accent,
                  onOpenRoster: () =>
                      _pollSheet(m, managedTeamId, myName, rivalName),
                ),
              ],
            ),
            if (!esameOpen) ...[
              const SizedBox(height: 8),
              Text(
                esame,
                textAlign: TextAlign.center,
                style: _barlow(size: 12, color: DashColors.muted),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Bu hafta sen › BU HAFTA: seçili maçın altında esame / katılım. Takım
  /// sorumlusu: Esame + katılım anketi (Sıradaki Maç kartındakinin aynısı).
  /// Maç seçili turnuvada değilse (çoklu turnuva) maç ayrıca okunur; takım
  /// sorumlusu değilse ya da gösterilecek bir şey yoksa null.
  Widget? _nextActions(
    AppSessionState session,
    _DashData? d,
    String id,
    String homeId,
    String awayId,
  ) {
    MatchModel? m;
    for (final x in d?.matches ?? const <MatchModel>[]) {
      if (x.id == id) {
        m = x;
        break;
      }
    }
    if (m == null) {
      // Başka turnuvanın maçı: yalnız o takımlardan birinin sorumlusuna.
      final manages = session.managedTeams.any(
        (t) => t.teamId == homeId || t.teamId == awayId,
      );
      if (!manages) return null;
      return _OtherMatchActions(
        key: ValueKey('wk-other-$id'),
        matchId: id,
        builder: (o) {
          final om = o.match;
          if (om.status == MatchStatus.finished ||
              om.status == MatchStatus.cancelled) {
            return null;
          }
          final info = _esameInfoFor(
            session,
            om,
            openHours: o.openHours,
            homeName: o.homeName,
            awayName: o.awayName,
            mine: (_) => true,
          );
          return _actionsFor(
            om,
            info,
            basket: ActiveTournament.isBasketball(om.leagueId),
          );
        },
      );
    }
    if (d == null ||
        m.status == MatchStatus.finished ||
        m.status == MatchStatus.cancelled) {
      return null;
    }
    return _actionsFor(m, _esameInfo(session, d, m), basket: _basket);
  }

  /// Esame + anket düğmeleri ve altında esame şeridi / açılış zamanı.
  Widget? _actionsFor(
    MatchModel match,
    ({
      String esame,
      bool esameOpen,
      String? managedTeamId,
      String myName,
      String rivalName,
    })
    info, {
    required bool basket,
  }) {
    final managedTeamId = info.managedTeamId;
    final accent = DashColors.accent();
    // Esame bilgisi yalnız takım sorumlusuna.
    if (managedTeamId == null) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (!match.awaitingNewDate)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _cardButton(
                    label: 'Esame',
                    icon: info.esameOpen
                        ? Icons.assignment_outlined
                        : Icons.lock_clock_rounded,
                    accent: accent,
                    onPressed: info.esameOpen
                        ? () => _esameChoice(match, managedTeamId, info.myName)
                        : null,
                    height: 32,
                  ),
                ),
              ),
            _HomePollButton(
              key: ValueKey('wk-poll-${match.id}-$managedTeamId'),
              matchId: match.id,
              teamId: managedTeamId,
              accent: accent,
              height: 32,
              onOpenRoster: () =>
                  _pollSheet(match, managedTeamId, info.myName, info.rivalName),
            ),
          ],
        ),
        // Esame eksik uyarısı kaldırıldı: Esame düğmesi zaten okut / elle
        // gir seçimini açıyor.
        if (!info.esameOpen || basket) ...[
          const SizedBox(height: 8),
          Text(
            info.esame,
            textAlign: TextAlign.center,
            style: _barlow(size: 12, color: DashColors.muted),
          ),
        ],
      ],
    );
  }

  /// Sıradaki maç kartındaki düğme; onPressed null ise pasif.
  Widget _cardButton({
    required String label,
    required IconData icon,
    required Color accent,
    required VoidCallback? onPressed,
    double height = 38,
  }) => SizedBox(
    height: height,
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: DashColors.onAccent(),
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
        disabledForegroundColor: DashColors.muted,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: AppStyle.r(10)),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // Renk düğmeden gelir (etkin / pasif).
        style: TextStyle(
          fontFamily: AppFonts.body,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  Widget _pill(String text, Color bg) => Container(
    height: 24,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: bg, borderRadius: AppStyle.r(12)),
    child: Text(
      text,
      style: _barlow(size: 11, weight: FontWeight.w800, color: Colors.white),
    ),
  );

  /// [bold] verilirse (Takip Ettiklerim): o takımların adı kalın/beyaz,
  /// diğeri silik; satır zemini boyanmaz, canlı maçta solda kırmızı çizgi.
  /// BUGÜN: o günün (TR) maçları yana kaydırılan kartlarda, başlama
  /// saatine göre sıralı. Bölgeli turnuvada kişinin
  /// bölgesi. Ertelenip yeni tarihi bugüne alınan maç da görünür.
  List<MatchModel> _todayMatches(_DashData d) {
    final now = _tr(DateTime.now().toUtc());
    final groupFilter = _groupId(d);
    final region = groupFilter == null ? null : d.groupRegionId[groupFilter];
    final list = <MatchModel>[];
    for (final m in d.matches) {
      if (m.status == MatchStatus.cancelled || m.awaitingNewDate) continue;
      final k = _kickoff(m);
      if (k == null) continue;
      final t = _tr(k);
      // Gece yarısını geçen maç (dün başladı, sürüyor) bitene dek görünür;
      // bitirilmesi unutulmuş eski maç (12 saatten eski) görünmez.
      if ((t.year != now.year || t.month != now.month || t.day != now.day) &&
          !(_isLive(m) &&
              DateTime.now().toUtc().difference(k.toUtc()).inHours < 12)) {
        continue;
      }
      if (region != null &&
          m.groupId != null &&
          d.groupRegionId[m.groupId] != null &&
          d.groupRegionId[m.groupId] != region) {
        continue;
      }
      // Biten maç, bitişinden 3 saat sonra şeritten kalkar.
      if (m.status == MatchStatus.finished &&
          DateTime.now().toUtc().difference(_estimatedEnd(m, k)) >
              const Duration(hours: 3)) {
        continue;
      }
      list.add(m);
    }
    return list;
  }

  /// Maçın tahmini bitişi (UTC): kayıtta bitiş anı yok; 2. yarı başlangıcı
  /// + devre süresi (uzatma oynandıysa + 2 × 15), yoksa başlama + iki devre
  /// + 10 dk ara.
  static DateTime _estimatedEnd(MatchModel m, DateTime kickoff) {
    final period = Duration(minutes: MatchClock.periodOf(m.seasonId));
    final et = m.extraTimeAt;
    if (et != null) return et.toUtc().add(const Duration(minutes: 35));
    final sh = m.secondHalfAt;
    if (sh != null) return sh.toUtc().add(period);
    return (m.kickoffAt ?? kickoff).toUtc().add(
      period * 2 + const Duration(minutes: 10),
    );
  }

  Widget _todayStrip(_DashData d) {
    final list = _todayMatches(d);
    if (list.isEmpty) return const SizedBox.shrink();
    // Kartların havası tek istekte.
    MatchWeatherService.prefetch([
      for (final m in list)
        if (m.status != MatchStatus.finished) m.id,
    ]);
    // Yalnız başlama saatine göre.
    list.sort((a, b) => _kickoff(a)!.compareTo(_kickoff(b)!));
    // Başlık (BUGÜN · N MAÇ / Fikstür) yok: kartlar bandın altında, alttaki
    // kartla aradaki boşluktan (8) 1 px az boşlukla.
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ekranda hep iki kart (tek maçta da yarım genişlik); kaydırınca
          // iki kart birden geçer. Uzun takım adı alt satıra iner, kartlar
          // en uzununa göre eşit boyda.
          LayoutBuilder(
            builder: (context, box) {
              final pageW = box.maxWidth;
              final pages = <List<MatchModel>>[
                for (var i = 0; i < list.length; i += 2)
                  list.sublist(i, i + 2 > list.length ? list.length : i + 2),
              ];
              Widget page(List<MatchModel> ms) => SizedBox(
                width: pageW,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _todayCard(d, ms[0])),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ms.length > 1
                            ? _todayCard(d, ms[1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: pages.length > 1
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final ms in pages) page(ms)],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _todayCard(_DashData d, MatchModel m) {
    final live = _isLive(m);
    final finished = m.status == MatchStatus.finished;
    final hasTime = RegExp(
      r'^\d{1,2}:\d{2}',
    ).hasMatch((m.matchTime ?? '').trim());
    Widget liveStatus(MatchModel lm, String? minute) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: const BoxDecoration(
            color: DashColors.live,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          lm.status == MatchStatus.halftime ? 'DEVRE ARASI' : 'CANLI',
          style: _barlow(
            size: 11,
            weight: FontWeight.w800,
            color: DashColors.live,
          ),
        ),
        if (lm.status != MatchStatus.halftime && minute != null) ...[
          const SizedBox(width: 5),
          Text(minute, style: _condensed(size: 15)),
        ],
      ],
    );
    final Widget status = Text(
      finished
          ? 'MS'
          : hasTime
          ? m.matchTime!.substring(0, 5)
          : '–',
      style: finished
          ? _barlow(size: 11, weight: FontWeight.w800, color: DashColors.muted)
          : KeskinBox.on
          // Keskin: saat turnuva renginde, eğik ve büyük.
          ? _condensed(
              size: 18,
              color: DashColors.accent(),
            ).copyWith(fontStyle: FontStyle.italic, height: 1)
          : _condensed(size: 15),
    );
    Widget line(String? teamId, String score) {
      final t = d.teams[teamId];
      return Row(
        children: [
          TeamBadge(
            name: t?.name ?? '?',
            logoUrl: t?.logoUrl ?? '',
            color: t?.color,
            size: 20,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              t == null ? '-' : shortTeamName(t.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _barlow(
                size: 13,
                weight: FontWeight.w600,
              ).copyWith(height: 1.1),
            ),
          ),
          if (score.isNotEmpty) Text(score, style: _condensed(size: 16)),
        ],
      );
    }

    Widget lines(int? h, int? a) => Column(
      children: [
        line(m.homeTeamId, h == null ? '' : '$h'),
        const SizedBox(height: 5),
        line(m.awayTeamId, a == null ? '' : '$a'),
      ],
    );

    Widget body(Widget head, Widget rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 18,
          child: Align(alignment: Alignment.centerLeft, child: head),
        ),
        const SizedBox(height: 5),
        rows,
      ],
    );

    final keskin = KeskinBox.on;
    Widget frame(Widget child) => keskin
        ? KeskinBox(color: DashColors.surface, child: child)
        : Material(
            color: DashColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AppStyle.r(14),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
            clipBehavior: Clip.antiAlias,
            child: child,
          );
    return frame(
      InkWell(
        onTap: () => _openMatch(m),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: live
              // Canlı: skor + dakika maçın anlık halinden (2. yarı
              // başlangıcı dahil); dakika 20 sn'de bir ilerler.
              ? _LiveScore(
                  match: m,
                  onEnded: _onLiveEnded,
                  builder: (h, a) => lines(h, a),
                  matchBuilder: (lm, h, a) => MatchClockBuilder(
                    match: lm,
                    builder: (_, minute) =>
                        body(liveStatus(lm, minute), lines(h, a)),
                  ),
                )
              : body(
                  // Başlamamış maçta saatin sağında hava durumu.
                  finished
                      ? status
                      : Row(
                          children: [
                            status,
                            const Spacer(),
                            MatchWeatherChip(matchId: m.id),
                          ],
                        ),
                  lines(
                    finished ? m.homeScore : null,
                    finished ? m.awayScore : null,
                  ),
                ),
        ),
      ),
    );
  }

  /// BU HAFTA satırında canlı maçın ortası: üstte "● CANLI", skor, altta
  /// dakika (devre arasında İY; uzun dakika sütuna sığacak kadar küçülür).
  Widget _liveCenter(MatchModel lm, int h, int a, String? minute) {
    final below = minute ?? (lm.status == MatchStatus.halftime ? 'İY' : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '● CANLI',
          style: _barlow(
            size: 10,
            weight: FontWeight.w800,
            color: DashColors.live,
          ),
        ),
        Text('$h – $a', style: _condensed(size: 20)),
        if (below != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              below,
              maxLines: 1,
              style: _barlow(
                size: 12,
                weight: FontWeight.w900,
                color: DashColors.live,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
      ],
    );
  }

  /// Kartlarda canlı skor ve altında dakika (CANLI kartın üstündeki çipte /
  /// hapta; 1C düzeni). Devre arasında İY. Dakika bilinmiyorsa [fallback]
  /// (ör. eskisi gibi "● CANLI") ya da hiçbir şey.
  Widget _scoreWithMinute(
    MatchModel lm,
    int h,
    int a,
    String? minute, {
    required double size,
    Color? color,
    String? fallback,
  }) {
    final below =
        minute ?? (lm.status == MatchStatus.halftime ? 'İY' : null) ?? fallback;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$h – $a',
          style: color == null
              ? _condensed(size: size)
              : _condensed(size: size, color: color),
        ),
        if (below != null) ...[
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              below,
              maxLines: 1,
              style: _barlow(
                size: below == fallback ? 11 : 14,
                weight: below == fallback ? FontWeight.w800 : FontWeight.w900,
                color: DashColors.live,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ],
    );
  }

  Widget _matchRow(
    _DashData d,
    MatchModel m,
    Set<String?> focus, {
    Set<String>? bold,
  }) {
    final home = d.teams[m.homeTeamId];
    final away = d.teams[m.awayTeamId];
    final kickoff = _kickoff(m);
    final live = _isLive(m);
    final finished = m.status == MatchStatus.finished;
    final mine =
        bold == null &&
        (focus.contains(m.homeTeamId) || focus.contains(m.awayTeamId));

    Widget center;
    if (m.status == MatchStatus.postponed ||
        m.status == MatchStatus.cancelled) {
      // Ertelenen maçta yeni tarih verildiyse altında tarih; yoksa yalnız ERT.
      final postponed = m.status == MatchStatus.postponed;
      final t = kickoff == null ? null : _tr(kickoff);
      String two(int v) => v.toString().padLeft(2, '0');
      center = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            postponed
                ? 'ERT'
                : m.abandonScoreVisible
                ? '${m.homeScore}-${m.awayScore}'
                : (m.abandonTag ?? 'İPT'),
            style: _condensed(size: 18, color: DashColors.yellow),
          ),
          if (!postponed || t != null)
            Text(
              !postponed
                  ? (m.abandonPending
                        ? "YK ${m.abandonedMinute}'"
                        : m.isAbandoned
                        ? 'KARAR'
                        : 'İPTAL')
                  : '${two(t!.day)}.${two(t.month)}',
              style: _barlow(
                size: 10,
                weight: FontWeight.w700,
                color: DashColors.muted,
              ),
            ),
        ],
      );
    } else if (live) {
      // Canlı: "● CANLI" skorun üstünde, dakika altında (devre arasında
      // İY). Dakika maçın anlık halinden; 20 sn'de bir ilerler.
      center = _LiveScore(
        match: m,
        onEnded: _onLiveEnded,
        builder: (h, a) => _liveCenter(m, h, a, null),
        matchBuilder: (lm, h, a) => MatchClockBuilder(
          match: lm,
          builder: (_, minute) => _liveCenter(lm, h, a, minute),
        ),
      );
    } else if (finished) {
      final score = '${m.homeScore} – ${m.awayScore}';
      center = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (KeskinBox.on)
            // Keskin: skor turnuva renginde dolu eğik blokta.
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: KeskinBlock(
                color: DashColors.accent(),
                child: Text(
                  score,
                  style: _condensed(
                    size: 21,
                    color: AppStyle.t.onAccent,
                  ).copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            )
          else
            Text(score, style: _condensed(size: 20)),
          Text(
            'BİTTİ',
            style: _barlow(
              size: 10,
              weight: FontWeight.w800,
              color: DashColors.finished,
            ),
          ),
        ],
      );
    } else {
      final t = kickoff == null ? null : _tr(kickoff);
      final hasTime = RegExp(
        r'^\d{1,2}:\d{2}',
      ).hasMatch((m.matchTime ?? '').trim());
      center = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasTime)
            Text(
              m.matchTime!.substring(0, 5),
              style: _barlow(
                size: 14,
                weight: FontWeight.w800,
                color: DashColors.accent(),
              ),
            )
          else
            Text('–', style: _condensed(size: 20)),
          // Tarih yoksa skor ayracının altında küçük ve silik not.
          Text(
            t == null ? 'Tarih belirlenmedi' : _trUpper(_days[t.weekday - 1]),
            textAlign: TextAlign.center,
            maxLines: 2,
            style: _barlow(
              size: t == null ? 9 : 10,
              weight: FontWeight.w700,
              color: t == null
                  ? DashColors.muted.withValues(alpha: 0.7)
                  : DashColors.muted,
            ).copyWith(height: 1.1),
          ),
        ],
      );
    }

    // Satırın tamamı (logolar dahil) maç detayını açar.
    Widget badge(_TeamInfo? t) => TeamBadge(
      name: t?.name ?? '?',
      logoUrl: t?.logoUrl ?? '',
      color: t?.color,
    );

    Widget name(_TeamInfo? t, {required bool end}) {
      final id = end ? m.homeTeamId : m.awayTeamId;
      final dim = bold != null && !bold.contains(id);
      return Expanded(
        child: Row(
          mainAxisAlignment: end
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            if (!end) ...[badge(t), const SizedBox(width: 8)],
            // Maç Takvimi'ndeki kural: "Master(lar)" atılır, SK/FK kısaltılır;
            // uzun ad iki satıra iner.
            Flexible(
              child: Text(
                t == null ? '-' : shortTeamName(t.name),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: end ? TextAlign.right : TextAlign.left,
                style: _barlow(
                  size: 12,
                  weight: bold == null || dim
                      ? FontWeight.w700
                      : FontWeight.w800,
                  color: dim ? Colors.white60 : DashColors.text,
                ).copyWith(height: 1.15),
              ),
            ),
            if (end) ...[const SizedBox(width: 8), badge(t)],
          ],
        ),
      );
    }

    final row = Row(
      children: [
        name(home, end: true),
        SizedBox(width: 68, child: Center(child: center)),
        name(away, end: false),
      ],
    );
    // Yeni ana sayfa: bölüm kartının içinde düz satır; takımının maçı
    // solda turuncu çizgi + hafif zemin.
    if (_v2) {
      final accent = DashColors.accent();
      return Material(
        color: mine ? accent.withValues(alpha: 0.08) : Colors.transparent,
        child: InkWell(
          onTap: () => _openMatch(m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: mine || (bold != null && live)
                ? BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: mine ? accent : DashColors.live,
                        width: 3,
                      ),
                    ),
                  )
                : null,
            child: row,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: DashColors.surface,
        borderRadius: AppStyle.r(16),
        child: InkWell(
          borderRadius: AppStyle.r(16),
          onTap: () => _openMatch(m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: mine
                ? BoxDecoration(
                    borderRadius: AppStyle.r(16),
                    border: Border.all(
                      color: DashColors.accent().withValues(alpha: 0.6),
                    ),
                  )
                : null,
            child: Row(
              children: [
                name(home, end: true),
                SizedBox(width: 68, child: Center(child: center)),
                name(away, end: false),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Puan tablosu girdisi (mini tablo ve krallık eşitliği aynı veriyle).
  static List<Map<String, dynamic>> _standingMatches(List<MatchModel> ms) => [
    for (final m in ms)
      {
        'group_id': m.groupId,
        'home_team_id': m.homeTeamId,
        'away_team_id': m.awayTeamId,
        'home_score': m.homeScore,
        'away_score': m.awayScore,
        'status': m.status == MatchStatus.finished ? 'finished' : '',
        'tiebreak': m.tiebreak,
        'abandon_decision': m.abandonDecision,
        'abandon_goals_valid': m.abandonGoalsValid,
      },
  ];

  static List<Team> _standingTeams(
    Map<String, _TeamInfo> teams,
    String seasonId,
  ) => [
    for (final t in teams.values)
      Team(
        id: t.id,
        name: t.name,
        logoUrl: t.logoUrl,
        seasonId: seasonId,
        groupId: t.groupId,
      ),
  ];

  /// Takımların grubundaki puan sırası (1 = lider).
  static Map<String, int> _teamPositions(
    List<MatchModel> ms,
    Map<String, _TeamInfo> teams,
  ) {
    final rows = _standingMatches(ms);
    final all = _standingTeams(teams, '');
    final groups = <String>{
      for (final m in ms) (m.groupId ?? '').trim(),
      for (final t in teams.values) (t.groupId ?? '').trim(),
    }..remove('');
    final pos = <String, int>{};
    try {
      for (final g in groups) {
        final table = computeGroupStandings(
          leagueId: '',
          groupId: g,
          groupName: '',
          seasonMatches: rows,
          allTeams: all,
        );
        for (var i = 0; i < table.length; i++) {
          pos.putIfAbsent(table[i].teamId, () => i + 1);
        }
      }
    } catch (_) {}
    return pos;
  }

  Widget _miniStandings(_DashData d, String groupId, Set<String?> focus) {
    final rows = computeGroupStandings(
      leagueId: d.seasonId,
      groupId: groupId,
      groupName: d.groups[groupId] ?? '',
      seasonMatches: _standingMatches(d.matches),
      allTeams: _standingTeams(d.teams, d.seasonId),
    );
    // Bölüm başlığı zaten PUAN DURUMU: kartta yalnız bölge / grup adı.
    final title =
        d.groupRegion[groupId] ??
        (d.groups.length > 1 ? d.groups[groupId] : null) ??
        '';
    final head = _barlow(
      size: 11,
      weight: FontWeight.w800,
      color: DashColors.muted,
    );
    Widget cell(String s, TextStyle st, {double w = 30}) => SizedBox(
      width: w,
      child: Text(s, textAlign: TextAlign.center, style: st),
    );

    return _card(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: head)),
              cell('O', head),
              cell('AV', head, w: 36),
              cell('P', head),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < rows.length && i < 4; i++)
            InkWell(
              onTap: () => _openTeam(
                d.seasonId,
                rows[i].teamId,
                rows[i].name,
                rows[i].logo,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  // Keskin: lider satırı hafif turnuva renginde.
                  color: KeskinBox.on && i == 0
                      ? DashColors.accent().withValues(alpha: 0.07)
                      : null,
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (KeskinBox.on)
                      // Keskin: sıra eğik blokta; lider turnuva renginde.
                      SizedBox(
                        width: 30,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: KeskinBlock(
                            color: i == 0
                                ? DashColors.accent()
                                : Colors.white.withValues(alpha: 0.08),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 1,
                            ),
                            child: Text(
                              '${i + 1}',
                              style: _condensed(
                                size: 15,
                                color: i == 0
                                    ? AppStyle.t.onAccent
                                    : DashColors.text,
                              ).copyWith(fontStyle: FontStyle.italic),
                            ),
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${i + 1}',
                          style: _condensed(
                            size: 15,
                            color: i == 0
                                ? DashColors.accent()
                                : DashColors.muted,
                          ),
                        ),
                      ),
                    TeamBadge(
                      name: rows[i].name,
                      logoUrl: rows[i].logo,
                      color: d.teams[rows[i].teamId]?.color,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rows[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _barlow(
                          size: 13,
                          weight: focus.contains(rows[i].teamId)
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: focus.contains(rows[i].teamId)
                              ? DashColors.accent()
                              : DashColors.text,
                        ),
                      ),
                    ),
                    cell(
                      '${rows[i].played}',
                      _barlow(size: 13, color: DashColors.muted),
                    ),
                    cell(
                      rows[i].goalDiff > 0
                          ? '+${rows[i].goalDiff}'
                          : '${rows[i].goalDiff}',
                      _barlow(size: 13, color: DashColors.muted),
                      w: 36,
                    ),
                    cell(
                      '${rows[i].points}',
                      KeskinBox.on
                          ? _condensed(
                              size: 18,
                              color: i == 0
                                  ? DashColors.accent()
                                  : DashColors.text,
                            ).copyWith(fontStyle: FontStyle.italic)
                          : _condensed(size: 16),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// İlk 3 oyuncu: dekupesi varsa arka plansız görsel (köşede küçük arma),
  /// yoksa yuvarlak fotoğraf, o da yoksa takım arması; dokununca oyuncu kartı.
  Widget _leaders(
    _DashData d,
    List<_Scorer> list,
    String unit, {
    int limit = 3,
    bool penalty = false,
  }) {
    final top = list.take(limit).toList();
    PhotoCutouts.ensureLoaded();
    return _card(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
      child: Column(
        children: [
          for (var i = 0; i < top.length; i++)
            InkWell(
              borderRadius: AppStyle.r(12),
              onTap: () => showPlayerCard(context, playerKey: top[i].playerId),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: i == 0
                    ? null
                    : BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                      ),
                child: Row(
                  children: [
                    _avatar(top[i], d.teams[top[i].teamId], highlight: i == 0),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            top[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _barlow(size: 14, weight: FontWeight.w700),
                          ),
                          Text(
                            [
                              d.teams[top[i].teamId]?.name ?? '',
                              if (penalty && top[i].total > top[i].goals)
                                '${top[i].total} maçlık ceza · ${top[i].goals} maç kaldı',
                            ].where((e) => e.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _barlow(size: 12, color: DashColors.muted),
                          ),
                        ],
                      ),
                    ),
                    Text('${top[i].goals}', style: _condensed(size: 24)),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 30,
                      child: Text(
                        unit,
                        style: _barlow(size: 11, color: DashColors.muted),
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

  Widget _avatar(_Scorer p, _TeamInfo? team, {required bool highlight}) {
    final ring = highlight ? DashColors.accent() : Colors.white24;
    final logo = (team?.logoUrl ?? '').trim();
    final photo = p.photoUrl.trim();
    // Fotoğraf yoksa takım arması (o da yoksa takım renginde baş harfler).
    final crest = TeamBadge(
      name: team?.name ?? p.name,
      logoUrl: logo,
      color: team?.color,
      size: 38,
    );
    final round = Container(
      width: 38,
      height: 38,
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(shape: BoxShape.circle, color: ring),
      child: ClipOval(
        child: WebSafeImage(
          url: photo,
          width: 35,
          height: 35,
          fit: BoxFit.cover,
        ),
      ),
    );
    if (photo.isEmpty) return crest;
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: PhotoCutouts.map,
      builder: (context, cutouts, _) {
        final cut = PhotoCutouts.visible(context) ? cutouts[photo] : null;
        if (cut == null || cut.isEmpty) return round;
        // Dekupe: daire yok, satırdan biraz taşar; köşede küçük arma.
        return SizedBox(
          width: 38,
          height: 38,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -4,
                right: -4,
                bottom: 0,
                height: 48,
                child: Image.network(
                  cut,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  errorBuilder: (_, _, _) => round,
                ),
              ),
              if (logo.isNotEmpty)
                Positioned(
                  right: -6,
                  bottom: -3,
                  width: 17,
                  height: 17,
                  child: WebSafeImage(url: logo, fit: BoxFit.contain),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Seçili turnuva dışındaki maç (Bu hafta sen çoklu turnuva): esame /
/// anket düğmeleri için maç, takım adları ve esame süresi.
class _OtherMatch {
  const _OtherMatch(this.match, this.openHours, this.homeName, this.awayName);

  final MatchModel match;
  final int openHours;
  final String homeName;
  final String awayName;
}

/// [_OtherMatch]'ı okuyup [builder] ile düğmeleri çizer. Bellekteki kopya
/// hemen gösterilir, arkada tazelenir; okunana dek düğme yüksekliğinde boşluk.
class _OtherMatchActions extends StatefulWidget {
  const _OtherMatchActions({
    super.key,
    required this.matchId,
    required this.builder,
  });

  final String matchId;
  final Widget? Function(_OtherMatch o) builder;

  static final _cache = <String, _OtherMatch>{};

  @override
  State<_OtherMatchActions> createState() => _OtherMatchActionsState();
}

class _OtherMatchActionsState extends State<_OtherMatchActions> {
  _OtherMatch? _o;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _o = _OtherMatchActions._cache[widget.matchId];
    _load();
  }

  Future<void> _load() async {
    try {
      final row = await Supabase.instance.client
          .from('matches')
          .select(
            '*, pitches(name), leagues!fk_matches_league(roster_open_hours), '
            'home:teams!matches_home_team_id_fkey(name), '
            'away:teams!matches_away_team_id_fkey(name)',
          )
          .eq('id', widget.matchId)
          .isFilter('deleted_at', null)
          .maybeSingle();
      if (!mounted) return;
      if (row == null) {
        setState(() => _failed = true);
        return;
      }
      final map = Map<String, dynamic>.from(row)
        ..['pitch_name'] = (row['pitches'] as Map?)?['name'];
      final o = _OtherMatch(
        MatchModel.fromMap(map, row['id'].toString()),
        ((row['leagues'] as Map?)?['roster_open_hours'] as num?)?.toInt() ?? 1,
        ((row['home'] as Map?)?['name'] ?? '').toString(),
        ((row['away'] as Map?)?['name'] ?? '').toString(),
      );
      _OtherMatchActions._cache[widget.matchId] = o;
      setState(() => _o = o);
    } catch (_) {
      if (mounted && _o == null) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    if (o == null) {
      return _failed ? const SizedBox.shrink() : const SizedBox(height: 38);
    }
    return widget.builder(o) ?? const SizedBox.shrink();
  }
}

/// Sıradaki maç kartı, takım sorumlusu: katılım anketini başlatır; anket
/// açıksa maçın Kadro sekmesini (sorgu kartı orada) açar.
class _HomePollButton extends StatefulWidget {
  const _HomePollButton({
    super.key,
    required this.matchId,
    required this.teamId,
    required this.accent,
    required this.onOpenRoster,
    this.height = 38,
  });

  final String matchId;
  final String teamId;
  final Color accent;
  final VoidCallback onOpenRoster;
  final double height;

  @override
  State<_HomePollButton> createState() => _HomePollButtonState();
}

class _HomePollButtonState extends State<_HomePollButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _sb = Supabase.instance.client;

  /// Anket açıkken çerçeve yavaşça yanıp söner (yanıtlanabilir olduğu
  /// belli olsun); sayaç 30 sn'de bir ve uygulama öne gelince tazelenir.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  Timer? _poll;

  /// null: yükleniyor; true: anket açık; false: başlatılabilir.
  bool? _active;

  /// Anket var ama kapandı (maçtan 3 saat önce ya da elle); dokununca
  /// sonuçlar görünür. Anket yokken süre dolduysa başlatılamaz.
  bool _closed = false;
  bool _expired = false;
  int _yes = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // Ana sayfadaki katılım kartından yanıt verilince sayaç yenilenir.
    AttendanceHomeCard.answerSaved.addListener(_load);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _active == true) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AttendanceHomeCard.answerSaved.removeListener(_load);
    _poll?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  /// Anket açıkken nabız + periyodik tazeleme; kapalıyken durur.
  void _syncLive() {
    if (_active == true) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
      _poll ??= Timer.periodic(const Duration(seconds: 30), (_) => _load());
    } else {
      _pulse.stop();
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _load() async {
    try {
      final raw = await _sb.rpc(
        'attendance_summary',
        params: {'p_match_id': widget.matchId, 'p_team_id': widget.teamId},
      );
      if (!mounted || raw is! Map) return;
      final hasPoll = raw['poll_id'] != null;
      final open = raw['match_open'] == true;
      setState(() {
        _closed = hasPoll && (raw['closed'] == true || !open);
        _expired = !hasPoll && !open;
        _active = hasPoll && !_closed;
        _yes = [
          for (final p in (raw['players'] as List? ?? const []))
            if (p is Map && p['status'] == 'yes') p,
        ].length;
      });
      _syncLive();
    } catch (_) {
      // Ağ hatasında açık anketi kapatmayalım; sonraki tazelemede düzelir.
      if (mounted && _active == null) setState(() => _active = false);
    }
  }

  Future<void> _start() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Anketi Başlat',
      message:
          'Kadrona maça gelip gelemeyeceği sorulur. Hesabı olan oyunculara '
          'bildirim gider; diğerlerine maç detayından WhatsApp ile kişisel '
          'bağlantı gönderebilirsin.',
      confirmLabel: 'BAŞLAT',
      icon: Icons.how_to_reg_rounded,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'attendance_open',
        params: {'p_match_id': widget.matchId, 'p_team_id': widget.teamId},
      );
      if (!mounted) return;
      setState(() {
        _active = true;
        _yes = 0;
      });
      _syncLive();
      AttendanceHomeCard.refresh.value++;
      UnscheduledMatchesBanner.refresh.value++;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Anket başlatıldı; kadrona bildirim gitti.'),
        ),
      );
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Başlatılamadı: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    // Anket kapandıysa (ya da hiç açılmadan süresi geçtiyse) düğme gösterilmez.
    if (_closed || _expired) return const SizedBox.shrink();
    // Anketi Başlat: yeşil onay rengi.
    const startC = Color(0xFF10B981);
    final start = active == false;
    final style = FilledButton.styleFrom(
      backgroundColor: active == true
          ? Colors.transparent
          : start
          ? startC
          : Colors.white.withValues(alpha: 0.10),
      foregroundColor: start ? Colors.white : DashColors.text,
      disabledBackgroundColor: Colors.white.withValues(alpha: 0.06),
      disabledForegroundColor: DashColors.muted,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(
        borderRadius: AppStyle.r(10),
        side: BorderSide(
          color: active == true
              ? widget.accent
              : start
              ? startC
              : Colors.white24,
        ),
      ),
    );
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) => active == true
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: AppStyle.r(10),
                    boxShadow: [
                      BoxShadow(
                        color: widget.accent.withValues(
                          alpha: 0.15 + 0.45 * _pulse.value,
                        ),
                        blurRadius: 4 + 8 * _pulse.value,
                        spreadRadius: 0.5 + 1.5 * _pulse.value,
                      ),
                    ],
                  ),
                  child: child,
                )
              : child!,
          child: SizedBox(
            height: widget.height,
            child: FilledButton.icon(
              style: style,
              onPressed: active == null || _busy || _expired
                  ? null
                  : active || _closed
                  ? widget.onOpenRoster
                  : _start,
              icon: Icon(
                active == true
                    ? Icons.how_to_reg_rounded
                    : Icons.campaign_outlined,
                size: 17,
              ),
              label: Text(
                _closed
                    ? 'Anket kapandı · $_yes evet'
                    : _expired
                    ? 'Anket kapalı'
                    : active == true
                    ? 'Anket · $_yes evet'
                    : 'Anketi Başlat',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppFonts.body,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Canlı maçın skoru: maç detayındaki gibi anlık dinlenir (gol olunca ana
/// sayfada hemen değişir). Maç biter ya da skor değişirse [onEnded] panonun
/// geri kalanını tazeler.
class _LiveScore extends StatefulWidget {
  const _LiveScore({
    required this.match,
    required this.builder,
    required this.onEnded,
    this.matchBuilder,
  });

  final MatchModel match;
  final Widget Function(int home, int away) builder;
  final VoidCallback onEnded;

  /// Verilirse maçın anlık hali de verilir (canlı dakika için).
  final Widget Function(MatchModel m, int home, int away)? matchBuilder;

  @override
  State<_LiveScore> createState() => _LiveScoreState();
}

class _LiveScoreState extends State<_LiveScore> {
  StreamSubscription<MatchModel>? _sub;
  late int _h = widget.match.homeScore;
  late int _a = widget.match.awayScore;
  late MatchModel _m = widget.match;
  bool _first = true;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant _LiveScore old) {
    super.didUpdateWidget(old);
    if (old.match.id != widget.match.id) {
      _sub?.cancel();
      _h = widget.match.homeScore;
      _a = widget.match.awayScore;
      _m = widget.match;
      _listen();
    }
  }

  void _listen() {
    _sub = ServiceLocator.matchService.watchMatch(widget.match.id).listen((m) {
      if (!mounted || m.id.isEmpty) return;
      // İlk değer cihazdaki eski kopya olabilir: skoru geri götürmez.
      final first = _first;
      _first = false;
      if (first && m.homeScore + m.awayScore < _h + _a) return;
      final changed = m.homeScore != _h || m.awayScore != _a;
      final ended =
          m.status != MatchStatus.live && m.status != MatchStatus.halftime;
      if (widget.matchBuilder != null && !ended) {
        // Devre / 2. yarı geçişi dakikayı değiştirir.
        if (m.status != _m.status ||
            m.kickoffAt != _m.kickoffAt ||
            m.secondHalfAt != _m.secondHalfAt ||
            m.extraTimeAt != _m.extraTimeAt ||
            (m.shootout == null) != (_m.shootout == null)) {
          setState(() => _m = m);
        } else {
          _m = m;
        }
      }
      if (changed) {
        setState(() {
          _h = m.homeScore;
          _a = m.awayScore;
        });
      }
      if (changed || ended) widget.onEnded();
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.matchBuilder?.call(_m, _h, _a) ?? widget.builder(_h, _a);
}
