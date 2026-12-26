import '../widgets/home_order_screen.dart';
import '../widgets/my_todo.dart';
import '../widgets/season_health_card.dart';
import '../../../core/services/app_text_size.dart';
import '../../basketball/widgets/sport_switch.dart';
import '../../pro_scores/pro_standings.dart';
import '../../../core/services/screen_trail.dart';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../core/services/season_category.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;

import '../../../core/services/app_session.dart';
import '../../../core/services/store_review.dart';
import '../../auth/screens/login_screen.dart';
import '../../../core/services/active_tournament.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/web_safe_image.dart';
import '../../../core/widgets/pitch_divider.dart';
import '../widgets/menu_items.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/league_access.dart';
import '../../match/screens/broadcast_guide_screen.dart';
import '../../../core/push/push_prompt.dart';
import '../../notifications/notification_router.dart';
import '../../notifications/notification_settings_screen.dart';
import '../../team/screens/standings_list_screen.dart';
import 'home_screen.dart';
import '../../player/screens/profile_screen.dart';
import '../../player/widgets/player_card.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/style_kit.dart';
import '../../../core/widgets/notification_bell.dart';
import '../../../core/services/notification_center.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/design_flags.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/services/error_reporter.dart';
import '../widgets/feedback_dialog.dart';
import '../../fan_link/fan_link_service.dart';
import '../../identity/identity_access.dart';
import '../../team/screens/roster_add_screen.dart';
import '../../team/screens/team_squad_screen.dart' show playerAddMenuVisible;
import '../../identity/identity_service.dart';
import '../../identity/identity_verify_screen.dart';
import '../../identity/verified_badge.dart';
import '../../../core/services/follows.dart';
import '../../follows/follow_list_screen.dart';
import '../../user_clips/my_clips_screen.dart';
import '../../user_clips/user_clips_service.dart';
import '../../team/screens/tournament_teams_screen.dart';
import '../../team/widgets/my_team_menu.dart';
import '../../basketball/screens/basket_teams_screen.dart';
import '../../search/search_screen.dart';
import '../../tournament/regulations/regulations_screen.dart';
import '../../videos/video_sections.dart';
import '../../videos/videos.dart';
import '../../admin_panel/admin_panel_screen.dart';
import '../../admin_panel/match_desk_screen.dart';
import '../../invite/invite_friend.dart';
import '../../../core/services/menu_v2.dart';
import '../../../core/utils/string_utils.dart';
import '../../billing/iap_service.dart';
import '../../billing/premium_screen.dart';
import '../../../core/services/view_as.dart';
import '../../view_as/view_as_screen.dart';
import '../../engagement/engagement_screen.dart';
import '../../team/widgets/season_status.dart';

/// Sol yan menü (Drawer) ile ana ekranlar arasında geçiş.
class MainNavigator extends StatefulWidget {
  const MainNavigator({super.key, this.initialTabIndex = 0});

  /// Profil sekmesinin sırası (girişten sonra doğrudan açılır).
  static const int profileTab = 4;

  /// Ana gezginin Scaffold'u: yan menü bant gibi gezgin dışındaki
  /// parçalardan da açılabilsin.
  ///
  /// Anahtar her gezginin kendisine aittir: girişten sonra yeni gezgin açılırken
  /// eskisi geçiş bitene kadar ağaçta kalır; ortak (static) anahtar iki
  /// Scaffold'a birden verilince yeni sayfa boş kalıyordu.
  static GlobalKey<ScaffoldState>? _activeScaffoldKey;

  /// Yan menüyü açar (ör. yönetim panelinde bantaki ☰).
  static void openMenu() => _activeScaffoldKey?.currentState?.openDrawer();

  /// Yan menüyü kapatır (bantaki X).
  static void closeMenu() => _activeScaffoldKey?.currentState?.closeDrawer();

  /// Gezgin dışından sekme değiştirme isteği (ör. canlı kura → Fikstür).
  static final tabRequest = ValueNotifier<int?>(null);

  /// Takvimli maçlar sekmesinin sırası.
  static const int fixtureTab = 1;

  /// Yayın Rehberi sekmesinin sırası.
  static const int broadcastTab = 3;

  final int initialTabIndex;

  @override
  State<MainNavigator> createState() => _MainNavigatorState();
}

class _MainNavigatorState extends State<MainNavigator> {
  late int _aktifSekme = widget.initialTabIndex;

  @override
  void initState() {
    super.initState();
    MainNavigator._activeScaffoldKey = _scaffoldKey;
    LeagueSwitchScope.openMenu = MainNavigator.openMenu;
    LeagueSwitchScope.closeMenu = MainNavigator.closeMenu;
    MainNavigator.tabRequest.addListener(_onTabRequest);
    NotificationRouter.pending.addListener(_onPushOpen);
    // Uygulama bir bildirimden açıldıysa ekran kurulunca hedefe git.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPushOpen());
    // Girişten sonra bir kez "Bildirimlere izin ver" (ana ekran oturunca).
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted &&
          NotificationRouter.pending.value == null &&
          !MatchDeskScreen.webEntry) {
        PushPrompt.maybeShow(context, PushPromptReason.login);
      }
    });
    // Mağaza puanı denemesi (store_review.test_users).
    Future<void>.delayed(
      const Duration(seconds: 6),
      StoreReview.maybeAskTester,
    );
    AppSettings.bottomNavEnabled.addListener(_onSettings);
    AppSettings.menuV2Enabled.addListener(_onSettings);
    // Talimatname kısayolu (Ana Sayfa bandı, menü) seçili turnuvaya bağlı.
    ActiveTournament.currentLeagueId.addListener(_onSettings);
    AppSettings.regulationsEnabled.addListener(_onSettings);
    RegulationsShortcut.current.addListener(_onSettings);
    VideosShortcut.count.addListener(_onSettings);
  }

  void _onSettings() {
    if (mounted) setState(() {});
  }

  /// Bu gezginin sayfası (bant turnuva seçicisini yalnızca bu sayfa en
  /// üstteyken gösterir).
  ModalRoute<dynamic>? _route;

  @override
  void dispose() {
    if (MainNavigator._activeScaffoldKey == _scaffoldKey) {
      MainNavigator._activeScaffoldKey = null;
    }
    MainNavigator.tabRequest.removeListener(_onTabRequest);
    NotificationRouter.pending.removeListener(_onPushOpen);
    AppSettings.bottomNavEnabled.removeListener(_onSettings);
    AppSettings.menuV2Enabled.removeListener(_onSettings);
    ActiveTournament.currentLeagueId.removeListener(_onSettings);
    AppSettings.regulationsEnabled.removeListener(_onSettings);
    RegulationsShortcut.current.removeListener(_onSettings);
    VideosShortcut.count.removeListener(_onSettings);
    LeagueSwitchScope.clearHome(_route);
    super.dispose();
  }

  /// Telefon bildirimine basıldı: ilgili maç / haber açılır.
  void _onPushOpen() {
    final target = NotificationRouter.pending.value;
    if (target == null || !mounted) return;
    NotificationRouter.pending.value = null;
    NotificationRouter.open(context, target.kind, target.ref);
  }

  void _onTabRequest() {
    final i = MainNavigator.tabRequest.value;
    if (i == null || !mounted) return;
    setState(() => _aktifSekme = i);
    MainNavigator.tabRequest.value = null;
  }

  /// Yan menüyü kaydırma hareketinden açmak için.
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _sekmeDegistir(int index) {
    setState(() {
      _aktifSekme = index;
    });
    // Menüden bir sayfa seçildiğinde çekmeceyi (Drawer) otomatik kapat
    Navigator.of(context).pop();
  }

  Future<void> _cikisYap(AppSessionController session) async {
    Navigator.of(context).pop(); // çekmeceyi kapat
    // Önce giriş ekranı (misafir seçeneğiyle), sonra oturum kapanır: kapanış
    // anında ana sayfanın misafir olarak yeniden çizildiği ara görüntü
    // kullanıcıya görünmez.
    final nav = Navigator.of(context, rootNavigator: true);
    await GuestMode.set(false);
    nav.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'LoginScreen'),
        builder: (_) => const LoginScreen(gate: true),
      ),
      (route) => false,
    );
    await session.signOut();
  }

  /// Geri (Android'de kenardan kaydırma dahil): başka sekmedeyken Ana
  /// Sayfa'ya döner; Ana Sayfa'da yanlışlıkla çıkılmasın diye onay sorar.
  /// Bu kapsam, Profil'deki geri dinleyicisinden önce kayıtlı olduğu için
  /// önce çalışır.
  Future<void> _onBack() async {
    if (_aktifSekme != 0) {
      setState(() => _aktifSekme = 0);
      return;
    }
    if (kIsWeb) return;
    final exit = await showAdminConfirmDialog(
      context: context,
      title: 'Uygulamadan Çık',
      message: 'Uygulamadan çıkmak istiyor musunuz?',
      confirmLabel: 'ÇIKIŞ',
      icon: Icons.exit_to_app_rounded,
    );
    if (exit) await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context);
    // Menüdeki Premium Üyeliğim satırı menü açılınca sonradan belirmesin:
    // üyelik durumu bir kez önceden sorulur (premium kapısı kapalıysa yok).
    IapService.instance.checkPremium(session.value, onlyIfUnknown: true);
    _route = ModalRoute.of(context);
    final signedIn =
        session.value.user != null && !session.value.user!.isAnonymous;
    // Menüde Kesitlerim: kesiti olan mı? (kullanıcı başına bir kez sorulur)
    if (signedIn) UserClips.checkHasAny();
    RegulationsShortcut.sync(ActiveTournament.currentLeagueId.value);
    final regulations = RegulationsShortcut.current.value;
    final showRegulations = regulations?.shownTo(session.value) ?? false;
    // Videolar: video varsa herkese, yoksa yalnız ekleyebilene.
    VideosShortcut.sync(regulations?.seasonId);
    final showVideos =
        regulations != null &&
        (VideosShortcut.count.value > 0 ||
            canManageVideos(
              session.value,
              regulations.leagueId,
              regulations.seasonId,
            ));
    // Turnuva seçicisi yalnızca ana sekmelerde (Profil / yönetim panelinde
    // değil).
    LeagueSwitchScope.setHome(
      _route,
      // Turnuva seçici yalnızca Ana Sayfa'da.
      mainTab: _aktifSekme == 0,
      panelTab:
          _aktifSekme == MainNavigator.profileTab &&
          session.value.hasManagementPanel,
      // Bantta menü düğmesi: Ana Sayfa, Puan Durumu, Yayın Rehberi ve
      // futbolcu profili (yönetim panelinin kendi bant düğmeleri var).
      homeTab:
          _aktifSekme == 0 ||
          _aktifSekme == MainNavigator.fixtureTab ||
          _aktifSekme == 2 ||
          _aktifSekme == MainNavigator.broadcastTab ||
          (_aktifSekme == MainNavigator.profileTab &&
              signedIn &&
              !session.value.hasManagementPanel &&
              !session.value.isAdmin),
      // Maç Takvimi, Puan Durumu ve Yayın Rehberi (tüm turnuvalar) ve Profil
      // turnuvaya bağlı değil: bantta turnuva yerine uygulama logosu ve adı.
      genericTab:
          _aktifSekme == MainNavigator.fixtureTab ||
          _aktifSekme == 2 ||
          _aktifSekme == MainNavigator.broadcastTab ||
          _aktifSekme == MainNavigator.profileTab,
      // Yayın Rehberi: bantta sağda takvim (gün seçimi). Ana Sayfa:
      // büyüteç arama ekranını açar. Talimatname menüde.
      action: _aktifSekme == MainNavigator.broadcastTab
          ? const BandIconButton(
              icon: Icons.calendar_month_rounded,
              size: 36,
              onTap: BroadcastGuideScreen.pickDate,
            )
          : _aktifSekme == 0 && HomeSearch.visible(context)
          ? BandIconButton(
              icon: Icons.search_rounded,
              size: 34,
              tooltip: 'Ara',
              onTap: () => SearchScreen.open(context),
            )
          : null,
    );
    final user = session.value.user;
    final loggedIn = user != null && !user.isAnonymous;
    // Hata kaydında hangi sekmede olunduğu görünsün.
    ScreenTrail.tab = const [
      'Ana sayfa',
      'Fikstür',
      'Puan durumu',
      'Yayın rehberi',
      'Profil',
    ].elementAtOrNull(_aktifSekme);
    final ekranlar = <Widget>[
      const HomeScreen(),
      const HomeScreen(showCalendar: true),
      const StandingsListScreen(),
      const BroadcastGuideScreen(),
      ProfileScreen(
        onRequestHomeTab: () {
          setState(() {
            _aktifSekme = 0;
          });
        },
      ),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        key: _scaffoldKey,
        onDrawerChanged: LeagueSwitchScope.setDrawerOpen,
        // Ana sayfada yazı alanı yok: Android'in bazen kapanmış klavyenin
        // boşluğunu bildirmeye devam etmesi ana sayfayı yarıda kesiyordu
        // (içteki iskelet kapalıydı ama bu dıştaki küçülüyordu).
        resizeToAvoidBottomInset: _aktifSekme != 0,
        extendBody: !kNewHomeDesign,
        // Alt çubuk yok: admin ayarı kapalıysa ya da Profil sekmesinde yönetim
        // paneli / giriş formu açıkken (gezinme bantaki ya da yan menüden).
        bottomNavigationBar:
            kNewHomeDesign &&
                AppSettings.bottomNavEnabled.value &&
                !(_aktifSekme == MainNavigator.profileTab &&
                    (session.value.hasManagementPanel || !loggedIn))
            ? _BottomBar(
                index: _aktifSekme,
                onTap: (i) => setState(() => _aktifSekme = i),
              )
            : null,
        drawer: _MenuDrawer(
          activeIndex: _aktifSekme,
          session: session.value,
          loggedIn: loggedIn,
          v2: MenuV2.on(isAdmin: session.value.isAdmin),
          onSportSwitched: () => setState(() => _aktifSekme = 0),
          // Yeni menü: turnuva seçilince Ana Sayfa o turnuvayla açılır.
          onPickLeague: (id) {
            // Menü açık kalır (yeni turnuvanın özeti ve bölümleri menüde
            // görünür); arkada Ana Sayfa o turnuvayla açılır.
            setState(() => _aktifSekme = 0);
            if (id != ActiveTournament.currentLeagueId.value) {
              ActiveTournament.choose(id);
            }
          },
          onAdminPanel: AdminPanelAccess.visible(session.value)
              ? () {
                  Navigator.of(context).pop(); // çekmeceyi kapat
                  AdminPanelScreen.open(
                    this.context,
                    leagueId: ActiveTournament.currentLeagueId.value,
                  );
                }
              : null,
          // Maç Masası: geniş ekranda (tablet / bilgisayar) panel yetkisi
          // olanlara.
          onMatchDesk:
              AdminPanelAccess.visible(session.value) &&
                  MatchDeskScreen.fits(context)
              ? () {
                  Navigator.of(context).pop(); // çekmeceyi kapat
                  MatchDeskScreen.open(
                    this.context,
                    leagueId: ActiveTournament.currentLeagueId.value,
                  );
                }
              : null,
          onSelect: _sekmeDegistir,
          onLogout: () => _cikisYap(session),
          onEnterCode: () {
            Navigator.of(context).pop(); // çekmeceyi kapat
            showLeagueCodeDialog(this.context);
          },
          onRegulations: showRegulations
              ? () {
                  Navigator.of(context).pop(); // çekmeceyi kapat
                  regulations!.open(this.context);
                }
              : null,
          videoCount: VideosShortcut.count.value,
          onVideos: showVideos
              ? () {
                  Navigator.of(context).pop(); // çekmeceyi kapat
                  TournamentVideosScreen.open(
                    this.context,
                    leagueId: regulations.leagueId,
                    seasonId: regulations.seasonId,
                  );
                }
              : null,
        ),
        // Görülebilen turnuvalar değişince (giriş/çıkış, kod) ekranlar
        // baştan kurulur ve verilerini yeniden okur.
        body: ValueListenableBuilder<int>(
          valueListenable: LeagueAccess.dataEpoch,
          builder: (context, epoch, _) => KeyedSubtree(
            key: ValueKey('data_$epoch'),
            // Ana sekmeler (Ana Sayfa → Maç Takvimi → Puan Durumu → Yayın
            // Rehberi) alt çubuktan değişir; Profil menüden açılır ve
            // sekmelerin üstünde durur. Haberler ve İstatistik Turnuva
            // Sayfası'nda.
            // Klavye boşluğunu bu Scaffold zaten bırakıyor; içteki ekranların
            // Scaffold'ları ikinci kez bırakmasın (Profil'deki giriş formunda
            // klavyenin üstünde boş alan kalıyordu).
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: true,
              child: Stack(
                children: [
                  // Görünmeyen sekmeler odak almasın: klavyenin "ileri" tuşu
                  // odağı arkadaki sekmeye taşıyınca sayfa oraya kayıyordu.
                  ExcludeFocus(
                    excluding: _aktifSekme == MainNavigator.profileTab,
                    // Turnuva Kimliği: ana sekmeler (kullanıcı ekranları)
                    // ailenin zemini ve bandın altındaki soluk logoyla.
                    child: StyleScope(
                      child: _TabPager(
                        index: _aktifSekme < MainNavigator.profileTab
                            ? _aktifSekme
                            : null,
                        onChanged: (i) => setState(() => _aktifSekme = i),
                        onSwipePastFirst: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                        children: ekranlar
                            .take(MainNavigator.profileTab)
                            .toList(),
                      ),
                    ),
                  ),
                  Offstage(
                    offstage: _aktifSekme != MainNavigator.profileTab,
                    child: ExcludeFocus(
                      excluding: _aktifSekme != MainNavigator.profileTab,
                      child: TickerMode(
                        enabled: _aktifSekme == MainNavigator.profileTab,
                        child: ekranlar[MainNavigator.profileTab],
                      ),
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
}

/// Yeni tasarımın alt gezinme çubuğu (Profil yan menüde kalır). İkonlar yan
/// menüdekiyle aynı renkli kutular: seçili olan tam renkli ve büyük, diğerleri
/// soluk.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    const items = _MenuDrawer._items;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B1220),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onTap(i),
                    child: _BottomItem(
                      icon: items[i].$1,
                      label: items[i].$2,
                      colors: items[i].$3,
                      selected: i == index,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomItem extends StatelessWidget {
  const _BottomItem({
    required this.icon,
    required this.label,
    required this.colors,
    required this.selected,
  });

  final IconData icon;
  final String label;
  final List<Color> colors;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = selected ? 34.0 : 28.0;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(selected ? 10 : 8),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                for (final c in colors)
                  selected ? c : c.withValues(alpha: 0.38),
              ],
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: colors.last.withValues(alpha: 0.45),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            size: selected ? 20 : 17,
            color: selected ? Colors.white : Colors.white70,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 10,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? Colors.white : Colors.white54,
          ),
        ),
      ],
    );
  }
}

/// Ana sekmeler. Sayfalar açık kalır (sekmeye dönünce yeniden yüklenmez).
/// Parmakla kaydırma kapalı; yan menü ekran kenarından ya da düğmeyle açılır.
class _TabPager extends StatefulWidget {
  const _TabPager({
    required this.index,
    required this.onChanged,
    required this.onSwipePastFirst,
    required this.children,
  });

  /// Gösterilecek sekme; null ise (Profil açık) sayfa yerinde kalır.
  final int? index;
  final ValueChanged<int> onChanged;
  final VoidCallback onSwipePastFirst;
  final List<Widget> children;

  @override
  State<_TabPager> createState() => _TabPagerState();
}

class _TabPagerState extends State<_TabPager> {
  late final PageController _controller = PageController(
    initialPage: widget.index ?? 0,
  );

  /// Bir sürükleme boyunca menü yalnızca bir kez açılsın.
  bool _drawerFired = false;

  /// Kod ile sayfa atlatılıyor (alt çubuk / menü): PageView bunu sayfa
  /// değişikliği olarak bildirir, ama sekme zaten seçili; çizim sırasında
  /// üst gezgine setState yaptırmamak için bildirim yutulur.
  bool _jumping = false;

  @override
  void didUpdateWidget(covariant _TabPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final i = widget.index;
    if (i != null && _controller.hasClients) {
      final current = _controller.page?.round();
      if (current != i) {
        _jumping = true;
        try {
          _controller.jumpToPage(i);
        } finally {
          _jumping = false;
        }
      }
    }
  }

  void _onPageChanged(int i) {
    if (_jumping) return;
    widget.onChanged(i);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    // Yalnızca sekmelerin kendi kaydırması (iç listeler değil).
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal) return false;
    if (n is ScrollStartNotification) _drawerFired = false;
    if (n is OverscrollNotification &&
        n.overscroll < 0 &&
        n.metrics.pixels <= n.metrics.minScrollExtent &&
        !_drawerFired) {
      _drawerFired = true;
      widget.onSwipePastFirst();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: PageView(
        controller: _controller,
        // 2026-11-17: ana sekmeler arasında parmakla geçiş kapalı (kullanıcı
        // isteği); sekme yalnız alt çubuk / menüden değişir. Ekranların
        // kendi iç sekmeleri (ör. maç detayı) kaydırılmaya devam eder.
        physics: const NeverScrollableScrollPhysics(),
        // Yandaki sekme önceden hazırlanır: kaydırınca boş ekran görünmez.
        allowImplicitScrolling: true,
        onPageChanged: _onPageChanged,
        children: [for (final c in widget.children) _KeepAlive(child: c)],
      ),
    );
  }
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Yan menü: üstte turnuva kartı (logo, ad, sosyal simgeler), arkada silik
/// turnuva logosu, renkli ikonlu bölümler; altta giriş yapan kişinin kartı
/// (dokununca profil) ve çıkış. Fotoğraf yok: anında açılır.
class _MenuDrawer extends StatelessWidget {
  const _MenuDrawer({
    required this.activeIndex,
    required this.session,
    required this.loggedIn,
    required this.onSelect,
    required this.onLogout,
    required this.onEnterCode,
    this.onRegulations,
    this.onVideos,
    this.videoCount = 0,
    this.v2 = false,
    this.onPickLeague,
    this.onAdminPanel,
    this.onMatchDesk,
    this.onSportSwitched,
  });

  /// Futbol | Basketbol değişince (Ana Sayfa'ya dönülür).
  final VoidCallback? onSportSwitched;

  /// Yeni menü (menu_v2_enabled): üstte turnuva seçimi ve özet, Yönetim
  /// Paneli düğmesi, 2×2 ana bölümler, altında liste satırları.
  final bool v2;
  final ValueChanged<String>? onPickLeague;

  /// Yönetim Paneli (yetkisi yoksa null).
  final VoidCallback? onAdminPanel;

  /// Maç Masası (geniş ekranda panel yetkisi olana; değilse null).
  final VoidCallback? onMatchDesk;

  final int activeIndex;
  final AppSessionState session;
  final bool loggedIn;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;
  final VoidCallback onEnterCode;

  /// Seçili turnuvanın talimatnamesi (yoksa / kapalıysa null).
  final VoidCallback? onRegulations;

  /// Turnuva videoları (video yoksa ve ekleyemiyorsa null).
  final VoidCallback? onVideos;
  final int videoCount;

  static const _ground = Color(0xFF0F172A);
  static const _surface = Color(0xFF1E293B);

  /// (ikon, ad, renk geçişi) — her bölümün kendi rengi.
  static const _items = [
    (Icons.home_rounded, 'Ana Sayfa', [Color(0xFF22C55E), Color(0xFF15803D)]),
    (
      Icons.calendar_month_rounded,
      'Maç Takvimi',
      [Color(0xFF60A5FA), Color(0xFF2563EB)],
    ),
    (
      Icons.emoji_events_rounded,
      'Puan Durumu',
      [Color(0xFFFCD34D), Color(0xFFD97706)],
    ),
    (
      Icons.live_tv_rounded,
      'Yayın Rehberi',
      [Color(0xFFFB7185), Color(0xFFE11D48)],
    ),
    // Haberler ve İstatistik şimdilik menüde yok (Turnuva Sayfası'nda).
  ];

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      // Instagram / YouTube varsa kendi uygulamasında açılır.
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ActiveTournament.theme,
        LeagueSwitchScope.genericTab,
        AppSettings.tournamentRequestsEnabled,
        AppSettings.teamsMenuEnabled,
        IdentityAccess.changes,
        RosterAddAccess.changes,
        HomeSummary.current,
        ActiveTournament.myLeagues,
      ]),
      builder: (context, _) {
        final theme = ActiveTournament.theme.value;
        if (v2) {
          return _buildV2(
            context,
            theme,
            theme?.primary ?? const Color(0xFF064E3B),
            AppAccent.band,
          );
        }
        // Başlık banttakiyle aynı: turnuvaya bağlı olmayan sekmede uygulama
        // logosu ve adı (renkler yine seçili turnuvanın).
        final generic = LeagueSwitchScope.genericTab.value || theme == null;
        final t = generic ? null : theme;
        final primary = theme?.primary ?? const Color(0xFF064E3B);
        final accent = AppAccent.band;
        final logo = (t?.logoUrl ?? '').trim();
        return Drawer(
          backgroundColor: _ground,
          elevation: 0,
          shape: const RoundedRectangleBorder(),
          child: Stack(
            children: [
              // Zemin: turnuva renginden koyuya.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, 0.55],
                      colors: [Color.lerp(primary, _ground, 0.55)!, _ground],
                    ),
                  ),
                ),
              ),
              // Silik turnuva logosu (bantta zaten indirilmiş olan).
              if (logo.isNotEmpty)
                Positioned(
                  right: -50,
                  bottom: 60,
                  width: 260,
                  height: 260,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 0.07,
                      child: WebSafeImage(url: logo, fit: BoxFit.contain),
                    ),
                  ),
                ),
              SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Başlık turnuvanın ana renginde; çizgisi ikinci renk
                    // (vurgu ana renkten gelince başlıkta kaybolmasın).
                    _header(t, primary, theme?.secondary ?? accent, logo),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _item(i, accent),
                            ),
                          if (loggedIn &&
                              !kIsWeb &&
                              IdentityAccess.visible(session))
                            _identityTile(context, accent),
                          if (loggedIn && MyTodo.on(session))
                            _healthTile(context, accent),
                          // Taraftar: kimlikle futbolcu profiline bağlanma
                          // talebi (admin onaylı; kapıyı sunucu uygular).
                          if (loggedIn && !kIsWeb && session.role == 'fan')
                            _fanLinkTile(context, accent),
                          // Misafir de takip edebilir.
                          if (Follows.visible(context))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _tile(
                                icon: Icons.star_rounded,
                                label: 'Takip Listem',
                                colors: const [
                                  Color(0xFFFCD34D),
                                  Color(0xFFF59E0B),
                                ],
                                accent: accent,
                                selected: false,
                                onTap: () {
                                  final nav = Navigator.of(context);
                                  final ctx = nav.context;
                                  nav.pop(); // çekmeceyi kapat
                                  FollowListScreen.open(ctx);
                                },
                              ),
                            ),
                          if (InviteFriend.visible(session))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _tile(
                                icon: Icons.person_add_alt_1_rounded,
                                label: 'Arkadaşını Davet Et',
                                colors: const [
                                  Color(0xFF4ADE80),
                                  Color(0xFF1FA855),
                                ],
                                accent: accent,
                                selected: false,
                                onTap: () {
                                  final nav = Navigator.of(context);
                                  final ctx = nav.context;
                                  nav.pop(); // çekmeceyi kapat
                                  InviteFriend.open(ctx);
                                },
                              ),
                            ),
                          // Premium: yalnız üyeye "Premium Üyeliğim" (satış
                          // kilitli özellikte); admin + deneme listesi her zaman.
                          PremiumMenuEntry(
                            session: session,
                            builder: (label) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _tile(
                                icon: Icons.workspace_premium_rounded,
                                label: label,
                                colors: const [
                                  Color(0xFFFCD34D),
                                  Color(0xFFD97706),
                                ],
                                accent: accent,
                                selected: false,
                                onTap: () {
                                  final nav = Navigator.of(context);
                                  final ctx = nav.context;
                                  nav.pop(); // çekmeceyi kapat
                                  PremiumScreen.open(ctx);
                                },
                              ),
                            ),
                          ),
                          if (loggedIn && RosterAddAccess.visible(session))
                            _rosterAddTile(context),
                          // Turnuva Teması: vurgu rengi seçili turnuvadan
                          // (admin her zaman; diğerleri ayar açıksa).
                          // Tema ve profesyonel ligler: yalnız admin seçer,
                          // seçim herkese uygulanır.
                          if (t != null && session.isAdmin) _themeTile(t),
                          if (ProStandings.switchFor(session))
                            _proStandingsTile(),
                          _textSizeTile(),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      child: loggedIn
                          ? _userBlock(accent)
                          : _loginButton(accent),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                      child: _iconStrip(context, accent),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                      child: Text(
                        'LigMasası '
                        '${(ErrorReporter.version ?? '').split('+').first}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Yeni menü: üstte turnuva seçimi (birden fazla turnuvada liste açılır),
  /// turnuva özeti, Yönetim Paneli düğmesi, 2×2 ana bölümler ve liste
  /// satırları; altta kişi, ikon şeridi ve sürüm. Orta bölüm kayar (küçük
  /// ekranda taşmaz).
  Widget _buildV2(
    BuildContext context,
    TournamentTheme? theme,
    Color primary,
    Color accent,
  ) {
    final logo = (theme?.logoUrl ?? '').trim();
    final summary = HomeSummary.current.value;
    final sum =
        summary != null &&
            summary.leagueId == ActiveTournament.currentLeagueId.value
        ? summary
        : null;
    // Turnuvanın sosyal hesapları: turnuva kartının alt şeridinde.
    final socials = [
      if ((theme?.instagramUrl ?? '').isNotEmpty)
        (
          Icons.camera_alt_rounded,
          const Color(0xFFF472B6),
          theme!.instagramUrl,
          'Instagram',
        ),
      if ((theme?.facebookUrl ?? '').isNotEmpty)
        (
          Icons.facebook,
          const Color(0xFF60A5FA),
          theme!.facebookUrl,
          'Facebook',
        ),
      if ((theme?.youtubeUrl ?? '').isNotEmpty)
        (
          Icons.smart_display_rounded,
          const Color(0xFFF87171),
          theme!.youtubeUrl,
          'YouTube',
        ),
      if ((theme?.websiteUrl ?? '').isNotEmpty)
        (
          Icons.language_rounded,
          const Color(0xFFCBD5E1),
          theme!.websiteUrl,
          'Web sitesi',
        ),
    ];
    final shortcuts = _shortcuts(context, theme);
    return Drawer(
      backgroundColor: _ground,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.5],
                  colors: [Color.lerp(primary, _ground, 0.55)!, _ground],
                ),
              ),
            ),
          ),
          if (logo.isNotEmpty)
            Positioned(
              right: -50,
              bottom: 60,
              width: 260,
              height: 260,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.07,
                  child: WebSafeImage(url: logo, fit: BoxFit.contain),
                ),
              ),
            ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Futbol | Basketbol sekmesi en üst kenarda, kenardan kenara
                // (basketbol kapısı kapalıyken görünmez).
                SportSwitch(accent: accent, onSwitched: onSportSwitched),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                    children: [
                      _TournamentPicker(
                        theme: theme,
                        season: sum?.season ?? '',
                        accent: accent,
                        socials: socials,
                        onSocial: _open,
                        // Talimatname kartın alt şeridinin en sağında.
                        onRegulations: theme != null ? onRegulations : null,
                        // Videolar da kartın şeridinde (Talimatname'nin solu).
                        onVideos: theme != null ? onVideos : null,
                        videoCount: videoCount,
                        onPick: (id) => onPickLeague?.call(id),
                      ),
                      // Sezon şeridi açıksa kategori seçimi yalnız ana
                      // sayfadaki şeritte (iki yerde olmasın).
                      if (theme != null &&
                          !(session.isAdmin ||
                              AppSettings.seasonStripEnabled.value))
                        SeasonCategoryChips(
                          leagueId: theme.leagueId,
                          accent: accent,
                          padding: const EdgeInsets.only(top: 8),
                        ),
                      // Turnuva özeti (hafta / takım / maç / gol) menüden
                      // kalktı: ana sayfada Turnuvanın Enleri kartında.
                      if (onAdminPanel != null) ...[
                        const SizedBox(height: 10),
                        _panelButton(accent, sum?.live ?? 0),
                      ],
                      if (onMatchDesk != null) ...[
                        const SizedBox(height: 8),
                        _deskButton(accent),
                      ],
                      // Takım sorumlusu: TAKIMIM başlığı + takım düğmeleri
                      // (paneli olanlarda panelin altında).
                      if (loggedIn && MyTeamMenuSection.visible(session))
                        MyTeamMenuSection(
                          session: session,
                          leagueId: theme?.leagueId,
                          accent: accent,
                        ),
                      const SizedBox(height: 10),
                      for (final r in const [0, 2]) ...[
                        if (r > 0) const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _bigTile(r, primary, accent)),
                            const SizedBox(width: 8),
                            Expanded(child: _bigTile(r + 1, primary, accent)),
                          ],
                        ),
                      ],
                      // Kısa yollar: yazısız ayraç (saha orta çizgisi) ve
                      // ikişerli düğmeler.
                      if (shortcuts.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const PitchDivider(),
                        const SizedBox(height: 10),
                        MenuShortcutGrid(items: shortcuts),
                      ],
                      const SizedBox(height: 12),
                      // Diğer satırlar ve Görünüm Ayarları: üstte ince
                      // çizgiyle başlayan liste.
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (loggedIn &&
                                !kIsWeb &&
                                IdentityAccess.visible(session))
                              _identityTile(context, accent),
                            if (loggedIn && MyTodo.on(session))
                              _healthTile(context, accent),
                            if (loggedIn && !kIsWeb && session.role == 'fan')
                              _fanLinkTile(context, accent),
                            // Takım sorumlusu kadro işlerini Takımım › takım
                            // ekranı › İşlemler'den yapar (menüde satır yok).
                            // Futbolcu Kayıt (tek ekran: kimlik doğrula,
                            // kimlikle yeni kayıt, ara, takıma ekle, transfer):
                            // admin, kurucu başkan ve bölge sorumlusu.
                            if (loggedIn && playerAddMenuVisible(session))
                              MenuRow(
                                icon: Icons.person_add_alt_1_rounded,
                                label: 'Futbolcu Kayıt',
                                onTap: _closeThen(
                                  context,
                                  RosterAddFlow.startUnified,
                                ),
                              ),
                            // Sezon Özeti: aktif turnuvanın takımlarında
                            // telefon / uygulama / kimlik oranları (admin,
                            // kurucu başkan, bölge sorumlusu).
                            if (loggedIn && _seasonStatusLeague() != null)
                              MenuRow(
                                icon: Icons.groups_rounded,
                                label: 'Sezon Özeti',
                                onTap: _closeThen(
                                  context,
                                  (ctx) => SeasonStatusScreen.open(
                                    ctx,
                                    leagueId: _seasonStatusLeague()!,
                                  ),
                                ),
                              ),
                            // Etkileşimler: paylaşım, beğeni, yorum, anket
                            // oyu kişi listesi (admin, kurucu, bölge sor.).
                            if (loggedIn && engagementMenuVisible(session))
                              MenuRow(
                                icon: Icons.insights_rounded,
                                label: 'Etkileşimler',
                                onTap: _closeThen(
                                  context,
                                  EngagementScreen.open,
                                ),
                              ),
                            // Premium: yalnız üyeye "Premium Üyeliğim"
                            // (satış kilitli özellikte); admin + deneme
                            // listesi her zaman.
                            PremiumMenuEntry(
                              session: session,
                              builder: (label) => MenuRow(
                                icon: Icons.workspace_premium_rounded,
                                label: label,
                                onTap: _closeThen(context, PremiumScreen.open),
                              ),
                            ),
                            // Kullanıcı Gözünden Gör: yalnız admin (gözlemde
                            // menü gözlenen kişinin; çıkış sarı şeritte).
                            if (session.isAdmin && !ViewAs.isOn)
                              MenuRow(
                                icon: Icons.visibility_rounded,
                                label: 'Kullanıcı Gözünden Gör',
                                onTap: _closeThen(context, ViewAsScreen.open),
                              ),
                            // Tema, Profesyonel Ligler ve Yazı Boyutu tek
                            // açılır satırda (kapalı başlar).
                            MenuExpandableGroup(
                              icon: Icons.tune_rounded,
                              label: 'Görünüm Ayarları',
                              children: [
                                // Yalnız admin; seçim herkese uygulanır.
                                if (theme != null && session.isAdmin)
                                  _themeTile(theme),
                                if (ProStandings.switchFor(session))
                                  _proStandingsTile(),
                                MenuRow(
                                  icon: Icons.swap_vert_rounded,
                                  label: 'Ana Sayfa Düzeni',
                                  onTap: _closeThen(
                                    context,
                                    (c) => HomeOrderScreen.open(c),
                                  ),
                                ),
                                _textSizeTile(divider: false),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // En altta profil kartı ve Çıkış aynı satırda. Bildirim
                // ayarları, Sorun Bildir ve Turnuva Kodu Gir Profil'de.
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                  child: loggedIn
                      // Profil kartı tam genişlik; altında dar Bildirimler
                      // (zil menüdeyse) ve Çıkış düğmeleri.
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _userBlock(accent),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (NotificationBell.inMenu(
                                  isAdmin: session.isAdmin,
                                ))
                                  _bellTile(context),
                                const Spacer(),
                                _logoutTile(),
                              ],
                            ),
                          ],
                        )
                      : _loginButton(accent),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Text(
                    'LigMasası '
                    '${(ErrorReporter.version ?? '').split('+').first}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Yeni menü: profil kartının altında dar düğme (ikon + ad).
  Widget _smallButton({
    required Widget icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bildirimler: altın zil, okunmamış varsa yanında kırmızı sayı;
  /// dokununca menü kapanır, bildirimler açılır.
  Widget _bellTile(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationCenter.unread,
      builder: (context, n, _) => _smallButton(
        icon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.notifications_rounded,
              color: Color(0xFFFBC02D),
              size: 20,
            ),
            if (n > 0) ...[
              const SizedBox(width: 4),
              Container(
                constraints: const BoxConstraints(minWidth: 18),
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  n > 9 ? '9+' : '$n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
              ),
            ],
          ],
        ),
        label: 'Bildirimler',
        color: Colors.white,
        onTap: () {
          Navigator.of(context).pop(); // çekmeceyi kapat
          NotificationBell.open();
        },
      ),
    );
  }

  /// Çıkış: profil kartının altında, sağda.
  Widget _logoutTile() {
    const red = Color(0xFFF87171);
    return _smallButton(
      icon: const Icon(Icons.logout_rounded, color: red, size: 19),
      label: 'Çıkış',
      color: red,
      onTap: onLogout,
    );
  }

  /// Maç Masası: canlı maç, saha ve maç akışı tek ekranda (geniş ekran).
  Widget _deskButton(Color accent) {
    return Material(
      color: accent.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.55)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onMatchDesk,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Icon(
                Icons.space_dashboard_rounded,
                color: Colors.white,
                size: 20,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Maç Masası',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panelButton(Color accent, int live) {
    final on = AppAccent.onColorFor(accent);
    return Material(
      color: accent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onAdminPanel,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
          child: Row(
            children: [
              Icon(Icons.dashboard_customize_rounded, color: on, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Yönetim Paneli',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: on,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (live > 0)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$live canlı',
                    style: TextStyle(
                      color: on,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              Icon(Icons.chevron_right_rounded, color: on),
            ],
          ),
        ),
      ),
    );
  }

  /// Ana bölüm kutusu (2×2): turnuva renginde, köşede silik büyük ikon;
  /// açık olan bölüm vurgu renginde çerçeveli. Alt bilgi yazısı yok.
  Widget _bigTile(int i, Color primary, Color accent) {
    final (icon, label, colors) = _items[i];
    final selected = activeIndex == i;
    // Her bölüm kendi renginde ama koyu ve aynı tonda (çiğ, aykırı renk
    // yok): rengin koyusu → menü zemini.
    const dark = Color(0xFF111827);
    final tone = colors.last;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onSelect(i),
        child: Container(
          height: 70,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(tone, dark, 0.35)!,
                Color.lerp(tone, dark, 0.78)!,
              ],
            ),
            border: Border.all(
              color: selected ? accent : Colors.white.withValues(alpha: 0.08),
              width: selected ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -8,
                bottom: -10,
                child: Icon(
                  icon,
                  size: 58,
                  color: colors.first.withValues(alpha: 0.18),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(icon, color: Colors.white, size: 22),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label.trUpper,
                        maxLines: 1,
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          fontSize: 16,
                          letterSpacing: 0.6,
                          height: 1,
                        ),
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

  /// Ana bölüm kutularının altındaki kısa yollar (ikişerli düğmeler); her
  /// biri kendi görünürlük kuralıyla.
  List<MenuShortcut> _shortcuts(BuildContext context, TournamentTheme? theme) {
    final playerId = (session.playerId ?? '').trim();
    return [
      // Takımlar: seçili turnuvanın takımları (admin her zaman; diğerleri
      // ayar açıksa). Basketbol turnuvasında ayrı ekran.
      if (theme != null &&
          (session.isAdmin || AppSettings.teamsMenuEnabled.value))
        MenuShortcut(
          icon: Icons.groups_rounded,
          label: 'Takımlar',
          onTap: _closeThen(context, (ctx) {
            if (ActiveTournament.isBasketball(theme.leagueId)) {
              BasketTeamsScreen.open(ctx, theme.leagueId);
            } else {
              TournamentTeamsScreen.open(ctx, theme.leagueId);
            }
          }),
        ),
      // İstatistiklerim: futbolcu profili eşleşmiş kişide kendi oyuncu
      // kartı, doğrudan İstatistik sekmesinde.
      if (loggedIn && playerId.isNotEmpty)
        MenuShortcut(
          icon: Icons.bar_chart_rounded,
          label: 'İstatistiklerim',
          onTap: _closeThen(
            context,
            (ctx) => showPlayerCard(
              ctx,
              playerKey: playerId,
              initialTab: PlayerCard.statsTab,
            ),
          ),
        ),
      // Kesitlerim: Maçtan Kesit Al ile kesit almış kullanıcıda.
      if (loggedIn && UserClips.hasAny.value)
        MenuShortcut(
          icon: Icons.content_cut_rounded,
          label: 'Kesitlerim',
          onTap: _closeThen(context, MyClipsScreen.open),
        ),
      if (Follows.visible(context))
        MenuShortcut(
          icon: Icons.star_rounded,
          label: 'Takip Listem',
          onTap: _closeThen(context, FollowListScreen.open),
        ),
      if (InviteFriend.visible(session))
        MenuShortcut(
          icon: Icons.person_add_alt_1_rounded,
          label: 'Uygulamaya Davet Et',
          onTap: _closeThen(context, InviteFriend.open),
        ),
    ];
  }

  /// Çekmeceyi kapatır, sonra [open]'ı alttaki sayfanın bağlamıyla çağırır
  /// (çekmecenin bağlamı kapanınca kullanılamaz).
  /// Sezon Özeti'nin açılacağı turnuva: aktif turnuva, kullanıcı orada
  /// admin / kurucu başkan / bölge sorumlusuysa; değilse null (satır yok).
  String? _seasonStatusLeague() {
    if (!seasonStatusVisible(session)) return null;
    final cur = (ActiveTournament.currentLeagueId.value ?? '').trim();
    if (cur.isEmpty) return null;
    final allowed = session.panelLeagueIds;
    return allowed == null || allowed.contains(cur) ? cur : null;
  }

  VoidCallback _closeThen(
    BuildContext context,
    void Function(BuildContext ctx) open,
  ) {
    return () {
      final nav = Navigator.of(context);
      final ctx = nav.context;
      nav.pop(); // çekmeceyi kapat
      open(ctx);
    };
  }

  /// Uygulamanın Instagram hesabı (başlık uygulama kimliğindeyken).
  static const _appInstagram = 'https://www.instagram.com/ligmasasi';

  Widget _header(TournamentTheme? t, Color primary, Color accent, String logo) {
    final links = [
      if ((t?.instagramUrl ?? '').isNotEmpty)
        (
          Icons.camera_alt_rounded,
          const Color(0xFFE1306C),
          () => _open(t!.instagramUrl),
          'Instagram',
        ),
      if ((t?.facebookUrl ?? '').isNotEmpty)
        (
          Icons.facebook,
          const Color(0xFF1877F2),
          () => _open(t!.facebookUrl),
          'Facebook',
        ),
      if ((t?.youtubeUrl ?? '').isNotEmpty)
        (
          Icons.smart_display_rounded,
          const Color(0xFFFF0000),
          () => _open(t!.youtubeUrl),
          'YouTube',
        ),
      if ((t?.websiteUrl ?? '').isNotEmpty)
        (
          Icons.language_rounded,
          const Color(0xFF64748B),
          () => _open(t!.websiteUrl),
          'Web sitesi',
        ),
      if (t != null && onVideos != null)
        (
          Icons.play_arrow_rounded,
          kAdminAccent,
          onVideos!,
          videoCount > 0 ? 'Videolar ($videoCount)' : 'Videolar',
        ),
    ];
    // Turnuva talimatnamesi: sosyal hesapların yanında, üst banttaki
    // talimatname düğmesiyle aynı görünüm.
    final regulations = t != null ? onRegulations : null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, Color.lerp(primary, _ground, 0.6)!],
        ),
        border: Border(bottom: BorderSide(color: accent, width: 2)),
      ),
      child: Row(
        children: [
          if (logo.isNotEmpty)
            WebSafeImage(url: logo, width: 54, height: 54, fit: BoxFit.contain)
          else
            const AppLogo(size: 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t?.name ?? kAppName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                if (t == null) ...[
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () => _open(_appInstagram),
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.camera_alt_rounded,
                            size: 16,
                            color: Color(0xFFE1306C),
                          ),
                          SizedBox(width: 6),
                          Text(
                            '@ligmasasi',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (links.isNotEmpty || regulations != null) ...[
                  const SizedBox(height: 8),
                  // Bağlantılar solda, talimatname en sağda.
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          runSpacing: 6,
                          children: [
                            for (final (icon, color, onTap, label) in links)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Material(
                                  color: color,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: onTap,
                                    child: SizedBox(
                                      width: 32,
                                      height: 32,
                                      child: Icon(
                                        icon,
                                        size: 18,
                                        color: Colors.white,
                                        semanticLabel: label,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (regulations != null)
                        BandIconButton(
                          icon: Icons.gavel_rounded,
                          size: 32,
                          tooltip: 'Talimatname',
                          onTap: regulations,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(int i, Color accent) {
    final (icon, label, colors) = _items[i];
    return _tile(
      icon: icon,
      label: label,
      colors: colors,
      accent: accent,
      selected: activeIndex == i,
      onTap: () => onSelect(i),
    );
  }

  Widget _tile({
    required IconData icon,
    required String label,
    required List<Color> colors,
    required Color accent,
    required bool selected,
    required VoidCallback onTap,
  }) {
    if (v2) return MenuRow(icon: icon, label: label, onTap: onTap);
    return Material(
      color: selected ? Color.lerp(_surface, accent, 0.16) : _surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : Colors.white.withValues(alpha: 0.06),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Profesyonel Ligler" anahtarı: açıkken Puan Durumu'nda turnuvaların
  /// altında büyük 5 ligin puan durumu, ana sayfada skor şeridi. Cihazda
  /// saklanır, varsayılan açık.
  Widget _proStandingsTile() {
    return ValueListenableBuilder<bool>(
      valueListenable: ProStandings.shown,
      builder: (context, on, _) => MenuRow(
        icon: Icons.public_rounded,
        label: 'Profesyonel Ligler',
        onTap: () => ProStandings.setShown(!on),
        trailing: Switch.adaptive(
          value: on,
          activeTrackColor: kAdminAccent,
          onChanged: ProStandings.setShown,
        ),
      ),
    );
  }

  /// "Yazı Boyutu": uygulama içi yazı ölçeği (%90–%120); telefonun yazı
  /// ayarından bağımsız.
  Widget _textSizeTile({bool divider = true}) {
    return ValueListenableBuilder<double>(
      valueListenable: AppTextSize.scale,
      builder: (context, v, _) => MenuRow(
        icon: Icons.format_size_rounded,
        label: 'Yazı Boyutu',
        onTap: () => _pickTextSize(context),
        divider: divider,
        trailing: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(
            AppTextSize.label(v),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickTextSize(BuildContext context) => showDialog<void>(
    context: context,
    builder: (ctx) => ValueListenableBuilder<double>(
      valueListenable: AppTextSize.scale,
      builder: (ctx, v, _) => Dialog(
        backgroundColor: const Color(0xFF1E293B),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Yazı Boyutu',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Telefonun yazı ayarından bağımsızdır; yalnız bu cihazda '
                'geçerli.',
                style: TextStyle(color: Colors.white54, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Yıldızspor 2 – 1 Demirspor',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      '8. hafta · Pazar 20:30 · Şehir Stadı',
                      style: TextStyle(color: Colors.white60, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Düğmeler ölçekten etkilenmez: seçici her boyutta sığar.
              MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: TextScaler.noScaling),
                child: Row(
                  children: [
                    for (final s in AppTextSize.steps) ...[
                      if (s != AppTextSize.steps.first)
                        const SizedBox(width: 6),
                      Expanded(
                        child: Material(
                          color: s == v
                              ? kAdminAccent
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => AppTextSize.set(s),
                            child: SizedBox(
                              height: 40,
                              child: Center(
                                child: Text(
                                  AppTextSize.label(s),
                                  style: TextStyle(
                                    color: s == v
                                        ? kAdminOnAccent
                                        : Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    'Tamam',
                    style: TextStyle(
                      color: kAdminAccent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// "Turnuva Teması" anahtarı: açıkken uygulamanın vurgu rengi seçili
  /// turnuvanın renginden gelir; kapalıyken orijinal yeşil. Cihazda saklanır.
  Widget _themeTile(TournamentTheme t) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppAccent.enabled,
      builder: (context, on, _) {
        final preview = AppAccent.fromTournament(t.primary, t.secondary);
        if (v2) {
          return MenuRow(
            icon: Icons.palette_rounded,
            label: 'Turnuva Teması',
            onTap: () => AppAccent.setEnabled(!on),
            trailing: Switch.adaptive(
              value: on,
              activeTrackColor: preview,
              onChanged: AppAccent.setEnabled,
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: _surface,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => AppAccent.setEnabled(!on),
              child: Container(
                height: 58,
                padding: const EdgeInsets.only(left: 10, right: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [preview, t.secondary],
                        ),
                      ),
                      child: Icon(
                        Icons.palette_rounded,
                        color: AppAccent.onColorFor(preview),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Turnuva Teması',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            on ? 'Turnuva renkleri' : 'Orijinal renkler',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: on,
                      activeTrackColor: preview,
                      onChanged: AppAccent.setEnabled,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Takım sorumlusu kısayolu: menü düğmelerinin altında, belirgin.
  Widget _rosterAddTile(BuildContext context) {
    const ink = Color(0xFF04221A);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Material(
        color: kAdminAccent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            final nav = Navigator.of(context);
            final ctx = nav.context;
            nav.pop(); // çekmeceyi kapat
            RosterAddFlow.start(ctx);
          },
          child: const SizedBox(
            height: 60,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(Icons.person_add_alt_1_rounded, color: ink, size: 24),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kadroya Futbolcu Ekle',
                          style: TextStyle(
                            color: ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Boştaki futbolculardan seç',
                          style: TextStyle(
                            color: Color(0xBF04221A),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Kimlik Doğrulama: admin ve (aktif turnuvada) kurucu başkan / bölge
  /// sorumlusu her zaman görür (başkalarının kimliğini okutur). Takım
  /// sorumlusu kadrosundakileri kadro ekranından doğrular. Diğerleri
  /// "Kimliğini Doğrula" olarak, yalnız kendi profili onaylı değilken
  /// (kendisi ya da yönetici onaylayınca kaybolur). Akış ikisinde de aynı.
  Widget _identityTile(BuildContext context, Color accent) {
    final verifiesOthers = session.hasManagementPanel;
    Widget tile() => Padding(
      padding: EdgeInsets.only(bottom: v2 ? 0 : 8),
      child: _tile(
        icon: Icons.verified_rounded,
        label: verifiesOthers ? 'Kimlik Doğrulama' : 'Kimliğini Doğrula',
        colors: const [Color(0xFF38BDF8), kVerifiedBlue],
        accent: accent,
        selected: false,
        onTap: () {
          final nav = Navigator.of(context);
          final ctx = nav.context;
          nav.pop(); // çekmeceyi kapat
          IdentityVerifyScreen.open(ctx);
        },
      ),
    );
    // Yetkililer başkalarının kimliğini Futbolcu Kayıt ekranından okutur.
    if (verifiesOthers && playerAddMenuVisible(session)) {
      return const SizedBox.shrink();
    }
    if (verifiesOthers) return tile();
    final playerId = (session.playerId ?? '').trim();
    if (playerId.isEmpty) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: IdentityService.changes,
      builder: (context, _, _) => FutureBuilder<bool>(
        future: IdentityService.isVerified(playerId),
        initialData: IdentityService.cached(playerId),
        builder: (context, snap) =>
            snap.data == false ? tile() : const SizedBox.shrink(),
      ),
    );
  }

  /// Sağlık Beyanım: bekleyen beyan varken (Sana Özel "!" sekmesi açıkken
  /// kart dışında da erişim).
  Widget _healthTile(BuildContext context, Color accent) {
    if (!SeasonHealthCard.enabledFor(session)) return const SizedBox.shrink();
    SeasonHealthCard.refresh();
    return ValueListenableBuilder(
      valueListenable: SeasonHealthCard.pending,
      builder: (context, list, _) => list.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              padding: EdgeInsets.only(bottom: v2 ? 0 : 8),
              child: _tile(
                icon: Icons.health_and_safety_outlined,
                label: 'Sağlık Beyanım',
                colors: const [Color(0xFFFBBF24), Color(0xFFD97706)],
                accent: accent,
                selected: false,
                onTap: () {
                  final nav = Navigator.of(context);
                  final ctx = nav.context;
                  nav.pop(); // çekmeceyi kapat
                  SeasonHealthCard.openSheet(ctx);
                },
              ),
            ),
    );
  }

  /// Taraftar hesabı: "Futbolcu Ol". Hesap zaten futbolcuysa ya da durum
  /// okunamazsa görünmez; bağlama talebi bekliyorsa "Onay Bekliyor" yazar.
  Widget _fanLinkTile(BuildContext context, Color accent) {
    return ValueListenableBuilder<int>(
      valueListenable: FanLinkService.changes,
      builder: (context, _, _) => FutureBuilder<FanLinkStatus?>(
        future: FanLinkService.status(),
        builder: (context, snap) {
          final st = snap.data;
          if (st == null || !st.showTile) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(bottom: v2 ? 0 : 8),
            child: _tile(
              icon: Icons.link_rounded,
              label: st.pending ? 'Futbolcu Ol · Onay Bekliyor' : 'Futbolcu Ol',
              colors: const [Color(0xFF38BDF8), kVerifiedBlue],
              accent: accent,
              selected: false,
              onTap: () {
                final nav = Navigator.of(context);
                final ctx = nav.context;
                final session = AppSession.of(context);
                nav.pop(); // çekmeceyi kapat
                // Futbolcu olunca rol ve profil yeniden okunur.
                FanLinkService.start(
                  ctx,
                  onBecamePlayer: session.refreshAccess,
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Giriş yapan kişi: kartına dokununca profil; altında çıkış.
  /// Profil kartı; profili kimlikle doğrulanmışsa tik ve "Doğrulanmış
  /// profil" yazısı.
  Widget _userBlock(Color accent) {
    final playerId = (session.playerId ?? '').trim();
    if (playerId.isEmpty) return _userCard(accent, verified: false);
    return ValueListenableBuilder<int>(
      valueListenable: IdentityService.changes,
      builder: (context, _, _) => FutureBuilder<bool>(
        future: IdentityService.isVerified(playerId),
        initialData: IdentityService.cached(playerId),
        builder: (context, snap) => _userCard(
          accent,
          verified: snap.data == true,
          ibraz: IdentityService.isIbraz(playerId),
        ),
      ),
    );
  }

  Widget _userCard(Color accent, {required bool verified, bool ibraz = false}) {
    final name = (session.displayName ?? '').trim();
    final photo = (session.photoUrl ?? '').trim();
    final selected = activeIndex == MainNavigator.profileTab;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: selected ? Color.lerp(_surface, accent, 0.16) : _surface,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onSelect(MainNavigator.profileTab),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected
                      ? accent
                      : Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent,
                    ),
                    child: photo.isNotEmpty
                        ? WebSafeImage(
                            url: photo,
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          )
                        : Text(
                            name.isEmpty ? '?' : name.characters.first,
                            style: TextStyle(
                              color: accent.computeLuminance() > 0.45
                                  ? const Color(0xFF0B1220)
                                  : Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name.isEmpty ? 'Profilim' : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            if (verified) ...[
                              const SizedBox(width: 5),
                              VerifiedBadge(size: 16, ibraz: ibraz),
                            ],
                          ],
                        ),
                        if (verified)
                          const Text(
                            'Doğrulanmış profil',
                            style: TextStyle(
                              color: kVerifiedBlue,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white38,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Alt ikon şeridi: Bildirim Ayarları (herkes), Turnuva Kodu Gir, Sorun
  /// Bildir; sağda Çıkış. İkona basınca başlığı açılır, açıkken basınca
  /// işlem yapılır.
  Widget _iconStrip(BuildContext context, Color accent) {
    void closeThen(void Function(BuildContext ctx) run) {
      final nav = Navigator.of(context);
      final ctx = nav.context;
      nav.pop(); // çekmeceyi kapat
      run(ctx);
    }

    return Row(
      children: [
        Expanded(
          child: _DrawerIconStrip(
            accent: accent,
            items: [
              (
                Icons.notifications_active_outlined,
                'Bildirimler',
                () => closeThen(
                  (ctx) => Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(
                        name: 'NotificationSettingsScreen',
                      ),
                      builder: (_) =>
                          StyleScope(child: const NotificationSettingsScreen()),
                    ),
                  ),
                ),
              ),
              if (AppSettings.privateLeaguesEnabled.value)
                (Icons.key_rounded, 'Kod Gir', onEnterCode),
              (
                Icons.chat_bubble_outline_rounded,
                'Sorun Bildir',
                () => closeThen(
                  (ctx) => showFeedbackDialog(
                    ctx,
                    role: loggedIn ? session.role : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (loggedIn)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFF87171),
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: const Icon(Icons.logout_rounded, size: 20),
            label: const Text(
              'Çıkış',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            onPressed: onLogout,
          ),
      ],
    );
  }

  Widget _loginButton(Color accent) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: accent.computeLuminance() > 0.45
            ? const Color(0xFF0B1220)
            : Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.login_rounded, size: 20),
      label: const Text(
        'Giriş Yap',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      onPressed: () => onSelect(MainNavigator.profileTab),
    );
  }
}

/// Yeni menünün üstündeki turnuva seçimi: logo, ad, sezon; birden fazla
/// turnuvada dokununca altında liste açılır (bant listesiyle aynı satırlar).
class _TournamentPicker extends StatefulWidget {
  const _TournamentPicker({
    required this.theme,
    required this.season,
    required this.accent,
    required this.onPick,
    this.socials = const [],
    this.onSocial,
    this.onRegulations,
    this.onVideos,
    this.videoCount = 0,
  });

  final TournamentTheme? theme;
  final String season;
  final Color accent;
  final ValueChanged<String> onPick;

  /// (ikon, renk, bağlantı, ad): kartın altında ince çizgiyle ayrılmış
  /// şeritte küçük kare düğmeler (kartın üstü listeyi açar).
  final List<(IconData, Color, String, String)> socials;
  final ValueChanged<String>? onSocial;

  /// Talimatname (yoksa null): şeridin en sağında; yeri yetmezse (ör. dört
  /// hesap + küçük ekran / büyük yazı) yazısız, yalnız ikon.
  final VoidCallback? onRegulations;

  /// Videolar / röportajlar (yoksa null): şeridin sağında, Talimatname'nin
  /// solunda ikon.
  final VoidCallback? onVideos;
  final int videoCount;

  @override
  State<_TournamentPicker> createState() => _TournamentPickerState();
}

class _TournamentPickerState extends State<_TournamentPicker> {
  bool _open = false;

  /// Şeritteki kare düğme (hesaplar, yalnız ikonlu Talimatname); [width]
  /// null: içeriği kadar geniş (yazılı Talimatname).
  Widget _square({
    required VoidCallback onTap,
    required Widget child,
    double? width = 30,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: 30,
          child: Center(widthFactor: 1, child: child),
        ),
      ),
    );
  }

  void _toggle() {
    if (!_open) Follows.load();
    setState(() => _open = !_open);
  }

  @override
  void didUpdateWidget(covariant _TournamentPicker old) {
    super.didUpdateWidget(old);
    // Turnuva / spor değişince açık kalan liste kapanır (boş çerçeve kalmasın).
    if (old.theme?.leagueId != widget.theme?.leagueId) _open = false;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final canSwitch = ActiveTournament.myLeagues.value.length >= 2;
    final logo = (t?.logoUrl ?? '').trim();
    final sub = [
      if (widget.season.trim().isNotEmpty) widget.season.trim(),
      if (canSwitch) 'Turnuvayı değiştir',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.black.withValues(alpha: 0.3),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: canSwitch ? _toggle : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 38,
                        child: logo.isNotEmpty
                            ? WebSafeImage(
                                url: logo,
                                width: 38,
                                height: 38,
                                fit: BoxFit.contain,
                              )
                            : const AppLogo(size: 36),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t?.name ?? (canSwitch ? 'Turnuva seç' : kAppName),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BarlowCondensed',
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                fontSize: 18,
                                height: 1.05,
                              ),
                            ),
                            if (sub.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xBFFFFFFF),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (canSwitch)
                        AnimatedRotation(
                          turns: _open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: const Icon(
                            Icons.expand_more_rounded,
                            color: Colors.white,
                            size: 24,
                            semanticLabel: 'Turnuva değiştir',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.socials.isNotEmpty ||
                  widget.onRegulations != null ||
                  widget.onVideos != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  // Solda hesaplar; sağa hizalı Videolar ve Talimatname
                  // (yalnız ikon).
                  child: Row(
                    children: [
                      for (final (i, (icon, color, url, label))
                          in widget.socials.indexed)
                        Padding(
                          padding: EdgeInsets.only(
                            right: i == widget.socials.length - 1 ? 0 : 6,
                          ),
                          child: _square(
                            onTap: () => widget.onSocial?.call(url),
                            child: Icon(
                              icon,
                              size: 17,
                              color: color,
                              semanticLabel: label,
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (widget.onVideos != null)
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _square(
                              onTap: widget.onVideos!,
                              child: const Icon(
                                Icons.play_circle_rounded,
                                size: 18,
                                color: Color(0xFFF87171),
                                semanticLabel: 'Videolar',
                              ),
                            ),
                            if (widget.videoCount > 0)
                              Positioned(
                                right: -5,
                                top: -5,
                                child: IgnorePointer(
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 16,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEF4444),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      widget.videoCount > 99
                                          ? '99+'
                                          : '${widget.videoCount}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      if (widget.onVideos != null &&
                          widget.onRegulations != null)
                        const SizedBox(width: 6),
                      if (widget.onRegulations != null)
                        _square(
                          onTap: widget.onRegulations!,
                          child: const Icon(
                            Icons.gavel_rounded,
                            size: 17,
                            color: Color(0xFFFBBF24),
                            semanticLabel: 'Talimatname',
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          // Değiştirilecek turnuva yoksa (tek turnuva / spor değişimi) liste
          // çerçevesi boş görünmesin.
          child: !_open || !canSwitch
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Material(
                    color: const Color(0xFF121A2C),
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: widget.accent.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: LeagueChoiceList(
                        // Kendi + takip (en çok league_quick_limit, 3) ve
                        // altta "Tüm Turnuvalar".
                        onPick: (id) {
                          // Tüm Turnuvalar'dan dönüşte menü kapanmış olabilir.
                          if (mounted) setState(() => _open = false);
                          widget.onPick(id);
                        },
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Menünün alttaki küçük ikonları; basılan ikon genişleyip başlığını
/// gösterir, açıkken basınca işlemi yapar.
class _DrawerIconStrip extends StatefulWidget {
  const _DrawerIconStrip({required this.accent, required this.items});

  final Color accent;
  final List<(IconData, String, VoidCallback)> items;

  @override
  State<_DrawerIconStrip> createState() => _DrawerIconStripState();
}

class _DrawerIconStripState extends State<_DrawerIconStrip> {
  int? _open;

  static const _size = 44.0;
  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final n = widget.items.length;
    // Tek satır: kapalı ikonlar yuvarlak, açılan ikon Çıkış'a kadar kalan
    // genişliği alır ve başlığı tam okunur.
    return LayoutBuilder(
      builder: (context, c) {
        final openWidth = (c.maxWidth - (n - 1) * (_size + _gap)).clamp(
          _size,
          double.infinity,
        );
        return Row(
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: _gap),
              _pill(i, accent, open: _open == i, width: openWidth),
            ],
          ],
        );
      },
    );
  }

  Widget _pill(
    int i,
    Color accent, {
    required bool open,
    required double width,
  }) {
    final (icon, label, run) = widget.items[i];
    return Tooltip(
      message: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        width: open ? width : _size,
        height: _size,
        child: Material(
          color: open
              ? Color.lerp(const Color(0xFF1E293B), accent, 0.2)
              : const Color(0xFF1E293B),
          shape: StadiumBorder(
            side: BorderSide(
              color: open ? accent : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              if (open) {
                run();
              } else {
                setState(() => _open = i);
              }
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: open ? 12 : 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: accent),
                  if (open) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: TextStyle(
                          color: accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
