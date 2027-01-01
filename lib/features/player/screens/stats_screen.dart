import '../../../core/services/league_photos.dart';
import '../../match/utils/season_match_settings.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../auth/signup_gate.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/player_stats.dart';
import '../widgets/player_card.dart';
import '../../team/models/team.dart';
import '../../team/utils/standings.dart';
import '../../match/services/interfaces/i_match_service.dart';
import '../../team/services/interfaces/i_team_service.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/web_safe_image.dart';

// ORTAK BİLEŞEN
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../services/penalty_service.dart';
import '../../share/king_poster.dart';
import '../../share/poster_design_prefs.dart';
import '../../share/standings_poster_designs.dart'
    show
        PosterChoices,
        PosterTemplates,
        TemplateData,
        TemplateKingPoster,
        TemplatePoster,
        TplRow;
import '../../share/poster_background.dart';
import '../../share/poster_share.dart';
import '../../share/suspended_poster.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/services/photo_cutouts.dart';
import '../../../core/widgets/app_underline_tabs.dart';
import '../../../core/widgets/icons_3d.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

/// Bir sezonun oyuncu istatistikleri (gol, asist, maçın oyuncusu, kartlar).
/// Başlık çubuğu yok; Turnuva Sayfası'nın İstatistik sekmesinde gösterilir.
class StatsView extends StatefulWidget {
  const StatsView({
    super.key,
    required this.seasonId,
    this.groupId,
    this.leagueId,
    this.shareAction,
    this.accent,
    this.initialCategory,
  });

  /// Açılışta seçili sekme: 'gol' | 'asist' | 'disiplin' (boşsa Gol).
  final String? initialCategory;

  /// Turnuva Sayfası'nın rengi (seçili turnuvadan farklı olabilir); yoksa
  /// uygulamanın vurgusu.
  final Color? accent;

  final String seasonId;

  /// Afiş paylaşımı için (turnuva adı/logosu, yetki).
  final String? leagueId;

  /// Gol / Asist sekmesinde yetkiliye afiş paylaşma eylemi (sağ alttaki
  /// düğme Turnuva Sayfası'nda); diğer sekmelerde null.
  final ValueNotifier<VoidCallback?>? shareAction;

  /// Verilirse yalnız bu gruptaki takımların oyuncuları sayılır.
  final String? groupId;

  @override
  State<StatsView> createState() => _StatsViewState();
}

class _StatsViewState extends State<StatsView> {
  final IMatchService _matchService = ServiceLocator.matchService;
  final ITeamService _teamService = ServiceLocator.teamService;

  /// Yalnız bu sezonun takımları (önceden tüm sezonların takım listesi
  /// okunuyordu; turnuva sayısı arttıkça büyür).
  late final Stream<List<Team>> _teamsStream = _teamService.watchSeasonTeams(
    widget.seasonId,
  );

  /// Seçili gruptaki takımlar (grup verilmediyse ya da okunamadıysa null:
  /// süzme yok).
  static final Map<String, Set<String>> _groupTeamsCache = {};
  Set<String>? _groupTeams;

  /// Takımların puan tablosundaki sırası (grubunda); krallıkta eşit
  /// değerdeki oyuncular üstteki takımın oyuncusu önde olacak şekilde dizilir.
  static final Map<String, Map<String, int>> _teamPosCache = {};
  Map<String, int> _teamPos = const {};

  Future<void> _loadTeamPos() async {
    try {
      final sid = widget.seasonId;
      final (matches, teams) = await (
        Supabase.instance.client.from('matches').select().eq('season_id', sid),
        _teamService.watchSeasonTeams(sid).first,
      ).wait;
      final rows = [for (final m in matches) Map<String, dynamic>.from(m)];
      final groups = <String>{
        for (final m in rows) (m['group_id'] ?? '').toString().trim(),
        for (final t in teams) (t.groupId ?? '').toString().trim(),
      }..remove('');
      final pos = <String, int>{};
      for (final g in groups) {
        final table = computeGroupStandings(
          leagueId: sid,
          groupId: g,
          groupName: '',
          seasonMatches: rows,
          allTeams: teams,
        );
        for (var i = 0; i < table.length; i++) {
          pos.putIfAbsent(table[i].teamId, () => i + 1);
        }
      }
      _teamPosCache[sid] = pos;
      if (mounted) setState(() => _teamPos = pos);
    } catch (_) {
      // Sıra okunamazsa eşitlikte eski kural (az maç) geçerli.
    }
  }

  /// Kaleci sekmesi verisi (sezon başına önbellekli).
  static final Map<String, _KeeperTable> _keeperCache = {};
  _KeeperTable? _keepers;

  @override
  void initState() {
    super.initState();
    _teamPos = _teamPosCache[widget.seasonId] ?? const {};
    _loadTeamPos();
    _keepers = _keeperCache[widget.seasonId];
    _KeeperTable.load(widget.seasonId).then((k) {
      if (k == null) return;
      _keeperCache[widget.seasonId] = k;
      if (mounted) setState(() => _keepers = k);
    });
    final g = widget.groupId;
    if (g == null) return;
    _groupTeams = _groupTeamsCache[g];
    Supabase.instance.client
        .from('season_teams')
        .select('team_id')
        .eq('season_id', widget.seasonId)
        .eq('group_id', g)
        .then((rows) {
          final ids = {for (final r in rows) (r['team_id'] ?? '').toString()}
            ..remove('');
          if (ids.isEmpty) return;
          _groupTeamsCache[g] = ids;
          if (mounted) setState(() => _groupTeams = ids);
        })
        .catchError((_) {});
  }

  // İstatistikteki oyuncuların ad + fotoğrafı tek sorguda okunur (önceden
  // her satır ayrı sorgu atıyordu). Aynı oyuncu kümesi için tekrar okunmaz.
  String? _playersKey;
  Future<Map<String, _PlayerLite>>? _playersFuture;

  /// Şimdiye kadar okunan oyuncular (ekran yeniden çizilince isimler
  /// bir an kaybolup geri gelmesin). Sezon başına: fotoğraf turnuvaya göre
  /// seçilir (bkz. [LeaguePhotos]).
  static final Map<String, Map<String, _PlayerLite>> _knownBySeason = {};
  static Map<String, _PlayerLite> knownFor(String seasonId) =>
      _knownBySeason.putIfAbsent(seasonId, () => {});
  Map<String, _PlayerLite> get _playersKnown => knownFor(widget.seasonId);

  Future<Map<String, _PlayerLite>> _playersFor(Set<String> ids) {
    final key = (ids.toList()..sort()).join(',');
    if (key == _playersKey && _playersFuture != null) return _playersFuture!;
    _playersKey = key;
    return _playersFuture = () async {
      if (ids.isEmpty) return const <String, _PlayerLite>{};
      // İstatistik anahtarı oyuncu id'si (telefon tablodan okunmaz).
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        caseSensitive: false,
      );
      final byId = ids.where(uuid.hasMatch).toList();
      final client = Supabase.instance.client;
      // Turnuvanın fotoğraf haritası oyuncularla aynı anda.
      final leagueF = LeaguePhotos.ensureSeason(widget.seasonId);
      final rows = [
        if (byId.isNotEmpty)
          ...await client
              .from('players')
              .select('id, name, surname, photo_url, photo_league_id')
              .inFilter('id', byId),
      ];
      final leagueId = await leagueF;
      final out = <String, _PlayerLite>{};
      for (final r in rows) {
        final p = _PlayerLite(
          name: [
            (r['name'] ?? '').toString().trim(),
            (r['surname'] ?? '').toString().trim(),
          ].where((e) => e.isNotEmpty).join(' '),
          photoUrl:
              LeaguePhotos.applyToRow(r, leagueId)['photo_url']?.toString() ??
              '',
        );
        final key = (r['id'] ?? '').toString().trim();
        if (key.isNotEmpty) out[key] = p;
      }
      _playersKnown.addAll(out);
      return out;
    }();
  }

  @override
  void dispose() {
    if (_viewAccent == widget.accent) _viewAccent = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _viewAccent = widget.accent;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: StreamBuilder<List<Team>>(
        stream: _teamsStream,
        builder: (context, teamsSnap) {
          if (!teamsSnap.hasData &&
              teamsSnap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final teams = (teamsSnap.data ?? const <Team>[])
              .where((t) => t.id != 'free_agent_pool')
              .toList();
          final teamById = {for (final t in teams) t.id: t};

          return StreamBuilder<List<PlayerStats>>(
            stream: _matchService.watchPlayerStats(
              tournamentId: widget.seasonId,
            ),
            builder: (context, statsSnap) {
              if (!statsSnap.hasData &&
                  statsSnap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              // Sadece golü, asisti, ödülü ya da kartı olan oyuncular
              // (gruplu sezonda seçili grubun takımlarından).
              final inGroup = _groupTeams;
              final stats = (statsSnap.data ?? const <PlayerStats>[])
                  .where((s) => inGroup == null || inGroup.contains(s.teamId))
                  .where(
                    (s) =>
                        s.goals > 0 ||
                        s.assists > 0 ||
                        s.manOfTheMatch > 0 ||
                        s.yellowCards > 0 ||
                        s.redCards > 0,
                  )
                  .toList();

              if (stats.isEmpty) {
                return Center(
                  child: Text(
                    'Bu sezon için istatistik bulunmuyor.',
                    style: TextStyle(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }

              final keepers = _keepers;
              final keeperStats = keepers == null
                  ? const <PlayerStats>[]
                  : keepers
                        .stats(widget.seasonId)
                        .where(
                          (s) => inGroup == null || inGroup.contains(s.teamId),
                        )
                        .toList();
              final ids = {
                ...stats.map((s) => s.playerPhone),
                ...keeperStats.map((s) => s.playerPhone),
              };
              return FutureBuilder<Map<String, _PlayerLite>>(
                future: _playersFor(ids),
                initialData: ids.every(_playersKnown.containsKey)
                    ? _playersKnown
                    : null,
                builder: (context, pSnap) {
                  // İsimler gelmeden ham anahtarlar gösterilmez.
                  if (!pSnap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return _StatsTabs(
                    stats: stats,
                    keeperStats: keeperStats,
                    keeperCategory: keepers?.category(),
                    teamById: teamById,
                    teamPos: _teamPos,
                    players: pSnap.data!,
                    seasonId: widget.seasonId,
                    groupId: widget.groupId,
                    groupTeams: _groupTeams,
                    leagueId: widget.leagueId,
                    shareAction: widget.shareAction,
                    initialCategory: widget.initialCategory,
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _MiniTeamLogo extends StatelessWidget {
  const _MiniTeamLogo({
    required this.logoUrl,
    required this.fallbackText,
    this.size = 16,
  });
  final String logoUrl;
  final String fallbackText;
  final double size;

  String _normalizeUrl(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return 'https://$url';
  }

  @override
  Widget build(BuildContext context) {
    final url = _normalizeUrl(logoUrl);
    return WebSafeImage(
      url: url,
      width: size,
      height: size,
      fit: BoxFit.contain,
      fallbackIconSize: size * 0.75,
    );
  }
}

// ---------------------------------------------------------------------------
// Krallıklar: kategori düğmeleri, lider kartı ve çubuklu sıralama listesi.
// ---------------------------------------------------------------------------

/// Açık İstatistik ekranının turnuva rengi (StatsView verir).
Color? _viewAccent;
Color get _accent => _viewAccent ?? kAdminAccent;

/// Krallık / cezalı afişinde bu cihazda son seçilen tasarım sekmesi.
const _kKingDesignPref = 'king_poster_design';
const _kSuspendedDesignPref = 'suspended_poster_design';
String _suspendedPrefName(String k) => switch (k) {
  'photo' => 'foto',
  'plain' => 'sade',
  _ => k,
};
Color get _card => AppStyle.c(0xFF1E293B);
const _muted = Color(0xFF94A3B8);
const _gold = Color(0xFFFBBF24);

class _PlayerLite {
  const _PlayerLite({required this.name, required this.photoUrl});
  final String name;
  final String photoUrl;
}

/// Sıralanmış satır: eşitlik bozulur, her oyuncunun kendi sırası var
/// (birden fazla 1. olmaz).
class _Ranked {
  const _Ranked(this.rank, this.stats, this.value);
  final int rank;
  final PlayerStats stats;
  final int value;
}

List<_Ranked> _rank(
  List<PlayerStats> all,
  int Function(PlayerStats) value, {
  bool tieRed = false,
  Map<String, int> teamPos = const {},
  String Function(PlayerStats)? name,
  int Function(PlayerStats)? tie,
}) {
  final list = all.where((s) => value(s) > 0).toList()
    ..sort((a, b) {
      final c = value(b).compareTo(value(a));
      if (c != 0) return c;
      // Kategoriye özel ikinci ölçüt (çok olan önde).
      if (tie != null && tie(a) != tie(b)) return tie(b).compareTo(tie(a));
      // Kartlarda eşitlikte kırmızısı çok olan önde.
      if (tieRed && a.redCards != b.redCards) {
        return b.redCards.compareTo(a.redCards);
      }
      // Eşitlikte daha az maçta yapan önde.
      if (a.matchesPlayed != b.matchesPlayed) {
        return a.matchesPlayed.compareTo(b.matchesPlayed);
      }
      // Sonra puan tablosunda üstteki takımın oyuncusu önde.
      final pa = teamPos[a.teamId] ?? 999;
      final pb = teamPos[b.teamId] ?? 999;
      if (pa != pb) return pa.compareTo(pb);
      // Son olarak ada göre.
      return name == null ? 0 : name(a).compareTo(name(b));
    });
  return [
    for (var i = 0; i < list.length && i < 20; i++)
      _Ranked(i + 1, list[i], value(list[i])),
  ];
}

/// İstatistik kategorisi: sıralama değeri, birimi ve satırdaki ek bilgi.
class _Category {
  const _Category({
    required this.label,
    required this.unit,
    required this.crown,
    required this.icon,
    required this.art,
    required this.value,
    this.perMatch = true,
    this.detail,
    this.tie,
  });

  final String label;
  final String unit;

  /// Lider kartındaki unvan (GOL KRALI…).
  final String crown;
  final IconData icon;

  /// Kategori şeridindeki 3B ikon (null: [icon] düz çizilir).
  final Icon3DKind? art;
  final int Function(PlayerStats) value;

  /// Maç başı ortalama gösterilsin mi (kartlarda anlamsız).
  final bool perMatch;

  /// Değerin altındaki küçük yazı (ör. "2 sarı · 1 kırmızı").
  final String Function(PlayerStats)? detail;

  /// Eşitlikte ikinci ölçüt (çok olan önde).
  final int Function(PlayerStats)? tie;
}

/// Sezonun kaleci tablosu (season_keeper_table): kalede maç, gol yemeden,
/// kurtarış. [moments] false ise sezonda video taranmıyor, kurtarış yok.
class _KeeperTable {
  const _KeeperTable({required this.moments, required this.rows});
  final bool moments;
  final List<({String player, String team, int matches, int clean, int saves})>
  rows;

  static Future<_KeeperTable?> load(String seasonId) async {
    try {
      final res = await Supabase.instance.client.rpc(
        'season_keeper_table',
        params: {'p_season_id': seasonId},
      );
      if (res is! Map) return null;
      int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
      return _KeeperTable(
        moments: res['moments'] == true,
        rows: [
          for (final r in (res['rows'] as List? ?? const []))
            if (r is Map && '${r['player_id'] ?? ''}'.isNotEmpty)
              (
                player: '${r['player_id']}',
                team: '${r['team_id'] ?? ''}',
                matches: n(r['matches']),
                clean: n(r['clean_sheets']),
                saves: n(r['saves']),
              ),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// Sıralama satırları için oyuncu başına PlayerStats (maç = kalede maç).
  List<PlayerStats> stats(String seasonId) => [
    for (final r in rows)
      PlayerStats(
        id: 'gk_${r.player}',
        playerPhone: r.player,
        tournamentId: seasonId,
        teamId: r.team,
        matchesPlayed: r.matches,
      ),
  ];

  int clean(String id) =>
      rows.where((r) => r.player == id).firstOrNull?.clean ?? 0;
  int saves(String id) =>
      rows.where((r) => r.player == id).firstOrNull?.saves ?? 0;

  /// Kaleci sekmesi: video taranan sezonda kurtarış, değilse gol yemeden.
  _Category category() => moments
      ? _Category(
          label: 'Kaleci',
          unit: 'kurtarış',
          crown: 'EN ÇOK KURTARIŞ',
          icon: Icons.sports_handball_rounded,
          art: null,
          value: (s) => saves(s.playerPhone),
          tie: (s) => clean(s.playerPhone),
          perMatch: false,
          detail: (s) =>
              '${clean(s.playerPhone)} gol yemeden · ${s.matchesPlayed} maç',
        )
      : _Category(
          label: 'Kaleci',
          unit: 'maç',
          crown: 'EN ÇOK GOL YEMEDEN',
          icon: Icons.sports_handball_rounded,
          art: null,
          value: (s) => clean(s.playerPhone),
          perMatch: false,
          detail: (s) => 'gol yemeden · ${s.matchesPlayed} maç kalede',
        );
}

final _categories = <_Category>[
  _Category(
    label: 'Gol',
    unit: 'gol',
    crown: 'GOL KRALI',
    icon: Icons.sports_soccer_rounded,
    art: Icon3DKind.ball,
    value: (s) => s.goals,
  ),
  _Category(
    label: 'Asist',
    unit: 'asist',
    crown: 'ASİST KRALI',
    icon: Icons.assistant_rounded,
    art: Icon3DKind.assist,
    value: (s) => s.assists,
  ),
  _Category(
    label: 'Maçın Adamı',
    unit: 'kez',
    crown: 'EN ÇOK MAÇIN ADAMI',
    icon: Icons.star_rounded,
    art: Icon3DKind.star,
    value: (s) => s.manOfTheMatch,
  ),
  // Disiplin: kartlar + cezalılar tek sekmede (eski Kartlar ve Cezalı).
  _Category(
    label: 'Disiplin',
    unit: 'kart',
    crown: 'EN ÇOK KART',
    icon: Icons.style_rounded,
    art: Icon3DKind.cards,
    // Kırmızı kart sarıdan ağır sayılır; ekranda toplam kart görünür.
    value: (s) => s.yellowCards + s.redCards,
    perMatch: false,
    detail: (s) => '${s.yellowCards} sarı · ${s.redCards} kırmızı',
  ),
];

/// "1,50" biçiminde maç başı ortalama; maç sayısı yoksa null.
String? _perMatch(int value, int matches) {
  if (matches <= 0) return null;
  return (value / matches).toStringAsFixed(2).replaceAll('.', ',');
}

Color _teamColor(Team? team) =>
    parseHexColor(team?.firstColor) ?? const Color(0xFF15803D);

class _StatsTabs extends StatefulWidget {
  const _StatsTabs({
    required this.stats,
    this.keeperStats = const [],
    this.keeperCategory,
    required this.teamById,
    required this.teamPos,
    required this.players,
    required this.seasonId,
    required this.groupId,
    required this.groupTeams,
    required this.leagueId,
    required this.shareAction,
    this.initialCategory,
  });

  final String? initialCategory;
  final List<PlayerStats> stats;

  /// Kaleci sekmesi: kalecilerin satırları ve kategorisi (yoksa sekme yok).
  final List<PlayerStats> keeperStats;
  final _Category? keeperCategory;
  final Map<String, Team> teamById;
  final Map<String, int> teamPos;
  final Map<String, _PlayerLite> players;
  final String seasonId;
  final String? groupId;

  /// Gruptaki takımlar (null: süzme yok); Cezalı listesi de buna göre.
  final Set<String>? groupTeams;
  final String? leagueId;
  final ValueNotifier<VoidCallback?>? shareAction;

  @override
  State<_StatsTabs> createState() => _StatsTabsState();
}

class _StatsTabsState extends State<_StatsTabs> {
  late int _cat = switch (widget.initialCategory) {
    'asist' => 1,
    // Disiplin'in sırası Maçın Adamı sekmesi olup olmamasına göre değişir.
    'disiplin' => _visible.indexOf(_categories[3]).clamp(0, 9),
    _ => 0,
  };

  /// Gol ve Asist krallık düzeninde (E tasarımı) ve afişle paylaşılır.
  bool get _king => _cat <= 1;

  /// Süren cezası olan oyuncular (Disiplin sekmesinin Cezalılar bölümü).
  static final Map<String, List<_Suspended>> _suspendedCache = {};
  List<_Suspended> _suspended = const [];
  StreamSubscription<Map<String, PlayerPenalty>>? _penaltySub;

  String get _suspendedKey => '${widget.seasonId}|${widget.groupId ?? ''}';

  /// Sezonda maçın adamı tutulmuyorsa (motm_tracked) sekmesi yok.
  late bool _motm = SeasonMotm.cached(widget.seasonId) ?? true;

  @override
  void initState() {
    super.initState();
    SeasonMotm.tracked(widget.seasonId).then((v) {
      if (mounted && v != _motm) setState(() => _motm = v);
    });
    _suspended = _suspendedCache[_suspendedKey] ?? const [];
    _penaltySub = PenaltyService()
        .watchActivePenaltiesByPlayerId(widget.seasonId)
        .listen(_resolveSuspended, onError: (_) {});
  }

  /// Cezalı oyuncuların takımı ve adı okunur; takımı yalnız istatistikte
  /// yoksa kadrodan bakılır.
  Future<void> _resolveSuspended(Map<String, PlayerPenalty> byPlayer) async {
    final pens = [
      for (final p in byPlayer.values)
        if ((p.remainingMatches ?? p.matchCount) > 0) p,
    ];
    final ids = {for (final p in pens) p.playerId};
    final teamOf = <String, String>{
      for (final s in widget.stats)
        if (ids.contains(s.playerPhone)) s.playerPhone: s.teamId,
    };
    final known = _StatsViewState.knownFor(widget.seasonId);
    final missingTeam = ids.where((id) => !teamOf.containsKey(id)).toList();
    final missingName = ids.where((id) => !known.containsKey(id)).toList();
    final client = Supabase.instance.client;
    try {
      final leagueF = LeaguePhotos.ensureSeason(widget.seasonId);
      final (roster, people) = await (
        missingTeam.isEmpty
            ? Future.value(const <Map<String, dynamic>>[])
            : client
                  .from('season_team_players')
                  .select('player_id, team_id, is_active')
                  .eq('season_id', widget.seasonId)
                  .inFilter('player_id', missingTeam),
        missingName.isEmpty
            ? Future.value(const <Map<String, dynamic>>[])
            : client
                  .from('players')
                  .select('id, name, surname, photo_url, photo_league_id')
                  .inFilter('id', missingName),
      ).wait;
      final leagueId = await leagueF;
      for (final r in roster) {
        final pid = (r['player_id'] ?? '').toString();
        // Aktif kadro kaydı öncelikli.
        if (teamOf.containsKey(pid) && r['is_active'] != true) continue;
        teamOf[pid] = (r['team_id'] ?? '').toString();
      }
      for (final r in people) {
        known[(r['id'] ?? '').toString()] = _PlayerLite(
          name: [
            (r['name'] ?? '').toString().trim(),
            (r['surname'] ?? '').toString().trim(),
          ].where((e) => e.isNotEmpty).join(' '),
          photoUrl:
              LeaguePhotos.applyToRow(r, leagueId)['photo_url']?.toString() ??
              '',
        );
      }
    } catch (_) {
      // Okunamayan takım/ad: satır takımsız ya da "Oyuncu" olarak görünür.
    }
    final inGroup = widget.groupTeams;
    final out =
        <_Suspended>[
          for (final p in pens)
            if (inGroup == null || inGroup.contains(teamOf[p.playerId]))
              _Suspended(
                penalty: p,
                teamId: teamOf[p.playerId] ?? '',
                player: known[p.playerId],
              ),
        ]..sort((a, b) {
          final c = b.remaining.compareTo(a.remaining);
          if (c != 0) return c;
          return a.name.compareTo(b.name);
        });
    _suspendedCache[_suspendedKey] = out;
    if (mounted) setState(() => _suspended = out);
  }

  @override
  void dispose() {
    _penaltySub?.cancel();
    final a = widget.shareAction;
    if (a != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => a.value = null);
    }
    super.dispose();
  }

  /// Sağ alttaki paylaş düğmesi: Gol / Asist'te, admin, kurucu başkan ve
  /// bölge sorumlusuna.
  void _syncShare(List<_Ranked> rows) {
    final a = widget.shareAction;
    if (a == null) return;
    final access = _king && rows.isNotEmpty
        ? loggedInPosterAccess(context)
        : PosterAccess.hidden;
    final cat = _visible[_cat];
    final top = rows.take(10).toList();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      a.value = switch (access) {
        PosterAccess.hidden => null,
        PosterAccess.signup => () => signupGate(context, kind: GateKind.poster),
        PosterAccess.share => () => _share(cat, top),
      };
    });
  }

  Future<void> _share(_Category cat, List<_Ranked> rows) async {
    final client = Supabase.instance.client;
    final groupId = widget.groupId;
    final (league, season, groups, savedDesign, template, prefs, _) = await (
      widget.leagueId == null
          ? Future<Map<String, dynamic>?>.value()
          : client
                .from('leagues')
                .select('name, logo_url, theme_primary, theme_secondary')
                .eq('id', widget.leagueId!)
                .maybeSingle()
                .catchError((_) => null),
      client
          .from('seasons')
          .select('name')
          .eq('id', widget.seasonId)
          .maybeSingle()
          .catchError((_) => null),
      groupId == null
          ? Future<List<Map<String, dynamic>>>.value(const [])
          : client
                .from('groups')
                .select('id, name')
                .eq('season_id', widget.seasonId)
                .isFilter('deleted_at', null)
                .catchError((_) => <Map<String, dynamic>>[]),
      PosterDesignTabs.saved(
        _kKingDesignPref,
        KingDesign.values,
        (d) => d.slug,
        KingDesign.leader,
      ),
      // Turnuvanın Krallık tasarımı ve seçimi (açık tasarımlar, varsayılan).
      PosterTemplates.forCategory(widget.leagueId, PosterCategory.king),
      PosterDesignPrefs.of(widget.leagueId, PosterCategory.king),
      PhotoCutouts.ensureLoaded(),
    ).wait;
    if (!mounted) return;
    final cutouts = PhotoCutouts.map.value;
    // Sezonda tek grup varsa grup adı yazılmaz.
    final groupName = groups.length < 2
        ? ''
        : (groups.firstWhere(
                    (g) => g['id'] == groupId,
                    orElse: () => const {},
                  )['name'] ??
                  '')
              .toString()
              .trim();
    final title = '${cat.label.trUpper} KRALLIĞI';
    final data = KingPosterData(
      title: title,
      unit: cat.label.trUpper,
      leagueName: (league?['name'] ?? '').toString(),
      leagueLogo: (league?['logo_url'] ?? '').toString(),
      subtitle: [
        (season?['name'] ?? '').toString().trim(),
        groupName,
      ].where((e) => e.isNotEmpty).join(' · '),
      rows: [
        for (final r in rows)
          KingRow(
            rank: r.rank,
            name: (widget.players[r.stats.playerPhone]?.name ?? '').isEmpty
                ? 'Oyuncu'
                : widget.players[r.stats.playerPhone]!.name,
            team: widget.teamById[r.stats.teamId]?.name ?? '',
            teamLogo: widget.teamById[r.stats.teamId]?.logoUrl ?? '',
            photoUrl: widget.players[r.stats.playerPhone]?.photoUrl ?? '',
            value: r.value,
            matches: r.stats.matchesPlayed,
            cutoutUrl:
                cutouts[widget.players[r.stats.playerPhone]?.photoUrl ?? ''] ??
                '',
          ),
      ],
    );
    final slug = cat.label.toLowerCase() == 'gol' ? 'gol' : 'asist';
    // Tasarım pencerede sekme: Turnuva (varsa) / Lider (fotoğraf seçilir) /
    // Şerit.
    final shown = prefs.apply([
      for (final d in KingDesign.values)
        if (d != KingDesign.template || template != null) d,
    ], (d) => d.name);
    var first = savedDesign;
    if (template == null && first == KingDesign.template) {
      first = KingDesign.leader;
    }
    first = prefs.initial(shown, first, (d) => d.name);
    Color? hex(Object? v) {
      final t = (v ?? '').toString().trim();
      if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(t)) return null;
      return Color(int.parse('FF${t.substring(1)}', radix: 16));
    }

    final design = ValueNotifier(first);
    final photoOn = ValueNotifier(first == KingDesign.leader);
    void sync() => photoOn.value = design.value == KingDesign.leader;
    design.addListener(sync);
    try {
      await showPosterPreview(
        lookLeagueId: widget.leagueId,
        context: context,
        fileName: '${slug}_kralligi',
        fileNameOf: () => '${slug}_kralligi_${design.value.slug}',
        title: '$title afişi',
        formats: const [PosterFormat.post, PosterFormat.story],
        imageUrls: [
          data.leagueLogo,
          for (final r in data.rows) ...[r.teamLogo, r.photoUrl, r.cutoutUrl],
          if (template != null) ...[
            template.imageFor(PosterFormat.post),
            template.imageFor(PosterFormat.story),
          ],
        ].where((u) => u.trim().isNotEmpty).toList(),
        controls: PosterDesignTabs<KingDesign>(
          value: design,
          values: shown,
          label: (d) => d == KingDesign.template && template != null
              ? template.name
              : d.label,
          prefKey: _kKingDesignPref,
          prefName: (d) => d.slug,
        ),
        poster: ValueListenableBuilder<KingDesign>(
          valueListenable: design,
          builder: (_, d, _) => d == KingDesign.template && template != null
              ? TemplateKingPoster(
                  template: template,
                  data: data,
                  primary: hex(league?['theme_primary']),
                  secondary: hex(league?['theme_secondary']),
                )
              : KingStripPoster(data: data),
        ),
        photoPoster: (photo, frame) =>
            KingPhotoPoster(data: data, photo: photo, frame: frame),
        photoActive: photoOn,
        photoUrl: data.rows.first.photoUrl,
      );
    } finally {
      design.removeListener(sync);
      design.dispose();
      photoOn.dispose();
    }
  }

  /// Cezalı afişi: tek kişide tekli, birden çok kişide liste afişi.
  /// Fotoğraflı / fotoğrafsız pencerede sekme.
  Future<void> _shareSuspended(List<_Suspended> rows) async {
    if (rows.isEmpty) return;
    final client = Supabase.instance.client;
    final groupId = widget.groupId;
    final (league, season, groups, savedPhoto) = await (
      widget.leagueId == null
          ? Future<Map<String, dynamic>?>.value()
          : client
                .from('leagues')
                .select('name, logo_url')
                .eq('id', widget.leagueId!)
                .maybeSingle()
                .catchError((_) => null),
      client
          .from('seasons')
          .select('name')
          .eq('id', widget.seasonId)
          .maybeSingle()
          .catchError((_) => null),
      groupId == null
          ? Future<List<Map<String, dynamic>>>.value(const [])
          : client
                .from('groups')
                .select('id, name')
                .eq('season_id', widget.seasonId)
                .isFilter('deleted_at', null)
                .catchError((_) => <Map<String, dynamic>>[]),
      PosterDesignTabs.saved(
        _kSuspendedDesignPref,
        const ['photo', 'plain'],
        _suspendedPrefName,
        'photo',
      ),
    ).wait;
    // Turnuvanın Cezalılar seçimi (turnuva tasarımı seçiliyse o da).
    final opts = await PosterChoices.load(
      widget.leagueId,
      PosterCategory.suspended,
      const ['photo', 'plain'],
      saved: savedPhoto,
    );
    if (!mounted) return;
    final groupName = groups.length < 2
        ? ''
        : (groups.firstWhere(
                    (g) => g['id'] == groupId,
                    orElse: () => const {},
                  )['name'] ??
                  '')
              .toString()
              .trim();
    final posterRows = [
      for (final r in rows)
        SuspendedPosterRow(
          photoUrl: r.player?.photoUrl ?? '',
          name: r.name,
          team: widget.teamById[r.teamId]?.name ?? '',
          teamLogo: widget.teamById[r.teamId]?.logoUrl ?? '',
          reason: r.reason,
          remaining: r.remaining,
          total: r.penalty.matchCount,
        ),
    ];
    SuspendedPosterData dataOf(bool withPhoto) => SuspendedPosterData(
      leagueName: (league?['name'] ?? '').toString(),
      leagueLogo: (league?['logo_url'] ?? '').toString(),
      withPhoto: withPhoto,
      subtitle: [
        (season?['name'] ?? '').toString().trim(),
        groupName,
      ].where((e) => e.isNotEmpty).join(' · '),
      rows: posterRows,
    );
    final pick = ValueNotifier(opts.initial);
    final tpl = opts.template;
    final photoData = dataOf(true);
    final plainData = dataOf(false);
    final tplData = TemplateData(
      leagueName: photoData.leagueName,
      leagueLogo: photoData.leagueLogo,
      title: 'CEZALILAR',
      subtitle: photoData.subtitle,
      rows: [
        for (final r in posterRows)
          TplRow(
            title: r.name,
            sub: [
              r.team,
              r.reason,
            ].where((e) => e.trim().isNotEmpty).join(' · '),
            value: r.remaining > 0 ? '${r.remaining} MAÇ' : '',
            image: r.photoUrl.trim().isNotEmpty ? r.photoUrl : r.teamLogo,
          ),
      ],
    );
    try {
      await showPosterPreview(
        lookLeagueId: widget.leagueId,
        context: context,
        fileName: rows.length == 1 ? 'ceza_bildirimi' : 'cezalilar_listesi',
        title: rows.length == 1 ? 'Ceza bildirimi' : 'Cezalılar listesi',
        formats: const [PosterFormat.post, PosterFormat.story],
        imageUrls: [
          photoData.leagueLogo,
          for (final r in posterRows) ...[r.teamLogo, r.photoUrl],
        ].where((u) => u.trim().isNotEmpty).toList(),
        controls: opts.keys.length < 2
            ? null
            : PosterDesignTabs<String>(
                value: pick,
                values: opts.keys,
                label: (k) => opts.labelOf(
                  k,
                  (k) => k == 'photo' ? 'Fotoğraflı' : 'Fotoğrafsız',
                ),
                prefKey: _kSuspendedDesignPref,
                prefName: _suspendedPrefName,
              ),
        poster: ValueListenableBuilder<String>(
          valueListenable: pick,
          builder: (_, k, _) => k == PosterChoices.tplKey && tpl != null
              ? TemplatePoster(
                  template: tpl,
                  layout: 'suspended',
                  data: tplData,
                )
              : SuspendedPoster(data: k == 'plain' ? plainData : photoData),
        ),
      );
    } finally {
      pick.dispose();
    }
  }

  /// Cezalılar Disiplin sekmesinde; ayar açılana dek yalnız admine.
  bool get _showSuspended =>
      AppSettings.suspendedTabEnabled.value ||
      AppSession.of(context).value.isAdmin;

  /// Turnuvada hiç maçın adamı seçilmediyse ya da sezonda maçın adamı
  /// tutulmuyorsa o sekme gösterilmez.
  List<_Category> get _visible => [
    for (final c in _categories)
      if (!identical(c, _categories[2]) ||
          (_motm && widget.stats.any((s) => s.manOfTheMatch > 0)))
        c,
    // Kaleci: değeri (kurtarış / gol yemeden) olan kaleci varsa.
    if (widget.keeperCategory case final k?)
      if (widget.keeperStats.any((s) => k.value(s) > 0)) k,
  ];

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final mine = {
      if ((session.playerId ?? '').isNotEmpty) session.playerId!,
      if (session.phone.isNotEmpty) session.phone,
    };
    final visible = _visible;
    if (_cat >= visible.length) _cat = 0;
    final cat = visible[_cat];
    final keeper = identical(cat, widget.keeperCategory);
    final rows = _rank(
      keeper ? widget.keeperStats : widget.stats,
      cat.value,
      tie: cat.tie,
      tieRed: !cat.perMatch && !keeper,
      teamPos: widget.teamPos,
      name: (s) => widget.players[s.playerPhone]?.name ?? '',
    );
    _syncShare(rows);
    return Column(
      children: [
        _CategoryStrip(
          categories: visible,
          selected: _cat,
          onSelect: (i) => setState(() => _cat = i),
        ),
        Expanded(
          child: _king
              ? _KingBoard(
                  key: ValueKey(_cat),
                  category: cat,
                  rows: rows.take(10).toList(),
                  teamById: widget.teamById,
                  players: widget.players,
                  mine: mine,
                )
              : identical(cat, _categories[3])
              ? _DisciplineBoard(
                  key: ValueKey(_cat),
                  stats: widget.stats,
                  teamById: widget.teamById,
                  teamPos: widget.teamPos,
                  players: widget.players,
                  seasonId: widget.seasonId,
                  suspended: _showSuspended ? _suspended : const [],
                  mine: mine,
                  // Cezalılar afişi: girişli herkes (taraftar dahil); misafir
                  // kayıt penceresi.
                  onShareAll: switch (loggedInPosterAccess(context)) {
                    PosterAccess.hidden => null,
                    PosterAccess.signup => () => signupGate(
                      context,
                      kind: GateKind.poster,
                    ),
                    PosterAccess.share => () => _shareSuspended(_suspended),
                  },
                  onShareOne: switch (loggedInPosterAccess(context)) {
                    PosterAccess.hidden => null,
                    PosterAccess.signup => (_) => signupGate(
                      context,
                      kind: GateKind.poster,
                    ),
                    PosterAccess.share => (r) => _shareSuspended([r]),
                  },
                )
              : _Board(
                  key: ValueKey(_cat),
                  category: cat,
                  rows: rows,
                  teamById: widget.teamById,
                  players: widget.players,
                  mine: mine,
                ),
        ),
      ],
    );
  }
}

/// Kategori şeridi: turnuva sekmeleriyle aynı düzen (koyu nötr zemin, adlar
/// yazılı, seçili beyaz + turnuva renginde alt çizgi), üst sekmeyle tek parça
/// görünür. Adın solunda küçük 3B ikon: asist oku ve yıldız turnuva renginde,
/// top ve kartlar kendi renginde; seçili olmayanlar soluk. Sığmazsa kayar.
class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({
    required this.categories,
    required this.selected,
    required this.onSelect,
  });

  final List<_Category> categories;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final accent = _accent;
    return AppUnderlineTabs(
      labels: [for (final c in categories) c.label],
      selected: selected,
      onSelect: onSelect,
      accent: accent,
      fontSize: 14,
      height: 44,
      indicatorHeight: 2,
      tabPadding: 8,
      leadingSize: 20,
      leading: (i, _) => switch (categories[i].art) {
        final a? => Icon3D(a, size: 20, tint: accent),
        null => Icon(categories[i].icon, size: 20, color: accent),
      },
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    super.key,
    required this.category,
    required this.rows,
    required this.teamById,
    required this.players,
    required this.mine,
  });

  final _Category category;
  final List<_Ranked> rows;
  final Map<String, Team> teamById;
  final Map<String, _PlayerLite> players;

  /// Giriş yapan futbolcunun istatistik anahtarları (id / telefon).
  final Set<String> mine;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(category.icon, size: 48, color: Colors.white24),
            const SizedBox(height: 10),
            Text(
              'Henüz ${category.label.toLowerCase()} kaydı yok.',
              style: const TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }
    final leader = rows.first;
    final top = leader.value;
    return ListView(
      padding: const EdgeInsets.only(top: 14, bottom: 120),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kAppListSidePad),
          child: _LeaderCard(
            row: leader,
            category: category,
            team: teamById[leader.stats.teamId],
            player: players[leader.stats.playerPhone],
          ),
        ),
        const SizedBox(height: 8),
        for (final r in rows.skip(1))
          Padding(
            padding: EdgeInsets.zero,
            child: _RankRow(
              row: r,
              category: category,
              ratio: top <= 0 ? 0 : r.value / top,
              team: teamById[r.stats.teamId],
              player: players[r.stats.playerPhone],
              isMe: mine.contains(r.stats.playerPhone),
            ),
          ),
      ],
    );
  }
}

/// Lider kartı: takım renginden koyu zemine geçiş, sağda oyuncunun silik
/// fotoğrafı (avatarla aynı dosya, ek indirme yok), solda yuvarlak profil.
class _LeaderCard extends StatelessWidget {
  const _LeaderCard({
    required this.row,
    required this.category,
    required this.team,
    required this.player,
  });

  final _Ranked row;
  final _Category category;
  final Team? team;
  final _PlayerLite? player;

  static Color get _dark => AppStyle.c(0xFF0F172A);

  @override
  Widget build(BuildContext context) {
    final name = (player?.name ?? '').isEmpty ? 'Oyuncu' : player!.name;
    final photo = player?.photoUrl ?? '';
    final color = _teamColor(team);
    final s = row.stats;
    final avg = category.perMatch
        ? _perMatch(row.value, s.matchesPlayed)
        : null;
    return GestureDetector(
      onTap: () => showPlayerCard(context, playerKey: s.playerPhone),
      child: Container(
        // En az 156: takım satırı da olunca içerik taşmasın, kart uzasın.
        constraints: const BoxConstraints(minHeight: 156),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: AppStyle.r(22),
          color: _dark,
          boxShadow: const [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (photo.isNotEmpty)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 190,
                child: WebSafeImage(
                  url: photo,
                  width: 190,
                  height: 156,
                  fit: BoxFit.cover,
                ),
              ),
            // Takım rengi soldan gelir, fotoğrafın üstünü örterek silikleştirir.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      color,
                      Color.lerp(color, _dark, 0.55)!,
                      Color.lerp(
                        color,
                        _dark,
                        0.7,
                      )!.withValues(alpha: photo.isEmpty ? 1 : 0.55),
                    ],
                    stops: const [0.0, 0.5, 1.0],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.15),
                      Colors.black.withValues(alpha: 0.35),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: _gold,
                    ),
                    child: _PlayerAvatar(name: name, photoUrl: photo, size: 72),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '♛ ${category.crown}',
                          style: const TextStyle(
                            color: _gold,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (team != null)
                          Row(
                            children: [
                              _MiniTeamLogo(
                                logoUrl: team!.logoUrl,
                                fallbackText: team!.name,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  team!.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              '${row.value}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 40,
                                height: 1,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              category.unit,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            '${s.matchesPlayed} maç',
                            if (avg != null) '$avg maç başı',
                            if (category.detail != null) category.detail!(s),
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Liste satırı: sıra, avatar, ad + lidere göre takım renginde çubuk, değer
/// ve maç başı ortalama. Giriş yapan futbolcunun satırı vurgulanır.
class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.row,
    required this.category,
    required this.ratio,
    required this.team,
    required this.player,
    required this.isMe,
  });

  final _Ranked row;
  final _Category category;
  final double ratio;
  final Team? team;
  final _PlayerLite? player;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final name = (player?.name ?? '').isEmpty ? 'Oyuncu' : player!.name;
    final s = row.stats;
    final color = _teamColor(team);
    final sub =
        category.detail?.call(s) ??
        (category.perMatch
            ? (_perMatch(row.value, s.matchesPlayed) ?? '-')
            : null);
    return Material(
      color: isMe ? _accent.withValues(alpha: 0.10) : Colors.transparent,
      child: InkWell(
        onTap: () => showPlayerCard(context, playerKey: s.playerPhone),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: kAppListSidePad,
            vertical: 9,
          ),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: kAppListDivider)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${row.rank}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _PlayerAvatar(
                name: name,
                photoUrl: player?.photoUrl ?? '',
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (team != null) ...[
                          _MiniTeamLogo(
                            logoUrl: team!.logoUrl,
                            fallbackText: team!.name,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: AppStyle.r(3),
                      child: Stack(
                        children: [
                          Container(
                            height: 5,
                            color: Colors.white.withValues(alpha: 0.07),
                          ),
                          FractionallySizedBox(
                            widthFactor: ratio.clamp(0.04, 1.0),
                            child: Container(
                              height: 5,
                              color: Color.lerp(color, Colors.white, 0.15),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${row.value}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      height: 1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (sub != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      category.detail != null ? sub : '$sub/maç',
                      style: const TextStyle(color: _muted, fontSize: 10.5),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Oyuncu fotoğrafı; yoksa baş harfler.
class _PlayerAvatar extends StatelessWidget {
  const _PlayerAvatar({
    required this.name,
    required this.photoUrl,
    required this.size,
  });

  final String name;
  final String photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first)
        .join()
        .trUpper;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFF064E3B),
      ),
      child: photoUrl.isNotEmpty
          ? WebSafeImage(
              url: photoUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              isCircle: true,
              fallbackIconSize: size * 0.4,
            )
          : Text(
              initials,
              style: TextStyle(
                color: AppAccent.light,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gol / Asist krallığı (E tasarımı): ilk 3 profil fotoğraflı şeritlerde,
// lider yeşil zeminde; 4-10 sade satırlar. Paylaşım afişleriyle aynı dil.
// ---------------------------------------------------------------------------

Color get _ink => AppStyle.c(0xFF0B1220);

TextStyle _kCond(
  double size, {
  Color color = Colors.white,
  FontWeight w = FontWeight.w800,
}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  color: color,
  fontWeight: w,
  height: 1,
  // Keskin: dar rakam ve adlar eğik.
  fontStyle: KeskinBox.on ? FontStyle.italic : FontStyle.normal,
);

/// Ad ince, soyad kalın büyük harf: "Ali Cansun BEGEÇARSLAN".
Widget _kName(
  String name,
  double size, {
  Color first = const Color(0xFFCBD5E1),
  Color last = Colors.white,
}) {
  final w = name.trim().split(RegExp(r'\s+'));
  final head = w.length < 2 ? '' : '${w.sublist(0, w.length - 1).join(' ')} ';
  return Text.rich(
    TextSpan(
      children: [
        if (head.isNotEmpty)
          TextSpan(
            text: head,
            style: _kCond(size, color: first, w: FontWeight.w600),
          ),
        TextSpan(
          text: w.last.trUpper,
          style: _kCond(size, color: last, w: FontWeight.w900),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

/// Üstü yuvarlak kesik oyuncu fotoğrafı; yoksa baş harfler.
class _KingPhoto extends StatelessWidget {
  const _KingPhoto({
    required this.name,
    required this.photoUrl,
    required this.width,
    required this.height,
    required this.fill,
    required this.textColor,
  });

  final String name;
  final String photoUrl;
  final double width;
  final double height;
  final Color fill;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first)
        .join()
        .trUpper;
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(width / 2)),
      child: Container(
        width: width,
        height: height,
        color: fill,
        alignment: Alignment.center,
        child: photoUrl.isNotEmpty
            ? WebSafeImage(
                url: photoUrl,
                width: width,
                height: height,
                fit: BoxFit.cover,
                fallbackIconSize: width * 0.4,
              )
            : Text(initials, style: _kCond(width * 0.36, color: textColor)),
      ),
    );
  }
}

class _KingBoard extends StatelessWidget {
  const _KingBoard({
    super.key,
    required this.category,
    required this.rows,
    required this.teamById,
    required this.players,
    required this.mine,
  });

  final _Category category;
  final List<_Ranked> rows;
  final Map<String, Team> teamById;
  final Map<String, _PlayerLite> players;
  final Set<String> mine;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(category.icon, size: 48, color: Colors.white24),
            const SizedBox(height: 10),
            Text(
              'Henüz ${category.label.toLowerCase()} kaydı yok.',
              style: const TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }
    String nameOf(_Ranked r) {
      final n = players[r.stats.playerPhone]?.name ?? '';
      return n.isEmpty ? 'Oyuncu' : n;
    }

    return ListView(
      // Dekupe kartın üstünden taşar: ilk 3 kart arasında biraz daha boşluk.
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 120),
      children: [
        for (var i = 0; i < rows.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i < 2 ? 18 : (i < 3 ? 10 : 6)),
            child: i < 3
                ? _KingTopCard(
                    row: rows[i],
                    leader: i == 0,
                    name: nameOf(rows[i]),
                    photoUrl:
                        players[rows[i].stats.playerPhone]?.photoUrl ?? '',
                    team: teamById[rows[i].stats.teamId],
                    category: category,
                    isMe: mine.contains(rows[i].stats.playerPhone),
                  )
                : _KingListRow(
                    row: rows[i],
                    name: nameOf(rows[i]),
                    photoUrl:
                        players[rows[i].stats.playerPhone]?.photoUrl ?? '',
                    team: teamById[rows[i].stats.teamId],
                    isMe: mine.contains(rows[i].stats.playerPhone),
                  ),
          ),
      ],
    );
  }
}

/// İlk 3: fotoğraf, ad, takım ve değer kutusu. Lider yeşil zeminde, taçlı.
class _KingTopCard extends StatelessWidget {
  const _KingTopCard({
    required this.row,
    required this.leader,
    required this.name,
    required this.photoUrl,
    required this.team,
    required this.category,
    required this.isMe,
  });

  final _Ranked row;
  final bool leader;
  final String name;
  final String photoUrl;
  final Team? team;
  final _Category category;
  final bool isMe;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => showPlayerCard(context, playerKey: row.stats.playerPhone),
    child: _CutoutOr(
      photoUrl: photoUrl,
      fallback: _body(null),
      builder: (cut) {
        final h = leader ? 104.0 : 80.0;
        // Dekupe: arka plansız, kartın üstünden taşar; arma yok (ad altında
        // takım logosu + adı zaten var).
        return Stack(
          clipBehavior: Clip.none,
          children: [
            _body(cut),
            Positioned(
              left: leader ? 0 : 20,
              bottom: 0,
              width: leader ? 92 : 74,
              height: h + (leader ? 22 : 16),
              child: IgnorePointer(
                child: Image.network(
                  cut,
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  /// Kart; [cut] doluysa fotoğraf yuvası boş kalır (dekupe üstte çizilir).
  Widget _body(String? cut) {
    final h = leader ? 104.0 : 80.0;
    const ink = Colors.white;
    final played = row.stats.matchesPlayed;
    final accent = _accent;
    // Koyu kart; liderde fotoğrafın arkasında turnuva renginde ışıma.
    // Keskin: sağ üst köşe kesik.
    final keskin = KeskinBox.on;
    Widget frame(Widget c) =>
        keskin ? ClipPath(clipper: const CutCornerClipper(16), child: c) : c;
    return frame(
      Container(
        height: h,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: AppStyle.r(14),
          gradient: leader
              ? RadialGradient(
                  center: const Alignment(-0.64, 0.4),
                  radius: 2.9,
                  colors: [
                    accent.withValues(alpha: 0.55),
                    accent.withValues(alpha: 0.12),
                    _ink,
                  ],
                  stops: const [0, 0.38, 0.70],
                )
              : null,
          color: leader ? null : AppStyle.c(0xFF0F172A),
          border: Border.all(
            color: leader || isMe
                ? accent.withValues(alpha: leader ? 0.45 : 1)
                : accent.withValues(alpha: 0.30),
            width: isMe && !leader ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: leader ? 92 : 96,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!leader)
                    Padding(
                      padding: EdgeInsets.only(right: 4, bottom: h * 0.36),
                      child: Text(
                        '${row.rank}',
                        style: _kCond(18, color: _muted, w: FontWeight.w800),
                      ),
                    ),
                  if (cut != null)
                    SizedBox(width: leader ? 74 : 60)
                  else
                    Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (leader)
                          Icon(
                            Icons.workspace_premium_rounded,
                            color: accent,
                            size: 22,
                          ),
                        _KingPhoto(
                          name: name,
                          photoUrl: photoUrl,
                          width: leader ? 74 : 60,
                          height: leader ? 76 : 70,
                          fill: leader
                              ? Colors.white.withValues(alpha: 0.10)
                              : AppStyle.c(0xFF334155),
                          textColor: Colors.white70,
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (leader)
                    Text(
                      category.crown,
                      style: _kCond(12, color: accent, w: FontWeight.w800),
                    ),
                  if (leader) const SizedBox(height: 3),
                  _kName(
                    name,
                    leader ? 22 : 20,
                    first: const Color(0xFFCBD5E1),
                    last: ink,
                  ),
                  const SizedBox(height: 4),
                  if (team != null)
                    Row(
                      children: [
                        _MiniTeamLogo(
                          logoUrl: team!.logoUrl,
                          fallbackText: team!.name,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            team!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (leader)
              Container(
                width: 80,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: accent.withValues(alpha: 0.35)),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${row.value}',
                      style: _kCond(44, color: accent, w: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      category.unit.trUpper,
                      style: _kCond(11, color: accent, w: FontWeight.w700),
                    ),
                    if (played > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '$played maçta',
                        style: const TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else
              Container(
                width: 64,
                margin: const EdgeInsets.fromLTRB(4, 8, 10, 8),
                alignment: Alignment.center,
                // Keskin: değer kutusu eğik.
                transform: keskin ? Matrix4.skewX(-0.2) : null,
                transformAlignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: AppStyle.r(10),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${row.value}',
                      style: _kCond(30, color: accent, w: FontWeight.w900),
                    ),
                    if (played > 0) ...[
                      const SizedBox(height: 3),
                      Text(
                        '$played maçta',
                        style: TextStyle(
                          color: accent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 4-10: sıra, takım logosu, ad ve yeşil çerçeveli değer.
class _KingListRow extends StatelessWidget {
  const _KingListRow({
    required this.row,
    required this.name,
    required this.photoUrl,
    required this.team,
    required this.isMe,
  });

  final _Ranked row;
  final String name;
  final String photoUrl;
  final Team? team;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Material(
              color: isMe
                  ? Color.lerp(_card, _accent, 0.14)
                  : _card.withValues(alpha: 0.75),
              borderRadius: AppStyle.r(8),
              child: InkWell(
                borderRadius: AppStyle.r(8),
                onTap: () =>
                    showPlayerCard(context, playerKey: row.stats.playerPhone),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        child: Text(
                          '${row.rank}',
                          style: _kCond(16, color: _muted, w: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Dekupe varsa küçük oyuncu görseli, yoksa takım logosu.
                      _CutoutOr(
                        photoUrl: photoUrl,
                        fallback: _MiniTeamLogo(
                          logoUrl: team?.logoUrl ?? '',
                          fallbackText: team?.name ?? '',
                          size: 24,
                        ),
                        builder: (cut) => SizedBox(
                          width: 30,
                          height: 44,
                          child: Image.network(
                            cut,
                            fit: BoxFit.contain,
                            alignment: Alignment.bottomCenter,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _kName(name, 18),
                            if (team != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                team!.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  height: 1,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            width: 56,
            alignment: Alignment.center,
            // Keskin: değer kutusu eğik.
            transform: KeskinBox.on ? Matrix4.skewX(-0.2) : null,
            transformAlignment: Alignment.center,
            decoration: BoxDecoration(
              color: _card,
              borderRadius: AppStyle.r(8),
              border: Border.all(color: _accent.withValues(alpha: 0.45)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${row.value}',
                  style: _kCond(22, color: _accent, w: FontWeight.w900),
                ),
                if (row.stats.matchesPlayed > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${row.stats.matchesPlayed} maçta',
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Kartlar (B tasarımı): üstte toplam sarı/kırmızı, takımlar en çok karttan
// aza çubuklu satırlarda; takıma dokununca oyuncuların kartları alt sayfada.
// ---------------------------------------------------------------------------

const _yellow = Color(0xFFFACC15);
const _red = Color(0xFFEF4444);

class _TeamCards {
  _TeamCards(this.teamId);
  final String teamId;
  int yellow = 0;
  int red = 0;
  final List<PlayerStats> players = [];
  int get total => yellow + red;
}

/// Disiplin (eski Kartlar + Cezalı): üstte özet kutular, sonra süren
/// cezalılar, sonra takımların kart sıralaması. Cezalıya dokununca afiş ve
/// kaçırdığı / oynayamayacağı maçlar; takıma dokununca oyuncuların kartları.
class _DisciplineBoard extends StatelessWidget {
  const _DisciplineBoard({
    super.key,
    required this.stats,
    required this.teamById,
    required this.teamPos,
    required this.players,
    required this.seasonId,
    required this.suspended,
    required this.mine,
    this.onShareAll,
    this.onShareOne,
  });

  final List<PlayerStats> stats;
  final Map<String, Team> teamById;
  final Map<String, int> teamPos;
  final Map<String, _PlayerLite> players;
  final String seasonId;

  /// Süren cezası olanlar (ayar kapalıysa boş: bölüm görünmez).
  final List<_Suspended> suspended;
  final Set<String> mine;

  /// Cezalı afişi: liste ve tekli (yetkisizde null).
  final VoidCallback? onShareAll;
  final void Function(_Suspended)? onShareOne;

  @override
  Widget build(BuildContext context) {
    final byTeam = <String, _TeamCards>{};
    for (final s in stats) {
      if (s.yellowCards + s.redCards <= 0) continue;
      final t = byTeam.putIfAbsent(s.teamId, () => _TeamCards(s.teamId));
      t.yellow += s.yellowCards;
      t.red += s.redCards;
      t.players.add(s);
    }
    // En çok kart üstte; eşitlikte kırmızısı çok olan, sonra puan sırası.
    final teams = byTeam.values.toList()
      ..sort((a, b) {
        final c = b.total.compareTo(a.total);
        if (c != 0) return c;
        if (a.red != b.red) return b.red.compareTo(a.red);
        return (teamPos[a.teamId] ?? 999).compareTo(teamPos[b.teamId] ?? 999);
      });
    if (teams.isEmpty && suspended.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon3D(Icon3DKind.cards, size: 52),
            SizedBox(height: 10),
            Text(
              'Henüz kart kaydı yok.',
              style: TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }
    PhotoCutouts.ensureLoaded();
    final totalY = teams.fold<int>(0, (a, t) => a + t.yellow);
    final totalR = teams.fold<int>(0, (a, t) => a + t.red);
    final suspendedIds = {for (final r in suspended) r.penalty.playerId};
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 120),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: _CardTotal(
                  art: Icon3DKind.yellowCard,
                  color: _yellow,
                  value: totalY,
                  label: 'sarı kart',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CardTotal(
                  art: Icon3DKind.redCard,
                  color: _redSoft,
                  value: totalR,
                  label: 'kırmızı kart',
                ),
              ),
              if (suspended.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _CardTotal(
                    art: Icon3DKind.ban,
                    color: _redSoft,
                    value: suspended.length,
                    label: 'şu an cezalı',
                  ),
                ),
              ],
            ],
          ),
        ),
        if (suspended.isNotEmpty) ...[
          _SectionHeader(
            title: 'CEZALILAR · ${suspended.length}',
            color: _redSoft,
            action: onShareAll == null
                ? null
                : (suspended.length == 1 ? 'Afiş' : 'Liste Afişi'),
            onAction: onShareAll,
          ),
          for (var i = 0; i < suspended.length; i++)
            _SuspendedRow(
              row: suspended[i],
              team: teamById[suspended[i].teamId],
              isMe: mine.contains(suspended[i].penalty.playerId),
              last: i == suspended.length - 1,
              onTap: () => _showSuspendedSheet(
                context,
                row: suspended[i],
                team: teamById[suspended[i].teamId],
                teamById: teamById,
                seasonId: seasonId,
                onShare: onShareOne == null
                    ? null
                    : () => onShareOne!(suspended[i]),
              ),
            ),
        ],
        if (teams.isNotEmpty) ...[
          const _SectionHeader(title: 'TAKIM KARTLARI', color: _yellow),
          for (var i = 0; i < teams.length; i++)
            _TeamCardsRow(
              rank:
                  i > 0 &&
                      teams[i - 1].total == teams[i].total &&
                      teams[i - 1].red == teams[i].red
                  ? null
                  : i + 1,
              data: teams[i],
              team: teamById[teams[i].teamId],
              last: i == teams.length - 1,
              onTap: () => _showTeamCards(
                context,
                data: teams[i],
                team: teamById[teams[i].teamId],
                teamById: teamById,
                players: players,
                seasonId: seasonId,
                suspendedIds: suspendedIds,
              ),
            ),
        ],
      ],
    );
  }
}

const _line = BorderSide(color: Color(0xFF2A3446));
const _redSoft = Color(0xFFF87171);

/// Bölüm başlığı (CEZALILAR · 4 / TAKIM KARTLARI); sağda isteğe bağlı eylem.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.color,
    this.action,
    this.onAction,
  });

  final String title;
  final Color color;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: _kCond(14, color: color).copyWith(letterSpacing: 1.2),
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: _accent,
                visualDensity: VisualDensity.compact,
              ),
              child: Text(
                '$action ›',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CardTotal extends StatelessWidget {
  const _CardTotal({
    required this.art,
    required this.color,
    required this.value,
    required this.label,
  });

  final Icon3DKind art;
  final Color color;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: AppStyle.r(12),
        border: Border.all(color: const Color(0xFF2A3446)),
      ),
      child: Row(
        children: [
          Icon3D(art, size: 26),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: _kCond(24, color: color, w: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Oyuncu görseli: dekupe varsa arka plansız (satırdan biraz taşar), yoksa
/// yuvarlak fotoğraf / baş harfler.
class _PlayerCutout extends StatelessWidget {
  const _PlayerCutout({
    required this.name,
    required this.photoUrl,
    required this.size,
  });

  final String name;
  final String photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final round = _PlayerAvatar(name: name, photoUrl: photoUrl, size: size);
    return _CutoutOr(
      photoUrl: photoUrl,
      fallback: round,
      builder: (cut) => SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -size * .12,
              right: -size * .12,
              bottom: 0,
              height: size * 1.28,
              child: Image.network(
                cut,
                fit: BoxFit.contain,
                alignment: Alignment.bottomCenter,
                errorBuilder: (_, _, _) => round,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dekupe eşleşmesi varsa [builder], yoksa [fallback].
class _CutoutOr extends StatelessWidget {
  const _CutoutOr({
    required this.photoUrl,
    required this.fallback,
    required this.builder,
  });

  final String photoUrl;
  final Widget fallback;
  final Widget Function(String cutoutUrl) builder;

  @override
  Widget build(BuildContext context) {
    final photo = photoUrl.trim();
    if (photo.isEmpty) return fallback;
    PhotoCutouts.ensureLoaded();
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: PhotoCutouts.map,
      builder: (context, cutouts, _) {
        final cut = PhotoCutouts.visible(context) ? cutouts[photo] : null;
        if (cut == null || cut.isEmpty) return fallback;
        return builder(cut);
      },
    );
  }
}

class _TeamCardsRow extends StatelessWidget {
  const _TeamCardsRow({
    required this.rank,
    required this.data,
    required this.team,
    required this.last,
    required this.onTap,
  });

  /// Eşitlikte üstteki sırayı paylaşan satırda null (boş).
  final int? rank;
  final _TeamCards data;
  final Team? team;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        decoration: BoxDecoration(
          border: Border(top: _line, bottom: last ? _line : BorderSide.none),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(
                rank == null ? '' : '$rank',
                style: _kCond(15, color: _muted, w: FontWeight.w800),
              ),
            ),
            _MiniTeamLogo(
              logoUrl: team?.logoUrl ?? '',
              fallbackText: team?.name ?? '',
              size: 30,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    team?.name ?? 'Takım',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${data.yellow} sarı · ${data.red} kırmızı · '
                    '${data.players.length} oyuncu',
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Text('${data.total}', style: _kCond(22, w: FontWeight.w900)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF64748B)),
          ],
        ),
      ),
    );
  }
}

/// Takımdaki bir kart olayı (alt sayfadaki satır).
class _CardEvent {
  const _CardEvent({
    required this.playerId,
    required this.red,
    required this.text,
    required this.sort,
  });
  final String playerId;
  final bool red;
  final String text;
  final String sort;
}

/// Takımın kart olayları (sezon|takım); sayfa her açılışta beklemesin.
final Map<String, List<_CardEvent>> _cardEventsCache = {};

Future<List<_CardEvent>> _loadCardEvents(
  String seasonId,
  String teamId,
  Map<String, Team> teamById,
) async {
  final rows = await Supabase.instance.client
      .from('match_events')
      .select(
        'player_id, event_type, minute, added_minute, '
        'matches(week, cup_round, match_date, home_team_id, away_team_id)',
      )
      .eq('season_id', seasonId)
      .eq('team_id', teamId)
      .inFilter('event_type', ['yellow_card', 'red_card']);
  final out = <_CardEvent>[];
  for (final r in rows) {
    final m = (r['matches'] as Map?) ?? const {};
    final week = (m['week'] as num?)?.toInt();
    final round = (m['cup_round'] ?? '').toString().trim();
    final home = (m['home_team_id'] ?? '').toString();
    final away = (m['away_team_id'] ?? '').toString();
    final opp = teamById[home == teamId ? away : home]?.name ?? '';
    final minute = (r['minute'] as num?)?.toInt();
    final added = (r['added_minute'] as num?)?.toInt() ?? 0;
    final date = (m['match_date'] ?? '').toString();
    out.add(
      _CardEvent(
        playerId: (r['player_id'] ?? '').toString(),
        red: r['event_type'] == 'red_card',
        text: [
          if (week != null && week > 0)
            '$week. hafta'
          else if (round.isNotEmpty)
            round,
          if (opp.isNotEmpty) opp,
          if (minute != null && minute > 0)
            added > 0 ? "$minute+$added'" : "$minute'",
        ].join(' · '),
        // Hafta, sonra tarih; aynı maçta dakika sırası.
        sort: [
          '${week ?? 0}'.padLeft(3, '0'),
          date,
          '${minute ?? 0}'.padLeft(3, '0'),
          '$added'.padLeft(2, '0'),
        ].join('|'),
      ),
    );
  }
  out.sort((a, b) => a.sort.compareTo(b.sort));
  return out;
}

void _showTeamCards(
  BuildContext context, {
  required _TeamCards data,
  required Team? team,
  required Map<String, Team> teamById,
  required Map<String, _PlayerLite> players,
  required String seasonId,
  required Set<String> suspendedIds,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppStyle.c(0xFF111A2E),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppStyle.rad(22)),
    ),
    builder: (context) => _TeamCardsSheet(
      data: data,
      team: team,
      teamById: teamById,
      players: players,
      seasonId: seasonId,
      suspendedIds: suspendedIds,
    ),
  );
}

Widget _sheetHandle() => Container(
  width: 40,
  height: 4,
  decoration: BoxDecoration(
    color: AppStyle.c(0xFF334155),
    borderRadius: AppStyle.r(2),
  ),
);

class _TeamCardsSheet extends StatefulWidget {
  const _TeamCardsSheet({
    required this.data,
    required this.team,
    required this.teamById,
    required this.players,
    required this.seasonId,
    required this.suspendedIds,
  });

  final _TeamCards data;
  final Team? team;
  final Map<String, Team> teamById;
  final Map<String, _PlayerLite> players;
  final String seasonId;
  final Set<String> suspendedIds;

  @override
  State<_TeamCardsSheet> createState() => _TeamCardsSheetState();
}

class _TeamCardsSheetState extends State<_TeamCardsSheet> {
  String get _key => '${widget.seasonId}|${widget.data.teamId}';
  late List<_CardEvent>? _events = _cardEventsCache[_key];

  @override
  void initState() {
    super.initState();
    _loadCardEvents(widget.seasonId, widget.data.teamId, widget.teamById)
        .then((e) {
          _cardEventsCache[_key] = e;
          if (mounted) setState(() => _events = e);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    // Kırmızısı çok olan, sonra toplam kartı çok olan üstte.
    final list = [...widget.data.players]
      ..sort((a, b) {
        if (a.redCards != b.redCards) return b.redCards.compareTo(a.redCards);
        return (b.yellowCards + b.redCards).compareTo(
          a.yellowCards + a.redCards,
        );
      });
    final events = _events;
    final d = widget.data;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetHandle(),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _MiniTeamLogo(
                      logoUrl: widget.team?.logoUrl ?? '',
                      fallbackText: widget.team?.name ?? '',
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (widget.team?.name ?? 'Takım').trUpper,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _kCond(22, w: FontWeight.w900),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${d.players.length} oyuncu kart gördü',
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _CardTotal(
                        art: Icon3DKind.cards,
                        color: Colors.white,
                        value: d.total,
                        label: 'toplam kart',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _CardTotal(
                        art: Icon3DKind.yellowCard,
                        color: _yellow,
                        value: d.yellow,
                        label: 'sarı',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _CardTotal(
                        art: Icon3DKind.redCard,
                        color: _redSoft,
                        value: d.red,
                        label: 'kırmızı',
                      ),
                    ),
                  ],
                ),
              ),
              const _SectionHeader(title: 'OYUNCULAR', color: _muted),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final s = list[i];
                    final p = widget.players[s.playerPhone];
                    return _PlayerCardsTile(
                      name: (p?.name ?? '').isEmpty ? 'Oyuncu' : p!.name,
                      photoUrl: p?.photoUrl ?? '',
                      yellow: s.yellowCards,
                      red: s.redCards,
                      suspended: widget.suspendedIds.contains(s.playerPhone),
                      last: i == list.length - 1,
                      // Olaylar gelene dek yalnız kart sayıları görünür.
                      events: events
                          ?.where((e) => e.playerId == s.playerPhone)
                          .toList(),
                      onTap: () =>
                          showPlayerCard(context, playerKey: s.playerPhone),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerCardsTile extends StatelessWidget {
  const _PlayerCardsTile({
    required this.name,
    required this.photoUrl,
    required this.yellow,
    required this.red,
    required this.suspended,
    required this.last,
    required this.events,
    required this.onTap,
  });

  final String name;
  final String photoUrl;
  final int yellow;
  final int red;
  final bool suspended;
  final bool last;
  final List<_CardEvent>? events;
  final VoidCallback onTap;

  Widget _count(Icon3DKind art, int n) => Padding(
    padding: const EdgeInsets.only(left: 10),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon3D(art, size: 18),
        const SizedBox(width: 2),
        Text('$n', style: _kCond(18, w: FontWeight.w900)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ev = events ?? const <_CardEvent>[];
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
        decoration: BoxDecoration(
          border: Border(top: _line, bottom: last ? _line : BorderSide.none),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _PlayerCutout(name: name, photoUrl: photoUrl, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: name,
                      children: [
                        if (suspended)
                          const WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: _Tag('CEZALI'),
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (yellow > 0) _count(Icon3DKind.yellowCard, yellow),
                if (red > 0) _count(Icon3DKind.redCard, red),
              ],
            ),
            for (final e in ev)
              Padding(
                padding: const EdgeInsets.only(top: 5, left: 50),
                child: Row(
                  children: [
                    Icon3D(
                      e.red ? Icon3DKind.redCard : Icon3DKind.yellowCard,
                      size: 14,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.text,
                        style: const TextStyle(color: _muted, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Küçük kırmızı etiket (CEZALI, cezalı, oynamadı…).
class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.color = const Color(0xFFFCA5A5), this.bg});

  final String text;
  final Color color;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg ?? _red.withValues(alpha: .16),
        borderRadius: AppStyle.r(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Cezalı: süren cezası olan oyuncular (bu hafta oynayamaz).
// ---------------------------------------------------------------------------

class _Suspended {
  const _Suspended({
    required this.penalty,
    required this.teamId,
    required this.player,
  });

  final PlayerPenalty penalty;
  final String teamId;
  final _PlayerLite? player;

  String get name => (player?.name ?? '').isEmpty ? 'Oyuncu' : player!.name;
  int get remaining => penalty.remainingMatches ?? penalty.matchCount;
  int get total => penalty.matchCount;

  String get reason => switch (penalty.kind) {
    'red_card' => 'Kırmızı kart',
    'second_yellow' => 'İkinci sarı kart',
    _ => penalty.reason.isNotEmpty ? penalty.reason : 'Disiplin cezası',
  };
}

class _SuspendedRow extends StatelessWidget {
  const _SuspendedRow({
    required this.row,
    required this.team,
    required this.isMe,
    required this.last,
    required this.onTap,
  });

  final _Suspended row;
  final Team? team;
  final bool isMe;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isMe ? _red.withValues(alpha: .10) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(
            border: Border(top: _line, bottom: last ? _line : BorderSide.none),
          ),
          child: Row(
            children: [
              _PlayerCutout(
                name: row.name,
                photoUrl: row.player?.photoUrl ?? '',
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (team != null) ...[
                          _MiniTeamLogo(
                            logoUrl: team!.logoUrl,
                            fallbackText: team!.name,
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            [
                              if (team != null) team!.name,
                              row.reason,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _red.withValues(alpha: .16),
                  borderRadius: AppStyle.r(8),
                  border: Border.all(color: _redSoft.withValues(alpha: .4)),
                ),
                child: Column(
                  children: [
                    Text(
                      '${row.remaining}',
                      style: _kCond(18, color: _redSoft, w: FontWeight.w900),
                    ),
                    const Text(
                      'maç kaldı',
                      style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF64748B)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cezalı penceresindeki maç (fikstürden).
class _MatchLite {
  const _MatchLite({
    required this.id,
    required this.week,
    required this.round,
    required this.date,
    required this.time,
    required this.status,
    required this.homeId,
    required this.awayId,
    required this.homeScore,
    required this.awayScore,
  });

  factory _MatchLite.from(Map<String, dynamic> m) => _MatchLite(
    id: (m['id'] ?? '').toString(),
    week: (m['week'] as num?)?.toInt(),
    round: (m['cup_round'] ?? '').toString().trim(),
    date: DateTime.tryParse((m['match_date'] ?? '').toString()),
    time: (m['match_time'] ?? '').toString().trim(),
    status: (m['status'] ?? '').toString(),
    homeId: (m['home_team_id'] ?? '').toString(),
    awayId: (m['away_team_id'] ?? '').toString(),
    homeScore: (m['home_score'] as num?)?.toInt(),
    awayScore: (m['away_score'] as num?)?.toInt(),
  );

  final String id;
  final int? week;
  final String round;
  final DateTime? date;
  final String time;
  final String status;
  final String homeId;
  final String awayId;
  final int? homeScore;
  final int? awayScore;

  bool get finished => status == 'finished';

  /// Başlama anı (saat yoksa gün başı); tarih yoksa null.
  DateTime? get kickoff {
    final d = date;
    if (d == null) return null;
    final t = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
    return DateTime(
      d.year,
      d.month,
      d.day,
      t == null ? 0 : int.parse(t.group(1)!),
      t == null ? 0 : int.parse(t.group(2)!),
    );
  }

  static int compare(_MatchLite a, _MatchLite b) {
    final ka = a.kickoff, kb = b.kickoff;
    if (ka != null && kb != null && ka != kb) return ka.compareTo(kb);
    if (ka == null && kb != null) return 1;
    if (ka != null && kb == null) return -1;
    return (a.week ?? 0).compareTo(b.week ?? 0);
  }
}

/// Cezanın verildiği maç, kaçırdığı ve oynayamayacağı maçlar.
class _SuspendedInfo {
  const _SuspendedInfo({
    required this.source,
    required this.minute,
    required this.missed,
    required this.upcoming,
  });

  final _MatchLite? source;
  final String? minute;
  final List<_MatchLite> missed;
  final List<_MatchLite> upcoming;
}

final Map<String, _SuspendedInfo> _suspendedInfoCache = {};

/// Ceza her takım maçı bitince bir azalır (matches_serve_penalties): cezanın
/// verildiği maçtan (elle cezada giriliş anından) sonraki biten maçlar
/// kaçırılan, sıradakiler oynanamayacak maçlardır.
Future<_SuspendedInfo> _loadSuspendedInfo(_Suspended r, String seasonId) async {
  final client = Supabase.instance.client;
  final pen = r.penalty;
  final teamId = r.teamId;
  final (rows, penRow, events) = await (
    teamId.isEmpty
        ? Future.value(const <Map<String, dynamic>>[])
        : client
              .from('matches')
              .select(
                'id, week, cup_round, match_date, match_time, status, '
                'home_team_id, away_team_id, home_score, away_score',
              )
              .eq('season_id', seasonId)
              .isFilter('deleted_at', null)
              .or('home_team_id.eq.$teamId,away_team_id.eq.$teamId'),
    client
        .from('player_penalties')
        .select('created_at')
        .eq('id', pen.id)
        .maybeSingle()
        .catchError((_) => null),
    pen.matchId == null
        ? Future.value(const <Map<String, dynamic>>[])
        : client
              .from('match_events')
              .select('event_type, minute, added_minute')
              .eq('match_id', pen.matchId!)
              .eq('player_id', pen.playerId)
              .inFilter('event_type', ['yellow_card', 'red_card'])
              .catchError((_) => <Map<String, dynamic>>[]),
  ).wait;
  final ms = [for (final m in rows) _MatchLite.from(m)]
    ..sort(_MatchLite.compare);
  final srcIdx = pen.matchId == null
      ? -1
      : ms.indexWhere((m) => m.id == pen.matchId);
  final source = srcIdx >= 0 ? ms[srcIdx] : null;
  Iterable<_MatchLite> after;
  if (srcIdx >= 0) {
    after = ms.skip(srcIdx + 1);
  } else {
    final created = DateTime.tryParse(
      (penRow?['created_at'] ?? '').toString(),
    )?.toLocal();
    after = created == null
        ? ms
        : ms.where((m) => m.kickoff == null || m.kickoff!.isAfter(created));
  }
  final served = (r.total - r.remaining).clamp(0, 1000);
  // Kırmızı kart önce; yoksa son sarı kart dakikası.
  String? minute;
  final evs = [...events]
    ..sort((a, b) {
      final ra = a['event_type'] == 'red_card' ? 0 : 1;
      final rb = b['event_type'] == 'red_card' ? 0 : 1;
      if (ra != rb) return ra.compareTo(rb);
      return ((b['minute'] as num?) ?? 0).compareTo((a['minute'] as num?) ?? 0);
    });
  if (evs.isNotEmpty) {
    final m = (evs.first['minute'] as num?)?.toInt();
    final add = (evs.first['added_minute'] as num?)?.toInt() ?? 0;
    if (m != null && m > 0) minute = add > 0 ? "$m+$add'" : "$m'";
  }
  return _SuspendedInfo(
    source: source,
    minute: minute,
    missed: after.where((m) => m.finished).take(served).toList(),
    upcoming: after
        .where((m) => !m.finished && m.status != 'cancelled')
        .take(r.remaining)
        .toList(),
  );
}

void _showSuspendedSheet(
  BuildContext context, {
  required _Suspended row,
  required Team? team,
  required Map<String, Team> teamById,
  required String seasonId,
  required VoidCallback? onShare,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppStyle.c(0xFF111A2E),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppStyle.rad(22)),
    ),
    builder: (context) => _SuspendedSheet(
      row: row,
      team: team,
      teamById: teamById,
      seasonId: seasonId,
      onShare: onShare,
    ),
  );
}

const _trMonths = [
  'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', //
  'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
];
const _trDays = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

class _SuspendedSheet extends StatefulWidget {
  const _SuspendedSheet({
    required this.row,
    required this.team,
    required this.teamById,
    required this.seasonId,
    required this.onShare,
  });

  final _Suspended row;
  final Team? team;
  final Map<String, Team> teamById;
  final String seasonId;
  final VoidCallback? onShare;

  @override
  State<_SuspendedSheet> createState() => _SuspendedSheetState();
}

class _SuspendedSheetState extends State<_SuspendedSheet> {
  late _SuspendedInfo? _info = _suspendedInfoCache[widget.row.penalty.id];

  @override
  void initState() {
    super.initState();
    _loadSuspendedInfo(widget.row, widget.seasonId)
        .then((i) {
          _suspendedInfoCache[widget.row.penalty.id] = i;
          if (mounted) setState(() => _info = i);
        })
        .catchError((_) {
          if (mounted && _info == null) {
            setState(
              () => _info = const _SuspendedInfo(
                source: null,
                minute: null,
                missed: [],
                upcoming: [],
              ),
            );
          }
        });
  }

  String _teamName(String id) => widget.teamById[id]?.name ?? '';

  String _weekLabel(_MatchLite m) => (m.week ?? 0) > 0
      ? '${m.week}. hafta'
      : (m.round.isNotEmpty ? m.round : 'Maç');

  String _dateLabel(_MatchLite m, {bool withDay = false}) {
    final d = m.date;
    if (d == null) return 'tarih yok';
    final s = '${d.day} ${_trMonths[d.month - 1]}';
    return withDay ? '${_trDays[d.weekday - 1]} $s' : s;
  }

  String _matchLine(_MatchLite m) {
    final h = _teamName(m.homeId), a = _teamName(m.awayId);
    if (m.finished && m.homeScore != null && m.awayScore != null) {
      return '$h ${m.homeScore} – ${m.awayScore} $a';
    }
    return '$h – $a';
  }

  Widget _label(String t, {Color color = _muted}) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
    child: Text(
      t,
      style: _kCond(12.5, color: color).copyWith(letterSpacing: 1.2),
    ),
  );

  Widget _matchRow(_MatchLite m, Widget tag, {bool withDay = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: const BoxDecoration(border: Border(top: _line)),
        child: Row(
          children: [
            SizedBox(
              width: 70,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_weekLabel(m), style: _kCond(14)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      _dateLabel(m, withDay: withDay),
                      if (withDay && m.time.isNotEmpty) m.time,
                    ].join(' '),
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _matchLine(m),
                maxLines: 2,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            tag,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final team = widget.team;
    final info = _info;
    final served = (r.total - r.remaining).clamp(0, r.total);
    final photo = r.player?.photoUrl ?? '';
    final bigRound = _PlayerAvatar(name: r.name, photoUrl: photo, size: 76);
    final redCard = r.penalty.kind != 'second_yellow';
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetHandle(),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 14),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          SizedBox(
                            width: 92,
                            height: 100,
                            child: _CutoutOr(
                              photoUrl: photo,
                              fallback: Align(
                                alignment: Alignment.bottomCenter,
                                child: bigRound,
                              ),
                              builder: (cut) => Image.network(
                                cut,
                                fit: BoxFit.contain,
                                alignment: Alignment.bottomCenter,
                                errorBuilder: (_, _, _) => Align(
                                  alignment: Alignment.bottomCenter,
                                  child: bigRound,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _kName(r.name, 26),
                                  const SizedBox(height: 6),
                                  if (team != null)
                                    Row(
                                      children: [
                                        _MiniTeamLogo(
                                          logoUrl: team.logoUrl,
                                          fallbackText: team.name,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            team.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFCBD5E1),
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _red.withValues(alpha: .16),
                                      borderRadius: AppStyle.r(8),
                                      border: Border.all(
                                        color: _redSoft.withValues(alpha: .4),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon3D(
                                          redCard
                                              ? Icon3DKind.redCard
                                              : Icon3DKind.yellowCard,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            '${r.reason} · ${r.total} maçlık ceza',
                                            style: const TextStyle(
                                              color: Color(0xFFFCA5A5),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        color: AppStyle.c(0xFF0F172A),
                        borderRadius: AppStyle.r(12),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'CEZA DURUMU',
                                  style: _kCond(
                                    12.5,
                                    color: _muted,
                                  ).copyWith(letterSpacing: 1.2),
                                ),
                              ),
                              Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: '$served',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const TextSpan(text: ' çekti · '),
                                    TextSpan(
                                      text: '${r.remaining}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: _redSoft,
                                      ),
                                    ),
                                    const TextSpan(text: ' kaldı'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              for (
                                var i = 0;
                                i < r.total.clamp(1, 12);
                                i++
                              ) ...[
                                if (i > 0) const SizedBox(width: 6),
                                Expanded(
                                  child: Container(
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: i < served
                                          ? const Color(0xFFDC2626)
                                          : AppStyle.c(0xFF334155),
                                      borderRadius: AppStyle.r(4),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (info == null)
                      const Padding(
                        padding: EdgeInsets.all(28),
                        child: Center(
                          child: SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else ...[
                      if (info.source != null) ...[
                        _label('CEZANIN VERİLDİĞİ MAÇ'),
                        _matchRow(
                          info.source!,
                          info.minute == null
                              ? const SizedBox.shrink()
                              : _Tag(info.minute!),
                        ),
                      ],
                      if (info.missed.isNotEmpty) ...[
                        _label('KAÇIRDIĞI MAÇLAR · ${info.missed.length}'),
                        for (final m in info.missed)
                          _matchRow(
                            m,
                            _Tag(
                              'oynamadı',
                              color: Color(0xFFCBD5E1),
                              bg: AppStyle.c(0xFF334155),
                            ),
                          ),
                      ],
                      if (info.upcoming.isNotEmpty) ...[
                        _label(
                          'OYNAYAMAYACAĞI MAÇLAR · ${info.upcoming.length}',
                          color: _redSoft,
                        ),
                        for (final m in info.upcoming)
                          _matchRow(m, const _Tag('cezalı'), withDay: true),
                      ],
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                child: Row(
                  children: [
                    if (widget.onShare != null) ...[
                      Expanded(
                        flex: 7,
                        child: SizedBox(
                          height: 48,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _accent,
                              foregroundColor: _ink,
                              shape: RoundedRectangleBorder(
                                borderRadius: AppStyle.r(12),
                              ),
                            ),
                            onPressed: () {
                              Navigator.of(context).pop();
                              widget.onShare!();
                            },
                            icon: const Icon(Icons.ios_share_rounded, size: 18),
                            label: const Text(
                              'Cezalı Afişi',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      flex: 5,
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Color(0xFF475569)),
                            shape: RoundedRectangleBorder(
                              borderRadius: AppStyle.r(12),
                            ),
                          ),
                          onPressed: () => showPlayerCard(
                            context,
                            playerKey: r.penalty.playerId,
                          ),
                          child: const Text(
                            'Oyuncu Kartı',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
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
