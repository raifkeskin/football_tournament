import '../../admin_panel/clip_reels_screen.dart';
import 'package:flutter/foundation.dart';

import '../../../core/utils/friendly_error.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/minute_label.dart';

import '../../../core/widgets/match_event_icons.dart';

import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../../core/utils/team_name.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/youtube_player_page.dart';
import '../models/match.dart';
import '../services/match_highlight_service.dart';
import 'stream_moment_picker.dart';
import '../utils/season_match_settings.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/utils/realtime_signal.dart';
import '../../../core/utils/resilient_stream.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/app_style.dart';

/// Videodaki an girişi: alan hep "dakika:saniye" (00:00) düzenindedir.
/// Yazılan rakam imlecin önündeki haneye yazılır (05:28'de baştan
/// yazarken 0 → 7 → 1 → 5 = 07:15); silinen hane 0'a döner, alan boşalmaz.
class _ClockInputFormatter extends TextInputFormatter {
  static const _slots = [0, 1, 3, 4];

  static int _offsetAfter(int k) => k == 0 ? 0 : _slots[k - 1] + 1;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var old = oldValue.text;
    if (!RegExp(r'^\d\d:\d\d$').hasMatch(old)) old = '00:00';
    final chars = old.split('');
    // İmlecin önündeki dolu hane sayısı.
    final cursor = oldValue.selection.isValid
        ? oldValue.selection.baseOffset.clamp(0, 5)
        : 5;
    var k = _slots.where((p) => p < cursor).length;
    final added = newValue.text.length - oldValue.text.length;
    final newDigits = newValue.text.replaceAll(RegExp(r'\D'), '');

    if (newValue.text.isEmpty || !oldValue.selection.isCollapsed && added < 0) {
      // Tümü seçilip silindi: sıfırlanır.
      return const TextEditingValue(
        text: '00:00',
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    if (added > 1) {
      // Yapıştırma: son dört rakam.
      final d = newDigits.padLeft(4, '0');
      final t = d.substring(d.length - 4);
      final text = '${t.substring(0, 2)}:${t.substring(2)}';
      return TextEditingValue(
        text: text,
        selection: const TextSelection.collapsed(offset: 5),
      );
    }
    if (added > 0) {
      final at = newValue.selection.baseOffset - 1;
      final ch = at >= 0 && at < newValue.text.length ? newValue.text[at] : '';
      if (RegExp(r'\d').hasMatch(ch)) {
        // Alan doluyken yazmaya başlanırsa baştan yazılır.
        if (k >= 4) {
          chars.setAll(0, '00:00'.split(''));
          k = 0;
        }
        chars[_slots[k]] = ch;
        k++;
      }
    } else if (added < 0 && k > 0) {
      k--;
      chars[_slots[k]] = '0';
    }
    return TextEditingValue(
      text: chars.join(),
      selection: TextSelection.collapsed(offset: _offsetAfter(k)),
    );
  }
}

/// Saniye → "dakika:saniye" (dakika 59'u geçebilir: 65:28; en çok 99:59).
String _mmss(int sec) {
  final s = sec < 0 ? 0 : (sec > 5999 ? 5999 : sec);
  return '${(s ~/ 60).toString().padLeft(2, '0')}:'
      '${(s % 60).toString().padLeft(2, '0')}';
}

/// "05:28", "1:05:28" ya da "328" → saniye; okunamazsa null.
int? _parseClock(String v) {
  final parts = v.trim().replaceAll('.', ':').split(':');
  if (parts.isEmpty || parts.length > 3) return null;
  final n = parts.map(int.tryParse).toList();
  if (n.any((x) => x == null || x < 0)) return null;
  if (n.length > 1 && n.skip(1).any((x) => x! > 59)) return null;
  return n.fold<int>(0, (a, x) => a * 60 + x!);
}

String _clock(int sec) {
  final h = sec ~/ 3600;
  final m = (sec % 3600) ~/ 60;
  final s = sec % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

String _teamLabel(
  MatchHighlight h,
  MatchModel match,
  String homeName,
  String awayName,
) {
  if (h.teamId == match.homeTeamId) return shortTeamName(homeName);
  if (h.teamId == match.awayTeamId) return shortTeamName(awayName);
  return '';
}

String _clipTitle(
  MatchHighlight h,
  MatchModel match,
  String homeName,
  String awayName,
) {
  final team = _teamLabel(h, match, homeName, awayName);
  final min = h.minute != null
      ? '${minuteLabel(h.minute, h.addedMinute)} '
      : '';
  return '${min}Gol${team.isEmpty ? '' : ' · $team'}';
}

/// Medya > Gol Videoları: yetkililer için YZ gol kesitleri girişi, onaylı
/// gol kesitleri (herkes) ve altta [trailing] (ör. video linkleri).
class MatchHighlightsStrip extends StatefulWidget {
  const MatchHighlightsStrip({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
    required this.canReview,
    this.hasStream = false,
    this.trailing = const [],
  });

  /// Kesitlerin altında gösterilecek diğer videolar.
  final List<Widget> trailing;

  final MatchModel match;
  final String homeName;
  final String awayName;

  /// Admin, kurucu başkan, bölge sorumlusu (RLS ayrıca owns_match ile süzer).
  final bool canReview;

  /// Maçın yayın linki var mı; yoksa "Gol Kesitleri" (YZ) kartı gizlenir.
  final bool hasStream;

  @override
  State<MatchHighlightsStrip> createState() => _MatchHighlightsStripState();
}

class _MatchHighlightsStripState extends State<MatchHighlightsStrip> {
  late List<MatchHighlight> _items =
      MatchHighlightService.cached(widget.match.id) ?? const [];
  late Map<String, HighlightScorer> _scorers =
      MatchHighlightService.cachedScorers(widget.match.id) ?? const {};

  /// Sezonda gol dakikası tutulmuyorsa (halısaha) YZ tüm videoyu tarar
  /// (pahalı): analiz/inceleme yalnız admin'e görünür. Onaylı kesitler
  /// herkese görünmeye devam eder.
  late bool? _tracksMinutes = SeasonMatchSettings.cached(
    widget.match.seasonId,
  )?.tracksGoalMinutes;

  /// Yeni biten maçta kesitler (otomatik analiz) maç detayı açıkken gelir:
  /// `match:<id>` Broadcast konusundan dinlenir. Eski maçlarda kanal açılmaz.
  StreamSubscription<RowChange>? _live;
  Timer? _liveDebounce;

  /// Otomatik tarama bekliyor / sürüyor ('pending' / 'running').
  String? _autoStatus;

  bool get _awaitsClips {
    final m = widget.match;
    if (m.status != MatchStatus.finished &&
        m.status != MatchStatus.live &&
        m.status != MatchStatus.halftime) {
      return false;
    }
    final at = m.updatedAt ?? DateTime.tryParse((m.matchDate ?? '').trim());
    return at == null ||
        DateTime.now().difference(at.toLocal()) < const Duration(hours: 14);
  }

  void _listenLive() {
    if (!_awaitsClips) return;
    _live =
        resilientStream(
          () => realtimeRowChanges(
            Supabase.instance.client,
            table: 'match_highlights',
            column: 'match_id',
            value: widget.match.id,
          ),
        ).listen((_) {
          // Kesitler toplu eklenir: tek okuma, izleyicilere yayılarak.
          _liveDebounce?.cancel();
          _liveDebounce = Timer(
            Duration(milliseconds: 800 + DateTime.now().microsecond % 2500),
            _load,
          );
        }, onError: (_) {});
  }

  @override
  void initState() {
    super.initState();
    MatchHighlightService.changes.addListener(_onChanged);
    _load();
    _listenLive();
    if (_tracksMinutes == null) {
      SeasonMatchSettings.of(widget.match.seasonId).then((s) {
        if (mounted) setState(() => _tracksMinutes = s.tracksGoalMinutes);
      });
    }
  }

  @override
  void dispose() {
    MatchHighlightService.changes.removeListener(_onChanged);
    _liveDebounce?.cancel();
    _live?.cancel();
    super.dispose();
  }

  void _onChanged() {
    final c = MatchHighlightService.cached(widget.match.id);
    if (c != null && mounted) {
      setState(() => _items = c);
      _loadScorers();
    }
  }

  Future<void> _load() async {
    try {
      final list = await MatchHighlightService.fetch(widget.match.id);
      if (mounted) setState(() => _items = list);
      if (_awaitsClips && widget.match.status == MatchStatus.finished) {
        final st = await MatchHighlightService.autoStatus(widget.match.id);
        if (mounted && st != _autoStatus) setState(() => _autoStatus = st);
      }
      await _loadScorers();
    } catch (_) {
      // Kesitler yüklenemezse Medya sekmesi yine çalışır.
    }
  }

  Future<void> _loadScorers() async {
    final m = widget.match;
    try {
      final map = await MatchHighlightService.scorers(
        matchId: m.id,
        seasonId: m.seasonId,
        homeTeamId: m.homeTeamId,
        awayTeamId: m.awayTeamId,
        items: [
          for (final h in _items)
            if (h.isApproved) h,
        ],
      );
      if (mounted) setState(() => _scorers = map);
    } catch (_) {
      // Golü atan okunamazsa kart dakika + takımla görünür.
    }
  }

  /// Gol videosu durumu: dönen ikon yalnız tarama sürerken.
  Widget _statusCard(String status) {
    final failed = status == 'failed';
    final retry = status == 'retry';
    final busy = !failed && !retry;
    final color = busy
        ? const Color(0xFF10B981)
        : failed
        ? const Color(0xFFF87171)
        : const Color(0xFFFBBF24);
    final (title, body) = switch (status) {
      'running' => (
        'Maç taranıyor',
        'Maç özeti gol videoları hazırlanıyor; hazır olunca burada görünür.',
      ),
      'retry' => (
        'Tarama tamamlanamadı',
        'Gol videoları şu an hazırlanamadı; tarama bir süre sonra '
            'kendiliğinden yeniden denenecek.',
      ),
      'failed' => (
        'Gol Özet taraması hata aldı',
        'Admin ile iletişime geçiniz.',
      ),
      _ => (
        'Tarama sırada',
        'Yayın kaydı hazır olunca maç taranacak; gol videoları burada '
            'görünecek.',
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: status == 'running'
                ? CircularProgressIndicator(strokeWidth: 2, color: color)
                : Icon(
                    failed
                        ? Icons.error_outline_rounded
                        : retry
                        ? Icons.schedule_rounded
                        : Icons.hourglass_empty_rounded,
                    size: 18,
                    color: color,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
                if (failed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: _reported ? null : _reportProblem,
                      icon: Icon(
                        _reported
                            ? Icons.check_circle_outline_rounded
                            : Icons.campaign_outlined,
                        size: 18,
                      ),
                      label: Text(_reported ? 'Bildirildi' : "Admin'e Bildir"),
                      style: TextButton.styleFrom(
                        foregroundColor: color,
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _reported = false;

  /// Hatayı adminlere Telegram'dan maç bilgisiyle iletir.
  Future<void> _reportProblem() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r =
          (await Supabase.instance.client.rpc(
                    'report_highlight_problem',
                    params: {'p_match_id': widget.match.id},
                  ) ??
                  '')
              .toString();
      if (!mounted) return;
      if (r == 'ok' || r == 'already') {
        setState(() => _reported = true);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              r == 'ok'
                  ? 'Admine bildirildi. Teşekkürler.'
                  : 'Bu maç için zaten bildirdin.',
            ),
          ),
        );
      } else if (r == 'login') {
        messenger.showSnackBar(
          const SnackBar(content: Text('Bildirmek için giriş yapmalısın.')),
        );
      } else {
        messenger.showSnackBar(
          const SnackBar(content: Text('Bildirilemedi. Tekrar dene.')),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Bağlantı hatası. Tekrar dene.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final approved = [
      for (final h in _items)
        if (h.isApproved && h.kind == 'goal') h,
    ];
    final pending = _items.where((h) => h.isPending).length;
    final canRun = _tracksMinutes == false
        ? AppSession.of(context).value.isAdmin
        : widget.canReview;
    final aiClips =
        SeasonMatchSettings.cached(widget.match.seasonId)?.aiClips ?? true;
    final showReview =
        canRun &&
        aiClips &&
        widget.hasStream &&
        (widget.match.status == MatchStatus.finished ||
            // Canlı maçta bulunan gol videosu da buradan onaylanır
            // (2026-12-27).
            (pending > 0 &&
                (widget.match.status == MatchStatus.live ||
                    widget.match.status == MatchStatus.halftime)));
    final preparing = _autoStatus != null && approved.isEmpty;
    if (approved.isEmpty &&
        !showReview &&
        !preparing &&
        widget.trailing.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: Text(
            'Henüz gol videosu yok.',
            style: TextStyle(color: Colors.white60),
          ),
        ),
      );
    }

    final main = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preparing) ...[
            _statusCard(_autoStatus!),
            const SizedBox(height: 10),
          ],
          if (showReview) ...[
            Material(
              color: AppStyle.c(0xFF1E293B),
              borderRadius: AppStyle.r(14),
              child: InkWell(
                borderRadius: AppStyle.r(14),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MatchHighlightReviewPage(
                      match: widget.match,
                      homeName: widget.homeName,
                      awayName: widget.awayName,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: kAdminAmber,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Gol Kesitleri',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        pending > 0
                            ? '$pending onay bekliyor'
                            : 'Videodan golleri bul',
                        style: TextStyle(
                          color: pending > 0 ? kAdminAmber : kAdminMuted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white54,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          for (final h in approved)
            GoalClipRow(
              minute: h.minute != null
                  ? minuteLabel(h.minute, h.addedMinute)
                  : '',
              name:
                  _scorers[h.id]?.name ??
                  _teamLabel(h, widget.match, widget.homeName, widget.awayName),
              jersey: _scorers[h.id]?.jersey,
              home: h.teamId == widget.match.homeTeamId,
              onPlay: () => openYoutubeClip(
                context,
                videoId: h.videoId,
                startSec: h.startSec,
                endSec: h.endSec,
                clipUrl: h.clipUrl,
                storyUrl: h.storyUrl,
                title: _clipTitle(
                  h,
                  widget.match,
                  widget.homeName,
                  widget.awayName,
                ),
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [main, ...widget.trailing],
    );
  }
}

/// Herkesin gördüğü tek satırlık gol kesiti: takım rengi şeridi, dakika,
/// golü atan ve "izle" düğmesi.
class GoalClipRow extends StatelessWidget {
  const GoalClipRow({
    super.key,
    required this.minute,
    required this.name,
    required this.jersey,
    required this.home,
    required this.onPlay,
  });

  final String minute;
  final String name;
  final int? jersey;
  final bool home;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final stripe = home ? const Color(0xFFFBBF24) : const Color(0xFF3B82F6);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: AppStyle.r(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPlay,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: stripe, width: 3)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 34,
                  child: Text(
                    minute,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const BallIcon(),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (jersey != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    '#$jersey',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
                const SizedBox(width: 8),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Herkesin gördüğü gol kesiti kartı: dakika · Gol · takım, altında golü
/// atan (forma no + ad) ve açıklama; "İzle" kesiti oynatır.
class GoalClipCard extends StatelessWidget {
  const GoalClipCard({
    super.key,
    required this.title,
    required this.scorer,
    required this.description,
    required this.onPlay,
    this.highlighted = false,
    this.footer,
  });

  final String title;
  final HighlightScorer? scorer;
  final String? description;
  final VoidCallback onPlay;
  final bool highlighted;

  /// Yetkili ekranındaki ek düğmeler (düzenle, onayla…).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final desc = (description ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: AppStyle.r(16),
        border: Border.all(
          color: highlighted
              ? kAdminAccent
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BallIcon(),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: onPlay,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('İzle'),
              ),
            ],
          ),
          if (scorer != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (scorer!.jersey != null) ...[
                  Container(
                    constraints: const BoxConstraints(minWidth: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: AppStyle.r(6),
                    ),
                    child: Text(
                      '${scorer!.jersey}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    scorer!.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              desc,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
          ?footer,
        ],
      ),
    );
  }
}

/// Yetkilinin YZ kesitlerini izleyip düzeltip onayladığı ekran.
class MatchHighlightReviewPage extends StatefulWidget {
  const MatchHighlightReviewPage({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
  });

  final MatchModel match;
  final String homeName;
  final String awayName;

  @override
  State<MatchHighlightReviewPage> createState() =>
      _MatchHighlightReviewPageState();
}

class _MatchHighlightReviewPageState extends State<MatchHighlightReviewPage> {
  late List<MatchHighlight> _items =
      MatchHighlightService.cached(widget.match.id) ?? const [];
  MatchHighlightJob? _job;
  Map<String, HighlightScorer> _scorers = const {};
  Map<String, String> _goalScores = const {};
  List<HighlightGoal> _goals = const [];
  List<HighlightRosterPlayer>? _roster;
  bool _loading = true;
  String? _playingId;
  final Set<String> _busy = {};

  /// Kaydedilmemiş ±5 sn düzeltmeleri (kesit id → başlangıç, bitiş).
  /// "Kaydet" ile yayındaki kesite yazılır; önizleme taslak aralıkla oynar.
  final Map<String, (int, int)> _draft = {};

  /// Açılışta veri alınamadıysa yeniden deneme (bağlantı kopukluğu).
  Timer? _retry;

  /// Kendi [_refresh]'imizin artırdığı [changes] yeniden okuma tetiklemesin.
  bool _selfBump = false;

  /// Yalnız admin: kesit zamanları (bulundu, onay, MP4, yayın, deneme, hata).
  Map<String, _ClipTimes> _times = const {};

  String get _label =>
      '${shortTeamName(widget.homeName)} – ${shortTeamName(widget.awayName)}';

  @override
  void initState() {
    super.initState();
    MatchHighlightService.changes.addListener(_onServiceChanged);
    MatchHighlightService.offline.addListener(_onOffline);
    _refresh();
  }

  void _onServiceChanged() {
    if (!_selfBump) _refresh();
  }

  void _onOffline() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _retry?.cancel();
    MatchHighlightService.changes.removeListener(_onServiceChanged);
    MatchHighlightService.offline.removeListener(_onOffline);
    resetPlayerOrientation();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final results = await Future.wait([
        MatchHighlightService.fetch(widget.match.id),
        MatchHighlightService.job(widget.match.id),
        MatchHighlightService.goalScores(
          matchId: widget.match.id,
          homeTeamId: widget.match.homeTeamId,
          awayTeamId: widget.match.awayTeamId,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<MatchHighlight>;
        _job = results[1] as MatchHighlightJob?;
        _goalScores = results[2] as Map<String, String>;
        _loading = false;
      });
      _loadScorers();
      if (AppSession.of(context).value.isAdmin) _loadTimes();
      _retry?.cancel();
      MatchHighlightService.offline.value = false;
      _selfBump = true;
      MatchHighlightService.changes.value++;
      _selfBump = false;
      // İş sürüyorsa takip serviste (ekran kapansa da sürer, bitince
      // bildirir); bitince [changes] ile bu ekran da yenilenir.
      if (_job?.isRunning ?? false) {
        MatchHighlightService.watch(widget.match.id, label: _label);
      }
    } catch (_) {
      // Bağlantı koptu: ham hata yerine "yeniden deneniyor", sonra tekrar.
      if (!mounted) return;
      MatchHighlightService.offline.value = true;
      setState(() => _loading = false);
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 8), _refresh);
    }
  }

  Future<void> _loadTimes() async {
    try {
      final rows = await Supabase.instance.client.rpc(
        'admin_highlight_times',
        params: {'p_match_id': widget.match.id},
      );
      DateTime? t(Object? v) => DateTime.tryParse('${v ?? ''}')?.toLocal();
      final map = <String, _ClipTimes>{
        if (rows is List)
          for (final r in rows)
            if (r is Map)
              '${r['highlight_id']}': _ClipTimes(
                found: t(r['found_at']),
                approved: t(r['approved_at']),
                mp4: t(r['mp4_at']),
                released: t(r['released_at']),
                tries: (r['tries'] as num?)?.toInt() ?? 0,
                error: (r['error'] ?? '').toString().trim(),
              ),
      };
      if (mounted) setState(() => _times = map);
    } catch (_) {
      // Zaman satırı gizli kalır.
    }
  }

  /// "Bulundu 28.11 22:47 · Onay 22:50 · MP4 23:26 · Yayında 23:28";
  /// MP4 yoksa deneme / hata durumu.
  Widget _timesLine(_ClipTimes c) {
    String two(int v) => v.toString().padLeft(2, '0');
    DateTime? prev;
    String at(DateTime d) {
      final p = prev;
      final sameDay =
          p != null && p.year == d.year && p.month == d.month && p.day == d.day;
      prev = d;
      final hm = '${two(d.hour)}:${two(d.minute)}';
      return sameDay ? hm : '${two(d.day)}.${two(d.month)} $hm';
    }

    final parts = <String>[
      if (c.found != null) 'Bulundu ${at(c.found!)}',
      if (c.approved != null) 'Onay ${at(c.approved!)}',
      if (c.mp4 != null) 'MP4 ${at(c.mp4!)}',
      if (c.released != null) 'Yayında ${at(c.released!)}',
    ];
    final problem = c.mp4 != null
        ? null
        : c.error.isNotEmpty
        ? 'MP4 hazırlanamadı (${c.tries} deneme): ${c.error}'
        : c.tries > 0
        ? 'MP4 bekliyor (${c.tries} deneme)'
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.schedule_rounded, size: 13, color: kAdminMuted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  parts.isEmpty ? 'Zaman bilgisi yok' : parts.join(' · '),
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontSize: 11.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 18),
              child: Text(
                problem,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kAdminDanger,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _loadScorers() async {
    final m = widget.match;
    try {
      final map = await MatchHighlightService.scorers(
        matchId: m.id,
        seasonId: m.seasonId,
        homeTeamId: m.homeTeamId,
        awayTeamId: m.awayTeamId,
        items: _items,
      );
      if (mounted) setState(() => _scorers = map);
    } catch (_) {}
    try {
      final g = await MatchHighlightService.goalEvents(m.id);
      if (mounted) setState(() => _goals = g);
    } catch (_) {}
  }

  String _goalLabel(HighlightGoal g) {
    final team = g.teamId == widget.match.homeTeamId
        ? shortTeamName(widget.homeName)
        : shortTeamName(widget.awayName);
    final min = g.addedMinute > 0
        ? "${g.minute}+${g.addedMinute}'"
        : "${g.minute}'";
    final taken = _items.any(
      (x) => x.matchEventId == g.id && x.status != 'rejected',
    );
    return '${g.order}. gol · $min ${g.playerName.isEmpty ? '' : '${g.playerName} '}'
        '($team)${taken ? ' · kesiti var' : ''}';
  }

  /// Kesitin hangi gol kaydına ait olduğunu seçer (ör. yayın geç başladıysa
  /// ilk bulunan kesit maçın 3. golüdür).
  Future<void> _pickGoal(MatchHighlight h) async {
    if (_goals.isEmpty) {
      await _loadScorers();
    }
    if (!mounted) return;
    if (_goals.isEmpty) {
      _snack('Maç detayında gol kaydı yok.');
      return;
    }
    final picked = await showAdminOptionPicker<HighlightGoal>(
      context: context,
      title: 'Bu Kesit Hangi Gol?',
      items: _goals,
      selected: _goals.where((g) => g.id == h.matchEventId).firstOrNull,
      labelBuilder: _goalLabel,
      emptyText: 'Maç detayında gol kaydı yok.',
    );
    if (picked == null || !mounted) return;
    // Aynı gol başka bir kesite bağlıysa uyar (iki kesit aynı skoru gösterir).
    final other = _items
        .where(
          (x) =>
              x.id != h.id &&
              x.matchEventId == picked.id &&
              x.status != 'rejected',
        )
        .firstOrNull;
    if (other != null) {
      final go = await showAdminConfirmDialog(
        context: context,
        title: 'Bu Gol Başka Kesitte',
        message:
            '${_goalLabel(picked)} başka bir kesite de bağlı '
            '(${_clock(other.startSec)}). İkisi de aynı golü gösterecek. '
            'Yine de bağlansın mı?',
        confirmLabel: 'Yine De Bağla',
        destructive: false,
        icon: Icons.warning_amber_rounded,
        cancelLabel: 'Vazgeç',
      );
      if (!go || !mounted) return;
    }
    await _update(
      h,
      matchEventId: picked.id,
      minute: picked.minute,
      addedMinute: picked.addedMinute,
      // Kendi kalesine golde kesit golü kazanan takıma aittir.
      teamId: picked.ownGoal
          ? (picked.teamId == widget.match.homeTeamId
                ? widget.match.awayTeamId
                : widget.match.homeTeamId)
          : picked.teamId,
      playerId: picked.playerId,
      // Golü atan girilmemişse kesitteki eski ad kalmasın.
      clearPlayer: picked.playerId == null,
    );
    try {
      final scores = await MatchHighlightService.goalScores(
        matchId: widget.match.id,
        homeTeamId: widget.match.homeTeamId,
        awayTeamId: widget.match.awayTeamId,
      );
      if (mounted) setState(() => _goalScores = scores);
    } catch (_) {}
  }

  /// Admin: bulunamayan golü elle ekler (gol kaydı + videodaki gol anı).
  Future<void> _addGoal() async {
    if (_goals.isEmpty) await _loadScorers();
    if (!mounted) return;
    if (_goals.isEmpty) {
      _snack('Maç detayında gol kaydı yok.');
      return;
    }
    final free = [
      for (final g in _goals)
        if (!_items.any(
          (x) => x.matchEventId == g.id && x.status != 'rejected',
        ))
          g,
    ];
    final goal = await showAdminOptionPicker<HighlightGoal>(
      context: context,
      title: 'Hangi Gol?',
      items: free.isEmpty ? _goals : free,
      selected: null,
      labelBuilder: _goalLabel,
      emptyText: 'Maç detayında gol kaydı yok.',
    );
    if (goal == null || !mounted) return;
    final text = await showAdminTextInputDialog(
      context: context,
      title: 'Gol Anı',
      icon: Icons.sports_soccer_rounded,
      label: 'VİDEODAKİ GOL ANI',
      fieldIcon: Icons.schedule_rounded,
      initialValue: '',
      hint: 'dakika:saniye, örn. 37:12',
      subtitle:
          'Topun ağlara girdiği an. Kesit 12 sn önceden başlar, 20 sn sürer.',
      keyboardType: TextInputType.number,
      inputFormatters: [_ClockInputFormatter()],
      validator: (v) =>
          _parseClock(v) == null ? 'Saati 37:12 biçiminde yazın.' : null,
    );
    if (text == null || !mounted) return;
    final sec = _parseClock(text)!;
    final videoId =
        (_items.isNotEmpty ? _items.first.videoId : null) ??
        await MatchHighlightService.streamVideoId(widget.match.id);
    if (!mounted) return;
    if (videoId == null || videoId.isEmpty) {
      _snack('Maçın yayın linki yok.');
      return;
    }
    try {
      await MatchHighlightService.addManual(
        matchId: widget.match.id,
        videoId: videoId,
        goal: goal,
        homeTeamId: widget.match.homeTeamId,
        awayTeamId: widget.match.awayTeamId,
        goalSec: sec,
      );
      await _refresh();
      _snack('Gol eklendi; MP4 birkaç dakika içinde hazırlanır.');
    } catch (_) {
      _snack('Gol eklenemedi; bağlantıyı kontrol edin.');
    }
  }

  /// Golü atanı esameden (yoksa kadrodan) seçer; kesitin takımı biliniyorsa
  /// yalnız o takımın oyuncuları.
  Future<void> _pickScorer(MatchHighlight h) async {
    final m = widget.match;
    try {
      _roster ??= await MatchHighlightService.roster(
        matchId: m.id,
        seasonId: m.seasonId,
        teamIds: [m.homeTeamId, m.awayTeamId],
      );
    } catch (_) {
      _snack('Esame okunamadı; bağlantıyı kontrol edin.');
      return;
    }
    if (!mounted) return;
    final pool = [
      for (final p in _roster!)
        if (h.teamId == null || p.teamId == h.teamId) p,
    ];
    final picked = await showAdminOptionPicker<HighlightRosterPlayer>(
      context: context,
      title: 'Golü Atan',
      items: pool,
      selected: pool
          .where((p) => p.playerId == _scorers[h.id]?.playerId)
          .firstOrNull,
      labelBuilder: (p) => p.jersey == null ? p.name : '${p.jersey}  ${p.name}',
      emptyText: 'Esamede oyuncu yok.',
    );
    if (picked == null) return;
    await _update(h, playerId: picked.playerId);
  }

  Future<void> _editDescription(MatchHighlight h) async {
    final text = await showAdminTextInputDialog(
      context: context,
      title: 'Gol Açıklaması',
      icon: Icons.edit_note_rounded,
      label: 'AÇIKLAMA',
      fieldIcon: Icons.notes_rounded,
      initialValue: h.description ?? '',
      hint: 'Örn. Sağdan gelen ortaya kafa vuruşu',
    );
    if (text == null) return;
    await _update(h, description: text);
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _play(MatchHighlight h) {
    final (startSec, endSec) = _draft[h.id] ?? (h.startSec, h.endSec);
    setState(() => _playingId = h.id);
    showAdminPopup<void>(
      context: context,
      builder: (_) => _HighlightPlayerPopup(
        title: _clipTitle(h, widget.match, widget.homeName, widget.awayName),
        videoId: h.videoId,
        startSec: startSec,
        endSec: endSec,
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _playingId = null);
    });
  }

  /// Taslak aralığı değiştirir ve yeni aralığı hemen oynatır.
  void _setRange(MatchHighlight h, (int, int) next) {
    setState(() {
      if (next == (h.startSec, h.endSec)) {
        _draft.remove(h.id);
      } else {
        _draft[h.id] = next;
      }
    });
    _play(h);
  }

  /// Kesiti bütün olarak kaydırır; uzunluk değişmez.
  void _shift(MatchHighlight h, int by) {
    final (a, b) = _draft[h.id] ?? (h.startSec, h.endSec);
    final d = a + by < 0 ? -a : by;
    _setRange(h, (a + d, b + d));
  }

  /// Başlangıç ya da bitiş saatini elle yazdırır (05:28 ya da 1:05:28).
  /// Başlangıç değişince uzunluk korunur; bitiş uzunluğu değiştirir.
  Future<void> _typeTime(MatchHighlight h, {required bool start}) async {
    final (a, b) = _draft[h.id] ?? (h.startSec, h.endSec);
    final text = await showAdminTextInputDialog(
      context: context,
      title: start ? 'Kesit Başlangıcı' : 'Kesit Bitişi',
      icon: Icons.timer_outlined,
      label: 'VİDEODAKİ AN',
      fieldIcon: Icons.schedule_rounded,
      initialValue: _mmss(start ? a : b),
      hint: 'dakika:saniye, örn. 05:28',
      subtitle: start
          ? 'Kesitin uzunluğu (${b - a} sn) korunur.'
          : 'Kesit en az 5, en çok 60 sn olabilir.',
      keyboardType: TextInputType.number,
      inputFormatters: [_ClockInputFormatter()],
      validator: (v) {
        final t = _parseClock(v);
        if (t == null) return 'Saati 05:28 biçiminde yazın.';
        if (!start && (t - a < 5 || t - a > 60)) {
          return 'Bitiş, başlangıçtan 5–60 sn sonra olmalı.';
        }
        return null;
      },
    );
    if (text == null) return;
    final t = _parseClock(text)!;
    _setRange(h, start ? (t, t + (b - a)) : (a, t));
  }

  /// Videodaki maç (ya da 2. yarı) başlangıcını yazdırır; o devredeki
  /// bütün kesitler aradaki fark kadar kayar.
  Future<void> _typeStart({required bool second}) async {
    final job = _job;
    final current = second ? job?.secondHalfSec : job?.kickoffSec;
    final text = await showAdminTextInputDialog(
      context: context,
      title: second ? '2. Yarı Başlangıcı' : 'Maç Başlangıcı',
      icon: Icons.sports_rounded,
      label: 'VİDEODAKİ AN',
      fieldIcon: Icons.schedule_rounded,
      initialValue: _mmss(current ?? 0),
      hint: 'dakika:saniye, örn. 07:15',
      subtitle:
          'Kaydettikten sonra "Uygula" ile onay bekleyen '
          'kesitler gol dakikasına göre bu andan yerleşir.',
      keyboardType: TextInputType.number,
      inputFormatters: [_ClockInputFormatter()],
      validator: (v) =>
          _parseClock(v) == null ? 'Saati 07:15 biçiminde yazın.' : null,
    );
    if (text == null || !mounted) return;
    final t = _parseClock(text)!;
    try {
      await MatchHighlightService.setStarts(
        widget.match.id,
        kickoffSec: second ? null : t,
        secondHalfSec: second ? t : null,
      );
      await _refresh();
    } catch (e) {
      _snack('Kaydedilemedi: ${friendlyErrorText(e)}');
    }
  }

  /// Onay bekleyen kesitleri girilen başlangıçlara göre yeniden konumlar.
  Future<void> _applyStarts() async {
    try {
      final n = await MatchHighlightService.applyStarts(widget.match.id);
      _draft.clear();
      await _refresh();
      _snack(
        n == 0
            ? 'Onay bekleyen kesit yok.'
            : '$n kesit gol dakikasına göre yerleşti.',
      );
    } catch (e) {
      _snack('Uygulanamadı: $e');
    }
  }

  Future<void> _saveDraft(MatchHighlight h) async {
    final d = _draft[h.id];
    if (d == null) return;
    await _update(h, startSec: d.$1, endSec: d.$2);
    if (mounted) setState(() => _draft.remove(h.id));
  }

  /// Atan seçilmeden onay: videoda oyuncu yerine takım adı yazacağı için
  /// önce sorulur.
  Future<void> _approveGoal(MatchHighlight h) async {
    if (_scorers[h.id] == null) {
      final ok = await showAdminDecisionDialog(
        context: context,
        title: 'Golü Atan Seçilmedi',
        message:
            'Atan oyuncu seçilmeden onaylanırsa videoda oyuncu yerine takım '
            'adı yazar. Önce golü atanı seçmeniz önerilir.',
        confirmLabel: 'YİNE DE ONAYLA',
        cancelLabel: 'VAZGEÇ',
        destructive: false,
        icon: Icons.warning_amber_rounded,
      );
      if (ok != true) return;
    }
    await _update(h, status: 'approved');
  }

  Future<void> _update(
    MatchHighlight h, {
    int? startSec,
    int? endSec,
    String? status,
    String? description,
    String? playerId,
    String? matchEventId,
    int? minute,
    int? addedMinute,
    String? teamId,
    bool clearPlayer = false,
  }) async {
    setState(() => _busy.add(h.id));
    try {
      await MatchHighlightService.update(
        h,
        startSec: startSec,
        endSec: endSec,
        status: status,
        description: description,
        playerId: playerId,
        matchEventId: matchEventId,
        minute: minute,
        addedMinute: addedMinute,
        teamId: teamId,
        clearPlayer: clearPlayer,
      );
      if (!mounted) return;
      setState(() {
        _items = MatchHighlightService.cached(widget.match.id) ?? _items;
      });
      if (playerId != null || clearPlayer) _loadScorers();
      // Süre değiştiyse yeni aralık hemen izlensin.
      if ((startSec != null || endSec != null) && status == null) {
        final updated = _items.where((x) => x.id == h.id).firstOrNull;
        if (updated != null) _play(updated);
      }
    } catch (e) {
      _snack('Kaydedilemedi: ${friendlyErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy.remove(h.id));
    }
  }

  Future<void> _startAnalysis() async {
    // Daha önce taranan maçta: önce tarama hakkı, sonra (kesit varsa)
    // mevcut kesitlerin silineceği onayı.
    final rescan = _job != null || _items.isNotEmpty;
    final replace = _items.isNotEmpty;
    if (rescan) {
      final quota = await MatchHighlightService.scanQuota(widget.match.id);
      if (!mounted) return;
      final left = quota == null || quota.unlimited
          ? null
          : quota.limit - quota.used;
      if (left != null && left <= 0) {
        await showAdminConfirmDialog(
          context: context,
          title: 'Tarama hakkı doldu',
          message:
              'Bu maç ${quota!.limit} kez tarandı; maç başına en fazla '
              '${quota.limit} tarama yapılabilir.',
          confirmLabel: 'TAMAM',
          destructive: false,
          icon: Icons.info_outline_rounded,
        );
        return;
      }
      if (replace) {
        final ok = await showAdminConfirmDialog(
          context: context,
          title: 'Yeniden taransın mı?',
          message:
              'Mevcut taramalar silinecektir (elle düzeltilen kesitler '
              'dahil). Yeni tarama başarıyla biterse eski kesitlerin yerini '
              'alır.${left == null ? '' : '\n\nKalan tarama hakkı: $left/${quota!.limit}'}'
              '\n\nOnaylıyor musunuz?',
          confirmLabel: 'SİL VE TARA',
          icon: Icons.refresh_rounded,
        );
        if (!ok || !mounted) return;
      }
    }
    // Gol kayıtları skorla eşit değilse tarama yapılmaz (boşa maliyet).
    final m = widget.match;
    final total = m.homeScore + m.awayScore;
    final int goals;
    try {
      goals = await MatchHighlightService.goalCount(m.id);
    } catch (_) {
      _snack('Bağlantı yok; biraz sonra tekrar deneyin.');
      return;
    }
    if (!mounted) return;
    // Maç detayında hiç gol yoksa tüm video taranır (yalnız admin; dakika
    // ve takım YZ'den, golü atan spikerden/formadan eşleştirilir).
    final full = goals == 0 && total > 0;
    if (full) {
      if (!AppSession.of(context).value.isAdmin) {
        _snack(
          'Maç detayında gol yok; tüm video taramasını admin başlatabilir.',
        );
        return;
      }
      final ok = await showAdminConfirmDialog(
        context: context,
        title: 'Tüm video taranacak',
        message:
            'Maç detayında gol kaydı yok. Videonun tamamı taranır; '
            'dakika, takım ve (spiker söylüyorsa) golü atanı bulur. '
            'Tahmini maliyet 1,5 saatlik videoda ~0,18 \$.',
        confirmLabel: 'TARAMAYI BAŞLAT',
        destructive: false,
        icon: Icons.auto_awesome_rounded,
      );
      if (!ok || !mounted) return;
      final err = await MatchHighlightService.analyze(
        widget.match.id,
        replace: replace,
      );
      if (!mounted) return;
      if (err != null) {
        _snack(err);
        return;
      }
      MatchHighlightService.watch(widget.match.id, label: _label);
      _snack(
        'Analiz arka planda başladı. Ekrandan çıkabilirsiniz; bitince '
        'bildirilecek.',
      );
      _refresh();
      return;
    }
    if (total == 0 || goals != total) {
      await showAdminConfirmDialog(
        context: context,
        title: total == 0 ? 'Maçta gol yok' : 'Gol kayıtları eksik',
        message: total == 0
            ? 'Skor ${m.homeScore}-${m.awayScore}; taranacak gol yok.'
            : 'Skor ${m.homeScore}-${m.awayScore} ($total gol) ama maç '
                  'detayında $goals gol kaydı var. Maç detayındaki gol '
                  'girişlerini skorla eşitledikten sonra tekrar deneyin.',
        confirmLabel: 'TAMAM',
        destructive: false,
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    if (!mounted) return;
    final videoId = await MatchHighlightService.streamVideoId(m.id);
    if (!mounted) return;
    final offsets = await showAdminPopup<({int? kickoff, int? second})>(
      context: context,
      builder: (_) => _AnalyzeDialog(videoId: videoId),
    );
    if (offsets == null || !mounted) return;
    final err = await MatchHighlightService.analyze(
      widget.match.id,
      kickoffSec: offsets.kickoff,
      secondHalfSec: offsets.second,
      replace: replace,
    );
    if (!mounted) return;
    if (err != null) {
      _snack(err);
      return;
    }
    // İş sunucuda sürer; takip serviste. Ekrandan çıkılabilir.
    MatchHighlightService.watch(widget.match.id, label: _label);
    _snack(
      'Analiz arka planda başladı. Ekrandan çıkabilirsiniz; bitince '
      'bildirilecek.',
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final pending = _items.where((h) => h.isPending && !h.isUnsure).toList();
    final unsure = _items.where((h) => h.isUnsure).toList();
    final approved = _items.where((h) => h.isApproved).toList();
    final running = _job?.isRunning ?? false;
    // 2026-12-31 (kullanıcı): analiz kartı (Golleri Bul, devre başlangıçları)
    // yalnız admine; yetkili yalnız kesitleri izleyip onaylar.
    final isAdmin = AppSession.of(context).value.isAdmin;

    return AdminPageScaffold(
      title: 'Gol Kesitleri',
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (isAdmin)
              _statusCard(running)
            else if (running)
              const Text(
                'Gol kesitleri hazırlanıyor…',
                style: TextStyle(color: kAdminAmber, fontSize: 13),
              ),
            if (pending.isNotEmpty || unsure.isNotEmpty || approved.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: isAdmin || running ? 12 : 0),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: () => ClipReelsScreen.openMatch(
                      context,
                      match: widget.match,
                      homeName: widget.homeName,
                      awayName: widget.awayName,
                      kind: ClipReelKind.goal,
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    icon: const Icon(Icons.smart_display_rounded, size: 24),
                    label: Text(
                      pending.isEmpty
                          ? 'Videoları Sırayla İzle'
                          : 'Sırayla İzle ve Onayla (${pending.length})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            if (_locked) ...[
              const SizedBox(height: 10),
              const Text(
                'Maçın yayın kaydı bilgisayardan silindi: kesitler artık '
                'düzenlenemez, yalnız yayından kaldırılabilir.',
                style: TextStyle(color: kAdminAmber, fontSize: 12.5),
              ),
            ],
            if (AppSession.of(context).value.isAdmin &&
                !running &&
                !_locked) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _addGoal,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kAdminAccent,
                    side: BorderSide(color: kAdminAccent),
                    minimumSize: const Size(0, 44),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text(
                    'Gol Ekle',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (pending.isNotEmpty)
                AdminFormSection(
                  title: 'Onay bekleyen (${pending.length})',
                  child: Column(children: [for (final h in pending) _card(h)]),
                ),
              // 2026-12-31: Belirsiz işaretlenen gol kesitleri (admin karar verir).
              if (unsure.isNotEmpty)
                AdminFormSection(
                  title: 'Belirsiz (${unsure.length})',
                  child: Column(children: [for (final h in unsure) _card(h)]),
                ),
              if (approved.isNotEmpty)
                AdminFormSection(
                  title: 'Yayında (${approved.length})',
                  child: Column(children: [for (final h in approved) _card(h)]),
                ),
              if (pending.isEmpty &&
                  unsure.isEmpty &&
                  approved.isEmpty &&
                  !running)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    isAdmin
                        ? 'Henüz kesit yok. "Golleri Bul" ile videoyu taratın.'
                        : 'Henüz gol kesiti yok.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kAdminMuted),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Yayın kaydı silindi: düzenleme kapalı, yalnız yayından kaldırma.
  bool get _locked => _job?.sourceGone ?? false;

  /// Elle kesit düzeltme: admin her zaman; diğerleri ayar açıksa.
  bool get _canHandEdit =>
      AppSession.of(context).value.isAdmin ||
      AppSettings.clipManualEditEnabled.value;

  Widget _statusCard(bool running) {
    final job = _job;
    String text;
    Color color = kAdminMuted;
    if (running) {
      text = job?.mode == 'full'
          ? 'Tüm video taranıyor… (maç detayında gol yok)'
          : 'Gol dakikalarının çevresi taranıyor…';
      color = kAdminAmber;
    } else if (job?.status == 'error') {
      text =
          'Son analiz başarısız: ${MatchHighlightService.friendlyError(job?.error)}';
      color = kAdminDanger;
    } else if (job?.status == 'done') {
      final miss = job?.missing ?? 0;
      text =
          'Son analizde ${job?.found ?? 0} gol bulundu'
          '${miss > 0 ? ', $miss gol bulunamadı (Gol Ekle ile girin)' : ''}.';
    } else {
      text =
          'Maçın YouTube yayınında, maç detayına girilen gollerin '
          'dakikaları taranır ve gol anları bulunur. Maç detayında gol '
          'yoksa tüm video taranır (yalnız admin).';
    }
    return AdminFieldGroup(
      children: [
        AdminFieldRow(
          icon: Icons.auto_awesome_rounded,
          label: 'GOL ANALİZİ',
          trailing: running
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : _locked
              ? null
              : FilledButton(
                  onPressed: _startAnalysis,
                  style: FilledButton.styleFrom(
                    backgroundColor: kAdminAccent,
                    foregroundColor: kAdminOnAccent,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    job == null ? 'Golleri Bul' : 'Yeniden Tara',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, style: TextStyle(color: color, fontSize: 13)),
              if (MatchHighlightService.offline.value) ...[
                const SizedBox(height: 4),
                const Text(
                  'Bağlantı koptu, yeniden deneniyor…',
                  style: TextStyle(color: kAdminDanger, fontSize: 11.5),
                ),
              ] else if (running) ...[
                const SizedBox(height: 4),
                const Text(
                  'Arka planda sürüyor; ekrandan çıkabilirsiniz.',
                  style: TextStyle(color: kAdminMuted, fontSize: 11.5),
                ),
              ],
              if (job != null && _jobDetails(job).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _jobDetails(job),
                  style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
                ),
              ],
              // Devre başlangıçları yalnız admine (yetkilileri
              // karıştırmasın); hata alan taramada anlamsız.
              if (job != null &&
                  !running &&
                  !_locked &&
                  job.status != 'error' &&
                  AppSession.of(context).value.isAdmin) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _startChip(
                        'MAÇ BAŞLANGICI',
                        job.kickoffSec,
                        () => _typeStart(second: false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _startChip(
                        '2. YARI BAŞLANGICI',
                        job.secondHalfSec,
                        () => _typeStart(second: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: job.kickoffSec == null ? null : _applyStarts,
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                      minimumSize: const Size(0, 42),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: const Text(
                      'Kesitleri Uygula',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Başlangıçları değiştirince onay bekleyen kesitleri '
                  'yeni dakikalara göre hizalayın.',
                  style: TextStyle(color: kAdminMuted, fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Videodaki devre başlangıcı: dokununca düzeltilir, kesitler kayar.
  Widget _startChip(String label, int? sec, VoidCallback onTap) =>
      OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          minimumSize: const Size(0, 64),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
          shape: RoundedRectangleBorder(borderRadius: AppStyle.r(14)),
          visualDensity: VisualDensity.compact,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kAdminMuted,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sec == null ? '—' : _mmss(sec),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(Icons.edit_rounded, size: 16, color: kAdminAccent),
              ],
            ),
          ],
        ),
      );

  /// Analiz özeti (başlangıçlar düğmelerde, maliyet gösterilmez).
  String _jobDetails(MatchHighlightJob job) => [
    if (job.needsReview) 'Kontrol önerilir',
    if ((job.missing ?? 0) > 0) '${job.missing} gol yayında bulunamadı',
  ].join(' · ');

  /// Kartta düzenlenebilir satır: ikon + metin + sağda düğme.
  Widget _editRow({
    required IconData icon,
    required String text,
    required bool muted,
    required String action,
    required VoidCallback? onTap,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: kAdminMuted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: muted ? kAdminMuted : Colors.white,
              fontSize: 13,
              fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ),
        if (!_locked)
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: kAdminAccent,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 28),
            ),
            child: Text(
              action,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ),
      ],
    );
  }

  Widget _card(MatchHighlight h) {
    final busy = _busy.contains(h.id);
    final (start, end) = _draft[h.id] ?? (h.startSec, h.endSec);
    final dirty = _draft.containsKey(h.id);
    final team = _teamLabel(h, widget.match, widget.homeName, widget.awayName);
    final score = h.matchEventId == null ? null : _goalScores[h.matchEventId];
    final conf = switch (h.confidence) {
      'high' => ('Yüksek', kAdminAccent),
      'medium' => ('Orta', kAdminAmber),
      'low' => ('Düşük', kAdminDanger),
      _ => null,
    };
    final playing = _playingId == h.id;

    Widget nudge(String label, VoidCallback? onTap) => SizedBox(
      height: 30,
      child: OutlinedButton(
        onPressed: busy ? null : onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 30),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: AppStyle.r(16),
        border: Border.all(
          color: playing ? kAdminAccent : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BallIcon(),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    if (h.minute != null) minuteLabel(h.minute, h.addedMinute),
                    'Gol',
                    if (team.isNotEmpty) team,
                  ].join(' · '),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (score != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: kAdminAccent.withValues(alpha: 0.16),
                    borderRadius: AppStyle.r(8),
                  ),
                  child: Text(
                    score,
                    style: TextStyle(
                      color: kAdminAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              if (h.isUnsure)
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFA78BFA).withValues(alpha: 0.15),
                    borderRadius: AppStyle.r(999),
                  ),
                  child: const Text(
                    'Belirsiz',
                    style: TextStyle(
                      color: Color(0xFFA78BFA),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              if (conf != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: conf.$2.withValues(alpha: 0.15),
                    borderRadius: AppStyle.r(999),
                  ),
                  child: Text(
                    conf.$1,
                    style: TextStyle(
                      color: conf.$2,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _editRow(
            icon: Icons.sports_soccer_rounded,
            text: h.matchEventId == null
                ? 'Hangi gol olduğu seçilmedi'
                : (_goals.where((g) => g.id == h.matchEventId).firstOrNull ==
                          null
                      ? "${h.minute ?? '?'}'. dakika golü"
                      : _goalLabel(
                          _goals.firstWhere((g) => g.id == h.matchEventId),
                        )),
            muted: h.matchEventId == null,
            action: h.matchEventId == null ? 'Seç' : 'Değiştir',
            onTap: busy ? null : () => _pickGoal(h),
          ),
          const SizedBox(height: 6),
          _editRow(
            icon: Icons.person_rounded,
            text: _scorers[h.id] == null
                ? 'Golü atan seçilmedi'
                : [
                    if (_scorers[h.id]!.jersey != null)
                      '${_scorers[h.id]!.jersey}',
                    _scorers[h.id]!.name,
                  ].join('  '),
            muted: _scorers[h.id] == null,
            action: _scorers[h.id] == null ? 'Seç' : 'Değiştir',
            onTap: busy ? null : () => _pickScorer(h),
          ),
          // Atan eksikse onay beklenir (bantta takım adı yazmasın); onaylı
          // kesitte video hazırlanıyor / yeniden hazırlanıyor bilgisi.
          if (goalClipStateLabel(h, scorerKnown: _scorers[h.id] != null)
              case final st? when !h.isPending || _scorers[h.id] == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: kAdminAmber,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      st,
                      style: const TextStyle(
                        color: kAdminAmber,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          _editRow(
            icon: Icons.notes_rounded,
            text: (h.description ?? '').trim().isEmpty
                ? 'Açıklama yok'
                : h.description!.trim(),
            muted: (h.description ?? '').trim().isEmpty,
            action: 'Düzenle',
            onTap: busy ? null : () => _editDescription(h),
          ),
          if (h.matchEventId == null) ...[
            const SizedBox(height: 4),
            const Text(
              'Maç detayındaki bir golle eşleşmedi.',
              style: TextStyle(color: kAdminMuted, fontSize: 11.5),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: () => _play(h),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('İzle'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${_clock(start)} – ${_clock(end)}  '
                  '(${end - start} sn)${dirty ? ' · kaydedilmedi' : ''}',
                  style: TextStyle(
                    color: dirty ? kAdminAmber : kAdminMuted,
                    fontSize: 12,
                    fontWeight: dirty ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
          if (!_locked && _canHandEdit) const SizedBox(height: 8),
          if (!_locked && _canHandEdit)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Kaydır',
                  style: TextStyle(color: kAdminMuted, fontSize: 12),
                ),
                nudge('−5 sn', start > 0 ? () => _shift(h, -5) : null),
                nudge('+5 sn', () => _shift(h, 5)),
                const SizedBox(width: 6),
                nudge('Başl. ${_mmss(start)}', () => _typeTime(h, start: true)),
                nudge('Bitiş ${_mmss(end)}', () => _typeTime(h, start: false)),
              ],
            ),
          if (dirty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: busy
                        ? null
                        : () {
                            setState(() => _draft.remove(h.id));
                            _play(h);
                          },
                    child: const Text('Vazgeç'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : () => _saveDraft(h),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    child: Text(
                      h.isApproved ? 'Kaydet ve güncelle' : 'Kaydet',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => _update(h, status: 'rejected'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kAdminDanger,
                    side: const BorderSide(color: kAdminDanger),
                  ),
                  child: Text(h.isApproved ? 'Yayından Kaldır' : 'Sil'),
                ),
              ),
              // Yayındaki kesit onay beklemeye döner: izleyiciden gizlenir,
              // "Uygula" ile yeniden konumlanabilir.
              if (h.isApproved && !_locked) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _update(h, status: 'pending'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kAdminAmber,
                      side: const BorderSide(color: kAdminAmber),
                    ),
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('Onayı Geri Al'),
                  ),
                ),
              ],
              if (h.isPending && !_locked) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: busy ? null : () => _approveGoal(h),
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    child: const Text(
                      'Onayla',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_times[h.id] != null) _timesLine(_times[h.id]!),
        ],
      ),
    );
  }
}

/// Bir kesitin zamanları (admin; admin_highlight_times).
class _ClipTimes {
  const _ClipTimes({
    required this.found,
    required this.approved,
    required this.mp4,
    required this.released,
    required this.tries,
    required this.error,
  });

  final DateTime? found;
  final DateTime? approved;
  final DateTime? mp4;
  final DateTime? released;
  final int tries;
  final String error;
}

class _HighlightPlayerPopup extends StatefulWidget {
  const _HighlightPlayerPopup({
    required this.title,
    required this.videoId,
    required this.startSec,
    required this.endSec,
  });

  final String title;
  final String videoId;
  final int startSec;
  final int endSec;

  @override
  State<_HighlightPlayerPopup> createState() => _HighlightPlayerPopupState();
}

class _HighlightPlayerPopupState extends State<_HighlightPlayerPopup> {
  late final YoutubePlayerController _controller;

  @override
  void initState() {
    super.initState();
    _controller = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: true,
      startSeconds: widget.startSec.toDouble(),
      endSeconds: widget.endSec.toDouble(),
      params: const YoutubePlayerParams(
        showFullscreenButton: kIsWeb,
        strictRelatedVideos: true,
        origin: youtubePlayerOrigin,
      ),
    );
    landscapeOnFullscreen(_controller);
  }

  @override
  void dispose() {
    _controller.close();
    resetPlayerOrientation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Kapat',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white70),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: AppStyle.r(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: YoutubePlayer(controller: _controller),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${_clock(widget.startSec)} – ${_clock(widget.endSec)}',
            style: const TextStyle(color: kAdminMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Analizden önce isteğe bağlı: maçın ve 2. yarının videoda başladığı an.
/// Verilirse taranan aralık daralır (daha ucuz, daha isabetli).
class _AnalyzeDialog extends StatefulWidget {
  const _AnalyzeDialog({this.videoId});

  /// Maç yayını; varsa anlar videodan "Şu an" ile seçilebilir.
  final String? videoId;

  @override
  State<_AnalyzeDialog> createState() => _AnalyzeDialogState();
}

class _AnalyzeDialogState extends State<_AnalyzeDialog> {
  int? _kickoff;
  int? _second;

  /// Videodaki an: saat / dk / sn çarkı (YouTube süresiyle aynı birimler).
  Future<int?> _pick(String title, int? current) {
    var picked = Duration(seconds: current ?? 0);
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppStyle.c(0xFF1E293B),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              "YouTube'daki süreyle aynı: saat · dakika · saniye",
              style: TextStyle(color: kAdminMuted, fontSize: 12),
            ),
            CupertinoTheme(
              data: const CupertinoThemeData(brightness: Brightness.dark),
              child: SizedBox(
                height: 200,
                child: CupertinoTimerPicker(
                  mode: CupertinoTimerPickerMode.hms,
                  initialTimerDuration: picked,
                  onTimerDurationChanged: (d) => picked = d,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, picked.inSeconds),
                  style: FilledButton.styleFrom(
                    backgroundColor: kAdminAccent,
                    foregroundColor: kAdminOnAccent,
                  ),
                  child: const Text(
                    'TAMAM',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _submit() {
    Navigator.pop(context, (kickoff: _kickoff, second: _second));
  }

  Widget _timeRow(
    IconData icon,
    String label,
    int? value,
    ValueChanged<int?> onChanged,
  ) {
    return AdminFieldRow(
      icon: icon,
      label: label,
      onTap: () async {
        final v = await _pick(label, value);
        if (v != null && mounted) onChanged(v);
      },
      trailing: value == null
          ? const Icon(Icons.chevron_right_rounded, color: Colors.white54)
          : IconButton(
              tooltip: 'Temizle',
              visualDensity: VisualDensity.compact,
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.close_rounded, color: Colors.white54),
            ),
      child: Text(
        value == null ? 'Seçin (boş olabilir)' : _clock(value),
        style: TextStyle(
          color: value == null ? Colors.white38 : Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdminDialogCloseOverlay(
      onClose: () => Navigator.pop(context),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AdminDialogHeader(
              icon: Icons.auto_awesome_rounded,
              title: 'Golleri Bul',
              subtitle: 'Maçın YouTube yayınını tarar',
            ),
            const SizedBox(height: 16),
            AdminFormSection(
              title: 'Videoda başlangıç (isteğe bağlı)',
              child: AdminFieldGroup(
                children: [
                  _timeRow(
                    Icons.play_arrow_rounded,
                    'MAÇIN BAŞLADIĞI AN',
                    _kickoff,
                    (v) => setState(() => _kickoff = v),
                  ),
                  _timeRow(
                    Icons.timelapse_rounded,
                    '2. YARININ BAŞLADIĞI AN',
                    _second,
                    (v) => setState(() => _second = v),
                  ),
                ],
              ),
            ),
            if (widget.videoId != null) ...[
              OutlinedButton.icon(
                onPressed: () async {
                  final r = await pickStreamMoments(
                    context,
                    videoId: widget.videoId!,
                    kickoff: _kickoff,
                    second: _second,
                  );
                  if (r == null || !mounted) return;
                  setState(() {
                    _kickoff = r.kickoff;
                    _second = r.second;
                  });
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                  minimumSize: const Size.fromHeight(44),
                ),
                icon: const Icon(Icons.smart_display_rounded, size: 20),
                label: const Text(
                  'Videoda bul',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
            ],
            const Text(
              'Boş bırakın: sistem başlangıcı skor tabelasından ya da '
              'düdükten kendisi bulur. Yalnız otomatik sonuç hatalıysa '
              'girin; girilen anlar kullanılır.',
              style: TextStyle(color: kAdminMuted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: kAdminAccent,
                  foregroundColor: kAdminOnAccent,
                  shape: RoundedRectangleBorder(borderRadius: AppStyle.r(12)),
                ),
                child: const Text(
                  'ANALİZİ BAŞLAT',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
