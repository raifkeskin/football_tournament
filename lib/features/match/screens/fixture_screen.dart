import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/match_weather.dart';

import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/resilient_stream.dart';
import '../../tournament/models/league.dart';
import '../models/match.dart';
import '../widgets/match_schedule_dialog.dart';
import '../widgets/penalty_badge.dart';
import '../../team/models/team.dart';
import '../../../core/services/app_session.dart';
import '../../tournament/services/interfaces/i_league_service.dart';
import '../services/interfaces/i_match_service.dart';
import '../../team/services/interfaces/i_team_service.dart';
import '../../../core/services/service_locator.dart';
import 'match_details_screen.dart';
import '../utils/match_clock.dart';
import '../widgets/quick_score_dialog.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../share/poster_background.dart';
import '../../../core/services/active_tournament.dart';
import '../../basketball/posters/basket_match_posters.dart';
import '../../share/fixture_poster.dart';
import '../../share/standings_poster_designs.dart';
import '../../share/standings_poster_picker.dart';
import '../../sponsors/sponsor.dart';
import '../../../core/services/app_settings.dart';
import '../../share/poster_share.dart';
import '../../share/pre_match_video.dart';
import '../../../core/utils/team_name.dart';

import '../../../core/widgets/app_date_picker.dart';
import '../../../core/utils/string_utils.dart';

import 'package:football_tournament/core/utils/db_error_text.dart';

import '../utils/abandon_decision.dart';
import '../utils/postpone_reason.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';
import '../../share/poster_design_prefs.dart';

/// Bir turnuva + sezon + grubun haftalık fikstürü (üstte hafta şeridi).
/// Başlık çubuğu yok; Turnuva Sayfası'nın Fikstür sekmesinde gösterilir.
/// Hızlı skor, erteleme ve tarih düzenleme akışları maç kartlarında.
class FixtureView extends StatefulWidget {
  const FixtureView({
    super.key,
    required this.leagueId,
    required this.seasonId,
    required this.groupId,
    this.initialWeek,
    this.shareAction,
    this.videoAction,
    Color? accent,
  }) : _accent = accent;

  final String leagueId;
  final String seasonId;
  final String groupId;

  /// Kullanıcı hafta seçmeden önce açılacak hafta; yoksa oynanmamış ilk
  /// maçın haftası.
  final int? initialWeek;

  /// Seçili haftanın afişini paylaşma işlevi (yetki ve maç varsa dolu);
  /// paylaş düğmesi sayfanın kendisinde.
  final ValueNotifier<VoidCallback?>? shareAction;

  /// Seçili günün "Günün maçları" videosunu açma işlevi (şimdilik yalnız
  /// admin); düğmesi paylaş düğmesinin üstünde, sayfanın kendisinde.
  final ValueNotifier<VoidCallback?>? videoAction;

  /// Turnuvanın rengi (sekmelerle aynı); hafta ve gün seçimi bu renkte.
  /// Verilmezse uygulamanın vurgu rengi.
  final Color? _accent;
  Color get accent => _accent ?? kAdminAccent;

  @override
  State<FixtureView> createState() => _FixtureViewState();
}

class _FixtureViewState extends State<FixtureView> {
  final ILeagueService _leagueService = ServiceLocator.leagueService;
  final IMatchService _matchService = ServiceLocator.matchService;
  final ITeamService _teamService = ServiceLocator.teamService;
  String get _leagueId => widget.leagueId;
  String get _seasonId => widget.seasonId;
  int? _week;

  /// Gün şeridinde seçili gün (maç tarihi 'yyyy-MM-dd' ya da tarihsiz);
  /// hafta değişince sıfırlanır.
  String? _day;

  /// Gün başlıklarına kaydırmak için anahtarlar (tarih → başlık).
  final Map<String, GlobalKey> _dayKeys = {};

  void _selectWeek(int w) => setState(() {
    _week = w;
    _day = null;
  });

  void _selectDay(String key) {
    setState(() => _day = key);
    final ctx = _dayKeys[key]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// [_week] hangi turnuva|sezon|grup için seçildi; grup (bölge) değişince
  /// o grubun güncel haftası açılır.
  String? _weekKey;

  /// Filtre (turnuva|sezon|grup) başına hafta bilgisi önbelleği.
  final Map<
    String,
    Future<({int? maxWeek, int? nextWeek, bool makeUp, Map<int, String> names})>
  >
  _weekInfo = {};

  /// En büyük hafta ve varsayılan (güncel) hafta: en son oynanan haftadan
  /// itibaren oynanmamış maçı olan ilk hafta (o haftanın kalan maçları
  /// sürüyorsa aynı hafta); hepsi oynandıysa son oynanan hafta. Ertelenmiş
  /// eski maçlar (ör. 5. hafta oynanırken bekleyen 3. hafta maçı) seçimi
  /// geriye çekmez.
  Future<({int? maxWeek, int? nextWeek, bool makeUp, Map<int, String> names})>
  _loadWeekInfo(String leagueId, String? seasonId, String? groupId) async {
    // Son hafta seçili sezon/grubun (bölgenin) kendi maçlarından: bölgelerin
    // hafta sayısı farklı olabilir; olmayan hafta listede görünmez.
    int? maxWeek;
    int? nextWeek;
    // Yeni tarihli, oynanmamış erteleme maçı varsa "Erteleme Maçları"
    // sayfası eklenir.
    var makeUp = false;
    // Play-Off haftaları tur adıyla ("1. Tur", "Yarı Final"): haftanın bütün
    // maçları eleme maçıysa ana kupanın (en çok haftası olan) tur adı.
    final names = <int, String>{};
    try {
      var q = Supabase.instance.client
          .from('matches')
          .select('week, status, was_postponed, tiebreak, cup_name, cup_round')
          .eq('league_id', leagueId);
      if (seasonId != null) q = q.eq('season_id', seasonId);
      if (groupId != null) q = q.eq('group_id', groupId);
      final rows = await q;

      final cupWeeks = <String, Set<int>>{};
      final rounds = <int, Map<String, String>>{};
      final plain = <int>{};
      int? lastPlayed;
      int? firstAny;
      final unplayed = <int>[];
      for (final r in rows) {
        final w = r['week'];
        final week = w is num ? w.toInt() : int.tryParse('${w ?? ''}');
        if (week == null) continue;
        if (firstAny == null || week < firstAny) firstAny = week;
        final cup = (r['cup_name'] ?? '').toString().trim();
        final round = (r['cup_round'] ?? '').toString().trim();
        final tb = (r['tiebreak'] ?? '').toString();
        if ((tb == 'pens' || tb == 'et_pens') && round.isNotEmpty) {
          (cupWeeks[cup] ??= {}).add(week);
          (rounds[week] ??= {})[cup] = round;
        } else {
          plain.add(week);
        }
        if (maxWeek == null || week > maxWeek) maxWeek = week;
        final status = (r['status'] ?? '').toString().trim();
        if (r['was_postponed'] == true &&
            const ['notStarted', 'live', 'halftime'].contains(status)) {
          makeUp = true;
        }
        if (status == MatchStatus.finished.name) {
          if (lastPlayed == null || week > lastPlayed) lastPlayed = week;
        } else if (status != MatchStatus.cancelled.name) {
          unplayed.add(week);
        }
      }
      final cups = cupWeeks.keys.toList()
        ..sort((a, b) => cupWeeks[b]!.length.compareTo(cupWeeks[a]!.length));
      for (final e in rounds.entries) {
        if (plain.contains(e.key)) continue;
        final main = cups.firstWhere(e.value.containsKey);
        names[e.key] = e.value[main]!;
      }
      final pending = unplayed
          .where((w) => lastPlayed == null || w >= lastPlayed)
          .toList();
      // Haftaların hepsi oynandıysa ve erteleme maçı bekliyorsa onlar açılır.
      nextWeek = pending.isNotEmpty
          ? pending.reduce((a, b) => a < b ? a : b)
          : makeUp
          ? kMakeUpWeek
          : (lastPlayed ?? firstAny);
    } catch (_) {}
    return (maxWeek: maxWeek, nextWeek: nextWeek, makeUp: makeUp, names: names);
  }

  Stream<List<Team>>? _teamsStream;
  Stream<League?>? _leagueStream;
  Stream<List<GroupModel>>? _groupsStream;

  @override
  void initState() {
    super.initState();
    _teamsStream = _teamService.watchSeasonTeams(_seasonId);
    _leagueStream = _leagueService.watchLeagueById(_leagueId);
    _groupsStream = _leagueService.watchGroups(_seasonId);
  }

  @override
  void didUpdateWidget(covariant FixtureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leagueId != widget.leagueId) {
      _leagueStream = _leagueService.watchLeagueById(_leagueId);
    }
    if (oldWidget.seasonId != widget.seasonId) {
      _groupsStream = _leagueService.watchGroups(_seasonId);
    }
  }

  @override
  void dispose() {
    widget.shareAction?.value = null;
    widget.videoAction?.value = null;
    super.dispose();
  }

  // Fikstür maç akışı: yalnızca turnuva/sezon/grup/hafta değişince yeniden
  // kurulur (önceden her yeniden çizimde tekrar sorgulanıyordu).
  Stream<List<MatchModel>>? _fixtureMatchesStream;
  String? _fixtureMatchesKey;

  Stream<List<MatchModel>> _fixtureStream(
    String leagueId,
    String seasonId,
    String? groupId,
    int week,
  ) {
    final key = '$leagueId|$seasonId|${groupId ?? ''}|$week';
    if (_fixtureMatchesStream == null || _fixtureMatchesKey != key) {
      _fixtureMatchesKey = key;
      _fixtureMatchesStream = resilientStream(
        () => _matchService.watchFixtureMatches(
          leagueId,
          week,
          groupId: groupId,
          seasonId: seasonId,
        ),
      );
    }
    return _fixtureMatchesStream!;
  }

  DateTime? _parseYyyyMmDd(String yyyyMmDd) {
    final s = yyyyMmDd.trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (m == null) return null;
    final y = int.tryParse(m.group(1) ?? '');
    final mo = int.tryParse(m.group(2) ?? '');
    final d = int.tryParse(m.group(3) ?? '');
    if (y == null || mo == null || d == null) return null;
    return DateTime(y, mo, d);
  }

  String _dateStripText(String yyyyMmDd) {
    final s = yyyyMmDd.trim();
    final dt = _parseYyyyMmDd(s);
    if (dt == null) return s;
    return DateFormat('dd.MM.yyyy EEEE', 'tr_TR').format(dt);
  }

  Future<void> _shareFixturePoster({
    required League league,
    required String groupName,
    required int week,
    required List<MatchModel> matches,
    required Map<String, String> teamNameById,
    required Map<String, String> teamLogoById,
  }) => shareFixturePoster(
    context,
    seasonId: _seasonId,
    league: league,
    groupName: groupName,
    week: week,
    matches: matches,
    teamNameById: teamNameById,
    teamLogoById: teamLogoById,
  );

  /// Fikstür üst kısmı: hafta şeridi. Paylaş işlevi sayfaya bildirilir.
  Widget _buildFixtureHeader({
    required BuildContext context,
    required League? league,
    required List<int> weeks,
    required Map<int, String> weekNames,
    required int week,
    required String groupName,
    required List<MatchModel> matches,
    required Map<String, String> teamNameById,
    required Map<String, String> teamLogoById,
  }) {
    final canShare =
        league != null &&
        matches.isNotEmpty &&
        AppSession.of(context).value.canSharePosters(_leagueId);
    final VoidCallback? share = !canShare
        ? null
        : () => _shareFixturePoster(
            league: league,
            groupName: groupName,
            week: week,
            matches: matches,
            teamNameById: teamNameById,
            teamLogoById: teamLogoById,
          );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.shareAction?.value = share;
    });

    // Haftanın maç günleri (ertelenip başka güne alınan maç kendi gününde
    // görünür). Nokta: hepsi bitti yeşil, canlı kırmızı, oynanmadı gri.
    final dayStatus = <String, Color>{};
    for (final m in matches) {
      final k = _dayKeyOf(m);
      final live =
          m.status == MatchStatus.live || m.status == MatchStatus.halftime;
      final done =
          m.status == MatchStatus.finished || m.status == MatchStatus.cancelled;
      final prev = dayStatus[k];
      dayStatus[k] = live || prev == _FixtureDayStrip.live
          ? _FixtureDayStrip.live
          : (done && (prev == null || prev == _FixtureDayStrip.done))
          ? _FixtureDayStrip.done
          : _FixtureDayStrip.upcoming;
    }
    // Tarihi belirlenmemiş maçlar şeritte gösterilmez (listede kendi
    // başlıklarıyla durur); hiç tarihli maç yoksa şerit çıkmaz.
    final days =
        dayStatus.keys.where((k) => k != _FixtureDayStrip.noDate).toList()
          ..sort();
    final selectedDay = days.contains(_day)
        ? _day
        : (days.isEmpty ? null : days.first);
    // Günün Maçları Reels videosu: admin, kurucu, bölge sorumlusu; günün bütün
    // maçları oynanınca kalkar.
    final VoidCallback? video =
        selectedDay != null &&
            dayStatus[selectedDay] != _FixtureDayStrip.done &&
            AppSession.of(context).value.canSharePosters(_leagueId)
        ? () => openDayPreviewVideo(_leagueId, selectedDay)
        : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.videoAction?.value = video;
    });

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WeekHeader(
            weeks: weeks,
            names: weekNames,
            week: week,
            accent: widget.accent,
            onSelect: _selectWeek,
          ),
          if (days.isNotEmpty) ...[
            const SizedBox(height: 10),
            _FixtureDayStrip(
              days: days,
              status: dayStatus,
              selected: selectedDay,
              accent: widget.accent,
              onSelect: _selectDay,
            ),
          ],
        ],
      ),
    );
  }

  static String _dayKeyOf(MatchModel m) {
    final d = (m.matchDate ?? '').trim();
    return d.isEmpty ? _FixtureDayStrip.noDate : d;
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final bool isAdmin = session.isAdmin;
    // Tarih / saat / saha düzenleme ve maç menüsü: admin, kurucu başkan ve
    // bölge sorumlusu görür (veritabanı kuralı owns_league / owns_group).
    final ownsLeague = session.canManageLeague(_leagueId);
    final myRegions = session.regionsInSeason(_seasonId);
    final canEditSchedule = ownsLeague || myRegions.isNotEmpty;
    final cardBg = Colors.black.withValues(alpha: 0.3);
    final outline = Colors.white.withValues(alpha: 0.08);

    return StreamBuilder<List<Team>>(
      stream: _teamsStream,
      builder: (context, teamsSnap) {
        final teamLogoById = <String, String>{};
        final teamNameById = <String, String>{};
        for (final t in teamsSnap.data ?? const <Team>[]) {
          teamLogoById[t.id] = t.logoUrl;
          teamNameById[t.id] = t.name;
        }
        return StreamBuilder<League?>(
          stream: _leagueStream,
          builder: (context, leagueSnap) {
            final league = leagueSnap.data;
            return StreamBuilder<List<GroupModel>>(
              stream: _groupsStream,
              builder: (context, groupsSnap) {
                final groups = groupsSnap.data ?? const <GroupModel>[];
                final groupName = groups.length > 1
                    ? (groups
                              .where((g) => g.id == widget.groupId)
                              .firstOrNull
                              ?.name ??
                          '')
                    : '';
                final weekKey = '$_leagueId|$_seasonId|${widget.groupId}';
                return FutureBuilder<
                  ({
                    int? maxWeek,
                    int? nextWeek,
                    bool makeUp,
                    Map<int, String> names,
                  })
                >(
                  key: ValueKey(weekKey),
                  future: _weekInfo.putIfAbsent(
                    weekKey,
                    () => _loadWeekInfo(_leagueId, _seasonId, widget.groupId),
                  ),
                  builder: (context, weekSnap) {
                    // Bilgi gelmeden hafta seçilmez; aksi halde geçici olarak
                    // 1. hafta seçilip kalıcı oluyordu.
                    if (!weekSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final info = weekSnap.data!;
                    final maxWeek = info.maxWeek ?? 1;
                    final safeMaxWeek = maxWeek > 0 ? maxWeek : 1;
                    final weeks = <int>[
                      for (var i = 1; i <= safeMaxWeek; i++) i,
                      if (info.makeUp) kMakeUpWeek,
                    ];

                    // Kullanıcı hafta seçmediyse: oynanmamış ilk maçın haftası.
                    final defaultWeek = weeks.contains(widget.initialWeek)
                        ? widget.initialWeek
                        : weeks.contains(info.nextWeek)
                        ? info.nextWeek
                        : weeks.first;
                    final userWeek = _weekKey == weekKey ? _week : null;
                    final displayWeek = weeks.contains(userWeek)
                        ? userWeek
                        : defaultWeek;

                    if (_week != displayWeek || _weekKey != weekKey) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          setState(() {
                            _week = displayWeek;
                            _weekKey = weekKey;
                          });
                        }
                      });
                    }

                    return StreamBuilder<List<MatchModel>>(
                      stream: displayWeek == null
                          ? const Stream.empty()
                          : _fixtureStream(
                              _leagueId,
                              _seasonId,
                              widget.groupId,
                              displayWeek,
                            ),
                      builder: (context, matchesSnap) {
                        if (matchesSnap.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final matches = (matchesSnap.data ?? [])
                          ..sort((a, b) {
                            final dateComp = (a.matchDate ?? '').compareTo(
                              b.matchDate ?? '',
                            );
                            if (dateComp != 0) return dateComp;
                            return (a.matchTime ?? '').compareTo(
                              b.matchTime ?? '',
                            );
                          });

                        final header = _buildFixtureHeader(
                          context: context,
                          league: league,
                          weeks: weeks,
                          weekNames: info.names,
                          week: displayWeek ?? 1,
                          groupName: groupName,
                          matches: matches,
                          teamNameById: teamNameById,
                          teamLogoById: teamLogoById,
                        );
                        // Başlık listeyle birlikte kayar; aşağı kaydırınca
                        // ekranın tamamı maçlara kalır.
                        return _FixtureList(
                          accent: widget.accent,
                          header: header,
                          dayKeys: _dayKeys,
                          matches: matches,
                          dateStripText: _dateStripText,
                          groupNameById: {for (final g in groups) g.id: g.name},
                          showGroupInHeader: false,
                          teamLogoById: teamLogoById,
                          teamNameById: teamNameById,
                          isAdmin: isAdmin,
                          canEditSchedule: canEditSchedule,
                          // Bölge sorumlusu yalnız kendi bölgesinin grubunda
                          // işlem yapar; başka grupta uyarı görür.
                          canActOnGroup:
                              ownsLeague ||
                              myRegions.any(
                                (r) =>
                                    r.id ==
                                    groups
                                        .where((g) => g.id == widget.groupId)
                                        .firstOrNull
                                        ?.regionId,
                              ),
                          onMatchTap: (m) => Navigator.push(
                            context,
                            MaterialPageRoute(
                              settings: const RouteSettings(
                                name: 'MatchDetailsScreen',
                              ),
                              builder: (_) => StyleScope(
                                child: MatchDetailsScreen(match: m),
                              ),
                            ),
                          ),
                          cardColor: cardBg,
                          outlineColor: outline,
                          // Akış önbellekli; kayıttan sonra hafta listesi
                          // yeniden okunsun.
                          onDataChanged: () => setState(() {
                            _fixtureMatchesStream = null;
                            _weekInfo.remove(weekKey);
                          }),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _FixtureList extends StatelessWidget {
  const _FixtureList({
    required this.header,
    required this.dayKeys,
    required this.matches,
    required this.dateStripText,
    required this.groupNameById,
    required this.showGroupInHeader,
    required this.teamLogoById,
    required this.teamNameById,
    required this.onMatchTap,
    required this.cardColor,
    required this.outlineColor,
    required this.isAdmin,
    required this.canEditSchedule,
    required this.canActOnGroup,
    required this.onDataChanged,
    required this.accent,
  });

  /// Turnuva Sayfası'nın rengi (seçili turnuvadan farklı olabilir).
  final Color accent;
  final bool canEditSchedule;
  final bool canActOnGroup;
  final Widget header;
  final Map<String, GlobalKey> dayKeys;
  final List<MatchModel> matches;
  final String Function(String yyyyMmDd) dateStripText;
  final Map<String, String> groupNameById;
  final bool showGroupInHeader;
  final Map<String, String> teamLogoById;
  final Map<String, String> teamNameById;
  final void Function(MatchModel match) onMatchTap;
  final Color cardColor;
  final Color outlineColor;
  final bool isAdmin;
  final VoidCallback onDataChanged;

  @override
  Widget build(BuildContext context) {
    String groupLabel(String groupId) {
      final name = groupNameById[groupId] ?? 'Grup';
      return name.toLowerCase().contains('grup') ? name : '$name Grubu';
    }

    final byDate = <String, List<MatchModel>>{};
    for (final m in matches) {
      final dateKey = (m.matchDate ?? '').trim().isEmpty
          ? _FixtureDayStrip.noDate
          : m.matchDate!.trim();
      (byDate[dateKey] ??= []).add(m);
    }

    final sortedDates = byDate.keys.toList()..sort();

    String dayLabel(String key) {
      if (key == _FixtureDayStrip.noDate) return 'Tarih Belirlenmedi';
      final dt = DateTime.tryParse(key);
      if (dt == null) return key;
      // Ör. "04 Ekim Pazar"
      return DateFormat('dd MMMM EEEE', 'tr_TR').format(dt);
    }

    // Liste kısa (bir hafta); tüm gün başlıkları kurulsun ki gün şeridi
    // uzaktaki güne de kaydırabilsin.
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Center(
                child: Text(
                  'Maç bulunamadı.',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          for (final dKey in sortedDates) ...[
            Padding(
              key: dayKeys.putIfAbsent(dKey, GlobalKey.new),
              padding: const EdgeInsets.fromLTRB(70, 12, 16, 6),
              child: Text(
                dayLabel(dKey),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  letterSpacing: 0.3,
                ),
              ),
            ),
            ..._buildGroupedSection(byDate[dKey]!, groupLabel),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildGroupedSection(
    List<MatchModel> matchesInDate,
    String Function(String) groupLabel,
  ) {
    final groupedByGroup = <String, List<MatchModel>>{};
    for (var m in matchesInDate) {
      final gId = m.groupId ?? '';
      (groupedByGroup[gId] ??= []).add(m);
    }

    final sortedGroupIds = groupedByGroup.keys.toList()..sort();
    final List<Widget> items = [];

    for (var gId in sortedGroupIds) {
      if (showGroupInHeader && gId.isNotEmpty) {
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(70, 2, 16, 6),
            child: Text(
              groupLabel(gId).trUpper,
              style: TextStyle(
                color: Colors.amberAccent.withValues(alpha: 0.8),
                fontWeight: FontWeight.w800,
                fontSize: 10,
                letterSpacing: 1.2,
              ),
            ),
          ),
        );
      }

      final groupMatches = groupedByGroup[gId]!;
      for (int i = 0; i < groupMatches.length; i++) {
        final m = groupMatches[i];
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
            child: _MatchCard(
              accent: accent,
              match: m,
              teamLogoById: teamLogoById,
              teamNameById: teamNameById,
              isAdmin: isAdmin,
              canEditSchedule: canEditSchedule,
              canActOnGroup: canActOnGroup,
              onTap: () => onMatchTap(m),
              onDataChanged: onDataChanged,
            ),
          ),
        );
      }
    }
    return items;
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({
    required this.accent,
    required this.match,
    required this.teamLogoById,
    required this.teamNameById,
    required this.onTap,
    required this.isAdmin,
    required this.canEditSchedule,
    required this.canActOnGroup,
    required this.onDataChanged,
  });

  /// Turnuva Sayfası'nın rengi (cam kart ışığı, skor sütunu, MS).
  final Color accent;

  /// Tarih / saat düzenleme düğmesi ve maç menüsü (admin, kurucu, bölge
  /// sorumlusu).
  final bool canEditSchedule;

  /// Bu grupta işlem yetkisi (bölge sorumlusu yalnız kendi bölgesinde).
  final bool canActOnGroup;

  bool _guard(BuildContext context) {
    if (canActOnGroup) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Bu işlem için yetkiniz bulunmamaktadır.'),
        duration: Duration(seconds: 2),
      ),
    );
    return false;
  }

  final MatchModel match;
  final Map<String, String> teamLogoById;
  final Map<String, String> teamNameById;
  final VoidCallback onTap;
  final bool isAdmin;
  final VoidCallback onDataChanged;

  @override
  Widget build(BuildContext context) {
    final homeName = (teamNameById[match.homeTeamId] ?? '').trim();
    final awayName = (teamNameById[match.awayTeamId] ?? '').trim();

    return MatchClockBuilder(
      match: match,
      builder: (context, liveMinute) => _timelineItem(
        context,
        homeName.isEmpty ? 'Ev Sahibi' : homeName,
        awayName.isEmpty ? 'Deplasman' : awayName,
        liveMinute,
      ),
    );
  }

  void _onLongPress(BuildContext context) {
    if (!canEditSchedule || !_guard(context)) return;
    _showMatchActions(context);
  }

  /// Yönetici menüsü: hızlı skor, ertele, iptal et, yeniden oynanacak yap.
  Future<void> _showMatchActions(BuildContext context) async {
    final unplayed =
        match.status == MatchStatus.postponed ||
        match.status == MatchStatus.cancelled;
    // Yarıda kalan maç: karar verildiyse yalnız karar değiştirilir (skor
    // ve durum kararla gelir); bekliyorsa karar + yarıda kalma bilgisi.
    final decided = match.isAbandoned && match.abandonDecision != null;
    // Oynanmamış maç (başlamamış / ertelenmiş): hükmen kararı verilebilir.
    final canForfeit =
        !match.isAbandoned &&
        (match.status == MatchStatus.notStarted ||
            match.status == MatchStatus.postponed);
    final actions = <(String, String)>[
      if (match.isAbandoned)
        (
          'decide',
          decided ? 'Kararı Değiştir' : 'Karar Ver (Yarıda Kalan Maç)',
        ),
      if (canForfeit) ('decide', 'Hükmen Karar'),
      if (!decided) ...[
        ('score', 'Hızlı Skor Girişi'),
        ('postpone', 'Ertelendi (ERT)'),
        if (match.status != MatchStatus.cancelled)
          ('cancel', 'İptal Edildi (İPT)'),
        if (match.status != MatchStatus.notStarted &&
            match.status != MatchStatus.postponed)
          (
            'abandon',
            match.isAbandoned
                ? 'Yarıda Kaldı Bilgisini Düzenle'
                : 'Yarıda Kaldı (YK)',
          ),
        if (unplayed) ('restore', 'Oynanacak (Erteleme/İptali Kaldır)'),
      ],
    ];
    final picked = await showAdminOptionPicker<(String, String)>(
      context: context,
      title: 'Maç İşlemleri',
      items: actions,
      labelBuilder: (a) => a.$2,
      emptyText: 'İşlem yok.',
    );
    if (picked == null || !context.mounted) return;
    switch (picked.$1) {
      case 'score':
        _showQuickScoreDialog(context);
      case 'postpone':
        await _postpone(context);
      case 'cancel':
        await _setStatus(
          context,
          MatchStatus.cancelled,
          confirm:
              'Maç iptal edilsin mi? Oynanmamış sayılır; puan durumuna ve '
              'istatistiğe yansımaz.',
        );
      case 'decide':
        final home = (teamNameById[match.homeTeamId] ?? '').trim();
        final away = (teamNameById[match.awayTeamId] ?? '').trim();
        final saved = await showAbandonDecisionDialog(
          context,
          match: match,
          homeName: home.isEmpty ? 'Ev Sahibi' : home,
          awayName: away.isEmpty ? 'Deplasman' : away,
        );
        if (saved) onDataChanged();
      case 'abandon':
        await _abandon(context);
      case 'restore':
        await _setStatus(context, MatchStatus.notStarted);
    }
  }

  /// Yarıda kalan maç: durduğu dakika + sebep. Maç iptal durumuna geçer
  /// (puan durumuna ve istatistiğe sayılmaz); skor kayıtta kalır ve
  /// "Yarıda kaldı" olarak görünür.
  Future<void> _abandon(BuildContext context) async {
    final minuteText = await showAdminTextInputDialog(
      context: context,
      title: 'Maç Yarıda Kaldı',
      icon: Icons.front_hand_rounded,
      label: 'Durduğu Dakika',
      fieldIcon: Icons.timer_outlined,
      initialValue: match.abandonedMinute?.toString() ?? '',
      subtitle:
          'Maç puan durumuna ve istatistiklere sayılmaz; skor "Yarıda kaldı" '
          'olarak görünür.',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      confirmLabel: 'DEVAM',
      validator: (v) {
        final n = int.tryParse(v.trim());
        return n == null || n < 1 || n > 150 ? 'Dakika girin (1-150).' : null;
      },
    );
    if (!context.mounted || minuteText == null) return;
    final reason = await showAdminTextInputDialog(
      context: context,
      title: 'Yarıda Kalma Sebebi',
      icon: Icons.front_hand_rounded,
      label: 'Sebep',
      fieldIcon: Icons.notes_rounded,
      initialValue: match.abandonReason ?? '',
      hint: 'Örn. Saha içinde iki takım arasında çıkan kavga',
      validator: (v) => v.trim().isEmpty ? 'Sebep yazın.' : null,
    );
    if (!context.mounted || reason == null) return;
    await _setStatus(
      context,
      MatchStatus.cancelled,
      abandonedMinute: int.parse(minuteText.trim()),
      abandonReason: reason.trim(),
    );
  }

  /// Erteleme: yeni tarih (isteğe bağlı saat) sorulur. "Tarih belirlenmedi"
  /// seçilirse maçın tarihi ve saati silinir (tarihsiz ertelenmiş kalır);
  /// pencere kapatılırsa hiçbir şey değişmez.
  Future<void> _postpone(BuildContext context) async {
    // Önce neden (isteğe bağlı), sonra yeni tarih.
    final why = await showPostponeReasonDialog(context);
    if (!context.mounted || why == null) return;
    final current = DateTime.tryParse((match.matchDate ?? '').trim());
    final picked = await showAppDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      title: 'Ertelenen Tarih',
      noDateLabel: 'Tarih belirlenmedi',
    );
    if (!context.mounted || picked == null) return;
    final noDate = identical(picked, kNoDatePicked);
    final date = noDate ? null : picked;
    TimeOfDay? time;
    if (date != null) {
      final raw = (match.matchTime ?? '').trim();
      final parts = raw.split(':');
      time = await showAppTimeInput(
        context: context,
        title: 'Maç Saati',
        initial: parts.length >= 2
            ? TimeOfDay(
                hour: int.tryParse(parts[0]) ?? 20,
                minute: int.tryParse(parts[1]) ?? 0,
              )
            : const TimeOfDay(hour: 20, minute: 0),
      );
      if (!context.mounted) return;
    }
    String two(int v) => v.toString().padLeft(2, '0');
    await _setStatus(
      context,
      MatchStatus.postponed,
      matchDate: date == null
          ? null
          : '${date.year}-${two(date.month)}-${two(date.day)}',
      matchTime: time == null ? null : '${two(time.hour)}:${two(time.minute)}',
      clearDate: noDate,
      postponeReason: why.reason,
      postponeNote: why.note,
    );
  }

  Future<void> _setStatus(
    BuildContext context,
    MatchStatus status, {
    String? confirm,
    String? matchDate,
    String? matchTime,
    bool clearDate = false,
    String? postponeReason,
    String? postponeNote,
    int? abandonedMinute,
    String? abandonReason,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    if (confirm != null) {
      // Standart onay penceresi: Vazgeç + kırmızı İPTAL ET.
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'Maçı İptal Et',
        message: confirm,
        confirmLabel: 'İPTAL ET',
        cancelLabel: 'VAZGEÇ',
        icon: Icons.block_rounded,
      );
      if (!ok) return;
    }
    try {
      await ServiceLocator.matchService.setMatchSchedulingStatus(
        matchId: match.id,
        status: status,
        matchDate: matchDate,
        matchTime: matchTime,
        clearDate: clearDate,
        postponeReason: postponeReason,
        postponeNote: postponeNote,
        abandonedMinute: abandonedMinute,
        abandonReason: abandonReason,
      );
      onDataChanged();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Hata: ${dbErrorText(e)}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // Zaman çizelgesi satırı: solda saat/durum, ortada çizgi ve nokta, sağda
  // iki takımlı kart. Kazanan beyaz ve kalın, kaybeden soluk.
  /// Planlanan saatten 2 saat geçti mi (saat yoksa hayır).
  static bool _isOverdue(MatchModel m) {
    final d = DateTime.tryParse((m.matchDate ?? '').trim());
    final t = RegExp(
      r'^(\d{1,2}):(\d{2})',
    ).firstMatch((m.matchTime ?? '').trim());
    if (d == null || t == null) return false;
    final start = DateTime(
      d.year,
      d.month,
      d.day,
      int.parse(t.group(1)!),
      int.parse(t.group(2)!),
    );
    return DateTime.now().isAfter(start.add(const Duration(hours: 2)));
  }

  Widget _timelineItem(
    BuildContext context,
    String homeName,
    String awayName,
    String? liveMinute,
  ) {
    const mid = Color(0xFF94A3B8);
    const live = Color(0xFFF87171);

    final rawTime = (match.matchTime ?? '').trim();
    final time = rawTime.length >= 5 ? rawTime.substring(0, 5) : rawTime;
    final isLive =
        match.status == MatchStatus.live ||
        match.status == MatchStatus.halftime;
    // Sorumluya: maç saatinden 2 saat geçmiş, sonucu girilmemiş maç.
    final overdue =
        match.status != MatchStatus.finished &&
        match.displayStatus != MatchStatus.postponed &&
        match.status != MatchStatus.cancelled &&
        _isOverdue(match) &&
        AppSession.of(context).value.canManageLeague(match.leagueId);
    final ({String text, Color color})? status = overdue
        ? (text: 'SKOR?', color: const Color(0xFFF59E0B))
        : switch (match.displayStatus) {
            // Ertelenip yeni tarih verilmiş maç.
            MatchStatus.notStarted when match.wasPostponed => (
              text: 'ERT. MAÇI',
              color: const Color(0xFFFBBF24),
            ),
            MatchStatus.notStarted => null,
            MatchStatus.finished when match.abandonDecision == 'hukmen' => (
              text: 'HÜK',
              color: const Color(0xFFFBBF24),
            ),
            MatchStatus.finished => (text: 'MS', color: accent),
            MatchStatus.halftime => (text: 'İY', color: live),
            MatchStatus.live => (text: liveMinute ?? 'CANLI', color: live),
            MatchStatus.cancelled when match.isAbandoned => (
              text: match.abandonTag ?? 'İPT',
              color: const Color(0xFFFBBF24),
            ),
            MatchStatus.cancelled => (text: 'İPT', color: Colors.white54),
            MatchStatus.postponed => (text: 'ERT', color: Colors.white54),
          };
    final dotColor = isLive
        ? live
        : (match.status == MatchStatus.finished ? accent : Colors.white38);

    final hs = match.homeScore;
    final as = match.awayScore;
    // Ertelenen / iptal maçta skor yerine ERT / İPT yazar (yeni güne
    // alınmış ertelenen maç oynanacak maç gibi görünür).
    // Yarıda kalan maç iptal sayılır ama skoru görünür (etikette YK).
    final abandoned = match.abandonPending;
    final unplayed =
        match.displayStatus == MatchStatus.postponed ||
        (match.displayStatus == MatchStatus.cancelled && !abandoned);
    final cancelled =
        match.displayStatus == MatchStatus.cancelled && !abandoned;
    // Kazanan (eleme maçında penaltılarla); berabere ise null.
    final winner = abandoned ? null : match.homeWins;
    final showScore =
        !unplayed &&
        (match.status == MatchStatus.finished ||
            abandoned ||
            isLive ||
            hs != 0 ||
            as != 0);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 44,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    time.isEmpty ? '--:--' : time,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (status != null)
                    Padding(
                      padding: EdgeInsets.only(top: isLive && !overdue ? 2 : 3),
                      // Canlı dakika (ve İY) saat kadar büyük; uzun dakika
                      // (45+2', UZT 4') sütuna sığacak kadar küçülür.
                      child: isLive && !overdue
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                status.text,
                                maxLines: 1,
                                style: TextStyle(
                                  color: status.color,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  height: 1.1,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            )
                          : Text(
                              status.text,
                              style: TextStyle(
                                color: status.color,
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                              ),
                            ),
                    ),
                  if (canEditSchedule)
                    IconButton(
                      padding: const EdgeInsets.only(top: 6),
                      constraints: const BoxConstraints(),
                      tooltip: 'Tarih / saat düzenle',
                      icon: const Icon(
                        Icons.edit_calendar,
                        size: 18,
                        color: mid,
                      ),
                      onPressed: () {
                        if (_guard(context)) _showEditPopup(context);
                      },
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 22,
            child: Stack(
              children: [
                Positioned(
                  left: 10,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                Positioned(
                  left: 6,
                  top: 12,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppStyle.c(0xFF0F172A),
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              // Cam kart: yarı saydam, üstte turnuva renginde ince ışık.
              // Keskin: sağ üst köşe çapraz kesik, düz zemin, solda vurgu şeridi.
              child: Material(
                color: Colors.transparent,
                shape: KeskinBox.on
                    ? BeveledRectangleBorder(
                        borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(14),
                        ),
                        side: BorderSide(
                          color: isLive
                              ? live.withValues(alpha: 0.45)
                              : Colors.white.withValues(alpha: 0.08),
                        ),
                      )
                    : RoundedRectangleBorder(
                        borderRadius: AppStyle.r(14),
                        side: BorderSide(
                          color: isLive
                              ? live.withValues(alpha: 0.45)
                              : Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                clipBehavior: Clip.antiAlias,
                child: Ink(
                  decoration: KeskinBox.on
                      ? BoxDecoration(
                          color: AppStyle.t.surface,
                          border: Border(
                            left: BorderSide(color: accent, width: 4),
                          ),
                        )
                      : BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              accent.withValues(alpha: 0.30),
                              accent.withValues(alpha: 0.12),
                              Colors.white.withValues(alpha: 0.04),
                            ],
                            stops: const [0, 0.06, 0.5],
                          ),
                        ),
                  child: InkWell(
                    onTap: onTap,
                    onLongPress: () => _onLongPress(context),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (match.cupLabel != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      match.cupLabel!.trUpper,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF60A5FA),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 10,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                  ),
                                _teamLine(
                                  homeName,
                                  (teamLogoById[match.homeTeamId] ?? '').trim(),
                                  !showScore || (winner ?? true),
                                  pens: showScore ? match.homePens : null,
                                ),
                                const SizedBox(height: 8),
                                _teamLine(
                                  awayName,
                                  (teamLogoById[match.awayTeamId] ?? '').trim(),
                                  !showScore || !(winner ?? false),
                                  pens: showScore ? match.awayPens : null,
                                ),
                                // Hızlı skorla bitti, olaylar sonradan girilecek.
                                if (match.status == MatchStatus.finished &&
                                    match.detailsPending)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 5),
                                    child: Text(
                                      'Maç detayları işleniyor...',
                                      style: TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontStyle: FontStyle.italic,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          // Skor sütunu: iki skor tek panelde (oynanmamışta
                          // hava ya da VS); iptalde yerine "İPTAL" etiketi.
                          if (!cancelled)
                            _scoreColumn(
                              accent: accent,
                              live: isLive,
                              postponed: unplayed,
                              showScore: showScore,
                              home: '$hs',
                              away: '$as',
                              winner: winner,
                              time: time,
                            ),
                          if (cancelled)
                            Center(
                              child: Container(
                                margin: const EdgeInsets.only(
                                  left: 12,
                                  right: 4,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFFEF4444,
                                  ).withValues(alpha: 0.12),
                                  borderRadius: AppStyle.r(8),
                                  border: Border.all(
                                    color: const Color(
                                      0xFFEF4444,
                                    ).withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  // Yarıda kalan maçın kararı (çift hükmen /
                                  // yeniden oynanacak) yoksa İPTAL.
                                  switch (match.abandonDecision) {
                                    'cift_hukmen' => 'ÇİFT HÜKMEN',
                                    'tekrar' => 'YENİDEN',
                                    _ => 'İPTAL',
                                  },
                                  style: const TextStyle(
                                    color: Color(0xFFFCA5A5),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Skor sütunu: bitmiş maçta turnuva renginde dolu (kaybeden skor soluk),
  /// canlıda kırmızı, oynanmamışta hava (yoksa VS), ertelenende "ERT".
  Widget _scoreColumn({
    required Color accent,
    required bool live,
    required bool postponed,
    required bool showScore,
    required String home,
    required String away,
    required bool? winner,
    required String time,
  }) {
    const red = Color(0xFFF87171);
    final onAccent = accent.computeLuminance() > 0.45
        ? AppStyle.c(0xFF0B1220)
        : Colors.white;
    final Color bg, border, fg;
    if (live) {
      bg = red.withValues(alpha: 0.20);
      border = red.withValues(alpha: 0.5);
      fg = red;
    } else if (postponed || !showScore) {
      bg = postponed
          ? Colors.white.withValues(alpha: 0.06)
          : accent.withValues(alpha: 0.14);
      border = postponed
          ? Colors.white.withValues(alpha: 0.14)
          : accent.withValues(alpha: 0.4);
      fg = postponed ? Colors.white54 : accent;
    } else {
      bg = accent;
      border = accent;
      fg = onAccent;
    }
    TextStyle num(double o) => TextStyle(
      fontFamily: 'BarlowCondensed',
      fontWeight: FontWeight.w900,
      fontSize: 19,
      height: 1.15,
      color: fg.withValues(alpha: o),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final Widget body;
    if (!live && postponed) {
      body = Center(
        child: Text(
          'ERT',
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontWeight: FontWeight.w900,
            fontSize: 16,
            color: fg,
          ),
        ),
      );
    } else if (!live && !showScore) {
      // Oynanmamış maç: maç saatindeki hava (ikon + sıcaklık); hava bilgisi
      // henüz yoksa (birkaç gün sonraki maç) VS. Saat soldaki çizelgede.
      body = ValueListenableBuilder<MatchWeather?>(
        valueListenable: MatchWeatherService.of(match.id),
        builder: (context, w, _) => w == null
            ? Center(
                child: Text(
                  'VS',
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: fg,
                  ),
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  WeatherGlyph(code: w.code, isDay: w.isDay, size: 24),
                  const SizedBox(height: 2),
                  Text(
                    w.tempLabel,
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                      height: 1,
                      color: fg,
                    ),
                  ),
                ],
              ),
      );
    } else {
      // Kaybeden skor soluk (canlıda ikisi de tam).
      final homeO = live || winner == null || winner ? 1.0 : 0.55;
      final awayO = live || winner == null || !winner ? 1.0 : 0.55;
      body = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(home, style: num(homeO)),
          Container(
            width: 18,
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 3),
            color: fg.withValues(alpha: 0.35),
          ),
          Text(away, style: num(awayO)),
        ],
      );
    }
    final box = Container(
      width: 54,
      margin: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppStyle.r(10),
        border: Border.all(color: border),
      ),
      child: body,
    );
    // Keskin: skor paneli eğik (yazılar da eğik, ailenin skor yazısı gibi).
    if (!KeskinBox.on) return box;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.skewX(-0.12),
      child: box,
    );
  }

  Widget _teamLine(String name, String logo, bool strong, {int? pens}) {
    return Row(
      children: [
        WebSafeImage(
          url: logo,
          width: 22,
          height: 22,
          fit: BoxFit.contain,
          fallbackIconSize: 16,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            compactTeamName(name),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              color: strong ? Colors.white : const Color(0xFF94A3B8),
              fontSize: 13,
            ),
          ),
        ),
        // Penaltı skoru: skor sütununun solunda sarı "4 P".
        if (pens != null) ...[
          const SizedBox(width: 8),
          PenaltyBadge(pens, size: 11),
        ],
      ],
    );
  }

  void _showQuickScoreDialog(BuildContext context) => showQuickScoreDialog(
    context,
    match: match,
    homeName: (teamNameById[match.homeTeamId] ?? '').trim(),
    awayName: (teamNameById[match.awayTeamId] ?? '').trim(),
    onSaved: onDataChanged,
  );

  void _showEditPopup(BuildContext context) => showMatchScheduleDialog(
    context,
    match: match,
    onDataChanged: onDataChanged,
  );
}

/// Hafta başlığı: "3. HAFTA" ve önceki / sonraki hafta okları. Başlığa
/// dokununca bütün haftalar listelenir.
class _WeekHeader extends StatelessWidget {
  const _WeekHeader({
    required this.weeks,
    this.names = const {},
    required this.week,
    required this.accent,
    required this.onSelect,
  });

  final List<int> weeks;

  /// Play-Off haftalarının tur adı (yoksa "N. Hafta").
  final Map<int, String> names;
  String _label(int w) => names[w] ?? weekLabel(w);
  final int week;
  final Color accent;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final sorted = [...weeks]..sort();
    final i = sorted.indexOf(week);
    final prev = i > 0 ? sorted[i - 1] : null;
    final next = i >= 0 && i < sorted.length - 1 ? sorted[i + 1] : null;

    Widget arrow(IconData icon, int? target, String tip) => Material(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: AppStyle.r(12),
      child: InkWell(
        borderRadius: AppStyle.r(12),
        onTap: target == null ? null : () => onSelect(target),
        child: SizedBox(
          width: 40,
          height: 38,
          child: Icon(
            icon,
            semanticLabel: tip,
            color: target == null ? Colors.white24 : Colors.white,
          ),
        ),
      ),
    );

    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: AppStyle.r(10),
              onTap: sorted.length < 2
                  ? null
                  : () async {
                      final w = await showAdminOptionPicker<int>(
                        context: context,
                        title: 'Hafta Seç',
                        items: sorted,
                        selected: week,
                        labelBuilder: _label,
                      );
                      if (w != null) onSelect(w);
                    },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Keskin: başlığın önünde eğik vurgu çizgisi.
                    if (KeskinBox.on) ...[
                      StyleSkew(
                        skew: -0.6,
                        child: Container(width: 18, height: 6, color: accent),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Text(
                      _label(week).trUpper,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        fontStyle: FontStyle.italic,
                        letterSpacing: 0.5,
                      ),
                    ),
                    if (sorted.length > 1)
                      Icon(Icons.expand_more_rounded, color: accent, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
        arrow(Icons.chevron_left_rounded, prev, 'Önceki hafta'),
        const SizedBox(width: 6),
        arrow(Icons.chevron_right_rounded, next, 'Sonraki hafta'),
      ],
    );
  }
}

/// Haftanın maç günleri (gün adı, gün, ay). Güne dokununca liste o güne
/// kayar. Altındaki nokta günün durumunu gösterir.
class _FixtureDayStrip extends StatelessWidget {
  const _FixtureDayStrip({
    required this.days,
    required this.status,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  static const noDate = '__NO_DATE__';
  static const done = Color(0xFF10B981);
  static const live = Color(0xFFF87171);
  static const upcoming = Colors.white38;

  final List<String> days;
  final Map<String, Color> status;
  final String? selected;
  final Color accent;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    // Açık turnuva renginde (ör. beyaz) seçili kutunun yazısı koyu.
    final light = accent.computeLuminance() > 0.6;
    final onFg = light ? AppStyle.c(0xFF0F172A) : Colors.white;
    final onMuted = light ? AppStyle.c(0xB30F172A) : Colors.white70;
    Widget chip(String key) {
      final on = key == selected;
      final dt = DateTime.tryParse(key);
      final dot = status[key] ?? upcoming;
      final top = dt == null ? 'Tarih' : DateFormat('EEE', 'tr_TR').format(dt);
      final mid = dt == null ? '?' : '${dt.day}';
      final bottom = dt == null ? 'yok' : DateFormat('MMM', 'tr_TR').format(dt);
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: on ? accent : Colors.white.withValues(alpha: 0.05),
          borderRadius: AppStyle.r(14),
          child: InkWell(
            borderRadius: AppStyle.r(14),
            onTap: () => onSelect(key),
            child: SizedBox(
              width: 54,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      top,
                      style: TextStyle(
                        color: on ? onMuted : Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      mid,
                      style: TextStyle(
                        color: on ? onFg : Colors.white70,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      bottom,
                      style: TextStyle(
                        color: on ? onMuted : Colors.white38,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        border: on ? Border.all(color: onFg, width: 1) : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [for (final d in days) chip(d)]),
    );
  }
}

Color? _hexColor(String? v) {
  final s = (v ?? '').trim().replaceFirst('#', '');
  if (s.length != 6) return null;
  final n = int.tryParse(s, radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// Seçili turnuva / grup / haftanın maçlarıyla fikstür afişi hazırlar
/// (Fikstür ekranı ve ana sayfadaki Ertelenen Maçlar kartı).
Future<void> shareFixturePoster(
  BuildContext context, {
  required String seasonId,
  required League league,
  required String groupName,
  required int week,
  required List<MatchModel> matches,
  required Map<String, String> teamNameById,
  required Map<String, String> teamLogoById,
}) async {
  // Basketbol turnuvası: basketbol fikstür afişi.
  if (ActiveTournament.isBasketball(league.id)) {
    return shareBasketFixturePoster(
      context,
      leagueId: league.id,
      leagueName: league.name,
      leagueLogo: league.logoUrl,
      themePrimary: league.themePrimary,
      themeSecondary: league.themeSecondary,
      seasonId: seasonId,
      groupName: groupName,
      week: week,
      matches: matches,
      teamNameById: teamNameById,
      teamLogoById: teamLogoById,
    );
  }
  // Yeni tasarımlar (Çapraz / Hap + sponsor seçimi): admin ya da kapı açık.
  final designs =
      AppSession.of(context).value.isAdmin ||
      AppSettings.standingsPosterDesignsEnabled.value;
  if (designs) warmStandingsPosterFonts();
  final sponsorsF = designs
      ? SponsorFeed.fetch(league.id)
            .then<List<Sponsor>>((f) => f.sponsors)
            .catchError(
              (_) async =>
                  (await SponsorFeed.cached(league.id))?.sponsors ??
                  const <Sponsor>[],
            )
      : Future.value(const <Sponsor>[]);
  final designF = designs
      ? StandingsPick.savedDesign(StandingsPick.fixturePref)
      : Future.value(StandingsDesign.classic);
  // Haftanın bütün maçları bittiyse afiş "Maç Sonuçları" olarak çıkar;
  // turnuvanın o kategorideki tasarımı ve seçimi (açık tasarımlar,
  // varsayılan).
  final cat =
      matches.isNotEmpty &&
          matches.every((m) => m.status == MatchStatus.finished)
      ? PosterCategory.results
      : PosterCategory.fixture;
  final templateF = PosterTemplates.forCategory(league.id, cat);
  final prefsF = PosterDesignPrefs.of(league.id, cat);
  final pitchNameById = <String, String>{};
  try {
    for (final p in await ServiceLocator.leagueService.watchPitches().first) {
      pitchNameById[p.id] = p.name.trim();
    }
  } catch (_) {
    // Saha adları gelmezse afiş sahasız hazırlanır.
  }
  // Bay geçen takım(lar): grubun takımlarından bu hafta maçı olmayanlar.
  final byes = <PosterTeam>[];
  // Erteleme maçlarında bay yoktur.
  if (week != kMakeUpWeek) {
    try {
      final groupIds = {
        for (final m in matches)
          if ((m.groupId ?? '').isNotEmpty) m.groupId!,
      };
      final playing = {
        for (final m in matches) ...[m.homeTeamId, m.awayTeamId],
      };
      if (groupIds.isNotEmpty) {
        final rows = await Supabase.instance.client
            .from('season_teams')
            .select('team_id, teams(name, logo_url)')
            .inFilter('group_id', groupIds.toList());
        for (final r in rows) {
          final id = (r['team_id'] ?? '').toString();
          if (id.isEmpty || playing.contains(id)) continue;
          final t = r['teams'] is Map ? r['teams'] as Map : const {};
          byes.add(
            PosterTeam(
              name: (t['name'] ?? teamNameById[id] ?? '').toString().trim(),
              logo: (t['logo_url'] ?? teamLogoById[id] ?? '').toString().trim(),
            ),
          );
        }
      }
    } catch (_) {
      // Bay bilgisi gelmezse afiş baysız hazırlanır.
    }
  }
  // Alt başlık sezon adı ("2026 Sezonu"); grup yalnız birden fazlaysa.
  var seasonName = '';
  try {
    final row = await Supabase.instance.client
        .from('seasons')
        .select('name')
        .eq('id', seasonId)
        .maybeSingle();
    seasonName = (row?['name'] ?? '').toString().trim();
  } catch (_) {
    // Sezon adı gelmezse yalnız grup adı yazılır.
  }
  if (!context.mounted) return;
  final subtitle = [
    seasonName,
    groupName,
  ].where((e) => e.trim().isNotEmpty).join(' · ');

  // Tarihi olmayan (ör. ertelenen) maçların gün başlığında tarih boş
  // kalır ("Tarih belirsiz" yazılmaz).
  String dateText(String? ymd) {
    final d = DateTime.tryParse((ymd ?? '').trim());
    return d == null ? '' : DateFormat('dd.MM.yyyy EEEE', 'tr_TR').format(d);
  }

  // Erteleme maçının asıl haftası (2026-12-24): Erteleme Maçları afişinde
  // maçlar tek haftadansa hafta başlıkta bir kez yazar; farklı haftalardansa
  // her maç grubunun (gün) başlığında "5. Hafta · 26 Aralık Cuma". Normal
  // hafta afişine düşen başka haftanın erteleme maçı da kendi grubunda.
  final makeUpWeeks = {
    if (week == kMakeUpWeek)
      for (final m in matches)
        if (m.week != null) m.week!,
  };
  final oneMakeUpWeek = makeUpWeeks.length == 1 ? makeUpWeeks.first : null;
  String? groupWeek(MatchModel m) {
    final w = m.week;
    if (w == null) return null;
    if (week == kMakeUpWeek) return oneMakeUpWeek == null ? '$w. Hafta' : null;
    return m.wasPostponed && w != week ? '$w. Hafta' : null;
  }

  String withWeek(MatchModel m, String date) {
    final w = groupWeek(m);
    return w == null ? date : (date.isEmpty ? w : '$w · $date');
  }

  final makeUpTitle = oneMakeUpWeek == null
      ? 'Erteleme Maçları'
      : '$oneMakeUpWeek. Hafta Erteleme Maçları';

  // Gün + saha (+ erteleme haftası) bazında gruplanır (sıralı liste korunur).
  final days = <String, List<MatchModel>>{};
  for (final m in matches) {
    (days['${m.matchDate ?? ''}|${m.pitchId ?? ''}|${groupWeek(m) ?? ''}'] ??=
            [])
        .add(m);
  }
  // Hükmen / yarıda kalan maç: skor + küçük "HÜKMEN" / "YARIDA KALDI";
  // iptal maç "İPT.".
  PosterMatch toPoster(MatchModel m) {
    final t = (m.matchTime ?? '').trim();
    return PosterMatch.fromRow(
      homeName: teamNameById[m.homeTeamId] ?? 'Ev Sahibi',
      awayName: teamNameById[m.awayTeamId] ?? 'Deplasman',
      homeLogo: (teamLogoById[m.homeTeamId] ?? '').trim(),
      awayLogo: (teamLogoById[m.awayTeamId] ?? '').trim(),
      time: t.isEmpty
          ? '--.--'
          : (t.length >= 5 ? t.substring(0, 5) : t).replaceAll(':', '.'),
      status: m.status.name,
      homeScore: m.homeScore,
      awayScore: m.awayScore,
      abandonDecision: m.abandonDecision,
      abandonedMinute: m.abandonedMinute,
    );
  }

  final posterDays = [
    for (final e in days.entries)
      PosterDay(
        dateText: withWeek(e.value.first, dateText(e.value.first.matchDate)),
        pitchText: pitchNameById[e.value.first.pitchId ?? ''] ?? '',
        matches: [for (final m in e.value) toPoster(m)],
      ),
  ];
  final logos = <String>{
    league.logoUrl,
    for (final d in posterDays)
      for (final m in d.matches) ...[m.homeLogo, m.awayLogo],
    for (final b in byes) b.logo,
  }.where((u) => u.isNotEmpty).toList();

  // Haftanın bütün maçları bittiyse afiş "Maç Sonuçları" olarak çıkar.
  final results =
      matches.isNotEmpty &&
      matches.every((m) => m.status == MatchStatus.finished);
  final classic = FixturePoster(
    leagueName: league.name,
    leagueLogo: league.logoUrl,
    subtitle: subtitle,
    weekText: week == kMakeUpWeek
        ? makeUpTitle
        : results
        ? '$week. Hafta Maç Sonuçları'
        : '$week. Hafta Fikstürü',
    days: posterDays,
    byes: byes,
  );
  final fileName = week == kMakeUpWeek
      ? 'erteleme_maclari'
      : results
      ? 'mac_sonuclari_${week}_hafta'
      : 'fikstur_${week}_hafta';
  final template = await templateF;
  if (!context.mounted) return;
  if (designs || template != null) {
    final sponsors = await sponsorsF;
    var design = await designF;
    if (template != null) design = StandingsDesign.template;
    if (template == null && design == StandingsDesign.template) {
      design = StandingsDesign.cross;
    }
    final prefs = await prefsF;
    final shown = prefs.apply([
      if (template != null) StandingsDesign.template,
      if (designs) ...[
        StandingsDesign.classic,
        StandingsDesign.cross,
        StandingsDesign.pill,
      ] else
        StandingsDesign.classic,
    ], (d) => d.name);
    design = prefs.initial(shown, design, (d) => d.name);
    if (!context.mounted) return;
    // Yeni tasarımlarda gün başlığı "21 Kasım Cumartesi".
    String longDate(String? ymd) {
      final d = DateTime.tryParse((ymd ?? '').trim());
      return d == null ? '' : DateFormat('d MMMM EEEE', 'tr_TR').format(d);
    }

    final data = FixturePosterData(
      leagueName: league.name,
      leagueLogo: league.logoUrl,
      subtitle: [
        seasonName,
        groupName,
        week == kMakeUpWeek ? makeUpTitle : weekLabel(week),
      ].where((e) => e.trim().isNotEmpty).join(' · '),
      results: results,
      days: [
        for (final e in days.entries)
          PosterDay(
            dateText: withWeek(
              e.value.first,
              longDate(e.value.first.matchDate),
            ),
            pitchText: pitchNameById[e.value.first.pitchId ?? ''] ?? '',
            matches: [for (final m in e.value) toPoster(m)],
          ),
      ],
      byes: byes,
      primary: _hexColor(league.themePrimary),
      secondary: _hexColor(league.themeSecondary),
    );
    // Varsayılan: tüm sponsorlar işaretli.
    final pick = ValueNotifier(
      StandingsPick(design: design, selected: {for (final s in sponsors) s.id}),
    );
    try {
      await showPosterPreview(
        context: context,
        fileName: fileName,
        imageUrls: [
          ...logos,
          for (final s in sponsors)
            if (s.logoUrl.trim().isNotEmpty) s.logoUrl,
        ],
        leagueId: league.id,
        kind: results ? PosterKind.results : PosterKind.fixture,
        backgroundWatch: pick,
        backgroundActive: () => pick.value.design == StandingsDesign.classic,
        formats: const [PosterFormat.post, PosterFormat.story],
        controls: StandingsPosterControls(
          pick: pick,
          sponsors: sponsors,
          prefKey: StandingsPick.fixturePref,
          templateLabel: template?.name ?? '',
          designs: shown,
        ),
        poster: ValueListenableBuilder<StandingsPick>(
          valueListenable: pick,
          builder: (_, v, _) {
            final d = data.withSponsors(v.visible(sponsors));
            return switch (v.design) {
              StandingsDesign.classic => FixturePoster(
                leagueName: classic.leagueName,
                leagueLogo: classic.leagueLogo,
                subtitle: classic.subtitle,
                weekText: classic.weekText,
                days: classic.days,
                byes: classic.byes,
                sponsors: d.sponsors,
              ),
              StandingsDesign.template when template != null =>
                TemplateListPoster(template: template, data: d),
              StandingsDesign.cross ||
              StandingsDesign.template => FixtureCrossPoster(data: d),
              StandingsDesign.pill => FixturePillPoster(data: d),
            };
          },
        ),
      );
    } finally {
      pick.dispose();
    }
    return;
  }
  await showPosterPreview(
    context: context,
    fileName: fileName,
    imageUrls: logos,
    leagueId: league.id,
    kind: results ? PosterKind.results : PosterKind.fixture,
    formats: const [PosterFormat.post, PosterFormat.story],
    poster: classic,
  );
}
