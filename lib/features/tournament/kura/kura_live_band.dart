import 'dart:async';

import 'package:flutter/material.dart';

import 'kura_screen.dart';
import 'kura_service.dart';

/// Play-Off sekmesinde süren canlı kura bandı ("CANLI KURA · İzle").
/// Şimdilik kuraları yalnız yetkililer görür; sunucu başkasına boş döner.
class KuraLiveBand extends StatefulWidget {
  const KuraLiveBand({
    super.key,
    required this.seasonId,
    required this.bracketId,
  });

  final String seasonId;
  final String bracketId;

  @override
  State<KuraLiveBand> createState() => _KuraLiveBandState();
}

class _KuraLiveBandState extends State<KuraLiveBand> {
  Map<String, dynamic>? _kura;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void didUpdateWidget(covariant KuraLiveBand old) {
    super.didUpdateWidget(old);
    if (old.bracketId != widget.bracketId) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await KuraService.live(widget.seasonId);
    if (!mounted) return;
    final k = list
        .where((m) => '${m['bracket_id']}' == widget.bracketId)
        .firstOrNull;
    setState(() => _kura = k);
  }

  @override
  Widget build(BuildContext context) {
    final k = _kura;
    if (k == null) return const SizedBox.shrink();
    final prova = k['mode'] != 'real';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xFF3B0D12),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await KuraScreen.open(context, '${k['id']}');
            _load();
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x99EF4444)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Text(
                    'CANLI KURA',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${prova ? 'Prova · ' : ''}${k['step']}/${k['total']} top çekildi',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
                const Text(
                  'İzle',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
