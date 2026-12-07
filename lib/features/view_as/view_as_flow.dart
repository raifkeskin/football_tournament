import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_navigator.dart';
import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/services/data_versions.dart';
import '../../core/services/follows.dart';
import '../../core/services/notification_center.dart';
import '../../core/services/view_as.dart';
import '../home/screens/main_navigator.dart';

/// Kullanıcı Gözünden Gör: seçilebilir hesap (admin listesi).
@immutable
class ViewAsAccount {
  const ViewAsAccount({
    required this.uid,
    required this.name,
    required this.phone,
    required this.roles,
    this.photoUrl,
    this.team,
    this.league,
    this.region,
    this.goalkeeper = false,
    this.lastViewedAt,
  });

  factory ViewAsAccount.fromRow(Map<String, dynamic> r) {
    String? s(String k) {
      final v = (r[k] ?? '').toString().trim();
      return v.isEmpty ? null : v;
    }

    return ViewAsAccount(
      uid: '${r['uid']}',
      name: s('name') ?? 'İsimsiz',
      phone: s('phone') ?? '',
      roles: [for (final x in (r['roles'] as List? ?? const [])) '$x'],
      photoUrl: s('photo_url'),
      team: s('team_name'),
      league: s('league_name'),
      region: s('region_name'),
      goalkeeper: r['goalkeeper'] == true,
      lastViewedAt: DateTime.tryParse('${r['last_viewed_at'] ?? ''}'),
    );
  }

  final String uid;
  final String name;

  /// 10 hane (yalnız aramada kullanılır).
  final String phone;

  /// player, manager, owner, region, fan.
  final List<String> roles;
  final String? photoUrl;
  final String? team;
  final String? league;
  final String? region;
  final bool goalkeeper;
  final DateTime? lastViewedAt;

  static const roleLabels = {
    'player': 'Futbolcu',
    'manager': 'Takım Sorumlusu',
    'owner': 'Turnuva Sorumlusu',
    'region': 'Bölge Sorumlusu',
    'fan': 'Taraftar',
  };

  /// "Futbolcu · Kaleci · GOP Autur", "Turnuva Sorumlusu · Champions …".
  String get subtitle {
    final parts = <String>[
      for (final r in roleLabels.keys)
        if (roles.contains(r)) ...[
          roleLabels[r]!,
          if (r == 'player' && goalkeeper) 'Kaleci',
        ],
    ];
    if (parts.isEmpty) parts.add('Kayıtlı Kullanıcı');
    final where = roles.contains('owner')
        ? league
        : roles.contains('region')
        ? region
        : team;
    if (where != null) parts.add(where);
    return parts.join(' · ');
  }
}

/// Gözlemi açar / kapatır; uygulama seçilen kişiyle (ya da adminin kendi
/// hesabıyla) ana sayfadan yeniden kurulur.
abstract final class ViewAsFlow {
  /// Oturum (main.dart atar).
  static AppSessionController? session;

  static bool _busy = false;

  /// Hata olursa metni döner.
  static Future<String?> start(ViewAsAccount a) async {
    if (_busy || ViewAs.isOn) return null;
    _busy = true;
    try {
      final res = await Supabase.instance.client.rpc(
        'view_as_start',
        params: {'p_target': a.uid},
      );
      final m = Map<String, dynamic>.from(res as Map);
      final user = User.fromJson(Map<String, dynamic>.from(m['user'] as Map));
      if (user == null) return 'Hesap açılamadı.';
      ViewAs.begin(
        ViewAsTarget(
          id: '${m['id']}',
          user: user,
          name: a.name,
          subtitle: a.subtitle,
          // Sunucu 30 dk tutar; uygulama biraz önce kendi hesabına döner.
          endsAt: DateTime.now().add(const Duration(minutes: 29, seconds: 30)),
        ),
      );
      await _rebuild();
      return null;
    } on PostgrestException catch (e) {
      return e.message;
    } catch (e) {
      return 'Gözlem açılamadı: $e';
    } finally {
      _busy = false;
    }
  }

  /// Çık (ya da süre doldu): adminin kendi hesabına dönülür.
  static Future<void> stop({bool expired = false}) async {
    final t = ViewAs.target.value;
    if (t == null || _busy) return;
    _busy = true;
    try {
      // Seçilen kişinin cihazda saklanan kopyaları silinir (kimlik hâlâ
      // onunken; anahtarlar hesaba göre).
      await VersionedCache.purgeAccount();
      ViewAs.end();
      try {
        await Supabase.instance.client.rpc(
          'view_as_stop',
          params: {'p_id': t.id},
        );
      } catch (_) {}
      await _rebuild();
      if (expired) {
        ViewAs.messengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text('Gözlem süresi doldu; kendi hesabına döndün.'),
          ),
        );
      }
    } finally {
      _busy = false;
    }
  }

  static Future<void> _rebuild() async {
    // Oturum (roller, oyuncu kaydı) ViewAs dinleyicisiyle yeniden okunur;
    // kimliğe bağlı diğer bilgiler burada.
    NotificationCenter.refresh();
    unawaited(Follows.load(force: true));
    final uid = Me.id ?? '';
    final s = session;
    await Future.wait([
      ActiveTournament.refresh(),
      if (s != null && uid.isNotEmpty) s.waitForProfile(uid),
    ]);
    appNavigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'MainNavigator'),
        builder: (_) => const MainNavigator(),
      ),
      (_) => false,
    );
  }
}

/// Gözlem açıkken her ekranın üstünde duran sarı şerit: kimin gözünden
/// bakıldığı, kalan süre ve Çık.
class ViewAsStrip extends StatelessWidget {
  const ViewAsStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ViewAsTarget?>(
      valueListenable: ViewAs.target,
      builder: (context, t, _) =>
          t == null ? const SizedBox.shrink() : _Strip(target: t),
    );
  }
}

class _Strip extends StatefulWidget {
  const _Strip({required this.target});

  final ViewAsTarget target;

  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  static const _gold = Color(0xFFFACC15);
  static const _ink = Color(0xFF1F1400);

  /// Kalan süre yazısı tazelenir.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.target;
    final left = t.endsAt.difference(DateTime.now()).inMinutes + 1;
    return Material(
      color: _gold,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
        child: Row(
          children: [
            const Icon(Icons.visibility_rounded, color: _ink, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${t.name} gözünden görüyorsun',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    '${t.subtitle} · yalnız görüntüleme · $left dk',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _ink.withValues(alpha: 0.8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: _ink,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => ViewAsFlow.stop(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    'Çık',
                    style: TextStyle(
                      color: _gold,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
