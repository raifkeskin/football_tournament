import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/services/app_accent.dart';
import '../../../core/services/app_session.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/widgets/youtube_player_page.dart';
import '../../auth/signup_gate.dart';
import '../../auth/screens/login_screen.dart';
import '../../tournament/models/league_extras.dart';
import '../screens/news_screens.dart' show NewsListBody;
import 'poll.dart';
import 'poll_editor_screen.dart';
import 'poll_poster.dart';

const _card = Color(0xFF1E293B);
const _row = Color(0xFF26354D);
const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);

/// Anket vurgusu: turnuva teması açıksa turnuvanın rengi, değilse altın.
Color get _gold =>
    AppAccent.active ? AppAccent.color.value : const Color(0xFFE2B845);
Color get _goldInk => AppAccent.onColorFor(_gold);
const _night = Color(0xFF0C1424);

TextStyle _cond(double size, {Color color = Colors.white}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  height: 1.05,
  color: color,
  fontWeight: FontWeight.w800,
);

/// "2 gün 4 sa" / "3 sa 10 dk" / "12 dk".
String pollTimeLeft(DateTime closes) {
  final d = closes.difference(DateTime.now());
  if (d.isNegative) return '';
  if (d.inDays >= 1) {
    final h = d.inHours % 24;
    return h == 0 ? '${d.inDays} gün' : '${d.inDays} gün $h sa';
  }
  if (d.inHours >= 1) {
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours} sa' : '${d.inHours} sa $m dk';
  }
  return '${d.inMinutes.clamp(1, 59)} dk';
}

/// Seçeneğin küçük görseli: oyuncu fotoğrafı, takım logosu ya da maçın iki
/// logosu; yoksa baş harfli rozet. Gol kesiti varsa üstünde ▶.
class PollThumb extends StatelessWidget {
  const PollThumb({
    super.key,
    required this.option,
    required this.type,
    this.size = 42,
  });

  final PollOption option;
  final PollType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final o = option;
    Widget badge() => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: o.color == null
            ? const Color(0xFF334155)
            : TeamPalette.of(o.color, null).background,
        shape: BoxShape.circle,
      ),
      child: Text(
        type == PollType.other ? o.key : o.initials,
        style: _cond(size * 0.38),
      ),
    );
    Widget logo(String url, double s) => url.isEmpty
        ? Icon(Icons.shield_rounded, size: s * 0.8, color: _muted)
        : WebSafeImage(url: url, width: s, height: s, fit: BoxFit.contain);
    Widget body;
    if (type == PollType.match) {
      body = SizedBox(
        width: size * 1.5,
        height: size,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            logo(o.homeLogo, size * 0.68),
            const SizedBox(width: 2),
            logo(o.awayLogo, size * 0.68),
          ],
        ),
      );
    } else if (o.photo.isNotEmpty) {
      body = ClipOval(
        child: WebSafeImage(
          url: o.photo,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    } else if (type == PollType.team && o.logo.isNotEmpty) {
      body = SizedBox(width: size, height: size, child: logo(o.logo, size));
    } else {
      body = badge();
    }
    if (!o.hasClip) return body;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        body,
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            width: size * 0.46,
            height: size * 0.46,
            decoration: BoxDecoration(
              color: _gold,
              shape: BoxShape.circle,
              border: Border.all(color: _card, width: 2),
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              size: size * 0.32,
              color: _goldInk,
            ),
          ),
        ),
      ],
    );
  }
}

/// Seçeneğin gol kesitini oynatır.
void playPollClip(BuildContext context, PollOption o) {
  final c = o.clip;
  final id = (c?['video_id'] ?? '').toString();
  if (c == null || id.isEmpty) return;
  openYoutubeClip(
    context,
    videoId: id,
    startSec: (c['start'] as num?)?.toInt() ?? 0,
    endSec: (c['end'] as num?)?.toInt() ?? 0,
    title: o.label,
    clipUrl: c['clip_url']?.toString(),
    storyUrl: c['story_url']?.toString(),
  );
}

/// Haber akışında ve detayda anket kartı.
///
/// - Misafir: seçenekleri ve videoları görür, yüzdeler gizli; altta
///   "Oy vermek için kayıt ol" / "Giriş yap".
/// - Kayıtlı (taraftar, futbolcu, sorumlu): dokunarak oy verir; oy
///   verince yüzdeler açılır, kapanana dek değiştirebilir.
/// - Admin: oy veremez, sonuçları baştan görür.
/// - Anketin sahibi: sonuçları baştan görür, erken kapatır, düzenler.
/// - Kapanınca: kazanan öne çıkar, Instagram afişi paylaşılır.
class PollNewsCard extends StatefulWidget {
  const PollNewsCard({
    super.key,
    required this.item,
    this.meta = '',
    this.preview = false,
  });

  final NewsItem item;
  final String meta;

  /// Yayın öncesi önizleme: sunucuya gidilmez, dokunulamaz, yönetim
  /// düğmeleri yok; kayıtlı kullanıcının oy vermeden önceki görünümü.
  final bool preview;

  @override
  State<PollNewsCard> createState() => _PollNewsCardState();
}

class _PollNewsCardState extends State<PollNewsCard> {
  String? _mine;
  bool _mineLoaded = false;
  Map<String, int>? _counts;
  String? _busy;
  Timer? _refresh;
  Timer? _tick;

  PollData get _data => PollData.fromJson(widget.item.autoData!);

  @override
  void initState() {
    super.initState();
    if (widget.preview) {
      _mineLoaded = true;
      return;
    }
    _loadMine();
    if (_data.isOpen) {
      // Açıkken sayılar 20 sn'de bir, kalan süre dakikada bir yenilenir.
      _refresh = Timer.periodic(const Duration(seconds: 20), (_) => _reload());
      _tick = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(PollNewsCard old) {
    super.didUpdateWidget(old);
    if (old.item.poll != widget.item.poll) _counts = null;
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _loadMine() async {
    try {
      final v = await PollService.myVote(widget.item.id);
      if (!mounted) return;
      setState(() {
        _mine = v;
        _mineLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _mineLoaded = true);
    }
  }

  Future<void> _reload() async {
    try {
      final c = await PollService.counts(widget.item.id);
      if (mounted) setState(() => _counts = c);
    } catch (_) {}
  }

  void _snack(String t) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _vote(String key) async {
    if (_busy != null || _mine == key) return;
    final prev = _mine;
    setState(() {
      _busy = key;
      _mine = key;
      // Anında görünsün: sayıyı yerelde de kaydır.
      final c = Map<String, int>.from(_counts ?? widget.item.poll);
      if (prev != null) c[prev] = ((c[prev] ?? 1) - 1).clamp(0, 1 << 30);
      c[key] = (c[key] ?? 0) + 1;
      _counts = c;
    });
    try {
      await PollService.vote(widget.item.id, key);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      setState(() => _mine = prev);
      _snack(PollService.message(e));
      _reload();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _toLogin() async {
    // Girişten sonra haberler açılınca bu anket açılır.
    NewsListBody.focusNewsId.value = widget.item.id;
    await GuestMode.set(false);
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'LoginScreen'),
        builder: (_) => const LoginScreen(gate: true),
      ),
      (route) => false,
    );
  }

  Future<void> _closeEarly() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Anketi kapat',
      message: 'Anket şimdi kapanır ve sonuç açıklanır. Emin misin?',
      confirmLabel: 'KAPAT',
      icon: Icons.stop_circle_outlined,
    );
    if (!ok) return;
    try {
      await PollService.close(widget.item.id);
      _snack('Anket kapatıldı.');
    } catch (e) {
      _snack(PollService.message(e));
    }
  }

  void _edit() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'PollEditorScreen'),
        builder: (_) => PollEditorScreen(
          leagueId: widget.item.tournamentId,
          edit: widget.item,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final d = _data;
    final tally = PollTally(_counts ?? widget.item.poll, d.options);
    final open = d.isOpen;
    final preview = widget.preview;
    final guest = !preview && session.user == null;
    final admin = !preview && session.isAdmin;
    final owner = !preview && canManagePoll(session, widget.item);
    final canVote = !preview && open && !guest && !admin;
    final showResults = !preview && (!open || admin || owner || _mine != null);
    final pct = tally.percents;
    final tag = [
      'ANKET',
      if (d.scopeLabel.isNotEmpty) d.scopeLabel,
    ].join(' · ');
    final status = open
        ? 'Kapanmasına ${pollTimeLeft(d.closesAt!)}'
        : 'Anket kapandı';

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(8, 3, 8, 2),
                decoration: BoxDecoration(
                  color: _gold,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  tag,
                  style: _cond(
                    11.5,
                    color: _goldInk,
                  ).copyWith(letterSpacing: 1),
                ),
              ),
              const Spacer(),
              if (widget.meta.isNotEmpty)
                Flexible(
                  child: Text(
                    widget.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(d.question, style: _cond(23).copyWith(height: 1.1)),
          const SizedBox(height: 6),
          Text(
            '${tally.total} oy · $status',
            style: TextStyle(
              color: open ? _muted : _gold,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (!open && tally.leader != null) ...[
            _Winner(
              data: d,
              option: d.options.firstWhere((o) => o.key == tally.leader),
              percent: pct[tally.leader] ?? 0,
            ),
            const SizedBox(height: 10),
          ],
          for (final key
              in (open ? [for (final o in d.options) o.key] : tally.ranking))
            if (open || key != tally.leader)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _OptionTile(
                  type: d.type,
                  option: d.options.firstWhere((o) => o.key == key),
                  percent: showResults ? pct[key] : null,
                  mine: _mine == key,
                  busy: _busy == key,
                  lead: !open && key == tally.leader,
                  onTap: canVote && _mineLoaded ? () => _vote(key) : null,
                ),
              ),
          if (open && guest) ...[
            const SizedBox(height: 4),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: _toLogin,
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _goldInk,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'OY VERMEK İÇİN KAYIT OL',
                  style: _cond(16, color: _goldInk).copyWith(letterSpacing: 1),
                ),
              ),
            ),
            TextButton(
              onPressed: _toLogin,
              child: Text.rich(
                TextSpan(
                  text: 'Hesabın var mı? ',
                  style: const TextStyle(color: _muted),
                  children: [
                    TextSpan(
                      text: 'Giriş yap',
                      style: TextStyle(
                        color: _gold,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (open && admin)
            _note(
              Icons.lock_outline_rounded,
              'Admin oy veremez; sonuçlar sana açık.',
            )
          else if (open && _mine == null && (canVote || preview))
            _note(
              Icons.touch_app_rounded,
              'Oy vermek için bir seçeneğe dokun. Oy verince sonuçlar görünür.',
            )
          else if (open && _mine != null)
            _note(
              Icons.check_circle_rounded,
              'Oyun kaydedildi · kapanana dek değiştirebilirsin.',
            ),
          if (!open && tally.total > 0 && !preview) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: () async {
                  if (await signupGate(context, kind: GateKind.poster)) return;
                  if (context.mounted) showPollPoster(context, widget.item);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _goldInk,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                label: Text(
                  'SONUCU PAYLAŞ',
                  style: _cond(16, color: _goldInk).copyWith(letterSpacing: 1),
                ),
              ),
            ),
          ],
          // Kapanmış anket düzenlenemez (sunucu da reddeder).
          if (owner && open) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _closeEarly,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('Erken kapat'),
                  style: TextButton.styleFrom(foregroundColor: _muted),
                ),
                TextButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Düzenle'),
                  style: TextButton.styleFrom(foregroundColor: _muted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _note(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      children: [
        Icon(icon, size: 16, color: _muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: _muted, fontSize: 12.5),
          ),
        ),
      ],
    ),
  );
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.type,
    required this.option,
    required this.percent,
    required this.mine,
    required this.busy,
    required this.lead,
    required this.onTap,
  });

  final PollType type;
  final PollOption option;

  /// null: sonuç gizli.
  final int? percent;
  final bool mine;
  final bool busy;
  final bool lead;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final o = option;
    final p = percent;
    return Material(
      color: _row,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: mine ? _gold : Colors.transparent, width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (p != null)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: AnimatedFractionallySizedBox(
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOut,
                    widthFactor: (p / 100).clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: ColoredBox(
                      color: _gold.withValues(alpha: mine ? 0.26 : 0.14),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: o.hasClip ? () => playPollClip(context, o) : null,
                    child: PollThumb(option: o, type: type, size: 40),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                        if (o.sub.isNotEmpty)
                          Text(
                            o.sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (busy)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _gold,
                      ),
                    )
                  else if (p != null)
                    Text(
                      '%$p',
                      style: _cond(19, color: mine || lead ? _gold : _soft),
                    )
                  else if (mine)
                    Icon(Icons.check_circle_rounded, color: _gold),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kapanan anketin kazananı: büyük görsel, ad, yüzde; gol kesiti varsa
/// "Golü izle".
class _Winner extends StatelessWidget {
  const _Winner({
    required this.data,
    required this.option,
    required this.percent,
  });

  final PollData data;
  final PollOption option;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final o = option;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF223252), _night],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          Text(
            '${data.awardTitle} · taraftar seçimi'.trUpper,
            textAlign: TextAlign.center,
            style: _cond(13, color: _gold).copyWith(letterSpacing: 1.6),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              PollThumb(option: o, type: data.type, size: 64),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.label.trUpper,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _cond(24),
                    ),
                    if (o.sub.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        o.sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 12.5),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text('%$percent', style: _cond(38, color: _gold)),
            ],
          ),
          if (o.hasClip) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 40,
              child: OutlinedButton.icon(
                onPressed: () => playPollClip(context, o),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _gold,
                  side: BorderSide(color: _gold.withValues(alpha: 0.6)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text(
                  'Golü izle',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Haber listesindeki küçük / geniş kapak: soru işaretli altın zemin.
class PollCover extends StatelessWidget {
  const PollCover({super.key, required this.item, this.compact = false});

  final NewsItem item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = PollData.of(item);
    final tally = d == null ? null : PollTally(item.poll, d.options);
    final open = d?.isOpen ?? false;
    final faces = d?.options.take(compact ? 1 : 5).toList() ?? const [];
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A3A5C), _night],
        ),
      ),
      child: compact
          ? Center(
              child: Icon(Icons.how_to_vote_rounded, color: _gold, size: 30),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final o in faces)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: PollThumb(option: o, type: d!.type, size: 46),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    open
                        ? '${tally?.total ?? 0} OY · OYLAMA SÜRÜYOR'
                        : 'SONUÇ AÇIKLANDI',
                    style: _cond(14, color: _gold).copyWith(letterSpacing: 1.4),
                  ),
                ],
              ),
            ),
    );
  }
}
