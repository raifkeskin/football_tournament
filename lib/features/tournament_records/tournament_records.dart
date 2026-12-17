import '../match/utils/season_match_settings.dart';

import 'package:flutter/material.dart';

import '../home/widgets/home_section_header.dart';

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/app_list_row.dart';
import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/services/menu_v2.dart';
import '../../core/widgets/admin_form.dart' show kAdminMuted;
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/signup_gate.dart';
import '../match/models/match.dart';
import '../match/screens/match_details_screen.dart';
import '../player/widgets/player_card.dart';
import '../../core/widgets/style_kit.dart';

/// Turnuvanın Enleri: sezonun sayıları, krallıklar, takımlar ve rekorlar
/// (tournament_records RPC, tek sorgu). Ana sayfada kısa kart, dokununca
/// dört sekmeli ekran. Herkese (misafir dahil) açık; kapı week_goals_enabled.
class TournamentRecords {
  TournamentRecords._();

  static final _cache = <String, Map<String, dynamic>>{};

  static bool on(AppSessionState s) =>
      s.isAdmin || AppSettings.weekGoalsEnabled.value;

  static Map<String, dynamic>? cached(String seasonId, [String? regionId]) =>
      _cache[regionId == null ? seasonId : '$seasonId|$regionId'];

  /// Yeni veri gelince artar (önbellekten okuyan kartlar yeniden çizilir).
  static final version = ValueNotifier<int>(0);

  /// [regionId] verilirse yalnız o bölgenin maç ve takımları.
  static Future<Map<String, dynamic>?> fetch(
    String seasonId, [
    String? regionId,
  ]) async {
    final r = await Supabase.instance.client.rpc(
      'tournament_records',
      params: {'p_season_id': seasonId, 'p_region_id': ?regionId},
    );
    if (r is! Map) return null;
    final m = Map<String, dynamic>.from(r);
    _cache[regionId == null ? seasonId : '$seasonId|$regionId'] = m;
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
    this.regionId,
  });

  final String? seasonId;
  final String leagueName;

  /// Ana sayfada seçili bölge: kart ve ekran yalnız o bölgenin bilgileri.
  final String? regionId;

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
        : TournamentRecords.cached(widget.seasonId!, widget.regionId);
    AppSettings.weekGoalsEnabled.addListener(_load);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(TournamentInfoCard old) {
    super.didUpdateWidget(old);
    if (old.seasonId != widget.seasonId || old.regionId != widget.regionId) {
      _d = widget.seasonId == null
          ? null
          : TournamentRecords.cached(widget.seasonId!, widget.regionId);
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
    final rid = widget.regionId;
    if (!mounted || sid == null) return;
    if (!TournamentRecords.on(AppSession.of(context).value)) return;
    try {
      final d = await TournamentRecords.fetch(sid, rid);
      if (mounted && sid == widget.seasonId && rid == widget.regionId) {
        setState(() => _d = d);
      }
    } catch (_) {}
  }

  void _open() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'TournamentRecordsScreen'),
      builder: (_) => TournamentRecordsScreen(
        seasonId: widget.seasonId!,
        leagueName: widget.leagueName,
        initial: _d,
        regionId: widget.regionId,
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
    // Başlamamış turnuvada (oynanmış maç yok) kart görünmez.
    if (_i(c['played']) == 0) return const SizedBox.shrink();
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
                    // Solda hafta (iki satır boyu), sağda 2×2: takım ·
                    // futbolcu / maç · gol. (Yan menüdeki özet buraya taşındı.)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ValueListenableBuilder<HomeSummaryData?>(
                            valueListenable: HomeSummary.current,
                            builder: (_, sum, _) => SizedBox(
                              width: 86,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _card2,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      sum?.week == null ? '–' : '${sum!.week}.',
                                      style: _num(34, kAdminAccent),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'HAFTA',
                                      style: TextStyle(
                                        color: kAdminMuted,
                                        fontSize: 10,
                                        letterSpacing: 0.6,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    counter('${_i(c['teams'])}', 'TAKIM'),
                                    const SizedBox(width: 7),
                                    counter('${_i(c['players'])}', 'FUTBOLCU'),
                                  ],
                                ),
                                const SizedBox(height: 7),
                                Row(
                                  children: [
                                    counter('$played', 'MAÇ'),
                                    const SizedBox(width: 7),
                                    counter('${_i(c['goals'])}', 'GOL'),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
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
    this.regionId,
  });

  final String seasonId;
  final String leagueName;
  final Map<String, dynamic>? initial;

  /// Ana sayfada seçili bölge: bölge sekmeleri yok, yalnız bu bölge.
  final String? regionId;

  @override
  State<TournamentRecordsScreen> createState() =>
      _TournamentRecordsScreenState();
}

class _TournamentRecordsScreenState extends State<TournamentRecordsScreen> {
  late Map<String, dynamic>? _d =
      widget.initial ??
      TournamentRecords.cached(widget.seasonId, widget.regionId);
  int _tab = 0;

  /// Bölgeli sezonda bölgeler (pasif bölge sunucudan gelmez); null = Tümü.
  List<(String, String)> _regions = const [];
  late String? _region = widget.regionId;

  Future<void> _loadRegions() async {
    try {
      final rows = await Supabase.instance.client
          .from('season_regions')
          .select('id, name')
          .eq('season_id', widget.seasonId)
          .order('sort_order', ascending: true)
          .order('name', ascending: true);
      if (!mounted) return;
      setState(
        () => _regions = [
          for (final r in rows as List)
            ('${(r as Map)['id']}', '${r['name'] ?? ''}'.trim()),
        ],
      );
    } catch (_) {}
  }

  void _pickRegion(String? id) {
    if (id == _region) return;
    setState(() {
      _region = id;
      _d = TournamentRecords.cached(widget.seasonId, id);
    });
    TournamentRecords.fetch(widget.seasonId, id)
        .then((d) {
          if (mounted && d != null && _region == id) setState(() => _d = d);
        })
        .catchError((Object _) {});
  }

  Widget _regionLabel() {
    final name = [
      for (final (id, n) in _regions)
        if (id == widget.regionId) n,
    ].firstOrNull;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Row(
        children: [
          const Icon(Icons.place_rounded, size: 15, color: Colors.white54),
          const SizedBox(width: 5),
          Text(
            name,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _regionChips() => SizedBox(
    height: 44,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      children: [
        for (final (id, name) in [(null, 'Tümü'), ..._regions])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: () => _pickRegion(id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _region == id ? Colors.white : _card,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  name,
                  style: TextStyle(
                    color: _region == id
                        ? const Color(0xFF111111)
                        : kAdminMuted,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// Sezonda maçın adamı tutulmuyorsa MAÇIN OYUNCUSU listesi yok.
  late bool _motm = SeasonMotm.cached(widget.seasonId) ?? true;

  @override
  void initState() {
    super.initState();
    SeasonMotm.tracked(widget.seasonId).then((v) {
      if (mounted && v != _motm) setState(() => _motm = v);
    });
    final rid = widget.regionId;
    TournamentRecords.fetch(widget.seasonId, rid)
        .then((d) {
          if (mounted && d != null && _region == rid) setState(() => _d = d);
        })
        .catchError((Object _) {});
    _loadRegions();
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
          builder: (_) => StyleScope(
            child: MatchDetailsScreen(
              match: MatchModel.fromMap(row, id),
              isAdmin: isAdmin,
            ),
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
                // Birden çok (aktif) bölgede: Tümü + bölgeler.
                // Ana sayfadan bölgeyle açıldı: sekme yok, bölge adı.
                if (widget.regionId != null)
                  _regionLabel()
                else if (_regions.length > 1)
                  _regionChips(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Row(
                    children: [
                      // Oyuncu sıralamaları İstatistikler'de; burada yok.
                      for (final (i, t) in const [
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
                      0 => _teams(d),
                      1 => _records(d),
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
        // Sıfır olan bilgi gösterilmez (canlı yayın yoksa kutusu da yok).
        if (_i(c['teams']) > 0) _tile('TAKIM', '${_i(c['teams'])}', ''),
        if (_i(c['players']) > 0) _tile('FUTBOLCU', '${_i(c['players'])}', ''),
        if (_i(c['goals']) > 0)
          _tile(
            'GOL',
            '${_i(c['goals'])}',
            played == 0
                ? ''
                : 'maç başı ${(_i(c['goals']) / played).toStringAsFixed(1).replaceAll('.', ',')}',
          ),
        if (_i(c['clips']) > 0) _tile('GOL VİDEOSU', '${_i(c['clips'])}', ''),
        if (_i(c['streams']) > 0)
          _tile('CANLI YAYIN', '${_i(c['streams'])}', 'maç'),
        if (_i(c['photos']) > 0) _tile('FOTOĞRAF', '${_i(c['photos'])}', ''),
        if (_i(c['cards']) > 0)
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
