import 'package:football_tournament/features/auth/signup_gate.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../../team/screens/team_squad_screen.dart';
import '../screens/basket_match_screen.dart';
import '../services/basketball_service.dart';

/// Basketbol maç başlığı (futbol maç detayıyla aynı dil): takım renkleri
/// kenarlardan ortaya koyulaşır, silik parke çizgileri, alt köşeler yuvarlak.
/// Ortada skor; altında durum kapsülü (CANLI / MS / tarih) ve canlıda
/// çeyrek ("1. Çeyrek") ayrı satırda.
class BasketMatchHero extends StatelessWidget {
  const BasketMatchHero({super.key, required this.data});

  final BasketMatchData data;

  static const _shadow = [
    Shadow(color: Colors.black, blurRadius: 10, offset: Offset(0, 2)),
    Shadow(color: Colors.black87, blurRadius: 3),
  ];

  static String _trDate(String ymd) {
    final p = ymd.split('-');
    if (p.length != 3) return ymd;
    return '${p[2]}.${p[1]}.${p[0]}';
  }

  String _quarterText(BasketMatchData d) {
    final q = d.quarter < 1 ? 1 : d.quarter;
    final n = d.rules.quarters;
    return q <= n ? '$q. Çeyrek' : (q - n == 1 ? 'Uzatma' : 'Uzatma ${q - n}');
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final m = d.match;
    final sides = matchSideColors(
      homeFirst: d.home?.color,
      homeSecond: d.home?.color2,
      awayFirst: d.away?.color,
      awaySecond: d.away?.color2,
      fallback: const Color(0xFF9A3412),
    );
    final started = d.isLive || d.isFinished || d.events.isNotEmpty;
    final hs = d.score(m.homeTeamId);
    final as = d.score(m.awayTeamId);
    final date = [
      if ((m.matchDate ?? '').isNotEmpty) _trDate(m.matchDate!),
      if ((m.matchTime ?? '').isNotEmpty) m.matchTime!,
    ].join(' · ');
    final String status;
    if (d.isFinished) {
      status = 'MAÇ SONU';
    } else if (d.isLive) {
      status = 'CANLI';
    } else {
      status = date;
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _HeroPainter(sides),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
          child: Column(
            children: [
              if (started && date.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    date,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                      shadows: _shadow,
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Side(team: d.home, seasonId: m.seasonId),
                  ),
                  SizedBox(
                    width: 132,
                    child: Column(
                      children: [
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            started ? '$hs - $as' : 'VS',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              height: 1,
                              fontFeatures: [FontFeature.tabularFigures()],
                              shadows: _shadow,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: d.isLive
                                ? const Color(0xFFDC2626)
                                : Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            status,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        // Çeyrek alt satırda, tam yazı.
                        if (d.isLive) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${_quarterText(d)} · ',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  shadows: _shadow,
                                ),
                              ),
                              // Maç saati (canlı geri sayar).
                              BasketClockText(
                                data: d,
                                style: TextStyle(
                                  color: d.clockRunning
                                      ? Colors.white
                                      : const Color(0xFFFBBF24),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  shadows: _shadow,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: _Side(team: d.away, seasonId: m.seasonId),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.team, required this.seasonId});

  final BasketTeam? team;
  final String seasonId;

  @override
  Widget build(BuildContext context) {
    final t = team;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Logoya / ada dokununca takımın sayfası.
      onTap: t == null
          ? null
          : () async {
              // Misafir takım sayfasına gidemez: kayıt penceresi.
              if (await signupGate(context, kind: GateKind.team) ||
                  !context.mounted) {
                return;
              }
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'TeamSquadScreen'),
                  builder: (_) => TeamSquadScreen(
                    teamId: t.id,
                    tournamentId: seasonId,
                    teamName: t.name,
                    teamLogoUrl: t.logoUrl,
                  ),
                ),
              );
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          t != null && t.logoUrl.isNotEmpty
              ? WebSafeImage(
                  url: t.logoUrl,
                  width: 46,
                  height: 46,
                  fit: BoxFit.contain,
                )
              : TeamCrest(team: t, size: 46),
          const SizedBox(height: 4),
          Text(
            t?.name ?? '—',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 14,
              height: 1.15,
              shadows: BasketMatchHero._shadow,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPainter extends CustomPainter {
  const _HeroPainter(this.sides);

  final MatchSideColors sides;

  static const _stripe = 4.0;
  static const _dark = Color(0xFF0F172A);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height - _stripe;
    final rect = Rect.fromLTWH(0, 0, w, h);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-1, -0.27),
          end: const Alignment(1, 0.27),
          colors: [
            sides.home,
            Color.lerp(sides.home, _dark, 0.55)!,
            _dark,
            Color.lerp(sides.away, _dark, 0.55)!,
            sides.away,
          ],
          stops: const [0.0, 0.3, 0.5, 0.7, 1.0],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.35),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.35),
          ],
          stops: const [0.0, 0.4, 1.0],
        ).createShader(rect),
    );
    // Parke çizgileri: orta çizgi, orta daire, iki boyalı alan ve üçlük yayı.
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.09)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final cy = h * 0.55;
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), line);
    canvas.drawCircle(Offset(w / 2, cy), h * 0.2, line);
    final keyW = w * 0.14, keyH = h * 0.42;
    canvas.drawRect(Rect.fromLTWH(-2, cy - keyH / 2, keyW, keyH), line);
    canvas.drawRect(
      Rect.fromLTWH(w - keyW + 2, cy - keyH / 2, keyW, keyH),
      line,
    );
    final r3 = h * 0.62;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(0, cy), radius: r3),
      -1.25,
      2.5,
      false,
      line,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(w, cy), radius: r3),
      3.14159 - 1.25,
      2.5,
      false,
      line,
    );
    // Alt şerit: iki takımın ikinci renkleri.
    canvas.drawRect(
      Rect.fromLTWH(0, h, w / 2, _stripe),
      Paint()..color = sides.homeStripe,
    );
    canvas.drawRect(
      Rect.fromLTWH(w / 2, h, w / 2, _stripe),
      Paint()..color = sides.awayStripe,
    );
  }

  @override
  bool shouldRepaint(_HeroPainter old) => old.sides != sides;
}
