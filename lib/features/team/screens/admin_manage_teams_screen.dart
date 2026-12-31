import 'dart:async';
import 'dart:math';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/services/panel_scope.dart';
import '../../../core/services/image_upload_service.dart';
import '../services/interfaces/i_team_service.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/team_crest.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/utils/team_kits.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/crest_palette.dart';
import '../../share/match_poster_designs.dart';

import 'package:football_tournament/core/widgets/picked_image.dart';

import 'team_squad_screen.dart';
import '../../../core/utils/instagram_handle.dart';
import '../../../core/utils/reveal_search.dart';
import '../../../core/widgets/list_filter.dart';
import '../../auth/widgets/phone_input.dart';
import '../../../core/services/app_accent.dart';

import 'package:football_tournament/core/utils/db_error_text.dart';

import '../../../core/widgets/style_kit.dart';

class AdminManageTeamsScreen extends StatefulWidget {
  const AdminManageTeamsScreen({
    super.key,
    this.initialLeagueId,
    this.lockLeagueSelection = false,
  });

  final String? initialLeagueId;
  final bool lockLeagueSelection;

  @override
  State<AdminManageTeamsScreen> createState() => _AdminManageTeamsScreenState();
}

class _AdminManageTeamsScreenState extends State<AdminManageTeamsScreen> {
  final ITeamService _teamService = ServiceLocator.teamService;
  String _searchQuery = '';
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  /// Arama kutusu: sağ alttaki arama düğmesiyle açılır.
  bool _searchOpen = false;
  final _picker = ImagePicker();
  final _imageUploadService = SupabaseImageUploadService();
  Future<List<Map<String, dynamic>>>? _teamsFuture;

  /// Etkin sezon üyelikleri (liste okunurken yüklenir).
  PanelMemberships? _mem;

  /// Filtre seçimi (bölüm → değer; yoksa bölümün varsayılanı).
  Map<String, String> _filter = const {};

  List<ListFilterSection> _sections(
    bool isAdmin,
    List<Map<String, dynamic>> all,
    Map<String, String> v,
  ) {
    final mem = _mem;
    if (mem == null) return const [];
    // Takım başka turnuvada da oynuyorsa o turnuva filtrede çıkmaz:
    // kurucu / bölge sorumlusu yalnız kendi turnuvalarını ve sezonlarını
    // görür.
    final session = AppSession.of(context).value;
    final allowed = session.panelLeagueIds;
    final leagueIds =
        <String>{
          for (final t in all) ...mem.leaguesOf(mem.teams[t['id'].toString()]),
        }.where((id) => allowed == null || allowed.contains(id)).toList()..sort(
          (a, b) => (mem.leagues[a] ?? '').compareTo(mem.leagues[b] ?? ''),
        );
    // Tek turnuva varsa (ör. kurucu başkan) sezonlar o turnuvadan.
    final picked = v['league'] ?? 'all';
    final league = picked == 'all' && leagueIds.length == 1
        ? leagueIds.first
        : picked;
    final seasonIds = [
      for (final e in mem.seasons.entries)
        if (e.value.league == league &&
            _seasonInScope(session, e.key, e.value.league) &&
            all.any(
              (t) => mem.teams[t['id'].toString()]?.contains(e.key) ?? false,
            ))
          e.key,
    ]..sort((a, b) => (mem.seasons[b]!.name).compareTo(mem.seasons[a]!.name));
    return [
      if (isAdmin)
        const ListFilterSection(
          key: 'state',
          label: 'Durum',
          options: [('in', 'Turnuvada'), ('free', 'Boşta'), ('all', 'Tümü')],
          defaultValue: 'in',
          hint: 'Boşta: hiçbir etkin turnuva sezonunda olmayan takım.',
        ),
      if (leagueIds.length > 1)
        ListFilterSection(
          key: 'league',
          label: 'Turnuva',
          dropdown: true,
          options: [
            ('all', 'Tüm turnuvalar'),
            for (final id in leagueIds) (id, mem.leagues[id] ?? id),
          ],
          defaultValue: 'all',
        ),
      if (seasonIds.length > 1 ||
          (leagueIds.length <= 1 && seasonIds.isNotEmpty))
        ListFilterSection(
          key: 'season',
          label: 'Sezon',
          dropdown: true,
          options: [
            ('all', 'Tüm sezonlar'),
            for (final id in seasonIds) (id, mem.seasons[id]!.name),
          ],
          defaultValue: 'all',
        ),
    ];
  }

  bool _matchesFilter(
    bool isAdmin,
    Map<String, dynamic> t,
    Map<String, String> v,
  ) {
    final mem = _mem;
    if (mem == null) return true;
    final seasons = mem.teams[t['id'].toString()];
    final inSeason = seasons != null && seasons.isNotEmpty;
    final state = v['state'] ?? (isAdmin ? 'in' : 'all');
    if (state == 'in' && !inSeason) return false;
    if (state == 'free' && inSeason) return false;
    final league = v['league'] ?? 'all';
    if (league != 'all' && !mem.leaguesOf(seasons).contains(league)) {
      return false;
    }
    final season = v['season'] ?? 'all';
    if (season != 'all' && !(seasons?.contains(season) ?? false)) return false;
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Oturum (yetki kapsamı) bağlamdan okunduğu için initState yerine burada.
    _teamsFuture ??= _fetchTeamsOnce();
  }

  /// Takımlar + sorumlu telefonları + kaç sezonda yer aldıkları (liste
  /// kartları için; toplam 3 sorgu).
  Future<List<Map<String, dynamic>>> _fetchTeamsOnce() async {
    final client = Supabase.instance.client;
    // Kurucu / bölge sorumlusu yalnızca kendi takımlarını görür.
    final session = AppSession.of(context).value;
    final scope = await Future.wait<Object?>([
      PanelScope.teamIds(session),
      // Etkin sezon üyelikleri: Turnuvada / Boşta, turnuva ve sezon filtresi.
      PanelMemberships.load(),
    ]);
    final allowed = scope[0] as Set<String>?;
    _mem = scope[1] as PanelMemberships;
    // Satır sınırı (1000) aşılmasın: kapsamlı kullanıcıda yalnız kendi
    // takımları, admin'de sayfa sayfa.
    final res = <dynamic>[];
    if (allowed != null) {
      final ids = allowed.toList();
      for (var i = 0; i < ids.length; i += 150) {
        res.addAll(
          await client
              .from('teams')
              .select()
              .inFilter(
                'id',
                ids.sublist(i, i + 150 > ids.length ? ids.length : i + 150),
              ),
        );
      }
    } else {
      for (var from = 0; ; from += 1000) {
        final page = await client
            .from('teams')
            .select()
            .order('id')
            .range(from, from + 999);
        res.addAll(page);
        if (page.length < 1000) break;
      }
    }
    final teams =
        res
            .map((e) => Map<String, dynamic>.from((e as Map)))
            .where(
              (t) => allowed == null || allowed.contains(t['id'].toString()),
            )
            .toList()
          ..sort(
            (a, b) => _trCompare(
              (a['name'] ?? '').toString(),
              (b['name'] ?? '').toString(),
            ),
          );

    final seasonCounts = <String, int>{};
    // Sorumlu telefonu ayrı tabloda; yalnız yönetilebilen takımlar döner.
    final managerPhones = <String, String>{};
    // Sorumlusu henüz hesap açmamış takımlar.
    final pendingAccounts = <String>{};
    await Future.wait([
      client.from('season_teams').select('team_id').then((rows) {
        for (final r in rows) {
          final tid = (r['team_id'] ?? '').toString();
          seasonCounts[tid] = (seasonCounts[tid] ?? 0) + 1;
        }
      }),
      client.from('team_manager_contacts').select('team_id, phone_raw10').then((
        rows,
      ) {
        for (final r in rows) {
          managerPhones[(r['team_id'] ?? '').toString()] =
              (r['phone_raw10'] ?? '').toString();
        }
      }),
      client.rpc('team_manager_pending_accounts').then((rows) {
        for (final r in (rows as List? ?? const [])) {
          pendingAccounts.add(r.toString());
        }
      }),
    ]);

    for (final t in teams) {
      final id = (t['id'] ?? '').toString();
      t['manager_name'] = (t['manager_name'] ?? '').toString().trim();
      t['manager_phone'] = managerPhones[id] ?? '';
      t['manager_pending'] = pendingAccounts.contains(id);
      t['season_count'] = seasonCounts[id] ?? 0;
    }
    return teams;
  }

  /// Arama için küçük harf; i / ı / İ / I eşdeğer sayılır.
  String _toTurkishLow(String input) {
    return input.replaceAll('İ', 'i').toLowerCase().replaceAll('ı', 'i');
  }

  static String _trUpper(String s) =>
      s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

  static const _trAlphabet = 'abcçdefgğhıijklmnoöprsştuüvyz';

  /// Türk alfabesine göre sıralama (Ç, Ğ, İ, Ö, Ş, Ü doğru yerde).
  static int _trCompare(String a, String b) {
    String low(String s) =>
        s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase().trim();
    final x = low(a);
    final y = low(b);
    final n = x.length < y.length ? x.length : y.length;
    for (var i = 0; i < n; i++) {
      if (x[i] == y[i]) continue;
      final ix = _trAlphabet.indexOf(x[i]);
      final iy = _trAlphabet.indexOf(y[i]);
      if (ix >= 0 && iy >= 0) return ix.compareTo(iy);
      if (ix >= 0) return 1; // rakam / sembol önce
      if (iy >= 0) return -1;
      return x[i].compareTo(y[i]);
    }
    return x.length.compareTo(y.length);
  }

  bool _matchesTeamSearch(Map<String, dynamic> data) {
    final q = _searchQuery.trim();
    if (q.isEmpty) return true;
    String read(dynamic v) => (v ?? '').toString();
    return _toTurkishLow(read(data['name'])).contains(q) ||
        _toTurkishLow(read(data['manager_name'])).contains(q);
  }

  String _friendlyLoadError(Object? error) {
    final s = (error ?? '').toString();
    final lower = s.toLowerCase();
    if (lower.contains('permission-denied')) {
      return 'Yetki hatası. Giriş yapıldı mı ve kullanıcı yetkisi doğru mu kontrol edin.\n\n$s';
    }
    if (lower.contains('unavailable') || lower.contains('network')) {
      return 'Bağlantı hatası. İnternet bağlantısını kontrol edin.\n\n$s';
    }
    return s;
  }

  /// Sezon kullanıcının kapsamında mı: admin hepsi; kurucu kendi
  /// turnuvalarının, bölge sorumlusu bölgesinin bulunduğu sezonlar.
  static bool _seasonInScope(
    AppSessionState s,
    String seasonId,
    String leagueId,
  ) =>
      s.canManageLeague(leagueId) ||
      s.ownedRegions.any((r) => r.seasonId == seasonId);

  /// Takımın kadro ekranı (sezona bağlı); sezon sorulmadan açılır.
  Future<void> _openSquad(
    BuildContext ctx, {
    required String teamId,
    required String teamName,
    required String logoUrl,
  }) async {
    final sb = Supabase.instance.client;
    List<_SquadSeason> seasons;
    try {
      final links = await sb
          .from('season_teams')
          .select('season_id')
          .eq('team_id', teamId);
      final ids = {for (final r in links) (r['season_id'] ?? '').toString()}
        ..remove('');
      final rows = ids.isEmpty
          ? const <Map<String, dynamic>>[]
          : await sb
                .from('seasons')
                .select('id, name, season_year, start_date, league_id')
                .inFilter('id', ids.toList())
                .order('start_date', ascending: false);
      final leagueIds = {
        for (final r in rows) (r['league_id'] ?? '').toString(),
      }..remove('');
      final leagueNames = <String, String>{};
      if (leagueIds.isNotEmpty) {
        final ls = await sb
            .from('leagues')
            .select('id, name')
            .inFilter('id', leagueIds.toList());
        for (final l in ls) {
          leagueNames[(l['id'] ?? '').toString()] = (l['name'] ?? '')
              .toString()
              .trim();
        }
      }
      // Kurucu / bölge sorumlusu: kadro kendi turnuvasının sezonunda açılır
      // (takım başka turnuvada da oynuyor olabilir).
      final session = ctx.mounted ? AppSession.of(ctx).value : null;
      final scoped = [
        for (final r in rows)
          if (session == null ||
              _seasonInScope(
                session,
                (r['id'] ?? '').toString(),
                (r['league_id'] ?? '').toString(),
              ))
            r,
      ];
      seasons = [
        for (final r in scoped.isEmpty ? rows : scoped)
          _SquadSeason(
            id: (r['id'] ?? '').toString(),
            name: (r['name'] ?? '').toString().trim(),
            year:
                (r['season_year'] as num?)?.toInt() ??
                DateTime.tryParse((r['start_date'] ?? '').toString())?.year ??
                0,
            league: leagueNames[(r['league_id'] ?? '').toString()] ?? '',
          ),
      ];
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(
          ctx,
        ).showSnackBar(SnackBar(content: Text('Sezonlar okunamadı: $e')));
      }
      return;
    }
    if (!ctx.mounted) return;
    if (seasons.isEmpty) {
      await showAdminInfoDialog(
        context: ctx,
        title: 'Kadro',
        message:
            'Takım henüz bir sezona eklenmemiş. Kadro, takım bir sezona '
            'eklendikten sonra düzenlenebilir.',
        icon: Icons.info_outline_rounded,
        iconColor: kAdminAccent,
      );
      return;
    }
    // Seçim sorulmaz: içinde bulunulan yılın sezonu (yoksa en yeni yıl),
    // o yılın turnuvalarından adı alfabetik ilk olan. Kadro ekranında sezon
    // ve turnuva değiştirilebilir.
    final years = {for (final s in seasons) s.year};
    final now = DateTime.now().year;
    final year = years.contains(now) ? now : years.reduce(max);
    final inYear = seasons.where((s) => s.year == year).toList()
      ..sort(
        (a, b) => a.league.toLowerCase().compareTo(b.league.toLowerCase()),
      );
    final season = inYear.first;
    if (!ctx.mounted) return;
    await Navigator.of(ctx).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => StyleScope(
          child: TeamSquadScreen(
            teamId: teamId,
            tournamentId: season.id,
            teamName: teamName,
            teamLogoUrl: logoUrl,
          ),
        ),
      ),
    );
  }

  /// Takım sorumlusu: Kadrodan Seç (futbolcu kaydına bağlanır) ya da Yeni
  /// Kişi (telefon + ad). Kadro, takım kayıtlıysa sunucudan okunur.
  Future<({String phone, String name, String? playerId})?> _editManager({
    required String phone,
    required String name,
    String? teamId,
    String title = 'Takım Sorumlusu',
  }) async {
    var roster = const <Map<String, dynamic>>[];
    if ((teamId ?? '').isNotEmpty) {
      try {
        final rows = await Supabase.instance.client.rpc(
          'team_manager_roster',
          params: {'p_team_id': teamId},
        );
        roster = [
          for (final r in rows as List) Map<String, dynamic>.from(r as Map),
        ];
      } catch (_) {
        // Kadro okunamazsa yalnız Yeni Kişi.
      }
      if (!mounted) return null;
    }
    // 0: Kadrodan Seç, 1: Yeni Kişi.
    var mode = roster.isNotEmpty && phone.isEmpty ? 0 : 1;
    Map<String, dynamic>? pickedPlayer;
    final phoneCtrl = TextEditingController(
      text: PhoneMaskFormatter.formatFromRaw(phone),
    );
    final nameCtrl = TextEditingController(text: name);
    var lookedUp = '';
    var found = false;
    var looking = false;

    final result =
        await showDialog<({String phone, String name, String? playerId})>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setState) {
              final raw = normalizePhoneToRaw10(phoneCtrl.text);
              final phoneOk = RegExp(r'^5\d{9}$').hasMatch(raw);

              Future<void> lookup() async {
                lookedUp = raw;
                setState(() => looking = true);
                String? hit;
                try {
                  final res = await Supabase.instance.client.rpc(
                    'lookup_person_by_phone',
                    params: {'p_phone': raw},
                  );
                  if (res is Map) hit = (res['name'] ?? '').toString().trim();
                } catch (_) {
                  // Sorgu başarısızsa ad elle yazılabilir.
                }
                // Bu arada telefon değiştiyse eski sonuç yazılmaz.
                if (!ctx.mounted || lookedUp != raw) return;
                setState(() {
                  looking = false;
                  found = (hit ?? '').isNotEmpty;
                  if (found) nameCtrl.text = hit!;
                });
              }

              // Telefon tamamlanınca bir kez sorulur; değişince ad sıfırlanır.
              if (phoneOk && lookedUp != raw && !looking) {
                Future.microtask(lookup);
              } else if (!phoneOk && lookedUp.isNotEmpty) {
                lookedUp = '';
                if (found) nameCtrl.clear();
                found = false;
              }

              final pickedHasPhone = pickedPlayer?['has_phone'] == true;
              final ready = mode == 0
                  ? pickedPlayer != null && (pickedHasPhone || phoneOk)
                  : phoneOk &&
                        lookedUp == raw &&
                        !looking &&
                        nameCtrl.text.trim().length >= 3;
              return Dialog(
                backgroundColor: Colors.transparent,
                insetPadding: const EdgeInsets.symmetric(horizontal: 24),
                child: AdminDialogCloseOverlay(
                  onClose: () => Navigator.pop(ctx),
                  child: Container(
                    padding: const EdgeInsets.all(22),
                    decoration: adminDialogDecoration(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AdminDialogHeader(
                          icon: Icons.badge_outlined,
                          title: title,
                          subtitle:
                              'Önce telefonu yazın. Kayıtlı kişinin adı '
                              'kendiliğinden gelir. Kişi bu telefonla kayıt olup '
                              'onaylandığında takımı yönetebilir.',
                        ),
                        const SizedBox(height: 16),
                        if (roster.isNotEmpty) ...[
                          Row(
                            children: [
                              for (final (i, label) in const [
                                (0, 'Kadrodan Seç'),
                                (1, 'Yeni Kişi'),
                              ]) ...[
                                if (i > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: _modeChip(
                                    label,
                                    mode == i,
                                    () => setState(() => mode = i),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (mode == 0) ...[
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 240),
                            child: ListView(
                              shrinkWrap: true,
                              children: [
                                for (final r in roster)
                                  _rosterPickRow(
                                    r,
                                    selected:
                                        pickedPlayer?['player_id'] ==
                                        r['player_id'],
                                    onTap: () => setState(() {
                                      pickedPlayer = r;
                                      phoneCtrl.clear();
                                      lookedUp = '';
                                    }),
                                  ),
                              ],
                            ),
                          ),
                          if (pickedPlayer != null && !pickedHasPhone) ...[
                            const SizedBox(height: 10),
                            AdminFieldGroup(
                              children: [
                                AdminFieldRow(
                                  icon: Icons.phone_iphone_rounded,
                                  label: 'Cep Telefonu (futbolcuya da yazılır)',
                                  child: TextField(
                                    controller: phoneCtrl,
                                    autofocus: true,
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [PhoneMaskFormatter()],
                                    onChanged: (_) => setState(() {}),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    cursorColor: kAdminAccent,
                                    decoration: adminInlineInputDecoration(
                                      hint: '(5XX) XXX XX XX',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                        if (mode == 1)
                          AdminFieldGroup(
                            children: [
                              AdminFieldRow(
                                icon: Icons.phone_iphone_rounded,
                                label: 'Cep Telefonu',
                                child: TextField(
                                  controller: phoneCtrl,
                                  autofocus: true,
                                  keyboardType: TextInputType.phone,
                                  inputFormatters: [PhoneMaskFormatter()],
                                  onChanged: (_) => setState(() {}),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  cursorColor: kAdminAccent,
                                  decoration: adminInlineInputDecoration(
                                    hint: '(5XX) XXX XX XX',
                                  ),
                                ),
                              ),
                              if (phoneOk)
                                AdminFieldRow(
                                  icon: found
                                      ? Icons.verified_user_outlined
                                      : Icons.person_outline_rounded,
                                  label: found
                                      ? 'Ad Soyad (kayıtlı)'
                                      : 'Ad Soyad',
                                  child: looking
                                      ? Align(
                                          alignment: Alignment.centerLeft,
                                          child: SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: kAdminAccent,
                                            ),
                                          ),
                                        )
                                      : TextField(
                                          controller: nameCtrl,
                                          readOnly: found,
                                          autofocus: !found,
                                          maxLength: 80,
                                          textCapitalization:
                                              TextCapitalization.words,
                                          onChanged: (_) => setState(() {}),
                                          style: TextStyle(
                                            color: found
                                                ? Colors.white70
                                                : Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          cursorColor: kAdminAccent,
                                          decoration:
                                              adminInlineInputDecoration(
                                                hint: 'Örn. Ahmet Yılmaz',
                                              ).copyWith(counterText: ''),
                                        ),
                                ),
                            ],
                          ),
                        const SizedBox(height: 22),
                        AdminPrimaryButton(
                          label: 'TAMAM',
                          onPressed: !ready
                              ? null
                              : () => Navigator.pop(
                                  ctx,
                                  mode == 0
                                      ? (
                                          phone: pickedHasPhone ? '' : raw,
                                          name:
                                              (pickedPlayer!['full_name'] ?? '')
                                                  .toString(),
                                          playerId: pickedPlayer!['player_id']
                                              .toString(),
                                        )
                                      : (
                                          phone: raw,
                                          name: nameCtrl.text.trim(),
                                          playerId: null,
                                        ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
    _disposeControllersLater([phoneCtrl, nameCtrl]);
    return result;
  }

  Widget _modeChip(String label, bool on, VoidCallback onTap) => Material(
    color: on
        ? kAdminAccent.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.04),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(
        color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: on ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: on ? Colors.white : Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );

  Widget _rosterPickRow(
    Map<String, dynamic> r, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final hasPhone = r['has_phone'] == true;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: selected ? kAdminAccent : Colors.white38,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                (r['full_name'] ?? '').toString(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              hasPhone ? '•••• ${r['phone_tail']}' : 'telefon yok',
              style: TextStyle(
                color: hasPhone ? Colors.white54 : const Color(0xFFF59E0B),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Sorumluyu atar; kadroda aynı adda farklı numaralı kayıt varsa "Bu kişi
  /// mi?" sorulur. Pencere kapatılırsa kayıt yapılmaz (false).
  Future<bool> _assignManager(
    BuildContext ctx, {
    required String teamId,
    required String phone,
    required String name,
    String? playerId,
    String rpc = 'team_manager_assign',
  }) async {
    final sb = Supabase.instance.client;
    Future<Map> call({bool confirm = false, bool skip = false}) async =>
        Map.from(
          await sb.rpc(
                rpc,
                params: {
                  'p_team_id': teamId,
                  'p_phone': phone.isEmpty ? null : phone,
                  'p_full_name': name.isEmpty ? null : name,
                  'p_player_id': playerId,
                  'p_confirm': confirm,
                  'p_skip_link': skip,
                },
              )
              as Map,
        );
    var res = await call();
    String? note;
    if (res['status'] == 'confirm') {
      if (!ctx.mounted) return false;
      final yes = await showAdminDecisionDialog(
        context: ctx,
        title: 'Bu kişi mi?',
        message:
            'Kadroda ${res['player_name']} (•••• ${res['phone_tail']}) '
            'kayıtlı. Takım sorumlusu bu futbolcu mu? Evet derseniz '
            'futbolcunun numarası yeni numarayla değişir.',
        confirmLabel: 'Evet, Bağla',
        cancelLabel: 'Hayır',
        destructive: false,
        icon: Icons.link_rounded,
      );
      if (yes == null) return false;
      res = yes ? await call(confirm: true) : await call(skip: true);
      if (!yes) {
        note = 'Kadroya bağlanmadı, yalnız takım sorumlusu olarak eklendi.';
      }
    }
    if (note == null && playerId == null && res['player_name'] != null) {
      note = 'Kadrodaki ${res['player_name']} ile eşleştirildi.';
    }
    if (note != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    }
    return true;
  }

  Future<void> _openTeamFormSheet({
    String? teamId,
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = (teamId ?? '').trim().isNotEmpty && existing != null;
    final nameController = TextEditingController(
      text: (existing?['name'] ?? '').toString().trim(),
    );
    final shortNameController = TextEditingController(
      text: (existing?['short_name'] ?? '').toString().trim(),
    );
    final foundedController = TextEditingController(
      text: (existing?['founded_year'] ?? existing?['foundedYear'] ?? '')
          .toString()
          .trim(),
    );
    final instagramController = TextEditingController(
      text: () {
        final h = instagramHandle(existing?['instagram_url']?.toString());
        return h == null ? '' : '@$h';
      }(),
    );
    // Instagram alanı şimdilik yalnız admin (maç önü videosu açıklaması).
    final showInstagram = AppSession.of(context).value.isAdmin;
    final existingLogoUrl =
        (existing?['logo_url'] ?? existing?['logoUrl'] ?? '').toString().trim();
    String managerPhone = (existing?['manager_phone'] ?? '').toString().trim();
    String managerName = (existing?['manager_name'] ?? '').toString().trim();
    String? managerPlayerId;
    // Ana Sorumlu yardımcıyla yer değiştirince güncellenir.
    var initialManagerPhone = managerPhone;
    var initialManagerName = managerName;
    String? firstColor = (existing?['first_color'] ?? '').toString().trim();
    String? secondColor = (existing?['second_color'] ?? '').toString().trim();
    if (firstColor.isEmpty) firstColor = null;
    if (secondColor.isEmpty) secondColor = null;
    String? jerseyStyle = (existing?['jersey_style'] ?? '').toString().trim();
    if (jerseyStyle.isEmpty) jerseyStyle = null;
    XFile? selectedLogo;
    var removeLogo = false;
    var saving = false;
    // Açık sekme: 0 Genel, 1 Görünüm.
    var tab = 0;
    // Yardımcı sorumlular (Ana Sorumlu hariç, en çok 2). Değişiklikleri
    // hemen kaydedilir; Ana Sorumlu ise Kaydet ile.
    var assistants = <Map<String, dynamic>>[];
    var assistantsLoaded = false;
    var assistantBusy = false;
    void Function(void Function())? sheetSetState;
    Future<void> loadAssistants() async {
      if (!isEdit) return;
      try {
        final rows = await Supabase.instance.client.rpc(
          'team_manager_assistant_list',
          params: {'p_team_id': teamId},
        );
        assistants = [
          for (final r in rows as List) Map<String, dynamic>.from(r as Map),
        ];
      } catch (_) {
        // Eski veritabanı ya da yetki yoksa yardımcı satırları görünmez.
        assistants = [];
      }
      assistantsLoaded = true;
      try {
        sheetSetState?.call(() {});
      } catch (_) {
        // Pencere kapanmış.
      }
    }

    unawaited(loadAssistants());

    Future<void> pickLogo(void Function(void Function()) setSheetState) async {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      if (!mounted) return;
      final logo = await preparePickedLogo(context, picked);
      if (logo == null) return;
      setSheetState(() {
        selectedLogo = logo;
        removeLogo = false;
      });
      // Renk girilmemişse renkler logodan seçilir (Görünüm'de değiştirilebilir).
      if (firstColor == null && secondColor == null) {
        final colors = await crestColorsFromBytes(await logo.readAsBytes());
        if (colors == null || firstColor != null || secondColor != null) return;
        try {
          setSheetState(() {
            firstColor = colors.first;
            secondColor = colors.second;
          });
        } catch (_) {
          // Pencere kapanmış.
        }
      }
    }

    Future<void> submit(
      BuildContext sheetContext,
      void Function(void Function()) setSheetState,
    ) async {
      final teamName = nameController.text.trim();
      if (teamName.isEmpty) {
        setSheetState(() => tab = 0);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Lütfen takım adını girin.')),
        );
        return;
      }
      final instagramRaw = instagramController.text.trim();
      final instagram = instagramUrl(instagramRaw);
      if (showInstagram && instagramRaw.isNotEmpty && instagram == null) {
        setSheetState(() => tab = 0);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Instagram kullanıcı adı geçersiz (örn. @takimadi).'),
          ),
        );
        return;
      }

      setSheetState(() => saving = true);
      try {
        var logoUrl = removeLogo ? '' : existingLogoUrl;
        if (selectedLogo != null) {
          final uploaded = await _imageUploadService.uploadImage(
            selectedLogo!,
            folder: MediaFolder.teams,
          );
          if ((uploaded ?? '').trim().isEmpty) {
            throw Exception('Logo yüklenemedi.');
          }
          logoUrl = uploaded!.trim();
        }

        final foundedRaw = foundedController.text.replaceAll(RegExp(r'\D'), '');
        final foundedYear = foundedRaw.isEmpty ? null : foundedRaw;

        final payload = <String, dynamic>{
          'name': teamName,
          'short_name': shortNameController.text.trim().isEmpty
              ? null
              : shortNameController.text.trim(),
          'logo_url': logoUrl.trim(),
          'founded_year': ?foundedYear,
          'first_color': firstColor,
          'second_color': secondColor,
          'jersey_style': jerseyStyle,
          if (showInstagram) 'instagram_url': instagram,
        };

        var savedTeamId = teamId ?? '';
        Future<void> doUpdateInsert({required bool includeFounded}) async {
          final p = Map<String, dynamic>.from(payload);
          if (!includeFounded) {
            p.remove('founded_year');
          }
          if (isEdit) {
            await Supabase.instance.client
                .from('teams')
                .update(p)
                .eq('id', teamId!);
          } else {
            p['created_at'] = DateTime.now().toIso8601String();
            final row = await Supabase.instance.client
                .from('teams')
                .insert(p)
                .select('id')
                .single();
            savedTeamId = (row['id'] ?? '').toString();
          }
        }

        try {
          await doUpdateInsert(includeFounded: true);
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST204') {
            await doUpdateInsert(includeFounded: false);
          } else {
            rethrow;
          }
        }
        TeamKits.put(
          savedTeamId,
          first: firstColor,
          second: secondColor,
          style: jerseyStyle,
        );

        // Sorumlu telefonla atanır; futbolcu eşleşmesi ve kayıtlı ad
        // veritabanında kurulur (set_team_manager).
        if (managerPlayerId != null ||
            managerPhone != initialManagerPhone ||
            managerName != initialManagerName) {
          if (managerPhone.isEmpty && managerPlayerId == null) {
            await Supabase.instance.client.rpc(
              'set_team_manager',
              params: {
                'p_team_id': savedTeamId,
                'p_phone': null,
                'p_full_name': null,
              },
            );
          } else {
            // Kadrodaki kayıtla eşleşme (Kadrodan Seç ya da aynı ad).
            if (!mounted) return;
            final ok = await _assignManager(
              context,
              teamId: savedTeamId,
              phone: managerPhone,
              name: managerName,
              playerId: managerPlayerId,
            );
            if (!ok) {
              setSheetState(() => saving = false);
              return;
            }
          }
        }

        if (isEdit &&
            existingLogoUrl.isNotEmpty &&
            logoUrl != existingLogoUrl) {
          await _imageUploadService.deleteImageByUrl(existingLogoUrl);
        }

        // Başarılı kayıtta popup kapanır; kapanmış popup'a setState yapılmaz.
        if (sheetContext.mounted) Navigator.of(sheetContext).pop();
        if (!mounted) return;
        setState(() {
          _teamsFuture = _fetchTeamsOnce();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEdit
                  ? 'Güncellendi.'
                  : AppSession.of(context).value.isAdmin
                  ? 'Takım eklendi.'
                  : 'Takım eklendi. Turnuva Yönetimi\'nde bir gruba '
                        'atadığınızda bu listede görünür.',
            ),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
        if (sheetContext.mounted) setSheetState(() => saving = false);
      }
    }

    await showAdminPopup<void>(
      context: context,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final showLogoUrl = selectedLogo == null && !removeLogo
                ? existingLogoUrl
                : '';
            final hasLogo = selectedLogo != null || showLogoUrl.isNotEmpty;

            sheetSetState = setSheetState;

            // Ana Sorumlu'da kaydedilmemiş değişiklik varsa yardımcı işlemi
            // yapılmaz (sunucudaki Ana Sorumlu ile karışmasın).
            bool primaryDirty() {
              if (managerPlayerId != null ||
                  managerPhone != initialManagerPhone ||
                  managerName != initialManagerName) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Önce Kaydet ile Takım Sorumlusu değişikliğini '
                      'kaydedin.',
                    ),
                  ),
                );
                return true;
              }
              return false;
            }

            Future<void> runAssistant(Future<void> Function() job) async {
              setSheetState(() => assistantBusy = true);
              try {
                await job();
                await loadAssistants();
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(content: Text('Hata: ${dbErrorText(e)}')),
                  );
                }
              } finally {
                if (sheetContext.mounted) {
                  setSheetState(() => assistantBusy = false);
                }
              }
            }

            Future<void> addAssistant() async {
              if (primaryDirty()) return;
              final picked = await _editManager(
                phone: '',
                name: '',
                teamId: teamId,
                title: 'Yardımcı Sorumlu',
              );
              if (picked == null || !sheetContext.mounted) return;
              await runAssistant(() async {
                await _assignManager(
                  sheetContext,
                  teamId: teamId!,
                  phone: picked.phone,
                  name: picked.name,
                  playerId: picked.playerId,
                  rpc: 'team_manager_add',
                );
              });
            }

            Future<void> assistantMenu(Map<String, dynamic> a) async {
              if (primaryDirty()) return;
              final name = (a['full_name'] ?? '').toString();
              final phone = (a['phone_raw10'] ?? '').toString();
              final choice = await showAdminOptionPicker<String>(
                context: sheetContext,
                title: name,
                items: const ['Ana Sorumlu Yap', 'Kaldır'],
                labelBuilder: (s) => s,
              );
              if (choice == null || !sheetContext.mounted) return;
              if (choice == 'Kaldır') {
                final ok = await showAdminConfirmDialog(
                  context: sheetContext,
                  title: 'Sorumluyu Kaldır',
                  message:
                      '$name takım sorumluluğundan çıkarılsın mı? Takımı '
                      'yönetme yetkisi hemen kalkar.',
                  confirmLabel: 'KALDIR',
                  cancelLabel: 'Vazgeç',
                );
                if (!ok) return;
                await runAssistant(() async {
                  await Supabase.instance.client.rpc(
                    'team_manager_remove',
                    params: {'p_team_id': teamId, 'p_phone': phone},
                  );
                });
                return;
              }
              // Ana Sorumlu Yap: eski Ana Sorumlu yardımcı olur.
              final oldPhone = initialManagerPhone;
              final oldName = initialManagerName;
              await runAssistant(() async {
                final newName = await Supabase.instance.client.rpc(
                  'team_manager_make_primary',
                  params: {'p_team_id': teamId, 'p_phone': phone},
                );
                managerPhone = initialManagerPhone = phone;
                managerName = initialManagerName = (newName ?? name).toString();
                managerPlayerId = null;
                existing?['manager_pending'] = a['pending'] == true;
                if (mounted) {
                  setState(() => _teamsFuture = _fetchTeamsOnce());
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '$managerName Ana Sorumlu oldu'
                        '${oldPhone.isEmpty ? '' : ', $oldName yardımcı sorumlu'}.',
                      ),
                    ),
                  );
                }
              });
            }

            Future<void> openManagerEditor() async {
              final picked = await _editManager(
                phone: managerPhone,
                name: managerName,
                teamId: teamId,
              );
              if (picked == null) return;
              setSheetState(() {
                managerPhone = picked.phone;
                managerName = picked.name;
                managerPlayerId = picked.playerId;
              });
            }

            final Widget logo;
            if (selectedLogo != null) {
              logo = Image(
                image: pickedImageProvider(selectedLogo!),
                fit: BoxFit.contain,
              );
            } else if (showLogoUrl.isNotEmpty) {
              logo = WebSafeImage(
                url: showLogoUrl,
                width: 112,
                height: 112,
                fit: BoxFit.contain,
                fallbackIconSize: 44,
              );
            } else {
              logo = Icon(
                Icons.shield_outlined,
                size: 48,
                color: AppAccent.light,
              );
            }

            // Kaydet butonu içerik kaysa da hep görünür; kapatma sağ üstte.
            // Alanlar sekmelere bölünür; form aşağı doğru uzamaz.
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 4, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: AdminFormTabs(
                          labels: const ['Genel', 'Görünüm'],
                          selected: tab,
                          onChanged: saving
                              ? null
                              : (i) => setSheetState(() => tab = i),
                        ),
                      ),
                      AdminDialogCloseButton(
                        onPressed: saving
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (tab == 1) ...[
                          Center(
                            child: GestureDetector(
                              onTap: saving
                                  ? null
                                  : () => pickLogo(setSheetState),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 112,
                                    height: 112,
                                    // Zemin (decoration) yokken kırpma
                                    // yapılamaz; Flutter hata verir.
                                    clipBehavior: hasLogo
                                        ? Clip.none
                                        : Clip.antiAlias,
                                    alignment: Alignment.center,
                                    // Logo varsa zemin yok; logo kendi
                                    // şekliyle görünür.
                                    decoration: hasLogo
                                        ? null
                                        : BoxDecoration(
                                            color: const Color(0xFF064E3B),
                                            borderRadius: BorderRadius.circular(
                                              28,
                                            ),
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.12,
                                              ),
                                            ),
                                          ),
                                    child: SizedBox.expand(child: logo),
                                  ),
                                  Positioned(
                                    right: -6,
                                    bottom: -6,
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: kAdminAccent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0xFF1E293B),
                                          width: 3,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.photo_camera_outlined,
                                        size: 17,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              TextButton(
                                onPressed: saving
                                    ? null
                                    : () => pickLogo(setSheetState),
                                style: TextButton.styleFrom(
                                  foregroundColor: kAdminAccent,
                                ),
                                child: Text(
                                  hasLogo ? 'Logoyu değiştir' : 'Logo seç',
                                ),
                              ),
                              if (hasLogo)
                                TextButton(
                                  onPressed: saving
                                      ? null
                                      : () => setSheetState(() {
                                          selectedLogo = null;
                                          removeLogo = true;
                                        }),
                                  style: TextButton.styleFrom(
                                    foregroundColor: kAdminDanger,
                                  ),
                                  child: const Text('Kaldır'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (tab == 0)
                          AdminFormSection(
                            title: 'Takım',
                            child: AdminFieldGroup(
                              children: [
                                AdminFieldRow(
                                  icon: Icons.shield_outlined,
                                  label: 'Takım Adı',
                                  child: TextField(
                                    controller: nameController,
                                    enabled: !saving,
                                    maxLength: 30,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    cursorColor: kAdminAccent,
                                    decoration: adminInlineInputDecoration(
                                      hint: 'Örn. Yeşil FK',
                                    ).copyWith(counterText: ''),
                                  ),
                                ),
                                AdminFieldRow(
                                  icon: Icons.short_text_rounded,
                                  label: 'Kısa Ad (opsiyonel)',
                                  child: TextField(
                                    controller: shortNameController,
                                    enabled: !saving,
                                    maxLength: 16,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    cursorColor: kAdminAccent,
                                    decoration: adminInlineInputDecoration(
                                      hint: 'Dar ekranlar için, örn. GOP Autur',
                                    ).copyWith(counterText: ''),
                                  ),
                                ),
                                AdminFieldRow(
                                  icon: Icons.event_outlined,
                                  label: 'Kuruluş Yılı',
                                  child: TextField(
                                    controller: foundedController,
                                    enabled: !saving,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(4),
                                    ],
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    cursorColor: kAdminAccent,
                                    decoration: adminInlineInputDecoration(
                                      hint: 'Örn. 1966',
                                    ),
                                  ),
                                ),
                                if (showInstagram)
                                  AdminFieldRow(
                                    icon: Icons.camera_alt_outlined,
                                    label: 'Instagram (opsiyonel)',
                                    child: TextField(
                                      controller: instagramController,
                                      enabled: !saving,
                                      keyboardType: TextInputType.url,
                                      autocorrect: false,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      cursorColor: kAdminAccent,
                                      decoration: adminInlineInputDecoration(
                                        hint: '@takimadi ya da profil linki',
                                      ),
                                    ),
                                  ),
                                AdminSelectRow(
                                  icon: Icons.badge_outlined,
                                  label: assistants.isEmpty
                                      ? 'Takım Sorumlusu'
                                      : 'Ana Sorumlu',
                                  value: managerName.isEmpty
                                      ? ''
                                      : managerPhone.isEmpty
                                      ? (managerPlayerId != null
                                            ? '$managerName · kadrodan'
                                            : managerName)
                                      : '$managerName · '
                                            '${formatPhoneRaw10(managerPhone)}'
                                            '${existing?['manager_pending'] == true && managerPhone == initialManagerPhone ? ' · Hesap bekliyor' : ''}',
                                  placeholder: 'Sorumlu ekle',
                                  onTap: saving ? null : openManagerEditor,
                                  onClear: () => setSheetState(() {
                                    managerPhone = '';
                                    managerName = '';
                                    managerPlayerId = null;
                                  }),
                                ),
                                for (final a in assistants)
                                  AdminSelectRow(
                                    icon: Icons.person_outline_rounded,
                                    label: 'Yardımcı Sorumlu',
                                    value:
                                        '${a['full_name']} · '
                                        '${formatPhoneRaw10((a['phone_raw10'] ?? '').toString())}'
                                        '${a['pending'] == true ? ' · Hesap bekliyor' : ''}',
                                    placeholder: '',
                                    loading: assistantBusy,
                                    onTap: saving || assistantBusy
                                        ? null
                                        : () => assistantMenu(a),
                                  ),
                                if (isEdit &&
                                    assistantsLoaded &&
                                    initialManagerPhone.isNotEmpty &&
                                    assistants.length < 2)
                                  AdminSelectRow(
                                    icon: Icons.person_add_alt_1_outlined,
                                    label: 'Yardımcı Sorumlu',
                                    value: '',
                                    placeholder: 'Sorumlu Ekle',
                                    loading: assistantBusy,
                                    onTap: saving || assistantBusy
                                        ? null
                                        : addAssistant,
                                  ),
                                if (isEdit)
                                  AdminSelectRow(
                                    icon: Icons.groups_outlined,
                                    label: 'Kadro',
                                    value: 'Kadroyu aç',
                                    placeholder: 'Kadroyu aç',
                                    onTap: saving
                                        ? null
                                        : () => _openSquad(
                                            context,
                                            teamId: teamId!,
                                            teamName: nameController.text
                                                .trim(),
                                            logoUrl: existingLogoUrl,
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        if (tab == 1)
                          AdminFormSection(
                            title: 'Renkler',
                            child: Row(
                              children: [
                                Expanded(
                                  child: AdminColorTile(
                                    label: 'Ana Renk',
                                    hex: firstColor,
                                    onTap: saving
                                        ? null
                                        : () async {
                                            final c =
                                                await showAdminColorPicker(
                                                  context: context,
                                                  title: 'Ana Renk',
                                                  initial: firstColor,
                                                );
                                            if (c != null) {
                                              setSheetState(
                                                () => firstColor = c,
                                              );
                                            }
                                          },
                                    onClear: () =>
                                        setSheetState(() => firstColor = null),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: AdminColorTile(
                                    label: 'İkinci Renk',
                                    hex: secondColor,
                                    onTap: saving
                                        ? null
                                        : () async {
                                            final c =
                                                await showAdminColorPicker(
                                                  context: context,
                                                  title: 'İkinci Renk',
                                                  initial: secondColor,
                                                );
                                            if (c != null) {
                                              setSheetState(
                                                () => secondColor = c,
                                              );
                                            }
                                          },
                                    onClear: () =>
                                        setSheetState(() => secondColor = null),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        // Forma tipi yeni maç afişleriyle birlikte açılır.
                        if (tab == 1 &&
                            (showInstagram ||
                                AppSettings.matchPosterDesignsEnabled.value))
                          AdminFormSection(
                            title: 'Forma Tipi',
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'Maç afişlerinde ve dizilişte formanız bu desenle çizilir; '
                                  'renkler yukarıdaki iki renkten gelir.',
                                  style: TextStyle(
                                    color: kAdminMuted,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    for (final js in JerseyStyle.values) ...[
                                      if (js != JerseyStyle.values.first)
                                        const SizedBox(width: 8),
                                      Expanded(
                                        child: _JerseyStyleTile(
                                          style: js,
                                          first: firstColor,
                                          second: secondColor,
                                          selected:
                                              JerseyStyle.of(jerseyStyle) == js,
                                          onTap: saving
                                              ? null
                                              : () => setSheetState(
                                                  () => jerseyStyle = js.key,
                                                ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: AdminPrimaryButton(
                    label: isEdit ? 'GÜNCELLE' : 'KAYDET',
                    busy: saving,
                    onPressed: () => submit(sheetContext, setSheetState),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    _disposeControllersLater([
      nameController,
      shortNameController,
      foundedController,
      instagramController,
    ]);
  }

  /// Popup kapanış animasyonu sürerken TextField'lar controller'ı kullanmaya
  /// devam eder; hemen dispose etmek "_dependents.isEmpty" /
  /// "used after being disposed" hatalarına yol açar.
  void _disposeControllersLater(List<TextEditingController> controllers) {
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      for (final c in controllers) {
        c.dispose();
      }
    });
  }

  /// Satırdaki ⋮ menüsü: ortada açılan, form diliyle aynı işlem listesi.
  Future<void> _openTeamActions(Map<String, dynamic> data) async {
    final teamId = (data['id'] ?? '').toString();
    final teamName = (data['name'] ?? '').toString().trim();
    final logoUrl = (data['logo_url'] ?? '').toString().trim();
    final isAdmin = AppSession.of(context).value.isAdmin;
    final action = await showDialog<String>(
      context: context,
      builder: (dctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: AdminDialogCloseOverlay(
          onClose: () => Navigator.pop(dctx),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
            decoration: adminDialogDecoration(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 30),
                  child: Column(
                    children: [
                      TeamCrest(name: teamName, logoUrl: logoUrl, size: 56),
                      const SizedBox(height: 10),
                      Text(
                        teamName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AdminFormSection(
                  title: 'İşlemler',
                  child: AdminFieldGroup(
                    children: [
                      _actionRow(
                        dctx,
                        value: 'squad',
                        icon: Icons.groups_outlined,
                        label: 'Kadroyu aç',
                      ),
                      _actionRow(
                        dctx,
                        value: 'edit',
                        icon: Icons.edit_outlined,
                        label: 'Düzenle',
                      ),
                      // Takım silme yalnızca admin.
                      if (isAdmin)
                        _actionRow(
                          dctx,
                          value: 'delete',
                          icon: Icons.delete_outline_rounded,
                          label: 'Takımı sil',
                          danger: true,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'squad':
        await _openSquad(
          context,
          teamId: teamId,
          teamName: teamName,
          logoUrl: logoUrl,
        );
      case 'edit':
        await _openTeamFormSheet(teamId: teamId, existing: data);
      case 'delete':
        await _takimSil(teamId, logoUrl: logoUrl);
    }
  }

  Widget _actionRow(
    BuildContext dctx, {
    required String value,
    required IconData icon,
    required String label,
    bool danger = false,
  }) {
    final color = danger ? kAdminDanger : kAdminAccent;
    return InkWell(
      onTap: () => Navigator.pop(dctx, value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: danger ? kAdminDanger : Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }

  /// Takım silme yalnızca hiç sezona katılmamış ve maçı olmayan takımlar
  /// için (ör. yanlış açılmış kayıt). Geçmişi olan takım silinirse maçları,
  /// rakiplerin sonuçları ve puan tabloları da giderdi.
  Future<void> _takimSil(String teamId, {String? logoUrl}) async {
    final sb = Supabase.instance.client;
    int seasonCount;
    int matchCount;
    try {
      final r = await Future.wait([
        sb.from('season_teams').select('season_id').eq('team_id', teamId),
        sb
            .from('matches')
            .select('id')
            .or('home_team_id.eq.$teamId,away_team_id.eq.$teamId')
            .limit(1000),
      ]);
      seasonCount = r[0].length;
      matchCount = r[1].length;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Kontrol edilemedi: $e')));
      return;
    }
    if (!mounted) return;
    if (seasonCount > 0 || matchCount > 0) {
      final parts = [
        if (seasonCount > 0) '$seasonCount sezonda yer aldı',
        if (matchCount > 0) '$matchCount maçı var',
      ].join(' ve ');
      await showAdminInfoDialog(
        context: context,
        title: 'Takım Silinemez',
        message:
            'Bu takım $parts. Maç geçmişi, rakiplerin sonuçları ve puan '
            'tabloları bozulmasın diye geçmişi olan takımlar silinemez.',
        icon: Icons.block_rounded,
        iconColor: kAdminDanger,
      );
      return;
    }

    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Takımı Sil',
      message:
          'Takımın hiç sezonu ve maçı yok; kalıcı olarak silinecek. '
          'Devam etmek istiyor musunuz?',
    );
    if (!ok) return;

    try {
      await _teamService.deleteTeamCascade(
        teamId,
        caller: 'AdminManageTeamsScreen',
      );
      await _imageUploadService.deleteImageByUrl(logoUrl);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Takım silindi.')));
      setState(() {
        _teamsFuture = _fetchTeamsOnce();
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
    }
  }

  Widget _teamRow(Map<String, dynamic> data, {required bool first}) {
    final teamId = (data['id'] ?? '').toString();
    final teamName = (data['name'] ?? '').toString().trim();
    final logoUrl = (data['logo_url'] ?? '').toString().trim();
    final manager = (data['manager_name'] ?? '').toString().trim();
    final founded = (data['founded_year'] ?? '').toString().trim();
    final seasonCount = (data['season_count'] as int?) ?? 0;
    final managerPending =
        manager.isNotEmpty && data['manager_pending'] == true;
    final sub = [
      manager.isEmpty ? 'Sorumlu atanmadı' : manager,
      if (founded.isNotEmpty) 'Kuruluş $founded',
    ].join(' · ');

    Future<void> openEdit() =>
        _openTeamFormSheet(teamId: teamId, existing: data);

    return InkWell(
      onTap: openEdit,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(kAppListSidePad, 6, 4, 6),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: kAppListDivider)),
        ),
        child: Row(
          children: [
            TeamCrest(name: teamName, logoUrl: logoUrl, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    teamName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        manager.isEmpty
                            ? Icons.person_off_outlined
                            : Icons.badge_outlined,
                        size: 13,
                        color: manager.isEmpty ? kAdminAmber : kAdminMuted,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (managerPending) ...[
                        const SizedBox(width: 6),
                        const Text(
                          'Hesap bekliyor',
                          style: TextStyle(
                            color: kAdminAmber,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _Pill(
              seasonCount == 0 ? 'Sezon yok' : '$seasonCount sezon',
              seasonCount == 0 ? kAdminAmber : kAdminAccent,
            ),
            IconButton(
              tooltip: 'Kadro',
              visualDensity: VisualDensity.compact,
              onPressed: () => _openSquad(
                context,
                teamId: teamId,
                teamName: teamName,
                logoUrl: logoUrl,
              ),
              icon: Icon(Icons.groups_outlined, color: kAdminAccent),
            ),
            IconButton(
              tooltip: 'İşlemler',
              visualDensity: VisualDensity.compact,
              onPressed: () => _openTeamActions(data),
              icon: const Icon(Icons.more_vert_rounded, color: Colors.white54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _letterSection(String letter, List<Map<String, dynamic>> teams) {
    return Padding(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              kAppListSidePad,
              10,
              kAppListSidePad,
              4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    letter,
                    style: TextStyle(
                      color: kAdminAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text(
                  '${teams.length} takım',
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          SizedBox(
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (var i = 0; i < teams.length; i++)
                    _teamRow(teams[i], first: i == 0),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.of(context).value.hasManagementPanel) {
      return const AdminPageScaffold(
        title: 'Takım Yönetimi',
        body: Center(
          child: Text(
            'Bu sayfaya erişim yetkiniz yok.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    // Ara ve Takım Ekle filtre satırının sağında (liste için yer açılır).
    final topActions = <Widget>[
      if (!_searchOpen)
        IconButton(
          tooltip: 'Takım ara',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0xFF1E293B),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            fixedSize: const Size(42, 42),
          ),
          onPressed: () {
            setState(() => _searchOpen = true);
            revealSearchField(_searchFocus);
          },
          icon: const Icon(Icons.search_rounded, color: Colors.white),
        ),
      const SizedBox(width: 8),
      IconButton(
        tooltip: 'Takım Ekle',
        style: IconButton.styleFrom(
          backgroundColor: kAdminAccent,
          foregroundColor: kAdminOnAccent,
          fixedSize: const Size(42, 42),
        ),
        onPressed: () => _openTeamFormSheet(),
        icon: Icon(Icons.group_add_rounded, color: kAdminOnAccent),
      ),
    ];
    return AdminPageScaffold(
      title: 'Takım Yönetimi',
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _teamsFuture,
        builder: (context, snapshot) {
          Future<void> refresh() async {
            setState(() {
              _teamsFuture = _fetchTeamsOnce();
            });
            await _teamsFuture;
          }

          Widget buildMessage(String text) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const SizedBox(height: 120),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54),
                ),
              ],
            );
          }

          final isAdminUser = AppSession.of(context).value.isAdmin;
          final scoped = (snapshot.data ?? const <Map<String, dynamic>>[])
              .where((d) => (d['id'] ?? '').toString() != 'free_agent_pool')
              .toList();
          final all = scoped
              .where((t) => _matchesFilter(isAdminUser, t, _filter))
              .toList();
          final teams = all.where(_matchesTeamSearch).toList();

          final Widget content;
          if (snapshot.connectionState == ConnectionState.waiting) {
            content = Center(
              child: CircularProgressIndicator(color: kAdminAccent),
            );
          } else if (snapshot.hasError) {
            content = RefreshIndicator(
              onRefresh: refresh,
              child: buildMessage(
                'Takımlar yüklenemedi.\n\n${_friendlyLoadError(snapshot.error)}',
              ),
            );
          } else if (teams.isEmpty) {
            content = RefreshIndicator(
              onRefresh: refresh,
              child: buildMessage(
                all.isEmpty
                    ? (scoped.isEmpty
                          ? 'Henüz takım yok.'
                          : 'Bu filtrelere uyan takım yok.')
                    : 'Aramayla eşleşen takım yok.',
              ),
            );
          } else {
            // Baş harfe göre bölümler.
            final sections = <String, List<Map<String, dynamic>>>{};
            for (final t in teams) {
              final name = (t['name'] ?? '').toString().trim();
              final letter = name.isEmpty
                  ? '#'
                  : _trUpper(name.characters.first);
              sections.putIfAbsent(letter, () => []).add(t);
            }
            content = RefreshIndicator(
              onRefresh: refresh,
              color: kAdminAccent,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                children: [
                  for (final e in sections.entries)
                    _letterSection(e.key, e.value),
                ],
              ),
            );
          }

          return Column(
            children: [
              if (_searchOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocus,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(color: Colors.white),
                    cursorColor: kAdminAccent,
                    decoration:
                        adminInputDecoration(
                          hint: 'Takım veya sorumlu ara',
                          icon: Icons.search_rounded,
                        ).copyWith(
                          // Kapatınca arama da temizlenir.
                          suffixIcon: IconButton(
                            tooltip: 'Aramayı kapat',
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white54,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              _searchFocus.unfocus();
                              setState(() {
                                _searchQuery = '';
                                _searchOpen = false;
                              });
                            },
                          ),
                        ),
                    onChanged: (val) =>
                        setState(() => _searchQuery = _toTurkishLow(val)),
                  ),
                ),
              if (snapshot.hasData && _mem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: ListFilterBar(
                    title: 'Takımları filtrele',
                    unit: 'takım',
                    trailing: topActions,
                    sections: (v) => _sections(isAdminUser, scoped, v),
                    values: _filter,
                    onChanged: (v) => setState(() => _filter = v),
                    total: teams.length,
                    counts: (v) async => ListFilterCounts.compute(
                      _sections(isAdminUser, scoped, v),
                      v,
                      (x) => scoped
                          .where((t) => _matchesFilter(isAdminUser, t, x))
                          .where(_matchesTeamSearch)
                          .length,
                    ),
                  ),
                ),
              // Liste yüklenemezse de ekleme düğmesi kalsın.
              if (!(snapshot.hasData && _mem != null))
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: topActions,
                  ),
                ),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

/// Takım logosu; yoksa baş harfler (Sezon / Grup listeleriyle aynı).
/// Kadro seçiminde bir sezon: yılı ve bağlı olduğu turnuvanın adı.
class _SquadSeason {
  const _SquadSeason({
    required this.id,
    required this.name,
    required this.year,
    required this.league,
  });

  final String id;
  final String name;
  final int year;
  final String league;
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Liste üstündeki küçük sayı kutusu.
class ArchiveDecoder {
  ArchiveDecoder(this.bytes);
  final List<int> bytes;

  Future<String?> findFirstCsv() async {
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) return null;
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? best;
    int bestScore = -1;
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = f.name.toLowerCase();
      if (!name.endsWith('.csv')) continue;
      var score = 0;
      if (name.contains('preview')) score += 3;
      if (name.contains('export')) score += 2;
      if (name.contains('sheet')) score += 1;
      if (score > bestScore) {
        best = f;
        bestScore = score;
      } else if (score == bestScore && best != null) {
        if (f.size > 0 && f.size < best.size) best = f;
      }
    }
    if (best == null) return null;
    final content = best.content;
    if (content is! List<int>) return null;
    var decoded = utf8.decode(content, allowMalformed: true);
    if (decoded.isNotEmpty && decoded.codeUnitAt(0) == 0xFEFF) {
      decoded = decoded.substring(1);
    }
    return decoded;
  }
}

class EditTeamScreen extends StatefulWidget {
  final String teamId;
  final Map<String, dynamic> data;
  const EditTeamScreen({super.key, required this.teamId, required this.data});

  @override
  State<EditTeamScreen> createState() => _EditTeamScreenState();
}

class _EditTeamScreenState extends State<EditTeamScreen> {
  late TextEditingController _nameController;
  late TextEditingController _foundedController;
  late TextEditingController _managerController;
  XFile? _newLogo;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.data['name']);
    _foundedController = TextEditingController(
      text: (widget.data['foundedYear'] ?? widget.data['founded'] ?? '')
          .toString()
          .trim(),
    );
    _managerController = TextEditingController(
      text: (widget.data['managerName'] ?? widget.data['manager'] ?? '')
          .toString()
          .trim(),
    );
  }

  Future<void> _update() async {
    setState(() => _isLoading = true);
    try {
      String logoUrl =
          (widget.data['logoUrl'] ??
                  widget.data['logo_url'] ??
                  widget.data['logo'] ??
                  '')
              .toString();
      if (_newLogo != null) {
        final uploaded = await SupabaseImageUploadService().uploadImage(
          _newLogo!,
          folder: MediaFolder.teams,
        );
        if (uploaded != null) {
          logoUrl = uploaded;
        } else {
          throw Exception('Logo yüklenemedi.');
        }
      }

      await ServiceLocator.teamService.updateTeam(widget.teamId, {
        'name': _nameController.text.trim(),
        'logoUrl': logoUrl,
        'foundedYear': _foundedController.text.trim(),
        'managerName': _managerController.text.trim(),
      }, caller: 'EditTeamScreen');
      // Renk girilmemişse renkler yeni logodan.
      if (_newLogo != null) {
        await fillTeamColorsFromLogo(
          widget.teamId,
          await _newLogo!.readAsBytes(),
        );
      }
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickLogo() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    if (!mounted) return;
    final logo = await preparePickedLogo(context, picked);
    if (logo == null) return;
    if (mounted) setState(() => _newLogo = logo);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final currentLogoUrl =
        (widget.data['logoUrl'] ??
                widget.data['logo_url'] ??
                widget.data['logo'] ??
                '')
            .toString();

    return Scaffold(
      appBar: AppBar(title: const Text('Takımı Düzenle')),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    child: Column(
                      children: [
                        Center(
                          child: Stack(
                            children: [
                              if (_newLogo != null)
                                CircleAvatar(
                                  radius: 64,
                                  backgroundColor: cs.primary.withValues(
                                    alpha: 0.10,
                                  ),
                                  backgroundImage: pickedImageProvider(
                                    _newLogo!,
                                  ),
                                )
                              else if (currentLogoUrl.isNotEmpty)
                                SizedBox(
                                  width: 128,
                                  height: 128,
                                  child: WebSafeImage(
                                    url: currentLogoUrl,
                                    width: 128,
                                    height: 128,
                                    fit: BoxFit.contain,
                                    fallbackIconSize: 46,
                                  ),
                                )
                              else
                                CircleAvatar(
                                  radius: 64,
                                  backgroundColor: cs.primary.withValues(
                                    alpha: 0.10,
                                  ),
                                  child: Icon(
                                    Icons.shield,
                                    size: 46,
                                    color: Colors.grey,
                                  ),
                                ),
                              Positioned(
                                bottom: 0,
                                right: 0,
                                child: CircleAvatar(
                                  backgroundColor: cs.primary,
                                  child: IconButton(
                                    icon: const Icon(
                                      Icons.camera_alt,
                                      color: Colors.white,
                                    ),
                                    onPressed: _pickLogo,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _nameController,
                          decoration: const InputDecoration(
                            labelText: 'Takım Adı',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _foundedController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Kuruluş Tarihi',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _managerController,
                          decoration: const InputDecoration(
                            labelText: 'Takım Sorumlusu',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: _update,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 50),
                  ),
                  child: const Text('GÜNCELLE'),
                ),
              ],
            ),
    );
  }
}

/// Takım formunda forma deseni seçeneği: takımın renkleriyle forma.
class _JerseyStyleTile extends StatelessWidget {
  const _JerseyStyleTile({
    required this.style,
    required this.first,
    required this.second,
    required this.selected,
    required this.onTap,
  });

  final JerseyStyle style;
  final String? first;
  final String? second;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? kAdminAccent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? kAdminAccent : Colors.white.withValues(alpha: 0.14),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            children: [
              JerseyArt(
                width: 64,
                first: parseHexColor(first) ?? const Color(0xFF10B981),
                second: parseHexColor(second) ?? Colors.white,
                style: style,
                label: '',
                number: '',
              ),
              const SizedBox(height: 6),
              Text(
                style.label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
