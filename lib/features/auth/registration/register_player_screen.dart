import '../../invite/team_invite.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/services/app_settings.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../identity/id_card_reader.dart';
import '../../identity/identity_verify_screen.dart';
import '../../identity/verified_badge.dart';
import '../../player/services/player_profile_service.dart';
import '../../team/screens/team_squad_screen.dart' show BirthDateInputFormatter;
import '../screens/forgot_password_screen.dart';
import 'legal_consent.dart';
import 'player_legal_texts.dart';
import 'register_phone_screen.dart';
import 'registration_service.dart';

/// Futbolcu Profili kaydı: 1) kimlik çipi okunur (ad, soyad, doğum tarihi,
/// TC); 2) kişi mevki, boy, kilo, ayak bilgilerini girer; 3) telefon
/// doğrulama ekranında şifresini belirler. Profil onaylı (mavi tikli) açılır.
class RegisterPlayerScreen extends StatefulWidget {
  const RegisterPlayerScreen({super.key, this.invite});

  /// Takım daveti linkiyle açıldıysa üstte davet bandı (kayıttan sonra
  /// numaraya açık davetler zaten sonuçlanır).
  final TeamInviteInfo? invite;

  @override
  State<RegisterPlayerScreen> createState() => _RegisterPlayerScreenState();
}

class _RegisterPlayerScreenState extends State<RegisterPlayerScreen> {
  static const _feet = <String>['Sağ', 'Sol', 'Her İkisi'];

  IdCardData? _card;
  String? _main;
  String? _sub;
  String? _foot;
  final _height = TextEditingController();
  final _weight = TextEditingController();

  /// Çipte Türkçe harf yok ("BILGE KAGAN"): ad soyad yalnız Türkçe harfler
  /// düzeltilerek değiştirilebilir.
  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  bool _editName = false;
  bool _busy = false;
  String? _error;

  /// Kimliğini okutmadan kayıt: bilgiler elle girilir, profil onaysız
  /// açılır ve yetkili kimliği görünce (ibraz) onaylar.
  bool _manualMode = false;
  bool _manualForm = false;
  final _tcCtrl = TextEditingController();
  final _mFirst = TextEditingController();
  final _mLast = TextEditingController();
  final _mBirth = TextEditingController();

  @override
  void dispose() {
    _height.dispose();
    _weight.dispose();
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _tcCtrl.dispose();
    _mFirst.dispose();
    _mLast.dispose();
    _mBirth.dispose();
    super.dispose();
  }

  String get _first => _firstCtrl.text.trim().isEmpty
      ? _card!.firstNameTitle
      : _firstCtrl.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  String get _last => _lastCtrl.text.trim().isEmpty
      ? _card!.lastNameTitle
      : _lastCtrl.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// Kimlik okunur; bu kişinin hesabı olan bir profili zaten varsa uyarılır.
  Future<void> _readCard() async {
    final card = await IdentityVerifyScreen.readForRegistration(context);
    if (card == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await RegistrationService.precheckPlayer(
        firstName: card.firstNameTitle,
        lastName: card.lastNameTitle,
        birthDate: card.birthDate,
        tc: card.tc,
      );
      if (!mounted) return;
      if (r == 'ok') {
        setState(() {
          _card = card;
          _firstCtrl.text = card.firstNameTitle;
          _lastCtrl.text = card.lastNameTitle;
          _editName = false;
        });
      } else if (r == 'profile_has_account') {
        await _alreadyRegistered();
      } else {
        setState(() => _error = RegistrationService.message(r));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Bağlantı hatası. Lütfen tekrar deneyin.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Elle girilen kimlik bilgileri kontrol edilir; sonra mevki adımına geçilir.
  Future<void> _manualContinue() async {
    final tc = _tcCtrl.text.trim();
    final first = trTitleCase(
      _mFirst.text.trim().replaceAll(RegExp(r'\s+'), ' '),
    );
    final last = trTitleCase(
      _mLast.text.trim().replaceAll(RegExp(r'\s+'), ' '),
    );
    DateTime? birth;
    try {
      birth = _mBirth.text.length == 10
          ? DateFormat('dd-MM-yyyy').parseStrict(_mBirth.text)
          : null;
    } catch (_) {
      birth = null;
    }
    String? err;
    if (tc.length != 11 || !tcValid(tc)) {
      err =
          'TC kimlik numarası geçersiz. Kimliğindeki gibi 11 haneyi kontrol et.';
    } else if (first.length < 2 || last.length < 2) {
      err = 'Ad ve soyadı kimliğindeki gibi eksiksiz yaz.';
    } else if (birth == null ||
        birth.year < 1940 ||
        birth.isAfter(DateTime.now().subtract(const Duration(days: 3650)))) {
      err = 'Doğum tarihini GG-AA-YYYY biçiminde, eksiksiz yaz.';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await RegistrationService.precheckPlayer(
        firstName: first,
        lastName: last,
        birthDate: birth!,
        tc: tc,
      );
      if (!mounted) return;
      if (r == 'ok') {
        setState(() {
          _manualMode = true;
          _card = IdCardData(
            firstName: first,
            lastName: last,
            birthDate: birth!,
            tc: tc,
          );
          _firstCtrl.text = first;
          _lastCtrl.text = last;
          _editName = false;
        });
      } else if (r == 'profile_has_account') {
        await _alreadyRegistered();
      } else {
        setState(() => _error = RegistrationService.message(r));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Bağlantı hatası. Lütfen tekrar deneyin.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _alreadyRegistered() async {
    final forgot = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        icon: const VerifiedBadge(size: 40),
        title: const Text(
          'Zaten kayıtlı profiliniz var',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
        ),
        content: const Text(
          'Bu kimlikle açılmış bir hesabınız bulunuyor. Şifrenizi '
          'unuttuysanız "Şifremi Unuttum" menüsünden şifre talebinde '
          'bulunabilirsiniz.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Kapat',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kAdminAccent,
              foregroundColor: kAdminOnAccent,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Şifremi Unuttum',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    if (forgot != true || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ForgotPasswordScreen'),
        builder: (_) => const ForgotPasswordScreen(),
      ),
    );
  }

  bool get _formOk {
    if (_main == null) return false;
    final subs = kSubPositionsByMain[_main] ?? const [];
    return subs.length <= 1 || _sub != null;
  }

  String? _numbersError() {
    final h = int.tryParse(_height.text.trim());
    final w = int.tryParse(_weight.text.trim());
    if (_height.text.trim().isNotEmpty && (h == null || h < 120 || h > 230)) {
      return 'Boy 120-230 cm arasında olmalı.';
    }
    if (_weight.text.trim().isNotEmpty && (w == null || w < 35 || w > 200)) {
      return 'Kilo 35-200 kg arasında olmalı.';
    }
    return null;
  }

  /// Bilgiler tamam: telefon doğrulama ekranına geçilir; profil orada
  /// oluşturulur.
  void _next() {
    final card = _card;
    if (card == null) return;
    if (!_formOk) {
      setState(() => _error = 'Mevki ve alt mevki seçin.');
      return;
    }
    final numErr = _numbersError();
    if (numErr != null) {
      setState(() => _error = numErr);
      return;
    }
    if (trFoldName(_first) != trFoldName(card.firstName) ||
        trFoldName(_last) != trFoldName(card.lastName)) {
      setState(
        () => _error =
            'Ad soyad kimlikteki adla aynı olmalı; yalnız Türkçe harfler '
            '(ı, ğ, ş, ü, ö, ç) düzeltilebilir.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final first = _first;
    final last = _last;
    final main = _main!;
    final sub = _sub;
    final foot = _foot;
    final height = int.tryParse(_height.text.trim());
    final weight = int.tryParse(_weight.text.trim());
    final manual = _manualMode;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'RegisterPhoneScreen'),
        builder: (_) => RegisterPhoneScreen(
          // Kimlik okunduysa numarada taraftar hesabı olabilir: kod istenir,
          // hesap futbolcuya çevrilir (register_player_v2).
          kind: manual ? 'player' : 'player_fan',
          name: '$first $last',
          buttonLabel: 'PROFİLİMİ OLUŞTUR',
          successMessage: manual
              ? 'Futbolcu profilin oluşturuldu. Kimliğini turnuva yetkilisine '
                    'gösterince onaylanır.'
              : 'Futbolcu profilin oluşturuldu.',
          submit: (raw10, code, password) =>
              (manual
              ? RegistrationService.registerPlayerManual
              : RegistrationService.registerPlayerV2)(
                raw10: raw10,
                code: code,
                password: password,
                firstName: first,
                lastName: last,
                birthDate: card.birthDate,
                tc: card.tc,
                mainPosition: main,
                subPosition: sub,
                foot: foot,
                height: height,
                weight: weight,
                chipless: card.chipless,
                termsVersion: playerMembershipTermsVersion,
              ),
          // Kayıttan sonra bu numaraya gelen takım davetleri sonuçlanır.
          then: (ctx) => TeamInvites.acceptAndShow(ctx),
          terms: (
            title: 'Üyelik Sözleşmesi',
            text: playerMembershipTerms,
            privacyTitle: 'Sporcu Aydınlatma Metni',
            privacyText: playerPrivacyNotice,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return AdminPageScaffold(
      title: 'Futbolcu Profili',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (widget.invite case final inv?) ...[
            TeamInviteBanner(invite: inv),
            const SizedBox(height: 14),
          ],
          _progress(card == null ? 1 : 2),
          const SizedBox(height: 18),
          // Veri girilmeden önce bilgilendirme (KVKK: toplama anında).
          if (card == null) ...[_privacyLine(), const SizedBox(height: 14)],
          if (card != null)
            ..._formStep(card)
          else if (_manualForm)
            ..._manualStep()
          else
            ..._identityStep(),
        ],
      ),
    );
  }

  Widget _privacyLine() => Text.rich(
    TextSpan(
      style: const TextStyle(
        color: Colors.white54,
        fontSize: 12.5,
        height: 1.45,
      ),
      children: [
        const TextSpan(text: 'Kimlik ve iletişim bilgilerin '),
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: GestureDetector(
            onTap: () => showLegalDocument(
              context,
              title: 'Sporcu Aydınlatma Metni',
              text: playerPrivacyNotice,
            ),
            child: const Text(
              'Sporcu Aydınlatma Metni',
              style: TextStyle(
                color: Color(0xFF60A5FA),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
                decorationColor: Color(0xFF60A5FA),
              ),
            ),
          ),
        ),
        const TextSpan(text: ' kapsamında işlenir.'),
      ],
    ),
  );

  Widget _progress(int step) => Row(
    children: [
      for (var i = 1; i <= 3; i++) ...[
        if (i > 1) const SizedBox(width: 6),
        Expanded(
          child: Container(
            height: 5,
            decoration: BoxDecoration(
              color: i <= step ? kVerifiedBlue : const Color(0xFF334155),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ],
      const SizedBox(width: 10),
      Text(
        '$step / 3',
        style: const TextStyle(
          color: kAdminMuted,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );

  List<Widget> _identityStep() => [
    const Text(
      'Kimliğini doğrula',
      style: TextStyle(
        color: Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w900,
      ),
    ),
    const SizedBox(height: 6),
    const Text(
      'Profilin kimlik çipindeki bilgilerle otomatik oluşur ve mavi tikli '
      'görünür.',
      style: TextStyle(color: kAdminMuted, fontSize: 14, height: 1.4),
    ),
    const SizedBox(height: 18),
    if (!IdCardReader.supported)
      _note(
        Icons.phone_android_rounded,
        'Futbolcu profili kimlik çipiyle açılır; bu yüzden yalnızca Lig '
        'Masası uygulamasından (Android / iPhone) kayıt olabilirsin.',
      )
    else ...[
      _note(
        Icons.lock_outline_rounded,
        'Adın, soyadın ve doğum tarihin kimlikten otomatik gelir. TC Kimlik '
        'No geri dönülemez şekilde şifrelenir, bunlar dışındaki hiçbir '
        'bilgi sisteme kaydedilmez.',
      ),
      const SizedBox(height: 10),
      _note(
        Icons.visibility_off_outlined,
        'TC Kimlik Numaranı kimse göremez. Tam doğum tarihini yalnız sen ve '
        'uygulama yöneticisi görür; diğer kullanıcılara yalnız doğum yılın '
        'görünür.',
      ),
      if (_error != null) _errorText(),
      AdminPrimaryButton(
        label: 'KİMLİĞİMİ OKUT',
        icon: Icons.contactless_rounded,
        busy: _busy,
        onPressed: _readCard,
      ),
      const SizedBox(height: 12),
      const Text(
        'Telefonunda NFC yoksa bir yakınının telefonuyla da kayıt '
        'olabilirsin.',
        textAlign: TextAlign.center,
        style: TextStyle(color: kAdminMuted, fontSize: 12.5),
      ),
    ],
    if (AppSettings.ibrazEnabled.value) ...[
      const SizedBox(height: 22),
      const Row(
        children: [
          Expanded(child: Divider(color: Color(0xFF334155), height: 1)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'veya',
              style: TextStyle(
                color: Color(0xFF64748B),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(child: Divider(color: Color(0xFF334155), height: 1)),
        ],
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 48,
        child: OutlinedButton(
          onPressed: _busy ? null : _askChipless,
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFFE2E8F0),
            side: const BorderSide(color: Color(0xFF475569), width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: const Text(
            'KİMLİKSİZ DEVAM ET',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 14.5,
              letterSpacing: 0.4,
            ),
          ),
        ),
      ),
    ],
  ];

  /// Kimliksiz devam etmeden önce uyarı: bazı turnuvalarda kimlik ibrazı
  /// olmadan esameye yazılamaz. Kimliğini okutmayı ya da kimliksiz devam
  /// etmeyi seçer.
  Future<void> _askChipless() async {
    final canRead = IdCardReader.supported;
    final choice = await showDialog<String>(
      context: context,
      barrierColor: const Color(0xB8020617),
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF1E293B),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFF334155)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFFBBF24),
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Kimliksiz devam ediyorsun',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              const Text.rich(
                TextSpan(
                  text: 'Bazı turnuvalarda kimlik ibrazı olmadan ',
                  children: [
                    TextSpan(
                      text: 'esameye yazılamazsın',
                      style: TextStyle(
                        color: Color(0xFFFBBF24),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextSpan(text: '.'),
                  ],
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Profilin onaysız açılır; kimliğini turnuva yetkilisine '
                'gösterdiğinde onaylanır. İstediğin zaman profilinden '
                'kimliğini okutabilirsin.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: kAdminMuted,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              if (canRead) ...[
                AdminPrimaryButton(
                  label: 'KİMLİĞİMİ OKUT',
                  icon: Icons.contactless_rounded,
                  onPressed: () => Navigator.of(ctx).pop('read'),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                height: 48,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop('manual'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE2E8F0),
                  ),
                  child: const Text(
                    'KİMLİKSİZ DEVAM ET',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14.5,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'read') {
      await _readCard();
      return;
    }
    setState(() {
      _manualForm = true;
      _error = null;
    });
  }

  /// Kimliğini okutmadan kayıt: bilgileri elle yazar; profil, kimliği
  /// yetkiliye gösterince (ibraz) turuncu tikle onaylanır.
  List<Widget> _manualStep() => [
    const Text(
      'Bilgilerini gir',
      style: TextStyle(
        color: Colors.white,
        fontSize: 22,
        fontWeight: FontWeight.w900,
      ),
    ),
    const SizedBox(height: 10),
    Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
        ),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: Color(0xFFFBBF24), size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'TC, doğum tarihi, ad soyad bilgilerini tam ve eksiksiz '
              'giriniz. Bilgiler kimliğinle aynı olmalı; profilin, kimliğini '
              'turnuva yetkilisine gösterdiğinde onaylanır.',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    ),
    AdminFormSection(
      title: 'Kimlik bilgileri',
      child: AdminFieldGroup(
        children: [
          AdminFieldRow(
            icon: Icons.credit_card_rounded,
            label: 'TC Kimlik No',
            child: TextField(
              controller: _tcCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              onChanged: (_) => setState(() => _error = null),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              decoration: adminInlineInputDecoration(hint: '11 haneli'),
            ),
          ),
          AdminFieldRow(
            icon: Icons.badge_outlined,
            label: 'Ad',
            child: _nameField(_mFirst),
          ),
          AdminFieldRow(
            icon: Icons.badge_outlined,
            label: 'Soyad',
            child: _nameField(_mLast),
          ),
          AdminFieldRow(
            icon: Icons.cake_outlined,
            label: 'Doğum Tarihi',
            child: TextField(
              controller: _mBirth,
              keyboardType: TextInputType.number,
              inputFormatters: [BirthDateInputFormatter()],
              onChanged: (_) => setState(() => _error = null),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              decoration: adminInlineInputDecoration(hint: 'GG-AA-YYYY'),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 10),
    _note(
      Icons.visibility_off_outlined,
      'TC Kimlik Numaranı kimse göremez. Tam doğum tarihini yalnız sen ve '
      'uygulama yöneticisi görür; diğer kullanıcılara yalnız doğum yılın '
      'görünür.',
    ),
    if (_error != null) _errorText(),
    AdminPrimaryButton(
      label: 'DEVAM',
      icon: Icons.arrow_forward_rounded,
      busy: _busy,
      onPressed: _manualContinue,
    ),
    const SizedBox(height: 8),
    Center(
      child: TextButton(
        onPressed: _busy
            ? null
            : () => setState(() {
                _manualForm = false;
                _error = null;
              }),
        style: TextButton.styleFrom(foregroundColor: kAdminAccent),
        child: const Text(
          'Kimliğimi okutmak istiyorum',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    ),
  ];

  Widget _note(IconData icon, String text) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: kVerifiedBlue.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: kVerifiedBlue.withValues(alpha: 0.35)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: kVerifiedBlue, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  List<Widget> _formStep(IdCardData card) {
    final subs = kSubPositionsByMain[_main] ?? const <String>[];
    return [
      _identityCard(card),
      if (_editName)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AdminFormSection(
            title: 'Ad soyad',
            child: AdminFieldGroup(
              children: [
                AdminFieldRow(
                  icon: Icons.badge_outlined,
                  label: 'Ad',
                  child: _nameField(_firstCtrl),
                ),
                AdminFieldRow(
                  icon: Icons.badge_outlined,
                  label: 'Soyad',
                  child: _nameField(_lastCtrl),
                ),
              ],
            ),
          ),
        )
      else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => setState(() => _editName = true),
            style: TextButton.styleFrom(foregroundColor: kAdminAccent),
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Türkçe harfleri düzelt (ı, ğ, ş, ü, ö, ç)'),
          ),
        ),
      const SizedBox(height: 18),
      AdminFormSection(
        title: 'Mevki',
        child: _chips(
          kMainPositions,
          _main,
          (v) => setState(() {
            _main = v;
            final s = kSubPositionsByMain[v] ?? const [];
            _sub = s.length == 1 ? s.first : null;
            _error = null;
          }),
          columns: 4,
        ),
      ),
      if (subs.length > 1)
        AdminFormSection(
          title: 'Alt Mevki · $_main',
          child: _chips(
            subs,
            _sub,
            (v) => setState(() {
              _sub = v;
              _error = null;
            }),
            columns: subs.length,
          ),
        ),
      AdminFormSection(
        title: 'Fiziksel',
        child: AdminFieldGroup(
          children: [
            AdminFieldRow(
              icon: Icons.height_rounded,
              label: 'Boy (cm)',
              child: _numberField(_height, 'ör. 178'),
            ),
            AdminFieldRow(
              icon: Icons.monitor_weight_outlined,
              label: 'Kilo (kg)',
              child: _numberField(_weight, 'ör. 76'),
            ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
        child: Text(
          'Boy ve kilo isteğe bağlıdır. Girersen profilinde herkese '
          'görünür; boş bırakırsan kimseye gösterilmez.',
          style: TextStyle(color: kAdminMuted, fontSize: 12),
        ),
      ),
      AdminFormSection(
        title: 'Kullandığı Ayak',
        child: _chips(
          _feet,
          _foot,
          (v) => setState(() => _foot = v),
          columns: _feet.length,
        ),
      ),
      if (_error != null) _errorText(),
      AdminPrimaryButton(
        label: 'İLERİ',
        icon: Icons.arrow_forward_rounded,
        onPressed: _formOk ? _next : null,
      ),
    ];
  }

  Widget _errorText() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      _error!,
      textAlign: TextAlign.center,
      style: const TextStyle(color: kAdminDanger, fontWeight: FontWeight.w700),
    ),
  );

  Widget _identityCard(IdCardData card) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: kVerifiedBlue.withValues(alpha: 0.45)),
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(
            color: Color(0xFF334155),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person_rounded, color: kAdminMuted, size: 28),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '$_first $_last',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (!_manualMode) ...[
                    const SizedBox(width: 6),
                    const VerifiedBadge(size: 18),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                _manualMode
                    ? 'Kimlik ibrazıyla onaylanacak'
                    : 'Doğum yılı ${card.birthDate.year} · kimlikten geldi',
                style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : _manualMode
              ? () => setState(() {
                  _card = null;
                  _manualMode = false;
                  _manualForm = true;
                })
              : _readCard,
          child: Text(_manualMode ? 'Düzenle' : 'Tekrar oku'),
        ),
      ],
    ),
  );

  Widget _nameField(TextEditingController c) => TextField(
    controller: c,
    enabled: !_busy,
    textCapitalization: TextCapitalization.words,
    onChanged: (_) => setState(() => _error = null),
    style: const TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    ),
    decoration: adminInlineInputDecoration(hint: ''),
  );

  Widget _numberField(TextEditingController c, String hint) => TextField(
    controller: c,
    enabled: !_busy,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(3),
    ],
    onChanged: (_) {
      if (_error != null) setState(() => _error = null);
    },
    style: const TextStyle(
      color: Colors.white,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    ),
    decoration: adminInlineInputDecoration(hint: hint),
  );

  /// Seçim kutucukları; [columns] verilirse eşit genişlikte tek satır.
  Widget _chips(
    List<String> items,
    String? selected,
    ValueChanged<String> onPick, {
    int? columns,
  }) {
    Widget chip(String v) {
      final on = v == selected;
      return Material(
        color: on
            ? kAdminAccent.withValues(alpha: 0.22)
            : const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: on ? kAdminAccent : const Color(0xFF334155),
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _busy ? null : () => onPick(v),
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: EdgeInsets.symmetric(horizontal: columns != null ? 4 : 14),
            alignment: Alignment.center,
            child: Text(
              v,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: on ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    if (columns != null) {
      return Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: chip(items[i])),
          ],
        ],
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final v in items) chip(v)],
    );
  }
}
