import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/follows.dart';
import '../../core/widgets/web_safe_image.dart';
import '../../core/services/app_style.dart';

/// Takip edilebilecek takım (ad, logo).
typedef FollowTeam = ({String id, String name, String logo});

/// Takım takip penceresi: turnuvanın takımları, her satırda yıldız (birden
/// çok takım seçilebilir). Seçimler Takip Listem'e (user_follows) yazılır;
/// listeden de çıkarılabilir.
class FollowTeamsSheet {
  FollowTeamsSheet._();

  static Future<void> open(
    BuildContext context, {
    required String leagueId,
    required List<FollowTeam> teams,
    String title = 'Takımlarını Takip Et',
  }) async {
    final list = [...teams]..sort((a, b) => a.name.compareTo(b.name));
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF131D33),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Birden çok takım seçebilirsin; Takip Listem\'den '
                  'çıkarabilirsin.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final t in list)
                      ListTile(
                        leading: ClipRRect(
                          borderRadius: AppStyle.r(17),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: t.logo.isEmpty
                                ? Container(
                                    color: AppStyle.c(0xFF1E293B),
                                    alignment: Alignment.center,
                                    child: Text(
                                      t.name.isEmpty
                                          ? '?'
                                          : t.name.characters.first,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  )
                                : WebSafeImage(url: t.logo, fit: BoxFit.cover),
                          ),
                        ),
                        title: Text(
                          t.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        trailing: FollowStar(
                          kind: FollowKind.team,
                          id: t.id,
                          leagueId: leagueId,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Turnuvanın en son aktif sezonunun takımları (Takip Listem için).
  static Future<List<FollowTeam>> leagueTeams(String leagueId) async {
    final sb = Supabase.instance.client;
    final season = await sb
        .from('seasons')
        .select('id')
        .eq('league_id', leagueId)
        .eq('is_active', true)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    final sid = season?['id']?.toString();
    if (sid == null) return const [];
    final rows = await sb
        .from('season_teams')
        .select('team_id, teams(id, name, logo_url)')
        .eq('season_id', sid);
    String s(Object? v) => (v ?? '').toString().trim();
    return [
      for (final r in rows)
        if (r['teams'] is Map)
          (
            id: s((r['teams'] as Map)['id']),
            name: s((r['teams'] as Map)['name']),
            logo: s((r['teams'] as Map)['logo_url']),
          ),
    ];
  }
}
