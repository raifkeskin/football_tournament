import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../../core/services/active_tournament.dart';
import '../../tournament/models/league_extras.dart';
import '../news_talk.dart';
import '../../../core/services/app_accent.dart';
import '../../../core/utils/string_utils.dart';

const _card = Color(0xFF1E293B);
const _tile = Color(0xFF0D1729);
const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);
const _amber = Color(0xFFFBBF24);
const _red = Color(0xFFF87171);
const _green = Color(0xFF22C55E);

Color _accent() => AppAccent.band;

TextStyle _cond(double size, {Color color = Colors.white}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontSize: size,
  height: 1.05,
  color: color,
  fontWeight: FontWeight.w800,
);

/// Tepki ve yorumlar bu kullanıcıya açık mı (kapalıyken yalnız admin).
bool newsTalkOn(BuildContext context) =>
    AppSession.of(context).value.isAdmin ||
    AppSettings.newsCommentsEnabled.value;

String _ago(DateTime? t) {
  if (t == null) return '';
  final d = DateTime.now().difference(t.toLocal());
  if (d.inMinutes < 1) return 'şimdi';
  if (d.inMinutes < 60) return '${d.inMinutes} dk';
  if (d.inHours < 24) return '${d.inHours} sa';
  return '${d.inDays} gün';
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Haber kartlarında tepki ve yorum sayıları; hiç yoksa görünmez.
class NewsTalkSummary extends StatelessWidget {
  const NewsTalkSummary({super.key, required this.item});

  final NewsItem item;

  @override
  Widget build(BuildContext context) {
    if (!newsTalkOn(context)) return const SizedBox.shrink();
    final hasPoll = newsHasPoll(item);
    final votes = hasPoll ? newsPollTotal(item.poll) : 0;
    final labels = hasPoll
        ? const <int, String>{}
        : {for (final r in newsReactionsFor(item)) r.slot: r.emoji};
    final counts =
        item.reactions.entries
            .where((e) => e.value > 0 && labels.containsKey(e.key))
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    if (counts.isEmpty && item.commentCount == 0 && votes == 0) {
      return const SizedBox.shrink();
    }
    Widget chip(String emoji, int n, {bool outline = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: outline ? null : _tile,
        borderRadius: BorderRadius.circular(9),
        border: outline
            ? Border.all(color: Colors.white.withValues(alpha: 0.12))
            : null,
      ),
      child: Text(
        '$emoji $n',
        style: const TextStyle(
          color: _soft,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 5,
        runSpacing: 4,
        children: [
          if (votes > 0) ...[
            _PollBar(poll: item.poll, height: 6),
            chip('🗳️', votes),
          ],
          for (final e in counts) chip(labels[e.key]!, e.value),
          if (item.commentCount > 0)
            chip('💬', item.commentCount, outline: true),
        ],
      ),
    );
  }
}

/// Haber detayında tribün (tepkiler) ve kapalı duran yorumlar.
class NewsTalkSection extends StatefulWidget {
  const NewsTalkSection({super.key, required this.item});

  final NewsItem item;

  @override
  State<NewsTalkSection> createState() => _NewsTalkSectionState();
}

class _NewsTalkSectionState extends State<NewsTalkSection> {
  late Map<int, int> _counts = Map.of(widget.item.reactions);
  late int _commentCount = widget.item.commentCount;
  int? _mine;
  bool _reacting = false;

  bool _open = false;
  List<NewsComment>? _comments;
  bool _loadFailed = false;

  /// Engellediğim kişiler (yorumları gösterilmez).
  Map<String, String> _blocked = const {};

  /// Yorumlara 👍 / 👎: açık mı, benim oylarım, güncel sayılar.
  bool _votesOn = false;
  Map<String, int> _myVotes = {};
  final Map<String, (int, int)> _voteCounts = {};
  final Set<String> _voting = {};

  /// Haberin yetkilisi (tepkiyi kimin verdiğini görür).
  bool _staff = false;

  String? get _uid => AppSession.of(context).value.user?.id;

  @override
  void initState() {
    super.initState();
    NewsTalkService.myReaction(widget.item.id).then((v) {
      if (mounted) setState(() => _mine = v);
    }, onError: (_) {});
    NewsTalkService.isStaff(widget.item.id).then((v) {
      if (mounted && v) setState(() => _staff = true);
    });
  }

  Future<void> _vote(NewsComment c, int v) async {
    if (_uid == null) {
      _snack(context, 'Oy vermek için giriş yap.');
      return;
    }
    if (_voting.contains(c.id)) return;
    final before = (_myVotes[c.id], _voteCounts[c.id] ?? (c.up, c.down));
    var (up, down) = before.$2;
    final old = before.$1;
    final next = old == v ? null : v;
    if (old == 1) up--;
    if (old == -1) down--;
    if (next == 1) up++;
    if (next == -1) down++;
    setState(() {
      _voting.add(c.id);
      _voteCounts[c.id] = (up, down);
      if (next == null) {
        _myVotes.remove(c.id);
      } else {
        _myVotes[c.id] = next;
      }
    });
    try {
      final r = await NewsTalkService.vote(c.id, v);
      if (!mounted) return;
      setState(() {
        _voteCounts[c.id] = (r.$1, r.$2);
        if (r.$3 == null) {
          _myVotes.remove(c.id);
        } else {
          _myVotes[c.id] = r.$3!;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _voteCounts[c.id] = before.$2;
        if (before.$1 == null) {
          _myVotes.remove(c.id);
        } else {
          _myVotes[c.id] = before.$1!;
        }
      });
      _snack(context, NewsTalkService.message(e));
    } finally {
      if (mounted) setState(() => _voting.remove(c.id));
    }
  }

  /// Tribün: tepkiyi kimin verdiği (yalnız yetkili).
  Future<void> _showPeople(List<NewsReaction> reactions) async {
    final emoji = {for (final r in reactions) r.slot: r.emoji};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ReactionPeopleSheet(
        future: NewsTalkService.reactionPeople(widget.item.id),
        lead: (r) => Text(
          emoji[(r['slot'] as num?)?.toInt()] ?? '•',
          style: const TextStyle(fontSize: 22),
        ),
      ),
    );
  }

  Future<void> _react(int slot) async {
    if (_uid == null) {
      _snack(context, 'Tepki vermek için giriş yap.');
      return;
    }
    if (_reacting) return;
    final before = (_mine, Map.of(_counts));
    final next = _mine == slot ? null : slot;
    setState(() {
      _reacting = true;
      if (_mine != null) _counts[_mine!] = (_counts[_mine!] ?? 1) - 1;
      if (next != null) _counts[next] = (_counts[next] ?? 0) + 1;
      _mine = next;
    });
    try {
      await NewsTalkService.react(widget.item.id, slot);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _mine = before.$1;
        _counts = before.$2;
      });
      _snack(context, NewsTalkService.message(e));
    } finally {
      if (mounted) setState(() => _reacting = false);
    }
  }

  Future<void> _load() async {
    setState(() => _loadFailed = false);
    try {
      final list = await NewsTalkService.comments(widget.item.id);
      final blocked = await NewsTalkService.blocks();
      final votesOn = await NewsTalkService.votesEnabled();
      var mine = <String, int>{};
      if (votesOn) {
        try {
          mine = Map.of(
            await NewsTalkService.myVotes([for (final c in list) c.id]),
          );
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _votesOn = votesOn;
        _myVotes = mine;
        _voteCounts.clear();
        _blocked = blocked;
        _comments = list.where((c) => !blocked.containsKey(c.userId)).toList();
        _commentCount = list.where((c) => !c.isPending).length;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _toggle() {
    setState(() => _open = !_open);
    if (_open && _comments == null) _load();
  }

  Future<void> _write() async {
    if (_uid == null) {
      _snack(context, 'Yorum yazmak için giriş yap.');
      return;
    }
    if (!await _ensureTerms()) return;
    if (!mounted) return;
    final status = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ComposeSheet(newsId: widget.item.id),
    );
    if (status == null || !mounted) return;
    _snack(
      context,
      status == 'pending'
          ? 'Yorumun onaya gönderildi; onaylanınca herkes görecek.'
          : 'Yorumun yayınlandı.',
    );
    setState(() => _open = true);
    await _load();
  }

  /// İlk yorumdan önce bir kez yorum kurallarını onaylatır.
  Future<bool> _ensureTerms() async {
    try {
      if (await NewsTalkService.termsAccepted()) return true;
    } catch (_) {}
    if (!mounted) return false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _TermsSheet(),
    );
    if (ok != true) return false;
    try {
      await NewsTalkService.acceptTerms();
      return true;
    } catch (e) {
      if (mounted) _snack(context, NewsTalkService.message(e));
      return false;
    }
  }

  Future<void> _manageBlocks() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BlocksSheet(initial: _blocked),
    );
    if (mounted) await _load();
  }

  Future<void> _act(Future<void> Function() run, String done) async {
    try {
      await run();
      if (!mounted) return;
      _snack(context, done);
      await _load();
    } catch (e) {
      if (mounted) _snack(context, NewsTalkService.message(e));
    }
  }

  Future<bool> _confirm(String title, String body, String ok) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card,
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(body, style: const TextStyle(color: _soft)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ok, style: const TextStyle(color: _red)),
          ),
        ],
      ),
    );
    return r == true;
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    final reactions = newsReactionsFor(n);
    final total = _counts.values.fold<int>(0, (a, b) => a + b);
    final accent = _accent();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (newsHasPoll(n))
            NewsPollBox(item: n)
          else ...[
            if (n.isMatchResult) _PollVerdict(item: n),
            if (reactions.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1A2A46), Color(0xFF141F33)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          'TRİBÜN',
                          style: _cond(17).copyWith(letterSpacing: 0.8),
                        ),
                        const Spacer(),
                        if (_staff && total > 0)
                          InkWell(
                            onTap: () => _showPeople(reactions),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Text(
                                '$total tepki · Kimler? ›',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          )
                        else
                          Text(
                            total == 0 ? 'İlk tepkiyi sen ver' : '$total tepki',
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final r in reactions) ...[
                          if (r.slot > 1) const SizedBox(width: 6),
                          Expanded(
                            child: _ReactionBox(
                              emoji: r.emoji,
                              label: r.label,
                              count: _counts[r.slot] ?? 0,
                              selected: _mine == r.slot,
                              accent: accent,
                              onTap: () => _react(r.slot),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 10),
          Material(
            color: _card,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: _soft,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _commentCount == 0
                          ? 'YORUMLAR'
                          : 'YORUMLAR · $_commentCount',
                      style: _cond(16).copyWith(letterSpacing: 0.8),
                    ),
                    const Spacer(),
                    Icon(
                      _open
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: _muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open) ..._commentsBody(),
        ],
      ),
    );
  }

  List<Widget> _commentsBody() {
    final session = AppSession.of(context).value;
    final n = widget.item;
    final reviewer = session.canManageRegion(n.tournamentId, n.regionId);
    final list = _comments;
    return [
      if (list == null && !_loadFailed)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        )
      else if (_loadFailed)
        TextButton(
          onPressed: _load,
          child: const Text('Yorumlar yüklenemedi · Yeniden dene'),
        )
      else if (list!.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Text(
            'Henüz yorum yok. İlk yorumu sen yaz.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 13.5),
          ),
        )
      else
        for (final c in list)
          _CommentTile(
            comment: c,
            votes: _votesOn && !c.isPending
                ? (
                    up: (_voteCounts[c.id] ?? (c.up, c.down)).$1,
                    down: (_voteCounts[c.id] ?? (c.up, c.down)).$2,
                    my: _myVotes[c.id],
                  )
                : null,
            onVote: (v) => _vote(c, v),
            mine: c.userId == _uid,
            reviewer: reviewer,
            canReport: _uid != null && c.userId != _uid && !c.isPending,
            canBlock: _uid != null && c.userId != _uid,
            onBlock: () async {
              if (!await _confirm(
                '${c.authorName} engellensin mi?',
                'Bu kişinin yorumlarını artık görmezsin. Yorumu da '
                    'incelenmek üzere şikâyet edilir. Engeli yorumların '
                    'altındaki "Engellediklerin" bölümünden kaldırabilirsin.',
                'Engelle',
              )) {
                return;
              }
              await _act(
                () => NewsTalkService.block(c.id),
                'Engellendi; yorumlarını artık görmeyeceksin.',
              );
            },
            onDelete: () async {
              if (!await _confirm(
                'Yorumu sil',
                'Bu yorum silinsin mi?',
                'Sil',
              )) {
                return;
              }
              await _act(() => NewsTalkService.delete(c.id), 'Yorum silindi.');
            },
            onReport: () async {
              if (!await _confirm(
                'Şikâyet et',
                'Bu yorum kurallara uymuyor mu? 3 şikâyet alan yorum '
                    'incelenene dek gizlenir.',
                'Şikâyet et',
              )) {
                return;
              }
              await _act(
                () => NewsTalkService.report(c.id),
                'Şikâyetin alındı.',
              );
            },
            onReview: (action) => _act(
              () => NewsTalkService.review(c.id, action),
              switch (action) {
                'publish' => 'Yorum yayınlandı.',
                'ban' => 'Yorum reddedildi, kişinin yorum yazması kapatıldı.',
                _ => 'Yorum reddedildi.',
              },
            ),
          ),
      const SizedBox(height: 8),
      Material(
        color: _tile,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: _write,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _uid == null ? 'Yorum yazmak için giriş yap' : 'Yorum yaz…',
                    style: const TextStyle(color: _muted, fontSize: 14),
                  ),
                ),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: _accent(),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.edit_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (_blocked.isNotEmpty)
        Center(
          child: TextButton(
            onPressed: _manageBlocks,
            child: Text(
              'Engellediklerin (${_blocked.length})',
              style: const TextStyle(color: _muted, fontSize: 12.5),
            ),
          ),
        ),
    ];
  }
}

class _ReactionBox extends StatelessWidget {
  const _ReactionBox({
    required this.emoji,
    required this.label,
    required this.count,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String emoji;
  final String label;
  final int count;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: selected
            ? BorderSide(color: accent, width: 2)
            : BorderSide(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          child: Column(
            children: [
              Text(
                '$count',
                style: _cond(
                  21,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 3),
              Text(
                '$emoji $label',
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tribün tepkisini verenler (yalnız haber yetkilileri görür).
class _ReactionPeopleSheet extends StatelessWidget {
  const _ReactionPeopleSheet({
    required this.future,
    required this.lead,
    this.title = 'TEPKİ VERENLER',
  });

  final Future<List<Map<String, dynamic>>> future;

  /// Satırın solu (tepki emojisi / tahmin).
  final Widget Function(Map<String, dynamic> r) lead;
  final String title;

  static String _ago(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inDays >= 1) return '${diff.inDays} gün';
    if (diff.inHours >= 1) return '${diff.inHours} sa';
    if (diff.inMinutes >= 1) return '${diff.inMinutes} dk';
    return 'şimdi';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: future,
          builder: (context, snap) {
            final list = snap.data;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Text(
                    list == null ? title : '$title · ${list.length}',
                    style: _cond(17).copyWith(letterSpacing: 0.8),
                  ),
                ),
                if (snap.hasError)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Liste okunamadı.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _muted),
                    ),
                  )
                else if (list == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final r = list[i];
                        final name = (r['name'] ?? '').toString().trim();
                        final team = (r['team'] ?? '').toString().trim();
                        return ListTile(
                          dense: true,
                          leading: lead(r),
                          title: Text(
                            name.isEmpty ? '(adsız)' : name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: team.isEmpty
                              ? null
                              : Text(
                                  team,
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 12,
                                  ),
                                ),
                          trailing: Text(
                            _ago((r['at'] ?? '').toString()),
                            style: const TextStyle(color: _muted, fontSize: 12),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    this.votes,
    this.onVote,
    required this.mine,
    required this.reviewer,
    required this.canReport,
    required this.canBlock,
    required this.onDelete,
    required this.onReport,
    required this.onBlock,
    required this.onReview,
  });

  final NewsComment comment;

  /// 👍 / 👎 sayıları ve benim oyum; null: oylama kapalı / onay bekliyor.
  final ({int up, int down, int? my})? votes;
  final void Function(int vote)? onVote;
  final bool mine;
  final bool reviewer;
  final bool canReport;
  final bool canBlock;
  final VoidCallback onBlock;
  final VoidCallback onDelete;
  final VoidCallback onReport;
  final void Function(String action) onReview;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final pending = c.isPending;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: pending ? _amber.withValues(alpha: 0.07) : null,
        borderRadius: BorderRadius.circular(12),
        border: pending
            ? Border(left: BorderSide(color: _amber, width: 3))
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CommentAvatar(name: c.authorName),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CommentAuthorLine(comment: c),
                const SizedBox(height: 3),
                Text(
                  c.body,
                  style: const TextStyle(
                    color: _soft,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                if (pending && mine && !reviewer)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '⏳ Onay bekliyor · yalnız sen görüyorsun',
                      style: TextStyle(
                        color: _amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (pending && reviewer) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '⏳ Onay bekliyor${c.flagReason == null ? '' : ' · ${c.flagReason}'}',
                      style: const TextStyle(
                        color: _amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  CommentReviewButtons(onReview: onReview),
                ],
                if (!pending &&
                    (mine ||
                        canReport ||
                        reviewer ||
                        canBlock ||
                        votes != null))
                  Row(
                    children: [
                      if (mine || reviewer)
                        _link('Sil', onDelete)
                      else if (canReport)
                        _link('Şikâyet et', onReport),
                      if (canBlock) ...[
                        const SizedBox(width: 14),
                        _link('Engelle', onBlock),
                      ],
                      const Spacer(),
                      if (votes != null) ...[
                        _voteChip('👍', votes!.up, votes!.my == 1, 1),
                        const SizedBox(width: 6),
                        _voteChip('👎', votes!.down, votes!.my == -1, -1),
                      ],
                    ],
                  ),
                if (pending && mine && !reviewer)
                  Row(children: [_link('Sil', onDelete)]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _voteChip(String emoji, int count, bool on, int vote) => InkWell(
    onTap: onVote == null ? null : () => onVote!(vote),
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: on ? Colors.white.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: on ? Colors.white54 : Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        count == 0 ? emoji : '$emoji $count',
        style: TextStyle(
          color: on ? Colors.white : _muted,
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  Widget _link(String text, VoidCallback onTap) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: _muted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

/// Ad soyadın baş harfleri, isme göre sabit renk.
class CommentAvatar extends StatelessWidget {
  const CommentAvatar({super.key, required this.name});

  final String name;

  static const _colors = [
    Color(0xFFB45309),
    Color(0xFF1D4ED8),
    Color(0xFF047857),
    Color(0xFF7C3AED),
    Color(0xFFBE123C),
    Color(0xFF0E7490),
    Color(0xFF4D7C0F),
  ];

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+'));
    final initials = [
      for (final p in parts.take(2))
        if (p.isNotEmpty) p.characters.first,
    ].join().trUpper;
    final color = _colors[name.hashCode.abs() % _colors.length];
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// "Ad Soyad  TAKIM  12 dk"
class CommentAuthorLine extends StatelessWidget {
  const CommentAuthorLine({super.key, required this.comment});

  final NewsComment comment;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    return Wrap(
      spacing: 6,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          c.authorName,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (c.authorTeam != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: _accent().withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              c.authorTeam!.trUpper,
              style: TextStyle(
                color: _accent(),
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        Text(
          _ago(c.createdAt),
          style: const TextStyle(
            color: _muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Sorumlunun kararı: Yayınla / Reddet / Yasakla.
class CommentReviewButtons extends StatelessWidget {
  const CommentReviewButtons({super.key, required this.onReview});

  final void Function(String action) onReview;

  @override
  Widget build(BuildContext context) {
    Widget btn(String text, String action, Color bg, Color fg) => Expanded(
      child: SizedBox(
        height: 34,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          onPressed: () => onReview(action),
          child: Text(
            text,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
          ),
        ),
      ),
    );
    return Row(
      children: [
        btn('Yayınla', 'publish', _green, const Color(0xFF052E16)),
        const SizedBox(width: 6),
        btn('Reddet', 'reject', _card, Colors.white),
        const SizedBox(width: 6),
        btn('Yasakla', 'ban', _red.withValues(alpha: 0.16), _red),
      ],
    );
  }
}

class _ComposeSheet extends StatefulWidget {
  const _ComposeSheet({required this.newsId});

  final String newsId;

  @override
  State<_ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends State<_ComposeSheet> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final status = await NewsTalkService.add(widget.newsId, body);
      if (mounted) Navigator.of(context).pop(status);
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = NewsTalkService.message(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('YORUM YAZ', style: _cond(18).copyWith(letterSpacing: 0.8)),
            const SizedBox(height: 4),
            const Text(
              'Adın ve soyadın yorumla birlikte görünür. Küfür ve hakaret '
              'içeren yorumlar yayınlanmaz.',
              style: TextStyle(color: _muted, fontSize: 12.5, height: 1.35),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              autofocus: true,
              maxLength: 500,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(color: Colors.white, fontSize: 15),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Yorumun…',
                hintStyle: const TextStyle(color: _muted),
                filled: true,
                fillColor: _tile,
                counterStyle: const TextStyle(color: _muted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: _red,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: accent.computeLuminance() > 0.35
                      ? const Color(0xFF04241A)
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(
                        'GÖNDER',
                        style: TextStyle(
                          fontFamily: 'BarlowCondensed',
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          letterSpacing: 0.8,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Turnuvada onay bekleyen yorumlar (admin, kurucu başkan, bölge sorumlusu).
class NewsCommentReviewScreen extends StatefulWidget {
  const NewsCommentReviewScreen({super.key, required this.leagueId});

  final String leagueId;

  static Future<void> open(BuildContext context, String leagueId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'NewsCommentReviewScreen'),
          builder: (_) => NewsCommentReviewScreen(leagueId: leagueId),
        ),
      );

  @override
  State<NewsCommentReviewScreen> createState() =>
      _NewsCommentReviewScreenState();
}

class _NewsCommentReviewScreenState extends State<NewsCommentReviewScreen> {
  List<NewsComment>? _items;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await NewsTalkService.pending(widget.leagueId);
      if (mounted) setState(() => _items = list);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _review(NewsComment c, String action) async {
    try {
      await NewsTalkService.review(c.id, action);
      if (!mounted) return;
      setState(() => _items = [...?_items]..remove(c));
      _snack(
        context,
        action == 'publish' ? 'Yorum yayınlandı.' : 'Yorum reddedildi.',
      );
    } catch (e) {
      if (mounted) _snack(context, NewsTalkService.message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return BandBackPage(
      theme: ActiveTournament.theme.value,
      subtitle: 'Onay Bekleyen Yorumlar',
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: _failed
            ? const Center(
                child: Text(
                  'Yorumlar yüklenemedi.',
                  style: TextStyle(color: _muted),
                ),
              )
            : items == null
            ? const Center(child: CircularProgressIndicator())
            : items.isEmpty
            ? const Center(
                child: Text(
                  'Onay bekleyen yorum yok.',
                  style: TextStyle(color: _muted),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final c = items[i];
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (c.flagReason != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _amber.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              c.flagReason!,
                              style: const TextStyle(
                                color: _amber,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CommentAvatar(name: c.authorName),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CommentAuthorLine(comment: c),
                                  const SizedBox(height: 3),
                                  Text(
                                    c.body,
                                    style: const TextStyle(
                                      color: _soft,
                                      fontSize: 14.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (c.newsTitle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Haber: ${c.newsTitle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        CommentReviewButtons(
                          onReview: (action) => _review(c, action),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Maç önü anketi
// ---------------------------------------------------------------------------

const _pollKeys = ['home', 'draw', 'away'];
const _drawColor = Color(0xFF64748B);

/// Takımın armadaki rengi (yoksa gri-mavi).
Color _teamColor(Map? t, Color fallback) {
  final hex = (t?['color'] ?? '').toString().replaceAll('#', '');
  final v = int.tryParse(hex, radix: 16);
  return v == null || hex.length != 6 ? fallback : Color(0xFF000000 | v);
}

/// Yüzdeler; hiç oy yoksa eşit bölünür.
Map<String, int> _percents(Map<String, int> poll) {
  final total = newsPollTotal(poll);
  if (total == 0) return {for (final k in _pollKeys) k: 33};
  return {for (final k in _pollKeys) k: ((poll[k] ?? 0) * 100 / total).round()};
}

/// Seçeneklerin oranını gösteren ince çubuk (oy yoksa eşit).
class _PollBar extends StatelessWidget {
  const _PollBar({required this.poll, this.height = 8, this.home, this.away});

  final Map<String, int> poll;
  final double height;
  final Map? home;
  final Map? away;

  @override
  Widget build(BuildContext context) {
    final total = newsPollTotal(poll);
    int flex(String k) => total == 0 ? 1 : (poll[k] ?? 0);
    final colors = {
      'home': _accent(),
      'draw': _drawColor,
      'away': _teamColor(away, const Color(0xFF3B82F6)),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final k in _pollKeys)
              if (flex(k) > 0)
                Expanded(
                  flex: flex(k),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    color: colors[k]!.withValues(alpha: total == 0 ? 0.35 : 1),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Maç önü haberinde "Kim kazanır?" kutusu. Maç başlayana kadar oy verilir
/// (değiştirilebilir); sonuçlar baştan görünür, açıkken kısa aralıkla
/// yenilenir. Maç başlamış ve hiç oy yoksa görünmez.
class NewsPollBox extends StatefulWidget {
  const NewsPollBox({super.key, required this.item});

  final NewsItem item;

  @override
  State<NewsPollBox> createState() => _NewsPollBoxState();
}

class _NewsPollBoxState extends State<NewsPollBox> {
  late Map<String, int> _poll = Map.of(widget.item.poll);
  late final bool _open = newsPollOpen(widget.item);
  String? _mine;
  bool _busy = false;
  Timer? _timer;

  String? get _matchId => widget.item.matchId;

  @override
  void initState() {
    super.initState();
    final id = _matchId;
    if (id != null) {
      NewsTalkService.myPick(id).then((v) {
        if (mounted) setState(() => _mine = v);
      }, onError: (_) {});
    }
    _refresh();
    if (_open) {
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    try {
      final p = await NewsTalkService.poll(widget.item.id);
      if (mounted && !_busy) setState(() => _poll = p);
    } catch (_) {}
  }

  Future<void> _vote(String pick) async {
    final id = _matchId;
    if (id == null || _busy) return;
    if (AppSession.of(context).value.user == null) {
      _snack(context, 'Oy vermek için giriş yap.');
      return;
    }
    final before = (_mine, Map.of(_poll));
    setState(() {
      _busy = true;
      final old = _mine;
      if (old != null) _poll[old] = ((_poll[old] ?? 1) - 1).clamp(0, 1 << 30);
      // Seçili kutuya yeniden dokunmak oyu geri alır.
      final next = old == pick ? null : pick;
      if (next != null) _poll[next] = (_poll[next] ?? 0) + 1;
      _mine = next;
    });
    try {
      await NewsTalkService.predict(id, pick);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _mine = before.$1;
        _poll = before.$2;
      });
      _snack(context, NewsTalkService.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = newsPollTotal(_poll);
    if (!_open && total == 0) return const SizedBox.shrink();
    final d = widget.item.autoData;
    final home = d?['home'] is Map ? d!['home'] as Map : null;
    final away = d?['away'] is Map ? d!['away'] as Map : null;
    final pct = _percents(_poll);
    final accent = _accent();
    final foot = total == 0
        ? 'Henüz oy yok · İlk tahmini sen yap'
        : '$total oy${!_open
              ? ''
              : _mine == null
              ? ' · Tahminini seç'
              : ' · Değiştirmek için başka kutuya, geri almak için aynı kutuya dokun'}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A2A46), Color(0xFF141F33)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'KİM KAZANIR?',
                style: _cond(17).copyWith(letterSpacing: 0.8),
              ),
              const Spacer(),
              if (_open) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: _green,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'CANLI',
                  style: TextStyle(
                    color: _green,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ] else
                const Text(
                  'OYLAMA KAPANDI',
                  style: TextStyle(
                    color: _amber,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final k in _pollKeys) ...[
                  if (k != 'home') const SizedBox(width: 6),
                  Expanded(
                    child: _PollChoice(
                      team: k == 'home'
                          ? home
                          : k == 'away'
                          ? away
                          : null,
                      label: k == 'draw'
                          ? 'Berabere'
                          : ((k == 'home' ? home : away)?['name'] ?? '')
                                .toString(),
                      percent: pct[k]!,
                      selected: _mine == k,
                      accent: accent,
                      onTap: _open ? () => _vote(k) : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          _PollBar(poll: _poll, height: 8, home: home, away: away),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  foot,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              // Tahmin verenler: admin, kurucu başkan, bölge sorumlusu.
              if (total > 0 && _canSeePeople)
                InkWell(
                  onTap: () => _showPeople(home, away),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      'Kimler? ›',
                      style: TextStyle(
                        color: accent,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  bool get _canSeePeople {
    final s = AppSession.of(context).value;
    return s.user != null && s.canSharePosters(widget.item.tournamentId);
  }

  Future<void> _showPeople(Map? home, Map? away) async {
    String label(Object? pick) => switch (pick) {
      'home' => (home?['name'] ?? 'Ev sahibi').toString(),
      'away' => (away?['name'] ?? 'Deplasman').toString(),
      _ => 'Berabere',
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _ReactionPeopleSheet(
        title: 'TAHMİN EDENLER',
        future: NewsTalkService.predictionPeople(widget.item.id),
        lead: (r) => SizedBox(
          width: 86,
          child: Text(
            label(r['pick']),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _amber,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _PollChoice extends StatelessWidget {
  const _PollChoice({
    required this.team,
    required this.label,
    required this.percent,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final Map? team;
  final String label;
  final int percent;
  final bool selected;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final logo = (team?['logo'] ?? '').toString().trim();
    final Widget mark;
    if (team == null) {
      mark = Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0xFF334155),
          shape: BoxShape.circle,
        ),
        child: Text('X', style: _cond(15)),
      );
    } else if (logo.isNotEmpty) {
      mark = WebSafeImage(
        url: logo,
        width: 30,
        height: 30,
        fit: BoxFit.contain,
      );
    } else {
      final words = label.trim().split(RegExp(r'\s+'));
      final initials = words
          .take(2)
          .map((w) => w.isEmpty ? '' : w.characters.first)
          .join()
          .trUpper;
      mark = Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _teamColor(team, const Color(0xFF475569)),
          shape: BoxShape.circle,
        ),
        child: Text(initials, style: _cond(12)),
      );
    }
    return Material(
      color: selected ? accent.withValues(alpha: 0.12) : _tile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected
            ? BorderSide(color: accent, width: 2)
            : BorderSide(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
          child: Column(
            children: [
              mark,
              const SizedBox(height: 6),
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '%$percent',
                style: _cond(
                  26,
                  color: selected ? accent : Colors.white,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (selected) ...[
                const SizedBox(height: 3),
                Text(
                  'SENİN OYUN',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Maç sonucu haberinde anketin sonucu: tribün bildi mi. Ankette oy yoksa
/// görünmez.
class _PollVerdict extends StatefulWidget {
  const _PollVerdict({required this.item});

  final NewsItem item;

  @override
  State<_PollVerdict> createState() => _PollVerdictState();
}

class _PollVerdictState extends State<_PollVerdict> {
  String? _mine;

  @override
  void initState() {
    super.initState();
    final id = widget.item.matchId;
    if (id != null && newsPollTotal(widget.item.poll) > 0) {
      NewsTalkService.myPick(id).then((v) {
        if (mounted) setState(() => _mine = v);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final poll = widget.item.poll;
    final total = newsPollTotal(poll);
    final d = widget.item.autoData;
    final hs = (d?['hs'] as num?)?.toInt();
    final as = (d?['as'] as num?)?.toInt();
    if (total == 0 || hs == null || as == null) return const SizedBox.shrink();
    final result = hs > as
        ? 'home'
        : hs < as
        ? 'away'
        : 'draw';
    String name(String k) => k == 'draw'
        ? 'beraberlik'
        : (((d?[k] as Map?)?['name']) ?? '').toString();
    final sorted = [..._pollKeys]
      ..sort((a, b) => (poll[b] ?? 0).compareTo(poll[a] ?? 0));
    final top = sorted.first;
    final split = (poll[sorted[1]] ?? 0) == (poll[top] ?? 0);
    final right = poll[result] ?? 0;
    final pct = ((poll[top] ?? 0) * 100 / total).round();
    final knew = !split && top == result;
    final text = split
        ? 'Tribün ikiye bölünmüştü. $right kişi doğru tahmin etti.'
        : 'Tribünün çoğu (%$pct) ${name(top)} dedi ve '
              '${knew ? 'bildi' : 'yanıldı'}. $right kişi doğru tahmin etti.';
    final color = knew ? _green : _amber;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'TAHMİN',
                  style: _cond(15, color: color).copyWith(letterSpacing: 0.8),
                ),
                const Spacer(),
                Text(
                  '$total oy',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              text,
              style: const TextStyle(
                color: _soft,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
            if (_mine != null) ...[
              const SizedBox(height: 4),
              Text(
                _mine == result ? 'Sen de bildin ✓' : 'Bu sefer olmadı',
                style: TextStyle(
                  color: _mine == result ? _green : _muted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// İlk yorumdan önce gösterilen yorum kuralları.
class _TermsSheet extends StatelessWidget {
  const _TermsSheet();

  static const _rules = [
    'Küfür, hakaret ve aşağılama yok.',
    'Irk, din, cinsiyet, memleket ya da takım üzerinden nefret söylemi yok.',
    'Telefon, adres gibi kişisel bilgi, reklam ve bağlantı paylaşma.',
    'Hakeme, oyunculara ve yöneticilere saygılı ol: eleştiri serbest, '
        'hakaret değil.',
    'Kurallara uymayan yorumlar kaldırılır; tekrarında yorum yazman '
        'kapatılır.',
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'YORUM KURALLARI',
              style: _cond(20).copyWith(letterSpacing: 0.8),
            ),
            const SizedBox(height: 12),
            for (final r in _rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6, right: 10),
                      child: Icon(Icons.circle, size: 6, color: _muted),
                    ),
                    Expanded(
                      child: Text(
                        r,
                        style: const TextStyle(
                          color: _soft,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            const Text(
              'Yorumunda futbolcu profilindeki adın ve soyadın görünür. '
              'Uygunsuz bir yorumu şikâyet edebilir, yazanı engelleyebilirsin.',
              style: TextStyle(color: _muted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _accent(),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                'Kabul ediyorum',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç', style: TextStyle(color: _muted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Engellediğim kişiler; engel buradan kaldırılır.
class _BlocksSheet extends StatefulWidget {
  const _BlocksSheet({required this.initial});

  final Map<String, String> initial;

  @override
  State<_BlocksSheet> createState() => _BlocksSheetState();
}

class _BlocksSheetState extends State<_BlocksSheet> {
  late final Map<String, String> _list = Map.of(widget.initial);
  final Set<String> _busy = {};

  Future<void> _unblock(String id) async {
    setState(() => _busy.add(id));
    try {
      await NewsTalkService.unblock(id);
      if (mounted) setState(() => _list.remove(id));
    } catch (e) {
      if (mounted) _snack(context, NewsTalkService.message(e));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'ENGELLEDİKLERİN',
              style: _cond(20).copyWith(letterSpacing: 0.8),
            ),
            const SizedBox(height: 6),
            const Text(
              'Bu kişilerin yorumlarını görmüyorsun.',
              style: TextStyle(color: _muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            if (_list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Engellediğin kimse yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted),
                ),
              ),
            for (final e in _list.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.value.isEmpty ? 'İsimsiz' : e.value,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _busy.contains(e.key)
                          ? null
                          : () => _unblock(e.key),
                      child: const Text('Engeli kaldır'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
