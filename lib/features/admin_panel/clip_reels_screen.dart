import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../core/services/app_session.dart';
import '../../core/services/service_locator.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/utils/team_name.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/youtube_player_page.dart' show youtubePlayerOrigin;
import '../match/models/match.dart';
import '../match/moments/key_moment_service.dart';
import '../match/moments/key_moment_widgets.dart';
import '../match/services/match_highlight_service.dart';
import '../match/utils/minute_label.dart';
import '../match/widgets/match_highlights_section.dart';
import 'goal_clip_pending_screen.dart';
import 'key_moment_pending_screen.dart';

/// Gol / önemli an kesiti onayı, Reels gibi tam ekran (2026-12-31).
/// Video tam ekran oynar; yukarı kaydırınca (ya da ▼) sıradaki. Altta büyük
/// SİL / BELİRSİZ / ONAYLA; onaylananda ONAYI GERİ AL; köşede Düzenle (maçın
/// kesit sayfası). Karar verilince sıradaki kendiliğinden açılır.
enum ClipReelKind { goal, moment }

class ClipReelsScreen extends StatefulWidget {
  const ClipReelsScreen._({
    required this.kind,
    this.leagueId,
    this.match,
    this.homeName,
    this.awayName,
    this.startId,
  });

  final ClipReelKind kind;

  /// Turnuvanın onay bekleyen bütün kesitleri (Yönetim Paneli kısayolu).
  final String? leagueId;

  /// Tek maç: önce onay bekleyenler, sonra belirsiz ve yayındakiler.
  final MatchModel? match;
  final String? homeName;
  final String? awayName;

  /// Tek maçta açılışta gösterilecek kesit.
  final String? startId;

  static const _kUnsure = Color(0xFFA78BFA);
  static const _kGreen = Color(0xFF22C55E);

  static Future<void> openLeague(
    BuildContext context, {
    required String leagueId,
    required ClipReelKind kind,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(
        name: kind == ClipReelKind.goal ? 'GoalClipReels' : 'MomentReels',
      ),
      builder: (_) => ClipReelsScreen._(kind: kind, leagueId: leagueId),
    ),
  );

  static Future<void> openMatch(
    BuildContext context, {
    required MatchModel match,
    required String homeName,
    required String awayName,
    required ClipReelKind kind,
    String? startId,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(
        name: kind == ClipReelKind.goal ? 'GoalClipReels' : 'MomentReels',
      ),
      builder: (_) => ClipReelsScreen._(
        kind: kind,
        match: match,
        homeName: homeName,
        awayName: awayName,
        startId: startId,
      ),
    ),
  );

  @override
  State<ClipReelsScreen> createState() => _ClipReelsScreenState();
}

/// Bir maçın bilgileri (başlık, golü atanlar, skor sırası).
class _Ctx {
  _Ctx(this.match, this.home, this.away);

  final MatchModel match;
  final String home;
  final String away;
  Map<String, HighlightScorer> scorers = const {};
  Map<String, String> goalScores = const {};

  String get label =>
      '${shortTeamName(home)} ${match.homeScore}-${match.awayScore} '
      '${shortTeamName(away)}';

  String teamName(String? teamId) => teamId == match.homeTeamId
      ? shortTeamName(home)
      : teamId == match.awayTeamId
      ? shortTeamName(away)
      : '';
}

/// Sıradaki bir kesit; durum ekranda verilen karara göre yerinde güncellenir.
class _Reel {
  _Reel.goal(this.ctx, MatchHighlight h)
    : goal = h,
      moment = null,
      status = h.status,
      label = h.reviewLabel;

  _Reel.moment(this.ctx, KeyMoment m)
    : goal = null,
      moment = m,
      status = m.status,
      label = m.reviewLabel;

  final _Ctx ctx;
  MatchHighlight? goal;
  KeyMoment? moment;
  String status;
  String? label;

  String get id => goal?.id ?? moment!.id;
  bool get isGoal => goal != null;
  bool get pending => status == 'pending';
  bool get unsure => pending && label == 'unsure';
  bool get approved => status == 'approved';
  bool get rejected => status == 'rejected';

  String get videoId => goal?.videoId ?? moment!.videoId;
  int get start => goal?.startSec ?? moment!.startSec;
  int get end => goal?.endSec ?? moment!.endSec;

  /// Hazır MP4 (kesitin kendisi). Gol kesitinde MP4 onaydan sonra üretilir;
  /// düzeltme sonrası yeniden hazırlanırken eski MP4 yerine yayın aralığı.
  /// Eksik Golü Bul'un bulduğu golde onaydan önce inceleme MP4'ü (2026-12-31).
  String? get mp4 {
    final g = goal;
    if (g != null) {
      final regen = (g.clipError ?? '').startsWith('yeniden');
      if (g.isPending) return g.reviewClipUrl;
      return g.isApproved && !regen ? g.clipUrl : null;
    }
    final m = moment!;
    return m.regenerating ? null : m.clipUrl;
  }

  String get title {
    final g = goal;
    if (g != null) {
      final s = ctx.scorers[g.id];
      return [
        if (g.minute != null) minuteLabel(g.minute, g.addedMinute),
        'Gol',
        if (s != null) s.name,
      ].join(' · ');
    }
    final m = moment!;
    return [
      if (m.minute != null) minuteLabel(m.minute, m.addedMinute),
      m.typeLabel,
      if (m.playerName != null) m.playerName!,
    ].join(' · ');
  }

  String get subtitle {
    final g = goal;
    if (g != null) {
      final team = ctx.teamName(g.teamId);
      final score = g.matchEventId == null
          ? null
          : ctx.goalScores[g.matchEventId];
      return [
        if (team.isNotEmpty) team,
        if (score != null) 'skor $score',
        if (ctx.scorers[g.id] == null) 'golü atan seçilmedi',
      ].join(' · ');
    }
    final m = moment!;
    final team = ctx.teamName(m.teamId);
    return [
      if (team.isNotEmpty) team,
      if (m.aiScore != null) 'model %${m.aiScore}',
    ].join(' · ');
  }
}

class _ClipReelsScreenState extends State<ClipReelsScreen>
    with WidgetsBindingObserver {
  final _page = PageController();
  List<_Reel> _reels = const [];
  bool _loading = true;
  String? _error;
  int _index = 0;
  bool _busy = false;

  /// Düzenle sayfası açıkken / uygulama arka plandayken video durur.
  bool _away = false;

  bool get _goal => widget.kind == ClipReelKind.goal;

  /// Admin: Belirsiz gol kesitleri de sırada (maç özeti onları da bekler).
  bool _admin = false;
  bool get _adminUnsure => _goal && _admin;

  /// Karar sırasındaki kesit: onay bekleyen; admin için gol Belirsizleri de.
  bool _open(_Reel r) => r.pending && (!r.unsure || _adminUnsure);
  String get _noun => _goal ? 'gol kesiti' : 'önemli an';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _admin = AppSession.of(context).value.isAdmin;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _page.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away != _away && mounted) setState(() => _away = away);
  }

  Future<void> _load() async {
    try {
      final ctxs = <_Ctx>[];
      final m = widget.match;
      if (m != null) {
        ctxs.add(_Ctx(m, widget.homeName ?? '', widget.awayName ?? ''));
      } else {
        final rows = await Supabase.instance.client.rpc(
          _goal ? 'goal_clips_pending' : 'key_moments_pending',
          params: {'p_league': widget.leagueId},
        );
        int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
        for (final e in (rows as List? ?? const [])) {
          final r = Map<String, dynamic>.from(e as Map);
          if (n(r['pending']) == 0 && !(_adminUnsure && n(r['unsure']) > 0)) {
            continue;
          }
          final match = await ServiceLocator.matchService
              .watchMatch('${r['match_id']}')
              .first;
          ctxs.add(_Ctx(match, '${r['home'] ?? ''}', '${r['away'] ?? ''}'));
        }
      }
      final reels = <_Reel>[];
      for (final c in ctxs) {
        reels.addAll(
          await _reelsOf(
            c,
            all: widget.match != null,
            unsure: widget.match != null || _adminUnsure,
          ),
        );
      }
      if (!mounted) return;
      var start = 0;
      if (widget.startId != null) {
        final i = reels.indexWhere((r) => r.id == widget.startId);
        if (i >= 0) start = i;
      }
      setState(() {
        _reels = reels;
        _index = start;
        _loading = false;
        _error = null;
      });
      if (start > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_page.hasClients) _page.jumpToPage(start);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = friendlyErrorText(e);
        });
      }
    }
  }

  /// Maçın kesitleri: önce onay bekleyenler (videodaki sırayla); [unsure]
  /// ise ardından Belirsizler; [all] ise en sonda yayındakiler (onayı geri
  /// almak için).
  Future<List<_Reel>> _reelsOf(
    _Ctx c, {
    required bool all,
    required bool unsure,
  }) async {
    if (_goal) {
      final items = await MatchHighlightService.fetch(c.match.id);
      await _loadGoalInfo(c, items);
      return [
        for (final h in items)
          if (h.isPending && !h.isUnsure) _Reel.goal(c, h),
        if (unsure)
          for (final h in items)
            if (h.isUnsure) _Reel.goal(c, h),
        if (all)
          for (final h in items)
            if (h.isApproved) _Reel.goal(c, h),
      ];
    }
    final items = await KeyMomentService.fetch(c.match.id, force: true);
    final pending = [
      for (final m in items)
        if (m.isPending && !m.isUnsure) m,
    ]..sort((a, b) => a.startSec.compareTo(b.startSec));
    return [
      for (final m in pending) _Reel.moment(c, m),
      if (unsure)
        for (final m in items)
          if (m.isPending && m.isUnsure) _Reel.moment(c, m),
      if (all)
        for (final m in items)
          if (m.isApproved) _Reel.moment(c, m),
    ];
  }

  Future<void> _loadGoalInfo(_Ctx c, List<MatchHighlight> items) async {
    final m = c.match;
    try {
      c.scorers = await MatchHighlightService.scorers(
        matchId: m.id,
        seasonId: m.seasonId,
        homeTeamId: m.homeTeamId,
        awayTeamId: m.awayTeamId,
        items: items,
      );
    } catch (_) {}
    try {
      c.goalScores = await MatchHighlightService.goalScores(
        matchId: m.id,
        homeTeamId: m.homeTeamId,
        awayTeamId: m.awayTeamId,
      );
    } catch (_) {}
  }

  _Reel? get _current =>
      _index >= 0 && _index < _reels.length ? _reels[_index] : null;

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _go(int i) {
    if (!_page.hasClients) return;
    _page.animateToPage(
      i,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// Karardan sonra: sıradaki kararsız kesit (yoksa bitti sayfası).
  void _advance() {
    final next = _reels.indexWhere(_open, _index + 1);
    if (next >= 0) {
      _go(next);
      return;
    }
    final earlier = _reels.indexWhere(_open);
    if (earlier >= 0 && earlier != _index) {
      _snack('Atlanan kesit var; ona dönüldü.');
      _go(earlier);
      return;
    }
    _go(_reels.length);
  }

  /// Servisteki son hâli (düzenleme / onay sonrası).
  void _sync(_Reel r) {
    if (r.isGoal) {
      final h = MatchHighlightService.cached(
        r.ctx.match.id,
      )?.where((x) => x.id == r.id).firstOrNull;
      if (h != null) {
        r.goal = h;
        r.status = h.status;
        r.label = h.reviewLabel;
      }
    } else {
      final m = KeyMomentService.cached(
        r.ctx.match.id,
      )?.where((x) => x.id == r.id).firstOrNull;
      if (m != null) {
        r.moment = m;
        r.status = m.status;
        r.label = m.reviewLabel;
      }
    }
  }

  Future<void> _act(
    _Reel r,
    Future<void> Function() action, {
    required String status,
    String? label,
    bool advance = true,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      r.status = status;
      r.label = label;
      _sync(r);
      if (!mounted) return;
      setState(() => _busy = false);
      if (advance) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (mounted) _advance();
      }
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _snack(friendlyErrorText(e));
    }
  }

  Future<void> _approve(_Reel r) async {
    if (r.isGoal) {
      final h = r.goal!;
      if (r.ctx.scorers[h.id] == null) {
        final ok = await showAdminDecisionDialog(
          context: context,
          title: 'Golü Atan Seçilmedi',
          message:
              'Atan oyuncu seçilmeden onaylanırsa videoda oyuncu yerine takım '
              'adı yazar. Önce Düzenle ile golü atanı seçmeniz önerilir.',
          confirmLabel: 'YİNE DE ONAYLA',
          cancelLabel: 'VAZGEÇ',
          destructive: false,
          icon: Icons.warning_amber_rounded,
        );
        if (ok != true) return;
      }
      await _act(
        r,
        () => MatchHighlightService.update(h, status: 'approved'),
        status: 'approved',
      );
    } else {
      await _act(
        r,
        () => KeyMomentService.approve(r.moment!),
        status: 'approved',
      );
    }
  }

  Future<void> _unsure(_Reel r) => _act(
    r,
    () => r.isGoal
        ? MatchHighlightService.unsure(r.goal!)
        : KeyMomentService.unsure(r.moment!),
    status: 'pending',
    label: 'unsure',
  );

  Future<void> _reject(_Reel r) async {
    final wasApproved = r.approved;
    if (r.isGoal) {
      final ok = await showAdminConfirmDialog(
        context: context,
        title: wasApproved ? 'Yayından Kaldır' : 'Kesiti Sil',
        message: wasApproved
            ? 'Bu gol videosu yayından kalkar.'
            : 'Bu kesit listeden silinir.',
        confirmLabel: wasApproved ? 'KALDIR' : 'SİL',
        cancelLabel: 'VAZGEÇ',
      );
      if (!ok) return;
      await _act(
        r,
        () => MatchHighlightService.update(r.goal!, status: 'rejected'),
        status: 'rejected',
        advance: !wasApproved,
      );
      return;
    }
    final res = await showMomentRejectDialog(context, r.moment!);
    if (res == null) return;
    await _act(
      r,
      () => KeyMomentService.reject(r.moment!, reason: res.$1, note: res.$2),
      status: 'rejected',
      advance: !wasApproved,
    );
  }

  /// Onayı / silmeyi geri al: kesit yeniden onay bekler.
  Future<void> _undo(_Reel r) => _act(
    r,
    () => r.isGoal
        ? MatchHighlightService.update(r.goal!, status: 'pending')
        : KeyMomentService.unapprove(r.moment!),
    status: 'pending',
    advance: false,
  );

  /// Düzenle: maçın kesit sayfası (süre, golü atan, tür, oyuncu).
  Future<void> _edit(_Reel r) async {
    setState(() => _away = true);
    final c = r.ctx;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => r.isGoal
            ? MatchHighlightReviewPage(
                match: c.match,
                homeName: c.home,
                awayName: c.away,
              )
            : KeyMomentReviewPage(
                match: c.match,
                homeName: c.home,
                awayName: c.away,
              ),
      ),
    );
    if (!mounted) return;
    try {
      if (r.isGoal) {
        final items = await MatchHighlightService.fetch(c.match.id);
        await _loadGoalInfo(c, items);
      } else {
        await KeyMomentService.fetch(c.match.id, force: true);
      }
    } catch (_) {}
    for (final x in _reels) {
      if (x.ctx == c && !x.rejected) _sync(x);
    }
    if (mounted) setState(() => _away = false);
  }

  Future<void> _openList() async {
    final id = widget.leagueId ?? widget.match?.leagueId;
    if (id == null) return;
    setState(() => _away = true);
    if (_goal) {
      await GoalClipPendingScreen.open(context, id);
    } else {
      await KeyMomentPendingScreen.open(context, id);
    }
    if (mounted) setState(() => _away = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = _current;
    final title = _goal ? 'Gol Onayı' : 'An Onayı';
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(title, r),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? _message(_error!, retry: true)
                  : PageView.builder(
                      controller: _page,
                      scrollDirection: Axis.vertical,
                      itemCount: _reels.length + 1,
                      onPageChanged: (i) => setState(() => _index = i),
                      itemBuilder: (_, i) => i == _reels.length
                          ? _donePage()
                          : _ReelVideo(
                              key: ValueKey(
                                '${_reels[i].id}_${_reels[i].start}_'
                                '${_reels[i].end}_${_reels[i].mp4}',
                              ),
                              reel: _reels[i],
                              active: i == _index && !_away,
                            ),
                    ),
            ),
            if (r != null && !_loading) _infoAndActions(r),
          ],
        ),
      ),
    );
  }

  Widget _topBar(String title, _Reel? r) {
    final n = _reels.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Kapat',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            iconSize: 28,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r == null || n == 0 ? title : '$title · ${_index + 1} / $n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (r != null)
                  Text(
                    r.ctx.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
              ],
            ),
          ),
          if (n > 1) ...[
            IconButton(
              tooltip: 'Önceki',
              onPressed: _index > 0 ? () => _go(_index - 1) : null,
              icon: const Icon(Icons.keyboard_arrow_up_rounded),
              color: Colors.white,
              disabledColor: Colors.white24,
            ),
            IconButton(
              tooltip: 'Sonraki',
              onPressed: _index < n ? () => _go(_index + 1) : null,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              color: Colors.white,
              disabledColor: Colors.white24,
            ),
          ],
          if (r != null)
            TextButton.icon(
              onPressed: _busy ? null : () => _edit(r),
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text(
                'Düzenle',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 15),
          ),
          if (retry) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                setState(() => _loading = true);
                _load();
              },
              child: const Text('Tekrar Dene'),
            ),
          ],
        ],
      ),
    ),
  );

  /// Son sayfa: özet + kapat.
  Widget _donePage() {
    final ok = _reels.where((r) => r.approved).length;
    final del = _reels.where((r) => r.rejected).length;
    final uns = _reels.where((r) => r.unsure).length;
    final left = _reels.where(_open).length;
    final lines = _reels.isEmpty
        ? 'Onay bekleyen $_noun yok.'
        : [
            if (left > 0) '$left kararsız kesit var (yukarı kaydırın).',
            if (left == 0) 'Hepsine baktınız.',
            [
              if (ok > 0) '$ok onaylı',
              if (del > 0) '$del silindi',
              if (uns > 0) '$uns belirsiz',
            ].join(' · '),
          ].where((s) => s.isNotEmpty).join('\n');
    Widget big(String label, VoidCallback onTap, {bool primary = false}) =>
        SizedBox(
          width: double.infinity,
          height: 56,
          child: primary
              ? FilledButton(
                  onPressed: onTap,
                  style: FilledButton.styleFrom(
                    backgroundColor: kAdminAccent,
                    foregroundColor: kAdminOnAccent,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                )
              : OutlinedButton(
                  onPressed: onTap,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
        );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                left == 0
                    ? Icons.check_circle_rounded
                    : Icons.pending_actions_rounded,
                color: left == 0 ? ClipReelsScreen._kGreen : kAdminAmber,
                size: 64,
              ),
              const SizedBox(height: 16),
              Text(
                lines,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 28),
              big('Kapat', () => Navigator.of(context).pop(), primary: true),
              if (widget.match == null) ...[
                const SizedBox(height: 12),
                big('Maç Listesi', _openList),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoAndActions(_Reel r) {
    final (chip, chipColor) = r.rejected
        ? ('Silindi', kAdminDanger)
        : r.approved
        ? ('Onaylandı', ClipReelsScreen._kGreen)
        : r.unsure
        ? ('Belirsiz', ClipReelsScreen._kUnsure)
        : ('Onay Bekliyor', kAdminAmber);
    final regen = !r.isGoal && r.moment!.regenerating;
    final more = _reels.length > 1 && _index < _reels.length - 1;

    Widget button(
      String label,
      IconData icon,
      Color color,
      VoidCallback? onTap, {
      bool filled = false,
    }) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: SizedBox(
          height: 66,
          child: filled
              ? FilledButton(
                  onPressed: _busy ? null : onTap,
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _buttonLabel(label, icon),
                )
              : OutlinedButton(
                  onPressed: _busy ? null : onTap,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color,
                    side: BorderSide(color: color.withValues(alpha: 0.7)),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _buttonLabel(label, icon),
                ),
        ),
      ),
    );

    final List<Widget> buttons;
    if (r.rejected) {
      buttons = [
        button(
          'SİLMEYİ GERİ AL',
          Icons.undo_rounded,
          kAdminAmber,
          () => _undo(r),
        ),
      ];
    } else if (r.approved) {
      buttons = [
        button(
          'YAYINDAN KALDIR',
          Icons.delete_outline_rounded,
          kAdminDanger,
          () => _reject(r),
        ),
        button(
          'ONAYI GERİ AL',
          Icons.undo_rounded,
          kAdminAmber,
          () => _undo(r),
        ),
      ];
    } else {
      buttons = [
        button(
          'SİL',
          Icons.delete_outline_rounded,
          kAdminDanger,
          () => _reject(r),
        ),
        if (!r.unsure)
          button(
            'BELİRSİZ',
            Icons.help_outline_rounded,
            ClipReelsScreen._kUnsure,
            () => _unsure(r),
          ),
        button(
          'ONAYLA',
          Icons.check_rounded,
          ClipReelsScreen._kGreen,
          regen ? null : () => _approve(r),
          filled: true,
        ),
      ];
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      r.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: chipColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      chip,
                      style: TextStyle(
                        color: chipColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (r.subtitle.isNotEmpty || regen)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    regen ? 'Video yeniden hazırlanıyor' : r.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: regen ? kAdminAmber : kAdminMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(children: buttons),
              SizedBox(
                height: 26,
                child: Center(
                  child: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : more
                      ? const Text(
                          'Sıradaki için yukarı kaydırın',
                          style: TextStyle(color: kAdminMuted, fontSize: 12),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buttonLabel(String label, IconData icon) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, size: 24),
      const SizedBox(height: 3),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
        ),
      ),
    ],
  );
}

/// Sayfadaki video: etkin sayfada oynar (hazır MP4 ya da yayından aralık,
/// döngüde); diğer sayfalarda yalnız kapak. Videoya dokunmak baştan oynatır.
class _ReelVideo extends StatelessWidget {
  const _ReelVideo({super.key, required this.reel, required this.active});

  final _Reel reel;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final mp4 = reel.mp4;
    final direct = reel.videoId.startsWith('http');
    final Widget player = !active
        ? _cover()
        : mp4 != null
        ? _Mp4Reel(url: mp4)
        : direct
        ? _Mp4Reel(url: reel.videoId, start: reel.start, end: reel.end)
        : _YoutubeReel(videoId: reel.videoId, start: reel.start, end: reel.end);
    return Center(
      child: AspectRatio(aspectRatio: 16 / 9, child: player),
    );
  }

  Widget _cover() => Container(
    color: const Color(0xFF0B1220),
    alignment: Alignment.center,
    child: const Icon(
      Icons.play_circle_outline_rounded,
      color: Colors.white38,
      size: 64,
    ),
  );
}

/// MP4 (kesitin kendisi ya da [start]-[end] aralığı), döngüde.
class _Mp4Reel extends StatefulWidget {
  const _Mp4Reel({required this.url, this.start = 0, this.end = 0});

  final String url;
  final int start;
  final int end;

  @override
  State<_Mp4Reel> createState() => _Mp4ReelState();
}

class _Mp4ReelState extends State<_Mp4Reel> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(
    Uri.parse(widget.url),
  );
  bool _ready = false;
  bool _failed = false;
  bool get _ranged => widget.end > widget.start;

  @override
  void initState() {
    super.initState();
    _c.setLooping(!_ranged);
    _c.addListener(_tick);
    _c
        .initialize()
        .then((_) async {
          if (!mounted) return;
          if (_ranged) {
            await _c.seekTo(Duration(seconds: widget.start));
          }
          await _c.play();
          if (mounted) setState(() => _ready = true);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  void _tick() {
    if (!_ranged || !_c.value.isInitialized) return;
    if (_c.value.position >= Duration(seconds: widget.end)) {
      _c.seekTo(Duration(seconds: widget.start));
    }
  }

  void _replay() {
    _c.seekTo(Duration(seconds: _ranged ? widget.start : 0));
    _c.play();
  }

  @override
  void dispose() {
    _c.removeListener(_tick);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(
        child: Text(
          'Video açılamadı.',
          style: TextStyle(color: Colors.white70),
        ),
      );
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }
    return GestureDetector(
      onTap: _replay,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: _c.value.size.width,
          height: _c.value.size.height,
          child: VideoPlayer(_c),
        ),
      ),
    );
  }
}

/// Yayından kesit aralığı (gol kesitinin MP4'ü onaydan sonra üretilir).
/// Üstteki saydam katman dokunuşları alır: sayfa kaydırma videonun üstünde
/// de çalışır, dokununca baştan oynar.
class _YoutubeReel extends StatefulWidget {
  const _YoutubeReel({
    required this.videoId,
    required this.start,
    required this.end,
  });

  final String videoId;
  final int start;
  final int end;

  @override
  State<_YoutubeReel> createState() => _YoutubeReelState();
}

class _YoutubeReelState extends State<_YoutubeReel> {
  late final YoutubePlayerController _c = YoutubePlayerController.fromVideoId(
    videoId: widget.videoId,
    autoPlay: true,
    startSeconds: widget.start.toDouble(),
    endSeconds: widget.end.toDouble(),
    params: const YoutubePlayerParams(
      showControls: false,
      showFullscreenButton: false,
      strictRelatedVideos: true,
      origin: youtubePlayerOrigin,
    ),
  );
  StreamSubscription<YoutubeVideoState>? _pos;
  StreamSubscription<YoutubePlayerValue>? _state;
  bool _rewinding = false;

  @override
  void initState() {
    super.initState();
    _pos = _c.videoStateStream.listen((v) {
      final ms = v.position.inMilliseconds;
      if (_rewinding && ms < widget.end * 1000 - 1000) _rewinding = false;
      if (!_rewinding && ms >= widget.end * 1000 - 150) _replay();
    });
    _state = _c.stream.listen((v) {
      if (!_rewinding && v.playerState == PlayerState.ended) _replay();
    });
  }

  void _replay() {
    _rewinding = true;
    _c.seekTo(seconds: widget.start.toDouble(), allowSeekAhead: true);
    _c.playVideo();
  }

  @override
  void dispose() {
    _pos?.cancel();
    _state?.cancel();
    _c.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        YoutubePlayer(controller: _c, aspectRatio: 16 / 9),
        // Web'de çerçeve dokunuşları kendisi alır; telefonda bu katman.
        if (!kIsWeb)
          GestureDetector(behavior: HitTestBehavior.opaque, onTap: _replay),
      ],
    );
  }
}
