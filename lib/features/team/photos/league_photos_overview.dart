import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/web_safe_image.dart';
import 'league_photo_flow.dart';
import 'roster_photo_screen.dart';

// Turnuva fotoğrafları (not 46): oyuncunun turnuva başına fotoğrafları ve
// Yönetim Paneli › Fotoğraf Durumu (takım takım eksikler).

const _ok = Color(0xFF4ADE80);
const _warn = Color(0xFFFBBF24);
const _bad = Color(0xFFF87171);

String _date(Object? v) {
  final d = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

/// Oyuncunun turnuva fotoğrafları: her turnuva bir satır; yetkiliye
/// ÇEK / DEĞİŞTİR.
class PlayerLeaguePhotosScreen extends StatefulWidget {
  const PlayerLeaguePhotosScreen({
    super.key,
    required this.playerId,
    required this.name,
  });

  final String playerId;
  final String name;

  static Future<void> open(
    BuildContext context, {
    required String playerId,
    required String name,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'PlayerLeaguePhotosScreen'),
      builder: (_) => PlayerLeaguePhotosScreen(playerId: playerId, name: name),
    ),
  );

  @override
  State<PlayerLeaguePhotosScreen> createState() =>
      _PlayerLeaguePhotosScreenState();
}

class _PlayerLeaguePhotosScreenState extends State<PlayerLeaguePhotosScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Supabase.instance.client.rpc(
        'player_league_photo_list',
        params: {'p_player_id': widget.playerId},
      );
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final x in (r as List? ?? const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Yüklenemedi.');
    }
  }

  Future<void> _shoot(Map<String, dynamic> r) async {
    final ok = await LeaguePhotoFlow.shoot(
      context,
      playerId: widget.playerId,
      name: widget.name,
      seasonId: r['season_id'].toString(),
      teamId: r['team_id'].toString(),
    );
    if (ok) _load();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final done = rows?.where((r) => r['photo_url'] != null).length ?? 0;
    return AdminPageScaffold(
      title: 'Turnuva Fotoğrafları',
      body: rows == null
          ? Center(
              child: _error != null
                  ? Text(_error!, style: const TextStyle(color: Colors.white70))
                  : CircularProgressIndicator(color: kAdminAccent),
            )
          : rows.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  AppSession.of(context).value.playerId == widget.playerId
                      ? 'Aktif bir turnuva kadron yok.'
                      : 'Bu futbolcunun fotoğrafını ekleyebileceğin aktif '
                            'bir turnuva kadrosu yok. Turnuva fotoğrafını '
                            'turnuva yetkilileri ve futbolcunun takım '
                            'sorumlusu ekler.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.name.toUpperCase(),
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        Text(
                          '$done / ${rows.length}',
                          style: TextStyle(
                            color: done == rows.length ? _ok : _warn,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final r in rows) _row(r),
                ],
              ),
            ),
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final url = r['photo_url']?.toString();
    final has = url != null && url.isNotEmpty;
    final (status, color) = !has
        ? ('Fotoğraf eksik', _bad)
        : r['team_changed'] == true
        ? ('Takım değişti · yenilenmeli', _warn)
        : r['has_cutout'] == true
        ? ('Dekupe hazır', _ok)
        : r['cutout_skipped'] == true
        ? ('Dekupe üretilemedi', _warn)
        : ('Dekupe bekliyor', _warn);
    final canEdit = r['can_edit'] == true;
    return AppListBlock(
      padding: const EdgeInsets.fromLTRB(kAppListSidePad, 10, 12, 10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 64,
              child: has
                  ? WebSafeImage(url: url, fit: BoxFit.cover)
                  : Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: _warn.withValues(alpha: 0.6)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.photo_camera_outlined,
                        color: _warn,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (r['league_name'] ?? '').toString(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    (r['team_name'] ?? '').toString(),
                    (r['season_name'] ?? '').toString(),
                    if (has) '${_date(r['updated_at'])} çekildi',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          if (canEdit)
            has
                ? OutlinedButton(
                    onPressed: () => _shoot(r),
                    child: const Text('Değiştir'),
                  )
                : FilledButton(
                    onPressed: () => _shoot(r),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    child: const Text('Çek'),
                  ),
        ],
      ),
    );
  }
}

/// Yönetim Paneli › Fotoğraf Durumu: turnuva seçilir (son sezon), takım
/// takım eksik fotoğraflar; takıma dokununca Kadro Fotoğrafları.
class LeaguePhotoStatusScreen extends StatefulWidget {
  const LeaguePhotoStatusScreen({super.key});

  @override
  State<LeaguePhotoStatusScreen> createState() =>
      _LeaguePhotoStatusScreenState();
}

class _LeaguePhotoStatusScreenState extends State<LeaguePhotoStatusScreen> {
  final _sb = Supabase.instance.client;
  List<(String, String)> _leagues = const [];
  String? _leagueId;
  String? _seasonId;
  String _seasonName = '';
  List<Map<String, dynamic>>? _rows;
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
      final s = await _sb
          .from('seasons')
          .select('id, name')
          .eq('league_id', leagueId)
          .isFilter('deleted_at', null)
          .order('season_year', ascending: false)
          .limit(1)
          .maybeSingle();
      if (s == null) {
        if (mounted) setState(() => _rows = const []);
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
        'league_photo_status',
        params: {'p_season_id': sid},
      );
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final x in (r as List? ?? const []))
            if (x is Map) Map<String, dynamic>.from(x),
        ];
      });
    } catch (e) {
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

  int _sum(String k) =>
      (_rows ?? const []).fold(0, (a, r) => a + ((r[k] as num?)?.toInt() ?? 0));

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    String leagueName = '';
    for (final l in _leagues) {
      if (l.$1 == _leagueId) leagueName = l.$2;
    }
    return AdminPageScaffold(
      title: 'Fotoğraf Durumu',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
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
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    _stat('${_sum('with_photo')}', 'Çekilmiş', _ok),
                    const SizedBox(width: 8),
                    _stat('${_sum('missing')}', 'Eksik', _bad),
                    const SizedBox(width: 8),
                    _stat('${_sum('pending_cutout')}', 'Dekupe bekliyor', _warn),
                  ],
                ),
              ),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Bu sezonda takım yok.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                )
              else
                for (final r in rows) _teamRow(r),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stat(String v, String label, Color c) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF162033),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            v,
            style: TextStyle(
              color: c,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: kAdminMuted, fontSize: 12),
          ),
        ],
      ),
    ),
  );

  Widget _teamRow(Map<String, dynamic> r) {
    final total = (r['total'] as num?)?.toInt() ?? 0;
    final have = (r['with_photo'] as num?)?.toInt() ?? 0;
    final missing = (r['missing'] as num?)?.toInt() ?? 0;
    final logo = (r['logo_url'] ?? '').toString();
    final ratio = total == 0 ? 0.0 : have / total;
    final region = (r['region_name'] ?? '').toString();
    return InkWell(
      onTap: _seasonId == null
          ? null
          : () async {
              await RosterPhotoScreen.open(
                context,
                seasonId: _seasonId!,
                teamId: r['team_id'].toString(),
                teamName: (r['team_name'] ?? '').toString(),
              );
              _load();
            },
      child: AppListBlock(
        padding: const EdgeInsets.fromLTRB(kAppListSidePad, 12, 12, 12),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: logo.isEmpty
                  ? const Icon(Icons.shield_outlined, color: kAdminMuted)
                  : WebSafeImage(url: logo, fit: BoxFit.contain),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            (r['team_name'] ?? '').toString(),
                            if (region.isNotEmpty) region,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        missing == 0 ? 'Tamam' : '$missing eksik',
                        style: TextStyle(
                          color: missing == 0
                              ? _ok
                              : (missing > 2 ? _bad : _warn),
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                      color: _ok,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, color: kAdminMuted),
          ],
        ),
      ),
    );
  }
}
