import 'package:flutter/material.dart';

import '../../core/services/app_accent.dart';
import 'my_clips_screen.dart';
import 'user_clip_screen.dart';
import 'user_clips_service.dart';

/// Sana Özel kartında GEÇEN MAÇ'ın altındaki ince satır: "Maçtan Kesit Al ·
/// 1 gün 20 sa kaldı · 2 hakkın var ›". Kesit alınamıyorsa görünmez; süre
/// dolduysa ya da hak bittiyse ve kesiti varsa "Kesitlerim".
class UserClipRow extends StatefulWidget {
  const UserClipRow({super.key, required this.matchId, required this.title});

  final String matchId;
  final String title;

  @override
  State<UserClipRow> createState() => _UserClipRowState();
}

class _UserClipRowState extends State<UserClipRow> {
  late UserClipStatus? _s = UserClips.cached(widget.matchId);

  @override
  void initState() {
    super.initState();
    _load();
    UserClips.changed.addListener(_reload);
  }

  @override
  void didUpdateWidget(UserClipRow old) {
    super.didUpdateWidget(old);
    if (old.matchId != widget.matchId) {
      _s = UserClips.cached(widget.matchId);
      _load();
    }
  }

  @override
  void dispose() {
    UserClips.changed.removeListener(_reload);
    super.dispose();
  }

  void _reload() => _load(fresh: true);

  Future<void> _load({bool fresh = false}) async {
    final id = widget.matchId;
    final s = await UserClips.status(id, fresh: fresh);
    if (mounted && id == widget.matchId) setState(() => _s = s);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final open = s.ok && (s.left > 0);
    if (!open && s.used == 0) return const SizedBox.shrink();
    final green = AppAccent.light;
    final title = open ? 'Maçtan Kesit Al' : 'Kesitlerim';
    final sub = s.ok ? s.leftText : '';
    final trail = !s.ok
        ? ''
        : s.unlimited
        ? 'Sınırsız'
        : s.left > 0
        ? '${s.left} hakkın var'
        : 'Hakkın kalmadı';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () async {
            if (open) {
              await UserClipScreen.open(
                context,
                matchId: widget.matchId,
                title: widget.title,
                status: s,
              );
            } else {
              await MyClipsScreen.open(context);
            }
            if (mounted) _load(fresh: true);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.content_cut_rounded, size: 17, color: green),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                    ],
                  ),
                ),
                if (trail.isNotEmpty)
                  Text(
                    trail,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: green,
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: Color(0xFF94A3B8),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
