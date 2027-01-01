import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_date_picker.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../tournament/kura/kura_live_band.dart' show kuraWhen;
import '../../tournament/kura/kura_screen.dart';
import '../../tournament/kura/kura_service.dart';

// Fikstür kurası v2: hiç maçı olmayan sezonda, gruplar ve takımlar sezondan
// okunur. Tek / çift devre, 1. haftadan başlar; hafta sayısı takım
// sayısından. Tarih + saat planlanır; saatinde yetkili Başlat'a basar,
// sonra otomatik (sunucu) ya da manuel (her top elle). Kura Şampiyonlar
// Yolu ekranında (küre, el) canlı izlenir; sonuç sunucuda çekilir.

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

class _Group {
  const _Group(this.name, this.n);

  final String name;
  final int n;

  int weeks(bool twice) => (n + n % 2 - 1) * (twice ? 2 : 1);
  int matches(bool twice) => n * (n - 1) ~/ 2 * (twice ? 2 : 1);
}

class _DrawLauncherScreenState extends State<DrawLauncherScreen> {
  final _sb = Supabase.instance.client;
  List<(String, String)> _leagues = const [];
  String? _leagueId;
  List<(String, String)> _seasons = const [];
  String? _seasonId;

  Map<String, dynamic>? _info;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  bool _double = false;
  bool _auto = false;
  DateTime? _at;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  AppSessionState get _session => AppSession.of(context).value;

  Future<void> _init() async {
    final s = _session;
    try {
      var q = _sb
          .from('leagues')
          .select('id, name')
          .or('status.is.null,status.neq.passive');
      final ids = s.panelLeagueIds;
      if (ids != null) q = q.inFilter('id', ids.toList());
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
      if (mounted) setState(() => _loading = false);
      return;
    }
    await _selectLeague(pick);
  }

  Future<void> _selectLeague(String leagueId) async {
    setState(() {
      _leagueId = leagueId;
      _seasons = const [];
      _seasonId = null;
      _info = null;
      _error = null;
      _loading = true;
    });
    try {
      final rows = await _sb
          .from('seasons')
          .select('id, name')
          .eq('league_id', leagueId)
          .isFilter('deleted_at', null)
          .order('season_year', ascending: false)
          .order('created_at', ascending: false);
      final s = _session;
      final owner = s.isAdmin || s.ownedLeagueIds.contains(leagueId);
      final regionSeasons = {for (final r in s.ownedRegions) r.seasonId};
      _seasons = [
        for (final r in rows)
          if (owner || regionSeasons.contains(r['id'].toString()))
            (r['id'].toString(), (r['name'] ?? '').toString()),
      ];
      if (_seasons.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      await _selectSeason(_seasons.first.$1);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Yüklenemedi.';
        });
      }
    }
  }

  Future<void> _selectSeason(String seasonId) async {
    setState(() {
      _seasonId = seasonId;
      _info = null;
      _error = null;
      _loading = true;
    });
    await _load();
  }

  Future<void> _load() async {
    final sid = _seasonId;
    if (sid == null) return;
    try {
      final m = await KuraService.fixtureInfo(sid);
      if (!mounted || sid != _seasonId) return;
      final k = m['kura'] as Map?;
      setState(() {
        _info = m;
        _loading = false;
        _double = k != null ? k['double'] == true : m['double'] == true;
        _auto = k != null && k['auto'] == true;
        _at = k == null
            ? null
            : DateTime.tryParse('${k['scheduled_at'] ?? ''}')?.toLocal();
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = KuraService.message(e);
        });
      }
    }
  }

  List<_Group> get _groups => [
    for (final g in (_info?['groups'] as List? ?? const []))
      if (g is Map)
        _Group('${g['name'] ?? ''}', (g['n'] as num?)?.toInt() ?? 0),
  ];

  Map<String, dynamic>? get _kura =>
      (_info?['kura'] as Map?)?.cast<String, dynamic>();

  Future<void> _pickLeague() async {
    final picked = await showAdminOptionPicker<(String, String)>(
      context: context,
      title: 'Turnuva Seçin',
      items: _leagues,
      labelBuilder: (l) => l.$2,
    );
    if (picked != null) _selectLeague(picked.$1);
  }

  Future<void> _pickSeason() async {
    final picked = await showAdminOptionPicker<(String, String)>(
      context: context,
      title: 'Sezon Seçin',
      items: _seasons,
      labelBuilder: (l) => l.$2,
    );
    if (picked != null) _selectSeason(picked.$1);
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final day = await showAppDatePicker(
      context: context,
      initialDate: _at ?? now,
      firstYear: now.year,
      lastYear: now.year + 1,
    );
    if (day == null || !mounted) return;
    final time = await showAppTimeInput(
      context: context,
      title: 'Kura Saati',
      initial: _at == null
          ? null
          : TimeOfDay(hour: _at!.hour, minute: _at!.minute),
    );
    if (time == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!at.isAfter(DateTime.now())) {
      _snack('Kura saati ileri bir zaman olmalı.');
      return;
    }
    setState(() => _at = at);
  }

  void _snack(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> _schedule() async {
    final sid = _seasonId, at = _at;
    if (sid == null) return;
    if (at == null) {
      _snack('Önce kura tarihini ve saatini seçin.');
      return;
    }
    final existing = _kura?['mode'] == 'real';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(existing ? 'Kurayı Güncelle' : 'Fikstür Kurasını Planla'),
        content: Text(
          'Kura saati: ${kuraWhen(at)}\n'
          '${_double ? 'Çift devre' : 'Tek devre'} · '
          '${_auto ? 'Otomatik' : 'Manuel'}\n\n'
          '• Ana sayfada geri sayım bandı çıkar, duyuru haberi düşer.\n'
          '• Saatinde kura ekranından Kurayı Başlat\'a basarsınız; '
          'başlarken turnuvanın futbolcularına bildirim gider.\n'
          '• Sonuç başlattığınız anda sunucuda çekilir; kura bitince '
          'fikstür 1. haftadan başlayarak tarihsiz oluşur.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(existing ? 'Güncelle' : 'Planla'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await KuraService.fixtureSchedule(
        sid,
        at,
        doubleRound: _double,
        auto: _auto,
      );
      await _load();
      if (mounted) _snack('Fikstür kurası planlandı: ${kuraWhen(at)}');
    } catch (e) {
      if (mounted) _snack(KuraService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _prova() async {
    final sid = _seasonId;
    if (sid == null) return;
    setState(() => _busy = true);
    try {
      final m = await KuraService.fixtureProva(
        sid,
        doubleRound: _double,
        auto: _auto,
      );
      if (!mounted) return;
      await KuraScreen.open(context, '${m['id']}', initial: m);
      if (mounted) await _load();
    } catch (e) {
      if (mounted) _snack(KuraService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openKura(String id) async {
    await KuraScreen.open(context, id);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    String name(List<(String, String)> l, String? id) {
      for (final x in l) {
        if (x.$1 == id) return x.$2;
      }
      return '';
    }

    final info = _info;
    return AdminPageScaffold(
      title: 'Fikstür Kurası',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, kAppListBottomPad),
          children: [
            AdminFieldGroup(
              children: [
                AdminSelectRow(
                  icon: Icons.emoji_events_outlined,
                  label: 'Turnuva',
                  value: name(_leagues, _leagueId),
                  placeholder: 'Turnuva seçin',
                  onTap: _leagues.length > 1 ? _pickLeague : null,
                ),
                AdminSelectRow(
                  icon: Icons.calendar_view_month_rounded,
                  label: 'Sezon',
                  value: name(_seasons, _seasonId),
                  placeholder: 'Sezon yok',
                  onTap: _seasons.length > 1 ? _pickSeason : null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: CircularProgressIndicator(color: kAdminAccent),
                ),
              )
            else if (_error != null)
              _note(_error!)
            else if (info == null)
              _note('Bu turnuvada sezon yok.')
            else
              ..._body(info),
          ],
        ),
      ),
    );
  }

  Widget _note(String text, {Color color = Colors.white70}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 4),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: color, fontSize: 14, height: 1.35),
    ),
  );

  List<Widget> _body(Map<String, dynamic> info) {
    final kura = _kura;
    final eligible = info['eligible'] == true;
    final real = kura != null && kura['mode'] == 'real';
    final live = kura != null && kura['status'] == 'live';
    final groups = _groups;
    final out = <Widget>[];

    if (kura != null) {
      final at = DateTime.tryParse('${kura['scheduled_at'] ?? ''}')?.toLocal();
      out.add(
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF87171).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFFF87171).withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !real
                          ? 'Prova sürüyor'
                          : live
                          ? 'Fikstür kurası canlı'
                          : 'Fikstür kurası planlandı',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (real && !live && at != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          kuraWhen(at),
                          style: const TextStyle(
                            color: Color(0xFFFCA5A5),
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: () => _openKura('${kura['id']}'),
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  foregroundColor: kAdminOnAccent,
                ),
                child: const Text('Kurayı Aç'),
              ),
            ],
          ),
        ),
      );
    }

    if (!eligible) {
      out.add(_note('${info['reason'] ?? 'Bu sezonda kura çekilemez.'}'));
      return out;
    }
    if (live && real) return out;

    final twice = _double;
    final weeks = groups.fold<int>(
      0,
      (a, g) => g.weeks(twice) > a ? g.weeks(twice) : a,
    );
    final matches = groups.fold<int>(0, (a, g) => a + g.matches(twice));
    out.addAll([
      _label('GRUPLAR'),
      for (final g in groups)
        AppListBlock(
          padding: const EdgeInsets.fromLTRB(kAppListSidePad, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  g.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                '${g.n} takım${g.n.isOdd ? ' · her hafta 1 bay' : ''}',
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
        ),
      const SizedBox(height: 18),
      _label('DEVRE'),
      _segments(
        ['Tek Devre', 'Çift Devre'],
        twice ? 1 : 0,
        (i) => setState(() => _double = i == 1),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(
          '1. haftadan başlar · $weeks hafta · $matches maç',
          style: const TextStyle(color: Colors.white60, fontSize: 13),
        ),
      ),
      const SizedBox(height: 18),
      _label('KURA ÇEKİMİ'),
      _segments(
        ['Manuel', 'Otomatik'],
        _auto ? 1 : 0,
        (i) => setState(() => _auto = i == 1),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(
          _auto
              ? 'Saatinde yetkili Başlat\'a basar; toplar kendiliğinden çekilir.'
              : 'Saatinde yetkili Başlat\'a basar ve her topu kendisi çeker.',
          style: const TextStyle(color: Colors.white60, fontSize: 13),
        ),
      ),
      const SizedBox(height: 14),
      AdminFieldGroup(
        children: [
          AdminSelectRow(
            icon: Icons.event_rounded,
            label: 'Kura tarihi ve saati',
            value: _at == null ? null : kuraWhen(_at!),
            placeholder: 'Tarih ve saat seçin',
            onTap: _pickTime,
          ),
        ],
      ),
      const SizedBox(height: 18),
      AdminPrimaryButton(
        label: real ? 'Kurayı Güncelle' : 'Kurayı Planla',
        icon: Icons.casino_rounded,
        busy: _busy,
        onPressed: _busy ? null : _schedule,
      ),
      const SizedBox(height: 10),
      AdminSecondaryButton(
        label: 'Prova Başlat',
        onPressed: _busy ? null : _prova,
      ),
      _note(
        'Prova hemen başlar, yalnız yetkililer görür; sonuç kaydedilmez.',
        color: Colors.white54,
      ),
    ]);
    return out;
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      t,
      style: const TextStyle(
        color: Colors.white54,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _segments(List<String> items, int sel, ValueChanged<int> onTap) => Row(
    children: [
      for (final (i, t) in items.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: () => onTap(i),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              backgroundColor: i == sel ? kAdminAccent : null,
              foregroundColor: i == sel ? kAdminOnAccent : Colors.white70,
              side: BorderSide(
                color: i == sel
                    ? kAdminAccent
                    : Colors.white.withValues(alpha: 0.2),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            child: Text(t),
          ),
        ),
      ],
    ],
  );
}
