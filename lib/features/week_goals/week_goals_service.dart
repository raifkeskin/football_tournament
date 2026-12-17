import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../news/news_talk.dart';

/// Haftanın Golleri: turnuvanın son 7 günündeki MP4 hikâye kesiti hazır
/// golleri (week_goals RPC), beğeni ve yorumlar.
class WeekGoal {
  WeekGoal({
    required this.id,
    required this.matchId,
    required this.storyUrl,
    required this.clipUrl,
    required this.minute,
    required this.added,
    required this.playerId,
    required this.scorer,
    this.photo = '',
    this.cutout = '',
    this.teamId = '',
    this.teamColor = '',
    this.teamColor2 = '',
    this.homeId = '',
    this.awayId = '',
    required this.ownGoal,
    required this.penalty,
    required this.team,
    required this.teamLogo,
    required this.home,
    required this.away,
    required this.homeLogo,
    required this.awayLogo,
    required this.hs,
    required this.as,
    required this.week,
    required this.likes,
    required this.comments,
    required this.liked,
    this.momentLabel = '',
    this.momentColor = '',
    this.groupId = '',
  });

  /// Maçın grubu (bölgeli turnuvada ana sayfa bölgesine göre süzme).
  final String groupId;

  factory WeekGoal.fromMap(Map<String, dynamic> m) {
    int? i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    String s(Object? v) => (v ?? '').toString().trim();
    return WeekGoal(
      id: s(m['id']),
      matchId: s(m['match_id']),
      storyUrl: s(m['story_url']),
      clipUrl: s(m['clip_url']),
      minute: i(m['minute']),
      added: i(m['added']),
      playerId: s(m['player_id']),
      scorer: s(m['scorer']),
      photo: s(m['photo']),
      cutout: s(m['cutout']),
      teamId: s(m['team_id']),
      teamColor: s(m['team_color']),
      teamColor2: s(m['team_color2']),
      homeId: s(m['home_id']),
      awayId: s(m['away_id']),
      ownGoal: m['own_goal'] == true,
      penalty: m['penalty'] == true,
      team: s(m['team']),
      teamLogo: s(m['team_logo']),
      home: s(m['home']),
      away: s(m['away']),
      homeLogo: s(m['home_logo']),
      awayLogo: s(m['away_logo']),
      hs: i(m['hs']) ?? 0,
      as: i(m['as']) ?? 0,
      week: i(m['week']),
      likes: i(m['likes']) ?? 0,
      comments: i(m['comments']) ?? 0,
      liked: m['liked'] == true,
      momentLabel: s(m['moment_label']),
      momentColor: s(m['moment_color']),
      groupId: s(m['group_id']),
    );
  }

  final String id;
  final String matchId;
  final String storyUrl;
  final String clipUrl;
  final int? minute;
  final int? added;
  final String playerId;
  final String scorer;

  /// Golü atanın fotoğrafı (fotoğraf izni yoksa sunucuda boş) ve dekupesi.
  final String photo;
  final String cutout;

  /// Golü atan takım ve renkleri; ev/deplasman takım kimlikleri.
  final String teamId;
  final String teamColor;
  final String teamColor2;
  final String homeId;
  final String awayId;
  final bool ownGoal;
  final bool penalty;
  final String team;
  final String teamLogo;
  final String home;
  final String away;
  final String homeLogo;
  final String awayLogo;
  final int hs;
  final int as;
  final int? week;
  int likes;
  int comments;
  bool liked;

  /// Maç Özeti'nde önemli an (kurtarış, direk …): tür adı ve rengi ('#RRGGBB').
  /// Gol için boş. Anlarda beğeni / yorum / paylaş yok.
  final String momentLabel;
  final String momentColor;
  bool get isMoment => momentLabel.isNotEmpty;

  /// Oynatılacak MP4: dikey hikâye, yoksa yatay kesit.
  String get playUrl => storyUrl.isNotEmpty ? storyUrl : clipUrl;

  /// "15'" / "45+2'" ya da (dakikasız) boş.
  String get minuteText => minute == null
      ? ''
      : (added != null && added! > 0 ? "$minute+$added'" : "$minute'");

  /// Golü atan: ad soyad; yoksa takım. Kendi kalesine: "(K.K.)".
  String get who {
    final n = scorer.isNotEmpty ? scorer : team;
    return ownGoal ? '$n (K.K.)' : n;
  }

  /// Afişteki kısa ad: "Hasan Fehmi G.".
  String get shortName {
    if (scorer.isEmpty) return team;
    final parts = scorer.split(RegExp(r'\s+'));
    if (parts.length < 2) return scorer;
    return '${parts.sublist(0, parts.length - 1).join(' ')} '
        '${parts.last.characters.first}.';
  }

  String get scoreLine => '$home $hs-$as $away';

  /// Golü atan taraf ev sahibi mi (bilinmiyorsa null).
  bool? get scorerIsHome => teamId.isEmpty
      ? null
      : teamId == homeId
      ? true
      : teamId == awayId
      ? false
      : null;

  /// Ad ve soyad ayrı ("Hasan Fehmi" / "Güneş"); oyuncu yoksa takım adı.
  (String, String) get nameParts {
    if (scorer.isEmpty) return ('', team);
    final parts = scorer.split(RegExp(r'\s+'));
    if (parts.length < 2) return ('', scorer);
    return (parts.sublist(0, parts.length - 1).join(' '), parts.last);
  }
}

class GoalComment {
  GoalComment({
    required this.id,
    required this.userId,
    required this.author,
    required this.team,
    required this.body,
    required this.status,
    required this.createdAt,
  });

  factory GoalComment.fromMap(Map<String, dynamic> m) => GoalComment(
    id: '${m['id']}',
    userId: '${m['user_id']}',
    author: (m['author_name'] ?? '').toString(),
    team: (m['author_team'] ?? '').toString(),
    body: (m['body'] ?? '').toString(),
    status: (m['status'] ?? 'published').toString(),
    createdAt: DateTime.tryParse('${m['created_at']}')?.toLocal(),
  );

  final String id;
  final String userId;
  final String author;
  final String team;
  final String body;
  final String status;
  final DateTime? createdAt;
}

class WeekGoalsService {
  WeekGoalsService._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// Turnuva başına son liste: ekran anında açılsın (önce önbellek).
  static final _cache = <String, List<WeekGoal>>{};

  /// Beğeni / yorum sayısı değişince şerit ve hikâye yeniden çizilir.
  static final changes = ValueNotifier<int>(0);

  /// Özellik bu oturuma açık mı (admin ya da kapı açık).
  static bool on(AppSessionState s) =>
      s.isAdmin || AppSettings.weekGoalsEnabled.value;

  static List<WeekGoal>? cached(String leagueId) => _cache[leagueId];

  static Future<List<WeekGoal>> fetch(String leagueId) async {
    final raw = await _db.rpc('week_goals', params: {'p_league_id': leagueId});
    final list = [
      for (final r in (raw as List? ?? const []))
        WeekGoal.fromMap(Map<String, dynamic>.from(r as Map)),
    ];
    _cache[leagueId] = list;
    return list;
  }

  static Future<void> toggleLike(WeekGoal g) async {
    // İyimser: hemen değişir, sunucu yanıtıyla düzelir.
    g.liked = !g.liked;
    g.likes += g.liked ? 1 : -1;
    changes.value++;
    try {
      final r = await _db.rpc(
        'goal_like_toggle',
        params: {'p_highlight_id': g.id},
      );
      if (r is Map) {
        g.liked = r['liked'] == true;
        g.likes = (r['count'] as num?)?.toInt() ?? g.likes;
      }
    } catch (_) {
      g.liked = !g.liked;
      g.likes += g.liked ? 1 : -1;
      rethrow;
    } finally {
      changes.value++;
    }
  }

  static Future<List<GoalComment>> comments(String highlightId) async {
    final rows = await _db
        .from('goal_comments')
        .select(
          'id, user_id, author_name, author_team, body, status, created_at',
        )
        .eq('highlight_id', highlightId)
        .order('created_at', ascending: false)
        .limit(200);
    // Engellediğim kişilerin yorumları görünmez (haber yorumlarıyla ortak
    // engel listesi).
    final blocked = await NewsTalkService.blocks();
    return [
      for (final r in rows)
        if (!blocked.containsKey('${r['user_id']}')) GoalComment.fromMap(r),
    ];
  }

  /// Dönen: 'published' ya da 'pending' (onaya düştü).
  static Future<String> addComment(WeekGoal g, String body) async {
    final r = await _db.rpc(
      'goal_comment_add',
      params: {'p_highlight_id': g.id, 'p_body': body},
    );
    final status = '$r';
    if (status == 'published') {
      g.comments++;
      changes.value++;
    }
    return status;
  }

  static Future<void> deleteComment(WeekGoal g, GoalComment c) async {
    await _db.rpc('goal_comment_delete', params: {'p_id': c.id});
    if (c.status == 'published' && g.comments > 0) {
      g.comments--;
      changes.value++;
    }
  }

  /// Yorumun yazarını engeller (yorumları artık görünmez); yorum ayrıca
  /// şikâyet edilir.
  static Future<void> block(GoalComment c) async {
    await _db.rpc('goal_comment_block', params: {'p_comment_id': c.id});
    NewsTalkService.forgetBlocks();
  }

  static Future<void> report(GoalComment c) =>
      _db.rpc('goal_comment_report', params: {'p_id': c.id});

  // --- izlenenler (cihazda) ------------------------------------------------

  static const _kSeen = 'week_goals_seen';
  static Set<String>? _seen;

  static Future<Set<String>> seen() async {
    if (_seen != null) return _seen!;
    try {
      final p = await SharedPreferences.getInstance();
      _seen = (p.getStringList(_kSeen) ?? const []).toSet();
    } catch (_) {
      _seen = <String>{};
    }
    return _seen!;
  }

  static Future<void> markSeen(String id) async {
    final s = await seen();
    if (!s.add(id)) return;
    changes.value++;
    try {
      final p = await SharedPreferences.getInstance();
      // Son 300 yeter (eski goller zaten listeden düşer).
      final list = s.toList();
      await p.setStringList(
        _kSeen,
        list.length > 300 ? list.sublist(list.length - 300) : list,
      );
    } catch (_) {}
  }
}
