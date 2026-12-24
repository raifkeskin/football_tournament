import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';
import 'dart:math';

import '../interfaces/i_match_service.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/services/data_versions.dart';
import '../../models/fixture_import.dart';
import '../../models/match.dart';
import '../../models/match_media.dart';
import '../match_detail_bundle.dart';
import '../../../../core/utils/resilient_stream.dart';
import '../../../../core/utils/realtime_signal.dart';
import '../../../../core/utils/table_feed.dart';
import '../../../player/models/player_stats.dart';

class SupabaseMatchService implements IMatchService {
  SupabaseMatchService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client {
    // Cihazdaki maç kopyası eskiymiş, taze paket geldi: bellekteki olay,
    // esame ve medya listeleri bırakılır; açık akışlar yeniden okur (taze
    // paketten, ek istek yok).
    MatchDetailBundle.addRefreshListener((matchId, _) {
      _eventsCache.remove(matchId);
      _rosterCache.remove(matchId);
      _mediaCache.remove(matchId);
      _localChanges.add(matchId);
    });
    // Bu cihazdaki değişiklikten (esame / diziliş kaydı) sonra bellekteki
    // esame bırakılır: o an dinleyen ekran yoksa sonradan açılan ekran eski
    // listeyi görmesin (açık akışlar zaten yeniden okur).
    _localChanges.stream.listen((id) => _rosterCache.remove(id.trim()));
  }

  final SupabaseClient _client;

  int _readInt(dynamic v, {required int fallback}) {
    if (v == null) return fallback;
    if (v is num) return v.toInt();
    final s = v.toString().replaceAll('\u0000', '').trim();
    return int.tryParse(s) ??
        double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
        fallback;
  }

  String? _normalizeMatchTimeForDb(String? matchTime) {
    final raw = (matchTime ?? '').trim();
    if (raw.isEmpty) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(raw);
    if (m == null) return raw;
    final hh = int.tryParse(m.group(1) ?? '');
    final mm = int.tryParse(m.group(2) ?? '');
    if (hh == null || mm == null) return raw;
    if (hh < 0 || hh > 23 || mm < 0 || mm > 59) return raw;
    return '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
  }

  @override
  Stream<List<MatchModel>> watchMatchesForLeague(String leagueId) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<List<MatchModel>>.empty();
    try {
      AppConfig.sqlLogStart(
        table: 'matches',
        operation: 'STREAM',
        filters:
            'primaryKey=id | clientFilter=league_id=$id | order=match_date asc',
      );
      return watchTableRows(
        _client,
        table: 'matches',
        column: 'league_id',
        value: id,
        orderBy: 'match_date',
      ).map((rows) {
        final filtered = rows.where((r) {
          return (r['league_id'] ?? '').toString().trim() == id;
        });
        return filtered
            .map(
              (r) => MatchModel.fromMap(
                Map<String, dynamic>.from(r),
                (r['id'] ?? '').toString(),
              ),
            )
            .toList();
      });
    } catch (e) {
      AppConfig.sqlLogResult(table: 'matches', operation: 'STREAM', error: e);
      return const Stream<List<MatchModel>>.empty();
    }
  }

  @override
  Stream<List<MatchModel>> watchMatchesByDate({
    required String leagueId,
    required DateTime date,
  }) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<List<MatchModel>>.empty();
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    final dateStr = '$y-$m-$d';
    return watchMatchesForLeague(id).map((list) {
      return list.where((e) => (e.matchDate ?? '').trim() == dateStr).toList();
    });
  }

  /// Fikstür haftası önbelleği ("league|season|group|week" → maçlar).
  final Map<String, List<MatchModel>> _fixtureCache = {};

  /// Erteleme Maçları sayfası: yeni tarihli, bitmemiş erteleme maçları.
  static const _makeUpOpen = ['notStarted', 'live', 'halftime'];
  static bool _isOpenMakeUp(Map r) =>
      r['was_postponed'] == true && _makeUpOpen.contains('${r['status']}');

  /// Maç tarihinin takvim haftası (Pazartesi, 'yyyy-MM-dd'); tarihsizse null.
  static String? _mondayOf(Object? date) {
    final d = DateTime.tryParse('${date ?? ''}'.trim());
    if (d == null) return null;
    final m = DateTime(d.year, d.month, d.day - (d.weekday - 1));
    return '${m.year}-${m.month.toString().padLeft(2, '0')}-'
        '${m.day.toString().padLeft(2, '0')}';
  }

  /// [week]. haftanın maçları + başka haftadan olup aynı takvim haftasına
  /// (Pazartesi–Pazar) alınmış erteleme maçları: fikstür ve afiş tarihe
  /// göre o haftanın bütün maçlarını gösterir.
  static List<Map<String, dynamic>> _weekRows(
    List<Map<String, dynamic>> rows,
    int week,
  ) {
    if (week == kMakeUpWeek) return rows.where(_isOpenMakeUp).toList();
    final base = rows.where((r) => r['week']?.toString() == '$week').toList();
    final spans = {for (final r in base) _mondayOf(r['match_date'])}
      ..remove(null);
    if (spans.isEmpty) return base;
    return [
      ...base,
      for (final r in rows)
        if (r['was_postponed'] == true &&
            r['week']?.toString() != '$week' &&
            spans.contains(_mondayOf(r['match_date'])))
          r,
    ];
  }

  @override
  Stream<List<MatchModel>> watchFixtureMatches(
    String leagueId,
    int week, {
    String? groupId,
    String? seasonId,
  }) {
    final id = leagueId.trim();
    if (id.isEmpty) return const Stream<List<MatchModel>>.empty();
    final sId = (seasonId ?? '').trim();
    final gId = (groupId ?? '').trim() == 'Tümü' ? '' : (groupId ?? '').trim();
    final key = '$id|$sId|$gId|$week';

    // Sezon biliniyorsa: sezonun maçları tek ortak akıştan (cihazda saklı,
    // canlı güncellenen) süzülür; sonuç başka cihazdan girilse de fikstür
    // anında yenilenir.
    if (sId.isNotEmpty) {
      return watchTableRows(
        _client,
        table: 'matches',
        column: 'season_id',
        value: sId,
        // Puan durumuyla aynı akış (tek kanal).
        orderBy: 'match_date',
      ).map((rows) {
        final list =
            _weekRows([
              for (final r in rows)
                if ((r['league_id'] ?? '').toString() == id &&
                    (gId.isEmpty || (r['group_id'] ?? '').toString() == gId))
                  r,
            ], week)..sort(
              (a, b) => '${b['created_at'] ?? ''}'.compareTo(
                '${a['created_at'] ?? ''}',
              ),
            );
        final out = [
          for (final r in list)
            MatchModel.fromMap(r, (r['id'] ?? '').toString()),
        ];
        _fixtureCache[key] = out;
        return out;
      });
    }

    Future<List<MatchModel>> fetch() async {
      var query = _client.from('matches').select().eq('league_id', id);
      if (sId.isNotEmpty) query = query.eq('season_id', sId);
      if (gId.isNotEmpty) query = query.eq('group_id', gId);
      final rows = week == kMakeUpWeek
          ? await query
                .eq('was_postponed', true)
                .inFilter('status', _makeUpOpen)
                .order('created_at', ascending: false)
          : _weekRows(
              await query
                  .or('week.eq.$week,was_postponed.is.true')
                  .order('created_at', ascending: false),
              week,
            );
      final list = rows
          .map(
            (r) => MatchModel.fromMap(
              Map<String, dynamic>.from(r),
              (r['id'] ?? '').toString(),
            ),
          )
          .toList();
      _fixtureCache[key] = list;
      return list;
    }

    // Önce önbellekteki hafta gösterilir, taze liste arkadan gelir.
    // Sonra yalnız bu cihazdan bu haftanın bir maçı değişince (skor, olay)
    // yeniden okunur; canlı bağlantı açılmaz.
    Stream<List<MatchModel>> feed() async* {
      final cached = _fixtureCache[key];
      if (cached != null) yield cached;
      try {
        yield await fetch();
      } catch (e) {
        AppConfig.sqlLogResult(
          table: 'matches',
          operation: 'SELECT_STREAM',
          error: e,
        );
        if (cached == null) rethrow;
      }
      await for (final mid in _localChanges.stream) {
        final week = _fixtureCache[key] ?? const <MatchModel>[];
        if (!week.any((m) => m.id == mid)) continue;
        try {
          yield await fetch();
        } catch (_) {}
      }
    }

    return feed();
  }

  @override
  Future<int?> getFixtureMaxWeek(String leagueId, {String? groupId}) {
    final id = leagueId.trim();
    if (id.isEmpty) return Future.value(null);
    return Future(() async {
      try {
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'SELECT',
          filters: 'columns=week,league_id',
        );
        // Yalnız en büyük hafta okunur (önceden tüm maç tablosu iniyordu).
        var q = _client
            .from('matches')
            .select('week')
            .eq('league_id', id)
            .not('week', 'is', null);
        final gid = (groupId ?? '').trim();
        if (gid.isNotEmpty) q = q.eq('group_id', gid);
        final res = await q.order('week', ascending: false).limit(1);
        AppConfig.sqlLogResult(
          table: 'matches',
          operation: 'SELECT',
          count: res.length,
        );
        if (res.isEmpty) return null;
        final w = res.first['week'];
        return w is num ? w.toInt() : int.tryParse(w?.toString() ?? '');
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'SELECT', error: e);
        return null;
      }
    });
  }

  /// Maç önbelleği (matchId → son bilinen maç).
  final Map<String, MatchModel> _matchCache = {};

  /// Maçın veritabanındaki durumu ('scheduled', 'live', 'halftime',
  /// 'finished' ...). Önbellekte yoksa tek sütun okunur.
  Future<String> _matchStatus(String matchId) async {
    // Maç detayı paketi yükleniyorsa durum oradan (ayrı istek yok).
    final fromBundle = await MatchDetailBundle.status(matchId);
    if (fromBundle != null && fromBundle.isNotEmpty) return fromBundle;
    try {
      final row = await _client
          .from('matches')
          .select('status')
          .eq('id', matchId)
          .maybeSingle();
      return (row?['status'] ?? '').toString().trim();
    } catch (_) {
      return '';
    }
  }

  static const _startedStatuses = {'live', 'halftime', 'finished'};

  /// Bu cihazdan yapılan esame/olay değişiklikleri (maç kimliği). Canlı
  /// bağlantısı açılmayan (başlamış/bitmiş) maçlarda da kendi düzeltmemiz
  /// ekrana hemen yansısın.
  static final _localChanges = StreamController<String>.broadcast();

  static void notifyLocalChange(String matchId) {
    MatchDetailBundle.forget(matchId);
    _localChanges.add(matchId.trim());
  }

  /// Bu cihazda değişen maçların id'leri (ana sayfa yenilensin diye).
  static Stream<String> get localChanges => _localChanges.stream;

  /// Canlı akışa bu cihazın değişikliklerini katar (null = yerel değişiklik).
  /// Kendi girdiğimiz olay/skor canlı bildirimin dönmesini (1-3 sn)
  /// beklemeden hemen yeniden okunur.
  static Stream<T?> _withLocal<T>(Stream<T> source, String id) {
    late StreamController<T?> out;
    final subs = <StreamSubscription<Object?>>[];
    out = StreamController<T?>(
      onListen: () {
        subs
          ..add(
            source.listen(out.add, onError: out.addError, onDone: out.close),
          )
          ..add(
            _localChanges.stream
                .where((m) => m == id)
                .listen((_) => out.add(null)),
          );
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Stream<MatchModel> watchMatch(String matchId) {
    final id = matchId.trim();
    if (id.isEmpty) return const Stream<MatchModel>.empty();
    AppConfig.sqlLogStart(
      table: 'matches',
      operation: 'STREAM',
      filters: 'primaryKey=id | filter=id=$id',
    );

    Stream<MatchModel> feed() async* {
      final cached = _matchCache[id];
      if (cached != null) yield cached;
      // Yalnızca bu maçın satırı dinlenir (önceden tüm tablo indiriliyordu).
      await for (final live in _withLocal(
        watchTableRows(_client, table: 'matches', column: 'id', value: id),
        id,
      )) {
        final rows =
            live ??
            await _client.from('matches').select().eq('id', id).limit(1);
        final row = rows.isEmpty
            ? const <String, dynamic>{}
            : rows.first.cast<String, dynamic>();
        final m = MatchModel.fromMap(row, id);
        if (row.isNotEmpty) _matchCache[id] = m;
        yield m;
      }
    }

    return resilientStream(feed);
  }

  /// Maç olayları önbelleği (matchId → olay listesi, oyuncu adları ekli).
  final Map<String, List<Map<String, dynamic>>> _eventsCache = {};

  /// Olayları maç bittikten sonra okunmuş maçlar: önbellekleri kesin
  /// (bitmiş maçta yeniden okunmaz). Maç sürerken dolan önbellek bitişten
  /// sonra bir kez tazelenir.
  final Set<String> _eventsFinal = {};

  @override
  void refreshMatchEvents(String matchId) {
    final id = matchId.trim();
    if (id.isNotEmpty) notifyLocalChange(id);
  }

  Future<List<Map<String, dynamic>>> _fetchInlineMatchEvents(String id) async {
    // İlk okuma maç detayı paketinden (oyuncu adları ekli gelir).
    final seed = await MatchDetailBundle.take(id, 'events');
    if (seed is List) {
      final list = [for (final r in seed) Map<String, dynamic>.from(r as Map)];
      _eventsCache[id] = list;
      return list;
    }
    final rows = await _client
        .from('match_events')
        .select()
        .eq('match_id', id)
        .order('minute', ascending: true);
    final list = rows.map((r) => Map<String, dynamic>.from(r)).toList();
    await _attachPlayerNames(list);
    _eventsCache[id] = list;
    return list;
  }

  /// match_events'te player_name kolonu yok; ekranlar adı player_name
  /// alanından okuduğu için players tablosundan eklenir (bilinen adlar
  /// önbellekten, istek atılmaz).
  Future<void> _attachPlayerNames(List<Map<String, dynamic>> list) async {
    final names = await _playerNamesById({
      for (final e in list) ...[
        (e['player_id'] ?? '').toString().trim(),
        (e['assist_player_id'] ?? '').toString().trim(),
        (e['sub_in_player_id'] ?? '').toString().trim(),
      ],
    });
    for (final e in list) {
      final pid = (e['player_id'] ?? '').toString().trim();
      final aid = (e['assist_player_id'] ?? '').toString().trim();
      final sid = (e['sub_in_player_id'] ?? '').toString().trim();
      if (names[pid] != null) e['player_name'] = names[pid];
      if (names[aid] != null) e['assist_player_name'] = names[aid];
      if (names[sid] != null) e['sub_in_player_name'] = names[sid];
    }
  }

  /// Çok sayıda izleyicinin aynı anda yeniden okumasını 0-2 sn'ye yayar.
  static final _rng = Random();
  static Future<void> _jitter() =>
      Future.delayed(Duration(milliseconds: _rng.nextInt(2000)));

  @override
  Stream<List<Map<String, dynamic>>> watchInlineMatchEvents(String matchId) {
    final id = matchId.trim();
    if (id.isEmpty) return const Stream<List<Map<String, dynamic>>>.empty();
    AppConfig.sqlLogStart(
      table: 'match_events',
      operation: 'STREAM',
      filters: 'filter=match_id=$id | order=minute asc',
    );

    // Önce önbellek, sonra tek filtreli sorgu; ardından realtime olayının
    // taşıdığı satır listeye doğrudan işlenir (gol anında yüzlerce izleyici
    // veritabanını yeniden okumaz).
    Stream<List<Map<String, dynamic>>> feed() async* {
      final cached = _eventsCache[id];
      if (cached != null) yield cached;
      // Bitmiş maçın olayları değişmez: bir kez okunur, canlı bağlantı
      // açılmaz (arka plandan dönüşte de yeniden okunmaz).
      // Önbellek yoksa olaylar durumla aynı anda istenir (tek tur).
      final early = cached == null ? _fetchInlineMatchEvents(id) : null;
      // Durum beklenirken bu istek hata verirse (ör. 504) "yakalanmamış"
      // sayılmasın; hata aşağıdaki await ile akışa iletilir, akış yeniden dener.
      early?.ignore();
      final finished = await _matchStatus(id) == 'finished';
      if (early != null) {
        yield await early;
      } else if (!finished || !_eventsFinal.contains(id)) {
        // Maç sürerken alınmış kopya, bitişten sonra bir kez yeniden okunur:
        // ekran kapalıyken / arka plandayken gelen son goller eksik kalmasın
        // (skor 4-6 iken listede 3 gol görünmesin).
        yield await _fetchInlineMatchEvents(id);
      }
      if (finished) {
        _eventsFinal.add(id);
        await for (final _ in _localChanges.stream.where((m) => m == id)) {
          yield await _fetchInlineMatchEvents(id);
        }
        return;
      }
      await for (final c in _withLocal(
        realtimeRowChanges(
          _client,
          table: 'match_events',
          column: 'match_id',
          value: id,
        ),
        id,
      )) {
        if (c == null) {
          yield await _fetchInlineMatchEvents(id);
          continue;
        }
        final next = applyRowChange(
          _eventsCache[id] ?? const [],
          c,
          column: 'match_id',
          value: id,
          orderBy: 'minute',
          ascending: true,
        );
        if (next == null) continue; // başka maçın silmesi
        if (next.isEmpty && c.id == null) {
          // Satır kimliksiz geldi: listeyi yeniden oku (izleyicilere yayılarak).
          await _jitter();
          yield await _fetchInlineMatchEvents(id);
          continue;
        }
        await _attachPlayerNames(next);
        _eventsCache[id] = next;
        yield next;
      }
    }

    return resilientStream(feed);
  }

  @override
  Future<String> addMatch(MatchModel match) {
    return Future(() async {
      try {
        AppConfig.sqlLogStart(table: 'matches', operation: 'INSERT');
        final payload = match.toMap(snakeCase: true);
        payload['match_time'] = _normalizeMatchTimeForDb(
          payload['match_time']?.toString(),
        );
        payload['created_at'] = DateTime.now().toIso8601String();
        final res = await _client
            .from('matches')
            .insert(payload)
            .select('id')
            .limit(1);
        if (res.isNotEmpty) {
          final row = (res.first as Map).cast<String, dynamic>();
          AppConfig.sqlLogResult(
            table: 'matches',
            operation: 'INSERT',
            count: 1,
          );
          return (row['id'] ?? '').toString();
        }
        AppConfig.sqlLogResult(table: 'matches', operation: 'INSERT', count: 0);
        throw Exception('Maç kaydedilemedi (matches INSERT 0 satır).');
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'INSERT', error: e);
        // Hata yutulmaz: aksi halde ekran "başarılı" der ama kayıt oluşmaz.
        rethrow;
      }
    });
  }

  /// Bitmiş maçta olay eklenip silinince skor gol olaylarından 0-0'dan
  /// yeniden hesaplanır. Maçta hiç gol olayı yoksa Hızlı Skor Girişi'yle
  /// girilen skor korunur; son gol silindiyse ([goalRemoved]) skor 0-0 olur.
  /// Detayları işlenen maçta (details_pending) skor gollerden aşağı
  /// çekilmez; goller skoru tutunca ibare kapanır.
  /// [row]: home/away_team_id, home/away_score ve details_pending.
  Future<void> _syncFinishedScore(
    String matchId,
    Map<String, dynamic> row, {
    bool goalRemoved = false,
  }) async {
    final homeTeamId = (row['home_team_id'] ?? '').toString().trim();
    final awayTeamId = (row['away_team_id'] ?? '').toString().trim();
    final goals = await _client
        .from('match_events')
        .select('team_id, is_own_goal')
        .eq('match_id', matchId)
        .eq('event_type', 'goal');
    var home = 0, away = 0;
    for (final g in goals) {
      final tid = (g['team_id'] ?? '').toString().trim();
      final scorer = g['is_own_goal'] == true
          ? (tid == homeTeamId ? awayTeamId : homeTeamId)
          : tid;
      if (scorer == homeTeamId) home++;
      if (scorer == awayTeamId) away++;
    }
    final curHome = _readInt(row['home_score'], fallback: 0);
    final curAway = _readInt(row['away_score'], fallback: 0);
    if (row['details_pending'] == true) {
      final done = home == curHome && away == curAway;
      final next = {
        if (home > curHome) 'home_score': home,
        if (away > curAway) 'away_score': away,
        if (done) 'details_pending': false,
      };
      if (next.isEmpty) return;
      await _client.from('matches').update(next).eq('id', matchId);
      notifyLocalChange(matchId);
      return;
    }
    if (goals.isEmpty && !goalRemoved) return;
    if (curHome == home && curAway == away) return;
    await _client
        .from('matches')
        .update({'home_score': home, 'away_score': away})
        .eq('id', matchId);
    notifyLocalChange(matchId);
  }

  @override
  Future<List<MatchEvent>> fetchGoalEvents(String matchId) async {
    final rows = await _client
        .from('match_events')
        .select(
          'id, match_id, team_id, player_id, minute, is_own_goal, is_penalty',
        )
        .eq('match_id', matchId)
        .eq('event_type', 'goal')
        .order('minute', ascending: true);
    final list = [for (final r in rows) Map<String, dynamic>.from(r as Map)];
    await _attachPlayerNames(list);
    return [
      for (final r in list)
        MatchEvent.fromMap({...r, 'event_type': 'goal'}, '${r['id']}'),
    ];
  }

  @override
  Future<void> setGoalCancelled(
    String eventId, {
    required bool cancelled,
  }) async {
    // Yalnız beklenen türdeki satır değişir (iki kişi aynı anda basarsa
    // ikinci istek boşa düşer, skor iki kez düzeltilmez).
    final updated = await _client
        .from('match_events')
        .update({'event_type': cancelled ? 'goal_cancelled' : 'goal'})
        .eq('id', eventId)
        .eq('event_type', cancelled ? 'goal' : 'goal_cancelled')
        .select('match_id');
    if (updated.isEmpty) {
      throw Exception('Gol güncellenemedi (yetki yok ya da zaten değişmiş).');
    }
    notifyLocalChange('${updated.first['match_id']}');
  }

  @override
  Future<void> cancelRedCard(String eventId) async {
    final updated = await _client
        .from('match_events')
        .update({'event_type': 'red_card_cancelled'})
        .eq('id', eventId)
        .eq('event_type', 'red_card')
        .select('match_id');
    if (updated.isEmpty) {
      throw Exception('Kart güncellenemedi (yetki yok ya da zaten değişmiş).');
    }
    // Karttan doğan ceza (beklemede ya da onaylı) VAR kararıyla düşer.
    // Silme yetkisi olmayan (ör. gözlemci) için ceza onay ekranında kalır.
    try {
      await _client
          .from('player_penalties')
          .delete()
          .eq('source_event_id', eventId);
    } catch (_) {}
    notifyLocalChange('${updated.first['match_id']}');
  }

  @override
  Future<void> updateEventMinute(
    String eventId, {
    required int minute,
    int? added,
  }) async {
    final updated = await _client
        .from('match_events')
        .update({'minute': minute, 'added_minute': added})
        .eq('id', eventId)
        .select('match_id');
    if (updated.isEmpty) throw Exception('Olay güncellenemedi (yetki yok).');
    notifyLocalChange('${updated.first['match_id']}');
  }

  @override
  Future<void> updateMatchEvent(MatchEvent event) async {
    final before = await _client
        .from('match_events')
        .select('team_id, is_own_goal, event_type')
        .eq('id', event.id)
        .limit(1);
    final updated = await _client
        .from('match_events')
        .update({
          'team_id': event.teamId,
          'is_own_goal': event.isOwnGoal,
          'is_penalty': event.isPenalty,
          'minute': event.minute,
          'added_minute': event.addedMinute,
          'player_id': event.playerId,
          'event_name': event.eventName,
          'assist_player_id': event.assistPlayerId,
          'sub_in_player_id': event.subInPlayerId,
        })
        .eq('id', event.id)
        .select('match_id');
    if (updated.isEmpty) throw Exception('Olay güncellenemedi (yetki yok).');
    final matchId = '${updated.first['match_id']}';
    notifyLocalChange(matchId);
    if (before.isEmpty) return;
    final old = (before.first as Map).cast<String, dynamic>();
    if (old['event_type'] != 'goal' ||
        ((old['team_id'] ?? '').toString() == event.teamId &&
            (old['is_own_goal'] == true) == event.isOwnGoal)) {
      return;
    }
    // Golün takımı / kendi kalesine değişti: skor eski taraftan yeni tarafa.
    final rows = await _client
        .from('matches')
        .select(
          'home_team_id, away_team_id, home_score, away_score, status, '
          'details_pending',
        )
        .eq('id', matchId)
        .limit(1);
    if (rows.isEmpty) return;
    final row = (rows.first as Map).cast<String, dynamic>();
    if ((row['status'] ?? '').toString().trim() == MatchStatus.finished.name) {
      await _syncFinishedScore(matchId, row);
      return;
    }
    final homeTeamId = (row['home_team_id'] ?? '').toString().trim();
    final awayTeamId = (row['away_team_id'] ?? '').toString().trim();
    String scorer(String tid, bool own) =>
        own ? (tid == homeTeamId ? awayTeamId : homeTeamId) : tid;
    final from = scorer(
      (old['team_id'] ?? '').toString(),
      old['is_own_goal'] == true,
    );
    final to = scorer(event.teamId, event.isOwnGoal);
    if (from == to) return;
    var home = _readInt(row['home_score'], fallback: 0);
    var away = _readInt(row['away_score'], fallback: 0);
    if (from == homeTeamId && home > 0) home--;
    if (from == awayTeamId && away > 0) away--;
    if (to == homeTeamId) home++;
    if (to == awayTeamId) away++;
    await _client
        .from('matches')
        .update({'home_score': home, 'away_score': away})
        .eq('id', matchId);
    notifyLocalChange(matchId);
  }

  @override
  Future<void> deleteMatchEvent(String eventId) async {
    final res = await _client
        .from('match_events')
        .select('match_id, team_id, event_type, is_own_goal')
        .eq('id', eventId)
        .limit(1);
    if (res.isEmpty) return;
    final e = (res.first as Map).cast<String, dynamic>();
    final matchId = (e['match_id'] ?? '').toString();
    // Hata yutulmaz: silinemezse ekran bunu bildirmeli.
    final deleted = await _client
        .from('match_events')
        .delete()
        .eq('id', eventId)
        .select('id');
    if (deleted.isEmpty) throw Exception('Olay silinemedi (yetki yok).');
    notifyLocalChange(matchId);

    final isGoal = (e['event_type'] ?? '').toString() == 'goal';
    // Gol eklenince skor artırılmıştı; bitmiş maçta bkz. _syncFinishedScore.
    try {
      final rows = await _client
          .from('matches')
          .select(
            'home_team_id, away_team_id, home_score, away_score, status, '
            'details_pending',
          )
          .eq('id', matchId)
          .limit(1);
      if (rows.isEmpty) return;
      final row = (rows.first as Map).cast<String, dynamic>();
      if ((row['status'] ?? '').toString().trim() ==
          MatchStatus.finished.name) {
        await _syncFinishedScore(matchId, row, goalRemoved: isGoal);
        return;
      }
      if (!isGoal) return;
      final homeTeamId = (row['home_team_id'] ?? '').toString().trim();
      final awayTeamId = (row['away_team_id'] ?? '').toString().trim();
      final teamId = (e['team_id'] ?? '').toString().trim();
      final scoringTeamId = e['is_own_goal'] == true
          ? (teamId == homeTeamId ? awayTeamId : homeTeamId)
          : teamId;
      final home = _readInt(row['home_score'], fallback: 0);
      final away = _readInt(row['away_score'], fallback: 0);
      if (scoringTeamId == homeTeamId && home > 0) {
        await _client
            .from('matches')
            .update({'home_score': home - 1})
            .eq('id', matchId);
        notifyLocalChange(matchId);
      } else if (scoringTeamId == awayTeamId && away > 0) {
        await _client
            .from('matches')
            .update({'away_score': away - 1})
            .eq('id', matchId);
        notifyLocalChange(matchId);
      }
    } catch (err) {
      AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', error: err);
    }
  }

  @override
  Future<void> addMatchEvent(MatchEvent event) {
    return Future(() async {
      try {
        AppConfig.sqlLogStart(
          table: 'match_events',
          operation: 'INSERT',
          filters: 'match_id=${event.matchId}',
        );
        final payload = event.toMap(snakeCase: true);
        payload['created_at'] = DateTime.now().toIso8601String();
        await _client.from('match_events').insert(payload);
        notifyLocalChange(event.matchId);
        AppConfig.sqlLogResult(
          table: 'match_events',
          operation: 'INSERT',
          count: 1,
        );
      } catch (e) {
        AppConfig.sqlLogResult(
          table: 'match_events',
          operation: 'INSERT',
          error: e,
        );
        // Hata yutulmaz: aksi halde ekran "kaydedildi" der ama olay oluşmaz.
        rethrow;
      }

      try {
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'SELECT',
          filters:
              'id=${event.matchId} | columns=home_team_id,away_team_id,home_score,away_score | limit=1',
        );
        final res = await _client
            .from('matches')
            .select(
              'home_team_id, away_team_id, home_score, away_score, status, '
              'details_pending',
            )
            .eq('id', event.matchId)
            .limit(1);
        if (res.isEmpty) {
          AppConfig.sqlLogResult(
            table: 'matches',
            operation: 'SELECT',
            count: 0,
          );
          return;
        }
        AppConfig.sqlLogResult(table: 'matches', operation: 'SELECT', count: 1);
        final row = (res.first as Map).cast<String, dynamic>();
        if ((row['status'] ?? '').toString().trim() ==
            MatchStatus.finished.name) {
          // Bitmiş maçta her olay girişinde skor gollerle eşitlenir.
          await _syncFinishedScore(event.matchId, row);
          return;
        }
        if (event.eventType != 'goal') return;
        final homeTeamId = (row['home_team_id'] ?? '').toString().trim();
        final awayTeamId = (row['away_team_id'] ?? '').toString().trim();
        final scoringTeamId = event.isOwnGoal
            ? (event.teamId == homeTeamId ? awayTeamId : homeTeamId)
            : event.teamId;
        final isHome = scoringTeamId == homeTeamId;
        final isAway = scoringTeamId == awayTeamId;
        if (!isHome && !isAway) return;

        final currentHome = _readInt(row['home_score'], fallback: 0);
        final currentAway = _readInt(row['away_score'], fallback: 0);
        final nextHome = isHome ? currentHome + 1 : currentHome;
        final nextAway = isAway ? currentAway + 1 : currentAway;

        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'UPDATE',
          filters:
              'id=${event.matchId} | home_score=$nextHome, away_score=$nextAway',
        );
        await _client
            .from('matches')
            .update({'home_score': nextHome, 'away_score': nextAway})
            .eq('id', event.matchId);
        notifyLocalChange(event.matchId);
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', count: 1);
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', error: e);
      }
    });
  }

  @override
  Future<void> advanceMatchPhase({
    required String matchId,
    required String action,
  }) async {
    AppConfig.sqlLogStart(
      table: 'matches',
      operation: 'RPC',
      filters: 'advance_match_phase | id=$matchId | $action',
    );
    await _client.rpc(
      'advance_match_phase',
      params: {'p_match_id': matchId, 'p_action': action},
    );
    AppConfig.sqlLogResult(table: 'matches', operation: 'RPC', count: 1);
  }

  @override
  Future<void> shootoutKick({
    required String matchId,
    required bool? home,
    bool scored = false,
  }) async {
    await _client.rpc(
      'shootout_kick',
      params: {
        'p_match_id': matchId,
        'p_side': home == null ? null : (home ? 'h' : 'a'),
        'p_scored': scored,
      },
    );
  }

  @override
  Future<void> setMatchKnockout({
    required String matchId,
    required String? tiebreak,
    String? cupName,
    String? cupRound,
  }) async {
    String? clean(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
    await _client
        .from('matches')
        .update({
          'tiebreak': tiebreak,
          'cup_name': tiebreak == null ? null : clean(cupName),
          'cup_round': tiebreak == null ? null : clean(cupRound),
        })
        .eq('id', matchId);
  }

  @override
  Future<void> setPenaltyScore({
    required String matchId,
    required int? home,
    required int? away,
  }) async {
    final clear = home == null || away == null;
    await _client
        .from('matches')
        .update({
          'home_pens': clear ? null : home,
          'away_pens': clear ? null : away,
          // Elle girilen sonuçta atış sırası tutulmaz.
          'shootout': null,
        })
        .eq('id', matchId);
  }

  @override
  Future<void> setMatchObserver({
    required String matchId,
    required String? userId,
  }) async {
    await _client
        .from('matches')
        .update({'observer_id': userId})
        .eq('id', matchId);
  }

  @override
  Future<List<({String userId, String label})>> listObserverCandidates() async {
    final rows = await _client.rpc('list_observer_candidates') as List;
    return [
      for (final r in rows)
        (userId: r['user_id'].toString(), label: (r['label'] ?? '').toString()),
    ];
  }

  @override
  Future<void> updateMatchPitchName({
    required String matchId,
    required String? pitchName,
  }) {
    final id = matchId.trim();
    if (id.isEmpty) return Future.value();
    return _updateMatchPitch(id, (pitchName ?? '').trim());
  }

  /// matches tablosunda saha adı değil `pitch_id` tutulur; ad ile bulunur.
  Future<void> _updateMatchPitch(String matchId, String pitchName) async {
    String? pitchId;
    if (pitchName.isNotEmpty) {
      final row = await _client
          .from('pitches')
          .select('id')
          .eq('name', pitchName)
          .limit(1)
          .maybeSingle();
      pitchId = row?['id']?.toString();
      if (pitchId == null) throw Exception('Saha bulunamadı: $pitchName');
    }
    AppConfig.sqlLogStart(
      table: 'matches',
      operation: 'UPDATE',
      filters: 'id=$matchId | pitch_id',
    );
    await _client
        .from('matches')
        .update({'pitch_id': pitchId})
        .eq('id', matchId);
    AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', count: 1);
    notifyLocalChange(matchId);
  }

  @override
  Future<void> addMatchMedia(MatchMediaModel media) async {
    try {
      AppConfig.sqlLogStart(table: 'match_media', operation: 'INSERT');
      await _client.from('match_media').insert(media.toMap(snakeCase: true));
      notifyLocalChange(media.matchId);
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'INSERT',
        count: 1,
      );
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'INSERT',
        error: e,
      );
    }
  }

  /// Maç medyası önbelleği ve maç başına ortak akış (yayın paneli ile
  /// Önemli Anlar sekmesi aynı kanalı paylaşır).
  final Map<String, List<MatchMediaModel>> _mediaCache = {};
  final Map<String, Stream<List<MatchMediaModel>>> _mediaFeeds = {};

  Future<List<MatchMediaModel>> _fetchMatchMedia(String id) async {
    final seed = await MatchDetailBundle.take(id, 'media');
    final rows = seed is List
        ? [for (final r in seed) Map<String, dynamic>.from(r as Map)]
        : await _client
              .from('match_media')
              .select()
              .eq('match_id', id)
              .order('created_at', ascending: false);
    final list = rows
        .map(
          (r) => MatchMediaModel.fromMap(
            Map<String, dynamic>.from(r),
            (r['id'] ?? '').toString(),
          ),
        )
        .toList();
    _mediaCache[id] = list;
    return list;
  }

  @override
  Stream<List<MatchMediaModel>> watchMatchMedia(String matchId) {
    final id = matchId.trim();
    if (id.isEmpty) return Stream.value([]);
    AppConfig.sqlLogStart(
      table: 'match_media',
      operation: 'STREAM',
      filters: 'filter=match_id=$id | order=created_at desc',
    );

    // Önce önbellek, sonra tek filtreli sorgu; realtime yalnızca "değişti"
    // sinyali verir (önceden tüm match_media tablosu indiriliyordu).
    Stream<List<MatchMediaModel>> feed() async* {
      final cached = _mediaCache[id];
      if (cached != null) yield cached;
      yield await _fetchMatchMedia(id);
      // Bitmiş maçta canlı bağlantı açılmaz (kanal sayısı); bu cihazdan
      // eklenen/silinen medya yine hemen yansır.
      if (await _matchStatus(id) == 'finished') {
        await for (final _ in _localChanges.stream.where((m) => m == id)) {
          yield await _fetchMatchMedia(id);
        }
        return;
      }
      await for (final _ in realtimeChangeSignal(
        _client,
        table: 'match_media',
        column: 'match_id',
        value: id,
        knownIds: () => {for (final m in _mediaCache[id] ?? const []) m.id},
      )) {
        yield await _fetchMatchMedia(id);
      }
    }

    return _mediaFeeds.putIfAbsent(id, () => resilientStream(feed));
  }

  @override
  Future<void> updateMatchSchedule({
    required String matchId,
    required String matchDateDb,
    required String matchTime,
    String? pitchId,
    String? pitchName,
    String? refereeName,
  }) {
    final id = matchId.trim();
    if (id.isEmpty) return Future.value();
    return Future(() async {
      try {
        final payload = <String, dynamic>{
          'match_date': matchDateDb.trim().isEmpty ? null : matchDateDb.trim(),
          'match_time': _normalizeMatchTimeForDb(matchTime),
          'pitch_id': (pitchId ?? '').trim().isEmpty ? null : pitchId!.trim(),
          'pitch_name': (pitchName ?? '').trim().isEmpty
              ? null
              : pitchName!.trim(),
          'referee_name': (refereeName ?? '').trim().isEmpty
              ? null
              : refereeName!.trim(),
        };
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'UPDATE',
          filters: 'id=$id',
        );
        final res = await _client
            .from('matches')
            .update(payload)
            .eq('id', id)
            .select('id')
            .limit(1);
        if (res.isEmpty) {
          throw Exception('matches UPDATE: 0 satır etkilendi (id=$id)');
        }
        AppConfig.sqlLogResult(
          table: 'matches',
          operation: 'UPDATE',
          count: res.length,
        );
      } catch (e) {
        try {
          final fallbackPayload = <String, dynamic>{
            'match_date': matchDateDb.trim().isEmpty
                ? null
                : matchDateDb.trim(),
            'match_time': _normalizeMatchTimeForDb(matchTime),
            'pitch_id': (pitchId ?? '').trim().isEmpty ? null : pitchId!.trim(),
          };
          AppConfig.sqlLogStart(
            table: 'matches',
            operation: 'UPDATE',
            filters: 'id=$id | fallback=no pitch_name',
          );
          final res2 = await _client
              .from('matches')
              .update(fallbackPayload)
              .eq('id', id)
              .select('id')
              .limit(1);
          if (res2.isEmpty) {
            throw Exception('matches UPDATE: 0 satır etkilendi (id=$id)');
          }
          AppConfig.sqlLogResult(
            table: 'matches',
            operation: 'UPDATE',
            count: res2.length,
          );
        } catch (e2) {
          AppConfig.sqlLogResult(
            table: 'matches',
            operation: 'UPDATE',
            error: e2,
          );
          rethrow;
        }
      }
      notifyLocalChange(id);
    });
  }

  @override
  Future<void> updateMatchLineup({
    required String matchId,
    required bool isHome,
    required MatchLineup lineup,
  }) {
    final id = matchId.trim();
    if (id.isEmpty) return Future.value();
    return Future.value();
  }

  @override
  Future<void> updateMatchFormationState({
    required String matchId,
    String? homeFormation,
    String? awayFormation,
    List<String>? homeOrder,
    List<String>? awayOrder,
  }) async {
    final id = matchId.trim();
    if (id.isEmpty) return;

    final updates = <String, dynamic>{};
    if (homeFormation != null) updates['home_formation'] = homeFormation;
    if (awayFormation != null) updates['away_formation'] = awayFormation;
    // home_order / away_order kolonları yok; yerleşim dizilişten hesaplanır.

    if (updates.isEmpty) return;

    try {
      AppConfig.sqlLogStart(
        table: 'matches',
        operation: 'UPDATE',
        filters: 'id=$id | keys=${updates.keys.join(',')}',
      );
      await _client.from('matches').update(updates).eq('id', id);
      AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', count: 1);
    } catch (e) {
      AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', error: e);
      // Hata yutulmaz: diziliş kaydedilemediyse ekran kullanıcıyı uyarır.
      rethrow;
    }
  }

  @override
  Future<void> setMatchSchedulingStatus({
    required String matchId,
    required MatchStatus status,
    String? matchDate,
    String? matchTime,

    /// true: tarih ve saat silinir (ertelendi, yeni tarih belirlenmedi).
    bool clearDate = false,

    /// Erteleme nedeni (not 38); erteleme dışında durumlarda temizlenir.
    String? postponeReason,
    String? postponeNote,
    int? abandonedMinute,
    String? abandonReason,
  }) async {
    final abandoned =
        status == MatchStatus.cancelled && abandonedMinute != null;
    final rows = await _client
        .from('matches')
        .update({
          'status': status.name,
          'is_completed': false,
          'abandoned_minute': abandoned ? abandonedMinute : null,
          'abandon_reason': abandoned ? abandonReason : null,
          if (clearDate) ...{
            'match_date': null,
            'match_time': null,
          } else ...{
            'match_date': ?matchDate,
            'match_time': ?matchTime,
          },
          // Neden, durumla aynı güncellemede (bildirim nedeni okur).
          // Ertelemede neden verildiyse yazılır, verilmediyse (yeni tarih
          // vb.) korunur; başka duruma geçince temizlenir.
          if (status != MatchStatus.postponed) ...{
            'postpone_reason': null,
            'postpone_note': null,
          } else if (postponeReason != null) ...{
            'postpone_reason': postponeReason,
            'postpone_note': postponeNote,
          },
        })
        .eq('id', matchId)
        .select('id');
    if (rows.isEmpty) {
      throw Exception('Maç güncellenemedi: bu maçı düzenleme yetkiniz yok.');
    }
    notifyLocalChange(matchId);
  }

  @override
  Future<void> decideAbandonedMatch({
    required String matchId,
    required String? decision,
    String? winnerId,
    String? note,
    String? date,
    String? time,
    bool? goalsValid,
  }) async {
    final r = await _client.rpc(
      'match_abandon_decide',
      params: {
        'p_match': matchId,
        'p_decision': decision,
        'p_winner': winnerId,
        'p_note': note,
        'p_date': date,
        'p_time': time,
        'p_goals_valid': ?goalsValid,
      },
    );
    notifyLocalChange(matchId);
    final replay = r is Map ? (r['replay'] ?? '').toString() : '';
    if (replay.isNotEmpty) notifyLocalChange(replay);
  }

  @override
  Future<void> completeMatchWithScoreAndDefaultEvents({
    required String matchId,
    required int homeScore,
    required int awayScore,
    bool detailsPending = false,
  }) {
    final id = matchId.trim();
    if (id.isEmpty) return Future.value();
    return Future(() async {
      try {
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'UPDATE',
          filters: 'id=$id',
        );
        // upsert değil update: upsert'in ekleme kontrolü (RLS) turnuva
        // sahibini reddeder. Hiç satır güncellenmezse yetki yok demektir.
        final rows = await _client
            .from('matches')
            .update({
              'home_score': homeScore,
              'away_score': awayScore,
              'is_completed': true,
              'status': 'finished',
              'details_pending': detailsPending,
            })
            .eq('id', id)
            .select('id');
        if (rows.isEmpty) {
          throw Exception(
            'Skor kaydedilemedi: bu maçı düzenleme yetkiniz yok.',
          );
        }
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', count: 1);
        notifyLocalChange(id);
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', error: e);
        rethrow;
      }

      // "Maç Başladı / İlk Yarı / Maç Bitti" satırları veritabanına yazılmaz;
      // maç detayı bunları maç durumundan ve sezonun devre süresinden
      // (seasons.match_period_duration) üretir.
    });
  }

  @override
  Future<void> setDetailsPending(String matchId, bool pending) async {
    final rows = await _client
        .from('matches')
        .update({'details_pending': pending})
        .eq('id', matchId)
        .select('id');
    if (rows.isEmpty) throw Exception('Bu maçı düzenleme yetkiniz yok.');
    notifyLocalChange(matchId);
  }

  @override
  Future<void> insertDefaultMatchEvents(String matchId, int duration) async {
    final id = matchId.trim();
    if (id.isEmpty) return;

    try {
      AppConfig.sqlLogStart(
        table: 'match_events',
        operation: 'INSERT',
        filters: 'match_id=$id | 3 status events',
      );

      final halfTime = duration ~/ 2;

      await _client.from('match_events').insert([
        {
          'match_id': id,
          'event_type': 'status',
          'minute': 0,
          'player_name': 'Maç Başladı',
        },
        {
          'match_id': id,
          'event_type': 'status',
          'minute': halfTime,
          'player_name': 'İlk Yarı',
        },
        {
          'match_id': id,
          'event_type': 'status',
          'minute': duration,
          'player_name': 'Maç Sonucu',
        },
      ]);
      notifyLocalChange(id);
      AppConfig.sqlLogResult(
        table: 'match_events',
        operation: 'INSERT',
        count: 3,
      );
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'match_events',
        operation: 'INSERT',
        error: e,
      );
    }
  }

  /// Maç kadroları önbelleği (matchId → iki takımın kadrosu).
  final Map<String, List<MatchRosterModel>> _rosterCache = {};

  /// Maç başına tek ortak akış; iki takımın ekranı da aynı kanalı paylaşır.
  final Map<String, Stream<List<MatchRosterModel>>> _rosterFeeds = {};

  /// Esamenin okunduğu andaki sürüm damgası (`roster:<maç>`; yalnız esame
  /// ya da diziliş değişince artar).
  final Map<String, String?> _rosterStamps = {};

  static List<String> _rosterScope(String matchId) => ['roster:$matchId'];

  Future<List<MatchRosterModel>> _fetchMatchRosters(String matchId) async {
    // Sürüm, veriyle aynı anda istenir (fazladan tur yok).
    final stampF = DataVersions.stamp(_rosterScope(matchId));
    final seed = await MatchDetailBundle.take(matchId, 'rosters');
    final rows = seed is List
        ? [for (final r in seed) Map<String, dynamic>.from(r as Map)]
        : await _client.from('match_rosters').select().eq('match_id', matchId);
    final list = rows
        .map((r) => MatchRosterModel.fromMap(r, (r['id'] ?? '').toString()))
        .toList();
    _rosterCache[matchId] = list;
    _rosterStamps[matchId] = await stampF;
    return list;
  }

  /// Önce önbellek, sonra tek filtreli sorgu, en son yalnızca bu maça ait
  /// realtime kanalı. Realtime olayları yalnızca "değişti" sinyali olarak
  /// kullanılır; liste her seferinde veritabanından taze okunur (kaydetme
  /// eski satırları silip yenilerini eklediği için silme olayları akışa
  /// ulaşmadığında esame çiftleniyordu).
  Stream<List<MatchRosterModel>> _matchRosterChanges(String matchId) async* {
    final cached = _rosterCache[matchId];
    if (cached != null) yield cached;
    // Önbellek yoksa esame durumla aynı anda istenir (tek tur).
    final early = cached == null ? _fetchMatchRosters(matchId) : null;
    // Durum beklenirken bu istek hata verirse (ör. 504) "yakalanmamış"
    // sayılmasın; hata aşağıdaki await ile akışa iletilir, akış yeniden dener.
    early?.ignore();
    final status = await _matchStatus(matchId);
    final started = _startedStatuses.contains(status);
    if (early != null) {
      yield await early;
    } else if (!started) {
      yield await _fetchMatchRosters(matchId);
    } else {
      // Maç başladıktan sonra da yedeğe oyuncu eklenebilir, diziliş
      // değişebilir: önbellekteki kopya yalnız esame sürümü değiştiyse
      // yeniden okunur (tek küçük sorgu; sürüm okunamazsa kopya kalır).
      final now = await DataVersions.stamp(_rosterScope(matchId));
      if (now != null && now != _rosterStamps[matchId]) {
        yield await _fetchMatchRosters(matchId);
      }
    }
    // Bitmiş maçta canlı bağlantı açılmaz; yalnız bu cihazın düzeltmesi.
    // Canlı maçta esame sinyali maçın zaten açık olan kanalından gelir.
    if (status == 'finished') {
      await for (final _ in _localChanges.stream.where((m) => m == matchId)) {
        yield await _fetchMatchRosters(matchId);
      }
      return;
    }
    // Kendi kaydımız canlı bağlantıyı beklemeden yansısın (bağlantı gecikir
    // ya da koparsa esame eski görünmesin).
    final signals = StreamController<void>();
    final subs = <StreamSubscription<void>>[
      realtimeChangeSignal(
        _client,
        table: 'match_rosters',
        column: 'match_id',
        value: matchId,
        knownIds: () => {
          for (final r in _rosterCache[matchId] ?? const []) r.id,
        },
      ).listen(signals.add, onError: signals.addError, onDone: signals.close),
      _localChanges.stream
          .where((m) => m == matchId)
          .listen((_) => signals.add(null)),
    ];
    signals.onCancel = () {
      for (final s in subs) {
        s.cancel();
      }
    };
    await for (final _ in signals.stream) {
      yield await _fetchMatchRosters(matchId);
    }
  }

  @override
  Stream<List<MatchRosterModel>> watchMatchRosters(
    String matchId,
    String teamId,
  ) {
    // Uygulama arka plandan dönünce kopan bağlantı otomatik yenilenir.
    final feed = _rosterFeeds.putIfAbsent(
      matchId,
      () => resilientStream(() => _matchRosterChanges(matchId)),
    );
    return feed.map((all) => all.where((r) => r.teamId == teamId).toList());
  }

  @override
  Future<void> updateMatchRoster({
    required String matchId,
    required String leagueId,
    required String seasonId,
    required String teamId,
    required bool isHome,
    required List<MatchRosterModel> rosters,
  }) async {
    // 1. Delete existing for this match and team
    await _client
        .from('match_rosters')
        .delete()
        .eq('match_id', matchId)
        .eq('team_id', teamId);

    // 2. Insert new ones
    if (rosters.isEmpty) {
      notifyLocalChange(matchId);
      return;
    }

    // is_captain yalnızca kaptan seçildiyse gönderilir; böylece kolon henüz
    // eklenmemiş veritabanında kaptansız kayıt çalışmaya devam eder.
    final hasCaptain = rosters.any((r) => r.isCaptain);
    List<Map<String, dynamic>> rows({required bool withCaptain}) {
      // Listedeki sıra esamedeki sıradır (Kadro sekmesi bununla dizer).
      var i = 0;
      return rosters.map((r) {
        return {
          'list_order': i++,
          'match_id': matchId,
          'league_id': leagueId,
          if (seasonId.trim().isNotEmpty) 'season_id': seasonId,
          'team_id': teamId,
          'player_id': r.playerId,
          'is_home': isHome,
          'is_starting': r.isStarting,
          'jersey_number': r.jerseyNumber,
          if (withCaptain) 'is_captain': r.isCaptain,
          if (r.slot != null) 'pos_x': r.slot,
        };
      }).toList();
    }

    try {
      await _client.from('match_rosters').insert(rows(withCaptain: hasCaptain));
      notifyLocalChange(matchId);
    } on PostgrestException catch (e) {
      // Eski kayıtlar yukarıda silindi; kaptan kolonu yoksa kadroyu kaptansız
      // yine de kaydet ki kadro kaybolmasın, sonra kullanıcıyı bilgilendir.
      if (hasCaptain && e.code == 'PGRST204') {
        await _client.from('match_rosters').insert(rows(withCaptain: false));
        notifyLocalChange(matchId);
        throw Exception(
          'Kadro kaydedildi ancak kaptan kaydedilemedi: match_rosters '
          'tablosunda is_captain kolonu yok.',
        );
      }
      rethrow;
    }
  }

  /// id → "Ad Soyad" eşlemesi (players tablosundan).
  /// Oyuncu adı önbelleği; olay listesi her yenilendiğinde yalnızca
  /// bilinmeyen oyuncular sorgulanır.
  final Map<String, String> _playerNameCache = {};

  Future<Map<String, String>> _playerNamesById(Set<String> ids) async {
    final clean = ids.where((e) => e.isNotEmpty).toSet();
    if (clean.isEmpty) return const <String, String>{};
    final missing = clean.where((e) => !_playerNameCache.containsKey(e));
    if (missing.isNotEmpty) {
      try {
        final res = await _client
            .from('players')
            .select('id, name, surname')
            .inFilter('id', missing.toList());
        for (final any in res) {
          final r = (any as Map).cast<String, dynamic>();
          final full = [
            (r['name'] ?? '').toString().trim(),
            (r['surname'] ?? '').toString().trim(),
          ].where((e) => e.isNotEmpty).join(' ');
          if (full.isNotEmpty) {
            _playerNameCache[(r['id'] ?? '').toString()] = full;
          }
        }
      } catch (_) {}
    }
    return {
      for (final id in clean)
        if (_playerNameCache[id] != null) id: _playerNameCache[id]!,
    };
  }

  /// Sezon istatistikleri doğrudan `match_events` üzerinden hesaplanır.
  /// Önceden var olmayan `player_stats` tablosu dinleniyordu ve bu tabloyu
  /// dolduran fonksiyon Supabase modunda hiç çağrılmıyordu.
  /// [tournamentId] burada SEZON id'sidir (player_card da sezon id gönderir).
  /// Sezonda hiç olay yoksa `player_season_stats` tablosundaki kayıtlar
  /// kullanılır (ör. önceden yüklenmiş veriler).
  @override
  Stream<List<PlayerStats>> watchPlayerStats({required String tournamentId}) {
    final seasonId = tournamentId.trim();
    if (seasonId.isEmpty) return const Stream<List<PlayerStats>>.empty();
    AppConfig.sqlLogStart(
      table: 'match_events',
      operation: 'STREAM',
      filters: 'season_id=$seasonId (aggregate player stats)',
    );

    // Önce önbellek, sonra yalnızca bu sezonun olayları (önceden tüm
    // match_events tablosu indiriliyordu). Olay değişince yeniden hesaplanır.
    Stream<List<PlayerStats>> feed() async* {
      final cached = _statsCache[seasonId];
      if (cached != null) yield cached;
      yield await _loadSeasonStats(seasonId);
      // Yalnızca bu sezonun olayları dinlenir; gelen satır ham veriye işlenip
      // istatistik yerelde hesaplanır (gol anında sezon yeniden indirilmez).
      // Yeni başlayan maçın ilk olayında sezon bir kez, izleyicilere
      // yayılarak yeniden okunur.
      await for (final c in realtimeRowChanges(
        _client,
        table: 'match_events',
        column: 'season_id',
        value: seasonId,
      )) {
        switch (_applySeasonEvent(seasonId, c)) {
          case _SeasonApply.ignore:
            continue;
          case _SeasonApply.applied:
            yield await _recomputeSeasonStats(seasonId);
          case _SeasonApply.reload:
            await _jitter();
            yield await _loadSeasonStats(seasonId);
        }
      }
    }

    return _statsFeeds.putIfAbsent(seasonId, () => resilientStream(feed));
  }

  /// Sezon istatistikleri önbelleği ve sezon başına ortak akış.
  final Map<String, List<PlayerStats>> _statsCache = {};

  /// Sezonun ham verisi (maç durumları, olaylar, kadrolar). Realtime
  /// olayı buna işlenir ve istatistik yerelde yeniden hesaplanır.
  final Map<String, _SeasonRaw> _seasonRaw = {};
  final Map<String, Stream<List<PlayerStats>>> _statsFeeds = {};

  Future<List<PlayerStats>> _loadSeasonStats(String seasonId) async {
    // Maçlar, olaylar ve kadrolar sezona göre tek turda (paralel) okunur;
    // olay/kadro satırları season_id'yi maçtan kopyalar (tetikleyici).
    final fetched = await Future.wait<List<Map<String, dynamic>>>([
      _client
          .from('matches')
          .select('id, status, abandon_decision, abandon_goals_valid')
          .eq('season_id', seasonId),
      _client.from('match_events').select().eq('season_id', seasonId),
      _client
          .from('match_rosters')
          .select('match_id, player_id, team_id')
          .eq('season_id', seasonId),
      // Oyuncunun bugünkü takımı (transfer olan yeni takımıyla görünsün).
      _client
          .from('season_team_players')
          .select('player_id, team_id')
          .eq('season_id', seasonId)
          .eq('is_active', true),
    ]);
    _seasonRaw[seasonId] = _SeasonRaw(
      status: {
        for (final m in fetched[0])
          if ((m['id'] ?? '').toString().trim().isNotEmpty)
            // Hükmen / çift hükmen kararlı maçın olayları "goller geçerli"
            // seçilmediyse istatistiğe sayılmaz (iptal gibi); seçildiyse
            // sayılır (çift hükmen iptal durumunda kalsa da).
            m['id'].toString().trim(): switch (m['abandon_decision']) {
              'hukmen' ||
              'cift_hukmen' when m['abandon_goals_valid'] == true => 'finished',
              'hukmen' => 'cancelled',
              _ => (m['status'] ?? '').toString().trim(),
            },
      },
      events: [for (final e in fetched[1]) Map<String, dynamic>.from(e)],
      rosters: [for (final r in fetched[2]) Map<String, dynamic>.from(r)],
      currentTeam: {
        for (final r in fetched[3])
          (r['player_id'] ?? '').toString(): (r['team_id'] ?? '').toString(),
      },
    );
    return _recomputeSeasonStats(seasonId);
  }

  Future<List<PlayerStats>> _recomputeSeasonStats(String seasonId) async {
    final raw = _seasonRaw[seasonId]!;
    // Oynanmış (bitmiş / sürüyor) maçlar: maç sayısı yalnız bunlardan sayılır;
    // önceden girilmiş kadro oynanmamış maçı saydırmasın.
    String mid(Map<String, dynamic> r) => (r['match_id'] ?? '').toString();
    bool played(String id) => _startedStatuses.contains(raw.status[id]);
    bool unplayed(String id) {
      final st = raw.status[id];
      return st == null || st == 'cancelled' || st == 'postponed';
    }

    final stats = await _aggregateSeasonStats(
      seasonId,
      // Ertelenen / iptal maçın olayları istatistiğe sayılmaz.
      [
        for (final e in raw.events)
          if (!unplayed(mid(e))) e,
      ],
      rosters: [
        for (final r in raw.rosters)
          if (played(mid(r))) r,
      ],
      currentTeam: raw.currentTeam,
    );
    _statsCache[seasonId] = stats;
    return stats;
  }

  /// Realtime olayını sezonun ham verisine işler.
  _SeasonApply _applySeasonEvent(String seasonId, RowChange c) {
    final raw = _seasonRaw[seasonId];
    final id = c.id;
    if (raw == null || id == null) return _SeasonApply.reload;
    final index = raw.events.indexWhere((e) => e['id']?.toString() == id);
    if (c.type == PostgresChangeEvent.delete) {
      if (index < 0) return _SeasonApply.ignore; // başka sezonun olayı
      raw.events.removeAt(index);
      return _SeasonApply.applied;
    }
    final matchId = (c.newRow['match_id'] ?? '').toString();
    // Yeni başlayan (ya da bilinmeyen) maç: kadrolar ve durum değişti, sezon
    // bir kez yeniden okunur.
    if (!_startedStatuses.contains(raw.status[matchId])) {
      return _SeasonApply.reload;
    }
    final row = {if (index >= 0) ...raw.events[index], ...c.newRow};
    if (index >= 0) {
      raw.events[index] = row;
    } else {
      raw.events.add(row);
    }
    return _SeasonApply.applied;
  }

  /// [events] yalnızca bu sezonun maç olaylarıdır.
  ///
  /// Maç sayısı oynanmış maçların kadrolarından (esame) gelir; kadrosu
  /// girilmemiş maçlarda olay kaydı olan oyuncu yine o maçı oynamış sayılır.
  Future<List<PlayerStats>> _aggregateSeasonStats(
    String seasonId,
    List<Map<String, dynamic>> events, {
    List<Map<String, dynamic>> rosters = const [],
    Map<String, String> currentTeam = const {},
  }) async {
    // key: player_id
    final goals = <String, int>{};
    final assists = <String, int>{};
    final yellows = <String, int>{};
    final reds = <String, int>{};
    final motm = <String, int>{};
    final matchesByPlayer = <String, Set<String>>{};
    final teamByPlayer = <String, String>{};

    void bump(Map<String, int> m, String pid) {
      if (pid.isEmpty) return;
      m[pid] = (m[pid] ?? 0) + 1;
    }

    for (final r in rosters) {
      final pid = (r['player_id'] ?? '').toString().trim();
      final mid = (r['match_id'] ?? '').toString().trim();
      final tid = (r['team_id'] ?? '').toString().trim();
      if (pid.isEmpty || mid.isEmpty) continue;
      matchesByPlayer.putIfAbsent(pid, () => <String>{}).add(mid);
      if (tid.isNotEmpty) teamByPlayer.putIfAbsent(pid, () => tid);
    }

    final yellowSeen = <String>{};
    for (final e in events) {
      final type = (e['event_type'] ?? '').toString().trim();
      final pid = (e['player_id'] ?? '').toString().trim();
      final aid = (e['assist_player_id'] ?? '').toString().trim();
      final mid = (e['match_id'] ?? '').toString().trim();
      final tid = (e['team_id'] ?? '').toString().trim();
      final ownGoal = e['is_own_goal'] == true;
      if (pid.isNotEmpty) {
        matchesByPlayer.putIfAbsent(pid, () => <String>{}).add(mid);
        if (tid.isNotEmpty) teamByPlayer.putIfAbsent(pid, () => tid);
      }
      switch (type) {
        case 'goal':
          if (!ownGoal) bump(goals, pid);
          if (aid.isNotEmpty) {
            bump(assists, aid);
            matchesByPlayer.putIfAbsent(aid, () => <String>{}).add(mid);
            if (tid.isNotEmpty) teamByPlayer.putIfAbsent(aid, () => tid);
          }
          break;
        case 'assist':
          bump(assists, pid);
          break;
        case 'yellow_card':
          // Aynı maçta ikinci sarı: iki sarı yerine bir kırmızı sayılır.
          if (yellowSeen.add('$pid|$mid')) {
            bump(yellows, pid);
          } else {
            yellows[pid] = (yellows[pid] ?? 1) - 1;
            bump(reds, pid);
          }
          break;
        case 'red_card':
          bump(reds, pid);
          break;
        case 'man_of_the_match':
          bump(motm, pid);
          break;
      }
    }

    // Sezonda hiç olay yoksa kayıtlı sezon istatistiklerine düş.
    final fallbackRows = <Map<String, dynamic>>[];
    if (events.isEmpty) {
      try {
        final res = await _client
            .from('player_season_stats')
            .select()
            .eq('season_id', seasonId);
        for (final any in res) {
          fallbackRows.add((any as Map).cast<String, dynamic>());
        }
      } catch (_) {}
    }

    final playerIds = events.isEmpty
        ? {for (final r in fallbackRows) (r['player_id'] ?? '').toString()}
        // Kadroda olup olayı olmayanlar da (yalnız maç sayısıyla) listelenir;
        // takım istatistik sekmesi oynanan maçı gösterebilsin. Genel
        // istatistik ekranı bunları zaten süzer.
        : {
            ...matchesByPlayer.keys,
            ...goals.keys,
            ...assists.keys,
            ...yellows.keys,
            ...reds.keys,
            ...motm.keys,
          };
    playerIds.remove('');
    if (playerIds.isEmpty) return const <PlayerStats>[];

    // Ekranlar oyuncuyu "playerPhone" alanıyla arar; anahtar artık her
    // zaman oyuncu id'si (telefon tablodan okunmaz).
    final keyById = <String, String>{for (final id in playerIds) id: id};

    int readInt(dynamic v) =>
        v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

    final list = <PlayerStats>[];
    for (final pid in playerIds) {
      final key = keyById[pid] ?? pid;
      if (events.isEmpty) {
        final r = fallbackRows.firstWhere(
          (row) => (row['player_id'] ?? '').toString() == pid,
        );
        list.add(
          PlayerStats(
            id: PlayerStats.docId(playerPhone: key, tournamentId: seasonId),
            playerPhone: key,
            tournamentId: seasonId,
            teamId: '',
            matchesPlayed: readInt(r['matches_played']),
            goals: readInt(r['goals']),
            assists: readInt(r['assists']),
            yellowCards: readInt(r['yellow_cards']),
            redCards: readInt(r['red_cards']),
          ),
        );
        continue;
      }
      list.add(
        PlayerStats(
          id: PlayerStats.docId(playerPhone: key, tournamentId: seasonId),
          playerPhone: key,
          tournamentId: seasonId,
          teamId: currentTeam[pid] ?? teamByPlayer[pid] ?? '',
          matchesPlayed: matchesByPlayer[pid]?.length ?? 0,
          goals: goals[pid] ?? 0,
          assists: assists[pid] ?? 0,
          yellowCards: yellows[pid] ?? 0,
          redCards: reds[pid] ?? 0,
          manOfTheMatch: motm[pid] ?? 0,
        ),
      );
    }
    list.sort((a, b) => b.goals.compareTo(a.goals));
    return list;
  }

  @override
  Future<void> commitPlayerStatsForCompletedMatch({required String matchId}) {
    final id = matchId.trim();
    if (id.isEmpty) return Future.value();

    int readInt(dynamic v) {
      if (v == null) return 0;
      if (v is num) return v.toInt();
      final s = v.toString().replaceAll('\u0000', '').trim();
      return int.tryParse(s) ??
          double.tryParse(s.replaceAll(',', '.'))?.toInt() ??
          0;
    }

    List<String> asPhones(dynamic v) {
      if (v is! List) return const <String>[];
      return v
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return Future(() async {
      Map<String, dynamic>? match;
      try {
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'SELECT',
          filters: 'id=$id | limit=1',
        );
        final res = await _client
            .from('matches')
            .select()
            .eq('id', id)
            .limit(1);
        if (res.isEmpty) {
          AppConfig.sqlLogResult(
            table: 'matches',
            operation: 'SELECT',
            count: 0,
          );
          return;
        }
        AppConfig.sqlLogResult(table: 'matches', operation: 'SELECT', count: 1);
        match = (res.first as Map).cast<String, dynamic>();
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'SELECT', error: e);
        return;
      }

      final status = (match['status'] ?? '').toString().trim();
      final finished =
          match['is_completed'] == true ||
          status == MatchStatus.finished.name ||
          status.toLowerCase() == 'completed' ||
          status.toLowerCase() == 'finished';
      if (!finished) return;
      if (match['stats_committed_at'] != null ||
          match['stats_committed'] == true) {
        return;
      }

      final tournamentId = (match['league_id'] ?? '').toString().trim();
      if (tournamentId.isEmpty) return;

      final homeTeamId = (match['home_team_id'] ?? '').toString().trim();
      final awayTeamId = (match['away_team_id'] ?? '').toString().trim();
      final homeLineup = asPhones(match['home_lineup']);
      final awayLineup = asPhones(match['away_lineup']);
      if (homeTeamId.isEmpty || awayTeamId.isEmpty) return;

      final deltas = <String, Map<String, int>>{};
      final teamByPhone = <String, String>{};

      void ensurePhone(String phone, {required String teamId}) {
        final p = phone.trim();
        if (p.isEmpty) return;
        deltas.putIfAbsent(p, () => <String, int>{});
        teamByPhone.putIfAbsent(p, () => teamId);
      }

      for (final p in homeLineup) {
        ensurePhone(p, teamId: homeTeamId);
        deltas[p]!['matches_played'] = (deltas[p]!['matches_played'] ?? 0) + 1;
      }
      for (final p in awayLineup) {
        ensurePhone(p, teamId: awayTeamId);
        deltas[p]!['matches_played'] = (deltas[p]!['matches_played'] ?? 0) + 1;
      }

      try {
        AppConfig.sqlLogStart(
          table: 'match_events',
          operation: 'SELECT',
          filters: 'match_id=$id',
        );
        final eventsRes = await _client
            .from('match_events')
            .select('event_type, team_id, player_id, assist_player_id')
            .eq('match_id', id);
        AppConfig.sqlLogResult(
          table: 'match_events',
          operation: 'SELECT',
          count: eventsRes.length,
        );
        final yellowSeen = <String>{};
        for (final rowAny in eventsRes) {
          final e = (rowAny as Map).cast<String, dynamic>();
          final eventType = (e['event_type'] ?? '').toString().trim();
          final teamId = (e['team_id'] ?? '').toString().trim();
          final playerPhone = (e['player_id'] ?? '').toString().trim();
          final assistPhone = (e['assist_player_id'] ?? '').toString().trim();

          void bump(
            String phone,
            String field, {
            int by = 1,
            String? teamIdOverride,
          }) {
            final p = phone.trim();
            if (p.isEmpty) return;
            ensurePhone(
              p,
              teamId: (teamIdOverride ?? teamId).trim().isEmpty
                  ? (teamByPhone[p] ?? '')
                  : (teamIdOverride ?? teamId),
            );
            deltas[p]![field] = (deltas[p]![field] ?? 0) + by;
          }

          switch (eventType) {
            case 'goal':
              bump(playerPhone, 'goals');
              if (assistPhone.isNotEmpty) bump(assistPhone, 'assists');
              break;
            case 'assist':
              bump(playerPhone, 'assists');
              break;
            case 'yellow_card':
              // Aynı maçta ikinci sarı: iki sarı yerine bir kırmızı sayılır.
              if (yellowSeen.add(playerPhone)) {
                bump(playerPhone, 'yellow_cards');
              } else {
                bump(playerPhone, 'yellow_cards', by: -1);
                bump(playerPhone, 'red_cards');
              }
              break;
            case 'red_card':
              bump(playerPhone, 'red_cards');
              break;
            case 'man_of_the_match':
              bump(playerPhone, 'man_of_the_match');
              break;
          }
        }
      } catch (e) {
        AppConfig.sqlLogResult(
          table: 'match_events',
          operation: 'SELECT',
          error: e,
        );
      }

      final phones = deltas.keys.toList();
      if (phones.isEmpty) return;
      final statIds = phones
          .map(
            (p) =>
                PlayerStats.docId(playerPhone: p, tournamentId: tournamentId),
          )
          .toList();

      final existingById = <String, Map<String, dynamic>>{};
      try {
        AppConfig.sqlLogStart(
          table: 'player_stats',
          operation: 'SELECT',
          filters: 'id IN (${statIds.length})',
        );
        final res = await _client
            .from('player_stats')
            .select()
            .inFilter('id', statIds);
        AppConfig.sqlLogResult(
          table: 'player_stats',
          operation: 'SELECT',
          count: res.length,
        );
        for (final rowAny in res) {
          final row = (rowAny as Map).cast<String, dynamic>();
          final rid = (row['id'] ?? '').toString();
          if (rid.isNotEmpty) existingById[rid] = row;
        }
      } catch (e) {
        AppConfig.sqlLogResult(
          table: 'player_stats',
          operation: 'SELECT',
          error: e,
        );
      }

      final nowIso = DateTime.now().toIso8601String();
      final upserts = <Map<String, dynamic>>[];
      for (final phone in phones) {
        final statsId = PlayerStats.docId(
          playerPhone: phone,
          tournamentId: tournamentId,
        );
        final teamId = (teamByPhone[phone] ?? '').trim();
        final existing = existingById[statsId] ?? const <String, dynamic>{};
        final next = <String, dynamic>{
          'id': statsId,
          'player_phone': phone,
          'league_id': tournamentId,
          'team_id': teamId,
          'matches_played':
              readInt(existing['matches_played']) +
              (deltas[phone]!['matches_played'] ?? 0),
          'goals': readInt(existing['goals']) + (deltas[phone]!['goals'] ?? 0),
          'assists':
              readInt(existing['assists']) + (deltas[phone]!['assists'] ?? 0),
          'yellow_cards':
              readInt(existing['yellow_cards']) +
              (deltas[phone]!['yellow_cards'] ?? 0),
          'red_cards':
              readInt(existing['red_cards']) +
              (deltas[phone]!['red_cards'] ?? 0),
          'man_of_the_match':
              readInt(existing['man_of_the_match']) +
              (deltas[phone]!['man_of_the_match'] ?? 0),
          'updated_at': nowIso,
          if (existing.isEmpty) 'created_at': nowIso,
        };
        upserts.add(next);
      }

      try {
        AppConfig.sqlLogStart(
          table: 'player_stats',
          operation: 'UPSERT',
          filters: 'onConflict=id | rows=${upserts.length}',
        );
        await _client.from('player_stats').upsert(upserts, onConflict: 'id');
        AppConfig.sqlLogResult(
          table: 'player_stats',
          operation: 'UPSERT',
          count: upserts.length,
        );
      } catch (e) {
        AppConfig.sqlLogResult(
          table: 'player_stats',
          operation: 'UPSERT',
          error: e,
        );
      }

      try {
        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'UPDATE',
          filters: 'id=$id | stats_committed=true',
        );
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', count: 0);
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'UPDATE', error: e);
      }
    });
  }

  @override
  Future<void> importTeamsAndFixture({
    required String tournamentId,
    required List<FixtureImportTeam> teams,
    required List<FixtureImportMatch> matches,
  }) {
    final tId = tournamentId.trim();
    if (tId.isEmpty) return Future.value();

    return Future(() async {
      try {
        AppConfig.sqlLogStart(
          table: 'teams',
          operation: 'INSERT',
          filters: 'rows=${teams.length} | league_id=$tId',
        );
        for (final team in teams) {
          final name = team.name.trim();
          if (name.isEmpty) continue;
          await _client.from('teams').insert({
            'league_id': tId,
            'name': name,
            'group_name': team.groupName.trim(),
          });
        }

        final teamsRes = await _client
            .from('teams')
            .select('id, name')
            .eq('league_id', tId);
        final teamIdByName = <String, String>{};
        for (final rowAny in teamsRes) {
          final row = (rowAny as Map).cast<String, dynamic>();
          final id = (row['id'] ?? '').toString().trim();
          final name = (row['name'] ?? '').toString().trim().toLowerCase();
          if (id.isNotEmpty && name.isNotEmpty) {
            teamIdByName[name] = id;
          }
        }

        AppConfig.sqlLogStart(
          table: 'matches',
          operation: 'INSERT',
          filters: 'rows=${matches.length} | league_id=$tId',
        );
        for (final m in matches) {
          final homeId = teamIdByName[m.homeTeamName.trim().toLowerCase()];
          final awayId = teamIdByName[m.awayTeamName.trim().toLowerCase()];
          DateTime? matchDateTime;
          final dateStr = (m.matchDateYyyyMmDd ?? '').trim();
          final timeStr = (m.matchTime ?? '').trim();
          if (dateStr.isNotEmpty && timeStr.isNotEmpty) {
            matchDateTime = DateTime.tryParse('${dateStr}T$timeStr:00');
          }
          matchDateTime ??= (dateStr.isEmpty
              ? null
              : DateTime.tryParse(dateStr));
          await _client.from('matches').insert({
            'league_id': tId,
            'week': m.week,
            'home_team_id': homeId,
            'away_team_id': awayId,
            'match_date': matchDateTime?.toIso8601String(),
            'is_completed': false,
            'home_score': 0,
            'away_score': 0,
          });
        }
        AppConfig.sqlLogResult(
          table: 'matches',
          operation: 'INSERT',
          count: matches.length,
        );
      } catch (e) {
        AppConfig.sqlLogResult(table: 'matches', operation: 'INSERT', error: e);
      }
    });
  }

  @override
  Future<int> deleteAllMatchesAndEvents() async {
    var total = 0;
    try {
      AppConfig.sqlLogStart(
        table: 'match_events',
        operation: 'DELETE',
        filters: 'all_rows',
      );
      final res = await _client.from('match_events').delete().neq('id', '');
      final deleted = res is List ? res.length : 0;
      total += deleted;
      AppConfig.sqlLogResult(
        table: 'match_events',
        operation: 'DELETE',
        count: deleted,
      );
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'match_events',
        operation: 'DELETE',
        error: e,
      );
    }

    try {
      AppConfig.sqlLogStart(
        table: 'matches',
        operation: 'DELETE',
        filters: 'all_rows',
      );
      final res = await _client.from('matches').delete().neq('id', '');
      final deleted = res is List ? res.length : 0;
      total += deleted;
      AppConfig.sqlLogResult(
        table: 'matches',
        operation: 'DELETE',
        count: deleted,
      );
    } catch (e) {
      AppConfig.sqlLogResult(table: 'matches', operation: 'DELETE', error: e);
    }

    return total;
  }

  @override
  Future<Map<String, int>> migrateMatchesTimeTimestampToMatchFields() async {
    return {'scanned': 0, 'updated': 0};
  }

  @override
  Future<Map<String, int>> normalizeMatchesDocIdsByLeagueWeekHomeTeam() async {
    return {
      'scanned': 0,
      'skipped': 0,
      'rewritten': 0,
      'deleted': 0,
      'merged': 0,
      'eventsMoved': 0,
      'matchEventsUpdated': 0,
    };
  }

  @override
  Future<void> deleteMatchMedia(String mediaId) async {
    await _client.from('match_media').delete().eq('id', mediaId);
    for (final e in _mediaCache.entries) {
      if (e.value.any((m) => m.id == mediaId)) notifyLocalChange(e.key);
    }
  }

  @override
  Future<bool> hasBroadcast(String matchId) async {
    final id = matchId.trim();
    if (id.isEmpty) return false;
    try {
      AppConfig.sqlLogStart(
        table: 'match_media',
        operation: 'SELECT',
        filters: 'match_id=$id | media_type=Maç Yayın Linki',
      );
      final res = await _client
          .from('match_media')
          .select('id')
          .eq('match_id', id)
          .eq('media_type', 'Maç Yayın Linki')
          .limit(1);
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'SELECT',
        count: res.length,
      );
      return res.isNotEmpty;
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'SELECT',
        error: e,
      );
      return false;
    }
  }

  @override
  Future<String?> getBroadcastUrl(String matchId) async {
    final id = matchId.trim();
    if (id.isEmpty) return null;
    try {
      AppConfig.sqlLogStart(
        table: 'match_media',
        operation: 'SELECT',
        filters: 'match_id=$id | media_type=Maç Yayın Linki | url',
      );
      final res = await _client
          .from('match_media')
          .select('url')
          .eq('match_id', id)
          .eq('media_type', 'Maç Yayın Linki')
          .limit(1);
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'SELECT',
        count: res.length,
      );
      if (res.isNotEmpty) {
        final row = (res.first as Map).cast<String, dynamic>();
        return row['url']?.toString();
      }
      return null;
    } catch (e) {
      AppConfig.sqlLogResult(
        table: 'match_media',
        operation: 'SELECT',
        error: e,
      );
      return null;
    }
  }
}

enum _SeasonApply { ignore, applied, reload }

class _SeasonRaw {
  _SeasonRaw({
    required this.status,
    required this.events,
    required this.rosters,
    this.currentTeam = const {},
  });

  /// Maç id → durum.
  final Map<String, String> status;
  final List<Map<String, dynamic>> events;
  final List<Map<String, dynamic>> rosters;

  /// Oyuncu id → sezondaki aktif takımı.
  final Map<String, String> currentTeam;
}
