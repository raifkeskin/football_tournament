import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/services/photo_cutouts.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/orientation_lock.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/app_name_band.dart' show LeagueSwitchScope;
import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/screens/formation_tab.dart' show VsFormationPitch;
import '../models/match.dart';
import '../utils/match_clock.dart';

/// Canlı yayın kağıdı (spiker): iki takımın esamesi, oyuncu bilgisi ve
/// konuşma notları. Görenler admin, kurucu başkan ve bölge sorumlusu
/// (sunucuda broadcast_sheet aynı kuralla kontrol eder).
///
/// Sezon sayıları bu maç HARİÇ bitmiş maçlardan gelir; bu maçın olayları
/// (gol, kart, değişiklik) canlı akıştan eklenir. Ekran açıkken cihaz
/// ekranı kararmaz.
class BroadcastSheetScreen extends StatefulWidget {
  const BroadcastSheetScreen({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
    this.homeColor,
    this.awayColor,
  });

  final MatchModel match;
  final String homeName;
  final String awayName;
  final Color? homeColor;
  final Color? awayColor;

  static Future<void> open(
    BuildContext context, {
    required MatchModel match,
    required String homeName,
    required String awayName,
    Color? homeColor,
    Color? awayColor,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BroadcastSheetScreen(
          match: match,
          homeName: homeName,
          awayName: awayName,
          homeColor: homeColor,
          awayColor: awayColor,
        ),
      ),
    );
  }

  @override
  State<BroadcastSheetScreen> createState() => _BroadcastSheetScreenState();
}

/// broadcast_sheet satırı.
class _SheetPlayer {
  _SheetPlayer(Map<String, dynamic> r)
    : id = '${r['id']}',
      teamId = '${r['team_id']}',
      starter = r['starter'] == true,
      number = r['no'] == null ? null : '${r['no']}',
      captain = r['cap'] == true,
      name = '${r['name'] ?? ''}'.trim(),
      surname = '${r['surname'] ?? ''}'.trim(),
      nickname = _s(r['nickname']),
      photo = _s(r['photo']),
      mainPosition = _s(r['main_position']),
      subPosition = _s(r['sub_position']),
      age = (r['age'] as num?)?.toInt(),
      played = _i(r['mp']),
      goals = _i(r['goals']),
      rank = (r['rank'] as num?)?.toInt(),
      streak = _i(r['streak']),
      assists = _i(r['assists']),
      yellows = _i(r['yellows']),
      reds = _i(r['reds']),
      gkPlayed = _i(r['gk_n']),
      gkCleanSheets = _i(r['gk_cs']),
      gkConceded = _i(r['gk_conceded']);

  static String? _s(Object? v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  static int _i(Object? v) => (v as num?)?.toInt() ?? 0;

  final String id;
  final String teamId;
  final bool starter;
  final String? number;
  final bool captain;
  final String name;
  final String surname;
  final String? nickname;
  final String? photo;
  final String? mainPosition;
  final String? subPosition;
  final int? age;
  final int played;
  final int goals;
  final int? rank;
  final int streak;
  final int assists;
  final int yellows;
  final int reds;
  final int gkPlayed;
  final int gkCleanSheets;
  final int gkConceded;

  bool get isKeeper =>
      (mainPosition ?? '').toLowerCase().contains('kaleci') || gkPlayed > 0;

  String get position =>
      [mainPosition, subPosition].whereType<String>().join(' · ');

  /// Konuşma notları (önem sırasına göre). [live]: bu maçtaki olayları.
  List<String> notes(_LiveFacts live) {
    final out = <String>[];
    if (live.reds > 0) out.add('Bu maçta kırmızı kart gördü.');
    if (live.yellows > 0 && live.reds == 0) {
      out.add('Bu maçta sarı kartlı: ikinci sarıda oyundan atılır.');
    }
    if (live.goals > 0) {
      out.add(
        live.goals == 1
            ? 'Bu maçta gol attı.'
            : 'Bu maçta ${live.goals} gol attı.',
      );
    }
    if (live.assists > 0) {
      out.add(
        live.assists == 1
            ? 'Bu maçta asist yaptı.'
            : 'Bu maçta ${live.assists} asist yaptı.',
      );
    }
    if (streak >= 2) out.add('Üst üste $streak maçtır gol atıyor.');
    if (goals > 0) {
      final r = rank;
      final king = r == null
          ? ''
          : r == 1
          ? ' · gol krallığında lider'
          : r <= 5
          ? ' · gol krallığında $r. sırada'
          : '';
      out.add('Sezonda $goals gol$king.');
    }
    if (assists > 0) out.add('Sezonda $assists asist.');
    if (gkPlayed > 0) {
      out.add(
        gkCleanSheets > 0
            ? 'Kalede $gkPlayed maç: $gkCleanSheets maçta gol yemedi, '
                  'toplam $gkConceded gol yedi.'
            : 'Kalede $gkPlayed maç, toplam $gkConceded gol yedi.',
      );
    }
    if (yellows >= 2) out.add('Sezonda $yellows sarı kart gördü.');
    if (reds > 0) out.add('Sezonda $reds kırmızı kart gördü.');
    return out;
  }
}

/// Oyuncunun bu maçtaki olayları (canlı akıştan).
class _LiveFacts {
  int goals = 0;
  int assists = 0;
  int yellows = 0;
  int reds = 0;
  String? subIn; // dakika
  String? subOut;
  final pills = <_Pill>[];
}

class _Pill {
  const _Pill(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;
}

class _Sheet {
  _Sheet(Map<String, dynamic> r)
    : esameHome = r['esame_home'] == true,
      esameAway = r['esame_away'] == true,
      players = [
        for (final p in (r['players'] as List? ?? const []))
          _SheetPlayer(Map<String, dynamic>.from(p as Map)),
      ];

  final bool esameHome;
  final bool esameAway;
  final List<_SheetPlayer> players;
}

enum _View { list, pitch }

const _bg = Color(0xFF0B1220);
const _card = Color(0xFF111A2E);
const _line = Color(0xFF1E293B);

class _BroadcastSheetScreenState extends State<BroadcastSheetScreen> {
  late Future<_Sheet> _sheet = _load();
  late final Stream<MatchModel> _match = ServiceLocator.matchService.watchMatch(
    widget.match.id,
  );
  late final Stream<List<Map<String, dynamic>>> _events = ServiceLocator
      .matchService
      .watchInlineMatchEvents(widget.match.id);
  _View _view = _View.list;
  ModalRoute<dynamic>? _route;

  /// Telefonda Diziliş yatay açılır (yön kilidi bu ekrandan çıkınca kalkar).
  bool _landscape = false;

  bool get _phone => !kIsWeb && !OrientationLock.isTablet;

  @override
  void initState() {
    super.initState();
    // Anlatım boyunca tablet/telefon ekranı kararmasın.
    WakelockPlus.enable().catchError((_) {});
    PhotoCutouts.ensureLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _route = ModalRoute.of(context);
    });
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    if (_landscape) {
      LeagueSwitchScope.setBandHidden(_route, false);
      OrientationLock.backToPortrait();
    }
    super.dispose();
  }

  /// Liste / Diziliş. Telefonda Diziliş yataya döner (üst bant gizlenir),
  /// Liste'ye dönünce dik.
  void _setView(_View v) {
    if (v == _view) return;
    setState(() => _view = v);
    if (!_phone) return;
    final land = v == _View.pitch;
    if (land == _landscape) return;
    _landscape = land;
    LeagueSwitchScope.setBandHidden(_route, land);
    if (land) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      OrientationLock.backToPortrait();
    }
  }

  Future<_Sheet> _load() async {
    final r = await Supabase.instance.client.rpc(
      'broadcast_sheet',
      params: {'p_match_id': widget.match.id},
    );
    return _Sheet(Map<String, dynamic>.from(r as Map));
  }

  void _reload() => setState(() => _sheet = _load());

  Color get _homeColor => widget.homeColor ?? kAdminAccent;
  Color get _awayColor => widget.awayColor ?? const Color(0xFF3B82F6);

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Yayın Kağıdı',
      actions: [
        AdminBarAction(
          icon: Icons.refresh_rounded,
          tooltip: 'Yenile',
          onPressed: _reload,
        ),
      ],
      body: ColoredBox(
        color: _bg,
        child: StreamBuilder<MatchModel>(
          stream: _match,
          initialData: widget.match,
          builder: (context, ms) {
            final m = ms.data ?? widget.match;
            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: _events,
              builder: (context, es) {
                final events = es.data ?? const <Map<String, dynamic>>[];
                return FutureBuilder<_Sheet>(
                  future: _sheet,
                  builder: (context, ss) {
                    if (ss.hasError) return _error(ss.error!);
                    final sheet = ss.data;
                    if (sheet == null) {
                      return const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      );
                    }
                    return _body(context, m, sheet, events);
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _error(Object e) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            friendlyErrorText(e),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: _reload, child: const Text('Tekrar Dene')),
        ],
      ),
    ),
  );

  Map<String, _LiveFacts> _facts(List<Map<String, dynamic>> events) {
    final out = <String, _LiveFacts>{};
    _LiveFacts f(String id) => out.putIfAbsent(id, _LiveFacts.new);
    for (final e in events) {
      final type = '${e['event_type'] ?? ''}';
      final pid = '${e['player_id'] ?? ''}'.trim();
      final aid = '${e['assist_player_id'] ?? ''}'.trim();
      final sid = '${e['sub_in_player_id'] ?? ''}'.trim();
      final min = _minute(e);
      switch (type) {
        case 'goal':
          if (pid.isEmpty) break;
          final own = e['is_own_goal'] == true;
          final pen = e['is_penalty'] == true;
          if (!own) f(pid).goals++;
          f(pid).pills.add(
            _Pill(
              Icons.sports_soccer_rounded,
              own ? kAdminDanger : Colors.white,
              '$min${own
                  ? ' KK'
                  : pen
                  ? ' P'
                  : ''}',
            ),
          );
          if (aid.isNotEmpty && !own) {
            f(aid).assists++;
            f(aid).pills.add(
              _Pill(Icons.assistant_rounded, const Color(0xFF7DD3FC), min),
            );
          }
        case 'yellow_card':
          if (pid.isEmpty) break;
          f(pid).yellows++;
          f(pid).pills.add(_Pill(Icons.square_rounded, kAdminAmber, min));
        case 'red_card':
          if (pid.isEmpty) break;
          f(pid).reds++;
          f(pid).pills.add(_Pill(Icons.square_rounded, kAdminDanger, min));
        case 'substitution':
          if (pid.isNotEmpty) {
            f(pid).subOut = min;
            f(pid).pills.add(_Pill(Icons.south_rounded, kAdminDanger, min));
          }
          if (sid.isNotEmpty) {
            f(sid).subIn = min;
            f(sid).pills.add(
              _Pill(Icons.north_rounded, const Color(0xFF4ADE80), min),
            );
          }
      }
    }
    return out;
  }

  static String _minute(Map<String, dynamic> e) {
    final m = (e['minute'] as num?)?.toInt();
    final a = (e['added_minute'] as num?)?.toInt();
    if (m == null) return '';
    return a == null ? "$m'" : "$m+$a'";
  }

  Widget _body(
    BuildContext context,
    MatchModel m,
    _Sheet sheet,
    List<Map<String, dynamic>> events,
  ) {
    final facts = _facts(events);
    final byId = {for (final p in sheet.players) p.id: p};
    final home = sheet.players.where((p) => p.teamId == m.homeTeamId).toList();
    final away = sheet.players.where((p) => p.teamId == m.awayTeamId).toList();
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 820;
        // Yatay telefonda Diziliş: üstte ince çubuk, saha ekranı doldurur.
        if (_view == _View.pitch &&
            c.maxWidth > c.maxHeight * 1.3 &&
            c.maxHeight < 560) {
          return SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _compactBar(m),
                Expanded(child: _pitch(m, byId, facts)),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(m),
            _eventStrip(m, events, byId),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  _segment(
                    'Liste',
                    _view == _View.list,
                    () => _setView(_View.list),
                  ),
                  const SizedBox(width: 6),
                  _segment(
                    'Diziliş',
                    _view == _View.pitch,
                    () => _setView(_View.pitch),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _view == _View.pitch
                  ? _pitch(m, byId, facts)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Sütunlar üstteki takım adlarıyla aynı sırada:
                        // ev sahibi solda, deplasman sağda.
                        for (final (i, side) in [
                          (home, _homeColor, sheet.esameHome),
                          (away, _awayColor, sheet.esameAway),
                        ].indexed) ...[
                          if (i == 1) Container(width: 1, color: _line),
                          Expanded(
                            child: wide
                                ? _teamList(side.$2, side.$1, side.$3, facts)
                                : _compactList(
                                    side.$1,
                                    side.$2,
                                    side.$3,
                                    facts,
                                  ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  /// Yatay telefonda üst çubuk: Liste / Diziliş ve skor.
  Widget _compactBar(MatchModel m) {
    final started =
        m.status == MatchStatus.live ||
        m.status == MatchStatus.halftime ||
        m.status == MatchStatus.finished;
    Widget name(String t, Color color, bool right) => Flexible(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!right) ...[
            Container(width: 3, height: 16, color: color),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              t,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (right) ...[
            const SizedBox(width: 6),
            Container(width: 3, height: 16, color: color),
          ],
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: const BoxDecoration(
        color: _card,
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          _segment('Liste', false, () => _setView(_View.list)),
          const SizedBox(width: 6),
          _segment('Diziliş', true, () {}),
          const SizedBox(width: 16),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                name(widget.homeName, _homeColor, true),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    started ? '${m.homeScore} - ${m.awayScore}' : '-',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                name(widget.awayName, _awayColor, false),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(MatchModel m) {
    final started =
        m.status == MatchStatus.live ||
        m.status == MatchStatus.halftime ||
        m.status == MatchStatus.finished;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: const BoxDecoration(
        color: _card,
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _teamName(widget.homeName, _homeColor, TextAlign.right),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  started ? '${m.homeScore} - ${m.awayScore}' : '-',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
                MatchClockBuilder(
                  match: m,
                  builder: (context, minute) => Text(
                    switch (m.status) {
                      MatchStatus.live => minute ?? 'CANLI',
                      MatchStatus.halftime => 'DEVRE ARASI',
                      MatchStatus.finished => 'MAÇ SONU',
                      MatchStatus.postponed => 'ERTELENDİ',
                      MatchStatus.cancelled => 'İPTAL',
                      MatchStatus.notStarted => 'BAŞLAMADI',
                    },
                    style: TextStyle(
                      color: m.status == MatchStatus.live
                          ? const Color(0xFF4ADE80)
                          : kAdminMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _teamName(widget.awayName, _awayColor, TextAlign.left),
          ),
        ],
      ),
    );
  }

  Widget _teamName(String name, Color color, TextAlign align) {
    final bar = Container(
      width: 4,
      height: 22,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    final text = Flexible(
      child: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: align,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w800,
          height: 1.15,
        ),
      ),
    );
    return Row(
      mainAxisAlignment: align == TextAlign.right
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: align == TextAlign.right
          ? [text, const SizedBox(width: 8), bar]
          : [bar, const SizedBox(width: 8), text],
    );
  }

  /// Maçta olanlar: gol, kart, değişiklik (son olan solda).
  Widget _eventStrip(
    MatchModel m,
    List<Map<String, dynamic>> events,
    Map<String, _SheetPlayer> byId,
  ) {
    final list = [
      for (final e in events)
        if (const {
          'goal',
          'yellow_card',
          'red_card',
          'substitution',
        }.contains('${e['event_type']}'))
          e,
    ].reversed.toList();
    if (list.isEmpty) return const SizedBox.shrink();
    String who(Object? id, Object? fallback) {
      final p = byId['${id ?? ''}'];
      if (p != null) return p.surname.isEmpty ? p.name : p.surname;
      return '${fallback ?? ''}'.trim();
    }

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final e = list[i];
          final type = '${e['event_type']}';
          final home = '${e['team_id']}' == m.homeTeamId;
          final (IconData icon, Color color) = switch (type) {
            'goal' => (Icons.sports_soccer_rounded, Colors.white),
            'yellow_card' => (Icons.square_rounded, kAdminAmber),
            'red_card' => (Icons.square_rounded, kAdminDanger),
            _ => (Icons.swap_vert_rounded, const Color(0xFF4ADE80)),
          };
          final name = type == 'substitution'
              ? '${who(e['sub_in_player_id'], e['sub_in_player_name'])} ↑'
              : who(e['player_id'], e['player_name']);
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(
                  color: home ? _homeColor : _awayColor,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _minute(e),
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 6),
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _segment(String label, bool on, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(20),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: on ? kAdminAccent : _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: on ? kAdminAccent : _line),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: on ? Colors.black : Colors.white70,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  Widget _teamList(
    Color color,
    List<_SheetPlayer> players,
    bool esame,
    Map<String, _LiveFacts> facts,
  ) {
    if (players.isEmpty) {
      return const Center(
        child: Text('Kadro bilgisi yok.', style: TextStyle(color: kAdminMuted)),
      );
    }
    final starters = players.where((p) => p.starter).toList();
    final rest = players.where((p) => !p.starter).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (!esame)
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Text(
              'Esame girilmedi: sezon kadrosu gösteriliyor.',
              style: TextStyle(
                color: kAdminAmber,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (starters.isNotEmpty) ...[
          _sectionTitle('İLK 11'),
          for (final p in starters) _row(p, color, facts[p.id]),
        ],
        if (rest.isNotEmpty) ...[
          _sectionTitle(esame ? 'YEDEKLER' : 'KADRO'),
          for (final p in rest) _row(p, color, facts[p.id]),
        ],
      ],
    );
  }

  /// Dar ekranda bir takımın listesi (iki takım yan yana): satır yüksekliği
  /// İlk 11'in tek seferde görüneceği kadar; ayrıntı oyuncuya dokununca.
  Widget _compactList(
    List<_SheetPlayer> players,
    Color color,
    bool esame,
    Map<String, _LiveFacts> facts,
  ) {
    if (players.isEmpty) {
      return const Center(
        child: Text('Kadro bilgisi yok.', style: TextStyle(color: kAdminMuted)),
      );
    }
    final starters = players.where((p) => p.starter).toList();
    final rest = players.where((p) => !p.starter).toList();
    return LayoutBuilder(
      builder: (context, c) {
        final n = math.max(11, starters.length);
        final rowH = ((c.maxHeight - 34 - (esame ? 0 : 30)) / n)
            .clamp(46.0, 66.0)
            .floorToDouble();
        return ValueListenableBuilder<Map<String, String>>(
          valueListenable: PhotoCutouts.map,
          builder: (context, cutouts, _) {
            final cut = PhotoCutouts.visible(context)
                ? cutouts
                : const <String, String>{};
            Widget row(_SheetPlayer p) =>
                _compactRow(p, color, facts[p.id], rowH, cut);
            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (!esame)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: Text(
                      'Esame yok: sezon kadrosu.',
                      style: TextStyle(
                        color: kAdminAmber,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (starters.isNotEmpty) ...[
                  _sectionTitle('İLK 11'),
                  for (final p in starters) row(p),
                ],
                if (rest.isNotEmpty) ...[
                  _sectionTitle(esame ? 'YEDEKLER' : 'KADRO'),
                  for (final p in rest) row(p),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _compactRow(
    _SheetPlayer p,
    Color color,
    _LiveFacts? live,
    double rowH,
    Map<String, String> cutouts,
  ) {
    final f = live ?? _LiveFacts();
    final hasNotes = p.notes(f).isNotEmpty;
    final face = rowH - 6;
    final cutout = cutouts[(p.photo ?? '').trim()] ?? '';
    return InkWell(
      onTap: () => _openPlayer(p, color, f),
      child: Container(
        height: rowH,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            _numberBox(p.number, color, p.isKeeper, size: 26),
            const SizedBox(width: 5),
            SizedBox(
              width: face,
              height: face,
              child: cutout.isNotEmpty
                  ? Image.network(
                      cutout,
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomCenter,
                      errorBuilder: (_, _, _) => _avatar(p.photo, face),
                    )
                  : Center(child: _avatar(p.photo, face - 4)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Ad kalın, soyad ince.
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: p.name),
                        if (p.captain)
                          TextSpan(
                            text: ' (K)',
                            style: TextStyle(color: kAdminAccent, fontSize: 11),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: p.surname.trUpper),
                        if (p.nickname != null)
                          TextSpan(
                            text: '  “${p.nickname}”',
                            style: const TextStyle(
                              color: kAdminAmber,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
            if (f.pills.isNotEmpty)
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final x in f.pills.take(3))
                    Icon(x.icon, size: 12, color: x.color),
                ],
              ),
            if (hasNotes)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(
                  color: kAdminAccent,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
    child: Text(
      t,
      style: const TextStyle(
        color: kAdminMuted,
        fontSize: 11,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _row(_SheetPlayer p, Color color, _LiveFacts? live) {
    final f = live ?? _LiveFacts();
    final notes = p.notes(f);
    final stats = <String>[
      if (p.age != null) '${p.age} yaş',
      '${p.played} maç',
      if (p.gkPlayed > 0)
        '${p.gkCleanSheets} gol yemedi'
      else ...[
        '${p.goals} gol',
        '${p.assists} asist',
      ],
    ].join(' · ');
    return InkWell(
      onTap: () => _openPlayer(p, color, f),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _numberBox(p.number, color, p.isKeeper),
            const SizedBox(width: 10),
            _avatar(p.photo, 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _nameLine(p, 15),
                  const SizedBox(height: 2),
                  Text(
                    [if (p.position.isNotEmpty) p.position, stats].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                  if (f.pills.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [for (final x in f.pills) _pill(x)],
                    ),
                  ],
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      notes.first,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kAdminAccent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nameLine(_SheetPlayer p, double size) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: p.surname.trUpper,
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: size),
        ),
        TextSpan(
          text: ' ${p.name}',
          style: TextStyle(fontWeight: FontWeight.w500, fontSize: size),
        ),
        if (p.nickname != null)
          TextSpan(
            text: '  “${p.nickname}”',
            style: TextStyle(
              color: kAdminAmber,
              fontWeight: FontWeight.w800,
              fontSize: size - 1,
            ),
          ),
        if (p.captain)
          TextSpan(
            text: '  (K)',
            style: TextStyle(
              color: kAdminAccent,
              fontWeight: FontWeight.w900,
              fontSize: size - 2,
            ),
          ),
      ],
    ),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(color: Colors.white, height: 1.2),
  );

  Widget _numberBox(
    String? number,
    Color color,
    bool keeper, {
    double size = 34,
  }) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: keeper ? const Color(0xFFF59E0B) : color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      number ?? '-',
      style: TextStyle(
        color:
            (keeper ? const Color(0xFFF59E0B) : color).computeLuminance() > 0.5
            ? Colors.black
            : Colors.white,
        fontSize: size * 0.44,
        fontWeight: FontWeight.w900,
      ),
    ),
  );

  Widget _avatar(String? url, double size) => (url ?? '').isEmpty
      ? CircleAvatar(
          radius: size / 2,
          backgroundColor: const Color(0xFF334155),
          child: Icon(
            Icons.person_rounded,
            color: Colors.white54,
            size: size * 0.6,
          ),
        )
      : WebSafeImage(url: url!, width: size, height: size, isCircle: true);

  Widget _pill(_Pill x) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(x.icon, size: 12, color: x.color),
        if (x.text.isNotEmpty) ...[
          const SizedBox(width: 3),
          Text(
            x.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _pitch(
    MatchModel m,
    Map<String, _SheetPlayer> byId,
    Map<String, _LiveFacts> facts,
  ) {
    final hasEsame = byId.values.any((p) => p.starter);
    if (!hasEsame) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Diziliş için esame girilmemiş.',
            style: TextStyle(color: kAdminMuted),
          ),
        ),
      );
    }
    // Yatay saha (ev sahibi solda, deplasman sağda) alanı doldurur; dik ve
    // dar alanda (ör. telefon tarayıcısı) dikey saha, adlar binmesin diye.
    return LayoutBuilder(
      builder: (context, c) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Center(
          child: _pitchOf(m, byId, facts, c.maxWidth >= c.maxHeight * 1.2),
        ),
      ),
    );
  }

  Widget _pitchOf(
    MatchModel m,
    Map<String, _SheetPlayer> byId,
    Map<String, _LiveFacts> facts,
    bool horizontal,
  ) {
    return VsFormationPitch(
      match: m,
      horizontal: horizontal,
      homeColor: _homeColor,
      awayColor: _awayColor,
      onPlayerTap: (teamId, playerId, name, number) {
        final p = byId[playerId];
        if (p == null) return;
        _openPlayer(
          p,
          teamId == m.homeTeamId ? _homeColor : _awayColor,
          facts[playerId] ?? _LiveFacts(),
        );
      },
    );
  }

  void _openPlayer(_SheetPlayer p, Color color, _LiveFacts f) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (c) => _PlayerDetail(player: p, color: color, live: f),
    );
  }
}

class _PlayerDetail extends StatelessWidget {
  const _PlayerDetail({
    required this.player,
    required this.color,
    required this.live,
  });

  final _SheetPlayer player;
  final Color color;
  final _LiveFacts live;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final notes = p.notes(live);
    final stats = <(String, String)>[
      ('Maç', '${p.played}'),
      if (p.gkPlayed > 0) ...[
        ('Gol yemedi', '${p.gkCleanSheets}'),
        ('Yediği gol', '${p.gkConceded}'),
      ],
      ('Gol', '${p.goals}'),
      ('Asist', '${p.assists}'),
      ('Sarı', '${p.yellows}'),
      ('Kırmızı', '${p.reds}'),
    ];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                (p.photo ?? '').isEmpty
                    ? const CircleAvatar(
                        radius: 34,
                        backgroundColor: Color(0xFF334155),
                        child: Icon(
                          Icons.person_rounded,
                          color: Colors.white54,
                          size: 40,
                        ),
                      )
                    : WebSafeImage(
                        url: p.photo!,
                        width: 68,
                        height: 68,
                        isCircle: true,
                      ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${p.number ?? '-'}  ${p.surname.toUpperCase()}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        p.name,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (p.nickname != null)
                        Text(
                          'Lakap: “${p.nickname}”',
                          style: const TextStyle(
                            color: kAdminAmber,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (p.position.isNotEmpty) p.position,
                          if (p.age != null) '${p.age} yaş',
                          if (p.captain) 'Kaptan',
                        ].join(' · '),
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'SEZON (BU MAÇTAN ÖNCE)',
              style: TextStyle(
                color: kAdminMuted,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in stats)
                  Container(
                    width: 92,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _line),
                    ),
                    child: Column(
                      children: [
                        Text(
                          value,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          label,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (live.pills.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'BU MAÇ',
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final x in live.pills)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _bg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(x.icon, size: 14, color: x.color),
                          const SizedBox(width: 4),
                          Text(
                            x.text,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'KONUŞMA NOTLARI',
              style: TextStyle(
                color: kAdminMuted,
                fontSize: 11,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            if (notes.isEmpty)
              const Text(
                'Bu sezon için kayıtlı not yok.',
                style: TextStyle(color: Colors.white54, fontSize: 14),
              )
            else
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 8),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          n,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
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
}
