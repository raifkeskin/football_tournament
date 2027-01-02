import 'dart:async';

import 'package:flutter/material.dart';

import 'attendance_home_card.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/league_photos.dart';
import '../../../core/services/service_locator.dart';
import '../../match/models/match.dart';
import '../../match/utils/match_clock.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/data_versions.dart';
import '../../../core/services/image_upload_service.dart';
import '../../../core/services/photo_save.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/widgets/youtube_player_page.dart';
import '../../match/widgets/youtube_find_sheet.dart';
import '../../news/week_awards.dart';
import '../../referees/referee_widgets.dart';
import '../../share/match_day_posters.dart';
import '../../share/match_player_poster.dart';
import '../../share/poster_v2_kit.dart';
import '../../share/poster_background.dart';
import '../../share/player_season_poster.dart';
import '../../player/widgets/player_card.dart';
import '../../share/poster_design_prefs.dart';
import '../../share/poster_share.dart';
import '../../share/poster_look.dart';
import '../../share/standings_poster_designs.dart'
    show PosterChoices, TemplatePoster, posterLookForLeague;
import '../../share/team_result_poster.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/services/active_tournament.dart';
import '../../../core/services/menu_v2.dart';
import '../screens/main_navigator.dart';
import '../../match/summary/match_summary_strip.dart';
import '../../match/widgets/match_summary_band.dart' show MatchSummaryPill;
import '../../week_goals/week_goals_service.dart';
import '../../week_goals/week_goals_strip.dart';
import '../../identity/my_identity.dart';
import 'my_todo.dart';
import '../../user_clips/user_clip_row.dart';
import '../../../core/services/app_style.dart';

/// Ana sayfada "Bu hafta sen": giriş yapan futbolcunun son maçı (son 7 gün,
/// bu turnuvada) için kart. Üstte gol/asist manşeti (yoksa doğrudan maç
/// sonucu), altta sezon şeridi. Arada, yalnız varsa, kaydırmalı sekmeler:
/// o hafta aldığı Haftanın Enleri ödülleri, gol videoları, maçın
/// fotoğrafları. Kartın boyu içeriğe göre; sabit boş alan yok.
/// Yeni özellik: admin her zaman, diğerleri my_week_enabled açıksa.
class MyWeekCard extends StatefulWidget {
  const MyWeekCard({super.key, required this.leagueId, this.nextActions});

  final String leagueId;

  /// BU HAFTA sekmesinde seçili maçın altında esame / katılım düğmeleri
  /// (ana sayfa verir; seçili turnuva dışındaki maçta da, takım sorumlusuna;
  /// gösterilecek bir şey yoksa null döner).
  final Widget? Function(String matchId, String homeId, String awayId)?
  nextActions;

  /// BU HAFTA sekmesi: bugün + önümüzdeki 7 günün maçları (bütün
  /// turnuvalar); açıkken futbolcuda ayrı Sıradaki Maç kartı çıkmaz.
  static bool upcomingFor(AppSessionState s) =>
      s.isAdmin || AppSettings.myWeekUpcomingEnabled.value;

  /// Kart ana sayfada görünsün mü (selamlamadaki profil kısayolu da aynı
  /// anahtarla açılır).
  static bool enabledFor(AppSessionState s) =>
      s.isAdmin || AppSettings.myWeekEnabled.value;

  /// Kartın altındaki maç afişi kısayolu (yeni özellik: admin her zaman,
  /// diğerleri my_week_poster_enabled açıksa).
  static bool posterFor(AppSessionState s) =>
      s.isAdmin || AppSettings.myWeekPosterEnabled.value;

  /// BUGÜN sekmesi: futbolcunun bugün başlamamış maçları ve maç günü
  /// afişleri (yeni özellik: admin her zaman, diğerleri match_day_enabled).
  static bool matchDayFor(AppSessionState s) =>
      s.isAdmin || AppSettings.matchDayEnabled.value;

  /// Kartın içerikle göründüğü turnuva (yoksa null). Yeni ana sayfada
  /// selamlama, kart varken sadeleşir (ad ve fotoğraf kartın şeridinde).
  static final shownFor = ValueNotifier<String?>(null);

  @override
  State<MyWeekCard> createState() => _MyWeekCardState();
}

class _Goal {
  const _Goal({
    required this.id,
    required this.label,
    required this.assist,
    this.videoId,
    this.start = 0,
    this.end = 0,
    this.clipUrl,
    this.storyUrl,
    this.save = false,
  });

  final String id;
  final String label;
  final bool assist;

  /// Kalecinin onaylı kurtarış anı (gol/asist değil).
  final bool save;
  final String? videoId;
  final int start;
  final int end;
  final String? clipUrl;
  final String? storyUrl;
}

/// BUGÜN sekmesindeki bir maç (my_today; her turnuvadan).
class _Today {
  const _Today({
    required this.id,
    required this.leagueId,
    required this.leagueName,
    required this.leagueLogo,
    required this.week,
    required this.date,
    required this.time,
    required this.pitch,
    required this.homeId,
    required this.awayId,
    required this.homeName,
    required this.awayName,
    this.homeShort = '',
    this.awayShort = '',
    required this.homeLogo,
    required this.awayLogo,
    required this.myTeam,
    required this.teamColor,
    required this.pollOpen,
    this.pollId = '',
    required this.answer,
    required this.form,
    required this.teamPlayed,
    required this.teamPoints,
    required this.played,
    required this.goals,
    required this.assists,
    required this.teamPhoto,
    this.cupName = '',
    this.cupRound = '',
  });

  final String id;
  final String leagueId;
  final String leagueName;
  final String leagueLogo;
  final int? week;

  /// Eleme maçında kupa ve tur adı (afişte hafta yerine tur); lig maçında ''.
  final String cupName;
  final String cupRound;
  final DateTime date;

  /// "22:15" (boş olabilir).
  final String time;
  final String pitch;
  final String homeId;
  final String awayId;
  final String homeName;
  final String awayName;

  /// Takımın kısa adı (teams.short_name; satırlarda, varsa).
  final String homeShort;
  final String awayShort;
  final String homeLogo;
  final String awayLogo;
  final String myTeam;
  final Color teamColor;

  /// Takımına katılım anketi açılmış mı; cevabı ('yes' / 'no' / null).
  final bool pollOpen;

  /// Açık anketin kimliği (Sana Özel'den doğrudan yanıt için).
  final String pollId;
  final String? answer;
  final List<String> form;
  final int teamPlayed;
  final int teamPoints;
  final int played;
  final int goals;
  final int assists;
  final String teamPhoto;

  /// Başlama anı (İstanbul saati; cihaz saat dilimi Türkiye varsayılır).
  DateTime? get kickoff {
    final p = time.split(':');
    if (p.length < 2) return null;
    final h = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    if (h == null || m == null) return null;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  static Color _hex(Object? v) {
    final s = (v ?? '').toString().replaceAll('#', '').trim();
    final n = int.tryParse(s.length == 6 ? 'FF$s' : s, radix: 16);
    return n == null ? const Color(0xFF0B5D1E) : Color(n);
  }

  static _Today? fromJson(Map<String, dynamic> j) {
    final date = DateTime.tryParse((j['match_date'] ?? '').toString());
    if (date == null) return null;
    final home = j['home'] is Map ? j['home'] as Map : const {};
    final away = j['away'] is Map ? j['away'] as Map : const {};
    final poll = j['poll'] is Map ? j['poll'] as Map : null;
    final season = j['season'] is Map ? j['season'] as Map : const {};
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return _Today(
      id: (j['id'] ?? '').toString(),
      leagueId: (j['league_id'] ?? '').toString(),
      leagueName: (j['league_name'] ?? '').toString(),
      leagueLogo: (j['league_logo'] ?? '').toString(),
      week: (j['week'] as num?)?.toInt(),
      cupName: (j['cup_name'] ?? '').toString(),
      cupRound: (j['cup_round'] ?? '').toString(),
      date: date,
      time: (j['match_time'] ?? '').toString().trim(),
      pitch: (j['pitch'] ?? '').toString(),
      homeId: (home['id'] ?? '').toString(),
      awayId: (away['id'] ?? '').toString(),
      homeName: (home['name'] ?? '').toString(),
      awayName: (away['name'] ?? '').toString(),
      homeShort: (home['short_name'] ?? '').toString().trim(),
      awayShort: (away['short_name'] ?? '').toString().trim(),
      homeLogo: (home['logo_url'] ?? '').toString(),
      awayLogo: (away['logo_url'] ?? '').toString(),
      myTeam: (j['my_team'] ?? '').toString(),
      teamColor: _hex(j['my_team_color']),
      pollOpen: poll != null,
      pollId: (poll?['id'] ?? '').toString(),
      answer: poll?['answer']?.toString(),
      form: [
        if (j['form'] is List)
          for (final x in j['form'] as List) x.toString(),
      ],
      teamPlayed: n(j['team_played']),
      teamPoints: n(j['team_points']),
      played: n(season['played']),
      goals: n(season['goals']),
      assists: n(season['assists']),
      teamPhoto: (j['team_photo'] ?? '').toString(),
    );
  }
}

class _Week {
  const _Week({
    this.leagueId = '',
    this.leagueName = '',
    this.homeShort = '',
    this.awayShort = '',
    required this.id,
    required this.week,
    this.cupName = '',
    this.cupRound = '',
    required this.mineHome,
    required this.homeName,
    required this.awayName,
    this.homeId = '',
    this.awayId = '',
    this.homeFull = '',
    this.awayFull = '',
    required this.homeLogo,
    required this.awayLogo,
    required this.hs,
    required this.as,
    required this.events,
    this.awards = const [],
    this.photos = const [],
    this.photoTotal = 0,
    this.played = 0,
    this.wins = 0,
    this.seasonGoals = 0,
    this.seasonAssists = 0,
    this.rank,
    this.groups = 1,
    this.cards = const [],
    this.seasonYellows = 0,
    this.seasonReds = 0,
    this.banLeft = 0,
    this.banNext = '',
    this.keeper = false,
    this.saves = const [],
    this.seasonSaves = 0,
    this.seasonClean = 0,
  });

  /// Kaleci (ana mevki ya da sezonda esamede kaleci olarak başladı):
  /// manşette ve şeritte kurtarışlar da sayılır.
  final bool keeper;

  /// Bu maçtaki onaylı kurtarış anları (yalnız kalecide dolu kullanılır).
  final List<_Goal> saves;
  final int seasonSaves;

  /// Sezonda kaleci olarak başlayıp gol yemeden bitirdiği maçlar.
  final int seasonClean;

  /// Manşette gösterilen kurtarış sayısı (kaleci değilse 0).
  int get saveCount => keeper ? saves.length : 0;

  /// Manşet var mı (gol / asist / kalecide kurtarış).
  bool get hasHeadline => events.isNotEmpty || saveCount > 0;

  /// Bu maçta gördüğü kartlar (kırmızı mı, dakika etiketi).
  final List<({bool red, String label})> cards;

  /// Sezondaki sarı/kırmızı kart sayısı (sıfırsa şeritte gösterilmez).
  final int seasonYellows;
  final int seasonReds;

  /// Süren onaylı ceza: kalan maç ve takımının sıradaki maçı.
  final int banLeft;
  final String banNext;

  /// Maçın turnuvası (çoklu turnuvada etiket ve afiş için).
  final String leagueId;
  final String leagueName;

  /// Takımın kısa adı (teams.short_name; satırlarda, varsa).
  final String homeShort;
  final String awayShort;

  /// Maç kimliği (karta dokununca maç detayı açılır).
  final String id;
  final int? week;

  /// Eleme maçında kupa ve tur adı (afişte hafta yerine tur); lig maçında ''.
  final String cupName;
  final String cupRound;

  /// Futbolcunun takımı ev sahibi mi (bilinmiyorsa null).
  final bool? mineHome;

  /// Sezon toplamları ve takımının grup sırası (alt şerit).
  final int played;
  final int wins;
  final int seasonGoals;
  final int seasonAssists;
  final int? rank;
  final int groups;
  final String homeName;
  final String awayName;

  /// Takım kimlikleri ve kısaltılmamış adları (maç afişi için).
  final String homeId;
  final String awayId;
  final String homeFull;
  final String awayFull;
  final String homeLogo;
  final String awayLogo;
  final int hs;
  final int as;
  final List<_Goal> events;

  /// O hafta Haftanın Enleri'nde aldığı ödüller (ör. "HAFTANIN OYUNCUSU").
  final List<({String title, Color color, String mark})> awards;

  /// Maçın fotoğrafları (albüm; sunucudan en fazla 24, sıralı).
  final List<String> photos;

  /// Maçtaki toplam fotoğraf sayısı ([photos] kısaltılmış olabilir).
  final int photoTotal;

  int get goals => events.where((e) => !e.assist).length;
  int get assists => events.where((e) => e.assist).length;
  List<_Goal> get clips => [
    for (final e in events)
      if ((e.videoId ?? '').isNotEmpty) e,
    if (keeper)
      for (final e in saves)
        if ((e.videoId ?? '').isNotEmpty) e,
  ];
}

class _MyWeekCardState extends State<MyWeekCard> {
  /// Turnuva + futbolcu → son yüklenen (ekrana dönüşte anında görünsün).
  static final Map<String, _Week?> _cache = {};

  /// Futbolcu → bugünkü maçlar (BUGÜN sekmesi; turnuvadan bağımsız).
  static final Map<String, List<_Today>> _todayCache = {};

  final _sb = Supabase.instance.client;
  String? _pid;
  _Week? _data;
  List<_Today> _today = const [];

  /// Geri sayım ve başlayan maçın sekmeden düşmesi için.
  Timer? _ticker;

  /// Başlamış bugünkü maçların canlı skoru (maç detayındaki gibi anlık):
  /// maç kimliği → (ev, deplasman, durum). Biten maç [_ended]'e girer,
  /// sekme GEÇEN MAÇ'a döner.
  final Map<String, (int, int, MatchStatus)> _live = {};
  // Canlı dakika için maçın son hali (MatchClock).
  final Map<String, MatchModel> _liveMatch = {};
  final Map<String, StreamSubscription<MatchModel>> _liveSubs = {};
  final Set<String> _ended = {};

  /// "● CANLI 37'" — dakika bilinmiyorsa yalnız "● CANLI".
  String _canliLabel(_Today t) {
    final m = _liveMatch[t.id];
    final min = m == null ? null : MatchClock.liveMinute(m);
    return min == null ? '● CANLI' : '● CANLI $min';
  }

  void _ensureLive(_Today t) {
    if (t.id.isEmpty || _liveSubs.containsKey(t.id) || _ended.contains(t.id)) {
      return;
    }
    _liveSubs[t.id] = ServiceLocator.matchService.watchMatch(t.id).listen((m) {
      if (!mounted || m.id.isEmpty) return;
      if (m.status == MatchStatus.finished ||
          m.status == MatchStatus.cancelled ||
          m.status == MatchStatus.postponed) {
        _liveSubs.remove(t.id)?.cancel();
        setState(() {
          _ended.add(t.id);
          _live.remove(t.id);
          _liveMatch.remove(t.id);
        });
        final pid = _pid;
        if (pid != null) {
          _load(pid);
          if (_multi) _loadOthers(pid);
        }
        return;
      }
      // Başlama saati geçti ama maç başlatılmadı: CANLI yazılmaz.
      if (m.status != MatchStatus.live && m.status != MatchStatus.halftime) {
        if (_live.containsKey(t.id)) {
          setState(() {
            _live.remove(t.id);
            _liveMatch.remove(t.id);
          });
        }
        return;
      }
      _liveMatch[t.id] = m;
      final v = (m.homeScore, m.awayScore, m.status);
      if (_live[t.id] != v) setState(() => _live[t.id] = v);
    }, onError: (_) {});
  }

  @override
  void initState() {
    super.initState();
    MatchClock.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
    // "!" sekmesi: kimlik / sağlık beyanı durumu değişince yeniden çizilir.
    MyTodo.changes.addListener(_onTodo);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = AppSession.of(context).value;
      if (!MyTodo.on(s)) return;
      MyTodo.ensureLoaded(s);
      // Kimlik kartı artık sekmede: tek seferlik kimlik sorusu buradan.
      MyIdentity.promptOnce(context);
    });
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _today.isNotEmpty) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pid = AppSession.of(context).value.playerId;
    if (pid != _pid) {
      _pid = pid;
      _data = pid == null ? null : _cache['${widget.leagueId}|$pid'];
      _today = pid == null ? const [] : (_todayCache[pid] ?? const []);
      _others = pid == null
          ? const []
          : (_othersCache['${widget.leagueId}|$pid'] ?? const []);
      if (pid != null) {
        _load(pid);
        if (_multi) _loadOthers(pid);
        if (MyWeekCard.matchDayFor(AppSession.of(context).value) || _upcoming) {
          _loadToday(pid);
        }
      }
    }
  }

  /// BU HAFTA kipi (bugün + 7 gün; my_week_matches).
  bool get _upcoming => MyWeekCard.upcomingFor(AppSession.of(context).value);

  String _todayDiskKey(String pid) => _upcoming
      ? '${VersionedCache.personalPrefix}my_week_matches:$pid'
      : '${VersionedCache.personalPrefix}my_today:$pid';

  static List<_Today> _parseToday(Object? raw) => [
    if (raw is List)
      for (final r in raw)
        if (r is Map) ?_Today.fromJson(Map<String, dynamic>.from(r)),
  ];

  /// Bugünkü maçlar: önce cihazdaki kopya, sonra tek istek (my_today).
  Future<void> _loadToday(String pid) async {
    if (_today.isEmpty) {
      final saved = await VersionedCache.peek(_todayDiskKey(pid));
      if (saved is List && mounted && _pid == pid && _today.isEmpty) {
        final list = _parseToday(saved);
        if (list.isNotEmpty) setState(() => _today = list);
      }
    }
    try {
      final raw = await _sb.rpc(
        _upcoming ? 'my_week_matches' : 'my_today',
        params: {'p_player_id': pid},
      );
      final list = _parseToday(raw);
      _todayCache[pid] = list;
      if (raw is List && raw.isNotEmpty) {
        VersionedCache.save(_todayDiskKey(pid), raw, null).ignore();
      } else {
        VersionedCache.remove(_todayDiskKey(pid)).ignore();
      }
      if (!mounted || _pid != pid) return;
      setState(() => _today = list);
    } catch (_) {
      // İsteğe bağlı: okunamazsa sekme çıkmaz (ya da kopya kalır).
    }
  }

  /// Bugün ve henüz başlamamış maçlar (başlama saati geçince düşer).
  List<_Today> get _todayVisible {
    final upcoming = _upcoming;
    if (!upcoming && !MyWeekCard.matchDayFor(AppSession.of(context).value)) {
      return const [];
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (final t in _today)
        if ((upcoming
                ? !DateTime(
                    t.date.year,
                    t.date.month,
                    t.date.day,
                  ).isBefore(today)
                : _isToday(t)) &&
            (t.kickoff == null ||
                now.isBefore(t.kickoff!) ||
                // Başladı: maç sürerken (en çok 3 saat) canlı skorla kalır.
                (!_ended.contains(t.id) &&
                    now.difference(t.kickoff!) < const Duration(hours: 3))))
          t,
    ];
  }

  /// Cihazdaki kopya (kişinin kendi haftası; çıkışta silinir).
  String _diskKey(String pid) =>
      '${VersionedCache.personalPrefix}my_week:${widget.leagueId}|$pid';

  /// Önce cihazdaki kopya (uygulama açılır açılmaz kart yerinde olsun),
  /// sonra tek istekle güncel hâli (bkz. 20261113160000_my_week.sql;
  /// önceden 4 sıralı tur atılıyor, kart Ana Sayfa'ya geç geliyordu).
  Future<void> _load(String pid) async {
    final key = '${widget.leagueId}|$pid';
    if (_data == null) {
      final saved = await VersionedCache.peek(_diskKey(pid));
      if (saved is Map && saved.isNotEmpty && mounted && _pid == pid) {
        try {
          final week = _build(
            Map<String, dynamic>.from(saved),
            pid,
            leagueId: widget.leagueId,
          );
          _cache.putIfAbsent(key, () => week);
          if (_data == null) setState(() => _data = week);
        } catch (_) {}
      }
    }
    try {
      final raw = await _sb.rpc(
        'my_week',
        params: {'p_league_id': widget.leagueId, 'p_player_id': pid},
      );
      final data = raw is Map ? Map<String, dynamic>.from(raw) : null;
      final week = data == null
          ? null
          : _build(data, pid, leagueId: widget.leagueId);
      _cache[key] = week;
      if (data == null) {
        VersionedCache.remove(_diskKey(pid)).ignore();
      } else {
        VersionedCache.save(_diskKey(pid), data, null).ignore();
      }
      if (!mounted || _pid != pid) return;
      setState(() => _data = week);
    } catch (_) {
      // Kart isteğe bağlı: okunamazsa cihazdaki kopya (varsa) kalır.
    }
  }

  /// Çoklu turnuva (my_week_multi_enabled; admin her zaman).
  bool get _multi {
    final s = AppSession.of(context).value;
    return s.isAdmin || AppSettings.myWeekMultiEnabled.value;
  }

  /// Futbolcu → diğer turnuvalardaki son maçlar (seçili turnuva hariç).
  static final Map<String, List<_Week>> _othersCache = {};
  List<_Week> _others = const [];

  /// Seçili turnuvanın adı (çoklu görünümde etiket).
  String _selfName = '';

  String _othersDiskKey(String pid) =>
      '${VersionedCache.personalPrefix}my_week_multi:${widget.leagueId}|$pid';

  String _leagueOf(_Week d) =>
      d.leagueId.isEmpty ? widget.leagueId : d.leagueId;

  /// Son 7 günde maçı olan diğer turnuvalar: önce cihazdaki kopya, sonra
  /// my_week_leagues + her turnuva için my_week (paralel).
  Future<void> _loadOthers(String pid) async {
    final key = '${widget.leagueId}|$pid';
    List<_Week> parse(Object? raw) => [
      if (raw is List)
        for (final r in raw)
          if (r is Map && r['data'] is Map)
            _build(
              Map<String, dynamic>.from(r['data'] as Map),
              pid,
              leagueId: (r['league_id'] ?? '').toString(),
              leagueName: (r['name'] ?? '').toString(),
            ),
    ];
    if (_others.isEmpty) {
      final saved = await VersionedCache.peek(_othersDiskKey(pid));
      if (saved is Map && mounted && _pid == pid && _others.isEmpty) {
        try {
          final list = parse(saved['others']);
          final name = (saved['self'] ?? '').toString();
          if (list.isNotEmpty) {
            setState(() {
              _others = list;
              _selfName = name;
            });
          }
        } catch (_) {}
      }
    }
    try {
      final raw = await _sb.rpc(
        'my_week_leagues',
        params: {'p_player_id': pid},
      );
      final leagues = _rows(raw);
      var selfName = '';
      final rest = <Map<String, dynamic>>[];
      for (final l in leagues) {
        if (l['league_id']?.toString() == widget.leagueId) {
          selfName = (l['name'] ?? '').toString();
        } else {
          rest.add(l);
        }
      }
      final datas = await Future.wait([
        for (final l in rest)
          _sb
              .rpc(
                'my_week',
                params: {'p_league_id': l['league_id'], 'p_player_id': pid},
              )
              .then<Object?>((v) => v, onError: (_) => null),
      ]);
      final rows = [
        for (var i = 0; i < rest.length; i++)
          if (datas[i] is Map)
            {
              'league_id': rest[i]['league_id'],
              'name': rest[i]['name'],
              'data': datas[i],
            },
      ];
      final list = parse(rows);
      _othersCache[key] = list;
      if (rows.isEmpty) {
        VersionedCache.remove(_othersDiskKey(pid)).ignore();
      } else {
        VersionedCache.save(_othersDiskKey(pid), {
          'self': selfName,
          'others': rows,
        }, null).ignore();
      }
      if (!mounted || _pid != pid) return;
      setState(() {
        _others = list;
        _selfName = selfName;
      });
    } catch (_) {
      // İsteğe bağlı: okunamazsa cihazdaki kopya (varsa) kalır.
    }
  }

  static List<Map<String, dynamic>> _rows(Object? v) => [
    if (v is List)
      for (final r in v)
        if (r is Map) Map<String, dynamic>.from(r),
  ];

  /// Sunucudan (ya da cihazdaki kopyadan) gelen ham veriden kart.
  static _Week _build(
    Map<String, dynamic> raw,
    String pid, {
    String leagueId = '',
    String leagueName = '',
  }) {
    final m = Map<String, dynamic>.from(raw['match'] as Map);
    final wk = (m['week'] as num?)?.toInt();
    final here = _rows(raw['events']);
    final teams = _rows(raw['teams']);
    final clips = _rows(raw['clips']);
    final media = _rows(raw['media']);
    final news = _rows(raw['news']);
    final team = {for (final t in teams) t['id']: t};
    final clipOf = {for (final c in clips) c['match_event_id']: c};
    String label(Map e) {
      final n = (e['minute'] as num?)?.toInt() ?? 0;
      final a = (e['added_minute'] as num?)?.toInt() ?? 0;
      if (n <= 0) return '';
      return a > 0 ? "$n+$a'" : "$n'";
    }

    _Goal goal(Map e) {
      final own = e['player_id'] == pid;
      final c = clipOf[e['id']];
      return _Goal(
        id: e['id'].toString(),
        label: label(e),
        assist: !own,
        videoId: c?['video_id']?.toString(),
        start: (c?['start_sec'] as num?)?.toInt() ?? 0,
        end: (c?['end_sec'] as num?)?.toInt() ?? 0,
        clipUrl: c?['clip_url']?.toString(),
        storyUrl: c?['story_url']?.toString(),
      );
    }

    final awards = <({String title, Color color, String mark})>[];
    for (final n in news) {
      final d = n['auto_data'];
      if (d is! Map) continue;
      final w = WeekAwards.fromJson(d);
      for (final a in w.awards) {
        if (a.person?.id == pid) {
          awards.add((
            title: a.kind.full.trUpper,
            color: a.kind.color,
            mark: a.kind == AwardKind.player ? '★' : '',
          ));
        }
      }
      if (w.hasEleven && w.eleven.any((e) => e.person.id == pid)) {
        awards.add((
          title: "HAFTANIN 11'İ",
          color: const Color(0xFF34D399),
          mark: '11',
        ));
      }
    }

    // Fotoğraf sırası: önce kendi takımının takım fotoğrafı, sonra
    // futbolcunun yıldızladıkları, sonra diğerleri.
    final myTeam = raw['my_team']?.toString();
    final starred = {
      if (raw['starred'] is List)
        for (final x in raw['starred'] as List) x.toString(),
    };
    final events = [for (final e in here) goal(e)]
      ..sort((a, b) => _minute(a.label).compareTo(_minute(b.label)));
    final season = raw['season'] is Map ? raw['season'] as Map : const {};
    int stat(String k) => (season[k] as num?)?.toInt() ?? 0;
    final saves = [
      for (final k in _rows(raw['saves']))
        _Goal(
          id: k['id'].toString(),
          label: label(k),
          assist: false,
          save: true,
          videoId: k['video_id']?.toString(),
          start: (k['start_sec'] as num?)?.toInt() ?? 0,
          end: (k['end_sec'] as num?)?.toInt() ?? 0,
          clipUrl: k['clip_url']?.toString(),
          storyUrl: k['story_url']?.toString(),
        ),
    ];
    final cards = [
      for (final c in _rows(raw['cards']))
        (red: c['type'] == 'red_card', label: label(c)),
    ]..sort((a, b) => _minute(a.label).compareTo(_minute(b.label)));
    final ban = raw['ban'] is Map ? raw['ban'] as Map : const {};
    final next = ban['next'] is Map ? ban['next'] as Map : const {};
    final nextWeek = (next['week'] as num?)?.toInt();
    final nextTeams = [
      shortTeamName((next['home'] ?? '').toString()),
      shortTeamName((next['away'] ?? '').toString()),
    ].where((t) => t.isNotEmpty).join(' – ');
    String short(Object? id) =>
        (team[id]?['short_name'] ?? '').toString().trim();
    return _Week(
      leagueId: leagueId,
      leagueName: leagueName,
      homeShort: short(m['home_team_id']),
      awayShort: short(m['away_team_id']),
      cards: cards,
      seasonYellows: stat('yellows'),
      seasonReds: stat('reds'),
      banLeft: (ban['left'] as num?)?.toInt() ?? 0,
      banNext: [
        if (nextWeek != null) '$nextWeek. Hafta',
        if (nextTeams.isNotEmpty) nextTeams,
      ].join(' · '),
      id: (m['id'] ?? '').toString(),
      week: wk,
      cupName: (m['cup_name'] ?? '').toString(),
      cupRound: (m['cup_round'] ?? '').toString(),
      mineHome: myTeam == null
          ? null
          : myTeam == m['home_team_id']?.toString()
          ? true
          : myTeam == m['away_team_id']?.toString()
          ? false
          : null,
      played: stat('played'),
      wins: stat('wins'),
      seasonGoals: stat('goals'),
      seasonAssists: stat('assists'),
      rank: (season['rank'] as num?)?.toInt(),
      groups: stat('groups'),
      homeName: shortTeamName(
        (team[m['home_team_id']]?['name'] ?? '').toString(),
      ),
      homeId: (m['home_team_id'] ?? '').toString(),
      awayId: (m['away_team_id'] ?? '').toString(),
      homeFull: (team[m['home_team_id']]?['name'] ?? '').toString(),
      awayFull: (team[m['away_team_id']]?['name'] ?? '').toString(),
      awayName: shortTeamName(
        (team[m['away_team_id']]?['name'] ?? '').toString(),
      ),
      homeLogo: (team[m['home_team_id']]?['logo_url'] ?? '').toString(),
      awayLogo: (team[m['away_team_id']]?['logo_url'] ?? '').toString(),
      hs: (m['home_score'] as num?)?.toInt() ?? 0,
      as: (m['away_score'] as num?)?.toInt() ?? 0,
      events: events,
      awards: awards,
      photos: _orderPhotos(media, myTeam: myTeam, starred: starred),
      photoTotal: (raw['media_total'] as num?)?.toInt() ?? media.length,
      keeper: raw['keeper'] == true,
      saves: saves,
      seasonSaves: stat('saves'),
      seasonClean: stat('clean_sheets'),
    );
  }

  static List<String> _orderPhotos(
    List<Map<String, dynamic>> media, {
    required String? myTeam,
    required Set<String> starred,
  }) {
    int rank(Map r) {
      if (r['media_type'] == 'Takım Fotosu' &&
          myTeam != null &&
          r['team_id']?.toString() == myTeam) {
        return 0;
      }
      if (starred.contains(r['id'].toString())) return 1;
      return 2;
    }

    final list = [
      for (final r in media)
        if ((r['url'] ?? '').toString().trim().isNotEmpty) r,
    ];
    // Sıralama kararlı: aynı gruptakiler eklenme sırasını korur.
    final sorted = [
      for (var g = 0; g < 3; g++)
        for (final r in list)
          if (rank(r) == g) r['url'].toString().trim(),
    ];
    return sorted;
  }

  static int _minute(String label) =>
      int.tryParse(label.split(RegExp(r"[+']")).first) ?? 0;

  void _play(_Goal g) {
    openYoutubeClip(
      context,
      videoId: g.videoId!,
      startSec: g.start,
      endSec: g.end,
      clipUrl: g.clipUrl,
      storyUrl: g.storyUrl,
      title:
          '${g.save
                  ? 'Kurtarış'
                  : g.assist
                  ? 'Asist'
                  : 'Gol'} ${g.label}'
              .trim(),
    );
  }

  int _tab = 0;
  final _todayPager = PageController();
  int _todayIdx = 0;

  void _onTodo() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MyTodo.changes.removeListener(_onTodo);
    for (final sub in _liveSubs.values) {
      sub.cancel();
    }
    _ticker?.cancel();
    _todayPager.dispose();
    // Kart kalktı: başka kart görünmüyorsa selamlama eski hâline döner.
    if (_shownOwner == this) {
      _shownOwner = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_shownOwner == null) MyWeekCard.shownFor.value = null;
      });
    }
    super.dispose();
  }

  static const _gold = Color(0xFFE2B845);
  static Color get _green => AppAccent.light;

  /// Kurtarış rengi (önemli an türüyle aynı mavi).
  static const _sky = Color(0xFF38BDF8);

  /// Görünür kartı son bildiren (ekran yenilenirken eski kart kalkıp yenisi
  /// gelir; eskisinin kalkışı yenisinin bildirimini silmesin).
  static Object? _shownOwner;

  /// Kart görünürlüğünü selamlamaya bildirir (çizim bitince).
  void _publishShown(bool shown) {
    if (shown) {
      _shownOwner = this;
    } else if (_shownOwner == this) {
      _shownOwner = null;
    } else if (_shownOwner != null) {
      return; // Başka bir kart görünüyor.
    }
    final v = shown ? widget.leagueId : null;
    if (MyWeekCard.shownFor.value == v) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) MyWeekCard.shownFor.value = v;
    });
  }

  @override
  Widget build(BuildContext context) {
    final multi = _multi;
    // Çoklu turnuva: önce seçili turnuva, sonra diğerleri (en yeni maç önce).
    final weeks = <_Week>[?_data, if (multi) ..._others];
    // BU HAFTA'da tarih sırası (eşitse seçili turnuva önce); BUGÜN'de
    // seçili turnuva önce.
    final byDate = _upcoming;
    final today = [..._todayVisible]
      ..sort((a, b) {
        if (byDate) {
          final ka = a.kickoff ?? a.date;
          final kb = b.kickoff ?? b.date;
          final c = ka.compareTo(kb);
          if (c != 0) return c;
        }
        final sa = a.leagueId == widget.leagueId ? 0 : 1;
        final sb = b.leagueId == widget.leagueId ? 0 : 1;
        return sa.compareTo(sb);
      });
    final session = AppSession.of(context).value;
    // Bekleyen işler (kimlik, sağlık beyanı): maç yoksa da kart çıkar.
    final todoN = MyTodo.count(session);
    _publishShown(!(weeks.isEmpty && today.isEmpty && todoN == 0));
    if (weeks.isEmpty && today.isEmpty && todoN == 0) {
      return const SizedBox.shrink();
    }
    final v2 = HomeV2.on(isAdmin: session.isAdmin, uid: session.user?.id);
    final manyWeeks = weeks.length > 1;
    final upcoming = _upcoming;
    final manyToday = (multi || upcoming) && today.length > 1;
    // Seçili satırın maçı: sezon şeridi ve afiş onu izler.
    final d = weeks.isEmpty ? null : weeks[_weekIdx.clamp(0, weeks.length - 1)];
    // Sekmeler hep en üstte. BUGÜN (varsa) ilk; GEÇEN MAÇ son maçın
    // manşeti (eski üst alan, aynen); sonra ödül, gol/asist videoları,
    // fotoğraflar. Yalnız gösterilecek bir şey varsa çıkar. Birden fazla
    // turnuvada her sekme turnuva etiketli satırlar / bölümler (alt alta).
    // Seçili satırda "Afiş bu maç için" (satırlar yalnız kendi sekmesinde
    // görünür; bugünkü maç ve afişi açık olanlarda).
    _tagToday = manyToday && MyWeekCard.matchDayFor(session);
    _tagWeek = manyWeeks && MyWeekCard.posterFor(session);
    final withAwards = [
      for (final w in weeks)
        if (w.awards.isNotEmpty) w,
    ];
    final withClips = [
      for (final w in weeks)
        if (w.clips.isNotEmpty) w,
    ];
    final withPhotos = [
      for (final w in weeks)
        if (w.photos.isNotEmpty) w,
    ];
    final goals = withClips.fold<int>(0, (a, w) => a + w.goals);
    final assists = withClips.fold<int>(0, (a, w) => a + w.assists);
    final saves = withClips.fold<int>(0, (a, w) => a + w.saveCount);
    final pages = <(String, Widget)>[
      if (today.isNotEmpty)
        (
          today.any((t) => _live.containsKey(t.id))
              ? '● CANLI'
              : upcoming
              ? 'BU HAFTA'
              : 'BUGÜN',
          _todayTab(today, many: manyToday),
        ),
      if (weeks.isNotEmpty)
        (
          'GEÇEN MAÇ',
          manyWeeks ? _weekList(weeks) : _lastMatchPage(weeks.first),
        ),
      if (withAwards.isNotEmpty)
        (
          'ÖDÜLLER',
          _sections(
            withAwards,
            (w) => SizedBox(
              height: 54.0 + 35 * w.awards.take(3).length,
              child: _awardsPage(w),
            ),
          ),
        ),
      if (withClips.isNotEmpty)
        (
          saves > 0 && goals + assists > 0
              ? 'VİDEOLAR'
              : saves > 0
              ? 'KURTARIŞLAR'
              : goals > 0 && assists > 0
              ? 'GOL & ASİST'
              : goals > 0
              ? 'GOLLER'
              : 'ASİSTLER',
          _sections(withClips, (w) {
            // Haftanın Golleri kartı (maç özetinden); hazır değilse eski
            // küçük video kutuları.
            final cards = _clipCards(w);
            return SizedBox(
              height: cards == null ? 86 : WeekGoalCard.height,
              child: cards == null
                  ? _clipsPage(w.clips)
                  : _goalCardsPage(cards),
            );
          }),
        ),
      if (withPhotos.isNotEmpty)
        (
          'FOTOĞRAFLAR',
          _sections(
            withPhotos,
            (w) => SizedBox(height: 92, child: _photosPage(w)),
          ),
        ),
      if (todoN > 0) ('! $todoN', MyTodoPage(session: session)),
    ];
    final tab = _tab.clamp(0, pages.length - 1);
    final onToday = today.isNotEmpty && tab == 0;
    final onLast = pages[tab].$1 == 'GEÇEN MAÇ';
    final cur = onToday ? today[_todayIdx.clamp(0, today.length - 1)] : null;
    final strip = cur != null
        ? _todaySeasonItems(cur)
        : (d == null ? const <(String, String)>[] : _seasonItems(d));
    // Basketbol maçının afişi 2. fazda: şerit hiç çıkmaz.
    final mdPoster =
        cur != null &&
        _posterDay(cur) &&
        MyWeekCard.matchDayFor(session) &&
        !ActiveTournament.isBasketball(cur.leagueId);
    final resultPoster =
        MyWeekCard.posterFor(session) &&
        !(d != null &&
            ActiveTournament.isBasketball(
              d.leagueId.isEmpty ? widget.leagueId : d.leagueId,
            ));
    // Şerit hangi turnuvanın sezonu: birden fazla turnuva varken yazılır.
    final stripLeague = cur != null
        ? (manyToday ? cur.leagueName : '')
        : (manyWeeks && d != null ? _nameOf(d) : '');
    // Sezon kartları: yalnız sıfır olmayan renk gösterilir; ikisi de sıfırsa
    // sütun hiç yok.
    final stripCards = cur == null && d != null && strip.isNotEmpty
        ? (d.seasonYellows, d.seasonReds)
        : (0, 0);
    void go(int i) {
      if (i < 0 || i >= pages.length || i == tab) return;
      setState(() => _tab = i);
    }

    // Telefonun yazı büyütmesi kartta en çok %115 (düzen bozulmasın).
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Container(
          padding: v2
              ? const EdgeInsets.only(bottom: 14)
              : const EdgeInsets.symmetric(vertical: 14),
          clipBehavior: v2 ? Clip.antiAlias : Clip.none,
          // Yeni ana sayfa: düz koyu zemin, üstte turnuva renginde kişisel
          // şerit; eskisi yeşil ışıltılı zemin.
          decoration: v2
              ? BoxDecoration(
                  color: const Color(0xFF1A2438),
                  borderRadius: AppStyle.r(16),
                  border: Border.all(
                    color: kAdminAccent.withValues(alpha: 0.45),
                  ),
                )
              : BoxDecoration(
                  borderRadius: AppStyle.r(16),
                  border: Border.all(
                    color: kAdminAccent.withValues(alpha: 0.35),
                  ),
                  gradient: RadialGradient(
                    center: Alignment.topLeft,
                    radius: 1.6,
                    colors: [
                      Color(0xFF14532D),
                      Color(0xFF0F2A20),
                      AppStyle.c(0xFF1E293B),
                    ],
                    stops: [0, 0.45, 1],
                  ),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (v2)
                _band(
                  session,
                  bottomLine: pages.length < 2,
                  right: onToday
                      ? (today.any(_isToday) ? 'Bugün' : 'Bu hafta')
                      : (d?.week == null ? '' : '${d!.week}. Hafta'),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Text(
                        'SANA ÖZEL',
                        style: TextStyle(
                          color: _green,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                        ),
                      ),
                      // Turnuva adı rozeti satırdaki tüm boş yeri kullanır
                      // (eskiden Spacer ile yarı yarıya paylaşıp "..." oluyordu);
                      // yine sığmazsa yazı küçülür, kesilmez.
                      if (cur != null && cur.leagueName.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _gold,
                                borderRadius: AppStyle.r(4),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  cur.leagueName.trUpper,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    fontFamily: 'BarlowCondensed',
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    letterSpacing: 0.4,
                                    color: Color(0xFF0B1322),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ] else
                        const Spacer(),
                      if (onToday)
                        const Text(
                          'Bugün',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        )
                      else if (d?.week != null)
                        Text(
                          '${d!.week}. Hafta',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              // Yeni görünüm: sekmeler bandın alt şeridi; satırı tam kaplar,
              // genişlik eşit bölünür, yazı sığmazsa küçülür.
              if (v2 && pages.length > 1)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  child: SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        for (var i = 0; i < pages.length; i++)
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => go(i),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    left: i == 0
                                        ? BorderSide.none
                                        : BorderSide(
                                            color: Colors.white.withValues(
                                              alpha: 0.06,
                                            ),
                                          ),
                                    bottom: BorderSide(
                                      color: i == tab
                                          ? kAdminAccent
                                          : Colors.transparent,
                                      width: 3,
                                    ),
                                  ),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    pages[i].$1,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontFamily: 'BarlowCondensed',
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      letterSpacing: 0.6,
                                      color: pages[i].$1.startsWith('!')
                                          ? const Color(0xFFF87171)
                                          : i == tab
                                          ? Colors.white
                                          : Colors.white60,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (!v2 && pages.length > 1) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 30,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: pages.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () => go(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: i == tab
                              ? kAdminAccent
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: AppStyle.r(15),
                        ),
                        child: Text(
                          pages[i].$1,
                          style: TextStyle(
                            fontFamily: 'BarlowCondensed',
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            letterSpacing: 0.8,
                            color: i == tab
                                ? kAdminOnAccent
                                : pages[i].$1.startsWith('!')
                                ? const Color(0xFFF87171)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Sayfa boyu içeriğe göre; yana kaydırınca sekme değişir.
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: pages.length < 2
                    ? null
                    : (e) {
                        final v = e.primaryVelocity ?? 0;
                        if (v < -200) go(tab + 1);
                        if (v > 200) go(tab - 1);
                      },
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: Padding(
                    key: ValueKey(pages[tab].$1),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: pages[tab].$2,
                  ),
                ),
              ),
              if (pages.length > 1) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == tab ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == tab ? kAdminAccent : Colors.white24,
                          borderRadius: AppStyle.r(3),
                        ),
                      ),
                  ],
                ),
              ],
              if (strip.isNotEmpty) ...[
                const SizedBox(height: 12),
                if (stripLeague.isNotEmpty || (_pid ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            stripLeague.isEmpty
                                ? ''
                                : '${stripLeague.trUpper} · SEZON',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        // Kısa yol: kendi oyuncu kartının İstatistik sekmesi.
                        if ((_pid ?? '').isNotEmpty) _statsLink(),
                      ],
                    ),
                  ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  padding: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      for (final s in strip)
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                s.$1,
                                style: const TextStyle(
                                  fontFamily: 'BarlowCondensed',
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                  height: 1,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                s.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (stripCards.$1 > 0 || stripCards.$2 > 0)
                        Expanded(
                          child: Column(
                            children: [
                              SizedBox(
                                height: 22,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (stripCards.$1 > 0)
                                      _cardCount(false, stripCards.$1),
                                    if (stripCards.$1 > 0 && stripCards.$2 > 0)
                                      const SizedBox(width: 8),
                                    if (stripCards.$2 > 0)
                                      _cardCount(true, stripCards.$2),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                'Kart',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (strip.isEmpty && (_pid ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _statsLink(),
                  ),
                ),
              // Maç günü afişleri yalnız bugünkü maçta (BU HAFTA'da ileri
              // tarihli maç seçiliyken afiş şeridi yok).
              // Afiş yalnız iki sekmede: BUGÜN / BU HAFTA'da bugünkü maçın
              // maç günü afişi, GEÇEN MAÇ'ta maç sonu afişi. Birden fazla
              // maç varsa seçili satırın maçı (şeritte adı yazar).
              if (cur != null && mdPoster)
                _matchDayStrip(
                  cur,
                  matchLabel: manyToday
                      ? _pairLabel(cur.homeName, cur.awayName)
                      : null,
                )
              else if (onLast && d != null && resultPoster)
                _posterStrip(
                  d,
                  matchLabel: manyWeeks
                      ? _pairLabel(d.homeName, d.awayName)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// "İstatistiklerim ›" (sağa yaslı); dokununca oyuncu kartı İstatistik
  /// sekmesi.
  Widget _statsLink() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => showPlayerCard(
      context,
      playerKey: _pid!,
      initialTab: PlayerCard.statsTab,
    ),
    child: const Padding(
      padding: EdgeInsets.symmetric(vertical: 2),
      child: Text(
        'İstatistiklerim ›',
        style: TextStyle(
          color: _gold,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  /// Yeni ana sayfa: kartın üstünde turnuva renginde kişisel şerit:
  /// fotoğraf (yoksa baş harfler), ad, "SANA ÖZEL"; sağda
  /// hafta (bugün maçı varsa turnuva adı ya da "Bugün"). Dokununca Profil.
  Widget _band(
    AppSessionState session, {
    required String right,
    bool bottomLine = true,
  }) {
    final t = ActiveTournament.theme.value;
    final p = t?.primary ?? const Color(0xFF0F766E);
    final pd = t?.primaryDark ?? const Color(0xFF064E3B);
    final ring = t?.secondary ?? Colors.white;
    final name = (session.displayName ?? '').trim();
    final photo = (session.photoUrl ?? '').trim();
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.isEmpty
        ? '?'
        : (words.length == 1
                  ? words.first.characters.first
                  : '${words.first.characters.first}'
                        '${words.last.characters.first}')
              .trUpper;
    // Turnuva adı şeritte yazılmaz (üst bantta var; adı sıkıştırıyordu);
    // turnuvalar kart içindeki satırlarda etiketlenir.
    return Semantics(
      button: true,
      label: 'Profilim',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => MainNavigator.tabRequest.value = MainNavigator.profileTab,
        child: SizedBox(
          height: 62,
          // Satır şeridin tam yüksekliğini alır: fotoğraf ve ad dikeyde
          // ortalı, solda (üst kenara yapışmaz).
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [pd, p, pd],
                      stops: const [0, 0.6, 1],
                    ),
                  ),
                ),
              ),
              // Sağ üstte silik halka (süs).
              Positioned(
                right: -18,
                top: -26,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.06),
                      width: 10,
                    ),
                  ),
                ),
              ),
              if (bottomLine)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: ColoredBox(color: ring),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 2),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppStyle.c(0xFF334155),
                        border: Border.all(color: ring, width: 2.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x59000000),
                            blurRadius: 10,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: photo.isEmpty
                          ? Text(
                              initials,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            )
                          : WebSafeImage(
                              url: photo,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'SANA ÖZEL',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color(0xD1FFFFFF),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.3,
                            ),
                          ),
                          Text(
                            name.isEmpty ? 'Profilim' : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                              height: 1.05,
                              letterSpacing: 0.5,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (right.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.25),
                            borderRadius: AppStyle.r(999),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              right,
                              maxLines: 1,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Çoklu turnuvada seçili GEÇEN MAÇ satırı (şerit ve afiş onu izler).
  int _weekIdx = 0;

  /// Seçili satırda afiş etiketi gösterilsin mi (build'de hesaplanır).
  bool _tagToday = false;
  bool _tagWeek = false;

  String _pairLabel(String home, String away) =>
      '${shortTeamName(home)} – ${shortTeamName(away)}';

  /// Seçili satırın altında: afiş bu maç için.
  Widget _posterTag() => const Padding(
    padding: EdgeInsets.only(top: 7),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Icon(Icons.check_circle_rounded, size: 14, color: _gold),
        SizedBox(width: 4),
        Text(
          'Afiş bu maç için',
          style: TextStyle(
            color: _gold,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  String _nameOf(_Week w) => w.leagueName.isNotEmpty
      ? w.leagueName
      : (w.leagueId.isEmpty || w.leagueId == widget.leagueId ? _selfName : '');

  /// Turnuva etiketi: altın renkli ad; sağda isteğe bağlı bilgi.
  Widget _leagueLabel(String name, {String trailing = ''}) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        // Ad kesilmez: sığmazsa küçülür.
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              name.isEmpty ? 'TURNUVA' : name.trUpper,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 13,
                letterSpacing: 0.5,
                color: _gold,
              ),
            ),
          ),
        ),
        if (trailing.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(
            trailing,
            maxLines: 1,
            style: const TextStyle(color: Colors.white60, fontSize: 11.5),
          ),
        ],
      ],
    ),
  );

  /// Etiketin altında küçük gri satır (hafta · saha); sığmazsa "…".
  Widget _infoLine(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: Colors.white60, fontSize: 11.5),
    ),
  );

  /// Satır ortası (saat / skor) genişliği: ekrana göre.
  double get _centerWidth =>
      (MediaQuery.sizeOf(context).width * 0.2).clamp(64.0, 92.0);

  /// Sekme içeriği turnuva turnuva alt alta; tek turnuvada etiket yok.
  Widget _sections(List<_Week> list, Widget Function(_Week) body) {
    if (list.length == 1) return body(list.first);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _leagueLabel(_nameOf(list[i])),
          body(list[i]),
        ],
      ],
    );
  }

  /// Satır kutusu: seçiliyken altın çerçeve. Seçili olmayana dokununca
  /// seçilir (şerit / afiş onu gösterir); seçiliye dokununca maç açılır.
  Widget _rowBox({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.22),
        borderRadius: AppStyle.r(12),
        border: Border.all(
          color: selected ? _gold.withValues(alpha: 0.85) : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: child,
    ),
  );

  /// İki takım ve ortada skor / saat (satır düzeni).
  Widget _pairRow({
    required String homeName,
    required String homeLogo,
    required String awayName,
    required String awayLogo,
    required Widget center,
  }) {
    Widget name(String n, TextAlign align) =>
        _FitName(text: shortTeamName(n).trUpper, align: align);
    return Row(
      children: [
        _crest(homeLogo, 30),
        const SizedBox(width: 7),
        Expanded(child: name(homeName, TextAlign.left)),
        const SizedBox(width: 6),
        center,
        const SizedBox(width: 6),
        Expanded(child: name(awayName, TextAlign.right)),
        const SizedBox(width: 7),
        _crest(awayLogo, 30),
      ],
    );
  }

  /// BUGÜN / BU HAFTA sekmesi: tek maçta büyük kutu, fazlasında satırlar;
  /// altında seçili maçın esame / katılım düğmeleri (ana sayfadan).
  Widget _todayTab(List<_Today> list, {required bool many}) {
    final sel = list[_todayIdx.clamp(0, list.length - 1)];
    final actions = _upcoming
        ? widget.nextActions?.call(sel.id, sel.homeId, sel.awayId)
        : null;
    // Sorumlunun Anket düğmesi varsa ayrıca yanıt düğmesi çıkmaz.
    _mgrMatchId = actions == null ? null : sel.id;
    // Birden fazla maçta düğmeler seçili maçın hemen altında (hangi maça
    // ait olduğu belli olsun).
    if (many) return _todayList(list, actions: actions);
    final body = _todayPage(list);
    if (actions == null) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [body, const SizedBox(height: 10), actions],
    );
  }

  /// Satır başındaki gün etiketi (bugün vurgulu).
  Widget _dayChip(_Today t) {
    final today = _isToday(t);
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: today ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
        borderRadius: AppStyle.r(5),
      ),
      child: Text(
        _dayLabel(t),
        style: TextStyle(
          fontFamily: 'BarlowCondensed',
          fontWeight: FontWeight.w800,
          fontSize: 11.5,
          letterSpacing: 0.8,
          color: today ? kAdminOnAccent : Colors.white,
        ),
      ),
    );
  }

  /// BUGÜN, birden fazla maç: hepsi alt alta (turnuva etiketli).
  Widget _todayList(List<_Today> list, {Widget? actions}) {
    final sel = _todayIdx.clamp(0, list.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _todayRow(
            list[i],
            selected: i == sel,
            index: i,
            actions: i == sel ? actions : null,
          ),
        ],
      ],
    );
  }

  Widget _todayRow(
    _Today t, {
    required bool selected,
    required int index,
    Widget? actions,
  }) {
    final k = t.kickoff;
    if (k != null && !DateTime.now().isBefore(k)) _ensureLive(t);
    final live = _live[t.id];
    final cd = _countdown(t);
    final info = [
      if (t.week != null) '${t.week}. hafta',
      if (t.pitch.isNotEmpty) t.pitch,
    ].join(' · ');
    final center = SizedBox(
      width: _centerWidth,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live != null) ...[
              Text(
                live.$3 == MatchStatus.halftime ? '● DEVRE' : _canliLabel(t),
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  color: Color(0xFFEF4444),
                ),
              ),
              Text(
                '${live.$1} – ${live.$2}',
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                  height: 1.05,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ] else ...[
              Text(
                t.time.isEmpty ? '--:--' : t.time,
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                  height: 1.05,
                  color: Colors.white,
                ),
              ),
              if ((_isToday(t) ? cd : _dateText(t)).isNotEmpty)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _isToday(t) ? cd : _dateText(t),
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 10.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    return _rowBox(
      selected: selected,
      onTap: () {
        if (selected) {
          if (t.id.isNotEmpty) openRefereeMatch(context, t.id);
        } else {
          setState(() => _todayIdx = index);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_upcoming)
            Row(
              children: [
                _dayChip(t),
                const SizedBox(width: 6),
                Expanded(child: _leagueLabel(t.leagueName)),
              ],
            )
          else
            _leagueLabel(t.leagueName),
          if (info.isNotEmpty) _infoLine(info),
          _pairRow(
            homeName: t.homeShort.isNotEmpty ? t.homeShort : t.homeName,
            homeLogo: t.homeLogo,
            awayName: t.awayShort.isNotEmpty ? t.awayShort : t.awayName,
            awayLogo: t.awayLogo,
            center: center,
          ),
          if (selected && _tagToday && _posterDay(t)) _posterTag(),
          if (_pollFor(t) && actions == null) ...[
            const SizedBox(height: 8),
            _pollStrip(t),
          ],
          // Seçili maçın esame / anket düğmeleri sarı çerçevenin içinde
          // (hangi maça ait olduğu belli olsun).
          if (actions != null) ...[const SizedBox(height: 10), actions],
        ],
      ),
    );
  }

  /// GEÇEN MAÇ, birden fazla turnuva: her turnuvanın son maçı alt alta;
  /// sonuç etiketi, gol / asist ve kartlar satırın altında.
  Widget _weekList(List<_Week> list) {
    final sel = _weekIdx.clamp(0, list.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _weekRow(list[i], selected: i == sel, index: i),
        ],
        // Maçtan Kesit Al: seçili maçın altında.
        if (list[sel].id.isNotEmpty)
          UserClipRow(
            matchId: list[sel].id,
            title: '${list[sel].homeName} – ${list[sel].awayName}',
          ),
      ],
    );
  }

  Widget _weekRow(_Week d, {required bool selected, required int index}) {
    final mine = [
      if (d.goals > 0) '${d.goals} gol',
      if (d.assists > 0) '${d.assists} asist',
    ].join(' · ');
    return _rowBox(
      selected: selected,
      onTap: () {
        if (selected) {
          if (d.id.isNotEmpty) openRefereeMatch(context, d.id);
        } else {
          setState(() => _weekIdx = index);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _leagueLabel(
            _nameOf(d),
            trailing: d.week == null ? '' : '${d.week}. hafta',
          ),
          _pairRow(
            homeName: d.homeShort.isNotEmpty ? d.homeShort : d.homeName,
            homeLogo: d.homeLogo,
            awayName: d.awayShort.isNotEmpty ? d.awayShort : d.awayName,
            awayLogo: d.awayLogo,
            center: SizedBox(
              width: _centerWidth,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${d.hs} – ${d.as}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 26,
                    height: 1.05,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          // Sonuç etiketi (Galibiyet/Beraberlik) yazılmaz: skor yeterli.
          if (mine.isNotEmpty || d.cards.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (mine.isNotEmpty) ...[
                  Text(
                    mine,
                    style: TextStyle(
                      color: _green,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
                const Spacer(),
                for (final c in d.cards) ...[
                  const SizedBox(width: 4),
                  _cardMark(c.red),
                ],
              ],
            ),
          ],
          // Maçın onaylı özeti (çoklu turnuvada da): dokununca oynatıcı.
          if (d.id.isNotEmpty)
            MatchSummaryPill(key: ValueKey('ozet_${d.id}'), matchId: d.id),
          if (d.banLeft > 0) ...[const SizedBox(height: 8), _banBand(d)],
          if (selected && _tagWeek) _posterTag(),
        ],
      ),
    );
  }

  /// GEÇEN MAÇ: son maçın manşeti (gol/asist varsa) ya da sonucu; eski üst
  /// alanın aynısı. Dokununca maç detayı.
  Widget _lastMatchPage(_Week d) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: d.id.isEmpty ? null : () => openRefereeMatch(context, d.id),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (d.hasHeadline) _headline(d) else _board(d),
        // Maçın onaylı özeti: tek satır şerit, dokununca tam sayfa oynatıcı.
        if (d.id.isNotEmpty)
          MatchSummaryPill(key: ValueKey('ozet_${d.id}'), matchId: d.id),
        if ((d.events.isNotEmpty && d.clips.isEmpty) || d.cards.isNotEmpty) ...[
          const SizedBox(height: 10),
          _minuteChips(d),
        ],
        if (d.banLeft > 0) ...[const SizedBox(height: 10), _banBand(d)],
        // Maçtan Kesit Al: bitmiş maçta 2 gün (kesit alınamıyorsa görünmez).
        if (d.id.isNotEmpty)
          UserClipRow(matchId: d.id, title: '${d.homeName} – ${d.awayName}'),
      ],
    ),
  );

  static const _yellow = Color(0xFFFACC15);
  static const _red = Color(0xFFEF4444);

  /// Küçük kart simgesi (sarı ya da kırmızı dikdörtgen).
  Widget _cardMark(bool red, {double w = 9, double h = 13}) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: red ? _red : _yellow,
      borderRadius: AppStyle.r(2),
    ),
  );

  /// Sezon şeridindeki kart sayısı: simge + sayı.
  Widget _cardCount(bool red, int n) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _cardMark(red, w: 10, h: 14),
      const SizedBox(width: 3),
      Text(
        '$n',
        style: const TextStyle(
          fontFamily: 'BarlowCondensed',
          fontWeight: FontWeight.w800,
          fontSize: 20,
          height: 1,
          color: Colors.white,
        ),
      ),
    ],
  );

  /// Süren ceza: kırmızı bant, sıradaki maçı yazar.
  Widget _banBand(_Week d) {
    final title = d.banLeft > 1
        ? 'Sonraki ${d.banLeft} maçta cezalısın'
        : 'Sonraki maçta cezalısın';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: 0.14),
        borderRadius: AppStyle.r(12),
        border: Border.all(color: _red.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          _cardMark(true, w: 12, h: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFFFECACA),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (d.banNext.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${d.banNext} oynayamazsın',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// BUGÜN: bugünkü her maç bir sayfa (birden fazla turnuvada oynayan
  /// için yana kaydırılır; turnuva adı başlıktaki sarı etikette).
  Widget _todayPage(List<_Today> list) {
    if (list.length == 1) return _todayBoard(list.first);
    final idx = _todayIdx.clamp(0, list.length - 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 168,
          child: PageView(
            controller: _todayPager,
            onPageChanged: (i) => setState(() => _todayIdx = i),
            children: [for (final t in list) _todayBoard(t)],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < list.length; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == idx ? _gold : Colors.white24,
                ),
              ),
          ],
        ),
      ],
    );
  }

  static bool _isToday(_Today t) {
    final n = DateTime.now();
    return t.date.year == n.year &&
        t.date.month == n.month &&
        t.date.day == n.day;
  }

  /// Maç öncesi afişi: maç günü ve bir gün önce.
  static bool _posterDay(_Today t) {
    final n = DateTime.now();
    final d = DateTime(t.date.year, t.date.month, t.date.day);
    final diff = d.difference(DateTime(n.year, n.month, n.day)).inDays;
    return diff == 0 || diff == 1;
  }

  static const _dayNames = [
    'PAZARTESİ',
    'SALI',
    'ÇARŞAMBA',
    'PERŞEMBE',
    'CUMA',
    'CUMARTESİ',
    'PAZAR',
  ];
  static const _monthNames = [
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

  /// Gün etiketi: BUGÜN, YARIN ya da gün adı.
  static String _dayLabel(_Today t) {
    final n = DateTime.now();
    final d = DateTime(t.date.year, t.date.month, t.date.day);
    final diff = d.difference(DateTime(n.year, n.month, n.day)).inDays;
    if (diff == 0) return 'BUGÜN';
    if (diff == 1) return 'YARIN';
    return _dayNames[d.weekday - 1];
  }

  static String _dateText(_Today t) =>
      '${t.date.day} ${_monthNames[t.date.month - 1]}';

  String _countdown(_Today t) {
    final k = t.kickoff;
    if (k == null) return '';
    final left = k.difference(DateTime.now());
    if (left.isNegative) return '';
    if (!_isToday(t)) {
      final days = DateTime(k.year, k.month, k.day)
          .difference(
            DateTime.now().copyWith(
              hour: 0,
              minute: 0,
              second: 0,
              millisecond: 0,
              microsecond: 0,
            ),
          )
          .inDays;
      return days <= 1 ? 'Yarın' : '$days gün kaldı';
    }
    final h = left.inHours;
    final m = left.inMinutes % 60;
    return h > 0 ? '$h sa $m dk kaldı' : '$m dk kaldı';
  }

  Widget _todayBoard(_Today t) {
    Widget team(String name, String logo) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _crest(logo, 46),
        const SizedBox(height: 5),
        _FitName(text: shortTeamName(name).trUpper, align: TextAlign.center),
      ],
    );
    final cd = _countdown(t);
    final k = t.kickoff;
    if (k != null && !DateTime.now().isBefore(k)) _ensureLive(t);
    final live = _live[t.id];
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: t.id.isEmpty ? null : () => openRefereeMatch(context, t.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: AppStyle.r(12),
            ),
            child: Row(
              children: [
                Expanded(child: team(t.homeName, t.homeLogo)),
                if (live != null)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        live.$3 == MatchStatus.halftime
                            ? '● DEVRE ARASI'
                            : _canliLabel(t),
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          letterSpacing: 1.4,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${live.$1} – ${live.$2}',
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          fontSize: 38,
                          height: 1,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  )
                else
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _isToday(t)
                            ? 'BUGÜN'
                            : '${_dayLabel(t)} · ${_dateText(t).trUpper}',
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                          letterSpacing: 1.8,
                          color: _gold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t.time.isEmpty ? '--:--' : t.time,
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          fontSize: 38,
                          height: 1,
                          color: Colors.white,
                        ),
                      ),
                      if (cd.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            borderRadius: AppStyle.r(20),
                          ),
                          child: Text(
                            cd,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                Expanded(child: team(t.awayName, t.awayLogo)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  t.pitch,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              if (t.week != null)
                Text(
                  '${t.week}. hafta',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
            ],
          ),
          // Anket hangi turnuvada olursa olsun burada yanıtlanır.
          if (_pollFor(t) && t.id != _mgrMatchId) ...[
            const SizedBox(height: 8),
            _pollStrip(t),
          ],
        ],
      ),
    );
  }

  /// Sorumlunun Esame / Anket düğmelerinin gösterildiği maç.
  String? _mgrMatchId;

  bool _pollFor(_Today t) =>
      t.pollOpen && t.pollId.isNotEmpty && (_pid ?? '').isNotEmpty;

  Widget _pollStrip(_Today t) => _PollAnswerStrip(
    key: ValueKey('poll-${t.pollId}'),
    pollId: t.pollId,
    playerId: _pid!,
    matchId: t.id,
    teamId: t.myTeam,
    initial: t.answer,
  );

  /// BUGÜN sekmesinde sezon şeridi: o turnuvadaki maç, gol, asist; gol ve
  /// asist yoksa takımın puanı.
  List<(String, String)> _todaySeasonItems(_Today t) {
    if (t.played <= 0) return const [];
    return [
      ('${t.played}', 'Maç'),
      if (t.goals > 0) ('${t.goals}', 'Gol'),
      if (t.assists > 0) ('${t.assists}', 'Asist'),
      if (t.teamPoints > 0) ('${t.teamPoints}', 'Takım puanı'),
    ].take(3).toList();
  }

  /// Sezon şeridi: en çok üç kutu. Sıfır olan gösterilmez, yerini sıradaki
  /// alır (gol/asisti olmayan oyuncu galibiyet ve takım sırasını görür).
  List<(String, String)> _seasonItems(_Week d) {
    if (d.played <= 0) return const [];
    return [
      ('${d.played}', 'Maç'),
      if (d.keeper && d.seasonSaves > 0) ('${d.seasonSaves}', 'Kurtarış'),
      if (d.keeper && d.seasonClean > 0) ('${d.seasonClean}', 'Gol Yemeden'),
      if (d.seasonGoals > 0) ('${d.seasonGoals}', 'Gol'),
      if (d.seasonAssists > 0) ('${d.seasonAssists}', 'Asist'),
      if (d.wins > 0) ('${d.wins}', 'Galibiyet'),
      if (d.rank != null)
        ('${d.rank}.', d.groups > 1 ? 'Grup sırası' : 'Lig sırası'),
    ].take(3).toList();
  }

  /// Maç afişi verisi. [extra] dokununca okunan bilgiler (turnuva, forma
  /// numarası, saha, ad); kart küçük resmi onsuz çizilir.
  MatchPosterData _posterData(
    _Week d, {
    String first = '',
    String last = '',
    String number = '',
    String leagueName = '',
    String leagueLogo = '',
    String pitch = '',
    String rosterTeam = '',
    PosterPalette? palette,
  }) {
    final mineHome = rosterTeam.isNotEmpty
        ? rosterTeam == d.homeId
        : (d.mineHome ?? true);
    String full(String raw) => posterTeamName(raw).trUpper;
    final goals = [
      for (final e in d.events)
        if (!e.assist) e.label,
    ];
    final assists = [
      for (final e in d.events)
        if (e.assist) e.label,
    ];
    String mins(List<String> l) => l.where((x) => x.isNotEmpty).join(' ');
    final a = d.awards.isEmpty ? null : d.awards.first;
    return MatchPosterData(
      firstName: first,
      lastName: last,
      number: number,
      leagueName: leagueName,
      leagueLogo: leagueLogo,
      week: d.week,
      cupName: d.cupName,
      cupRound: d.cupRound,
      home: PosterTeam(
        name: full(d.homeFull),
        logo: d.homeLogo,
        score: d.hs,
        own: mineHome,
      ),
      away: PosterTeam(
        name: full(d.awayFull),
        logo: d.awayLogo,
        score: d.as,
        own: !mineHome,
      ),
      teamName: full(mineHome ? d.homeFull : d.awayFull),
      teamLogo: mineHome ? d.homeLogo : d.awayLogo,
      pitch: pitch.trUpper,
      contributions: [
        if (goals.isNotEmpty)
          PosterContribution(
            count: goals.length,
            assist: false,
            minutes: mins(goals),
          ),
        if (assists.isNotEmpty)
          PosterContribution(
            count: assists.length,
            assist: true,
            minutes: mins(assists),
          ),
      ],
      // Kartın sezon şeridiyle aynı kural: sıfırlar yerine sıradaki bilgi.
      season: d.played <= 0
          ? const []
          : [
              ('${d.played}', 'MAÇ'),
              if (d.seasonGoals > 0) ('${d.seasonGoals}', 'GOL'),
              if (d.seasonAssists > 0) ('${d.seasonAssists}', 'ASİST'),
              if (d.wins > 0) ('${d.wins}', 'GALİBİYET'),
              if (d.rank != null) ('${d.rank}.', 'SIRA'),
            ].take(3).toList(),
      award: a?.title ?? '',
      awardStar: a?.mark == '★',
      palette: palette ?? _themePalette(d),
    );
  }

  /// Seçili turnuva bu maçınkiyse onun renkleri (kart küçük resmi için);
  /// değilse null (afiş penceresi turnuvanın renklerini okur).
  PosterPalette? _themePalette(_Week d) {
    final t = ActiveTournament.theme.value;
    if (t == null || t.leagueId != _leagueOf(d)) return null;
    return PosterPalette.fromColors(t.primary, t.secondary);
  }

  bool _posterBusy = false;

  /// Futbolcunun bu maçtaki takımı (bilinmiyorsa boş).
  String _myTeamId(_Week d) => d.mineHome == null
      ? ''
      : d.mineHome!
      ? d.homeId
      : d.awayId;

  /// Takım afişi seçeneği: takımın sorumlusuna (yeni özellik: admin her
  /// zaman, diğerleri team_result_poster_enabled açıksa).
  bool _teamPosterFor(_Week d) {
    final team = _myTeamId(d);
    if (team.isEmpty || d.id.isEmpty) return false;
    final s = AppSession.of(context).value;
    if (s.isAdmin) return true;
    return AppSettings.teamPosterEnabled.value &&
        s.managedTeams.any((t) => t.teamId == team);
  }

  /// Takım afişinin küçük görüntüsü: takım fotoğrafı + skor şeridi.
  Widget _teamThumb(_Week d) {
    final photo = d.photos.isNotEmpty ? d.photos.first : '';
    return SizedBox(
      width: 46,
      height: 57.5,
      child: ColoredBox(
        color: const Color(0xFF0B1322),
        child: Column(
          children: [
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              width: 46,
              child: photo.isEmpty
                  ? const Icon(
                      Icons.groups_rounded,
                      color: Colors.white38,
                      size: 20,
                    )
                  : WebSafeImage(url: photo, fit: BoxFit.cover),
            ),
            const Spacer(),
            Container(
              height: 1.5,
              color: _gold,
              margin: const EdgeInsets.symmetric(horizontal: 4),
            ),
            Container(
              height: 7,
              margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Container(color: const Color(0xFFF4F6FA)),
                  ),
                  Expanded(
                    flex: 2,
                    child: Container(color: const Color(0xFF0B1322)),
                  ),
                  Expanded(
                    flex: 4,
                    child: Container(color: const Color(0xFFF4F6FA)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Hangi afiş? (Kendi afişim / Takım afişi) — maç sonu ve maç günü.
  Future<String?> _askPosterKind(Widget meThumb, Widget teamThumb) async {
    Widget option(BuildContext ctx, Widget thumb, String label, String value) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.white.withValues(alpha: 0.04),
            shape: RoundedRectangleBorder(
              borderRadius: AppStyle.r(14),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: InkWell(
              borderRadius: AppStyle.r(14),
              onTap: () => Navigator.pop(ctx, value),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    ClipRRect(borderRadius: AppStyle.r(5), child: thumb),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white54,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppStyle.c(0xFF1E293B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: AppStyle.r(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Hangi afişi paylaşacaksın?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              option(ctx, meThumb, 'Kendi afişim', 'me'),
              option(ctx, teamThumb, 'Takım afişi', 'team'),
            ],
          ),
        ),
      ),
    );
  }

  /// Takım sorumlusunda tek PAYLAŞ: hangi afiş olduğu sorulur.
  Future<void> _choosePoster(_Week d) async {
    final session = AppSession.of(context).value;
    final name = (session.displayName ?? '').trim().split(RegExp(r'\s+'));
    final thumbPhoto = d.photos.isNotEmpty
        ? d.photos.first
        : (session.photoUrl ?? '').trim();
    final meThumb = SizedBox(
      width: 46,
      height: 57.5,
      child: FittedBox(
        child: PosterOptions(
          style: const PosterStyle(format: PosterFormat.post),
          child: MatchPlayerPoster(
            data: _posterData(
              d,
              first: name.length > 1
                  ? name.sublist(0, name.length - 1).join(' ').trUpper
                  : '',
              last: name.last.trUpper,
            ),
            photo: thumbPhoto.isEmpty ? null : NetworkImage(thumbPhoto),
          ),
        ),
      ),
    );
    final picked = await _askPosterKind(meThumb, _teamThumb(d));
    if (!mounted || picked == null) return;
    if (picked == 'me') {
      await _openPoster(d);
    } else {
      await _openTeamPoster(d);
    }
  }

  Future<void> _openTeamPoster(_Week d) async {
    if (_posterBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _posterBusy = true);
    try {
      await openTeamResultPoster(
        context,
        leagueId: _leagueOf(d),
        matchId: d.id,
        teamId: _myTeamId(d),
        week: d.week,
        homeId: d.homeId,
        awayId: d.awayId,
        homeName: d.homeFull.isNotEmpty ? d.homeFull : d.homeName,
        awayName: d.awayFull.isNotEmpty ? d.awayFull : d.awayName,
        homeLogo: d.homeLogo,
        awayLogo: d.awayLogo,
        homeScore: d.hs,
        awayScore: d.as,
        onLoaded: () {
          if (mounted) setState(() => _posterBusy = false);
        },
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Afiş açılamadı, tekrar dene.')),
      );
    } finally {
      if (mounted) setState(() => _posterBusy = false);
    }
  }

  /// Kartın altında: afişin küçük hâli + "Paylaş". Takım sorumlusunda iki
  /// küçük görüntü (kendi + takım) ve tek PAYLAŞ; basınca seçim sorulur.
  Widget _posterStrip(_Week d, {String? matchLabel}) {
    final session = AppSession.of(context).value;
    final thumbPhoto = d.photos.isNotEmpty
        ? d.photos.first
        : (session.photoUrl ?? '').trim();
    final name = (session.displayName ?? '').trim().split(RegExp(r'\s+'));
    final team = _teamPosterFor(d);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _posterBusy
          ? null
          : () => team ? _choosePoster(d) : _openPoster(d),
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.25),
          borderRadius: AppStyle.r(12),
          border: Border.all(color: _gold.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: AppStyle.r(4),
              child: SizedBox(
                width: 46,
                height: 57.5,
                child: FittedBox(
                  child: PosterOptions(
                    style: const PosterStyle(format: PosterFormat.post),
                    child: MatchPlayerPoster(
                      data: _posterData(
                        d,
                        first: name.length > 1
                            ? name.sublist(0, name.length - 1).join(' ').trUpper
                            : '',
                        last: name.last.trUpper,
                      ),
                      photo: thumbPhoto.isEmpty
                          ? null
                          : NetworkImage(thumbPhoto),
                    ),
                  ),
                ),
              ),
            ),
            if (team) ...[
              const SizedBox(width: 6),
              ClipRRect(borderRadius: AppStyle.r(4), child: _teamThumb(d)),
            ],
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    team ? 'Afişler hazır' : 'Maç afişin hazır',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    matchLabel ??
                        (team
                            ? 'Kendi ve takım afişin'
                            : 'Fotoğrafını seç, paylaş'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: matchLabel == null ? Colors.white60 : _gold,
                      fontSize: 12,
                      fontWeight: matchLabel == null
                          ? FontWeight.w400
                          : FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _green,
                borderRadius: AppStyle.r(10),
              ),
              child: _posterBusy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kAdminOnAccent,
                          ),
                        ),
                      ),
                    )
                  : Icon(
                      Icons.ios_share_rounded,
                      size: 20,
                      color: kAdminOnAccent,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- Maç günü afişleri (BUGÜN sekmesi) ----------------

  MatchDayPosterData _mdData(_Today t) {
    String full(String raw) => posterTeamName(raw);
    return MatchDayPosterData(
      leagueName: t.leagueName,
      leagueLogo: t.leagueLogo,
      week: t.week,
      cupName: t.cupName,
      cupRound: t.cupRound,
      dateLabel: matchDayDateLabel(t.date),
      dayLabel: matchDayName(t.date),
      time: t.time,
      pitch: t.pitch,
      home: MatchDayPosterTeam(name: full(t.homeName), logo: t.homeLogo),
      away: MatchDayPosterTeam(name: full(t.awayName), logo: t.awayLogo),
      teamColor: t.teamColor,
      season: t.played <= 0
          ? const []
          : [
              ('${t.played}', 'MAÇ'),
              if (t.goals > 0) ('${t.goals}', 'GOL'),
              if (t.assists > 0) ('${t.assists}', 'ASİST'),
            ],
      form: t.form,
      teamPlayed: t.teamPlayed,
      teamPoints: t.teamPoints,
      badge: _isToday(t) ? 'BUGÜN' : 'YARIN',
    );
  }

  /// Takım afişi: admin her zaman; diğerleri o takımın sorumlusuysa.
  bool _mdTeamFor(_Today t) {
    if (t.myTeam.isEmpty) return false;
    final s = AppSession.of(context).value;
    if (s.isAdmin) return true;
    return s.managedTeams.any((m) => m.teamId == t.myTeam);
  }

  /// Turnuvanın afiş ailesinin görünüşü (Dalga, Çapraz…); ilk istekte
  /// okunur, gelince küçük afişler ailenin görünüşüyle yeniden çizilir.
  final Map<String, PosterLook?> _mdLooks = {};

  PosterLook? _mdLook(String leagueId) {
    if (leagueId.isEmpty || _mdLooks.containsKey(leagueId)) {
      return _mdLooks[leagueId];
    }
    _mdLooks[leagueId] = null;
    posterLookForLeague(leagueId).then((l) {
      if (!mounted || l == null) return;
      setState(() => _mdLooks[leagueId] = l);
    });
    return null;
  }

  Widget _mdThumb(_Today t, {required bool team}) {
    final photo = team
        ? t.teamPhoto
        : (AppSession.of(context).value.photoUrl ?? '').trim();
    final data = _mdData(t);
    final img = photo.isEmpty ? null : NetworkImage(photo);
    return SizedBox(
      width: 46,
      height: 57.5,
      child: FittedBox(
        child: PosterOptions(
          style: const PosterStyle(format: PosterFormat.post),
          child: PosterLookScope(
            look: _mdLook(t.leagueId),
            child: team
                ? MatchDayTeamPoster(data: data, photo: img, showStats: false)
                : MatchDayTicketPoster(data: data, photo: img),
          ),
        ),
      ),
    );
  }

  /// BUGÜN sekmesinin altında: maç günü afişlerinin küçük hâli + PAYLAŞ.
  Widget _matchDayStrip(_Today t, {String? matchLabel}) {
    final team = _mdTeamFor(t);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _posterBusy
          ? null
          : () async {
              if (!team) return _openMatchDayPoster(t);
              final picked = await _askPosterKind(
                _mdThumb(t, team: false),
                _mdThumb(t, team: true),
              );
              if (!mounted || picked == null) return;
              if (picked == 'me') {
                await _openMatchDayPoster(t);
              } else {
                await _openMatchDayTeamPoster(t);
              }
            },
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.25),
          borderRadius: AppStyle.r(12),
          border: Border.all(color: _gold.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: AppStyle.r(4),
              child: _mdThumb(t, team: false),
            ),
            if (team) ...[
              const SizedBox(width: 6),
              ClipRRect(
                borderRadius: AppStyle.r(4),
                child: _mdThumb(t, team: true),
              ),
            ],
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    team ? 'Maç günü afişlerin hazır' : 'Maç günü afişin hazır',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    matchLabel ??
                        (team
                            ? 'Kendi ve takım afişin'
                            : 'Fotoğrafını seç, paylaş'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: matchLabel == null ? Colors.white60 : _gold,
                      fontSize: 12,
                      fontWeight: matchLabel == null
                          ? FontWeight.w400
                          : FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _green,
                borderRadius: AppStyle.r(10),
              ),
              child: _posterBusy
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kAdminOnAccent,
                          ),
                        ),
                      ),
                    )
                  : Icon(
                      Icons.ios_share_rounded,
                      size: 20,
                      color: kAdminOnAccent,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Bilet afişi: fotoğraf sırası profil fotoğrafı (büyük boy), sonra
  /// takım fotoğrafı; pencerede telefondan da seçilebilir.
  Future<void> _openMatchDayPoster(_Today t) async {
    final pid = _pid;
    if (pid == null || _posterBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _posterBusy = true);
    try {
      Map? player;
      // Turnuva fotoğrafı: bu turnuvanın fotoğrafı, yoksa kendi fotoğrafı.
      final photosF = LeaguePhotos.ensure(t.leagueId);
      try {
        player = await _sb
            .from('players')
            .select('surname, photo_url, photo_league_id')
            .eq('id', pid)
            .maybeSingle();
      } catch (_) {}
      await photosF;
      if (!mounted) return;
      final profileRaw =
          LeaguePhotos.pick(
            pid,
            url: player?['photo_url']?.toString(),
            urlLeagueId: player?['photo_league_id']?.toString(),
            leagueId: t.leagueId,
          ) ??
          '';
      final choices = <String>[
        if (profileRaw.isNotEmpty) SupabaseImageUploadService.hdUrl(profileRaw),
        if (t.teamPhoto.isNotEmpty) t.teamPhoto,
      ];
      final data = _mdData(t);
      final look =
          _mdLooks[t.leagueId] ?? await posterLookForLeague(t.leagueId);
      if (!mounted) return;
      final slug =
          [
                (player?['surname'] ?? '').toString().trim(),
                if (t.week != null) '${t.week}_hafta',
              ]
              .where((x) => x.isNotEmpty)
              .join('_')
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), '_');
      setState(() => _posterBusy = false);
      // Sezon sayıları satırı isteğe bağlı (anahtar yalnız satır varsa).
      final showSeason = ValueNotifier(true);
      try {
        await showPosterPreview(
          context: context,
          title: 'Maç Günü Afişi',
          fileName: 'mac_gunu_$slug',
          formats: const [PosterFormat.story, PosterFormat.post],
          imageUrls: [
            t.leagueLogo,
            t.homeLogo,
            t.awayLogo,
          ].where((u) => u.isNotEmpty).toList(),
          controls: data.season.isEmpty
              ? null
              : ValueListenableBuilder<bool>(
                  valueListenable: showSeason,
                  builder: (_, on, _) => SwitchListTile.adaptive(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                    value: on,
                    activeTrackColor: kAdminAccent,
                    onChanged: (v) => showSeason.value = v,
                    title: const Text(
                      'Sezon bilgisi gösterilsin',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                ),
          photoPoster: (photo, frame) => ValueListenableBuilder<bool>(
            valueListenable: showSeason,
            builder: (_, on, _) => PosterLookScope(
              look: look,
              child: MatchDayTicketPoster(
                data: data,
                photo: photo,
                frame: frame,
                showSeason: on,
              ),
            ),
          ),
          photoUrl: choices.isEmpty ? null : choices.first,
          photoChoices: choices,
        );
      } finally {
        showSeason.dispose();
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Afiş açılamadı, tekrar dene.')),
      );
    } finally {
      if (mounted) setState(() => _posterBusy = false);
    }
  }

  /// Takım afişi: takımın son takım fotoğrafı (yoksa telefondan seçilir).
  Future<void> _openMatchDayTeamPoster(_Today t) async {
    if (_posterBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final data = _mdData(t);
      final look =
          _mdLooks[t.leagueId] ?? await posterLookForLeague(t.leagueId);
      if (!mounted) return;
      // Takım istatistiği isteğe bağlı (varsayılan kapalı).
      final showStats = ValueNotifier(false);
      await showPosterPreview(
        context: context,
        title: 'Maç Günü Afişi',
        fileName: 'mac_gunu_takim${t.week != null ? '_${t.week}_hafta' : ''}',
        formats: const [PosterFormat.story, PosterFormat.post],
        imageUrls: [
          t.leagueLogo,
          t.homeLogo,
          t.awayLogo,
        ].where((u) => u.isNotEmpty).toList(),
        controls: data.form.isEmpty
            ? null
            : ValueListenableBuilder<bool>(
                valueListenable: showStats,
                builder: (_, on, _) => SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                  value: on,
                  activeTrackColor: kAdminAccent,
                  onChanged: (v) => showStats.value = v,
                  title: const Text(
                    'Takım istatistiği gösterilsin',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  subtitle: const Text(
                    'Son maçlar ve puan',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
              ),
        photoPoster: (photo, frame) => ValueListenableBuilder<bool>(
          valueListenable: showStats,
          builder: (_, on, _) => PosterLookScope(
            look: look,
            child: MatchDayTeamPoster(
              data: data,
              photo: photo,
              frame: frame,
              showStats: on,
            ),
          ),
        ),
        photoUrl: t.teamPhoto.isEmpty ? null : t.teamPhoto,
        photoChoices: [if (t.teamPhoto.isNotEmpty) t.teamPhoto],
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Afiş açılamadı, tekrar dene.')),
      );
    }
  }

  /// Afiş penceresi: dokununca turnuva, forma numarası, saha, ad ve maçın
  /// bütün fotoğrafları okunur (kart isteği hafif kalsın). Fotoğraf sırası:
  /// bu maçta "Bu benim" denenler, profil fotoğrafı, maçın diğer anları,
  /// takım fotoğrafları. Pencerede telefondan fotoğraf da seçilebilir.
  Future<void> _openPoster(_Week d) async {
    final pid = _pid;
    if (pid == null || _posterBusy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _posterBusy = true);
    Future<Object?> safe(Future<Object?> f) async {
      try {
        return await f;
      } catch (_) {
        return null;
      }
    }

    try {
      final r = await Future.wait<Object?>([
        safe(
          _sb
              .from('leagues')
              .select('name, logo_url, theme_primary, theme_secondary')
              .eq('id', _leagueOf(d))
              .maybeSingle(),
        ),
        safe(
          _sb
              .from('match_rosters')
              .select('jersey_number, team_id')
              .eq('match_id', d.id)
              .eq('player_id', pid)
              .maybeSingle(),
        ),
        safe(
          _sb
              .from('matches')
              .select('pitches(name)')
              .eq('id', d.id)
              .maybeSingle(),
        ),
        safe(
          _sb
              .from('players')
              .select('name, surname, photo_url, photo_league_id')
              .eq('id', pid)
              .maybeSingle(),
        ),
        safe(
          _sb
              .from('match_media')
              .select('id, url, media_type, team_id')
              .eq('match_id', d.id)
              .inFilter('media_type', ['Önemli An', 'Takım Fotosu'])
              .order('created_at'),
        ),
        safe(
          _sb
              .from('player_photo_stars')
              .select('media_id')
              .eq('player_id', pid),
        ),
        // Turnuva fotoğrafı haritası (cihaz kopyası varsa sorgusuz).
        LeaguePhotos.ensure(_leagueOf(d)),
      ]);
      if (!mounted) return;
      final league = r[0] as Map?;
      final roster = r[1] as Map?;
      final match = r[2] as Map?;
      final player = r[3] as Map?;
      final media = [
        if (r[4] is List)
          for (final x in r[4] as List)
            if (x is Map && (x['url'] ?? '').toString().trim().isNotEmpty) x,
      ];
      final stars = {
        if (r[5] is List)
          for (final x in r[5] as List)
            if (x is Map) x['media_id'].toString(),
      };

      final first = (player?['name'] ?? '').toString().trim();
      final last = (player?['surname'] ?? '').toString().trim();
      final data = _posterData(
        d,
        first: first.trUpper,
        last: last.trUpper,
        number: (roster?['jersey_number'] ?? '').toString(),
        leagueName: (league?['name'] ?? '').toString(),
        leagueLogo: (league?['logo_url'] ?? '').toString(),
        pitch: ((match?['pitches'] as Map?)?['name'] ?? '').toString(),
        rosterTeam: (roster?['team_id'] ?? '').toString(),
        palette: PosterPalette.of(
          league?['theme_primary']?.toString(),
          league?['theme_secondary']?.toString(),
        ),
      );

      final profileRaw =
          LeaguePhotos.pick(
            pid,
            url: player?['photo_url']?.toString(),
            urlLeagueId: player?['photo_league_id']?.toString(),
            leagueId: _leagueOf(d),
          ) ??
          '';
      final profile = profileRaw.isEmpty
          ? ''
          : SupabaseImageUploadService.hdUrl(profileRaw);
      String url(Map x) => x['url'].toString().trim();
      final choices = <String>[];
      void add(String u) {
        if (u.isNotEmpty && !choices.contains(u)) choices.add(u);
      }

      // Maç Fotoğrafı afişi: önce "Bu benim" dediği, sonra takımının bu
      // maçtaki takım fotosu, maçtan fotoğraflar; profil fotoğrafı en sonda.
      final myTeam = (roster?['team_id'] ?? '').toString().isNotEmpty
          ? (roster?['team_id'] ?? '').toString()
          : _myTeamId(d);
      for (final x in media) {
        if (stars.contains(x['id'].toString())) add(url(x));
      }
      for (final x in media) {
        if (x['media_type'] == 'Takım Fotosu' &&
            (x['team_id'] ?? '').toString() == myTeam) {
          add(url(x));
        }
      }
      for (final x in media) {
        if (x['media_type'] == 'Önemli An') add(url(x));
      }
      for (final x in media) {
        add(url(x));
      }
      add(profile);

      final slug = [
        last,
        if (d.week != null) '${d.week}_hafta',
      ].join('_').toLowerCase().replaceAll(RegExp(r'\s+'), '_');
      // Turnuvanın Oyuncu Maç Afişi seçimi (turnuva tasarımı seçiliyse o da).
      final opts = await PosterChoices.load(
        _leagueOf(d),
        PosterCategory.motm,
        const ['classic'],
      ).then((o) => o.codedFirst(const ['classic']));
      if (!mounted) return;
      final pick = ValueNotifier(opts.initial);
      final tpl = opts.template;
      final tplData = matchPlayerTemplateData(data);
      // Pencere açıkken düğmede dönen gösterge kalmasın.
      setState(() => _posterBusy = false);
      try {
        await showPosterPreview(
          lookLeagueId: _leagueOf(d),
          context: context,
          title: 'Maç Afişi',
          fileName: 'mac_afisi_$slug',
          formats: const [PosterFormat.post, PosterFormat.story],
          imageUrls: [
            data.leagueLogo,
            d.homeLogo,
            d.awayLogo,
          ].where((u) => u.isNotEmpty).toList(),
          controls: opts.keys.length < 2
              ? null
              : PosterDesignTabs<String>(
                  value: pick,
                  values: opts.keys,
                  label: (k) => opts.labelOf(k, (_) => 'Maç Fotoğrafı'),
                ),
          photoPoster: (photo, frame) => ValueListenableBuilder<String>(
            valueListenable: pick,
            builder: (_, k, _) => k == PosterChoices.tplKey && tpl != null
                ? TemplatePoster(
                    template: tpl,
                    layout: 'motm',
                    data: tplData.withPicture(photo),
                  )
                : MatchPlayerPoster(data: data, photo: photo, frame: frame),
          ),
          photoUrl: choices.isEmpty ? null : choices.first,
          photoChoices: choices,
          choicesTitle: 'MAÇ FOTOĞRAFLARI',
        );
      } finally {
        pick.dispose();
      }
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Afiş açılamadı, tekrar dene.')),
      );
    } finally {
      if (mounted) setState(() => _posterBusy = false);
    }
  }

  Widget _crest(String url, [double size = 26]) => SizedBox(
    width: size,
    height: size,
    child: url.isEmpty
        ? Icon(Icons.shield_outlined, color: Colors.white38, size: size * 0.85)
        : WebSafeImage(url: url, fit: BoxFit.contain),
  );

  /// Manşet: solda gol/asist sayısı, sağda sonuç etiketi ve iki takım.
  Widget _headline(_Week d) {
    Widget num(int n, String unit, Color color, double size) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$n',
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w800,
            fontSize: size,
            height: 0.9,
            color: color,
          ),
        ),
        Text(
          unit,
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.34,
            letterSpacing: 1,
            color: color,
          ),
        ),
      ],
    );
    final both =
        [d.goals, d.assists, d.saveCount].where((n) => n > 0).length > 1;
    final size = both ? 46.0 : 58.0;

    Widget teamRow(String logo, String name, int score, bool lost) => Opacity(
      opacity: lost ? 0.6 : 1,
      child: Row(
        children: [
          _crest(logo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name.trUpper,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                // Uzun ad önce küçülür, yine sığmazsa "…" ile kesilir.
                fontSize: name.length > 16 ? 14.5 : 17,
                letterSpacing: 0.3,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$score',
            style: const TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: 23,
              height: 1,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );

    return Row(
      children: [
        SizedBox(
          width: 104,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Kalecide gol attıysa gol yine önde; sonra kurtarış.
                if (d.goals > 0) num(d.goals, 'GOL', _gold, size),
                if (d.goals > 0 && (d.assists > 0 || d.saveCount > 0))
                  const SizedBox(width: 10),
                if (d.assists > 0) num(d.assists, 'ASİST', _green, size),
                if (d.assists > 0 && d.saveCount > 0) const SizedBox(width: 10),
                if (d.saveCount > 0) num(d.saveCount, 'KURTARIŞ', _sky, size),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              teamRow(d.homeLogo, d.homeName, d.hs, d.hs < d.as),
              const SizedBox(height: 6),
              teamRow(d.awayLogo, d.awayName, d.as, d.as < d.hs),
            ],
          ),
        ),
      ],
    );
  }

  /// Gol/asist yoksa: doğrudan maç sonucu (arma + ad, ortada skor).
  Widget _board(_Week d) {
    Widget side(String logo, String name, bool mine) => Expanded(
      child: Column(
        children: [
          _crest(logo, 44),
          const SizedBox(height: 7),
          Text(
            name.trUpper,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: 16,
              height: 1.1,
              letterSpacing: 0.3,
              color: mine ? _green : Colors.white,
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          side(d.homeLogo, d.homeName, d.mineHome == true),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${d.hs}-${d.as}',
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: 46,
                  height: 1,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          side(d.awayLogo, d.awayName, d.mineHome == false),
        ],
      ),
    );
  }

  /// Videosu olmayan gol/asistlerin dakika rozetleri.
  /// Videolu gollerin rozeti GOL & ASİST sekmesinde; kart rozetleri her zaman.
  Widget _minuteChips(_Week d) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final c in d.cards)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: (c.red ? _red : _yellow).withValues(alpha: 0.16),
            borderRadius: AppStyle.r(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cardMark(c.red),
              if (c.label.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  c.label,
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    color: c.red
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFFDE68A),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      if (d.clips.isEmpty)
        for (final e in d.events)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: (e.assist ? _green : _gold).withValues(alpha: 0.16),
              borderRadius: AppStyle.r(99),
            ),
            child: Text(
              [
                e.label,
                e.assist ? 'Asist' : 'Gol',
              ].where((t) => t.isNotEmpty).join(' '),
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                color: e.assist ? _green : _gold,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
    ],
  );

  Widget _awardsPage(_Week d) {
    final photo = (AppSession.of(context).value.photoUrl ?? '').trim();
    final shown = d.awards.take(3).toList();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 64,
          height: 64,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: _gold, width: 2),
            color: Colors.white10,
          ),
          child: photo.isEmpty
              ? const Icon(Icons.emoji_events_rounded, color: _gold, size: 32)
              : WebSafeImage(url: photo, fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TEBRİKLER!',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
              Text(
                d.awards.length == 1
                    ? 'BU HAFTA ÖDÜL ALDIN'
                    : 'BU HAFTA ${d.awards.length} ÖDÜL',
                style: const TextStyle(
                  fontFamily: 'BarlowCondensed',
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                  height: 1.05,
                  color: _gold,
                ),
              ),
              const SizedBox(height: 8),
              for (final a in shown)
                Container(
                  margin: const EdgeInsets.only(bottom: 5),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    borderRadius: AppStyle.r(9),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: a.color,
                          shape: BoxShape.circle,
                        ),
                        child: a.mark.isEmpty
                            ? const Icon(
                                Icons.emoji_events_rounded,
                                size: 13,
                                color: Color(0xFF0A1020),
                              )
                            : Text(
                                a.mark,
                                style: const TextStyle(
                                  color: Color(0xFF0A1020),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          a.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'BarlowCondensed',
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Maç özetindeki (match_summary) kartlar, videosuyla eşleşerek: hepsi
  /// eşleşmezse null (eski görünüm). Özet bir kez istenir.
  final Set<String> _summaryAsked = {};

  List<(WeekGoal, _Goal)>? _clipCards(_Week w) {
    final items = MatchSummaryService.cached(w.id);
    if (items == null) {
      if (_summaryAsked.add(w.id)) {
        MatchSummaryService.fetch(w.id)
            .then((_) {
              if (mounted) setState(() {});
            })
            .catchError((_) {});
      }
      return null;
    }
    final byUrl = <String, WeekGoal>{
      for (final it in items) ...{
        if ('${it.raw['clip_url'] ?? ''}'.isNotEmpty)
          '${it.raw['clip_url']}': it.goal,
        if ('${it.raw['story_url'] ?? ''}'.isNotEmpty)
          '${it.raw['story_url']}': it.goal,
      },
    };
    final out = <(WeekGoal, _Goal)>[];
    for (final g in w.clips) {
      final wg = byUrl[g.clipUrl ?? ''] ?? byUrl[g.storyUrl ?? ''];
      if (wg == null) return null;
      out.add((wg, g));
    }
    return out;
  }

  Widget _goalCardsPage(List<(WeekGoal, _Goal)> cards) {
    final goals = [for (final c in cards) c.$1];
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: cards.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final g = cards[i].$2;
        return WeekGoalCard(
          goals: goals,
          index: i,
          badge: g.save
              ? 'KURTARIŞ'
              : g.assist
              ? 'ASİST'
              : null,
          badgeColor: g.save ? _sky : _green,
        );
      },
    );
  }

  Widget _clipsPage(List<_Goal> clips) => ListView.separated(
    scrollDirection: Axis.horizontal,
    itemCount: clips.length,
    separatorBuilder: (_, _) => const SizedBox(width: 8),
    itemBuilder: (context, i) {
      final g = clips[i];
      return GestureDetector(
        onTap: () => _play(g),
        child: SizedBox(
          width: 152,
          child: Stack(
            children: [
              BroadcastThumb(videoId: g.videoId!, radius: 10),
              Positioned(
                right: 6,
                top: 6,
                child: _tag(
                  g.save
                      ? 'KURTARIŞ'
                      : g.assist
                      ? 'ASİST'
                      : 'GOL',
                  g.save
                      ? _sky
                      : g.assist
                      ? _green
                      : _gold,
                ),
              ),
              if (g.label.isNotEmpty)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: AppStyle.r(6),
                    ),
                    child: Text(
                      g.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _tag(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: color, borderRadius: AppStyle.r(5)),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFF0A1020),
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
    ),
  );

  static const _photoShown = 5;

  /// İlk 5 fotoğraf; fazlası varsa son kutu "+N". Hangisine dokunulursa
  /// dokunulsun maçın tüm fotoğrafları pencerede (ızgara) açılır.
  Widget _photosPage(_Week d) {
    final total = d.photoTotal > d.photos.length
        ? d.photoTotal
        : d.photos.length;
    final shown = d.photos.take(_photoShown).toList();
    final more = total - shown.length;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: shown.length + (more > 0 ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (_, i) {
        if (i >= shown.length) {
          return GestureDetector(
            onTap: () => _openGallery(d),
            child: ClipRRect(
              borderRadius: AppStyle.r(10),
              child: SizedBox(
                width: 92,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (d.photos.length > shown.length)
                      WebSafeImage(
                        url: d.photos[shown.length],
                        fit: BoxFit.cover,
                      ),
                    Container(
                      color: Colors.black.withValues(alpha: 0.62),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+$more',
                            style: const TextStyle(
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w800,
                              fontSize: 26,
                              height: 1,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'TÜMÜ',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                              letterSpacing: 1,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return GestureDetector(
          onTap: () => _openGallery(d),
          child: ClipRRect(
            borderRadius: AppStyle.r(10),
            child: SizedBox(
              width: 92,
              child: WebSafeImage(url: shown[i], fit: BoxFit.cover),
            ),
          ),
        );
      },
    );
  }

  /// Maçın tüm fotoğrafları pencerede (ızgara). Futbolcu kendi
  /// fotoğraflarını uzun basarak ya da tam ekranda üstteki yıldızla
  /// "Bu benim" diye işaretler (maç detayındaki yıldızla aynı kayıt).
  Future<void> _openGallery(_Week d) async {
    final s = AppSession.of(context).value;
    final pid = _pid;
    var changed = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F1A2B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(18)),
      ),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _MatchPhotoGallery(
          matchId: d.id,
          fallback: d.photos,
          playerId: pid,
          myTeam: d.mineHome == null
              ? null
              : (d.mineHome! ? d.homeId : d.awayId),
          canStar: pid != null && playerPosterAllowed(s),
          onStarChanged: () => changed = true,
        ),
      ),
    );
    // Yıldızlananlar kartta öne geçsin.
    if (changed && mounted && pid != null) _load(pid);
  }
}

/// "Maçın Fotoğrafları" penceresi: tüm fotoğraflar ızgarada (kartın
/// sıralamasıyla: kendi takım fotoğrafı, yıldızlılar, eklenme sırası).
/// [canStar] ise uzun basma ve tam ekrandaki yıldız "Bu benim" işaretler.
class _MatchPhotoGallery extends StatefulWidget {
  const _MatchPhotoGallery({
    required this.matchId,
    required this.fallback,
    required this.playerId,
    required this.myTeam,
    required this.canStar,
    required this.onStarChanged,
  });

  final String matchId;
  final List<String> fallback;
  final String? playerId;
  final String? myTeam;
  final bool canStar;
  final VoidCallback onStarChanged;

  @override
  State<_MatchPhotoGallery> createState() => _MatchPhotoGalleryState();
}

class _MatchPhotoGalleryState extends State<_MatchPhotoGallery> {
  static Color get _green => AppAccent.light;
  static const _gold = Color(0xFFE2B845);

  /// (id, url); id boşsa (okunamadı, kartdaki liste) yıldız yok.
  List<({String id, String url})> _items = const [];
  final _starred = <String>{};
  bool _loading = true;

  SupabaseClient get _sb => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _items = [for (final u in widget.fallback) (id: '', url: u)];
    _load();
  }

  Future<void> _load() async {
    final pid = widget.playerId;
    try {
      final r = await Future.wait<dynamic>([
        _sb
            .from('match_media')
            .select('id, url, media_type, team_id')
            .eq('match_id', widget.matchId)
            .inFilter('media_type', ['Önemli An', 'Takım Fotosu'])
            .order('created_at'),
        pid == null
            ? Future<dynamic>.value(const [])
            : _sb
                  .from('player_photo_stars')
                  .select('media_id')
                  .eq('player_id', pid),
      ]);
      final media = [
        for (final x in r[0] as List)
          if (x is Map && (x['url'] ?? '').toString().trim().isNotEmpty)
            Map<String, dynamic>.from(x),
      ];
      final stars = {
        for (final x in r[1] as List)
          if (x is Map) x['media_id'].toString(),
      };
      int rank(Map x) {
        if (x['media_type'] == 'Takım Fotosu' &&
            widget.myTeam != null &&
            x['team_id']?.toString() == widget.myTeam) {
          return 0;
        }
        if (stars.contains(x['id'].toString())) return 1;
        return 2;
      }

      final items = [
        for (var g = 0; g < 3; g++)
          for (final x in media)
            if (rank(x) == g)
              (id: x['id'].toString(), url: x['url'].toString().trim()),
      ];
      if (!mounted) return;
      setState(() {
        if (items.isNotEmpty) _items = items;
        _starred
          ..clear()
          ..addAll(stars);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _canStarItem(({String id, String url}) it) =>
      widget.canStar && it.id.isNotEmpty;

  Future<void> _toggle(String id) async {
    final me = widget.playerId;
    if (me == null || id.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final on = !_starred.contains(id);
    setState(() => on ? _starred.add(id) : _starred.remove(id));
    widget.onStarChanged();
    try {
      final t = _sb.from('player_photo_stars');
      if (on) {
        await t.insert({'player_id': me, 'media_id': id});
      } else {
        await t.delete().eq('player_id', me).eq('media_id', id);
      }
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            on
                ? 'Fotoğraflarına eklendi; afişlerde seçebilirsin.'
                : 'Fotoğraflarından çıkarıldı.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => on ? _starred.remove(id) : _starred.add(id));
      messenger?.showSnackBar(
        const SnackBar(content: Text('Kaydedilemedi, tekrar dene.')),
      );
    }
  }

  void _openViewer(int start) {
    final page = PageController(initialPage: start);
    var at = start;
    var saving = false;
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => StatefulBuilder(
              builder: (ctx, setLocal) {
                final it = _items[at];
                final on = _starred.contains(it.id);
                return Scaffold(
                  backgroundColor: Colors.black,
                  appBar: AppBar(
                    backgroundColor: Colors.black,
                    iconTheme: const IconThemeData(color: Colors.white),
                    title: Text(
                      '${at + 1} / ${_items.length}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                      ),
                    ),
                    actions: [
                      IconButton(
                        tooltip: 'İndir',
                        onPressed: saving
                            ? null
                            : () async {
                                final m = ScaffoldMessenger.of(ctx);
                                setLocal(() => saving = true);
                                await savePhotoToGallery(it.url, m);
                                if (ctx.mounted) {
                                  setLocal(() => saving = false);
                                }
                              },
                        icon: saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 26),
                      ),
                      if (_canStarItem(it))
                        IconButton(
                          tooltip: on ? 'Benim değil' : 'Bu benim',
                          onPressed: () async {
                            final f = _toggle(it.id);
                            setLocal(() {});
                            await f;
                            if (ctx.mounted) setLocal(() {});
                          },
                          icon: Icon(
                            on
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: on ? _gold : Colors.white,
                            size: 28,
                          ),
                        ),
                    ],
                  ),
                  body: PageView.builder(
                    controller: page,
                    itemCount: _items.length,
                    onPageChanged: (i) => setLocal(() => at = i),
                    itemBuilder: (_, i) => InteractiveViewer(
                      maxScale: 4,
                      child: Center(
                        child: WebSafeImage(
                          url: _items[i].url,
                          width: double.infinity,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        )
        .whenComplete(() {
          page.dispose();
          if (mounted) setState(() {});
        });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 0),
          child: Row(
            children: [
              Text(
                'MAÇIN FOTOĞRAFLARI',
                style: TextStyle(
                  color: _green,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _loading ? '' : '${_items.length}',
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
              ),
            ],
          ),
        ),
        if (widget.canStar)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text(
              'Kendi fotoğrafına uzun bas, yıldızla; afişlerde seçebilirsin.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
        if (_loading)
          LinearProgressIndicator(
            minHeight: 2,
            color: _green,
            backgroundColor: Colors.transparent,
          ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemCount: _items.length,
            itemBuilder: (_, i) {
              final it = _items[i];
              final on = _starred.contains(it.id);
              return GestureDetector(
                onTap: () => _openViewer(i),
                onLongPress: _canStarItem(it) ? () => _toggle(it.id) : null,
                child: ClipRRect(
                  borderRadius: AppStyle.r(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      WebSafeImage(url: it.url, fit: BoxFit.cover),
                      if (on) ...[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: AppStyle.r(8),
                            border: Border.all(color: _gold, width: 2.5),
                          ),
                        ),
                        const Positioned(
                          top: 4,
                          right: 4,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(
                                Icons.star_rounded,
                                color: _gold,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Takım adı: en çok iki satır, yalnız kelime aralarından bölünür; bir
/// kelime satıra sığmıyorsa ya da iki satırı aşıyorsa yazı küçülür.
class _FitName extends StatelessWidget {
  const _FitName({required this.text, required this.align});

  final String text;
  final TextAlign align;

  static const _sizes = [14.0, 13.0, 12.0, 11.0, 10.0, 9.0];

  TextStyle _style(double size) => TextStyle(
    fontFamily: 'BarlowCondensed',
    fontWeight: FontWeight.w800,
    fontSize: size,
    height: 1.05,
    color: Colors.white,
  );

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return LayoutBuilder(
      builder: (context, c) {
        final max = c.maxWidth;
        var size = _sizes.last;
        if (max.isFinite) {
          for (final s in _sizes) {
            final style = _style(s);
            final wordsFit = words.every((w) {
              final tp = TextPainter(
                text: TextSpan(text: w, style: style),
                textDirection: dir,
                textScaler: scaler,
                maxLines: 1,
              )..layout();
              return tp.width <= max;
            });
            if (!wordsFit) continue;
            final tp = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: dir,
              textScaler: scaler,
              maxLines: 2,
            )..layout(maxWidth: max);
            if (!tp.didExceedMaxLines) {
              size = s;
              break;
            }
          }
        }
        return Text(
          text,
          maxLines: 2,
          textAlign: align,
          overflow: TextOverflow.ellipsis,
          style: _style(size),
        );
      },
    );
  }
}

/// Sana Özel: maçın altında ince "Anket" düğmesi; yanıt durumu sağda.
/// Dokununca pencere: kişi kendi yanıtını verir / değiştirir, "Listeyi Gör"
/// ile gelen / gelemeyen listesini yalnız görüntüler (başkası adına
/// işaretleme yok). Anket başka turnuvada olsa da turnuva değiştirmeden
/// yanıtlanır (attendance_set).
class _PollAnswerStrip extends StatefulWidget {
  const _PollAnswerStrip({
    super.key,
    required this.pollId,
    required this.playerId,
    required this.matchId,
    required this.teamId,
    required this.initial,
  });

  final String pollId;
  final String playerId;
  final String matchId;
  final String teamId;
  final String? initial;

  @override
  State<_PollAnswerStrip> createState() => _PollAnswerStripState();
}

class _PollAnswerStripState extends State<_PollAnswerStrip> {
  static const _yesC = Color(0xFF10B981);
  static const _noC = Color(0xFFEF6A5B);
  static const _waitC = Color(0xFFF5B942);

  // Oturum boyunca verilen yanıtlar (kart yeniden çizilince eski veriye
  // dönmesin).
  static final Map<String, String> _given = {};

  late String? _answer = _given[widget.pollId] ?? widget.initial;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant _PollAnswerStrip old) {
    super.didUpdateWidget(old);
    // Sunucudan yeni yanıt geldiyse (ör. sorumlu işaretledi) o geçerli.
    if (widget.initial != old.initial && widget.initial != null) {
      _given.remove(widget.pollId);
      _answer = widget.initial;
    }
  }

  Future<bool> _set(String status) async {
    if (_busy) return false;
    if (status == _answer) return true;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.rpc(
        'attendance_set',
        params: {
          'p_poll_id': widget.pollId,
          'p_player_id': widget.playerId,
          'p_status': status,
        },
      );
      _given[widget.pollId] = status;
      if (mounted) setState(() => _answer = status);
      AttendanceHomeCard.answerSaved.value++;
      AttendanceHomeCard.refresh.value++;
      return true;
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is PostgrestException ? e.message : 'Yanıt kaydedilemedi.',
          ),
        ),
      );
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open() async {
    await showAdminPopup<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setPopup) {
          Widget choice(String label, String status, Color c) {
            final on = _answer == status;
            return Expanded(
              child: SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          setPopup(() {});
                          await _set(status);
                          if (ctx.mounted) setPopup(() {});
                        },
                  icon: Icon(
                    on
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                  ),
                  label: Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c,
                    backgroundColor: on
                        ? c.withValues(alpha: 0.18)
                        : Colors.transparent,
                    side: BorderSide(
                      color: c.withValues(alpha: on ? 1 : 0.6),
                      width: on ? 1.6 : 1,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(borderRadius: AppStyle.r(10)),
                  ),
                ),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AdminDialogHeader(
                  icon: Icons.how_to_reg_rounded,
                  title: 'Anket',
                ),
                const SizedBox(height: 14),
                Text(
                  _answer == null
                      ? 'Maça geliyor musun?'
                      : 'Yanıtın aşağıda işaretli; değiştirmek için diğerine dokun.',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    choice('Geliyorum', 'yes', _yesC),
                    const SizedBox(width: 8),
                    choice('Gelemiyorum', 'no', _noC),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 42,
                  child: TextButton.icon(
                    onPressed: () => showAttendanceList(
                      ctx,
                      matchId: widget.matchId,
                      teamId: widget.teamId,
                      playerId: widget.playerId,
                    ),
                    icon: const Icon(Icons.groups_rounded, size: 18),
                    label: const Text(
                      'Listeyi Gör',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppStyle.r(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _answer;
    final c = a == 'yes'
        ? _yesC
        : a == 'no'
        ? _noC
        : _waitC;
    final label = a == 'yes'
        ? 'Geliyorum'
        : a == 'no'
        ? 'Gelemiyorum'
        : 'Yanıt bekleniyor';
    return Material(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: AppStyle.r(9),
      child: InkWell(
        borderRadius: AppStyle.r(9),
        onTap: _open,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: AppStyle.r(9),
            border: Border.all(color: Colors.white24),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.how_to_reg_rounded,
                size: 16,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              const Text(
                'Anket',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Colors.white54,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
