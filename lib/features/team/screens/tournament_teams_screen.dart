import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/services/season_category.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_name_band.dart';
import '../club_link_dialog.dart';
import '../sub_teams.dart';

/// Menü › Takımlar: seçili turnuvanın (sezonun) takımları; yıldızla takip,
/// dokununca takım sayfası (kadro + maçlar). Misafire kayıt penceresi.
class TournamentTeamsScreen extends StatefulWidget {
  const TournamentTeamsScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'TournamentTeamsScreen'),
          builder: (_) => TournamentTeamsScreen(leagueId: leagueId),
        ),
      );

  @override
  State<TournamentTeamsScreen> createState() => _TournamentTeamsScreenState();
}

class _Team {
  const _Team(this.id, this.name, this.logo, this.group);
  final String id;
  final String name;
  final String logo;
  final String group;
}

class _Data {
  const _Data(this.seasonId, this.teams, this.groupCount);
  final String seasonId;
  final List<_Team> teams;
  final int groupCount;
}

class _TournamentTeamsScreenState extends State<TournamentTeamsScreen> {
  static const _muted = Color(0xFF94A3B8);

  /// Oturum içi kopya: ekran ikinci açılışta beklemeden gelir.
  static final _cache = <String, _Data>{};

  SupabaseClient get _sb => Supabase.instance.client;

  String get _key => '${widget.leagueId}|${SeasonCategory.of(widget.leagueId)}';

  _Data? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _data = _cache[_key];
    Follows.load();
    _load();
  }

  Future<void> _load() async {
    final key = _key;
    try {
      // Birden çok aktif sezon (yaş kategorisi) varsa seçili kategori.
      final cat = SeasonCategory.of(widget.leagueId);
      final seasons = cat != null
          ? await _sb.from('seasons').select('id').eq('id', cat).limit(1)
          : await _sb
                .from('seasons')
                .select('id')
                .eq('league_id', widget.leagueId)
                .isFilter('deleted_at', null)
                .order('is_active', ascending: false)
                .order('start_date', ascending: false)
                .order('name')
                .limit(1);
      if (seasons.isEmpty) {
        _set(key, const _Data('', [], 0));
        return;
      }
      final seasonId = seasons.first['id'].toString();
      final rows = await _sb
          .from('season_teams')
          .select('team_id, groups(name), teams(id, name, logo_url)')
          .eq('season_id', seasonId);
      String s(Object? v) => (v ?? '').toString().trim();
      final seen = <String>{};
      final teams = <_Team>[];
      for (final r in rows) {
        final t = r['teams'];
        if (t is! Map) continue;
        final id = s(t['id']);
        if (id.isEmpty || !seen.add(id)) continue;
        final g = r['groups'];
        teams.add(
          _Team(
            id,
            s(t['name']),
            s(t['logo_url']),
            g is Map ? s(g['name']) : '',
          ),
        );
      }
      final groups = {for (final t in teams) t.group}..remove('');
      teams.sort((a, b) {
        if (groups.length > 1) {
          final c = a.group.compareTo(b.group);
          if (c != 0) return c;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      // Alt yaş takımları (kapı açıksa; admin her zaman).
      if (mounted && SubTeams.visible(context)) {
        await SubTeams.load(teams.map((t) => t.id));
        // Alt takımların kulüpleri: kulübün bütün alt takımları için.
        final parents = {
          for (final t in teams) ?SubTeams.cachedParent(t.id)?.id,
        }..removeAll(teams.map((t) => t.id));
        if (parents.isNotEmpty) await SubTeams.load(parents);
      }
      _set(key, _Data(seasonId, teams, groups.length));
    } catch (_) {
      if (mounted && _data == null) setState(() => _failed = true);
    }
  }

  void _set(String key, _Data d) {
    _cache[key] = d;
    if (mounted) {
      setState(() {
        _data = d;
        _failed = false;
      });
    }
  }

  /// Kulüp kartı açık olanlar.
  final _expanded = <String>{};

  /// Arama (sağ üst büyüteç).
  bool _searchOpen = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Bağlama yetkilisi: uzun basınca kulüp bağlantısı.
  Future<void> _manage(SubTeam t) async {
    final changed = await showClubLinkDialog(
      context,
      teamId: t.id,
      teamName: t.name,
      seasonId: t.seasonId,
    );
    if (changed && mounted) await _load();
  }

  Widget _groupTitle(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text(
      name.toUpperCase(),
      style: const TextStyle(
        color: _muted,
        fontSize: 12,
        fontWeight: FontWeight.w900,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: _muted, fontSize: 14.5),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final session = AppSession.of(context).value;
    final own = <String>{
      for (final m in session.managedTeams) m.teamId,
      ?session.teamId,
    };
    final Widget body;
    var count = 0;
    if (d == null) {
      body = _failed
          ? _message('Takımlar yüklenemedi. İnternet bağlantını kontrol et.')
          : const Center(child: CircularProgressIndicator());
    } else if (d.teams.isEmpty) {
      body = _message('Bu turnuvada henüz takım yok.');
    } else {
      final groupOf = {for (final t in d.teams) t.id: t.group};
      final current = {for (final t in d.teams) t.id};
      final clubs = ClubGroup.build(
        context,
        teams: [for (final t in d.teams) (t.id, t.name, t.logo)],
        seasonId: d.seasonId,
      );
      count = clubs.length;
      final canManage =
          SubTeams.visible(context) && session.canManageLeague(widget.leagueId);
      final query = _searchOpen ? _search.text : '';
      final children = <Widget>[
        if (_searchOpen)
          TeamSearchField(
            controller: _search,
            onChanged: (_) => setState(() {}),
          ),
      ];
      String? group;
      var shown = 0;
      for (final g in clubs) {
        // Aramada yalnız alt takımı eşleşen kulüp açık gelir.
        final (hit, viaKid) = clubMatches(g, query);
        if (!hit) continue;
        shown++;
        // Tek grupta grup adı yazılmaz. Kulübün grubu: listedeki ilk takımı.
        final gName =
            groupOf[g.club.id] ??
            groupOf[g.kids
                .where((k) => current.contains(k.id))
                .firstOrNull
                ?.id] ??
            '';
        if (d.groupCount > 1 && gName != group) {
          group = gName;
          if (gName.isNotEmpty) children.add(_groupTitle(gName));
        }
        children.add(
          ClubCard(
            club: g.club,
            kids: g.kids,
            current: current,
            own: own,
            leagueId: widget.leagueId,
            expanded: viaKid || _expanded.contains(g.club.id),
            onManage: canManage ? _manage : null,
            onToggle: () => setState(
              () => _expanded.contains(g.club.id)
                  ? _expanded.remove(g.club.id)
                  : _expanded.add(g.club.id),
            ),
          ),
        );
      }
      if (shown == 0 && query.trim().isNotEmpty) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Aramaya uyan takım yok.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _muted, fontSize: 14.5),
            ),
          ),
        );
      }
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          children: children,
        ),
      );
    }
    // Geri (bant ← / telefon): önce açık alt takım listesi, sonra arama kapanır.
    return PopScope(
      canPop: _expanded.isEmpty && !_searchOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_expanded.isNotEmpty) {
            _expanded.clear();
          } else {
            _searchOpen = false;
            _search.clear();
          }
        });
      },
      child: AdminPageScaffold(
        title: count == 0 ? 'Takımlar' : 'Takımlar ($count)',
        // Arama: bandın sağında büyüteç.
        bandTrailing: BandIconButton(
          icon: _searchOpen ? Icons.close_rounded : Icons.search_rounded,
          size: 34,
          tooltip: _searchOpen ? 'Aramayı kapat' : 'Takım ara',
          onTap: () => setState(() {
            _searchOpen = !_searchOpen;
            if (!_searchOpen) _search.clear();
          }),
        ),
        body: body,
      ),
    );
  }
}
