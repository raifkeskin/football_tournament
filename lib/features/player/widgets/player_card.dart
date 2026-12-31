import '../../../core/services/league_photos.dart';
import 'package:football_tournament/core/utils/season_label.dart';
import '../../auth/signup_gate.dart';
import '../../../core/services/active_tournament.dart';
import '../../basketball/basketball_gate.dart';
import '../../basketball/screens/basket_player_screen.dart';
import '../../basketball/services/basketball_service.dart';
import 'package:football_tournament/core/services/season_category.dart';
import 'dart:async';
import '../../team/photos/league_photo_flow.dart';
import '../../team/photos/league_photos_overview.dart';
import 'dart:convert';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../team/widgets/team_page_tabs.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_settings.dart';
import '../../../core/services/data_versions.dart' show VersionedCache;
import '../../../core/services/app_session.dart';
import '../../../core/services/follows.dart';
import '../../../core/widgets/app_name_band.dart' show BandBackPage;
import '../../../core/widgets/youtube_player_page.dart';
import '../../match/widgets/youtube_find_sheet.dart' show BroadcastThumb;
import '../../tournament/models/league.dart';
import '../../match/utils/minute_label.dart';
import '../../match/utils/season_match_settings.dart' show SeasonMotm;
import '../../tournament/screens/formation_tab.dart'
    show positionLineLabels, positionLineOf;
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart'
    show kAdminAccent, showAdminConfirmDialog, showAdminPopup;
import '../../team/screens/team_squad_screen.dart' show BirthDateInputFormatter;
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../../identity/verified_badge.dart';
import '../../match/models/match.dart';
import '../../match/screens/match_details_screen.dart';
import '../../share/player_season_poster.dart';
import '../../videos/videos.dart';
import 'player_positions_tab.dart';
import '../../../core/widgets/app_date_picker.dart';
import 'package:football_tournament/core/services/view_as.dart';
import '../../../core/services/app_style.dart';
import '../../../core/widgets/style_kit.dart';

// Uygulamanın ortak renkleri
Color get _bgDark => AppStyle.c(0xFF0F172A);
const _forest = Color(0xFF064E3B);
Color get _accent => kAdminAccent;
const _mid = Color(0xFF94A3B8);
const _purple = Color(0xFFA78BFA);

/// Kurtarış rengi (önemli an listesindeki kurtarış rozetiyle aynı mavi).
const _saveBlue = Color(0xFF38BDF8);
const _yellow = Color(0xFFFBBF24);
const _red = Color(0xFFEF4444);

String _positionLabel(String main, String sub) {
  switch (sub) {
    case 'GK':
      return 'Kaleci';
    case 'DEF':
      return 'Defans';
    case 'ORT':
      return 'Orta Saha';
    case 'FOR':
      return 'Forvet';
  }
  if (sub.isNotEmpty) return sub;
  return main;
}

/// Alt mevki ("Santrfor"); yalnız hat kodu (GK/DEF/ORT/FOR) girilmişse alt
/// mevki yoktur.
String _subPositionLabel(String sub) {
  final s = sub.trim();
  if (const {'GK', 'DEF', 'ORT', 'FOR'}.contains(s)) return '';
  return s;
}

/// Oyuncunun tam doğum tarihi (YYYY-AA-GG): yalnız admine ve oyuncunun
/// kendisine döner; diğerlerinde ya da okunamazsa `null`.
Future<String?> playerBirthDate(String playerId) async {
  try {
    final v = await Supabase.instance.client.rpc(
      'player_birth_date',
      params: {'p_player_id': playerId},
    );
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? null : s;
  } catch (_) {
    return null;
  }
}

/// Oyuncu kartını tam ekran sayfa olarak açar; kapatınca açıldığı ekrana
/// döner. [playerKey] oyuncu id'si ya da telefonu (istatistik ekranları
/// telefonla tanımlar). Diğer bilgiler buradan okunur.
Future<void> showPlayerCard(
  BuildContext context, {
  required String playerKey,
  String number = '',
  int initialTab = 0,
}) async {
  // Basketbol modunda basketbolcuya basketbol kartı (futbol mevkisi /
  // istatistiği yok). Futbol modunda ya da basketbol kadrosunda değilse
  // futbol kartı.
  if (ActiveTournament.currentSport == Sport.basketball) {
    final bp = await BasketballService.basketPlayerById(playerKey);
    if (!context.mounted) return;
    if (bp != null) {
      // Misafire kayıt penceresi (futbol kartındaki gibi kart üyelere açık).
      if (await signupGate(context, kind: GateKind.player) ||
          !context.mounted) {
        return;
      }
      return BasketPlayerScreen.open(context, bp);
    }
  }
  if (!context.mounted) return;
  return _showFootballPlayerCard(
    context,
    playerKey: playerKey,
    number: number,
    initialTab: initialTab,
  );
}

Future<void> _showFootballPlayerCard(
  BuildContext context, {
  required String playerKey,
  String number = '',
  int initialTab = 0,
}) {
  final key = playerKey.trim();
  final isId = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(key);
  // Herkes doğum yılını görür; tam tarihi yalnız admin ve oyuncunun kendisi
  // (yetkili sorguyla, aynı anda).
  final session = AppSession.of(context).value;
  final seesFullBirth = session.isAdmin || session.playerId == key;
  // Misafir: kart bulanık açılır, ortasında kayıt penceresi.
  final guest = isGuest(context);
  Future<List<Map<String, dynamic>>> load() async {
    final client = Supabase.instance.client;
    final rowsF = client
        .from('players')
        .select(
          'id, name, surname, photo_url, photo_league_id, birth_year, height, '
          'weight, main_position, sub_position, is_provisional',
        )
        .eq('id', key)
        .limit(1);
    final fullF = seesFullBirth ? playerBirthDate(key) : Future.value(null);
    // Fotoğraf seçili turnuvaya göre: turnuva fotoğrafı, yoksa kendi.
    final leagueId = LeaguePhotos.selectedLeagueId;
    final photosF = LeaguePhotos.ensure(leagueId);
    final rows = await rowsF;
    final full = await fullF;
    await photosF;
    return [
      for (final r in rows)
        {
          ...LeaguePhotos.applyToRow(r, leagueId),
          'birth_date': full ?? (r['birth_year'] ?? '').toString(),
        },
    ];
  }

  // Oyuncu yalnız id ile açılır (telefon tablodan okunmaz).
  final Future<List<Map<String, dynamic>>> future = !isId
      ? Future.value(const <Map<String, dynamic>>[])
      : load();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      // Üst bantta solda geri (ör. Kariyerim'den profile dönüş).
      builder: (ctx) => BandBackPage(
        theme: ActiveTournament.theme.value,
        child: Scaffold(
          backgroundColor: _bgDark,
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: future,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Center(child: CircularProgressIndicator(color: _accent));
              }
              final rows = snap.data ?? const [];
              if (rows.isEmpty) {
                return const Center(
                  child: Text(
                    'Oyuncu bulunamadı.',
                    style: TextStyle(color: Colors.white70),
                  ),
                );
              }
              final r = rows.first;
              String str(String k) => (r[k] ?? '').toString().trim();
              final fullName = [
                str('name'),
                str('surname'),
              ].where((e) => e.isNotEmpty).join(' ');
              final card = PlayerCard(
                playerPhone: key,
                playerId: str('id'),
                name: [
                  str('name'),
                  str('surname'),
                ].where((e) => e.isNotEmpty).join(' '),
                number: number,
                photoUrl: str('photo_url'),
                position: _positionLabel(
                  str('main_position'),
                  str('sub_position'),
                ),
                mainPosition: str('main_position'),
                subPosition: _subPositionLabel(str('sub_position')),
                birthDate: str('birth_date'),
                provisional: r['is_provisional'] == true,
                height: (r['height'] as num?)?.toInt(),
                weight: (r['weight'] as num?)?.toInt(),
                seasons: const [],
                initialSeasonId: '',
                initialTab: initialTab,
              );
              if (!guest) return card;
              return Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 9),
                      child: card,
                    ),
                  ),
                  const ColoredBox(color: Color(0x40000000)),
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 24,
                      ),
                      child: SignupGateBody(
                        kind: GateKind.player,
                        card: true,
                        title: fullName.isEmpty ? null : fullName,
                        message:
                            'Oyuncu kartları kayıtlı üyelere açık: goller, '
                            'asistler, maçlar ve sezon istatistikleri.',
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// Oyuncu kartı: üstte kimlik, ortada kariyer özeti, altta turnuva/sezon
/// bazında sıkı bir tablo. İstatistikler maç olaylarından hesaplanır.
class PlayerCard extends StatefulWidget {
  const PlayerCard({
    super.key,
    required this.playerPhone,
    required this.name,
    required this.number,
    required this.photoUrl,
    required this.position,
    this.mainPosition = '',
    this.subPosition = '',
    required this.birthDate,
    required this.height,
    required this.weight,
    required this.seasons,
    required this.initialSeasonId,
    this.playerId = '',
    this.initialTab = 0,
    this.provisional = false,
  });

  /// İstatistik sekmesinin sırası (menüdeki İstatistiklerim buraya açar).
  static const statsTab = 3;

  /// Açılışta seçili alt bölüm sekmesi (0 Özet … 3 İstatistik).
  final int initialTab;

  final String playerPhone;

  /// Onay ikonu ve onay menüsü için oyuncu id'si.
  final String playerId;
  final String name;
  final String number;
  final String photoUrl;

  /// "Ana Mevki" kutusunda hat (Kaleci/Defans/Orta Saha/Forvet);
  /// [mainPosition] boşsa [position]'dan çıkarılır. "Alt Mevki" kutusunda
  /// [subPosition] ("Santrfor"; boşsa "-").
  final String position;
  final String mainPosition;
  final String subPosition;
  final String birthDate;

  /// Esamede kağıttan eklenen, henüz kalıcı kayda dönmemiş profil: doğum
  /// tarihi yer tutucu olduğundan gösterilmez.
  final bool provisional;
  final int? height;
  final int? weight;
  final List<League> seasons;
  final String initialSeasonId;

  @override
  State<PlayerCard> createState() => _PlayerCardState();
}

class _PlayerCardState extends State<PlayerCard> {
  late Future<_PlayerCardData> _future = _load();

  /// Kalem: kimliği doğrulanmamış futbolcunun ad/soyad/doğum tarihi (admin,
  /// kurucu başkan, bölge sorumlusu; kural veritabanında).
  late final Future<bool> _canEditBasic = _loadCanEditBasic();

  /// Kamera (Turnuva Fotoğrafları): futbolcunun kendisi (yalnız görür) ve
  /// fotoğrafını çekebilen yetkili (admin, o turnuvanın kurucu / bölge
  /// sorumlusu, futbolcunun takım sorumlusu). Yetki sunucuda
  /// (`photo_targets`); yalnız yetkili rolü olan hesapta tek küçük istek.
  late final Future<bool> _canPhoto = _loadCanPhoto();

  Future<bool> _loadCanPhoto() async {
    final id = _cardPlayerId;
    final s = AppSession.of(context).value;
    if (id.isEmpty) return false;
    if (s.playerId == id || s.isAdmin) return true;
    if (!LeaguePhotoFlow.mayShow(s, id)) return false;
    try {
      final r = await Supabase.instance.client.rpc(
        'photo_targets',
        params: {'p_player_id': id},
      );
      return r is List && r.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _loadCanEditBasic() async {
    final id = _cardPlayerId;
    final u = Me.user;
    if (id.isEmpty || u == null || u.isAnonymous) return false;
    try {
      return await Supabase.instance.client.rpc(
            'can_edit_player_basic',
            params: {'p_player': id},
          ) ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _editBasic() async {
    final id = _cardPlayerId;
    final messenger = ScaffoldMessenger.of(context);
    Map<String, dynamic> row;
    try {
      row = await Supabase.instance.client
          .from('players')
          .select('name, surname')
          .eq('id', id)
          .single();
      // Tam tarih yalnız admine döner; boş bırakılıp kaydedilirse sunucu
      // mevcut tarihi korur.
      row = {...row, 'birth_date': await playerBirthDate(id)};
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Bilgi alınamadı: $e')));
      return;
    }
    if (!mounted) return;
    final name = TextEditingController(text: (row['name'] ?? '').toString());
    final surname = TextEditingController(
      text: (row['surname'] ?? '').toString(),
    );
    final b0 = DateTime.tryParse((row['birth_date'] ?? '').toString());
    final birthText = TextEditingController(
      text: b0 == null ? '' : DateFormat('dd-MM-yyyy').format(b0),
    );
    DateTime? birth = b0;
    // Uygulamanın standart popup'ı (Futbolcu Güncelle ile aynı tasarım).
    final saved = await showAdminPopup<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Widget row(
            IconData icon,
            String label,
            TextEditingController c, {
            String? hint,
            Widget? trailing,
            bool date = false,
          }) => AdminFieldRow(
            icon: icon,
            label: label,
            trailing: trailing,
            child: TextField(
              controller: c,
              keyboardType: date ? TextInputType.number : TextInputType.name,
              inputFormatters: date ? [BirthDateInputFormatter()] : null,
              textCapitalization: date
                  ? TextCapitalization.none
                  : TextCapitalization.words,
              onChanged: date
                  ? (v) {
                      try {
                        birth = v.length == 10
                            ? DateFormat('dd-MM-yyyy').parseStrict(v)
                            : null;
                      } catch (_) {
                        birth = null;
                      }
                    }
                  : null,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              decoration: adminInlineInputDecoration(hint: hint ?? label),
            ),
          );
          return AdminDialogCloseOverlay(
            onClose: () => Navigator.pop(ctx, false),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: AdminDialogHeader(
                    icon: Icons.manage_accounts_rounded,
                    title: 'Futbolcu Güncelle',
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: AdminFormSection(
                      title: 'Kimlik',
                      child: AdminFieldGroup(
                        children: [
                          row(Icons.person_outline_rounded, 'Ad', name),
                          row(Icons.person_outline_rounded, 'Soyad', surname),
                          row(
                            Icons.cake_outlined,
                            'Doğum Tarihi',
                            birthText,
                            hint: 'GG-AA-YYYY',
                            date: true,
                            trailing: IconButton(
                              icon: const Icon(
                                Icons.calendar_month_outlined,
                                color: Colors.white54,
                              ),
                              tooltip: 'Takvimden seç',
                              onPressed: () async {
                                final d = await showAppDatePicker(
                                  context: ctx,
                                  initialDate: birth ?? DateTime(1985),
                                  firstYear: 1930,
                                  lastYear: DateTime.now().year,
                                  title: 'Doğum Tarihi',
                                );
                                if (d == null || d.isAfter(DateTime.now())) {
                                  return;
                                }
                                setD(() {
                                  birth = d;
                                  birthText.text = DateFormat(
                                    'dd-MM-yyyy',
                                  ).format(d);
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: AdminPrimaryButton(
                    label: 'GÜNCELLE',
                    onPressed: () => Navigator.pop(ctx, true),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (saved != true) return;
    if (birthText.text.trim().isNotEmpty && birth == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Doğum tarihi GG-AA-YYYY olmalı.')),
      );
      return;
    }
    try {
      await Supabase.instance.client.rpc(
        'player_edit_basic',
        params: {
          'p_player': id,
          'p_name': name.text.trim(),
          'p_surname': surname.text.trim(),
          'p_birth': birth == null
              ? null
              : DateFormat('yyyy-MM-dd').format(birth!),
        },
      );
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Kaydedildi. Kartı yeniden açınca güncel görünür.'),
        ),
      );
    } catch (e) {
      final msg = e is PostgrestException ? e.message : '$e';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  late final Future<List<_GoalClip>> _goals = _loadGoals();
  late final Future<List<_GoalClip>> _assists = _loadGoals(assists: true);

  /// İstatistik sekmesinde Goller (0) / Asistler (1) / Önemli Anlar (2).
  int _statTab = 0;

  /// Onaylı önemli anları (key_moments; kalecide kurtarış adıyla).
  late final Future<List<_GoalClip>> _moments = _loadMoments();
  late final Future<_StarPhotos> _photos = _loadPhotos();

  /// Etiketlendiği röportajlar (Medya sekmesinin üstünde).
  late final Future<List<VideoItem>> _videos = _cardPlayerId.isEmpty
      ? Future.value(const <VideoItem>[])
      : VideoService.forPlayer(
          _cardPlayerId,
        ).catchError((_) => const <VideoItem>[]);

  /// Alt bölüm sekmesi: 0 Özet, 1 Maçlar, 2 Kariyer, 3 Goller, 4 Mevki.
  late int _tab = widget.initialTab;

  /// Maçlar sekmesi turnuva süzgeci: -1 tümü, diğerleri bu sezonun sırası.
  int _matchFilter = -1;

  /// Özet › Bu sezon sekmesi: -1 toplam, diğerleri turnuva sırası.
  int _seasonTab = -1;

  /// Kartın oyuncu id'si (eski girişler id'yi [PlayerCard.playerPhone]'da
  /// taşır).
  String get _cardPlayerId {
    final id = widget.playerId.trim();
    if (id.isNotEmpty) return id;
    final key = widget.playerPhone.trim();
    return _uuidLike.hasMatch(key) ? key : '';
  }

  /// Mevki sekmesi: açılana dek yalnız admin (veritabanı da aynı anahtarla
  /// kaydı açar).
  bool get _showPositionsTab =>
      _cardPlayerId.isNotEmpty &&
      (AppSettings.positionsTabEnabled.value ||
          AppSession.of(context).value.isAdmin);

  /// Kart, uygulamanın içinde bulunduğu turnuvanın renklerini alır; teması
  /// olmayan turnuvada varsayılan yeşil.
  TournamentTheme? get _theme => ActiveTournament.theme.value;
  Color get _primary => _theme?.primary ?? _forest;
  Color get _tone => _theme?.secondary ?? _accent;

  /// Zemin rengine göre okunur yazı rengi.
  static Color _on(Color c) =>
      ThemeData.estimateBrightnessForColor(c) == Brightness.light
      ? _bgDark
      : Colors.white;

  /// Fotoğraflar sekmesi: futbolcunun "Bu benim" ile yıldızladığı maç
  /// fotoğrafları. Yeni özellik: admin ve deneme hesapları (ayar açılınca
  /// herkes) görür; izin yoksa fotoğraflar yalnız sahibine açıktır (RLS).
  bool get _showPhotosTab {
    if (_cardPlayerId.isEmpty) return false;
    try {
      return playerPosterAllowed(AppSession.of(context).value);
    } catch (_) {
      return false;
    }
  }

  int get _photosTabIndex => _showPositionsTab ? 5 : 4;

  bool get _isOwnCard {
    try {
      return AppSession.of(context).value.playerId == _cardPlayerId;
    } catch (_) {
      return false;
    }
  }

  Future<_StarPhotos> _loadPhotos() async {
    final pid = _cardPlayerId;
    if (pid.isEmpty) return const _StarPhotos(urls: [], public: true);
    var public = true;
    var urls = <String>[];
    try {
      public =
          await _sb.rpc('player_photos_public', params: {'p_player_id': pid})
              as bool? ??
          true;
    } catch (_) {}
    try {
      urls = await loadStarredPhotos(pid);
    } catch (_) {}
    return _StarPhotos(urls: urls, public: public);
  }

  Widget _photosTab() {
    return FutureBuilder<_StarPhotos>(
      future: _photos,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final d = snap.data ?? const _StarPhotos(urls: [], public: true);
        final own = _isOwnCard;
        Widget note(IconData icon, String text, Color c) => Container(
          margin: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.1),
            borderRadius: AppStyle.r(12),
            border: Border.all(color: c.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (own && !d.public)
              note(
                Icons.lock_outline_rounded,
                'Yalnızca sen görüyorsun. Fotoğraf iznin olmadığı için '
                'başkalarına kapalı; izin verirsen profilinde herkese açılır.',
                const Color(0xFF38BDF8),
              )
            else if (own)
              note(
                Icons.public_rounded,
                'Profilinde herkese açık. Maç albümünde ⭐ ile eklenir, '
                'tekrar basınca çıkar.',
                const Color(0xFF34D399),
              ),
            _interviewsSection(),
            if (d.urls.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  own
                      ? 'Henüz fotoğrafın yok. Maç albümünde kendini bulduğun '
                            'fotoğrafa ⭐ koy, buraya eklensin.'
                      : 'Henüz fotoğraf yok.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white60),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${d.urls.length} FOTOĞRAF',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    if (canShowPlayerPoster(context, _cardPlayerId))
                      TextButton(
                        onPressed: _openSeasonPoster,
                        child: Text(
                          'Afiş yap ›',
                          style: TextStyle(
                            color: _tone,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: d.urls.length,
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => _openPhotos(d.urls, i),
                  child: ClipRRect(
                    borderRadius: AppStyle.r(8),
                    child: WebSafeImage(url: d.urls[i], fit: BoxFit.cover),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// Etiketli röportajlar: yatay şerit; dokununca oynatıcı.
  Widget _interviewsSection() {
    return FutureBuilder<List<VideoItem>>(
      future: _videos,
      builder: (context, snap) {
        final list = snap.data ?? const <VideoItem>[];
        if (list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Text(
                  '${list.length} RÖPORTAJ',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
              SizedBox(
                height: 176,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final v = list[i];
                    return SizedBox(
                      width: 124,
                      child: VideoTile(
                        item: v,
                        caption: [
                          v.kind.label.trUpper,
                          if (v.week != null) '${v.week}. HAFTA',
                        ].join(' · '),
                        onTap: () => openVideoPlayer(context, list, i),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openPhotos(List<String> urls, int start) {
    final page = PageController(initialPage: start);
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                iconTheme: const IconThemeData(color: Colors.white),
              ),
              body: PageView.builder(
                controller: page,
                itemCount: urls.length,
                itemBuilder: (_, i) => InteractiveViewer(
                  maxScale: 4,
                  child: Center(
                    child: WebSafeImage(
                      url: urls[i],
                      width: double.infinity,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
          ),
        )
        .whenComplete(page.dispose);
  }

  /// Alt çizgili sekme çubuğu (takım sayfası ve maç detayıyla aynı).
  Widget _tabBar(int goalCount) => TeamPageTabBar(
    index: _tab,
    labels: [
      'Özet',
      'Maçlar',
      'Kariyer',
      'İstatistik',
      if (_showPositionsTab) 'Mevki',
      if (_showPhotosTab) 'Medya',
    ],
    indicatorColor: _tone,
    // Çok sekmede hepsi görünsün: iki sıra, alçak sekmeler.
    twoRows: true,
    onChanged: (i) => setState(() => _tab = i),
  );

  SupabaseClient get _sb => Supabase.instance.client;

  /// GG/AA/YYYY, GG.AA.YYYY, veritabanındaki YYYY-AA-GG ya da sadece yıl.
  int? _ageFromBirthDate(String? birthDate) {
    final s = (birthDate ?? '').trim();
    if (s.isEmpty) return null;
    int dd, mm, yyyy;
    final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$').firstMatch(s);
    final ymd = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    final y = RegExp(r'^(\d{4})$').firstMatch(s);
    if (dmy != null) {
      dd = int.parse(dmy.group(1)!);
      mm = int.parse(dmy.group(2)!);
      yyyy = int.parse(dmy.group(3)!);
    } else if (ymd != null) {
      yyyy = int.parse(ymd.group(1)!);
      mm = int.parse(ymd.group(2)!);
      dd = int.parse(ymd.group(3)!);
    } else if (y != null) {
      yyyy = int.parse(y.group(1)!);
      mm = 1;
      dd = 1;
    } else {
      return null;
    }
    if (dd < 1 || dd > 31 || mm < 1 || mm > 12 || yyyy < 1900 || yyyy > 2100) {
      return null;
    }
    final now = DateTime.now();
    var age = now.year - yyyy;
    final hadBirthday = (now.month > mm) || (now.month == mm && now.day >= dd);
    if (!hadBirthday) age -= 1;
    return age < 0 ? null : age;
  }

  /// "13.06.1987"; tarih okunamazsa yalnız yıl, o da yoksa "-".
  String _birthDateText() {
    final s = widget.birthDate.trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (m != null) return '${m[3]}.${m[2]}.${m[1]}';
    final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})$').firstMatch(s);
    if (dmy != null) {
      return '${dmy[1]!.padLeft(2, '0')}.${dmy[2]!.padLeft(2, '0')}.${dmy[3]}';
    }
    return RegExp(r'(\d{4})').firstMatch(s)?.group(1) ?? '-';
  }

  String _normalizeUrl(String raw) {
    final url = raw.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return 'https://$url';
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).trUpper;
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).trUpper;
  }

  int _readInt(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    final s = v.toString().replaceAll('\u0000', '').trim();
    return int.tryParse(s) ??
        double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
        0;
  }

  // ---------------------------------------------------------------------------
  // Veri
  // ---------------------------------------------------------------------------

  static final _uuidLike = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Oyuncunun sezon bazında istatistikleri:
  /// - Gol/asist/kart/maçın adamı: match_events
  /// - Oynanan maç: esamede (match_rosters) olduğu ya da olayı bulunan bitmiş
  ///   maçlar
  /// Olayı olmayan sezonlarda player_season_stats kayıtları kullanılır.
  /// Kart oyuncu id'siyle açılır (telefonla eşleştirme yok).
  Future<String?> _resolvePlayerId(String key) async =>
      _uuidLike.hasMatch(key) ? key : null;

  /// Paketteki bir liste ([player_card_bundle]).
  static List<Map<String, dynamic>> _rows(Map<String, dynamic> b, String k) => [
    for (final e in (b[k] as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  Future<_StatsLoad> _loadStats(String pid, Map<String, dynamic> b) async {
    final events = <Map<String, dynamic>>[];
    final rosterMatchIds = <String>{};
    final startedMatchIds = <String>{};
    // Maçta oynadığı takım (esameden).
    final teamByMatch = <String, String>{};
    try {
      events.addAll(_rows(b, 'events'));
    } catch (_) {}
    try {
      final res = _rows(b, 'rosters');
      for (final r in res) {
        final id = (r['match_id'] ?? '').toString();
        if (id.isEmpty) continue;
        rosterMatchIds.add(id);
        final tid = (r['team_id'] ?? '').toString();
        if (tid.isNotEmpty) teamByMatch[id] = tid;
        if (r['is_starting'] == true) startedMatchIds.add(id);
      }
    } catch (_) {}

    final matchIds = {
      ...rosterMatchIds,
      for (final e in events) (e['match_id'] ?? '').toString(),
    }..remove('');

    // Maç süresi (dakika) sezonun devre süresinden.
    final periodBySeason = <String, int>{};

    final seasonByMatch = <String, String>{};
    final finished = <String>{};
    if (matchIds.isNotEmpty) {
      try {
        final res = _rows(b, 'matches');
        for (final m in res) {
          final id = (m['id'] ?? '').toString();
          final sid = (m['season_id'] ?? '').toString();
          if (id.isEmpty || sid.isEmpty) continue;
          // Ertelenen / iptal maç oynanmadı: hiçbir sayıya katılmaz.
          final st = (m['status'] ?? '').toString();
          if (st == 'cancelled' || st == 'postponed') continue;
          seasonByMatch[id] = sid;
          if ((m['status'] ?? '').toString() == 'finished') finished.add(id);
        }
      } catch (_) {}
    }

    final seasonIdsForPeriods = seasonByMatch.values.toSet();
    if (seasonIdsForPeriods.isNotEmpty) {
      try {
        final res = _rows(b, 'seasons');
        for (final r in res) {
          periodBySeason[(r['id'] ?? '').toString()] = _readInt(
            r['match_period_duration'],
          );
        }
      } catch (_) {}
    }

    final out = <String, _StatTotals>{};
    final byMatch = <String, _StatTotals>{};
    void add(String? matchId, _StatTotals t) {
      final sid = seasonByMatch[matchId ?? ''];
      if (sid == null) return;
      out[sid] = (out[sid] ?? const _StatTotals()) + t;
      byMatch[matchId!] = (byMatch[matchId] ?? const _StatTotals()) + t;
    }

    // Maç: maç kadrosunda (esamede) olduğu bitmiş maçlar (tekil). Olayı
    // olup esamede olmayan maç sayılmaz (gol/kart yine sayılır).
    final played = rosterMatchIds.where(finished.contains).toSet();
    for (final mid in played) {
      add(mid, const _StatTotals(matches: 1));
    }

    // İlk 11 ve dakika: ilk 11'de başladıysa 0. dakikadan, oyuna girdiyse
    // giriş dakikasından; oyundan çıkış ya da kırmızı kartta biter. Dakikası
    // girilmemiş değişiklikle giren oyuncuya dakika yazılmaz.
    int? minuteOf(Map<String, dynamic> e) =>
        e['minute'] == null ? null : _readInt(e['minute']);
    for (final mid in finished) {
      final started = startedMatchIds.contains(mid);
      if (started) add(mid, const _StatTotals(starts: 1));
      final duration = 2 * (periodBySeason[seasonByMatch[mid]] ?? 0);
      final mine = [
        for (final e in events)
          if ((e['match_id'] ?? '').toString() == mid) e,
      ];
      int? inAt = started ? 0 : null;
      if (!started) {
        for (final e in mine) {
          if (e['event_type'] == 'substitution' &&
              (e['sub_in_player_id'] ?? '').toString() == pid) {
            inAt = minuteOf(e);
          }
        }
      }
      if (inAt == null || duration <= 0) continue;
      var outAt = duration;
      for (final e in mine) {
        final type = (e['event_type'] ?? '').toString();
        final isOut =
            (type == 'substitution' || type == 'red_card') &&
            (e['player_id'] ?? '').toString() == pid;
        final m = minuteOf(e);
        if (isOut && m != null && m < outAt) outAt = m;
      }
      final mins = (outAt - inAt).clamp(0, duration);
      add(mid, _StatTotals(minutes: mins));
    }

    final yellowMatches = <String>{};
    for (final e in events) {
      final mid = (e['match_id'] ?? '').toString();
      final type = (e['event_type'] ?? '').toString();
      final isScorer = (e['player_id'] ?? '').toString() == pid;
      final isAssist = (e['assist_player_id'] ?? '').toString() == pid;
      if (type == 'goal') {
        if (isScorer && e['is_own_goal'] != true) {
          add(mid, const _StatTotals(goals: 1));
        }
        if (isAssist) add(mid, const _StatTotals(assists: 1));
      } else if (isScorer) {
        switch (type) {
          case 'assist':
            add(mid, const _StatTotals(assists: 1));
          case 'yellow_card':
            // Aynı maçta ikinci sarı: iki sarı yerine bir kırmızı sayılır.
            add(
              mid,
              yellowMatches.add(mid)
                  ? const _StatTotals(yellow: 1)
                  : const _StatTotals(yellow: -1, red: 1),
            );
          case 'red_card':
            add(mid, const _StatTotals(red: 1));
          case 'man_of_the_match':
            add(mid, const _StatTotals(motm: 1));
        }
      }
    }

    // Olayı olmayan sezonlar için kayıtlı sezon istatistikleri (ör. mock veri).
    final fallbackSeasons = <String>{};
    try {
      final res = _rows(b, 'season_stats');
      for (final r in res) {
        final sid = (r['season_id'] ?? '').toString();
        if (sid.isEmpty || out.containsKey(sid)) continue;
        fallbackSeasons.add(sid);
        out[sid] = _StatTotals(
          matches: _readInt(r['matches_played']),
          goals: _readInt(r['goals']),
          assists: _readInt(r['assists']),
          yellow: _readInt(r['yellow_cards']),
          red: _readInt(r['red_cards']),
        );
      }
    } catch (_) {}

    // Kaleci sayıları (sunucu: player_keeper_stats; o maçta esamede kaleci
    // yapılan, kurtarış o dakikada kalede olana). Eski paket: alan yok.
    final keeper = b['keeper'];
    if (keeper is Map) {
      for (final r in (keeper['seasons'] as List? ?? const [])) {
        if (r is! Map) continue;
        final sid = (r['season_id'] ?? '').toString();
        if (sid.isEmpty) continue;
        out[sid] =
            (out[sid] ?? const _StatTotals()) +
            _StatTotals(
              keeperMatches: _readInt(r['matches']),
              cleanSheets: _readInt(r['clean_sheets']),
              saves: _readInt(r['saves']),
              savesOn: r['moments'] == true,
            );
      }
    }

    return _StatsLoad(
      bySeason: out,
      byMatch: byMatch,
      played: played,
      seasonByMatch: seasonByMatch,
      teamByMatch: teamByMatch,
      fallbackSeasons: fallbackSeasons,
    );
  }

  /// Oyuncunun onaylı gol videoları, en yeni maç üstte. Kesit oyuncuya
  /// (player_id) ya da oyuncunun golüne (match_event_id) bağlıdır.
  /// Gol videoları; [assists] ise asist yaptığı gollerin videoları.
  Future<List<_GoalClip>> _loadGoals({bool assists = false}) async {
    final pid = await _resolvePlayerId(widget.playerPhone.trim());
    if (pid == null || pid.isEmpty) return const [];
    const cols =
        'id, match_id, minute, added_minute, video_id, start_sec, end_sec, description, '
        'player_id, clip_url, story_url';
    final rows = <String, Map<String, dynamic>>{};
    if (!assists) {
      try {
        final res = await _sb
            .from('match_highlights')
            .select(cols)
            .eq('status', 'approved')
            .eq('kind', 'goal')
            .eq('player_id', pid);
        for (final r in res) {
          rows[r['id'].toString()] = r;
        }
      } catch (_) {}
    }
    try {
      final ev = await _sb
          .from('match_events')
          .select('id')
          .eq(assists ? 'assist_player_id' : 'player_id', pid)
          .eq('event_type', 'goal')
          .not('is_own_goal', 'is', true);
      final ids = [for (final e in ev) e['id'].toString()];
      if (ids.isNotEmpty) {
        final res = await _sb
            .from('match_highlights')
            .select(cols)
            .eq('status', 'approved')
            .eq('kind', 'goal')
            .inFilter('match_event_id', ids);
        for (final r in res) {
          // Kesit başka bir oyuncuya atanmışsa onun golüdür.
          final owner = (r['player_id'] ?? '').toString();
          if (!assists && owner.isNotEmpty && owner != pid) continue;
          rows[r['id'].toString()] = r;
        }
      }
    } catch (_) {}
    if (rows.isEmpty) return const [];

    final matchById = <String, Map<String, dynamic>>{};
    try {
      final res = await _sb
          .from('matches')
          .select(
            'id, match_date, week, home_score, away_score, leagues(name), '
            'home:teams!matches_home_team_id_fkey(name), '
            'away:teams!matches_away_team_id_fkey(name)',
          )
          .inFilter(
            'id',
            {for (final r in rows.values) r['match_id']}.toList(),
          );
      for (final m in res) {
        matchById[m['id'].toString()] = m;
      }
    } catch (_) {}

    String name(dynamic v) =>
        v is Map ? (v['name'] ?? '').toString().trim() : '';
    final out = <_GoalClip>[];
    for (final r in rows.values) {
      final m = matchById[r['match_id'].toString()];
      if (m == null) continue;
      out.add(
        _GoalClip(
          id: r['id'].toString(),
          videoId: r['video_id'].toString(),
          startSec: _readInt(r['start_sec']),
          endSec: _readInt(r['end_sec']),
          minute: r['minute'] == null ? null : _readInt(r['minute']),
          addedMinute: r['added_minute'] == null
              ? null
              : _readInt(r['added_minute']),
          description: (r['description'] ?? '').toString().trim(),
          clipUrl: r['clip_url']?.toString(),
          storyUrl: r['story_url']?.toString(),
          home: name(m['home']),
          away: name(m['away']),
          homeScore: m['home_score'] == null ? null : _readInt(m['home_score']),
          awayScore: m['away_score'] == null ? null : _readInt(m['away_score']),
          date: DateTime.tryParse((m['match_date'] ?? '').toString()),
          week: m['week'] == null ? null : _readInt(m['week']),
          league: name(m['leagues']),
        ),
      );
    }
    // En yeni maç üstte; aynı maçta son gol üstte.
    out.sort((a, b) {
      final da = a.date, db = b.date;
      if (da != null && db != null && da != db) return db.compareTo(da);
      if (da == null && db != null) return 1;
      if (da != null && db == null) return -1;
      return (b.minute ?? b.startSec).compareTo(a.minute ?? a.startSec);
    });
    return out;
  }

  /// Kaleci mi (ana mevki GK / Kaleci): kaleci sayıları gelmemiş eski
  /// pakette kurtarış anları "Kurtarış" adıyla.
  bool get _isKeeper {
    final m = widget.mainPosition.trim().toUpperCase();
    return m == 'GK' || m == 'KALECİ' || m == 'KALECI';
  }

  /// Oyuncunun ONAYLI önemli anları (key_moments) ve kaleci olarak yaptığı
  /// kurtarışlar (an şutu çekene bağlı olsa da; paketteki save_ids).
  /// Kırmızı kart ve kaçan penaltı maç olayında zaten var, burada
  /// gösterilmez. Kaleciye yazılan kurtarış "Kurtarış", diğerleri (şutu
  /// çekende kurtarılan şut, direk, kıl payı) "Önemli An".
  Future<List<_GoalClip>> _loadMoments() async {
    final pid = await _resolvePlayerId(widget.playerPhone.trim());
    if (pid == null || pid.isEmpty) return const [];
    var saveIds = const <String>{};
    var keeperData = false;
    try {
      final d = await _future;
      saveIds = d.saveIds;
      keeperData = d.overall.hasKeeper || saveIds.isNotEmpty;
    } catch (_) {}
    final List<Map<String, dynamic>> rows;
    try {
      rows = List<Map<String, dynamic>>.from(
        await _sb
            .from('key_moments')
            .select(
              'id, match_id, player_id, moment_type, minute, added_minute, '
              'video_id, start_sec, end_sec, description, clip_url, story_url',
            )
            .or(
              saveIds.isEmpty
                  ? 'player_id.eq.$pid'
                  : 'player_id.eq.$pid,id.in.(${saveIds.join(',')})',
            )
            .eq('status', 'approved')
            .not('moment_type', 'in', '(red,penalty)'),
      );
    } catch (_) {
      return const [];
    }
    if (rows.isEmpty) return const [];
    final matchById = <String, Map<String, dynamic>>{};
    try {
      final res = await _sb
          .from('matches')
          .select(
            'id, match_date, week, home_score, away_score, leagues(name), '
            'home:teams!matches_home_team_id_fkey(name), '
            'away:teams!matches_away_team_id_fkey(name)',
          )
          .inFilter('id', {for (final r in rows) r['match_id']}.toList());
      for (final m in res) {
        matchById[m['id'].toString()] = m;
      }
    } catch (_) {}
    String name(dynamic v) =>
        v is Map ? (v['name'] ?? '').toString().trim() : '';
    final keeper = _isKeeper;
    final out = <_GoalClip>[];
    for (final r in rows) {
      final m = matchById[r['match_id'].toString()];
      if (m == null) continue;
      final id = r['id'].toString();
      final save = r['moment_type'] == 'save';
      // Kaleci sayıları geldiyse kural sunucuda (save_ids); gelmediyse
      // (eski paket) profil kalecisinin kendi anı.
      final isSave =
          save &&
          (saveIds.contains(id) ||
              (!keeperData && keeper && '${r['player_id']}' == pid));
      out.add(
        _GoalClip(
          id: id,
          videoId: (r['video_id'] ?? '').toString(),
          startSec: _readInt(r['start_sec']),
          endSec: _readInt(r['end_sec']),
          minute: r['minute'] == null ? null : _readInt(r['minute']),
          addedMinute: r['added_minute'] == null
              ? null
              : _readInt(r['added_minute']),
          description: (r['description'] ?? '').toString().trim(),
          clipUrl: r['clip_url']?.toString(),
          storyUrl: r['story_url']?.toString(),
          home: name(m['home']),
          away: name(m['away']),
          homeScore: m['home_score'] == null ? null : _readInt(m['home_score']),
          awayScore: m['away_score'] == null ? null : _readInt(m['away_score']),
          date: DateTime.tryParse((m['match_date'] ?? '').toString()),
          week: m['week'] == null ? null : _readInt(m['week']),
          league: name(m['leagues']),
          kind: isSave ? 'Kurtarış' : 'Önemli An',
        ),
      );
    }
    out.sort((a, b) {
      final da = a.date, db = b.date;
      if (da != null && db != null && da != db) return db.compareTo(da);
      if (da == null && db != null) return 1;
      if (da != null && db == null) return -1;
      return (b.minute ?? b.startSec).compareTo(a.minute ?? a.startSec);
    });
    return out;
  }

  /// Önce cihazdaki kopya (anında), sonra sunucudan tek paket
  /// ([player_card_bundle]); yeni veri gelince ekran sessizce güncellenir.
  Future<_PlayerCardData> _load() async {
    final playerKey = widget.playerPhone.trim();
    if (playerKey.isEmpty) return _PlayerCardData.empty();

    final pid = await _resolvePlayerId(playerKey);
    if (pid == null || pid.isEmpty) return _PlayerCardData.empty();
    final key = '${VersionedCache.personalPrefix}pcard:$pid';
    final disk = await VersionedCache.peek(key);
    if (disk is Map) {
      try {
        final old = Map<String, dynamic>.from(disk);
        final data = await _build(pid, old);
        unawaited(_refreshBundle(pid, key, jsonEncode(old)));
        return data;
      } catch (_) {}
    }
    final b = await _fetchBundle(pid);
    unawaited(VersionedCache.save(key, b, null));
    return _build(pid, b);
  }

  Future<Map<String, dynamic>> _fetchBundle(String pid) async {
    final r = await _sb.rpc('player_card_bundle', params: {'p_player_id': pid});
    return Map<String, dynamic>.from(r as Map);
  }

  Future<void> _refreshBundle(String pid, String key, String oldJson) async {
    try {
      final b = await _fetchBundle(pid);
      unawaited(VersionedCache.save(key, b, null));
      if (jsonEncode(b) == oldJson) return;
      final data = await _build(pid, b);
      if (mounted) setState(() => _future = Future.value(data));
    } catch (_) {}
  }

  Future<_PlayerCardData> _build(String pid, Map<String, dynamic> b) async {
    final stats = await _loadStats(pid, b);
    final totalsBySeason = stats.bySeason;

    // Sezon başına oynadığı takım(lar); bu sezonun armaları için id ve logo.
    final teamsBySeason = <String, List<String>>{};
    final teamIdBySeason = <String, String>{};
    // Yalnız aktif kadro kaydı: kadrodan çıkarılan oyuncu güncel sezonda
    // "Boşta" görünür (arama ve esameyle aynı kural).
    final activeTeamBySeason = <String, String>{};
    // Transfer döneminde aynı sezonda iki takımın kadrosunda olanlar için.
    final extraActiveTeams = <String, Set<String>>{};
    final teamName = <String, String>{};
    final teamLogo = <String, String>{};
    final teamShort = <String, String>{};
    try {
      final links = _rows(b, 'links');
      final teamIds = {for (final l in links) (l['team_id'] ?? '').toString()}
        ..remove('');
      if (teamIds.isNotEmpty) {
        final res = _rows(b, 'teams');
        for (final t in res) {
          final id = (t['id'] ?? '').toString();
          teamName[id] = (t['name'] ?? '').toString().trim();
          final short = (t['short_name'] ?? '').toString().trim();
          if (short.isNotEmpty) teamShort[id] = short;
          teamLogo[id] = (t['logo_url'] ?? '').toString().trim();
        }
      }
      for (final l in links) {
        final sid = (l['season_id'] ?? '').toString();
        final tid = (l['team_id'] ?? '').toString();
        final n = teamName[tid] ?? '';
        if (sid.isEmpty || n.isEmpty) continue;
        final list = teamsBySeason.putIfAbsent(sid, () => []);
        if (!list.contains(n)) list.add(n);
        // Sezon içinde takım değiştirdiyse güncel (aktif) kayıt.
        if (l['is_active'] != false) {
          extraActiveTeams.putIfAbsent(sid, () => {}).add(tid);
          activeTeamBySeason[sid] = tid;
        }
        if (l['is_active'] != false || !teamIdBySeason.containsKey(sid)) {
          teamIdBySeason[sid] = tid;
        }
      }
    } catch (_) {}

    final foot = (b['foot'] ?? '').toString().trim();

    // Maçı / esamesi olmasa da kayıtlı olduğu aktif sezonlar da listelenir.
    final seasonIds = {...totalsBySeason.keys, ...teamsBySeason.keys}.toList();

    final seasonById = <String, Map<String, dynamic>>{};
    final leagueById = <String, Map<String, dynamic>>{};
    if (seasonIds.isNotEmpty) {
      try {
        final res = _rows(b, 'seasons');
        for (final row in res) {
          final id = (row['id'] ?? '').toString().trim();
          if (id.isNotEmpty) seasonById[id] = row;
        }
      } catch (_) {}

      final leagueIds = {
        for (final s in seasonById.values)
          (s['league_id'] ?? '').toString().trim(),
      }..remove('');
      if (leagueIds.isNotEmpty) {
        try {
          final res = _rows(b, 'leagues');
          for (final row in res) {
            final id = (row['id'] ?? '').toString().trim();
            if (id.isNotEmpty) leagueById[id] = row;
          }
        } catch (_) {}
      }
    }

    final byLeague = <String, _TournamentNode>{};
    var overall = const _StatTotals();
    for (final sid in seasonIds) {
      final totals = totalsBySeason[sid];
      final seasonRow = seasonById[sid];
      // İstatistiği olmayan kayıt: yalnız aktif sezondaysa gösterilir.
      if (totals == null && seasonRow?['is_active'] != true) continue;
      final entry = MapEntry(sid, totals ?? const _StatTotals());
      overall = overall + entry.value;
      final leagueId = (seasonRow?['league_id'] ?? '').toString().trim();
      final leagueName = (leagueById[leagueId]?['name'] ?? '')
          .toString()
          .trim();
      final node = byLeague.putIfAbsent(
        leagueId.isEmpty ? '__unknown__' : leagueId,
        () => _TournamentNode(
          name: leagueName.isEmpty ? 'Turnuva' : leagueName,
          seasons: [],
        ),
      );
      node.seasons.add(
        _SeasonNode(
          name: (seasonRow?['name'] ?? '').toString().trim().isEmpty
              ? 'Sezon'
              : seasonRow!['name'].toString().trim(),
          sortKey: (seasonRow?['start_date'] ?? seasonRow?['name'] ?? '')
              .toString(),
          totals: entry.value,
          teams: teamsBySeason[entry.key] ?? const [],
        ),
      );
    }

    // En yeni sezon üstte; turnuvalar en yeni sezonlarına göre sıralı.
    final tournaments = byLeague.values.toList();
    for (final t in tournaments) {
      t.seasons.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    }
    tournaments.sort(
      (a, b) => b.seasons.first.sortKey.compareTo(a.seasons.first.sortKey),
    );

    // Bu sezon: kayıtlı olduğu aktif sezonlar (turnuva başına bir sekme).
    final current = <_CurrentEntry>[];
    for (final sid in seasonIds) {
      final row = seasonById[sid];
      if (row == null ||
          row['is_active'] != true ||
          row['deleted_at'] != null) {
        continue;
      }
      final league = leagueById[(row['league_id'] ?? '').toString().trim()];
      final tid = activeTeamBySeason[sid] ?? '';
      current.add(
        _CurrentEntry(
          seasonId: sid,
          // Yaş kategorisi: "MASTERLAR LİGİ +40" (iki kategoride iki sekme).
          leagueName: SeasonCategory.withCategory(
            (league?['name'] ?? 'Turnuva').toString().trim(),
            (row['name'] ?? '').toString(),
          ),
          leagueLogo: (league?['logo_url'] ?? '').toString().trim(),
          teamId: tid,
          teamName: tid.isEmpty ? 'Boşta' : teamName[tid] ?? '',
          teamLogo: teamLogo[tid] ?? '',
          sortKey: (row['start_date'] ?? row['name'] ?? '').toString(),
          totals: totalsBySeason[sid] ?? const _StatTotals(),
        ),
      );
    }
    current.sort((a, b) => b.sortKey.compareTo(a.sortKey));

    // Maçlar: oynadığı bitmiş maçlar, en yeni üstte.
    final matchRows = <_MatchRow>[];
    if (stats.played.isNotEmpty) {
      try {
        final res = [
          for (final m in _rows(b, 'matches'))
            if (stats.played.contains((m['id'] ?? '').toString())) m,
        ];
        // Kısa ad girilmişse o, yoksa tam ad (gerekirse iki satır).
        String nm(dynamic v) {
          if (v is! Map) return '';
          final short = (v['short_name'] ?? '').toString().trim();
          return short.isNotEmpty ? short : (v['name'] ?? '').toString().trim();
        }

        String lg(dynamic v) =>
            v is Map ? (v['logo_url'] ?? '').toString().trim() : '';
        for (final m in res) {
          final id = (m['id'] ?? '').toString();
          final sid = (m['season_id'] ?? '').toString();
          final home = (m['home_team_id'] ?? '').toString();
          final away = (m['away_team_id'] ?? '').toString();
          var mine = stats.teamByMatch[id] ?? teamIdBySeason[sid] ?? '';
          if (mine != home && mine != away) mine = '';
          matchRows.add(
            _MatchRow(
              id: id,
              seasonId: sid,
              date: DateTime.tryParse((m['match_date'] ?? '').toString()),
              week: m['week'] == null ? null : _readInt(m['week']),
              home: nm(m['home']),
              away: nm(m['away']),
              homeLogo: lg(m['home']),
              awayLogo: lg(m['away']),
              homeScore: m['home_score'] == null
                  ? null
                  : _readInt(m['home_score']),
              awayScore: m['away_score'] == null
                  ? null
                  : _readInt(m['away_score']),
              mineHome: mine.isEmpty ? null : mine == home,
              totals: stats.byMatch[id] ?? const _StatTotals(),
            ),
          );
        }
      } catch (_) {}
    }
    matchRows.sort((a, b) {
      final da = a.date, db = b.date;
      if (da != null && db != null) return db.compareTo(da);
      return da == null ? 1 : -1;
    });

    // Kariyer: sezon yılı + takım; turnuvadan bağımsız toplanır.
    String yearOf(String sid) {
      final row = seasonById[sid];
      final y = (row?['season_year'] ?? '').toString().trim();
      if (y.isNotEmpty) return seasonSpanOf(y);
      return RegExp(r'(\d{4})')
              .firstMatch((row?['start_date'] ?? row?['name'] ?? '').toString())
              ?.group(1) ??
          '-';
    }

    final career = <String, _CareerRow>{};
    void addCareer(String sid, String tid, _StatTotals t) {
      final row = seasonById[sid];
      if (row == null || row['deleted_at'] != null) return;
      final year = yearOf(sid);
      final key = '$year|$tid';
      final prev = career[key];
      career[key] = _CareerRow(
        year: year,
        // Kariyerde varsa kısa ad.
        teamName: teamShort[tid] ?? teamName[tid] ?? '',
        teamLogo: teamLogo[tid] ?? '',
        totals: (prev?.totals ?? const _StatTotals()) + t,
      );
    }

    final seasonsWithMatches = <String>{};
    stats.byMatch.forEach((mid, t) {
      final sid = stats.seasonByMatch[mid] ?? '';
      if (sid.isEmpty) return;
      seasonsWithMatches.add(sid);
      addCareer(sid, stats.teamByMatch[mid] ?? teamIdBySeason[sid] ?? '', t);
    });
    for (final sid in {...stats.fallbackSeasons, ...teamIdBySeason.keys}) {
      if (seasonsWithMatches.contains(sid)) continue;
      // Kayıtlı ama maçı yok: yalnız aktif sezon ya da eski sezon istatistiği.
      final active = seasonById[sid]?['is_active'] == true;
      if (!active && !stats.fallbackSeasons.contains(sid)) continue;
      // Aktif sezonda maçı yok ve kadrodan çıkarılmış: kariyerde o takım yok.
      if (active &&
          !stats.fallbackSeasons.contains(sid) &&
          !activeTeamBySeason.containsKey(sid)) {
        continue;
      }
      addCareer(
        sid,
        activeTeamBySeason[sid] ?? teamIdBySeason[sid] ?? '',
        totalsBySeason[sid] ?? const _StatTotals(),
      );
      for (final tid in extraActiveTeams[sid] ?? const <String>{}) {
        if (tid == teamIdBySeason[sid]) continue;
        addCareer(sid, tid, const _StatTotals());
      }
    }
    final careerRows = career.values.toList()
      ..sort((a, b) {
        final c = b.year.compareTo(a.year);
        return c != 0 ? c : a.teamName.compareTo(b.teamName);
      });

    return _PlayerCardData(
      overall: overall,
      tournaments: tournaments,
      current: current,
      foot: foot,
      matches: matchRows,
      career: careerRows,
      saveIds: {
        if (b['keeper'] is Map)
          for (final id
              in ((b['keeper'] as Map)['save_ids'] as List? ?? const []))
            id.toString(),
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Görünüm
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _bgDark,
      child: FutureBuilder<_PlayerCardData>(
        future: _future,
        builder: (context, snap) {
          // Önbellekten gelen veri yenilenirken bekleme simgesi çıkmaz.
          final loading =
              snap.connectionState != ConnectionState.done && snap.data == null;
          final data = snap.data ?? _PlayerCardData.empty();
          return ListView(
            padding: EdgeInsets.zero,
            children: [
              _hero(context, data),
              Padding(
                // Üst kart ile sekmeler arası dar tutulur.
                // Sekme içerikleri ekran kenarına yakın (dar kenar boşluğu).
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: FutureBuilder<List<_GoalClip>>(
                        future: _goals,
                        builder: (context, g) => _tabBar(g.data?.length ?? 0),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_showPhotosTab && _tab == _photosTabIndex)
                      _photosTab()
                    else if (_tab == 4 && _showPositionsTab)
                      PlayerPositionsTab(playerId: _cardPlayerId, accent: _tone)
                    else if (_tab == 3)
                      _statsTab()
                    else if (loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_tab == 0)
                      _summary(data)
                    else if (_tab == 1)
                      _matchesTab(data)
                    else
                      _careerTab(data),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Goller: dar satırlar (dakika, maç, tarih); dokununca ayrıntı açılır,
  /// videoya dokununca gol kesiti uygulama içi oynatıcıda açılır.
  /// İstatistik: Goller / Asistler alt sekmesi ve altında videolar.
  Widget _statsTab() {
    // Önemli Anlar alt sekmesi yalnız onaylı anı olan oyuncuda.
    return FutureBuilder<List<_GoalClip>>(
      future: _moments,
      builder: (context, snap) {
        final moments = snap.data ?? const <_GoalClip>[];
        final hasMoments = moments.isNotEmpty;
        final idx = hasMoments ? _statTab : _statTab.clamp(0, 1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: TeamPageTabBar(
                filled: true,
                index: idx,
                labels: ['Goller', 'Asistler', if (hasMoments) 'Önemli Anlar'],
                indicatorColor: _tone,
                onChanged: (i) => setState(() => _statTab = i),
              ),
            ),
            if (idx == 2)
              _momentsList(moments)
            else
              _goalsTab(assists: idx == 1),
          ],
        );
      },
    );
  }

  /// Önemli anlar: üstte sayılar (kalecide kurtarış), altında satırlar.
  Widget _momentsList(List<_GoalClip> list) {
    final saves = list.where((m) => m.isSave).length;
    final others = list.length - saves;
    Widget box(int n, String unit) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: _panel(),
        child: Column(
          children: [
            Text(
              '$n',
              style: const TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 24,
                height: 1,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 3),
            Text(unit, style: const TextStyle(color: _mid, fontSize: 11.5)),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              if (saves > 0) box(saves, 'Kurtarış'),
              if (saves > 0 && others > 0) const SizedBox(width: 8),
              if (others > 0) box(others, 'Önemli An'),
            ],
          ),
        ),
        for (final m in list) _goalRow(m),
      ],
    );
  }

  Widget _goalsTab({bool assists = false}) {
    return FutureBuilder<List<_GoalClip>>(
      key: ValueKey(assists),
      future: assists ? _assists : _goals,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final goals = snap.data ?? const <_GoalClip>[];
        if (goals.isEmpty) {
          return Container(
            padding: const EdgeInsets.all(18),
            decoration: _panel(),
            child: Text(
              assists ? 'Henüz asist videosu yok.' : 'Henüz gol videosu yok.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: _mid),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final g in goals) _goalRow(g)],
        );
      },
    );
  }

  /// Haber listesi gibi tek satır: dakika, maç ve tarih; sağda kesitin
  /// küçük görseli. Dokununca gol açılır (paylaşım düğmeleri orada).
  Widget _goalRow(_GoalClip g) {
    final score = g.homeScore == null || g.awayScore == null
        ? '–'
        : '${g.homeScore}–${g.awayScore}';
    final when = [
      if (g.kind.isNotEmpty) g.kind,
      if (g.date != null) DateFormat('d MMMM y', 'tr_TR').format(g.date!),
      if (g.week != null && g.week! > 0) '${g.week}. Hafta',
    ].join(' · ');
    final kind = g.kind.isEmpty ? 'Gol' : g.kind;
    final title =
        "${g.minute != null ? '${minuteLabel(g.minute, g.addedMinute)} ' : ''}$kind";
    // Kurtarış mavi, diğer önemli anlar mor; gol turnuva renginde.
    final badge = g.kind.isEmpty
        ? _tone
        : g.isSave
        ? _saveBlue
        : const Color(0xFFA78BFA);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white.withValues(alpha: 0.04),
        shape: RoundedRectangleBorder(
          borderRadius: AppStyle.r(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openYoutubeClip(
            context,
            videoId: g.videoId,
            startSec: g.startSec,
            endSec: g.endSec,
            clipUrl: g.clipUrl,
            storyUrl: g.storyUrl,
            title: title,
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Container(
                  width: 46,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: badge,
                    borderRadius: AppStyle.r(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    g.minute != null
                        ? minuteLabel(g.minute, g.addedMinute)
                        : kind,
                    style: TextStyle(
                      color: _on(badge),
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${shortTeamName(g.home)} $score '
                        '${shortTeamName(g.away)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                        ),
                      ),
                      if (when.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          when,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _mid,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (g.league.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          g.league,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _tone,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 104,
                  child: BroadcastThumb(videoId: g.videoId, radius: 10),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  BoxDecoration _panel() => KeskinBox.on
      // Keskin: köşesiz düz yüzey, solda vurgu şeridi.
      ? BoxDecoration(
          color: AppStyle.t.surface,
          border: Border(left: BorderSide(color: AppStyle.t.accent, width: 3)),
        )
      : BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: AppStyle.r(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        );

  /// Üst bölüm: ortada vesikalık fotoğraf (sağ üst köşesinde kimlik onayı),
  /// solda bu sezon oynadığı takımların armaları; altında ad soyad.
  Widget _hero(BuildContext context, _PlayerCardData data) {
    final photo = _normalizeUrl(widget.photoUrl);
    final topInset = MediaQuery.paddingOf(context).top;
    final name = widget.name.trim().isEmpty ? '-' : widget.name.trim();

    // Aynı takım birden çok turnuvadaysa arması bir kez gösterilir.
    final crests = <_CurrentEntry>[];
    for (final e in data.current) {
      if (e.teamId.isEmpty || crests.any((c) => c.teamId == e.teamId)) continue;
      crests.add(e);
    }

    Widget crest(_CurrentEntry e) => Tooltip(
      message: e.teamName,
      child: SizedBox(
        width: 40,
        height: 40,
        child: e.teamLogo.isEmpty
            ? const Icon(Icons.shield_outlined, color: _mid, size: 22)
            : WebSafeImage(
                url: _normalizeUrl(e.teamLogo),
                fit: BoxFit.contain,
                fallbackIconSize: 20,
              ),
      ),
    );

    // Fotoğrafın kenarları zemine erir (alt ve yanlar saydamlaşır).
    Widget faded(Widget child) => ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.5, 0.94],
      ).createShader(r),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0.04, 0.28, 0.72, 0.96],
        ).createShader(r),
        child: child,
      ),
    );

    const heroHeight = 260.0;
    return Container(
      height: topInset + heroHeight,
      decoration: BoxDecoration(
        // Turnuva renginin koyulaştırılmış degradesi; beyaz yazı okunur kalır.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(_primary, _bgDark, 0.45)!,
            Color.lerp(_primary, Colors.black, 0.5)!,
          ],
        ),
      ),
      // Büyük vitrin: fotoğraf üst bölüme yayılır, kenarları zemine erir; ad
      // fotoğrafın altına biner. Fotoğraf yoksa baş harfler.
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            top: topInset,
            bottom: 0,
            left: 0,
            right: 0,
            child: Center(
              child: photo.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 40),
                      child: Text(
                        _initials(name),
                        style: const TextStyle(
                          color: Colors.white24,
                          fontSize: 72,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    )
                  : faded(
                      // Bölümden biraz küçük (ad ve armalar ferah kalsın).
                      SizedBox(
                        height: heroHeight * 0.88,
                        width: heroHeight * 0.88 * 0.82,
                        child: WebSafeImage(
                          url: photo,
                          fit: BoxFit.cover,
                          fallbackIconSize: 32,
                        ),
                      ),
                    ),
            ),
          ),
          Positioned(
            left: 16,
            top: topInset + 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < crests.length && i < 3; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  crest(crests[i]),
                ],
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 12)],
                    ),
                  ),
                ),
                if (widget.playerId.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _IdentityMenu(
                    playerId: widget.playerId,
                    playerName: widget.name,
                  ),
                ],
              ],
            ),
          ),
          // Sağ üst: takip yıldızı, sezon afişi, düzenle — tek sütun, her
          // biri aynı genişlikte ortalı. Kapat (X) yok: kart her yerde üst
          // bantta geri tuşu olan tam sayfa açılır.
          Positioned(
            top: topInset + 2,
            right: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Başkası takip edebilir (kendi profilinde yıldız yok).
                if (_cardPlayerId.isNotEmpty &&
                    _cardPlayerId != AppSession.of(context).value.playerId)
                  _headBtn(
                    FollowStar(
                      kind: FollowKind.player,
                      id: _cardPlayerId,
                      size: 28,
                      idleColor: Colors.white,
                    ),
                  ),
                // Sezon afişi: futbolcu kendi profilinde, yöneticiler her
                // profilde.
                if (canShowPlayerPoster(context, _cardPlayerId) ||
                    (_cardPlayerId.isNotEmpty && isGuest(context)))
                  _headBtn(
                    IconButton(
                      tooltip: 'Sezon afişini paylaş',
                      onPressed: () async {
                        if (await signupGate(
                          context,
                          kind: GateKind.profile,
                          title: 'Sezon afişi için kayıt ol',
                          message:
                              'Bu senin profilinse kayıt ol: profilin '
                              'hesabına bağlanır, sezon afişini ve gol '
                              'videolarını paylaşırsın.',
                        )) {
                          return;
                        }
                        _openSeasonPoster();
                      },
                      icon: const Icon(
                        Icons.ios_share_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                  ),
                FutureBuilder<bool>(
                  future: _canEditBasic,
                  builder: (context, snap) => snap.data == true
                      ? _headBtn(
                          IconButton(
                            tooltip: 'Bilgileri düzenle',
                            onPressed: _editBasic,
                            icon: const Icon(
                              Icons.edit_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                // Turnuva Fotoğrafları ekranı: turnuva başına fotoğraf ve
                // durum. Yalnız fotoğrafı çekebilen yetkiliye (bkz.
                // [_canPhoto]); futbolcu kendi kartında durumu görür.
                FutureBuilder<bool>(
                  future: _canPhoto,
                  builder: (context, snap) => snap.data == true
                      ? _headBtn(
                          IconButton(
                            tooltip: 'Turnuva fotoğrafları',
                            onPressed: () => PlayerLeaguePhotosScreen.open(
                              context,
                              playerId: _cardPlayerId,
                              name: widget.name,
                            ),
                            icon: const Icon(
                              Icons.photo_camera_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _headBtn(Widget child) =>
      SizedBox(width: 48, height: 44, child: Center(child: child));

  /// Bu sezonun (en yeni turnuvanın) afişi; sayılar Özet'tekiyle aynı.
  Future<void> _openSeasonPoster() async {
    final messenger = ScaffoldMessenger.of(context);
    final data = await _future;
    if (!mounted) return;
    if (data.current.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Bu sezon oynadığı bir turnuva yok.')),
      );
      return;
    }
    // Özet'te seçili turnuva; çok turnuvada "Toplam" seçiliyse Tüm Sezon.
    final entries = data.current;
    final multi = entries.length > 1;
    final selected = !multi
        ? 0
        : (_seasonTab >= 0 && _seasonTab < entries.length ? _seasonTab : -1);
    await showPlayerSeasonPoster(
      context,
      playerId: _cardPlayerId,
      name: widget.name,
      number: widget.number,
      photoUrl: widget.photoUrl,
      selected: selected,
      entries: [
        for (final e in entries)
          SeasonPosterEntry(
            seasonId: e.seasonId,
            leagueName: e.leagueName,
            leagueLogo: e.leagueLogo,
            teamId: e.teamId,
            teamName: e.teamName,
            teamLogo: e.teamLogo,
            matches: e.totals.matches,
            goals: e.totals.goals,
            assists: e.totals.assists,
            motm: _motmOn(e.seasonId) ? e.totals.motm : 0,
          ),
      ],
    );
  }

  /// Özet: künye kutuları (3×2) ve bu sezonun istatistikleri; birden çok
  /// turnuvada oynuyorsa üstte "Toplam" + turnuva logoları sekmeleri.
  Widget _summary(_PlayerCardData data) {
    final age = _ageFromBirthDate(widget.birthDate);
    final pos = widget.position.trim();
    final line =
        (pos.isEmpty || pos == '-') && widget.mainPosition.trim().isEmpty
        ? '-'
        : positionLineLabels[positionLineOf(widget.mainPosition, pos)];
    final sub = widget.subPosition.trim();

    Widget info(String label, String value, [String note = '']) => Expanded(
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.all(10),
        decoration: _panel(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _mid,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (note.isNotEmpty)
              Text(note, style: const TextStyle(color: _mid, fontSize: 11)),
          ],
        ),
      ),
    );

    Widget heading(String t) => KeskinBox.on
        // Keskin: eğik vurgu çizgisi + eğik büyük başlık.
        ? Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Transform(
                  transform: Matrix4.skewX(-0.24),
                  child: ColoredBox(
                    color: AppStyle.t.accent,
                    child: const SizedBox(width: 14, height: 5),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  t,
                  style: const TextStyle(
                    fontFamily: 'BarlowCondensed',
                    color: Colors.white,
                    fontSize: 16,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t,
              style: const TextStyle(
                color: _mid,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('KÜNYE'),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.provisional)
                info('Profil', 'Geçici', 'Esameden eklendi')
              else
                info(
                  // Yalnız yıl geldiyse (admin ve oyuncunun kendisi dışında).
                  RegExp(r'^\d{4}$').hasMatch(widget.birthDate.trim())
                      ? 'Doğum yılı'
                      : 'Doğum tarihi',
                  _birthDateText(),
                  age == null ? '' : '$age yaş',
                ),
              const SizedBox(width: 8),
              info('Boy', widget.height == null ? '-' : '${widget.height} cm'),
              const SizedBox(width: 8),
              info('Kilo', widget.weight == null ? '-' : '${widget.weight} kg'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              info('Ana mevki', line),
              const SizedBox(width: 8),
              info('Alt mevki', sub.isEmpty ? '-' : sub),
              const SizedBox(width: 8),
              info('Kullandığı ayak', data.foot.isEmpty ? '-' : data.foot),
            ],
          ),
        ),
        const SizedBox(height: 18),
        heading('BU SEZON'),
        _seasonBox(data),
      ],
    );
  }

  /// Bu sezonun istatistik kutusu (8 değer); birden çok turnuvada sekmeli.
  /// Sezonda maçın adamı tutuluyor mu (seasons.motm_tracked); bilinmiyorsa
  /// okunur, gelince yeniden çizilir.
  bool _motmOn(String seasonId) {
    final c = SeasonMotm.cached(seasonId);
    if (c != null) return c;
    SeasonMotm.tracked(seasonId).then((v) {
      if (mounted && !v) setState(() {});
    });
    return true;
  }

  Widget _seasonBox(_PlayerCardData data) {
    final entries = data.current;
    final multi = entries.length > 1;
    final sel = multi && _seasonTab < entries.length ? _seasonTab : -1;
    final _StatTotals t;
    final String caption;
    var captionLogo = '';
    if (entries.isEmpty) {
      t = data.overall;
      caption = 'Bu sezon kaydı yok · tüm turnuvalar';
    } else if (!multi || sel >= 0) {
      final e = entries[multi ? sel : 0];
      t = e.totals;
      captionLogo = e.teamLogo;
      // Çok turnuvada turnuva adı sekmede yazar; altta yalnız takım.
      caption = multi
          ? e.teamName
          : [e.leagueName, if (e.teamName.isNotEmpty) e.teamName].join(' · ');
    } else {
      t = entries.fold(const _StatTotals(), (a, e) => a + e.totals);
      caption = 'Sezon toplamı · ${entries.length} turnuva';
    }
    // Gösterilen sezon(lar)dan birinde maçın adamı tutulmuyorsa kutu yok.
    final shown = entries.isEmpty
        ? const <_CurrentEntry>[]
        : (!multi || sel >= 0)
        ? [entries[multi ? sel : 0]]
        : entries;
    final motmOn = shown.every((e) => _motmOn(e.seasonId));

    Widget tab(int index, Widget child, String label) {
      final on = sel == index;
      return Semantics(
        selected: on,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => setState(() => _seasonTab = index),
          child: Container(
            height: 48,
            constraints: const BoxConstraints(minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: on ? _tone : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Opacity(opacity: on ? 1 : 0.55, child: child),
          ),
        ),
      );
    }

    Widget logo(_CurrentEntry e) => SizedBox(
      width: 28,
      height: 28,
      child: e.leagueLogo.isEmpty
          ? const Icon(Icons.emoji_events_outlined, color: _yellow, size: 22)
          : WebSafeImage(
              url: _normalizeUrl(e.leagueLogo),
              fit: BoxFit.contain,
              isCircle: true,
              fallbackIconSize: 18,
            ),
    );

    Widget stat(String value, String label, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: KeskinBox.on
                // Keskin: dar eğik rakam.
                ? TextStyle(
                    fontFamily: 'BarlowCondensed',
                    color: color,
                    fontSize: 30,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  )
                : TextStyle(
                    color: color,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _mid,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: KeskinBox.on
          // Keskin: düz yüzey, üstte kalın vurgu çizgisi.
          ? BoxDecoration(
              color: AppStyle.t.surface,
              border: Border(
                top: BorderSide(color: AppStyle.t.accent, width: 3),
              ),
            )
          : BoxDecoration(
              color: Color.lerp(_bgDark, _tone, 0.08),
              borderRadius: AppStyle.r(14),
              border: Border.all(color: _tone.withValues(alpha: 0.3)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (multi)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: _tone.withValues(alpha: 0.3)),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    tab(
                      -1,
                      const Text(
                        'Toplam',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      'Toplam',
                    ),
                    for (var i = 0; i < entries.length; i++)
                      tab(
                        i,
                        sel == i
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  logo(entries[i]),
                                  const SizedBox(width: 8),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 190,
                                    ),
                                    child: Text(
                                      entries[i].leagueName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : logo(entries[i]),
                        '${entries[i].leagueName}, ${entries[i].teamName}',
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  child: Row(
                    children: [
                      if (captionLogo.isNotEmpty) ...[
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: WebSafeImage(
                            url: _normalizeUrl(captionLogo),
                            fit: BoxFit.contain,
                            fallbackIconSize: 14,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFC9D1E2),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    stat('${t.matches}', 'Maç', Colors.white),
                    stat('${t.starts}', 'İlk 11', Colors.white),
                    stat("${t.minutes}'", 'Dakika', Colors.white),
                    if (motmOn) stat('${t.motm}', 'Maçın adamı', _yellow),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    stat('${t.goals}', 'Gol', _tone),
                    stat('${t.assists}', 'Asist', _purple),
                    stat('${t.yellow}', 'Sarı kart', _yellow),
                    stat('${t.red}', 'Kırmızı kart', _red),
                  ],
                ),
                // Kaleci: esamede kaleci olarak oynadığı maç sayıları ve
                // kurtarışlar (önemli an taranan turnuvada).
                if (t.hasKeeper) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      stat('${t.keeperMatches}', 'Kalede maç', Colors.white),
                      stat('${t.cleanSheets}', 'Gol yemeden', _tone),
                      if (t.savesOn || t.saves > 0)
                        stat('${t.saves}', 'Kurtarış', _saveBlue)
                      else
                        const Spacer(),
                      const Spacer(),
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

  Widget _emptyPanel(String text) => Container(
    padding: const EdgeInsets.all(18),
    decoration: _panel(),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: _mid),
    ),
  );

  static const _assistIcon = 'assets/images/assist.png';

  Widget _cardRect(Color c) => Container(
    width: 10,
    height: 14,
    decoration: BoxDecoration(color: c, borderRadius: AppStyle.r(2)),
  );

  Widget _countIcon(Widget icon, int n, String label) => Semantics(
    label: n > 1 ? '$n $label' : label,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        if (n > 1)
          Text(
            '×$n',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
      ],
    ),
  );

  Future<void> _openMatch(String id) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final isAdmin = AppSession.of(context).value.isAdmin;
    try {
      final row = await _sb.from('matches').select().eq('id', id).single();
      if (!mounted) return;
      await nav.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'MatchDetailsScreen'),
          builder: (_) => StyleScope(
            child: MatchDetailsScreen(
              match: MatchModel.fromMap(row, id),
              isAdmin: isAdmin,
            ),
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Maç açılamadı: $e')));
    }
  }

  /// Maçlar: oynadığı maçlar (bu sezon; sezonu yoksa tümü), üstte "Tümü" +
  /// turnuva logoları süzgeci. Satır: tarih, skor, katkı ikonları, dakika,
  /// sonuç; dokununca maç detayı.
  Widget _matchesTab(_PlayerCardData data) {
    final entries = data.current;
    final seasons = {for (final e in entries) e.seasonId};
    final sel = entries.length > 1 && _matchFilter < entries.length
        ? _matchFilter
        : -1;
    final rows = [
      for (final m in data.matches)
        if (seasons.isEmpty ||
            (sel >= 0
                ? m.seasonId == entries[sel].seasonId
                : seasons.contains(m.seasonId)))
          m,
    ];
    var w = 0, d = 0, l = 0;
    for (final m in rows) {
      switch (m.result) {
        case 'G':
          w++;
        case 'B':
          d++;
        case 'M':
          l++;
      }
    }

    Widget filterTab(int index, Widget child, String label) {
      final on = sel == index;
      return Semantics(
        selected: on,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => setState(() => _matchFilter = index),
          child: Container(
            height: 48,
            constraints: const BoxConstraints(minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: on ? _tone : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Opacity(opacity: on ? 1 : 0.55, child: child),
          ),
        ),
      );
    }

    Widget logo(_CurrentEntry e) => SizedBox(
      width: 28,
      height: 28,
      child: e.leagueLogo.isEmpty
          ? const Icon(Icons.emoji_events_outlined, color: _yellow, size: 22)
          : WebSafeImage(
              url: _normalizeUrl(e.leagueLogo),
              fit: BoxFit.contain,
              isCircle: true,
              fallbackIconSize: 18,
            ),
    );

    Widget teamLine(String name, String logoUrl, int? score, bool mine) {
      final style = TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: mine ? FontWeight.w800 : FontWeight.w500,
      );
      return Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: logoUrl.isEmpty
                ? const Icon(Icons.shield_outlined, color: _mid, size: 14)
                : WebSafeImage(
                    url: _normalizeUrl(logoUrl),
                    fit: BoxFit.contain,
                    fallbackIconSize: 12,
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(height: 1.15),
            ),
          ),
          const SizedBox(width: 8),
          Text(score == null ? '-' : '$score', style: style),
        ],
      );
    }

    Widget row(_MatchRow m) {
      final t = m.totals;
      final res = m.result;
      final resColor = res == 'G'
          ? const Color(0xFF1F9D63)
          : res == 'M'
          ? const Color(0xFFD9434B)
          : const Color(0xFF6B7489);
      return InkWell(
        onTap: () => _openMatch(m.id),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.date == null
                          ? '-'
                          : DateFormat('dd.MM').format(m.date!),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (m.week != null && m.week! > 0)
                      Text(
                        '${m.week}. hf',
                        style: const TextStyle(color: _mid, fontSize: 11),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  children: [
                    teamLine(
                      m.home,
                      m.homeLogo,
                      m.homeScore,
                      m.mineHome == true,
                    ),
                    const SizedBox(height: 4),
                    teamLine(
                      m.away,
                      m.awayLogo,
                      m.awayScore,
                      m.mineHome == false,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Sabit genişlik: skorlar ikon sayısından bağımsız aynı
              // sütunda durur.
              SizedBox(
                width: 62,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (t.goals > 0)
                      _countIcon(
                        const Icon(
                          Icons.sports_soccer_rounded,
                          color: Colors.white,
                          size: 15,
                        ),
                        t.goals,
                        'gol',
                      ),
                    if (t.assists > 0)
                      _countIcon(
                        Image.asset(_assistIcon, width: 17, height: 17),
                        t.assists,
                        'asist',
                      ),
                    if (t.yellow > 0)
                      Semantics(label: 'Sarı kart', child: _cardRect(_yellow)),
                    if (t.red > 0)
                      Semantics(label: 'Kırmızı kart', child: _cardRect(_red)),
                    if (t.motm > 0 && _motmOn(m.seasonId))
                      const Icon(
                        Icons.star_rounded,
                        color: _yellow,
                        size: 17,
                        semanticLabel: 'Maçın adamı',
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: AppStyle.r(6),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  "${t.minutes}'",
                  style: const TextStyle(
                    color: Color(0xFFC9D1E2),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                // Keskin: sonuç kutusu eğik.
                transform: KeskinBox.on ? Matrix4.skewX(-0.24) : null,
                transformAlignment: Alignment.center,
                decoration: BoxDecoration(
                  color: resColor,
                  borderRadius: AppStyle.r(7),
                ),
                child: Text(
                  res ?? '-',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontStyle: KeskinBox.on ? FontStyle.italic : null,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entries.length > 1)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    filterTab(
                      -1,
                      const Text(
                        'Tümü',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      'Tümü',
                    ),
                    for (var i = 0; i < entries.length; i++)
                      filterTab(
                        i,
                        sel == i
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  logo(entries[i]),
                                  const SizedBox(width: 8),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 190,
                                    ),
                                    child: Text(
                                      entries[i].leagueName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : logo(entries[i]),
                        entries[i].leagueName,
                      ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Oynadığı maçlar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (rows.isNotEmpty)
                  Text(
                    '${w}G · ${d}B · ${l}M',
                    style: const TextStyle(
                      color: _mid,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 4, 14, 18),
              child: Text(
                'Henüz oynadığı maç yok.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _mid),
              ),
            )
          else
            for (final m in rows) row(m),
        ],
      ),
    );
  }

  /// Kariyer: sezon yılı + takım satırları (turnuvadan bağımsız), altta
  /// toplam. Sütunlar: maç, ilk 11, gol, asist, sarı, kırmızı.
  Widget _careerTab(_PlayerCardData data) {
    final rows = data.career;
    if (rows.isEmpty) return _emptyPanel('Henüz kariyer verisi yok.');
    const colW = 26.0;
    Widget cell(Widget child) => SizedBox(
      width: colW,
      child: Center(child: child),
    );
    Widget num(int v, {bool bold = false}) => cell(
      Text(
        '$v',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    List<Widget> nums(_StatTotals t, {bool bold = false}) => [
      num(t.matches, bold: bold),
      num(t.starts, bold: bold),
      num(t.goals, bold: bold),
      num(t.assists, bold: bold),
      num(t.yellow, bold: bold),
      num(t.red, bold: bold),
    ];
    Widget head(Widget icon, String tip) =>
        cell(Tooltip(message: tip, child: icon));

    final header = Container(
      color: Colors.white.withValues(alpha: 0.05),
      padding: const EdgeInsets.fromLTRB(8, 12, 6, 12),
      child: Row(
        children: [
          const SizedBox(
            width: 40,
            child: Text(
              'Sezon',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Expanded(
            child: Text(
              'Takım',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          head(
            const Icon(
              Icons.checkroom_rounded,
              color: Colors.white70,
              size: 18,
            ),
            'Maç',
          ),
          head(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70, width: 1.4),
                borderRadius: AppStyle.r(3),
              ),
              child: const Text(
                '11',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            'İlk 11',
          ),
          head(
            const Icon(
              Icons.sports_soccer_rounded,
              color: Colors.white70,
              size: 17,
            ),
            'Gol',
          ),
          head(Image.asset(_assistIcon, width: 18, height: 18), 'Asist'),
          head(_cardRect(_yellow), 'Sarı kart'),
          head(_cardRect(_red), 'Kırmızı kart'),
        ],
      ),
    );

    Widget line(_CareerRow c) => Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 6, 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              c.year,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SizedBox(
            width: 22,
            height: 22,
            child: c.teamLogo.isEmpty
                ? const Icon(Icons.shield_outlined, color: _mid, size: 20)
                : WebSafeImage(
                    url: _normalizeUrl(c.teamLogo),
                    fit: BoxFit.contain,
                    fallbackIconSize: 16,
                  ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              // Uzun ad alt satıra iner (kesilmez).
              c.teamName.isEmpty ? '-' : c.teamName,
              maxLines: 2,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ...nums(c.totals),
        ],
      ),
    );

    final total = rows.fold(const _StatTotals(), (a, c) => a + c.totals);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          for (final c in rows) line(c),
          Container(
            color: Colors.white.withValues(alpha: 0.05),
            padding: const EdgeInsets.fromLTRB(8, 12, 6, 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Toplam',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ...nums(total, bold: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerCardData {
  const _PlayerCardData({
    required this.overall,
    required this.tournaments,
    this.current = const [],
    this.foot = '',
    this.matches = const [],
    this.career = const [],
    this.saveIds = const {},
  });

  /// Kaleci olarak yaptığı onaylı kurtarışların an kimlikleri (anın oyuncusu
  /// şutu çeken olsa da).
  final Set<String> saveIds;

  /// Oynadığı bitmiş maçlar, en yeni üstte.
  final List<_MatchRow> matches;

  /// Kariyer: sezon yılı + takım satırları, en yeni üstte.
  final List<_CareerRow> career;

  final _StatTotals overall;
  final List<_TournamentNode> tournaments;

  /// Bu sezon oynadığı turnuvalar (aktif sezonlar), en yenisi önde.
  final List<_CurrentEntry> current;

  /// Kullandığı ayak.
  final String foot;

  factory _PlayerCardData.empty() => const _PlayerCardData(
    overall: _StatTotals(),
    tournaments: <_TournamentNode>[],
  );
}

/// Bu sezonun bir turnuvası: Özet'te sekme, üstte takım arması.
class _CurrentEntry {
  const _CurrentEntry({
    required this.seasonId,
    required this.leagueName,
    required this.leagueLogo,
    required this.teamId,
    required this.teamName,
    required this.teamLogo,
    required this.sortKey,
    required this.totals,
  });

  final String seasonId;
  final String leagueName;
  final String leagueLogo;
  final String teamId;
  final String teamName;
  final String teamLogo;
  final String sortKey;
  final _StatTotals totals;
}

/// [_PlayerCardState._loadStats] sonucu: sezon ve maç bazında sayılar.
class _StatsLoad {
  const _StatsLoad({
    required this.bySeason,
    required this.byMatch,
    required this.played,
    required this.seasonByMatch,
    required this.teamByMatch,
    required this.fallbackSeasons,
  });

  final Map<String, _StatTotals> bySeason;
  final Map<String, _StatTotals> byMatch;

  /// Oynadığı bitmiş maçlar.
  final Set<String> played;
  final Map<String, String> seasonByMatch;
  final Map<String, String> teamByMatch;

  /// Sayıları maç olaylarından değil player_season_stats'tan gelen sezonlar.
  final Set<String> fallbackSeasons;
}

/// Oyuncu kartı › Maçlar satırı.
class _MatchRow {
  const _MatchRow({
    required this.id,
    required this.seasonId,
    required this.date,
    required this.week,
    required this.home,
    required this.away,
    this.homeLogo = '',
    this.awayLogo = '',
    required this.homeScore,
    required this.awayScore,
    required this.mineHome,
    required this.totals,
  });

  final String id;
  final String seasonId;
  final DateTime? date;
  final int? week;
  final String home;
  final String away;
  final String homeLogo;
  final String awayLogo;
  final int? homeScore;
  final int? awayScore;

  /// Oyuncunun takımı ev sahibi mi (bilinmiyorsa null).
  final bool? mineHome;
  final _StatTotals totals;

  /// G / B / M; skor ya da takım bilinmiyorsa null.
  String? get result {
    final hs = homeScore, as = awayScore, h = mineHome;
    if (hs == null || as == null || h == null) return null;
    final mine = h ? hs : as, other = h ? as : hs;
    return mine > other
        ? 'G'
        : mine < other
        ? 'M'
        : 'B';
  }
}

/// Oyuncu kartı › Kariyer satırı (sezon yılı + takım).
class _CareerRow {
  const _CareerRow({
    required this.year,
    required this.teamName,
    required this.teamLogo,
    required this.totals,
  });

  final String year;
  final String teamName;
  final String teamLogo;
  final _StatTotals totals;
}

/// Oyuncu kartı › Goller satırı.
class _GoalClip {
  const _GoalClip({
    required this.id,
    required this.videoId,
    required this.startSec,
    required this.endSec,
    required this.minute,
    this.addedMinute,
    required this.description,
    this.clipUrl,
    this.storyUrl,
    required this.home,
    required this.away,
    required this.homeScore,
    required this.awayScore,
    required this.date,
    required this.week,
    required this.league,
    this.kind = '',
  });

  /// Önemli anda görünen ad ("Kurtarış", "Önemli An"); golde boş.
  final String kind;

  bool get isSave => kind == 'Kurtarış';

  final String id;
  final String videoId;
  final int startSec;
  final int endSec;
  final int? minute;
  final int? addedMinute;
  final String description;

  /// MP4 hâli (yatay) ve Instagram hikâyesi (9:16); üretilmediyse null.
  final String? clipUrl;
  final String? storyUrl;
  final String home;
  final String away;
  final int? homeScore;
  final int? awayScore;
  final DateTime? date;
  final int? week;
  final String league;
}

class _TournamentNode {
  _TournamentNode({required this.name, required this.seasons});

  final String name;
  final List<_SeasonNode> seasons;
}

class _SeasonNode {
  const _SeasonNode({
    required this.name,
    required this.sortKey,
    required this.totals,
    this.teams = const [],
  });

  final String name;
  final String sortKey;
  final _StatTotals totals;
  final List<String> teams;
}

class _StarPhotos {
  const _StarPhotos({required this.urls, required this.public});

  final List<String> urls;

  /// Fotoğraf izni var mı (yoksa yalnız sahibi görür).
  final bool public;
}

class _StatTotals {
  const _StatTotals({
    this.matches = 0,
    this.goals = 0,
    this.assists = 0,
    this.yellow = 0,
    this.red = 0,
    this.motm = 0,
    this.starts = 0,
    this.minutes = 0,
    this.keeperMatches = 0,
    this.cleanSheets = 0,
    this.saves = 0,
    this.savesOn = false,
  });

  final int matches;
  final int goals;
  final int assists;
  final int yellow;
  final int red;
  final int motm;

  /// İlk 11'de başladığı maç sayısı (esameden).
  final int starts;

  /// Oynadığı dakika: ilk 11 / oyuna giriş ile oyundan çıkış ya da kırmızı
  /// kart arası; maç süresi sezonun devre süresinin iki katı.
  final int minutes;

  /// Esamede kaleci olarak başladığı bitmiş maçlar (player_keeper_stats).
  final int keeperMatches;

  /// Kaleci olarak başlayıp takımının gol yemediği maçlar (hükmen hariç).
  final int cleanSheets;

  /// Onaylı kurtarışlar: o dakikada kalede olduğu anlar.
  final int saves;

  /// Sezonda önemli an taranıyor mu (onaylı an var): yoksa Kurtarış
  /// gösterilmez (video yayını olmayan turnuvada hep 0 olurdu).
  final bool savesOn;

  /// Kaleci sayıları var mı (kartta kaleci satırı).
  bool get hasKeeper => keeperMatches > 0 || saves > 0;

  _StatTotals operator +(_StatTotals other) {
    return _StatTotals(
      matches: matches + other.matches,
      goals: goals + other.goals,
      assists: assists + other.assists,
      yellow: yellow + other.yellow,
      red: red + other.red,
      motm: motm + other.motm,
      starts: starts + other.starts,
      minutes: minutes + other.minutes,
      keeperMatches: keeperMatches + other.keeperMatches,
      cleanSheets: cleanSheets + other.cleanSheets,
      saves: saves + other.saves,
      savesOn: savesOn || other.savesOn,
    );
  }
}

/// Oyuncu kartındaki kimlik menüsü: onaylı değilse "Kimliği okut" (giriş
/// yapan herkes, uygulamada); onaylıysa admin ve kurucu başkana "Onayı
/// kaldır". Menüde seçenek yoksa görünmez.
class _IdentityMenu extends StatefulWidget {
  const _IdentityMenu({required this.playerId, required this.playerName});

  final String playerId;
  final String playerName;

  @override
  State<_IdentityMenu> createState() => _IdentityMenuState();
}

class _IdentityMenuState extends State<_IdentityMenu> {
  bool _verified = false;
  bool _canUnverify = false;
  bool _ready = false;

  bool get _loggedIn {
    final u = Me.user;
    return u != null && !u.isAnonymous;
  }

  @override
  void initState() {
    super.initState();
    IdentityService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    IdentityService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!_loggedIn) return;
    try {
      final v = await IdentityService.isVerified(widget.playerId);
      final can = v && await IdentityService.canUnverify(widget.playerId);
      if (!mounted) return;
      setState(() {
        _verified = v;
        _canUnverify = can;
        _ready = true;
      });
    } catch (_) {}
  }

  Future<void> _unverify() async {
    final own = AppSession.of(context).value.playerId == widget.playerId;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Onayı kaldır',
      message: own
          ? 'Onaylı profilinizi kaldırmak istediğinize emin misiniz? '
                'Kimliğinizi yeniden okutana kadar profiliniz onaysız görünür.'
          : '${widget.playerName} profilinin onayını kaldırmak istediğinize '
                'emin misiniz? Kimlik yeniden okutulana kadar profil onaysız '
                'görünür.',
      confirmLabel: 'KALDIR',
      cancelLabel: 'VAZGEÇ',
      icon: Icons.gpp_bad_outlined,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await IdentityService.unverify(widget.playerId);
      messenger.showSnackBar(
        const SnackBar(content: Text('Kimlik onayı kaldırıldı.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(IdentityService.errorText(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Seçenek yoksa yalnız onay rozeti (onaysızsa hiçbir şey).
    final badge = VerifiedBadgeFor(
      playerId: widget.playerId,
      size: 28,
      leading: 0,
    );
    // Onaysız profilde hiçbir simge yok; kimlik menüden okutulur.
    if (!_ready || !_verified || !_canUnverify) return badge;
    if (!IdentityAccess.visibleIn(context)) return badge;
    // Dokununca doğrudan onay kaldırma sorusu açılır.
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: _unverify,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: _bgDark,
          shape: BoxShape.circle,
          border: Border.all(color: _bgDark, width: 1),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.verified_rounded,
          color: IdentityService.isIbraz(widget.playerId)
              ? kIbrazOrange
              : kVerifiedBlue,
          size: 26,
        ),
      ),
    );
  }
}
