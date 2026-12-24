import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../core/services/app_accent.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/record_guard.dart';
import '../../core/widgets/youtube_player_page.dart' show youtubePlayerOrigin;
import '../billing/premium_gate.dart';
import 'my_clips_screen.dart';
import 'user_clips_service.dart';

/// Maçtan Kesit Al: yayında aralık seç (dk:sn ya da "Şu An") → seçilen
/// aralığı tekrar tekrar izle → Dönüştür → "Videon Hazırlanıyor".
class UserClipScreen extends StatefulWidget {
  const UserClipScreen({
    super.key,
    required this.matchId,
    required this.title,
    required this.status,
  });

  final String matchId;
  final String title;
  final UserClipStatus status;

  static Future<void> open(
    BuildContext context, {
    required String matchId,
    required String title,
    required UserClipStatus status,
  }) async {
    if (await premiumGate(context, PremiumFeature.userClips)) return;
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'UserClipScreen'),
        builder: (_) =>
            UserClipScreen(matchId: matchId, title: title, status: status),
      ),
    );
  }

  @override
  State<UserClipScreen> createState() => _UserClipScreenState();
}

class _UserClipScreenState extends State<UserClipScreen> {
  static const _minSec = 3;

  late final _c = YoutubePlayerController.fromVideoId(
    videoId: widget.status.videoId,
    autoPlay: false,
    params: const YoutubePlayerParams(
      showFullscreenButton: kIsWeb,
      strictRelatedVideos: true,
      origin: youtubePlayerOrigin,
    ),
  );

  final _startCtl = TextEditingController();
  final _endCtl = TextEditingController();
  StreamSubscription<YoutubeVideoState>? _pos;

  /// Yayın saniyeleri (önizleme ve gönderim).
  int? _start;
  int? _end;
  bool _preview = false;
  bool _brand = true;
  bool _sending = false;
  String? _error;
  double _now = 0;

  /// "Şu An" ile alınan yayın saniyeleri: skorbord saatine çevrilip geri
  /// dönüştürülmez (skorbord durduğunda/görünmediğinde kayma olmasın).
  final Map<TextEditingController, int> _pinned = {};
  bool _setting = false;
  Timer? _seekTimer;

  ClockMap get _map => widget.status.clock;

  @override
  void initState() {
    super.initState();
    _pos = _c.videoStateStream.listen((v) {
      _now = v.position.inMilliseconds / 1000;
      // Önizlemede seçilen aralık başa sarıp tekrar oynar.
      final s = _start, e = _end;
      if (_preview && s != null && e != null && _now >= e) {
        _c.seekTo(seconds: s.toDouble(), allowSeekAhead: true);
      }
    });
    _startCtl.addListener(() => _onEdit(_startCtl));
    _endCtl.addListener(() => _onEdit(_endCtl));
  }

  @override
  void dispose() {
    _pos?.cancel();
    _seekTimer?.cancel();
    _c.close();
    _startCtl.dispose();
    _endCtl.dispose();
    super.dispose();
  }

  void _onEdit(TextEditingController ctl) {
    if (!_setting) {
      _pinned.remove(ctl);
      _scheduleSeek(ctl);
    }
    setState(() => _error = null);
  }

  /// Elle yazılan süre tamamlanınca (dk:sn) yayın o ana gider: skorbord
  /// durmuş ya da görünmüyorsa kullanıcı yanlış yeri hemen görür.
  void _scheduleSeek(TextEditingController ctl) {
    _seekTimer?.cancel();
    if (!RegExp(r'^\d{1,3}[:.]\d{2}$').hasMatch(ctl.text.trim())) return;
    _seekTimer = Timer(const Duration(milliseconds: 700), () async {
      final v = _toVideo(ctl);
      if (v == null || !mounted || _preview) return;
      await _c.seekTo(seconds: v.toDouble(), allowSeekAhead: true);
      await _c.pauseVideo();
    });
  }

  Future<void> _setNow(TextEditingController ctl) async {
    final t = await _c.currentTime;
    final v = t.round();
    _setting = true;
    ctl.text = clockLabel(_map.toClock(v));
    _setting = false;
    setState(() => _pinned[ctl] = v);
  }

  int? _toVideo(TextEditingController ctl) {
    final pin = _pinned[ctl];
    if (pin != null) return pin;
    final c = parseClock(ctl.text);
    if (c == null) return null;
    return _map.toVideo(c, near: _now.round());
  }

  /// Yayın saniyesi → "1:04:30" / "12:05".
  static String _videoLabel(int sec) {
    final s = sec < 0 ? 0 : sec;
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
    final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
    return '${h > 0 ? '$h:' : ''}$mm:${x.toString().padLeft(2, '0')}';
  }

  int? get _duration {
    final s = _toVideo(_startCtl), e = _toVideo(_endCtl);
    if (s == null || e == null) return null;
    return e - s;
  }

  Future<void> _goPreview() async {
    final s = _toVideo(_startCtl), e = _toVideo(_endCtl);
    String? err;
    if (s == null || e == null) {
      err = 'Başlangıç ve bitişi dakika:saniye olarak yaz (ör. 58:45).';
    } else if (e - s < _minSec) {
      err = 'Bitiş, başlangıçtan en az $_minSec saniye sonra olmalı.';
    } else if (e - s > widget.status.maxSec) {
      err = 'Kesit en çok ${widget.status.maxText} olabilir.';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _start = s;
      _end = e;
      _preview = true;
    });
    await _c.seekTo(seconds: s!.toDouble(), allowSeekAhead: true);
    await _c.playVideo();
  }

  Future<void> _edit() async {
    setState(() => _preview = false);
    await _c.pauseVideo();
  }

  Future<void> _convert() async {
    final s = _start, e = _end;
    if (s == null || e == null || _sending) return;
    setState(() => _sending = true);
    await _c.pauseVideo();
    try {
      await UserClips.request(
        matchId: widget.matchId,
        startSec: s,
        endSec: e,
        startLabel: clockLabel(parseClock(_startCtl.text) ?? 0),
        endLabel: clockLabel(parseClock(_endCtl.text) ?? 0),
        showBrand: _brand,
      );
      UserClips.hasAny.value = true;
      if (!mounted) return;
      final left = widget.status.unlimited ? -1 : widget.status.left - 1;
      await _readyDialog(left);
      if (mounted) Navigator.of(context).pop();
    } catch (err) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = UserClips.errorText(err);
        });
      }
    }
  }

  Future<void> _readyDialog(int left) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF111A2E),
      title: const Text(
        'Videon Hazırlanıyor',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: Text(
        'Kesitin hazırlanmaya başladı. Tamamlandığında sana bildirim '
        'göndereceğiz; uygulamadan çıkabilirsin.'
        '${left >= 0 ? '\n\nBu maçta $left hakkın kaldı.' : ''}',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Tamam'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return RecordGuard(onCaptured: _c.pauseVideo, child: _scaffold(context));
  }

  Widget _scaffold(BuildContext context) {
    return AdminPageScaffold(
      title: _preview ? 'Kesiti Kontrol Et' : 'Kesit Al',
      actions: [
        AdminBarAction(
          icon: Icons.video_library_rounded,
          tooltip: 'Kesitlerim',
          onPressed: () => MyClipsScreen.open(context),
        ),
      ],
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          YoutubePlayer(controller: _c, aspectRatio: 16 / 9),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            child: _preview ? _previewPart() : _selectPart(),
          ),
        ],
      ),
    );
  }

  static const _muted = Color(0xFF94A3B8);

  Widget _selectPart() {
    final d = _duration;
    final s = widget.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        const SizedBox(height: 6),
        Text(
          _map.has
              ? 'Yayında istediğin ana git. Süreleri skor tabelasındaki '
                    'dakika:saniye ile yaz ya da o anda Şu An\'a bas.'
              : 'Yayında istediğin ana git. Süreleri yayının '
                    'dakika:saniyesiyle yaz ya da o anda Şu An\'a bas.',
          style: const TextStyle(fontSize: 13.5, color: Color(0xFFCBD5E1)),
        ),
        const SizedBox(height: 14),
        _timeField('BAŞLANGIÇ', _startCtl),
        const SizedBox(height: 10),
        _timeField('BİTİŞ', _endCtl),
        const SizedBox(height: 12),
        Row(
          children: [
            Text(
              d == null ? 'Süre: –' : 'Süre: ${d < 0 ? 0 : d} sn',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
            Text(
              ' (en çok ${s.maxText})',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
            const Spacer(),
            Text(
              s.unlimited ? 'Sınırsız' : 'Kalan hak: ${s.left}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppAccent.light,
              ),
            ),
          ],
        ),
        if (s.leftText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Kesit alma: ${s.leftText}',
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: kAdminDanger)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _goPreview,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: const Text(
            'Kesiti Önizle',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ),
      ],
    );
  }

  Widget _timeField(String label, TextEditingController ctl) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _muted,
        ),
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: ctl,
              keyboardType: TextInputType.number,
              inputFormatters: [_MinSecFormatter()],
              style: const TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 22,
              ),
              decoration: const InputDecoration(
                hintText: 'dk:sn',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => _setNow(ctl),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            ),
            child: const Text('Şu An'),
          ),
        ],
      ),
      if (_map.has && _toVideo(ctl) != null) ...[
        const SizedBox(height: 4),
        Text(
          'Yayında ${_videoLabel(_toVideo(ctl)!)}'
          '${_pinned.containsKey(ctl) ? ' · Şu An ile alındı' : ''}',
          style: const TextStyle(fontSize: 12, color: _muted),
        ),
      ],
    ],
  );

  Widget _previewPart() {
    final s = _start ?? 0, e = _end ?? 0;
    final left = widget.status.left;
    Widget cell(String label, String value, {Color? color}) => Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: _muted,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontWeight: FontWeight.w800,
            fontSize: 28,
            color: color,
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.repeat_rounded, size: 16, color: _muted),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Seçtiğin aralık başa sarıp tekrar oynuyor',
                style: TextStyle(fontSize: 13, color: _muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111A2E),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              cell('BAŞLANGIÇ', _startCtl.text.trim()),
              Icon(Icons.arrow_forward_rounded, color: AppAccent.light),
              cell('BİTİŞ', _endCtl.text.trim()),
              cell('SÜRE', '${e - s} sn', color: AppAccent.light),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF111A2E),
            borderRadius: BorderRadius.circular(12),
          ),
          child: SwitchListTile(
            value: _brand,
            onChanged: (v) => setState(() => _brand = v),
            title: const Text(
              'Takım Logosu ve Adım Görünsün',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
            ),
            subtitle: const Text(
              'Sol altta logon ve adın yazar. Kapalıysa yalnız Lig Masası.',
              style: TextStyle(fontSize: 12, color: _muted),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            widget.status.unlimited
                ? 'Dönüştürünce kesit hazırlanmaya başlar.'
                : 'Dönüştürünce 1 hakkın düşer, ${left - 1} hakkın kalır.',
            style: const TextStyle(fontSize: 13.5, color: Color(0xFFCBD5E1)),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: kAdminDanger)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _sending ? null : _edit,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Düzenle'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: FilledButton(
                onPressed: _sending ? null : _convert,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: _sending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text(
                        'Dönüştür',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// dk:sn girişi: yalnız rakam yazılır, iki rakamdan sonra ":" kendiliğinden
/// gelir (2245 → 22:45). Silerken ":" kendiliğinden düşer.
class _MinSecFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var d = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (d.length > 4) d = d.substring(0, 4);
    final text = d.length <= 2 ? d : '${d.substring(0, 2)}:${d.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
