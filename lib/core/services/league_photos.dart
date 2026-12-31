import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'active_tournament.dart';
import 'data_versions.dart';

/// Turnuva bazlı profil fotoğrafı (bkz. 20261229120000_tournament_photos.sql).
///
/// Kural: bir turnuvanın ekranlarında o turnuvanın fotoğrafı; yoksa kişinin
/// kendi fotoğrafı; o da yoksa fotoğraf yok. Başka turnuvada çekilen
/// fotoğraf kullanılmaz. Turnuva dışı ekranlar (profil, arama, menü, takip)
/// o an seçili turnuvaya göre çözer.
///
/// Genel fotoğraf (`players.photo_url`) bir turnuva fotoğrafıysa
/// `players.photo_league_id` o turnuvayı gösterir (null = kişinin kendi
/// fotoğrafı). Turnuvanın fotoğraf haritası ({oyuncu: adres}) bir kez okunur
/// ve cihazda saklanır; sürüm (`player_league_photos`) değişmedikçe yeniden
/// indirilmez. Harita veriyle aynı anda istenir: ekran açılışı uzamaz.
class LeaguePhotos {
  LeaguePhotos._();

  static final Map<String, Map<String, String>> _maps = {};
  static final Map<String, Future<void>> _loading = {};
  static final Map<String, String> _seasonLeague = {};
  static final Map<String, Future<String?>> _seasonLoading = {};

  /// Bir harita yüklendikçe ya da değiştikçe artar (ekranlar yeniden çizilir).
  static final version = ValueNotifier<int>(0);

  static const _scopes = ['player_league_photos'];

  static SupabaseClient get _sb => Supabase.instance.client;

  static String _key(String leagueId) => 'league_photos:$leagueId';

  /// Seçili turnuva (turnuva dışı ekranlar bu turnuvaya göre çözer).
  static String? get selectedLeagueId {
    final id = (ActiveTournament.currentLeagueId.value ?? '').trim();
    return id.isEmpty ? null : id;
  }

  /// [leagueId] turnuvasının haritası hazır mı (bellekte).
  static bool ready(String? leagueId) {
    final id = (leagueId ?? '').trim();
    return id.isEmpty || _maps.containsKey(id);
  }

  /// Turnuvanın fotoğraf haritasını yükler: önce cihaz kopyası, sürüm
  /// değişmediyse sunucuya sorulmaz. Hata olursa harita boş kalır (genel
  /// fotoğraf kuralı uygulanır).
  static Future<void> ensure(String? leagueId) {
    final id = (leagueId ?? '').trim();
    if (id.isEmpty || _maps.containsKey(id)) return Future.value();
    return _loading.putIfAbsent(id, () async {
      try {
        final key = _key(id);
        final disk = await VersionedCache.peek(key);
        if (disk is Map) {
          _put(id, disk);
          if (await VersionedCache.unchanged(key, _scopes)) return;
        }
        final stampF = DataVersions.stamp(_scopes);
        final res = await _sb.rpc(
          'league_player_photos',
          params: {'p_league_id': id},
        );
        final map = res is Map ? res : const {};
        _put(id, map);
        unawaited(VersionedCache.save(key, map, await stampF));
      } catch (_) {
        _maps.putIfAbsent(id, () => const {});
      } finally {
        unawaited(_loading.remove(id));
      }
    });
  }

  static void _put(String leagueId, Map<dynamic, dynamic> raw) {
    final next = <String, String>{
      for (final e in raw.entries)
        if ((e.value ?? '').toString().trim().isNotEmpty)
          e.key.toString(): e.value.toString().trim(),
    };
    final prev = _maps[leagueId];
    _maps[leagueId] = next;
    if (prev == null || !mapEquals(prev, next)) version.value++;
  }

  /// Fotoğraf çekilince / değişince: harita sunucudan yeniden okunur.
  static Future<void> refresh(String? leagueId) {
    final id = (leagueId ?? '').trim();
    if (id.isEmpty) return Future.value();
    _maps.remove(id);
    DataVersions.forget();
    return ensure(id);
  }

  /// Sezonun turnuvası: değişmez; bir kez okunur, cihazda saklanır.
  static Future<String?> leagueOfSeason(String? seasonId) {
    final sid = (seasonId ?? '').trim();
    if (sid.isEmpty) return Future.value();
    final known = _seasonLeague[sid];
    if (known != null) return Future.value(known);
    return _seasonLoading.putIfAbsent(sid, () async {
      try {
        final key = 'season_league:$sid';
        final disk = await VersionedCache.peek(key);
        if (disk is String && disk.isNotEmpty) {
          _seasonLeague[sid] = disk;
          return disk;
        }
        final r = await _sb
            .from('seasons')
            .select('league_id')
            .eq('id', sid)
            .maybeSingle();
        final lid = (r?['league_id'] ?? '').toString().trim();
        if (lid.isEmpty) return null;
        _seasonLeague[sid] = lid;
        unawaited(VersionedCache.save(key, lid, null));
        return lid;
      } catch (_) {
        return null;
      } finally {
        unawaited(_seasonLoading.remove(sid));
      }
    });
  }

  /// Sezonun turnuva haritası (sezon → turnuva → harita); turnuva kimliği.
  static Future<String?> ensureSeason(String? seasonId) async {
    final lid = await leagueOfSeason(seasonId);
    await ensure(lid);
    return lid;
  }

  /// Bilinen sezon → turnuva eşleşmesi (veri zaten varsa sorgusuz).
  static void rememberSeason(String? seasonId, String? leagueId) {
    final s = (seasonId ?? '').trim();
    final l = (leagueId ?? '').trim();
    if (s.isNotEmpty && l.isNotEmpty) _seasonLeague[s] = l;
  }

  /// [playerId]'nin [leagueId] turnuvası için çekilmiş fotoğrafı (yalnız
  /// turnuva fotoğrafı; kendi fotoğrafına düşmez). Harita yüklü olmalı.
  static String? leaguePhotoOf(String playerId, String? leagueId) {
    final lid = (leagueId ?? '').trim();
    return lid.isEmpty ? null : _maps[lid]?[playerId];
  }

  /// [playerId] için [leagueId] turnuvasında gösterilecek fotoğraf. [url]
  /// oyuncunun genel fotoğrafı, [urlLeagueId] onun hangi turnuvanın
  /// fotoğrafı olduğu (null = kişinin kendi fotoğrafı). [leagueId] null ise
  /// (turnuva yok) yalnız kişinin kendi fotoğrafı.
  static String? pick(
    String playerId, {
    String? url,
    String? urlLeagueId,
    String? leagueId,
  }) {
    final lid = (leagueId ?? '').trim();
    if (lid.isNotEmpty) {
      final own = _maps[lid]?[playerId];
      if (own != null) return own;
    }
    final u = (url ?? '').trim();
    if (u.isEmpty) return null;
    final ul = (urlLeagueId ?? '').trim();
    if (ul.isEmpty || ul == lid) return u;
    return null;
  }

  /// `players` satırı (id, photo_url, photo_league_id): photo_url turnuvaya
  /// göre seçilmiş kopya.
  static Map<String, dynamic> applyToRow(
    Map<String, dynamic> row,
    String? leagueId,
  ) {
    final id = (row['id'] ?? '').toString();
    if (id.isEmpty) return row;
    return {
      ...row,
      'photo_url': pick(
        id,
        url: row['photo_url']?.toString(),
        urlLeagueId: row['photo_league_id']?.toString(),
        leagueId: leagueId,
      ),
    };
  }
}
