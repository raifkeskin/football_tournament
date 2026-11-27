import '../match/utils/season_match_settings.dart';
import 'package:flutter/material.dart';

import '../home/widgets/home_section_header.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/app_list_row.dart';
import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart' show kAdminMuted;
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/signup_gate.dart';
import '../match/models/match.dart';
import '../match/screens/match_details_screen.dart';
import '../player/widgets/player_card.dart';

/// Turnuvanın Enleri: sezonun sayıları, krallıklar, takımlar ve rekorlar
/// (tournament_records RPC, tek sorgu). Ana sayfada kısa kart, dokununca
/// dört sekmeli ekran. Herkese (misafir dahil) açık; kapı week_goals_enabled.
class TournamentRecords {
  TournamentRecords._();

  static final _cache = <String, Map<String, dynamic>>{};

  static bool on(AppSessionState s) =>
      s.isAdmin || AppSettings.weekGoalsEnabled.value;

  static Map<String, dynamic>? cached(String seasonId) => _cache[seasonId];

  /// Yeni veri gelince artar (önbellekten okuyan kartlar yeniden çizilir).
  static final version = ValueNotifier<int>(0);

  static Future<Map<String, dynamic>?> fetch(String seasonId) async {
    final r = await Supabase.instance.client.rpc(
      'tournament_records',
      params: {'p_season_id': seasonId},
    );
    if (r is! Map) return null;
    final m = Map<String, dynamic>.from(r);
    _cache[seasonId] = m;
    version.value++;
    return m;
  }
}

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String _s(Object? v) => (v ?? '').toString().trim();
Map<String, dynamic> _m(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : const {};
List<Map<String, dynamic>> _l(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is Map) Map<String, dynamic>.from(x),
];

const _card = Color(0xFF141E31);
const _card2 = Color(0xFF1A2740);
const _gold = Color(0xFFF2C14E);
const _silver = Color(0xFFC9D2DE);
const _bronze = Color(0xFFD99A62);

TextStyle _num(double size, [Color color = Colors.white]) => TextStyle(
  color: color,
  fontSize: size,
  fontWeight: FontWeight.w900,
  fontFeatures: const [FontFeature.tabularFigures()],
  height: 1,
);

/// Ana sayfa: turnuva kartı (sayaç, sezon çubuğu, gol kralı, en farklı
/// skor). Misafir çağrısı ayrı: [ClaimProfileCard].
class TournamentInfoCard extends StatefulWidget {
  const TournamentInfoCard({
    super.key,
    required this.seasonId,
    required this.leagueName,
  });

  final String? seasonId;
  final String leagueName;

  @override
  State<TournamentInfoCard> createState() => _TournamentInfoCardState();
}

class _TournamentInfoCardState extends State<TournamentInfoCard> {
  Map<String, dynamic>? _d;

  @override
  void initState() {
    super.initState();
    _d = widget.seasonId == null
        ? null
        : TournamentRecords.cached(widget.seasonId!);
    AppSettings.weekGoalsEnabled.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(TournamentInfoCard old) {
    super.didUpdateWidget(old);
    if (old.seasonId != widget.seasonId) {
      _d = widget.seasonId == null
          ? null
          : TournamentRecords.cached(widget.seasonId!);
      _load();
    }
  }

  @override
  void dispose() {
    AppSettings.weekGoalsEnabled.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final sid = widget.seasonId;
    if (!mounted || sid == null) return;
    if (!TournamentRecords.on(AppSession.of(context).value)) return;
    try {
      final d = await TournamentRecords.fetch(sid);
      if (mounted && sid == widget.seasonId) setState(() => _d = d);
    } catch (_) {}
  }

  void _open() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'TournamentRecordsScreen'),
      builder: (_) => TournamentRecordsScreen(
        seasonId: widget.seasonId!,
        leagueName: widget.leagueName,
        initial: _d,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final d = _d;
    if (!TournamentRecords.on(session) || d == null) {
      return const SizedBox.shrink();
    }
    final c = _m(d['counts']);
    if (_i(c['played']) == 0 && _i(c['teams']) == 0) {
      return const SizedBox.shrink();
    }
    final king = _l(_m(d['boards'])['goals']).firstOrNull;
    final big = _m(d['biggest']);
    final played = _i(c['played']), total = _i(c['total']);
    final perMatch = played == 0 ? 0.0 : _i(c['goals']) / played;
    Widget counter(String v, String l) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: _card2,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          children: [
            Text(v, style: _num(22)),
            const SizedBox(height: 3),
            Text(
              l,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 10,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
    Widget teaser(String label, String value) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: _card2,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 10,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Başlık bandı ve içerik tek kart.
          HomeSectionHeader(
            topGap: 14,
            title: 'TURNUVANIN ENLERİ',
            action: 'Tümü',
            onTap: _open,
            attached: true,
          ),
          Material(
            color: _card,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _open,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        counter('${_i(c['teams'])}', 'TAKIM'),
                        const SizedBox(width: 7),
                        counter('${_i(c['players'])}', 'FUTBOLCU'),
                        const SizedBox(width: 7),
                        counter('${_i(c['goals'])}', 'GOL'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text(
                          'Sezon',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$played / $total maç'
                          '${played > 0 ? ' · maç başı ${perMatch.toStringAsFixed(1).replaceAll('.', ',')} gol' : ''}',
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 6,
                        value: total == 0 ? 0 : played / total,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation(kAdminAccent),
                      ),
                    ),
                    if (king != null || big.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (king != null)
                            teaser(
                              'GOL KRALI',
                              '${_s(king['name'])} · ${_i(king['n'])}',
                            ),
                          if (king != null && big.isNotEmpty)
                            const SizedBox(width: 7),
                          if (big.isNotEmpty)
                            teaser(
                              'EN FARKLI SKOR',
                              '${_i(big['hs'])}-${_i(big['as'])}',
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Misafire "Bu turnuvada oynuyor musun?" kartı (ana sayfada üstte, takım
/// seçiminin altında). ✕ ile 10 gün gizlenir. Turnuva kartının verisi
/// gelince (futbolcu sayısı) çizilir.
class ClaimProfileCard extends StatefulWidget {
  const ClaimProfileCard({super.key, required this.seasonId});

  final String? seasonId;

  @override
  State<ClaimProfileCard> createState() => _ClaimProfileCardState();
}

class _ClaimProfileCardState extends State<ClaimProfileCard> {
  static const _hideKey = 'claim_card_hidden_until';
  static bool? _hiddenCache;
  bool _hidden = _hiddenCache ?? true;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final p = await SharedPreferences.getInstance();
      final until = p.getInt(_hideKey) ?? 0;
      _hiddenCache = DateTime.now().millisecondsSinceEpoch < until;
    } catch (_) {
      _hiddenCache = false;
    }
    if (mounted && _hidden != _hiddenCache) {
      setState(() => _hidden = _hiddenCache!);
    }
  }

  Future<void> _hide() async {
    setState(() => _hidden = true);
    _hiddenCache = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(
        _hideKey,
        DateTime.now().add(const Duration(days: 10)).millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final sid = widget.seasonId;
    if (_hidden ||
        session.user != null ||
        sid == null ||
        !TournamentRecords.on(session)) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<int>(
      valueListenable: TournamentRecords.version,
      builder: (context, _, _) {
        final d = TournamentRecords.cached(sid);
        if (d == null) return const SizedBox.shrink();
        final c = _m(d['counts']);
        if (_i(c['played']) == 0 && _i(c['teams']) == 0) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _card(context, _i(c['players'])),
        );
      },
    );
  }

  Widget _card(BuildContext context, int players) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: const LinearGradient(
          colors: [Color(0xFF123A2C), Color(0xFF0F2A3F)],
        ),
        border: Border.all(color: const Color(0x7322C58B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Bu turnuvada oynuyor musun?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                onPressed: _hide,
                tooltip: 'Kapat',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white54,
                  size: 20,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              players > 0
                  ? '$players futbolcunun golleri, maçları ve kartları hazır.\n'
                        'Profilini 1 dakikada eşleştir.'
                  : 'Golün, maçların ve kartların hazır.\n'
                        'Profilini 1 dakikada eşleştir.',
              style: const TextStyle(
                color: Color(0xFFCFE9DE),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SizedBox(
              height: 42,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF22C58B),
                  foregroundColor: const Color(0xFF04231A),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: () => signupGate(
                  context,
                  kind: GateKind.profile,
                  title: 'Profilini eşleştir',
                  message:
                      'Kayıt olurken kimliğinle turnuvadaki profilin bulunur; '
                      'golün, maçların ve kartların hesabına bağlanır.',
                ),
                child: const Text(
                  'PROFİLİMİ BUL',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Turnuvanın Enleri ekranı: Oyuncular / Takımlar / Rekorlar / Sezon.
class TournamentRecordsScreen extends StatefulWidget {
  const TournamentRecordsScreen({
    super.key,
    required this.seasonId,
    required this.leagueName,
    this.initial,
  });

  final String seasonId;
  final String leagueName;
  final Map<String, dynamic>? initial;

  @override
  State<TournamentRecordsScreen> createState() =>
      _TournamentRecordsScreenState();
}

class _TournamentRecordsScreenState extends State<TournamentRecordsScreen> {
  late Map<String, dynamic>? _d =
      widget.initial ?? TournamentRecords.cached(widget.seasonId);
  int _tab = 0;

  /// Sezonda maçın adamı tutulmuyorsa MAÇIN OYUNCUSU listesi yok.
  late bool _motm = SeasonMotm.cached(widget.seasonId) ?? true;

  @override
  void initState() {
    super.initState();
    SeasonMotm.tracked(widget.seasonId).then((v) {
      if (mounted && v != _motm) setState(() => _motm = v);
    });
    TournamentRecords.fetch(widget.seasonId)
        .then((d) {
          if (mounted && d != null) setState(() => _d = d);
        })
        .catchError((Object _) {});
  }

  Future<void> _openMatch(String id) async {
    if (id.isEmpty) return;
    final nav = Navigator.of(context);
    final isAdmin = AppSession.of(context).value.isAdmin;
    try {
      final row = await Supabase.instance.client
          .from('matches')
          .select()
          .eq('id', id)
          .single();
      if (!mounted) return;
      await nav.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'MatchDetailsScreen'),
          builder: (_) => MatchDetailsScreen(
            match: MatchModel.fromMap(row, id),
            isAdmin: isAdmin,
          ),
        ),
      );
    } catch (_) {}
  }

  void _openPlayer(String id) {
    if (id.isNotEmpty) showPlayerCard(context, playerKey: id);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return AdminPageScaffold(
      title: 'Turnuvanın Enleri',
      body: d == null
          ? Center(child: CircularProgressIndicator(color: kAdminAccent))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Row(
                    children: [
                      for (final (i, t) in const [
                        'Oyuncular',
                        'Takımlar',
                        'Rekorlar',
                        'Sezon',
                      ].indexed) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() => _tab = i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _tab == i ? _gold : _card,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                t,
                                style: TextStyle(
                                  color: _tab == i
                                      ? const Color(0xFF111111)
                                      : kAdminMuted,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
                    children: switch (_tab) {
                      0 => _players(d),
                      1 => _teams(d),
                      2 => _records(d),
                      _ => _season(d),
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(
      t,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w900,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(t, style: const TextStyle(color: kAdminMuted)),
  );

  Widget _avatar(String photo, String name, double size, Color ring) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .take(2)
        .map((e) => e.characters.first)
        .join();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 2),
        color: _card2,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: photo.isNotEmpty
          ? WebSafeImage(url: photo, width: size, height: size)
          : Text(
              initials,
              style: TextStyle(
                color: ring,
                fontWeight: FontWeight.w900,
                fontSize: size * 0.34,
              ),
            ),
    );
  }

  Widget _podium(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return _empty('Henüz gol yok.');
    Widget pod(Map<String, dynamic>? r, Color color, double face, double pad) {
      if (r == null) return const Expanded(child: SizedBox());
      return Expanded(
        child: GestureDetector(
          onTap: () => _openPlayer(_s(r['id'])),
          child: Container(
            padding: EdgeInsets.fromLTRB(6, pad, 6, 10),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(14),
                bottom: Radius.circular(8),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color.withValues(alpha: 0.24), _card],
              ),
            ),
            child: Column(
              children: [
                _avatar(_s(r['photo']), _s(r['name']), face, color),
                const SizedBox(height: 6),
                Text(
                  _s(r['name']),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    height: 1.1,
                  ),
                ),
                Text(
                  _s(r['team']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: kAdminMuted, fontSize: 10.5),
                ),
                const SizedBox(height: 4),
                Text('${_i(r['n'])}', style: _num(24, color)),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        pod(rows.length > 1 ? rows[1] : null, _silver, 46, 14),
        const SizedBox(width: 6),
        pod(rows[0], _gold, 58, 8),
        const SizedBox(width: 6),
        pod(rows.length > 2 ? rows[2] : null, _bronze, 46, 14),
      ],
    );
  }

  Widget _rows(List<Map<String, dynamic>> rows, {int from = 0}) => Column(
    children: [
      for (final (i, r) in rows.skip(from).indexed)
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: kAppListDivider)),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openPlayer(_s(r['id'])),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${i + from + 1}',
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s(r['name']),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_s(r['team']).isNotEmpty)
                            Text(
                              _s(r['team']),
                              style: const TextStyle(
                                color: kAdminMuted,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text('${_i(r['n'])}', style: _num(17)),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  List<Widget> _players(Map<String, dynamic> d) {
    final b = _m(d['boards']);
    final goals = _l(b['goals']), assists = _l(b['assists']);
    final motm = _l(b['motm']);
    return [
      _title('GOL KRALLIĞI'),
      _podium(goals),
      const SizedBox(height: 8),
      _rows(goals, from: 3),
      _title('ASİST'),
      if (assists.isEmpty) _empty('Henüz asist yok.') else _rows(assists),
      if (_motm && motm.isNotEmpty) ...[_title('MAÇIN OYUNCUSU'), _rows(motm)],
    ];
  }

  List<Widget> _teams(Map<String, dynamic> d) {
    final teams = _l(d['teams']);
    if (teams.isEmpty) return [_empty('Henüz takım yok.')];
    List<Map<String, dynamic>> by(int Function(Map<String, dynamic>) k) =>
        [...teams]..sort((a, b) => k(a).compareTo(k(b)));
    final attack = by((t) => -_i(t['gf']));
    final defence = by((t) => _i(t['ga'])).where((t) => _i(t['played']) > 0);
    final fair = by(
      (t) => _i(t['yc']) + 3 * _i(t['rc']),
    ).where((t) => _i(t['played']) > 0);
    Widget row(Map<String, dynamic> t, int i, String value, String sub) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: kAppListDivider)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SizedBox(
                width: 26,
                height: 26,
                child: _s(t['logo']).isEmpty
                    ? const Icon(Icons.shield_outlined, color: kAdminMuted)
                    : WebSafeImage(
                        url: _s(t['logo']),
                        width: 26,
                        height: 26,
                        fit: BoxFit.contain,
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _s(t['name']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(value, style: _num(16)),
                  Text(
                    sub,
                    style: const TextStyle(color: kAdminMuted, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
        );
    return [
      _title('EN GOLCÜ TAKIMLAR'),
      for (final (i, t) in attack.take(5).indexed)
        row(t, i, '${_i(t['gf'])}', '${_i(t['played'])} maç'),
      _title('EN AZ GOL YİYENLER'),
      for (final (i, t) in defence.take(5).indexed)
        row(t, i, '${_i(t['ga'])}', '${_i(t['played'])} maç'),
      _title('FAIR PLAY (EN AZ KART)'),
      for (final (i, t) in fair.take(5).indexed)
        row(t, i, '${_i(t['yc'])} · ${_i(t['rc'])}', 'sarı · kırmızı'),
    ];
  }

  Widget _tile(String label, String value, String sub, {VoidCallback? onTap}) =>
      Material(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontSize: 10.5,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(value, style: _num(22)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _grid(List<Widget> tiles) => LayoutBuilder(
    builder: (context, box) {
      final w = (box.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final t in tiles) SizedBox(width: w, child: t)],
      );
    },
  );

  List<Widget> _records(Map<String, dynamic> d) {
    final big = _m(d['biggest']), most = _m(d['most_goals']);
    final fast = _m(d['fastest']), old = _m(d['oldest_scorer']);
    final hat = _l(d['hattricks']);
    return [
      const SizedBox(height: 8),
      _grid([
        if (big.isNotEmpty)
          _tile(
            'EN FARKLI SKOR',
            '${_i(big['hs'])}-${_i(big['as'])}',
            '${_s(big['home'])} – ${_s(big['away'])}',
            onTap: () => _openMatch(_s(big['match_id'])),
          ),
        if (most.isNotEmpty)
          _tile(
            'EN GOLLÜ MAÇ',
            '${_i(most['hs']) + _i(most['as'])} gol',
            '${_s(most['home'])} ${_i(most['hs'])}-${_i(most['as'])} '
                '${_s(most['away'])}',
            onTap: () => _openMatch(_s(most['match_id'])),
          ),
        if (fast.isNotEmpty)
          _tile(
            'EN HIZLI GOL',
            "${_i(fast['minute'])}'",
            _s(fast['name']),
            onTap: () => _openMatch(_s(fast['match_id'])),
          ),
        if (old.isNotEmpty)
          _tile(
            'EN TECRÜBELİ GOLCÜ',
            '${_i(old['age'])} yaş',
            _s(old['name']),
            onTap: () => _openPlayer(_s(old['id'])),
          ),
      ]),
      _title('HAT-TRICK'),
      if (hat.isEmpty)
        _empty('Henüz hat-trick yok.')
      else
        for (final h in hat)
          Container(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: kAppListDivider)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _openMatch(_s(h['match_id'])),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.sports_soccer_rounded,
                        color: _gold,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _s(h['name']),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        '${_i(h['n'])} gol',
                        style: const TextStyle(
                          color: _gold,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
    ];
  }

  List<Widget> _season(Map<String, dynamic> d) {
    final c = _m(d['counts']);
    final played = _i(c['played']), total = _i(c['total']);
    final next = _m(d['next_match']);
    String nextText = '';
    final nd = DateTime.tryParse(_s(next['date']));
    if (nd != null) {
      final t = _s(next['time']);
      nextText =
          'Sıradaki maç: ${DateFormat('d MMMM EEEE', 'tr_TR').format(nd)}'
          '${t.length >= 5 ? ' ${t.substring(0, 5)}' : ''}';
    }
    return [
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text(
                  'Sezon ilerlemesi',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                Text(
                  '$played / $total maç',
                  style: const TextStyle(color: kAdminMuted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 7,
                value: total == 0 ? 0 : played / total,
                backgroundColor: Colors.white12,
                valueColor: AlwaysStoppedAnimation(kAdminAccent),
              ),
            ),
            if (nextText.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(nextText, style: const TextStyle(color: kAdminMuted)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      _grid([
        _tile('TAKIM', '${_i(c['teams'])}', ''),
        _tile('FUTBOLCU', '${_i(c['players'])}', ''),
        _tile(
          'GOL',
          '${_i(c['goals'])}',
          played == 0
              ? ''
              : 'maç başı ${(_i(c['goals']) / played).toStringAsFixed(1).replaceAll('.', ',')}',
        ),
        _tile('GOL VİDEOSU', '${_i(c['clips'])}', ''),
        _tile('CANLI YAYIN', '${_i(c['streams'])}', 'maç'),
        _tile('FOTOĞRAF', '${_i(c['photos'])}', ''),
        _tile('KART', '${_i(c['cards'])}', 'sarı + kırmızı'),
        if (_i(c['avg_age']) > 0)
          _tile(
            'YAŞ ORTALAMASI',
            '${_i(c['avg_age'])}',
            _i(c['oldest']) > 0 ? 'en tecrübeli ${_i(c['oldest'])}' : '',
          ),
      ]),
    ];
  }
}
