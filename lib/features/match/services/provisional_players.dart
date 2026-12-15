import 'package:supabase_flutter/supabase_flutter.dart';

/// Geçici oyuncu: maç günü esame kağıdında olup kadroda olmayan kişi;
/// kurucu başkan / bölge sorumlusu onayıyla eklenir, maçtan sonra Yönetim
/// Paneli ⚠ sekmesinde kimliği okutulur, bir kişiyle eşlenir ya da bilgileri
/// tamamlanır (bkz. migration 20261215180000_provisional_players).
class ProvisionalPlayers {
  ProvisionalPlayers._();

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Geçici oyuncu ekler; yeni oyuncunun id'si döner.
  static Future<String> add({
    required String matchId,
    required String teamId,
    required String name,
    String? jersey,
    int? birthYear,
  }) async {
    final res = await _sb.rpc(
      'provisional_player_add',
      params: {
        'p_match_id': matchId,
        'p_team_id': teamId,
        'p_name': name,
        'p_jersey': jersey,
        'p_birth_year': birthYear,
      },
    );
    return res.toString();
  }

  /// Sezonda takımın açık geçici oyuncuları (esamede kırmızı işaret).
  static Future<Set<String>> idsFor(String seasonId, String teamId) async {
    try {
      final rows = await _sb
          .from('provisional_players')
          .select('player_id')
          .eq('season_id', seasonId)
          .eq('team_id', teamId);
      return {for (final r in rows) r['player_id'].toString()};
    } catch (_) {
      return const {};
    }
  }

  static Future<List<Map<String, dynamic>>> list(String? leagueId) async {
    final res = await _sb.rpc(
      'provisional_players_list',
      params: {'p_league_id': leagueId},
    );
    return [
      for (final r in (res as List? ?? const []))
        Map<String, dynamic>.from(r as Map),
    ];
  }

  static Future<List<Map<String, dynamic>>> candidates(
    String playerId,
    String q,
  ) async {
    final res = await _sb.rpc(
      'provisional_candidates',
      params: {'p_player_id': playerId, 'p_q': q},
    );
    return [
      for (final r in (res as List? ?? const []))
        Map<String, dynamic>.from(r as Map),
    ];
  }

  static Future<void> merge(String playerId, String realId) => _sb.rpc(
    'provisional_player_merge',
    params: {'p_player_id': playerId, 'p_real_id': realId},
  );

  static Future<void> complete({
    required String playerId,
    required String name,
    required String surname,
    required DateTime birth,
    String? phone,
  }) => _sb.rpc(
    'provisional_player_complete',
    params: {
      'p_player_id': playerId,
      'p_name': name,
      'p_surname': surname,
      'p_birth':
          '${birth.year.toString().padLeft(4, '0')}-'
          '${birth.month.toString().padLeft(2, '0')}-'
          '${birth.day.toString().padLeft(2, '0')}',
      'p_phone': phone,
    },
  );

  static Future<void> remove(String playerId) => _sb.rpc(
    'provisional_player_remove',
    params: {'p_player_id': playerId},
  );

  /// Sunucu hatasının kullanıcıya gösterilecek metni.
  static String errorText(Object e) =>
      e is PostgrestException ? e.message : '$e';
}
