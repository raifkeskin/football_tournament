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
import '../../share/poster_background.dart';
import '../../share/poster_share.dart';
import '../../share/suspended_poster.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/services/app_accent.dart';

/// Bir sezonun oyuncu istatistikleri (gol, asist, maçın oyuncusu, kartlar).
/// Başlık çubuğu yok; Turnuva Sayfası'nın İstatistik sekmesinde gösterilir.
class StatsView extends StatefulWidget {
  const StatsView({
    super.key,
    required this.seasonId,
    this.groupId,
    this.leagueId,
    this.shareAction,
  });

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

  @override
  void initState() {
    super.initState();
    _teamPos = _teamPosCache[widget.seasonId] ?? const {};
    _loadTeamPos();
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
  /// bir an kaybolup geri gelmesin).
  static final Map<String, _PlayerLite> _playersKnown = {};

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
      final rows = [
        if (byId.isNotEmpty)
          ...await client
              .from('players')
              .select('id, name, surname, photo_url')
              .inFilter('id', byId),
      ];
      final out = <String, _PlayerLite>{};
      for (final r in rows) {
        final p = _PlayerLite(
          name: [
            (r['name'] ?? '').toString().trim(),
            (r['surname'] ?? '').toString().trim(),
          ].where((e) => e.isNotEmpty).join(' '),
          photoUrl: (r['photo_url'] ?? '').toString().trim(),
        );
        final key = (r['id'] ?? '').toString().trim();
        if (key.isNotEmpty) out[key] = p;
      }
      _playersKnown.addAll(out);
      return out;
    }();
  }

  @override
  Widget build(BuildContext context) {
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

              final ids = stats.map((s) => s.playerPhone).toSet();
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
                    teamById: teamById,
                    teamPos: _teamPos,
                    players: pSnap.data!,
                    seasonId: widget.seasonId,
                    groupId: widget.groupId,
                    groupTeams: _groupTeams,
                    leagueId: widget.leagueId,
                    shareAction: widget.shareAction,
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

Color get _accent => kAdminAccent;

/// Krallık / cezalı afişinde bu cihazda son seçilen tasarım sekmesi.
const _kKingDesignPref = 'king_poster_design';
const _kSuspendedDesignPref = 'suspended_poster_design';
String _suspendedPrefName(bool withPhoto) => withPhoto ? 'foto' : 'sade';
const _card = Color(0xFF1E293B);
const _muted = Color(0xFF94A3B8);
const _gold = Color(0xFFFBBF24);

class _PlayerLite {
  const _PlayerLite({required this.name, required this.photoUrl});
  final String name;
  final String photoUrl;
}

/// Sıralanmış satır: eşit değerdekiler aynı sırayı paylaşır (1, 2, 2, 4).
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
}) {
  final list = all.where((s) => value(s) > 0).toList()
    ..sort((a, b) {
      final c = value(b).compareTo(value(a));
      if (c != 0) return c;
      // Kartlarda eşitlikte kırmızısı çok olan önde.
      if (tieRed && a.redCards != b.redCards) {
        return b.redCards.compareTo(a.redCards);
      }
      // Eşitlikte puan tablosunda üstteki takımın oyuncusu önde.
      final pa = teamPos[a.teamId] ?? 999;
      final pb = teamPos[b.teamId] ?? 999;
      if (pa != pb) return pa.compareTo(pb);
      // Sonra daha az maçta yapan önde.
      return a.matchesPlayed.compareTo(b.matchesPlayed);
    });
  final out = <_Ranked>[];
  for (var i = 0; i < list.length && i < 20; i++) {
    final v = value(list[i]);
    final rank = i > 0 && value(list[i - 1]) == v ? out[i - 1].rank : i + 1;
    out.add(_Ranked(rank, list[i], v));
  }
  return out;
}

/// İstatistik kategorisi: sıralama değeri, birimi ve satırdaki ek bilgi.
class _Category {
  const _Category({
    required this.label,
    required this.unit,
    required this.crown,
    required this.icon,
    required this.value,
    this.perMatch = true,
    this.detail,
  });

  final String label;
  final String unit;

  /// Lider kartındaki unvan (GOL KRALI…).
  final String crown;
  final IconData icon;
  final int Function(PlayerStats) value;

  /// Maç başı ortalama gösterilsin mi (kartlarda anlamsız).
  final bool perMatch;

  /// Değerin altındaki küçük yazı (ör. "2 sarı · 1 kırmızı").
  final String Function(PlayerStats)? detail;
}

final _categories = <_Category>[
  _Category(
    label: 'Gol',
    unit: 'gol',
    crown: 'GOL KRALI',
    icon: Icons.sports_soccer_rounded,
    value: (s) => s.goals,
  ),
  _Category(
    label: 'Asist',
    unit: 'asist',
    crown: 'ASİST KRALI',
    icon: Icons.assistant_rounded,
    value: (s) => s.assists,
  ),
  _Category(
    label: 'Maçın Adamı',
    unit: 'kez',
    crown: 'EN ÇOK MAÇIN ADAMI',
    icon: Icons.star_rounded,
    value: (s) => s.manOfTheMatch,
  ),
  _Category(
    label: 'Kartlar',
    unit: 'kart',
    crown: 'EN ÇOK KART',
    icon: Icons.style_rounded,
    // Kırmızı kart sarıdan ağır sayılır; ekranda toplam kart görünür.
    value: (s) => s.yellowCards + s.redCards,
    perMatch: false,
    detail: (s) => '${s.yellowCards} sarı · ${s.redCards} kırmızı',
  ),
  _Category(
    label: 'Cezalı',
    unit: 'maç',
    crown: 'CEZALI',
    icon: Icons.block_rounded,
    value: (_) => 0,
    perMatch: false,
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
    required this.teamById,
    required this.teamPos,
    required this.players,
    required this.seasonId,
    required this.groupId,
    required this.groupTeams,
    required this.leagueId,
    required this.shareAction,
  });

  final List<PlayerStats> stats;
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
  int _cat = 0;

  /// Gol ve Asist krallık düzeninde (E tasarımı) ve afişle paylaşılır.
  bool get _king => _cat <= 1;

  /// Süren cezası olan oyuncular (Cezalı sekmesi; boşsa sekme yok).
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
    final known = _StatsViewState._playersKnown;
    final missingTeam = ids.where((id) => !teamOf.containsKey(id)).toList();
    final missingName = ids.where((id) => !known.containsKey(id)).toList();
    final client = Supabase.instance.client;
    try {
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
                  .select('id, name, surname, photo_url')
                  .inFilter('id', missingName),
      ).wait;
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
          photoUrl: (r['photo_url'] ?? '').toString().trim(),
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
    final (league, season, groups, savedDesign) = await (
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
        _kKingDesignPref,
        KingDesign.values,
        (d) => d.slug,
        KingDesign.leader,
      ),
    ).wait;
    if (!mounted) return;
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
          ),
      ],
    );
    final slug = cat.label.toLowerCase() == 'gol' ? 'gol' : 'asist';
    // Tasarım pencerede sekme: Lider (fotoğraf seçilir) / Şerit.
    final design = ValueNotifier(savedDesign);
    final photoOn = ValueNotifier(savedDesign == KingDesign.leader);
    void sync() => photoOn.value = design.value == KingDesign.leader;
    design.addListener(sync);
    try {
      await showPosterPreview(
        context: context,
        fileName: '${slug}_kralligi',
        fileNameOf: () => '${slug}_kralligi_${design.value.slug}',
        title: '$title afişi',
        formats: const [PosterFormat.post, PosterFormat.story],
        imageUrls: [
          data.leagueLogo,
          for (final r in data.rows) ...[r.teamLogo, r.photoUrl],
        ].where((u) => u.trim().isNotEmpty).toList(),
        controls: PosterDesignTabs<KingDesign>(
          value: design,
          values: KingDesign.values,
          label: (d) => d.label,
          prefKey: _kKingDesignPref,
          prefName: (d) => d.slug,
        ),
        poster: KingStripPoster(data: data),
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
        const [true, false],
        _suspendedPrefName,
        true,
      ),
    ).wait;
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
    final withPhoto = ValueNotifier(savedPhoto);
    final photoData = dataOf(true);
    final plainData = dataOf(false);
    try {
      await showPosterPreview(
        context: context,
        fileName: rows.length == 1 ? 'ceza_bildirimi' : 'cezalilar_listesi',
        title: rows.length == 1 ? 'Ceza bildirimi' : 'Cezalılar listesi',
        formats: const [PosterFormat.post, PosterFormat.story],
        imageUrls: [
          photoData.leagueLogo,
          for (final r in posterRows) ...[r.teamLogo, r.photoUrl],
        ].where((u) => u.trim().isNotEmpty).toList(),
        controls: PosterDesignTabs<bool>(
          value: withPhoto,
          values: const [true, false],
          label: (v) => v ? 'Fotoğraflı' : 'Fotoğrafsız',
          prefKey: _kSuspendedDesignPref,
          prefName: _suspendedPrefName,
        ),
        poster: ValueListenableBuilder<bool>(
          valueListenable: withPhoto,
          builder: (_, v, _) =>
              SuspendedPoster(data: v ? photoData : plainData),
        ),
      );
    } finally {
      withPhoto.dispose();
    }
  }

  /// Turnuvada hiç maçın adamı seçilmediyse ya da sezonda maçın adamı
  /// tutulmuyorsa o sekme gösterilmez; Cezalı
  /// yalnız süren ceza varken (açılana dek yalnız admine) görünür.
  List<_Category> get _visible {
    final suspended =
        _suspended.isNotEmpty &&
        (AppSettings.suspendedTabEnabled.value ||
            AppSession.of(context).value.isAdmin);
    return [
      for (final c in _categories)
        if (identical(c, _categories[2])
            ? _motm && widget.stats.any((s) => s.manOfTheMatch > 0)
            : identical(c, _categories[4])
            ? suspended
            : true)
          c,
    ];
  }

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
    final rows = _rank(
      widget.stats,
      cat.value,
      tieRed: !cat.perMatch,
      teamPos: widget.teamPos,
    );
    _syncShare(rows);
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final on = i == _cat;
              return GestureDetector(
                onTap: () => setState(() => _cat = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  decoration: BoxDecoration(
                    color: on ? Colors.white : _card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: on
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Text(
                    visible[i].label,
                    style: TextStyle(
                      color: on ? const Color(0xFF0B1220) : _muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              );
            },
          ),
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
              ? _CardsBoard(
                  key: ValueKey(_cat),
                  stats: widget.stats,
                  teamById: widget.teamById,
                  teamPos: widget.teamPos,
                  players: widget.players,
                  seasonId: widget.seasonId,
                )
              : identical(cat, _categories[4])
              ? _SuspendedBoard(
                  key: ValueKey(_cat),
                  rows: _suspended,
                  teamById: widget.teamById,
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

  static const _dark = Color(0xFF0F172A);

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
          borderRadius: BorderRadius.circular(22),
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
                      borderRadius: BorderRadius.circular(3),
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

const _lime = Color(0xFFA3E635);
const _ink = Color(0xFF0B1220);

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
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
      children: [
        for (var i = 0; i < rows.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i < 3 ? 8 : 6),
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
  Widget build(BuildContext context) {
    final h = leader ? 104.0 : 80.0;
    final ink = leader ? _ink : Colors.white;
    return GestureDetector(
      onTap: () => showPlayerCard(context, playerKey: row.stats.playerPhone),
      child: Container(
        height: h,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: leader
              ? const LinearGradient(
                  colors: [Color(0xFF84CC16), _lime, Color(0xFFD9F99D)],
                )
              : null,
          color: leader ? null : _card,
          border: leader
              ? null
              : Border.all(
                  color: isMe ? _accent : const Color(0xFF334155),
                  width: isMe ? 1.5 : 1,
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
                  Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (leader)
                        const Icon(
                          Icons.workspace_premium_rounded,
                          color: _ink,
                          size: 22,
                        ),
                      _KingPhoto(
                        name: name,
                        photoUrl: photoUrl,
                        width: leader ? 74 : 60,
                        height: leader ? 76 : 70,
                        fill: leader
                            ? _ink.withValues(alpha: 0.2)
                            : const Color(0xFF334155),
                        textColor: leader ? _ink : Colors.white70,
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
                      style: _kCond(12, color: _ink, w: FontWeight.w800),
                    ),
                  if (leader) const SizedBox(height: 3),
                  _kName(
                    name,
                    leader ? 22 : 20,
                    first: leader ? _ink : const Color(0xFFCBD5E1),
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
                              color: leader ? _ink : _muted,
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
                width: 76,
                color: _ink,
                alignment: Alignment.center,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${row.value}',
                      style: _kCond(44, color: _lime, w: FontWeight.w900),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      category.unit.trUpper,
                      style: _kCond(11, color: _lime, w: FontWeight.w700),
                    ),
                  ],
                ),
              )
            else
              Container(
                width: 60,
                margin: const EdgeInsets.fromLTRB(4, 10, 10, 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _lime,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${row.value}',
                  style: _kCond(32, color: _ink, w: FontWeight.w900),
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
    required this.team,
    required this.isMe,
  });

  final _Ranked row;
  final String name;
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
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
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
                      _MiniTeamLogo(
                        logoUrl: team?.logoUrl ?? '',
                        fallbackText: team?.name ?? '',
                        size: 24,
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
            width: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _lime),
            ),
            child: Text(
              '${row.value}',
              style: _kCond(22, color: _lime, w: FontWeight.w900),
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

/// Kart rengi küçük dikdörtgen.
Widget _cardGlyph(Color c, {double w = 11, double h = 15}) => Container(
  width: w,
  height: h,
  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
);

class _CardsBoard extends StatelessWidget {
  const _CardsBoard({
    super.key,
    required this.stats,
    required this.teamById,
    required this.teamPos,
    required this.players,
    required this.seasonId,
  });

  final List<PlayerStats> stats;
  final Map<String, Team> teamById;
  final Map<String, int> teamPos;
  final Map<String, _PlayerLite> players;
  final String seasonId;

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
    if (teams.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.style_rounded, size: 48, color: Colors.white24),
            SizedBox(height: 10),
            Text(
              'Henüz kart kaydı yok.',
              style: TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }
    final max = teams.first.total;
    final totalY = teams.fold<int>(0, (a, t) => a + t.yellow);
    final totalR = teams.fold<int>(0, (a, t) => a + t.red);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
      children: [
        Row(
          children: [
            Expanded(
              child: _CardTotal(
                color: _yellow,
                value: totalY,
                label: 'Sarı kart',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _CardTotal(
                color: _red,
                value: totalR,
                label: 'Kırmızı kart',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < teams.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _TeamCardsRow(
              rank:
                  i > 0 &&
                      teams[i - 1].total == teams[i].total &&
                      teams[i - 1].red == teams[i].red
                  ? null
                  : i + 1,
              data: teams[i],
              team: teamById[teams[i].teamId],
              max: max,
              onTap: () => _showTeamCards(
                context,
                data: teams[i],
                team: teamById[teams[i].teamId],
                teamById: teamById,
                players: players,
                seasonId: seasonId,
              ),
            ),
          ),
      ],
    );
  }
}

class _CardTotal extends StatelessWidget {
  const _CardTotal({
    required this.color,
    required this.value,
    required this.label,
  });

  final Color color;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _cardGlyph(color, w: 18, h: 24),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$value',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TeamCardsRow extends StatelessWidget {
  const _TeamCardsRow({
    required this.rank,
    required this.data,
    required this.team,
    required this.max,
    required this.onTap,
  });

  /// Eşitlikte üstteki sırayı paylaşan satırda null (boş).
  final int? rank;
  final _TeamCards data;
  final Team? team;
  final int max;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const indent = 36.0;
    final m = max <= 0 ? 1 : max;
    return Material(
      color: _card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      rank == null ? '' : '$rank',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  _MiniTeamLogo(
                    logoUrl: team?.logoUrl ?? '',
                    fallbackText: team?.name ?? '',
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      team?.name ?? 'Takım',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${data.total} kart',
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: indent),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final w = c.maxWidth - 3;
                    return Row(
                      children: [
                        if (data.yellow > 0)
                          Container(
                            width: w * data.yellow / m,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _yellow,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        if (data.yellow > 0 && data.red > 0)
                          const SizedBox(width: 3),
                        if (data.red > 0)
                          Container(
                            width: w * data.red / m,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _red,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: indent),
                child: Text(
                  '${data.yellow} sarı · ${data.red} kırmızı · '
                  '${data.players.length} oyuncu',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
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
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF111A2E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => _TeamCardsSheet(
      data: data,
      team: team,
      teamById: teamById,
      players: players,
      seasonId: seasonId,
    ),
  );
}

class _TeamCardsSheet extends StatefulWidget {
  const _TeamCardsSheet({
    required this.data,
    required this.team,
    required this.teamById,
    required this.players,
    required this.seasonId,
  });

  final _TeamCards data;
  final Team? team;
  final Map<String, Team> teamById;
  final Map<String, _PlayerLite> players;
  final String seasonId;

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
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF334155),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _MiniTeamLogo(
                    logoUrl: widget.team?.logoUrl ?? '',
                    fallbackText: widget.team?.name ?? '',
                    size: 34,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.team?.name ?? 'Takım',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${widget.data.yellow} sarı · '
                          '${widget.data.red} kırmızı',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final s = list[i];
                    final p = widget.players[s.playerPhone];
                    return _PlayerCardsTile(
                      name: (p?.name ?? '').isEmpty ? 'Oyuncu' : p!.name,
                      photoUrl: p?.photoUrl ?? '',
                      yellow: s.yellowCards,
                      red: s.redCards,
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
    required this.events,
    required this.onTap,
  });

  final String name;
  final String photoUrl;
  final int yellow;
  final int red;
  final List<_CardEvent>? events;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ev = events ?? const <_CardEvent>[];
    return Material(
      color: _card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _PlayerAvatar(name: name, photoUrl: photoUrl, size: 28),
                  const SizedBox(width: 10),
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
                  for (var i = 0; i < yellow; i++) ...[
                    const SizedBox(width: 3),
                    _cardGlyph(_yellow),
                  ],
                  for (var i = 0; i < red; i++) ...[
                    const SizedBox(width: 3),
                    _cardGlyph(_red),
                  ],
                ],
              ),
              for (final e in ev)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 38),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: _cardGlyph(e.red ? _red : _yellow, w: 8, h: 8),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          e.text,
                          style: const TextStyle(color: _muted, fontSize: 12),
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

class _SuspendedBoard extends StatelessWidget {
  const _SuspendedBoard({
    super.key,
    required this.rows,
    required this.teamById,
    required this.mine,
    this.onShareAll,
    this.onShareOne,
  });

  final List<_Suspended> rows;
  final Map<String, Team> teamById;
  final Set<String> mine;

  /// Afiş (şimdilik yalnız admin): tümü ve satır başına tekli.
  final VoidCallback? onShareAll;
  final void Function(_Suspended)? onShareOne;

  @override
  Widget build(BuildContext context) {
    final list = _buildList();
    if (onShareAll == null) return list;
    return Stack(
      children: [
        list,
        Positioned(
          right: 16,
          bottom: 24,
          child: FloatingActionButton.extended(
            heroTag: 'suspended_poster',
            backgroundColor: _red,
            foregroundColor: Colors.white,
            onPressed: onShareAll,
            icon: const Icon(Icons.ios_share_rounded),
            label: Text(rows.length == 1 ? 'Afiş' : 'Liste afişi'),
          ),
        ),
      ],
    );
  }

  Widget _buildList() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _SuspendedRow(
              row: r,
              team: teamById[r.teamId],
              isMe: mine.contains(r.penalty.playerId),
              onShare: onShareOne == null ? null : () => onShareOne!(r),
            ),
          ),
      ],
    );
  }
}

class _SuspendedRow extends StatelessWidget {
  const _SuspendedRow({
    required this.row,
    required this.team,
    required this.isMe,
    this.onShare,
  });

  final _Suspended row;
  final Team? team;
  final bool isMe;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isMe ? Color.lerp(_card, _red, 0.12) : _card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showPlayerCard(context, playerKey: row.penalty.playerId),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isMe ? _red : Colors.white.withValues(alpha: 0.07),
            ),
          ),
          child: Row(
            children: [
              _PlayerAvatar(
                name: row.name,
                photoUrl: row.player?.photoUrl ?? '',
                size: 38,
              ),
              const SizedBox(width: 10),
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
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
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
                              if (row.total > row.remaining)
                                '${row.total} maçlık ceza',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: _red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  row.total > row.remaining
                      ? '${row.remaining} maç kaldı'
                      : '${row.remaining} maç',
                  style: const TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (onShare != null)
                IconButton(
                  tooltip: 'Tekli afiş',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  color: const Color(0xFFFCA5A5),
                  onPressed: onShare,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
