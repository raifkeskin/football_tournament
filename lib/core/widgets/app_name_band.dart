import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/scheduler.dart';

import '../app_navigator.dart';
import '../services/active_tournament.dart';
import '../services/app_session.dart';
import '../services/app_settings.dart';
import '../services/follows.dart';
import '../services/menu_v2.dart';
import '../services/season_category.dart';
import 'admin_page.dart';
import 'app_logo.dart';
import 'notification_bell.dart';
import '../services/notification_center.dart';
import 'web_safe_image.dart';
import '../services/app_accent.dart';

/// Uygulama adı.
const kAppName = 'Lig Masası';

/// Uygulama adı ekranlarda (bant, menü, açılış, logo halkası, afiş) görünsün
/// mü? Geçici olarak kapalı; açmak için true yapmak yeterli.
const kShowAppName = false;

/// Tüm ekranların en üstündeki uygulama adı bandı. Durum çubuğu boşluğunu
/// bant üstlenir; altındaki ekranlara üst boşluk verilmez (çift boşluk
/// olmasın).
class AppNameBand extends StatelessWidget {
  const AppNameBand({super.key, required this.child});

  final Widget child;

  /// Açık olan "genel bant" ekranlarının sayısı (giriş ekranı). Sıfırdan
  /// büyükse bantta turnuva kimliği gösterilmez.
  static final genericScreens = ValueNotifier<int>(0);

  /// Giriş ekranı bandındaki ada dokunuş (gizli admin girişi için giriş
  /// ekranı verir).
  static VoidCallback? onLoginTitleTap;

  /// Yönetim paneli açıkken bantta solda menü, sağda çıkış düğmesi
  /// (panelin ayrı başlık çubuğu yok). null: düğme yok.
  static final panelActions = ValueNotifier<BandActions?>(null);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ColoredBox(
      color: const Color(0xFF0F172A),
      child: Column(
        children: [
          // Kişinin turnuvası temalıysa bant o turnuvanın kimliğiyle.
          KeyedSubtree(
            key: _bandKey,
            // Bant gezginin (Overlay) dışında: Tooltip açılamaz, uzun basınca
            // "No Overlay widget found" hatası verir. Banttaki bütün
            // düğmelerde (sayfaların verdiği düğmeler dahil) ipucu balonu
            // kapalıdır; adlar ekran okuyucu etiketinde kalır.
            child: TooltipVisibility(
              visible: false,
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  ActiveTournament.theme,
                  genericScreens,
                  panelActions,
                  LeagueSwitchScope.panel,
                  LeagueSwitchScope.homeTab,
                  LeagueSwitchScope.calendarTab,
                  LeagueSwitchScope.genericTab,
                  LeagueSwitchScope.bandHidden,
                  LeagueSwitchScope.pageBand,
                  LeagueSwitchScope.tabAction,
                  AppSettings.menuV2Enabled,
                ]),
                builder: (context, _) {
                  // Uygulama bandı da (yönetim paneli, takvim) seçili
                  // turnuvanın renklerini alır; turnuva yoksa yeşil.
                  // Turnuvadan bağımsız bantta (yönetim paneli, profil, bildirim
                  // ekranları) logo ile uygulama adı; sağında sekme düğmesi
                  // olan bantta (Yayın Rehberi takvimi) yer yok, yalnız logo.
                  final tvlBand = _tvlBand(
                    top,
                    ActiveTournament.theme.value,
                    showName: LeagueSwitchScope.tabAction.value == null,
                  );
                  // Sayfa banda kendi içeriğini verdiyse (ör. Turnuva Sayfası).
                  final page = LeagueSwitchScope.pageBand.value;
                  // Yönetim panelinde turnuva kimliği yok: uygulama bandı.
                  // Giriş ekranı: rol kartlarının üstünde logo ve kısa tanıtım.
                  // Giriş ekranının üstüne kendi bandı olan sayfa açıldıysa
                  // (ör. Kayıt Ol) o sayfanın bandı hemen görünür: giriş
                  // ekranı bandı ancak açılış geçişi bitince bıraktığı için
                  // önce giriş bandı görünüyor, sonra bant kısalıp sayfa
                  // yukarı kayıyordu.
                  if (genericScreens.value > 0 && page == null) {
                    return _loginBand(top);
                  }
                  if (LeagueSwitchScope.bandHidden.value) {
                    return SizedBox(height: top);
                  }
                  // Temasız sayfa bandı (ör. Bildirim ayarları): uygulama
                  // logosu ve adı (renk seçili turnuvanın), solda geri.
                  final pageTheme = page?.theme;
                  if (page != null && pageTheme == null) {
                    final center = page.center;
                    return Stack(
                      children: [
                        _tvlBand(
                          top,
                          ActiveTournament.theme.value,
                          showName: true,
                          subtitle: page.subtitle,
                          center: center,
                          trailing: center == null ? null : page.trailing,
                        ),
                        Positioned(
                          left: 4,
                          bottom: 3,
                          child: _BandBackButton(
                            onTap: page.onBack,
                            home: page.home,
                          ),
                        ),
                        // Geri düğmesiyle (48) aynı yükseklikte ortalı: alt
                        // çizgiye taşmaz.
                        if (page.trailing != null && center == null)
                          Positioned(
                            right: 4,
                            bottom: 3,
                            child: SizedBox(
                              height: 48,
                              child: Center(child: page.trailing!),
                            ),
                          ),
                      ],
                    );
                  }
                  if (page != null && page.homeRight) {
                    return _PanelBand(theme: pageTheme!, top: top, page: page);
                  }
                  if (page != null) {
                    return _TournamentBand(
                      theme: pageTheme!,
                      top: top,
                      leading: _BandBackButton(
                        onTap: page.onBack,
                        home: page.home,
                      ),
                      trailing: page.trailing,
                      subtitle: page.subtitle,
                    );
                  }
                  final t =
                      LeagueSwitchScope.panel.value ||
                          LeagueSwitchScope.genericTab.value
                      ? null
                      : ActiveTournament.theme.value;
                  final actions = genericScreens.value > 0
                      ? null
                      : panelActions.value;
                  if (t == null || genericScreens.value > 0) {
                    // Turnuva seçilmemişse de kişinin turnuvaları arasında
                    // geçiş yapılabilsin (giriş ekranında değil).
                    final switcher = genericScreens.value > 0
                        ? null
                        : Positioned(
                            right: 4,
                            bottom: 6,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const LeagueSwitchButton(),
                                ?LeagueSwitchScope.tabAction.value,
                                // Zil menüdeyse bantta yok (menü düğmesi
                                // kapsül olur).
                                NotificationBell(
                                  hideWhenInMenu:
                                      LeagueSwitchScope.homeTab.value,
                                ),
                              ],
                            ),
                          );
                    if (actions == null) {
                      return Stack(
                        children: [
                          tvlBand,
                          ?switcher,
                          if (LeagueSwitchScope.homeTab.value)
                            const Positioned(
                              left: 6,
                              bottom: 6,
                              child: BandMenuButton(),
                            ),
                        ],
                      );
                    }
                    return Stack(
                      children: [
                        tvlBand,
                        Positioned(
                          left: 4,
                          bottom: 3,
                          child: actions.menuButton(Colors.white),
                        ),
                        Positioned(
                          right: 4,
                          bottom: 3,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Yönetim panelinde zil yok.
                              if (actions.onLogout != null)
                                actions.logoutButton(),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return _TournamentBand(theme: t, top: top, actions: actions);
                },
              ),
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginBand(double top) => _LoginBand(top: top);

  Widget _tvlBand(
    double top,
    TournamentTheme? theme, {
    bool showName = false,
    String? subtitle,
    Widget? center,
    Widget? trailing,
  }) {
    final named = showName || kShowAppName;
    final sub = (subtitle ?? '').trim();
    return Column(
      children: [
        // Ortada uygulama logosu. Renk: seçili turnuvanın teması (turnuva
        // bandıyla aynı), yoksa yeşil. Yazı tipi uygulamaya gömülü.
        Container(
          padding: EdgeInsets.only(top: top),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: theme == null
                  ? const [
                      Color(0xFF064E3B),
                      Color(0xFF10B981),
                      Color(0xFF064E3B),
                    ]
                  : [theme.primaryDark, theme.primary, theme.primaryDark],
            ),
            border: Border(
              bottom: theme == null
                  ? const BorderSide(color: Colors.white, width: 1.5)
                  : BorderSide(color: theme.secondary, width: 2),
            ),
          ),
          child: SizedBox(
            height: 50,
            child: Stack(
              children: [
                // Sayfanın kendi orta içeriği: geri düğmesinin sağında, sağda
                // sayfanın düğmeleri.
                // Orta içerik bandın tam ortasında; iki yan eşit pay alır
                // (solda geri düğmesinin yeri, sağda sayfanın düğmeleri).
                if (center != null)
                  Positioned.fill(
                    child: Row(
                      children: [
                        const Expanded(child: SizedBox()),
                        // Bant Scaffold dışında: Material yoksa yazılar sarı
                        // çift alt çizgi ve yedek yazı tipiyle çıkar.
                        Material(
                          type: MaterialType.transparency,
                          child: center,
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: trailing,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const AppLogo(size: 40),
                        if (named) const SizedBox(width: 12),
                        if (named)
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'LİG MASASI',
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: 'BarlowCondensed',
                                  fontStyle: FontStyle.italic,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  fontSize: 18,
                                  height: 1.1,
                                  letterSpacing: 2.6,
                                  decoration: TextDecoration.none,
                                  shadows: [
                                    Shadow(
                                      color: Color(0x66000000),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                              // Sayfa adı (ör. yönetim ekranları): bilgi amaçlı,
                              // küçük ve soluk.
                              if (sub.isNotEmpty)
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 190,
                                  ),
                                  child: Text(
                                    sub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xCCFFFFFF),
                                      fontSize: 11.5,
                                      height: 1.2,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.3,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Giriş ekranı bandı: logo ve uygulama adı.
class _LoginBand extends StatelessWidget {
  const _LoginBand({required this.top});

  final double top;

  @override
  Widget build(BuildContext context) {
    // Klavye açıkken bant küçülür (arma ve ad yarı boya iner); telefon,
    // şifre ve giriş düğmesine yer kalır.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: keyboard ? 0 : 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, t, _) => Container(
        padding: EdgeInsets.fromLTRB(18, top + 6 + 10 * t, 18, 8 + 8 * t),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B3D24), Color(0xFF0F172A)],
          ),
        ),
        child: Row(
          children: [
            // Zeminsiz arma: çerçeve yok, bandın rengi arkadan görünür.
            AppLogo(size: 40 + 22 * t),
            SizedBox(width: 10 + 4 * t),
            Expanded(
              // Gizli admin girişi: ada üç kez dokunmak.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => AppNameBand.onLoginTitleTap?.call(),
                child: Text(
                  _trUpper(kAppName),
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontSize: 22 + 8 * t,
                    height: 1,
                    letterSpacing: 0.8,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Turnuva seçicisi yalnızca ana sekmelerde (Ana Sayfa, Haberler, Fikstür,
/// Puan Durumu, İstatistik) görünür. Üstüne açılan sayfalarda (takım kadrosu,
/// maç detayı, yönetim ekranları) ve Profil / yönetim panelinde turnuva
/// değiştirmek ekrandakini değiştirmediği için gizlenir.
class LeagueSwitchScope {
  LeagueSwitchScope._();

  static final enabled = ValueNotifier<bool>(false);

  /// Yönetim paneli (ve üstüne açılan yönetim ekranları): bant turnuva
  /// kimliği yerine uygulama bandını gösterir; panel tüm turnuvaları yönetir.
  static final panel = ValueNotifier<bool>(false);

  /// Menülü ana sekme en üstte (Ana Sayfa, Puan Durumu, Yayın Rehberi):
  /// bantta solda menü düğmesi.
  static final homeTab = ValueNotifier<bool>(false);

  /// Açık ana sekmenin bantta sağdaki düğmesi (ör. Yayın Rehberi: takvim).
  static final tabAction = ValueNotifier<Widget?>(null);

  /// En üstteki sayfanın banda verdiği içerik (ör. Turnuva Sayfası: geri,
  /// turnuva kimliği, sezon seçici). null: olağan bant.
  static final pageBand = ValueNotifier<PageBand?>(null);
  static final _pageBands = <Route<dynamic>, PageBand>{};

  /// Sayfa kendi bant içeriğini verir (null: kaldırır).
  static void setPageBand(Route<dynamic>? route, PageBand? band) {
    if (route == null) return;
    if (band == null) {
      _pageBands.remove(route);
    } else {
      _pageBands[route] = band;
    }
    _update();
  }

  /// Takvim sekmesi en üstte: turnuva bandı tamamen gizlenir.
  static final calendarTab = ValueNotifier<bool>(false);

  /// Tüm turnuvaları gösteren sekme (Yayın Rehberi) en üstte: bantta tek
  /// bir turnuvanın kimliği yerine uygulama bandı.
  static final genericTab = ValueNotifier<bool>(false);

  /// Ana gezgin çekmecesinin gerçek açılma durumu.
  static final drawerOpen = ValueNotifier<bool>(false);

  static void setDrawerOpen(bool open) {
    if (drawerOpen.value != open) drawerOpen.value = open;
  }

  /// Tam ekran detay gibi sayfalar için ortak bandı gizler.
  static final bandHidden = ValueNotifier<bool>(false);
  static final _bandHiddenRoutes = <Route<dynamic>>{};

  static void setBandHidden(Route<dynamic>? route, bool hidden) {
    if (route == null) return;
    if (hidden) {
      _bandHiddenRoutes.add(route);
    } else {
      _bandHiddenRoutes.remove(route);
    }
    _update();
  }

  /// Bantdaki menü düğmesinin açtığı / kapattığı yan menü (ana gezgin verir).
  static VoidCallback? openMenu;
  static VoidCallback? closeMenu;

  /// Menü açıksa kapatır, kapalıysa açar.
  static void toggleMenu() {
    closeLeagueSwitcher();
    drawerOpen.value ? closeMenu?.call() : openMenu?.call();
  }

  /// Kayıtlı ana gezgin sayfaları ve durumları. Girişten sonra bir an iki
  /// ana gezgin birlikte bulunabilir; eskisi kapanırken yenisinin kaydını
  /// silmesin diye her sayfa kendi kaydını tutar. Geçerli olan en üstteki.
  static final _homes =
      <
        Route<dynamic>,
        ({
          bool mainTab,
          bool panelTab,
          bool homeTab,
          bool calendarTab,
          bool genericTab,
          Widget? action,
        })
      >{};

  /// Kök gezginin gözlemcisi (MaterialApp.navigatorObservers).
  static final NavigatorObserver observer = _TopPageObserver();

  /// Ana gezgin: kendi sayfası ve açık sekmenin ana sekme olup olmadığı.
  static void setHome(
    Route<dynamic>? route, {
    required bool mainTab,
    bool panelTab = false,
    bool homeTab = false,
    bool calendarTab = false,
    bool genericTab = false,
    Widget? action,
  }) {
    if (route == null) return;
    _homes[route] = (
      mainTab: mainTab,
      panelTab: panelTab,
      homeTab: homeTab,
      calendarTab: calendarTab,
      genericTab: genericTab,
      action: action,
    );
    _update();
  }

  static void clearHome(Route<dynamic>? route) {
    if (route != null && _homes.remove(route) != null) _update();
  }

  static void _update() {
    final pageObserver = observer as _TopPageObserver;
    final top = pageObserver.topPage;
    final homeRoute = pageObserver._stack.reversed
        .cast<Route<dynamic>?>()
        .firstWhere(
          (route) => route != null && _homes.containsKey(route),
          orElse: () => null,
        );
    final home = homeRoute == null ? null : _homes[homeRoute];
    final isHomeTop = top != null && top == homeRoute;
    final v = isHomeTop && home != null && home.mainTab;
    final p = home != null && home.panelTab;
    final h = isHomeTop && home != null && home.homeTab;
    final c = isHomeTop && home != null && home.calendarTab;
    final g = isHomeTop && home != null && home.genericTab;
    final hidden = c || (top != null && _bandHiddenRoutes.contains(top));
    final pb = top == null ? null : _pageBands[top];
    final a = isHomeTop ? home?.action : null;
    if (enabled.value == v &&
        panel.value == p &&
        homeTab.value == h &&
        calendarTab.value == c &&
        genericTab.value == g &&
        bandHidden.value == hidden &&
        pageBand.value == pb &&
        tabAction.value == a) {
      return;
    }
    // Gezinme ya da çizim sırasında bandı yeniden kurmak hata verir: çerçeve
    // bitince uygula.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _update());
      return;
    }
    enabled.value = v;
    panel.value = p;
    homeTab.value = h;
    calendarTab.value = c;
    genericTab.value = g;
    bandHidden.value = hidden;
    pageBand.value = pb;
    tabAction.value = a;
  }
}

/// Sayfanın banda verdiği içerik: solda geri düğmesi, ortada [theme]
/// turnuvasının logosu ve adı (varsa altında küçük puntoyla [subtitle]),
/// sağda [trailing].
@immutable
class PageBand {
  const PageBand({
    this.theme,
    required this.onBack,
    this.trailing,
    this.subtitle,
    this.home = false,
    this.homeRight = false,
    this.onTitleTap,
    this.center,
  });

  /// Verilirse temasız sayfa bandında logo ve uygulama adı yerine bu içerik
  /// (geri düğmesinin sağında, sola yaslı; ör. takım sayfasında sezon).
  final Widget? center;

  /// true: turnuva kimliği sola yaslı, Ana Sayfa simgesi (altında yazısıyla)
  /// sağda; [onTitleTap] verilirse turnuva alanı ▾ ile seçilebilir.
  final bool homeRight;
  final VoidCallback? onTitleTap;

  /// true: soldaki düğme geri oku yerine ev (Ana Sayfa).
  final bool home;

  /// null: kişinin aktif turnuvasının bandı (yoksa uygulama bandı).
  final TournamentTheme? theme;
  final VoidCallback onBack;
  final Widget? trailing;

  /// Ör. yönetim ekranlarında "2026 Sezonu · A Grubu".
  final String? subtitle;
}

/// Sayfayı bantta geri düğmesiyle gösterir (başlık çubuğu olmayan
/// sayfalar için): [child] açıkken bant solunda geri, ortada kişinin
/// turnuvası.
class BandBackPage extends StatefulWidget {
  const BandBackPage({
    super.key,
    required this.child,
    this.subtitle,
    this.theme,
    this.trailing,
    this.home = false,
    this.homeRight = false,
    this.onTitleTap,
    this.center,
  });

  final Widget child;

  /// Bkz. [PageBand.center].
  final Widget? center;

  /// Bkz. [PageBand.homeRight].
  final bool homeRight;
  final VoidCallback? onTitleTap;

  /// Soldaki düğme ev simgesi (Ana Sayfa'ya döner).
  final bool home;

  /// Bantta sağda (ör. arama ekranında kapat).
  final Widget? trailing;

  /// Verilirse bantta bu turnuvanın logosu ve adı (yoksa uygulama bandı).
  final TournamentTheme? theme;

  /// Bantta uygulama adının altında küçük puntoyla sayfa adı.
  final String? subtitle;

  @override
  State<BandBackPage> createState() => _BandBackPageState();
}

class _BandBackPageState extends State<BandBackPage> {
  ModalRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    _route = route;
    LeagueSwitchScope.setPageBand(
      route,
      PageBand(
        theme: widget.theme,
        subtitle: widget.subtitle,
        trailing: widget.trailing,
        home: widget.home,
        homeRight: widget.homeRight,
        onTitleTap: widget.onTitleTap,
        center: widget.center,
        onBack: () => Navigator.of(context).maybePop(),
      ),
    );
  }

  /// Tema / başlık değişirse bant da güncellenir (ör. panelde turnuva
  /// seçimi).
  @override
  void didUpdateWidget(covariant BandBackPage old) {
    super.didUpdateWidget(old);
    if (old.theme?.leagueId != widget.theme?.leagueId ||
        old.subtitle != widget.subtitle ||
        old.homeRight != widget.homeRight ||
        (old.onTitleTap == null) != (widget.onTitleTap == null) ||
        (old.trailing == null) != (widget.trailing == null)) {
      _push();
    } else if (widget.center != null) {
      // Orta içerik (sezon) ve sağdaki düğmeler sayfanın durumuna bağlı:
      // her güncellemede bant da yenilenir (yapım bittikten sonra).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push();
      });
    }
  }

  void _push() => LeagueSwitchScope.setPageBand(
    _route,
    PageBand(
      theme: widget.theme,
      subtitle: widget.subtitle,
      trailing: widget.trailing,
      home: widget.home,
      homeRight: widget.homeRight,
      onTitleTap: widget.onTitleTap,
      center: widget.center,
      onBack: () => Navigator.of(context).maybePop(),
    ),
  );

  @override
  void dispose() {
    LeagueSwitchScope.setPageBand(_route, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Bandın kök gezgin katmanındaki konumu (bandın altında açılan listeler
/// için).
Rect? bandRectInOverlay() {
  final nav = appNavigatorKey.currentState;
  final box = _bandKey.currentContext?.findRenderObject() as RenderBox?;
  if (nav == null || box == null) return null;
  final overlayBox = nav.overlay?.context.findRenderObject() as RenderBox?;
  final topLeft = overlayBox == null
      ? box.localToGlobal(Offset.zero)
      : box.localToGlobal(Offset.zero) - overlayBox.localToGlobal(Offset.zero);
  return topLeft & box.size;
}

/// Bantta geri düğmesi (en solda).
class _BandBackButton extends StatelessWidget {
  const _BandBackButton({required this.onTap, this.home = false});

  final VoidCallback onTap;
  final bool home;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: IconButton(
        // Tooltip yok: bant Overlay'in dışında (uzun basınca "No Overlay
        // widget found" hatası veriyordu); ad, ikonun etiketinde.
        onPressed: onTap,
        icon: Icon(
          home ? Icons.home_rounded : Icons.arrow_back_ios_new_rounded,
          color: Colors.white,
          size: home ? 26 : 22,
          semanticLabel: home ? 'Ana Sayfa' : 'Geri',
        ),
      ),
    );
  }
}

/// En üstteki tam sayfayı izler (açılır pencereler / diyaloglar sayılmaz).
class _TopPageObserver extends NavigatorObserver {
  final _stack = <Route<dynamic>>[];

  Route<dynamic>? get topPage {
    for (var i = _stack.length - 1; i >= 0; i--) {
      if (_stack[i] is PageRoute) return _stack[i];
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    LeagueSwitchScope._update();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    LeagueSwitchScope._update();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    LeagueSwitchScope._update();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (newRoute != null) {
      if (i >= 0) {
        _stack[i] = newRoute;
      } else {
        _stack.add(newRoute);
      }
    } else if (i >= 0) {
      _stack.removeAt(i);
    }
    LeagueSwitchScope._update();
  }
}

/// Bandın konumu (açılır liste bandın hemen altına yerleşir).
final _bandKey = GlobalKey();

/// Açılır liste açıkken ok yukarı döner.
final _switcherOpen = ValueNotifier<bool>(false);

/// Açık turnuva listesi (bant gezginin dışında: menü, arama, zil gibi bant
/// düğmelerine basılınca liste kendiliğinden kapanmalı).
_LeagueDropdownRoute? _switcherRoute;

/// Turnuva listesi açıksa seçim yapmadan kapatır.
void closeLeagueSwitcher() {
  final route = _switcherRoute;
  if (route == null || !route.isActive) return;
  route.navigator?.removeRoute(route);
}

/// Bant seçicisi: kişinin birden fazla turnuvası varsa ▾ düğmesi; dokununca
/// bandın altında turnuva listesi açılır. Tek turnuvada hiçbir şey çizmez.
class LeagueSwitchButton extends StatelessWidget {
  const LeagueSwitchButton({super.key, this.color = Colors.white});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final isAdmin = AppSession.of(context).value.isAdmin;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ActiveTournament.myLeagues,
        LeagueSwitchScope.enabled,
        AppSettings.menuV2Enabled,
      ]),
      builder: (context, _) {
        // Yeni menüde turnuva seçimi yan menüde: bantta ad yalnız bilgi.
        if (ActiveTournament.myLeagues.value.length < 2 ||
            !LeagueSwitchScope.enabled.value ||
            MenuV2.on(isAdmin: isAdmin)) {
          return const SizedBox.shrink();
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showLeagueSwitcher(),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: ValueListenableBuilder<bool>(
              valueListenable: _switcherOpen,
              builder: (context, open, _) => AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: color,
                  size: 26,
                  semanticLabel: 'Turnuva değiştir',
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Turnuva listesi: bandın hemen altında, sağa yaslı açılır kart. Seçim:
/// tema, ortak filtre ve cihazdaki tercih birlikte değişir.
Future<void> showLeagueSwitcher() async {
  final nav = appNavigatorKey.currentState;
  final box = _bandKey.currentContext?.findRenderObject() as RenderBox?;
  if (nav == null ||
      box == null ||
      _switcherOpen.value ||
      !LeagueSwitchScope.enabled.value) {
    return;
  }
  // Liste gezginin katmanında çizilir; gezgin bandın altından başladığı
  // için bandın konumu o katmana göre hesaplanır (yoksa bant yüksekliği iki
  // kez sayılır ve liste aşağıda açılır).
  final overlayBox = nav.overlay?.context.findRenderObject() as RenderBox?;
  final topLeft = overlayBox == null
      ? box.localToGlobal(Offset.zero)
      : box.localToGlobal(Offset.zero) - overlayBox.localToGlobal(Offset.zero);
  final band = topLeft & box.size;
  _switcherOpen.value = true;
  await Follows.load();
  final route = _switcherRoute = _LeagueDropdownRoute(band: band);
  final picked = await nav.push<String>(route);
  if (_switcherRoute == route) _switcherRoute = null;
  _switcherOpen.value = false;
  if (picked == null || picked == ActiveTournament.currentLeagueId.value) {
    return;
  }
  await ActiveTournament.choose(picked);
}

/// Bandın altında açılan turnuva listesi, verilen [items] ile (ör. Yönetim
/// Paneli: yalnız yönetilen turnuvalar). Uygulamanın aktif turnuvasını
/// değiştirmez; seçilen turnuva kimliğini döndürür.
Future<String?> showBandLeagueList({
  required List<LeagueChoice> items,
  required String? selectedId,
}) async {
  final nav = appNavigatorKey.currentState;
  final box = _bandKey.currentContext?.findRenderObject() as RenderBox?;
  if (nav == null || box == null || _switcherOpen.value) return null;
  final overlayBox = nav.overlay?.context.findRenderObject() as RenderBox?;
  final topLeft = overlayBox == null
      ? box.localToGlobal(Offset.zero)
      : box.localToGlobal(Offset.zero) - overlayBox.localToGlobal(Offset.zero);
  _switcherOpen.value = true;
  final route = _switcherRoute = _LeagueDropdownRoute(
    band: topLeft & box.size,
    items: items,
    selectedId: selectedId,
  );
  final picked = await nav.push<String>(route);
  if (_switcherRoute == route) _switcherRoute = null;
  _switcherOpen.value = false;
  return picked;
}

class _LeagueDropdownRoute extends PopupRoute<String> {
  _LeagueDropdownRoute({required this.band, this.items, this.selectedId});

  final Rect band;

  /// Verilirse bu liste gösterilir (yıldız başlıkları olmadan).
  final List<LeagueChoice>? items;
  final String? selectedId;

  @override
  Color? get barrierColor => Colors.black38;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Kapat';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 180);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    // Yıldızlanan turnuvalar önce; her grup kendi içinde alfabetiktir.
    final custom = items != null;
    final all = items ?? ActiveTournament.myLeagues.value;
    final followed = custom ? const <String>{} : Follows.leagues.value;
    final leagues = [...all]
      ..sort((a, b) {
        final followedOrder = (followed.contains(b.id) ? 1 : 0).compareTo(
          followed.contains(a.id) ? 1 : 0,
        );
        if (followedOrder != 0) return followedOrder;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final current = custom
        ? selectedId
        : ActiveTournament.currentLeagueId.value;
    final accent = AppAccent.band;
    final maxHeight = MediaQuery.sizeOf(context).height - band.bottom - 24;
    // Bandın hemen altına yapışık, bant genişliğinde aşağı açılan liste.
    return Stack(
      children: [
        Positioned(
          top: band.bottom,
          left: band.left,
          width: band.width,
          child: SizeTransition(
            sizeFactor: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            alignment: Alignment.topCenter,
            child: Material(
              color: const Color(0xFF1E293B),
              elevation: 12,
              shadowColor: Colors.black,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (final (i, l) in leagues.indexed) ...[
                      if (followed.contains(l.id) && i == 0)
                        const _LeagueGroupHeader('Yıldızlı turnuvalar'),
                      if (!custom &&
                          !followed.contains(l.id) &&
                          (i == 0 || followed.contains(leagues[i - 1].id)))
                        const _LeagueGroupHeader('Diğer turnuvalar'),
                      _LeagueRow(
                        league: l,
                        selected: l.id == current,
                        accent: accent,
                        showStar: !custom,
                        // Seçince liste kapanır, turnuva değişir.
                        onTap: () => Navigator.pop(context, l.id),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Yan menüdeki turnuva listesi (yeni menü): önce yıldızlılar, sonra
/// kendi turnuvaları, sonra diğerleri (her grup alfabetik). [limit] verilirse ilk
/// [limit] turnuva + "Tümünü gör (n)": tam ekran, aramalı liste.
class LeagueChoiceList extends StatefulWidget {
  const LeagueChoiceList({super.key, required this.onPick, this.limit});

  final ValueChanged<String> onPick;
  final int? limit;

  @override
  State<LeagueChoiceList> createState() => _LeagueChoiceListState();
}

/// Sıra: yıldızlılar, kendi turnuvaları, diğerleri; grup içinde alfabetik.
List<LeagueChoice> _orderLeagues(List<LeagueChoice> all, Set<String> followed) {
  int rank(LeagueChoice l) => followed.contains(l.id) ? 0 : (l.isOwn ? 1 : 2);
  return [...all]..sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

class _LeagueChoiceListState extends State<LeagueChoiceList> {
  late final Set<String> _followed = {...Follows.leagues.value};

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<LeagueChoice>>(
      valueListenable: ActiveTournament.myLeagues,
      builder: (context, all, _) {
        final leagues = _orderLeagues(all, _followed);
        final current = ActiveTournament.currentLeagueId.value;
        final accent = AppAccent.band;
        final limit = widget.limit;
        final shown = limit != null && leagues.length > limit
            ? leagues.take(limit).toList()
            : leagues;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in shown)
              _LeagueRow(
                league: l,
                selected: l.id == current,
                accent: accent,
                onTap: () => widget.onPick(l.id),
              ),
            if (shown.length < leagues.length)
              TextButton(
                onPressed: () async {
                  final id = await LeagueChoiceScreen.open(context);
                  if (id != null) widget.onPick(id);
                },
                child: Text(
                  'Tümünü gör (${leagues.length})  ›',
                  style: TextStyle(color: accent, fontWeight: FontWeight.w800),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Tüm turnuvalar (menüde "Tümünü gör"): arama, Tümü / Kendi / Takip
/// süzgeci, bölümler. Seçilen turnuva id'si döner.
class LeagueChoiceScreen extends StatefulWidget {
  const LeagueChoiceScreen({super.key});

  static Future<String?> open(BuildContext context) =>
      Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          settings: const RouteSettings(name: 'LeagueChoiceScreen'),
          builder: (_) => const LeagueChoiceScreen(),
        ),
      );

  @override
  State<LeagueChoiceScreen> createState() => _LeagueChoiceScreenState();
}

class _LeagueChoiceScreenState extends State<LeagueChoiceScreen> {
  late final Set<String> _followed = {...Follows.leagues.value};
  final _q = TextEditingController();

  /// 0 Tümü, 1 Kendi, 2 Takip.
  int _filter = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  static String _norm(String s) => s
      .replaceAll('İ', 'i')
      .replaceAll('I', 'ı')
      .toLowerCase()
      .replaceAll('ı', 'i')
      .replaceAll('ğ', 'g')
      .replaceAll('ü', 'u')
      .replaceAll('ş', 's')
      .replaceAll('ö', 'o')
      .replaceAll('ç', 'c');

  @override
  Widget build(BuildContext context) {
    final accent = AppAccent.band;
    final current = ActiveTournament.currentLeagueId.value;
    final q = _norm(_q.text.trim());
    final leagues = _orderLeagues(ActiveTournament.myLeagues.value, _followed)
        .where((l) {
          if (_filter == 1 && !l.isOwn) return false;
          if (_filter == 2 && !_followed.contains(l.id)) return false;
          return q.isEmpty || _norm(l.name).contains(q);
        })
        .toList();
    String section(LeagueChoice l) => _followed.contains(l.id)
        ? 'Takip ettiklerin'
        : l.isOwn
        ? 'Kendi turnuvaların'
        : 'Diğer turnuvalar';
    Widget chip(int i, String label) {
      final on = _filter == i;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: on,
          showCheckmark: false,
          onSelected: (_) => setState(() => _filter = i),
          selectedColor: accent,
          backgroundColor: const Color(0xFF1E293B),
          side: BorderSide(
            color: on ? accent : Colors.white.withValues(alpha: 0.16),
          ),
          labelStyle: TextStyle(
            color: on ? Colors.white : const Color(0xFFCBD5E1),
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }

    return AdminPageScaffold(
      title: 'Turnuva seç',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: TextField(
              controller: _q,
              autofocus: false,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Turnuva ara',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                prefixIcon: Icon(Icons.search_rounded, color: accent),
                filled: true,
                fillColor: const Color(0xFF1E293B),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [chip(0, 'Tümü'), chip(1, 'Kendi'), chip(2, 'Takip')],
            ),
          ),
          Expanded(
            child: leagues.isEmpty
                ? const Center(
                    child: Text(
                      'Turnuva bulunamadı.',
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final (i, l) in leagues.indexed) ...[
                        if (i == 0 || section(leagues[i - 1]) != section(l))
                          _LeagueGroupHeader(section(l)),
                        _LeagueRow(
                          league: l,
                          selected: l.id == current,
                          accent: accent,
                          onTap: () => Navigator.of(context).pop(l.id),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _LeagueGroupHeader extends StatelessWidget {
  const _LeagueGroupHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF334155))),
      ),
      child: Text(
        _trUpper(label),
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _LeagueRow extends StatelessWidget {
  const _LeagueRow({
    required this.league,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.showStar = true,
  });

  final bool showStar;
  final LeagueChoice league;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initials = league.name.trim().isEmpty
        ? '?'
        : _trUpper(
            league.name.trim().split(RegExp(r'\s+')).first,
          ).characters.take(2).toString();
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              height: 30,
              child: league.logoUrl.isNotEmpty
                  ? WebSafeImage(
                      url: league.logoUrl,
                      width: 30,
                      height: 30,
                      fit: BoxFit.contain,
                    )
                  : Container(
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF475569),
                      ),
                      child: Text(
                        initials,
                        style: const TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          fontSize: 14,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                league.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (selected) Icon(Icons.check_rounded, color: accent, size: 20),
            if (showStar)
              FollowStar(
                kind: FollowKind.league,
                id: league.id,
                dense: true,
                idleColor: const Color(0xFF64748B),
              ),
          ],
        ),
      ),
    );
  }
}

/// Yönetim Paneli bandı: solda turnuva kimliği (birden fazla turnuvada ▾ ile
/// seçilir), sağda Ana Sayfa simgesi ve yazısı.
class _PanelBand extends StatelessWidget {
  const _PanelBand({
    required this.theme,
    required this.top,
    required this.page,
  });

  final TournamentTheme theme;
  final double top;
  final PageBand page;

  @override
  Widget build(BuildContext context) {
    final sub = (page.subtitle ?? '').trim();
    return Container(
      padding: EdgeInsets.only(top: top),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.primaryDark, theme.primary, theme.primaryDark],
        ),
        border: Border(bottom: BorderSide(color: theme.secondary, width: 2)),
      ),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: page.onTitleTap,
                child: Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: Row(
                    children: [
                      if (theme.logoUrl.isNotEmpty) ...[
                        WebSafeImage(
                          url: theme.logoUrl,
                          width: 36,
                          height: 36,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 10),
                      ],
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _trUpper(theme.name),
                                maxLines: 1,
                                style: _BandTitle._style.copyWith(
                                  fontSize: 15,
                                  letterSpacing: 0.8,
                                  height: 1.1,
                                ),
                              ),
                            ),
                            if (sub.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  height: 1.1,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (page.onTitleTap != null)
                        const Padding(
                          padding: EdgeInsets.only(left: 2),
                          child: Icon(
                            Icons.expand_more_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: page.onBack,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.home_rounded,
                        color: Colors.white,
                        size: 26,
                        semanticLabel: 'Ana Sayfa',
                      ),
                      Text(
                        'Ana sayfa',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Turnuva kimliğiyle bant: turnuvanın renkleri, solda logosu, yanında adı;
/// sağda bildirim zili.
class _TournamentBand extends StatelessWidget {
  const _TournamentBand({
    required this.theme,
    required this.top,
    this.actions,
    this.leading,
    this.trailing,
    this.subtitle,
  });

  final TournamentTheme theme;
  final double top;
  final BandActions? actions;

  /// Verilirse turnuva adının altında küçük puntoyla (tek satır).
  final String? subtitle;

  /// Verilirse soldaki düğme (ör. geri); yoksa menü / panel düğmesi.
  final Widget? leading;

  /// Verilirse sağdaki içerik (ör. sezon seçici); yoksa bildirim zili.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isAdmin = AppSession.of(context).value.isAdmin;
    final menuV2 = MenuV2.on(isAdmin: isAdmin);
    // Solda menü düğmesi: zil menüdeyse bantta yok, okunmamış varsa düğme
    // zil + sayı kapsülü olur (yer sabit: sayı gelince ad kaymaz).
    final menuButtonLeft =
        leading == null && actions == null && LeagueSwitchScope.homeTab.value;
    final capsule =
        menuButtonLeft && NotificationBell.inMenu(isAdmin: isAdmin);
    final Widget left =
        leading ??
        (actions != null
            ? actions!.menuButton(Colors.white)
            : LeagueSwitchScope.homeTab.value
            ? const Padding(
                padding: EdgeInsets.only(left: 6),
                child: BandMenuButton(),
              )
            : const SizedBox.shrink());
    final Widget right =
        trailing ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Zil ile aynı hizada (ortalı), arada küçük boşluk.
            if (LeagueSwitchScope.tabAction.value != null) ...[
              LeagueSwitchScope.tabAction.value!,
              const SizedBox(width: 4),
            ],
            // Yönetim panelinde zil yok.
            if (actions == null)
              NotificationBell(hideWhenInMenu: menuButtonLeft),
            if (actions?.onLogout != null)
              actions!.logoutButton()
            else
              const SizedBox(width: 4),
          ],
        );
    // İki yan eşit genişlikte: turnuva kimliği tam ortada kalır. Yan
    // genişlik sağdaki içeriğe göre (zil tek başına daha dar).
    // Sağda tek simge düğmesi (ör. panelde turnuva seçici) zil kadar yer
    // kaplar; ad kesilmesin.
    final iconOnly = trailing is IconButton || trailing is BandIconButton;
    final side =
        (trailing != null && !iconOnly) ||
            actions?.onLogout != null ||
            capsule
        ? 104.0
        : LeagueSwitchScope.tabAction.value != null
        ? 88.0
        : 54.0;
    return Container(
      padding: EdgeInsets.only(top: top),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.primaryDark, theme.primary, theme.primaryDark],
        ),
        border: Border(bottom: BorderSide(color: theme.secondary, width: 2)),
      ),
      child: SizedBox(
        height: 50,
        child: Row(
          children: [
            SizedBox(
              width: side,
              child: Align(alignment: Alignment.centerLeft, child: left),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (leading == null &&
                      ActiveTournament.myLeagues.value.length > 1 &&
                      !menuV2) {
                    showLeagueSwitcher();
                  }
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (theme.logoUrl.isNotEmpty) ...[
                      WebSafeImage(
                        url: theme.logoUrl,
                        width: 34,
                        height: 34,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: (subtitle ?? '').trim().isEmpty
                          // Birden çok aktif sezon (yaş kategorisi): adın
                          // altında seçilebilir kategori satırı.
                          ? ValueListenableBuilder<int>(
                              valueListenable: SeasonCategory.changes,
                              // Sezon şeridi açıksa seçim ana sayfadaki
                              // şeritte; bantta yalnız turnuva adı.
                              builder: (context, _, _) =>
                                  SeasonCategory.activeCached(
                                            theme.leagueId,
                                          ).length <
                                          2 ||
                                      AppSession.of(context).value.isAdmin ||
                                      AppSettings.seasonStripEnabled.value
                                  ? _BandTitle(_trUpper(theme.name))
                                  : Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            _trUpper(theme.name),
                                            maxLines: 1,
                                            style: _BandTitle._style.copyWith(
                                              fontSize: 15,
                                              letterSpacing: 0.8,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                        SeasonCategoryBandLine(
                                          leagueId: theme.leagueId,
                                        ),
                                      ],
                                    ),
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Uzun ad kesilmez, sığana kadar küçülür.
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _trUpper(theme.name),
                                    maxLines: 1,
                                    style: _BandTitle._style.copyWith(
                                      fontSize: 14,
                                      letterSpacing: 0.8,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle!.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    height: 1.1,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    if (leading == null)
                      LeagueSwitchButton(color: theme.secondary),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: side,
              child: Align(alignment: Alignment.centerRight, child: right),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bant ortasındaki turnuva adı: tek satıra sığarsa 16 punto; sığmazsa
/// 13 puntoya iner ve iki satıra bölünür (son kelimeler alt satırda).
class _BandTitle extends StatelessWidget {
  const _BandTitle(this.text);

  final String text;

  static const _style = TextStyle(
    fontFamily: 'BarlowCondensed',
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w800,
    color: Colors.white,
    fontSize: 16,
    letterSpacing: 1.2,
    decoration: TextDecoration.none,
    shadows: [Shadow(color: Color(0x66000000), blurRadius: 4)],
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: _style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: c.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        if (fits) {
          return Text(text, maxLines: 1, style: _style);
        }
        return Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: _style.copyWith(fontSize: 13, letterSpacing: 0.8, height: 1),
        );
      },
    );
  }
}

/// Menü düğmesi: futbol topu. Menü açılırken top dilimlere ayrılır
/// (hamburger), sonra dilimler X olur; X'e basınca menü kapanır ve top
/// yeniden birleşir.
class BandMenuButton extends StatefulWidget {
  const BandMenuButton({super.key, this.size = 40});

  final double size;

  @override
  State<BandMenuButton> createState() => _BandMenuButtonState();
}

class _BandMenuButtonState extends State<BandMenuButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 560),
    vsync: this,
  );
  static ui.Image? _ballImage;

  @override
  void initState() {
    super.initState();
    LeagueSwitchScope.drawerOpen.addListener(_syncDrawerState);
    _controller.value = LeagueSwitchScope.drawerOpen.value ? 1 : 0;
    if (_ballImage == null) _loadBallImage();
  }

  Future<void> _loadBallImage() async {
    try {
      final data = await rootBundle.load('assets/images/menu_soccer_ball.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      _ballImage ??= frame.image;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void _syncDrawerState() {
    if (LeagueSwitchScope.drawerOpen.value) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    LeagueSwitchScope.drawerOpen.removeListener(_syncDrawerState);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = LeagueSwitchScope.drawerOpen.value;
    // Turnuva Teması açıkken saha çizgili yuvarlak düğme (çerçeve turnuva
    // renginde); kapalıyken (orijinal renkler) top. Tema değişince bütün
    // ağaç yeniden çizilir (AppAccent).
    final ring = _themedBandRing();
    _controller.duration = Duration(milliseconds: ring != null ? 380 : 560);
    final isAdmin = AppSession.of(context).value.isAdmin;
    return ListenableBuilder(
      listenable: NotificationBell.changes,
      builder: (context, _) {
        final n = NotificationCenter.unread.value;
        final button = _button(isOpen, ring, n);
        if (n <= 0 ||
            !NotificationCenter.enabled.value ||
            !NotificationBell.inMenu(isAdmin: isAdmin)) {
          return button;
        }
        return _MenuBellCapsule(count: n, child: button);
      },
    );
  }

  Widget _button(bool isOpen, Color? ring, int unread) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: LeagueSwitchScope.toggleMenu,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Semantics(
            button: true,
            label: isOpen
                ? 'Menüyü kapat'
                : unread > 0
                ? 'Menüyü aç, $unread okunmamış bildirim'
                : 'Menüyü aç',
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: ring != null
                    ? _PitchMenuPainter(progress: _controller.value, ring: ring)
                    : _BallMenuPainter(
                        progress: _controller.value,
                        ballImage: _ballImage,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Okunmamış bildirim varken menü düğmesi: yarı saydam kapsülde düğme ve
/// yanında altın zil + sayı (9+). Kapsülün tamamı menüyü açar; zil
/// menüde, profilin yanında.
class _MenuBellCapsule extends StatelessWidget {
  const _MenuBellCapsule({required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: LeagueSwitchScope.toggleMenu,
      child: Container(
        padding: const EdgeInsets.only(right: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            child,
            const SizedBox(width: 2),
            Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFBC02D),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.notifications_rounded,
                    size: 13,
                    color: Color(0xFF3B2600),
                  ),
                  const SizedBox(width: 2),
                  Text(
                    count > 9 ? '9+' : '$count',
                    style: const TextStyle(
                      color: Color(0xFF3B2600),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      decoration: TextDecoration.none,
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

/// Uygulamanın yuvarlak üst çubuk düğmesi (menü topuyla aynı görünüm):
/// yarı saydam zemin, yeşil ince kenar, beyaz ikon.
class BandIconButton extends StatelessWidget {
  const BandIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 40,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ring = _themedBandRing();
    final button = Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          closeLeagueSwitcher();
          onTap();
        },
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.08),
            // Turnuva Teması açıkken kenar turnuva renginde (menü düğmesiyle
            // aynı); kapalıyken yeşil.
            border: Border.all(
              color: ring != null
                  ? ring.withValues(alpha: 0.85)
                  : _BallMenuPainter.glow.withValues(alpha: 0.55),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: (ring ?? _BallMenuPainter.glow).withValues(
                  alpha: ring != null ? 0.3 : 0.25,
                ),
                blurRadius: 8,
              ),
            ],
          ),
          child: Icon(icon, color: Colors.white, size: size * 0.5),
        ),
      ),
    );
    final label = tooltip;
    if (label == null) return button;
    // Bantta (gezginin üstünde) Overlay yoktur: Tooltip uzun basınca hata
    // verir; orada ad yalnız ekran okuyucuya verilir.
    return Overlay.maybeOf(context) == null
        ? Semantics(label: label, button: true, child: button)
        : Tooltip(message: label, child: button);
  }
}

/// Turnuva Teması açıkken bant düğmelerinin çerçeve rengi: seçili
/// turnuvanın ikinci rengi (bandın alt çizgisiyle aynı). Tema kapalıysa null
/// (eski yeşil görünüm, menüde top).
Color? _themedBandRing() {
  if (!AppAccent.active) return null;
  return ActiveTournament.theme.value?.secondary ?? Colors.white;
}

/// Turnuva Teması açıkken menü düğmesi: yuvarlak düğmede saha çizgisi
/// (ortadaki çizgide santra yuvarlağı), çerçeve [ring] renginde. Açılırken
/// üst ve alt çizgi X olur, orta çizgi kaybolur, yuvarlak santra noktasına
/// küçülür.
class _PitchMenuPainter extends CustomPainter {
  const _PitchMenuPainter({required this.progress, required this.ring});

  final double progress;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / 40;
    final c = size.center(Offset.zero);
    final t = Curves.easeInOutCubic.transform(progress.clamp(0.0, 1.0));
    final r = 20 * k - 0.8 * k;
    canvas.drawCircle(
      c,
      r,
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * k
        ..color = ring,
    );
    final stroke = 2.2 * k;
    void line(double dy, double angle, double scale, double alpha) {
      if (alpha <= 0 || scale <= 0) return;
      // 18 birim boy (yuvarlak uçlar dahil).
      final half = (9 * k - stroke / 2) * scale;
      canvas.save();
      canvas.translate(c.dx, c.dy + dy);
      canvas.rotate(angle);
      canvas.drawLine(
        Offset(-half, 0),
        Offset(half, 0),
        Paint()
          ..color = Colors.white.withValues(alpha: alpha)
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }

    line(-6.5 * k * (1 - t), 0.785398 * t, 1, 1);
    line(0, 0, 1 - t, 1 - t);
    line(6.5 * k * (1 - t), -0.785398 * t, 1, 1);
    // Santra yuvarlağı → turnuva renginde santra noktası.
    if (t < 1) {
      canvas.drawCircle(
        c,
        ui.lerpDouble(3.1 * k, 2.2 * k, t)!,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * k
          ..color = Colors.white.withValues(alpha: 1 - t),
      );
    }
    if (t > 0) {
      canvas.drawCircle(
        c,
        3.3 * k,
        Paint()..color = Colors.black.withValues(alpha: 0.4 * t),
      );
      canvas.drawCircle(c, 2.6 * k, Paint()..color = ring.withValues(alpha: t));
    }
  }

  @override
  bool shouldRepaint(covariant _PitchMenuPainter oldDelegate) =>
      progress != oldDelegate.progress || ring != oldDelegate.ring;
}

/// Topun dilimleri: üst kapak, orta kuşak, alt kapak. [progress] 0: top
/// (ince kesik çizgilerle), ~0.45: dilimler ayrık (hamburger), 1: üst ve alt
/// dilim çapraz çubuklara dönüşüp X olur, orta dilim kaybolur.
class _BallMenuPainter extends CustomPainter {
  const _BallMenuPainter({required this.progress, required this.ballImage});

  final double progress;
  final ui.Image? ballImage;

  static const glow = Color(0xFF34D399);
  static const _gold = Color(0xFFFBBF24);

  static double _ease(double v) {
    final t = v.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.42;
    final split = _ease(progress / 0.45);
    final morph = _ease((progress - 0.45) / 0.55);
    // Dilim aralığı: dururken ince kesik, açılırken belirgin.
    final gap = _lerp(0.7, r * 0.2, split);

    void piece({
      required double sliceTop,
      required double sliceBottom,
      required double shift,
      required double angle,
      required double alpha,
      required double barScale,
    }) {
      if (alpha <= 0) return;
      final sliceCenter = (sliceTop + sliceBottom) / 2;
      final sliceH = sliceBottom - sliceTop;
      // Dilimden çubuğa: merkez, boy, en ve açı birlikte değişir.
      final cy = _lerp(c.dy + sliceCenter + shift, c.dy, morph);
      final w = _lerp(r * 2, r * 2.25, morph) * barScale;
      final h = _lerp(sliceH, r * 0.52, morph);
      canvas.save();
      canvas.translate(c.dx, cy);
      canvas.rotate(angle * morph);
      final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
      final bar = Path()
        ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(2 * morph)));
      // Topun yuvarlağı: çubuğa dönerken büyüyerek kaybolur.
      final ballCenter = Offset(0, _lerp(-sliceCenter, 0, morph));
      final circle = Path()
        ..addOval(
          Rect.fromCircle(center: ballCenter, radius: _lerp(r, r * 4, morph)),
        );
      final shape = Path.combine(PathOperation.intersect, bar, circle);

      // Dış parıltı.
      canvas.drawPath(
        shape,
        Paint()
          ..color = glow.withValues(alpha: 0.55 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 2.2),
      );
      canvas.save();
      canvas.clipPath(shape);
      final img = ballImage;
      final imgSize = _lerp(r * 2, r * 2.4, morph);
      final dst = Rect.fromCenter(
        center: ballCenter,
        width: imgSize,
        height: imgSize,
      );
      if (img != null) {
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          dst,
          Paint()
            ..filterQuality = FilterQuality.high
            ..color = Colors.white.withValues(alpha: alpha),
        );
      } else {
        canvas.drawRect(
          rect.inflate(r),
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
      }
      canvas.restore();
      // Kenar: yeşil, açılırken kesik yüzeylerde altın parıltı.
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = Color.lerp(
            glow,
            _gold,
            split * (1 - morph) * 0.7,
          )!.withValues(alpha: 0.9 * alpha),
      );
      canvas.restore();
    }

    // Orta kuşak (X olurken kaybolur ve daralır).
    piece(
      sliceTop: -r / 3 + gap / 2,
      sliceBottom: r / 3 - gap / 2,
      shift: 0,
      angle: 0,
      alpha: 1 - morph,
      barScale: 1 - morph * 0.6,
    );
    // Üst kapak → "\" çubuğu, alt kapak → "/" çubuğu.
    piece(
      sliceTop: -r,
      sliceBottom: -r / 3 - gap / 2,
      shift: -gap * 0.6,
      angle: 0.785398,
      alpha: 1,
      barScale: 1,
    );
    piece(
      sliceTop: r / 3 + gap / 2,
      sliceBottom: r,
      shift: gap * 0.6,
      angle: -0.785398,
      alpha: 1,
      barScale: 1,
    );
  }

  @override
  bool shouldRepaint(covariant _BallMenuPainter oldDelegate) =>
      progress != oldDelegate.progress || ballImage != oldDelegate.ballImage;
}

/// Türkçe büyük harf (Dart'ın toUpperCase'i i → I yapar, İ değil).
String _trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/// Bantta yönetim paneli düğmeleri.
@immutable
class BandActions {
  const BandActions({required this.onMenu, this.onLogout, this.onHome});

  final VoidCallback onMenu;

  /// null: çıkış düğmesi yok (yalnız ev düğmesi isteyen alt sayfalar).
  final VoidCallback? onLogout;

  /// Verilirse soldaki düğme ev ikonu olur ve ana sayfaya döner.
  final VoidCallback? onHome;

  // Bant gezginin dışında: düğmeler için şeffaf Material gerekir.
  Widget menuButton(Color color) => Material(
    type: MaterialType.transparency,
    child: IconButton(
      // Tooltip yok: bant Overlay'in dışında.
      onPressed: () {
        closeLeagueSwitcher();
        (onHome ?? onMenu)();
      },
      icon: onHome != null
          ? Icon(Icons.home_rounded, color: color, semanticLabel: 'Ana Sayfa')
          : Icon(Icons.menu_rounded, color: color, semanticLabel: 'Menü'),
    ),
  );

  Widget logoutButton() => Material(
    type: MaterialType.transparency,
    child: IconButton(
      onPressed: onLogout,
      icon: const Icon(
        Icons.logout_rounded,
        color: Color(0xFFF87171),
        semanticLabel: 'Çıkış Yap',
      ),
    ),
  );
}
