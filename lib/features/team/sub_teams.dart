import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/services/follows.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/signup_gate.dart';
import 'club_link_dialog.dart';
import 'screens/club_screen.dart';
import 'screens/team_squad_screen.dart';

/// Kulübün alt yaş takımı (U19, U15 …) ya da bağlı olduğu ana takım.
class SubTeam {
  const SubTeam({
    required this.id,
    required this.name,
    required this.logoUrl,
    required this.category,
    this.seasonId,
  });

  final String id;
  final String name;
  final String logoUrl;

  /// Alt takımın kategorisi ("U19"); ana takım kaydında bağlı alt takımın
  /// kategorisi.
  final String category;

  /// Takım sayfası için son sezonu (yoksa sayfa açılmaz).
  final String? seasonId;
}

/// Alt yaş takımları: team_parents (alt takım → ana takım + kategori).
/// Kapı sub_teams_enabled (kapalıyken yalnız admin; sunucu da okutmaz).
class SubTeams {
  SubTeams._();

  static SupabaseClient get _sb => Supabase.instance.client;

  static bool visible(BuildContext context) {
    if (AppSettings.subTeamsEnabled.value) return true;
    try {
      return AppSession.of(context).value.isAdmin;
    } catch (_) {
      return false;
    }
  }

  /// Oturum içi kopya (takım id → bağlantılar).
  static final _children = <String, List<SubTeam>>{};
  static final _parent = <String, SubTeam?>{};

  static List<SubTeam>? cachedChildren(String teamId) => _children[teamId];
  static SubTeam? cachedParent(String teamId) => _parent[teamId];

  static String _s(Object? v) => (v ?? '').toString().trim();

  /// Takımların son sezonları (aktif, en yeni başlangıç önce).
  static Future<Map<String, String>> _lastSeasons(List<String> ids) async {
    if (ids.isEmpty) return {};
    final rows = await _sb
        .from('season_teams')
        .select(
          'team_id, season_id, seasons!inner(is_active, start_date, deleted_at)',
        )
        .inFilter('team_id', ids)
        .isFilter('seasons.deleted_at', null);
    final best = <String, (bool, String, String)>{};
    for (final r in rows) {
      final s = r['seasons'];
      if (s is! Map) continue;
      final tid = _s(r['team_id']);
      final cand = (
        s['is_active'] == true,
        _s(s['start_date']),
        _s(r['season_id']),
      );
      final cur = best[tid];
      if (cur == null ||
          (cand.$1 && !cur.$1) ||
          (cand.$1 == cur.$1 && cand.$2.compareTo(cur.$2) > 0)) {
        best[tid] = cand;
      }
    }
    return {for (final e in best.entries) e.key: e.value.$3};
  }

  /// Ana takımların alt takımları ve alt takımların ana takımı (tek tur +
  /// son sezonlar). Kapı kapalıysa / hata olursa boş.
  static Future<void> load(Iterable<String> teamIds) async {
    final ids = teamIds.where((e) => e.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    try {
      final res = await Future.wait(<Future<dynamic>>[
        _sb
            .from('team_parents')
            .select(
              'team_id, parent_team_id, category, '
              'teams!team_parents_team_id_fkey(name, logo_url)',
            )
            .inFilter('parent_team_id', ids),
        _sb
            .from('team_parents')
            .select(
              'team_id, parent_team_id, category, '
              'parent:teams!team_parents_parent_team_id_fkey(name, logo_url)',
            )
            .inFilter('team_id', ids),
      ]);
      final childOf = <String, String>{
        for (final r in res[0] as List)
          _s(r['team_id']): _s(r['parent_team_id']),
      };
      final parents = res[1] as List;
      final seasons = await _lastSeasons([
        ...childOf.keys,
        for (final r in parents) _s(r['parent_team_id']),
      ]);
      final byParent = <String, List<SubTeam>>{for (final id in ids) id: []};
      for (final r in res[0] as List) {
        final tid = _s(r['team_id']);
        final p = childOf[tid];
        final t = r['teams'];
        if (p == null || t is! Map) continue;
        byParent[p]!.add(
          SubTeam(
            id: tid,
            name: _s(t['name']),
            logoUrl: _s(t['logo_url']),
            category: _s(r['category']),
            seasonId: seasons[tid],
          ),
        );
      }
      for (final e in byParent.entries) {
        // Büyükten küçüğe: U19, U17, U15 …
        e.value.sort((a, b) => _age(b.category).compareTo(_age(a.category)));
        _children[e.key] = e.value;
      }
      for (final id in ids) {
        _parent[id] = null;
      }
      for (final r in parents) {
        final p = r['parent'];
        if (p is! Map) continue;
        final pid = _s(r['parent_team_id']);
        _parent[_s(r['team_id'])] = SubTeam(
          id: pid,
          name: _s(p['name']),
          logoUrl: _s(p['logo_url']),
          // Ana takım kaydında: bu (alt) takımın kategorisi.
          category: _s(r['category']),
          seasonId: seasons[pid],
        );
      }
    } catch (_) {}
  }

  static int _age(String c) =>
      int.tryParse(c.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  /// Kulüp ekranını açar (misafire kayıt penceresi).
  static Future<void> openClub(
    BuildContext context, {
    required SubTeam club,
    required List<SubTeam> kids,
    String? leagueId,
    int initialTab = 0,
  }) async {
    if (await signupGate(context, kind: GateKind.team) || !context.mounted) {
      return;
    }
    await ClubScreen.open(
      context,
      club: club,
      kids: kids,
      leagueId: leagueId,
      initialTab: initialTab,
    );
  }

  /// Takım sayfasını açar (misafire kayıt penceresi).
  static Future<void> open(BuildContext context, SubTeam t) async {
    final season = t.seasonId;
    if (season == null) return;
    if (await signupGate(context, kind: GateKind.team) || !context.mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => TeamSquadScreen(
          teamId: t.id,
          tournamentId: season,
          teamName: t.name,
          teamLogoUrl: t.logoUrl,
        ),
      ),
    );
  }
}

/// Kategori hapı ("U19"); dokununca alt takımın sayfası.
class SubTeamChip extends StatelessWidget {
  const SubTeamChip({super.key, required this.team, this.label});

  final SubTeam team;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = AppAccent.light;
    return Material(
      color: c.withValues(alpha: 0.12),
      shape: StadiumBorder(side: BorderSide(color: c.withValues(alpha: 0.6))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: team.seasonId == null
            ? null
            : () => SubTeams.open(context, team),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label ?? team.category,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}

/// Takım sayfasında: "Alt takımlar: U19 · U15" ya da "Ana takım: …".
/// Bağlantı yoksa / kapı kapalıysa hiçbir şey çizmez.
class SubTeamsStrip extends StatefulWidget {
  const SubTeamsStrip({
    super.key,
    required this.teamId,
    required this.teamName,
    this.seasonId,
  });

  final String teamId;
  final String teamName;
  final String? seasonId;

  @override
  State<SubTeamsStrip> createState() => _SubTeamsStripState();
}

class _SubTeamsStripState extends State<SubTeamsStrip> {
  /// Admin ya da takımın turnuvasının kurucusu (sunucu karar verir).
  bool _canLink = false;

  bool _started = false;

  // AppSession (inherited) initState'te okunamaz.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!SubTeams.visible(context)) return;
    SubTeams.load([widget.teamId]).then((_) {
      if (mounted) setState(() {});
    });
    if (Supabase.instance.client.auth.currentUser != null) {
      Supabase.instance.client
          .rpc('can_link_team', params: {'p_team': widget.teamId})
          .then((v) {
            if (mounted && v == true) setState(() => _canLink = true);
          })
          .catchError((_) {});
    }
  }

  Future<void> _edit() async {
    final changed = await showClubLinkDialog(
      context,
      teamId: widget.teamId,
      teamName: widget.teamName,
      seasonId: widget.seasonId,
    );
    if (changed && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!SubTeams.visible(context)) return const SizedBox.shrink();
    final kids = SubTeams.cachedChildren(widget.teamId) ?? const [];
    final parent = SubTeams.cachedParent(widget.teamId);
    if (kids.isEmpty && parent == null && !_canLink) {
      return const SizedBox.shrink();
    }
    final none = kids.isEmpty && parent == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: const Color(0xFF131D33),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF1F2A40)),
        ),
        child: Row(
          children: [
            Icon(Icons.account_tree_rounded, size: 18, color: AppAccent.light),
            const SizedBox(width: 8),
            Text(
              none
                  ? 'Kulüp bağlantısı yok'
                  : kids.isNotEmpty
                  ? 'Alt takımlar'
                  : 'Kulübü',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (parent != null)
                      SubTeamChip(team: parent, label: parent.name),
                    for (final k in kids) ...[
                      SubTeamChip(team: k),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            ),
            if (_canLink)
              none
                  ? TextButton(onPressed: _edit, child: const Text('BAĞLA'))
                  : IconButton(
                      tooltip: 'Kulüp bağlantısını düzenle',
                      onPressed: _edit,
                      icon: const Icon(
                        Icons.edit_rounded,
                        size: 18,
                        color: Colors.white60,
                      ),
                    ),
          ],
        ),
      ),
    );
  }
}

/// Takımlar ekranında kulüp kartı: ana takım bilgisi; alt takımı varsa
/// dokununca ▾ ile kartın içinde A Takım + U19 … satırları açılır (satıra
/// dokununca takım sayfası), en altta kulüp fikstürü. Alt takımı yoksa
/// dokununca doğrudan takım sayfası.
class ClubCard extends StatelessWidget {
  const ClubCard({
    super.key,
    required this.club,
    required this.kids,
    required this.current,
    required this.own,
    required this.expanded,
    required this.onToggle,
    this.clubPlays = true,
    this.leagueId,
    this.infoOf,
  });

  /// Ana takım (seasonId: takım sayfası için sezonu).
  final SubTeam club;
  final List<SubTeam> kids;

  /// Listede (seçili sezonda) olan takımlar: rozetleri vurgulu.
  final Set<String> current;
  final Set<String> own;
  final bool expanded;
  final VoidCallback onToggle;

  /// Ana takım da seçili sezonda mı (değilse yalnız alt takımları listede).
  final bool clubPlays;
  final String? leagueId;

  /// Takımın altında ek bilgi (ör. basketbolda G-M ve son 5).
  final Widget? Function(String teamId)? infoOf;

  static const _muted = Color(0xFF94A3B8);

  SubTeam get _a => SubTeam(
    id: club.id,
    name: club.name,
    logoUrl: club.logoUrl,
    category: 'A Takım',
    seasonId: club.seasonId,
  );

  Widget _logo(String url, String name, double size) => ClipRRect(
    borderRadius: BorderRadius.circular(size / 2),
    child: SizedBox(
      width: size,
      height: size,
      child: url.isEmpty
          ? Container(
              alignment: Alignment.center,
              color: const Color(0xFF1E293B),
              child: Text(
                name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          : WebSafeImage(url: url, fit: BoxFit.cover),
    ),
  );

  Widget _starOrMine(String id, {double size = 22}) => own.contains(id)
      ? Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'TAKIMIN',
            style: TextStyle(
              color: AppAccent.light,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
            ),
          ),
        )
      : FollowStar(
          kind: FollowKind.team,
          id: id,
          leagueId: leagueId,
          size: size,
        );

  Widget _subRow(BuildContext context, SubTeam t) {
    final c = AppAccent.light;
    final here = current.contains(t.id);
    final info = infoOf?.call(t.id);
    return InkWell(
      onTap: t.seasonId == null ? null : () => SubTeams.open(context, t),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 7, 4, 7),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFF1A2438))),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: here ? c : c.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                t.category == 'A Takım' ? 'A' : t.category,
                style: TextStyle(
                  color: here
                      ? (c.computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white)
                      : c,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 10),
            _logo(t.logoUrl, t.name, 30),
            const SizedBox(width: 10),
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
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if (info != null) ...[const SizedBox(height: 3), info],
                ],
              ),
            ),
            _starOrMine(t.id, size: 20),
            const Icon(Icons.chevron_right_rounded, color: _muted, size: 20),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppAccent.light;
    final hasKids = kids.isNotEmpty;
    final clubInfo = hasKids ? null : infoOf?.call(club.id);
    final mine = own.contains(club.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFF131D33),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: mine || expanded ? c : const Color(0xFF1F2A40),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: hasKids ? onToggle : () => SubTeams.open(context, club),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    _logo(club.logoUrl, club.name, 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            club.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          if (hasKids) ...[
                            const SizedBox(height: 3),
                            Text(
                              [
                                if (club.seasonId != null) 'A Takım',
                                ...kids.map((k) => k.category),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ] else if (clubInfo != null) ...[
                            const SizedBox(height: 4),
                            clubInfo,
                          ],
                        ],
                      ),
                    ),
                    _starOrMine(club.id),
                    if (hasKids)
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.expand_more_rounded, color: c),
                        ),
                      )
                    else
                      const Icon(Icons.chevron_right_rounded, color: _muted),
                  ],
                ),
              ),
            ),
            if (hasKids)
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: !expanded
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        children: [
                          if (club.seasonId != null) _subRow(context, _a),
                          for (final k in kids) _subRow(context, k),
                          InkWell(
                            onTap: () => SubTeams.openClub(
                              context,
                              club: club,
                              kids: kids,
                              leagueId: leagueId,
                              initialTab: 1,
                            ),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                10,
                                14,
                                10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.03),
                                border: const Border(
                                  top: BorderSide(color: Color(0xFF1A2438)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.calendar_month_rounded,
                                    size: 16,
                                    color: c,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Kulübün fikstürü',
                                    style: TextStyle(
                                      color: c,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: c,
                                    size: 20,
                                  ),
                                ],
                              ),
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

/// Takımlar ekranının kulüp grupları: listedeki her takım kulübüne (ana
/// takım) toplanır; kulübün alt takımları [SubTeams] önbelleğinden.
class ClubGroup {
  ClubGroup(this.club, this.clubPlays, this.kids);
  final SubTeam club;
  final bool clubPlays;
  final List<SubTeam> kids;

  /// [teams]: (id, ad, logo) seçili sezon sırasıyla. Kapı kapalıysa her
  /// takım kendi başına.
  static List<ClubGroup> build(
    BuildContext context, {
    required List<(String, String, String)> teams,
    required String seasonId,
  }) {
    final on = SubTeams.visible(context);
    final out = <ClubGroup>[];
    final at = <String, int>{};
    for (final (id, name, logo) in teams) {
      final parent = on ? SubTeams.cachedParent(id) : null;
      if (parent != null) {
        if (at.containsKey(parent.id)) continue;
        at[parent.id] = out.length;
        out.add(
          ClubGroup(
            SubTeam(
              id: parent.id,
              name: parent.name,
              logoUrl: parent.logoUrl,
              category: '',
              seasonId: parent.seasonId,
            ),
            false,
            SubTeams.cachedChildren(parent.id) ?? const [],
          ),
        );
        continue;
      }
      final kids = on
          ? (SubTeams.cachedChildren(id) ?? const <SubTeam>[])
          : const <SubTeam>[];
      if (at.containsKey(id)) {
        // Önce alt takımı üzerinden eklendi: ana takım da listede.
        final g = out[at[id]!];
        out[at[id]!] = ClubGroup(
          SubTeam(
            id: id,
            name: name,
            logoUrl: logo,
            category: '',
            seasonId: seasonId,
          ),
          true,
          g.kids,
        );
        continue;
      }
      at[id] = out.length;
      out.add(
        ClubGroup(
          SubTeam(
            id: id,
            name: name,
            logoUrl: logo,
            category: '',
            seasonId: seasonId,
          ),
          true,
          kids,
        ),
      );
    }
    return out;
  }
}
