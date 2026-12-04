import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import '../../core/widgets/team_crest.dart';
import '../team/widgets/team_adoption.dart';

// Not 34: Yönetim Paneli › Takım Özeti. Turnuva geneli dört halka; takımlar
// eksiği çok olan üstte (dört küçük çubuk); takıma dokununca dört çubuk,
// eksiklerin adları ve uygulamada olmayanlara davet (league_team_summary).

const _cApp = Color(0xFF38BDF8);
const _cId = Color(0xFF60A5FA);
const _cConsent = Color(0xFF4ADE80);
const _cPhoto = Color(0xFFFBBF24);

class _Team {
  _Team(this.m);

  final Map<String, dynamic> m;

  int _n(String k) => (m[k] as num?)?.toInt() ?? 0;
  String get id => '${m['team_id']}';
  String get name => (m['team_name'] ?? '').toString();
  String get logo => (m['logo_url'] ?? '').toString();
  String get region => (m['region_name'] ?? '').toString();
  int get total => _n('total');
  int get app => _n('app');
  int get idBlue => _n('id_blue');
  int get idOrange => _n('id_orange');
  int get idAny => idBlue + idOrange;
  int get consent => _n('consent');
  int get photo => _n('photo');
  int get penalized => _n('penalized');
  List<String> missing(String k) {
    final v = (m['missing'] as Map?)?[k];
    return [for (final x in (v as List? ?? const [])) x.toString()];
  }
}

class TeamSummaryScreen extends StatefulWidget {
  const TeamSummaryScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'TeamSummaryScreen'),
      builder: (_) => const TeamSummaryScreen(),
    ),
  );

  @override
  State<TeamSummaryScreen> createState() => _TeamSummaryScreenState();
}

class _TeamSummaryScreenState extends State<TeamSummaryScreen> {
  final _sb = Supabase.instance.client;
  List<(String, String)> _leagues = const [];
  String? _leagueId;
  String? _seasonId;
  String _seasonName = '';
  List<_Team>? _teams;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    final allowed = AppSession.of(context).value.panelLeagueIds;
    try {
      var q = _sb
          .from('leagues')
          .select('id, name')
          .or('status.is.null,status.neq.passive');
      if (allowed != null) q = q.inFilter('id', allowed.toList());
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
      if (mounted) setState(() => _teams = const []);
      return;
    }
    await _select(pick);
  }

  Future<void> _select(String leagueId) async {
    setState(() {
      _leagueId = leagueId;
      _teams = null;
      _error = null;
    });
    try {
      final s = await _sb
          .from('seasons')
          .select('id, name')
          .eq('league_id', leagueId)
          .isFilter('deleted_at', null)
          .order('season_year', ascending: false)
          .limit(1)
          .maybeSingle();
      if (s == null) {
        if (mounted) setState(() => _teams = const []);
        return;
      }
      _seasonId = s['id'].toString();
      _seasonName = (s['name'] ?? '').toString();
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'Yüklenemedi.');
    }
  }

  Future<void> _load() async {
    final sid = _seasonId;
    if (sid == null) return;
    try {
      final r = await _sb.rpc(
        'league_team_summary',
        params: {'p_season_id': sid},
      );
      if (!mounted) return;
      setState(() {
        _teams = [
          for (final x in (r as List? ?? const []))
            if (x is Map) _Team(Map<String, dynamic>.from(x)),
        ];
      });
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

  @override
  Widget build(BuildContext context) {
    final teams = _teams;
    String leagueName = '';
    for (final l in _leagues) {
      if (l.$1 == _leagueId) leagueName = l.$2;
    }
    return AdminPageScaffold(
      title: 'Takım Özeti',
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
                ],
              ),
            ),
            if (teams == null)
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
            else if (teams.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu sezonda takım yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              )
            else ...[
              _overall(teams),
              const _Legend(),
              for (final t in teams) _row(t),
            ],
          ],
        ),
      ),
    );
  }

  Widget _overall(List<_Team> teams) {
    final total = teams.fold<int>(0, (a, t) => a + t.total);
    int sum(int Function(_Team) f) => teams.fold<int>(0, (a, t) => a + f(t));
    double p(int v) => total == 0 ? 0 : v / total;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF162033),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TURNUVA GENELİ · $total OYUNCU · ${teams.length} TAKIM',
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _Ring(p(sum((t) => t.app)), 'Uygulamada', _cApp),
              _Ring(p(sum((t) => t.idAny)), 'Kimlik\ndoğrulandı', _cId),
              _Ring(p(sum((t) => t.consent)), 'Sağlık/KVKK\nonayı', _cConsent),
              _Ring(p(sum((t) => t.photo)), 'Fotoğraf\nizni', _cPhoto),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(_Team t) {
    double r(int v) => t.total == 0 ? 0 : v / t.total;
    Widget bar(double v, Color c) => Expanded(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: v,
          minHeight: 6,
          color: c,
          backgroundColor: Colors.white.withValues(alpha: 0.08),
        ),
      ),
    );
    return InkWell(
      onTap: () => _openTeam(t),
      child: AppListBlock(
        padding: const EdgeInsets.fromLTRB(kAppListSidePad, 10, 12, 10),
        child: Column(
          children: [
            Row(
              children: [
                TeamCrest(name: t.name, logoUrl: t.logo, size: 30, circle: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: t.name,
                      children: [
                        if (t.total == 0)
                          const TextSpan(
                            text: '  KADRO YOK',
                            style: TextStyle(
                              color: Color(0xFFF87171),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
                Text(
                  '${t.total} oyuncu',
                  style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                ),
                const Icon(Icons.chevron_right_rounded, color: kAdminMuted),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 40, right: 22),
              child: Row(
                children: [
                  bar(r(t.app), _cApp),
                  const SizedBox(width: 6),
                  bar(r(t.idAny), _cId),
                  const SizedBox(width: 6),
                  bar(r(t.consent), _cConsent),
                  const SizedBox(width: 6),
                  bar(r(t.photo), _cPhoto),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTeam(_Team t) {
    final sid = _seasonId;
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSummaryDetail'),
        builder: (_) => _TeamDetail(team: t, seasonId: sid ?? ''),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring(this.value, this.label, this.color);

  final double value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        width: 58,
        height: 58,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: value,
                strokeWidth: 7,
                color: color,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            Text(
              '%${(value * 100).round()}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
      ),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget dot(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 9, height: 9, color: c),
        const SizedBox(width: 4),
        Text(t, style: const TextStyle(color: kAdminMuted, fontSize: 11.5)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          const Text(
            'TAKIMLAR · EKSİĞİ ÇOK OLAN ÜSTTE',
            style: TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          dot(_cApp, 'Uygulamada'),
          dot(_cId, 'Kimlik'),
          dot(_cConsent, 'Sağlık/KVKK'),
          dot(_cPhoto, 'Fotoğraf izni'),
        ],
      ),
    );
  }
}

/// Takım detayı: dört çubuk, eksiklerin adları, davet.
class _TeamDetail extends StatelessWidget {
  const _TeamDetail({required this.team, required this.seasonId});

  final _Team team;
  final String seasonId;

  void _names(BuildContext context, String title, List<String> names) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF111A2B),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              '$title · ${names.length}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (names.isEmpty)
              const Text('Eksik yok.', style: TextStyle(color: Colors.white70))
            else
              for (final n in names)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    n,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _invite(BuildContext context) async {
    final data = await TeamAdoption.load(seasonId, team.id);
    if (data == null || !context.mounted) return;
    await showTeamAdoptionDialog(
      context: context,
      data: data,
      title: team.name,
      seasonId: seasonId,
      teamId: team.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = team;
    Widget bar(String label, int v, Color c, String key, String sub) {
      final p = t.total == 0 ? 0.0 : v / t.total;
      final miss = t.total - v;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
                Text(
                  '$v / ${t.total}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: p,
                minHeight: 10,
                color: c,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sub,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ),
                if (miss > 0)
                  TextButton(
                    onPressed: () => _names(context, label, t.missing(key)),
                    child: Text('$miss eksik · Listeyi Gör'),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return AdminPageScaffold(
      title: 'Takım Özeti',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(
            children: [
              TeamCrest(name: t.name, logoUrl: t.logo, size: 46, circle: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      [
                        '${t.total} oyuncu',
                        if (t.region.isNotEmpty) t.region,
                        if (t.penalized > 0) 'cezalı ${t.penalized}',
                      ].join(' · '),
                      style: const TextStyle(color: kAdminMuted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF162033),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                bar(
                  'Uygulamada (hesabı var)',
                  t.app,
                  _cApp,
                  'app',
                  'Uygulamayı indirip kayıt olanlar',
                ),
                bar(
                  'Kimlik doğrulandı',
                  t.idAny,
                  _cId,
                  'id',
                  '${t.idBlue} mavi tik · ${t.idOrange} turuncu tik',
                ),
                bar(
                  'Sağlık / KVKK onayı',
                  t.consent,
                  _cConsent,
                  'consent',
                  'Onay ya da bu sezonun beyanı',
                ),
                bar(
                  'Fotoğraf izni',
                  t.photo,
                  _cPhoto,
                  'photo',
                  'Fotoğraf yayın izni verenler',
                ),
              ],
            ),
          ),
          if (t.penalized > 0) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () =>
                  _names(context, 'Cezalı', t.missing('penalized')),
              icon: const Icon(Icons.gavel_rounded, size: 18),
              label: Text('Cezalı ${t.penalized} oyuncu · Listeyi Gör'),
            ),
          ],
          if (t.total > t.app) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: () => _invite(context),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: const Color(0xFF052E16),
                ),
                icon: const Icon(Icons.send_rounded),
                label: const Text(
                  'Uygulamada Olmayanları Davet Et',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
