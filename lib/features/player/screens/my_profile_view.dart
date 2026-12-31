import '../../../core/services/league_photos.dart';
import 'package:football_tournament/core/utils/season_label.dart';
import '../../identity/id_card_reader.dart';
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../../identity/identity_verify_screen.dart';
import '../../identity/verified_badge.dart';
import '../self_photo.dart';
import '../../home/widgets/profile_extra_links.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/push/push_card.dart';

import '../../notifications/notification_settings_screen.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/services/app_session.dart';
import '../../../core/widgets/photo_crop_screen.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../auth/biometric_login.dart';
import '../../auth/widgets/phone_input.dart';
import '../../home/screens/home_screen.dart';
import '../../match/models/match.dart';
import '../../match/screens/match_details_screen.dart';
import '../../team/screens/team_squad_screen.dart';
import '../consent/consent_screen.dart';
import '../consent/consent_service.dart';
import '../services/player_profile_service.dart';
import '../widgets/player_card.dart';
import 'edit_my_profile_screen.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

Color get _surface => AppStyle.c(0xFF1E293B);
const _months = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

/// Ör. "22 Eylül 2026".
String _dayLabel(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String _dateTime(DateTime? d) {
  if (d == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
}

BoxDecoration _card({Color? border}) => BoxDecoration(
  color: _surface.withValues(alpha: 0.92),
  borderRadius: AppStyle.r(20),
  border: Border.all(color: border ?? Colors.white.withValues(alpha: 0.08)),
);

/// Giriş yapmış futbolcunun profili: takım seçici, oyuncu kartı, bekleyen
/// profil talebi, sıradaki maç, takımın maçları ve geçmiş talepler.
class MyProfileView extends StatefulWidget {
  const MyProfileView({
    super.key,
    required this.playerId,
    required this.displayName,
    required this.phone,
    this.roleLabels = const [],
    this.onSignOut,
  });

  /// Sayfanın en altındaki "Çıkış yap / Hesabı sil" bağlantısı (yönetim
  /// panelinde çıkış bantta olduğundan verilmez).
  final VoidCallback? onSignOut;

  /// Kartta adın altında gösterilen roller (ör. Futbolcu, Takım Sorumlusu).
  final List<String> roleLabels;

  /// Hesaba bağlı oyuncu kaydı; yoksa "eşleşmedi" görünümü açılır.
  final String? playerId;
  final String? displayName;
  final String phone;

  @override
  State<MyProfileView> createState() => _MyProfileViewState();
}

class _MyProfileViewState extends State<MyProfileView> {
  final _service = PlayerProfileService();
  final _consentService = ConsentService();

  bool _loading = true;
  String? _error;
  MyPlayer? _player;
  List<MyTeam> _teams = const [];
  List<ProfileChangeRequest> _requests = const [];
  MyConsents? _consents;

  /// İzin verilmediği için gizli bekleyen kendi fotoğrafı.
  String? _heldPhoto;

  /// Profil fotoğrafı yükleniyor (karttaki fotoğrafın üstünde çark).
  bool _photoBusy = false;

  /// Profilde gösterilen sezon yılı (null: en yeni).
  int? _year;
  bool _showPlayed = false;

  /// Takım listesi 4'ten uzunsa ilk 3'ü görünür; "Tüm takımlar" açar.
  bool _allTeams = false;
  final _matches = <String, Future<List<TeamMatch>>>{};
  final _stats = <String, Future<MySeasonStats>>{};

  @override
  void initState() {
    super.initState();
    _load();
    _loadBio();
  }

  /// Parmak izi / yüz tanıma ile giriş: cihazda yoksa düğme görünmez.
  String? _bioLabel;
  bool _bioOn = false;

  Future<void> _loadBio() async {
    // Numarasız (e-postayla giren) hesapta giriş bilgisi saklanamaz.
    if (normalizePhoneToRaw10(widget.phone).length != 10) return;
    if (!await BiometricLogin.available()) return;
    final label = await BiometricLogin.label();
    final saved = await BiometricLogin.savedPhone();
    if (!mounted) return;
    setState(() {
      _bioLabel = label;
      _bioOn = saved != null && saved == normalizePhoneToRaw10(widget.phone);
    });
  }

  Future<void> _toggleBio() async {
    final label = _bioLabel;
    if (label == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_bioOn) {
      final yes = await showAdminConfirmDialog(
        context: context,
        title: '$label ile Giriş',
        message:
            'Kapatılsın mı? Bu telefonda saklanan bilgiler silinir; girişte '
            'şifre yazarsın.',
        confirmLabel: 'KAPAT',
        destructive: true,
      );
      if (!yes) return;
      await BiometricLogin.clear();
      if (mounted) setState(() => _bioOn = false);
      return;
    }
    final raw = normalizePhoneToRaw10(widget.phone);
    if (raw.length != 10) return;
    final session = AppSession.of(context);
    final password = await showAdminTextInputDialog(
      context: context,
      title: '$label ile Giriş',
      icon: label == 'Parmak izi'
          ? Icons.fingerprint_rounded
          : Icons.face_rounded,
      subtitle:
          'Açmak için şifreni bir kez gir. Şifren yalnız bu telefonda, '
          'şifreli olarak saklanır.',
      label: 'Şifre',
      fieldIcon: Icons.lock_outline_rounded,
      obscureText: true,
      confirmLabel: 'DEVAM',
      validator: (v) => v.isEmpty ? 'Şifreni yaz.' : null,
    );
    if (password == null || !mounted) return;
    if (!await session.checkPassword(raw, password)) {
      messenger.showSnackBar(const SnackBar(content: Text('Şifre hatalı.')));
      return;
    }
    if (!await BiometricLogin.authenticate('$label ile girişi aç')) return;
    await BiometricLogin.save(raw, password);
    if (!mounted) return;
    setState(() => _bioOn = true);
    messenger.showSnackBar(SnackBar(content: Text('$label ile giriş açıldı.')));
  }

  @override
  void didUpdateWidget(MyProfileView old) {
    super.didUpdateWidget(old);
    if (old.playerId != widget.playerId) _load();
  }

  Future<void> _load() async {
    final id = widget.playerId;
    if (id == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.loadPlayer(id),
        _service.loadTeams(id),
        _service.listRequests(onlyPending: false, playerId: id),
        _consentService
            .loadMine(id)
            .then<MyConsents?>((c) => c)
            .catchError((_) => null),
        _service.heldPhoto().catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _player = results[0] as MyPlayer?;
        _teams = results[1] as List<MyTeam>;
        _requests = results[2] as List<ProfileChangeRequest>;
        _consents = results[3] as MyConsents?;
        _heldPhoto = results[4] as String?;
        if (!_years.contains(_year)) _year = null;
        _matches.clear();
        _stats.clear();
        _yearMatchFutures.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Profil yüklenemedi.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Yalnızca taleplerin yenilenmesi (geri çekme / yeni talep sonrası).
  Future<void> _reloadRequests() async {
    final id = widget.playerId;
    if (id == null) return;
    try {
      final r = await _service.listRequests(onlyPending: false, playerId: id);
      if (mounted) setState(() => _requests = r);
    } catch (_) {}
  }

  /// Oyuncunun takımlarının sezon yılları (yeniden eskiye).
  List<int> get _years {
    final ys = {for (final t in _teams) ?t.year}.toList()
      ..sort((a, b) => b.compareTo(a));
    return ys;
  }

  int? get _shownYear => _year ?? _years.firstOrNull;

  /// Seçili sezondaki takımlar (yılı bilinmeyen sezonlar en yeni sezonda).
  List<MyTeam> get _yearTeams {
    final y = _shownYear;
    if (y == null) return _teams;
    final newest = _years.firstOrNull;
    return [
      for (final t in _teams)
        if (t.year == y || (t.year == null && y == newest)) t,
    ];
  }

  Future<MySeasonStats> _statsOf(MyTeam t) => _stats.putIfAbsent(
    t.key,
    () => _service.loadStats(widget.playerId!, t.seasonId, teamId: t.teamId),
  );

  /// Seçili sezondaki tüm takımların maçları; her maç hangi takımla.
  Future<List<({MyTeam team, TeamMatch match})>> _yearMatches(
    List<MyTeam> teams,
  ) async {
    final lists = await Future.wait([
      for (final t in teams)
        _matches.putIfAbsent(t.key, () => _service.loadTeamMatches(t)),
    ]);
    return [
      for (var i = 0; i < teams.length; i++)
        for (final m in lists[i]) (team: teams[i], match: m),
    ];
  }

  final _yearMatchFutures =
      <String, Future<List<({MyTeam team, TeamMatch match})>>>{};

  List<ProfileChangeRequest> get _pending =>
      _requests.where((r) => r.status == ProfileChangeStatus.pending).toList();

  Future<void> _openEdit() async {
    final p = _player;
    if (p == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'EditMyProfileScreen'),
        builder: (_) => EditMyProfileScreen(
          player: p,
          pending: _pending,
          service: _service,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    _reloadRequests();
    await _refreshPhoto();
    await _askPhotoConsent();
  }

  /// Yeni fotoğraf izin olmadan kimseye görünmez: izne yönlendir.
  Future<void> _askPhotoConsent() async {
    if (!mounted || _heldPhoto == null) return;
    final go = await showAdminConfirmDialog(
      context: context,
      title: 'Fotoğraf İzni',
      message:
          'Fotoğraf yayın iznin olmadığı için fotoğrafın kimseye '
          'görünmeyecek, yalnız sen görürsün. İzinlerim\'den '
          'fotoğraf iznini verirsen herkese görünür.',
      confirmLabel: 'İZİN VER',
      cancelLabel: 'Şimdi değil',
      icon: Icons.photo_camera_front_outlined,
    );
    if (go && mounted) await _openConsents();
  }

  /// Karttaki fotoğrafa dokununca: fotoğrafı değiştir / kadrajı düzenle.
  Future<void> _photoMenu(String current) async {
    if (_photoBusy) return;
    // Fotoğraf eklemek kapalıysa: turnuva sorumlusu ekler (ya da anahtar
    // açıksa kendi turnuva fotoğrafını kılavuzlu kamerayla çeker).
    if (!await SelfPhoto.ensure(context, onSaved: _refreshPhoto) || !mounted) {
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppStyle.rad(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.photo_camera_outlined, color: kAdminAccent),
                title: Text(
                  current.isEmpty ? 'Fotoğraf ekle' : 'Fotoğrafı değiştir',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => Navigator.pop(ctx, 'pick'),
              ),
              if (current.isNotEmpty)
                ListTile(
                  leading: Icon(Icons.crop_rounded, color: kAdminAccent),
                  title: const Text(
                    'Kadrajı düzenle',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, 'crop'),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final picked = choice == 'crop'
        ? await cropPortraitPhotoFromUrl(context, current)
        : await pickAndCropPortraitPhoto(context);
    if (picked == null || !mounted) return;
    await _savePhoto(picked);
  }

  /// Bilgilerim'deki gibi: yükle, kaydet, yerine geçen eskiyi sil.
  Future<void> _savePhoto(XFile file) async {
    final session = AppSession.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final old = (_player?.photoUrl ?? '').trim();
    setState(() => _photoBusy = true);
    String? uploaded;
    try {
      uploaded = await _service.uploadPendingPhoto(file);
      await _service.submit({ProfileField.photoUrl: uploaded});
      // Yönetim kartı da futbolcu fotoğrafını gösterir.
      session.setPhotoUrl(uploaded);
      if (old.contains('/profile_requests/')) {
        try {
          await _service.deletePhoto(old);
        } catch (_) {}
      }
      await _refreshPhoto();
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğrafın güncellendi.')),
      );
    } catch (_) {
      // Kaydedilemediyse yüklenen fotoğraf boşta kalmasın.
      if (uploaded != null) {
        try {
          await _service.deletePhoto(uploaded);
        } catch (_) {}
      }
      messenger.showSnackBar(
        const SnackBar(content: Text('Fotoğraf kaydedilemedi.')),
      );
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
    await _askPhotoConsent();
  }

  Future<void> _withdraw(ProfileChangeRequest r) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Talebi Geri Çek',
      message:
          '${r.fieldLabels.join(', ')} değişikliği geri çekilecek. '
          'Profilin olduğu gibi kalır.',
      confirmLabel: 'GERİ ÇEK',
      icon: Icons.undo_rounded,
    );
    if (!ok) return;
    try {
      await _service.withdraw(r.id);
      await _reloadRequests();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Talep geri çekilemedi.')));
    }
  }

  // --- Görünüm ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (widget.playerId == null) {
      return _UnmatchedView(name: widget.displayName, phone: widget.phone);
    }
    if (_loading && _player == null) {
      return Center(child: CircularProgressIndicator(color: kAdminAccent));
    }
    final player = _player;
    if (player == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _error ?? 'Oyuncu kaydı bulunamadı.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 16),
          AdminPrimaryButton(label: 'TEKRAR DENE', onPressed: _load),
        ],
      );
    }

    final teams = _yearTeams;
    final history = _requests
        .where((r) => r.status != ProfileChangeStatus.pending)
        .toList();

    return RefreshIndicator(
      color: kAdminAccent,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _playerCard(player, teams),
          for (final r in _pending) ...[
            const SizedBox(height: 14),
            _pendingCard(r),
          ],
          const SizedBox(height: 14),
          if (teams.isEmpty)
            _infoCard(
              Icons.groups_outlined,
              'Henüz aktif bir takım kadrosunda değilsin. Kadroya '
              'eklendiğinde takımının maçları burada görünecek.',
            )
          else
            _matchesSection(teams),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 18),
            _historyButton(history),
          ],
          // Yeni menü: Sorun Bildir ve Turnuva Kodu Gir burada.
          const ProfileExtraLinks(padding: EdgeInsets.only(top: 18)),
          if (widget.onSignOut != null) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: widget.onSignOut,
              style: OutlinedButton.styleFrom(
                foregroundColor: kAdminDanger,
                side: BorderSide(color: kAdminDanger.withValues(alpha: 0.6)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
              ),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text(
                'ÇIKIŞ YAP / HESABI SİL',
                style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      text,
      style: TextStyle(
        color: kAdminAccent,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _teamLogo(String? url, String? color, double size) {
    final u = (url ?? '').trim();
    if (u.isNotEmpty) {
      return WebSafeImage(
        url: u,
        width: size,
        height: size,
        fit: BoxFit.contain,
        fallbackIconSize: size * 0.7,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: parseHexColor(color) ?? AppStyle.c(0xFF334155),
      ),
      child: Icon(
        Icons.shield_outlined,
        size: size * 0.55,
        color: Colors.white,
      ),
    );
  }

  /// Oyuncu kartı: kimlik, seçili sezonun tüm takımlarındaki toplam
  /// istatistik, o sezonun takımları alt alta ve işlem düğmeleri.
  Widget _playerCard(MyPlayer p, List<MyTeam> teams) {
    final first = teams.firstOrNull;
    final teamColor = parseHexColor(first?.color) ?? kAdminAccent;
    final position = [
      p.mainPosition,
      p.subPosition,
    ].whereType<String>().where((e) => e.isNotEmpty).toSet().join(' · ');
    final details = [
      if (position.isNotEmpty) position,
      if (p.age != null) '${p.age} yaş',
    ].join(' · ');
    // Seçili turnuvanın fotoğrafı, yoksa kendi fotoğrafı (bkz. [LeaguePhotos]).
    final ownPhoto =
        LeaguePhotos.pick(
          p.id,
          url: p.generalPhotoUrl,
          urlLeagueId: p.photoLeagueId,
          leagueId: LeaguePhotos.selectedLeagueId,
        ) ??
        '';
    final photo = ownPhoto.isEmpty ? (_heldPhoto ?? '') : ownPhoto;
    final year = _shownYear;
    final newest = year == null || year == _years.firstOrNull;
    final totalFuture = teams.isEmpty
        ? null
        : Future.wait([for (final t in teams) _statsOf(t)]).then(
            (list) => MySeasonStats(
              matches: list.fold(0, (a, s) => a + s.matches),
              goals: list.fold(0, (a, s) => a + s.goals),
              assists: list.fold(0, (a, s) => a + s.assists),
              yellow: list.fold(0, (a, s) => a + s.yellow),
              red: list.fold(0, (a, s) => a + s.red),
            ),
          );
    final shownTeams = teams.length > 4 && !_allTeams
        ? teams.take(3).toList()
        : teams;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 6, color: teamColor),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Row(
              children: [
                // Dokununca: fotoğrafı değiştir / kadrajı düzenle.
                Semantics(
                  button: true,
                  label: 'Profil fotoğrafını değiştir',
                  child: GestureDetector(
                    onTap: () => _photoMenu(photo),
                    child: SizedBox(
                      width: 88,
                      height: 88,
                      child: Stack(
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: teamColor, width: 3),
                            ),
                            child: ClipOval(
                              child: photo.isEmpty
                                  ? Container(
                                      color: AppStyle.c(0xFF334155),
                                      child: const Icon(
                                        Icons.person_rounded,
                                        color: Colors.white54,
                                        size: 44,
                                      ),
                                    )
                                  : WebSafeImage(
                                      url: photo,
                                      width: 82,
                                      height: 82,
                                    ),
                            ),
                          ),
                          if (_photoBusy)
                            const Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black45,
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: 26,
                                    height: 26,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: kAdminAccent,
                                shape: BoxShape.circle,
                                border: Border.all(color: _surface, width: 2.5),
                              ),
                              child: const Icon(
                                Icons.photo_camera_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: p.name.isEmpty
                              ? (widget.displayName ?? '-')
                              : p.name,
                          children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: VerifiedBadgeFor(
                                playerId: widget.playerId ?? '',
                                size: 20,
                                leading: 6,
                              ),
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          details,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (widget.roleLabels.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final r in widget.roleLabels)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: kAdminAccent.withValues(alpha: 0.15),
                                  borderRadius: AppStyle.r(20),
                                  border: Border.all(
                                    color: kAdminAccent.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Text(
                                  r,
                                  style: TextStyle(
                                    color: kAdminAccent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (totalFuture != null) ...[
            _cardSectionHead(
              newest
                  ? 'BU SEZON · TÜM TAKIMLAR'
                  : '$year SEZONU · TÜM TAKIMLAR',
              trailing: _yearPicker(),
            ),
            FutureBuilder<MySeasonStats>(
              future: totalFuture,
              builder: (context, snap) {
                final s = snap.data;
                String v(int Function(MySeasonStats) f) =>
                    s == null ? '-' : '${f(s)}';
                return Row(
                  children: [
                    _stat(v((s) => s.matches), 'Maç'),
                    _stat(v((s) => s.goals), 'Gol', kAdminAccent),
                    _stat(v((s) => s.assists), 'Asist'),
                    _stat(v((s) => s.yellow), 'Sarı', kAdminAmber),
                    _stat(v((s) => s.red), 'Kırmızı', kAdminDanger),
                  ],
                );
              },
            ),
            _cardSectionHead(
              year == null ? 'TAKIMLARIM' : 'TAKIMLARIM · $year',
            ),
            for (final t in shownTeams) _teamRow(t),
            if (teams.length > 4)
              TextButton(
                onPressed: () => setState(() => _allTeams = !_allTeams),
                style: TextButton.styleFrom(foregroundColor: kAdminAccent),
                child: Text(
                  _allTeams
                      ? 'Daha az göster'
                      : 'Tüm takımlar (${teams.length})',
                ),
              ),
            const SizedBox(height: 8),
          ],
          // Kariyerim: oyuncu kartı (özet, maçlar, kariyer, goller, mevki).
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  foregroundColor: kAdminOnAccent,
                  shape: RoundedRectangleBorder(borderRadius: AppStyle.r(14)),
                ),
                onPressed: () => showPlayerCard(
                  context,
                  playerKey: p.id,
                  number: first?.jerseyNumber?.toString() ?? '',
                ),
                icon: const Icon(Icons.emoji_events_outlined, size: 22),
                label: const Text(
                  'Kariyerim',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
          if (ownPhoto.isEmpty && _heldPhoto != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Material(
                color: kAdminAmber.withValues(alpha: 0.12),
                borderRadius: AppStyle.r(12),
                child: InkWell(
                  borderRadius: AppStyle.r(12),
                  onTap: _openConsents,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(12, 10, 10, 10),
                    child: Row(
                      children: [
                        Icon(
                          Icons.visibility_off_outlined,
                          color: kAdminAmber,
                          size: 18,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Fotoğrafını yalnız sen görüyorsun. Herkese '
                            'görünmesi için fotoğraf yayın iznini ver.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        Text(
                          'İzin ver ›',
                          style: TextStyle(
                            color: kAdminAmber,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          _verifyButton(),
          // Bilgiler, izinler (eksikse sarı), bildirim ayarları ve (cihazda
          // varsa) parmak izi girişi: tek satır.
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _cardButton(
                    icon: Icons.edit_outlined,
                    label: 'Bilgilerim',
                    color: Colors.white,
                    onTap: _openEdit,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _consents == null
                      ? const SizedBox.shrink()
                      : _cardButton(
                          icon: _consents!.complete
                              ? Icons.verified_user_outlined
                              : Icons.privacy_tip_outlined,
                          label: _consents!.complete
                              ? 'İzinlerim'
                              : 'Onay eksik',
                          color: _consents!.complete
                              ? Colors.white
                              : kAdminAmber,
                          onTap: _openConsents,
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _cardButton(
                    icon: Icons.notifications_none_rounded,
                    label: _bioLabel == null ? 'Bildirimler' : 'Bildirim',
                    color: Colors.white,
                    onTap: () => NotificationSettingsScreen.open(context),
                  ),
                ),
                if (_bioLabel != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _cardButton(
                      icon: _bioLabel == 'Parmak izi'
                          ? Icons.fingerprint_rounded
                          : Icons.face_rounded,
                      label: _bioLabel!,
                      color: _bioOn ? kAdminAccent : Colors.white,
                      onTap: _toggleBio,
                      status: _bioOn ? 'AÇIK' : 'KAPALI',
                      statusColor: _bioOn ? kAdminAccent : kAdminDanger,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Kart içindeki bölüm başlığı: üstte ince çizgi, yeşil küçük başlık.
  Widget _cardSectionHead(String text, {Widget? trailing}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 2),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: kAdminAccent,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  /// Sezon seçici: birden fazla sezonda oynadıysa "2026 ▾" menüsü.
  Widget? _yearPicker() {
    final years = _years;
    final y = _shownYear;
    if (years.length < 2 || y == null) return null;
    return PopupMenuButton<int>(
      tooltip: 'Sezon seç',
      color: AppStyle.c(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
      onSelected: (v) => setState(() {
        _year = v;
        _allTeams = false;
        _showPlayed = false;
      }),
      itemBuilder: (_) => [
        for (final v in years)
          PopupMenuItem<int>(
            value: v,
            child: Text(
              '${seasonSpan(v)} Sezonu',
              style: TextStyle(
                color: v == y ? kAdminAccent : Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.2),
          borderRadius: AppStyle.r(9),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$y',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  /// Takım satırı: logo, takım ve turnuva, mini istatistik, forma no.
  /// Dokununca takımın sayfası (kadro, fikstür, istatistik).
  Widget _teamRow(MyTeam t) {
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'TeamSquadScreen'),
          builder: (_) => StyleScope(
            child: TeamSquadScreen(
              teamId: t.teamId,
              tournamentId: t.seasonId,
              teamName: t.teamName,
              teamLogoUrl: t.logoUrl ?? '',
              initialFirstColor: t.color,
            ),
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
        child: Row(
          children: [
            _teamLogo(t.logoUrl, t.color, 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.teamName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // Turnuva: logosu ve adı.
                  Row(
                    children: [
                      if ((t.leagueLogoUrl ?? '').trim().isNotEmpty) ...[
                        WebSafeImage(
                          url: t.leagueLogoUrl!.trim(),
                          width: 16,
                          height: 16,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          t.leagueName.isEmpty ? t.seasonName : t.leagueName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            FutureBuilder<MySeasonStats>(
              future: _statsOf(t),
              builder: (context, snap) {
                final s = snap.data;
                if (s == null) return const SizedBox.shrink();
                if (s.wins + s.draws + s.losses == 0) {
                  return const SizedBox.shrink();
                }
                // Takımın sezondaki sonuçları (esamesiz maçlar dahil):
                // galibiyet · beraberlik · mağlubiyet.
                const bold = TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                );
                return Text.rich(
                  TextSpan(
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                    children: [
                      TextSpan(text: '${s.wins}', style: bold),
                      const TextSpan(text: 'G · '),
                      TextSpan(text: '${s.draws}', style: bold),
                      const TextSpan(text: 'B · '),
                      TextSpan(text: '${s.losses}', style: bold),
                      const TextSpan(text: 'M'),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label, [Color color = Colors.white]) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Profil onaysızken "KİMLİĞİNİ DOĞRULA"; onaylanınca kaybolur. Yalnız
  /// telefonda (kimlik çipi okunur) ve kimlik doğrulama açıkken.
  Widget _verifyButton() {
    final playerId = (widget.playerId ?? '').trim();
    if (playerId.isEmpty || !IdCardReader.supported) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([
        IdentityAccess.changes,
        IdentityService.changes,
      ]),
      builder: (context, _) {
        if (!IdentityAccess.visibleIn(context)) return const SizedBox.shrink();
        return FutureBuilder<bool>(
          future: IdentityService.isVerified(playerId),
          initialData: IdentityService.cached(playerId),
          // Durum bilinmeden gösterilmez (onaylıya bir an görünmesin).
          builder: (context, snap) => snap.data != false
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kVerifiedBlue,
                        foregroundColor: AppStyle.c(0xFF0B1220),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppStyle.r(12),
                        ),
                      ),
                      onPressed: () => IdentityVerifyScreen.open(context),
                      icon: const Icon(Icons.contactless_rounded, size: 20),
                      label: const Text(
                        'KİMLİĞİNİ DOĞRULA',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14.5,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _cardButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    String? status,
    Color? statusColor,
  }) {
    final text = Text(
      label,
      maxLines: 1,
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
    );
    return SizedBox(
      height: 42,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.4)),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        // [status] verilirse adın altında küçük durum yazısı (kutu büyümez).
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: status == null
              ? text
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text,
                    Text(
                      status,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  // --- Bekleyen talep ---------------------------------------------------------

  Widget _pendingCard(ProfileChangeRequest r) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card(border: kAdminAmber.withValues(alpha: 0.45)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Bilgi değişikliği talebin',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _chip('Onay bekliyor', kAdminAmber),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${_dateTime(r.createdAt)} · turnuva sorumlusuna gönderildi',
            style: const TextStyle(color: kAdminMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          ProfileChangeDiff(request: r),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: kAdminDanger,
                side: BorderSide(color: kAdminDanger.withValues(alpha: 0.55)),
                shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
              ),
              onPressed: () => _withdraw(r),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text(
                'Talebi geri çek',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- Maçlar ------------------------------------------------------------------

  /// Seçili sezondaki tüm takımların maçları tek akışta: sıradaki maç en
  /// yakın olanı; birden fazla takımda her maçın üstünde takım rozeti.
  Widget _matchesSection(List<MyTeam> teams) {
    final key = [for (final t in teams) t.key].join(',');
    final future = _yearMatchFutures.putIfAbsent(
      key,
      () => _yearMatches(teams),
    );
    final multi = teams.length > 1;
    return FutureBuilder<List<({MyTeam team, TeamMatch match})>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: CircularProgressIndicator(color: kAdminAccent),
            ),
          );
        }
        if (snap.hasError) {
          return _infoCard(Icons.error_outline, 'Maçlar yüklenemedi.');
        }
        final all = snap.data ?? const [];
        int byDate(
          ({MyTeam team, TeamMatch match}) a,
          ({MyTeam team, TeamMatch match}) b,
        ) {
          final x = a.match.startsAt, y = b.match.startsAt;
          if (x != null && y != null) return x.compareTo(y);
          if (x != null) return -1;
          if (y != null) return 1;
          return (a.match.match.week ?? 999).compareTo(
            b.match.match.week ?? 999,
          );
        }

        final upcoming = all.where((e) => !e.match.isPlayed).toList()
          ..sort(byDate);
        final played = all.where((e) => e.match.isPlayed).toList()
          ..sort((a, b) => byDate(b, a));
        final next = upcoming.firstOrNull;
        final rest = upcoming.skip(1).toList();
        final list = _showPlayed ? played : rest;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (next != null) ...[
              _nextMatchCard(next.match, team: multi ? next.team : null),
              const SizedBox(height: 18),
            ],
            _sectionTitle(multi ? 'MAÇLARIM' : 'TAKIMIMIN MAÇLARI'),
            _segmented(rest.length, played.length),
            const SizedBox(height: 10),
            if (list.isEmpty)
              _infoCard(
                Icons.event_busy_outlined,
                _showPlayed
                    ? 'Henüz oynanmış maç yok.'
                    : next == null
                    ? 'Planlanmış maç yok.'
                    : 'Sıradaki maçtan sonra planlanmış maç yok.',
              )
            else
              for (final e in list)
                _matchRow(e.match, team: multi ? e.team : null),
          ],
        );
      },
    );
  }

  /// Maçın hangi turnuvadan olduğu: turnuva logosu + adı.
  Widget _teamBadge(MyTeam t) {
    return Container(
      padding: const EdgeInsets.fromLTRB(3, 2, 8, 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: AppStyle.r(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _teamLogo(t.leagueLogoUrl, null, 18),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              t.leagueName.isEmpty ? shortTeamName(t.teamName) : t.leagueName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmented(int upcoming, int played) {
    Widget seg(String label, bool sel, VoidCallback onTap) => Expanded(
      child: Material(
        color: sel ? kAdminAccent : Colors.transparent,
        borderRadius: AppStyle.r(10),
        child: InkWell(
          borderRadius: AppStyle.r(10),
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: sel ? const Color(0xFF04120D) : kAdminMuted,
                  fontWeight: sel ? FontWeight.w800 : FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _surface, borderRadius: AppStyle.r(14)),
      child: Row(
        children: [
          seg(
            'Oynanacak ($upcoming)',
            !_showPlayed,
            () => setState(() => _showPlayed = false),
          ),
          const SizedBox(width: 4),
          seg(
            'Oynanan ($played)',
            _showPlayed,
            () => setState(() => _showPlayed = true),
          ),
        ],
      ),
    );
  }

  void _openMatch(MatchModel m) {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'MatchDetailsScreen'),
        builder: (_) => StyleScope(child: MatchDetailsScreen(match: m)),
      ),
    );
  }

  Widget _nextMatchCard(TeamMatch m, {MyTeam? team}) {
    final at = m.startsAt;
    final live =
        m.match.status == MatchStatus.live ||
        m.match.status == MatchStatus.halftime;
    String badge;
    if (live) {
      badge = 'Canlı';
    } else if (at == null) {
      badge = 'Tarih bekleniyor';
    } else {
      final today = DateTime.now();
      final days = DateTime(
        at.year,
        at.month,
        at.day,
      ).difference(DateTime(today.year, today.month, today.day)).inDays;
      badge = days <= 0
          ? 'Bugün'
          : days == 1
          ? 'Yarın'
          : '$days gün kaldı';
    }
    final time = (m.match.matchTime ?? '').trim();

    Widget side(String name, String logo, String? color) => Expanded(
      child: Column(
        children: [
          _teamLogo(logo, color, 52),
          const SizedBox(height: 8),
          Text(
            shortTeamName(name),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: AppStyle.r(20),
        onTap: () => _openMatch(m.match),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: _card(border: kAdminAccent.withValues(alpha: 0.35)),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'SIRADAKİ MAÇ',
                      style: TextStyle(
                        color: kAdminAccent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  _chip(badge, live ? kAdminDanger : kAdminAccent),
                ],
              ),
              if (team != null) ...[
                const SizedBox(height: 8),
                Center(child: _teamBadge(team)),
              ],
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  side(m.homeName, m.homeLogo, m.homeColor),
                  SizedBox(
                    width: 78,
                    child: Column(
                      children: [
                        const SizedBox(height: 8),
                        Text(
                          live
                              ? '${m.match.homeScore} - ${m.match.awayScore}'
                              : (time.length >= 5
                                    ? time.substring(0, 5)
                                    : '--:--'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (at != null)
                          Text(
                            _dayLabel(at),
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  side(m.awayName, m.awayLogo, m.awayColor),
                ],
              ),
              if ((m.pitchName ?? '').isNotEmpty || m.match.week != null) ...[
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.place_outlined,
                      color: kAdminMuted,
                      size: 15,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        [
                          if ((m.pitchName ?? '').isNotEmpty) m.pitchName!,
                          if (m.match.week != null) '${m.match.week}. hafta',
                        ].join(' · '),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Listedeki maç: sıradaki maç kartıyla aynı tasarım (logolar, altında
  /// adlar, ortada saat ya da skor), daha küçük ölçülerle.
  Widget _matchRow(TeamMatch m, {MyTeam? team}) {
    final at = m.startsAt;
    final st = m.match.displayStatus;
    final live = st == MatchStatus.live || st == MatchStatus.halftime;
    final unplayed = st == MatchStatus.cancelled || st == MatchStatus.postponed;
    final played = st == MatchStatus.finished || live;
    final time = (m.match.matchTime ?? '').trim();

    Widget side(String name, String logo, String? color) => Expanded(
      child: Column(
        children: [
          _teamLogo(logo, color, 34),
          const SizedBox(height: 5),
          Text(
            shortTeamName(name),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ],
      ),
    );

    // Ortada: oynanmamış maçta saat; oynanan/canlı maçta yeşil kutuda skor,
    // iptal/ertelenende kutuda İPT / ERT.
    final Widget center;
    if (played || unplayed) {
      final color = live ? kAdminDanger : kAdminAccent;
      center = Container(
        width: 62,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: live
              ? kAdminDanger.withValues(alpha: 0.22)
              : const Color(0xFF064E3B),
          borderRadius: AppStyle.r(8),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          unplayed
              ? (m.match.isAbandoned
                    ? (m.match.abandonTag ?? 'İPT')
                    : st == MatchStatus.cancelled
                    ? 'İPT'
                    : 'ERT')
              : '${m.match.homeScore} - ${m.match.awayScore}',
          style: TextStyle(
            color: live
                ? kAdminDanger
                : (unplayed ? Colors.white70 : Colors.white),
            fontSize: 15,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    } else {
      center = Text(
        time.length >= 5 ? time.substring(0, 5) : '--:--',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 19,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Center(
        // Sıradaki maç kartından dar: geniş ekranda da ortada sıkı durur.
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: AppStyle.r(18),
              onTap: () => _openMatch(m.match),
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                decoration: _card().copyWith(borderRadius: AppStyle.r(18)),
                child: Column(
                  children: [
                    if (team != null) ...[
                      Center(child: _teamBadge(team)),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        side(m.homeName, m.homeLogo, m.homeColor),
                        SizedBox(
                          width: 86,
                          child: Column(
                            children: [
                              const SizedBox(height: 3),
                              center,
                              if (at != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  _dayLabel(at),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kAdminMuted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        side(m.awayName, m.awayLogo, m.awayColor),
                      ],
                    ),
                    if ((m.pitchName ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.place_outlined,
                            color: kAdminMuted,
                            size: 13,
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              m.pitchName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: kAdminMuted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Geçmiş --------------------------------------------------------------------

  Widget _historyButton(List<ProfileChangeRequest> items) {
    return Material(
      color: _surface.withValues(alpha: 0.92),
      borderRadius: AppStyle.r(16),
      child: InkWell(
        borderRadius: AppStyle.r(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'RequestHistoryScreen'),
            builder: (_) => _RequestHistoryScreen(items: items),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.history_rounded, color: kAdminAccent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Geçmiş Taleplerim (${items.length})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openConsents() async {
    final id = widget.playerId;
    final current = _consents;
    if (id == null || current == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'ConsentScreen'),
        builder: (_) => ConsentScreen(playerId: id, consents: current),
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final c = await _consentService.loadMine(id);
      if (mounted) setState(() => _consents = c);
    } catch (_) {}
    // İzin değişince fotoğraf görünürlüğü de değişebilir.
    await _refreshPhoto();
  }

  /// Oyuncu kaydı ve bekleyen fotoğraf, ekranı boşaltmadan yenilenir.
  Future<void> _refreshPhoto() async {
    final id = widget.playerId;
    if (id == null) return;
    try {
      final r = await Future.wait([
        _service.loadPlayer(id),
        _service.heldPhoto().catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _player = (r[0] as MyPlayer?) ?? _player;
        _heldPhoto = r[1] as String?;
      });
    } catch (_) {}
  }

  /// Onay eksikse uyarı; tamamsa sade bir "onaylandı" satırı (geri almak
  /// ya da metinleri tekrar okumak için).
  Widget _infoCard(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _card(),
      child: Row(
        children: [
          Icon(icon, color: kAdminMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _chip(String text, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.15),
      borderRadius: AppStyle.r(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );
}

/// Talepteki değişikliklerin eski → yeni listesi (futbolcu ve onay ekranı).
/// Mevki ile alt mevki tek satırda gösterilir.
class ProfileChangeDiff extends StatelessWidget {
  const ProfileChangeDiff({
    super.key,
    required this.request,
    this.showPhoto = true,
  });

  final ProfileChangeRequest request;

  /// Onay ekranı fotoğrafı büyük gösterdiği için satırı gizleyebilir.
  final bool showPhoto;

  @override
  Widget build(BuildContext context) {
    final c = request.changes;
    final p = request.previous;
    final rows = <Widget>[];

    if (showPhoto && c.containsKey(ProfileField.photoUrl)) {
      Widget thumb(String? url, Color border) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
        ),
        child: ClipOval(
          child: (url ?? '').isEmpty
              ? Container(
                  color: AppStyle.c(0xFF334155),
                  child: const Icon(
                    Icons.person_rounded,
                    color: Colors.white54,
                    size: 20,
                  ),
                )
              : WebSafeImage(url: url!, width: 32, height: 32),
        ),
      );
      rows.add(
        _row(
          ProfileField.label(ProfileField.photoUrl),
          Row(
            children: [
              thumb(p[ProfileField.photoUrl]?.toString(), Colors.white24),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: kAdminMuted,
                  size: 16,
                ),
              ),
              thumb(c[ProfileField.photoUrl]?.toString(), kAdminAmber),
            ],
          ),
        ),
      );
    }

    String pos(Map<String, dynamic> m, {Map<String, dynamic>? fallback}) {
      String? v(String k) {
        final x = (m.containsKey(k) ? m[k] : fallback?[k])?.toString().trim();
        return (x ?? '').isEmpty ? null : x;
      }

      return [
        v(ProfileField.mainPosition),
        v(ProfileField.subPosition),
      ].whereType<String>().toSet().join(' · ');
    }

    var positionDone = false;
    for (final k in c.keys) {
      if (k == ProfileField.photoUrl) continue;
      if (k == ProfileField.mainPosition || k == ProfileField.subPosition) {
        if (positionDone) continue;
        positionDone = true;
        rows.add(
          _textRow(
            ProfileField.label(ProfileField.mainPosition),
            pos(p),
            pos(c, fallback: p),
          ),
        );
        continue;
      }
      rows.add(
        _textRow(
          ProfileField.label(k),
          ProfileField.display(k, p[k]),
          ProfileField.display(k, c[k]),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.2),
        borderRadius: AppStyle.r(12),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            rows[i],
          ],
        ],
      ),
    );
  }

  static Widget _row(String label, Widget value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    child: Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(child: value),
      ],
    ),
  );

  static Widget _textRow(String label, String before, String after) => _row(
    label,
    Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: before.isEmpty ? '-' : before,
            style: const TextStyle(
              color: kAdminMuted,
              decoration: TextDecoration.lineThrough,
            ),
          ),
          const TextSpan(text: '  →  '),
          TextSpan(text: after.isEmpty ? '-' : after),
        ],
      ),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Hesaba bağlı oyuncu kaydı yoksa.
class _UnmatchedView extends StatelessWidget {
  const _UnmatchedView({required this.name, required this.phone});

  final String? name;
  final String phone;

  @override
  Widget build(BuildContext context) {
    Widget step(String n, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: kAdminAccent.withValues(alpha: 0.15),
            ),
            child: Text(
              n,
              style: TextStyle(
                color: kAdminAccent,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        const PushCard(),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(22),
          decoration: _card(),
          child: Column(
            children: [
              CircleAvatar(
                radius: 42,
                backgroundColor: AppStyle.c(0xFF334155),
                child: Icon(
                  Icons.person_rounded,
                  color: Colors.white54,
                  size: 44,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                (name ?? '').isEmpty ? 'Futbolcu' : name!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (phone.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  formatPhoneRaw10(phone),
                  style: const TextStyle(color: kAdminMuted, fontSize: 14),
                ),
              ],
              const SizedBox(height: 10),
              _chip('Oyuncu kaydı eşleşmedi', kAdminAmber),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _card(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Kartın ve maçların burada görünecek',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Telefon numaran henüz hiçbir takım kadrosunda yok. Numaran '
                'kadroya eklendiğinde hesabın otomatik eşleşir.',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              step(
                '1',
                'Takım sorumluna bu numarayı kadroya eklemesini söyle.',
              ),
              step(
                '2',
                'Turnuva sorumlusu onayladığında oyuncu kartın ve takımının '
                    'maçları bu ekrana gelir.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: kAdminAccent,
              side: BorderSide(color: kAdminAccent.withValues(alpha: 0.6)),
              shape: RoundedRectangleBorder(borderRadius: AppStyle.r(14)),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: 'HomeScreen'),
                builder: (_) => const HomeScreen(showCalendar: true),
              ),
            ),
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: const Text(
              'Takvime göz at',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}

/// Futbolcunun sonuçlanmış profil talepleri: ne değişti, kim ne zaman karar
/// verdi, red sebebi.
class _RequestHistoryScreen extends StatelessWidget {
  const _RequestHistoryScreen({required this.items});

  final List<ProfileChangeRequest> items;

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Geçmiş Taleplerim',
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final r = items[i];
          final (label, color) = switch (r.status) {
            ProfileChangeStatus.approved => ('Onaylandı', kAdminAccent),
            ProfileChangeStatus.rejected => ('Reddedildi', kAdminDanger),
            ProfileChangeStatus.withdrawn => ('Geri çekildi', kAdminMuted),
            ProfileChangeStatus.pending => ('Bekliyor', kAdminAmber),
          };
          final who = r.status == ProfileChangeStatus.withdrawn
              ? 'Senin tarafından geri çekildi'
              : 'Karar: ${r.reviewerName ?? 'turnuva sorumlusu'}';
          final note = (r.reviewNote ?? '').trim();
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: _card(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Talep: ${_dateTime(r.createdAt)}',
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    _chip(label, color),
                  ],
                ),
                const SizedBox(height: 10),
                ProfileChangeDiff(request: r),
                const SizedBox(height: 10),
                Text(
                  [
                    who,
                    _dateTime(r.reviewedAt),
                    if (note.isNotEmpty) 'Not: $note',
                  ].join(' · '),
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
