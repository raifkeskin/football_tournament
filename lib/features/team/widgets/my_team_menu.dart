import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../screens/team_squad_screen.dart';
import '../../../core/widgets/style_kit.dart';

/// Yan menüde takım sorumlusu için "TAKIMIM" başlığı ve seçili turnuvadaki
/// takım(lar)ının ince düğmeleri; dokununca takım sayfası. Kapı
/// my_team_menu_enabled (kapalıyken yalnız admin).
class MyTeamMenuSection extends StatefulWidget {
  const MyTeamMenuSection({
    super.key,
    required this.session,
    required this.leagueId,
    required this.accent,
  });

  final AppSessionState session;
  final String? leagueId;
  final Color accent;

  static bool visible(AppSessionState s) =>
      s.managedTeams.isNotEmpty &&
      (s.isAdmin || AppSettings.myTeamMenuEnabled.value);

  @override
  State<MyTeamMenuSection> createState() => _MyTeamMenuSectionState();
}

typedef _Team = ({
  String seasonId,
  String leagueId,
  String teamId,
  String name,
  String logo,
});

class _MyTeamMenuSectionState extends State<MyTeamMenuSection> {
  // Oturum boyunca önbellek (menü her açılışta yeniden sorgulamasın).
  static String? _cacheKey;
  static List<_Team>? _cache;

  List<_Team>? _teams;

  String get _key => [
    for (final m in widget.session.managedTeams) '${m.seasonId}:${m.teamId}',
  ].join(',');

  @override
  void initState() {
    super.initState();
    if (_cacheKey == _key) _teams = _cache;
    _load();
  }

  Future<void> _load() async {
    final key = _key;
    final managed = widget.session.managedTeams;
    if (managed.isEmpty) return;
    try {
      final sb = Supabase.instance.client;
      final seasonIds = {for (final m in managed) m.seasonId}.toList();
      final teamIds = {for (final m in managed) m.teamId}.toList();
      final res = await Future.wait([
        sb.from('seasons').select('id, league_id').inFilter('id', seasonIds),
        sb.from('teams').select('id, name, logo_url').inFilter('id', teamIds),
      ]);
      final league = {
        for (final r in res[0] as List)
          r['id'].toString(): (r['league_id'] ?? '').toString(),
      };
      final team = {for (final r in res[1] as List) r['id'].toString(): r};
      final out = <_Team>[
        for (final m in managed)
          if (team[m.teamId] != null)
            (
              seasonId: m.seasonId,
              leagueId: league[m.seasonId] ?? '',
              teamId: m.teamId,
              name: (team[m.teamId]!['name'] ?? '').toString(),
              logo: (team[m.teamId]!['logo_url'] ?? '').toString(),
            ),
      ];
      _cacheKey = key;
      _cache = out;
      if (mounted && key == _key) setState(() => _teams = out);
    } catch (_) {
      // Ağ hatasında bölüm görünmez; menü çalışmaya devam eder.
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _teams;
    if (all == null) return const SizedBox.shrink();
    // Aynı takım birden fazla sezonda olabilir: turnuvada bir kez.
    final seen = <String>{};
    final teams = [
      for (final t in all)
        if (t.leagueId == widget.leagueId && seen.add(t.teamId)) t,
    ];
    if (teams.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 6),
            child: Text(
              'TAKIMIM',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.6,
              ),
            ),
          ),
          for (var i = 0; i < teams.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _button(context, teams[i]),
          ],
        ],
      ),
    );
  }

  Widget _button(BuildContext context, _Team t) {
    return Material(
      color: Colors.white.withValues(alpha: 0.07),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          final nav = Navigator.of(context);
          nav.pop(); // çekmeceyi kapat
          nav.push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: 'TeamSquadScreen'),
              builder: (_) => StyleScope(child: TeamSquadScreen(
                teamId: t.teamId,
                tournamentId: t.seasonId,
                teamName: t.name,
                teamLogoUrl: t.logo,
              )),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                height: 26,
                child: t.logo.isEmpty
                    ? Icon(Icons.shield_rounded, size: 22, color: widget.accent)
                    : ClipOval(
                        child: WebSafeImage(url: t.logo, fit: BoxFit.cover),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white54,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
