import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../team/models/team.dart';
import '../services/live_draw_service.dart';
import 'admin_live_draws_screen.dart';
import 'fixture_draw_screen.dart';
import 'live_draw_screen.dart';

// Not 43: kurucu başkan canlı kurayı uygulamadan başlatabilsin. Fikstür
// Planlama yalnız admine açık kalır; bu ekran yalnız kurayı açar: turnuvanın
// son sezonundaki gruplar, fikstürü olmayan grupta "Kura Çek" (canlı kura
// seçeneği kura ekranında), planlanmış / süren kurayı açma ve Canlı Kuralar.

class _GroupRow {
  _GroupRow({
    required this.id,
    required this.name,
    required this.teams,
    required this.hasMatches,
    required this.live,
  });

  final String id;
  final String name;
  final List<Team> teams;
  final bool hasMatches;
  final LiveDrawState? live;

  bool get liveOpen => live != null && !live!.done && !live!.cancelled;
}

class DrawLauncherScreen extends StatefulWidget {
  const DrawLauncherScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'DrawLauncherScreen'),
      builder: (_) => const DrawLauncherScreen(),
    ),
  );

  @override
  State<DrawLauncherScreen> createState() => _DrawLauncherScreenState();
}

class _DrawLauncherScreenState extends State<DrawLauncherScreen> {
  final _sb = Supabase.instance.client;
  List<(String, String)> _leagues = const [];
  String? _leagueId;
  String? _seasonId;
  String _seasonName = '';
  bool _double = false;
  int _startWeek = 1;
  List<_GroupRow>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final s = AppSession.of(context).value;
    try {
      var q = _sb
          .from('leagues')
          .select('id, name')
          .or('status.is.null,status.neq.passive');
      if (!s.isAdmin) q = q.inFilter('id', s.ownedLeagueIds.toList());
      final rows = await q.order('name');
      _leagues = [
        for (final r in rows) (r['id'].toString(), r['name'].toString()),
      ];
    } catch (_) {}
    final current = ActiveTournament.currentLeagueId.value;
    final pick = _leagues.any((l) => l.$1 == current)
        ? current
        : (_leagues.isEmpty ? null : _leagues.first.$1);
    if (pick == null) {
      if (mounted) setState(() => _rows = const []);
      return;
    }
    await _select(pick);
  }

  Future<void> _select(String leagueId) async {
    setState(() {
      _leagueId = leagueId;
      _rows = null;
      _error = null;
    });
    try {
      final season = await _sb
          .from('seasons')
          .select('id, name, is_double_round')
          .eq('league_id', leagueId)
          .isFilter('deleted_at', null)
          .order('season_year', ascending: false)
          .limit(1)
          .maybeSingle();
      if (season == null) {
        if (mounted) setState(() => _rows = const []);
        return;
      }
      _seasonId = season['id'].toString();
      _seasonName = (season['name'] ?? '').toString();
      _double = season['is_double_round'] == true;
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Yüklenemedi.');
    }
  }

  Future<void> _load() async {
    final sid = _seasonId;
    if (sid == null) return;
    try {
      final groups = await _sb
          .from('groups')
          .select('id, name')
          .eq('season_id', sid)
          .order('name');
      final first = await _sb
          .from('matches')
          .select('week')
          .eq('season_id', sid)
          .not('week', 'is', null)
          .order('week', ascending: true)
          .limit(1);
      final w = first.isEmpty ? null : first.first['week'];
      _startWeek = w is num && w >= 1 ? w.toInt() : 1;
      final rows = await Future.wait([
        for (final g in groups)
          () async {
            final id = g['id'].toString();
            final r = await Future.wait<Object?>([
              ServiceLocator.teamService.watchTeamsByGroup(id).first,
              _sb.from('matches').select('id').eq('group_id', id).limit(1),
              LiveDrawService.instance.forGroup(id),
            ]);
            return _GroupRow(
              id: id,
              name: (g['name'] ?? '').toString().trim(),
              teams: r[0] as List<Team>,
              hasMatches: (r[1] as List).isNotEmpty,
              live: r[2] as LiveDrawState?,
            );
          }(),
      ]);
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      if (mounted) setState(() => _error = 'Yüklenemedi.');
    }
  }

  Future<void> _pickLeague() async {
    final picked = await showAdminOptionPicker<(String, String)>(
      context: context,
      title: 'Turnuva Seçin',
      items: _leagues,
      labelBuilder: (l) => l.$2,
    );
    if (picked != null) _select(picked.$1);
  }

  Future<void> _draw(_GroupRow g) async {
    final lid = _leagueId, sid = _seasonId;
    if (lid == null || sid == null) return;
    if (g.liveOpen) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'LiveDrawScreen'),
          builder: (_) => LiveDrawScreen(drawId: g.live!.id),
        ),
      );
    } else {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'FixtureDrawScreen'),
          builder: (_) => FixtureDrawScreen(
            leagueId: lid,
            seasonId: sid,
            groupId: g.id,
            groupName: g.name,
            teams: g.teams,
            doubleRound: _double,
            startWeek: _startWeek,
          ),
        ),
      );
    }
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    String leagueName = '';
    for (final l in _leagues) {
      if (l.$1 == _leagueId) leagueName = l.$2;
    }
    final rows = _rows;
    return AdminPageScaffold(
      title: 'Fikstür Kurası',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: kAppListBottomPad),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: AdminFieldGroup(
                children: [
                  AdminSelectRow(
                    icon: Icons.emoji_events_outlined,
                    label: 'Turnuva · son sezon',
                    value: leagueName.isEmpty
                        ? null
                        : [
                            leagueName,
                            if (_seasonName.isNotEmpty) _seasonName,
                          ].join(' · '),
                    placeholder: 'Turnuva seçin',
                    onTap: _leagues.length > 1 ? _pickLeague : null,
                  ),
                  AdminSelectRow(
                    icon: Icons.sensors_rounded,
                    label: 'Planlanan, süren ve biten kuralar',
                    value: 'Canlı Kuralar',
                    placeholder: '',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: const RouteSettings(
                          name: 'AdminLiveDrawsScreen',
                        ),
                        builder: (_) => const AdminLiveDrawsScreen(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (rows == null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: _error != null
                      ? Text(
                          _error!,
                          style: const TextStyle(color: Colors.white70),
                        )
                      : CircularProgressIndicator(color: kAdminAccent),
                ),
              )
            else if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu sezonda grup yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              )
            else ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  'Fikstürü olmayan gruba kura çekilir; kura ekranında '
                  '"Canlı yayınla" ile başlangıç saati ve süre seçilir.',
                  style: TextStyle(color: Colors.white54, fontSize: 12.5),
                ),
              ),
              for (final g in rows) _row(g),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(_GroupRow g) {
    final (String status, Color color) = g.liveOpen
        ? (
            g.live!.notStarted ? 'Canlı kura planlandı' : 'Canlı kura sürüyor',
            const Color(0xFFF87171),
          )
        : g.hasMatches
        ? ('Fikstür var · kura çekilemez', Colors.white38)
        : g.teams.length < 2
        ? ('En az 2 takım gerekli', Colors.white38)
        : ('Kura çekilebilir', const Color(0xFF4ADE80));
    final can = g.liveOpen || (!g.hasMatches && g.teams.length >= 2);
    return AppListBlock(
      padding: const EdgeInsets.fromLTRB(kAppListSidePad, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    g.name.isEmpty ? 'Grup' : g.name,
                    '${g.teams.length} takım',
                  ].join(' · '),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (can)
            FilledButton(
              onPressed: () => _draw(g),
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
              ),
              child: Text(g.liveOpen ? 'Kurayı Aç' : 'Kura Çek'),
            ),
        ],
      ),
    );
  }
}
