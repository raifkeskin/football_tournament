import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/app_list_row.dart';
import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import 'pro_scores.dart' show ProTeamDot;
import '../../core/services/app_style.dart';
import '../../core/widgets/style_kit.dart';

/// Profesyonel lig puan durumu satırı (sunucu `pro_standings`;
/// football-data.org'dan `pro_standings_tick` doldurur). Logo yok: renk
/// sunucuda hesaplanır.
class ProStanding {
  const ProStanding({
    required this.leagueId,
    required this.position,
    required this.name,
    required this.played,
    required this.won,
    required this.draw,
    required this.lost,
    required this.gd,
    required this.points,
    required this.c1,
    this.logo = '',
    required this.c2,
  });

  final int leagueId;
  final int position;
  final String name;
  final int played;
  final int won;
  final int draw;
  final int lost;
  final int gd;
  final int points;
  final Color c1;
  final String logo;
  final Color c2;

  static Color? _hex(Object? v) {
    final s = (v ?? '').toString().replaceAll('#', '').trim();
    if (s.length != 6) return null;
    final x = int.tryParse(s, radix: 16);
    return x == null ? null : Color(0xFF000000 | x);
  }

  static int _i(Object? v) => (v as num?)?.toInt() ?? 0;

  static ProStanding parse(Map<String, dynamic> r) {
    final a = _hex(r['c1']) ?? const Color(0xFF64748B);
    final short = (r['short_name'] ?? '').toString().trim();
    return ProStanding(
      leagueId: _i(r['league_id']),
      position: _i(r['position']),
      name: short.isNotEmpty ? short : (r['team_name'] ?? '').toString(),
      played: _i(r['played']),
      won: _i(r['won']),
      draw: _i(r['draw']),
      lost: _i(r['lost']),
      gd: _i(r['gd']),
      points: _i(r['points']),
      c1: a,
      logo: (r['logo'] ?? '').toString(),
      c2:
          _hex(r['c2']) ??
          (_hex(r['c1']) == null ? const Color(0xFF94A3B8) : a),
    );
  }
}

/// Gösterilen ligler (API-Football lig id'leri; sunucuda
/// `pro_standings_leagues` aynı id'lerle).
class ProLeague {
  const ProLeague(this.id, this.name, this.country, {this.always = true});
  final int id;
  final String name;
  final String country;

  /// false: yalnız sunucuda tablosu varsa listelenir (sonradan eklenen
  /// lig sürüm istemesin).
  final bool always;
}

class ProStandings {
  ProStandings._();

  static const leagues = [
    ProLeague(203, 'Süper Lig', 'Türkiye', always: false),
    ProLeague(204, '1. Lig', 'Türkiye', always: false),
    ProLeague(2, 'Şampiyonlar Ligi', 'UEFA'),
    ProLeague(3, 'Avrupa Ligi', 'UEFA', always: false),
    ProLeague(848, 'Konferans Ligi', 'UEFA', always: false),
    ProLeague(39, 'Premier Lig', 'İngiltere'),
    ProLeague(140, 'La Liga', 'İspanya'),
    ProLeague(135, 'Serie A', 'İtalya'),
    ProLeague(78, 'Bundesliga', 'Almanya'),
    ProLeague(61, 'Ligue 1', 'Fransa'),
  ];

  /// Listelenecek ligler: sabitler + tablosu gelen isteğe bağlılar.
  static List<ProLeague> get shownLeagues => [
    for (final l in leagues)
      if (AppSettings.proLeagueOn(l.id) &&
          (l.always || (table.value?[l.id]?.isNotEmpty ?? false)))
        l,
  ];

  /// Lig id → sıralı tablo. Null: henüz okunmadı.
  static final table = ValueNotifier<Map<int, List<ProStanding>>?>(null);
  static DateTime? _loadedAt;

  static const _kPref = 'pro_standings_on';

  /// Menüdeki "Profesyonel Ligler" anahtarı (bu cihazda saklanır;
  /// varsayılan açık). Açıkken Puan Durumu'nda profesyonel ligler ve ana
  /// sayfada skor şeridi görünür; kapanınca ikisi de anında kalkar.
  static final shown = ValueNotifier<bool>(true);

  /// Anahtar ve bölüm: admin her zaman; diğerleri `pro_standings_enabled`
  /// açıkken.
  static bool visibleFor(AppSessionState s) =>
      s.isAdmin || AppSettings.proStandingsEnabled.value;

  /// Menüdeki anahtar: yalnız admin (seçim herkese uygulanır).
  static bool switchFor(AppSessionState s) => s.isAdmin;

  /// Herkeste sunucu ayarı (pro_standings_enabled); yalnız admin menüden
  /// değiştirir. Eski sürümün cihaz seçimi temizlenir.
  static Future<void> init() async {
    void sync() => shown.value = AppSettings.proStandingsEnabled.value;
    AppSettings.proStandingsEnabled.addListener(sync);
    sync();
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kPref);
    } catch (_) {}
  }

  /// Yalnızca admin: tüm kullanıcılar için açar / kapatır.
  static Future<void> setShown(bool on) async {
    shown.value = on;
    try {
      await AppSettings.setProShown(on);
    } catch (_) {
      shown.value = AppSettings.proStandingsEnabled.value;
    }
  }

  /// Tüm liglerin tablosu tek istekte (~100 satır); [force] değilse
  /// 10 dakika içinde yeniden okunmaz.
  static Future<void> refresh({bool force = false}) async {
    final last = _loadedAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _loadedAt = DateTime.now();
    try {
      final rows = await Supabase.instance.client
          .from('pro_standings')
          .select(
            'league_id, position, team_name, short_name, played, won, '
            'draw, lost, gd, points, c1, c2, logo',
          )
          .order('position', ascending: true);
      final map = <int, List<ProStanding>>{};
      for (final r in rows) {
        final s = ProStanding.parse(r);
        (map[s.leagueId] ??= []).add(s);
      }
      table.value = map;
    } catch (_) {
      // Okunamazsa son bilinen hâl kalır.
      table.value ??= const {};
    }
  }
}

/// Menüdeki Puan Durumu listesinin altında: anahtar açıksa beş lig satırı.
class ProStandingsSection extends StatelessWidget {
  const ProStandingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    // Süper Lig / 1. Lig gibi isteğe bağlı ligler ancak tablosu gelince
    // listelenir: tablo burada da istenir ve gelince liste yenilenir.
    ProStandings.refresh();
    return ValueListenableBuilder(
      valueListenable: ProStandings.table,
      builder: (context, _, _) => _list(context),
    );
  }

  Widget _list(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 14, 4, 10),
          child: Text(
            'PROFESYONEL LİGLER',
            style: TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        for (final l in ProStandings.shownLeagues)
          DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: kAppListDivider)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => ProStandingsScreen.open(context, leagueId: l.id),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(
                        Icons.leaderboard_rounded,
                        size: 18,
                        color: kAdminAccent,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: l.name),
                              TextSpan(
                                text: '  ${l.country}',
                                style: const TextStyle(
                                  color: kAdminMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white38,
                      ),
                      const SizedBox(width: 6),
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

/// Profesyonel lig puan durumu: üstte lig çipleri, altta tablo.
class ProStandingsScreen extends StatefulWidget {
  const ProStandingsScreen({super.key, this.leagueId});

  final int? leagueId;

  static Future<void> open(BuildContext context, {int? leagueId}) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          settings: const RouteSettings(name: 'ProStandingsScreen'),
          builder: (_) =>
              StyleScope(child: ProStandingsScreen(leagueId: leagueId)),
        ),
      );

  @override
  State<ProStandingsScreen> createState() => _ProStandingsScreenState();
}

class _ProStandingsScreenState extends State<ProStandingsScreen> {
  late int _league =
      widget.leagueId ??
      (ProStandings.shownLeagues.isEmpty
          ? ProStandings.leagues.first.id
          : ProStandings.shownLeagues.first.id);

  @override
  void initState() {
    super.initState();
    ProStandings.refresh();
  }

  static const _num = TextStyle(
    color: Colors.white70,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _head = TextStyle(
    color: kAdminMuted,
    fontSize: 11,
    fontWeight: FontWeight.w800,
  );

  Widget _cell(String t, TextStyle s, {double w = 26}) => SizedBox(
    width: w,
    child: Text(t, textAlign: TextAlign.center, style: s),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
    child: Row(
      children: [
        _cell('#', _head, w: 24),
        const SizedBox(width: 8),
        const Expanded(child: Text('TAKIM', style: _head)),
        _cell('O', _head),
        _cell('G', _head),
        _cell('B', _head),
        _cell('M', _head),
        _cell('AV', _head, w: 32),
        _cell('P', _head, w: 30),
      ],
    ),
  );

  Widget _row(ProStanding s) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    child: Row(
      children: [
        _cell(
          '${s.position}',
          const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
          w: 24,
        ),
        const SizedBox(width: 8),
        if (s.logo.isNotEmpty && ProTeamDot.logosFor(context))
          ProTeamDot(teamId: null, logoUrl: s.logo)
        else
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [s.c1, s.c1, s.c2, s.c2],
                stops: const [0, 0.5, 0.5, 1],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            s.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        _cell('${s.played}', _num),
        _cell('${s.won}', _num),
        _cell('${s.draw}', _num),
        _cell('${s.lost}', _num),
        _cell(s.gd > 0 ? '+${s.gd}' : '${s.gd}', _num, w: 32),
        _cell(
          '${s.points}',
          const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w900,
          ),
          w: 30,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Profesyonel Ligler',
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              children: [
                for (final l in ProStandings.shownLeagues)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(l.name),
                      selected: l.id == _league,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _league = l.id),
                      selectedColor: kAdminAccent,
                      backgroundColor: AppStyle.c(0xFF1E293B),
                      side: BorderSide.none,
                      labelStyle: TextStyle(
                        color: l.id == _league ? Colors.white : Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<Map<int, List<ProStanding>>?>(
              valueListenable: ProStandings.table,
              builder: (context, map, _) {
                if (map == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = map[_league] ?? const <ProStanding>[];
                return RefreshIndicator(
                  color: kAdminAccent,
                  onRefresh: () => ProStandings.refresh(force: true),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
                    children: [
                      if (rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Text(
                            'Puan durumu henüz yok.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: kAdminMuted),
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            color: AppStyle.c(0xFF1E293B),
                            borderRadius: AppStyle.r(14),
                          ),
                          child: Column(
                            children: [
                              _header(),
                              for (final s in rows) ...[
                                Divider(
                                  height: 1,
                                  color: Colors.white.withValues(alpha: 0.06),
                                ),
                                _row(s),
                              ],
                            ],
                          ),
                        ),
                      const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Text(
                          'Puan durumu maçlar bittikten sonra güncellenir.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kAdminMuted, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
