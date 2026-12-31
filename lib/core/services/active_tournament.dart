import 'dart:async';
import 'dart:convert';

import '../utils/realtime_signal.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/basketball/basketball_gate.dart';
import '../utils/app_activity.dart';
import 'app_settings.dart';
import 'app_style.dart';
import 'global_filter.dart';
import 'view_as.dart';

/// Uygulamanın büründüğü turnuva kimliği (logo, ad, renkler).
@immutable
class TournamentTheme {
  const TournamentTheme({
    required this.leagueId,
    required this.name,
    required this.logoUrl,
    required this.primary,
    required this.secondary,
    this.instagramUrl = '',
    this.facebookUrl = '',
    this.youtubeUrl = '',
    this.websiteUrl = '',
    this.sport = Sport.football,
    this.styleFamily,
    this.styleWatermark = true,
    this.bandWhite = false,
  });

  /// Turnuva sahibinin seçtiği görünüm (leagues.style_family): null = Klasik;
  /// 'keskin' / 'gece' / 'blok' / 'acik'. Yalnız kullanıcı ekranlarında
  /// uygulanır (bkz. AppStyle).
  final String? styleFamily;

  /// Bandın altında soluk turnuva logosu (Klasik'te gösterilmez).
  final bool styleWatermark;

  /// Beyaz Bant (leagues.band_white): bant beyaz zemin, ad ve düğmeler
  /// turnuva renginde.
  final bool bandWhite;

  /// Turnuvanın sporu (leagues.sport); ekranlar buna göre futbol ya da
  /// basketbol görünümüyle açılır.
  final String sport;

  bool get isBasketball => sport == Sport.basketball;

  /// Turnuvanın sosyal medya / web adresleri (boş: yok).
  final String instagramUrl;
  final String facebookUrl;
  final String youtubeUrl;
  final String websiteUrl;

  final String leagueId;

  /// Bantta görünen ad (kısa ad varsa o).
  final String name;
  final String logoUrl;
  final Color primary;
  final Color secondary;

  /// Bant gradyanının koyu kenarları.
  Color get primaryDark => Color.lerp(primary, Colors.black, 0.45)!;

  static Color? _hex(dynamic v) {
    final s = (v ?? '').toString().trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return null;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
  }

  static String _toHex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// `leagues` satırından. Tema rengi girilmemiş turnuva da aynı bant
  /// tasarımıyla (adı + seçici) görünür; renk olarak varsayılan yeşil.
  static TournamentTheme? fromRow(Map<String, dynamic> r) {
    if ((r['id'] ?? '').toString().isEmpty) return null;
    final p = _hex(r['theme_primary']) ?? const Color(0xFF064E3B);
    final short = (r['short_name'] ?? '').toString().trim();
    return TournamentTheme(
      leagueId: (r['id'] ?? '').toString(),
      name: short.isNotEmpty ? short : (r['name'] ?? '').toString().trim(),
      logoUrl: (r['logo_url'] ?? '').toString().trim(),
      primary: p,
      instagramUrl: (r['instagram_url'] ?? '').toString().trim(),
      facebookUrl: (r['facebook_url'] ?? '').toString().trim(),
      youtubeUrl: (r['youtube_url'] ?? '').toString().trim(),
      websiteUrl: (r['website_url'] ?? '').toString().trim(),
      sport: Sport.parse(r['sport']),
      styleFamily: switch ((r['style_family'] ?? '').toString().trim()) {
        final f when f.isNotEmpty => f,
        _ => null,
      },
      styleWatermark: r['style_watermark'] != false,
      bandWhite: r['band_white'] == true,
      secondary:
          _hex(r['theme_secondary']) ??
          (_hex(r['theme_primary']) == null
              ? const Color(0xFF10B981)
              : Colors.white),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': leagueId,
    'short_name': name,
    'logo_url': logoUrl,
    'theme_primary': _toHex(primary),
    'theme_secondary': _toHex(secondary),
    'instagram_url': instagramUrl,
    'facebook_url': facebookUrl,
    'youtube_url': youtubeUrl,
    'website_url': websiteUrl,
    'sport': sport,
    'style_family': styleFamily,
    'style_watermark': styleWatermark,
    'band_white': bandWhite,
  };
}

/// Uygulama hangi turnuvanın kimliğiyle açılsın? Soru sorulmadan:
/// 1. Giriş yapmış kişi: kendi turnuvası (`my_preferred_league`: oyuncu,
///    takım sorumlusu, kurucu başkan, takipçi).
/// 2. Misafir: en son seçip baktığı turnuva (cihazda saklanır).
/// 3. Hiçbiri yoksa ya da turnuvanın teması yoksa: genel TVL görünümü.
/// Son tema cihazda saklanır; açılış ekranı beklemeden boyanır.
class ActiveTournament {
  ActiveTournament._();

  static final theme = ValueNotifier<TournamentTheme?>(null);

  /// Uygulamanın içinde bulunduğu turnuva (teması olmasa da).
  static final currentLeagueId = ValueNotifier<String?>(null);

  /// Kişinin turnuvaları (bant seçicisi; birden fazlaysa ▾ görünür).
  static final myLeagues = ValueNotifier<List<LeagueChoice>>(const []);

  static const _kTheme = 'active_tournament_theme';
  static const _kGuestLeague = 'guest_last_league';

  /// Misafir modu seçildi mi (GuestMode ile aynı anahtar).
  static const _kGuestChosen = 'guest_mode_chosen';

  /// Bu açılışta misafir seçildi mi (GuestMode.set yazar). Uygulamada
  /// seçim cihaza kaydedilmediği için anahtar tek başına yetmez.
  static bool guestChosen = false;

  /// Giriş yapmış kişinin bantta seçtiği turnuva (kullanıcıya göre).
  static String _kChosen(String uid) => 'chosen_league_$uid';

  /// Giriş yapmış kişinin bu oturumda baktığı, kendi turnuvası olmayan
  /// (herkese açık) turnuva: kalıcı seçim olmaz, yeniden açılışta kişi kendi
  /// turnuvasıyla gelir. Oturum içindeki refresh'lerde ise korunur.
  static ({String uid, String id})? _sessionPick;

  /// Üst üste gelen refresh çağrılarında yalnızca sonuncusu uygulanır.
  static int _generation = 0;

  /// Giriş yapmış kişinin turnuva listesi bu oturumda sunucudan okunabildi
  /// mi. Okunamadıysa (girişte anlık bağlantı / oturum gecikmesi) liste boş
  /// kalıyor, tema dolu olduğu için de yeniden denenmiyordu: seçici hiç
  /// açılmıyordu (2026-11-30, Erol Sancaklı). Okunamazsa kademeli yeniden
  /// denenir; uygulama öne gelince de bir kez daha.
  static String? _leaguesLoadedFor;
  static int _retries = 0;
  static bool get _leaguesLoaded =>
      _leaguesLoadedFor != null && _leaguesLoadedFor == Me.id;

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Giriş yapmış (misafir olmayan) kullanıcı mı.
  static bool get isRealUser => _isRealUser;

  static bool get _isRealUser {
    final u = Me.user;
    return u != null && !u.isAnonymous;
  }

  /// Saklanan son temayı yükler (main'de, runApp'ten önce). Giriş yapılmamış
  /// ve misafir seçimi de yapılmamışsa (açılışta giriş kapısı çıkacak) uygulama
  /// TVL kimliğiyle açılır; eski tema temizlenir.
  /// Seçili turnuvanın görünümü (tasarım, renk, logo) değişince sunucu
  /// `league:<id>` konusuna yayın yapar; tema anında yeniden okunur.
  static StreamSubscription<RowChange>? _themeSub;
  static String? _themeSubId;

  static void _watchTheme() {
    final id = currentLeagueId.value;
    if (id == _themeSubId) return;
    _themeSub?.cancel();
    _themeSub = null;
    _themeSubId = id;
    if (id == null || id.isEmpty) return;
    _themeSub =
        realtimeRowChanges(
          _sb,
          table: 'leagues',
          column: 'id',
          value: id,
          broadcastTopics: ['league:$id'],
        ).listen(
          (_) => _reloadTheme(id),
          onError: (Object _) {
            // Kanal düşerse bir sonraki turnuva değişiminde yeniden kurulur.
            _themeSubId = null;
          },
        );
  }

  static Future<void> init({required bool guestChosen}) async {
    AppActivity.foreground.addListener(_onForeground);
    currentLeagueId.addListener(_watchTheme);
    // Basketbol kapısı açılıp kapanınca seçici listesi yeniden süzülür.
    AppSettings.basketballEnabled.addListener(_refilter);
    AppSettings.basketballUsers.addListener(_refilter);
    AppSettings.basketballVisible.addListener(_refilter);
    try {
      final prefs = await SharedPreferences.getInstance();
      ActiveTournament.guestChosen = guestChosen;
      if (!_isRealUser && !guestChosen) {
        theme.value = null;
        await prefs.remove(_kTheme);
        return;
      }
      final raw = prefs.getString(_kTheme);
      if (raw == null) return;
      theme.value = TournamentTheme.fromRow(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      currentLeagueId.value = theme.value?.leagueId;
    } catch (_) {}
  }

  static DateTime _themeCheckedAt = DateTime.now();

  /// Uygulama öne gelince (en çok dakikada bir) turnuvanın logo / ad / renk
  /// bilgisi yeniden okunur; değiştiyse başlık hemen güncellenir. Saklanan
  /// tema yalnızca açılışta yenilendiği için yöneticinin değiştirdiği logo
  /// uygulama kapatılana kadar eski kalıyordu.
  static void _onForeground() {
    if (!AppActivity.foreground.value) return;
    if (_isRealUser && !_leaguesLoaded) {
      refresh();
      return;
    }
    final id = currentLeagueId.value;
    if (id == null || id.isEmpty) return;
    final now = DateTime.now();
    if (now.difference(_themeCheckedAt) < const Duration(minutes: 1)) return;
    _themeCheckedAt = now;
    _reloadTheme(id);
  }

  static Future<void> _reloadTheme(String leagueId) async {
    final gen = _generation;
    try {
      final row = await _sb
          .from('leagues')
          .select(_themeCols)
          .eq('id', leagueId)
          .maybeSingle();
      if (row != null) _themeRows[leagueId] = row;
      if (row == null || gen != _generation) return;
      if (currentLeagueId.value != leagueId) return;
      final next = TournamentTheme.fromRow(row);
      if (next == null) return;
      final json = jsonEncode(next.toJson());
      if (theme.value != null && jsonEncode(theme.value!.toJson()) == json) {
        return;
      }
      theme.value = next;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTheme, json);
    } catch (_) {}
  }

  /// Kişiye göre turnuvayı belirler (açılışta ve giriş/çıkışta).
  /// Giriş yapılmamış ve misafir modu seçilmemişse (giriş kapısı) tema
  /// boştur: kapıda hiçbir turnuvanın adı görünmez.
  static Future<void> refresh() async {
    final gen = ++_generation;
    try {
      String? id;
      final prefs = await SharedPreferences.getInstance();
      if (_isRealUser) {
        final uid = Me.id!;
        final raw = await _loadMyLeagues();
        if (gen == _generation) {
          _setLeagues(raw);
          _leaguesLoadedFor = uid;
          _retries = 0;
        }
        // Seçim kararları kapıdan geçmiş listeyle (kapı kapalıyken
        // basketbol turnuvası açılışta seçilmez).
        final choices = _gated(raw);
        // Bu oturumda baktığı açık turnuva; yoksa bantta seçtiği kendi
        // turnuvası; o da yoksa en yakın maçı olan kendi turnuvası.
        final pick = _sessionPick;
        final chosen = prefs.getString(_kChosen(uid));
        if (pick != null &&
            pick.uid == uid &&
            choices.any((c) => c.id == pick.id)) {
          id = pick.id;
        } else if (chosen != null &&
            choices.any((c) => c.id == chosen && c.isOwn)) {
          id = chosen;
        } else {
          final res = await _sb.rpc('my_preferred_league');
          id = res?.toString();
          // Hiçbir turnuvaya bağlı olmayan (ör. admin): varsayılan sezonu
          // olan turnuva, yoksa listedeki ilki; bant seçicisi görünür olur.
          if ((id == null || id.isEmpty) && choices.isNotEmpty) {
            id = await _defaultLeague(choices);
          }
        }
      } else {
        final guest = guestChosen || (prefs.getBool(_kGuestChosen) ?? false);
        // Misafir: herkese açık tüm aktif turnuvalar arasında seçebilir.
        final raw = guest
            ? await _loadMyLeagues(guest: true)
            : const <LeagueChoice>[];
        if (gen == _generation) _setLeagues(raw);
        final choices = _gated(raw);
        if (guest) {
          id = prefs.getString(_kGuestLeague);
          // Henüz seçmediyse varsayılan sezonu olan turnuva (yoksa ilki):
          // bant giriş yapmış kişidekiyle aynı görünür.
          if (id == null || id.isEmpty) id = await _defaultLeague(choices);
        }
      }
      await _apply(id, gen: gen);
    } catch (e) {
      debugPrint('Turnuva teması belirlenemedi: $e');
      // Bağlantı hatası: bant genel kimlikte kalmasın, bir kez yeniden dene.
      // Liste okunamadıysa da (tema dolu olsa bile) yeniden denenir:
      // 3, 6, 12, 24 sn; sonra uygulama öne gelince.
      final listMissing = _isRealUser && !_leaguesLoaded;
      if (theme.value == null || (listMissing && _retries < 4)) {
        final wait = Duration(seconds: 3 << _retries);
        if (listMissing) _retries++;
        Future<void>.delayed(wait, () {
          if (gen != _generation) return;
          if (theme.value == null || (_isRealUser && !_leaguesLoaded)) {
            refresh();
          }
        });
      }
    }
  }

  /// Varsayılan sezonu olan turnuva (listede varsa), yoksa listedeki ilki.
  static Future<String?> _defaultLeague(List<LeagueChoice> choices) async {
    final def = await _sb
        .from('seasons')
        .select('league_id')
        .eq('is_default', true)
        .limit(1);
    final defId = def.isEmpty ? null : def.first['league_id']?.toString();
    if (choices.any((c) => c.id == defId)) return defId;
    return choices.isEmpty ? null : choices.first.id;
  }

  /// Bant seçicisinden turnuva değişimi: tema, ortak filtre (Fikstür, Puan
  /// Durumu, İstatistik, ana sayfa) ve cihazdaki seçim birlikte değişir.
  static Future<void> choose(String id) async {
    final gen = ++_generation;
    GlobalFilter.setLeague(id);
    // Seçici penceresinde seçilen bölge (grup) yeni turnuvayla gelir.
    final pg = _pendingGroup;
    _pendingGroup = null;
    if (pg != null && pg.league == id) GlobalFilter.setGroup(pg.group);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_isRealUser) {
        final uid = Me.id!;
        final own = myLeagues.value.any((c) => c.id == id && c.isOwn);
        // Kendi turnuvası kalıcı seçim; diğerine bakmak yalnız bu oturumda.
        _sessionPick = own ? null : (uid: uid, id: id);
        if (own) await prefs.setString(_kChosen(uid), id);
      } else {
        // Misafirin son turnuvası (açılışta bu turnuvayla gelir).
        await prefs.setString(_kGuestLeague, id);
      }
      await _apply(id, gen: gen);
    } catch (e) {
      debugPrint('Turnuva seçilemedi: $e');
    }
  }

  /// Kodla erişim verilen turnuvayı mevcut kullanıcı için seçer.
  /// Bu seçim yalnızca o hesaba veya misafir cihazına kaydedilir.
  static Future<void> selectAfterAccessCode(String leagueId) async {
    final id = leagueId.trim();
    if (id.isEmpty) return;

    final gen = ++_generation;
    final prefs = await SharedPreferences.getInstance();
    final realUser = _isRealUser;
    if (realUser) {
      final uid = Me.id!;
      _sessionPick = (uid: uid, id: id);
      await prefs.setString(_kChosen(uid), id);
    } else {
      await prefs.setString(_kGuestLeague, id);
    }

    await _apply(id, gen: gen);

    try {
      final choices = await _loadMyLeagues(guest: !realUser);
      if (gen == _generation) {
        _setLeagues(choices);
        if (realUser) _leaguesLoadedFor = Me.id;
      }
    } catch (e) {
      debugPrint('Turnuva seçici listesi güncellenemedi: $e');
    }
  }

  /// Seçici sıralaması (my_league_directory): rol sırası, takım adı,
  /// son 7 gün aktif kullanıcı, aktif sezon sayısı. Okunamazsa boş (liste
  /// eski kuralla sıralanır).
  static Future<Map<String, Map<String, dynamic>>> _loadDirectory() async {
    try {
      final res = await _sb.rpc('my_league_directory');
      return {
        for (final r in (res as List? ?? const []))
          (r as Map)['league_id'].toString(): Map<String, dynamic>.from(r),
      };
    } catch (e) {
      debugPrint('Turnuva dizini okunamadı: $e');
      return const {};
    }
  }

  /// Kişinin turnuvaları: admin ve misafir tüm aktif turnuvalar (gizli
  /// turnuvalar veritabanı kuralıyla misafire gelmez), diğerleri
  /// my_league_ids: kendi turnuvaları (my_own_league_ids: oyuncu, sorumlu,
  /// kurucu, bölge, gözlemci, takipçi) üstte, herkese açık olanlar altta.
  static Future<List<LeagueChoice>> _loadMyLeagues({bool guest = false}) async {
    final admin = !guest && await _sb.rpc('is_admin') == true;
    BasketballGate.isAdmin = admin;
    AppStyle.isAdmin.value = admin;
    final all = guest || admin;
    var query = _sb.from('leagues').select('$_themeCols, status');
    Set<String>? own;
    if (!all) {
      List<String> ids(dynamic res) =>
          (res as List? ?? const []).map((e) => e.toString()).toList();
      final res = await Future.wait([
        _sb.rpc('my_league_ids'),
        _sb.rpc('my_own_league_ids'),
      ]);
      final visible = ids(res[0]);
      own = ids(res[1]).toSet();
      if (visible.isEmpty) return const [];
      query = query.inFilter('id', visible);
    }
    final results = await Future.wait<dynamic>([
      query.order('name'),
      _loadDirectory(),
    ]);
    final rows = results[0] as List<dynamic>;
    final dir = results[1] as Map<String, Map<String, dynamic>>;
    // Seçicideki turnuvaların tema bilgisi: seçimde sunucu beklenmeden
    // anında uygulanır.
    for (final r in rows) {
      _themeRows[r['id'].toString()] = Map<String, dynamic>.from(r);
    }
    final list = [
      for (final r in rows)
        if (r['status'] == 'active')
          LeagueChoice(
            id: r['id'].toString(),
            name: (r['name'] ?? '').toString(),
            logoUrl: (r['logo_url'] ?? '').toString(),
            isOwn: own == null || own.contains(r['id'].toString()),
            sport: Sport.parse(r['sport']),
            rank:
                (dir[r['id'].toString()]?['rank'] as num?)?.toInt() ??
                (own != null && own.contains(r['id'].toString()) ? 2 : 4),
            teamName: (dir[r['id'].toString()]?['team_name'] ?? '').toString(),
            activeUsers:
                (dir[r['id'].toString()]?['active_users'] as num?)?.toInt() ??
                0,
            seasonCount:
                (dir[r['id'].toString()]?['active_seasons'] as num?)?.toInt() ??
                1,
          ),
    ];
    // Kendi turnuvaları önce (sıralama kararlı: kendi içinde ada göre).
    final sorted = [
      ...list.where((c) => c.isOwn),
      ...list.where((c) => !c.isOwn),
    ];
    return sorted;
  }

  /// Bant seçicisinin listesi: tek turnuva varsa seçici görünmez (boş). Seçim
  /// ise tam listeden ([_allLeagues]) yapılır; tek açık turnuvayı gören taraftar ve misafir
  /// de o turnuvayla açılır (2026-11-20: liste boş sayılınca hiç turnuva
  /// seçilmiyor, menüde turnuva kartı ve Turnuva Teması çıkmıyordu).
  ///
  /// Basketbol: kapı kapalıysa basketbol turnuvaları listeye hiç girmez;
  /// açıksa seçici yalnız seçili turnuvanın sporundaki turnuvaları gösterir
  /// (menüdeki Futbol | Basketbol seçimi sporu değiştirir). Basketbol
  /// turnuvası olmayan kişide liste eskisiyle birebir aynıdır.
  static void _setLeagues(List<LeagueChoice> all) {
    _rawLeagues = all;
    final gated = _gated(all);
    _allLeagues = gated;
    final sport = theme.value?.sport ?? Sport.football;
    final shown = [
      for (final c in gated)
        if (c.sport == sport) c,
    ];
    myLeagues.value = shown.length < 2 ? const [] : shown;
    sportsAvailable.value = {for (final c in gated) c.sport};
  }

  static void _refilter() {
    _setLeagues(_rawLeagues);
    // Basketbol gizlendi, seçili turnuva basketbolsa futbola dön.
    if (!BasketballGate.on && currentSport == Sport.basketball) {
      unawaited(chooseSport(Sport.football));
    }
  }

  static List<LeagueChoice> _gated(List<LeagueChoice> all) => BasketballGate.on
      ? all
      : [
          for (final c in all)
            if (c.sport != Sport.basketball) c,
        ];

  /// Kapıdan önceki ham liste (kapı değişince yeniden süzmek için).
  static List<LeagueChoice> _rawLeagues = const [];

  /// Seçilebilir turnuvaların tamamı (tek turnuva da dahil; kapıya göre
  /// süzülmüş, iki spor birlikte).
  static List<LeagueChoice> _allLeagues = const [];

  /// Kişinin seçebileceği turnuvaların sporları (menüdeki seçim için).
  static final sportsAvailable = ValueNotifier<Set<String>>(const {});

  /// Seçili turnuvanın sporu.
  static String get currentSport => theme.value?.sport ?? Sport.football;

  /// Bir turnuvanın sporu (kişinin listesindeki turnuvalardan; bilinmiyorsa
  /// futbol). Ekran yönlendirmesi bununla yapılır: kapı kapalıyken basketbol
  /// turnuvası listede olmadığı için her şey futbol açılır.
  static String sportOf(String? leagueId) {
    if (leagueId == null || leagueId.isEmpty) return Sport.football;
    if (theme.value?.leagueId == leagueId) return currentSport;
    for (final c in _allLeagues) {
      if (c.id == leagueId) return c.sport;
    }
    return Sport.football;
  }

  static bool isBasketball(String? leagueId) =>
      sportOf(leagueId) == Sport.basketball;

  /// Menüdeki Futbol | Basketbol seçimi: o spordaki turnuvaya geçer (kendi
  /// turnuvası önce). Turnuva yoksa false.
  static Future<bool> chooseSport(String sport) async {
    if (sport == currentSport) return true;
    final list = [
      for (final c in _allLeagues)
        if (c.sport == sport) c,
    ];
    if (list.isEmpty) return false;
    // O sporda en son açık olan turnuva (2026-12-01: basketbola geçip
    // dönünce Champions yerine başka turnuva açılıyordu); yoksa sıraya göre
    // ilk (yönettiği → oynadığı → takip → diğer).
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_kLastBySport(sport));
    final ordered = [...list]
      ..sort((a, b) {
        final r = a.rank.compareTo(b.rank);
        if (r != 0) return r;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final pick = ordered.firstWhere(
      (c) => c.id == last,
      orElse: () => ordered.first,
    );
    await choose(pick.id);
    return true;
  }

  static String _kLastBySport(String sport) => 'last_league_$sport';

  /// Giriş ekranında seçilen spor: turnuva listesi gelince o spora geçer
  /// (o sporda turnuvası yoksa bir şey yapmaz; en fazla 20 sn bekler).
  static Future<void> chooseSportWhenReady(String sport) async {
    if (sport == currentSport) return;
    if (await chooseSport(sport)) return;
    final done = Completer<void>();
    void check() {
      if (sportsAvailable.value.contains(sport) && !done.isCompleted) {
        done.complete();
      }
    }

    sportsAvailable.addListener(check);
    try {
      check();
      await done.future.timeout(const Duration(seconds: 20));
      await chooseSport(sport);
    } catch (_) {
    } finally {
      sportsAvailable.removeListener(check);
    }
  }

  /// Misafir bir turnuvayı seçip baktığında: uygulama o turnuvaya bürünür.
  /// Giriş yapmış kişide tema kendi turnuvasında kalır.
  static Future<void> noteViewed(String? leagueId) async {
    if (_isRealUser || (leagueId ?? '').isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_kGuestLeague) == leagueId) return;
      await prefs.setString(_kGuestLeague, leagueId!);
      await _apply(leagueId);
    } catch (_) {}
  }

  static ({String league, String? group})? _pendingGroup;

  /// Sezon/bölge penceresinde seçilen bölge: turnuva zaten açıksa hemen,
  /// değilse [choose] ile birlikte uygulanır.
  static void requestGroup(String leagueId, String? groupId) {
    if (currentLeagueId.value == leagueId) {
      _pendingGroup = null;
      if (groupId != null) GlobalFilter.setGroup(groupId);
    } else {
      _pendingGroup = (league: leagueId, group: groupId);
    }
  }

  /// Turnuvanın ana rengi (seçici listesiyle okunan tema satırından).
  static Color? themeColorOf(String leagueId) {
    final row = _themeRows[leagueId];
    return row == null ? null : TournamentTheme.fromRow(row)?.primary;
  }

  /// Turnuva tema satırları (seçici listesiyle birlikte okunur).
  static final Map<String, Map<String, dynamic>> _themeRows = {};
  static const _themeCols =
      'id, name, short_name, logo_url, theme_primary, theme_secondary, '
      'instagram_url, facebook_url, youtube_url, website_url, sport, '
      'style_family, style_watermark, band_white';

  static Future<void> _apply(String? leagueId, {int? gen}) async {
    TournamentTheme? next;
    var cached = false;
    if ((leagueId ?? '').isNotEmpty) {
      // Listede olan turnuva anında (2026-12-01: bantta seçim bazen
      // gecikiyor / bağlantı düşünce hiç olmuyordu); güncel bilgi arkadan
      // _reloadTheme ile gelir.
      var row = _themeRows[leagueId];
      cached = row != null;
      row ??= await _sb
          .from('leagues')
          .select(_themeCols)
          .eq('id', leagueId!)
          .maybeSingle();
      if (row != null) {
        _themeRows[leagueId!] = row;
        next = TournamentTheme.fromRow(row);
      }
      // Misafirin son turnuvası artık okunamıyor (gizli turnuvanın kodu bu
      // oturumda yok, silinmiş…): bant genel kimliğe düşmesin, varsayılan
      // turnuvaya geçilir.
      if (row == null && !_isRealUser) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_kGuestLeague);
        final fallback = await _defaultLeague(_allLeagues);
        if (fallback != null && fallback != leagueId) {
          return _apply(fallback, gen: gen);
        }
      }
    }
    // Bu arada daha yeni bir refresh başladıysa onun sonucu geçerli.
    if (gen != null && gen != _generation) return;
    final sportChanged =
        (theme.value?.sport ?? Sport.football) !=
        (next?.sport ?? Sport.football);
    theme.value = next;
    currentLeagueId.value = (leagueId ?? '').isEmpty ? null : leagueId;
    if (sportChanged) _refilter();
    // Diğer ekranlar da bu turnuvayla açılsın.
    if (leagueId != null && leagueId.isNotEmpty) {
      GlobalFilter.setLeague(leagueId);
    }
    final prefs = await SharedPreferences.getInstance();
    if (next == null) {
      await prefs.remove(_kTheme);
    } else {
      await prefs.setString(_kTheme, jsonEncode(next.toJson()));
      // Spor değiştirip dönünce bu turnuva açılsın.
      await prefs.setString(_kLastBySport(next.sport), next.leagueId);
    }
    if (cached && leagueId != null) {
      _themeCheckedAt = DateTime.now();
      unawaited(_reloadTheme(leagueId));
    }
  }
}

/// Bant seçicisindeki bir turnuva.
@immutable
class LeagueChoice {
  const LeagueChoice({
    required this.id,
    required this.name,
    required this.logoUrl,
    this.isOwn = true,
    this.sport = Sport.football,
    this.rank = 4,
    this.teamName = '',
    this.activeUsers = 0,
    this.seasonCount = 1,
  });

  /// Sunucudaki sıra: 1 yönettiği, 2 oynadığı, 3 takip ettiği, 4 diğer.
  final int rank;

  /// Yönettiği / oynadığı takım (alt satır).
  final String teamName;

  /// Son 7 günde uygulamayı açan oyuncu / sorumlu / takipçi sayısı.
  final int activeUsers;

  /// Aktif sezon (kategori) sayısı; 2+ ise seçimde sezon penceresi.
  final int seasonCount;

  /// Takip anlık değişebildiği için 3/4 cihazdaki takip listesinden.
  int rankWith(Set<String> followed) =>
      rank <= 2 ? rank : (followed.contains(id) ? 3 : 4);

  /// Turnuvanın sporu (leagues.sport).
  final String sport;

  final String id;
  final String name;
  final String logoUrl;

  /// Kişinin kendi turnuvası mı (false: yalnız herkese açık olduğu için
  /// listede; seçicide "Diğer turnuvalar" altında).
  final bool isOwn;
}
