import 'package:football_tournament/core/services/season_category.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_date_picker.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../tournament/models/league.dart';
import '../../tournament/models/league_extras.dart';
import 'poll.dart';
import 'poll_card.dart' show PollNewsCard, PollThumb, playPollClip;

/// Anket Oluştur / Düzenle. Tür seçilir (Maç, Takım, Oyuncu, Gol, Diğer),
/// kapsam hafta ya da sezon; seçenekler türün seçicisinden eklenir:
/// Takım → takım listesi, Oyuncu → takım › oyuncu, Gol → takım › oyuncu ›
/// gollerin listesi, Maç → hafta › maç, Diğer → serbest metin.
class PollEditorScreen extends StatefulWidget {
  const PollEditorScreen({
    super.key,
    this.leagueId,
    this.tournaments = const [],
    this.regionId,
    this.edit,
  });

  /// Açılışta seçili turnuva (panelden gelince).
  final String? leagueId;

  /// Seçilebilir turnuvalar (Haber Yönetimi'nden gelince).
  final List<League> tournaments;

  /// Açılışta seçili bölge.
  final String? regionId;

  /// Düzenlenen anket haberi.
  final NewsItem? edit;

  @override
  State<PollEditorScreen> createState() => _PollEditorScreenState();
}

/// Sezonun bir maçı.
class _PMatch {
  const _PMatch({
    required this.id,
    required this.week,
    required this.home,
    required this.away,
    required this.hs,
    required this.as,
    required this.region,
  });

  final String id;
  final int week;
  final String home;
  final String away;
  final int hs;
  final int as;
  final String region;
}

/// Sezonun bir takımı.
class _PTeam {
  const _PTeam(this.id, this.name, this.logo, this.color, this.region);

  final String id;
  final String name;
  final String logo;
  final String? color;
  final String region;

  String get short => shortTeamName(name);
}

/// Bir gol.
class _PGoal {
  const _PGoal({
    required this.id,
    required this.matchId,
    required this.teamId,
    required this.playerId,
    required this.minute,
    required this.added,
    this.clip,
  });

  final String id;
  final String matchId;
  final String teamId;
  final String playerId;
  final int minute;
  final int added;
  final Map<String, dynamic>? clip;

  String get label => minute <= 0
      ? 'Dakika yok'
      : added > 0
      ? "$minute+$added'"
      : "$minute'";

  bool get hasClip => (clip?['video_id'] ?? '').toString().isNotEmpty;
}

class _PPerson {
  const _PPerson(this.id, this.name, this.photo);

  final String id;
  final String name;
  final String photo;
}

/// Seçicilerin paylaştığı sezon verisi.
class _SeasonData {
  _SeasonData({
    required this.matches,
    required this.teams,
    required this.goals,
    required this.people,
  });

  final List<_PMatch> matches;
  final Map<String, _PTeam> teams;
  final List<_PGoal> goals;
  final Map<String, _PPerson> people;

  _PMatch? match(String id) => matches.where((m) => m.id == id).firstOrNull;
}

class _PollEditorScreenState extends State<PollEditorScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  String? _leagueId;
  String? _seasonId;
  Map<String, String> _regions = const {};
  bool _canAll = false;
  String? _regionId;
  _SeasonData? _data;
  bool _loading = true;

  PollType _type = PollType.goal;
  bool _season = false;
  int? _week;
  final _question = TextEditingController();
  final _questionFocus = FocusNode();
  bool _questionTouched = false;
  List<PollOption> _options = [];
  DateTime? _closes;
  bool _notify = true;
  bool _saving = false;

  /// Düzenlenen ankette oy var: seçenekler kilitli.
  bool _locked = false;

  bool get _editing => widget.edit != null;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      final d = PollData.fromJson(e.autoData!);
      _type = d.type;
      _season = d.season;
      _week = d.week;
      _question.text = d.question;
      _questionTouched = true;
      _options = [...d.options];
      _closes = d.closesAt;
      _notify = false;
      _regionId = e.regionId;
      _locked = PollTally(e.poll, d.options).total > 0;
      _leagueId = e.tournamentId;
    } else {
      _leagueId =
          widget.leagueId ??
          (widget.tournaments.length == 1 ? widget.tournaments.first.id : null);
      _regionId = widget.regionId;
    }
    if (_leagueId != null) {
      _load(_leagueId!);
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _question.dispose();
    _questionFocus.dispose();
    super.dispose();
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  // ---- Veri ----------------------------------------------------------------

  Future<void> _load(String leagueId) async {
    setState(() {
      _loading = true;
      _data = null;
    });
    try {
      String sid;
      if (widget.edit != null && widget.edit!.seasonId.isNotEmpty) {
        sid = widget.edit!.seasonId;
      } else {
        final seasons = await _sb
            .from('seasons')
            .select('id, is_active, start_date')
            .eq('league_id', leagueId)
            .isFilter('deleted_at', null)
            .order('start_date', ascending: false);
        if (seasons.isEmpty) {
          if (!mounted) return;
          setState(() => _loading = false);
          _snack('Bu turnuvanın sezonu yok.');
          return;
        }
        // Birden çok aktif sezon (yaş kategorisi): seçili kategori.
        sid = SeasonCategory.preferActive(leagueId, seasons)['id'].toString();
      }
      final (regions, groups, seasonTeams, matches) = await (
        _sb
            .from('season_regions')
            .select('id, name, sort_order')
            .eq('season_id', sid)
            .order('sort_order', ascending: true),
        _sb.from('groups').select('id, region_id').eq('season_id', sid),
        _sb
            .from('season_teams')
            .select('team_id, group_id, teams(id, name, logo_url, first_color)')
            .eq('season_id', sid),
        _sb
            .from('matches')
            .select(
              'id, week, group_id, home_team_id, away_team_id, home_score, away_score',
            )
            .eq('season_id', sid)
            .eq('status', 'finished')
            .isFilter('deleted_at', null),
      ).wait;
      final mids = [for (final m in matches) m['id'].toString()];
      final (goals, clips) = mids.isEmpty
          ? (const <Map<String, dynamic>>[], const <Map<String, dynamic>>[])
          : await (
              _sb
                  .from('match_events')
                  .select(
                    'id, match_id, team_id, player_id, minute, added_minute, is_own_goal',
                  )
                  .inFilter('match_id', mids)
                  .eq('event_type', 'goal'),
              _sb
                  .from('match_highlights')
                  .select(
                    'match_event_id, video_id, start_sec, end_sec, clip_url, story_url',
                  )
                  .inFilter('match_id', mids)
                  .eq('status', 'approved')
                  .not('match_event_id', 'is', null),
            ).wait;
      final scorerIds = {
        for (final g in goals)
          if (g['player_id'] != null && g['is_own_goal'] != true)
            g['player_id'].toString(),
      };
      final people = scorerIds.isEmpty
          ? const <Map<String, dynamic>>[]
          : await _sb
                .from('players')
                .select('id, name, surname, photo_url')
                .inFilter('id', scorerIds.toList());
      if (!mounted || _leagueId != leagueId) return;

      final regionOfGroup = {
        for (final g in groups)
          g['id'].toString(): (g['region_id'] ?? '').toString(),
      };
      final session = AppSession.of(context).value;
      final full = session.canManageLeague(leagueId);
      final mine = {for (final r in session.ownedRegions) r.id};
      final clipOf = {
        for (final c in clips)
          c['match_event_id'].toString(): <String, dynamic>{
            'video_id': c['video_id'],
            'start': c['start_sec'],
            'end': c['end_sec'],
            if ((c['clip_url'] ?? '').toString().isNotEmpty)
              'clip_url': c['clip_url'],
            if ((c['story_url'] ?? '').toString().isNotEmpty)
              'story_url': c['story_url'],
          },
      };
      setState(() {
        _seasonId = sid;
        _canAll = full;
        _regions = {
          for (final r in regions)
            if (full || mine.contains(r['id'].toString()))
              r['id'].toString(): (r['name'] ?? '').toString(),
        };
        if (!full && _regionId == null && _regions.isNotEmpty) {
          _regionId = _regions.keys.first;
        }
        if (_regionId != null && !_regions.containsKey(_regionId)) {
          _regionId = full ? null : _regions.keys.firstOrNull;
        }
        _data = _SeasonData(
          matches: [
            for (final m in matches)
              _PMatch(
                id: m['id'].toString(),
                week: (m['week'] as num?)?.toInt() ?? 0,
                home: m['home_team_id'].toString(),
                away: m['away_team_id'].toString(),
                hs: (m['home_score'] as num?)?.toInt() ?? 0,
                as: (m['away_score'] as num?)?.toInt() ?? 0,
                region: regionOfGroup[(m['group_id'] ?? '').toString()] ?? '',
              ),
          ],
          teams: {
            for (final st in seasonTeams)
              if (st['teams'] is Map)
                st['team_id'].toString(): _PTeam(
                  st['team_id'].toString(),
                  ((st['teams'] as Map)['name'] ?? '').toString(),
                  ((st['teams'] as Map)['logo_url'] ?? '').toString().trim(),
                  (st['teams'] as Map)['first_color']?.toString(),
                  regionOfGroup[(st['group_id'] ?? '').toString()] ?? '',
                ),
          },
          goals: [
            for (final g in goals)
              if (g['is_own_goal'] != true && g['player_id'] != null)
                _PGoal(
                  id: g['id'].toString(),
                  matchId: g['match_id'].toString(),
                  teamId: (g['team_id'] ?? '').toString(),
                  playerId: g['player_id'].toString(),
                  minute: (g['minute'] as num?)?.toInt() ?? 0,
                  added: (g['added_minute'] as num?)?.toInt() ?? 0,
                  clip: clipOf[g['id'].toString()],
                ),
          ],
          people: {
            for (final p in people)
              p['id'].toString(): _PPerson(
                p['id'].toString(),
                [
                  (p['name'] ?? '').toString().trim(),
                  (p['surname'] ?? '').toString().trim(),
                ].where((e) => e.isNotEmpty).join(' '),
                (p['photo_url'] ?? '').toString().trim(),
              ),
          },
        );
        final weeks = _weeks;
        if (_week == null || !weeks.contains(_week)) {
          if (!_editing) _week = weeks.isEmpty ? null : weeks.last;
        }
        _closes ??= _defaultClose();
        _syncQuestion();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _snack('Turnuva okunamadı: ${PollService.message(e)}');
    }
  }

  bool _inRegion(String region) => _regionId == null || region == _regionId;

  List<int> get _weeks => {
    for (final m in _data?.matches ?? const <_PMatch>[])
      if (m.week > 0 && _inRegion(m.region)) m.week,
  }.toList()..sort();

  List<_PTeam> get _teams => [
    for (final t in _data?.teams.values ?? const <_PTeam>[])
      if (_inRegion(t.region)) t,
  ]..sort((a, b) => a.short.toLowerCase().compareTo(b.short.toLowerCase()));

  /// Haftalık ankette pazar 23:59; sezonda bir hafta sonra.
  DateTime _defaultClose() {
    final now = DateTime.now();
    if (_season) {
      final d = now.add(const Duration(days: 7));
      return DateTime(d.year, d.month, d.day, 23, 59);
    }
    var days = DateTime.sunday - now.weekday;
    if (days <= 0) days += 7;
    final d = now.add(Duration(days: days));
    return DateTime(d.year, d.month, d.day, 23, 59);
  }

  void _syncQuestion() {
    if (_questionTouched) return;
    _question.text = _type.defaultQuestion(season: _season);
  }

  // ---- Seçimler ------------------------------------------------------------

  Future<void> _pickLeague() async {
    final l = await showAdminOptionPicker<League>(
      context: context,
      title: 'Turnuva',
      items: widget.tournaments,
      labelBuilder: (l) => l.name,
      selected: widget.tournaments.where((t) => t.id == _leagueId).firstOrNull,
    );
    if (l == null || l.id == _leagueId) return;
    setState(() {
      _leagueId = l.id;
      _regionId = null;
      _options = [];
      _week = null;
    });
    _load(l.id);
  }

  Future<void> _pickRegion() async {
    final items = <String?>[if (_canAll) null, ..._regions.keys];
    final r = await showAdminOptionPicker<String?>(
      context: context,
      title: 'Bölge',
      items: items,
      labelBuilder: (id) => id == null ? 'Tüm turnuva' : _regions[id] ?? '',
      selected: _regionId,
    );
    if (!mounted || r == _regionId) return;
    if (!items.contains(r)) return;
    setState(() {
      _regionId = r;
      final w = _weeks;
      if (_week != null && !w.contains(_week)) _week = w.lastOrNull;
    });
  }

  Future<void> _pickWeek() async {
    final w = await showAdminOptionPicker<int>(
      context: context,
      title: 'Hafta',
      items: _weeks.reversed.toList(),
      labelBuilder: (w) => '$w. Hafta',
      selected: _week,
      emptyText: 'Henüz oynanmış maç yok.',
    );
    if (w != null) setState(() => _week = w);
  }

  Future<void> _setType(PollType t) async {
    if (t == _type || _locked) return;
    if (_options.isNotEmpty) {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'Türü değiştir',
        message: 'Eklenen seçenekler silinir. Devam edilsin mi?',
        confirmLabel: 'DEĞİŞTİR',
        icon: Icons.swap_horiz_rounded,
      );
      if (!ok) return;
    }
    setState(() {
      _type = t;
      _options = [];
      _syncQuestion();
    });
  }

  void _setScope(bool season) {
    if (season == _season) return;
    setState(() {
      final wasDefault = _closes == null || _closes == _defaultClose();
      _season = season;
      if (wasDefault) _closes = _defaultClose();
      _syncQuestion();
    });
  }

  /// Kapanış günü: uygulamanın standart tarih penceresi (maç takvimindeki).
  Future<void> _pickCloseDate() async {
    final now = DateTime.now();
    final init = _closes ?? _defaultClose();
    final date = await showAppDatePicker(
      context: context,
      initialDate: init.isBefore(now) ? now : init,
      firstYear: now.year,
      lastYear: now.year + 1,
      title: 'Kapanış Tarihi',
    );
    if (date == null || !mounted) return;
    setState(
      () => _closes = DateTime(
        date.year,
        date.month,
        date.day,
        init.hour,
        init.minute,
      ),
    );
  }

  /// Kapanış saati: maç takvimindeki gibi SS:DD yazılır.
  Future<void> _pickCloseTime() async {
    final init = _closes ?? _defaultClose();
    final t = await showAppTimeInput(
      context: context,
      title: 'Kapanış Saati',
      initial: TimeOfDay.fromDateTime(init),
    );
    if (t == null || !mounted) return;
    setState(
      () =>
          _closes = DateTime(init.year, init.month, init.day, t.hour, t.minute),
    );
  }

  String get _closeDateLabel {
    final at = _closes;
    if (at == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    const days = [
      'Pazartesi',
      'Salı',
      'Çarşamba',
      'Perşembe',
      'Cuma',
      'Cumartesi',
      'Pazar',
    ];
    return '${two(at.day)}.${two(at.month)}.${at.year} · ${days[at.weekday - 1]}';
  }

  String get _closeTimeLabel {
    final at = _closes;
    if (at == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}';
  }

  Future<void> _addOption() async {
    if (_options.length >= 5) return;
    final d = _data;
    if (_type != PollType.other && d == null) return;
    PollOption? o;
    switch (_type) {
      case PollType.other:
        final t = await showAdminTextInputDialog(
          context: context,
          title: 'Seçenek ekle',
          icon: Icons.edit_note_rounded,
          label: 'Seçenek',
          fieldIcon: Icons.short_text_rounded,
          confirmLabel: 'EKLE',
          validator: (v) {
            final s = v.trim();
            if (s.isEmpty) return 'Seçenek boş olamaz.';
            if (s.length > 80) return 'En çok 80 karakter.';
            return null;
          },
        );
        if (t != null && t.trim().isNotEmpty) {
          o = PollOption(key: '', label: t.trim());
        }
      case PollType.team:
        final team = await _push<_PTeam>(
          _TeamPickPage(teams: _teams, taken: _takenIds),
        );
        if (team != null) {
          o = PollOption(
            key: '',
            label: team.short,
            logo: team.logo,
            color: team.color,
            teamId: team.id,
          );
        }
      case PollType.player:
        o = await _pickPlayer(goalsOnly: false);
      case PollType.goal:
        o = await _pickPlayer(goalsOnly: true);
      case PollType.match:
        final m = await _push<_PMatch>(
          _MatchPickPage(
            matches: [
              for (final m in d!.matches)
                if (_inRegion(m.region)) m,
            ],
            teams: d.teams,
            week: _season ? null : _week,
            taken: _takenIds,
          ),
        );
        if (m != null) {
          final h = d.teams[m.home], a = d.teams[m.away];
          o = PollOption(
            key: '',
            label: '${h?.short ?? '?'} ${m.hs}–${m.as} ${a?.short ?? '?'}',
            sub: '${m.week}. hafta',
            matchId: m.id,
            homeLogo: h?.logo ?? '',
            awayLogo: a?.logo ?? '',
          );
        }
    }
    if (o == null || !mounted) return;
    if (_takenIds.contains(o.refId)) {
      _snack('Bu seçenek zaten ekli.');
      return;
    }
    setState(() => _options = [..._options, o!]);
  }

  Set<String> get _takenIds => {for (final o in _options) o.refId};

  Future<T?> _push<T>(Widget page) =>
      Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => page));

  /// Takım › oyuncu (› gol). Geri gelince bir önceki adıma döner.
  Future<PollOption?> _pickPlayer({required bool goalsOnly}) async {
    final d = _data!;
    while (mounted) {
      final team = await _push<_PTeam>(
        _TeamPickPage(
          teams: _teams,
          taken: const {},
          step: goalsOnly ? 'Gol seç · 1/3' : 'Oyuncu seç · 1/2',
          goalCounts: goalsOnly ? _goalCounts(null) : null,
        ),
      );
      if (team == null || !mounted) return null;
      while (mounted) {
        final person = await _push<_PPerson>(
          _PlayerPickPage(
            team: team,
            seasonId: _seasonId!,
            goalsOnly: goalsOnly,
            goalCounts: _goalCounts(team.id),
            people: d.people,
            taken: goalsOnly ? const {} : _takenIds,
            step: goalsOnly ? 'Gol seç · 2/3' : 'Oyuncu seç · 2/2',
          ),
        );
        if (person == null || !mounted) break;
        if (!goalsOnly) {
          return PollOption(
            key: '',
            label: person.name,
            sub: team.short,
            photo: person.photo,
            logo: team.logo,
            color: team.color,
            teamId: team.id,
            playerId: person.id,
          );
        }
        final goals = [
          for (final g in d.goals)
            if (g.playerId == person.id &&
                g.teamId == team.id &&
                (_season || d.match(g.matchId)?.week == _week))
              g,
        ];
        final goal = await _push<_PGoal>(
          _GoalPickPage(
            person: person,
            team: team,
            goals: goals,
            data: d,
            week: _season ? null : _week,
            taken: _takenIds,
          ),
        );
        if (goal == null || !mounted) continue;
        final m = d.match(goal.matchId);
        final h = d.teams[m?.home], a = d.teams[m?.away];
        return PollOption(
          key: '',
          label: goal.minute > 0
              ? '${person.name} · ${goal.label}'
              : person.name,
          sub: m == null
              ? team.short
              : '${h?.short ?? '?'} ${m.hs}–${m.as} ${a?.short ?? '?'} · ${m.week}. hafta',
          photo: person.photo,
          logo: team.logo,
          color: team.color,
          teamId: team.id,
          playerId: person.id,
          matchId: goal.matchId,
          eventId: goal.id,
          clip: goal.clip,
        );
      }
    }
    return null;
  }

  /// Oyuncu (ya da [teamId] null ise takım) başına gol sayısı; haftalık
  /// ankette yalnız o haftanın golleri.
  Map<String, int> _goalCounts(String? teamId) {
    final out = <String, int>{};
    for (final g in _data?.goals ?? const <_PGoal>[]) {
      final m = _data!.match(g.matchId);
      if (m == null || !_inRegion(m.region)) continue;
      // Haftalık ankette yalnız o haftanın golleri.
      if (!_season && m.week != _week) continue;
      if (teamId == null) {
        out[g.teamId] = (out[g.teamId] ?? 0) + 1;
      } else if (g.teamId == teamId) {
        out[g.playerId] = (out[g.playerId] ?? 0) + 1;
      }
    }
    return out;
  }

  void _removeOption(int i) {
    if (_locked) return;
    setState(() => _options = [..._options]..removeAt(i));
  }

  // ---- Kaydet --------------------------------------------------------------

  Future<void> _save() async {
    // Düzenleme ekranı açıkken kapanmış olabilir; sunucu da reddeder.
    final edit = widget.edit;
    if (edit != null && !(PollData.of(edit)?.isOpen ?? false)) {
      _snack('Kapanmış anket düzenlenemez.');
      return;
    }
    final sid = _seasonId;
    if (sid == null) return;
    final q = _question.text.trim();
    if (q.length < 3) {
      _snack('Soruyu yaz.');
      return;
    }
    if (!_season && _week == null) {
      _snack('Hafta seç.');
      return;
    }
    if (_options.length < 2) {
      _snack('En az 2 seçenek ekle.');
      return;
    }
    final closes = _closes;
    if (closes == null ||
        (!_editing &&
            closes.isBefore(DateTime.now().add(const Duration(minutes: 10))))) {
      _snack('Kapanış en az 10 dakika sonra olmalı.');
      return;
    }
    final data = <String, dynamic>{
      'type': _type.key,
      'scope': _season ? 'season' : 'week',
      'week': _season ? null : _week,
      'question': q,
      'closes_at': closes.toUtc().toIso8601String(),
      'options': [
        for (var i = 0; i < _options.length; i++)
          _options[i].withKey('${i + 1}').toJson(),
      ],
    };
    // Önce kullanıcıların göreceği kart; yayın önizlemenin altındaki
    // düğmeyle.
    final go = await _preview(data);
    if (go != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await PollService.publish(
        seasonId: sid,
        regionId: _regionId,
        data: data,
        notify: !_editing && _notify,
        newsId: widget.edit?.id,
      );
      if (!mounted) return;
      _snack(_editing ? 'Anket güncellendi.' : 'Anket yayınlandı.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(PollService.message(e));
    }
  }

  /// Önizleme: anket kartı kullanıcıların göreceği gibi (oy verilmemiş
  /// hâli); altında YAYINLA / KAYDET. Yayınlanacaksa true.
  Future<bool?> _preview(Map<String, dynamic> data) {
    final league = widget.tournaments
        .where((t) => t.id == _leagueId)
        .firstOrNull;
    final e = widget.edit;
    final item = NewsItem(
      id: e?.id ?? 'preview',
      tournamentId: _leagueId ?? '',
      seasonId: _seasonId ?? '',
      regionId: _regionId,
      week: _season ? null : _week,
      content: data['question'].toString(),
      isPublished: true,
      createdAt: DateTime.now(),
      autoKind: 'poll',
      autoData: {
        ...data,
        'league_name': e?.autoData?['league_name'] ?? league?.name ?? '',
        'league_logo': e?.autoData?['league_logo'] ?? league?.logoUrl ?? '',
      },
      poll: e?.poll ?? const {},
    );
    return showAdminPopup<bool>(
      context: context,
      builder: (ctx) => AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(ctx),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AdminDialogHeader(
              icon: Icons.visibility_outlined,
              title: 'Önizleme',
              subtitle: 'Anket haberlerde böyle görünecek.',
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: PollNewsCard(item: item, preview: true),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: AdminPrimaryButton(
                label: _editing ? 'KAYDET' : 'YAYINLA',
                icon: Icons.how_to_vote_rounded,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Görünüm -------------------------------------------------------------

  Widget _chips<T>(
    List<T> values,
    T current,
    String Function(T) label,
    void Function(T) onTap, {
    bool enabled = true,
  }) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final v in values)
          ChoiceChip(
            label: Text(label(v)),
            selected: v == current,
            showCheckmark: false,
            onSelected: enabled ? (_) => onTap(v) : null,
            labelStyle: TextStyle(
              color: v == current ? kAdminOnAccent : Colors.white70,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
            selectedColor: kAdminAccent,
            backgroundColor: Colors.white.withValues(alpha: 0.06),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final league = widget.tournaments
        .where((t) => t.id == _leagueId)
        .firstOrNull;
    final addLabel = switch (_type) {
      PollType.goal => 'Gol seç (takım › oyuncu › gol)',
      PollType.player => 'Oyuncu seç (takım › oyuncu)',
      PollType.team => 'Takım seç',
      PollType.match => 'Maç seç',
      PollType.other => 'Seçenek yaz',
    };
    return AdminPageScaffold(
      title: _editing ? 'Anketi Düzenle' : 'Anket Oluştur',
      bottomBar: AdminPrimaryButton(
        label: _editing ? 'ÖNİZLE & KAYDET' : 'ÖNİZLE & YAYINLA',
        icon: Icons.visibility_outlined,
        busy: _saving,
        onPressed: _loading || _seasonId == null ? null : _save,
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: kAdminAccent))
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
              children: [
                if (widget.tournaments.length > 1 || _regions.isNotEmpty)
                  AdminFormSection(
                    title: 'Turnuva',
                    child: AdminFieldGroup(
                      children: [
                        if (widget.tournaments.length > 1)
                          AdminSelectRow(
                            icon: Icons.emoji_events_outlined,
                            label: 'Turnuva',
                            value: league?.name,
                            placeholder: 'Turnuva seç',
                            locked: _editing,
                            onTap: _pickLeague,
                          ),
                        if (_regions.isNotEmpty)
                          AdminSelectRow(
                            icon: Icons.map_outlined,
                            label: 'Bölge',
                            value: _regionId == null
                                ? 'Tüm turnuva'
                                : _regions[_regionId],
                            placeholder: 'Bölge seç',
                            locked: _locked,
                            onTap: _pickRegion,
                          ),
                      ],
                    ),
                  ),
                if (_leagueId == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Önce turnuva seç.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kAdminMuted),
                    ),
                  )
                else ...[
                  AdminFormSection(
                    title: 'Anket',
                    child: AdminFieldGroup(
                      children: [
                        AdminFieldRow(
                          icon: _type.icon,
                          label: 'Tür',
                          enabled: !_locked,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: _chips<PollType>(
                              PollType.values,
                              _type,
                              (t) => t.label,
                              _setType,
                              enabled: !_locked,
                            ),
                          ),
                        ),
                        AdminFieldRow(
                          icon: Icons.date_range_rounded,
                          label: 'Kapsam',
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: _chips<bool>(
                              const [false, true],
                              _season,
                              (s) => s ? 'Sezon geneli' : 'Hafta',
                              _setScope,
                            ),
                          ),
                        ),
                        if (!_season)
                          AdminSelectRow(
                            icon: Icons.calendar_view_week_rounded,
                            label: 'Hafta',
                            value: _week == null ? null : '$_week. Hafta',
                            placeholder: 'Hafta seç',
                            onTap: _pickWeek,
                          ),
                        AdminFieldRow(
                          icon: Icons.help_outline_rounded,
                          label: 'Soru',
                          onTap: () => _questionFocus.requestFocus(),
                          trailing: IconButton(
                            tooltip: 'Soruyu değiştir',
                            onPressed: () {
                              _questionFocus.requestFocus();
                              _question.selection = TextSelection.collapsed(
                                offset: _question.text.length,
                              );
                            },
                            icon: Icon(
                              Icons.edit_outlined,
                              color: kAdminAccent,
                              size: 20,
                            ),
                          ),
                          child: TextField(
                            controller: _question,
                            focusNode: _questionFocus,
                            maxLength: 140,
                            minLines: 1,
                            maxLines: 3,
                            onChanged: (_) => _questionTouched = true,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: adminInlineInputDecoration(
                              hint: 'Sorunu yaz',
                            ).copyWith(counterText: ''),
                          ),
                        ),
                      ],
                    ),
                  ),
                  AdminFormSection(
                    title: 'Seçenekler · ${_options.length}/5',
                    child: AdminFieldGroup(
                      children: [
                        for (var i = 0; i < _options.length; i++) _optionRow(i),
                        if (_options.length < 5 && !_locked)
                          AdminFieldRow(
                            icon: Icons.add_rounded,
                            label: _options.length < 2
                                ? 'En az 2 seçenek'
                                : 'En çok 5 seçenek',
                            onTap: _addOption,
                            trailing: const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white54,
                            ),
                            child: Text(
                              addLabel,
                              style: TextStyle(
                                color: kAdminAccent,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (_locked)
                          const AdminFieldRow(
                            icon: Icons.lock_outline_rounded,
                            label: 'Oy verilmiş anket',
                            child: Text(
                              'Seçenekler değiştirilemez; soru ve kapanış değişebilir.',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                      ],
                    ),
                  ),
                  AdminFormSection(
                    title: 'Ayarlar',
                    child: AdminFieldGroup(
                      children: [
                        AdminSelectRow(
                          icon: Icons.event_rounded,
                          label: 'Kapanış tarihi',
                          value: _closeDateLabel,
                          placeholder: 'Tarih seç',
                          onTap: _pickCloseDate,
                        ),
                        AdminSelectRow(
                          icon: Icons.schedule_rounded,
                          label: 'Kapanış saati',
                          value: _closeTimeLabel,
                          placeholder: 'Saat yaz',
                          onTap: _pickCloseTime,
                        ),
                        if (!_editing)
                          AdminFieldRow(
                            icon: Icons.notifications_active_outlined,
                            label: 'Bildirim',
                            onTap: () => setState(() => _notify = !_notify),
                            trailing: Switch(
                              value: _notify,
                              activeThumbColor: kAdminAccent,
                              onChanged: (v) => setState(() => _notify = v),
                            ),
                            child: const Text(
                              'Anket açılınca bildirim gönder',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _optionRow(int i) {
    final o = _options[i];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text(
              '${i + 1}',
              style: TextStyle(
                color: kAdminAccent,
                fontWeight: FontWeight.w900,
                fontSize: 16,
              ),
            ),
          ),
          GestureDetector(
            onTap: o.hasClip ? () => playPollClip(context, o) : null,
            child: PollThumb(option: o, type: _type, size: 38),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  o.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
                if (o.sub.isNotEmpty)
                  Text(
                    o.sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (!_locked)
            IconButton(
              tooltip: 'Kaldır',
              onPressed: () => _removeOption(i),
              icon: const Icon(Icons.close_rounded, color: Colors.white54),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Seçiciler
// ---------------------------------------------------------------------------

Widget _teamLogo(String url, double s) => url.isEmpty
    ? Icon(Icons.shield_rounded, color: kAdminMuted, size: s * 0.85)
    : WebSafeImage(url: url, width: s, height: s, fit: BoxFit.contain);

Widget _stepLabel(String step) => step.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 2),
        child: Text(
          step.trUpper,
          style: TextStyle(
            color: kAdminAccent,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
      );

/// Arama kutusu.
class _Search extends StatelessWidget {
  const _Search({required this.onChanged, this.hint = 'Ara'});

  final ValueChanged<String> onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    child: TextField(
      onChanged: onChanged,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38),
        prefixIcon: const Icon(Icons.search_rounded, color: Colors.white38),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.06),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    ),
  );
}

String _fold(String s) => s
    .toLowerCase()
    .replaceAll('ı', 'i')
    .replaceAll('İ', 'i')
    .replaceAll('ş', 's')
    .replaceAll('ğ', 'g')
    .replaceAll('ü', 'u')
    .replaceAll('ö', 'o')
    .replaceAll('ç', 'c');

class _TeamPickPage extends StatefulWidget {
  const _TeamPickPage({
    required this.teams,
    required this.taken,
    this.step = '',
    this.goalCounts,
  });

  final List<_PTeam> teams;
  final Set<String> taken;
  final String step;

  /// Gol anketinde takım başına gol; golü olmayan takım listelenmez.
  final Map<String, int>? goalCounts;

  @override
  State<_TeamPickPage> createState() => _TeamPickPageState();
}

class _TeamPickPageState extends State<_TeamPickPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final gc = widget.goalCounts;
    final list = [
      for (final t in widget.teams)
        if ((gc == null || (gc[t.id] ?? 0) > 0) &&
            (_q.isEmpty || _fold(t.name).contains(_fold(_q))))
          t,
    ];
    return AdminPageScaffold(
      title: 'Takım Seç',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _stepLabel(widget.step),
          _Search(hint: 'Takım ara', onChanged: (v) => setState(() => _q = v)),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Takım bulunamadı.',
                      style: TextStyle(color: kAdminMuted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final t = list[i];
                      final taken = widget.taken.contains(t.id);
                      return _PickTile(
                        leading: _teamLogo(t.logo, 34),
                        title: t.short,
                        subtitle: gc == null ? null : '${gc[t.id] ?? 0} gol',
                        taken: taken,
                        onTap: taken ? null : () => Navigator.pop(context, t),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PlayerPickPage extends StatefulWidget {
  const _PlayerPickPage({
    required this.team,
    required this.seasonId,
    required this.goalsOnly,
    required this.goalCounts,
    required this.people,
    required this.taken,
    required this.step,
  });

  final _PTeam team;
  final String seasonId;
  final bool goalsOnly;
  final Map<String, int> goalCounts;
  final Map<String, _PPerson> people;
  final Set<String> taken;
  final String step;

  @override
  State<_PlayerPickPage> createState() => _PlayerPickPageState();
}

class _PlayerPickPageState extends State<_PlayerPickPage> {
  String _q = '';
  List<_PPerson>? _roster;

  @override
  void initState() {
    super.initState();
    if (widget.goalsOnly) {
      _roster = [
        for (final id in widget.goalCounts.keys)
          if (widget.people[id] != null) widget.people[id]!,
      ];
    } else {
      _loadRoster();
    }
  }

  Future<void> _loadRoster() async {
    try {
      final rows = await Supabase.instance.client
          .from('season_team_players')
          .select('player_id, players(id, name, surname, photo_url)')
          .eq('season_id', widget.seasonId)
          .eq('team_id', widget.team.id)
          .eq('is_active', true);
      if (!mounted) return;
      setState(() {
        _roster = [
          for (final r in rows)
            if (r['players'] is Map)
              _PPerson(
                r['player_id'].toString(),
                [
                  ((r['players'] as Map)['name'] ?? '').toString().trim(),
                  ((r['players'] as Map)['surname'] ?? '').toString().trim(),
                ].where((e) => e.isNotEmpty).join(' '),
                ((r['players'] as Map)['photo_url'] ?? '').toString().trim(),
              ),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => _roster = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = widget.goalCounts;
    final list =
        [
          for (final p in _roster ?? const <_PPerson>[])
            if (_q.isEmpty || _fold(p.name).contains(_fold(_q))) p,
        ]..sort((a, b) {
          final c = (gc[b.id] ?? 0).compareTo(gc[a.id] ?? 0);
          return c != 0 ? c : a.name.compareTo(b.name);
        });
    return AdminPageScaffold(
      title: widget.team.short,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _stepLabel(widget.step),
          _Search(hint: 'Oyuncu ara', onChanged: (v) => setState(() => _q = v)),
          if (widget.goalsOnly)
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 4),
              child: Text(
                'Bu takımda golü olan oyuncular, gol sayısına göre.',
                style: TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
            ),
          Expanded(
            child: _roster == null
                ? Center(child: CircularProgressIndicator(color: kAdminAccent))
                : list.isEmpty
                ? const Center(
                    child: Text(
                      'Oyuncu bulunamadı.',
                      style: TextStyle(color: kAdminMuted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final taken = widget.taken.contains(p.id);
                      final n = gc[p.id] ?? 0;
                      return _PickTile(
                        leading: PollThumb(
                          option: PollOption(
                            key: '',
                            label: p.name,
                            photo: p.photo,
                            color: widget.team.color,
                          ),
                          type: PollType.player,
                          size: 38,
                        ),
                        title: p.name,
                        subtitle: n > 0 ? '$n gol' : null,
                        taken: taken,
                        onTap: taken ? null : () => Navigator.pop(context, p),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _GoalPickPage extends StatefulWidget {
  const _GoalPickPage({
    required this.person,
    required this.team,
    required this.goals,
    required this.data,
    required this.week,
    required this.taken,
  });

  final _PPerson person;
  final _PTeam team;
  final List<_PGoal> goals;
  final _SeasonData data;

  /// Haftalık ankette o hafta (filtre açık gelir).
  final int? week;
  final Set<String> taken;

  @override
  State<_GoalPickPage> createState() => _GoalPickPageState();
}

class _GoalPickPageState extends State<_GoalPickPage> {
  /// 0 bu hafta, 1 tüm sezon, 2 videolu.
  late int _filter = widget.week == null ? 1 : 0;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final all = [...widget.goals]
      ..sort((a, b) {
        final wa = d.match(a.matchId)?.week ?? 0;
        final wb = d.match(b.matchId)?.week ?? 0;
        final c = wb.compareTo(wa);
        return c != 0 ? c : a.minute.compareTo(b.minute);
      });
    final list = [
      for (final g in all)
        if (_filter == 1 ||
            (_filter == 0 && d.match(g.matchId)?.week == widget.week) ||
            (_filter == 2 && g.hasClip))
          g,
    ];
    // Haftalık ankette yalnız o haftanın golleri (sezon süzgeci yok).
    final filters = [
      if (widget.week != null)
        (0, '${widget.week}. hafta')
      else
        (1, 'Tüm sezon'),
      (2, 'Videolu'),
    ];
    return AdminPageScaffold(
      title: '${widget.person.name} · ${widget.goals.length} gol',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _stepLabel('Gol seç · 3/3'),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
            child: Wrap(
              spacing: 6,
              children: [
                for (final f in filters)
                  ChoiceChip(
                    label: Text(f.$2),
                    selected: _filter == f.$1,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = f.$1),
                    labelStyle: TextStyle(
                      color: _filter == f.$1 ? kAdminOnAccent : Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                    selectedColor: kAdminAccent,
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Bu süzgeçte gol yok.',
                        style: TextStyle(color: kAdminMuted),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final g = list[i];
                      final m = d.match(g.matchId);
                      final oppId = m == null
                          ? null
                          : (m.home == widget.team.id ? m.away : m.home);
                      final opp = d.teams[oppId]?.short ?? 'Rakip';
                      final taken = widget.taken.contains(g.id);
                      final opt = PollOption(
                        key: '',
                        label: widget.person.name,
                        clip: g.clip,
                      );
                      return _PickTile(
                        leading: SizedBox(
                          width: 52,
                          child: Text(
                            g.minute > 0 ? g.label : '–',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: kAdminAccent,
                              fontFamily: 'BarlowCondensed',
                              fontWeight: FontWeight.w800,
                              fontSize: 21,
                            ),
                          ),
                        ),
                        title: '$opp maçı',
                        subtitle: m == null
                            ? null
                            : '${m.week}. hafta · ${m.hs}–${m.as}',
                        taken: taken,
                        trailing: g.hasClip
                            ? IconButton(
                                tooltip: 'Golü izle',
                                onPressed: () => playPollClip(context, opt),
                                icon: Icon(
                                  Icons.play_circle_fill_rounded,
                                  color: kAdminAccent,
                                  size: 30,
                                ),
                              )
                            : const Padding(
                                padding: EdgeInsets.only(right: 10),
                                child: Text(
                                  'video yok',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                        onTap: taken ? null : () => Navigator.pop(context, g),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _MatchPickPage extends StatefulWidget {
  const _MatchPickPage({
    required this.matches,
    required this.teams,
    required this.week,
    required this.taken,
  });

  final List<_PMatch> matches;
  final Map<String, _PTeam> teams;
  final int? week;
  final Set<String> taken;

  @override
  State<_MatchPickPage> createState() => _MatchPickPageState();
}

class _MatchPickPageState extends State<_MatchPickPage> {
  late int? _week =
      widget.week ??
      (widget.matches.isEmpty
          ? null
          : widget.matches.map((m) => m.week).reduce((a, b) => a > b ? a : b));

  @override
  Widget build(BuildContext context) {
    final weeks = {for (final m in widget.matches) m.week}.toList()
      ..sort((a, b) => b.compareTo(a));
    final list = [
      for (final m in widget.matches)
        if (_week == null || m.week == _week) m,
    ];
    return AdminPageScaffold(
      title: 'Maç Seç',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Haftalık ankette hafta zaten seçili: sekme yok.
          if (widget.week == null)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                children: [
                  for (final w in weeks)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('$w. hafta'),
                        selected: _week == w,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _week = w),
                        labelStyle: TextStyle(
                          color: _week == w ? kAdminOnAccent : Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                        selectedColor: kAdminAccent,
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Oynanmış maç yok.',
                      style: TextStyle(color: kAdminMuted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final m = list[i];
                      final h = widget.teams[m.home], a = widget.teams[m.away];
                      final taken = widget.taken.contains(m.id);
                      return _PickTile(
                        leading: SizedBox(
                          width: 62,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _teamLogo(h?.logo ?? '', 28),
                              const SizedBox(width: 4),
                              _teamLogo(a?.logo ?? '', 28),
                            ],
                          ),
                        ),
                        title:
                            '${h?.short ?? '?'} ${m.hs}–${m.as} ${a?.short ?? '?'}',
                        subtitle: '${m.week}. hafta',
                        taken: taken,
                        onTap: taken ? null : () => Navigator.pop(context, m),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.taken,
    required this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool taken;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: taken ? 0.45 : 1,
      child: Material(
        color: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle != null || taken)
                        Text(
                          taken ? 'Zaten ekli' : subtitle!,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12.5,
                          ),
                        ),
                    ],
                  ),
                ),
                trailing ??
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white38,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
