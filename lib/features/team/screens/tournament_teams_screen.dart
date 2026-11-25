import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/services/season_category.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../auth/signup_gate.dart';
import '../sub_teams.dart';
import 'team_squad_screen.dart';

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

  Future<void> _open(_Team t) async {
    final d = _data;
    if (d == null || d.seasonId.isEmpty) return;
    if (await signupGate(context, kind: GateKind.team) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => TeamSquadScreen(
          teamId: t.id,
          tournamentId: d.seasonId,
          teamName: t.name,
          teamLogoUrl: t.logo,
        ),
      ),
    );
  }

  Widget _logo(_Team t) {
    final fallback = Container(
      alignment: Alignment.center,
      color: const Color(0xFF1E293B),
      child: Text(
        t.name.isEmpty ? '?' : t.name.substring(0, 1).toUpperCase(),
        style: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: 40,
        height: 40,
        child: t.logo.isEmpty
            ? fallback
            : WebSafeImage(url: t.logo, fit: BoxFit.cover),
      ),
    );
  }

  /// Alt takımın satırında bağlı olduğu kulüp (ana takımın alt takımları
  /// kartın altındaki açılır listede).
  Widget? _parentLink(String teamId) {
    if (!SubTeams.visible(context)) return null;
    final parent = SubTeams.cachedParent(teamId);
    if (parent == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Kulübü', style: TextStyle(color: _muted, fontSize: 12)),
          SubTeamChip(team: parent, label: parent.name),
        ],
      ),
    );
  }

  /// Alt takım listesi açık olan ana takımlar.
  final _expanded = <String>{};

  Widget _row(_Team t, Set<String> own) {
    final mine = own.contains(t.id);
    final kids = SubTeams.visible(context)
        ? (SubTeams.cachedChildren(t.id) ?? const <SubTeam>[])
        : const <SubTeam>[];
    final open = _expanded.contains(t.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF131D33),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: mine ? AppAccent.light : const Color(0xFF1F2A40),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => _open(t),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    _logo(t),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          ?_parentLink(t.id),
                        ],
                      ),
                    ),
                    // Kendi takımı zaten takipte (bırakılamaz): yıldız yok.
                    if (mine)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'TAKIMIN',
                          style: TextStyle(
                            color: AppAccent.light,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                      )
                    else
                      FollowStar(
                        kind: FollowKind.team,
                        id: t.id,
                        leagueId: widget.leagueId,
                      ),
                    const Icon(Icons.chevron_right_rounded, color: _muted),
                  ],
                ),
              ),
            ),
            if (kids.isNotEmpty) ...[
              SubTeamsToggle(
                kids: kids,
                open: open,
                onTap: () => setState(
                  () => open ? _expanded.remove(t.id) : _expanded.add(t.id),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: open
                    ? SubTeamRows(
                        kids: kids,
                        own: own,
                        leagueId: widget.leagueId,
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _groupTitle(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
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
    if (d == null) {
      body = _failed
          ? _message('Takımlar yüklenemedi. İnternet bağlantını kontrol et.')
          : const Center(child: CircularProgressIndicator());
    } else if (d.teams.isEmpty) {
      body = _message('Bu turnuvada henüz takım yok.');
    } else {
      final children = <Widget>[];
      String? group;
      // Ana takımı da listedeyse alt takım onun açılır listesinde.
      final ids = {for (final t in d.teams) t.id};
      final sub = SubTeams.visible(context);
      for (final t in d.teams) {
        if (sub && ids.contains(SubTeams.cachedParent(t.id)?.id)) continue;
        // Tek grupta grup adı yazılmaz.
        if (d.groupCount > 1 && t.group != group) {
          group = t.group;
          if (group.isNotEmpty) children.add(_groupTitle(group));
        }
        children.add(_row(t, own));
      }
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
          children: children,
        ),
      );
    }
    return AdminPageScaffold(
      title: d == null || d.teams.isEmpty
          ? 'Takımlar'
          : 'Takımlar (${d.teams.length})',
      body: body,
    );
  }
}
