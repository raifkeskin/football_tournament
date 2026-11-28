import 'package:flutter/material.dart';

import '../../../core/services/photo_cutouts.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../screens/basket_match_screen.dart';
import '../screens/basket_player_screen.dart';
import '../services/basketball_service.dart';

/// Basketbol 5'li diziliş: yarım saha üzerinde ilk 5 (PG, SG, SF, PF, C),
/// altında yedekler. Yönetici ilk 5'i mevki mevki seçer.
class BasketLineupView extends StatefulWidget {
  const BasketLineupView({
    super.key,
    required this.data,
    required this.canEdit,
    required this.onChanged,
  });

  final BasketMatchData data;
  final bool canEdit;
  final VoidCallback onChanged;

  @override
  State<BasketLineupView> createState() => _BasketLineupViewState();
}

class _BasketLineupViewState extends State<BasketLineupView> {
  bool _home = true;

  /// Sahada mevkinin yeri (yarım saha; pota altta).
  static const _spot = {
    'PG': Offset(0.50, 0.16),
    'SG': Offset(0.84, 0.36),
    'SF': Offset(0.16, 0.36),
    'PF': Offset(0.72, 0.68),
    'C': Offset(0.30, 0.74),
  };

  BasketMatchData get d => widget.data;

  String get _teamId => _home ? d.match.homeTeamId : d.match.awayTeamId;
  BasketTeam? get _team => _home ? d.home : d.away;

  @override
  Widget build(BuildContext context) {
    final players = d.playersOf(_teamId);
    final byId = {for (final p in players) p.id: p};
    final starters = d.startersOf(_teamId);
    final onCourt = {for (final s in starters) s.playerId};
    final bench = [
      for (final p in players)
        if (!onCourt.contains(p.id)) p,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
      children: [
        BasketTeamSwitch(
          home: d.home,
          away: d.away,
          homeSelected: _home,
          onChanged: (h) => setState(() => _home = h),
        ),
        const SizedBox(height: 12),
        Text(
          'İLK 5',
          style: TextStyle(
            color: kAdminAccent,
            fontWeight: FontWeight.w800,
            fontSize: 12,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 0.94,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              final h = box.maxHeight;
              return Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: CustomPaint(painter: _CourtPainter()),
                    ),
                  ),
                  if (starters.isEmpty)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'İlk 5 girilmedi',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  for (final s in starters)
                    if (byId[s.playerId] != null)
                      Positioned(
                        left:
                            (_spot[s.pos] ?? const Offset(0.5, 0.5)).dx * w -
                            44,
                        top:
                            (_spot[s.pos] ?? const Offset(0.5, 0.5)).dy * h -
                            30,
                        width: 88,
                        child: _Marker(
                          player: byId[s.playerId]!,
                          pos: s.pos,
                          color: _teamColor(_team),
                          points: d.playerPoints(s.playerId),
                          showPoints: d.events.isNotEmpty,
                        ),
                      ),
                ],
              );
            },
          ),
        ),
        if (widget.canEdit) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _edit(players),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: Text(starters.isEmpty ? 'İLK 5\'İ GİR' : 'İLK 5\'İ DÜZENLE'),
            style: OutlinedButton.styleFrom(
              foregroundColor: kAdminAccent,
              side: BorderSide(color: kAdminAccent.withValues(alpha: 0.6)),
              minimumSize: const Size.fromHeight(44),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'YEDEKLER',
          style: TextStyle(
            color: kAdminAccent,
            fontWeight: FontWeight.w800,
            fontSize: 12,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        if (bench.isEmpty)
          const Text('—', style: TextStyle(color: Colors.white38))
        else
          for (final p in bench)
            BasketPlayerTile(
              player: p,
              trailing: d.events.isEmpty
                  ? null
                  : Text(
                      '${d.playerPoints(p.id)} SAY',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
      ],
    );
  }

  static Color _teamColor(BasketTeam? t) {
    final v = (t?.color ?? '').trim();
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v)) {
      return const Color(0xFF2563EB);
    }
    return Color(int.parse('FF${v.substring(1)}', radix: 16));
  }

  /// İlk 5 seçimi: her mevki için bir oyuncu (aynı oyuncu iki mevkide olmaz).
  Future<void> _edit(List<BasketPlayer> players) async {
    final current = {for (final s in d.startersOf(_teamId)) s.pos: s.playerId};
    final result = await showModalBottomSheet<Map<String, String?>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (c) => _StartersEditor(players: players, initial: current),
    );
    if (result == null) return;
    final list = [
      for (final pos in BasketPos.all)
        if (result[pos] != null) BasketStarter(result[pos]!, pos),
    ];
    try {
      await BasketballService.saveStarters(
        d.match.id,
        home: _home,
        starters: list,
      );
      if (_home) {
        d.homeStarters = list;
      } else {
        d.awayStarters = list;
      }
      setState(() {});
      widget.onChanged();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('İlk 5 kaydedilemedi.')));
      }
    }
  }
}

class _Marker extends StatelessWidget {
  const _Marker({
    required this.player,
    required this.pos,
    required this.color,
    required this.points,
    required this.showPoints,
  });

  final BasketPlayer player;
  final String pos;
  final Color color;
  final int points;
  final bool showPoints;

  static const _nameShadow = [
    Shadow(color: Colors.black87, blurRadius: 3, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    PhotoCutouts.ensureLoaded();
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: PhotoCutouts.map,
      builder: (context, map, _) => _build(context, map),
    );
  }

  Widget _build(BuildContext context, Map<String, String> map) {
    final photo = (player.photoUrl ?? '').trim();
    final c = photo.isEmpty || !PhotoCutouts.visible(context)
        ? null
        : map[photo];
    final cutout = (c ?? '').isEmpty ? null : c;
    return GestureDetector(
      onTap: () => BasketPlayerScreen.open(context, player),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              if (cutout != null)
                // Dekupe: arka plansız oyuncu, altında forma numarası rozeti.
                SizedBox(
                  width: 56,
                  height: 62,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned.fill(
                        child: WebSafeImage(url: cutout, fit: BoxFit.contain),
                      ),
                      Positioned(
                        left: -4,
                        bottom: 0,
                        child: Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: Text(
                            '${player.jersey ?? ''}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [
                      BoxShadow(color: Colors.black45, blurRadius: 6),
                    ],
                  ),
                  child: Text(
                    '${player.jersey ?? ''}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ),
              if (showPoints)
                Positioned(
                  right: -14,
                  top: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white38),
                    ),
                    child: Text(
                      '$points',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          // Futbol dizilişiyle aynı: ad kalın, altında soyad ince büyük harf.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (player.name.trim().isNotEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      player.name.trim(),
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        shadows: _nameShadow,
                      ),
                    ),
                  ),
                if (player.surname.trim().isNotEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      player.surname.trim().trUpper,
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                        height: 1.1,
                        letterSpacing: 0.2,
                        shadows: _nameShadow,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            pos,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              shadows: [Shadow(color: Colors.black, blurRadius: 3)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Yarım saha (pota altta): parke, boyalı alan, serbest atış çemberi,
/// üçlük çizgisi, pota.
class _CourtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final floor = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFB7793F), Color(0xFFC98C4F)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, floor);
    // Parke çizgileri.
    final plank = Paint()
      ..color = Colors.black.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var x = 0.0; x < w; x += w / 14) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), plank);
    }
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    final m = w * 0.04;
    canvas.drawRect(Rect.fromLTRB(m, m, w - m, h - m), line);
    // Orta saha çemberi (üstte yarım).
    canvas.drawArc(
      Rect.fromCircle(center: Offset(w / 2, m), radius: w * 0.14),
      0,
      3.14159,
      false,
      line,
    );
    // Boyalı alan.
    final keyW = w * 0.34;
    final keyTop = h * 0.56;
    final keyRect = Rect.fromLTRB(
      (w - keyW) / 2,
      keyTop,
      (w + keyW) / 2,
      h - m,
    );
    canvas.drawRect(
      keyRect,
      Paint()..color = kAdminAccent.withValues(alpha: 0.35),
    );
    canvas.drawRect(keyRect, line);
    // Serbest atış çemberi.
    canvas.drawCircle(Offset(w / 2, keyTop), keyW / 2, line);
    // Üçlük çizgisi: kenarlarda düz, ortada yay.
    final hoop = Offset(w / 2, h - m - h * 0.08);
    final r3 = w * 0.42;
    final sideX1 = w / 2 - r3;
    final sideX2 = w / 2 + r3;
    canvas.drawLine(Offset(sideX1, h - m), Offset(sideX1, hoop.dy), line);
    canvas.drawLine(Offset(sideX2, h - m), Offset(sideX2, hoop.dy), line);
    canvas.drawArc(
      Rect.fromCircle(center: hoop, radius: r3),
      3.14159,
      3.14159,
      false,
      line,
    );
    // Pota ve panya.
    canvas.drawLine(
      Offset(w / 2 - w * 0.07, h - m - h * 0.035),
      Offset(w / 2 + w * 0.07, h - m - h * 0.035),
      line..strokeWidth = 3,
    );
    canvas.drawCircle(
      hoop,
      w * 0.03,
      Paint()
        ..color = const Color(0xFFEA580C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// İlk 5 seçici: beş mevki satırı, her birinde oyuncu açılır listesi
/// (o mevkideki oyuncular önce).
class _StartersEditor extends StatefulWidget {
  const _StartersEditor({required this.players, required this.initial});

  final List<BasketPlayer> players;
  final Map<String, String> initial;

  @override
  State<_StartersEditor> createState() => _StartersEditorState();
}

class _StartersEditorState extends State<_StartersEditor> {
  late final Map<String, String?> _sel = {
    for (final pos in BasketPos.all) pos: widget.initial[pos],
  };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'İlk 5',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            for (final pos in BasketPos.all) _row(pos),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
                minimumSize: const Size.fromHeight(46),
              ),
              onPressed: () => Navigator.pop(context, _sel),
              child: const Text(
                'KAYDET',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String pos) {
    final taken = {
      for (final e in _sel.entries)
        if (e.key != pos && e.value != null) e.value!,
    };
    final options =
        [
          for (final p in widget.players)
            if (!taken.contains(p.id)) p,
        ]..sort((a, b) {
          final am = a.position == pos ? 0 : 1;
          final bm = b.position == pos ? 0 : 1;
          if (am != bm) return am - bm;
          return (a.jersey ?? 999).compareTo(b.jersey ?? 999);
        });
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pos,
                  style: TextStyle(
                    color: kAdminAccent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  BasketPos.names[pos]!,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                isExpanded: true,
                value: _sel[pos],
                dropdownColor: const Color(0xFF1E293B),
                hint: const Text(
                  'Seç',
                  style: TextStyle(color: Colors.white38),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('—', style: TextStyle(color: Colors.white54)),
                  ),
                  for (final p in options)
                    DropdownMenuItem<String?>(
                      value: p.id,
                      child: Text(
                        '${p.jersey ?? ''}  ${p.fullName}'
                        '${(p.position ?? '').isNotEmpty ? '  (${p.position})' : ''}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _sel[pos] = v),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
