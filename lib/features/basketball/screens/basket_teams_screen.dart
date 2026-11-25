import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/services/season_category.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../auth/signup_gate.dart';
import '../../team/screens/team_squad_screen.dart';
import '../../team/sub_teams.dart';
import '../services/basketball_service.dart';

/// Basketbol › Menü › Takımlar: turnuvanın takımları, galibiyet-mağlubiyet
/// ve son 5 maç; yıldızla takip, dokununca takım sayfası (misafire kayıt
/// penceresi). Futbol ekranından ayrı (birbirini etkilemesin).
class BasketTeamsScreen extends StatefulWidget {
  const BasketTeamsScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'BasketTeamsScreen'),
          builder: (_) => BasketTeamsScreen(leagueId: leagueId),
        ),
      );

  @override
  State<BasketTeamsScreen> createState() => _BasketTeamsScreenState();
}

class _Item {
  const _Item(this.team, this.group, this.row);
  final BasketTeam team;
  final String group;
  final BasketStandingRow? row;
}

class _Data {
  const _Data(this.seasonId, this.items, this.groupCount);
  final String seasonId;
  final List<_Item> items;
  final int groupCount;
}

class _BasketTeamsScreenState extends State<BasketTeamsScreen> {
  static const _muted = Color(0xFF94A3B8);
  static const _win = Color(0xFF22C55E);
  static const _loss = Color(0xFFEF4444);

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
          .select('team_id, group_id, groups(name)')
          .eq('season_id', seasonId);
      String s(Object? v) => (v ?? '').toString().trim();
      final groupOf = <String, String>{};
      final groupName = <String, String>{};
      for (final r in rows) {
        final tid = s(r['team_id']);
        if (tid.isEmpty) continue;
        final gid = s(r['group_id']);
        groupOf[tid] = gid;
        final g = r['groups'];
        if (gid.isNotEmpty && g is Map) groupName[gid] = s(g['name']);
      }
      final groupIds = {...groupOf.values}..remove('');
      final res = await Future.wait(<Future<dynamic>>[
        BasketballService.teams(groupOf.keys),
        for (final g in groupIds)
          BasketballService.standings(seasonId: seasonId, groupId: g),
      ]);
      final teams = res.first as Map<String, BasketTeam>;
      final rec = <String, BasketStandingRow>{
        for (final list in res.skip(1))
          for (final r in list as List<BasketStandingRow>) r.team.id: r,
      };
      final items = [
        for (final e in groupOf.entries)
          if (teams[e.key] case final t?)
            _Item(t, groupName[e.value] ?? '', rec[e.key]),
      ];
      final groups = {for (final i in items) i.group}..remove('');
      items.sort((a, b) {
        if (groups.length > 1) {
          final c = a.group.compareTo(b.group);
          if (c != 0) return c;
        }
        return a.team.name.toLowerCase().compareTo(b.team.name.toLowerCase());
      });
      if (mounted && SubTeams.visible(context)) {
        await SubTeams.load(items.map((i) => i.team.id));
      }
      _set(key, _Data(seasonId, items, groups.length));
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

  Future<void> _open(BasketTeam t) async {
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
          teamLogoUrl: t.logoUrl,
        ),
      ),
    );
  }

  Widget _logo(BasketTeam t) {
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
        child: t.logoUrl.isEmpty
            ? fallback
            : WebSafeImage(url: t.logoUrl, fit: BoxFit.cover),
      ),
    );
  }

  Widget _record(BasketStandingRow? r) {
    if (r == null || r.played == 0) {
      return const Text(
        'Henüz maç yok',
        style: TextStyle(color: _muted, fontSize: 12.5),
      );
    }
    final last = r.form.length > 5 ? r.form.sublist(r.form.length - 5) : r.form;
    return Row(
      children: [
        Text(
          '${r.won}G  ${r.lost}M',
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 10),
        for (final w in last)
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(
              color: w ? _win : _loss,
              shape: BoxShape.circle,
            ),
          ),
      ],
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

  Widget _row(_Item it, Set<String> own) {
    final t = it.team;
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _record(it.row),
                          ?_parentLink(t.id),
                        ],
                      ),
                    ),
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
    } else if (d.items.isEmpty) {
      body = _message('Bu turnuvada henüz takım yok.');
    } else {
      final children = <Widget>[];
      String? group;
      // Ana takımı da listedeyse alt takım onun açılır listesinde.
      final ids = {for (final i in d.items) i.team.id};
      final sub = SubTeams.visible(context);
      for (final it in d.items) {
        if (sub && ids.contains(SubTeams.cachedParent(it.team.id)?.id)) {
          continue;
        }
        // Tek grupta grup adı yazılmaz.
        if (d.groupCount > 1 && it.group != group) {
          group = it.group;
          if (group.isNotEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                child: Text(
                  group.toUpperCase(),
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            );
          }
        }
        children.add(_row(it, own));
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
      title: d == null || d.items.isEmpty
          ? 'Takımlar'
          : 'Takımlar (${d.items.length})',
      body: body,
    );
  }
}
