import 'package:football_tournament/core/services/season_category.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/services/league_scope.dart';
import '../../../../core/utils/table_feed.dart';
import '../../../../core/utils/realtime_signal.dart';
import '../../../../core/utils/resilient_stream.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:convert';

import '../interfaces/i_league_service.dart';
import '../../../../core/config/app_config.dart';
import '../../../player/models/award.dart';
import '../../models/league.dart';
import '../../models/league_extras.dart';
import '../../../match/models/match.dart';
import 'package:football_tournament/core/services/view_as.dart';

class SupabaseLeagueService implements ILeagueService {
  SupabaseLeagueService({
    SupabaseClient? client,
    Future<List<Map<String, dynamic>>> Function(Map<String, dynamic> payload)?
    insertLeagueSelectId,
    Future<void> Function(Map<String, dynamic> payload)? upsertLeague,
    Stream<List<Map<String, dynamic>>> Function()? streamLeagues,
    Future<void> Function({
      required String table,
      required String column,
      required String value,
    })?
    deleteWhereEq,
  }) : _client = client ?? Supabase.instance.client,
       _insertLeagueSelectId = insertLeagueSelectId,
       _upsertLeague = upsertLeague,
       _streamLeagues = streamLeagues,
       _deleteWhereEq = deleteWhereEq;

  final SupabaseClient _client;
  final Future<List<Map<String, dynamic>>> Function(
    Map<String, dynamic> payload,
  )?
  _insertLeagueSelectId;
  final Future<void> Function(Map<String, dynamic> payload)? _upsertLeague;
  final Stream<List<Map<String, dynamic>>> Function()? _streamLeagues;
  final Future<void> Function({
    required String table,
    required String column,
    required String value,
  })?
  _deleteWhereEq;

  DateTime? _readDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s);
  }

  @override
  Stream<List<League>> watchLeagues() {
    AppConfig.sqlLogStart(
      table: 'leagues',
      operation: 'STREAM',
      filters: 'order=name asc',
    );

    final injected = _streamLeagues;
    if (injected != null) {
      return injected().map(
        (rows) => rows.map((r) => League.fromMap(r)).toList(),
      );
    }

    // Önce normal sorgu, canlı bağlantı arkadan (bkz. watchTableRows).
    // Tablo küçük; pasife alınan turnuva da yakalansın diye filtre burada.
    return watchTableRows(_client, table: 'leagues', orderBy: 'name').map(
      (rows) => rows
          .where((r) => r['status'] == 'active')
          // Giriş yapan kişi yalnızca kendi turnuvalarını görür.
          .where((r) => LeagueScope.allows(r['id']?.toString()))
          .map((r) => League.fromMap(r))
          .toList(),
    );
  }

  @override
  Stream<League?> watchLeagueById(String leagueId) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<League?>.empty();
    AppConfig.sqlLogStart(
      table: 'leagues',
      operation: 'STREAM',
      filters: 'primaryKey=id | clientFilter=id=$id',
    );
    return watchTableRows(
      _client,
      table: 'leagues',
      column: 'id',
      value: id,
    ).map((rows) {
      final row = rows.cast<Map<String, dynamic>>().firstWhere(
        (r) => (r['id'] ?? '').toString().trim() == id,
        orElse: () => const <String, dynamic>{},
      );
      return row.isEmpty ? null : League.fromMap(row);
    });
  }

  @override
  Stream<String> watchLeagueName(String leagueId) {
    return watchLeagueById(leagueId).map((l) => (l?.name ?? '').trim());
  }

  @override
  Future<String> addLeague(League league) async {
    try {
      AppConfig.sqlLogStart(table: 'leagues', operation: 'INSERT');
      final payload = Map<String, dynamic>.from(league.toMap(snakeCase: true));

      final id = (payload['id'] ?? '').toString().trim();
      if (id.isEmpty) payload.remove('id');

      String? toNullIfBlank(dynamic v) {
        final s = (v ?? '').toString().trim();
        return s.isEmpty ? null : s;
      }

      String? dateOnly(dynamic v) {
        final s = (v ?? '').toString().trim();
        if (s.isEmpty) return null;
        final t = s.split('T').first.trim();
        return t.isEmpty ? null : t;
      }

      payload['logo_url'] = toNullIfBlank(payload['logo_url']);
      payload['youtube_url'] = toNullIfBlank(payload['youtube_url']);
      payload['instagram_url'] = toNullIfBlank(payload['instagram_url']);
      payload['access_code'] = toNullIfBlank(payload['access_code']);

      payload['start_date'] = dateOnly(payload['start_date']);
      payload['end_date'] = dateOnly(payload['end_date']);
      payload['transfer_start_date'] = dateOnly(payload['transfer_start_date']);
      payload['transfer_end_date'] = dateOnly(payload['transfer_end_date']);

      payload.putIfAbsent('starting_player_count', () => 11);
      payload.putIfAbsent('sub_player_count', () => 7);

      payload.remove('groups');

      final injected = _insertLeagueSelectId;
      final List<Map<String, dynamic>> rows;
      if (injected != null) {
        rows = await injected(payload);
      } else {
        final res = await _client
            .from('leagues')
            .insert(payload)
            .select('id')
            .limit(1);
        rows = (res as List)
            .cast<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }

      if (rows.isNotEmpty) {
        final row = rows.first;
        AppConfig.sqlLogResult(table: 'leagues', operation: 'INSERT', count: 1);
        final newId = (row['id'] ?? '').toString().trim();
        if (newId.isEmpty) {
          throw Exception('Supabase INSERT başarılı görünüyor ama id dönmedi.');
        }
        return newId;
      }

      AppConfig.sqlLogResult(table: 'leagues', operation: 'INSERT', count: 0);
      throw Exception('Supabase INSERT sonucu boş döndü.');
    } catch (e) {
      AppConfig.sqlLogResult(table: 'leagues', operation: 'INSERT', error: e);
      debugPrint('[SQL LOG] leagues INSERT hata: $e');
      final keys = Map<String, dynamic>.from(league.toMap(snakeCase: true))
        ..remove('groups');
      debugPrint('[SQL LOG] leagues INSERT alanlar: ${keys.keys.toList()}');
      throw Exception('Supabase leagues INSERT hatası: $e');
    }
  }

  @override
  Future<void> updateLeague(League league) async {
    final id = league.id.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'leagues',
        operation: 'UPSERT',
        filters: 'onConflict=id | id=$id',
      );
      final payload = Map<String, dynamic>.from(league.toMap(snakeCase: true));

      String? toNullIfBlank(dynamic v) {
        final s = (v ?? '').toString().trim();
        return s.isEmpty ? null : s;
      }

      String? dateOnly(dynamic v) {
        final s = (v ?? '').toString().trim();
        if (s.isEmpty) return null;
        final t = s.split('T').first.trim();
        return t.isEmpty ? null : t;
      }

      payload['logo_url'] = toNullIfBlank(payload['logo_url']);
      payload['youtube_url'] = toNullIfBlank(payload['youtube_url']);
      payload['instagram_url'] = toNullIfBlank(payload['instagram_url']);
      payload['access_code'] = toNullIfBlank(payload['access_code']);

      payload['start_date'] = dateOnly(payload['start_date']);
      payload['end_date'] = dateOnly(payload['end_date']);
      payload['transfer_start_date'] = dateOnly(payload['transfer_start_date']);
      payload['transfer_end_date'] = dateOnly(payload['transfer_end_date']);

      payload.putIfAbsent('starting_player_count', () => 11);
      payload.putIfAbsent('sub_player_count', () => 7);
      payload.remove('groups');

      final injected = _upsertLeague;
      if (injected != null) {
        await injected(payload);
      } else {
        await _client.from('leagues').upsert(payload, onConflict: 'id');
      }
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPSERT', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPSERT', error: e);
      debugPrint('[SQL LOG] leagues UPSERT hata: $e');
      debugPrint('[SQL LOG] leagues UPSERT id=$id');
      throw Exception('Supabase leagues UPSERT hatası: $e');
    }
  }

  Future<void> _deleteEq({
    required String table,
    required String column,
    required String value,
  }) async {
    final injected = _deleteWhereEq;
    if (injected != null) {
      await injected(table: table, column: column, value: value);
      return;
    }
    await _client.from(table).delete().eq(column, value);
  }

  @override
  Future<void> deleteLeagueCascade(String leagueId) async {
    final id = leagueId.trim();
    if (id.isEmpty) return;
    Object? firstError;
    final seasonIds = <String>[];
    try {
      final res = await _client
          .from('seasons')
          .select('id')
          .eq('league_id', id);
      final rows = (res as List).cast<Map<String, dynamic>>();
      for (final r in rows) {
        final sid = (r['id'] ?? '').toString().trim();
        if (sid.isNotEmpty) seasonIds.add(sid);
      }
    } catch (e) {
      firstError ??= e;
    }
    try {
      AppConfig.sqlLogStart(
        table: 'match_events',
        operation: 'DELETE',
        filters: 'league_id=$id',
      );
      await _deleteEq(table: 'match_events', column: 'league_id', value: id);
      AppConfig.sqlLogResult(table: 'match_events', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(
        table: 'match_events',
        operation: 'DELETE',
        error: e,
      );
    }
    try {
      AppConfig.sqlLogStart(
        table: 'match_lineups',
        operation: 'DELETE',
        filters: 'league_id=$id',
      );
      await _deleteEq(table: 'match_lineups', column: 'league_id', value: id);
      AppConfig.sqlLogResult(table: 'match_lineups', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(
        table: 'match_lineups',
        operation: 'DELETE',
        error: e,
      );
    }
    try {
      AppConfig.sqlLogStart(
        table: 'matches',
        operation: 'DELETE',
        filters: 'league_id=$id',
      );
      await _deleteEq(table: 'matches', column: 'league_id', value: id);
      AppConfig.sqlLogResult(table: 'matches', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'matches', operation: 'DELETE', error: e);
    }
    try {
      AppConfig.sqlLogStart(
        table: 'rosters',
        operation: 'DELETE',
        filters: 'league_id=$id',
      );
      await _deleteEq(table: 'rosters', column: 'league_id', value: id);
      AppConfig.sqlLogResult(table: 'rosters', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'rosters', operation: 'DELETE', error: e);
    }
    try {
      AppConfig.sqlLogStart(
        table: 'transfers',
        operation: 'DELETE',
        filters: 'league_id=$id',
      );
      await _deleteEq(table: 'transfers', column: 'league_id', value: id);
      AppConfig.sqlLogResult(table: 'transfers', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'transfers', operation: 'DELETE', error: e);
    }
    try {
      if (seasonIds.isNotEmpty) {
        AppConfig.sqlLogStart(
          table: 'groups',
          operation: 'DELETE',
          filters: 'season_id IN (${seasonIds.length})',
        );
        await _client.from('groups').delete().inFilter('season_id', seasonIds);
        AppConfig.sqlLogResult(table: 'groups', operation: 'DELETE');
      }
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'groups', operation: 'DELETE', error: e);
    }
    try {
      if (seasonIds.isNotEmpty) {
        AppConfig.sqlLogStart(
          table: 'teams',
          operation: 'DELETE',
          filters: 'season_id IN (${seasonIds.length})',
        );
        await _client.from('teams').delete().inFilter('season_id', seasonIds);
        AppConfig.sqlLogResult(table: 'teams', operation: 'DELETE');
      }
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'teams', operation: 'DELETE', error: e);
    }
    try {
      AppConfig.sqlLogStart(
        table: 'leagues',
        operation: 'DELETE',
        filters: 'id=$id',
      );
      await _deleteEq(table: 'leagues', column: 'id', value: id);
      AppConfig.sqlLogResult(table: 'leagues', operation: 'DELETE');
    } catch (e) {
      firstError ??= e;
      AppConfig.sqlLogResult(table: 'leagues', operation: 'DELETE', error: e);
    }
    if (firstError != null) {
      throw firstError;
    }
  }

  @override
  Future<void> setDefaultLeague({required String leagueId}) async {
    final id = leagueId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'leagues',
        operation: 'UPDATE',
        filters: 'is_default=false WHERE id<>$id',
      );
      await _client.from('leagues').update({'is_default': false}).neq('id', id);
      AppConfig.sqlLogStart(
        table: 'leagues',
        operation: 'UPDATE',
        filters: 'is_default=true WHERE id=$id',
      );
      await _client.from('leagues').update({'is_default': true}).eq('id', id);
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPDATE');
    } catch (e) {
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPDATE', error: e);
    }
  }

  @override
  Future<void> setLeagueDefaultFlag({
    required String leagueId,
    required bool isDefault,
  }) async {
    final id = leagueId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'leagues',
        operation: 'UPDATE',
        filters: 'id=$id',
      );
      await _client
          .from('leagues')
          .update({'is_default': isDefault})
          .eq('id', id);
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPDATE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'leagues', operation: 'UPDATE', error: e);
    }
  }

  @override
  Stream<List<GroupModel>> watchGroups(String leagueId) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<List<GroupModel>>.empty();
    AppConfig.sqlLogStart(
      table: 'groups',
      operation: 'STREAM',
      filters: 'primaryKey=id | clientFilter=season_id=$id',
    );
    return watchTableRows(
      _client,
      table: 'groups',
      column: 'season_id',
      value: id,
      orderBy: 'name',
    ).map((rows) {
      final filtered = rows.where(
        (r) => (r['season_id'] ?? '').toString().trim() == id,
      );
      return filtered
          .map((r) => GroupModel.fromMap(r, (r['id'] ?? '').toString()))
          .toList();
    });
  }

  @override
  Future<void> addGroup(GroupModel group) async {
    try {
      AppConfig.sqlLogStart(
        table: 'groups',
        operation: 'INSERT',
        filters: 'season_id=${group.seasonId}',
      );
      final payload = group.toMap(snakeCase: true);
      await _client.from('groups').insert(payload);
      AppConfig.sqlLogResult(table: 'groups', operation: 'INSERT', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'groups', operation: 'INSERT', error: e);
    }
  }

  @override
  Future<void> deleteGroupCascade(String groupId) async {
    final id = groupId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'matches',
        operation: 'DELETE',
        filters: 'group_id=$id',
      );
      await _client.from('matches').delete().eq('group_id', id);
      AppConfig.sqlLogResult(table: 'matches', operation: 'DELETE');
    } catch (e) {
      AppConfig.sqlLogResult(table: 'matches', operation: 'DELETE', error: e);
    }
    try {
      AppConfig.sqlLogStart(
        table: 'season_teams',
        operation: 'UPDATE',
        filters: 'group_id=null WHERE group_id=$id',
      );
      await _client
          .from('season_teams')
          .update({'group_id': null, 'group_name': null})
          .eq('group_id', id);
      AppConfig.sqlLogResult(table: 'season_teams', operation: 'UPDATE');
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'season_teams',
        operation: 'UPDATE',
        error: e,
      );
    }
    try {
      AppConfig.sqlLogStart(
        table: 'groups',
        operation: 'DELETE',
        filters: 'id=$id',
      );
      await _client.from('groups').delete().eq('id', id);
      AppConfig.sqlLogResult(table: 'groups', operation: 'DELETE');
    } catch (e) {
      AppConfig.sqlLogResult(table: 'groups', operation: 'DELETE', error: e);
    }
  }

  @override
  Future<List<String>> listPitchesOnce() async {
    try {
      AppConfig.sqlLogStart(
        table: 'pitches',
        operation: 'SELECT',
        filters: 'columns=name | order=name asc',
      );
      final res = await _client
          .from('pitches')
          .select('name')
          .order('name', ascending: true);
      AppConfig.sqlLogResult(
        table: 'pitches',
        operation: 'SELECT',
        count: res.length,
      );
      return res
          .map((e) => (e as Map)['name']?.toString() ?? '')
          .where((e) => e.trim().isNotEmpty)
          .toList();
    } catch (e) {
      AppConfig.sqlLogResult(table: 'pitches', operation: 'SELECT', error: e);
      return const [];
    }
  }

  @override
  Stream<List<Pitch>> watchPitches() {
    try {
      AppConfig.sqlLogStart(
        table: 'pitches',
        operation: 'STREAM',
        filters: 'primaryKey=id | order=name asc',
      );
      return watchTableRows(_client, table: 'pitches', orderBy: 'name').map((
        rows,
      ) {
        return rows.map((r) {
          final name = (r['name'] ?? '').toString();
          return Pitch(
            id: (r['id'] ?? '').toString(),
            name: name,
            city: (r['city'] ?? '').toString(),
            country: (r['country'] ?? '').toString(),
            location: (r['location'] ?? '').toString(),
            photoUrl: (r['photo_url'] ?? '').toString().trim().isEmpty
                ? null
                : r['photo_url'].toString(),
          );
        }).toList();
      });
    } catch (e) {
      AppConfig.sqlLogResult(table: 'pitches', operation: 'STREAM', error: e);
      return const Stream<List<Pitch>>.empty();
    }
  }

  @override
  Future<void> addPitch({
    required String name,
    String? city,
    String? country,
    String? location,
    String? photoUrl,
  }) async {
    final n = name.trim();
    if (n.isEmpty) return;
    final c = (city ?? '').trim();
    final co = (country ?? '').trim();
    final loc = (location ?? '').trim();
    try {
      AppConfig.sqlLogStart(
        table: 'pitches',
        operation: 'INSERT',
        filters: 'name=$n | city=$c | country=$co',
      );
      await _client.from('pitches').insert({
        'name': n,
        'city': c.isEmpty ? null : c,
        'country': co.isEmpty ? null : co,
        'location': loc.isEmpty ? null : loc,
        'photo_url': (photoUrl ?? '').trim().isEmpty ? null : photoUrl,
      });
      AppConfig.sqlLogResult(table: 'pitches', operation: 'INSERT', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'pitches', operation: 'INSERT', error: e);
      rethrow; // ekran hatayı gösterebilsin
    }
  }

  @override
  Future<void> updatePitch({
    required String pitchId,
    required String name,
    String? city,
    String? country,
    String? location,
    String? photoUrl,
  }) async {
    final id = pitchId.trim();
    final n = name.trim();
    if (id.isEmpty || n.isEmpty) return;
    String? clean(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    try {
      AppConfig.sqlLogStart(
        table: 'pitches',
        operation: 'UPDATE',
        filters: 'id=$id',
      );
      final updated = await _client
          .from('pitches')
          .update({
            'name': n,
            'city': clean(city),
            'country': clean(country),
            'location': clean(location),
            'photo_url': clean(photoUrl),
          })
          .eq('id', id)
          .select('id');
      if (updated.isEmpty) {
        throw Exception('Saha güncellenemedi (kayıt yok ya da yetki yok).');
      }
      AppConfig.sqlLogResult(table: 'pitches', operation: 'UPDATE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'pitches', operation: 'UPDATE', error: e);
      rethrow;
    }
  }

  @override
  Future<void> deletePitch(String pitchId) async {
    final id = pitchId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'pitches',
        operation: 'DELETE',
        filters: 'id=$id',
      );
      await _client.from('pitches').delete().eq('id', id);
      AppConfig.sqlLogResult(table: 'pitches', operation: 'DELETE');
    } catch (e) {
      AppConfig.sqlLogResult(table: 'pitches', operation: 'DELETE', error: e);
      // Ör. sahaya bağlı maç varsa silme reddedilir; ekran bunu göstermeli.
      rethrow;
    }
  }

  static const _newsColumns =
      'id, season_id, content, is_published, image_url, image_urls, card_image_url, '
      'like_count, created_at, publish_until, region_id, live_draw_id, '
      'auto_kind, match_id, week, auto_data, link_url, kicker, headline, article, deck, summary, pending_until, '
      'reactions, comment_count, poll, pinned_at, sponsor_id, sponsors(name, logo_url)';

  /// Haberde en fazla 5 fotoğraf (veritabanı da sınırlar).
  static List<String> _cleanImages(List<String> urls) =>
      urls.map((u) => u.trim()).where((u) => u.isNotEmpty).take(5).toList();

  /// Sezon → turnuva eşlemesi (haberde league_id yok, sezondan bulunur).
  /// Bilinmeyen sezon gelirse (yeni sezon) bir kez yeniden okunur.
  Map<String, String> _seasonLeague = const {};

  Future<Map<String, String>> _seasonLeagues(
    List<Map<String, dynamic>> rows,
  ) async {
    final missing = rows.any(
      (r) => !_seasonLeague.containsKey((r['season_id'] ?? '').toString()),
    );
    if (missing) {
      try {
        final res = await _client.from('seasons').select('id, league_id');
        _seasonLeague = {
          for (final s in res)
            s['id'].toString(): (s['league_id'] ?? '').toString(),
        };
      } catch (_) {}
    }
    return _seasonLeague;
  }

  /// Yeni haberin sezonu: verilen sezon, yoksa bölgenin sezonu, o da yoksa
  /// turnuvanın aktif (en yeni) sezonu.
  Future<String> _newsSeasonId({
    required String leagueId,
    String? seasonId,
    String? regionId,
  }) async {
    final given = (seasonId ?? '').trim();
    if (given.isNotEmpty) return given;
    final region = (regionId ?? '').trim();
    if (region.isNotEmpty) {
      final r = await _client
          .from('season_regions')
          .select('season_id')
          .eq('id', region)
          .maybeSingle();
      final s = (r?['season_id'] ?? '').toString();
      if (s.isNotEmpty) return s;
    }
    final rows = await _client
        .from('seasons')
        .select('id, is_active')
        .eq('league_id', leagueId)
        .order('start_date', ascending: false);
    if (rows.isEmpty) {
      throw Exception('Turnuvanın sezonu yok; önce sezon eklenmeli.');
    }
    // Birden çok aktif sezon (yaş kategorisi): seçili kategori.
    return SeasonCategory.preferActive(leagueId, rows)['id'].toString();
  }

  NewsItem _newsFromRow(
    Map<String, dynamic> r, [
    Map<String, String> leagueOf = const {},
  ]) {
    final season = r['seasons'];
    final s = season is Map ? season : const <String, dynamic>{};
    final league = s['leagues'] ?? r['leagues'];
    final l = league is Map ? league : const <String, dynamic>{};
    final seasonId = (r['season_id'] ?? '').toString();
    final img = (r['image_url'] ?? '').toString().trim();
    final logo = (l['logo_url'] ?? '').toString().trim();
    final imgs = [
      for (final u in (r['image_urls'] as List? ?? const []))
        if (u.toString().trim().isNotEmpty) u.toString().trim(),
    ];
    return NewsItem(
      id: (r['id'] ?? '').toString(),
      tournamentId: (s['league_id'] ?? leagueOf[seasonId] ?? '').toString(),
      seasonId: seasonId,
      content: (r['content'] ?? '').toString(),
      isPublished: r['is_published'] == true,
      createdAt: _readDate(r['created_at']),
      imageUrl: img.isEmpty ? null : img,
      imageUrls: imgs.isEmpty && img.isNotEmpty ? [img] : imgs,
      cardImageUrl: (r['card_image_url'] ?? '').toString().trim().isEmpty
          ? null
          : r['card_image_url'].toString().trim(),
      likeCount: (r['like_count'] as num?)?.toInt() ?? 0,
      leagueName: (l['name'] ?? '').toString().trim(),
      leagueLogoUrl: logo.isEmpty ? null : logo,
      leagueIsPrivate: l['is_private'] == true,
      liveDrawId: (r['live_draw_id'] ?? '').toString().trim().isEmpty
          ? null
          : r['live_draw_id'].toString(),
      autoKind: (r['auto_kind'] ?? '').toString().isEmpty
          ? null
          : r['auto_kind'].toString(),
      matchId: (r['match_id'] ?? '').toString().isEmpty
          ? null
          : r['match_id'].toString(),
      week: (r['week'] as num?)?.toInt(),
      autoData: r['auto_data'] is Map
          ? Map<String, dynamic>.from(r['auto_data'] as Map)
          : null,
      linkUrl: (r['link_url'] ?? '').toString().trim().isEmpty
          ? null
          : r['link_url'].toString().trim(),
      pendingUntil: _readDate(r['pending_until']),
      pinnedAt: _readDate(r['pinned_at']),
      sponsorId: (r['sponsor_id'] ?? '').toString().isEmpty
          ? null
          : r['sponsor_id'].toString(),
      sponsorName:
          (r['sponsors'] is Map ? (r['sponsors'] as Map)['name'] ?? '' : '')
              .toString()
              .trim(),
      sponsorLogo:
          r['sponsors'] is Map &&
              ((r['sponsors'] as Map)['logo_url'] ?? '').toString().isNotEmpty
          ? (r['sponsors'] as Map)['logo_url'].toString()
          : null,
      reactions: {
        if (r['reactions'] is Map)
          for (final e in (r['reactions'] as Map).entries)
            if (int.tryParse(e.key.toString()) != null && e.value is num)
              int.parse(e.key.toString()): (e.value as num).toInt(),
      },
      commentCount: (r['comment_count'] as num?)?.toInt() ?? 0,
      poll: {
        if (r['poll'] is Map)
          for (final e in (r['poll'] as Map).entries)
            if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      article: (r['article'] ?? '').toString().trim().isEmpty
          ? null
          : r['article'].toString().trim(),
      deck: (r['deck'] ?? '').toString().trim().isEmpty
          ? null
          : r['deck'].toString().trim(),
      summary: (r['summary'] ?? '').toString().trim().isEmpty
          ? null
          : r['summary'].toString().trim(),
      kicker: (r['kicker'] ?? '').toString().trim().isEmpty
          ? null
          : r['kicker'].toString().trim(),
      headline: (r['headline'] ?? '').toString().trim().isEmpty
          ? null
          : r['headline'].toString().trim(),
      // RLS yalnızca kullanıcının kendi beğenisini döndürür.
      likedByMe:
          r['news_likes'] is List && (r['news_likes'] as List).isNotEmpty,
      publishUntil: _readDate(r['publish_until']),
      regionId: (r['region_id'] ?? '').toString().isEmpty
          ? null
          : r['region_id'].toString(),
      regionName: r['season_regions'] is Map
          ? ((r['season_regions'] as Map)['name'] ?? '').toString()
          : '',
    );
  }

  @override
  Stream<List<NewsItem>> watchNews({
    required String tournamentId,
    bool includeUnpublished = false,
  }) {
    final id = tournamentId.trim();
    if (id.isEmpty) return const Stream<List<NewsItem>>.empty();
    try {
      AppConfig.sqlLogStart(
        table: 'news',
        operation: 'STREAM',
        filters:
            'primaryKey=id | clientFilter=season.league_id=$id, is_published=${includeUnpublished ? 'any' : 'true'}',
      );
      return watchTableRows(
        _client,
        table: 'news',
        orderBy: 'created_at',
        ascending: false,
      ).asyncMap((rows) async {
        final leagueOf = await _seasonLeagues(rows);
        return rows
            .where((r) => leagueOf[(r['season_id'] ?? '').toString()] == id)
            .map((r) => _newsFromRow(r, leagueOf))
            .where((n) => includeUnpublished || n.isLive)
            .toList();
      });
    } catch (e) {
      AppConfig.sqlLogResult(table: 'news', operation: 'STREAM', error: e);
      return const Stream<List<NewsItem>>.empty();
    }
  }

  @override
  Stream<List<NewsItem>> watchNewsForLeagues(Set<String> leagueIds) {
    if (leagueIds.isEmpty) return Stream.value(const <NewsItem>[]);
    // RLS: taslak/süresi dolmuş satırlar yalnızca sahip olunan turnuvalarda
    // döner; başka turnuvaların yayındaki haberleri burada elenir.
    return watchTableRows(
      _client,
      table: 'news',
      orderBy: 'created_at',
      ascending: false,
    ).asyncMap((rows) async {
      final leagueOf = await _seasonLeagues(rows);
      return rows
          .where(
            (r) =>
                leagueIds.contains(leagueOf[(r['season_id'] ?? '').toString()]),
          )
          .map((r) => _newsFromRow(r, leagueOf))
          .toList();
    });
  }

  final Map<String, Stream<List<NewsItem>>> _newsFeeds = {};

  /// Bu oturumda kullanıcının beğendiği/vazgeçtiği haberler: realtime ile
  /// gelen sayı güncellemesinde "beğendim mi" bilgisi doğru kalsın.
  final Map<String, bool> _myNewsLikes = {};

  /// Haber satırında beğeni sayısı dışında görünen bir alan değişti mi?
  static bool _onlyLikeCountChanged(
    Map<String, dynamic> old,
    Map<String, dynamic> next,
  ) {
    const watched = [
      'content',
      'image_url',
      'image_urls',
      'card_image_url',
      'is_published',
      'publish_until',
      'region_id',
      'season_id',
      'live_draw_id',
      'auto_data',
      'link_url',
      'pinned_at',
      'kicker',
      'headline',
      'article',
      'deck',
      'summary',
    ];
    for (final k in watched) {
      if (!next.containsKey(k)) continue;
      if (jsonEncode(old[k]) != jsonEncode(next[k])) return false;
    }
    return true;
  }

  @override
  Stream<List<NewsItem>> watchNewsFeed({
    String? leagueId,
    String? seasonId,
    bool pending = false,
  }) {
    final id = (leagueId ?? '').trim();
    final sid = (seasonId ?? '').trim();
    final uid = Me.id;
    // Aynı kullanıcı + filtre için tek akış: build içinde çağrılsa da yeniden
    // bağlanmaz; giriş/çıkışta "beğendim mi" bilgisi doğru kullanıcıya ait olur.
    return _newsFeeds.putIfAbsent('${uid ?? '-'}|$id|$sid|$pending', () {
      // Turnuva sezondan gelir; turnuvaya göre süzmek için iç birleşim.
      final season = sid.isEmpty && id.isNotEmpty
          ? 'seasons!inner(league_id, leagues(name, logo_url, is_private))'
          : 'seasons(league_id, leagues(name, logo_url, is_private))';
      // Misafirin news_likes yetkisi yok; beğeni bilgisi sadece girişte okunur.
      final select = uid == null
          ? '$_newsColumns, $season, season_regions(name)'
          : '$_newsColumns, $season, season_regions(name), news_likes(user_id)';
      Future<List<Map<String, dynamic>>> fetch() async {
        AppConfig.sqlLogStart(
          table: 'news',
          operation: 'SELECT',
          filters:
              'is_published=true'
              '${sid.isNotEmpty
                  ? ' | season_id=$sid'
                  : id.isEmpty
                  ? ''
                  : ' | seasons.league_id=$id'}',
        );
        // Onay bekleyenler: yalnız sorumlular okur (RLS).
        var query = pending
            ? _client
                  .from('news')
                  .select(select)
                  .eq('is_published', false)
                  .not('pending_until', 'is', null)
            : _client.from('news').select(select).eq('is_published', true);
        if (sid.isNotEmpty) {
          query = query.eq('season_id', sid);
        } else if (id.isNotEmpty) {
          query = query.eq('seasons.league_id', id);
        }
        // Süresi dolan haber akışta yok (RLS misafiri zaten süzer; turnuva
        // sahibi/admin de akışta görmesin).
        query = query.or(
          'publish_until.is.null,'
          'publish_until.gt.${DateTime.now().toUtc().toIso8601String()}',
        );
        final rows = await query
            .order('created_at', ascending: false)
            .limit(50);
        AppConfig.sqlLogResult(
          table: 'news',
          operation: 'SELECT',
          count: rows.length,
        );
        return rows.map((r) => Map<String, dynamic>.from(r)).toList();
      }

      // Turnuvanın akışında sabitlenen haberler (en yeni sabitlenen) üstte.
      // Sabit sponsorlu haber her akışta en üstte.
      List<NewsItem> items(List<Map<String, dynamic>> rows) {
        final list = rows.map((r) => _newsFromRow(r)).toList();
        bool top(NewsItem n) => n.isSponsored && n.pinnedAt != null;
        final ads = list.where(top).toList()
          ..sort((a, b) => b.pinnedAt!.compareTo(a.pinnedAt!));
        final rest = list.where((n) => !top(n)).toList();
        if (id.isEmpty && sid.isEmpty) return [...ads, ...rest];
        final pinned = rest.where((n) => n.pinnedAt != null).toList()
          ..sort((a, b) => b.pinnedAt!.compareTo(a.pinnedAt!));
        return [...ads, ...pinned, ...rest.where((n) => n.pinnedAt == null)];
      }

      // Yalnızca beğeni sayısı değiştiyse (en sık değişiklik) satır yerinde
      // güncellenir; liste yeniden indirilmez. Diğer değişikliklerde
      // (yeni/silinen haber, metin, görsel, yayın durumu) liste yeniden okunur.
      return resilientStream(() async* {
        var rows = await fetch();
        yield items(rows);
        await for (final c in realtimeRowChanges(_client, table: 'news')) {
          final i = rows.indexWhere((r) => r['id']?.toString() == c.id);
          if (c.type == PostgresChangeEvent.delete && i < 0) continue;
          if (c.type == PostgresChangeEvent.update &&
              i >= 0 &&
              _onlyLikeCountChanged(rows[i], c.newRow)) {
            final merged = {...rows[i], ...c.newRow};
            final mine = _myNewsLikes[c.id];
            if (mine != null && uid != null) {
              merged['news_likes'] = mine
                  ? [
                      {'user_id': uid},
                    ]
                  : const [];
            }
            rows = [...rows]..[i] = merged;
          } else {
            if (c.type == PostgresChangeEvent.update &&
                i < 0 &&
                sid.isNotEmpty &&
                c.newRow['season_id']?.toString() != sid) {
              continue; // başka sezonun haberi
            }
            rows = await fetch();
          }
          yield items(rows);
        }
      });
    });
  }

  @override
  Future<void> setNewsHeadline({
    required String newsId,
    String? headline,
    String? article,
    List<String>? imageUrls,
  }) async {
    final h = (headline ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final a = (article ?? '').trim().replaceAll(RegExp(r'\n{3,}'), '\n\n');
    await _client
        .from('news')
        .update({
          'headline': h.isEmpty ? null : h,
          'article': a.isEmpty ? null : a,
          // Elle seçilen fotoğraflar otomatik güncellemede korunur.
          if (imageUrls != null) ...{
            'image_urls': _cleanImages(imageUrls),
            'photos_manual': true,
          },
        })
        .eq('id', newsId);
  }

  @override
  Future<void> setNewsLike({
    required String newsId,
    required bool liked,
  }) async {
    final uid = Me.id;
    if (uid == null) throw Exception('Beğenmek için giriş yapın.');
    final id = newsId.trim();
    if (id.isEmpty) return;
    _myNewsLikes[id] = liked;
    try {
      AppConfig.sqlLogStart(
        table: 'news_likes',
        operation: liked ? 'INSERT' : 'DELETE',
        filters: 'news_id=$id',
      );
      if (liked) {
        // like_count sunucuda trigger ile güncellenir.
        await _client
            .from('news_likes')
            .upsert(
              {'news_id': id, 'user_id': uid},
              onConflict: 'news_id,user_id',
              ignoreDuplicates: true,
            );
      } else {
        await _client
            .from('news_likes')
            .delete()
            .eq('news_id', id)
            .eq('user_id', uid);
      }
      AppConfig.sqlLogResult(
        table: 'news_likes',
        operation: liked ? 'INSERT' : 'DELETE',
        count: 1,
      );
    } catch (e) {
      _myNewsLikes.remove(id);
      AppConfig.sqlLogResult(
        table: 'news_likes',
        operation: liked ? 'INSERT' : 'DELETE',
        error: e,
      );
      rethrow;
    }
  }

  @override
  Future<String?> addNews({
    required String tournamentId,
    String? seasonId,
    required String content,
    List<String> imageUrls = const [],
    bool isPublished = true,
    DateTime? publishUntil,
    String? regionId,
    String? linkUrl,
    String? headline,
    String? kicker,
    String? sponsorId,
  }) async {
    final tId = tournamentId.trim();
    final text = content.trim();
    if (tId.isEmpty) {
      throw Exception('Turnuva seçilmeden haber eklenemez.');
    }
    if (text.isEmpty) return null;
    final imgs = _cleanImages(imageUrls);
    try {
      AppConfig.sqlLogStart(
        table: 'news',
        operation: 'INSERT',
        filters: 'league_id=$tId',
      );
      final sId = await _newsSeasonId(
        leagueId: tId,
        seasonId: seasonId,
        regionId: regionId,
      );
      final row = await _client
          .from('news')
          .insert({
            'season_id': sId,
            'content': text,
            'is_published': isPublished,
            // Kapak (image_url) veritabanında ilk fotoğraftan doldurulur.
            'image_urls': imgs,
            'publish_until': publishUntil?.toUtc().toIso8601String(),
            'region_id': regionId,
            'link_url': ?linkUrl,
            if ((headline ?? '').trim().isNotEmpty)
              'headline': headline!.trim(),
            if ((kicker ?? '').isNotEmpty) 'kicker': kicker,
            'sponsor_id': ?sponsorId,
          })
          .select('id')
          .single();
      AppConfig.sqlLogResult(table: 'news', operation: 'INSERT', count: 1);
      return row['id']?.toString();
    } catch (e) {
      AppConfig.sqlLogResult(table: 'news', operation: 'INSERT', error: e);
      rethrow;
    }
  }

  @override
  Future<void> setNewsPublished({
    required String newsId,
    required bool isPublished,
  }) async {
    final id = newsId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'news',
        operation: 'UPDATE',
        filters: 'id=$id | is_published=$isPublished',
      );
      await _client
          .from('news')
          .update({'is_published': isPublished})
          .eq('id', id);
      AppConfig.sqlLogResult(table: 'news', operation: 'UPDATE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'news', operation: 'UPDATE', error: e);
      rethrow;
    }
  }

  @override
  Future<void> updateNews({
    required String newsId,
    required String content,
    List<String> imageUrls = const [],
    DateTime? publishUntil,
    String? regionId,
    String? linkUrl,
    String? headline,
    String? kicker,
    String? sponsorId,
  }) async {
    final id = newsId.trim();
    if (id.isEmpty) return;
    final text = content.trim();
    final imgs = _cleanImages(imageUrls);
    try {
      AppConfig.sqlLogStart(
        table: 'news',
        operation: 'UPDATE',
        filters: 'id=$id',
      );
      await _client
          .from('news')
          .update({
            'content': text,
            'image_urls': imgs,
            'publish_until': publishUntil?.toUtc().toIso8601String(),
            'region_id': regionId,
            'link_url': linkUrl,
            'headline': (headline ?? '').trim().isEmpty
                ? null
                : headline!.trim(),
            'kicker': (kicker ?? '').isEmpty ? null : kicker,
            'sponsor_id': sponsorId,
          })
          .eq('id', id);
      AppConfig.sqlLogResult(table: 'news', operation: 'UPDATE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'news', operation: 'UPDATE', error: e);
      rethrow;
    }
  }

  @override
  Future<NewsItem?> getNewsById(String id) async {
    final rows = await _client
        .from('news')
        .select(
          '$_newsColumns, seasons(league_id, leagues(name, logo_url, is_private)), '
          'season_regions(name)',
        )
        .eq('id', id)
        .limit(1);
    if (rows.isEmpty) return null;
    return _newsFromRow(Map<String, dynamic>.from(rows.first));
  }

  @override
  Future<void> deleteNews({required String newsId}) async {
    final id = newsId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'news',
        operation: 'DELETE',
        filters: 'id=$id',
      );
      await _client.from('news').delete().eq('id', id);
      AppConfig.sqlLogResult(table: 'news', operation: 'DELETE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'news', operation: 'DELETE', error: e);
      rethrow;
    }
  }

  @override
  Stream<List<Award>> watchAwardsForLeague(String leagueId) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<List<Award>>.empty();
    try {
      AppConfig.sqlLogStart(
        table: 'awards',
        operation: 'STREAM',
        filters: 'primaryKey=id | clientFilter=league_id=$id | order=name asc',
      );
      return watchTableRows(
        _client,
        table: 'awards',
        column: 'league_id',
        value: id,
        orderBy: 'name',
      ).map((rows) {
        return rows
            .where((r) {
              return (r['league_id'] ?? '').toString().trim() == id;
            })
            .map(
              (r) => Award.fromMap(
                Map<String, dynamic>.from(r),
                (r['id'] ?? '').toString(),
              ),
            )
            .toList();
      });
    } catch (e) {
      AppConfig.sqlLogResult(table: 'awards', operation: 'STREAM', error: e);
      return const Stream<List<Award>>.empty();
    }
  }

  @override
  Future<void> addAward({
    required String leagueId,
    required String name,
    String? description,
  }) async {
    final id = leagueId.trim();
    final trimmed = name.trim();
    if (id.isEmpty) return;
    if (trimmed.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'awards',
        operation: 'INSERT',
        filters: 'league_id=$id',
      );
      await _client.from('awards').insert({
        'league_id': id,
        'name': trimmed,
        'description': (description ?? '').trim().isEmpty
            ? null
            : description!.trim(),
      });
      AppConfig.sqlLogResult(table: 'awards', operation: 'INSERT', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'awards', operation: 'INSERT', error: e);
      rethrow;
    }
  }

  @override
  Future<void> deleteAward(String awardId) async {
    final id = awardId.trim();
    if (id.isEmpty) return;
    try {
      AppConfig.sqlLogStart(
        table: 'awards',
        operation: 'DELETE',
        filters: 'id=$id',
      );
      await _client.from('awards').delete().eq('id', id);
      AppConfig.sqlLogResult(table: 'awards', operation: 'DELETE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'awards', operation: 'DELETE', error: e);
      rethrow;
    }
  }

  @override
  Future<String> exportCollectionToJson(String collectionName) async {
    final name = collectionName.trim();
    if (name.isEmpty) return '[]';
    try {
      AppConfig.sqlLogStart(table: name, operation: 'SELECT');
      final res = await _client.from(name).select();
      AppConfig.sqlLogResult(
        table: name,
        operation: 'SELECT',
        count: res.length,
      );
      return jsonEncode(res);
    } catch (e) {
      AppConfig.sqlLogResult(table: name, operation: 'SELECT', error: e);
      return '[]';
    }
  }

  @override
  Future<Map<String, dynamic>> buildFirestoreBackup({
    List<String>? collections,
  }) async {
    final cols = collections ?? const ['leagues', 'groups', 'teams', 'matches'];
    final out = <String, dynamic>{};
    for (final c in cols) {
      try {
        AppConfig.sqlLogStart(table: c, operation: 'SELECT');
        final res = await _client.from(c).select();
        out[c] = res;
        AppConfig.sqlLogResult(
          table: c,
          operation: 'SELECT',
          count: out[c] is List ? (out[c] as List).length : 0,
        );
      } catch (_) {
        out[c] = const [];
      }
    }
    return out;
  }
}
