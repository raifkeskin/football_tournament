import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'active_tournament.dart';
import 'app_settings.dart';
import 'league_photos.dart';
import 'data_versions.dart';
import 'league_access.dart';
import 'league_scope.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    as sb; // Supabase çakışmasını önlemek için alias
import '../push/push_service.dart';
import 'error_reporter.dart';
import 'view_as.dart';
import '../utils/app_activity.dart';

const _kRememberMeKey = 'auth_remember_me';

/// Parmak izi / Face ID ile girildi: arka planda sistem uygulamayı kapatsa
/// da oturum korunur; uzun süre sonra açılışta giriş ekranı gelir.
const _kBioSessionKey = 'auth_bio_session';

/// Uygulamanın arka plana alındığı an (ms). Ön plana dönünce silinir.
/// Açılışta varsa: uygulama arka plandayken kapanmış demektir.
const _kBackgroundAtKey = 'auth_background_at';

/// Parmak izi oturumu: arka planda kapanan uygulama bu süre içinde
/// açılırsa kaldığı oturumla devam eder.
const _kBioResumeWindow = Duration(minutes: 60);

/// Kullanıcının sorumlu olduğu takım (sezon bazında, `team_managers`).
@immutable
class ManagedTeam {
  const ManagedTeam({required this.seasonId, required this.teamId});

  final String seasonId;
  final String teamId;
}

@immutable
class AppSessionState {
  const AppSessionState({
    required this.user,
    required this.isAdmin,
    required this.role,
    required this.teamId,
    required this.phone,
    required this.isLoading,
    this.displayName,
    this.playerId,
    this.ownedLeagueIds = const <String>{},
    this.managedTeams = const <ManagedTeam>[],
    this.ownedRegions = const <OwnedRegion>[],
    String? photoUrl,
    this.photoLeagueId,
    this.refereeId,
  }) : _photoUrl = photoUrl;

  static const _unset = Object();

  // Artık Supabase'in User objesini taşıyoruz
  final sb.User? user;
  final bool isAdmin;
  final String role; // admin, owner, region, manager, player, user
  final String? teamId;
  final String phone;
  final bool isLoading;
  final String? displayName;

  /// Kullanıcıya bağlı oyuncu kaydı (`players.auth_uid`).
  final String? playerId;

  /// Sahibi olduğu turnuvalar (`league_owners`).
  final Set<String> ownedLeagueIds;

  /// Sorumlu olduğu takımlar (`team_managers`).
  final List<ManagedTeam> managedTeams;

  /// Sorumlu olduğu bölgeler (`region_owners`).
  final List<OwnedRegion> ownedRegions;

  /// Genel profil fotoğrafı (futbolcuda `players.photo_url`, değilse
  /// `app_users.photo_url`).
  final String? _photoUrl;

  /// Genel fotoğraf bir turnuvanın fotoğrafıysa o turnuva (null = kişinin
  /// kendi fotoğrafı; bkz. [LeaguePhotos]).
  final String? photoLeagueId;

  /// Kişinin kendi yüklediği fotoğraf (turnuva fotoğrafı değil).
  String? get ownPhotoUrl =>
      (photoLeagueId ?? '').isEmpty ? _photoUrl : null;

  /// Gösterilen profil fotoğrafı: futbolcuda seçili turnuvanın fotoğrafı,
  /// yoksa kişinin kendi fotoğrafı; başka turnuvada çekilen gösterilmez.
  String? get photoUrl {
    final pid = playerId;
    if (pid == null || pid.isEmpty) return _photoUrl;
    return LeaguePhotos.pick(
      pid,
      url: _photoUrl,
      urlLeagueId: photoLeagueId,
      leagueId: LeaguePhotos.selectedLeagueId,
    );
  }

  /// Hesabın hakem kaydı (`referees`; giriş telefonu hakem telefonu).
  final String? refereeId;
  bool get isReferee => refereeId != null;

  bool get isManager => role == 'manager';
  bool get isLeagueOwner => ownedLeagueIds.isNotEmpty;
  bool get isRegionOwner => ownedRegions.isNotEmpty;

  /// Profilde yönetim paneli: admin, kurucu başkan, bölge sorumlusu.
  bool get hasManagementPanel => isAdmin || isLeagueOwner || isRegionOwner;

  /// Onay ekranını görebilir mi? (Talepler RLS ile zaten süzülür.)
  bool get canReviewApprovals => isAdmin || isLeagueOwner || isRegionOwner;

  /// Panelde görünen turnuvalar: sahibi olduğu + bölgesi olan turnuvalar.
  /// Admin için null (hepsi).
  Set<String>? get panelLeagueIds => isAdmin
      ? null
      : {...ownedLeagueIds, for (final r in ownedRegions) r.leagueId};

  /// Bu sezonda sorumlu olduğu bölgeler (kurucu/admin için boş).
  List<OwnedRegion> regionsInSeason(String seasonId) => [
    for (final r in ownedRegions)
      if (r.seasonId == seasonId) r,
  ];

  /// Bölgeyi yönetebilir mi?
  bool canManageRegion(String? leagueId, String? regionId) =>
      canManageLeague(leagueId) ||
      (regionId != null && ownedRegions.any((r) => r.id == regionId));

  /// Turnuvanın afişlerini (krallık, cezalılar) paylaşabilir mi: admin,
  /// kurucu ve o turnuvada bölgesi olan bölge sorumlusu.
  bool canSharePosters(String? leagueId) =>
      canManageLeague(leagueId) ||
      (leagueId != null && ownedRegions.any((r) => r.leagueId == leagueId));

  /// Turnuvayı yönetebilir mi? Admin her turnuvayı, sahibi kendisininkini.
  bool canManageLeague(String? leagueId) =>
      isAdmin || (leagueId != null && ownedLeagueIds.contains(leagueId));

  bool managesTeam(String? seasonId, String? teamId) =>
      managedTeams.any((t) => t.seasonId == seasonId && t.teamId == teamId);

  AppSessionState copyWith({
    Object? user = _unset,
    bool? isAdmin,
    String? role,
    Object? teamId = _unset,
    String? phone,
    bool? isLoading,
    Object? displayName = _unset,
    Object? playerId = _unset,
    Set<String>? ownedLeagueIds,
    List<ManagedTeam>? managedTeams,
    List<OwnedRegion>? ownedRegions,
    Object? photoUrl = _unset,
    Object? photoLeagueId = _unset,
    Object? refereeId = _unset,
  }) {
    return AppSessionState(
      user: identical(user, _unset) ? this.user : user as sb.User?,
      isAdmin: isAdmin ?? this.isAdmin,
      role: role ?? this.role,
      teamId: identical(teamId, _unset) ? this.teamId : teamId as String?,
      phone: phone ?? this.phone,
      isLoading: isLoading ?? this.isLoading,
      displayName: identical(displayName, _unset)
          ? this.displayName
          : displayName as String?,
      playerId: identical(playerId, _unset)
          ? this.playerId
          : playerId as String?,
      ownedLeagueIds: ownedLeagueIds ?? this.ownedLeagueIds,
      managedTeams: managedTeams ?? this.managedTeams,
      ownedRegions: ownedRegions ?? this.ownedRegions,
      photoUrl: identical(photoUrl, _unset)
          ? _photoUrl
          : photoUrl as String?,
      photoLeagueId: identical(photoLeagueId, _unset)
          ? this.photoLeagueId
          : photoLeagueId as String?,
      refereeId: identical(refereeId, _unset)
          ? this.refereeId
          : refereeId as String?,
    );
  }
}

/// Bölge sorumluluğu: bölge + sezonu + turnuvası.
@immutable
class OwnedRegion {
  const OwnedRegion({
    required this.id,
    required this.name,
    required this.seasonId,
    required this.leagueId,
  });

  final String id;
  final String name;
  final String seasonId;
  final String leagueId;
}

class AppSessionController extends ValueNotifier<AppSessionState> {
  final sb.SupabaseClient _supabase;

  StreamSubscription<sb.AuthState>? _sub;
  StreamSubscription<List<Map<String, dynamic>>>? _profileSub;

  AppSessionController({sb.SupabaseClient? supabase})
    : _supabase = supabase ?? sb.Supabase.instance.client,
      super(
        AppSessionState(
          user: (supabase ?? sb.Supabase.instance.client).auth.currentUser,
          isAdmin: false,
          role: 'user',
          teamId: null,
          phone: '',
          isLoading: true,
        ),
      ) {
    // Akışı Supabase Auth değişikliklerine kaydırdık
    _sub = _supabase.auth.onAuthStateChange.listen((data) {
      if (data.event == sb.AuthChangeEvent.signedOut) {
        // Adminin kendi oturumu kapandı: gözlem de biter.
        if (ViewAs.isOn) ViewAs.end();
        _checkSessionLost();
      }
      final real = data.session?.user;
      // Gözlemde (token yenileme vb.) uygulama seçilen kişiyle kalır.
      _onAuthChanged(real == null ? null : (ViewAs.isOn ? Me.user : real));
    });
    // Kullanıcı Gözünden Gör açılıp kapanınca uygulama o kişiyle kurulur.
    ViewAs.target.addListener(_onViewAsChanged);
    AppActivity.foreground.addListener(_onForegroundChanged);
    DataVersions.accessEpoch.addListener(_onAccessChanged);
    // Profil fotoğrafı seçili turnuvaya göre (bkz. [LeaguePhotos]).
    ActiveTournament.currentLeagueId.addListener(_onPhotoContext);
    LeaguePhotos.version.addListener(_onPhotoContext);

    // İlk açılışta mevcut kullanıcıyı kontrol et
    _onAuthChanged(_supabase.auth.currentUser);
  }

  /// Uygulama açılışında çağrılır: "Beni Hatırla" işaretlenmeden açılmış bir
  /// oturum varsa kapatılır; böylece uygulama giriş ekranıyla açılır.
  /// (Supabase oturumu cihazda kalıcı sakladığı için bu kontrol gerekli.)
  static Future<void> enforceRememberMe() async {
    final auth = sb.Supabase.instance.client.auth;
    if (auth.currentSession == null) return;
    // Kodla turnuva takip eden misafirin isimsiz oturumu korunur.
    if (auth.currentUser?.isAnonymous ?? false) return;
    var remember = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      remember = prefs.getBool(_kRememberMeKey) ?? false;
      // Parmak izi / Face ID girişi: uygulama arka plandayken kapandıysa
      // (sistem bellek için kapattı) ve çok beklenmediyse oturum sürer.
      final bgAt = prefs.getInt(_kBackgroundAtKey);
      if (!remember &&
          (prefs.getBool(_kBioSessionKey) ?? false) &&
          bgAt != null) {
        final away = DateTime.now().millisecondsSinceEpoch - bgAt;
        remember = away >= 0 && away < _kBioResumeWindow.inMilliseconds;
      }
      await prefs.remove(_kBackgroundAtKey);
    } catch (_) {}
    if (remember) return;
    // Web'de "Beni Hatırla" işaretsiz giriş ortak bilgisayar sayılır:
    // hesabın tarayıcıda saklanan kopyaları da silinir. Telefonda kalır
    // (kişisel cihaz; yeniden girişte ekran beklemeden gelir).
    if (kIsWeb) await VersionedCache.purgeAccount();
    try {
      await auth.signOut();
    } catch (_) {}
  }

  static Future<void> setRememberMe(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kRememberMeKey, value);
    } catch (_) {}
  }

  /// Giriş parmak izi / Face ID ile mi yapıldı (bkz. [enforceRememberMe]).
  static Future<void> setBiometricSession(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kBioSessionKey, value);
    } catch (_) {}
  }

  void _onViewAsChanged() {
    if (_supabase.auth.currentUser == null) return;
    _onAuthChanged(Me.user);
  }

  /// Arka plana geçiş anı saklanır; ön plana dönünce silinir.
  void _onForegroundChanged() {
    final fg = AppActivity.foreground.value;
    SharedPreferences.getInstance()
        .then((prefs) {
          if (fg) {
            prefs.remove(_kBackgroundAtKey);
          } else {
            prefs.setInt(
              _kBackgroundAtKey,
              DateTime.now().millisecondsSinceEpoch,
            );
          }
        })
        .catchError((_) => null);
  }

  /// Oturum kullanıcı çıkış yapmadan kapandı (ör. arka plandan dönüşte
  /// oturum yenilenemedi): açık ekran misafir yetkisiyle kalmasın, giriş
  /// ekranına gidilir. main.dart'ta atanır.
  static VoidCallback? onSessionLost;

  /// Kullanıcının kendi çıkışı (Çıkış yap, hesap silme, şifre sıfırlama).
  bool _signingOut = false;

  void _checkSessionLost() {
    final prev = value.user;
    if (_signingOut || prev == null || prev.isAnonymous) return;
    // Kısa bir bekleme: oturum hemen geri geldiyse (yeniden giriş) dokunma.
    Future<void>.delayed(const Duration(milliseconds: 800), () {
      final now = _supabase.auth.currentUser;
      if (_signingOut || (now != null && !now.isAnonymous)) return;
      ErrorReporter.report(
        StateError('Oturum kendiliğinden kapandı'),
        StackTrace.current,
        context: 'auth',
      );
      onSessionLost?.call();
    });
  }

  /// Bu çalışmada kullanıcı kendi çıkış yaptı mı (yalnız bellekte; uygulama
  /// yeniden açılınca sıfırlanır). Giriş ekranı parmak izini o zaman
  /// kendiliğinden açmaz, düğme durur.
  static bool signedOutThisRun = false;

  Future<void> signOut() async {
    // Gözlemde Çıkış yalnız gözlemi bitirir; adminin oturumu kapanmaz.
    if (ViewAs.isOn) {
      await ViewAs.onEnd?.call();
      return;
    }
    signedOutThisRun = true;
    _signingOut = true;
    await setRememberMe(false);
    await setBiometricSession(false);
    // Oturum kapanmadan (yetki varken) bu cihazın bildirim kaydı silinir.
    await PushService.onSignOut();
    // Kullanıcı kendi çıkış yaptı: hesabın cihazda saklanan kopyaları
    // (fikstür, haber, bitmiş maçlar) silinir; ortak cihazda / tarayıcıda
    // kalmasın.
    await VersionedCache.purgeAccount();
    try {
      await _supabase.auth.signOut();
    } catch (e) {
      // ignore
    } finally {
      _onAuthChanged(null);
      // Akıştaki signedOut olayı işlendikten sonra bayrak iner.
      Future<void>.delayed(const Duration(seconds: 2), () {
        _signingOut = false;
      });
    }
  }

  String? _resolveEmailFromPhoneInput(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final compact = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (compact.contains('@')) return compact;

    final digits = compact.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;

    if (digits.length == 10) {
      return '$digits@masterclass.com';
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return '${digits.substring(1)}@masterclass.com';
    }
    return null;
  }

  /// Giriş yapmış kişinin şifresi doğru mu (ör. profilde parmak izi girişini
  /// açarken). Aynı hesapla yeniden giriş yapılır; oturum değişmez.
  Future<bool> checkPassword(String phone, String password) async {
    final raw = phone.trim();
    if (raw.isEmpty || password.isEmpty) return false;
    try {
      final email = _resolveEmailFromPhoneInput(raw);
      final res = email != null
          ? await _supabase.auth.signInWithPassword(
              email: email,
              password: password,
            )
          : await _supabase.auth.signInWithPassword(
              phone: raw,
              password: password,
            );
      return res.user?.id == _supabase.auth.currentUser?.id;
    } catch (_) {
      return false;
    }
  }

  Future<void> signInWithPhonePassword({
    String? phoneInput,
    String? phone,
    required String password,
    bool rememberMe = false,
  }) async {
    final raw = (phoneInput ?? phone ?? '').trim();
    if (raw.isEmpty) {
      throw ArgumentError('phone boş olamaz');
    }

    final email = _resolveEmailFromPhoneInput(raw);
    if (email != null) {
      await _supabase.auth.signInWithPassword(email: email, password: password);
    } else {
      await _supabase.auth.signInWithPassword(phone: raw, password: password);
    }
    // Geçici şifreyle girişte "Beni Hatırla", kullanıcı kendi şifresini
    // belirleyince uygulanır (ResetPasswordScreen).
    await setRememberMe(rememberMe && !mustChangePassword);
    await _saveLastLoginPhone(raw);
  }

  /// Son başarılı girişin telefonu: çıkış yapılsa da cihazda kalır, giriş
  /// ekranında telefon alanı dolu gelir.
  static const lastLoginPhoneKey = 'last_login_phone';

  static Future<void> _saveLastLoginPhone(String input) async {
    final d = input.replaceAll(RegExp(r'\D'), '');
    if (d.length < 10) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(lastLoginPhoneKey, d.substring(d.length - 10));
    } catch (_) {}
  }

  /// Girişten sonra: kişinin profili (rol, oyuncu kaydı) yüklenene kadar
  /// bekler; ekranlar ara içerik göstermeden doğrudan açılsın.
  Future<void> waitForProfile(
    String uid, {
    Duration timeout = const Duration(seconds: 8),
  }) {
    bool ready() => value.user?.id == uid && !value.isLoading;
    if (ready()) return Future.value();
    final done = Completer<void>();
    void check() {
      if (ready() && !done.isCompleted) done.complete();
    }

    addListener(check);
    return done.future
        .timeout(timeout, onTimeout: () {})
        .whenComplete(() => removeListener(check));
  }

  /// Admin onayıyla verilen geçici şifreyle giriş yapıldıysa true.
  bool get mustChangePassword =>
      _supabase.auth.currentUser?.userMetadata?['must_change_password'] == true;

  Future<bool> signInSuperAdminBackdoor({required String password}) async {
    final pwd = password.trim();
    if (pwd.isEmpty) return false;

    const adminEmails = <String>[
      'admin@masterclass.com',
      'masterclass@masterclass.com',
    ];

    for (final email in adminEmails) {
      try {
        await _supabase.auth.signInWithPassword(email: email, password: pwd);
        if (_supabase.auth.currentUser != null) {
          // Admin girişi her zaman hatırlanır.
          await setRememberMe(true);
          value = value.copyWith(isAdmin: true, role: 'super_admin');
          return true;
        }
      } catch (_) {}
    }

    // Firestore fallback was removed. Supabase Auth MUST succeed.
    return false;
  }

  /// Kişi kendi fotoğrafını değiştirdi (turnuva fotoğrafı değil).
  void setPhotoUrl(String? url) {
    value = value.copyWith(photoUrl: url, photoLeagueId: null);
  }

  /// Seçili turnuva ya da fotoğraf haritası değişince gösterilen profil
  /// fotoğrafı değiştiyse ekranlar yeniden çizilir.
  String? _shownPhoto;
  void _onPhotoContext() {
    unawaited(LeaguePhotos.ensure(LeaguePhotos.selectedLeagueId));
    final p = value.photoUrl;
    if (p == _shownPhoto) return;
    _shownPhoto = p;
    if ((value.playerId ?? '').isNotEmpty) value = value.copyWith();
  }

  void setAdmin(bool isAdmin) {
    value = value.copyWith(isAdmin: isAdmin);
  }

  /// Son görülen oturum kimliği; değişince ekranlar verilerini baştan okur
  /// (gizli turnuvaların görünürlüğü kişiye göre değişir).
  String? _lastAuthId = '';

  Future<void> _onAuthChanged(sb.User? authUser) async {
    if (authUser?.id != _lastAuthId) {
      final first = _lastAuthId == '';
      _lastAuthId = authUser?.id;
      if (!first) LeagueAccess.bump();
      // Yeni giriş: profil yüklenene kadar ekranlar eski (misafir) bilgiyle
      // ara içerik göstermesin.
      if (!first && authUser != null && !authUser.isAnonymous) {
        value = value.copyWith(user: authUser, isLoading: true);
      }
      // Uygulama kişinin turnuvasının kimliğine bürünür (giriş/çıkışta).
      ActiveTournament.refresh();
      // Çıkışta cihazdaki kodlarla isimsiz takip; girişte hesaba taşınır.
      if ((authUser == null || !authUser.isAnonymous) &&
          !ViewAs.isOn &&
          AppSettings.privateLeaguesEnabled.value) {
        LeagueAccess.restoreFollows().then((changed) {
          if (changed && authUser != null) LeagueAccess.bump();
          // Kodla takip edilen gizli turnuvalar ancak şimdi okunabilir:
          // bant / turnuva listesi yeniden belirlensin.
          if (changed) ActiveTournament.refresh();
        });
      }
    }
    // İsimsiz (kodla takip eden) oturum arayüzde misafir sayılır.
    final user = (authUser?.isAnonymous ?? false) ? null : authUser;
    if (user == null) {
      _profileSub?.cancel();
      LeagueScope.ids.value = null; // misafir tüm turnuvaları görür
      value = value.copyWith(
        user: null,
        isAdmin: false,
        role: 'user',
        teamId: null,
        phone: '',
        isLoading: false,
        displayName: null,
        playerId: null,
        ownedLeagueIds: const <String>{},
        managedTeams: const <ManagedTeam>[],
        ownedRegions: const <OwnedRegion>[],
        photoUrl: null,
        refereeId: null,
      );
      return;
    }

    // Aynı kişide (token yenileme, uzun beklemeden dönüş) yetki sorgusu
    // geçici bir bağlantı hatasına düşerse mevcut yetkiler korunur; yoksa
    // admin bir an misafir gibi görünür ve listeler boşalır.
    final sameUser = value.user?.id == user.id && !value.isLoading;
    _roleLoadFailed = false;
    final isAdmin = await _checkAdmin(user);
    if (sameUser && _roleLoadFailed) return;
    _loadProfile(user, isAdmin, keepOnError: sameUser);
  }

  /// Yetki düşüşü bir kez yeniden okundu mu (tekrar döngüye girmesin).
  bool _downgradeRechecked = false;

  /// Yeni yetkiler mevcuttan dar mı (adminlik, turnuva, bölge ya da takım
  /// sorumluluğu kalktı mı)?
  bool _isDowngrade(
    bool isAdmin,
    Set<String> leagues,
    List<OwnedRegion> regions,
    List<ManagedTeam> teams,
  ) =>
      (value.isAdmin && !isAdmin) ||
      !leagues.containsAll(value.ownedLeagueIds) ||
      regions.length < value.ownedRegions.length ||
      teams.length < value.managedTeams.length;

  /// Yetki sorgularından biri hata verdi mi (son yüklemede).
  bool _roleLoadFailed = false;

  /// Yetkinin tek kaynağı veritabanı: `admins.user_id`. Veritabanı kuralları
  /// (RLS) da aynı tabloya baktığı için arayüz ile yetki birbirini tutar.
  Future<bool> _checkAdmin(sb.User user) async {
    try {
      final res = await _supabase
          .from('admins')
          .select('id')
          .eq('user_id', user.id)
          .limit(1);
      return res.isNotEmpty;
    } catch (_) {
      _roleLoadFailed = true;
      return false;
    }
  }

  Future<Set<String>> _loadOwnedLeagues(String uid) async {
    try {
      final res = await _supabase
          .from('league_owners')
          .select('league_id, leagues!inner(status)')
          .eq('user_id', uid)
          // Pasife alınan turnuvanın kurucu başkanlığı yetki saymaz.
          .eq('leagues.status', 'active');
      return res
          .map((r) => (r['league_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet();
    } catch (_) {
      _roleLoadFailed = true;
      return const <String>{};
    }
  }

  Future<List<OwnedRegion>> _loadOwnedRegions(String uid) async {
    try {
      final res = await _supabase
          .from('region_owners')
          .select(
            'season_regions(id, name, season_id, '
            'seasons(league_id, leagues(status)))',
          )
          .eq('user_id', uid);
      return [
        for (final r in res)
          if (r['season_regions'] is Map &&
              // Pasif turnuvadaki bölge sorumluluğu yetki saymaz.
              r['season_regions']['seasons']?['leagues']?['status'] !=
                  'passive')
            OwnedRegion(
              id: (r['season_regions']['id'] ?? '').toString(),
              name: (r['season_regions']['name'] ?? '').toString(),
              seasonId: (r['season_regions']['season_id'] ?? '').toString(),
              leagueId:
                  (r['season_regions']['seasons'] is Map
                          ? r['season_regions']['seasons']['league_id'] ?? ''
                          : '')
                      .toString(),
            ),
      ];
    } catch (_) {
      _roleLoadFailed = true;
      return const <OwnedRegion>[];
    }
  }

  Future<List<ManagedTeam>> _loadManagedTeams(String uid) async {
    try {
      final res = await _supabase
          .from('team_managers')
          .select('season_id, team_id')
          .eq('user_id', uid);
      return res
          .map(
            (r) => ManagedTeam(
              seasonId: (r['season_id'] ?? '').toString(),
              teamId: (r['team_id'] ?? '').toString(),
            ),
          )
          .toList();
    } catch (_) {
      _roleLoadFailed = true;
      return const <ManagedTeam>[];
    }
  }

  static String _raw10(String input) {
    var d = input.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('90') && d.length >= 12) d = d.substring(2);
    if (d.startsWith('0')) d = d.substring(1);
    if (d.length > 10) d = d.substring(d.length - 10);
    return d;
  }

  /// Profil bilgisi: önce `app_users` (auth_uid), sonra telefonla `players`.
  /// (Önceden var olmayan `users` tablosu dinleniyordu; isim/rol hep boştu.)
  Future<void> _loadProfile(
    sb.User user,
    bool isAdmin, {
    bool keepOnError = false,
  }) async {
    _profileSub?.cancel();

    // Giriş e-postası "5xxxxxxxxx@masterclass.com" biçiminde.
    final email = (user.email ?? '').trim();
    var phone = _raw10((user.phone ?? '').trim());
    if (phone.isEmpty && email.endsWith('@masterclass.com')) {
      phone = _raw10(email.split('@').first);
    }

    String? name;
    String? teamId;
    String? playerId;
    String? photoUrl;
    String? photoLeagueId;
    String? accountRole;

    final ownedLeagueIds = await _loadOwnedLeagues(user.id);
    final managedTeams = await _loadManagedTeams(user.id);
    final ownedRegions = await _loadOwnedRegions(user.id);
    if (keepOnError && _roleLoadFailed) return;
    // Aynı kişide yetki birden düştüyse (arka plandan dönüşte oturum
    // yenilenirken sorgu bir an yetkisiz çalışıp boş dönebilir) hemen
    // uygulanmaz: kısa bir beklemeden sonra bir kez daha okunur. Aksi halde
    // admin bir an misafir gibi görünür ve açık listeler boşalır.
    if (keepOnError &&
        !_downgradeRechecked &&
        _isDowngrade(isAdmin, ownedLeagueIds, ownedRegions, managedTeams)) {
      _downgradeRechecked = true;
      try {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (Me.id != user.id) return;
        await _onAuthChanged(user);
      } finally {
        _downgradeRechecked = false;
      }
      return;
    }
    if (keepOnError &&
        _isDowngrade(isAdmin, ownedLeagueIds, ownedRegions, managedTeams)) {
      ErrorReporter.report(
        StateError(
          'Oturum yetkisi düştü (${value.role} → '
          '${isAdmin
              ? 'admin'
              : ownedLeagueIds.isNotEmpty
              ? 'owner'
              : ownedRegions.isNotEmpty
              ? 'region'
              : managedTeams.isNotEmpty
              ? 'manager'
              : 'player'})',
        ),
        StackTrace.current,
        context: 'session',
      );
    }
    String? refereeId;
    try {
      final r = (await _supabase.rpc('my_referee_id') ?? '').toString();
      if (r.isNotEmpty && r != 'null') refereeId = r;
    } catch (_) {}

    try {
      final res = await _supabase
          .from('app_users')
          .select('name, phone, team_id, photo_url, role')
          .eq('auth_uid', user.id)
          .limit(1);
      if (res.isNotEmpty) {
        final r = res.first;
        accountRole = (r['role'] ?? '').toString().trim().toLowerCase();
        name = (r['name'] ?? '').toString().trim();
        teamId = r['team_id']?.toString();
        final ph = (r['photo_url'] ?? '').toString().trim();
        photoUrl = ph.isEmpty ? null : ph;
        final p = _raw10((r['phone'] ?? '').toString());
        if (phone.isEmpty) phone = p;
      }
    } catch (_) {}

    // Oyuncu kaydı: önce eşleşmiş kayıt (auth_uid), yoksa telefonla.
    try {
      var res = await _supabase
          .from('players')
          .select('id, name, surname, photo_url, photo_league_id')
          .eq('auth_uid', user.id)
          .limit(1);
      // Eşleşmemişse hesabın numarasıyla sunucu bulur (telefon tablodan
      // okunmaz).
      if (res.isEmpty && phone.isNotEmpty) {
        final mine = await _supabase.rpc('my_player_id');
        final id = (mine ?? '').toString();
        if (id.isNotEmpty) {
          res = await _supabase
              .from('players')
              .select('id, name, surname, photo_url, photo_league_id')
              .eq('id', id)
              .limit(1);
        }
      }
      if (res.isNotEmpty) {
        final r = res.first;
        playerId = (r['id'] ?? '').toString();
        final full = [
          (r['name'] ?? '').toString().trim(),
          (r['surname'] ?? '').toString().trim(),
        ].where((e) => e.isNotEmpty).join(' ');
        if ((name ?? '').isEmpty && full.isNotEmpty) name = full;
        // Futbolcu kaydı olan hesapta tek fotoğraf: futbolcu fotoğrafı
        // (Futbolcu ve Yönetim kartı aynı fotoğrafı gösterir).
        final pp = (r['photo_url'] ?? '').toString().trim();
        if (pp.isNotEmpty) {
          photoUrl = pp;
          final pl = (r['photo_league_id'] ?? '').toString().trim();
          photoLeagueId = pl.isEmpty ? null : pl;
        }
      }
    } catch (_) {}

    // Uygulama içinde rol kodları: admin, owner, manager, player.
    // Sorumluluk artık `team_managers`tan gelir; players.role metni
    // (Takım Sorumlusu / Her İkisi) yetki için kullanılmaz.
    final resolvedRole = isAdmin
        ? 'admin'
        : ownedLeagueIds.isNotEmpty
        ? 'owner'
        : ownedRegions.isNotEmpty
        ? 'region'
        : managedTeams.isNotEmpty
        ? 'manager'
        : accountRole == 'fan'
        ? 'fan'
        : 'player';

    if (Me.id != user.id) return; // bu arada çıkış / gözlem değişti
    value = value.copyWith(
      user: user,
      isAdmin: isAdmin,
      role: resolvedRole,
      teamId: teamId,
      phone: phone,
      displayName: (name ?? '').isEmpty ? null : name,
      playerId: (playerId ?? '').isEmpty ? null : playerId,
      ownedLeagueIds: ownedLeagueIds,
      managedTeams: managedTeams,
      ownedRegions: ownedRegions,
      photoUrl: photoUrl,
      photoLeagueId: photoLeagueId,
      refereeId: refereeId,
      isLoading: false,
    );
    // Admin, "Beni Hatırla" işaretlemese de hatırlanır.
    if (isAdmin && !ViewAs.isOn) await setRememberMe(true);
    await _loadLeagueScope(isAdmin);
  }

  /// Giriş yapan kişi (admin hariç) yalnızca kendi turnuvalarını görür.
  /// Kapsam değişince ana sekmeler verilerini yeniden kurar.
  Future<void> _loadLeagueScope(bool isAdmin) async {
    Set<String>? next;
    if (!isAdmin) {
      try {
        final res = await _supabase.rpc('my_league_ids');
        final list = [for (final x in (res as List? ?? const [])) x.toString()];
        next = list.isEmpty ? null : list.toSet();
      } catch (_) {
        next = null;
      }
    }
    final prev = LeagueScope.ids.value;
    final same =
        (prev == null && next == null) ||
        (prev != null &&
            next != null &&
            prev.length == next.length &&
            prev.containsAll(next));
    if (same) return;
    LeagueScope.ids.value = next;
    LeagueAccess.bump();
  }

  /// Rolleri ve turnuva kapsamını şimdi yeniden oku (ör. ödeme sonrası
  /// kurucu olunca).
  void refreshAccess() => _onAccessChanged();

  /// Sunucudaki yetki özeti değişti (ör. sorumlu atandı, gizli turnuvanın
  /// kadrosuna eklendi): roller ve turnuva kapsamı yeniden okunur; çıkış
  /// yapıp girmek gerekmez.
  void _onAccessChanged() {
    // Eski yetkiyle saklanan kişisel veri kopyaları cihazdan silinir.
    VersionedCache.purgePersonal();
    final user = Me.user;
    if (user == null || user.id != _lastAuthId) return;
    _onAuthChanged(user);
    ActiveTournament.refresh();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _profileSub?.cancel();
    ViewAs.target.removeListener(_onViewAsChanged);
    AppActivity.foreground.removeListener(_onForegroundChanged);
    DataVersions.accessEpoch.removeListener(_onAccessChanged);
    super.dispose();
  }
}

class AppSession extends InheritedNotifier<AppSessionController> {
  const AppSession({
    super.key,
    required AppSessionController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppSessionController of(BuildContext context) {
    final controller = context
        .dependOnInheritedWidgetOfExactType<AppSession>()
        ?.notifier;
    if (controller == null) {
      throw StateError('AppSession bulunamadı');
    }
    return controller;
  }
}
