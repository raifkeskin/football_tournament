import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/services/season_category.dart';
import '../../../core/widgets/admin_page.dart';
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
        final parents = {
          for (final i in items) ?SubTeams.cachedParent(i.team.id)?.id,
        }..removeAll(items.map((i) => i.team.id));
        if (parents.isNotEmpty) await SubTeams.load(parents);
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

  /// Kulüp kartı açık olanlar.
  final _expanded = <String>{};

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
    } else if (d.items.isEmpty) {
      body = _message('Bu turnuvada henüz takım yok.');
    } else {
      final groupOf = {for (final i in d.items) i.team.id: i.group};
      final rowOf = {for (final i in d.items) i.team.id: i.row};
      final current = {for (final i in d.items) i.team.id};
      final clubs = ClubGroup.build(
        context,
        teams: [
          for (final i in d.items) (i.team.id, i.team.name, i.team.logoUrl),
        ],
        seasonId: d.seasonId,
      );
      count = clubs.length;
      final children = <Widget>[];
      String? group;
      for (final g in clubs) {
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
          if (gName.isNotEmpty) {
            children.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                child: Text(
                  gName.toUpperCase(),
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
        children.add(
          ClubCard(
            club: g.club,
            kids: g.kids,
            clubPlays: g.clubPlays,
            current: current,
            own: own,
            leagueId: widget.leagueId,
            // G-M ve son 5 (bu sezonda oynayan takımlarda).
            infoOf: (id) => current.contains(id) ? _record(rowOf[id]) : null,
            expanded: _expanded.contains(g.club.id),
            onToggle: () => setState(
              () => _expanded.contains(g.club.id)
                  ? _expanded.remove(g.club.id)
                  : _expanded.add(g.club.id),
            ),
          ),
        );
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
      title: count == 0 ? 'Takımlar' : 'Takımlar ($count)',
      body: body,
    );
  }
}
