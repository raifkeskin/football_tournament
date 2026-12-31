import 'core/services/app_text_size.dart';
import 'core/theme/app_fonts.dart';
import 'features/admin_panel/desk_login_screen.dart';
import 'features/admin_panel/match_desk_screen.dart';
import 'features/tournament/kura/kura_center_screen.dart';
import 'core/services/poster_consent.dart';
import 'core/widgets/video_fit.dart';
import 'core/widgets/keyboard_inset_guard.dart';
import 'core/widgets/app_snack_messenger.dart';
import 'core/widgets/match_photo_uploads.dart';
import 'core/services/screen_trail.dart';
import 'core/services/keyboard_dismiss_observer.dart';
import 'core/app_navigator.dart';
import 'core/utils/orientation_lock.dart';
import 'features/pro_scores/pro_standings.dart';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/home/screens/main_navigator.dart';
import 'features/home/home_warmup.dart';
import 'core/services/app_session.dart';
import 'core/services/active_tournament.dart';
import 'core/services/app_accent.dart';
import 'core/services/app_style.dart';
import 'core/widgets/admin_page.dart';
import 'core/services/app_client.dart';
import 'core/services/app_update.dart';
import 'core/services/app_settings.dart';
import 'core/services/home_order.dart';
import 'core/widgets/app_name_band.dart';
import 'core/widgets/app_logo.dart';
import 'core/widgets/web_safe_image.dart';
import 'core/widgets/web_responsive_frame.dart';
import 'core/utils/app_activity.dart';
import 'core/services/error_reporter.dart';
import 'core/push/native_push.dart';
import 'features/auth/password_input.dart';
import 'core/push/push_service.dart';
import 'core/services/notification_center.dart';
import 'core/services/access_guard.dart';
import 'core/services/view_as.dart';
import 'features/view_as/view_as_flow.dart';
import 'features/notifications/notification_router.dart';

bool _signedIn() {
  final user = Supabase.instance.client.auth.currentUser;
  return user != null && !user.isAnonymous;
}

bool _showLoginGate() {
  final user = Supabase.instance.client.auth.currentUser;
  final signedIn = user != null && !user.isAnonymous;
  return !signedIn && !GuestMode.chosen;
}

/// Uygulama giriş noktası.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Telefonda hep dik; tablette serbest.
  await OrientationLock.init();
  // Hatalar kaydedilir; ekran yerleşemezse "Bir sorun oluştu" kartı.
  ErrorReporter.init();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseAnonKey,
    // Yetki hataları (42501) nerede yakalanırsa yakalansın kayda düşer.
    httpClient: PermissionWatchClient(),
  );
  // Arka planda canlı bağlantılar kapansın (eşzamanlı bağlantı sınırı).
  AppActivity.start();
  // Zildeki okunmamış bildirim sayısı.
  NotificationCenter.start();

  // "Beni Hatırla" işaretlenmediyse önceki oturumu kapat: uygulama giriş
  // ekranıyla açılır.
  await AppSessionController.enforceRememberMe();
  await AppFonts.init();
  await HomeOrder.init();
  await AppSettings.load();
  // Kurulumun sürümü (admin İstatistikler); beklenmez.
  AppClient.start();
  // Mağazada yeni sürüm varsa uyarı / zorunlu güncelleme; beklenmez.
  AppUpdate.start();
  await PasswordKeyboard.load();
  await GuestMode.load();
  // Son turnuva teması hemen; kişiye göre güncel tema arkadan.
  await ActiveTournament.init(guestChosen: GuestMode.chosen);
  await AppAccent.init();
  AppStyle.init();
  // Afişlerde sosyal medya / tanıtım izni (arkada; beklemez).
  PosterConsent.ensureLoaded();
  await ProStandings.init();
  await AppTextSize.init();

  // Uygulama (Android/iOS): Firebase Cloud Messaging ile telefon bildirimi.
  if (NativePush.supported) {
    await NativePush.init();
    PushService.initNative();
  }
  // Telefon bildiriminden açıldıysa hedef ekran (ana ekran hazır olunca).
  NotificationRouter.init();
  runApp(const MyApp());
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  bool _hasNavigated = false;

  // Öğeler hafifçe yukarı kayarak belirir.
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Logo bant, menü ve afişlerde de anında çizilsin.
    AppLogo.precache(context);
  }

  @override
  void initState() {
    super.initState();
    // Dokunma beklenmez: ana sayfa hazırlanınca (en fazla ~2,5 sn)
    // kendiliğinden geçilir; ana sayfa ilk karede dolu açılır.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Future.wait([
        HomeWarmup.run(context, AppSession.of(context)),
        // Logo bir an görünsün (göz kırpar gibi geçmesin).
        Future<void>.delayed(const Duration(milliseconds: 500)),
      ]);
      if (mounted) _continueToApp();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _continueToApp() {
    if (_hasNavigated) return;
    _hasNavigated = true;

    // Oturum yoksa ve misafir seçimi yapılmadıysa önce giriş kapısı:
    // giriş yapan kişi uygulamayı kendi turnuvasıyla görür.
    final user = Supabase.instance.client.auth.currentUser;
    final signedIn = user != null && !user.isAnonymous;
    final showGate = !signedIn && !GuestMode.chosen;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            showGate ? const LoginScreen(gate: true) : const MainNavigator(),
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 350),
      ),
    );
    HomeWarmup.release();
  }

  Widget _reveal({required double start, required Widget child}) {
    final curve = CurvedAnimation(
      parent: _anim,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.15),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ActiveTournament.theme.value;
    const bgDark = Color(0xFF0F172A);
    const accent = Color(0xFF10B981);

    return Scaffold(
      backgroundColor: bgDark,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xCC0F172A),
                  Color(0x660F172A),
                  Color(0xF20F172A),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 3),
                // Kişinin turnuvası temalıysa açılış o turnuvanın logosu
                // ve adıyla; altında küçük uygulama adı.
                _reveal(
                  start: 0,
                  child: theme == null
                      ? const AppLogo(size: 150)
                      : WebSafeImage(
                          url: theme.logoUrl,
                          width: 170,
                          height: 170,
                          fit: BoxFit.contain,
                        ),
                ),
                const SizedBox(height: 28),
                if (theme != null || kShowAppName)
                  _reveal(
                    start: 0.15,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        theme?.name ?? kAppName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                _reveal(
                  start: 0.3,
                  child: Container(
                    width: 40,
                    height: 3,
                    decoration: BoxDecoration(
                      color: theme?.secondary ?? accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (theme == null || kShowAppName)
                  _reveal(
                    start: 0.4,
                    child: Text(
                      theme == null ? 'Hoş Geldiniz' : kAppName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                const Spacer(flex: 4),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ana tema ve başlangıç rotası — alt gezinme [MainNavigator] ile açılır.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppSessionController _sessionController = AppSessionController();
  // Yönetim ekranı yetki kapısı (not 8); tek örnek, her derlemede aynı.
  late final AccessGuard _accessGuard = AccessGuard(_sessionController);

  void _onFont() => setState(() {});

  /// Kök sayfa (bkz. build'deki `home`).
  Widget? _home;

  @override
  void initState() {
    super.initState();
    // Admin yazı tipini değiştirince tema yeniden kurulur.
    AppFonts.saira.addListener(_onFont);
    // Kullanıcı Gözünden Gör: süre bitince / Çık'ta adminin hesabına dönüş.
    ViewAsFlow.session = _sessionController;
    ViewAs.onEnd = ViewAsFlow.stop;
    ErrorReporter.roleProvider = () {
      final s = _sessionController.value;
      if (s.user == null || s.user!.isAnonymous) return null;
      final roles = [
        if (s.isAdmin) 'admin',
        if (s.isLeagueOwner) 'owner',
        if (s.isRegionOwner) 'region',
        if (s.isManager || s.managedTeams.isNotEmpty) 'manager',
        if (s.playerId != null) 'player',
      ];
      final role = roles.isEmpty ? s.role : roles.join('+');
      // Gözlemde hata adminin cihazından gelir; rol gözlenen kişinin.
      return ViewAs.isOn ? 'admin gözlem: $role' : role;
    };
    // Oturum kendiliğinden kapandı (arka plandan dönüşte yenilenemedi):
    // açık ekran misafir yetkisiyle kalmasın, giriş ekranı açılır.
    // yonetim.ligmasasi.com/masa: girişten sonra masa.
    final desk = MatchDeskScreen.webEntry;
    // yonetim.ligmasasi.com/kura: girişten sonra canlı kura.
    if (KuraWeb.entry) LoginScreen.homeRoute = KuraWeb.route;
    if (desk) {
      LoginScreen.homeRoute = MatchDeskScreen.rootRoute;
      // Uygulamanın web görünümü kapalı: masadan "Uygulamaya geç" yok
      // (onOpenApp verilmez; web/index.html diğer adresleri tanıtıma yollar).
    }
    AppSessionController.onSessionLost = () async {
      await GuestMode.set(false);
      appNavigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'LoginScreen'),
          builder: (_) =>
              desk ? const DeskLoginScreen() : const LoginScreen(gate: true),
        ),
        (_) => false,
      );
    };
    // Yenile: tüm sayfalar kapanır; oturum varsa ana sayfa, yoksa giriş.
    ErrorReporter.restartHandler = () {
      appNavigatorKey.currentState?.pushAndRemoveUntil(
        desk && _signedIn()
            ? MatchDeskScreen.rootRoute()
            : KuraWeb.entry && (_signedIn() || KuraWeb.id != null)
            ? KuraWeb.route()
            : MaterialPageRoute<void>(
                settings: const RouteSettings(name: 'Root'),
                builder: (_) => desk
                    ? const DeskLoginScreen()
                    : KuraWeb.entry || _showLoginGate()
                    ? const LoginScreen(gate: true)
                    : const MainNavigator(),
              ),
        (_) => false,
      );
    };
  }

  static const Color _headerForest = Color(0xFF064E3B);
  static const Color _bgDark = Color(0xFF0F172A);
  static const Color _cardDark = Color(0xFF1E293B);
  static const Color _text = Color(0xFFF8FAFC);
  static const Color _muted = Color(0xFF94A3B8);

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.dark(
      primary: _headerForest,
      onPrimary: _text,
      secondary: kAdminAccent,
      onSecondary: Colors.white,
      surface: _cardDark,
      onSurface: _text,
      surfaceContainerHighest: _cardDark,
      onSurfaceVariant: _muted,
      outlineVariant: Color(0xFF334155),
      error: Color(0xFFEF4444),
      onError: Colors.white,
    );

    return AppSession(
      controller: _sessionController,
      child: MaterialApp(
        navigatorKey: appNavigatorKey,
        navigatorObservers: [
          LeagueSwitchScope.observer,
          ScreenTrail.instance,
          KeyboardDismissObserver.instance,
          _accessGuard,
        ],
        title: kAppName,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('tr', 'TR'), Locale('en', 'US')],
        locale: const Locale('tr', 'TR'),
        theme: ThemeData(
          colorScheme: colorScheme,
          useMaterial3: true,
          brightness: Brightness.dark,
          // iPhone gibi: detay sayfalarında sol kenardan sağa çekince geri.
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: CupertinoPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
              TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
              TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
            },
          ),
          scaffoldBackgroundColor: _bgDark,
          textTheme: (() {
            // Barlow uygulamaya gömülü (pubspec fonts): açılışta internetten
            // yazı tipi inmez, metinler ilk karede doğru yazı tipiyle çizilir.
            final base = ThemeData.dark().textTheme.apply(
              fontFamily: AppFonts.body,
              bodyColor: _text,
              displayColor: _text,
            );
            TextStyle? asBatangas(TextStyle? s) {
              if (s == null) return null;
              return s.copyWith(
                fontFamily: 'Batangas',
                fontWeight: FontWeight.w800,
              );
            }

            return base.copyWith(
              displayLarge: asBatangas(base.displayLarge),
              displayMedium: asBatangas(base.displayMedium),
              displaySmall: asBatangas(base.displaySmall),
              headlineLarge: asBatangas(base.headlineLarge),
              headlineMedium: asBatangas(base.headlineMedium),
              headlineSmall: asBatangas(base.headlineSmall),
              titleLarge: asBatangas(base.titleLarge),
              titleMedium: asBatangas(base.titleMedium),
            );
          })(),
          appBarTheme: AppBarTheme(
            backgroundColor: _headerForest,
            foregroundColor: _text,
            titleTextStyle: const TextStyle(
              color: _text,
              fontFamily: 'Batangas',
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          tabBarTheme: TabBarThemeData(
            indicatorColor: kAdminAccent,
            labelStyle: TextStyle(
              fontFamily: 'Batangas',
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
            unselectedLabelStyle: TextStyle(
              fontFamily: 'Batangas',
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          cardTheme: CardThemeData(
            color: _cardDark,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          dividerTheme: DividerThemeData(
            color: _muted.withValues(alpha: 0.18),
            thickness: 1,
            space: 1,
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.06),
            labelStyle: TextStyle(
              color: _text.withValues(alpha: 0.90),
              fontWeight: FontWeight.w700,
            ),
            floatingLabelStyle: TextStyle(
              color: _text.withValues(alpha: 0.95),
              fontWeight: FontWeight.w800,
            ),
            hintStyle: TextStyle(
              color: _text.withValues(alpha: 0.65),
              fontWeight: FontWeight.w600,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Colors.white54, width: 1),
            ),
          ),
          // Çerçeveli butonlar (ör. VAZGEÇ) koyu zeminde okunur olsun;
          // varsayılan koyu yeşil yazı neredeyse görünmüyordu.
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white70,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          // Yüzen düğmeler içeriği kapatmasın: varsayılan 56 yerine 48.
          // Vurgu bileşenleri: Turnuva Teması açıkken turnuva rengi.
          switchTheme: SwitchThemeData(
            // Açıkken koyu yuvarlak + vurgu renginde onay: açık renkli
            // turnuva temalarında (gümüş, sarı) beyaz yuvarlak kayboluyordu.
            thumbColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected)
                  ? const Color(0xFF0F172A)
                  : null,
            ),
            thumbIcon: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected)
                  ? Icon(Icons.check_rounded, size: 16, color: kAdminAccent)
                  : null,
            ),
            trackColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected) ? kAdminAccent : null,
            ),
          ),
          checkboxTheme: CheckboxThemeData(
            fillColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected) ? kAdminAccent : null,
            ),
            checkColor: WidgetStatePropertyAll(kAdminOnAccent),
          ),
          radioTheme: RadioThemeData(
            fillColor: WidgetStateProperty.resolveWith(
              (st) => st.contains(WidgetState.selected) ? kAdminAccent : null,
            ),
          ),
          progressIndicatorTheme: ProgressIndicatorThemeData(
            color: kAdminAccent,
          ),
          textSelectionTheme: TextSelectionThemeData(
            cursorColor: kAdminAccent,
            selectionColor: kAdminAccent.withValues(alpha: 0.35),
            selectionHandleColor: kAdminAccent,
          ),
          floatingActionButtonTheme: FloatingActionButtonThemeData(
            backgroundColor: kAdminAccent,
            foregroundColor: kAdminOnAccent,
            sizeConstraints: const BoxConstraints.tightFor(
              width: 48,
              height: 48,
            ),
            iconSize: 22,
          ),
        ),
        builder: (context, child) {
          if (child == null) return const SizedBox.shrink();
          final reserveAndroidNavigationSpace =
              Theme.of(context).platform == TargetPlatform.android;
          // Telefonun yazı ayarı uygulanmaz: yazı boyutu uygulama içinden
          // (menü › Yazı Boyutu, %90–%120, varsayılan %100).
          final mq = MediaQuery.of(context);
          // Bilgi balonları tek yerden: 2 sn sonra kendiliğinden kaybolur.
          return AppSnackMessenger(
            key: ViewAs.messengerKey,
            child: ValueListenableBuilder<double>(
              valueListenable: AppTextSize.scale,
              builder: (context, scale, inner) => MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear(scale)),
                child: inner!,
              ),
              // Gözlem modunda yazma uyarısı yalnız dokunuştan hemen sonra
              // çıkar (arka plan yazmaları sessiz).
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => ViewAs.touched(),
                child: KeyboardInsetGuard(
                  child: WebResponsiveFrame(
                    // Yatay tam ekran video açıkken yanlarda ve altta boşluk
                    // bırakılmaz (VideoFit.fullBleed); üst boşluk kalır.
                    child: ValueListenableBuilder<bool>(
                      valueListenable: VideoFit.fullBleed,
                      builder: (context, bleed, inner) => SafeArea(
                        left: !bleed,
                        right: !bleed,
                        bottom: reserveAndroidNavigationSpace && !bleed,
                        minimum: reserveAndroidNavigationSpace && !bleed
                            ? const EdgeInsets.only(bottom: 24)
                            : EdgeInsets.zero,
                        child: inner!,
                      ),
                      // Kullanıcı Gözünden Gör: her ekranın üstünde sarı
                      // şerit (kapalıyken yer kaplamaz).
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const ViewAsStrip(),
                          Expanded(
                            child: AppNameBand(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ErrorRecoveryOverlay(child: child),
                                  // Maç fotoğrafları arka planda yüklenirken
                                  // şerit.
                                  const MatchPhotoUploadStrip(),
                                ],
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
          );
        },
        // Oturum yoksa ve misafir seçimi yapılmadıysa uygulama doğrudan giriş
        // ekranıyla açılır; aksi halde (kişinin turnuvasıyla) açılış ekranı.
        // yonetim.ligmasasi.com/masa: giriş ve masa web ekranı; uygulama
        // ekranları (açılış, ana sayfa) hiç görünmez.
        // Açılışta bir kez seçilir: MaterialApp her yeniden çizildiğinde
        // (klavye kapanması, yazı tipi) kök sayfa yeniden kurulur; seçim
        // girişten sonra değişirse açılış ekranı giriş ekranının yerine
        // geçip üstteki pencereyi (ör. parmak izi sorusu) kapatıyordu.
        home: _home ??= MatchDeskScreen.webEntry
            ? (_signedIn() ? const MatchDeskScreen() : const DeskLoginScreen())
            // Kura linki (/kura/<id>) girişsiz izlenir; kura merkezi girişli.
            : KuraWeb.entry
            ? (_signedIn() || KuraWeb.id != null
                  ? KuraWeb.home()
                  : const LoginScreen(gate: true))
            : _showLoginGate()
            ? const LoginScreen(gate: true)
            : const SplashScreen(),
      ),
    );
  }

  @override
  void dispose() {
    AppFonts.saira.removeListener(_onFont);
    _sessionController.dispose();
    super.dispose();
  }
}
