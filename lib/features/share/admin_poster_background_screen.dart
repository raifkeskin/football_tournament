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
import 'match_day_posters.dart';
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
/// Forma, Bölme, Arena) bütün afişlerin görünüşünü seçer, hiçbirini
/// gizlemez. Afişler paylaşıldıkları ana göre Maç Öncesi / Maç Sonu / Sezon
/// sekmelerinde; her türde bütün tasarımlar, nereden açıldığı ve kimin
/// paylaştığı. Tasarıma dokununca büyük önizleme, Aç/Kapa ve "İlk Açılan
/// Yap". Arka Plan sekmesi Klasik tasarımların görselini seçer (türe özel ya
/// da ortak). Önizleme turnuvanın kendi takımlarıyla çizilir. Admin bütün
/// turnuvaları, kurucu başkan kendi turnuvalarını yönetir.
class AdminPosterBackgroundScreen extends StatefulWidget {
  const AdminPosterBackgroundScreen({super.key});

  @override
  State<AdminPosterBackgroundScreen> createState() =>
      _AdminPosterBackgroundScreenState();
}

/// Önizlemedeki takım.
typedef _Team = ({String name, String logo});

/// Bir bölüm: afiş türü (null: Sana Özel maç günü afişleri), nereden açıldığı
/// ve kimin paylaştığı.
typedef _Sec = ({PosterCategory? cat, String title, String from, String who});

const _tabLabels = ['Maç Öncesi', 'Maç Sonu', 'Sezon', 'Arka Plan'];

const List<List<_Sec>> _tabSections = [
  [
    (
      cat: PosterCategory.matchDay,
      title: 'Tek Maç',
      from: 'Maç detayı › Paylaş (maçtan önce) · Yönetim Paneli › maç › Afiş',
      who: 'Girişli herkes',
    ),
    (
      cat: PosterCategory.fixture,
      title: 'Haftanın Maçları',
      from: 'Fikstür › hafta şeridi › Paylaş',
      who: 'Admin, kurucu, bölge sorumlusu',
    ),
    (
      cat: PosterCategory.lineup,
      title: 'Kadro',
      from: 'Maç detayı › Kadro › Paylaş',
      who: 'İki takımın futbolcu ve sorumlusu, yetkililer',
    ),
    (
      cat: null,
      title: 'Sana Özel · Maç Günü',
      from:
          'Bilet: Ana sayfa › Sana Özel › BUGÜN · Takım afişi: ayrıca '
          'Maç detayı › Paylaş › Takım Afişi',
      who: 'Bilet: kadrodaki futbolcu · Takım afişi: takım sorumlusu, admin',
    ),
  ],
  [
    (
      cat: PosterCategory.matchResult,
      title: 'Tek Maç Sonucu',
      from: 'Maç detayı › Paylaş (maç bitince) · Yönetim Paneli › maç › Afiş',
      who: 'Girişli herkes',
    ),
    (
      cat: PosterCategory.results,
      title: 'Haftanın Sonuçları',
      from: 'Fikstür › hafta şeridi › Paylaş · Haberler › hafta özeti',
      who: 'Admin, kurucu, bölge sorumlusu',
    ),
    (
      cat: PosterCategory.weekAwards,
      title: 'Haftanın Enleri',
      from: 'Haberler › Haftanın Enleri haberi (tek kart görünümü)',
      who: 'Seçim yetkilide, haberi herkes görür',
    ),
    (
      cat: PosterCategory.motm,
      title: 'Sana Özel · Kendi Afişim',
      from: 'Ana sayfa › Sana Özel › GEÇEN MAÇ › Paylaş',
      who: 'Maçta oynayan futbolcu',
    ),
    (
      cat: PosterCategory.teamResult,
      title: 'Takım Sonucu',
      from:
          'Ana sayfa › Sana Özel › GEÇEN MAÇ › Paylaş · Maç detayı › '
          'Paylaş › Takım Sonucu',
      who: 'Takım sorumlusu, admin',
    ),
  ],
  [
    (
      cat: PosterCategory.standings,
      title: 'Puan Durumu',
      from: 'Turnuva › Puan Durumu › sağ alt düğme',
      who: 'Girişli herkes',
    ),
    (
      cat: PosterCategory.king,
      title: 'Gol / Asist Krallığı',
      from: 'İstatistik › Gol / Asist › Paylaş',
      who: 'Girişli herkes',
    ),
    (
      cat: PosterCategory.suspended,
      title: 'Cezalılar',
      from: 'İstatistik › Cezalılar › Paylaş',
      who: 'Girişli herkes',
    ),
    (
      cat: PosterCategory.playerSeason,
      title: 'Oyuncu Sezonu',
      from: 'Oyuncu profili › Paylaş',
      who: 'Futbolcu kendi profilinde; kurucu ve bölge her profilde',
    ),
    (
      cat: PosterCategory.playoff,
      title: 'Play-Off',
      from: 'Turnuva › Play-Off › sağ alt düğme',
      who: 'Admin, kurucu, bölge sorumlusu',
    ),
    (
      cat: PosterCategory.poll,
      title: 'Anket Sonucu',
      from: 'Haberler › anket kartı (kapanınca) › Afiş',
      who: 'Girişli herkes',
    ),
  ],
];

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
  /// türün ([_bgPick]) kendi görseli.
  bool _commonBg = false;
  PosterKind _bgPick = PosterKind.match;

  /// Sekme: 0 Maç Öncesi, 1 Maç Sonu, 2 Sezon, 3 Arka Plan.
  int _tab = 0;

  /// Turnuvanın afiş ailesi (null: seçilmemiş).
  PosterFamily? _family;

  /// Düzenlenen görsel: null = ortak, aksi halde türün kendi görseli.
  PosterKind? get _kind => _commonBg ? null : _bgPick;

  /// Turnuvanın afiş tasarımı (null: yok, eski afişler) ve seçilebilir
  /// tasarımlar; renkler önizleme için.
  String? _templateKey;
  List<PosterTemplate> _templates = const [];
  Color? _primary;
  Color? _secondary;

  /// Kategori bazlı seçim (`leagues.poster_designs`).
  Map<String, PosterCategoryPrefs> _cats = const {};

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
                (name: 'Oyuncu A', full: 'Oyuncu A', detail: "12' 40'"),
                (name: 'Oyuncu B', full: 'Oyuncu B', detail: "33'"),
              ]
            : const [],
        awayScorers: result
            ? const [
                (name: 'Oyuncu C', full: 'Oyuncu C', detail: "21'"),
                (name: 'Oyuncu D', full: 'Oyuncu D', detail: "38'"),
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
      ('split', 'Karşı Karşıya'),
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

  PosterCategoryPrefs _prefsOf(PosterCategory c) =>
      _cats[c.key] ?? PosterCategoryPrefs.empty;

  /// Kategorinin turnuva tasarımı (şablon): kategoride seçilen, yoksa
  /// turnuvanın genel tasarımı; tasarım bu türü çizmiyorsa null.
  PosterTemplate? _tplOf(PosterCategory c) {
    final layout = c.layout;
    if (layout == null) return null;
    final key = _prefsOf(c).tpl ?? _templateKey;
    final t = _templates.where((t) => t.key == key).firstOrNull;
    return t != null && t.has(layout) ? t : null;
  }

  /// Türün paylaşım penceresindeki bütün tasarımları: turnuva tasarımı
  /// (`template`) + kodla çizilenler.
  List<(String, String)> _designsOf(PosterCategory c) {
    if (c == PosterCategory.weekAwards) return _coded(c);
    final t = _tplOf(c);
    return [if (t != null) ('template', t.name), ..._coded(c)];
  }

  /// Kapalı tasarımlar. Eski sürümün "yalnız bunlar" listesi (`on`) varsa
  /// onun dışında kalanlar da kapalı sayılır.
  Set<String> _offOf(PosterCategory c) {
    // Enler tek kart seçer; kapatma yok.
    if (c == PosterCategory.weekAwards) return <String>{};
    final p = _prefsOf(c);
    return {
      ...p.off,
      if (p.on.isNotEmpty)
        for (final (k, _) in _designsOf(c))
          if (!p.on.contains(k)) k,
    };
  }

  /// Pencerede ilk açılan tasarım (yıldız); Enler'de kullanılan kart.
  String? _firstOf(PosterCategory c) {
    final p = _prefsOf(c);
    if (c == PosterCategory.weekAwards) {
      final f = _family;
      return (WeekAwardDesign.of(p.def) ??
              (p.on.length == 1 ? WeekAwardDesign.of(p.on.first) : null) ??
              (f == null ? null : WeekAwardDesign.forFamily(f)) ??
              WeekAwardDesign.card)
          .name;
    }
    final off = _offOf(c);
    final shown = [
      for (final (k, _) in _designsOf(c))
        if (!off.contains(k)) k,
    ];
    if (shown.isEmpty) return null;
    final d = p.def;
    if (d != null && shown.contains(d)) return d;
    return shown.contains('template') ? 'template' : shown.first;
  }

  /// Türün yeni seçimi. Eski `on` listesi yazılmaz; kapalılar `off`ta.
  Future<void> _saveCat(
    PosterCategory c, {
    required Set<String> off,
    String? def,
  }) async {
    final leagueId = _leagueId;
    if (leagueId == null) return;
    final p = _prefsOf(c);
    final next = PosterCategoryPrefs(
      off: [...off],
      def: def ?? p.def,
      tpl: p.tpl,
    );
    final old = _cats;
    setState(() {
      _cats = {..._cats, c.key: next};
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

  /// Tasarımı paylaşım penceresinde açar / kapatır.
  void _setShown(PosterCategory c, String key, bool shown) {
    final off = _offOf(c);
    shown ? off.remove(key) : off.add(key);
    _saveCat(c, off: off);
  }

  /// Tasarımı pencerede ilk açılan yapar (kapalıysa açar).
  void _makeFirst(PosterCategory c, String key) =>
      _saveCat(c, off: _offOf(c)..remove(key), def: key);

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
          'split' => KarsiKarsiyaPoster(info: info, photos: _noPhotos),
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

  /// Sana Özel maç günü afişi (Bilet / Takım) örneği.
  Widget _myWeekThumb(LeagueChoice? league, {required bool team}) {
    final data = MatchDayPosterData(
      leagueName: league?.name ?? '',
      leagueLogo: league?.logoUrl ?? '',
      week: 1,
      dateLabel: '17 EKİM CUMARTESİ',
      dayLabel: 'CUMARTESİ',
      time: '21:45',
      pitch: 'Saha',
      home: MatchDayPosterTeam(name: _team(0).name, logo: _team(0).logo),
      away: MatchDayPosterTeam(name: _team(1).name, logo: _team(1).logo),
      teamColor: _primary ?? const Color(0xFF15803D),
      season: const [('7', 'MAÇ'), ('2', 'GOL')],
      form: const ['G', 'B', 'G', 'M', 'G'],
      teamPlayed: 7,
      teamPoints: 13,
    );
    final Widget w = team
        ? MatchDayTeamPoster(data: data)
        : MatchDayTicketPoster(data: data);
    final l = _look;
    return l == null ? w : PosterLookScope(look: l, child: w);
  }

  /// [c] türünde [key] tasarımının örneği (çizilemezse null).
  Widget? _thumbOf(LeagueChoice? league, PosterCategory c, String key) {
    if (key != 'template') return _codedThumb(league, key, c);
    final t = _tplOf(c);
    return t == null ? null : _tplThumb(league, t, c);
  }

  /// Afişin küçültülmüş hâli (gönderi oranı).
  Widget _posterBox(Widget? poster, {ImageProvider? image}) {
    final size = PosterFormat.post.size;
    if (poster == null) {
      return ColoredBox(
        color: Colors.white.withValues(alpha: 0.05),
        child: const Center(
          child: Icon(Icons.image_outlined, color: kAdminMuted, size: 28),
        ),
      );
    }
    return FittedBox(
      child: SizedBox.fromSize(
        size: size,
        child: PosterOptions(
          style: const PosterStyle(format: PosterFormat.post),
          child: image == null
              ? poster
              : PosterBackground(image: image, child: poster),
        ),
      ),
    );
  }

  Widget _tile({
    required String label,
    required Widget? poster,
    required bool first,
    required bool off,
    required VoidCallback onTap,
  }) {
    final size = PosterFormat.post.size;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _busy ? null : onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: w * size.height / size.width,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: first
                        ? kAdminAccent
                        : Colors.white.withValues(alpha: 0.12),
                    width: first ? 2.5 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: off ? 0.35 : 1,
                        child: _posterBox(poster),
                      ),
                      if (first)
                        Positioned(
                          right: 4,
                          top: 4,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: kAdminAccent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Icon(
                              Icons.star_rounded,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      if (off)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.75),
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: const Text(
                              'KAPALI',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: off
                      ? kAdminMuted
                      : (first ? Colors.white : Colors.white70),
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: first ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Bir bölüm: başlık, nereden açıldığı, kim paylaştığı ve bütün
  /// tasarımlar.
  Widget _section(LeagueChoice? league, _Sec s) {
    final c = s.cat;
    final tiles = <Widget>[];
    var note = '';
    if (c == null) {
      for (final team in const [false, true]) {
        final label = team ? 'Takım Afişi' : 'Bilet';
        final poster = _myWeekThumb(league, team: team);
        tiles.add(
          _tile(
            label: label,
            poster: poster,
            first: false,
            off: false,
            onTap: () => _openDesign(s, null, '', label, poster),
          ),
        );
      }
      note = 'Her zaman açık; ailenin görünüşüyle hazırlanır.';
    } else {
      final off = _offOf(c);
      final first = _firstOf(c);
      final designs = _designsOf(c);
      for (final (k, label) in designs) {
        final poster = _thumbOf(league, c, k);
        tiles.add(
          _tile(
            label: label,
            poster: poster,
            first: k == first,
            off: off.contains(k),
            onTap: () => _openDesign(s, c, k, label, poster),
          ),
        );
      }
      if (c == PosterCategory.weekAwards) {
        note = 'Haberde tek kart görünümü kullanılır (yıldızlı).';
      } else {
        final closed = designs.where((d) => off.contains(d.$1)).length;
        if (closed > 0) note = '$closed tasarım kapalı.';
      }
    }
    const muted = TextStyle(color: kAdminMuted, fontSize: 12, height: 1.35);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'Nereden: ',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(text: s.from),
                const TextSpan(
                  text: '\nKim: ',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(text: s.who),
                if (note.isNotEmpty) TextSpan(text: '\n$note'),
              ],
            ),
            style: muted,
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              // Karo: afiş (gönderi oranı) + iki satırlık ad.
              final w = (box.maxWidth - 20) / 3;
              final size = PosterFormat.post.size;
              final label =
                  MediaQuery.textScalerOf(context).scale(12) * 1.2 * 2 + 8;
              return GridView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 10,
                  mainAxisExtent: w * size.height / size.width + label,
                ),
                children: tiles,
              );
            },
          ),
          const SizedBox(height: 6),
          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),
        ],
      ),
    );
  }

  /// Tasarıma dokununca: büyük önizleme, Aç/Kapa ve İlk Açılan Yap.
  Future<void> _openDesign(
    _Sec s,
    PosterCategory? c,
    String key,
    String label,
    Widget? poster,
  ) async {
    final awards = c == PosterCategory.weekAwards;
    final first = c != null && _firstOf(c) == key;
    final off = c == null ? const <String>{} : _offOf(c);
    final shown = !off.contains(key);
    final visible = c == null
        ? 0
        : _designsOf(c).where((d) => !off.contains(d.$1)).length;
    // İlk açılan ve son açık tasarım kapatılamaz.
    final lockOff = shown && (first || visible <= 1);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final h = MediaQuery.of(ctx).size.height;
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: adminDialogDecoration(),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.title} · $label',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kapat',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: kAdminMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 300,
                        maxHeight: h * 0.5,
                      ),
                      child: AspectRatio(
                        aspectRatio: PosterFormat.post.size.aspectRatio,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _posterBox(poster),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (c == null)
                    const Text(
                      'Sana Özel maç günü afişleri kapatılamaz; turnuvanın '
                      'ailesinin görünüşüyle hazırlanır.',
                      style: TextStyle(
                        color: kAdminMuted,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    )
                  else if (awards)
                    first
                        ? const Text(
                            'Haftanın Enleri haberinde bu kart kullanılıyor.',
                            style: TextStyle(
                              color: kAdminMuted,
                              fontSize: 12.5,
                            ),
                          )
                        : AdminPrimaryButton(
                            label: 'Bu Kartı Kullan',
                            icon: Icons.check_rounded,
                            onPressed: () => Navigator.pop(ctx, 'first'),
                          )
                  else ...[
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SwitchListTile(
                        value: shown,
                        onChanged: lockOff
                            ? null
                            : (v) => Navigator.pop(ctx, v ? 'on' : 'off'),
                        activeThumbColor: kAdminAccent,
                        title: const Text(
                          'Paylaşım Penceresinde Görünsün',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          !shown
                              ? 'Kapalı: paylaşım penceresinde çıkmaz.'
                              : first
                              ? 'İlk açılan tasarım kapatılamaz; önce başka '
                                    'bir tasarımı ilk açılan yapın.'
                              : visible <= 1
                              ? 'Son açık tasarım kapatılamaz.'
                              : 'Açık: paylaşım penceresinde çıkar.',
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    first
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.star_rounded,
                                color: kAdminAccent,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'Pencerede ilk bu tasarım açılır.',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : AdminPrimaryButton(
                            label: 'İlk Açılan Yap',
                            icon: Icons.star_rounded,
                            onPressed: () => Navigator.pop(ctx, 'first'),
                          ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || c == null || action == null) return;
    switch (action) {
      case 'first':
        _makeFirst(c, key);
      case 'on':
        _setShown(c, key, true);
      case 'off':
        _setShown(c, key, false);
    }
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
          'Bütün afişler ${f.label} ailesinin yazı tipi, renkleri ve '
          'süsüyle hazırlanır; her türde ${f.label} tasarımı ilk açılır. '
          'Hiçbir afiş gizlenmez, kapattıklarınız kapalı kalır.'
          '${missing.isEmpty ? '' : '\n\n${f.label} tasarımı olmayan türlerde '
                    'ilk açılan değişmez: ${missing.join(', ')}.'}',
      confirmLabel: 'Seç',
    );
    if (!ok || !mounted) return;
    final next = {..._cats};
    for (final c in PosterCategory.values) {
      final keys = _familyKeys(f, c);
      final p = next[c.key] ?? PosterCategoryPrefs.empty;
      // Eski "yalnız bunlar" listesi bırakılır: aile hiçbir afişi gizlemez.
      final off = _offOf(c);
      if (keys.isEmpty) {
        next[c.key] = PosterCategoryPrefs(
          off: [...off],
          def: p.def,
          tpl: p.tpl,
        );
        continue;
      }
      final def = f.defaultFor(c, keys);
      next[c.key] = PosterCategoryPrefs(
        off: [
          for (final k in off)
            if (k != def) k,
        ],
        def: def,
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
            'Aile bütün afişlerin görünüşünü seçer: yazı tipi, renkler, süs. '
            'Hiçbir afişi gizlemez; her türde ailenin tasarımı ilk açılır.',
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
  // Arka Plan sekmesi: Klasik tasarımların görseli (türe özel ya da ortak).
  // ---------------------------------------------------------------------------

  Widget _bgSection(LeagueChoice? league) {
    final k = _bgPick;
    final look = _look;
    final sample = _samplePoster(league, k);
    final poster = look == null
        ? sample
        : PosterLookScope(look: look, child: sample);
    final pending = _pending;
    final url = _commonBg
        ? ((_common ?? '').isEmpty ? null : _common)
        : PosterBackgrounds.pick(k, common: _common ?? '', byKind: _byKind);
    final ImageProvider? image = pending != null
        ? pickedImageProvider(pending)
        : (url == null ? null : NetworkImage(url));
    final size = PosterFormat.post.size;
    final hasOwn = _ownUrl.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 14, 2, 10),
          child: Text(
            'Arka plan görseli yalnız Klasik tasarımlarda kullanılır. Türün '
            'kendi görseli yoksa ortak görsel, o da yoksa stadyum fotoğrafı.',
            style: TextStyle(color: kAdminMuted, fontSize: 12, height: 1.35),
          ),
        ),
        AppUnderlineTabs(
          labels: [for (final v in PosterKind.values) v.label],
          selected: PosterKind.values.indexOf(k),
          onSelect: (i) {
            if (_busy) return;
            setState(() {
              _bgPick = PosterKind.values[i];
              _pending = null;
              _commonBg = false;
            });
          },
          accent: kAdminAccent,
          fontSize: 13.5,
          height: 44,
        ),
        const SizedBox(height: 14),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: AspectRatio(
              aspectRatio: size.width / size.height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _posterBox(poster, image: image),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        AdminFormTabs(
          labels: ['${k.label} Görseli', 'Ortak Görsel'],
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
          AppUnderlineTabs(
            labels: _tabLabels,
            selected: _tab,
            onSelect: (i) {
              if (_busy) return;
              setState(() {
                _tab = i;
                _pending = null;
              });
            },
            accent: kAdminAccent,
            fontSize: 14,
            height: 46,
          ),
          if (_tab < _tabSections.length)
            for (final sec in _tabSections[_tab]) _section(league, sec)
          else
            _bgSection(league),
          if (_tab < _tabSections.length)
            const Padding(
              padding: EdgeInsets.fromLTRB(2, 14, 2, 0),
              child: Text(
                'Tasarıma dokunun: büyük önizleme, Aç/Kapa ve İlk Açılan Yap. '
                'Yıldızlı tasarım paylaşım penceresinde ilk açılır.',
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
        ],
      );
    }
    return AdminPageScaffold(title: title, body: body);
  }
}
