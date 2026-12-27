import 'package:flutter/material.dart';

import '../../billing/premium_gate.dart';
import '../../../core/utils/friendly_error.dart';
import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/match_event_icons.dart';
import '../../../core/widgets/mp4_clip_page.dart';
import '../../../core/widgets/youtube_player_page.dart';
import '../../team/widgets/squad_popups.dart';
import '../models/match.dart';
import '../services/match_highlight_service.dart';
import '../utils/minute_label.dart';
import 'key_moment_service.dart';
import '../../../core/services/app_style.dart';
import '../../../core/services/app_session.dart';
import '../../../core/services/app_settings.dart';

/// Türün rengi (sunucudaki '#RRGGBB'; yoksa sarı).
Color keyMomentColor(String? hex) =>
    parseHexColor(hex) ?? const Color(0xFFFBBF24);

/// Türün ikonu. Anahtarlar app_settings.moment_types'taki `icon` alanı;
/// bilinmeyen anahtar yıldız olur (yeni tür sürüm beklemeden görünür).
class KeyMomentIcon extends StatelessWidget {
  const KeyMomentIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 16,
  });

  final String icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    switch (icon) {
      case 'redcard':
        return SizedBox.square(
          dimension: size,
          child: Center(child: RefereeCardIcon.red(height: size * 0.95)),
        );
      case 'post':
      case 'miss':
      case 'penalty':
        return CustomPaint(
          size: Size.square(size),
          painter: _MomentPainter(icon, color),
        );
    }
    final data = switch (icon) {
      'glove' => Icons.back_hand_rounded,
      'card' => Icons.style_rounded,
      'whistle' => Icons.sports_rounded,
      'shield' => Icons.shield_rounded,
      'bolt' => Icons.bolt_rounded,
      'flag' => Icons.flag_rounded,
      _ => Icons.star_rounded,
    };
    return Icon(data, size: size, color: color);
  }
}

class _MomentPainter extends CustomPainter {
  _MomentPainter(this.kind, this.color);

  final String kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.11
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    if (kind == 'penalty') {
      // Penaltı noktası + çarpı (kaçan penaltı).
      canvas.drawCircle(Offset(w * 0.5, w * 0.82), w * 0.11, fill);
      final x = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.13
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(w * 0.24, w * 0.12),
        Offset(w * 0.76, w * 0.62),
        x,
      );
      canvas.drawLine(
        Offset(w * 0.76, w * 0.12),
        Offset(w * 0.24, w * 0.62),
        x,
      );
      return;
    }
    if (kind == 'post') {
      // Kale çerçevesi + direğe çarpan top.
      final p = Path()
        ..moveTo(w * 0.14, w * 0.9)
        ..lineTo(w * 0.14, w * 0.16)
        ..lineTo(w * 0.86, w * 0.16)
        ..lineTo(w * 0.86, w * 0.9);
      canvas.drawPath(p, stroke);
      canvas.drawCircle(Offset(w * 0.66, w * 0.38), w * 0.14, fill);
    } else {
      // Hedef + dışına düşen top (kıl payı).
      canvas.drawCircle(Offset(w * 0.45, w * 0.55), w * 0.36, stroke);
      canvas.drawCircle(
        Offset(w * 0.45, w * 0.55),
        w * 0.14,
        stroke..strokeWidth = w * 0.09,
      );
      canvas.drawCircle(Offset(w * 0.86, w * 0.16), w * 0.12, fill);
    }
  }

  @override
  bool shouldRepaint(_MomentPainter old) =>
      old.kind != kind || old.color != color;
}

/// Türün küçük ikon kutusu (renkli zemin).
class KeyMomentBadge extends StatelessWidget {
  const KeyMomentBadge({super.key, required this.moment, this.size = 24});

  final KeyMoment moment;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = keyMomentColor(moment.typeColor);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.15),
        borderRadius: AppStyle.r(7),
      ),
      alignment: Alignment.center,
      child: KeyMomentIcon(icon: moment.typeIcon, color: c, size: size * 0.66),
    );
  }
}

/// Tür etiketi: kullanıcıya görünen ad; admin sayfasında ([detail]) asıl tür.
Widget _typeTag(KeyMoment m, {bool dropdown = false, bool detail = false}) {
  final c = keyMomentColor(m.typeColor);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.15),
      borderRadius: AppStyle.r(5),
    ),
    child: Text(
      dropdown
          ? '${_upper(detail ? m.typeDetail : m.typeLabel)} ▾'
          : _upper(detail ? m.typeDetail : m.typeLabel),
      style: TextStyle(
        color: c,
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );
}

String _upper(String s) => s.trUpper;

String _clipTitle(KeyMoment m) {
  final min = minuteLabel(m.minute, m.addedMinute);
  final who = m.playerName == null ? '' : ' · ${m.playerName}';
  return [if (min.isNotEmpty) min, '${m.typeLabel}$who'].join(' ');
}

void playKeyMoment(BuildContext context, KeyMoment m) => openYoutubeClip(
  context,
  videoId: m.videoId,
  startSec: m.startSec,
  endSec: m.endSec,
  clipUrl: m.clipUrl,
  storyUrl: m.storyUrl,
  title: _clipTitle(m),
  premiumFeature: PremiumFeature.keyMoments,
);

/// Anlar sekmesindeki satır: dakika, tür ikonu, oyuncu + açıklama, tür
/// etiketi, oynat. Sol şerit takım tarafı (ev sarı, deplasman mavi).
class KeyMomentRow extends StatelessWidget {
  const KeyMomentRow({
    super.key,
    required this.moment,
    required this.home,
    required this.fallbackName,
  });

  final KeyMoment moment;
  final bool home;

  /// Oyuncu yoksa yazılan (takım adı).
  final String fallbackName;

  @override
  Widget build(BuildContext context) {
    final m = moment;
    final stripe = home ? const Color(0xFFFBBF24) : const Color(0xFF3B82F6);
    final desc = (m.description ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.7),
        borderRadius: AppStyle.r(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => playKeyMoment(context, m),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: stripe, width: 3)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: Text(
                    minuteLabel(m.minute, m.addedMinute),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                KeyMomentBadge(moment: m),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.playerName ?? fallbackName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (desc.isNotEmpty)
                        Text(
                          desc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                _typeTag(m),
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

/// Medya › Anlar sekmesi: maçı yönetene onay girişi, altında onaylı anlar.
class KeyMomentsView extends StatelessWidget {
  const KeyMomentsView({
    super.key,
    required this.match,
    required this.moments,
    required this.homeName,
    required this.awayName,
    required this.canReview,
  });

  final MatchModel match;
  final List<KeyMoment> moments;
  final String homeName;
  final String awayName;
  final bool canReview;

  @override
  Widget build(BuildContext context) {
    final approved = [
      for (final m in moments)
        if (m.isApproved) m,
    ];
    // Belirsiz işaretlenen an onay beklemiyor sayılır (2026-12-26).
    final pending = moments.where((m) => m.isPending && !m.isUnsure).length;
    return ListView(
      // Altta sağdaki menü düğmesi son kartı örtmesin.
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 104),
      children: [
        if (canReview) ...[
          Material(
            color: AppStyle.c(0xFF1E293B),
            borderRadius: AppStyle.r(14),
            child: InkWell(
              borderRadius: AppStyle.r(14),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => KeyMomentReviewPage(
                    match: match,
                    homeName: homeName,
                    awayName: awayName,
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
                      Icons.star_rounded,
                      color: kAdminAmber,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Önemli Anlar',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      pending > 0 ? '$pending onay bekliyor' : 'Düzenle',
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
        if (approved.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(
                'Onaylanmış an yok.',
                style: TextStyle(color: Colors.white60),
              ),
            ),
          )
        else
          for (final m in approved)
            KeyMomentRow(
              moment: m,
              home: m.teamId == match.homeTeamId,
              fallbackName: m.teamId == match.awayTeamId ? awayName : homeName,
            ),
      ],
    );
  }
}

/// Önemli anların onay sayfası (admin, kurucu, bölge sorumlusu): tür
/// değiştir, oyuncu seç, onayla / sil / onayı geri al.
class KeyMomentReviewPage extends StatefulWidget {
  const KeyMomentReviewPage({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
  });

  final MatchModel match;
  final String homeName;
  final String awayName;

  @override
  State<KeyMomentReviewPage> createState() => _KeyMomentReviewPageState();
}

class _KeyMomentReviewPageState extends State<KeyMomentReviewPage> {
  List<KeyMoment> _items = const [];
  bool _loading = true;
  final Set<String> _busy = {};

  /// Yayın kaydı bilgisayardan silindi: video yeniden hazırlanamaz;
  /// düzenleme kapalı, yalnız yayından kaldırma (Sil).
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _items = KeyMomentService.cached(widget.match.id) ?? const [];
    // Arkadan tazelenen liste (onay / düzenleme sonrası) ekrana gelsin.
    KeyMomentService.changes.addListener(_onChanges);
    _refresh();
  }

  @override
  void dispose() {
    KeyMomentService.changes.removeListener(_onChanges);
    super.dispose();
  }

  void _onChanges() {
    final l = KeyMomentService.cached(widget.match.id);
    if (mounted && l != null) setState(() => _items = l);
  }

  Future<void> _refresh() async {
    MatchHighlightService.job(widget.match.id)
        .then((j) {
          if (mounted) setState(() => _locked = j?.sourceGone ?? false);
        })
        .catchError((_) {});
    try {
      final l = await KeyMomentService.fetch(widget.match.id, force: true);
      if (mounted) setState(() => _items = l);
    } catch (e) {
      _snack(friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(KeyMoment m, Future<void> Function() f) async {
    if (_busy.contains(m.id)) return;
    setState(() => _busy.add(m.id));
    try {
      await f();
      if (mounted) {
        setState(
          () => _items = KeyMomentService.cached(widget.match.id) ?? _items,
        );
      }
    } catch (e) {
      _snack(friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _busy.remove(m.id));
    }
  }

  String _teamName(String? teamId) => teamId == widget.match.awayTeamId
      ? widget.awayName
      : teamId == widget.match.homeTeamId
      ? widget.homeName
      : '';

  Future<void> _editDescription(KeyMoment m) async {
    final text = await showAdminTextInputDialog(
      context: context,
      title: 'Açıklama',
      icon: Icons.notes_rounded,
      label: 'Açıklama',
      fieldIcon: Icons.notes_rounded,
      initialValue: m.description ?? '',
    );
    if (text == null) return;
    await _run(m, () => KeyMomentService.setDescription(m, text));
  }

  Future<void> _reject(KeyMoment m) async {
    final r = await _rejectDialog(m);
    if (r == null) return;
    await _run(m, () => KeyMomentService.reject(m, reason: r.$1, note: r.$2));
  }

  Future<(String?, String)?> _rejectDialog(KeyMoment m) =>
      showMomentRejectDialog(context, m);

  /// Sağ üst (2026-12-26): Belirsiz etiketi, bekleyende seviye, model puanı
  /// yüzdesi (onaylıda da görünür).
  Widget _scoreText(KeyMoment m, (String, Color)? conf) {
    final parts = [
      if (m.isUnsure) 'Belirsiz',
      if (m.isPending && conf != null) conf.$1,
      if (m.aiScore != null) '%${m.aiScore}',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    final color = m.isUnsure
        ? _kUnsure
        : m.isPending
        ? (conf?.$2 ?? kAdminMuted)
        : kAdminMuted;
    return Text(
      parts.join(' · '),
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    );
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  String? _times(KeyMoment m) {
    final c = m.createdAt;
    if (c == null) return null;
    String at(DateTime d, {bool day = true}) =>
        '${day ? '${_two(d.day)}.${_two(d.month)} ' : ''}'
        '${_two(d.hour)}:${_two(d.minute)}';
    final r = m.reviewedAt;
    final sameDay =
        r != null && r.year == c.year && r.month == c.month && r.day == c.day;
    return [
      'Bulundu ${at(c)}',
      if (m.isApproved && r != null) 'Onay ${at(r, day: !sameDay)}',
      ?_clipStatus(m),
    ].join(' · ');
  }

  /// MP4 durumu (not 44): hazır / hazırlanıyor / hazırlanamadı. Üretici
  /// onaylı ve yüksek güvenli bekleyen anları, son 21 günde ve YouTube
  /// videosunda hazırlar.
  String? _clipStatus(KeyMoment m) {
    if (m.regenerating) {
      return m.approveAfterClip
          ? 'Video üretiliyor · hazır olunca onaylanacak'
          : 'Video üretiliyor';
    }
    if (m.clipUrl != null) return 'MP4 hazır';
    if (m.clipFailed) return 'MP4 hazırlanamadı';
    final queued = m.isApproved || (m.isPending && m.confidence == 'high');
    if (!queued) return null;
    final c = m.createdAt;
    final fresh =
        c == null || DateTime.now().difference(c) < const Duration(days: 21);
    final youtube = !m.videoId.startsWith('http');
    return fresh && youtube ? 'MP4 hazırlanıyor' : 'MP4 yok';
  }

  String _mmss(int sec) {
    final s = sec < 0 ? 0 : sec;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// Oyuncu listesi satırı: kenardan kenara, ince çizgi, seçilende tik.
  Widget _momentPlayerRow({
    required bool selected,
    required VoidCallback onTap,
    required Widget leading,
    required String title,
    String? subtitle,
  }) {
    return Material(
      color: selected
          ? kAdminAccent.withValues(alpha: 0.18)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? kAdminAccent : Colors.transparent,
                width: 3,
              ),
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      if (subtitle != null)
                        TextSpan(
                          text: ' $subtitle',
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, color: kAdminAccent, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  /// Tür, takım, oyuncu (ya da bilinmiyor) ve açıklama tek pencerede.
  Future<void> _edit(KeyMoment m) async {
    final match = widget.match;
    List<KeyMomentType> types;
    List<HighlightRosterPlayer> roster;
    try {
      final r = await Future.wait([
        KeyMomentService.types(),
        MatchHighlightService.roster(
          matchId: match.id,
          seasonId: match.seasonId,
          teamIds: [match.homeTeamId, match.awayTeamId],
        ),
      ]);
      types = r[0] as List<KeyMomentType>;
      roster = r[1] as List<HighlightRosterPlayer>;
    } catch (e) {
      _snack(friendlyErrorText(e));
      return;
    }
    if (!mounted) return;
    var type = m.type;
    String? team = m.teamId;
    String? player = m.playerId;
    final desc = TextEditingController(text: m.description ?? '');
    // Kesit kaydırma (not 44): 5 sn adımlar; başlangıç 0'ın altına inmez.
    var shift = 0;
    // Elle kesit düzeltme: admin her zaman; diğerleri uygulama ayarı açıksa.
    final canHandEdit =
        AppSession.of(context).value.isAdmin ||
        AppSettings.clipManualEditEnabled.value;
    // Dakika (ör. uygulamadaki saat geç başlatıldıysa tabeladaki dakikaya göre).
    var minute = m.minute ?? 1;
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppStyle.c(0xFF0F172A),
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget label(String t) => Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
            child: Text(
              t,
              style: const TextStyle(
                color: kAdminMuted,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.8,
              ),
            ),
          );
          Widget chip(String text, bool on, VoidCallback tap, {Widget? icon}) =>
              ChoiceChip(
                avatar: icon,
                label: Text(text),
                selected: on,
                showCheckmark: false,
                onSelected: (_) => set(tap),
                selectedColor: kAdminAccent.withValues(alpha: 0.3),
                backgroundColor: Colors.white.withValues(alpha: 0.06),
                side: BorderSide(
                  color: on
                      ? kAdminAccent
                      : Colors.white.withValues(alpha: 0.12),
                ),
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              );
          // Maçta süre alanlar; önceden seçilmiş oyuncu süre almamış olsa da kalır.
          final players = roster
              .where(
                (p) =>
                    p.teamId == team && (p.played || p.playerId == m.playerId),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text(
                    'Önemli Anı Düzenle',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  label('TÜR'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in types)
                        chip(
                          t.label,
                          type == t.key,
                          () => type = t.key,
                          icon: KeyMomentIcon(
                            icon: t.icon,
                            color: keyMomentColor(t.color),
                            size: 16,
                          ),
                        ),
                    ],
                  ),
                  label('TAKIM'),
                  // Takım sekmesi: iki takım tek satırda (tasarım C).
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: AppStyle.r(10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      children: [
                        for (final (id, name) in [
                          (match.homeTeamId, widget.homeName),
                          (match.awayTeamId, widget.awayName),
                        ])
                          Expanded(
                            child: Material(
                              color: team == id
                                  ? kAdminAccent.withValues(alpha: 0.35)
                                  : Colors.white.withValues(alpha: 0.05),
                              child: InkWell(
                                onTap: () => set(() {
                                  if (team != id) player = null;
                                  team = id;
                                }),
                                child: Container(
                                  height: 44,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: team == id
                                            ? kAdminAccent
                                            : Colors.transparent,
                                        width: 3,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: team == id
                                          ? Colors.white
                                          : const Color(0xFFCBD5E1),
                                      fontWeight: team == id
                                          ? FontWeight.w800
                                          : FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (team != null) ...[
                    label('OYUNCU'),
                    // Fotoğraflı liste (tasarım B): yalnız maçta süre alanlar.
                    _momentPlayerRow(
                      selected: player == null,
                      onTap: () => set(() => player = null),
                      leading: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF475569)),
                        ),
                        child: const Text(
                          '?',
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      title: 'Bilinmiyor',
                      subtitle: '(takım adı yazılır)',
                    ),
                    for (final p in players)
                      _momentPlayerRow(
                        selected: player == p.playerId,
                        onTap: () => set(() => player = p.playerId),
                        leading: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: player == p.playerId
                                      ? kAdminAccent
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: SquadPlayerAvatar(
                                name: p.name,
                                photoUrl: p.photoUrl,
                                size: 40,
                              ),
                            ),
                            if (p.jersey != null)
                              Positioned(
                                right: -5,
                                bottom: -4,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 20,
                                  ),
                                  height: 20,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: player == p.playerId
                                        ? kAdminAccent
                                        : const Color(0xFFE2E8F0),
                                    borderRadius: AppStyle.r(10),
                                    border: Border.all(
                                      color: AppStyle.c(0xFF0F172A),
                                      width: 2,
                                    ),
                                  ),
                                  child: Text(
                                    '${p.jersey}',
                                    style: TextStyle(
                                      color: player == p.playerId
                                          ? Colors.white
                                          : AppStyle.c(0xFF0F172A),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        title: p.name,
                      ),
                  ],
                  label('DAKİKA'),
                  Row(
                    children: [
                      IconButton(
                        tooltip: '1 dk geri',
                        onPressed: minute <= 1
                            ? null
                            : () => set(() => minute -= 1),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        color: Colors.white,
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          "$minute'",
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '1 dk ileri',
                        onPressed: minute >= 150
                            ? null
                            : () => set(() => minute += 1),
                        icon: const Icon(Icons.add_circle_outline_rounded),
                        color: Colors.white,
                      ),
                      if (minute != (m.minute ?? 1))
                        Expanded(
                          child: Text(
                            'önceki ${m.minute ?? '-'}\'',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                  label('KESİT'),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_mmss(m.startSec + shift)} – ${_mmss(m.endSec + shift)}'
                          '${shift == 0 ? '' : '  (${shift > 0 ? '+' : ''}$shift sn)'}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (canHandEdit) ...[
                        IconButton(
                          tooltip: '5 sn geri',
                          onPressed: m.startSec + shift - 5 < 0
                              ? null
                              : () => set(() => shift -= 5),
                          icon: const Icon(Icons.replay_5_rounded),
                          color: Colors.white,
                        ),
                        IconButton(
                          tooltip: '5 sn ileri',
                          onPressed: () => set(() => shift += 5),
                          icon: const Icon(Icons.forward_5_rounded),
                          color: Colors.white,
                        ),
                      ],
                      IconButton(
                        tooltip: 'YouTube\'da önizle',
                        onPressed: () => openYoutubeClip(
                          ctx,
                          videoId: m.videoId,
                          startSec: m.startSec + shift,
                          endSec: m.endSec + shift,
                          title: _clipTitle(m),
                          premiumFeature: PremiumFeature.keyMoments,
                        ),
                        icon: const Icon(Icons.play_circle_outline_rounded),
                        color: kAdminAccent,
                      ),
                    ],
                  ),
                  if (shift != 0 || minute != (m.minute ?? 1))
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Text(
                        'Kaydedince video yeniden hazırlanır; o zamana kadar eskisi görünür.',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ),
                  label('AÇIKLAMA'),
                  TextField(
                    controller: desc,
                    maxLines: 2,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Ör. Az farkla yandan auta',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: AppStyle.r(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bant bilgisi değişince video yeniden üretilir: "Üret";
                  // bekleyen anda "Üret ve Onayla" hazır olunca onaylar.
                  Builder(
                    builder: (_) {
                      final regen =
                          shift != 0 ||
                          minute != (m.minute ?? 1) ||
                          type != m.type ||
                          team != m.teamId ||
                          player != m.playerId;
                      final verb = regen ? 'Üret' : 'Kaydet';
                      final save = FilledButton(
                        onPressed: team == null
                            ? null
                            : () => Navigator.pop(ctx, 'save'),
                        style: FilledButton.styleFrom(
                          backgroundColor: m.isPending
                              ? Colors.white.withValues(alpha: 0.12)
                              : kAdminAccent,
                          minimumSize: const Size.fromHeight(46),
                        ),
                        child: Text(verb),
                      );
                      if (!m.isPending) return save;
                      return Row(
                        children: [
                          Expanded(child: save),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: team == null
                                  ? null
                                  : () => Navigator.pop(ctx, 'approve'),
                              style: FilledButton.styleFrom(
                                backgroundColor: kAdminAccent,
                                minimumSize: const Size.fromHeight(46),
                              ),
                              child: Text('$verb ve Onayla'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == null) return;
    await _run(m, () async {
      await KeyMomentService.edit(
        m,
        type: type,
        minute: minute != m.minute ? minute : null,
        teamId: team,
        playerId: player,
        description: desc.text,
        shift: shift,
      );
      if (saved == 'approve') await KeyMomentService.approveAfterClip(m);
    });
  }

  Widget _card(KeyMoment m) {
    final busy = _busy.contains(m.id);
    final conf = switch (m.confidence) {
      'high' => ('Yüksek', const Color(0xFF22C55E)),
      'medium' => ('Orta', kAdminAmber),
      'low' => ('Düşük', const Color(0xFFF87171)),
      _ => null,
    };
    final team = _teamName(m.teamId);
    final player = m.playerName == null
        ? 'Oyuncu seç'
        : [
            if (m.jersey != null) '#${m.jersey}',
            m.playerName!,
            if (team.isNotEmpty) '· $team',
          ].join(' ');
    final times = _times(m);
    Widget btn(
      String label,
      VoidCallback? onTap, {
      Color? color,
      bool primary = false,
    }) {
      // Düğmeler tek satırda eşit genişlikte; yazı büyüse de (%120) satır
      // bölünmez, yazı sığacak kadar küçülür.
      final text = FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1),
      );
      const pad = EdgeInsets.symmetric(horizontal: 6);
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: primary
              ? FilledButton(
                  onPressed: busy ? null : onTap,
                  style: FilledButton.styleFrom(
                    backgroundColor: kAdminAccent,
                    visualDensity: VisualDensity.compact,
                    padding: pad,
                  ),
                  child: text,
                )
              : OutlinedButton(
                  onPressed: busy ? null : onTap,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: color ?? Colors.white70,
                    side: BorderSide(
                      color: (color ?? Colors.white).withValues(alpha: 0.3),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: pad,
                  ),
                  child: text,
                ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: AppStyle.r(14),
        border: Border.all(
          color: m.isUnsure
              ? _kUnsure.withValues(alpha: 0.45)
              : m.isPending
              ? kAdminAmber.withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              KeyMomentBadge(moment: m),
              const SizedBox(width: 8),
              InkWell(
                onTap: busy || _locked ? null : () => _edit(m),
                child: _typeTag(m, dropdown: !_locked, detail: true),
              ),
              const SizedBox(width: 8),
              Text(
                minuteLabel(m.minute, m.addedMinute),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const Spacer(),
              if (busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (m.isPending)
                _scoreText(m, conf)
              else if (m.isApproved) ...[
                _scoreText(m, conf),
                const SizedBox(width: 6),
                // Onaylı an: sağ üstte yeşil tik.
                const Tooltip(
                  message: 'Onaylı',
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF22C55E),
                    size: 22,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: AppStyle.r(9),
            child: InkWell(
              borderRadius: AppStyle.r(9),
              onTap: busy || _locked ? null : () => _edit(m),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 62,
                      child: Text(
                        'Oyuncu',
                        style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        player,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: m.playerName == null
                              ? kAdminAmber
                              : Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    if (!_locked)
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white38,
                        size: 18,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: busy || _locked ? null : () => _editDescription(m),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                (m.description ?? '').trim().isEmpty
                    ? 'Açıklama yok'
                    : m.description!,
                style: TextStyle(
                  color: (m.description ?? '').trim().isEmpty
                      ? Colors.white38
                      : Colors.white70,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          if (times != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                times,
                style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              btn(
                'İzle',
                // Onay bekleyen anı izlerken karar (2026-12-26).
                () => m.isPending && m.clipUrl != null && !_locked
                    ? reviewKeyMomentInPlayer(context, m)
                    : playKeyMoment(context, m),
              ),
              if (_locked)
                btn(
                  m.isPending ? 'Sil' : 'Yayından Kaldır',
                  () => _reject(m),
                  color: const Color(0xFFF87171),
                )
              else
                btn('Düzenle', m.regenerating ? null : () => _edit(m)),
              if (_locked)
                ...[]
              else if (m.isPending) ...[
                btn('Sil', () => _reject(m), color: const Color(0xFFF87171)),
                // 2026-12-26: Belirsiz — yayına / özete girmez, 24 saatte
                // düşmez; model yarım etiket olarak öğrenir.
                if (!m.isUnsure)
                  btn(
                    'Belirsiz',
                    () => _run(m, () => KeyMomentService.unsure(m)),
                    color: _kUnsure,
                  ),
                btn(
                  'Onayla',
                  m.regenerating
                      ? null
                      : () => _run(m, () => KeyMomentService.approve(m)),
                  primary: true,
                ),
              ] else ...[
                btn('Sil', () => _reject(m), color: const Color(0xFFF87171)),
                btn(
                  'Geri Al',
                  () => _run(m, () => KeyMomentService.unapprove(m)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = _items.where((m) => m.isPending && !m.isUnsure).toList();
    final unsure = _items.where((m) => m.isPending && m.isUnsure).toList();
    final approved = _items.where((m) => m.isApproved).toList();
    return AdminPageScaffold(
      title: 'Önemli Anlar',
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'Bu maçta önemli an yok.',
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              )
            else ...[
              if (_locked)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Maçın yayın kaydı bilgisayardan silindi: anlar artık '
                    'düzenlenemez, yalnız yayından kaldırılabilir.',
                    style: TextStyle(color: kAdminAmber, fontSize: 12.5),
                  ),
                ),
              if (pending.isNotEmpty)
                AdminFormSection(
                  title: 'Onay bekleyen (${pending.length})',
                  child: Column(children: [for (final m in pending) _card(m)]),
                ),
              if (unsure.isNotEmpty)
                AdminFormSection(
                  title: 'Belirsiz (${unsure.length})',
                  child: Column(children: [for (final m in unsure) _card(m)]),
                ),
              if (approved.isNotEmpty)
                AdminFormSection(
                  title: 'Yayında (${approved.length})',
                  child: Column(children: [for (final m in approved) _card(m)]),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sil penceresi (2026-12-26): neden (hazır seçenek, isteğe bağlı) + not;
/// modelin öğrenmesi için kaydedilir. Dönen: (neden, not) ya da vazgeçildi.
Future<(String?, String)?> showMomentRejectDialog(
  BuildContext context,
  KeyMoment m,
) async {
  String? reason;
  final note = TextEditingController();
  final res = await showDialog<(String?, String)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: AdminDialogCloseOverlay(
          onClose: () => Navigator.pop(ctx),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: adminDialogDecoration(),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.delete_outline_rounded,
                        color: kAdminDanger,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          m.isApproved ? 'Yayından Kaldır' : 'Anı Sil',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Divider(color: Colors.white24, height: 1),
                  const SizedBox(height: 14),
                  Text(
                    m.isApproved
                        ? 'Bu an yayından kalkar ve listeden silinir.'
                        : 'Bu an listeden silinir.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Neden? (modelin öğrenmesi için)',
                    style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (k, label) in KeyMomentService.rejectReasons)
                        ChoiceChip(
                          label: Text(label),
                          selected: reason == k,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          selectedColor: kAdminAccent.withValues(alpha: 0.3),
                          backgroundColor: Colors.white.withValues(alpha: 0.05),
                          side: BorderSide(
                            color: reason == k
                                ? kAdminAccent
                                : Colors.white.withValues(alpha: 0.15),
                          ),
                          labelStyle: TextStyle(
                            color: reason == k ? Colors.white : Colors.white70,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (v) =>
                              setState(() => reason = v ? k : null),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: note,
                    maxLength: 300,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: adminInlineInputDecoration(
                      hint: 'Not (isteğe bağlı)',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text(
                              'Vazgeç',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () =>
                                Navigator.pop(ctx, (reason, note.text)),
                            child: const Text(
                              'SİL',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  // Kapanış animasyonu bitene kadar alan controller'ı kullanır.
  Future<void>.delayed(const Duration(milliseconds: 600), note.dispose);
  return res;
}

/// İzlerken karar (2026-12-26): onay bekleyen an MP4 ekranında açılır,
/// altta Sil / Belirsiz / Onayla. Karar verilince maçın onay bekleyen bir
/// sonraki anı aynı ekranda açılır; kalmayınca ekran kapanır.
void reviewKeyMomentInPlayer(BuildContext context, KeyMoment m) =>
    _openReviewPlayer(Navigator.of(context), m);

void _openReviewPlayer(
  NavigatorState nav,
  KeyMoment m, {
  bool replace = false,
}) {
  final route = MaterialPageRoute<void>(
    settings: const RouteSettings(name: 'KeyMomentReviewPlayer'),
    builder: (_) => Mp4ClipPage(
      key: ValueKey('review_${m.id}'),
      url: m.clipUrl!,
      title: _clipTitle(m),
      startSec: 0,
      endSec: 0,
      footer: _MomentDecisionBar(moment: m),
    ),
  );
  if (replace) {
    nav.pushReplacement(route);
  } else {
    nav.push(route);
  }
}

/// Onay sırası: videosu hazır, onay bekleyen (Belirsiz hariç) anlar.
List<KeyMoment> _reviewQueue(String matchId) {
  final l = [
    for (final x in KeyMomentService.cached(matchId) ?? const <KeyMoment>[])
      if (x.isPending && !x.isUnsure && x.clipUrl != null) x,
  ]..sort((a, b) => a.startSec.compareTo(b.startSec));
  return l;
}

class _MomentDecisionBar extends StatefulWidget {
  const _MomentDecisionBar({required this.moment});

  final KeyMoment moment;

  @override
  State<_MomentDecisionBar> createState() => _MomentDecisionBarState();
}

class _MomentDecisionBarState extends State<_MomentDecisionBar> {
  bool _busy = false;

  KeyMoment get m => widget.moment;

  Future<void> _decide(Future<void> Function() action) async {
    if (_busy) return;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyErrorText(e))));
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;
    final rest = _reviewQueue(m.matchId).where((x) => x.id != m.id).toList();
    if (rest.isEmpty) {
      nav.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Onay bekleyen an kalmadı.')),
      );
      return;
    }
    // Sıradaki: bundan sonraki ilk an; yoksa baştaki.
    final next = rest.firstWhere(
      (x) => x.startSec > m.startSec,
      orElse: () => rest.first,
    );
    _openReviewPlayer(nav, next, replace: true);
  }

  Future<void> _reject() async {
    final r = await showMomentRejectDialog(context, m);
    if (r == null) return;
    await _decide(() => KeyMomentService.reject(m, reason: r.$1, note: r.$2));
  }

  @override
  Widget build(BuildContext context) {
    final queue = _reviewQueue(m.matchId);
    final i = queue.indexWhere((x) => x.id == m.id);
    final level = switch (m.confidence) {
      'high' => 'Yüksek',
      'medium' => 'Orta',
      'low' => 'Düşük',
      _ => null,
    };
    final info = [
      if (m.isUnsure) 'Belirsiz',
      ?level,
      if (m.aiScore != null) '%${m.aiScore}',
    ].join(' · ');
    Widget button(
      String label,
      VoidCallback? onTap, {
      Color? color,
      bool primary = false,
    }) {
      final text = FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      );
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SizedBox(
            height: 46,
            child: primary
                ? FilledButton(
                    onPressed: _busy ? null : onTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                    ),
                    child: text,
                  )
                : OutlinedButton(
                    onPressed: _busy ? null : onTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: color,
                      side: BorderSide(
                        color: (color ?? Colors.white).withValues(alpha: 0.4),
                      ),
                    ),
                    child: text,
                  ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B),
        borderRadius: AppStyle.r(14),
        border: Border.all(
          color: (m.isUnsure ? _kUnsure : kAdminAmber).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _clipTitle(m),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (info.isNotEmpty)
                Text(
                  info,
                  style: TextStyle(
                    color: m.isUnsure ? _kUnsure : kAdminAmber,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              button('Sil', _reject, color: const Color(0xFFF87171)),
              if (!m.isUnsure)
                button(
                  'Belirsiz',
                  () => _decide(() => KeyMomentService.unsure(m)),
                  color: _kUnsure,
                ),
              button(
                'Onayla',
                m.regenerating
                    ? null
                    : () => _decide(() => KeyMomentService.approve(m)),
                primary: true,
              ),
            ],
          ),
          if (_busy || (i >= 0 && queue.length > 1))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _busy
                  ? const Center(
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : Text(
                      '${i + 1} / ${queue.length} an',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kAdminMuted, fontSize: 12),
                    ),
            ),
        ],
      ),
    );
  }
}

/// Belirsiz işaretli an rengi (2026-12-26).
const _kUnsure = Color(0xFFA78BFA);
