import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../identity/identity_access.dart';
import 'team_adoption.dart';
import 'team_phones.dart';
import 'team_status_screen.dart';

/// Sezon Özeti: kurucu başkan, bölge sorumlusu ve admin sezonun takımlarını
/// tek ekranda görür — telefonu kayıtlı, uygulamada, kimliği onaylı futbolcu
/// sayısı ("4/29") ve yüzdesi. Satıra dokununca o takımın Takım Durumu
/// açılır. Veri `season_status_summary` (yalnız sayı; bölge sorumlusu yalnız
/// kendi bölgesinin takımlarını alır; yetki yoksa null).
bool seasonStatusVisible(AppSessionState s) => s.hasManagementPanel;

class SeasonStatusTeam {
  const SeasonStatusTeam({
    required this.teamId,
    required this.name,
    required this.logoUrl,
    required this.total,
    required this.registered,
    required this.phoneOk,
    required this.verified,
    required this.invite,
  });

  final String teamId;
  final String name;
  final String logoUrl;
  final int total;
  final int registered;
  final int phoneOk;
  final int verified;

  /// Uygulamada değil, geçerli numarası var (davet edilebilir).
  final int invite;
}

class SeasonStatus {
  const SeasonStatus({
    required this.seasonId,
    required this.seasonName,
    required this.leagueName,
    required this.seasons,
    required this.teams,
  });

  final String seasonId;
  final String seasonName;
  final String leagueName;

  /// Görülebilen aktif sezonlar (yaş kategorisi sezonları ayrı).
  final List<(String, String)> seasons;
  final List<SeasonStatusTeam> teams;

  int get total => teams.fold(0, (a, t) => a + t.total);
  int get registered => teams.fold(0, (a, t) => a + t.registered);
  int get phoneOk => teams.fold(0, (a, t) => a + t.phoneOk);
  int get verified => teams.fold(0, (a, t) => a + t.verified);

  /// Her şey tamam mı (kimlik yalnız [withId] ise sayılır).
  bool complete({required bool withId}) =>
      phoneOk >= total && registered >= total && (!withId || verified >= total);

  static SeasonStatus? parse(Object? r) {
    if (r is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    String s(Object? v) => (v ?? '').toString().trim();
    return SeasonStatus(
      seasonId: s(r['season_id']),
      seasonName: s(r['season_name']),
      leagueName: s(r['league_name']),
      seasons: [
        for (final x in (r['seasons'] as List? ?? const []))
          if (x is Map) (s(x['id']), s(x['name'])),
      ],
      teams: [
        for (final t in (r['teams'] as List? ?? const []))
          if (t is Map)
            SeasonStatusTeam(
              teamId: s(t['team_id']),
              name: s(t['name']),
              logoUrl: s(t['logo_url']),
              total: n(t['total']),
              registered: n(t['registered']),
              phoneOk: n(t['phone_ok']),
              verified: n(t['verified']),
              invite: n(t['invite']),
            ),
      ],
    );
  }

  static final Map<String, SeasonStatus> _cache = {};

  /// Bu oturumda okunan değer: ekran ve kart beklemeden çizilir.
  static SeasonStatus? cached(String leagueId, String? seasonId) =>
      _cache['$leagueId|${seasonId ?? ''}'];

  /// Sunucudan okur; yetki yoksa null, okunamazsa önbellek.
  static Future<SeasonStatus?> load(String leagueId, String? seasonId) async {
    final key = '$leagueId|${seasonId ?? ''}';
    try {
      final r = await Supabase.instance.client.rpc(
        'season_status_summary',
        params: {'p_league_id': leagueId, 'p_season_id': seasonId},
      );
      final a = parse(r);
      if (a == null) {
        _cache.remove(key);
      } else {
        _cache[key] = a;
        _cache['$leagueId|${a.seasonId}'] = a;
      }
      return a;
    } catch (_) {
      return _cache[key];
    }
  }
}

int _pct(int done, int total) =>
    total <= 0 ? 0 : (done * 100 / total).round().clamp(0, 100);

enum _SeasonSort { phone, app, identity }

/// Sezon Özeti ekranı.
class SeasonStatusScreen extends StatefulWidget {
  const SeasonStatusScreen({super.key, required this.leagueId, this.seasonId});

  final String leagueId;
  final String? seasonId;

  static Future<void> open(
    BuildContext context, {
    required String leagueId,
    String? seasonId,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'SeasonStatusScreen'),
      builder: (_) =>
          SeasonStatusScreen(leagueId: leagueId, seasonId: seasonId),
    ),
  );

  @override
  State<SeasonStatusScreen> createState() => _SeasonStatusScreenState();
}

class _SeasonStatusScreenState extends State<SeasonStatusScreen> {
  late String? _season = widget.seasonId;
  SeasonStatus? _data;
  bool _loaded = false;
  _SeasonSort _sort = _SeasonSort.phone;

  @override
  void initState() {
    super.initState();
    _data = SeasonStatus.cached(widget.leagueId, _season);
    TeamAdoption.changes.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    TeamAdoption.changes.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final want = _season;
    final a = await SeasonStatus.load(widget.leagueId, want);
    if (!mounted || want != _season) return;
    setState(() {
      _data = a;
      _loaded = true;
      if (a != null) _season = a.seasonId;
    });
  }

  void _pickSeason(String id) {
    if (id == _season) return;
    setState(() {
      _season = id;
      _data = SeasonStatus.cached(widget.leagueId, id);
    });
    _reload();
  }

  Color _colorOf(_SeasonSort s) => switch (s) {
    _SeasonSort.phone => kPhoneAmber,
    _SeasonSort.app => kAdminAccent,
    _SeasonSort.identity => kIdentityBlue,
  };

  ({int done, int pct, Color color}) _value(SeasonStatusTeam t, _SeasonSort s) {
    final done = switch (s) {
      _SeasonSort.phone => t.phoneOk,
      _SeasonSort.app => t.registered,
      _SeasonSort.identity => t.verified,
    };
    return (done: done, pct: _pct(done, t.total), color: _colorOf(s));
  }

  @override
  Widget build(BuildContext context) {
    final showId = IdentityAccess.visible(AppSession.of(context).value);
    final sorts = [
      _SeasonSort.phone,
      _SeasonSort.app,
      if (showId) _SeasonSort.identity,
    ];
    if (!sorts.contains(_sort)) _sort = _SeasonSort.phone;
    final d = _data;
    Widget body;
    if (d == null) {
      body = !_loaded
          ? const Center(child: CircularProgressIndicator())
          : const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu turnuvada sezon özeti görme yetkin yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kAdminMuted, fontSize: 14),
                ),
              ),
            );
    } else {
      final teams = [...d.teams]
        ..sort((a, b) {
          final c = _value(a, _sort).pct.compareTo(_value(b, _sort).pct);
          return c != 0 ? c : a.name.compareTo(b.name);
        });
      body = RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (d.seasons.length > 1) _seasonChips(d),
            _summary(d, sorts),
            _sortHeader(sorts),
            if (teams.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Bu sezonda takım yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kAdminMuted, fontSize: 14),
                ),
              )
            else
              for (final (i, t) in teams.indexed)
                _row(d, t, sorts, showId, last: i == teams.length - 1),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Başlığa dokun: en geride olan üstte. Satıra dokun: takımın '
                'Takım Durumu açılır.',
                style: TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }
    return AdminPageScaffold(title: 'Sezon Özeti', body: body);
  }

  Widget _seasonChips(SeasonStatus d) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Row(
      children: [
        for (final (id, name) in d.seasons)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(name.isEmpty ? 'Sezon' : name),
              selected: id == _season,
              onSelected: (_) => _pickSeason(id),
              selectedColor: kAdminAccent.withValues(alpha: 0.25),
              labelStyle: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    ),
  );

  String _label(_SeasonSort s) => switch (s) {
    _SeasonSort.phone => 'Telefon',
    _SeasonSort.app => 'Uygulama',
    _SeasonSort.identity => 'Kimlik',
  };

  Widget _summary(SeasonStatus d, List<_SeasonSort> sorts) {
    final total = d.total;
    Widget cell(_SeasonSort s) {
      final done = switch (s) {
        _SeasonSort.phone => d.phoneOk,
        _SeasonSort.app => d.registered,
        _SeasonSort.identity => d.verified,
      };
      final pct = _pct(done, total);
      final color = _colorOf(s);
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _label(s),
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '%$pct',
                    style: TextStyle(
                      color: color,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$done/$total',
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            AdoptionBar(percent: pct, height: 5, color: color),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, s) in sorts.indexed) ...[
                if (i > 0) const SizedBox(width: 14),
                cell(s),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            [
              if (d.leagueName.isNotEmpty) d.leagueName,
              if (d.seasonName.isNotEmpty) d.seasonName,
              '${d.teams.length} takım',
              '$total futbolcu',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _sortHeader(List<_SeasonSort> sorts) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
      ),
    ),
    child: Row(
      children: [
        for (final (i, s) in sorts.indexed) ...[
          if (i > 0) const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _sort = s),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        _label(s).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _sort == s ? kAdminAccent : kAdminMuted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    if (_sort == s)
                      Icon(
                        Icons.arrow_upward_rounded,
                        size: 14,
                        color: kAdminAccent,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _row(
    SeasonStatus d,
    SeasonStatusTeam t,
    List<_SeasonSort> sorts,
    bool showId, {
    required bool last,
  }) {
    final tab = switch (_sort) {
      _SeasonSort.phone => TeamStatusTab.phone,
      _SeasonSort.app => TeamStatusTab.invite,
      _SeasonSort.identity => TeamStatusTab.identity,
    };
    return InkWell(
      onTap: () => TeamStatusScreen.open(
        context,
        seasonId: d.seasonId,
        teamId: t.teamId,
        title: t.name,
        tab: tab,
        showId: showId,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 10),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (t.logoUrl.isNotEmpty) ...[
                  WebSafeImage(
                    url: t.logoUrl,
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${t.total} futbolcu',
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, s) in sorts.indexed) ...[
                  if (i > 0) const SizedBox(width: 14),
                  Expanded(child: _cell(t, s)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cell(SeasonStatusTeam t, _SeasonSort s) {
    final v = _value(t, s);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '%${v.pct}',
                style: TextStyle(
                  color: v.color,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${v.done}/${t.total}',
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        AdoptionBar(percent: v.pct, height: 4, color: v.color),
      ],
    );
  }
}

/// Ana sayfada kurucu başkan / bölge sorumlusu / admin için sezon özeti
/// kartı: üç oran ("111/280", yüzde, çubuk); dokununca Sezon Özeti açılır.
/// Yetki yoksa ya da her şey tamamsa görünmez.
class SeasonSummaryHomeCard extends StatefulWidget {
  const SeasonSummaryHomeCard({
    super.key,
    required this.leagueId,
    required this.seasonId,
  });

  final String leagueId;
  final String? seasonId;

  @override
  State<SeasonSummaryHomeCard> createState() => _SeasonSummaryHomeCardState();
}

class _SeasonSummaryHomeCardState extends State<SeasonSummaryHomeCard> {
  SeasonStatus? _data;
  String _key = '';

  @override
  void initState() {
    super.initState();
    TeamAdoption.changes.addListener(_reload);
  }

  @override
  void dispose() {
    TeamAdoption.changes.removeListener(_reload);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SeasonSummaryHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final s = AppSession.of(context).value;
    final on = seasonStatusVisible(s) && widget.leagueId.isNotEmpty;
    final key = on ? '${widget.leagueId}|${widget.seasonId ?? ''}' : '';
    if (key == _key) return;
    _key = key;
    _data = on ? SeasonStatus.cached(widget.leagueId, widget.seasonId) : null;
    _reload();
  }

  void _reload() {
    final key = _key;
    if (key.isEmpty) return;
    SeasonStatus.load(widget.leagueId, widget.seasonId).then((a) {
      if (!mounted || key != _key) return;
      setState(() => _data = a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (_key.isEmpty || d == null || d.total == 0) {
      return const SizedBox.shrink();
    }
    final showId = IdentityAccess.visible(AppSession.of(context).value);
    if (d.complete(withId: showId)) return const SizedBox.shrink();
    Widget cell(String label, int done, Color color) {
      final pct = _pct(done, d.total);
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '%$pct',
                    style: TextStyle(
                      color: color,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      height: 1,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$done/${d.total}',
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
            const SizedBox(height: 5),
            AdoptionBar(percent: pct, height: 5, color: color),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppStyle.c(0xFF1E293B),
        borderRadius: AppStyle.r(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => SeasonStatusScreen.open(
            context,
            leagueId: widget.leagueId,
            seasonId: d.seasonId,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.groups_rounded, color: kAdminAccent, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sezon Özeti',
                            style: TextStyle(
                              color: Color(0xFFE2E8F0),
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            [
                              if (d.seasons.length > 1 &&
                                  d.seasonName.isNotEmpty)
                                d.seasonName,
                              '${d.teams.length} takım',
                              '${d.total} futbolcu',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFFE2E8F0),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    cell('Telefonu kayıtlı', d.phoneOk, kPhoneAmber),
                    const SizedBox(width: 10),
                    cell('Uygulamada', d.registered, kAdminAccent),
                    if (showId) ...[
                      const SizedBox(width: 10),
                      cell('Kimlik onaylı', d.verified, kIdentityBlue),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
