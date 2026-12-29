import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_style.dart';
import '../../../core/services/data_versions.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/style_kit.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/team_crest.dart';
import '../../match/models/match.dart';
import '../../match/screens/match_details_screen.dart';

/// Sezondaki Play-Off ağacı (`playoff_brackets`; taslak yalnız yetkiliye).
class PlayoffBracketRef {
  const PlayoffBracketRef({
    required this.id,
    required this.name,
    required this.status,
    required this.groupId,
    required this.version,
    this.third = false,
  });

  final String id;
  final String name;
  final String status;
  final String? groupId;
  final int version;

  /// 3.lük maçı var mı (answers.third).
  final bool third;

  bool get isDraft => status != 'published';

  static PlayoffBracketRef fromMap(Map<String, dynamic> m) => PlayoffBracketRef(
    id: m['id'].toString(),
    name: (m['name'] ?? '').toString(),
    status: (m['status'] ?? '').toString(),
    groupId: m['group_id']?.toString(),
    version: (m['version'] as num?)?.toInt() ?? 0,
    third: (m['answers'] is Map) && (m['answers'] as Map)['third'] == true,
  );
}

/// Ağaçta / ana sayfada takım adı: kısa ad, yoksa "Master(lar)" atılmış ad.
String playoffSideName(Map<String, dynamic> s) {
  final short = (s['short'] ?? '').toString().trim();
  return short.isNotEmpty ? short : shortTeamName((s['name'] ?? '').toString());
}

/// Bekleyen tarafın adayları: kaynak eşleşmenin bilinen takımları
/// ("Yıldız / Aras galibi" → Yıldız ve Aras armaları).
List<Map<String, dynamic>> playoffSideCandidates(
  Map<String, dynamic> view,
  String nodeId,
  int side,
) {
  final key = side == 0 ? 'h' : 'a';
  for (final e in (view['edges'] as List? ?? const [])) {
    if (e is! Map || e['to'] != nodeId || e['side'] != key) continue;
    for (final n in (view['nodes'] as List? ?? const [])) {
      if (n is! Map || n['id'] != e['from']) continue;
      return [
        for (final x in (n['sides'] as List? ?? const []))
          if (x is Map && x['name'] != null) Map<String, dynamic>.from(x),
      ];
    }
  }
  return const [];
}

const playoffBracketColumns =
    'id,name,status,group_id,version,season_id,created_at,answers';

/// Sezonun Play-Off ağaçları (tablo yoksa boş).
Future<List<PlayoffBracketRef>> loadPlayoffBrackets(String seasonId) async {
  try {
    final rows = await Supabase.instance.client
        .from('playoff_brackets')
        .select(playoffBracketColumns)
        .eq('season_id', seasonId)
        .order('created_at');
    return [for (final r in rows) PlayoffBracketRef.fromMap(r)];
  } catch (_) {
    return const [];
  }
}

/// Sunucunun hazırladığı ağacı çizer (`playoff_view`): kutular, çizgiler,
/// yazılar sunucudan gelir; burada formata özel mantık yoktur. Bilinmeyen
/// öğe türleri atlanır (yeni türler eski sürümü bozmaz).
class ServerBracketView extends StatefulWidget {
  const ServerBracketView({
    super.key,
    required this.bracketId,
    required this.seasonId,
    required this.seasonMatches,
    this.refreshKey,
    this.onBanner,
    this.bannerAction,
    this.onNode,
    this.header,
    this.preview,
  });

  final String bracketId;
  final String seasonId;

  /// Sezonun maçları: maç detayını açmak ve değişince ağacı tazelemek için.
  final List<Map<String, dynamic>> seasonMatches;

  /// Ağaç satırı değişince (ör. sürüm) yeniden okumak için.
  final Object? refreshKey;

  /// Yetkili (web): uyarı düğmesi ve kutuya dokununca işlem.
  final void Function(Map<String, dynamic> banner, Map<String, dynamic> view)?
  onBanner;
  final String Function(Map<String, dynamic> banner)? bannerAction;
  final void Function(Map<String, dynamic> node, Map<String, dynamic> view)?
  onNode;

  /// Ağacın üstüne eklenecek (ör. yetkili araç çubuğu).
  final Widget Function(Map<String, dynamic> view)? header;

  /// Hazır görünüm (sihirbaz önizlemesi): sunucuya sorulmaz.
  final Map<String, dynamic>? preview;

  @override
  State<ServerBracketView> createState() => ServerBracketViewState();
}

class ServerBracketViewState extends State<ServerBracketView> {
  static final Map<String, Map<String, dynamic>> _memory = {};

  Map<String, dynamic>? _view;

  /// Çizilen görünüm (afiş için); yüklenmediyse null.
  Map<String, dynamic>? get view => _view;
  String? _error;
  String _sig = '';
  Timer? _debounce;

  String get _cacheKey => 'playoff_view|${widget.bracketId}';

  @override
  void initState() {
    super.initState();
    _sig = _matchSig();
    if (widget.preview != null) {
      _view = widget.preview;
    } else {
      _view = _memory[widget.bracketId];
      _load(initial: true);
    }
  }

  @override
  void didUpdateWidget(covariant ServerBracketView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (widget.preview != null) {
      if (!identical(widget.preview, old.preview)) {
        setState(() => _view = widget.preview);
      }
      return;
    }
    final sig = _matchSig();
    if (sig != _sig || widget.refreshKey != old.refreshKey) {
      _sig = sig;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 350), reload);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Ağacın maçlarının özeti: değişince yeniden okunur.
  String _matchSig() {
    final b = StringBuffer();
    for (final m in widget.seasonMatches) {
      if (m['playoff_bracket_id']?.toString() != widget.bracketId) continue;
      b
        ..write(m['id'])
        ..write(m['status'])
        ..write(m['home_score'])
        ..write(m['away_score'])
        ..write(m['home_pens'])
        ..write(m['away_pens'])
        ..write(m['home_team_id'])
        ..write(m['away_team_id'])
        ..write(m['match_date'])
        ..write(m['match_time'])
        ..write(m['cup_round'])
        ..write(m['deleted_at'])
        ..write('|');
    }
    return b.toString();
  }

  Future<void> reload() => _load();

  Future<void> _load({bool initial = false}) async {
    final scopes = ['season:${widget.seasonId}'];
    if (initial && _view == null) {
      final disk = await VersionedCache.peek(_cacheKey);
      if (disk is Map && VersionedCache.servable(_cacheKey) && mounted) {
        final v = Map<String, dynamic>.from(disk);
        _memory[widget.bracketId] = v;
        setState(() => _view = v);
      }
    }
    if (initial &&
        _view != null &&
        await VersionedCache.unchanged(_cacheKey, scopes)) {
      return;
    }
    try {
      final stampF = DataVersions.stamp(scopes);
      final res = await Supabase.instance.client.rpc(
        'playoff_view',
        params: {'p_id': widget.bracketId},
      );
      final v = res == null
          ? null
          : Map<String, dynamic>.from(
              res is String ? jsonDecode(res) as Map : res as Map,
            );
      if (v != null) {
        _memory[widget.bracketId] = v;
        unawaited(
          VersionedCache.save(_cacheKey, v, await stampF, persist: true),
        );
      }
      if (mounted) {
        setState(() {
          _view = v;
          _error = v == null ? 'Play-Off ağacı görüntülenemiyor.' : null;
        });
      }
    } catch (e) {
      if (mounted && _view == null) {
        setState(() => _error = 'Play-Off ağacı yüklenemedi.');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Çizim
  // ---------------------------------------------------------------------------

  static const double boxW = 172;
  static const double colGap = 34;
  static const double titleH = 18;
  static const double rowLineH = 24;
  static const double footH = 16;
  static const double boxH = titleH + rowLineH * 2 + footH + 10;
  static const double rowH = boxH + 14;
  static const double headH = 34;

  static Color get _card => AppStyle.c(0xFF1E293B);
  static Color get _line => AppStyle.c(0xFF334155);
  static const _muted = Color(0xFF94A3B8);
  static const _gold = Color(0xFFFBBF24);
  static const _warn = Color(0xFFF59E0B);
  static const _red = Color(0xFFF87171);
  static Color get _accent => kAdminAccent;

  static List<Map<String, dynamic>> _list(dynamic v) => [
    if (v is List)
      for (final e in v)
        if (e is Map) Map<String, dynamic>.from(e),
  ];

  static double _num(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  Color _tone(String? t) => switch (t) {
    'warn' => _warn,
    'live' => _red,
    'info' => const Color(0xFF60A5FA),
    _ => _muted,
  };

  @override
  Widget build(BuildContext context) {
    final v = _view;
    if (v == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: _error != null
              ? Text(_error!, style: const TextStyle(color: Colors.white54))
              : const CircularProgressIndicator(),
        ),
      );
    }
    final champ = v['champion'] is Map
        ? Map<String, dynamic>.from(v['champion'] as Map)
        : null;
    final banners = _list(v['banners']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.header != null) widget.header!(v),
        if (champ != null) _champion(champ),
        for (final b in banners) _banner(b, v),
        _tree(v),
      ],
    );
  }

  Widget _champion(Map<String, dynamic> c) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: _gold.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _gold.withValues(alpha: 0.5)),
    ),
    child: Row(
      children: [
        const Icon(Icons.emoji_events_rounded, color: _gold, size: 26),
        const SizedBox(width: 10),
        TeamCrest(
          name: (c['name'] ?? '').toString(),
          logoUrl: (c['logo'] ?? '').toString(),
          size: 26,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            (c['name'] ?? '').toString(),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ),
        const Text(
          'Şampiyon',
          style: TextStyle(color: _gold, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _banner(Map<String, dynamic> b, Map<String, dynamic> v) {
    final color = _tone(b['tone']?.toString());
    final action = widget.onBanner != null && widget.bannerAction != null
        ? widget.bannerAction!(b)
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(Icons.casino_outlined, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              (b['text'] ?? '').toString(),
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
          if (action.isNotEmpty)
            TextButton(
              onPressed: () => widget.onBanner!(b, v),
              child: Text(action),
            ),
        ],
      ),
    );
  }

  Widget _tree(Map<String, dynamic> v) {
    final cols = _list(v['columns']);
    final nodes = [
      for (final n in _list(v['nodes']))
        if (n['type'] == 'tie') n,
    ];
    final rows = _num(v['rows']).clamp(1, 512).toDouble();
    final colCount = cols.isEmpty ? 1 : cols.length;
    final width = colCount * boxW + (colCount - 1) * colGap + 8;
    final height = headH + rows * rowH;
    double left(num x) => x * (boxW + colGap);
    double top(num y) => headH + y * rowH;
    final pos = {
      for (final n in nodes)
        n['id'].toString(): Offset(left(_num(n['x'])), top(_num(n['y']))),
    };
    // Simetrik çizgiler: kaynaklar kutu ortasından çıkar, iki kaynak
    // aradaki boşluğun ortasında birleşip hedef kutunun ortasına girer.
    final done = {for (final n in nodes) n['id'].toString(): n['done'] == true};
    final bySrc = <String, List<(Offset, bool)>>{};
    final targets = <String, Offset>{};
    for (final e in _list(v['edges'])) {
      final from = e['from']?.toString();
      final to = e['to']?.toString();
      final a = pos[from];
      final b = pos[to];
      if (a == null || b == null) continue;
      targets[to!] = Offset(b.dx, b.dy + boxH / 2);
      (bySrc[to] ??= []).add((
        Offset(a.dx + boxW, a.dy + boxH / 2),
        done[from] == true,
      ));
    }
    final links = [for (final t in targets.entries) (bySrc[t.key]!, t.value)];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _ElbowPainter(links, _line, _accent)),
            ),
            for (final c in cols)
              Positioned(
                left: left(_num(c['x'])),
                top: 0,
                width: boxW,
                height: headH - 6,
                child: _colHead(c),
              ),
            for (final n in nodes)
              Positioned(
                left: pos[n['id'].toString()]!.dx,
                top: pos[n['id'].toString()]!.dy,
                width: boxW,
                height: boxH,
                child: _node(n, v),
              ),
          ],
        ),
      ),
    );
  }

  Widget _colHead(Map<String, dynamic> c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(
        (c['title'] ?? '').toString(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: _accent,
          fontWeight: FontWeight.w800,
          fontSize: 12.5,
        ),
      ),
      if ((c['sub'] ?? '').toString().isNotEmpty)
        Text(
          c['sub'].toString(),
          style: const TextStyle(color: _muted, fontSize: 10.5),
        ),
    ],
  );

  Widget _node(Map<String, dynamic> n, Map<String, dynamic> v) {
    final sides = _list(n['sides']);
    final badges = _list(n['badges']);
    final live = badges.any((b) => b['tone'] == 'live');
    final title = (n['title'] ?? '').toString();
    final head = title.isNotEmpty || badges.isNotEmpty;
    final box = Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: live ? _red.withValues(alpha: 0.7) : _line,
          width: live ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (head)
            SizedBox(
              height: titleH,
              child: Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  for (final b in badges.take(2))
                    Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: _tone(
                          b['tone']?.toString(),
                        ).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        (b['text'] ?? '').toString(),
                        style: TextStyle(
                          color: _tone(b['tone']?.toString()),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          for (final (i, s) in sides.take(2).indexed)
            _side(s, playoffSideCandidates(v, n['id'].toString(), i)),
          SizedBox(
            height: footH,
            child: Text(
              (n['foot'] ?? '').toString(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _muted, fontSize: 10),
            ),
          ),
        ],
      ),
    );
    final hasMatch = _list(n['legs']).isNotEmpty;
    if (widget.onNode == null && !hasMatch) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => widget.onNode != null
            ? widget.onNode!(n, v)
            : openNodeMatch(context, n),
        child: box,
      ),
    );
  }

  Widget _side(Map<String, dynamic> s, List<Map<String, dynamic>> from) {
    final name = s['name'] == null ? null : playoffSideName(s);
    final hint = s['hint']?.toString();
    final win = s['win'] == true;
    final out = s['out'] == true;
    final lost = s['win'] == false || out;
    final tag = (s['tag'] ?? '').toString();
    // Çekilen / elenen taraf: soluk ve gri (bulanık değil).
    Widget faded(Widget w) => !out
        ? w
        : Opacity(
            // Okunur kalır; yalnız soluk ve gri + "Çekildi" etiketi.
            opacity: 0.6,
            child: ColorFiltered(
              colorFilter: const ColorFilter.matrix(_kGrey),
              child: w,
            ),
          );
    final score = s['score'];
    final pens = s['pens'];
    final color = win
        ? Colors.white
        : lost
        ? _muted
        : Colors.white.withValues(alpha: 0.9);
    return SizedBox(
      height: rowLineH,
      child: Row(
        children: [
          if (name != null) ...[
            faded(
              TeamCrest(
                name: name,
                logoUrl: (s['logo'] ?? '').toString(),
                size: 16,
              ),
            ),
            const SizedBox(width: 6),
          ] else if (from.isNotEmpty) ...[
            // Bekleyen taraf: adayların armaları üst üste.
            SizedBox(
              width: 16.0 + 9 * (from.length - 1),
              height: 16,
              child: Stack(
                children: [
                  for (final (i, c) in from.indexed)
                    Positioned(
                      left: 9.0 * i,
                      child: TeamCrest(
                        name: playoffSideName(c),
                        logoUrl: (c['logo'] ?? '').toString(),
                        size: 16,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: faded(
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: name ?? hint ?? '',
                      style: name == null && from.isEmpty
                          ? const TextStyle(
                              color: _muted,
                              fontStyle: FontStyle.italic,
                              fontSize: 11.5,
                            )
                          : name == null
                          ? TextStyle(
                              color: Colors.white.withValues(alpha: 0.75),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            )
                          : TextStyle(
                              color: color,
                              fontSize: 12.5,
                              fontWeight: win
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (tag.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: _red.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                tag,
                style: const TextStyle(
                  color: _red,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          if (score != null)
            Text(
              pens != null ? '$score ($pens)' : '$score',
              style: TextStyle(
                color: win ? _accent : color,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
        ],
      ),
    );
  }

  /// Kutunun maçını açar (rövanşta ayak seçilir).
  void openNodeMatch(BuildContext context, Map<String, dynamic> n) {
    final legs = _list(n['legs']);
    if (legs.isEmpty) return;
    if (legs.length == 1) {
      _openMatch(legs.first['match_id']?.toString());
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppStyle.c(0xFF0F172A),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final l in legs)
              ListTile(
                leading: const Icon(Icons.sports_soccer, color: _muted),
                title: Text(
                  (l['label'] ?? 'Maç').toString(),
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Text(
                  [l['score'], l['when']].whereType<String>().join(' · '),
                  style: const TextStyle(color: _muted),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openMatch(l['match_id']?.toString());
                },
              ),
          ],
        ),
      ),
    );
  }

  void _openMatch(String? id) {
    if (id == null) return;
    final m = widget.seasonMatches
        .where((e) => e['id']?.toString() == id)
        .firstOrNull;
    if (m == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'MatchDetailsScreen'),
        builder: (_) => StyleScope(
          child: MatchDetailsScreen(
            match: MatchModel.fromMap(m, id),
            isAdmin: AppSession.of(context).value.isAdmin,
          ),
        ),
      ),
    );
  }
}

const _kGrey = <double>[
  0.33, 0.33, 0.33, 0, 0, //
  0.33, 0.33, 0.33, 0, 0, //
  0.33, 0.33, 0.33, 0, 0, //
  0, 0, 0, 1, 0,
];

/// Kaynaklardan hedefe simetrik çizgiler; biten eşleşmenin kolu vurgulu.
class _ElbowPainter extends CustomPainter {
  _ElbowPainter(this.links, this.color, this.accent);

  final List<(List<(Offset, bool)>, Offset)> links;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    Paint pen(bool on) => Paint()
      ..color = on ? accent.withValues(alpha: 0.85) : color
      ..strokeWidth = on ? 1.8 : 1.4
      ..style = PaintingStyle.stroke;
    for (final (srcs, to) in links) {
      final right = srcs.map((e) => e.$1.dx).reduce((a, b) => a > b ? a : b);
      final xm = (right + to.dx) / 2;
      for (final (a, on) in srcs) {
        if (srcs.length == 1 && (a.dy - to.dy).abs() < 0.5) {
          canvas.drawLine(a, to, pen(on));
          continue;
        }
        canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(xm, a.dy)
            ..lineTo(xm, to.dy),
          pen(on),
        );
      }
      canvas.drawLine(Offset(xm, to.dy), to, pen(false));
    }
  }

  @override
  bool shouldRepaint(covariant _ElbowPainter old) =>
      old.links != links || old.color != color || old.accent != accent;
}
