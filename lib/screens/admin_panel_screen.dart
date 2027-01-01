import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:football_tournament/core/services/app_session.dart';
import 'package:football_tournament/core/services/app_settings.dart';
import 'package:football_tournament/core/widgets/admin_form.dart';
import 'package:football_tournament/core/widgets/admin_page.dart';
import 'package:football_tournament/features/team/screens/admin_manage_teams_screen.dart';
import 'package:football_tournament/features/team/screens/team_squad_screen.dart';
import 'package:football_tournament/features/tournament/screens/admin_manage_leagues_screen.dart';
import 'package:football_tournament/features/tournament/screens/admin_pitch_management_screen.dart';

import '../features/fan_link/admin_fan_links_screen.dart';
import '../features/match/screens/admin_fixture_entry_screen.dart';
import '../features/news/screens/admin_manage_news_screen.dart';
import '../features/share/admin_poster_background_screen.dart';
import '../features/sponsors/admin_sponsors_screen.dart';
import '../features/media_credits/admin_media_credits_screen.dart';
import '../features/tournament/screens/admin_penalty_management_screen.dart';
import '../features/home/widgets/home_order_screen.dart';
import '../features/home/widgets/profile_extra_links.dart';
import 'admin_pending_actions_screen.dart';
import '../features/stats/admin_stats_screen.dart';
import '../features/stats/admin_cutout_pending_screen.dart';
import '../features/ai/admin_ai_screen.dart';
import '../features/billing/admin_membership_screen.dart';
import '../features/identity/admin_identity_screen.dart';
import '../features/tournament_request/admin_tournament_requests_screen.dart';
import '../features/referees/admin_referees_screen.dart';
import '../features/referees/referee_service.dart';
import '../features/pro_scores/pro_leagues_admin_screen.dart';
import '../features/team/photos/league_photos_overview.dart';
import '../features/match/screens/draw_launcher_screen.dart';
import '../features/admin_panel/team_summary_screen.dart';

/// Yönetim paneli. Admin tüm kartları görür; kurucu başkan ve bölge
/// sorumlusu yalnızca yetkili oldukları kartları (veriler ekranlarda kendi
/// turnuva/bölgeleriyle süzülür). [header] profil bilgi kartı içindir.
class AdminPanelWidget extends StatelessWidget {
  const AdminPanelWidget({super.key, this.header});

  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final isAdmin = session.isAdmin;
    // Mevcut buton verilerini modern yapıya uygun şekilde listeliyoruz
    // admin_panel_screen.dart içindeki menü listeni buna göre güncelle:
    final List<_AdminMenuData> menuItems = [
      // Turnuva, sponsor, medya künyesi, hakem ve afiş yönetimi yalnız
      // admin (kurucu / bölge sorumlusu görmez).
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Turnuva Yönetimi',
          renkler: const [Color(0xFFFCD34D), Color(0xFFD97706)],
          ikon: Icons.emoji_events_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminManageLeaguesScreen'),
                builder: (_) => const AdminManageLeaguesScreen(),
              ),
            );
          },
        ),
      _AdminMenuData(
        baslik: 'Takım Yönetimi',
        renkler: const [Color(0xFF2DD4BF), Color(0xFF0D9488)],
        ikon: Icons.shield_rounded,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'AdminManageTeamsScreen'),
              builder: (_) => const AdminManageTeamsScreen(),
            ),
          );
        },
      ),
      _AdminMenuData(
        baslik: 'Lisans Yönetimi',
        renkler: const [Color(0xFF818CF8), Color(0xFF4F46E5)],
        ikon: Icons.assignment_ind_rounded,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'FootballerLicenseScreen'),
              builder: (_) => const FootballerLicenseScreen(),
            ),
          );
        },
      ),
      // Elle maç girişi: admin, kurucu ve bölge sorumlusu (yalnız kendi
      // turnuvası / bölgesi; ekran ve sunucu süzer). Kura yalnız admin.
      if (session.hasManagementPanel)
        _AdminMenuData(
          baslik: 'Fikstür Planlama',
          renkler: const [Color(0xFF60A5FA), Color(0xFF2563EB)],
          ikon: Icons.calendar_month_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminFixtureEntryScreen'),
                builder: (_) => const AdminFixtureEntryScreen(),
              ),
            );
          },
        ),
      _AdminMenuData(
        baslik: 'Ceza Yönetimi',
        renkler: const [Color(0xFFF87171), Color(0xFFDC2626)],
        ikon: Icons.gavel_rounded,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(
                name: 'AdminPenaltyManagementScreen',
              ),
              builder: (_) => const AdminPenaltyManagementScreen(),
            ),
          );
        },
      ),
      _AdminMenuData(
        baslik: 'Haber Yönetimi',
        renkler: const [Color(0xFFFB7185), Color(0xFFE11D48)],
        ikon: Icons.newspaper_rounded,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              settings: const RouteSettings(name: 'AdminManageNewsScreen'),
              builder: (_) => const AdminManageNewsScreen(),
            ),
          );
        },
      ),
      // Fikstür kurası v2: admin, kurucu ve bölge sorumlusu fikstürsüz
      // sezonda canlı kurayı buradan planlar / başlatır.
      if (isAdmin || session.isLeagueOwner || session.isRegionOwner)
        _AdminMenuData(
          baslik: 'Fikstür Kurası',
          renkler: const [Color(0xFF60A5FA), Color(0xFF2563EB)],
          ikon: Icons.casino_rounded,
          onPressed: () => DrawLauncherScreen.open(context),
        ),
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Sponsor Yönetimi',
          renkler: const [Color(0xFFFDE68A), Color(0xFFCA8A04)],
          ikon: Icons.handshake_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminSponsorsScreen'),
                builder: (_) => const AdminSponsorsScreen(),
              ),
            );
          },
        ),
      // Medya künyesi (fotoğrafçı / yayıncı): yalnız admin.
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Medya Künyesi',
          renkler: const [Color(0xFF7DD3FC), Color(0xFF0284C7)],
          ikon: Icons.photo_camera_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminMediaCreditsScreen'),
                builder: (_) => const AdminMediaCreditsScreen(),
              ),
            );
          },
        ),
      // Hakemler: yalnız admin.
      if (isAdmin && RefereeService.enabledFor(session))
        _AdminMenuData(
          baslik: 'Hakemler',
          renkler: const [Color(0xFFFDE047), Color(0xFFCA8A04)],
          ikon: Icons.sports_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminRefereesScreen'),
                builder: (_) => const AdminRefereesScreen(),
              ),
            );
          },
        ),
      // Afiş Yönetimi: yalnız admin.
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Afiş Yönetimi',
          renkler: const [Color(0xFFC4B5FD), Color(0xFF7C3AED)],
          ikon: Icons.wallpaper_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(
                  name: 'AdminPosterBackgroundScreen',
                ),
                builder: (_) => const AdminPosterBackgroundScreen(),
              ),
            );
          },
        ),
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Saha Yönetimi',
          renkler: const [Color(0xFF4ADE80), Color(0xFF16A34A)],
          ikon: Icons.stadium_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(
                  name: 'AdminPitchManagementScreen',
                ),
                builder: (_) => const AdminPitchManagementScreen(),
              ),
            );
          },
        ),
      // Kimlik doğrulamanın hangi rollere açık olduğu.
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Kimlik Yönetimi',
          renkler: const [Color(0xFF38BDF8), Color(0xFF1D9BF0)],
          ikon: Icons.verified_user_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminIdentityScreen'),
                builder: (_) => const AdminIdentityScreen(),
              ),
            );
          },
        ),
      // Yapay zekâ: sezon bazında aç/kapa, model, işlem başına maliyet.
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Yapay Zekâ Yönetimi',
          renkler: const [Color(0xFFA78BFA), Color(0xFF6D28D9)],
          ikon: Icons.auto_awesome_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminAiScreen'),
                builder: (_) => const AdminAiScreen(),
              ),
            );
          },
        ),
      // Üyelik: turnuva ödemesi / premium Aktif-Pasif, deneme listesi.
      if (isAdmin)
        _AdminMenuData(
          baslik: 'Üyelik Yönetimi',
          renkler: const [Color(0xFF34D399), Color(0xFF059669)],
          ikon: Icons.workspace_premium_rounded,
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                settings: const RouteSettings(name: 'AdminMembershipScreen'),
                builder: (_) => const AdminMembershipScreen(),
              ),
            );
          },
        ),
    ];

    return CustomScrollView(
      slivers: [
        if (header != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            sliver: SliverToBoxAdapter(child: header),
          ),
        // Kartlar kategorilere ayrılır (başlık + kartlar); Sistem en sonda,
        // altındaki küçük satırlar da Sistem'e aittir.
        for (final cat in _categories)
          if (cat == 'SİSTEM' ||
              menuItems.any((m) => _categoryOf(m.baslik) == cat)) ...[
            SliverToBoxAdapter(child: _categoryHeader(cat)),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.list(
                children: [
                  for (final m in menuItems)
                    if (_categoryOf(m.baslik) == cat)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          height: 56,
                          child: _ModernImageMenuCard(data: m),
                        ),
                      ),
                ],
              ),
            ),
          ],

        // Diğer araçlar (Liste şeklinde devam edebilir)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                // Not 34: takım takım eksikler (grafikli).
                _buildSmallActionTile(
                  context,
                  'Takım Özeti',
                  Icons.insights_rounded,
                  () => TeamSummaryScreen.open(context),
                ),
                const SizedBox(height: 8),
                // Turnuva fotoğrafları: admin, kurucu, bölge sorumlusu.
                _buildSmallActionTile(
                  context,
                  'Fotoğraf Durumu',
                  Icons.photo_library_outlined,
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      settings: const RouteSettings(
                        name: 'LeaguePhotoStatusScreen',
                      ),
                      builder: (_) => const LeaguePhotoStatusScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (isAdmin) ...[
                  _buildSmallActionTile(
                    context,
                    'İstatistikler ve Kayıtlar',
                    Icons.insights_rounded,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(name: 'AdminStatsScreen'),
                        builder: (_) => const AdminStatsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildSmallActionTile(
                    context,
                    'Dekupe Bekleyenler',
                    Icons.person_pin_rounded,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: 'AdminCutoutPendingScreen',
                        ),
                        builder: (_) => const AdminCutoutPendingScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildSmallActionTile(
                    context,
                    'Taraftar Eşleşmeleri',
                    Icons.link_rounded,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: 'AdminFanLinksScreen',
                        ),
                        builder: (_) => const AdminFanLinksScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildSmallActionTile(
                    context,
                    'Turnuva Talepleri',
                    Icons.emoji_events_outlined,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: 'AdminTournamentRequestsScreen',
                        ),
                        builder: (_) => const AdminTournamentRequestsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                // Kadro talepleri Yönetim Paneli ⚠ sekmesinde; burada
                // yalnız admin (YouTube uyuşmazlığı, Instagram, mükerrer).
                if (isAdmin)
                  _buildSmallActionTile(
                    context,
                    'Bekleyen Onaylar',
                    Icons.rule_folder_outlined,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: 'AdminPendingActionsScreen',
                        ),
                        builder: (_) => AdminPendingActionsScreen(),
                      ),
                    ),
                  ),
                if (isAdmin) ...[
                  _categoryHeader('UYGULAMA AYARLARI', horizontal: 0),
                  _SettingsGroup(
                    children: [
                      _SettingSwitch(
                        setting: AppSettings.privateLeaguesEnabled,
                        save: AppSettings.setPrivateLeaguesEnabled,
                        title: 'Gizli Turnuva Özelliği',
                        onIcon: Icons.lock_outline_rounded,
                        offIcon: Icons.public_rounded,
                        onText:
                            'Açık · "Turnuva Kodu Gir" ve gizli turnuva seçimi '
                            'görünür',
                        offText: 'Kapalı · tüm turnuvalar herkese açık',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.bottomNavEnabled,
                        save: AppSettings.setBottomNavEnabled,
                        title: 'Alt Menü',
                        onIcon: Icons.space_bar_rounded,
                        offIcon: Icons.menu_rounded,
                        onText:
                            'Açık · ana ekranlarda alt gezinme çubuğu görünür',
                        offText: 'Kapalı · gezinme yan menü ve kaydırma ile',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.tournamentRequestsEnabled,
                        save: AppSettings.setTournamentRequestsEnabled,
                        title: 'Turnuva Oluştur',
                        onIcon: Icons.emoji_events_rounded,
                        offIcon: Icons.emoji_events_outlined,
                        onText: 'Açık · "Turnuvanı Kur" girişi herkese görünür',
                        offText: 'Kapalı · yalnız admin görür',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.selfRegistrationEnabled,
                        save: AppSettings.setSelfRegistrationEnabled,
                        title: 'Yeni Kayıt Akışı',
                        onIcon: Icons.how_to_reg_rounded,
                        offIcon: Icons.person_add_alt_1_outlined,
                        onText:
                            'Açık · Kayıt Ol: Futbolcu Profili (kimlikle) ya da '
                            'Turnuva Sorumlusu',
                        offText: 'Kapalı · eski kayıt talebi akışı',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.manualPlayerCreateEnabled,
                        save: AppSettings.setManualPlayerCreateEnabled,
                        title: 'Elle Futbolcu Ekleme',
                        onIcon: Icons.person_add_alt_1_rounded,
                        offIcon: Icons.how_to_reg_rounded,
                        onText:
                            'Açık · kurucu başkan ve bölge sorumlusu yeni '
                            'futbolcu ekleyebilir',
                        offText:
                            'Kapalı · futbolcu uygulamadan kayıt olur, listeden '
                            'seçilir (admin ekleyebilir)',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.clipManualEditEnabled,
                        save: AppSettings.setClipManualEditEnabled,
                        title: 'Elle Kesit Düzeltme',
                        onIcon: Icons.content_cut_rounded,
                        offIcon: Icons.lock_clock_outlined,
                        onText:
                            'Açık · yetkililer gol ve önemli an kesitini '
                            'kaydırabilir, başlangıç / bitiş yazabilir',
                        offText:
                            'Kapalı · kesit zamanını yalnız admin düzeltir; '
                            'yetkili onaylar / reddeder',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.basketballVisible,
                        save: AppSettings.setBasketballVisible,
                        title: 'Basketbol',
                        onIcon: Icons.sports_basketball_rounded,
                        offIcon: Icons.sports_soccer_rounded,
                        onText:
                            'Göster · menüde Futbol | Basketbol seçimi ve '
                            'basketbol turnuvaları görünür',
                        offText:
                            'Gizli · admin dahil kimse basketbolu görmez; '
                            'yalnız futbol, menüde seçim yok',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.bodyFontSaira,
                        save: AppSettings.setBodyFontSaira,
                        title: 'Yazı Tipi',
                        onIcon: Icons.text_fields_rounded,
                        offIcon: Icons.font_download_outlined,
                        onText:
                            'Saira · metinler Saira Semi Condensed; başlıklar '
                            've skorlar aynı kalır. Diğer kullanıcılarda '
                            'sonraki açılışta.',
                        offText: 'Barlow · uygulamanın mevcut yazı tipi',
                      ),
                      _SettingSwitch(
                        setting: AppSettings.proPlanEnabled,
                        save: AppSettings.setProPlanEnabled,
                        title: 'Profesyonel Paket (API-Football Pro)',
                        onIcon: Icons.workspace_premium_rounded,
                        offIcon: Icons.sports_soccer_outlined,
                        onText:
                            'Pro · Süper Lig, 1. Lig, Avrupa ve Konferans Ligi '
                            'puan durumu, 7 günlük takvim. Paket satın '
                            'alınmadıysa ücretsiz düzen sürer.',
                        offText:
                            'Ücretsiz · dün–yarın takvimi, puan durumu büyük 5 '
                            'lig + Şampiyonlar Ligi',
                      ),
                      ListTile(
                        leading: const Icon(
                          Icons.sports_soccer_rounded,
                          color: Colors.white70,
                        ),
                        title: const Text(
                          'Profesyonel Ligler',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Gösterilen ligler; kapalı lig için istek gitmez',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white54,
                        ),
                        tileColor: Colors.white.withValues(alpha: 0.05),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onTap: () => ProLeaguesAdminScreen.open(context),
                      ),
                      ListTile(
                        leading: const Icon(
                          Icons.swap_vert_rounded,
                          color: Colors.white70,
                        ),
                        title: const Text(
                          'Ana Sayfa Varsayılan Sırası',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Kendi sırasını kurmamış herkesin kart sırası',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white54,
                        ),
                        tileColor: Colors.white.withValues(alpha: 0.05),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onTap: () =>
                            HomeOrderScreen.open(context, asDefault: true),
                      ),
                      const _PhotoLimitSetting(),
                      const _QuietHoursSetting(),
                      _SettingSwitch(
                        setting: AppSettings.smsOtpEnabled,
                        save: AppSettings.setSmsOtpEnabled,
                        title: 'SMS Doğrulama',
                        onIcon: Icons.sms_outlined,
                        offIcon: Icons.send_rounded,
                        onText:
                            'Açık · Kayıt ve şifre sıfırlama SMS koduyla, '
                            'onaysız',
                        offText:
                            'Kapalı · talep Telegram\'a düşer, şifre WhatsApp\'tan',
                      ),
                    ],
                  ),
                ],
                // Yeni menü: Sorun Bildir ve Turnuva Kodu Gir burada.
                const ProfileExtraLinks(padding: EdgeInsets.only(top: 16)),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static const _categories = [
    'TURNUVA',
    'TAKIM & FUTBOLCU',
    'İÇERİK',
    'SİSTEM',
  ];

  static String _categoryOf(String title) => switch (title) {
    'Takım Yönetimi' ||
    'Lisans Yönetimi' ||
    'Kimlik Yönetimi' => 'TAKIM & FUTBOLCU',
    'Haber Yönetimi' ||
    'Sponsor Yönetimi' ||
    'Medya Künyesi' ||
    'Afiş Yönetimi' => 'İÇERİK',
    'Yapay Zekâ Yönetimi' || 'Üyelik Yönetimi' => 'SİSTEM',
    _ => 'TURNUVA',
  };

  /// Kategori başlığı: formlardaki bölüm başlıklarıyla aynı (yeşil, küçük).
  static Widget _categoryHeader(String title, {double horizontal = 16}) =>
      Padding(
        padding: EdgeInsets.fromLTRB(horizontal + 4, 14, horizontal, 8),
        child: Text(
          title,
          style: TextStyle(
            color: kAdminAccent,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
      );

  Widget _buildSmallActionTile(
    BuildContext context,
    String title,
    IconData icon,
    VoidCallback onTap,
  ) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
          ),
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
      title: Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
      trailing: const Icon(Icons.chevron_right, color: Colors.white24),
      tileColor: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
  }
}

/// Uygulama Ayarları: anahtarlar kapalı bir kutuda; dokununca açılır.
class _SettingsGroup extends StatefulWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  State<_SettingsGroup> createState() => _SettingsGroupState();
}

class _SettingsGroupState extends State<_SettingsGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          onTap: () => setState(() => _open = !_open),
          leading: const Icon(Icons.tune_rounded, color: Colors.white70),
          title: const Text(
            'Uygulama Ayarları',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          subtitle: const Text(
            'Kayıt, SMS, menü ve özellik anahtarları',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
          trailing: AnimatedRotation(
            turns: _open ? 0.5 : 0,
            duration: const Duration(milliseconds: 180),
            child: const Icon(Icons.expand_more_rounded, color: Colors.white54),
          ),
          tileColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        if (_open)
          for (final c in widget.children)
            Padding(padding: const EdgeInsets.only(top: 8), child: c),
      ],
    );
  }
}

/// Uygulama geneli bir ayarın açma/kapama satırı (yalnızca admin).
class _SettingSwitch extends StatefulWidget {
  const _SettingSwitch({
    required this.setting,
    required this.save,
    required this.title,
    required this.onIcon,
    required this.offIcon,
    required this.onText,
    required this.offText,
  });

  final ValueNotifier<bool> setting;
  final Future<void> Function(bool) save;
  final String title;
  final IconData onIcon;
  final IconData offIcon;
  final String onText;
  final String offText;

  @override
  State<_SettingSwitch> createState() => _SettingSwitchState();
}

class _SettingSwitchState extends State<_SettingSwitch> {
  bool _saving = false;

  Future<void> _set(bool v) async {
    setState(() => _saving = true);
    try {
      await widget.save(v);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ayar kaydedilemedi: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.setting,
      builder: (context, on, _) => SwitchListTile.adaptive(
        value: on,
        onChanged: _saving ? null : _set,
        secondary: Icon(
          on ? widget.onIcon : widget.offIcon,
          color: Colors.white70,
        ),
        title: Text(
          widget.title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          on ? widget.onText : widget.offText,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        activeTrackColor: kAdminAccent,
        tileColor: Colors.white.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

/// Bildirim sessiz saati (İstanbul): maç dışı bildirimler (haber onayı,
/// habere yorum, güncelleme) bu aralıkta bekler, bitince gönderilir. Maç
/// bildirimleri etkilenmez. Sunucuda app_settings push_quiet_start/end.
class _QuietHoursSetting extends StatefulWidget {
  const _QuietHoursSetting();

  @override
  State<_QuietHoursSetting> createState() => _QuietHoursSettingState();
}

class _QuietHoursSettingState extends State<_QuietHoursSetting> {
  static SupabaseClient get _sb => Supabase.instance.client;
  int? _start, _end;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static int? _int(dynamic v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  Future<void> _load() async {
    try {
      final rows = await _sb.from('app_settings').select('key, value').inFilter(
        'key',
        ['push_quiet_start', 'push_quiet_end'],
      );
      if (!mounted) return;
      setState(() {
        for (final r in rows) {
          if (r['key'] == 'push_quiet_start') _start = _int(r['value']);
          if (r['key'] == 'push_quiet_end') _end = _int(r['value']);
        }
        _start ??= 0;
        _end ??= 10;
      });
    } catch (_) {}
  }

  static String _hh(int h) => '${h.toString().padLeft(2, '0')}:00';

  Future<void> _pick() async {
    final hours = [for (var h = 0; h < 24; h++) h];
    final s = await showAdminOptionPicker<int>(
      context: context,
      title: 'Sessiz saat başlangıcı',
      items: hours,
      labelBuilder: _hh,
      selected: _start ?? 0,
    );
    if (s == null || !mounted) return;
    final e = await showAdminOptionPicker<int>(
      context: context,
      title: 'Sessiz saat bitişi',
      items: hours,
      labelBuilder: _hh,
      selected: _end ?? 10,
    );
    if (e == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await _sb.from('app_settings').upsert([
        {'key': 'push_quiet_start', 'value': s, 'updated_at': now},
        {'key': 'push_quiet_end', 'value': e, 'updated_at': now},
      ]);
      if (mounted) {
        setState(() {
          _start = s;
          _end = e;
        });
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ayar kaydedilemedi: $err')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _start, e = _end;
    final text = s == null || e == null
        ? '…'
        : s == e
        ? 'Kapalı · maç dışı bildirimler her saatte gider'
        : '${_hh(s)} – ${_hh(e)} · haber onayı, yorum ve güncelleme '
              'bildirimleri bekler, sonra gönderilir (maç bildirimleri hariç)';
    return ListTile(
      onTap: _saving || s == null ? null : _pick,
      leading: const Icon(Icons.bedtime_outlined, color: Colors.white70),
      title: const Text(
        'Bildirim Sessiz Saati',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
      subtitle: Text(
        text,
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
      tileColor: Colors.white.withValues(alpha: 0.05),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}

/// Maç başına en fazla fotoğraf (yayın, video ve albüm linki hariç).
class _PhotoLimitSetting extends StatefulWidget {
  const _PhotoLimitSetting();

  @override
  State<_PhotoLimitSetting> createState() => _PhotoLimitSettingState();
}

class _PhotoLimitSettingState extends State<_PhotoLimitSetting> {
  bool _saving = false;

  Future<void> _pick() async {
    final v = await showAdminOptionPicker<int>(
      context: context,
      title: 'Maç Başına Fotoğraf',
      // Sınırsız (0) listede yok: eski sürümler 0'da yükleyemiyordu; en
      // çok 300 (sunucu 0'ı hâlâ sınırsız sayar).
      items: const [25, 50, 75, 100, 200, 300],
      labelBuilder: (n) => n == 0 ? 'Sınırsız' : '$n fotoğraf',
      selected: AppSettings.matchPhotoLimit.value,
    );
    if (v == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await AppSettings.setMatchPhotoLimit(v);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Ayar kaydedilemedi: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppSettings.matchPhotoLimit,
      builder: (context, limit, _) => ListTile(
        onTap: _saving ? null : _pick,
        leading: const Icon(
          Icons.photo_library_outlined,
          color: Colors.white70,
        ),
        title: const Text(
          'Maç Başına Fotoğraf',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          limit == 0
              ? 'Sınırsız · yayın, video ve albüm linki sayılmaz'
              : 'En fazla $limit fotoğraf · yayın, video ve albüm linki '
                    'sayılmaz',
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: Colors.white54,
        ),
        tileColor: Colors.white.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _AdminMenuData {
  final String baslik;
  final IconData ikon;

  /// İkon kutusunun renk geçişi (yan menüdeki gibi her bölümün kendi rengi).
  final List<Color> renkler;
  final VoidCallback onPressed;

  _AdminMenuData({
    required this.baslik,
    required this.ikon,
    required this.renkler,
    required this.onPressed,
  });
}

/// Panel kartı: yeni tasarımın düz kartı (yüzey rengi, köşe 16); solda
/// bölümün kendi renginde geçişli ikon kutusu. Arka plan fotoğrafı yok.
class _ModernImageMenuCard extends StatelessWidget {
  final _AdminMenuData data;
  const _ModernImageMenuCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: data.onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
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
                    colors: data.renkler,
                  ),
                ),
                child: Icon(data.ikon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  data.baslik,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white38,
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdminPanelScreen extends StatelessWidget {
  const AdminPanelScreen({super.key, required this.onLogout});

  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A), // Modern koyu arka plan
      appBar: AppBar(
        title: const Text('Admin Panel'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Çıkış Yap',
            icon: const Icon(Icons.logout_rounded, color: Color(0xFFF87171)),
            onPressed: () async {
              await onLogout();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: const AdminPanelWidget(),
    );
  }
}
