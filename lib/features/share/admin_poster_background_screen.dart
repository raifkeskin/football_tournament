import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/services/image_upload_service.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_underline_tabs.dart';
import '../../core/widgets/picked_image.dart';
import '../../core/utils/string_utils.dart';
import '../team/utils/standings.dart';
import 'fixture_poster.dart';
import 'duo_lineup_poster.dart';
import 'kapisma/kapisma_posters.dart';
import 'kapisma/kapisma_service.dart';
import 'match_duo_posters.dart';
import 'match_player_poster.dart' as mp;
import 'match_poster_designs.dart';
import 'match_result_poster.dart';
import 'player_season_poster.dart';
import 'poster_v2_kit.dart';
import 'suspended_poster.dart';
import 'team_result_poster.dart';
import 'week_award_posters.dart';
import '../news/polls/poll.dart';
import '../news/week_awards.dart';
import '../news/widgets/week_awards_cards.dart' show WeekAwardCard;
import '../news/polls/poll_poster.dart';
import 'king_poster.dart';
import 'lineup_poster.dart';
import 'match_poster.dart';
import 'poster_background.dart';
import 'poster_look.dart';
import 'poster_design_prefs.dart';
import 'poster_share.dart';
import 'standings_poster.dart';
import 'standings_poster_designs.dart';

/// Afiş Yönetimi: turnuvanın afiş ailesi (Klasik, Hap, Çapraz, Dalga,
/// Forma, Bölme, Arena), her afiş türünde pencerede görünecek tasarımlar ve
/// varsayılan, altta seçili tasarımın büyük önizlemesi. Arka plan görseli
/// yalnız Klasik tasarımda seçilir (türe özel ya da ortak görsel). Önizleme
/// turnuvanın kendi takımlarıyla çizilir. Admin bütün turnuvaları, kurucu
/// başkan kendi turnuvalarını yönetir.
class AdminPosterBackgroundScreen extends StatefulWidget {
  const AdminPosterBackgroundScreen({super.key});

  @override
  State<AdminPosterBackgroundScreen> createState() =>
      _AdminPosterBackgroundScreenState();
}

/// Önizlemedeki takım.
typedef _Team = ({String name, String logo});

class _AdminPosterBackgroundScreenState
    extends State<AdminPosterBackgroundScreen> {
  SupabaseClient get _sb => Supabase.instance.client;
  final _uploader = SupabaseImageUploadService();

  List<LeagueChoice>? _leagues;
  String? _leagueId;

  /// Kayıtlı ortak görsel ('' = yok) ve türe özel görseller; null = okunuyor.
  String? _common;
  Map<String, String> _byKind = const {};

  /// Önizlemede kullanılan turnuva takımları ve grup adı.
  List<_Team> _teams = const [];
  String _groupName = '';
  String _seasonName = '';

  /// Afiş alt başlığı: "2026 Sezonu" (birden fazla grup varsa "· A Grubu").
  String get _subtitle =>
      [_seasonName, _groupName].where((e) => e.isNotEmpty).join(' · ');

  /// Klasik arka plan düzenlemesi: true = ortak görsel, false = seçili
  /// türün kendi görseli.
  bool _commonBg = false;

  /// Turnuvanın afiş ailesi (null: seçilmemiş).
  PosterFamily? _family;

  /// Seçili türün Klasik afişinin arka plan türü (görselsiz türde null).
  PosterKind? get _bgKind => switch (_cat) {
    PosterCategory.matchDay || PosterCategory.matchResult => PosterKind.match,
    PosterCategory.fixture => PosterKind.fixture,
    PosterCategory.results => PosterKind.results,
    PosterCategory.standings => PosterKind.standings,
    _ => null,
  };

  /// Düzenlenen görsel: null = ortak, aksi halde türün kendi görseli.
  PosterKind? get _kind => _commonBg ? null : _bgKind;

  /// Turnuvanın afiş tasarımı (null: yok, eski afişler) ve seçilebilir
  /// tasarımlar; renkler önizleme için.
  String? _templateKey;
  List<PosterTemplate> _templates = const [];
  Color? _primary;
  Color? _secondary;

  /// Kategori bazlı seçim (`leagues.poster_designs`) ve seçili kategori.
  Map<String, PosterCategoryPrefs> _cats = const {};
  PosterCategory _cat = PosterCategory.matchDay;

  /// Seçilmiş, henüz kaydedilmemiş görsel.
  XFile? _pending;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_leagues == null) _loadLeagues();
  }

  Future<void> _loadLeagues() async {
    final session = AppSession.of(context).value;
    try {
      final rows = await _sb
          .from('leagues')
          .select('id, name, logo_url, status')
          .order('name');
      final list = [
        for (final r in rows)
          if (r['status'] == 'active' &&
              (session.isAdmin ||
                  session.ownedLeagueIds.contains(r['id'].toString())))
            LeagueChoice(
              id: r['id'].toString(),
              name: (r['name'] ?? '').toString(),
              logoUrl: (r['logo_url'] ?? '').toString(),
            ),
      ];
      if (!mounted) return;
      final current = ActiveTournament.currentLeagueId.value;
      setState(() {
        _leagues = list;
        _leagueId = list.any((l) => l.id == current)
            ? current
            : (list.isEmpty ? null : list.first.id);
      });
      await _loadLeague();
    } catch (e) {
      if (mounted) {
        setState(() => _leagues = const []);
        _snack('Turnuvalar yüklenemedi: $e');
      }
    }
  }

  /// Turnuvanın kayıtlı görselleri ve önizleme için güncel sezonun takımları.
  Future<void> _loadLeague() async {
    final id = _leagueId;
    if (id == null) return;
    try {
      final templatesF = PosterTemplates.catalog(id);
      final (league, seasons) = await (
        _sb
            .from('leagues')
            .select(
              'poster_bg_url, poster_bgs, poster_template, poster_designs, '
              'theme_primary, theme_secondary',
            )
            .eq('id', id)
            .maybeSingle(),
        _sb
            .from('seasons')
            .select('id, name, is_default, start_date')
            .eq('league_id', id)
            .order('start_date', ascending: false),
      ).wait;
      final season =
          seasons.where((s) => s['is_default'] == true).firstOrNull ??
          seasons.firstOrNull;
      var teams = <_Team>[];
      var groupName = '';
      final groupNames = <String>{};
      if (season != null) {
        final rows = await _sb
            .from('season_teams')
            .select('teams(name, logo_url), groups(name)')
            .eq('season_id', season['id'].toString());
        for (final r in rows) {
          final t = r['teams'];
          if (t is! Map) continue;
          teams.add((
            name: (t['name'] ?? '').toString().trim(),
            logo: (t['logo_url'] ?? '').toString().trim(),
          ));
          final g = r['groups'];
          if (g is Map) {
            final n = (g['name'] ?? '').toString().trim();
            if (n.isNotEmpty) groupNames.add(n);
          }
        }
        // Tek grup varsa afişte grup adı yazmaz (gerçek afişlerle aynı).
        if (groupNames.length > 1) groupName = groupNames.first;
        // Logolu takımlar önce: önizleme gerçeğe yakın görünsün.
        teams.sort((a, b) {
          final la = a.logo.isEmpty ? 1 : 0, lb = b.logo.isEmpty ? 1 : 0;
          return la != lb ? la - lb : a.name.compareTo(b.name);
        });
      }
      final templates = await templatesF;
      if (!mounted || id != _leagueId) return;
      Color? hex(Object? v) {
        final s = (v ?? '').toString().trim();
        if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return null;
        return Color(int.parse('FF${s.substring(1)}', radix: 16));
      }

      setState(() {
        final key = (league?['poster_template'] ?? '').toString().trim();
        _templateKey = key.isEmpty ? null : key;
        _templates = templates;
        _cats = PosterDesignPrefs.parseAll(league?['poster_designs']);
        _family = PosterDesignPrefs.familyOf(league?['poster_designs']);
        _primary = hex(league?['theme_primary']);
        _secondary = hex(league?['theme_secondary']);
        _common = (league?['poster_bg_url'] ?? '').toString().trim();
        _byKind = PosterBackgrounds.parseKinds(league?['poster_bgs']);
        _teams = teams;
        _groupName = groupName;
        _seasonName = (season?['name'] ?? '').toString().trim();
      });
    } catch (e) {
      if (mounted) _snack('Afiş arka planı okunamadı: $e');
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickLeague() async {
    final leagues = _leagues ?? const <LeagueChoice>[];
    final picked = await showAdminOptionPicker<LeagueChoice>(
      context: context,
      title: 'Turnuva',
      items: leagues,
      labelBuilder: (l) => l.name,
      selected: leagues.where((l) => l.id == _leagueId).firstOrNull,
    );
    if (picked == null || picked.id == _leagueId) return;
    setState(() {
      _leagueId = picked.id;
      _common = null;
      _byKind = const {};
      _teams = const [];
      _pending = null;
      _templateKey = null;
      _templates = const [];
      _cats = const {};
      _family = null;
      _commonBg = false;
    });
    await _loadLeague();
  }

  Future<void> _pickImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() => _pending = picked);
  }

  /// Seçili sekmenin kendi kayıtlı görseli ('' = yok).
  String get _ownUrl {
    final k = _kind;
    return k == null ? (_common ?? '') : (_byKind[k.key] ?? '');
  }

  /// [url] seçili sekmeye yazılır (null: kaldırılır).
  Future<void> _write(String leagueId, String? url) async {
    final k = _kind;
    if (k == null) {
      await _sb
          .from('leagues')
          .update({'poster_bg_url': url})
          .eq('id', leagueId);
      _common = url ?? '';
    } else {
      final next = {..._byKind};
      if (url == null) {
        next.remove(k.key);
      } else {
        next[k.key] = url;
      }
      await _sb.from('leagues').update({'poster_bgs': next}).eq('id', leagueId);
      _byKind = next;
    }
    PosterBackgrounds.remember(
      leagueId,
      common: _common ?? '',
      byKind: _byKind,
    );
  }

  /// Yeni görseli yükler, sekmeye bağlar ve eskisini siler. Kayıt başarısız
  /// olursa yeni yüklenen dosya da silinir.
  Future<void> _save() async {
    final leagueId = _leagueId;
    final file = _pending;
    if (leagueId == null || file == null) return;
    setState(() => _busy = true);
    String? newUrl;
    final old = _ownUrl;
    try {
      newUrl = await _uploader.uploadImage(
        file,
        folder: MediaFolder.posters,
        subfolder: leagueId,
      );
      if (newUrl == null) throw Exception('Görsel yüklenemedi.');
      await _write(leagueId, newUrl);
      if (old.isNotEmpty && old != newUrl) {
        await _uploader.deleteImageByUrl(old);
      }
      if (!mounted) return;
      setState(() => _pending = null);
      _snack('Afiş arka planı kaydedildi.');
    } catch (e) {
      if (newUrl != null) await _uploader.deleteImageByUrl(newUrl);
      if (mounted) _snack('Kaydedilemedi: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final leagueId = _leagueId;
    final old = _ownUrl;
    if (leagueId == null || old.isEmpty) return;
    final k = _kind;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: k == null ? 'Ortak Arka Planı Kaldır' : 'Ortak Arka Plana Dön',
      message: k == null
          ? 'Görsel silinecek; özel görseli olmayan afişler varsayılan '
                'stadyum zeminiyle hazırlanacak.'
          : '${k.label} afişinin kendi görseli silinecek; afiş ortak arka '
                'planı kullanacak.',
      confirmLabel: k == null ? 'KALDIR' : 'ORTAĞA DÖN',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _write(leagueId, null);
      await _uploader.deleteImageByUrl(old);
      if (!mounted) return;
      setState(() {});
      _snack(
        k == null ? 'Ortak arka plan kaldırıldı.' : 'Ortak arka plana dönüldü.',
      );
    } catch (e) {
      if (mounted) _snack('Kaldırılamadı: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Önizleme: turnuvanın kendi takımlarıyla örnek afiş.
  // ---------------------------------------------------------------------------

  _Team _team(int i) {
    if (_teams.isEmpty) {
      return (name: i.isEven ? 'Ev Sahibi' : 'Deplasman', logo: '');
    }
    return _teams[i % _teams.length];
  }

  List<PosterMatch> _sampleMatches({required bool scores}) {
    const times = ['20.00', '21.15', '22.30', '23.45'];
    const sampleScores = ['3 - 1', '2 - 2', '0 - 1', '4 - 2'];
    final n = (_teams.length ~/ 2).clamp(1, 4);
    return [
      for (var i = 0; i < n; i++)
        PosterMatch(
          homeName: _team(i * 2).name,
          awayName: _team(i * 2 + 1).name,
          homeLogo: _team(i * 2).logo,
          awayLogo: _team(i * 2 + 1).logo,
          time: times[i],
          score: scores ? sampleScores[i] : null,
        ),
    ];
  }

  /// Örnek puanlı satır: önizlemede lider vurgusu ve sıralama görünsün.
  StandingEntry _sampleStanding(int i, int count) {
    final won = (3 - i * 4 ~/ count).clamp(0, 3);
    final drawn = i.isOdd && won < 3 ? 1 : 0;
    return StandingEntry(
        teamId: '$i',
        baseName: _team(i).name,
        logo: _team(i).logo,
      )
      ..played = 3
      ..won = won
      ..drawn = drawn
      ..lost = 3 - won - drawn
      ..goalsFor = 8 - i
      ..goalsAgainst = 2 + i
      ..points = won * 3 + drawn;
  }

  Widget _samplePoster(LeagueChoice? league, PosterKind kind) {
    final name = league?.name ?? '';
    final logo = league?.logoUrl ?? '';
    switch (kind) {
      case PosterKind.match:
        return MatchPoster(
          leagueName: name,
          leagueLogo: logo,
          groupName: _groupName,
          week: 1,
          homeName: _team(0).name,
          homeLogo: _team(0).logo,
          awayName: _team(1).name,
          awayLogo: _team(1).logo,
          pitchName: 'Saha',
          dayName: 'Cumartesi',
          dateText: '17.10.2026',
          timeText: '21:45',
        );
      case PosterKind.fixture:
      case PosterKind.results:
        final results = kind == PosterKind.results;
        final matches = _sampleMatches(scores: results);
        final half = (matches.length / 2).ceil();
        return FixturePoster(
          leagueName: name,
          leagueLogo: logo,
          subtitle: _subtitle,
          weekText: results ? '1. Hafta Maç Sonuçları' : '1. Hafta Fikstürü',
          days: [
            PosterDay(
              dateText: '17.10.2026 Cumartesi',
              pitchText: 'Saha',
              matches: matches.sublist(0, half),
            ),
            if (matches.length > half)
              PosterDay(
                dateText: '18.10.2026 Pazar',
                pitchText: 'Saha',
                matches: matches.sublist(half),
              ),
          ],
        );
      case PosterKind.standings:
        final count = _teams.isEmpty ? 2 : _teams.length.clamp(2, 12);
        return StandingsPoster(
          leagueName: name,
          leagueLogo: logo,
          subtitle: _subtitle,
          rows: [for (var i = 0; i < count; i++) _sampleStanding(i, count)],
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Turnuva tasarımı: galeri ve seçili tasarımın dört afişi.
  // ---------------------------------------------------------------------------

  MatchCrossData _sampleMatch(LeagueChoice? league, {required bool result}) =>
      MatchCrossData(
        leagueName: league?.name ?? '',
        leagueLogo: league?.logoUrl ?? '',
        subtitle: [
          _seasonName,
          '1. Hafta',
        ].where((e) => e.isNotEmpty).join(' · '),
        dateText: '17 Ekim Cumartesi',
        pitchText: 'Saha',
        home: PosterTeam(name: _team(0).name, logo: _team(0).logo),
        away: PosterTeam(name: _team(1).name, logo: _team(1).logo),
        time: '21.45',
        score: result ? '3 - 2' : null,
        homeScore: result ? 3 : null,
        awayScore: result ? 2 : null,
        homeScorers: result
            ? const [
                (name: 'Oyuncu A', detail: "12' 40'"),
                (name: 'Oyuncu B', detail: "33'"),
              ]
            : const [],
        awayScorers: result
            ? const [
                (name: 'Oyuncu C', detail: "21'"),
                (name: 'Oyuncu D', detail: "38'"),
              ]
            : const [],
        primary: _primary,
        secondary: _secondary,
        week: 1,
      );

  FixturePosterData _sampleList(LeagueChoice? league, {required bool results}) {
    final matches = _sampleMatches(scores: results);
    return FixturePosterData(
      leagueName: league?.name ?? '',
      leagueLogo: league?.logoUrl ?? '',
      subtitle: [
        _seasonName,
        '1. Hafta',
      ].where((e) => e.isNotEmpty).join(' · '),
      results: results,
      days: [
        PosterDay(
          dateText: '17 Ekim Cumartesi',
          pitchText: 'Saha',
          matches: matches,
        ),
      ],
      primary: _primary,
      secondary: _secondary,
    );
  }

  // ---------------------------------------------------------------------------
  // Kategori bazlı tasarım seçimi: her kategoride pencerede görünecek
  // tasarımlar (onay), varsayılan (yıldız) ve kategorinin turnuva tasarımı.
  // ---------------------------------------------------------------------------

  /// Kategorinin kodla çizilen tasarımları: (anahtar, ad). Anahtarlar
  /// pencerelerdeki tasarım adlarıyla aynı.
  static List<(String, String)> _coded(PosterCategory c) => switch (c) {
    PosterCategory.matchDay => const [
      ('classic', 'Klasik'),
      ('cross', 'Çapraz'),
      ('jerseys', 'Formalar'),
      ('team', 'Takım'),
      ('managers', 'Sorumlular'),
      ('stack', 'Üst / Alt'),
      ('split', 'Çapraz Bölünme'),
      ('devRandevu', 'Dev Randevu'),
    ],
    PosterCategory.matchResult => const [
      ('classic', 'Klasik'),
      ('cross', 'Çapraz'),
      ('band', 'Skor Şeridi'),
      ('panel', 'Yan Panel'),
      ('bug', 'Skor Rozeti'),
    ],
    PosterCategory.fixture ||
    PosterCategory.results ||
    PosterCategory.standings => const [
      ('classic', 'Klasik'),
      ('cross', 'Çapraz'),
      ('pill', 'Hap'),
    ],
    PosterCategory.king => const [('leader', 'Lider'), ('strips', 'Şerit')],
    PosterCategory.teamResult => const [
      ('band', 'Yayın Bandı'),
      ('colors', 'Takım Renkleri'),
    ],
    PosterCategory.lineup => const [
      ('duoList', 'İki Takım · Liste'),
      ('duoPitch', 'İki Takım · Saha'),
      ('list', 'Esame (Tek Takım)'),
      ('pitch', 'Diziliş (Tek Takım)'),
    ],
    PosterCategory.motm => const [('classic', 'Klasik')],
    PosterCategory.playerSeason => const [('classic', 'Klasik')],
    PosterCategory.suspended => const [
      ('photo', 'Fotoğraflı'),
      ('plain', 'Fotoğrafsız'),
    ],
    PosterCategory.poll => const [
      ('winner', 'Kazanan'),
      ('podium', 'Podyum'),
      ('table', 'Tablo'),
    ],
    PosterCategory.weekAwards => [
      for (final d in WeekAwardDesign.values) (d.name, d.label),
    ],
    PosterCategory.playoff => const [('classic', 'Klasik')],
  };

  PosterCategoryPrefs get _prefs =>
      _cats[_cat.key] ?? PosterCategoryPrefs.empty;

  /// Kategoride kullanılan turnuva tasarımı: kategoride seçilen, yoksa genel.
  String? get _catTpl => _prefs.tpl ?? _templateKey;

  Future<void> _saveCat(PosterCategoryPrefs next) async {
    final leagueId = _leagueId;
    if (leagueId == null) return;
    final old = _cats;
    setState(() {
      _cats = {..._cats, _cat.key: next};
      _busy = true;
    });
    try {
      await PosterDesignPrefs.save(leagueId, _cats, family: _family);
    } catch (e) {
      if (mounted) {
        setState(() => _cats = old);
        _snack('Kaydedilemedi: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Tasarımı açar / kapatır. [tpl]: turnuva tasarımı karosu (anahtar
  /// `template`, kategoride tek turnuva tasarımı olur).
  void _toggle(String key, {String? tpl}) {
    final p = _prefs;
    final isOn = p.on.contains(key) && (tpl == null || _catTpl == tpl);
    var on = [...p.on];
    var def = p.def;
    var nextTpl = p.tpl;
    if (isOn) {
      on.remove(key);
      if (def == key) def = on.isEmpty ? null : on.first;
      if (tpl != null) nextTpl = null;
    } else {
      if (!on.contains(key)) on.add(key);
      if (tpl != null) nextTpl = tpl;
      if (on.length == 1) def = key;
    }
    _saveCat(PosterCategoryPrefs(on: on, def: def, tpl: nextTpl));
  }

  void _makeDefault(String key, {String? tpl}) {
    final p = _prefs;
    final on = [...p.on];
    if (!on.contains(key)) on.add(key);
    _saveCat(PosterCategoryPrefs(on: on, def: key, tpl: tpl ?? p.tpl));
  }

  StandingsPosterData _sampleStandings(LeagueChoice? league) {
    final count = _teams.isEmpty ? 6 : _teams.length.clamp(2, 10);
    return StandingsPosterData(
      leagueName: league?.name ?? '',
      leagueLogo: league?.logoUrl ?? '',
      subtitle: [
        _seasonName,
        '4. Hafta',
      ].where((e) => e.isNotEmpty).join(' · '),
      rows: [for (var i = 0; i < count; i++) _sampleStanding(i, count)],
      primary: _primary,
      secondary: _secondary,
    );
  }

  KingPosterData _sampleKing(LeagueChoice? league) => KingPosterData(
    title: 'Gol Krallığı',
    unit: 'Gol',
    leagueName: league?.name ?? '',
    leagueLogo: league?.logoUrl ?? '',
    subtitle: _seasonName,
    rows: [
      for (var i = 0; i < 5; i++)
        KingRow(
          rank: i + 1,
          name: 'Oyuncu ${String.fromCharCode(65 + i)}',
          team: _team(i).name,
          teamLogo: _team(i).logo,
          photoUrl: '',
          value: 9 - i * 2,
        ),
    ],
  );

  // Örnek veriler: önizleme karoları turnuvanın kendi takımlarıyla.

  /// Fotoğraflı tasarımların boş fotoğraf seçimi ve Dev Randevu örneği
  /// (karolar her çizimde yeniden kurmasın diye bir kez).
  late final DuoPhotos _noPhotos = DuoPhotos(
    homeChoices: const [],
    awayChoices: const [],
  );
  late final KapismaPick _kapPick = KapismaPick(
    const KapismaData(matchId: '', canMake: false, home: [], away: []),
  );

  @override
  void dispose() {
    _noPhotos.dispose();
    _kapPick.dispose();
    super.dispose();
  }

  MatchPosterInfo _sampleInfo(LeagueChoice? league) {
    PosterSide side(int i) => PosterSide.of(
      id: '$i',
      name: _team(i).name,
      logo: _team(i).logo,
      firstHex: i.isEven ? '#0B5D1E' : '#B91C1C',
      secondHex: '#FFFFFF',
    );
    return MatchPosterInfo(
      leagueName: league?.name ?? '',
      leagueLogo: league?.logoUrl ?? '',
      week: 1,
      home: side(0),
      away: side(1),
      pitchName: 'Saha',
      dayName: 'Cumartesi',
      dateText: '17.10.2026',
      timeText: '21:45',
      longDateText: '17 Ekim Cumartesi',
      homeManager: const PosterManager(name: 'Takım Sorumlusu', photo: ''),
      awayManager: const PosterManager(name: 'Takım Sorumlusu', photo: ''),
    );
  }

  TeamResultPosterData _sampleTeamResult(LeagueChoice? league) =>
      TeamResultPosterData(
        leagueName: league?.name ?? '',
        leagueLogo: league?.logoUrl ?? '',
        week: 4,
        teamName: _team(0).name,
        teamLogo: _team(0).logo,
        teamColor: _primary ?? const Color(0xFF0B5D1E),
        homeName: _team(0).name,
        homeLogo: _team(0).logo,
        awayName: _team(1).name,
        awayLogo: _team(1).logo,
        homeScore: 3,
        awayScore: 1,
        mineHome: true,
        scorers: "Oyuncu A 12' 40' · Oyuncu B 33'",
        motm: 'Oyuncu A',
        rank: 2,
        played: 4,
        won: 3,
        drawn: 0,
        lost: 1,
        goalDiff: 5,
        points: 9,
        goalsFor: 10,
        form: const ['G', 'G', 'M', 'G'],
        next: '',
      );

  mp.MatchPosterData _sampleMotm(LeagueChoice? league) => mp.MatchPosterData(
    firstName: 'OYUNCU',
    lastName: 'ÖRNEK',
    number: '10',
    leagueName: league?.name ?? '',
    leagueLogo: league?.logoUrl ?? '',
    week: 4,
    home: mp.PosterTeam(
      name: _team(0).name.trUpper,
      logo: _team(0).logo,
      score: 3,
      own: true,
    ),
    away: mp.PosterTeam(
      name: _team(1).name.trUpper,
      logo: _team(1).logo,
      score: 1,
      own: false,
    ),
    teamName: _team(0).name.trUpper,
    teamLogo: _team(0).logo,
    pitch: 'SAHA',
    contributions: const [
      mp.PosterContribution(count: 2, assist: false, minutes: "12' 40'"),
      mp.PosterContribution(count: 1, assist: true, minutes: "33'"),
    ],
    season: const [('5', 'GOL'), ('3', 'ASİST')],
    palette: PosterPalette.fromColors(_primary, _secondary),
  );

  PlayerPosterData _sampleSeason(LeagueChoice? league) => PlayerPosterData(
    name: 'Oyuncu Örnek',
    number: '10',
    teamName: _team(0).name,
    teamLogo: _team(0).logo,
    teamColor: _primary ?? const Color(0xFF0B5D1E),
    leagueName: league?.name ?? '',
    leagueLogo: league?.logoUrl ?? '',
    matches: 9,
    goals: 7,
    assists: 4,
    motm: 2,
    awards: const [],
    palette: PosterPalette.fromColors(_primary, _secondary),
    seasonYear: '${DateTime.now().year}',
  );

  SuspendedPosterData _sampleSuspended(LeagueChoice? league, bool photo) =>
      SuspendedPosterData(
        leagueName: league?.name ?? '',
        leagueLogo: league?.logoUrl ?? '',
        withPhoto: photo,
        subtitle: _seasonName,
        rows: [
          for (var i = 0; i < 3; i++)
            SuspendedPosterRow(
              name: 'Oyuncu ${String.fromCharCode(65 + i)}',
              team: _team(i).name,
              teamLogo: _team(i).logo,
              reason: i == 0 ? 'Kırmızı kart' : 'Sarı kart cezası',
              remaining: i == 0 ? 2 : 1,
              total: i == 0 ? 2 : 1,
              photoUrl: '',
            ),
        ],
      );

  (PollData, PollTally) _samplePoll(LeagueChoice? league) {
    final data = PollData(
      type: PollType.team,
      season: false,
      week: 4,
      question: 'Haftanın takımı hangisi?',
      closesAt: null,
      leagueName: league?.name ?? '',
      leagueLogo: league?.logoUrl ?? '',
      options: [
        for (var i = 0; i < 4; i++)
          PollOption(key: '$i', label: _team(i).name, logo: _team(i).logo),
      ],
    );
    return (
      data,
      PollTally({'0': 48, '1': 27, '2': 15, '3': 10}, data.options),
    );
  }

  /// Genel türlerin turnuva tasarımı örneği.
  TemplateData? _sampleTemplateData(LeagueChoice? league, PosterCategory cat) {
    final name = league?.name ?? '';
    final logo = league?.logoUrl ?? '';
    switch (cat) {
      case PosterCategory.teamResult:
        return teamResultTemplateData(_sampleTeamResult(league));
      case PosterCategory.motm:
        return mp.matchPlayerTemplateData(_sampleMotm(league));
      case PosterCategory.playerSeason:
        return TemplateData(
          leagueName: name,
          leagueLogo: logo,
          title: 'SEZON KARNESİ',
          player: TplPlayer(
            name: 'Oyuncu Örnek',
            number: '10',
            team: _team(0).name,
            teamLogo: _team(0).logo,
          ),
          stats: const [('9', 'Maç'), ('7', 'Gol'), ('4', 'Asist')],
        );
      case PosterCategory.suspended:
        return TemplateData(
          leagueName: name,
          leagueLogo: logo,
          title: 'CEZALILAR',
          subtitle: _seasonName,
          rows: [
            for (var i = 0; i < 3; i++)
              TplRow(
                title: 'Oyuncu ${String.fromCharCode(65 + i)}',
                sub: '${_team(i).name} · Kırmızı kart',
                value: '${i == 0 ? 2 : 1} MAÇ',
                image: _team(i).logo,
              ),
          ],
        );
      case PosterCategory.poll:
        const pct = [48, 27, 15, 10];
        return TemplateData(
          leagueName: name,
          leagueLogo: logo,
          title: 'HAFTANIN TAKIMI',
          subtitle: '4. HAFTA · Haftanın takımı hangisi?',
          rows: [
            for (var i = 0; i < 4; i++)
              TplRow(
                mark: '${i + 1}',
                title: _team(i).name,
                value: '%${pct[i]}',
                image: _team(i).logo,
                share: pct[i] / 100,
              ),
          ],
        );
      case PosterCategory.lineup:
        List<TplRow> rows(int seed) => [
          for (var i = 0; i < 7; i++)
            TplRow(mark: '${i + 1 + seed}', title: 'Oyuncu ${i + 1}'),
        ];
        return TemplateData(
          leagueName: name,
          leagueLogo: logo,
          title: 'MAÇ KADROLARI',
          subtitle: [
            _seasonName,
            '1. Hafta',
          ].where((e) => e.isNotEmpty).join(' · '),
          match: _sampleMatch(league, result: false),
          rows: rows(0),
          rowsAway: rows(10),
        );
      case PosterCategory.playoff:
        PosterTieSide side(int i, {bool win = false}) =>
            PosterTieSide(name: _team(i).name, logo: _team(i).logo, win: win);
        return TemplateData(
          leagueName: name,
          leagueLogo: logo,
          title: 'ŞAMPİYONLUK KUPASI',
          subtitle: [
            _seasonName,
            'Play-Off',
          ].where((e) => e.isNotEmpty).join(' · '),
          bracket: PosterBracket(
            cupName: 'Şampiyonluk Kupası',
            columns: const ['YARI FİNAL', 'FİNAL'],
            third: '3.LÜK MAÇI · YARI FİNAL MAĞLUPLARI',
            ties: [
              PosterTie(
                col: 0,
                y: 0,
                home: side(0, win: true),
                away: side(3),
                foot: '2 – 1',
                footOk: true,
              ),
              PosterTie(
                col: 0,
                y: 1,
                home: side(1),
                away: side(2),
                foot: 'TARİH BEKLENİYOR',
              ),
              PosterTie(
                col: 1,
                y: 0.5,
                home: side(0),
                away: const PosterTieSide(hint: 'Yarı Final 2 galibi'),
                foot: 'TARİH BEKLENİYOR',
                from: const [0, 1],
              ),
            ],
          ),
        );
      default:
        return null;
    }
  }

  /// Karo önizlemesi; çizilemeyen tasarımda null.
  /// Seçili ailenin görünüşü: kodla çizilen bütün tasarımlar önizlemede
  /// ailenin yazı tipi, renkleri ve süsüyle (uygulamadaki gibi).
  PosterLook? get _look {
    final f = _family;
    if (f == null) return null;
    final k = f.templateKey;
    return posterLookFor(
      f,
      template: k == null
          ? null
          : _templates.where((t) => t.key == k).firstOrNull,
      primary: _primary,
      secondary: _secondary,
    );
  }

  Widget? _codedThumb(LeagueChoice? league, String key, PosterCategory cat) {
    final w = _codedThumb0(league, key, cat);
    final l = _look;
    return w == null || l == null ? w : PosterLookScope(look: l, child: w);
  }

  Widget? _codedThumb0(LeagueChoice? league, String key, PosterCategory cat) {
    final result = cat == PosterCategory.matchResult;
    switch (cat) {
      case PosterCategory.matchDay:
      case PosterCategory.matchResult:
        final m = _sampleMatch(league, result: result);
        final info = _sampleInfo(league);
        return switch (key) {
          'classic' when !result => _samplePoster(league, PosterKind.match),
          'classic' => MatchResultPoster(
            leagueName: m.leagueName,
            leagueLogo: m.leagueLogo,
            subtitle: _subtitle,
            week: 1,
            homeName: _team(0).name,
            homeLogo: _team(0).logo,
            awayName: _team(1).name,
            awayLogo: _team(1).logo,
            homeScore: 3,
            awayScore: 2,
            homeScorers: m.homeScorers,
            awayScorers: m.awayScorers,
          ),
          'cross' => MatchCrossPoster(data: m),
          'jerseys' => JerseysPoster(info: info),
          'team' => TeamDayPoster(
            info: info,
            homeSide: true,
            slogan: 'SAHADAYIZ',
          ),
          'managers' => ManagersPoster(info: info),
          'stack' => DuoStackPoster(info: info, photos: _noPhotos),
          'split' => DuoSplitPoster(info: info, photos: _noPhotos),
          'devRandevu' => DevRandevuPoster(info: info, pick: _kapPick),
          'band' => PhotoBandPoster(
            data: m,
            photo: null,
            frame: const PhotoFrame(),
          ),
          'panel' => PhotoPanelPoster(
            data: m,
            photo: null,
            frame: const PhotoFrame(),
          ),
          'bug' => PhotoBugPoster(
            data: m,
            photo: null,
            frame: const PhotoFrame(),
          ),
          _ => null,
        };
      case PosterCategory.fixture:
      case PosterCategory.results:
        final results = cat == PosterCategory.results;
        final d = _sampleList(league, results: results);
        return switch (key) {
          'classic' => _samplePoster(
            league,
            results ? PosterKind.results : PosterKind.fixture,
          ),
          'cross' => FixtureCrossPoster(data: d),
          'pill' => FixturePillPoster(data: d),
          _ => null,
        };
      case PosterCategory.standings:
        final d = _sampleStandings(league);
        return switch (key) {
          'classic' => _samplePoster(league, PosterKind.standings),
          'cross' => StandingsCrossPoster(data: d),
          'pill' => StandingsPillPoster(data: d),
          _ => null,
        };
      case PosterCategory.king:
        final d = _sampleKing(league);
        return key == 'strips'
            ? KingStripPoster(data: d)
            : KingPhotoPoster(data: d);
      case PosterCategory.teamResult:
        return TeamResultPoster(
          data: _sampleTeamResult(league),
          design:
              TeamPosterDesign.values.where((e) => e.name == key).firstOrNull ??
              TeamPosterDesign.band,
        );
      case PosterCategory.motm:
        return mp.MatchPlayerPoster(data: _sampleMotm(league));
      case PosterCategory.playerSeason:
        return PlayerSeasonPoster(data: _sampleSeason(league));
      case PosterCategory.suspended:
        return SuspendedPoster(data: _sampleSuspended(league, key != 'plain'));
      case PosterCategory.poll:
        final (data, tally) = _samplePoll(league);
        return PollPoster(
          data: data,
          tally: tally,
          design:
              PollPosterDesign.values.where((e) => e.name == key).firstOrNull ??
              PollPosterDesign.table,
        );
      case PosterCategory.weekAwards:
        final design = WeekAwardDesign.of(key) ?? WeekAwardDesign.card;
        if (design == WeekAwardDesign.card) {
          return WeekAwardCard(
            award: WeekAward(
              kind: AwardKind.player,
              team: AwardTeam(id: '', name: _team(0).name, logo: _team(0).logo),
              person: const AwardPerson(id: '', name: 'Oyuncu Örnek'),
            ),
            league: league?.name ?? '',
            leagueLogo: league?.logoUrl ?? '',
            week: 4,
            showRatings: false,
          );
        }
        return WeekAwardPoster(
          look: WeekAwardLook(
            design: design,
            primary: _primary,
            secondary: _secondary,
            background: _common ?? '',
          ),
          data: WeekAwardPosterData(
            title: 'OYUNCUSU',
            name: 'Oyuncu Örnek',
            teamName: _team(0).name,
            teamLogo: _team(0).logo,
            leagueName: league?.name ?? '',
            leagueLogo: league?.logoUrl ?? '',
            week: 4,
          ),
        );
      case PosterCategory.playoff:
        final d = _sampleTemplateData(league, cat);
        return d == null
            ? null
            : PlayoffPosterFrame(child: PlayoffClassicPoster(data: d));
      case PosterCategory.lineup:
        final duo = sampleDuoLineup(
          leagueName: league?.name ?? '',
          leagueLogo: league?.logoUrl ?? '',
          seasonName: _seasonName,
        );
        return switch (key) {
          'duoList' => DuoMirrorPoster(data: duo),
          'duoPitch' => DuoPitchPoster(data: duo),
          'list' => LineupListPoster(data: duo.home),
          'pitch' => LineupPitchPoster(data: duo.home),
          _ => null,
        };
    }
  }

  Widget _tplThumb(
    LeagueChoice? league,
    PosterTemplate t,
    PosterCategory cat,
  ) => switch (cat) {
    PosterCategory.matchDay => TemplateMatchPoster(
      template: t,
      data: _sampleMatch(league, result: false),
    ),
    PosterCategory.matchResult => TemplateMatchPoster(
      template: t,
      data: _sampleMatch(league, result: true),
    ),
    PosterCategory.fixture || PosterCategory.results => TemplateListPoster(
      template: t,
      data: _sampleList(league, results: cat == PosterCategory.results),
    ),
    PosterCategory.standings => TemplateStandingsPoster(
      template: t,
      data: _sampleStandings(league),
    ),
    PosterCategory.king => TemplateKingPoster(
      template: t,
      data: _sampleKing(league),
      primary: _primary,
      secondary: _secondary,
    ),
    _ => TemplatePoster(
      template: t,
      layout: cat.layout ?? '',
      data:
          _sampleTemplateData(league, cat) ??
          TemplateData(
            leagueName: league?.name ?? '',
            leagueLogo: league?.logoUrl ?? '',
            title: cat.label.trUpper,
          ),
    ),
  };

  Widget _designTile({
    required String label,
    required bool on,
    required bool dim,
    required bool isDefault,
    required Widget? poster,
    required VoidCallback onToggle,
    required VoidCallback onStar,
    String tag = '',
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final size = PosterFormat.post.size;
        final h = w * size.height / size.width;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Opacity(
              opacity: dim ? 0.45 : 1,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _busy ? null : onToggle,
                child: Container(
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: on
                          ? kAdminAccent
                          : Colors.white.withValues(alpha: 0.12),
                      width: on ? 2.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (poster != null)
                          FittedBox(
                            child: SizedBox.fromSize(
                              size: size,
                              child: PosterOptions(
                                style: const PosterStyle(
                                  format: PosterFormat.post,
                                ),
                                child: poster,
                              ),
                            ),
                          )
                        else
                          ColoredBox(
                            color: Colors.white.withValues(alpha: 0.05),
                            child: const Icon(
                              Icons.image_outlined,
                              color: kAdminMuted,
                              size: 28,
                            ),
                          ),
                        Positioned(
                          left: 5,
                          top: 5,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: on
                                  ? kAdminAccent
                                  : Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: on
                                    ? kAdminAccent
                                    : Colors.white.withValues(alpha: 0.6),
                                width: 1.5,
                              ),
                            ),
                            child: on
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                        if (tag.isNotEmpty)
                          Positioned(
                            right: 5,
                            top: 5,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF2C14E),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                tag,
                                style: const TextStyle(
                                  color: Color(0xFF0B1430),
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w900,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: on || !dim ? Colors.white : kAdminMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Varsayılan yap',
                  visualDensity: VisualDensity.compact,
                  onPressed: _busy ? null : onStar,
                  icon: Icon(
                    isDefault ? Icons.star_rounded : Icons.star_border_rounded,
                    color: isDefault ? const Color(0xFFFBBF24) : kAdminMuted,
                    size: 20,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Aile seçiliyken: yalnız ailenin afişleri, her tür bir karo. Karoya
  /// dokununca altta büyük önizleme. Ailede olmayan tür bugünkü tasarımıyla
  /// kalır (karoda "Bu ailede yok").
  Widget _familyTypesSection(LeagueChoice? league, PosterFamily f) {
    final t = _templateOf(f);
    Widget tile(PosterCategory c) {
      final key = _familyKey(f, c);
      final on = c == _cat;
      final Widget? poster = key == null
          ? null
          : (key == 'template' && t != null
                ? _tplThumb(league, t, c)
                : _codedThumb(league, key, c));
      final size = PosterFormat.post.size;
      return LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _busy
                    ? null
                    : () => setState(() {
                        _cat = c;
                        _pending = null;
                        _commonBg = false;
                      }),
                child: Container(
                  height: w * size.height / size.width,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: on
                          ? kAdminAccent
                          : Colors.white.withValues(alpha: 0.12),
                      width: on ? 2.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: poster != null
                        ? FittedBox(
                            child: SizedBox.fromSize(
                              size: size,
                              child: PosterOptions(
                                style: const PosterStyle(
                                  format: PosterFormat.post,
                                ),
                                child: poster,
                              ),
                            ),
                          )
                        : ColoredBox(
                            color: Colors.white.withValues(alpha: 0.05),
                            child: const Center(
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: Text(
                                  'Bu ailede yok',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: kAdminMuted,
                                    fontSize: 11,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                c.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: on ? Colors.white : Colors.white70,
                  fontSize: 11.5,
                  height: 1.2,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          );
        },
      );
    }

    final missing = [
      for (final c in PosterCategory.values)
        if (_familyKey(f, c) == null) c.label,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('${f.label.trUpper} AİLESİNİN AFİŞLERİ'),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: Text(
            'Bütün afiş türleri ${f.label} tasarımıyla açılır; paylaşım '
            'penceresinde başka ailenin tasarımı çıkmaz. Bir türe dokunun, '
            'büyük önizlemesi altta.'
            '${missing.isEmpty ? '' : ' ${f.label} ailesinde olmayan türler '
                      'bugünkü tasarımıyla kalır: ${missing.join(', ')}.'}',
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.56,
          children: [for (final c in PosterCategory.values) tile(c)],
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _categorySection(LeagueChoice? league) {
    final f = _family;
    if (f != null && _familyReady(f)) return _familyTypesSection(league, f);
    final p = _prefs;
    final any = p.on.isNotEmpty;
    final layout = _cat.layout;
    final tpls = layout == null
        ? const <PosterTemplate>[]
        : _templates.where((t) => t.has(layout)).toList();
    final tiles = <Widget>[
      for (final t in tpls)
        _designTile(
          label: t.name,
          tag: 'TURNUVA',
          on: p.on.contains('template') && _catTpl == t.key,
          // Hiçbiri seçili değilken pencerede yalnız turnuvanın genel
          // tasarımı görünür; diğer sunucu tasarımları soluk.
          dim: any
              ? !(p.on.contains('template') && _catTpl == t.key)
              : _catTpl != t.key,
          isDefault: p.def == 'template' && _catTpl == t.key,
          poster: _tplThumb(league, t, _cat),
          onToggle: () => _toggle('template', tpl: t.key),
          onStar: () => _makeDefault('template', tpl: t.key),
        ),
      for (final (key, label) in _coded(_cat))
        _designTile(
          label: label,
          on: p.on.contains(key),
          dim: any && !p.on.contains(key),
          isDefault: p.def == key,
          poster: _codedThumb(league, key, _cat),
          onToggle: () => _toggle(key),
          onStar: () => _makeDefault(key),
        ),
    ];
    final defName = switch (p.def) {
      null => '',
      'template' =>
        _templates.where((t) => t.key == _catTpl).firstOrNull?.name ??
            'Turnuva tasarımı',
      final k => _coded(_cat).where((e) => e.$1 == k).firstOrNull?.$2 ?? k,
    };
    final hint = !any
        ? 'Hiçbiri seçili değil: afiş penceresinde bugünkü gibi bütün '
              'tasarımlar görünür. Dokunarak yalnız görünecekleri seçin; '
              'yıldız varsayılanı (ilk sırada açılan) belirler.'
        : '${p.on.length} tasarım açık; pencerede yalnız bunlar görünür.'
              '${defName.isEmpty ? '' : ' $defName ilk sırada açılır.'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('AFİŞ TÜRLERİ'),
        AppUnderlineTabs(
          labels: [for (final c in PosterCategory.values) c.label],
          selected: PosterCategory.values.indexOf(_cat),
          onSelect: (i) {
            if (_busy) return;
            setState(() {
              _cat = PosterCategory.values[i];
              _pending = null;
              _commonBg = false;
            });
          },
          accent: kAdminAccent,
          fontSize: 13.5,
          height: 44,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
          child: Text(
            hint,
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 10,
          childAspectRatio: 0.62,
          children: tiles,
        ),
        if (any)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy
                  ? null
                  : () => _saveCat(PosterCategoryPrefs(tpl: p.tpl)),
              child: const Text('Seçimi Temizle (Hepsi Görünsün)'),
            ),
          ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: kAdminMuted,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );

  // ---------------------------------------------------------------------------
  // Afiş ailesi: bütün türlerde aynı görünüm.
  // ---------------------------------------------------------------------------

  /// Ailenin sunucu tasarımı: sunucu ailesinin kendisi, kodlu ailede
  /// olmayan türlerin tasarımı (Çapraz / Hap).
  PosterTemplate? _templateOf(PosterFamily f) {
    final k = f.templateKey ?? f.moreTemplateKey;
    return k == null ? null : _templates.where((t) => t.key == k).firstOrNull;
  }

  /// Kodla çizilen aile her zaman; sunucu ailesi tasarımı yüklüyse seçilir.
  bool _familyReady(PosterFamily f) =>
      f.templateKey == null || _templateOf(f) != null;

  /// Ailenin [c] türündeki tasarım anahtarı (çizmiyorsa null).
  String? _familyKey(PosterFamily f, PosterCategory c) =>
      _familyKeys(f, c).firstOrNull;

  /// Ailenin [c] türündeki bütün tasarımları (pencerede yalnız bunlar).
  List<String> _familyKeys(PosterFamily f, PosterCategory c) {
    final layout = c.layout;
    final t = _templateOf(f);
    return f.designsFor(
      c,
      hasLayout: t != null && layout != null && t.has(layout),
    );
  }

  /// Aile karosunun küçük afişi: maç günü (yoksa haftanın maçları).
  Widget? _familyThumb(LeagueChoice? league, PosterFamily f) {
    for (final c in const [PosterCategory.matchDay, PosterCategory.fixture]) {
      final key = _familyKey(f, c);
      if (key == null) continue;
      final t = _templateOf(f);
      return key == 'template' && t != null
          ? _tplThumb(league, t, c)
          : _codedThumb(league, key, c);
    }
    return null;
  }

  Future<void> _applyFamily(PosterFamily f) async {
    final leagueId = _leagueId;
    if (leagueId == null || _busy || !_familyReady(f)) return;
    final missing = [
      for (final c in PosterCategory.values)
        if (_familyKey(f, c) == null) c.label,
    ];
    final ok = await showAdminConfirmDialog(
      context: context,
      title: '${f.label} Ailesini Seç',
      message:
          'Bütün afiş türleri ${f.label} tasarımıyla açılır; paylaşım '
          'penceresinde başka tasarım seçeneği çıkmaz.'
          '${missing.isEmpty ? '' : '\n\n${f.label} tasarımı olmayan türler '
                    'bugünkü seçimiyle kalır: ${missing.join(', ')}.'}',
      confirmLabel: 'Seç',
    );
    if (!ok || !mounted) return;
    final next = {..._cats};
    for (final c in PosterCategory.values) {
      final keys = _familyKeys(f, c);
      if (keys.isEmpty) continue;
      final p = next[c.key] ?? PosterCategoryPrefs.empty;
      // Pencerede yalnız ailenin tasarımları (başka aile çıkmaz).
      next[c.key] = PosterCategoryPrefs(
        on: keys,
        def: f.defaultFor(c, keys),
        tpl: keys.contains('template')
            ? (f.templateKey ?? f.moreTemplateKey)
            : p.tpl,
      );
    }
    final oldCats = _cats;
    final oldFamily = _family;
    setState(() {
      _cats = next;
      _family = f;
      _busy = true;
    });
    try {
      await PosterDesignPrefs.save(leagueId, next, family: f);
      if (mounted) _snack('${f.label} ailesi seçildi.');
    } catch (e) {
      if (mounted) {
        setState(() {
          _cats = oldCats;
          _family = oldFamily;
        });
        _snack('Kaydedilemedi: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _familySection(LeagueChoice? league) {
    const w = 104.0;
    final size = PosterFormat.post.size;
    final h = w * size.height / size.width;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('AFİŞ AİLESİ'),
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: Text(
            'Aile seçilince bütün afiş türleri aynı görünümle hazırlanır. '
            'Türlerde ayrıca farklı tasarım seçebilirsiniz.',
            style: TextStyle(color: kAdminMuted, fontSize: 12, height: 1.35),
          ),
        ),
        SizedBox(
          height: h + 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: PosterFamily.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final f = PosterFamily.values[i];
              final ready = _familyReady(f);
              final on = _family == f;
              final poster = ready ? _familyThumb(league, f) : null;
              return SizedBox(
                width: w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Opacity(
                      opacity: ready ? 1 : 0.45,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: ready && !_busy && !on
                            ? () => _applyFamily(f)
                            : null,
                        child: Container(
                          height: h,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: on
                                  ? kAdminAccent
                                  : Colors.white.withValues(alpha: 0.12),
                              width: on ? 2.5 : 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: poster == null
                                ? ColoredBox(
                                    color: Colors.white.withValues(alpha: 0.05),
                                    child: Center(
                                      child: Text(
                                        ready ? f.label : 'Yakında',
                                        style: const TextStyle(
                                          color: kAdminMuted,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  )
                                : FittedBox(
                                    child: SizedBox.fromSize(
                                      size: size,
                                      child: PosterOptions(
                                        style: const PosterStyle(
                                          format: PosterFormat.post,
                                        ),
                                        child: poster,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (on) ...[
                          Icon(
                            Icons.check_circle_rounded,
                            size: 15,
                            color: kAdminAccent,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            f.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: on || ready ? Colors.white : kAdminMuted,
                              fontSize: 13,
                              fontWeight: on
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Seçili tasarımın büyük önizlemesi; Klasik'te arka plan görseli.
  // ---------------------------------------------------------------------------

  /// Türün pencerede ilk açılan tasarımı: varsayılan, yoksa ilk açık olan,
  /// yoksa turnuva tasarımı, yoksa ilk tasarım.
  String get _selKey {
    final p = _prefs;
    if (p.def != null) return p.def!;
    if (p.on.isNotEmpty) return p.on.first;
    final layout = _cat.layout;
    final tpl = _templates.where((t) => t.key == _catTpl).firstOrNull;
    if (tpl != null && layout != null && tpl.has(layout)) return 'template';
    return _coded(_cat).first.$1;
  }

  String _selLabel(String key) => key == 'template'
      ? (_templates.where((t) => t.key == _catTpl).firstOrNull?.name ??
            'Turnuva tasarımı')
      : (_coded(_cat).where((e) => e.$1 == key).firstOrNull?.$2 ?? key);

  Widget _selectedSection(LeagueChoice? league) {
    final key = _selKey;
    final classic = key == 'classic' && _bgKind != null;
    final tpl = _templates.where((t) => t.key == _catTpl).firstOrNull;
    final poster = key == 'template'
        ? (tpl == null ? null : _tplThumb(league, tpl, _cat))
        : _codedThumb(league, key, _cat);
    final pending = _pending;
    final k = _bgKind;
    final url = k == null
        ? null
        : (_commonBg
              ? ((_common ?? '').isEmpty ? null : _common)
              : PosterBackgrounds.pick(
                  k,
                  common: _common ?? '',
                  byKind: _byKind,
                ));
    final ImageProvider? image = !classic
        ? (url == null ? null : NetworkImage(url))
        : pending != null
        ? pickedImageProvider(pending)
        : (url == null ? null : NetworkImage(url));
    final size = PosterFormat.post.size;
    final hasOwn = _ownUrl.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('SEÇİLİ TASARIM · ${_cat.label.trUpper}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
          child: Text(
            '${_family != null && _familyKey(_family!, _cat) == null ? '${_family!.label} ailesinde bu tür yok; bugünkü ' : ''}'
            '${_selLabel(key)} tasarımı bu türde ilk açılır.'
            '${classic ? '' : ' Arka plan görseli yalnız Klasik tasarımda seçilir.'}',
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: AspectRatio(
              aspectRatio: size.width / size.height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: poster == null
                    ? ColoredBox(color: Colors.white.withValues(alpha: 0.05))
                    : FittedBox(
                        child: SizedBox.fromSize(
                          size: size,
                          child: PosterOptions(
                            style: const PosterStyle(format: PosterFormat.post),
                            child: PosterBackground(
                              image: image,
                              child: poster,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
        if (classic) ...[
          const SizedBox(height: 16),
          AdminFormTabs(
            labels: ['${_bgKind!.label} Görseli', 'Ortak Görsel'],
            selected: _commonBg ? 1 : 0,
            onChanged: _busy
                ? null
                : (i) => setState(() {
                    _commonBg = i == 1;
                    _pending = null;
                  }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 14),
            child: Text(
              _status(),
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
          if (pending != null) ...[
            AdminPrimaryButton(
              label: 'Kaydet',
              icon: Icons.check_rounded,
              busy: _busy,
              onPressed: _save,
            ),
            const SizedBox(height: 10),
            AdminSecondaryButton(
              onPressed: _busy ? null : () => setState(() => _pending = null),
            ),
          ] else ...[
            AdminPrimaryButton(
              label: hasOwn ? 'Görseli Değiştir' : 'Görsel Seç',
              icon: Icons.add_photo_alternate_rounded,
              busy: _busy,
              onPressed: _pickImage,
            ),
            if (hasOwn) ...[
              const SizedBox(height: 10),
              AdminSecondaryButton(
                label: _commonBg ? 'Kaldır' : 'Ortak Görseli Kullan',
                onPressed: _busy ? null : _remove,
              ),
            ],
          ],
        ],
      ],
    );
  }

  /// Sekmenin durumu: hangi görselin kullanıldığı.
  String _status() {
    final k = _kind;
    final hasCommon = (_common ?? '').isNotEmpty;
    if (_pending != null) {
      return k == null
          ? 'Önizleme: kaydedince özel görseli olmayan afişler bu görseli '
                'kullanır.'
          : 'Önizleme: kaydedince ${k.label} afişi bu görseli kullanır.';
    }
    if (k == null) {
      return hasCommon
          ? 'Özel görseli olmayan afişler bu görselle hazırlanıyor.'
          : 'Ortak arka plan yok; özel görseli olmayan afişler stadyum '
                'fotoğrafıyla hazırlanıyor. Dikey (9:16) görsel en iyi sonucu '
                'verir.';
    }
    if (_ownUrl.isNotEmpty) return '${k.label} afişinin kendi görseli var.';
    if (k == PosterKind.results &&
        (_byKind[PosterKind.fixture.key] ?? '').isNotEmpty) {
      return 'Kendi görseli yok; fikstür afişinin görselini kullanıyor.';
    }
    return hasCommon
        ? 'Kendi görseli yok; ortak arka planı kullanıyor.'
        : 'Kendi görseli yok; stadyum fotoğrafıyla hazırlanıyor.';
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Afiş Yönetimi';
    final session = AppSession.of(context).value;
    if (!session.isAdmin && !session.isLeagueOwner) {
      return const AdminPageScaffold(
        title: title,
        body: Center(
          child: Text(
            'Bu ekrana yalnızca admin ve kurucu başkan erişebilir.',
            style: TextStyle(color: kAdminMuted),
          ),
        ),
      );
    }
    final leagues = _leagues;
    final league = leagues?.where((l) => l.id == _leagueId).firstOrNull;
    final Widget body;
    if (leagues == null || (_leagueId != null && _common == null)) {
      body = const Center(child: CircularProgressIndicator());
    } else if (leagues.isEmpty) {
      body = const Center(
        child: Text('Turnuva yok.', style: TextStyle(color: kAdminMuted)),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          AdminFieldGroup(
            children: [
              AdminSelectRow(
                icon: Icons.emoji_events_rounded,
                label: 'Turnuva',
                value: league?.name,
                placeholder: 'Turnuva seçin',
                onTap: leagues.length > 1 && !_busy ? _pickLeague : null,
                locked: leagues.length <= 1,
              ),
            ],
          ),
          const SizedBox(height: 16),
          _familySection(league),
          _categorySection(league),
          _selectedSection(league),
        ],
      );
    }
    return AdminPageScaffold(title: title, body: body);
  }
}
