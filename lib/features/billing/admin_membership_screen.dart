import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_settings.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../auth/widgets/phone_input.dart';
import 'iap_gate.dart';
import 'iap_service.dart';
import 'premium_gate.dart';

/// Üyelik Yönetimi (yalnız admin): turnuva ödemesi ve premium üyelik
/// Aktif/Pasif, premium'a bağlı özellikler, deneme listesi, mağaza hazırlığı.
///
/// Pasifken her şey bugünkü gibi: kimseye ödeme çıkmaz, özellikler herkese
/// açık; admin ve deneme listesi ödeme ekranlarını yine görür (IapGate;
/// sunucuda iap-verify aynı kuralı uygular). Aktifken maç başı ücreti
/// girilmiş sezonlarda Sezon Ücreti, seçili özelliklerde Premium ekranı
/// açılır. Hazırlık (mağaza ürünleri + doğrulama sunucusu) tamam değilken
/// anahtar açılmaz. Eski sürümlerde ödeme kodu yok; onlar etkilenmez.
class AdminMembershipScreen extends StatefulWidget {
  const AdminMembershipScreen({super.key});

  @override
  State<AdminMembershipScreen> createState() => _AdminMembershipScreenState();
}

class _PreviewUser {
  const _PreviewUser(this.uid, this.name, this.phone);

  final String uid;
  final String name;
  final String? phone;
}

/// Doğrulama sunucusu (iap-verify) durumu.
enum _Server { checking, ok, missing, unknown }

class _AdminMembershipScreenState extends State<AdminMembershipScreen> {
  static SupabaseClient get _sb => Supabase.instance.client;

  static const _features = [
    PremiumFeature.goalVideos,
    PremiumFeature.keyMoments,
    PremiumFeature.posters,
    PremiumFeature.goalVideoShare,
    PremiumFeature.detailedStats,
  ];
  static const _featureIcons = <String, IconData>{
    PremiumFeature.goalVideos: Icons.play_circle_outline_rounded,
    PremiumFeature.keyMoments: Icons.sports_handball_rounded,
    PremiumFeature.posters: Icons.image_rounded,
    PremiumFeature.goalVideoShare: Icons.movie_rounded,
    PremiumFeature.detailedStats: Icons.query_stats_rounded,
  };

  /// Kodda henüz bağlandığı ekran olmayan özellik (seçilemez).
  static const _notWired = {PremiumFeature.detailedStats};

  bool _savingTournament = false;
  bool _savingPremium = false;
  final Set<String> _savingFeatures = {};

  List<_PreviewUser>? _preview; // null = yükleniyor
  bool _previewBusy = false;

  bool _checking = true;
  int _packs = 0; // bu cihazın mağazasında bulunan maç paketi
  int _premiumProducts = 0;
  _Server _server = _Server.checking;

  @override
  void initState() {
    super.initState();
    _loadPreview();
    _checkReady();
  }

  String _err(Object e) =>
      e is PostgrestException ? e.message : friendlyErrorText(e);

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  // ───────────── Hazırlık ─────────────

  Future<void> _checkReady() async {
    setState(() {
      _checking = true;
      _server = _Server.checking;
    });
    var packs = 0;
    var premium = 0;
    if (IapGate.supported) {
      try {
        packs = await IapService.instance.sampleCount();
      } catch (_) {}
      try {
        premium = (await IapService.instance.premiumProducts()).length;
      } catch (_) {}
    }
    var server = _Server.unknown;
    try {
      // Boş istek: sunucu yüklüyse 400 (eksik bilgi) döner, yüklenmemişse 404.
      await _sb.functions.invoke('iap-verify', body: const <String, dynamic>{});
      server = _Server.ok;
    } on FunctionException catch (e) {
      server = switch (e.status) {
        404 => _Server.missing,
        400 || 401 || 403 || 405 => _Server.ok,
        _ => _Server.unknown,
      };
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _packs = packs;
      _premiumProducts = premium;
      _server = server;
      _checking = false;
    });
  }

  /// Açmaya engel eksikler (boşsa hazır).
  List<String> _missing({required bool premium}) => [
    if (!IapGate.supported)
      'Mağaza kontrolü yalnız telefondaki uygulamada (Android / iPhone) '
          'yapılır; açmak için uygulamadan gir.'
    else if ((premium ? _premiumProducts : _packs) == 0)
      premium
          ? 'Mağazada premium abonelik ürünü bulunamadı.'
          : 'Mağazada maç paketi ürünü bulunamadı.',
    if (_server == _Server.missing) 'Ödeme doğrulama sunucusu yüklenmemiş.',
    if (_server == _Server.unknown) 'Ödeme doğrulama sunucusuna ulaşılamadı.',
  ];

  /// Açmadan önce: hazırlık eksikse uyarır (açılmaz), hazırsa onay sorar.
  Future<bool> _confirmOpen({required bool premium}) async {
    if (_checking) {
      _snack('Hazırlık kontrol ediliyor; birazdan tekrar dene.');
      return false;
    }
    final missing = _missing(premium: premium);
    if (missing.isNotEmpty) {
      await showAdminInfoDialog(
        context: context,
        title: 'Henüz Hazır Değil',
        message:
            '${missing.join('\n')}\n\nMağaza hesabı açılıp ürünler '
            'tanımlanınca açılabilir.',
        icon: Icons.info_outline_rounded,
        iconColor: kAdminAccent,
      );
      return false;
    }
    if (!mounted) return false;
    return showAdminConfirmDialog(
      context: context,
      title: premium ? 'Premium Açılsın Mı?' : 'Turnuva Ödemesi Açılsın Mı?',
      message: premium
          ? 'Premium\'a bağlı özelliğe basan, premium olmayan herkese '
                'Premium ekranı açılır.'
          : 'Maç başı ücret girilmiş sezonların sahiplerine Sezon Ücreti '
                'ödemesi çıkar.',
      confirmLabel: 'AÇ',
      cancelLabel: 'VAZGEÇ',
      destructive: false,
      icon: Icons.toggle_on_rounded,
    );
  }

  // ───────────── Anahtarlar ─────────────

  Future<void> _setTournament(bool on) async {
    if (on && !await _confirmOpen(premium: false)) return;
    if (!mounted) return;
    setState(() => _savingTournament = true);
    try {
      await AppSettings.setIapTournamentEnabled(on);
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: ${_err(e)}');
    } finally {
      if (mounted) setState(() => _savingTournament = false);
    }
  }

  Future<void> _setPremium(bool on) async {
    if (on && !await _confirmOpen(premium: true)) return;
    if (!mounted) return;
    setState(() => _savingPremium = true);
    try {
      await AppSettings.setIapPremiumEnabled(on);
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: ${_err(e)}');
    } finally {
      if (mounted) setState(() => _savingPremium = false);
    }
  }

  Future<void> _setFeature(String f, bool on) async {
    if (on && AppSettings.iapPremiumEnabled.value) {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'Premium\'a Bağlansın Mı?',
        message:
            '"${PremiumFeature.labels[f] ?? f}" premium olmayan herkese '
            'kilitlenir.',
        confirmLabel: 'BAĞLA',
        cancelLabel: 'VAZGEÇ',
        destructive: false,
        icon: Icons.workspace_premium_rounded,
      );
      if (!ok || !mounted) return;
    }
    final next = {...AppSettings.iapPremiumFeatures.value};
    on ? next.add(f) : next.remove(f);
    setState(() => _savingFeatures.add(f));
    try {
      await AppSettings.setIapPremiumFeatures(next);
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: ${_err(e)}');
    } finally {
      if (mounted) setState(() => _savingFeatures.remove(f));
    }
  }

  // ───────────── Deneme listesi ─────────────

  void _applyPreview(dynamic rows) {
    final list = <_PreviewUser>[
      if (rows is List)
        for (final r in rows)
          if (r is Map)
            _PreviewUser(
              '${r['user_id']}',
              '${r['full_name'] ?? ''}'.trim(),
              r['phone_masked'] as String?,
            ),
    ];
    AppSettings.setIapPreviewUsersLocal(list.map((e) => e.uid));
    if (mounted) setState(() => _preview = list);
  }

  Future<void> _loadPreview() async {
    try {
      _applyPreview(await _sb.rpc('admin_iap_preview_list'));
    } catch (_) {
      if (mounted) setState(() => _preview = const []);
    }
  }

  Future<void> _addPreview() async {
    final phone = await showAdminTextInputDialog(
      context: context,
      title: 'Deneme Listesine Ekle',
      subtitle: 'Kayıtlı hesabın telefon numarası',
      icon: Icons.person_add_alt_1_rounded,
      label: 'Telefon',
      fieldIcon: Icons.phone_rounded,
      hint: '(5XX) XXX XX XX',
      prefixText: '0 ',
      keyboardType: TextInputType.phone,
      inputFormatters: [PhoneMaskFormatter()],
      confirmLabel: 'EKLE',
      validator: (v) {
        final raw = normalizePhoneToRaw10(v);
        return raw.length == 10 && raw.startsWith('5')
            ? null
            : 'Geçerli bir telefon numarası girin.';
      },
    );
    if (phone == null || !mounted) return;
    setState(() => _previewBusy = true);
    try {
      _applyPreview(
        await _sb.rpc(
          'admin_iap_preview_add',
          params: {'p_phone': normalizePhoneToRaw10(phone)},
        ),
      );
      if (mounted) _snack('Deneme listesine eklendi.');
    } catch (e) {
      if (mounted) _snack(_err(e));
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  Future<void> _removePreview(_PreviewUser u) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Listeden Çıkar',
      message: '${u.name} deneme listesinden çıkarılsın mı?',
      confirmLabel: 'ÇIKAR',
      cancelLabel: 'VAZGEÇ',
      icon: Icons.person_remove_alt_1_rounded,
    );
    if (!ok || !mounted) return;
    setState(() => _previewBusy = true);
    try {
      _applyPreview(
        await _sb.rpc('admin_iap_preview_remove', params: {'p_uid': u.uid}),
      );
    } catch (e) {
      if (mounted) _snack(_err(e));
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  // ───────────── Görünüm ─────────────

  static const _spinner = SizedBox(
    width: 20,
    height: 20,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(
      text,
      style: const TextStyle(color: kAdminMuted, fontSize: 12, height: 1.4),
    ),
  );

  Widget _value(String text, {bool on = true, Color? color}) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? (on ? Colors.white : kAdminMuted),
      fontSize: 14,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _statusRow({
    required IconData icon,
    required bool on,
    required bool saving,
    required ValueChanged<bool> onChanged,
  }) => AdminFieldRow(
    icon: icon,
    label: 'Durum',
    onTap: saving ? null : () => onChanged(!on),
    trailing: saving
        ? _spinner
        : Switch.adaptive(
            value: on,
            activeTrackColor: kAdminAccent,
            onChanged: onChanged,
          ),
    child: _value(on ? 'Aktif' : 'Pasif', on: on),
  );

  Widget _featureRow(String f, bool on) {
    final wired = !_notWired.contains(f);
    final saving = _savingFeatures.contains(f);
    return AdminFieldRow(
      icon: _featureIcons[f] ?? Icons.star_rounded,
      label: PremiumFeature.labels[f] ?? f,
      enabled: wired,
      onTap: !wired || saving ? null : () => _setFeature(f, !on),
      trailing: saving
          ? _spinner
          : Switch.adaptive(
              value: wired && on,
              activeTrackColor: kAdminAccent,
              onChanged: wired ? (v) => _setFeature(f, v) : null,
            ),
      child: _value(
        !wired
            ? 'Bağlı ekran henüz yok'
            : on
            ? 'Premium'
            : 'Herkese açık',
        on: wired && on,
      ),
    );
  }

  Widget _readyRow(IconData icon, String label, int found, int total) {
    final Widget trailing;
    final String text;
    if (_checking) {
      trailing = _spinner;
      text = 'Kontrol ediliyor';
    } else if (!IapGate.supported) {
      trailing = const Icon(Icons.help_outline_rounded, color: kAdminMuted);
      text = 'Bu cihazda kontrol edilemez';
    } else if (found > 0) {
      trailing = Icon(Icons.check_circle_rounded, color: kAdminAccent);
      text = '$found / $total ürün bulundu';
    } else {
      trailing = const Icon(Icons.cancel_rounded, color: kAdminDanger);
      text = 'Bulunamadı';
    }
    return AdminFieldRow(
      icon: icon,
      label: label,
      trailing: trailing,
      child: _value(text, on: found > 0),
    );
  }

  Widget _serverRow() {
    final (Widget trailing, String text) = switch (_server) {
      _Server.checking => (_spinner, 'Kontrol ediliyor'),
      _Server.ok => (
        Icon(Icons.check_circle_rounded, color: kAdminAccent),
        'Yüklü',
      ),
      _Server.missing => (
        const Icon(Icons.cancel_rounded, color: kAdminDanger),
        'Yüklenmemiş',
      ),
      _Server.unknown => (
        const Icon(Icons.help_outline_rounded, color: kAdminMuted),
        'Ulaşılamadı',
      ),
    };
    return AdminFieldRow(
      icon: Icons.verified_rounded,
      label: 'Ödeme doğrulama sunucusu',
      trailing: trailing,
      child: _value(text, on: _server == _Server.ok),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Üyelik Yönetimi',
      body: ListenableBuilder(
        listenable: Listenable.merge([
          AppSettings.iapTournamentEnabled,
          AppSettings.iapPremiumEnabled,
          AppSettings.iapPremiumFeatures,
        ]),
        builder: (context, _) {
          final tOn = AppSettings.iapTournamentEnabled.value;
          final pOn = AppSettings.iapPremiumEnabled.value;
          final features = AppSettings.iapPremiumFeatures.value;
          final preview = _preview;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              AdminFormSection(
                title: 'Turnuva ödemesi',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminFieldGroup(
                      children: [
                        _statusRow(
                          icon: Icons.emoji_events_rounded,
                          on: tOn,
                          saving: _savingTournament,
                          onChanged: _setTournament,
                        ),
                      ],
                    ),
                    _note(
                      tOn
                          ? 'Aktif: maç başı ücret girilmiş sezonlarda sahibine '
                                'Sezon Ücreti ödemesi çıkar. Ücret girilmemiş '
                                'sezonlar ücretsiz kalır.'
                          : 'Pasif: bugünkü gibi, kimseye ödeme çıkmaz. Sezon '
                                'Ücreti ekranını admin ve deneme listesi görür.',
                    ),
                    _note(
                      'Maç başı ücret, sezon formunun Genel sekmesinden '
                      'girilir (yalnız admin).',
                    ),
                  ],
                ),
              ),
              AdminFormSection(
                title: 'Premium üyelik',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminFieldGroup(
                      children: [
                        _statusRow(
                          icon: Icons.workspace_premium_rounded,
                          on: pOn,
                          saving: _savingPremium,
                          onChanged: _setPremium,
                        ),
                        for (final f in _features)
                          _featureRow(f, features.contains(f)),
                      ],
                    ),
                    _note(
                      pOn
                          ? 'Aktif: premium\'a bağlı özelliğe basan, premium '
                                'olmayan kullanıcıya Premium ekranı açılır. '
                                'Web\'de satın alma yok; uygulamadan alınan '
                                'premium web\'de de geçerli.'
                          : 'Pasif: bugünkü gibi, tüm özellikler herkese açık. '
                                'Seçili özellikler yalnız deneme listesine '
                                'kilitli görünür. Admin hiç kilitlenmez.',
                    ),
                  ],
                ),
              ),
              AdminFormSection(
                title: 'Deneme listesi',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminFieldGroup(
                      children: [
                        if (preview == null)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: _spinner),
                          )
                        else
                          for (final u in preview)
                            AdminFieldRow(
                              icon: Icons.person_rounded,
                              label: u.phone ?? 'Telefonsuz hesap',
                              trailing: IconButton(
                                tooltip: 'Çıkar',
                                onPressed: _previewBusy
                                    ? null
                                    : () => _removePreview(u),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: kAdminMuted,
                                ),
                              ),
                              child: _value(u.name),
                            ),
                        AdminFieldRow(
                          icon: Icons.person_add_alt_1_rounded,
                          label: 'Telefon numarasıyla',
                          onTap: _previewBusy ? null : _addPreview,
                          trailing: _previewBusy
                              ? _spinner
                              : const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Colors.white24,
                                ),
                          child: _value('Kişi Ekle', color: kAdminAccent),
                        ),
                      ],
                    ),
                    _note(
                      'Listedekiler anahtarlar pasifken de ödeme ekranlarını '
                      'görür ve premium kilitlerini yaşar; denemek için kendi '
                      'admin olmayan hesabını ekle. Apple incelemesinde demo '
                      'hesap da burada olmalı.',
                    ),
                  ],
                ),
              ),
              AdminFormSection(
                title: 'Hazırlık',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminFieldGroup(
                      children: [
                        _readyRow(
                          Icons.storefront_rounded,
                          'Mağaza · ödeme parçaları',
                          _packs,
                          IapService.sampleParts.length,
                        ),
                        _readyRow(
                          Icons.storefront_rounded,
                          'Mağaza · premium abonelik',
                          _premiumProducts,
                          AppSettings.iapPremiumProducts.value.length,
                        ),
                        _serverRow(),
                        AdminFieldRow(
                          icon: Icons.refresh_rounded,
                          label: 'Hazırlık',
                          onTap: _checking ? null : _checkReady,
                          child: _value(
                            'Yeniden Kontrol Et',
                            color: kAdminAccent,
                          ),
                        ),
                      ],
                    ),
                    _note(
                      'Mağaza hesabı açılıp ürünler tanımlanınca ve doğrulama '
                      'sunucusu yüklenince burada ✓ görünür. Hazırlık tamam '
                      'değilken anahtarlar açılmaz.',
                    ),
                    _note(
                      'Eski sürümlerde ödeme yok; anahtar açık olsa da orada '
                      'her şey ücretsiz kalır.',
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
