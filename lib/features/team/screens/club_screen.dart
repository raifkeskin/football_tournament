import 'package:flutter/material.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../sub_teams.dart';
import '../widgets/team_page_tabs.dart';

/// Kulüp ekranı (Takımlar'da alt takımı olan ana takıma dokununca): üstte
/// ana takım; Takımlar sekmesinde A Takım + alt yaş takımları, Fikstür
/// sekmesinde seçilen takımın maçları.
class ClubScreen extends StatefulWidget {
  const ClubScreen({
    super.key,
    required this.club,
    required this.kids,
    this.leagueId,
    this.initialTab = 0,
  });

  /// 0 Takımlar, 1 Fikstür.
  final int initialTab;

  /// Ana takım (seasonId: Takımlar ekranındaki sezon).
  final SubTeam club;
  final List<SubTeam> kids;
  final String? leagueId;

  static Future<void> open(
    BuildContext context, {
    required SubTeam club,
    required List<SubTeam> kids,
    String? leagueId,
    int initialTab = 0,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'ClubScreen'),
      builder: (_) => ClubScreen(
        club: club,
        kids: kids,
        leagueId: leagueId,
        initialTab: initialTab,
      ),
    ),
  );

  @override
  State<ClubScreen> createState() => _ClubScreenState();
}

class _ClubScreenState extends State<ClubScreen> {
  static const _muted = Color(0xFF94A3B8);

  /// 0 Takımlar, 1 Fikstür.
  late int _tab = widget.initialTab;

  /// Fikstürde seçili takım (0 = A Takım).
  int _team = 0;

  SubTeam get _a => SubTeam(
    id: widget.club.id,
    name: widget.club.name,
    logoUrl: widget.club.logoUrl,
    category: 'A Takım',
    seasonId: widget.club.seasonId,
  );

  List<SubTeam> get _all => [_a, ...widget.kids];

  Widget _logo(String url, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(size / 2),
    child: SizedBox(
      width: size,
      height: size,
      child: url.isEmpty
          ? ColoredBox(
              color: const Color(0xFF1E293B),
              child: Icon(
                Icons.shield_outlined,
                size: size * 0.5,
                color: Colors.white54,
              ),
            )
          : WebSafeImage(url: url, fit: BoxFit.cover),
    ),
  );

  Widget _header(Set<String> own) {
    final c = widget.club;
    return Material(
      color: const Color(0xFF131D33),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF1F2A40)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => SubTeams.open(context, _a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          child: Row(
            children: [
              _logo(c.logoUrl, 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'A Takım · ${widget.kids.map((k) => k.category).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (!own.contains(c.id))
                FollowStar(
                  kind: FollowKind.team,
                  id: c.id,
                  leagueId: widget.leagueId,
                ),
              const Icon(Icons.chevron_right_rounded, color: _muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _teamRow(SubTeam t, Set<String> own) {
    final accent = AppAccent.light;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF131D33),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF1F2A40)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: t.seasonId == null ? null : () => SubTeams.open(context, t),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Container(
                  width: 58,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    t.category == 'A Takım' ? 'A' : t.category,
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                _logo(t.logoUrl, 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (!own.contains(t.id))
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
      ),
    );
  }

  Widget _fixture() {
    final teams = _all;
    final sel = teams[_team.clamp(0, teams.length - 1)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < teams.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(teams[i].category),
                    selected: i == _team,
                    onSelected: (_) => setState(() => _team = i),
                    selectedColor: AppAccent.light.withValues(alpha: 0.22),
                    backgroundColor: const Color(0xFF131D33),
                    side: BorderSide(
                      color: i == _team
                          ? AppAccent.light
                          : const Color(0xFF1F2A40),
                    ),
                    labelStyle: TextStyle(
                      color: i == _team ? AppAccent.light : Colors.white70,
                      fontWeight: FontWeight.w800,
                    ),
                    showCheckmark: false,
                  ),
                ),
            ],
          ),
        ),
        if (sel.seasonId == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Bu takımın sezonu yok.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _muted),
            ),
          )
        else
          TeamFixtureTab(
            key: ValueKey('${sel.id}|${sel.seasonId}'),
            seasonId: sel.seasonId!,
            teamId: sel.id,
            teamName: sel.name,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final own = <String>{
      for (final m in session.managedTeams) m.teamId,
      ?session.teamId,
    };
    return AdminPageScaffold(
      title: widget.club.name,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          _header(own),
          const SizedBox(height: 12),
          AdminFormTabs(
            labels: const ['Takımlar', 'Fikstür'],
            selected: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          const SizedBox(height: 12),
          if (_tab == 0)
            for (final t in _all) _teamRow(t, own)
          else
            _fixture(),
        ],
      ),
    );
  }
}
