import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/app_session.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';

/// Kadrodaki bir futbolcunun uygulama durumu.
class TeamAdoptionPlayer {
  const TeamAdoptionPlayer({
    required this.name,
    required this.registered,
    required this.hasPhone,
  });

  final String name;

  /// Profili bir uygulama hesabına bağlı.
  final bool registered;

  /// Telefon numarası sistemde kayıtlı (numaranın kendisi gelmez).
  final bool hasPhone;
}

/// Kadronun uygulamaya katılımı (takım sayfasında yetkililere): kaç
/// futbolcunun profili bir hesaba bağlı. Sunucu (`team_app_adoption`) yalnız
/// admine, `team_adoption_enabled` açıkken kurucu başkan, bölge sorumlusu ve
/// takım sorumlusuna da verir; diğerlerine null döner.
class TeamAdoption {
  const TeamAdoption({
    required this.total,
    required this.registered,
    required this.withPhone,
    required this.players,
  });

  final int total;
  final int registered;
  final int withPhone;
  final List<TeamAdoptionPlayer> players;

  int get unregistered => total - registered;
  int get percent => total == 0 ? 0 : (registered * 100 / total).round();

  static TeamAdoption? parse(Object? r) {
    if (r is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return TeamAdoption(
      total: n(r['total']),
      registered: n(r['registered']),
      withPhone: n(r['with_phone']),
      players: [
        for (final p in (r['players'] as List? ?? const []))
          if (p is Map)
            TeamAdoptionPlayer(
              name: (p['name'] ?? '').toString().trim(),
              registered: p['registered'] == true,
              hasPhone: p['has_phone'] == true,
            ),
      ],
    );
  }

  static final Map<String, TeamAdoption> _cache = {};

  /// Bu oturumda daha önce okunan değer: ekran açılır açılmaz şerit çizilir.
  static TeamAdoption? cached(String seasonId, String teamId) =>
      _cache['$seasonId|$teamId'];

  /// Bu rol bilgiyi görebilir mi (görmeyecek kişide istek hiç atılmaz).
  static bool mayView(AppSessionState s) =>
      s.isAdmin ||
      s.hasManagementPanel ||
      s.isManager ||
      s.managedTeams.isNotEmpty;

  /// Sunucudan okur; yetki yoksa ya da okunamazsa null.
  static Future<TeamAdoption?> load(String seasonId, String teamId) async {
    try {
      final r = await Supabase.instance.client.rpc(
        'team_app_adoption',
        params: {'p_season_id': seasonId, 'p_team_id': teamId},
      );
      final a = parse(r);
      final key = '$seasonId|$teamId';
      if (a == null) {
        _cache.remove(key);
      } else {
        _cache[key] = a;
      }
      return a;
    } catch (_) {
      return cached(seasonId, teamId);
    }
  }
}

/// Takım bandındaki ince şerit: "Uygulamada 7 / 18 ▬▬ %39 ›".
class TeamAdoptionStrip extends StatelessWidget {
  const TeamAdoptionStrip({super.key, required this.data, this.onTap});

  final TeamAdoption data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0F172A).withValues(alpha: 0.38),
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.smartphone_rounded, size: 16, color: kAdminAccent),
              const SizedBox(width: 6),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Uygulamada ',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 11.5,
                      ),
                    ),
                    TextSpan(
                      text: '${data.registered} / ${data.total}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: AdoptionBar(percent: data.percent)),
              const SizedBox(width: 10),
              Text(
                '%${data.percent}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: kAdminMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// İnce oran çubuğu (vurgu renginde dolgu).
class AdoptionBar extends StatelessWidget {
  const AdoptionBar({super.key, required this.percent, this.height = 6});

  final int percent;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.white.withValues(alpha: 0.14)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: (percent.clamp(0, 100)) / 100,
              child: ColoredBox(color: kAdminAccent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Şeride dokununca: oran ve kayıtlı / kayıtlı değil listesi.
Future<void> showTeamAdoptionDialog({
  required BuildContext context,
  required TeamAdoption data,
  required String title,
}) {
  final waiting = [
    for (final p in data.players)
      if (!p.registered) p,
  ];
  final joined = [
    for (final p in data.players)
      if (p.registered) p,
  ];
  Widget group(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
    child: Text(
      label,
      style: const TextStyle(
        color: kAdminMuted,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );
  Widget tag(bool phone) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: (phone ? kAdminAccent : kAdminMuted).withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      phone ? 'Telefonu var' : 'Telefonu yok',
      style: TextStyle(
        color: phone ? kAdminAccent : kAdminMuted,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  Widget list(List<TeamAdoptionPlayer> people, {required bool showPhone}) =>
      Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          children: [
            for (var i = 0; i < people.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        people[i].name.isEmpty ? 'Futbolcu' : people[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (showPhone) ...[
                      const SizedBox(width: 8),
                      tag(people[i].hasPhone),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(ctx),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
          ),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: adminDialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.only(right: 40),
                child: Text(
                  'Uygulama katılımı',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (title.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 40),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '%${data.percent}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AdoptionBar(percent: data.percent, height: 8),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${data.registered} / ${data.total}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    if (waiting.isNotEmpty) ...[
                      group('KAYITLI DEĞİL · ${waiting.length}'),
                      list(waiting, showPhone: true),
                    ],
                    if (joined.isNotEmpty) ...[
                      group('KAYITLI · ${joined.length}'),
                      list(joined, showPhone: false),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
