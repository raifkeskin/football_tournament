import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/services/image_upload_service.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/picked_image.dart';
import '../team/utils/standings.dart';
import 'fixture_poster.dart';
import 'duo_lineup_poster.dart';
import 'king_poster.dart';
import 'lineup_poster.dart';
import 'match_poster.dart';
import 'poster_background.dart';
import 'poster_design_prefs.dart';
import 'poster_share.dart';
import 'standings_poster.dart';
import 'standings_poster_designs.dart';

/// Afiş Arka Planı: turnuvanın ortak afiş görseli ve maç, haftalık fikstür,
/// maç sonuçları, puan durumu afişlerine özel görseller. Özel görseli
/// olmayan afiş ortak görseli kullanır. Önizleme turnuvanın kendi
/// takımlarıyla çizilir. Admin bütün turnuvaları, kurucu başkan kendi
/// turnuvalarını yönetir. Kadro, esame ve diziliş afişleri takım rengiyle
/// çizilir, burada yer almaz.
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

  /// Seçili sekme: null = ortak, aksi halde afiş türü.
  PosterKind? _kind;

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

  /// Turnuvanın afiş tasarımını kaydeder (null: tasarım yok).
  Future<void> _selectTemplate(String? key) async {
    final leagueId = _leagueId;
    if (leagueId == null || key == _templateKey) return;
    final old = _templateKey;
    setState(() {
      _templateKey = key;
      _busy = true;
    });
    try {
      await PosterTemplates.select(leagueId, key);
      if (mounted) {
        _snack(
          key == null
              ? 'Turnuva tasarımı kaldırıldı.'
              : 'Afişler artık bu tasarımla açılacak.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _templateKey = old);
        _snack('Kaydedilemedi: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
    return StandingEntry(teamId: '$i', name: _team(i).name, logo: _team(i).logo)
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

  /// Gönderi boyutunda küçük afiş.
  Widget _thumb(Widget poster, double width) {
    final size = PosterFormat.post.size;
    return SizedBox(
      width: width,
      height: width * size.height / size.width,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: FittedBox(
          child: SizedBox.fromSize(
            size: size,
            child: PosterOptions(
              style: const PosterStyle(format: PosterFormat.post),
              child: poster,
            ),
          ),
        ),
      ),
    );
  }

  Widget _templateTile({
    required String label,
    required bool selected,
    required Widget thumb,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? kAdminAccent
                  : Colors.white.withValues(alpha: 0.12),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              thumb,
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: kAdminAccent,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : kAdminMuted,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _templateSection(LeagueChoice? league) {
    final match = _sampleMatch(league, result: false);
    final selected = _templates.where((t) => t.key == _templateKey).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'AFİŞ TASARIMI',
          style: TextStyle(
            color: kAdminMuted,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Turnuvanın genel tasarımı: aşağıda kategoride ayrı tasarım '
          'seçilmediyse o kategorinin afişlerinde kullanılır. Turnuva '
          'renkleri girilmişse tasarım o renklerle hazırlanır.',
          style: TextStyle(color: kAdminMuted, fontSize: 12, height: 1.35),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _templateTile(
                label: 'Tasarım Yok',
                selected: _templateKey == null,
                onTap: _busy ? null : () => _selectTemplate(null),
                thumb: _thumb(MatchCrossPoster(data: match), 110),
              ),
              for (final t in _templates)
                _templateTile(
                  label: t.name,
                  selected: _templateKey == t.key,
                  onTap: _busy ? null : () => _selectTemplate(t.key),
                  thumb: _thumb(
                    TemplateMatchPoster(template: t, data: match),
                    110,
                  ),
                ),
            ],
          ),
        ),
        if (selected != null) ...[
          const SizedBox(height: 14),
          Text(
            '${selected.name} · dört afiş',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (label, poster) in [
                  (
                    'Maç Öncesi',
                    TemplateMatchPoster(template: selected, data: match),
                  ),
                  (
                    'Maç Sonucu',
                    TemplateMatchPoster(
                      template: selected,
                      data: _sampleMatch(league, result: true),
                    ),
                  ),
                  (
                    'Haftanın Maçları',
                    TemplateListPoster(
                      template: selected,
                      data: _sampleList(league, results: false),
                    ),
                  ),
                  (
                    'Haftanın Sonuçları',
                    TemplateListPoster(
                      template: selected,
                      data: _sampleList(league, results: true),
                    ),
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(
                      children: [
                        _thumb(poster, 170),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
      ],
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
    PosterCategory.motm => const [('classic', 'Maçın Oyuncusu')],
    PosterCategory.playerSeason => const [('classic', 'Bireysel Sezon')],
    PosterCategory.suspended => const [('classic', 'Cezalılar')],
    PosterCategory.poll => const [
      ('winner', 'Kazanan'),
      ('podium', 'Podyum'),
      ('table', 'Tablo'),
    ],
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
      await PosterDesignPrefs.save(leagueId, _cats);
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

  /// Karo önizlemesi; çizilemeyen tasarımda (fotoğraf / takım verisi ister)
  /// null.
  Widget? _codedThumb(LeagueChoice? league, String key) {
    final result = _cat == PosterCategory.matchResult;
    switch (_cat) {
      case PosterCategory.matchDay:
      case PosterCategory.matchResult:
        final m = _sampleMatch(league, result: result);
        return switch (key) {
          'classic' when !result => _samplePoster(league, PosterKind.match),
          'cross' => MatchCrossPoster(data: m),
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
        final results = _cat == PosterCategory.results;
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
        return key == 'strips'
            ? KingStripPoster(data: _sampleKing(league))
            : null;
      case PosterCategory.teamResult:
      case PosterCategory.motm:
      case PosterCategory.playerSeason:
      case PosterCategory.suspended:
      case PosterCategory.poll:
        return null;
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

  Widget _tplThumb(LeagueChoice? league, PosterTemplate t) => switch (_cat) {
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
      data: _sampleList(league, results: _cat == PosterCategory.results),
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
    PosterCategory.teamResult ||
    PosterCategory.lineup ||
    PosterCategory.motm ||
    PosterCategory.playerSeason ||
    PosterCategory.suspended ||
    PosterCategory.poll => const SizedBox.shrink(),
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

  Widget _categorySection(LeagueChoice? league) {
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
          dim: any && !(p.on.contains('template') && _catTpl == t.key),
          isDefault: p.def == 'template' && _catTpl == t.key,
          poster: _tplThumb(league, t),
          onToggle: () => _toggle('template', tpl: t.key),
          onStar: () => _makeDefault('template', tpl: t.key),
        ),
      for (final (key, label) in _coded(_cat))
        _designTile(
          label: label,
          on: p.on.contains(key),
          dim: any && !p.on.contains(key),
          isDefault: p.def == key,
          poster: _codedThumb(league, key),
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
        const Text(
          'AFİŞ TASARIMLARI · KATEGORİ',
          style: TextStyle(
            color: kAdminMuted,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in PosterCategory.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      '${c.label} · ${(_cats[c.key]?.on.length ?? 0) == 0 ? 'Tümü' : '${_cats[c.key]!.on.length}'}',
                    ),
                    selected: c == _cat,
                    onSelected: _busy ? null : (_) => setState(() => _cat = c),
                    selectedColor: kAdminAccent.withValues(alpha: 0.25),
                    side: BorderSide(
                      color: c == _cat
                          ? kAdminAccent
                          : Colors.white.withValues(alpha: 0.14),
                    ),
                    labelStyle: TextStyle(
                      color: c == _cat ? Colors.white : kAdminMuted,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    showCheckmark: false,
                  ),
                ),
            ],
          ),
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

  Widget _preview(LeagueChoice? league) {
    final pending = _pending;
    final k = _kind ?? PosterKind.match;
    final url = _kind == null
        ? ((_common ?? '').isEmpty ? null : _common)
        : PosterBackgrounds.pick(k, common: _common ?? '', byKind: _byKind);
    final ImageProvider? image = pending != null
        ? pickedImageProvider(pending)
        : (url == null ? null : NetworkImage(url));
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: AspectRatio(
          aspectRatio: kPosterSize.width / kPosterSize.height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: FittedBox(
              child: SizedBox.fromSize(
                size: kPosterSize,
                child: PosterBackground(
                  image: image,
                  child: _samplePoster(league, k),
                ),
              ),
            ),
          ),
        ),
      ),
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
    const title = 'Afiş Arka Planı';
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
      const tabs = [null, ...PosterKind.values];
      const labels = ['Ortak', 'Maç', 'Fikstür', 'Sonuç', 'Puan'];
      final hasOwn = _ownUrl.isNotEmpty;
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
          _templateSection(league),
          _categorySection(league),
          const Text(
            'ARKA PLAN GÖRSELİ',
            style: TextStyle(
              color: kAdminMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          AdminFormTabs(
            labels: labels,
            selected: tabs.indexOf(_kind),
            onChanged: _busy
                ? null
                : (i) => setState(() {
                    _kind = tabs[i];
                    _pending = null;
                  }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 16),
            child: Text(
              _status(),
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
          _preview(league),
          const SizedBox(height: 8),
          const Text(
            'Önizlemede turnuvanın kendi takımları örnek maçlarla gösterilir. '
            'Kadro, esame ve diziliş afişleri takım rengiyle hazırlanır.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kAdminMuted, fontSize: 11.5, height: 1.35),
          ),
          const SizedBox(height: 18),
          if (_pending != null) ...[
            AdminPrimaryButton(
              label: 'KAYDET',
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
              label: hasOwn ? 'GÖRSELİ DEĞİŞTİR' : 'GÖRSEL YÜKLE',
              icon: Icons.add_photo_alternate_rounded,
              busy: _busy,
              onPressed: _pickImage,
            ),
            if (hasOwn) ...[
              const SizedBox(height: 10),
              AdminSecondaryButton(
                label: _kind == null ? 'KALDIR' : 'ORTAK ARKA PLANI KULLAN',
                onPressed: _busy ? null : _remove,
              ),
            ],
          ],
        ],
      );
    }
    return AdminPageScaffold(title: title, body: body);
  }
}
