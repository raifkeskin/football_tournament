import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/services/follows.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/signup_gate.dart';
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

/// Takımlar ekranında kulüp kartı (tasarım 1): arma, ad, yıldız. Ada
/// dokununca ana takımın sayfası; alt takımı varsa ▾ ile kartın içinde
/// alt takım satırları açılır (rozet, ad, yıldız; dokununca takım sayfası).
/// İstatistik yok.
class ClubCard extends StatelessWidget {
  const ClubCard({
    super.key,
    required this.club,
    required this.kids,
    required this.current,
    required this.own,
    required this.expanded,
    required this.onToggle,
    this.leagueId,
    this.onManage,
  });

  /// Bağlama yetkilisi (admin, kurucu): uzun basınca kulüp bağlantısı.
  final void Function(SubTeam team)? onManage;

  /// Ana takım (seasonId: takım sayfası için sezonu).
  final SubTeam club;
  final List<SubTeam> kids;

  /// Listede (seçili sezonda) olan takımlar: rozetleri dolu renk.
  final Set<String> current;
  final Set<String> own;
  final bool expanded;
  final VoidCallback onToggle;
  final String? leagueId;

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
          dense: true,
        );

  /// [big]: Kulübün takımları ekranında ana liste boyutunda satır.
  Widget _subRow(BuildContext context, SubTeam t, {bool big = false}) {
    final c = AppAccent.light;
    final here = current.contains(t.id);
    return InkWell(
      onTap: t.seasonId == null ? null : () => SubTeams.open(context, t),
      onLongPress: onManage == null ? null : () => onManage!(t),
      child: Container(
        padding: big
            ? const EdgeInsets.fromLTRB(16, 7, 8, 7)
            : const EdgeInsets.fromLTRB(16, 4, 8, 4),
        decoration: big
            ? const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0x12FFFFFF))),
              )
            : const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0x0DFFFFFF))),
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
                t.category,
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
            _logo(t.logoUrl, t.name, big ? 34 : 26),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: big ? FontWeight.w800 : FontWeight.w700,
                  fontSize: big ? 15 : 14,
                ),
              ),
            ),
            _starOrMine(t.id, size: 20),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppAccent.light;
    final hasKids = kids.isNotEmpty;
    // Liste standardı: kart yok, kenardan kenara satır + ince çizgi.
    return Material(
      color: expanded ? c.withValues(alpha: 0.06) : Colors.transparent,
      child: Column(
        children: [
          InkWell(
            // Alt yapısı varsa kulübün takımları ayrı ekranda (A + alt
            // yapılar); yoksa doğrudan takım sayfası.
            onTap: hasKids
                ? () => ClubTeamsScreen.open(context, this)
                : club.seasonId == null
                ? null
                : () => SubTeams.open(context, club),
            onLongPress: onManage == null ? null : () => onManage!(club),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 8, 5),
              child: Row(
                children: [
                  _logo(club.logoUrl, club.name, 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      club.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (hasKids) ...[
                    Text(
                      '${kids.length + 1} takım',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 2),
                  ],
                  _starOrMine(club.id),
                ],
              ),
            ),
          ),
          if (hasKids)
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: expanded
                  ? Column(
                      children: [for (final k in kids) _subRow(context, k)],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          const Divider(
            height: 1,
            thickness: 1,
            indent: 62,
            color: Color(0x12FFFFFF),
          ),
        ],
      ),
    );
  }
}

/// Alt yapılı kulübün takımları: A takım (ana) + alt yapı takımları; satıra
/// dokununca takım sayfası. Geri: Takımlar listesine döner.
class ClubTeamsScreen extends StatelessWidget {
  const ClubTeamsScreen({super.key, required this.card});

  /// Kulüp kartının verisi (takımlar, kendi takımları, yetki).
  final ClubCard card;

  static Future<void> open(BuildContext context, ClubCard card) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'ClubTeamsScreen'),
          builder: (_) => ClubTeamsScreen(card: card),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final club = card.club;
    final main = SubTeam(
      id: club.id,
      name: club.name,
      logoUrl: club.logoUrl,
      category: 'A',
      seasonId: club.seasonId,
    );
    return AdminPageScaffold(
      title: club.name,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          card._subRow(context, main, big: true),
          for (final k in card.kids) card._subRow(context, k, big: true),
        ],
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

/// Türkçe küçük harf + aksan sadeleştirme (arama karşılaştırması).
String teamSearchNorm(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'ı')
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ş', 's')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c');

/// Arama: kulüp adında ya da alt takım adı / kategorisinde geçiyor mu.
/// (kulüpte, alt takımda)
(bool, bool) clubMatches(ClubGroup g, String query) {
  final q = teamSearchNorm(query.trim());
  if (q.isEmpty) return (true, false);
  final club = teamSearchNorm(g.club.name).contains(q);
  final kid = g.kids.any(
    (k) =>
        teamSearchNorm(k.name).contains(q) ||
        teamSearchNorm(k.category).contains(q),
  );
  return (club || kid, kid && !club);
}

/// Takımlar ekranının üstündeki arama kutusu.
class TeamSearchField extends StatelessWidget {
  const TeamSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: TextField(
        controller: controller,
        autofocus: true,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: 'Takım ara',
          hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
          prefixIcon: Icon(Icons.search_rounded, color: AppAccent.light),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Temizle',
                  icon: const Icon(Icons.close_rounded, color: Colors.white60),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          fillColor: const Color(0xFF131D33),
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF1F2A40)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF1F2A40)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: AppAccent.light),
          ),
        ),
      ),
    );
  }
}
