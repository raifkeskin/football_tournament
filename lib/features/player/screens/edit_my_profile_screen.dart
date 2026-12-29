import '../../basketball/basketball_gate.dart';
import '../../basketball/services/basketball_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';
import '../self_photo.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/photo_crop_screen.dart';
import '../../../core/widgets/picked_image.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../auth/password_change_popup.dart';
import '../../auth/registration/registration_service.dart';
import '../../auth/widgets/phone_input.dart';
import '../../identity/change_phone_screen.dart';
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../services/player_profile_service.dart';

/// Futbolcunun kendi bilgileri. Değişiklikler turnuva sorumlusu onayına
/// gider; onay bekleyen alanlar kilitlidir. Kaydedilirse true döner.
class EditMyProfileScreen extends StatefulWidget {
  const EditMyProfileScreen({
    super.key,
    required this.player,
    required this.pending,
    required this.service,
  });

  final MyPlayer player;

  /// Bekleyen talepler: içlerindeki alanlar kilitli, bekleyen değer gösterilir.
  final List<ProfileChangeRequest> pending;
  final PlayerProfileService service;

  @override
  State<EditMyProfileScreen> createState() => _EditMyProfileScreenState();
}

class _EditMyProfileScreenState extends State<EditMyProfileScreen> {
  late final _heightController = TextEditingController(
    text: widget.player.height?.toString() ?? '',
  );
  late final _weightController = TextEditingController(
    text: widget.player.weight?.toString() ?? '',
  );
  late String? _mainPosition = widget.player.mainPosition;
  late String? _subPosition = widget.player.subPosition;
  late final String? _birthDate = widget.player.birthDate;
  late final _firstController = TextEditingController(
    text: widget.player.firstName,
  );
  late final _lastController = TextEditingController(
    text: widget.player.lastName,
  );
  XFile? _photo;

  /// Lakap: yalnız futbolcunun kendisi girer (yayın kağıdında görünür).
  final _nickController = TextEditingController();
  String _nickOriginal = '';
  bool _nickLoaded = false;

  static String _cleanNick(String v) =>
      v.trim().replaceAll(RegExp(r'\s+'), ' ');

  bool get _nickChanged =>
      _nickLoaded && _cleanNick(_nickController.text) != _nickOriginal;

  /// Kimliği onaylı mı: onaylıda adda yalnız Türkçe harf düzeltilir
  /// (onaysız); onaysızda ad soyad değişebilir ama onaya gider.
  late bool _verified = IdentityService.cached(widget.player.id) ?? false;
  bool _busy = false;
  String? _error;

  /// Onay bekleyen alan → bekleyen değer.
  late final Map<String, dynamic> _pendingValues = {
    for (final r in widget.pending) ...r.changes,
  };

  bool _locked(String key) => _pendingValues.containsKey(key);

  /// Basketbol turnuvasında kadrodaysa: basketbol mevkisi (ayrı tablo,
  /// onaysız; futbol mevkisi değişmez).
  bool _playsBasket = false;
  String? _basketPos;

  Future<void> _loadBasket() async {
    if (!BasketballGate.on) return;
    try {
      final rows = await Supabase.instance.client
          .from('season_team_players')
          .select('season_id')
          .eq('player_id', widget.player.id)
          .eq('is_active', true);
      var plays = false;
      for (final r in rows) {
        if (await BasketballService.isBasketballSeason('${r['season_id']}')) {
          plays = true;
          break;
        }
      }
      if (!plays || !mounted) return;
      final pos = (await BasketballService.basketPositions([
        widget.player.id,
      ]))[widget.player.id];
      if (!mounted) return;
      setState(() {
        _playsBasket = true;
        _basketPos = pos;
      });
    } catch (_) {}
  }

  Future<void> _pickBasketPos() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in BasketPos.all)
              ListTile(
                leading: Text(
                  p,
                  style: TextStyle(
                    color: kAdminAccent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                title: Text(
                  BasketPos.names[p]!,
                  style: const TextStyle(color: Colors.white),
                ),
                trailing: p == _basketPos
                    ? Icon(Icons.check_rounded, color: kAdminAccent)
                    : null,
                onTap: () => Navigator.pop(c, p),
              ),
          ],
        ),
      ),
    );
    if (v == null || v == _basketPos || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await BasketballService.saveBasketPosition(widget.player.id, v);
      if (mounted) setState(() => _basketPos = v);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Basketbol mevkisi kaydedilemedi.')),
      );
    }
  }

  bool get _positionLocked =>
      _locked(ProfileField.mainPosition) || _locked(ProfileField.subPosition);

  @override
  void initState() {
    super.initState();
    _loadBasket();
    _heightController.addListener(_onEdit);
    _weightController.addListener(_onEdit);
    _firstController.addListener(_onEdit);
    _lastController.addListener(_onEdit);
    _nickController.addListener(_onEdit);
    widget.service.nickname(widget.player.id).then((v) {
      if (!mounted || v == null) return;
      _nickOriginal = v;
      _nickController.text = _nickOriginal;
      setState(() => _nickLoaded = true);
    });
    IdentityService.isVerified(widget.player.id)
        .then((v) {
          if (mounted && v != _verified) setState(() => _verified = v);
        })
        .catchError((_) {});
  }

  void _onEdit() => setState(() => _error = null);

  @override
  void dispose() {
    _heightController.dispose();
    _weightController.dispose();
    _firstController.dispose();
    _lastController.dispose();
    _nickController.dispose();
    super.dispose();
  }

  /// Formdaki değerlerden yalnızca değişenler (fotoğraf hariç).
  Map<String, dynamic> _changedFields() {
    final cur = widget.player.values;
    String? name(TextEditingController c) {
      final v = c.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      return v.isEmpty ? null : v;
    }

    final next = <String, dynamic>{
      ProfileField.firstName: name(_firstController),
      ProfileField.lastName: name(_lastController),
      ProfileField.height: int.tryParse(_heightController.text.trim()),
      ProfileField.weight: int.tryParse(_weightController.text.trim()),
      ProfileField.mainPosition: _mainPosition,
      ProfileField.subPosition: _subPosition,
    };
    return {
      for (final e in next.entries)
        if (!_locked(e.key) && e.value != null && e.value != cur[e.key])
          e.key: e.value,
    };
  }

  int get _changeCount {
    final fields = _changedFields().keys.toSet();
    // Mevki + alt mevki tek değişiklik sayılır.
    if (fields.contains(ProfileField.subPosition)) {
      fields
        ..remove(ProfileField.subPosition)
        ..add(ProfileField.mainPosition);
    }
    return fields.length + (_photo == null ? 0 : 1) + (_nickChanged ? 1 : 0);
  }

  Future<void> _pickPhoto() async {
    // Fotoğraf eklemek kapalıysa: turnuva sorumlusu ekler.
    if (!await SelfPhoto.ensure(context) || !mounted) return;
    final picked = await pickAndCropPortraitPhoto(context);
    _setPhoto(picked);
  }

  /// Seçili ya da yüklü fotoğrafın kadrajını yeniden ayarlar.
  Future<void> _reframePhoto() async {
    if (!await SelfPhoto.ensure(context) || !mounted) return;
    final current = (widget.player.photoUrl ?? '').trim();
    final XFile? picked;
    if (_photo != null) {
      final bytes = await _photo!.readAsBytes();
      if (!mounted) return;
      picked = await cropPortraitPhoto(context, bytes);
    } else {
      picked = await cropPortraitPhotoFromUrl(context, current);
    }
    _setPhoto(picked);
  }

  void _setPhoto(XFile? picked) {
    if (picked == null || !mounted) return;
    setState(() {
      _photo = picked;
      _error = null;
    });
  }

  Future<void> _pickMainPosition() async {
    final v = await showAdminOptionPicker<String>(
      context: context,
      title: 'Mevki',
      items: kMainPositions,
      labelBuilder: (s) => s,
      selected: _mainPosition,
    );
    if (v == null || !mounted || v == _mainPosition) return;
    setState(() {
      _mainPosition = v;
      final subs = kSubPositionsByMain[v] ?? const [];
      // Kalecinin alt mevkisi yok: eskisi boşaltılır.
      _subPosition = subs.isEmpty ? '' : null;
      _error = null;
    });
  }

  Future<void> _pickSubPosition() async {
    final subs = kSubPositionsByMain[_mainPosition] ?? const <String>[];
    final v = await showAdminOptionPicker<String>(
      context: context,
      title: 'Alt Mevki',
      items: subs,
      labelBuilder: (s) => s,
      selected: _subPosition,
    );
    if (v == null || !mounted) return;
    setState(() {
      _subPosition = v;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final changes = _changedFields();
    final nickChanged = _nickChanged;
    if (changes.isEmpty && _photo == null && !nickChanged) {
      setState(() => _error = 'Değişiklik yapmadınız.');
      return;
    }
    // Onaylı profilde adda yalnız Türkçe harfler düzeltilebilir.
    for (final k in [ProfileField.firstName, ProfileField.lastName]) {
      final v = changes[k];
      if (_verified &&
          v is String &&
          trFoldName(v) != trFoldName(widget.player.values[k] ?? '')) {
        setState(
          () => _error =
              'Ad soyadda yalnız Türkçe harfler (ı, ğ, ş, ü, ö, ç) '
              'düzeltilebilir.',
        );
        return;
      }
    }
    if (changes.containsKey(ProfileField.mainPosition) &&
        (kSubPositionsByMain[_mainPosition] ?? const []).isNotEmpty &&
        (_subPosition ?? '').isEmpty) {
      setState(() => _error = 'Alt mevkiyi de seçin.');
      return;
    }
    if (changes.containsKey(ProfileField.mainPosition) &&
        _subPosition != null) {
      changes[ProfileField.subPosition] = _subPosition;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    final session = AppSession.of(context);
    String? uploaded;
    try {
      if (_photo != null) {
        uploaded = await widget.service.uploadPendingPhoto(_photo!);
        changes[ProfileField.photoUrl] = uploaded;
      }
      final pending = changes.isEmpty
          ? false
          : await widget.service.submit(changes);
      if (nickChanged) {
        await widget.service.setMyNickname(_cleanNick(_nickController.text));
      }
      // Yönetim kartı da futbolcu fotoğrafını gösterir.
      if (uploaded != null) session.setPhotoUrl(uploaded);
      // Yerine yenisi geçen eski fotoğraf (kendi klasöründeyse) silinir.
      final old = (widget.player.photoUrl ?? '').trim();
      if (uploaded != null && old.contains('/profile_requests/')) {
        try {
          await widget.service.deletePhoto(old);
        } catch (_) {}
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pending
                ? 'Ad soyad değişikliğin turnuva sorumlusu onayına '
                      'gönderildi; diğer bilgilerin kaydedildi.'
                : 'Bilgilerin güncellendi.',
          ),
        ),
      );
    } catch (e) {
      // Talep açılamadıysa yüklenen fotoğraf boşta kalmasın.
      if (uploaded != null) await widget.service.deletePhoto(uploaded);
      if (!mounted) return;
      setState(() => _error = _readableError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _readableError(Object e) {
    final s = e.toString();
    final m = RegExp(r'message: ([^,]+)').firstMatch(s);
    return (m?.group(1) ?? s).replaceFirst('Exception: ', '');
  }

  /// Telefon: onaylı profil numarasını kimliğini yeniden okutarak
  /// değiştirebilir (kimlik doğrulama açık olanlara).
  Widget _phoneSection() {
    final session = AppSession.of(context).value;
    final phone = normalizePhoneToRaw10(session.phone);
    if (!IdentityAccess.visible(session)) return const SizedBox.shrink();
    return FutureBuilder<bool>(
      future: _verifiedFuture ??= IdentityService.isVerified(widget.player.id),
      initialData: IdentityService.cached(widget.player.id),
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        return AdminFormSection(
          title: 'Telefon',
          child: AdminFieldGroup(
            children: [
              AdminFieldRow(
                icon: Icons.phone_iphone_rounded,
                label: 'Giriş numaram',
                trailing: TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final changed = await ChangePhoneScreen.open(context);
                          if (changed == true && mounted) setState(() {});
                        },
                  child: const Text(
                    'Değiştir',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                child: Text(
                  phone.length == 10 ? formatPhoneRaw10(phone) : '-',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<bool>? _verifiedFuture;

  Widget _lockedTrailing(String key, {String? label}) {
    final v = label ?? ProfileField.display(key, _pendingValues[key]);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock_outline_rounded, color: kAdminAmber, size: 14),
        const SizedBox(width: 4),
        Text(
          'Onayda: $v',
          style: const TextStyle(
            color: kAdminAmber,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _nameRow({
    required String label,
    required String key,
    required TextEditingController controller,
  }) => AdminFieldRow(
    icon: Icons.badge_outlined,
    label: label,
    trailing: _locked(key) ? _lockedTrailing(key) : null,
    child: TextField(
      controller: controller,
      enabled: !_busy && !_locked(key),
      textCapitalization: TextCapitalization.words,
      style: TextStyle(
        color: _locked(key) ? Colors.white54 : Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      decoration: adminInlineInputDecoration(hint: '-'),
    ),
  );

  Widget _numberRow({
    required IconData icon,
    required String label,
    required String key,
    required TextEditingController controller,
  }) {
    final locked = _locked(key);
    return AdminFieldRow(
      icon: icon,
      label: label,
      trailing: locked ? _lockedTrailing(key) : null,
      child: TextField(
        controller: controller,
        enabled: !locked && !_busy,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        style: TextStyle(
          color: locked ? Colors.white54 : Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        decoration: adminInlineInputDecoration(hint: '-'),
      ),
    );
  }

  Widget _photoSection() {
    final locked = _locked(ProfileField.photoUrl);
    final current = (widget.player.photoUrl ?? '').trim();
    final Widget image = _photo != null
        ? CircleAvatar(
            radius: 54,
            backgroundImage: pickedImageProvider(_photo!),
          )
        : current.isNotEmpty
        ? WebSafeImage(url: current, width: 108, height: 108, isCircle: true)
        : const CircleAvatar(
            radius: 54,
            backgroundColor: Color(0xFF334155),
            child: Icon(Icons.person_rounded, color: Colors.white54, size: 52),
          );
    return Column(
      children: [
        SizedBox(
          width: 116,
          height: 116,
          child: Stack(
            children: [
              Container(
                width: 116,
                height: 116,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _photo != null || locked
                        ? kAdminAmber
                        : Colors.white24,
                    width: 2,
                  ),
                ),
                child: ClipOval(child: image),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Material(
                  color: locked ? const Color(0xFF475569) : kAdminAccent,
                  shape: const CircleBorder(
                    side: BorderSide(color: kAdminBg, width: 3),
                  ),
                  child: IconButton(
                    tooltip: locked ? 'Fotoğraf onayda' : 'Fotoğrafı değiştir',
                    onPressed: locked || _busy ? null : _pickPhoto,
                    icon: Icon(
                      locked
                          ? Icons.lock_outline_rounded
                          : Icons.photo_camera_outlined,
                      color: locked ? Colors.white70 : Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!locked && (_photo != null || current.isNotEmpty))
          TextButton.icon(
            onPressed: _busy ? null : _reframePhoto,
            style: TextButton.styleFrom(foregroundColor: kAdminAccent),
            icon: const Icon(Icons.crop_rounded, size: 18),
            label: const Text('Kadrajı düzenle'),
          ),
        if (locked || _photo != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: kAdminAmber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              locked ? 'Yeni fotoğraf onayda' : 'Fotoğraf değişti',
              style: const TextStyle(
                color: kAdminAmber,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        // Kendi fotoğrafı ile turnuva fotoğrafı ayrı (bkz. LeaguePhotos).
        const SizedBox(height: 8),
        const Text(
          'Kendi fotoğrafın. Turnuva fotoğrafını turnuva sorumluları çeker; '
          'turnuva fotoğrafın yoksa bu fotoğraf görünür.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.3),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final positionLocked = _positionLocked;
    // Mevki sekmesi açıksa mevkiler oyuncu kartının Mevki sekmesinden düzenlenir.
    final positionsInTab =
        AppSettings.positionsTabEnabled.value ||
        AppSession.of(context).value.isAdmin;
    final pendingPos = [
      _pendingValues[ProfileField.mainPosition],
      _pendingValues[ProfileField.subPosition],
    ].whereType<String>().join(' · ');
    final subs = kSubPositionsByMain[_mainPosition] ?? const <String>[];
    final count = _changeCount;

    return AdminPageScaffold(
      title: 'Bilgilerim',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _photoSection(),
          const SizedBox(height: 22),
          _phoneSection(),
          // Şifre: telefona gelen kodla değiştirilir (ayar açıkken).
          ValueListenableBuilder<bool>(
            valueListenable: AppSettings.passwordChangeEnabled,
            builder: (context, on, _) => !on
                ? const SizedBox.shrink()
                : AdminFormSection(
                    title: 'Güvenlik',
                    child: AdminFieldGroup(
                      children: [
                        AdminFieldRow(
                          icon: Icons.vpn_key_outlined,
                          label: 'Şifre',
                          onTap: () => showPasswordChangePopup(context),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white54,
                          ),
                          child: const Text(
                            'Şifre değiştir',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          AdminFormSection(
            title: 'Ad Soyad',
            child: AdminFieldGroup(
              children: [
                _nameRow(
                  label: 'Ad',
                  key: ProfileField.firstName,
                  controller: _firstController,
                ),
                _nameRow(
                  label: 'Soyad',
                  key: ProfileField.lastName,
                  controller: _lastController,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              _verified
                  ? 'Kimliğin onaylı: yalnız Türkçe harfler (ı, ğ, ş, ü, ö, '
                        'ç) düzeltilebilir.'
                  : 'Ad soyad değişikliği turnuva sorumlusu onayından sonra '
                        'görünür.',
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ),
          // Okunamadıysa (bağlantı) alan gösterilmez; yanlışlıkla silinmesin.
          if (_nickLoaded) ...[
            AdminFormSection(
              title: 'Lakap',
              child: AdminFieldGroup(
                children: [
                  AdminFieldRow(
                    icon: Icons.record_voice_over_outlined,
                    label: 'Lakabım',
                    child: TextField(
                      controller: _nickController,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      inputFormatters: [LengthLimitingTextInputFormatter(24)],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: adminInlineInputDecoration(hint: 'Yok'),
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                'İsteğe bağlı. Maç yayınında spiker seni bu lakapla '
                'anabilir. Lakabını yalnız sen değiştirebilirsin.',
                style: TextStyle(color: kAdminMuted, fontSize: 12),
              ),
            ),
          ],
          AdminFormSection(
            title: 'Fiziksel',
            child: AdminFieldGroup(
              children: [
                _numberRow(
                  icon: Icons.height_rounded,
                  label: 'Boy (cm)',
                  key: ProfileField.height,
                  controller: _heightController,
                ),
                _numberRow(
                  icon: Icons.monitor_weight_outlined,
                  label: 'Kilo (kg)',
                  key: ProfileField.weight,
                  controller: _weightController,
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
          if (_playsBasket)
            AdminFormSection(
              title: 'Basketbol',
              child: AdminFieldGroup(
                children: [
                  AdminSelectRow(
                    icon: Icons.sports_basketball_rounded,
                    label: 'Basketbol Mevkisi',
                    value: _basketPos == null
                        ? null
                        : '$_basketPos · ${BasketPos.names[_basketPos]}',
                    placeholder: 'Seçin',
                    onTap: _busy ? null : _pickBasketPos,
                  ),
                ],
              ),
            ),
          AdminFormSection(
            title: 'Futbol ve Kişisel',
            child: AdminFieldGroup(
              children: [
                if (!positionsInTab && positionLocked)
                  AdminFieldRow(
                    icon: Icons.sports_soccer_rounded,
                    label: 'Mevki',
                    trailing: _lockedTrailing(
                      ProfileField.mainPosition,
                      label: pendingPos,
                    ),
                    child: Text(
                      _mainPosition ?? '-',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                else if (!positionsInTab)
                  AdminSelectRow(
                    icon: Icons.sports_soccer_rounded,
                    label: 'Mevki',
                    value: _mainPosition,
                    placeholder: 'Seçin',
                    onTap: _busy ? null : _pickMainPosition,
                  ),
                if (!positionsInTab && !positionLocked && subs.length > 1)
                  AdminSelectRow(
                    icon: Icons.tune_rounded,
                    label: 'Alt Mevki',
                    value: _subPosition,
                    placeholder: 'Seçin',
                    onTap: _busy ? null : _pickSubPosition,
                  ),
                // Doğum tarihi uygulamadan değiştirilemez (kimlikten gelir).
                AdminFieldRow(
                  icon: Icons.cake_outlined,
                  label: 'Doğum Tarihi',
                  trailing: const Icon(
                    Icons.lock_outline_rounded,
                    color: Colors.white38,
                    size: 15,
                  ),
                  child: Text(
                    ProfileField.display(ProfileField.birthDate, _birthDate),
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kAdminAmber.withValues(alpha: 0.08),
              border: Border.all(color: kAdminAmber.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: kAdminAmber,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _pendingValues.isEmpty
                        ? 'Kaydettiğin bilgiler profilinde hemen görünür. '
                              'Fotoğraf, boy ve kilo isteğe bağlı; istemezsen '
                              'boş bırakabilirsin.'
                        : 'Kilitli alanlar için daha önce gönderdiğin talep '
                              'onay bekliyor; talep sonuçlanana ya da sen geri '
                              'çekene kadar değiştirilemez.',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kAdminDanger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 22),
          AdminPrimaryButton(
            label: count == 0 ? 'KAYDET' : 'KAYDET ($count DEĞİŞİKLİK)',
            busy: _busy,
            onPressed: count == 0 ? null : _submit,
          ),
          const SizedBox(height: 10),
          AdminSecondaryButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
