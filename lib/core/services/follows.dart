import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../push/notification_prefs.dart';
import '../push/push_prompt.dart';
import 'app_session.dart';
import 'app_settings.dart';
import '../widgets/admin_form.dart';
import '../widgets/admin_page.dart';

enum FollowKind { league, team, player }

/// Takip Listem: yıldızla takip edilen turnuvalar (followed_leagues), takımlar
/// ve futbolcular (user_follows; eski tek takım followed_teams da okunur).
/// Misafire cihaza bağlı isimsiz oturum açılır (bildirim gidebilsin).
class Follows {
  Follows._();

  static final leagues = ValueNotifier<Set<String>>(const {});
  static final teams = ValueNotifier<Set<String>>(const {});
  static final players = ValueNotifier<Set<String>>(const {});

  /// Telefon kademesi: `tür:id` → 0 Kapalı · 1 Yalnız sonuç · 2 Tüm
  /// detaylar (oyuncuda 0 / 2: kapalı / açık).
  static final levels = ValueNotifier<Map<String, int>>(const {});

  static String levelKey(FollowKind k, String id) => '${k.name}:$id';

  static int levelOf(FollowKind k, String id) =>
      levels.value[levelKey(k, id)] ?? 0;

  static SupabaseClient get _sb => Supabase.instance.client;
  static String? _loadedFor;

  /// Yeni özellik: admin her zaman, diğerleri ayar açıksa.
  static bool visible(BuildContext context) {
    if (AppSettings.followListEnabled.value) return true;
    try {
      return AppSession.of(context).value.isAdmin;
    } catch (_) {
      return false;
    }
  }

  static ValueNotifier<Set<String>> of(FollowKind k) => switch (k) {
    FollowKind.league => leagues,
    FollowKind.team => teams,
    FollowKind.player => players,
  };

  /// Oturumun takipleri (oturum başına bir kez; [force] ile yeniden).
  static Future<void> load({bool force = false}) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) {
      _loadedFor = null;
      leagues.value = teams.value = players.value = const {};
      return;
    }
    if (!force && _loadedFor == uid) return;
    _loadedFor = uid;
    try {
      final res = await Future.wait([
        _sb
            .from('user_follows')
            .select('kind, target_id, push_level')
            .eq('user_id', uid),
        _sb
            .from('followed_teams')
            .select('team_id, push_level')
            .eq('user_id', uid),
        _sb
            .from('followed_leagues')
            .select('league_id, push_level')
            .eq('user_id', uid),
      ]);
      int lv(Object? v) => (v as num?)?.toInt() ?? 0;
      final map = <String, int>{};
      for (final r in res[1]) {
        map['team:${r['team_id']}'] = lv(r['push_level']);
      }
      for (final r in res[0]) {
        final k = r['kind'] == 'team' ? 'team' : 'player';
        final key = '$k:${r['target_id']}';
        final v = lv(r['push_level']);
        if (v > (map[key] ?? -1)) map[key] = v;
      }
      for (final r in res[2]) {
        map['league:${r['league_id']}'] = lv(r['push_level']);
      }
      levels.value = map;
      teams.value = {
        for (final r in res[0])
          if (r['kind'] == 'team') r['target_id'].toString(),
        for (final r in res[1]) r['team_id'].toString(),
      };
      players.value = {
        for (final r in res[0])
          if (r['kind'] == 'player') r['target_id'].toString(),
      };
      leagues.value = {for (final r in res[2]) r['league_id'].toString()};
    } catch (_) {
      _loadedFor = null;
    }
  }

  static Future<void> _dropLegacyTeam(String teamId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs
          .getKeys()
          .where((k) => k.startsWith('followed_team_'))
          .toList();
      for (final k in keys) {
        if (prefs.getString(k) == teamId) await prefs.remove(k);
      }
    } catch (_) {}
  }

  static bool isFollowing(FollowKind k, String id) => of(k).value.contains(id);

  /// Takibin telefon kademesini kaydeder (eski "takımımı takip et" kaydı
  /// dahil).
  static Future<bool> setLevel(FollowKind k, String id, int level) async {
    final uid = _sb.auth.currentUser?.id;
    if (uid == null) return false;
    final before = levels.value;
    levels.value = {...before, levelKey(k, id): level};
    try {
      if (k == FollowKind.league) {
        await _sb
            .from('followed_leagues')
            .update({'push_level': level})
            .eq('user_id', uid)
            .eq('league_id', id);
      } else {
        await _sb
            .from('user_follows')
            .update({'push_level': level})
            .eq('user_id', uid)
            .eq('kind', k == FollowKind.team ? 'team' : 'player')
            .eq('target_id', id);
        if (k == FollowKind.team) {
          await _sb
              .from('followed_teams')
              .update({'push_level': level})
              .eq('user_id', uid)
              .eq('team_id', id);
        }
      }
      return true;
    } catch (_) {
      levels.value = before;
      return false;
    }
  }

  /// Takibi açar/kapatır; yeni durumu döner (hata: eski durum).
  static Future<bool> set(
    FollowKind k,
    String id, {
    required bool follow,
    String? leagueId,
  }) async {
    final n = of(k);
    final before = n.value;
    // Takipten çıkan takımın cihazdaki eski "Takımımı takip et" kaydı da
    // silinir; yoksa ana sayfa onu sunucuya yeniden yazar.
    if (!follow && k == FollowKind.team) await _dropLegacyTeam(id);
    n.value = follow ? {...before, id} : ({...before}..remove(id));
    try {
      final uid = await NotificationPrefsService.ensureUser();
      if (uid == null) throw Exception('Oturum açılamadı.');
      _loadedFor ??= uid;
      if (k == FollowKind.league) {
        await NotificationPrefsService.setFollowedLeague(id, follow);
      } else {
        final kind = k == FollowKind.team ? 'team' : 'player';
        if (follow) {
          await _sb.from('user_follows').upsert({
            'user_id': uid,
            'kind': kind,
            'target_id': id,
            'league_id': ?leagueId,
          }, onConflict: 'user_id,kind,target_id');
        } else {
          await _sb
              .from('user_follows')
              .delete()
              .eq('user_id', uid)
              .eq('kind', kind)
              .eq('target_id', id);
          // Ana sayfadaki eski "Takımımı takip et" kaydı da bırakılır.
          if (k == FollowKind.team) {
            await _sb
                .from('followed_teams')
                .delete()
                .eq('user_id', uid)
                .eq('team_id', id);
          }
        }
      }
      return follow;
    } catch (_) {
      n.value = before;
      return !follow;
    }
  }
}

/// Sarı yıldız: dolu = takipte. [label] varsa hap düğme ("Takip et" /
/// "Takiptesin"), yoksa yalnız ikon. Özellik kapalıysa hiçbir şey çizmez.
class FollowStar extends StatefulWidget {
  const FollowStar({
    super.key,
    required this.kind,
    required this.id,
    this.leagueId,
    this.label = false,
    this.size = 22,
    this.idleColor = const Color(0xFF94A3B8),
    this.dense = false,
  });

  final FollowKind kind;
  final String id;
  final String? leagueId;
  final bool label;
  final double size;
  final Color idleColor;

  /// Sıkışık başlıklarda 34 px dokunma alanı (ör. takım kartı).
  final bool dense;

  @override
  State<FollowStar> createState() => _FollowStarState();
}

class _FollowStarState extends State<FollowStar> {
  static const _gold = Color(0xFFFBBF24);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Follows.load();
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    final follow = !Follows.isFollowing(widget.kind, widget.id);
    setState(() => _busy = true);
    final now = await Follows.set(
      widget.kind,
      widget.id,
      follow: follow,
      leagueId: widget.leagueId,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (now != follow) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Kaydedilemedi. Tekrar deneyin.')),
      );
      return;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            follow ? 'Takip listene eklendi.' : 'Takip listenden çıkarıldı.',
          ),
          action: SnackBarAction(
            label: 'Geri al',
            onPressed: () => Follows.set(
              widget.kind,
              widget.id,
              follow: !follow,
              leagueId: widget.leagueId,
            ),
          ),
        ),
      );
    if (!follow || !mounted) return;
    // Telefonuna ne gelsin? (varsayılan kapalı; seçerse kademe kaydedilir)
    final level = await showFollowLevelPicker(
      context,
      kind: widget.kind,
      current: Follows.levelOf(widget.kind, widget.id),
    );
    if (level != null && level > 0) {
      await Follows.setLevel(widget.kind, widget.id, level);
      if (mounted) PushPrompt.maybeShow(context, PushPromptReason.follow);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppSettings.followListEnabled,
        Follows.of(widget.kind),
      ]),
      builder: (context, _) {
        if (!Follows.visible(context)) return const SizedBox.shrink();
        final on = Follows.isFollowing(widget.kind, widget.id);
        final icon = Icon(
          on ? Icons.star_rounded : Icons.star_outline_rounded,
          size: widget.size,
          color: on ? _gold : widget.idleColor,
        );
        if (!widget.label) {
          return IconButton(
            tooltip: on ? 'Takibi bırak' : 'Takip et',
            onPressed: _toggle,
            icon: icon,
            padding: widget.dense ? EdgeInsets.zero : null,
            constraints: widget.dense
                ? const BoxConstraints(minWidth: 34, minHeight: 34)
                : null,
          );
        }
        return Material(
          color: on ? _gold.withValues(alpha: 0.14) : Colors.white12,
          shape: StadiumBorder(
            side: BorderSide(color: on ? _gold : Colors.white38, width: 1.2),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 6),
                  Text(
                    on ? 'Takiptesin' : 'Takip et',
                    style: TextStyle(
                      color: on ? _gold : Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "Telefonuna ne gelsin?" penceresi: turnuva ve takımda Kapalı · Yalnız
/// sonuç · Tüm detaylar; oyuncuda Gelsin / Gelmesin. Seçilen kademe (0–2)
/// döner; kapatılırsa null.
Future<int?> showFollowLevelPicker(
  BuildContext context, {
  required FollowKind kind,
  int current = 0,
}) {
  final player = kind == FollowKind.player;
  final options = player
      ? const [
          (2, 'Bildirim gelsin', 'Maçta golü, asisti, kartı, maçın oyuncusu'),
          (0, 'Gelmesin', 'Telefona gelmez, uygulama içinde görünür'),
        ]
      : const [
          (0, 'Kapalı', 'Telefona gelmez, uygulama içinde görünür'),
          (1, 'Yalnız sonuç', 'Maç bitince skor'),
          (2, 'Tüm detaylar', 'Maç başladı, goller, ilk yarı, sonuç'),
        ];
  return showAdminPopup<int>(
    context: context,
    builder: (ctx) => AdminDialogCloseOverlay(
      onClose: () => Navigator.pop(ctx),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AdminDialogHeader(
              icon: Icons.notifications_active_outlined,
              title: 'Telefonuna ne gelsin?',
              subtitle: 'Sonra Bildirimler ekranından değiştirebilirsin.',
            ),
            for (final o in options) ...[
              Material(
                color: o.$1 == current
                    ? kAdminAccent.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.04),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: o.$1 == current
                        ? kAdminAccent
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(ctx, o.$1),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.$2,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          o.$3,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    ),
  );
}
