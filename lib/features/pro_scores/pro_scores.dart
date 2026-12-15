import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/utils/string_utils.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'pro_match_detail_screen.dart';
import 'pro_standings.dart';
import '../../core/services/app_style.dart';
import '../../core/widgets/style_kit.dart';

/// Profesyonel lig maçı (sunucu `pro_matches`; API-Football'dan dakikada bir
/// `pro_sync_tick` doldurur). Logo yok: takım rengi `pro_team_colors`.
class ProMatch {
  const ProMatch({
    required this.id,
    required this.leagueId,
    required this.leagueName,
    required this.kickoff,
    required this.status,
    required this.elapsed,
    required this.homeId,
    required this.homeName,
    required this.awayId,
    required this.awayName,
    required this.homeGoals,
    required this.awayGoals,
    required this.events,
    this.referee = '',
    this.venue = '',
    this.city = '',
    this.round = '',
  });

  final String referee;
  final String venue;
  final String city;

  /// "Regular Season - 12" gibi; [weekText] okunur hâli.
  final String round;

  /// "12. Hafta" (bilinmiyorsa API'nin yazdığı).
  String get weekText {
    final m = RegExp(r'Regular Season - (\d+)').firstMatch(round);
    return m == null ? round : '${m.group(1)}. Hafta';
  }

  final int id;
  final int leagueId;
  final String leagueName;
  final DateTime kickoff;
  final String status;
  final int? elapsed;
  final int? homeId;
  final String homeName;
  final int? awayId;
  final String awayName;
  final int? homeGoals;
  final int? awayGoals;
  final List<ProEvent> events;

  static const _live = {'1H', '2H', 'ET', 'LIVE', 'HT', 'BT', 'P'};
  static const _final = {'FT', 'AET', 'PEN'};

  bool get isLive => _live.contains(status);
  bool get isFinal => _final.contains(status);
  bool get notStarted => status == 'NS' || status == 'TBD';

  /// Skor ("2-1"); başlamadıysa saat.
  String get scoreText => homeGoals == null || awayGoals == null
      ? _hm(kickoff)
      : '$homeGoals-$awayGoals';

  /// Durum: 67' · İY · MS · Ertelendi …
  String get statusText => switch (status) {
    '1H' || '2H' || 'LIVE' => "${elapsed ?? ''}'",
    'HT' => 'İY',
    'ET' => "Uzatma ${elapsed ?? ''}'",
    'BT' => 'Ara',
    'P' => 'Penaltılar',
    'FT' => 'MS',
    'AET' => 'Uzt. sonu',
    'PEN' => 'Pen. sonu',
    'PST' => 'Ertelendi',
    'CANC' => 'İptal',
    'SUSP' || 'INT' => 'Durdu',
    'ABD' => 'Yarıda kaldı',
    _ => _hm(kickoff),
  };

  static String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static ProMatch? parse(Map r) {
    final k = DateTime.tryParse((r['kickoff'] ?? '').toString())?.toLocal();
    if (k == null) return null;
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return ProMatch(
      id: n(r['fixture_id']) ?? 0,
      leagueId: n(r['league_id']) ?? 0,
      leagueName: (r['league_name'] ?? '').toString(),
      kickoff: k,
      status: (r['status'] ?? 'NS').toString(),
      elapsed: n(r['elapsed']),
      homeId: n(r['home_id']),
      homeName: (r['home_name'] ?? '').toString(),
      awayId: n(r['away_id']),
      awayName: (r['away_name'] ?? '').toString(),
      homeGoals: n(r['home_goals']),
      awayGoals: n(r['away_goals']),
      events: [
        for (final e in (r['events'] as List? ?? const []))
          if (e is Map) ProEvent.parse(e),
      ],
      referee: (r['referee'] ?? '').toString(),
      venue: (r['venue'] ?? '').toString(),
      city: (r['city'] ?? '').toString(),
      round: (r['round'] ?? '').toString(),
    );
  }
}

/// Maç olayı: gol, kart, değişiklik, VAR.
class ProEvent {
  const ProEvent({
    required this.minute,
    required this.extra,
    required this.teamId,
    required this.type,
    required this.detail,
    required this.player,
    required this.assist,
  });

  final int minute;
  final int? extra;
  final int? teamId;
  final String type;
  final String detail;
  final String player;
  final String assist;

  String get minuteText =>
      extra == null || extra == 0 ? "$minute'" : "$minute+$extra'";

  static ProEvent parse(Map e) {
    int? n(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return ProEvent(
      minute: n(e['m']) ?? 0,
      extra: n(e['x']),
      teamId: n(e['t']),
      type: (e['type'] ?? '').toString(),
      detail: (e['d'] ?? '').toString(),
      player: (e['p'] ?? '').toString(),
      assist: (e['a'] ?? '').toString(),
    );
  }
}

/// Bugünün maçları ve takım renkleri; oturumda önbellekli (ekran açılır
/// açılmaz son bilinen hâl çizilir).
class ProScores {
  ProScores._();

  static final today = ValueNotifier<List<ProMatch>?>(null);
  static Map<int, (Color, Color)> _colors = {};
  static DateTime? _loadedAt;

  /// Admin her zaman; diğerleri `pro_scores_enabled` açıkken.
  static bool visibleFor(AppSessionState s) =>
      s.isAdmin || AppSettings.proScoresEnabled.value;

  /// Maç takviminde gün seçici: admin her zaman; diğerleri
  /// `pro_week_enabled` açıkken.
  static bool weekVisibleFor(AppSessionState s) =>
      s.isAdmin || AppSettings.proWeekEnabled.value;

  /// Bugün dışındaki günlerin maçları (gün başı → liste); oturumda önbellek.
  static final Map<DateTime, List<ProMatch>> _days = {};
  static final Map<DateTime, DateTime> _dayLoadedAt = {};

  static List<ProMatch>? cachedDay(DateTime day) => _days[day];

  /// [day] (gün başı, cihaz saati) maçları; 5 dk içinde yeniden okunmaz.
  static Future<List<ProMatch>> loadDay(
    DateTime day, {
    bool force = false,
  }) async {
    final last = _dayLoadedAt[day];
    final hit = _days[day];
    if (!force &&
        hit != null &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 5)) {
      return hit;
    }
    try {
      final sb = Supabase.instance.client;
      final (rows, _) = await (
        sb
            .from('pro_matches')
            .select()
            .gte('kickoff', day.toUtc().toIso8601String())
            .lt(
              'kickoff',
              DateTime(
                day.year,
                day.month,
                day.day + 1,
              ).toUtc().toIso8601String(),
            )
            .order('kickoff', ascending: true),
        _loadColors(),
      ).wait;
      final list = [
        for (final r in rows)
          if (ProMatch.parse(r) case final m?)
            if (AppSettings.proLeagueOn(m.leagueId)) m,
      ];
      _days[day] = list;
      _dayLoadedAt[day] = DateTime.now();
      return list;
    } catch (_) {
      return hit ?? const [];
    }
  }

  static Future<void> _loadColors() async {
    if (_colors.isNotEmpty) return;
    final colors = await Supabase.instance.client
        .from('pro_team_colors')
        .select('team_id, c1, c2');
    _colors = {
      for (final c in colors)
        if (_hex(c['c1']) != null)
          (c['team_id'] as num).toInt(): (
            _hex(c['c1'])!,
            _hex(c['c2']) ?? _hex(c['c1'])!,
          ),
    };
  }

  static (Color, Color) colorsOf(int? teamId) =>
      _colors[teamId] ?? (const Color(0xFF64748B), const Color(0xFF94A3B8));

  static Color? _hex(Object? v) {
    final s = (v ?? '').toString().replaceAll('#', '').trim();
    if (s.length != 6) return null;
    final x = int.tryParse(s, radix: 16);
    return x == null ? null : Color(0xFF000000 | x);
  }

  /// Bugünün (cihaz saatine göre) maçları; [force] değilse 50 sn içinde
  /// yeniden okunmaz.
  static Future<void> refresh({bool force = false}) async {
    final last = _loadedAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 50)) {
      return;
    }
    _loadedAt = DateTime.now();
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    try {
      final sb = Supabase.instance.client;
      final (rows, colors) = await (
        sb
            .from('pro_matches')
            .select()
            .gte('kickoff', start.toUtc().toIso8601String())
            .lt('kickoff', end.toUtc().toIso8601String())
            .order('kickoff'),
        _colors.isEmpty
            ? sb.from('pro_team_colors').select('team_id, c1, c2')
            : Future.value(const <Map<String, dynamic>>[]),
      ).wait;
      if (colors.isNotEmpty) {
        _colors = {
          for (final c in colors)
            if (_hex(c['c1']) != null)
              (c['team_id'] as num).toInt(): (
                _hex(c['c1'])!,
                _hex(c['c2']) ?? _hex(c['c1'])!,
              ),
        };
      }
      today.value = [
        for (final r in rows)
          if (ProMatch.parse(r) case final m?)
            if (AppSettings.proLeagueOn(m.leagueId)) m,
      ];
    } catch (_) {
      // Okunamazsa son bilinen hâl kalır.
    }
  }

  /// Canlı ya da yakında başlayacak maç varsa sık yenilenir.
  static bool get busy {
    final list = today.value ?? const <ProMatch>[];
    final now = DateTime.now();
    return list.any(
      (m) =>
          m.isLive ||
          (m.notStarted &&
              now.isAfter(m.kickoff.subtract(const Duration(minutes: 5))) &&
              now.isBefore(m.kickoff.add(const Duration(minutes: 130)))),
    );
  }
}

/// İki renkli takım noktası (logo yerine).
class ProTeamDot extends StatelessWidget {
  const ProTeamDot({
    super.key,
    required this.teamId,
    this.size = 12,
    this.logoUrl,
  });

  final int? teamId;
  final double size;

  /// Amblem adresi (puan durumu); verilmezse takım numarasından kurulur.
  final String? logoUrl;

  /// Amblemler: admin her zaman; diğerleri `pro_logos_enabled` açıkken.
  static bool logosFor(BuildContext context) {
    if (AppSettings.proLogosEnabled.value) return true;
    try {
      return AppSession.of(context).value.isAdmin;
    } catch (_) {
      return false;
    }
  }

  Widget _dot() {
    final (a, b) = ProScores.colorsOf(teamId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [a, a, b, b],
          stops: const [0, 0.5, 0.5, 1],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = (logoUrl ?? '').isNotEmpty
        ? logoUrl!
        : (teamId != null && teamId! > 0)
        ? 'https://media.api-sports.io/football/teams/$teamId.png'
        : '';
    if (url.isEmpty || !logosFor(context)) return _dot();
    // Amblem noktadan biraz büyük çizilir (küçük boyda seçilsin).
    final s = size < 20 ? size + 6 : size;
    return SizedBox(
      width: s,
      height: s,
      child: CachedNetworkImage(
        imageUrl: url,
        width: s,
        height: s,
        fit: BoxFit.contain,
        memCacheWidth: (s * 3).round(),
        fadeInDuration: Duration.zero,
        placeholder: (_, _) => Center(child: _dot()),
        errorWidget: (_, _, _) => Center(child: _dot()),
      ),
    );
  }
}

/// Ana sayfada sponsor şeridinin altında kayan skor şeridi. Bugün maç yoksa
/// hiç görünmez. Dokununca [ProScoresScreen].
class ProScoresTicker extends StatefulWidget {
  const ProScoresTicker({super.key});

  @override
  State<ProScoresTicker> createState() => _ProScoresTickerState();
}

class _ProScoresTickerState extends State<ProScoresTicker> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ProScores.refresh();
    // Canlı maç varken dakikada bir, yoksa 10 dakikada bir.
    _timer = Timer.periodic(const Duration(minutes: 1), (t) {
      if (ProScores.busy || t.tick % 10 == 0) ProScores.refresh(force: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static const _gap = 11.0;

  static final _divider = Container(
    width: 1,
    height: 16,
    color: Colors.white.withValues(alpha: 0.18),
  );

  Widget _item(ProMatch m) {
    const name = TextStyle(
      color: Colors.white,
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ProTeamDot(teamId: m.homeId),
            const SizedBox(width: 5),
            Text(m.homeName, style: name),
            const SizedBox(width: 6),
            // Başlamamış maçta saat iki takımın ortasında.
            Text(
              m.notStarted ? m.statusText : m.scoreText,
              style: TextStyle(
                color: m.notStarted ? kAdminMuted : Colors.white,
                fontSize: m.notStarted ? 12 : 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 6),
            Text(m.awayName, style: name),
            const SizedBox(width: 5),
            ProTeamDot(teamId: m.awayId),
            if (!m.notStarted) ...[
              const SizedBox(width: 6),
              Text(
                m.statusText,
                style: TextStyle(
                  color: m.isLive ? const Color(0xFFF87171) : kAdminMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<ProMatch>?>(
      valueListenable: ProScores.today,
      builder: (context, list, _) {
        if (list == null || list.isEmpty) return const SizedBox.shrink();
        // Canlılar önde.
        final sorted = [...list]
          ..sort((a, b) {
            if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
            return a.kickoff.compareTo(b.kickoff);
          });
        final live = sorted.any((m) => m.isLive);
        return Material(
          color: AppStyle.c(0xFF0F172A),
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: 'ProScoresScreen'),
                builder: (_) => StyleScope(child: const ProScoresScreen()),
              ),
            ),
            child: Container(
              height: 34,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    height: double.infinity,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    color: live ? const Color(0xFFDC2626) : kAdminAccent,
                    child: Text(
                      live ? 'CANLI' : 'BUGÜN',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _Marquee(
                      builder: (loop) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Maçlar arasında, iki maçın tam ortasında ince
                          // dik ayraç; kayan şeritte son maçla bir sonraki
                          // kopyanın ilk maçı arasında da.
                          const SizedBox(width: _gap),
                          for (final (i, m) in sorted.indexed) ...[
                            if (i > 0) ...[
                              const SizedBox(width: _gap),
                              _divider,
                              const SizedBox(width: _gap),
                            ],
                            _item(m),
                          ],
                          // Ayraç yalnız kayarken (son maç ile kopyanın
                          // ilk maçı arasında).
                          if (loop) ...[const SizedBox(width: _gap), _divider],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// İçerik sığmıyorsa sola doğru sürekli kayar (iki kopya yan yana);
/// sığıyorsa tek kopya durur. [builder] kayıp kaymadığını alır.
class _Marquee extends StatefulWidget {
  const _Marquee({required this.builder});

  final Widget Function(bool loop) builder;

  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _first = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// Saniyede kayma (piksel).
  static const _speed = 38.0;

  /// İçerik ekrana sığmıyor: ikinci kopya çizilir ve kayar.
  bool _loop = false;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (!_scroll.hasClients || dt <= 0 || dt > 0.5) return;
    final w = _first.currentContext?.size?.width ?? 0;
    final view = _scroll.position.viewportDimension;
    // Tek kopyanın genişliği ölçülür; kayarken sondaki ayraç kadar uzar,
    // eşik için kayma durumuna göre bakılır.
    final loop = _loop ? w > view - 1 : w > view;
    if (loop != _loop) {
      setState(() => _loop = loop);
      if (!loop && _scroll.offset != 0) _scroll.jumpTo(0);
      return;
    }
    if (!loop) {
      if (_scroll.offset != 0) _scroll.jumpTo(0);
      return;
    }
    var x = _scroll.offset + _speed * dt;
    if (x >= w) x -= w;
    _scroll.jumpTo(x);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: widget.builder(false),
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        children: [
          KeyedSubtree(key: _first, child: widget.builder(_loop)),
          if (_loop) widget.builder(true),
        ],
      ),
    );
  }
}

/// Bugünün maçları; maça dokununca olaylar (gol, kart, değişiklik).
class ProScoresScreen extends StatefulWidget {
  const ProScoresScreen({super.key});

  @override
  State<ProScoresScreen> createState() => _ProScoresScreenState();
}

class _ProScoresScreenState extends State<ProScoresScreen> {
  Timer? _timer;

  /// Seçili gün (gün başı); bugün dışında [_dayList] gösterilir.
  late DateTime _day = _today();
  List<ProMatch>? _dayList;

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool get _isToday => _day == _today();

  Future<void> _pick(DateTime d) async {
    setState(() {
      _day = d;
      _dayList = ProScores.cachedDay(d);
    });
    if (d == _today()) return;
    final list = await ProScores.loadDay(d);
    if (mounted && _day == d) setState(() => _dayList = list);
  }

  Future<void> _reload() async {
    if (_isToday) return ProScores.refresh(force: true);
    final d = _day;
    final list = await ProScores.loadDay(d, force: true);
    if (mounted && _day == d) setState(() => _dayList = list);
  }

  static const _wd = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
  static const _mo = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  String _dayWord(DateTime d) {
    final diff = DateTime.utc(d.year, d.month, d.day)
        .difference(DateTime.utc(_today().year, _today().month, _today().day))
        .inDays;
    return switch (diff) {
      0 => 'Bugün',
      1 => 'Yarın',
      -1 => 'Dün',
      _ => _wd[d.weekday - 1],
    };
  }

  /// Dün · Bugün · Yarın (ücretsiz paket yalnız bu üç günü verir).
  Widget _dayStrip() {
    final t = _today();
    final days = [
      for (var i = -1; i <= (AppSettings.proPlanEnabled.value ? 6 : 1); i++)
        DateTime(t.year, t.month, t.day + i),
    ];
    // Pro pakette 8 gün: kaydırılan dar düğmeler (gün adı + tarih).
    if (days.length > 3) {
      return SizedBox(
        height: 56,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          itemCount: days.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) =>
              SizedBox(width: 66, child: _dayChip(days[i], compact: true)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Row(
        children: [
          for (var i = 0; i < days.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(child: _dayChip(days[i])),
          ],
        ],
      ),
    );
  }

  Widget _dayChip(DateTime d, {bool compact = false}) {
    final sel = d == _day;
    return InkWell(
      borderRadius: AppStyle.r(12),
      onTap: () => _pick(d),
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: sel ? kAdminAccent : AppStyle.c(0xFF1E293B),
          borderRadius: AppStyle.r(12),
        ),
        alignment: Alignment.center,
        child: Text(
          compact
              ? '${_dayWord(d)}\n${d.day} ${_mo[d.month - 1].substring(0, 3)}'
              : '${_dayWord(d)} · ${d.day} ${_mo[d.month - 1]}',
          textAlign: TextAlign.center,
          maxLines: compact ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: sel ? Colors.white : kAdminMuted,
            fontSize: compact ? 11.5 : 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    ProScores.refresh(force: true);
    // Lig başlığındaki "Puan Durumu ›" için (10 dk önbellek).
    ProStandings.refresh();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (ProScores.busy) ProScores.refresh(force: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _row(ProMatch m) {
    const name = TextStyle(
      color: Colors.white,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    return InkWell(
      borderRadius: AppStyle.r(14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'ProMatchDetailScreen'),
          builder: (_) => StyleScope(child: ProMatchDetailScreen(match: m)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      m.homeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: name,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ProTeamDot(teamId: m.homeId, size: 14),
                ],
              ),
            ),
            SizedBox(
              width: 76,
              child: Column(
                children: [
                  Text(
                    m.notStarted ? m.statusText : m.scoreText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (!m.notStarted)
                    Text(
                      m.statusText,
                      style: TextStyle(
                        color: m.isLive ? const Color(0xFFF87171) : kAdminMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  ProTeamDot(teamId: m.awayId, size: 14),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      m.awayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: name,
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

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    return AdminPageScaffold(
      title: 'Profesyonel Ligler',
      actions: [
        if (ProStandings.visibleFor(session))
          AdminBarAction(
            icon: Icons.leaderboard_rounded,
            tooltip: 'Puan Durumu',
            onPressed: () => ProStandingsScreen.open(context),
          ),
      ],
      body: ValueListenableBuilder<List<ProMatch>?>(
        valueListenable: ProScores.today,
        builder: (context, todayList, _) {
          final week = ProScores.weekVisibleFor(session);
          final isToday = !week || _isToday;
          final list = isToday ? todayList : _dayList;
          final matches = list ?? const <ProMatch>[];
          final dayLabel = isToday
              ? 'BUGÜN'
              : '${_day.day} ${_mo[_day.month - 1]} ${_dayWord(_day)}'.trUpper;
          // Türkiye ligleri önce, sonra büyük 5 lig (bilinmeyen sona).
          const order = [203, 204, 206, 2, 3, 848, 39, 140, 135, 78, 61];
          int rank(int id) {
            final i = order.indexOf(id);
            return i < 0 ? order.length : i;
          }

          final sorted = [...matches]
            ..sort((a, b) {
              final c = rank(a.leagueId).compareTo(rank(b.leagueId));
              return c != 0 ? c : a.kickoff.compareTo(b.kickoff);
            });
          final byLeague = <int, List<ProMatch>>{};
          for (final m in sorted) {
            (byLeague[m.leagueId] ??= []).add(m);
          }
          final body = RefreshIndicator(
            color: kAdminAccent,
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                14,
                12,
                14,
                kAdminFabClearance,
              ),
              children: [
                if (list != null && matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: Text(
                      isToday ? 'Bugün maç yok.' : 'Bu gün maç yok.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kAdminMuted),
                    ),
                  ),
                for (final e in byLeague.entries) ...[
                  const SizedBox(height: 4),
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppStyle.c(0xFF1E293B),
                      borderRadius: AppStyle.r(14),
                    ),
                    child: Column(
                      children: [
                        _ProLeagueHeader(
                          leagueId: e.key,
                          fallbackName: e.value.first.leagueName,
                          dayLabel: dayLabel,
                          standings: ProStandings.visibleFor(session),
                        ),
                        for (var i = 0; i < e.value.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          _row(e.value[i]),
                        ],
                      ],
                    ),
                  ),
                ],
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    'Skorlar maç sırasında birkaç dakikada bir güncellenir. '
                    'Maça dokununca olaylar, kadrolar ve istatistikler açılır.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          );
          if (!week) return body;
          return Column(
            children: [
              _dayStrip(),
              Expanded(child: body),
            ],
          );
        },
      ),
    );
  }
}

/// Maç takviminde lig başlığı: lig renginde kısaltma rozeti, ad, ülke · gün;
/// puan durumu varsa sağda "Puan Durumu ›" ve başlığa dokununca tablo açılır.
class _ProLeagueHeader extends StatelessWidget {
  const _ProLeagueHeader({
    required this.leagueId,
    required this.fallbackName,
    required this.dayLabel,
    required this.standings,
  });

  final int leagueId;
  final String fallbackName;
  final String dayLabel;
  final bool standings;

  // Lig id → (kısaltma, renk, ad, ülke).
  static const _meta = <int, (String, Color, String, String)>{
    203: ('SL', Color(0xFFE30A17), 'Süper Lig', 'Türkiye'),
    204: ('1L', Color(0xFFB91C1C), '1. Lig', 'Türkiye'),
    206: ('TK', Color(0xFFDC2626), 'Türkiye Kupası', 'Türkiye'),
    2: ('ŞL', Color(0xFF1D3B8F), 'Şampiyonlar Ligi', 'UEFA'),
    3: ('AL', Color(0xFFF26B1D), 'Avrupa Ligi', 'UEFA'),
    848: ('KL', Color(0xFF16A34A), 'Konferans Ligi', 'UEFA'),
    39: ('PL', Color(0xFF5B2A86), 'Premier Lig', 'İngiltere'),
    140: ('LL', Color(0xFFEE2523), 'La Liga', 'İspanya'),
    135: ('SA', Color(0xFF0A5BC4), 'Serie A', 'İtalya'),
    78: ('BL', Color(0xFFD20515), 'Bundesliga', 'Almanya'),
    61: ('L1', Color(0xFF1E3A8A), 'Ligue 1', 'Fransa'),
  };

  @override
  Widget build(BuildContext context) {
    final m = _meta[leagueId];
    final color = m?.$2 ?? kAdminAccent;
    final code =
        m?.$1 ??
        (fallbackName.isEmpty ? '?' : fallbackName.characters.first.trUpper);
    final name = m?.$3 ?? fallbackName;
    final sub = [if (m != null) m.$4, dayLabel].join(' · ');
    return ValueListenableBuilder<Map<int, List<ProStanding>>?>(
      valueListenable: ProStandings.table,
      builder: (context, table, _) {
        final hasTable = standings && (table?[leagueId]?.isNotEmpty ?? false);
        return InkWell(
          onTap: hasTable
              ? () => ProStandingsScreen.open(context, leagueId: leagueId)
              : null,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  color.withValues(alpha: 0.32),
                  color.withValues(alpha: 0.06),
                ],
              ),
              border: Border(
                left: BorderSide(color: color, width: 3),
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: AppStyle.r(8),
                  ),
                  child: Text(
                    code,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasTable) ...[
                  const SizedBox(width: 8),
                  const Text(
                    'Puan Durumu',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white70,
                    size: 20,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
