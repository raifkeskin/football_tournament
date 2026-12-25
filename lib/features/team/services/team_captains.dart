import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Takım kaptanı: sezon kadrosunda 1 Kaptan, 2 2. Kaptan
/// (`season_team_players.captain`). Esame ekranı kaptan İlk 11'deyse onu,
/// değilse 2. kaptanı otomatik seçer.
class TeamCaptains {
  TeamCaptains._();

  /// Son okunan kaptanlar (sezon|takım): ekran yeniden açılınca işaret
  /// beklemeden görünür.
  static final _cache = <String, Map<String, int>>{};

  /// Bellekteki son okuma (yoksa boş).
  static Map<String, int> cached(String seasonId, String teamId) =>
      _cache['${seasonId.trim()}|${teamId.trim()}'] ?? const {};

  /// Oyuncu → kaptan sırası. Okunamazsa (bağlantı yok, sütun yok) son okuma
  /// ya da boş.
  static Future<Map<String, int>> load(String seasonId, String teamId) async {
    final season = seasonId.trim();
    final team = teamId.trim();
    if (season.isEmpty || team.isEmpty) return const {};
    final key = '$season|$team';
    try {
      final rows = await Supabase.instance.client
          .from('season_team_players')
          .select('player_id, captain')
          .eq('season_id', season)
          .eq('team_id', team)
          .eq('is_active', true)
          .not('captain', 'is', null);
      return _cache[key] = {
        for (final r in rows)
          if (r['player_id'] != null && r['captain'] is num)
            r['player_id'].toString(): (r['captain'] as num).toInt(),
      };
    } catch (_) {
      return _cache[key] ?? const {};
    }
  }

  /// Kaptanı belirler; [playerId] null ise o sıradaki kaptanlık kalkar.
  /// Oyuncu öbür kaptanlıktaysa oradan alınır.
  static Future<void> set({
    required String seasonId,
    required String teamId,
    required String? playerId,
    required int rank,
  }) => Supabase.instance.client.rpc(
    'set_team_captain',
    params: {
      'p_season_id': seasonId,
      'p_team_id': teamId,
      'p_player_id': playerId,
      'p_rank': rank,
    },
  );

  static String label(int rank) => rank == 1 ? 'Kaptan' : '2. Kaptan';
}

/// Kadro satırındaki kaptan işareti: Kaptan kırmızı dolu "C", 2. Kaptan
/// kırmızı çerçeveli "C".
class RosterCaptainBadge extends StatelessWidget {
  const RosterCaptainBadge({super.key, required this.rank, this.size = 15});

  final int rank;
  final double size;

  static const _red = Color(0xFFDC2626);

  @override
  Widget build(BuildContext context) {
    final first = rank == 1;
    return Tooltip(
      message: TeamCaptains.label(rank),
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: first ? _red : Colors.transparent,
          borderRadius: BorderRadius.circular(size * 0.25),
          border: Border.all(
            color: first ? Colors.white70 : _red,
            width: first ? 0.8 : 1.2,
          ),
        ),
        child: Text(
          'C',
          style: TextStyle(
            color: first ? Colors.white : _red,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.68,
            height: 1,
          ),
        ),
      ),
    );
  }
}
