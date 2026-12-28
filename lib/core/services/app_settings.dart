import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme/app_fonts.dart';
import 'home_order.dart';
import 'league_access.dart';
import 'standings_rules.dart';

/// Uygulama geneli ayarlar (`app_settings` tablosu; herkes okur, admin yazar).
class AppSettings {
  AppSettings._();

  static const _kPrivateLeagues = 'private_leagues_enabled';
  static const _kBottomNav = 'bottom_nav_enabled';
  static const _kSmsOtp = 'sms_otp_enabled';
  static const _kSmsOtpProvider = 'sms_otp_provider';
  static const _kMatchPhotoLimit = 'match_photo_limit';
  static const _kLeagueQuickLimit = 'league_quick_limit';
  static const _kTournamentRequests = 'tournament_requests_enabled';
  static const _kSelfRegistration = 'self_registration_enabled';
  static const _kIdentity = 'identity_verification_enabled';
  static const _kIdentityUsers = 'identity_verification_users';
  static const _kManualPlayerCreate = 'manual_player_create_enabled';
  static const _kFanLink = 'fan_link_enabled';
  static const _kSuspendedTab = 'suspended_tab_enabled';
  static const _kWeeklyPicks = 'weekly_picks_enabled';
  static const _kWeekAwards = 'week_awards_enabled';
  static const _kPolls = 'polls_enabled';
  static const _kProScores = 'pro_scores_enabled';
  static const _kProStandings = 'pro_standings_enabled';
  static const _kProWeek = 'pro_week_enabled';
  static const _kProPlan = 'pro_plan_enabled';
  static const _kProLeagues = 'pro_leagues';
  static const _kProLogos = 'pro_logos_enabled';
  static const _kPollsUsers = 'polls_users';
  static const _kPlayerPoster = 'player_poster_enabled';
  static const _kPlayerPosterUsers = 'player_poster_users';
  static const _kMyWeek = 'my_week_enabled';
  static const _kReferees = 'referees_enabled';
  static const _kPositionsTab = 'positions_tab_enabled';
  static const _kRosterAdd = 'roster_add_shortcut_enabled';
  static const _kPlayerAddStaff = 'player_add_staff_enabled';
  static const _kPlayerAddRequired = 'player_add_required';
  static const _kBiometricLogin = 'biometric_login_enabled';
  static const _kMatchPosterDesigns = 'match_poster_designs_enabled';
  static const _kMatchPosterManagers = 'match_poster_managers_enabled';
  static const _kMatchPosterSponsors = 'match_poster_sponsors_enabled';
  static const _kStandingsPosterDesigns = 'standings_poster_designs_enabled';
  static const _kMatchCrossPoster = 'match_cross_poster_enabled';
  static const _kBulkAssign = 'bulk_assign_enabled';
  static const _kClipManualEdit = 'clip_manual_edit_enabled';
  static const _kWeekCarousel = 'week_carousel_enabled';
  static const _kMyWeekMulti = 'my_week_multi_enabled';
  static const _kMyWeekUpcoming = 'my_week_upcoming_enabled';
  static const _kWeekGoals = 'week_goals_enabled';
  static const _kTournamentTheme = 'tournament_theme_enabled';
  static const _kStyleFamilies = 'style_families_enabled';
  static const _kTournamentThemeDefault = 'tournament_theme_default_on';
  static const _kMenuV2 = 'menu_v2_enabled';
  static const _kHomeV2 = 'home_v2_enabled';
  static const _kHomeV2Users = 'home_v2_users';
  static const _kPanelPostpone = 'panel_postpone_enabled';
  static const _kBasketball = 'basketball_enabled';
  static const _kBasketballUsers = 'basketball_users';
  static const _kBasketballVisible = 'basketball_visible';
  static const _kSelfPhoto = 'self_photo_upload_enabled';
  static const _kGuidedPhoto = 'guided_photo_enabled';
  static const _kSelfGuidedPhoto = 'self_guided_photo_enabled';
  static const _kMatchInsights = 'match_insights_enabled';
  static const _kRegulations = 'regulations_enabled';
  static const _kLineupCutouts = 'lineup_cutouts_enabled';
  static const _kLineupInRoster = 'lineup_in_roster_enabled';
  static const _kLineupPostersV2 = 'lineup_posters_v2_enabled';
  static const _kPhotoStandard = 'photo_standard_enabled';
  static const _kRosterIdScan = 'roster_id_scan_enabled';
  static const _kGoalClipMp4 = 'goal_clip_mp4_enabled';
  static const _kIdentityMediaLock = 'identity_media_lock_enabled';
  static const _kIdentityHomeCard = 'identity_home_card_enabled';
  static const _kFollowList = 'follow_list_enabled';
  static const _kTeamsMenu = 'teams_menu_enabled';
  static const _kRosterInfoEdit = 'roster_info_edit_enabled';
  static const _kLoginV2 = 'login_v2_enabled';
  static const _kSubTeams = 'sub_teams_enabled';
  static const _kSearch = 'search_enabled';
  static const _kInviteFriend = 'invite_friend_enabled';
  static const _kMyTeamMenu = 'my_team_menu_enabled';
  static const _kBellInMenu = 'bell_in_menu_enabled';
  static const _kBodyFontSaira = 'body_font_saira';
  static const _kSeasonStrip = 'season_strip_enabled';
  static const _kFollowCard = 'follow_card_enabled';
  static const _kMatchBundle = 'match_bundle_enabled';
  static const _kMyWeekPoster = 'my_week_poster_enabled';
  static const _kTeamPoster = 'team_result_poster_enabled';
  static const _kMatchDay = 'match_day_enabled';
  static const _kLivePitch = 'live_pitch_enabled';
  static const _kAdminPanel = 'admin_panel_enabled';
  static const _kIbraz = 'ibraz_enabled';
  static const _kPasswordChange = 'password_change_enabled';
  static const _kRosterAddUsers = 'roster_add_shortcut_users';
  static const _kNewsScreen = 'news_screen_enabled';
  static const _kNewsComments = 'news_comments_enabled';
  static const _kSeasonHealth = 'season_health_enabled';
  static const _kMyWeekTodo = 'my_week_todo_enabled';
  static const _kConsentPreviewUsers = 'consent_preview_users';
  static const _kIapTournament = 'iap_tournament_enabled';
  static const _kIapPremium = 'iap_premium_enabled';
  static const _kIapPreviewUsers = 'iap_preview_users';
  static const _kIapProducts = 'iap_products';

  /// Gizli turnuva özelliği. Kapalıyken "Turnuva Kodu Gir" ve "Gizli turnuva"
  /// alanları gizlenir; veritabanı da tüm turnuvaları herkese açar.
  static final privateLeaguesEnabled = ValueNotifier<bool>(false);

  /// Ana ekranlardaki alt gezinme çubuğu. Kapalıyken gezinme yan menü ve
  /// kaydırma ile (kayıt yoksa açık).
  static final bottomNavEnabled = ValueNotifier<bool>(true);

  /// SMS ile doğrulama. Açıkken Kayıt Ol / Şifremi Unuttum telefona gelen
  /// kodla çalışır; kapalıyken talep → admin onayı → WhatsApp akışı.
  static final smsOtpEnabled = ValueNotifier<bool>(false);

  /// SMS test modu: kod SMS yerine adminlerin Telegram'ına gider
  /// (`sms_otp_provider` = 'telegram'). Kapalıyken İletiMerkezi kullanılır.
  /// Admin panelinden değiştirilmez (artık hep İletiMerkezi); yalnız
  /// kayıt ekranlarındaki metin için okunur.
  static final smsOtpTestMode = ValueNotifier<bool>(true);

  /// Bir maça eklenebilecek en fazla fotoğraf (yayın ve albüm linki hariç).
  /// Veritabanı da aynı sınırı uygular (match_media tetikleyicisi).
  static final matchPhotoLimit = ValueNotifier<int>(20);

  /// Bant / menü turnuva seçicisinde en çok kaç turnuva (kendi + takip);
  /// gerisi "Tüm Turnuvalar"da. Sunucu ayarı league_quick_limit.
  static final leagueQuickLimit = ValueNotifier<int>(3);

  /// Maç başına fotoğraf sınırı yok mu (ayar 0).
  static bool get matchPhotosUnlimited => matchPhotoLimit.value == 0;

  /// "Turnuvanı Kur" girişleri herkese açık mı (admin her zaman görür).
  static final tournamentRequestsEnabled = ValueNotifier<bool>(false);

  /// Yeni Kayıt Ol akışı (Futbolcu Profili kimlikle / Turnuva Sorumlusu).
  /// Kapalıyken eski kayıt talebi akışı kullanılır.
  static final selfRegistrationEnabled = ValueNotifier<bool>(false);

  /// Kimlik doğrulama Aktif/Pasif (Kimlik Yönetimi). Aktifken futbolcu
  /// kendi profilini, sorumlular kadrolarını doğrular; pasifken yalnız admin
  /// ve [identityVerificationUsers] (deneme hesapları) görür. Kayıt Ol'daki
  /// kimlikle kayıt bu anahtardan bağımsızdır.
  static final identityVerificationEnabled = ValueNotifier<bool>(false);
  static final identityVerificationUsers = ValueNotifier<Set<String>>({});

  /// Elle yeni futbolcu ekleme (lisans listesi, kadro talebi). Kapalıyken
  /// yalnız admin ekler; diğerleri futbolcunun uygulamadan kaydını bekleyip
  /// listeden seçer. Veritabanı da aynı kuralı uygular.
  static final manualPlayerCreateEnabled = ValueNotifier<bool>(true);

  /// Taraftar ↔ futbolcu: kayıtta "Turnuvada futbolcu musunuz?" sorusu ve
  /// menüde "Futbolcu Profilimi Bağla" (admin onaylı). Kapalıyken yalnız
  /// fan_link_test_phones'taki numaralar; kapıyı sunucu uygular
  /// (fan_signup_player_check, fan_link_status).
  static final fanLinkEnabled = ValueNotifier<bool>(false);

  /// İstatistiklerdeki "Cezalı" sekmesi herkese açık mı; kapalıyken yalnız
  /// admin görür.
  static final suspendedTabEnabled = ValueNotifier<bool>(false);

  /// Haftanın Seçimi (haftanın golü / oyuncusu / takımı) herkese açık mı;
  /// kapalıyken yalnız admin seçer. Veritabanı da aynı kuralı uygular.
  static final weeklyPicksEnabled = ValueNotifier<bool>(false);

  /// Haftanın Enleri bülteni herkese açık mı; kapalıyken yalnız admin
  /// hazırlar. Veritabanı da aynı kuralı uygular.
  static final weekAwardsEnabled = ValueNotifier<bool>(false);

  /// Turnuva anketi herkese açık mı; kapalıyken yalnız admin ve deneme
  /// hesapları ([pollsUsers]). Veritabanı da aynı kuralı uygular
  /// (`polls_on()`, anket haberini okuma kuralı dahil).
  static final pollsEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada profesyonel lig skorları şeridi herkese açık mı; kapalıyken
  /// yalnız admin görür.
  static final proScoresEnabled = ValueNotifier<bool>(false);

  /// Profesyonel ligler puan durumu (menüde anahtar + Puan Durumu bölümü)
  /// herkese açık mı; kapalıyken yalnız admin görür.
  static final proStandingsEnabled = ValueNotifier<bool>(false);

  /// Profesyonel ligler maç takviminde haftalık gün seçici herkese açık mı;
  /// kapalıyken yalnız admin görür (diğerleri yalnız bugünü görür).
  static final proWeekEnabled = ValueNotifier<bool>(false);

  /// API-Football Pro paketi kullanılıyor mu (yalnız admin panelinde).
  /// Sunucu buna göre puan durumu, haftalık takvim ve istek sınırını açar.
  static final proPlanEnabled = ValueNotifier<bool>(false);

  /// Açık profesyonel ligler (API-Football lig id). Kapalı lig uygulamada
  /// görünmez, sunucu onun için istek atmaz. Okunana dek boş = hepsi açık.
  static final proLeagues = ValueNotifier<Set<int>>(<int>{});

  /// Profesyonel takım amblemleri herkese açık mı; kapalıyken yalnız admin
  /// görür (diğerlerinde iki renkli nokta). Şikâyette sürümsüz kapatılır.
  static final proLogosEnabled = ValueNotifier<bool>(false);

  /// [leagueId] gösterilsin mi (ayar okunmadıysa hepsi).
  static bool proLeagueOn(int leagueId) =>
      proLeagues.value.isEmpty || proLeagues.value.contains(leagueId);

  /// Anket kapalıyken de açık olan deneme hesapları (auth kullanıcı id'leri).
  static final pollsUsers = ValueNotifier<Set<String>>({});

  /// Bireysel sezon afişi ve maç fotoğrafında "Bu benim" yıldızı herkese
  /// açık mı; kapalıyken yalnız admin görür.
  static final playerPosterEnabled = ValueNotifier<bool>(false);

  /// Kapalıyken de açık olan deneme hesapları (auth kullanıcı id'leri).
  static final playerPosterUsers = ValueNotifier<Set<String>>({});

  /// Ana sayfada "Bu hafta sen" kartı ve selamlamadaki profil kısayolu
  /// herkese açık mı; kapalıyken yalnız admin görür.
  static final myWeekEnabled = ValueNotifier<bool>(false);

  /// Hakemler (hakem listesi, maça hakem atama, hakem girişi) herkese açık
  /// mı; kapalıyken yalnız admin. Veritabanı da aynı kuralı uygular.
  static final refereesEnabled = ValueNotifier<bool>(false);

  /// Takım sorumlusu menüsünde "Kadroya Futbolcu Ekle" kısayolu herkese açık
  /// mı; kapalıyken yalnız admin ve [rosterAddShortcutUsers] görür.
  static final rosterAddShortcutEnabled = ValueNotifier<bool>(false);

  /// Menüde "Futbolcu Ekle" kurucu başkan ve bölge sorumlusuna açık mı
  /// (admin her zaman; sunucu da aynı kuralı uygular: player_add_allowed).
  static final playerAddStaffEnabled = ValueNotifier<bool>(false);

  /// Yeni futbolcuda zorunlu alanlar (ad + soyad her zaman): birth_date,
  /// phone, tc. Sunucudan değişir; staff_create_player da denetler.
  static final playerAddRequired = ValueNotifier<Set<String>>(const {
    'birth_date',
    'phone',
  });

  /// Yüz tanıma / parmak izi ile giriş teklifi herkese açık mı (admin her zaman).
  static final biometricLoginEnabled = ValueNotifier<bool>(false);

  /// Maç afişinde Formalar / Çapraz / Takım tasarımları herkese açık mı
  /// (admin her zaman görür).
  static final matchPosterDesignsEnabled = ValueNotifier<bool>(false);

  /// Maç afişinde "Sorumlular" tasarımı görünsün mü (kapalıyken admin dahil
  /// kimse görmez).
  static final matchPosterManagersEnabled = ValueNotifier<bool>(false);

  /// Maç afişinde sponsor bandı ve sponsor seçimi herkese açık mı (admin her
  /// zaman görür).
  static final matchPosterSponsorsEnabled = ValueNotifier<bool>(false);

  /// Puan durumu afişinde Çapraz / Hap tasarımları ve sponsor seçimi herkese
  /// açık mı (admin her zaman görür).
  static final standingsPosterDesignsEnabled = ValueNotifier<bool>(false);

  /// Tek maç afişinde (maç günü + maç sonucu) Çapraz tasarım herkese açık mı
  /// (kapalıyken yalnız admin; maç gününde eski Çapraz çıkar).
  static final matchCrossPosterEnabled = ValueNotifier<bool>(false);

  /// Toplu hakem / saha atama ve sezonda "Hakem Bilgisi" / "Tüm Maçlar Aynı
  /// Sahada" ayarları herkese açık mı (kapalıyken yalnız admin).
  static final bulkAssignEnabled = ValueNotifier<bool>(false);

  /// Gol / önemli an kesitinde elle düzeltme (Kaydır ±5 sn, başlangıç /
  /// bitiş yazma) yetkililere açık mı (kapalıyken yalnız admin).
  static final clipManualEditEnabled = ValueNotifier<bool>(true);

  /// Hafta özeti haberinden Instagram çoklu gönderisi (haftanın sonuçları +
  /// her maçın Çapraz sonuç afişi) herkese açık mı (kapalıyken yalnız admin).
  static final weekCarouselEnabled = ValueNotifier<bool>(false);

  /// "Bu hafta sen" kartında futbolcunun bütün turnuvaları (bugünkü maçlar,
  /// geçen maçlar, ödüller, videolar, fotoğraflar alt alta) herkese açık mı
  /// (kapalıyken yalnız admin).
  static final myWeekMultiEnabled = ValueNotifier<bool>(false);

  /// "Bu hafta sen" kartında BU HAFTA sekmesi (bugün + önümüzdeki 7 günün
  /// maçları, esame / katılım); futbolcuda ayrı Sıradaki Maç kartı kalkar.
  /// Kapalıyken yalnız admin.
  static final myWeekUpcomingEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada Haftanın Golleri (hikâye akışı, beğeni / yorum) ve
  /// Turnuvanın Enleri herkese açık mı (kapalıyken yalnız admin).
  static final weekGoalsEnabled = ValueNotifier<bool>(false);

  /// Menüdeki "Turnuva Teması" anahtarı herkese görünsün mü (kapalıyken
  /// yalnız admin).
  static final tournamentThemeEnabled = ValueNotifier<bool>(false);

  /// Turnuva Kimliği: turnuva düzenleme formundaki Tasarım seçimi (Keskin,
  /// Gece, Renk Blok, Açık) turnuva sahiplerine görünsün mü (kapalıyken
  /// yalnız admin). Seçilmiş tasarım kapıdan bağımsız uygulanır.
  static final styleFamiliesEnabled = ValueNotifier<bool>(false);

  /// Turnuva Teması anahtarına hiç dokunmamış kullanıcıda tema açık mı gelsin
  /// (anahtar herkese açıkken). Kullanıcının menüdeki seçimi her zaman önce
  /// gelir (2026-11-20).
  static final tournamentThemeDefaultOn = ValueNotifier<bool>(false);

  /// Yeni menü + ana sayfa (turnuva seçimi ve özet menüde, Yönetim Paneli
  /// menüde düğme) herkese açık mı (kapalıyken yalnız admin).
  static final menuV2Enabled = ValueNotifier<bool>(false);

  /// Yeni ana sayfa görünümü ("Bu hafta sen" kişisel şeritli kart, kart
  /// varken sade selamlama, şeritli bölüm başlıkları) herkese açık mı;
  /// kapalıyken admin ve [homeV2Users] (deneme hesapları) görür.
  static final homeV2Enabled = ValueNotifier<bool>(false);
  static final homeV2Users = ValueNotifier<Set<String>>({});

  /// Yönetim Paneli'nden maç erteleme / iptal / tarih belirleme kurucu
  /// başkan ve bölge sorumlusuna açık mı (admin her zaman).
  static final panelPostponeEnabled = ValueNotifier<bool>(false);

  /// Basketbol (basketball_enabled): kapalıyken yalnız admin ve
  /// [basketballUsers] (deneme hesapları) basketbol turnuvalarını ve menüdeki
  /// Futbol | Basketbol seçimini görür. Sunucuda basketball_on() aynı kural.
  static final basketballEnabled = ValueNotifier<bool>(false);
  static final basketballUsers = ValueNotifier<Set<String>>({});

  /// Basketbol görünür mü (basketball_visible, admin panelindeki anahtar):
  /// kapalıyken admin dahil kimse basketbolu görmez (menüdeki Futbol |
  /// Basketbol seçimi ve basketbol turnuvaları gizli). Satır yoksa açık.
  static final basketballVisible = ValueNotifier<bool>(true);

  /// Futbolcu / taraftar kendi profil fotoğrafını ekleyebilir mi (sunucu da
  /// self_photo_allowed() ile uygular). Kapalıyken fotoğraf düğmesi
  /// "Fotoğrafını turnuva sorumlusu ekler" der. Admin, kurucu başkan ve bölge
  /// sorumlusu her zaman ekler.
  static final selfPhotoUploadEnabled = ValueNotifier<bool>(true);

  /// Kadroda "Fotoğraf Çek" (kılavuzlu kamerayla turnuva fotoğrafı) takım
  /// sorumlusu, kurucu başkan ve bölge sorumlusuna açık mı (admin her zaman).
  static final guidedPhotoEnabled = ValueNotifier<bool>(false);

  /// Futbolcu kendi turnuva fotoğrafını kılavuzlu kamerayla çekebilir mi
  /// (sunucu da self_guided_photo_on() ile uygular; sürüm gerektirmez).
  static final selfGuidedPhotoEnabled = ValueNotifier<bool>(false);

  /// Kadro/Diziliş olay ikonları, futbolcu puanı ve "Olay ekle" herkese
  /// açık mı (admin her zaman görür).
  static final matchInsightsEnabled = ValueNotifier<bool>(false);

  /// Turnuva talimatnamesi herkese açık mı (admin her zaman görür).
  static final regulationsEnabled = ValueNotifier<bool>(false);

  /// Dizilişte (Profil görünümü) dekupe oyuncu fotoğrafı herkese açık mı
  /// (admin her zaman görür).
  static final lineupCutoutsEnabled = ValueNotifier<bool>(false);

  /// Maç detayında diziliş Kadro sekmesinin üstünde (Diziliş sekmesi yok)
  /// herkese açık mı (admin her zaman görür).
  static final lineupInRosterEnabled = ValueNotifier<bool>(false);

  /// Tek takım Paylaş penceresinde yeni kadro afişleri (Kadro + Saha,
  /// Büyük Liste) herkese açık mı (admin her zaman görür).
  static final lineupPostersV2Enabled = ValueNotifier<bool>(false);

  /// Profil fotoğrafı standardı (kadraj kılavuzu + yüz kontrolü uyarısı)
  /// herkese açık mı (admin her zaman görür).
  static final photoStandardEnabled = ValueNotifier<bool>(false);

  /// Takım kadrosunda onaysız oyuncunun satırından kimlik okutma ("Kimlik"
  /// düğmesi, "Sırayla okut") yetkililere açık mı (admin her zaman görür).
  static final rosterIdScanEnabled = ValueNotifier<bool>(false);

  /// Gol kesitlerinin MP4 hâli (YouTube yerine dosya oynar) ve "Instagram
  /// hikâyesinde paylaş" herkese açık mı (admin her zaman görür).
  static final goalClipMp4Enabled = ValueNotifier<bool>(false);

  /// Kimliği doğrulanmamış futbolcu: ana sayfa kartı + gol/afişte kimlik
  /// doğrulamaya yönlendirme (premium kapalıyken).
  static final identityMediaLockEnabled = ValueNotifier<bool>(false);

  /// Yalnız ana sayfadaki "Kimliğini doğrula" kartı (kimlik adımı ve
  /// gol/afiş yönlendirmesi etkilenmez). Kayıt yoksa açık.
  static final identityHomeCardEnabled = ValueNotifier<bool>(true);

  /// Takip Listem: turnuva / takım / futbolcu yıldızla takip herkese açık
  /// mı (admin her zaman görür).
  static final followListEnabled = ValueNotifier<bool>(false);

  /// Menüde Takımlar (seçili turnuvanın takımları, yıldızla takip) herkese
  /// açık mı (kapalıyken yalnız admin).
  static final teamsMenuEnabled = ValueNotifier<bool>(false);

  /// Kadro penceresinde "Bilgileri Düzenle": açıkken kadroyu doğrudan
  /// düzenleyebilen kurucu başkan / turnuva (bölge) sorumlusu da görür;
  /// kapalıyken yalnız admin.
  static final rosterInfoEditEnabled = ValueNotifier<bool>(false);

  /// Yeni giriş ekranı (saha zemini, spor anahtarı, rol seçimi kayıtta).
  /// Girişten önce okunur (kişi bilinmez): açıkken herkes, kapalıyken eski
  /// ekran.
  static final loginV2Enabled = ValueNotifier<bool>(false);

  /// Alt yaş takımları (kulübün U19, U15 … takımları; Takımlar ekranında ve
  /// takım sayfasında) herkese açık mı (kapalıyken yalnız admin).
  static final subTeamsEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada takım / futbolcu araması (bantta büyüteç) herkese açık mı
  /// (admin her zaman görür).
  static final searchEnabled = ValueNotifier<bool>(false);

  /// Arkadaşını Davet Et (ana sayfa şeridi + menü); kapalıyken yalnız admin.
  static final inviteFriendEnabled = ValueNotifier<bool>(false);

  /// Menüde takım sorumlusuna TAKIMIM bölümü; kapalıyken yalnız admin.
  static final myTeamMenuEnabled = ValueNotifier<bool>(false);

  /// Bildirim zili bantta değil menüde (profilin yanında); okunmamış varsa
  /// menü düğmesi zil + sayı kapsülü. Kapalıyken yalnız admin.
  static final bellInMenuEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada çok sezonlu turnuvada sezon şeridi (bant/menü seçimi
  /// kalkar); kapalıyken yalnız admin.
  static final seasonStripEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada Takip Ettiklerim kartı (sıradaki maç kartı yalnız takım
  /// sorumlusuna); kapalıyken yalnız admin.
  static final followCardEnabled = ValueNotifier<bool>(false);

  /// Maç detayı tek istekte (match_detail_bundle) herkese açık mı (admin
  /// her zaman kullanır). Sorun çıkarsa kapatılır, eski okuma yoluna döner.
  static final matchBundleEnabled = ValueNotifier<bool>(false);

  /// "Bu hafta sen" kartındaki maç afişi kısayolu herkese açık mı (admin
  /// her zaman görür).
  static final myWeekPosterEnabled = ValueNotifier<bool>(false);

  /// "Bu hafta sen" kartında takım sorumlusuna takım afişi herkese açık mı
  /// (admin her zaman görür).
  static final teamPosterEnabled = ValueNotifier<bool>(false);

  /// "Bu hafta sen" kartında BUGÜN sekmesi (maç günü kartı ve maç günü
  /// afişleri) herkese açık mı (admin her zaman görür).
  static final matchDayEnabled = ValueNotifier<bool>(false);

  /// Kadro sekmesinde tam ekran yatay saha (hızlı olay girişi) olay
  /// girebilen herkese açık mı (admin her zaman görür).
  static final livePitchEnabled = ValueNotifier<bool>(false);

  /// Menüde Yönetim Paneli: kapalıyken yalnız admin görür.
  static final adminPanelEnabled = ValueNotifier<bool>(false);

  /// Kimlik ibrazıyla onay + kimliğini okutmadan kayıt (yeni özellik kapısı).
  static final ibrazEnabled = ValueNotifier<bool>(false);

  /// Profilde telefon koduyla şifre değiştirme (yeni özellik kapısı).
  static final passwordChangeEnabled = ValueNotifier<bool>(false);
  static final rosterAddShortcutUsers = ValueNotifier<Set<String>>({});

  /// Yeni haberler (ana sayfada kaydırılan fotoğraflı kartlar, ayrı
  /// Haberler ekranı, gazete küpürü detay) herkese açık mı; kapalıyken
  /// yalnız admin görür, diğerleri eski haber kartını görür.
  static final newsScreenEnabled = ValueNotifier<bool>(false);

  /// Haberlerde tribün tepkileri ve yorumlar herkese açık mı; kapalıyken
  /// yalnız admin görür. Veritabanı da aynı kuralı uygular.
  static final newsCommentsEnabled = ValueNotifier<bool>(false);

  /// Ana sayfada sezon bazlı sağlık beyanı kartı herkese açık mı; kapalıyken
  /// yalnız admin. Veritabanı da aynı kuralı uygular (season_health_on).
  static final seasonHealthEnabled = ValueNotifier<bool>(false);

  /// Sana Özel "!" sekmesi (kimlik / sağlık beyanı ana sayfadan karta
  /// taşınır); kapalıyken yalnız admin.
  static final myWeekTodoEnabled = ValueNotifier<bool>(false);

  /// Onay deneme listesi (auth uid): taslak onay metinlerini (avukat onayı
  /// bekleyen sürüm) ve sağlık beyanı kartını görür. Veritabanında
  /// consent_preview_on() aynı listeyi kullanır.
  static final consentPreviewUsers = ValueNotifier<Set<String>>({});

  /// Uygulama içi satın alma (IapGate): turnuva sezon ücreti ve premium.
  /// Kapalıyken yalnız admin ve [iapPreviewUsers] görür; sunucu (iap-verify)
  /// aynı kuralı uygular.
  static final iapTournamentEnabled = ValueNotifier<bool>(false);
  static final iapPremiumEnabled = ValueNotifier<bool>(false);
  static final iapPreviewUsers = ValueNotifier<Set<String>>({});

  /// `iap_products.tournament`: ürün kimliği → maç sayısı (mağazada aynı
  /// kimlikle açılır; fiyat mağazada).
  static final iapMatchPacks = ValueNotifier<Map<String, int>>({});

  /// `iap_products.premium`: ürün kimliği → dönem (month/year).
  static final iapPremiumProducts = ValueNotifier<Map<String, String>>({});

  /// `iap_products.premium_features`: premium'a bağlı özellik anahtarları
  /// (PremiumFeature). Boşsa hiçbir özellik kilitli değil.
  static final iapPremiumFeatures = ValueNotifier<Set<String>>({});

  /// `iap_products.premium_exempt_roles`: kilitten muaf roller; anahtar
  /// yoksa kurucu ve bölge sorumlusu.
  static final iapPremiumExemptRoles = ValueNotifier<Set<String>>({
    'owner',
    'region',
  });

  /// Oyuncu kartındaki "Mevki" sekmesi (asıl mevki + oynayabildiği en çok 3
  /// mevki) herkese açık mı; kapalıyken yalnız admin görür. Veritabanı da
  /// kaydı aynı anahtarla açar (`positions_tab_allowed`).
  static final positionsTabEnabled = ValueNotifier<bool>(false);

  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<void> load() async {
    // Puan durumu sıralama kuralları ayarlarla birlikte (paralel) okunur.
    final rules = StandingsRules.load();
    try {
      final rows = await _sb.from('app_settings').select('key, value');
      if (!rows.any((r) => r['key'] == HomeOrder.settingKey)) {
        HomeOrder.applyDefault(null);
      }
      for (final r in rows) {
        if (r['key'] == HomeOrder.settingKey) {
          HomeOrder.applyDefault(r['value']);
        } else if (r['key'] == _kBodyFontSaira) {
          await AppFonts.apply(r['value'] == true);
        } else if (r['key'] == _kPrivateLeagues) {
          privateLeaguesEnabled.value = r['value'] == true;
        } else if (r['key'] == _kBottomNav) {
          bottomNavEnabled.value = r['value'] != false;
        } else if (r['key'] == _kSmsOtp) {
          smsOtpEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSmsOtpProvider) {
          smsOtpTestMode.value = r['value'] != 'iletimerkezi';
        } else if (r['key'] == _kTournamentRequests) {
          tournamentRequestsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSelfRegistration) {
          selfRegistrationEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIdentity) {
          identityVerificationEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIdentityUsers) {
          final v = r['value'];
          identityVerificationUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kManualPlayerCreate) {
          manualPlayerCreateEnabled.value = r['value'] != false;
        } else if (r['key'] == _kFanLink) {
          fanLinkEnabled.value = r['value'] == true;
        } else if (r['key'] == _kWeeklyPicks) {
          weeklyPicksEnabled.value = r['value'] == true;
        } else if (r['key'] == _kWeekAwards) {
          weekAwardsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPolls) {
          pollsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProScores) {
          proScoresEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProStandings) {
          proStandingsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProWeek) {
          proWeekEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProPlan) {
          proPlanEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProLogos) {
          proLogosEnabled.value = r['value'] == true;
        } else if (r['key'] == _kProLeagues) {
          final v = r['value'];
          proLeagues.value = {
            if (v is List)
              for (final x in v)
                if (x is num) x.toInt(),
          };
        } else if (r['key'] == _kPollsUsers) {
          final v = r['value'];
          pollsUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kPlayerPoster) {
          playerPosterEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPlayerPosterUsers) {
          final v = r['value'];
          playerPosterUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kMyWeek) {
          myWeekEnabled.value = r['value'] == true;
        } else if (r['key'] == _kReferees) {
          refereesEnabled.value = r['value'] == true;
        } else if (r['key'] == _kRosterAdd) {
          rosterAddShortcutEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPlayerAddStaff) {
          playerAddStaffEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPlayerAddRequired) {
          final v = r['value'];
          if (v is List) {
            playerAddRequired.value = {for (final x in v) x.toString()};
          }
        } else if (r['key'] == _kNewsScreen) {
          newsScreenEnabled.value = r['value'] == true;
        } else if (r['key'] == _kNewsComments) {
          newsCommentsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSeasonHealth) {
          seasonHealthEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMyWeekTodo) {
          myWeekTodoEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIapTournament) {
          iapTournamentEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIapPremium) {
          iapPremiumEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIapPreviewUsers) {
          final v = r['value'];
          iapPreviewUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kIapProducts) {
          final v = r['value'];
          final packs = <String, int>{};
          final premium = <String, String>{};
          if (v is Map) {
            for (final p in (v['tournament'] as List? ?? const [])) {
              final n = p is Map ? int.tryParse('${p['matches']}') : null;
              if (n != null && n > 0) packs['${p['id']}'] = n;
            }
            for (final p in (v['premium'] as List? ?? const [])) {
              if (p is Map) premium['${p['id']}'] = '${p['period'] ?? ''}';
            }
          }
          iapMatchPacks.value = packs;
          iapPremiumProducts.value = premium;
          iapPremiumFeatures.value = {
            if (v is Map)
              for (final f in (v['premium_features'] as List? ?? const []))
                f.toString(),
          };
          final ex = v is Map ? v['premium_exempt_roles'] : null;
          iapPremiumExemptRoles.value = ex is List
              ? {for (final r in ex) r.toString()}
              : {'owner', 'region'};
        } else if (r['key'] == _kConsentPreviewUsers) {
          final v = r['value'];
          consentPreviewUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kBiometricLogin) {
          biometricLoginEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchPosterDesigns) {
          matchPosterDesignsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchPosterManagers) {
          matchPosterManagersEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchPosterSponsors) {
          matchPosterSponsorsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kStandingsPosterDesigns) {
          standingsPosterDesignsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchCrossPoster) {
          matchCrossPosterEnabled.value = r['value'] == true;
        } else if (r['key'] == _kBulkAssign) {
          bulkAssignEnabled.value = r['value'] == true;
        } else if (r['key'] == _kClipManualEdit) {
          clipManualEditEnabled.value = r['value'] == true;
        } else if (r['key'] == _kWeekCarousel) {
          weekCarouselEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMyWeekMulti) {
          myWeekMultiEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMyWeekUpcoming) {
          myWeekUpcomingEnabled.value = r['value'] == true;
        } else if (r['key'] == _kWeekGoals) {
          weekGoalsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kTournamentTheme) {
          tournamentThemeEnabled.value = r['value'] == true;
        } else if (r['key'] == _kStyleFamilies) {
          styleFamiliesEnabled.value = r['value'] == true;
        } else if (r['key'] == _kTournamentThemeDefault) {
          tournamentThemeDefaultOn.value = r['value'] == true;
        } else if (r['key'] == _kMenuV2) {
          menuV2Enabled.value = r['value'] == true;
        } else if (r['key'] == _kHomeV2) {
          homeV2Enabled.value = r['value'] == true;
        } else if (r['key'] == _kHomeV2Users) {
          final v = r['value'];
          homeV2Users.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kBasketball) {
          basketballEnabled.value = r['value'] == true;
        } else if (r['key'] == _kBasketballUsers) {
          final v = r['value'];
          basketballUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kPanelPostpone) {
          panelPostponeEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSelfPhoto) {
          selfPhotoUploadEnabled.value = r['value'] != false;
        } else if (r['key'] == _kGuidedPhoto) {
          guidedPhotoEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSelfGuidedPhoto) {
          selfGuidedPhotoEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchInsights) {
          matchInsightsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kRegulations) {
          regulationsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kLineupCutouts) {
          lineupCutoutsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kLineupInRoster) {
          lineupInRosterEnabled.value = r['value'] == true;
        } else if (r['key'] == _kLineupPostersV2) {
          lineupPostersV2Enabled.value = r['value'] == true;
        } else if (r['key'] == _kPhotoStandard) {
          photoStandardEnabled.value = r['value'] == true;
        } else if (r['key'] == _kRosterIdScan) {
          rosterIdScanEnabled.value = r['value'] == true;
        } else if (r['key'] == _kGoalClipMp4) {
          goalClipMp4Enabled.value = r['value'] == true;
        } else if (r['key'] == _kIdentityMediaLock) {
          identityMediaLockEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIdentityHomeCard) {
          identityHomeCardEnabled.value = r['value'] != false;
        } else if (r['key'] == _kFollowList) {
          followListEnabled.value = r['value'] == true;
        } else if (r['key'] == _kLoginV2) {
          loginV2Enabled.value = r['value'] == true;
        } else if (r['key'] == _kTeamsMenu) {
          teamsMenuEnabled.value = r['value'] == true;
        } else if (r['key'] == _kRosterInfoEdit) {
          rosterInfoEditEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSubTeams) {
          subTeamsEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSearch) {
          searchEnabled.value = r['value'] == true;
        } else if (r['key'] == _kInviteFriend) {
          inviteFriendEnabled.value = r['value'] == true;
        } else if (r['key'] == _kBasketballVisible) {
          basketballVisible.value = r['value'] != false;
        } else if (r['key'] == _kMyTeamMenu) {
          myTeamMenuEnabled.value = r['value'] == true;
        } else if (r['key'] == _kBellInMenu) {
          bellInMenuEnabled.value = r['value'] == true;
        } else if (r['key'] == _kSeasonStrip) {
          seasonStripEnabled.value = r['value'] == true;
        } else if (r['key'] == _kFollowCard) {
          followCardEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchBundle) {
          matchBundleEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMyWeekPoster) {
          myWeekPosterEnabled.value = r['value'] == true;
        } else if (r['key'] == _kTeamPoster) {
          teamPosterEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchDay) {
          matchDayEnabled.value = r['value'] == true;
        } else if (r['key'] == _kLivePitch) {
          livePitchEnabled.value = r['value'] == true;
        } else if (r['key'] == _kAdminPanel) {
          adminPanelEnabled.value = r['value'] == true;
        } else if (r['key'] == _kIbraz) {
          ibrazEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPasswordChange) {
          passwordChangeEnabled.value = r['value'] == true;
        } else if (r['key'] == _kRosterAddUsers) {
          final v = r['value'];
          rosterAddShortcutUsers.value = {
            if (v is List)
              for (final x in v) x.toString(),
          };
        } else if (r['key'] == _kSuspendedTab) {
          suspendedTabEnabled.value = r['value'] == true;
        } else if (r['key'] == _kPositionsTab) {
          positionsTabEnabled.value = r['value'] == true;
        } else if (r['key'] == _kMatchPhotoLimit) {
          final v = r['value'];
          // 0: sınırsız.
          if (v is num && v >= 0) matchPhotoLimit.value = v.toInt();
        } else if (r['key'] == _kLeagueQuickLimit) {
          final v = r['value'];
          if (v is num && v >= 1) leagueQuickLimit.value = v.toInt();
        }
      }
    } catch (e) {
      debugPrint('Uygulama ayarları okunamadı: $e');
    }
    await rules;
  }

  /// Gövde yazı tipi Saira mı (false: Barlow). Admin panelinden değişir.
  static ValueNotifier<bool> get bodyFontSaira => AppFonts.saira;

  /// Yalnızca admin. Gövde yazı tipini değiştirir (tüm kullanıcılarda sonraki
  /// açılışta; admin'de hemen).
  static Future<void> setBodyFontSaira(bool v) async {
    await _sb.from('app_settings').upsert({
      'key': _kBodyFontSaira,
      'value': v,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await AppFonts.apply(v);
  }

  /// Yalnızca admin. Görünürlük değiştiği için ekranlar verilerini yeniler.
  static Future<void> setPrivateLeaguesEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kPrivateLeagues,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    privateLeaguesEnabled.value = enabled;
    LeagueAccess.bump();
  }

  /// Yalnızca admin. Açık profesyonel ligler.
  static Future<void> setProLeagues(Set<int> ids) async {
    final list = ids.toList()..sort();
    await _sb.from('app_settings').upsert({
      'key': _kProLeagues,
      'value': list,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    proLeagues.value = ids;
  }

  /// Yalnızca admin. Basketbolu (menüdeki sekme + turnuvalar) gösterir /
  /// gizler.
  static Future<void> setBasketballVisible(bool visible) async {
    await _sb.from('app_settings').upsert({
      'key': _kBasketballVisible,
      'value': visible,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    basketballVisible.value = visible;
  }

  /// Yalnızca admin. Profesyonel lig verisi için API-Football Pro paketi.
  static Future<void> setProPlanEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kProPlan,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    proPlanEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setBottomNavEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kBottomNav,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    bottomNavEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setSmsOtpEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kSmsOtp,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    smsOtpEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setMatchPhotoLimit(int limit) async {
    await _sb.from('app_settings').upsert({
      'key': _kMatchPhotoLimit,
      'value': limit,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    matchPhotoLimit.value = limit;
  }

  /// Yalnızca admin.
  static Future<void> setTournamentRequestsEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kTournamentRequests,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    tournamentRequestsEnabled.value = enabled;
  }

  /// Yalnızca admin. Kimlik doğrulamayı açar ya da kapatır.
  static Future<void> setIdentityVerificationEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kIdentity,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    identityVerificationEnabled.value = enabled;
  }

  /// Kimlik ibrazı ayarları: ibraz_enabled (özellik kapısı),
  /// ibraz_approve_owner (kurucu başkan onaylar), ibraz_approve_region
  /// (bölge sorumlusu onaylar).
  static Future<Map<String, bool>> loadIbrazSettings() async {
    final rows = await _sb.from('app_settings').select('key, value').inFilter(
      'key',
      [
        _kIbraz,
        'ibraz_approve_owner',
        'ibraz_approve_region',
        _kPasswordChange,
      ],
    );
    return {for (final r in rows) r['key'].toString(): r['value'] == true};
  }

  static Future<void> setIbrazSetting(String key, bool on) async {
    await _sb.from('app_settings').upsert({
      'key': key,
      'value': on,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    if (key == _kIbraz) ibrazEnabled.value = on;
    if (key == _kPasswordChange) passwordChangeEnabled.value = on;
  }

  /// Üyelik Yönetimi (yalnız admin): turnuva ödemesi Aktif/Pasif.
  static Future<void> setIapTournamentEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kIapTournament,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    iapTournamentEnabled.value = enabled;
  }

  /// Üyelik Yönetimi (yalnız admin): premium üyelik Aktif/Pasif.
  static Future<void> setIapPremiumEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kIapPremium,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    iapPremiumEnabled.value = enabled;
  }

  /// Üyelik Yönetimi (yalnız admin): premium'a bağlı özellikler
  /// (`iap_products.premium_features`). Ürün listeleri olduğu gibi kalır.
  static Future<void> setIapPremiumFeatures(Set<String> features) async {
    final row = await _sb
        .from('app_settings')
        .select('value')
        .eq('key', _kIapProducts)
        .maybeSingle();
    final cur = row?['value'];
    final value = <String, dynamic>{
      if (cur is Map) ...Map<String, dynamic>.from(cur),
      'premium_features': features.toList()..sort(),
    };
    await _sb.from('app_settings').upsert({
      'key': _kIapProducts,
      'value': value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    iapPremiumFeatures.value = {...features};
  }

  /// Deneme listesini (iap_preview_users) yereldeki kopyaya yazar; liste
  /// sunucuda admin_iap_preview_add / _remove ile değişir.
  static void setIapPreviewUsersLocal(Iterable<String> uids) {
    iapPreviewUsers.value = {...uids};
  }

  /// Yalnızca admin.
  static Future<void> setStandingsPosterDesignsEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kStandingsPosterDesigns,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    standingsPosterDesignsEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setClipManualEditEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kClipManualEdit,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    clipManualEditEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setTournamentThemeEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kTournamentTheme,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    tournamentThemeEnabled.value = enabled;
  }

  /// Yalnızca admin. Profesyonel ligler (ana sayfa skor şeridi + Puan
  /// Durumu bölümü) herkeste açık / kapalı; kullanıcılar seçemez.
  static Future<void> setProShown(bool on) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _sb.from('app_settings').upsert([
      {'key': _kProScores, 'value': on, 'updated_at': now},
      {'key': _kProStandings, 'value': on, 'updated_at': now},
    ]);
    proScoresEnabled.value = on;
    proStandingsEnabled.value = on;
  }

  /// Yalnızca admin.
  static Future<void> setTournamentThemeDefaultOn(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kTournamentThemeDefault,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    tournamentThemeDefaultOn.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setMenuV2Enabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kMenuV2,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    menuV2Enabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setHomeV2Enabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kHomeV2,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    homeV2Enabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setPanelPostponeEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kPanelPostpone,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    panelPostponeEnabled.value = enabled;
  }

  /// Yalnızca admin. Kapalıyken futbolcu / taraftar kendi fotoğrafını
  /// ekleyemez (sunucu da uygular).
  static Future<void> setSelfPhotoUploadEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kSelfPhoto,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    selfPhotoUploadEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setSelfGuidedPhotoEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kSelfGuidedPhoto,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    selfGuidedPhotoEnabled.value = enabled;
  }

  /// Yalnızca admin.
  static Future<void> setGuidedPhotoEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kGuidedPhoto,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    guidedPhotoEnabled.value = enabled;
  }

  static Future<void> setFanLinkEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kFanLink,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    fanLinkEnabled.value = enabled;
  }

  static Future<void> setManualPlayerCreateEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kManualPlayerCreate,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    manualPlayerCreateEnabled.value = enabled;
  }

  static Future<void> setSelfRegistrationEnabled(bool enabled) async {
    await _sb.from('app_settings').upsert({
      'key': _kSelfRegistration,
      'value': enabled,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    selfRegistrationEnabled.value = enabled;
  }
}
