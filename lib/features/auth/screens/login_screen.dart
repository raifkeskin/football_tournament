import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, Supabase;

import '../../../core/services/active_tournament.dart';
import '../../../core/services/app_session.dart';
import '../../../core/widgets/app_name_band.dart';
import 'forgot_password_screen.dart';
import '../../home/screens/main_navigator.dart';
import 'online_registration_screen.dart';
import 'reset_password_screen.dart';
import '../widgets/phone_input.dart';
import '../biometric_login.dart';
import '../password_input.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../tournament_request/tournament_request.dart';
import '../../../core/services/app_settings.dart';
import '../registration/register_choice_screen.dart';
import '../../basketball/basketball_gate.dart';
import 'login_v2.dart';

import 'package:football_tournament/core/utils/db_error_text.dart';

/// Açılışta "Misafir olarak devam et" seçildi mi (cihazda saklanır). Giriş
/// isteğe bağlıdır (Apple 5.1.1); hesap yalnız takip/yorum gibi işler için.
class GuestMode {
  GuestMode._();

  static const _key = 'guest_mode_chosen';

  /// Uygulamada misafir seçimi yalnız bu açılış için: her açılış giriş
  /// ekranıyla başlar (eski sürümün kalıcı kaydı silinir). Web'de
  /// hatırlanır (paylaşılan maç linkine gelen her seferinde girişe düşmesin).
  static bool chosen = false;

  static Future<void> load() async {
    chosen = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (kIsWeb) {
        chosen = prefs.getBool(_key) ?? false;
      } else {
        await prefs.remove(_key);
      }
    } catch (_) {}
  }

  static Future<void> set(bool value) async {
    chosen = value;
    ActiveTournament.guestChosen = value;
    if (kIsWeb) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_key, value);
      } catch (_) {}
    }
    // Oturum değişince aktif turnuva teması yeniden belirlenir.
    await ActiveTournament.refresh();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.gate = false});

  /// Uygulama açılışındaki giriş kapısı: menü yok; girişten sonra ana sayfa.
  final bool gate;

  /// Giriş yapıldı, ana sayfaya yönlendirme bekleniyor: profil sekmesi bu
  /// arada paneli/profili göstermez (bir an görünüp kaybolmasın).
  static final redirecting = ValueNotifier<bool>(false);

  /// Girişten sonra ana sayfa yerine açılacak sayfa (web /masa: Maç Masası).
  static Route<void> Function()? homeRoute;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  // Telefon alanında klavyenin "ileri" tuşu doğrudan şifreye geçer; odak
  // sıralamasına bırakılırsa arkadaki sekmelere atlayabiliyor.
  final _passwordFocus = FocusNode();
  // Yeni giriş ekranında telefon satırının vurgusu için.
  final _phoneFocus = FocusNode();
  // Telefon kişisel cihazdır: "Beni Hatırla" işaretli gelir (çoğu kullanıcı
  // kutuyu fark etmeyip her açılışta yeniden giriş yapıyordu). Web'de ortak
  // bilgisayar olabileceği için işaretsiz gelir; kullanıcı kendi seçer.
  bool _rememberMe = !kIsWeb;
  bool _loading = false;
  bool _roleSelected = false;
  int _adminTapCount = 0;
  Timer? _adminTapTimer;

  /// Bu giriş formu bandı genel görünüme aldı mı. Yalnız form görünürken
  /// sayılır: Profil sekmesine gömülü form, sekme arkadayken (TickerMode
  /// kapalı) bandı etkilemez.
  bool _bandGeneric = false;

  void _syncBand(bool visible) {
    if (visible == _bandGeneric) return;
    _bandGeneric = visible;
    // Bandın adına üç dokunuş: gizli admin girişi (görünen giriş formu).
    if (visible) {
      AppNameBand.onLoginTitleTap = _onBandTitleTap;
    } else if (AppNameBand.onLoginTitleTap == _onBandTitleTap) {
      AppNameBand.onLoginTitleTap = null;
    }
    // (Kurulum/kaldırma sırasında bant yeniden çizilemez; ertelenir.)
    Future.microtask(
      () => AppNameBand.genericScreens.value += visible ? 1 : -1,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadLastPhone();
    _loadBiometric();
  }

  /// Kayıtlı biyometrik giriş varsa düğme metni ("Face ID" / "Parmak izi").
  String? _bioLabel;

  Future<void> _loadBiometric() async {
    final savedPhone = await BiometricLogin.savedPhone();
    if (savedPhone == null) return;
    if (!await BiometricLogin.available()) return;
    final label = await BiometricLogin.label();
    if (!mounted) return;
    setState(() => _bioLabel = label);
    // Uygulamadan çıkış yapılıp gelindiyse kendiliğinden açılmaz (düğme durur).
    if (!widget.gate || AppSessionController.signedOutThisRun) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bioLogin(AppSession.of(context));
    });
  }

  Future<void> _bioLogin(AppSessionController session) async {
    final label = _bioLabel ?? 'Parmak izi';
    if (!await BiometricLogin.authenticate('$label ile Lig Masası\'na giriş')) {
      return;
    }
    final creds = await BiometricLogin.read();
    if (!mounted) return;
    if (creds == null) {
      setState(() => _bioLabel = null);
      return;
    }
    _phoneController.text = PhoneMaskFormatter.formatFromRaw(creds.phone);
    _passwordController.text = creds.password;
    await _login(session, biometric: true);
  }

  /// Şifreyle girişten sonra bir kez: "Face ID / parmak izi ile giriş
  /// kullanılsın mı?" Hayır denirse o numara için bir daha sorulmaz.
  static Future<void> _offerBiometric(
    BuildContext context,
    AppSessionController session,
    String phone,
    String password,
  ) async {
    if (!BiometricLogin.offerAllowed(session.value)) return;
    final raw = normalizePhoneToRaw10(phone);
    if (raw.length != 10) return;
    if (!await BiometricLogin.available()) return;
    if (await BiometricLogin.savedPhone() == raw) return;
    final declinedKey = 'bio_declined_$raw';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(declinedKey) == true) return;
    } catch (_) {}
    final label = await BiometricLogin.label();
    // Cevap zorunlu: dışarı dokunma / geri tuşu kapatmaz. Pencere başka bir
    // nedenle cevapsız kapanırsa yeniden sorulur; cevapsız kapanma
    // "Şimdi değil" sayılmaz. Cevap gelmeden ana sayfaya geçilmez.
    bool? answer;
    for (var i = 0; i < 5 && answer == null; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!context.mounted) return;
      answer = await showAdminDecisionDialog(
        context: context,
        title: '$label ile Giriş',
        message:
            'Bir dahaki girişte şifre yazmadan $label ile girebilirsin. '
            'Şifren yalnız bu telefonda, şifreli olarak saklanır.',
        confirmLabel: 'KULLAN',
        cancelLabel: 'ŞİMDİ DEĞİL',
        destructive: false,
        dismissible: false,
        icon: label == 'Parmak izi'
            ? Icons.fingerprint_rounded
            : Icons.face_rounded,
      );
    }
    if (answer == null) return;
    final yes = answer;
    if (yes && await BiometricLogin.authenticate('$label ile girişi aç')) {
      await BiometricLogin.save(raw, password);
      return;
    }
    if (!yes) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(declinedKey, true);
      } catch (_) {}
    }
  }

  /// Son girişin telefonu (çıkış yapılsa da) alana yazılır.
  Future<void> _loadLastPhone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AppSessionController.lastLoginPhoneKey) ?? '';
      if (!mounted || raw.length != 10 || _phoneController.text.isNotEmpty) {
        return;
      }
      _phoneController.text = PhoneMaskFormatter.formatFromRaw(raw);
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBand(TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _syncBand(false);
    _adminTapTimer?.cancel();
    _phoneController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  void _onBandTitleTap() {
    if (mounted) _handleAdminTitleTap(AppSession.of(context));
  }

  Future<String?> _showBackdoorPasswordDialog() async {
    final result = await showAdminTextInputDialog(
      context: context,
      title: 'Sistem Girişi',
      icon: Icons.admin_panel_settings_outlined,
      subtitle: 'Kullanıcı: masterclass',
      label: 'Şifre',
      fieldIcon: Icons.lock_outline_rounded,
      obscureText: true,
      confirmLabel: 'GİRİŞ',
    );
    final pwd = (result ?? '').trim();
    return pwd.isEmpty ? null : pwd;
  }

  Future<void> _handleAdminTitleTap(AppSessionController session) async {
    _adminTapTimer?.cancel();
    _adminTapCount += 1;
    _adminTapTimer = Timer(const Duration(seconds: 1), () {
      _adminTapCount = 0;
    });

    if (_adminTapCount != 3) return;
    _adminTapTimer?.cancel();
    _adminTapCount = 0;

    // Kayıtlı admin parmak izi / Face ID varsa önce o; vazgeçilirse şifre.
    String? pwd;
    var fromBio = false;
    final bioAvailable = await BiometricLogin.available();
    final saved = bioAvailable ? await BiometricLogin.readAdmin() : null;
    if (saved != null) {
      final label = await BiometricLogin.label();
      if (await BiometricLogin.authenticate('$label ile admin girişi')) {
        pwd = saved;
        fromBio = true;
      }
    }
    if (!mounted) return;
    pwd ??= await _showBackdoorPasswordDialog();
    if (!mounted || pwd == null) return;

    setState(() => _loading = true);
    try {
      final ok = await session.signInSuperAdminBackdoor(password: pwd);
      if (!mounted) return;
      if (!ok) {
        // Saklanan şifre artık geçmiyorsa kayıt silinir.
        if (fromBio) await BiometricLogin.clearAdmin();
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Şifre hatalı.')));
        return;
      }
      if (!fromBio && bioAvailable && saved == null) {
        await _offerAdminBiometric(pwd);
        if (!mounted) return;
      }
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        LoginScreen.homeRoute?.call() ??
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: 'MainNavigator'),
              builder: (_) => const MainNavigator(
                initialTabIndex: MainNavigator.profileTab,
              ), // Direkt Profil sekmesine yönlendiriyoruz
            ),
        (Route<dynamic> route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Şifreyle admin girişinden sonra: "Admin girişi parmak izi ile
  /// yapılsın mı?" Evet denirse şifre telefonun güvenli kasasına yazılır.
  Future<void> _offerAdminBiometric(String password) async {
    final label = await BiometricLogin.label();
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$label ile admin girişi'),
        content: Text(
          'Bir dahaki sefere uygulama adına 3 kez dokunup $label ile '
          'admin girişi yapılsın mı? Futbolcu girişiniz bundan etkilenmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Şimdi değil'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Evet'),
          ),
        ],
      ),
    );
    if (yes == true) await BiometricLogin.saveAdmin(password);
  }

  /// Supabase giriş hatasını kullanıcının anlayacağı bir mesaja çevirir.
  static String _loginErrorMessage(Object e) {
    if (e is AuthException) {
      final code = e.code ?? '';
      final msg = e.message.toLowerCase();
      if (code == 'invalid_credentials' || msg.contains('invalid login')) {
        return 'Telefon numarası veya şifre hatalı. Lütfen kontrol edip '
            'tekrar deneyin. Şifrenizi hatırlamıyorsanız "Şifremi '
            'Unuttum"a dokunun.';
      }
      if (code == 'phone_provider_disabled' || msg.contains('phone')) {
        return 'Lütfen geçerli bir cep telefonu numarası girin '
            '(5XX XXX XX XX).';
      }
      if (code == 'over_request_rate_limit' ||
          e.statusCode == '429' ||
          msg.contains('rate limit')) {
        return 'Çok fazla deneme yaptınız. Lütfen birkaç dakika sonra '
            'tekrar deneyin.';
      }
      if (code == 'user_banned') {
        return 'Hesabınız kullanıma kapatılmış. Lütfen bizimle iletişime '
            'geçin.';
      }
    }
    final text = e.toString().toLowerCase();
    if (text.contains('socket') ||
        text.contains('network') ||
        text.contains('clientexception') ||
        text.contains('failed host lookup')) {
      return 'İnternet bağlantısı kurulamadı. Bağlantınızı kontrol edip '
          'tekrar deneyin.';
    }
    if (e is ArgumentError) {
      return 'Lütfen telefon numaranızı girin.';
    }
    return 'Giriş yapılamadı. Lütfen bilgilerinizi kontrol edip tekrar '
        'deneyin.';
  }

  Future<void> _login(
    AppSessionController session, {
    bool biometric = false,
  }) async {
    final phone = _phoneController.text.trim();
    final password = _passwordController.text;
    if (phone.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lütfen telefon ve şifre girin.')),
      );
      return;
    }

    setState(() => _loading = true);
    // Profil sekmesindeki giriş formu, oturum açılınca ekrandan kalkar;
    // yönlendirme yine de yapılsın diye gezginler önceden alınır.
    final nav = Navigator.of(context);
    final rootNav = Navigator.of(context, rootNavigator: true);
    final rememberMe = _rememberMe;
    final staff = _staff;
    LoginScreen.redirecting.value = true;
    try {
      await session.signInWithPhonePassword(
        phoneInput: phone,
        password: password,
        rememberMe: rememberMe,
      );
      // Parmak izi / Face ID girişi arka planda kapanmaya karşı korunur.
      await AppSessionController.setBiometricSession(biometric);
      // Yüz tanıma / parmak izi sorusu giriş ekranı açıkken, ana sayfa
      // hazırlanmadan ve yönlendirmeden önce sorulur; cevap beklenir.
      if (!biometric && !session.mustChangePassword && rootNav.mounted) {
        await _offerBiometric(rootNav.context, session, phone, password);
      }
      if (session.mustChangePassword) {
        nav.push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'ResetPasswordScreen'),
            builder: (_) => ResetPasswordScreen(rememberMe: rememberMe),
          ),
        );
        return;
      }
      // Ana sayfa kişinin turnuvası ve rolüyle tek seferde açılsın (bant ve
      // içerik arada değişmesin).
      final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
      await Future.wait([
        ActiveTournament.refresh(),
        if (uid.isNotEmpty) session.waitForProfile(uid),
      ]);
      // Girişten sonra ana sayfa (kişinin turnuvasıyla); Kulübe seçip
      // yönetim yetkisi olan doğrudan yönetim sayfasına (Profil) düşer.
      final toPanel = staff && session.value.hasManagementPanel;
      rootNav.pushAndRemoveUntil(
        LoginScreen.homeRoute?.call() ??
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: 'MainNavigator'),
              builder: (_) => MainNavigator(
                initialTabIndex: toPanel ? MainNavigator.profileTab : 0,
              ),
            ),
        (Route<dynamic> route) => false,
      );
    } catch (e) {
      if (biometric) {
        // Şifre değişmiş olabilir: kayıt silinir, şifreyle girilir.
        await BiometricLogin.clear();
        _passwordController.clear();
        if (mounted) setState(() => _bioLabel = null);
      }
      if (!mounted) return;
      await showAdminInfoDialog(
        context: context,
        title: 'Giriş yapılamadı',
        message: biometric
            ? 'Kayıtlı bilgilerle girilemedi; şifren değişmiş olabilir. '
                  'Lütfen şifrenle giriş yap.'
            : _loginErrorMessage(e),
      );
    } finally {
      LoginScreen.redirecting.value = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Saha (futbolcu) mı Kulübe (sorumlu) mi seçili. Giriş yöntemi aynı;
  Future<void> _continueAsGuest() async {
    await GuestMode.set(true);
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'MainNavigator'),
        builder: (_) => const MainNavigator(),
      ),
      (Route<dynamic> route) => false,
    );
  }

  /// Taraftar seçeneği de aynı telefon/şifre girişini kullanır.
  bool _staff = false;
  bool _fan = false;

  static Color get _green => kAdminAccent;

  void _openRegistration() {
    // Yeni akış açıksa kayıt türü seçimi, değilse eski kayıt talebi.
    final next = AppSettings.selfRegistrationEnabled.value;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(
          name: next ? 'RegisterChoiceScreen' : 'OnlineRegistrationScreen',
        ),
        builder: (_) => next
            ? const RegisterChoiceScreen()
            : const OnlineRegistrationScreen(),
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    String? prefixText,
    String? hintText,
    Color? focus,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70),
      prefixText: prefixText,
      prefixIcon: Icon(icon, color: Colors.white70),
      hintText: hintText,
      hintStyle: const TextStyle(color: Colors.white38),
      filled: true,
      fillColor: const Color(0xFF1E293B),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: focus ?? _green),
      ),
    );
  }

  /// Zemin ve renk: son kullanılan spor (spor seçimi menüde).
  final String _sport = ActiveTournament.currentSport;

  @override
  Widget build(BuildContext context) {
    // login_v2_enabled: yeni ekran; kapalıyken eski ekran aynen.
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.loginV2Enabled,
      builder: (context, v2, _) => v2 ? _buildV2(context) : _buildV1(context),
    );
  }

  Widget _buildV2(BuildContext context) {
    final session = AppSession.of(context);
    final accent = LoginV2.accentOf(_sport);
    const fieldText = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w800,
    );
    const shadow = [Shadow(blurRadius: 6, color: Colors.black87)];
    MediaQuery.viewInsetsOf(context);
    final keyboard = View.of(context).viewInsets.bottom > 0;
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Eski giriş ekranının düz lacivert zemini (saha zemini kalktı).
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, keyboard ? 8 : 14, 16, 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'HOŞ GELDİN',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          shadows: shadow,
                        ),
                      ),
                      SizedBox(height: keyboard ? 10 : 18),
                      // Telefon ve şifre tek cam kartta.
                      LoginGlassCard(
                        children: [
                          LoginGlassField(
                            icon: Icons.phone_rounded,
                            label: 'Telefon numarası',
                            focusNode: _phoneFocus,
                            accent: accent,
                            child: TextField(
                              controller: _phoneController,
                              focusNode: _phoneFocus,
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.phone,
                              onEditingComplete: _passwordFocus.requestFocus,
                              inputFormatters: [PhoneMaskFormatter()],
                              decoration: LoginGlassField.decoration(
                                prefixText: '0 ',
                                hintText: '(5XX) XXX XX XX',
                              ),
                              style: fieldText,
                              enabled: !_loading,
                            ),
                          ),
                          LoginGlassField(
                            icon: Icons.lock_rounded,
                            label: 'Şifre',
                            focusNode: _passwordFocus,
                            accent: accent,
                            trailing: PasswordKeyboardToggle(
                              focus: _passwordFocus,
                            ),
                            child: ValueListenableBuilder<bool>(
                              valueListenable: PasswordKeyboard.numeric,
                              builder: (context, _, _) => TextField(
                                controller: _passwordController,
                                focusNode: _passwordFocus,
                                obscureText: true,
                                keyboardType: PasswordKeyboard.type,
                                onSubmitted: _loading
                                    ? null
                                    : (_) => _login(session),
                                decoration: LoginGlassField.decoration(
                                  hintText: 'Şifreni yaz',
                                ),
                                style: fieldText,
                                enabled: !_loading,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          SizedBox(
                            width: 36,
                            height: 36,
                            child: Checkbox(
                              value: _rememberMe,
                              activeColor: accent,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.7),
                              ),
                              onChanged: _loading
                                  ? null
                                  : (v) => setState(
                                      () => _rememberMe = v ?? false,
                                    ),
                            ),
                          ),
                          const Text(
                            'Beni Hatırla',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              shadows: shadow,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      settings: const RouteSettings(
                                        name: 'ForgotPasswordScreen',
                                      ),
                                      builder: (_) =>
                                          const ForgotPasswordScreen(),
                                    ),
                                  ),
                            child: const Text(
                              'Şifremi Unuttum',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                decoration: TextDecoration.underline,
                                decorationColor: Colors.white70,
                                shadows: shadow,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 54,
                        child: _loading
                            ? Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: accent,
                                  ),
                                ),
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    flex: 7,
                                    child: SizedBox.expand(
                                      child: ElevatedButton(
                                        onPressed: () => _login(session),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: accent,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        child: const Text(
                                          'GİRİŞ YAP',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16,
                                            letterSpacing: 1.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_bioLabel != null) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 3,
                                      child: SizedBox.expand(
                                        child: OutlinedButton(
                                          onPressed: () => _bioLogin(session),
                                          style: OutlinedButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            backgroundColor: Colors.black
                                                .withValues(alpha: 0.35),
                                            side: BorderSide(
                                              color: accent,
                                              width: 2,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          child: Tooltip(
                                            message: '$_bioLabel ile giriş',
                                            child: Icon(
                                              _bioLabel == 'Parmak izi'
                                                  ? Icons.fingerprint_rounded
                                                  : Icons.face_rounded,
                                              color: accent,
                                              size: 30,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                      _Collapse(
                        visible: !keyboard,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: 14),
                            _WideTile(
                              title: 'Kayıt Ol',
                              subtitle: _sport == Sport.basketball
                                  ? 'Hesabın yok mu? Basketbolcu, sorumlu '
                                        'ya da taraftar olarak katıl'
                                  : 'Hesabın yok mu? Futbolcu, sorumlu '
                                        'ya da taraftar olarak katıl',
                              icon: Icons.person_add_alt_1_rounded,
                              colors: const [
                                Color(0xEE475569),
                                Color(0xEE1E293B),
                              ],
                              onTap: _loading
                                  ? null
                                  : () => RegisterRoleScreen.open(
                                      context,
                                      _sport,
                                    ),
                            ),
                            TextButton(
                              onPressed: _loading ? null : _continueAsGuest,
                              child: const Text(
                                'Üye olmadan misafir olarak devam et  ›',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  shadows: shadow,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            const TournamentRequestLoginCard(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildV1(BuildContext context) {
    final session = AppSession.of(context);
    const bgDark = Color(0xFF0F172A);
    const fieldText = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w800,
    );

    // Klavyenin açılması bu ekranı yeniden çizsin (gömülü formda iç
    // Scaffold'a gelen boşluklar kaldırılmış olabilir; asıl değer View'dan).
    MediaQuery.viewInsetsOf(context);
    return Scaffold(
      backgroundColor: bgDark,
      // Başlık ve menü yok (üstte uygulama bandı var): giriş ekranında
      // hiçbir durumda menü düğmesi gösterilmez.
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final keyboard = View.of(context).viewInsets.bottom > 0;
            final h = constraints.maxHeight;
            // Kaydırma çıkmasın: kartlar ve aralar ekran yüksekliğine göre
            // küçülür (~700 tam boy, ~560 en küçük); daha kısa ekranda kart
            // alt yazıları da gizlenir, yine sığmazsa kaydırılır.
            final s = ((h - 560) / 140).clamp(0.0, 1.0);
            final subtitles = h >= 520;
            final gap = 6 + 4 * s;
            // Klavyede giriş formu kalsın; seçim ve kayıt kartları gizlensin.
            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  keyboard ? 8 : 10 + 8 * s,
                  16,
                  keyboard ? 12 : 16 + 8 * s,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _RoleTile(
                                title: 'Saha',
                                subtitle: 'Futbolcuyum',
                                icon: Icons.sports_soccer_rounded,
                                colors: const [
                                  Color(0xFF22C55E),
                                  Color(0xFF0F6B35),
                                ],
                                selected: _roleSelected && !_staff && !_fan,
                                compact: keyboard,
                                scale: s,
                                showSubtitle: subtitles,
                                onTap: _loading
                                    ? null
                                    : () => setState(() {
                                        _roleSelected = true;
                                        _staff = false;
                                        _fan = false;
                                      }),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _RoleTile(
                                title: 'Kulübe',
                                subtitle: 'Turnuva / Takım Sorumlusuyum',
                                icon: Icons.assignment_ind_rounded,
                                colors: const [
                                  Color(0xFFF59E0B),
                                  Color(0xFF9A5B06),
                                ],
                                selected: _roleSelected && _staff && !_fan,
                                compact: keyboard,
                                scale: s,
                                showSubtitle: subtitles,
                                onTap: _loading
                                    ? null
                                    : () => setState(() {
                                        _roleSelected = true;
                                        _staff = true;
                                        _fan = false;
                                      }),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _Collapse(
                        visible: !keyboard,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(height: gap),
                            _WideTile(
                              title: 'Taraftar',
                              subtitle: 'Turnuvaları hesabınla takip et',
                              icon: Icons.stadium_rounded,
                              colors: const [
                                Color(0xFF2563EB),
                                Color(0xFF172554),
                              ],
                              selected: _roleSelected && _fan,
                              scale: s,
                              showSubtitle: subtitles,
                              showChevron: false,
                              onTap: _loading
                                  ? null
                                  : () => setState(() {
                                      _roleSelected = true;
                                      _staff = false;
                                      _fan = true;
                                    }),
                            ),
                            SizedBox(height: gap),
                            _WideTile(
                              title: 'Kayıt Ol',
                              subtitle: 'Hesabın yok mu? Telefonunla hesap aç',
                              icon: Icons.person_add_alt_1_rounded,
                              colors: const [
                                Color(0xFF475569),
                                Color(0xFF1E293B),
                              ],
                              scale: s,
                              showSubtitle: subtitles,
                              onTap: _loading ? null : _openRegistration,
                            ),
                            // Giriş zorunlu değil: misafir her şeyi izler
                            // (menüden açılan giriş ekranında da).
                            TextButton(
                              onPressed: _loading ? null : _continueAsGuest,
                              child: const Text(
                                'Üye olmadan misafir olarak devam et  ›',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: keyboard ? 8 : 14),
                      TextField(
                        controller: _phoneController,
                        textInputAction: TextInputAction.next,
                        keyboardType: TextInputType.phone,
                        onEditingComplete: _passwordFocus.requestFocus,
                        inputFormatters: [PhoneMaskFormatter()],
                        decoration: _fieldDecoration(
                          label: 'Telefon Numarası',
                          icon: Icons.phone_outlined,
                          prefixText: '0 ',
                          hintText: '(5XX) XXX XX XX',
                        ),
                        style: fieldText,
                        enabled: !_loading,
                      ),
                      const SizedBox(height: 12),
                      ValueListenableBuilder<bool>(
                        valueListenable: PasswordKeyboard.numeric,
                        builder: (context, _, _) => TextField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          obscureText: true,
                          keyboardType: PasswordKeyboard.type,
                          onSubmitted: _loading ? null : (_) => _login(session),
                          decoration:
                              _fieldDecoration(
                                label: 'Şifre',
                                icon: Icons.lock_outline,
                              ).copyWith(
                                suffixIcon: PasswordKeyboardToggle(
                                  focus: _passwordFocus,
                                ),
                              ),
                          style: fieldText,
                          enabled: !_loading,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          SizedBox(
                            width: 36,
                            height: 36,
                            child: Checkbox(
                              value: _rememberMe,
                              activeColor: _green,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.5),
                              ),
                              onChanged: _loading
                                  ? null
                                  : (v) => setState(
                                      () => _rememberMe = v ?? false,
                                    ),
                            ),
                          ),
                          Text(
                            'Beni Hatırla',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      settings: const RouteSettings(
                                        name: 'ForgotPasswordScreen',
                                      ),
                                      builder: (_) =>
                                          const ForgotPasswordScreen(),
                                    ),
                                  ),
                            child: const Text(
                              'Şifremi Unuttum',
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                decoration: TextDecoration.underline,
                                decorationColor: Color(0xFF94A3B8),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 54,
                        child: _loading
                            ? Center(
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 3,
                                    color: _green,
                                  ),
                                ),
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    flex: 7,
                                    child: SizedBox.expand(
                                      child: ElevatedButton(
                                        onPressed: () => _login(session),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF16A34A,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          elevation: 0,
                                        ),
                                        child: Text(
                                          !_roleSelected
                                              ? 'GİRİŞ YAP'
                                              : _fan
                                              ? 'TRİBÜNE ÇIK'
                                              : _staff
                                              ? 'KULÜBEYE GEÇ'
                                              : 'SAHAYA ÇIK',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16,
                                            letterSpacing: 1.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Kayıtlı biyometrik giriş: aynı satırda,
                                  // ekran yüksekliği değişmez.
                                  if (_bioLabel != null) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 3,
                                      child: SizedBox.expand(
                                        child: OutlinedButton(
                                          onPressed: () => _bioLogin(session),
                                          style: OutlinedButton.styleFrom(
                                            padding: EdgeInsets.zero,
                                            side: BorderSide(color: _green),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          child: Tooltip(
                                            message: '$_bioLabel ile giriş',
                                            child: Icon(
                                              _bioLabel == 'Parmak izi'
                                                  ? Icons.fingerprint_rounded
                                                  : Icons.face_rounded,
                                              color: _green,
                                              size: 30,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),
                      _Collapse(
                        visible: !keyboard,
                        child: const TournamentRequestLoginCard(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Bölümü yumuşakça daraltıp gizler / geri açar (klavye açılınca).
class _Collapse extends StatelessWidget {
  const _Collapse({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedCrossFade(
      firstChild: child,
      secondChild: const SizedBox(width: double.infinity),
      crossFadeState: visible
          ? CrossFadeState.showFirst
          : CrossFadeState.showSecond,
      duration: const Duration(milliseconds: 250),
      sizeCurve: Curves.easeOut,
    );
  }
}

/// Saha / Kulübe kutusu: seçilince beyaz çerçeve. [compact]: klavye açıkken
/// ince seçici (simge + ad). [scale] 0..1: ekran yüksekliğine göre boy.
class _RoleTile extends StatelessWidget {
  const _RoleTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.selected,
    required this.onTap,
    this.compact = false,
    this.scale = 1,
    this.showSubtitle = true,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;
  final double scale;
  final bool showSubtitle;

  @override
  Widget build(BuildContext context) {
    final full = ConstrainedBox(
      constraints: BoxConstraints(minHeight: 76 + 36 * scale),
      child: Stack(
        children: [
          Positioned(
            right: -10,
            top: -10,
            child: Icon(
              icon,
              size: 48 + 16 * scale,
              color: Colors.white.withValues(alpha: 0.25),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, 28 + 12 * scale, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _TileTitle(title, size: 22 + 4 * scale),
                if (showSubtitle) ...[
                  const SizedBox(height: 2),
                  _TileSubtitle(subtitle),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    final slim = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: Colors.white.withValues(alpha: 0.9)),
          const SizedBox(width: 8),
          _TileTitle(title, size: 20),
        ],
      ),
    );
    return _TileFrame(
      colors: colors,
      selected: selected,
      onTap: onTap,
      child: AnimatedCrossFade(
        firstChild: full,
        secondChild: slim,
        crossFadeState: compact
            ? CrossFadeState.showSecond
            : CrossFadeState.showFirst,
        duration: const Duration(milliseconds: 250),
        sizeCurve: Curves.easeOut,
      ),
    );
  }
}

/// Kayıt Ol: tam genişlik, dokununca doğrudan kayıt türü seçimine gider.
class _WideTile extends StatelessWidget {
  const _WideTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.selected = false,
    this.scale = 1,
    this.showSubtitle = true,
    this.showChevron = true,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback? onTap;
  final bool selected;
  final double scale;
  final bool showSubtitle;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final v = 6 + 4 * scale;
    return _TileFrame(
      colors: colors,
      selected: selected,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, v, 10, v),
        child: Row(
          children: [
            Icon(
              icon,
              color: Colors.white.withValues(alpha: 0.85),
              size: 24 + 4 * scale,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TileTitle(title, size: 18 + 4 * scale),
                  if (showSubtitle) ...[
                    const SizedBox(height: 2),
                    _TileSubtitle(subtitle),
                  ],
                ],
              ),
            ),
            if (showChevron)
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class _TileFrame extends StatelessWidget {
  const _TileFrame({
    required this.colors,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final List<Color> colors;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: Border.all(
          color: selected ? Colors.white : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ClipRRect(borderRadius: radius, child: child),
        ),
      ),
    );
  }
}

class _TileTitle extends StatelessWidget {
  const _TileTitle(this.text, {required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase(),
      style: TextStyle(
        fontFamily: 'BarlowCondensed',
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w800,
        fontSize: size,
        height: 1,
        color: Colors.white,
      ),
    );
  }
}

class _TileSubtitle extends StatelessWidget {
  const _TileSubtitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.88),
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.25,
      ),
    );
  }
}
