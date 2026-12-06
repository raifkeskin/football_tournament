import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/widgets/admin_form.dart' show kAdminMuted;
import '../../core/widgets/admin_page.dart';
import '../auth/signup_gate.dart';
import 'week_goals_service.dart';

/// Golün yorumları: liste (en yeni üstte) + yazma alanı. Misafir okur,
/// yazmak için kayıt penceresi açılır. Kendi yorumunu ya da (maç sorumlusu)
/// herhangi bir yorumu silmek / şikâyet etmek için yoruma basılı tut.
Future<void> showGoalComments(BuildContext context, {required WeekGoal goal}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF141E31),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _CommentsSheet(goal: goal),
  );
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.goal});

  final WeekGoal goal;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _input = TextEditingController();
  List<GoalComment>? _list;
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await WeekGoalsService.comments(widget.goal.id);
      if (mounted) setState(() => _list = l);
    } catch (e) {
      if (mounted) setState(() => _error = 'Yorumlar yüklenemedi.');
    }
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    if (await signupGate(
      context,
      kind: GateKind.social,
      title: 'Yorum yazmak için kayıt ol',
      message: 'Gollere ve önemli anlara yorum yaz, beğen, videolarını paylaş.',
    )) {
      return;
    }
    setState(() => _sending = true);
    try {
      final status = await WeekGoalsService.addComment(widget.goal, body);
      _input.clear();
      FocusManager.instance.primaryFocus?.unfocus();
      if (status == 'pending' && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Yorumun incelendikten sonra yayınlanacak.'),
          ),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$e'
                  .replaceFirst(RegExp(r'^.*?message: '), '')
                  .replaceFirst(RegExp(r', code:.*$'), ''),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _menu(GoalComment c) async {
    final me = AppSession.of(context).value.user?.id;
    final mine = me != null && me == c.userId;
    if (me == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1A2740),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.white),
              title: Text(
                mine ? 'Yorumumu sil' : 'Yorumu sil (sorumlu)',
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
            if (!mine)
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: Colors.white),
                title: const Text(
                  'Şikâyet et',
                  style: TextStyle(color: Colors.white),
                ),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
            if (!mine)
              ListTile(
                leading: const Icon(Icons.block, color: Colors.white),
                title: const Text(
                  'Kullanıcıyı Engelle',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Yorumlarını artık görmezsin; yorum ayrıca şikâyet edilir.',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (choice == 'delete') {
        await WeekGoalsService.deleteComment(widget.goal, c);
        await _load();
      } else if (choice == 'block') {
        await WeekGoalsService.block(c);
        await _load();
        messenger.showSnackBar(
          const SnackBar(content: Text('Kullanıcı engellendi.')),
        );
      } else {
        await WeekGoalsService.report(c);
        messenger.showSnackBar(
          const SnackBar(content: Text('Şikâyetin alındı.')),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('İşlem yapılamadı.')),
      );
    }
  }

  String _ago(DateTime? t) {
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'şimdi';
    if (d.inMinutes < 60) return '${d.inMinutes} dk';
    if (d.inHours < 24) return '${d.inHours} sa';
    return '${d.inDays} g';
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final list = _list;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  const Text(
                    'Yorumlar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${widget.goal.minuteText} ${widget.goal.who}'.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kAdminMuted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: kAdminMuted),
                      ),
                    )
                  : list == null
                  ? Center(
                      child: CircularProgressIndicator(color: kAdminAccent),
                    )
                  : list.isEmpty
                  ? const Center(
                      child: Text(
                        'İlk yorumu sen yaz.',
                        style: TextStyle(color: kAdminMuted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final c = list[i];
                        return GestureDetector(
                          onLongPress: () => _menu(c),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: c.author,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (c.team.isNotEmpty)
                                      TextSpan(text: '  ${c.team}'),
                                    TextSpan(text: '  · ${_ago(c.createdAt)}'),
                                    if (c.status == 'pending')
                                      const TextSpan(
                                        text: '  · incelemede',
                                        style: TextStyle(
                                          color: Color(0xFFF2C14E),
                                        ),
                                      ),
                                  ],
                                ),
                                style: const TextStyle(
                                  color: kAdminMuted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                c.body,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1, color: Colors.white12),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 4,
                        style: const TextStyle(color: Colors.white),
                        onTap: () async {
                          if (isGuest(context)) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            await signupGate(
                              context,
                              kind: GateKind.social,
                              title: 'Yorum yazmak için kayıt ol',
                              message:
                                  'Gollere ve önemli anlara yorum yaz, '
                                  'beğen, videolarını paylaş.',
                            );
                          }
                        },
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: isGuest(context)
                              ? 'Yorum yazmak için kayıt ol'
                              : 'Yorum yaz…',
                          hintStyle: const TextStyle(color: kAdminMuted),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _sending ? null : _send,
                      icon: _sending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(Icons.send_rounded, color: kAdminAccent),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
