import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/orientation_lock.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_name_band.dart';
import '../../../core/widgets/web_safe_image.dart';
import '../services/basketball_service.dart';
import 'basket_match_screen.dart';

/// Basketbol tam ekran canlı giriş (yatay): sahada iki takımın 5'i, iki
/// yanda yedekler. Oyuncuya dokun → büyük düğmeler (isabet / kaçan atış,
/// ribaund, asist, top kaybı, top çalma, blok, faul, değiştir). İsabetten
/// sonra asisti yapan takım arkadaşına dokunulur. Değişiklik: yedeğe dokun
/// ve sahadakini seç, ya da yedeği sahadakinin üstüne sürükle. Her
/// kayıttan sonra altta GERİ AL.
class BasketCourtEntryScreen extends StatefulWidget {
  const BasketCourtEntryScreen({super.key, required this.data});

  final BasketMatchData data;

  static Future<void> open(BuildContext context, BasketMatchData data) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => BasketCourtEntryScreen(data: data),
        ),
      );

  @override
  State<BasketCourtEntryScreen> createState() => _BasketCourtEntryScreenState();
}

enum _Mode { none, assist, pickBench, pickCourt }

class _Undo {
  const _Undo(this.label, this.run);

  final String label;
  final Future<void> Function() run;
}

class _BasketCourtEntryScreenState extends State<BasketCourtEntryScreen> {
  BasketMatchData get d => widget.data;
  ModalRoute<dynamic>? _route;
  bool _busy = false;

  /// Sahadaki 5 (yuva sırası: PG, SG, SF, PF, C).
  late final Map<String, List<String>> _court = {
    d.match.homeTeamId: d.onCourtOf(d.match.homeTeamId),
    d.match.awayTeamId: d.onCourtOf(d.match.awayTeamId),
  };

  _Mode _mode = _Mode.none;

  /// Asist bekleyen isabet (atan oyuncu).
  BasketPlayer? _shooter;

  /// Değişiklik: çıkacak (sahadaki) ya da girecek (yedek) oyuncu.
  BasketPlayer? _subPick;

  /// Seçili oyuncu (düğme paneli açık).
  BasketPlayer? _selected;

  final List<_Undo> _undo = [];

  static const _awayColor = Color(0xFF3B82F6);

  /// Mola alan takım (şerit: "Molayı bitir · süreyi başlat").
  String? _timeoutTeam;

  /// Saat 00:00'ı yakalar (çalışırken).
  Timer? _clockTick;
  bool _periodEndAsked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _route = ModalRoute.of(context);
        LeagueSwitchScope.setBandHidden(_route, true);
      }
    });
    if (!kIsWeb) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    _clockTick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || !d.clockRunning || d.remainingMs() > 0) return;
      _onPeriodEnd();
    });
  }

  @override
  void dispose() {
    _clockTick?.cancel();
    LeagueSwitchScope.setBandHidden(_route, false);
    if (!kIsWeb) {
      OrientationLock.backToPortrait();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  // --------------------------------------------------------------------------
  // Yardımcılar
  // --------------------------------------------------------------------------

  int get _q => d.quarter < 1 ? 1 : d.quarter;
  bool get _started => d.quarter >= 1;
  bool _home(String teamId) => teamId == d.match.homeTeamId;

  Color _colorOf(String teamId) {
    final t = _home(teamId) ? d.home : d.away;
    final v = (t?.color ?? '').trim();
    if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v)) {
      final c = Color(int.parse('FF${v.substring(1)}', radix: 16));
      // Çok koyu renk koyu sahada kaybolmasın.
      if (c.computeLuminance() > 0.04) return c;
    }
    return _home(teamId) ? kAdminAccent : _awayColor;
  }

  BasketPlayer? _player(String id) {
    for (final p in d.players) {
      if (p.id == id) return p;
    }
    return null;
  }

  List<BasketPlayer> _bench(String teamId) {
    final on = _court[teamId]!.toSet();
    return [
      for (final p in d.playersOf(teamId))
        if (!on.contains(p.id)) p,
    ];
  }

  int _fouls(String pid) => d.countOf(pid, {BasketEventType.foul});
  bool _fouledOut(String pid) => _fouls(pid) >= d.rules.playerFoulLimit;

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }

  Future<T?> _run<T>(Future<T> Function() f) async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      return await f();
    } catch (_) {
      if (mounted) _toast('Kaydedilemedi, tekrar deneyin.');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearMode() => setState(() {
    _mode = _Mode.none;
    _shooter = null;
    _subPick = null;
  });

  // --------------------------------------------------------------------------
  // Kayıt
  // --------------------------------------------------------------------------

  Future<void> _ensureStarted() async {
    if (_started) return;
    await BasketballService.setQuarter(
      d.match.id,
      1,
      clockMs: d.rules.periodMs(1),
    );
    await BasketballService.setMatchStatus(d.match.id, 'live');
    d.quarter = 1;
    d.clockMs = d.rules.periodMs(1);
    d.clockSince = null;
    d.status = 'live';
  }

  Future<BasketEvent?> _add(
    String teamId,
    String type, {
    BasketPlayer? player,
  }) => _run(() async {
    await _ensureStarted();
    final e = await BasketballService.addEvent(
      matchId: d.match.id,
      teamId: teamId,
      playerId: player?.id,
      type: type,
      quarter: _q,
    );
    d.events = [...d.events, e];
    _undo.add(
      _Undo(
        [
          BasketEventType.label(type),
          if (player != null) player.shortName,
          if (player == null) (_home(teamId) ? d.home : d.away)?.name ?? '',
        ].join(' · '),
        () async {
          await BasketballService.deleteEvent(e.id);
          d.events = [
            for (final x in d.events)
              if (x.id != e.id) x,
          ];
        },
      ),
    );
    return e;
  });

  Future<void> _action(BasketPlayer p, String type) async {
    setState(() => _selected = null);
    final e = await _add(p.teamId, type, player: p);
    if (e == null || !mounted) return;
    // İsabetli 2 / 3 sayıdan sonra asist sorulur.
    if ((type == BasketEventType.pt2 || type == BasketEventType.pt3) &&
        d.rules.trackAssists) {
      final mates = _court[p.teamId]!.where((id) => id != p.id);
      if (mates.isNotEmpty) {
        setState(() {
          _mode = _Mode.assist;
          _shooter = p;
        });
      }
    }
    if (type == BasketEventType.foul && d.rules.foulStopsClock) {
      await _stopClock();
    }
    if (type == BasketEventType.foul && _fouledOut(p.id)) {
      setState(() {
        _mode = _Mode.pickBench;
        _subPick = p;
      });
      _toast(
        '${p.fullName} ${d.rules.playerFoulLimit}. faulünü yaptı: '
        'yerine girecek yedeği seçin.',
      );
    }
  }

  Future<void> _swap(String teamId, String outId, String inId) async {
    final list = _court[teamId]!;
    final i = list.indexOf(outId);
    if (i < 0) return;
    final before = [...list];
    final after = [...list]..[i] = inId;
    final ok = await _run(() async {
      await BasketballService.saveOnCourt(
        d.match.id,
        home: _home(teamId),
        ids: after,
      );
      return true;
    });
    if (ok != true || !mounted) return;
    setState(() {
      _court[teamId] = after;
      _clearModeSilently();
    });
    final pin = _player(inId);
    final pout = _player(outId);
    _undo.add(
      _Undo(
        'Değişiklik · ${pin?.shortName ?? ''} ↔ ${pout?.shortName ?? ''}',
        () async {
          await BasketballService.saveOnCourt(
            d.match.id,
            home: _home(teamId),
            ids: before,
          );
          _court[teamId] = before;
        },
      ),
    );
  }

  void _clearModeSilently() {
    _mode = _Mode.none;
    _shooter = null;
    _subPick = null;
  }

  Future<void> _undoLast() async {
    if (_undo.isEmpty) return;
    final u = _undo.removeLast();
    await _run(u.run);
    if (mounted) setState(_clearModeSilently);
  }

  // --------------------------------------------------------------------------
  // Dokunuşlar
  // --------------------------------------------------------------------------

  void _onCourtTap(BasketPlayer p) {
    switch (_mode) {
      case _Mode.assist:
        final s = _shooter;
        if (s != null && p.teamId == s.teamId && p.id != s.id) {
          _clearMode();
          _add(p.teamId, BasketEventType.assist, player: p);
          return;
        }
        _clearMode();
      case _Mode.pickCourt:
        final inn = _subPick;
        if (inn != null && p.teamId == inn.teamId) {
          _swap(p.teamId, p.id, inn.id);
          return;
        }
        _clearMode();
        return;
      case _Mode.pickBench:
        _clearMode();
      case _Mode.none:
        break;
    }
    setState(() => _selected = p);
  }

  void _onBenchTap(BasketPlayer p) {
    final out = _subPick;
    if (_mode == _Mode.pickBench && out != null && out.teamId == p.teamId) {
      _swap(p.teamId, out.id, p.id);
      return;
    }
    setState(() {
      _selected = null;
      _mode = _Mode.pickCourt;
      _subPick = p;
      _shooter = null;
    });
  }

  /// Takımın mola düğmesi: tek dokunuşla o takıma mola yazılır (geri
  /// alınabilir).
  /// Saat çalışıyorsa durur; şeritte "Molayı bitir · süreyi başlat" çıkar.
  Future<void> _timeout(String teamId) async {
    final e = await _add(teamId, BasketEventType.timeout);
    if (e == null || !mounted) return;
    await _stopClock();
    if (mounted) setState(() => _timeoutTeam = teamId);
  }

  // --------------------------------------------------------------------------
  // Maç saati
  // --------------------------------------------------------------------------

  /// Saati kurar: önce ekranda (anında), sonra sunucuda (sunucu saatiyle).
  Future<void> _setClock(int ms, {required bool run}) async {
    final full = d.rules.periodMs(_q);
    ms = ms.clamp(0, full);
    final prev = (d.clockMs, d.clockSince);
    setState(() {
      d.clockMs = ms;
      d.clockSince = run ? d.serverNow : null;
    });
    try {
      final r = await BasketballService.setClock(d.match.id, ms, run: run);
      if (mounted) setState(() => d.applyClock(r));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        d.clockMs = prev.$1;
        d.clockSince = prev.$2;
      });
      _toast('Süre kaydedilemedi, tekrar deneyin.');
    }
  }

  Future<void> _stopClock() async {
    if (d.clockRunning) await _setClock(d.remainingMs(), run: false);
  }

  /// Saate dokunma: çalışıyorsa durur, duruyorsa başlar.
  Future<void> _toggleClock() async {
    if (d.isFinished || _busy) return;
    if (d.clockRunning) {
      await _stopClock();
      return;
    }
    if (!_started) {
      await _run(_ensureStarted);
      if (!_started) return;
    }
    final left = d.remainingMs();
    if (left <= 0) {
      await _onPeriodEnd();
      return;
    }
    setState(() => _timeoutTeam = null);
    await _setClock(left, run: true);
  }

  /// Süre bitti: saat 00:00'da durur, telefon titrer; sonraki çeyrek ya da
  /// (son çeyrekte skor eşit değilse) maçı bitir sorulur.
  Future<void> _onPeriodEnd() async {
    if (_periodEndAsked) return;
    _periodEndAsked = true;
    HapticFeedback.heavyImpact();
    if (d.clockRunning) await _setClock(0, run: false);
    if (!mounted) return;
    final last = _q >= d.rules.quarters;
    final tied = d.score(d.match.homeTeamId) == d.score(d.match.awayTeamId);
    if (last && !tied) {
      await _finish();
    } else {
      await _primary();
    }
    // Vazgeçildiyse bir sonraki dokunuşta yeniden sorulur.
    if (mounted && d.remainingMs() <= 0) _periodEndAsked = false;
  }

  /// Süreyi düzelt: dakika / saniye elle ya da ± düğmeleriyle.
  Future<void> _editClock() async {
    if (d.isFinished) return;
    final wasRunning = d.clockRunning;
    final full = d.rules.periodMs(_q);
    var ms = d.remainingMs();
    final minC = TextEditingController();
    final secC = TextEditingController();
    void fill() {
      final s = (ms / 1000).ceil();
      minC.text = '${s ~/ 60}';
      secC.text = (s % 60).toString().padLeft(2, '0');
    }

    fill();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void bump(int delta) => setD(() {
            ms = (((ms / 1000).ceil() * 1000) + delta).clamp(0, full);
            fill();
          });
          void typed() {
            final m = int.tryParse(minC.text.trim()) ?? 0;
            final sec = int.tryParse(secC.text.trim()) ?? 0;
            setD(() => ms = ((m * 60 + sec) * 1000).clamp(0, full));
          }

          Widget step(String label, int delta) => Expanded(
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => bump(delta),
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          );

          Widget field(TextEditingController c, String label) => SizedBox(
            width: 84,
            child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              onChanged: (_) => typed(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
              decoration: InputDecoration(
                labelText: label,
                labelStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          );

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 12,
            ),
            child: AdminDialogCloseOverlay(
              onClose: () => Navigator.pop(ctx),
              child: Container(
                width: 460,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                decoration: adminDialogDecoration(),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'SÜREYİ DÜZELT · ${d.rules.quarterLabel(_q)}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          field(minC, 'Dakika'),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              ':',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          field(secC, 'Saniye'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          step('−1 dk', -60000),
                          step('−10 sn', -10000),
                          step('−1 sn', -1000),
                          step('+1 sn', 1000),
                          step('+10 sn', 10000),
                          step('+1 dk', 60000),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: kAdminAccent,
                          foregroundColor: kAdminOnAccent,
                          minimumSize: const Size.fromHeight(46),
                        ),
                        onPressed: () => Navigator.pop(ctx, ms),
                        child: Text(
                          wasRunning ? 'KAYDET · SÜRE DEVAM' : 'KAYDET',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    minC.dispose();
    secC.dispose();
    if (result == null || !mounted) return;
    _periodEndAsked = false;
    await _setClock(result, run: wasRunning && result > 0);
  }

  /// Uygulamanın standart onay penceresi (showAdminDecisionDialog).
  Future<bool> _confirm(
    String title,
    String message, {
    String confirmLabel = 'EVET',
    IconData icon = Icons.help_outline_rounded,
    bool cancel = true,
  }) async =>
      await showAdminDecisionDialog(
        context: context,
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        destructive: false,
        icon: icon,
        cancelLabel: cancel ? 'VAZGEÇ' : null,
      ) ==
      true;

  Future<void> _primary() async {
    if (!_started) {
      await _run(_ensureStarted);
      return;
    }
    final next = _q + 1;
    final ot = next > d.rules.quarters;
    final label = '${d.rules.quarterLabel(next)}${ot ? ' (uzatma)' : ''}';
    if (!await _confirm(
      label,
      '$label başlasın mı?',
      confirmLabel: 'BAŞLAT',
      icon: Icons.play_arrow_rounded,
    )) {
      return;
    }
    await _run(() async {
      final full = d.rules.periodMs(next);
      await BasketballService.setQuarter(d.match.id, next, clockMs: full);
      d.quarter = next;
      d.clockMs = full;
      d.clockSince = null;
      _periodEndAsked = false;
    });
  }

  Future<void> _finish() async {
    final hs = d.score(d.match.homeTeamId);
    final as = d.score(d.match.awayTeamId);
    if (hs == as) {
      await _confirm(
        'Skor eşit',
        'Skor $hs–$as. Basketbolda beraberlik yok: uzatma oynanır.',
        confirmLabel: 'TAMAM',
        icon: Icons.info_outline_rounded,
        cancel: false,
      );
      return;
    }
    if (!await _confirm(
      'Maçı bitir',
      'Maç $hs–$as bitsin mi?',
      confirmLabel: 'BİTİR',
      icon: Icons.flag_rounded,
    )) {
      return;
    }
    await _run(() async {
      await BasketballService.setMatchStatus(d.match.id, 'finished');
      d.status = 'finished';
    });
  }

  // --------------------------------------------------------------------------
  // Çizim
  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B1120),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _topBar(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _benchColumn(d.match.homeTeamId),
                      Expanded(child: _courtArea()),
                      _benchColumn(d.match.awayTeamId),
                    ],
                  ),
                ),
              ],
            ),
            if (_mode != _Mode.none) _banner(),
            if (_mode == _Mode.none &&
                _timeoutTeam != null &&
                _selected == null)
              _timeoutBanner(),
            if (_selected != null) _panel(_selected!),
          ],
        ),
      ),
    );
  }

  /// Üst bant (tasarım B): 1. satır takım renginde arma + tam ad ve skor;
  /// 2. satır kapat + son işlem, ortada MOLA · faul · saat, sağda çeyrek / bitir.
  Widget _topBar() {
    final h = d.match.homeTeamId;
    final a = d.match.awayTeamId;
    Widget fouls(String teamId) {
      final f = d.teamFouls(teamId, _q);
      final bonus = f >= d.rules.teamFoulLimit;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: bonus ? const Color(0xFF7F1D1D) : Colors.white10,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          bonus ? 'F$f · BONUS' : 'F$f',
          style: TextStyle(
            color: bonus ? const Color(0xFFFCA5A5) : Colors.white60,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }

    Widget timeoutBtn(String teamId) {
      final color = _colorOf(teamId);
      final n = d.teamCountOf(teamId, {BasketEventType.timeout});
      return Material(
        color: color.withValues(alpha: 0.18),
        shape: StadiumBorder(side: BorderSide(color: color, width: 1.4)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: _busy || d.isFinished ? null : () => _timeout(teamId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.pause_circle_filled_rounded, size: 16, color: color),
                const SizedBox(width: 4),
                Text(
                  n > 0 ? 'MOLA $n' : 'MOLA',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Tasarım B, 1. satır: takım renginde yarım bantlar (arma + tam ad,
    // en çok 2 satır), ortada skor.
    Widget half(String teamId) {
      final home = _home(teamId);
      final t = home ? d.home : d.away;
      final bg = _colorOf(teamId);
      final light = bg.computeLuminance() > 0.55;
      final fg = light ? const Color(0xFF0F172A) : Colors.white;
      final logo = (t?.logoUrl ?? '').isNotEmpty;
      final crest = Container(
        width: 40,
        height: 40,
        padding: EdgeInsets.all(logo ? 4 : 0),
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: logo
            ? ClipOval(
                child: WebSafeImage(
                  url: t!.logoUrl,
                  width: 32,
                  height: 32,
                  fit: BoxFit.contain,
                ),
              )
            : Text(
                (t?.name ?? '').isEmpty ? '?' : t!.name.substring(0, 1),
                style: TextStyle(
                  color: light ? const Color(0xFF0F172A) : bg,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
      );
      final label = Flexible(
        child: Text(
          t?.name ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: home ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            color: fg,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            height: 1.12,
          ),
        ),
      );
      return Expanded(
        child: Container(
          color: bg,
          padding: EdgeInsets.fromLTRB(home ? 16 : 12, 0, home ? 12 : 16, 0),
          child: Row(
            mainAxisAlignment: home
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: home
                ? [label, const SizedBox(width: 10), crest]
                : [crest, const SizedBox(width: 10), label],
          ),
        ),
      );
    }

    final scoreRow = SizedBox(
      height: 54,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          half(h),
          Container(
            width: 140,
            color: const Color(0xFF0B1120),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${d.score(h)} – ${d.score(a)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.w900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          half(a),
        ],
      ),
    );

    // 2. satır ortası: MOLA · faul · saat · faul · MOLA.
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        timeoutBtn(h),
        const SizedBox(width: 8),
        fouls(h),
        const SizedBox(width: 10),
        if (d.isFinished)
          const Text(
            'MAÇ SONU',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          )
        else
          _clockPill(),
        const SizedBox(width: 10),
        fouls(a),
        const SizedBox(width: 8),
        timeoutBtn(a),
      ],
    );

    // Son işlem: kapatın hemen sağında (tek satır).
    final last = _undo.isEmpty ? null : _undo.last;
    final lastInfo = last == null
        ? const SizedBox.shrink()
        : Row(
            children: [
              const Icon(
                Icons.check_circle,
                color: Color(0xFF22C55E),
                size: 16,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  last.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Geri al',
                visualDensity: VisualDensity.compact,
                onPressed: _busy ? null : _undoLast,
                icon: Icon(Icons.undo_rounded, size: 20, color: kAdminAccent),
              ),
            ],
          );

    final controlRow = Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      color: const Color(0xFF111827),
      child: Row(
        children: [
          // Sol ve sağ eşit genişlikte: kontroller ekranın tam ortasında.
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Kapat',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                ),
                Expanded(child: lastInfo),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.5,
            ),
            child: FittedBox(fit: BoxFit.scaleDown, child: controls),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: _busy || d.isFinished ? null : _primary,
                      style: FilledButton.styleFrom(
                        backgroundColor: kAdminAccent,
                        foregroundColor: kAdminOnAccent,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        !_started
                            ? 'BAŞLAT'
                            : d.isFinished
                            ? 'BİTTİ'
                            : 'SONRAKİ ÇEYREK',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_started && !d.isFinished)
                      IconButton(
                        tooltip: 'Maçı bitir',
                        visualDensity: VisualDensity.compact,
                        onPressed: _busy ? null : _finish,
                        icon: const Icon(
                          Icons.flag_rounded,
                          color: Colors.white70,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [scoreRow, controlRow],
    );
  }

  Widget _benchColumn(String teamId) {
    final bench = _bench(teamId);
    final color = _colorOf(teamId);
    final picking = (_mode == _Mode.pickBench && _subPick?.teamId == teamId);
    return Container(
      width: 104,
      color: picking ? color.withValues(alpha: 0.12) : const Color(0xFF0F172A),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 60),
        children: [
          Text(
            'YEDEKLER',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          for (final p in bench)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Draggable<BasketPlayer>(
                data: p,
                feedback: Material(
                  color: Colors.transparent,
                  child: _benchChip(p, color, dragging: true),
                ),
                childWhenDragging: Opacity(
                  opacity: 0.3,
                  child: _benchChip(p, color),
                ),
                child: GestureDetector(
                  onTap: _busy ? null : () => _onBenchTap(p),
                  child: _benchChip(
                    p,
                    color,
                    selected: _mode == _Mode.pickCourt && _subPick?.id == p.id,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _benchChip(
    BasketPlayer p,
    Color color, {
    bool selected = false,
    bool dragging = false,
  }) {
    final out = _fouledOut(p.id);
    return Container(
      width: 92,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: selected
            ? color.withValues(alpha: 0.35)
            : const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected ? color : Colors.white10,
          width: selected ? 2 : 1,
        ),
        boxShadow: dragging
            ? const [BoxShadow(color: Colors.black54, blurRadius: 8)]
            : null,
      ),
      child: Row(
        children: [
          Text(
            '${p.jersey ?? ''}',
            style: TextStyle(
              color: out ? const Color(0xFFF87171) : color,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 5),
          // Futbol tam ekranındaki gibi: üstte ad (kalın), altta soyad.
          Expanded(child: _nameLines(p, dim: out, size: 11.5)),
        ],
      ),
    );
  }

  /// Yuva yerleri (sol yarı saha, ev sahibi); deplasman aynalanır.
  static const _slots = [
    Offset(0.40, 0.50), // PG
    Offset(0.31, 0.17), // SG
    Offset(0.31, 0.83), // SF
    Offset(0.15, 0.30), // PF
    Offset(0.12, 0.70), // C
  ];

  Widget _courtArea() {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final h = box.maxHeight;
        return Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CustomPaint(painter: _FullCourtPainter()),
                ),
              ),
            ),
            for (final teamId in [d.match.homeTeamId, d.match.awayTeamId])
              for (var i = 0; i < _court[teamId]!.length && i < 5; i++)
                if (_player(_court[teamId]![i]) case final p?)
                  Positioned(
                    left:
                        (_home(teamId) ? _slots[i].dx : 1 - _slots[i].dx) * w -
                        48,
                    top: _slots[i].dy * h - 34,
                    width: 96,
                    child: DragTarget<BasketPlayer>(
                      onWillAcceptWithDetails: (det) =>
                          det.data.teamId == teamId && !_busy,
                      onAcceptWithDetails: (det) =>
                          _swap(teamId, p.id, det.data.id),
                      builder: (context, cand, _) => GestureDetector(
                        onTap: _busy ? null : () => _onCourtTap(p),
                        child: _token(p, hovered: cand.isNotEmpty),
                      ),
                    ),
                  ),
          ],
        );
      },
    );
  }

  /// Ad ve soyad iki satır (futbol tam ekranıyla aynı): ad kalın, soyad
  /// biraz küçük; sığmazsa küçülür, kesilmez.
  Widget _nameLines(
    BasketPlayer p, {
    bool dim = false,
    double size = 11.5,
    bool center = false,
  }) {
    final first = p.name.trim();
    final last = p.surname.trim();
    Widget line(String t, TextStyle st) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: center ? Alignment.center : Alignment.centerLeft,
      child: Text(t, maxLines: 1, style: st),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (first.isNotEmpty)
          line(
            first,
            TextStyle(
              color: dim ? Colors.white38 : Colors.white,
              fontSize: size,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
        if (last.isNotEmpty)
          line(
            last,
            TextStyle(
              color: dim
                  ? Colors.white30
                  : Colors.white.withValues(alpha: 0.85),
              fontSize: size * 0.9,
              fontWeight: FontWeight.w500,
              height: 1.1,
            ),
          ),
      ],
    );
  }

  Widget _token(BasketPlayer p, {bool hovered = false}) {
    final color = _colorOf(p.teamId);
    final pts = d.playerPoints(p.id);
    final f = _fouls(p.id);
    final out = _fouledOut(p.id);
    final assistTarget =
        _mode == _Mode.assist &&
        _shooter != null &&
        _shooter!.teamId == p.teamId &&
        _shooter!.id != p.id;
    final subTarget =
        (_mode == _Mode.pickCourt && _subPick?.teamId == p.teamId) ||
        (_mode == _Mode.pickBench && _subPick?.id == p.id);
    final ring = hovered || assistTarget || subTarget
        ? Colors.white
        : Colors.white70;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: hovered || assistTarget || subTarget ? 50 : 44,
          height: hovered || assistTarget || subTarget ? 50 : 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: out ? const Color(0xFF7F1D1D) : color,
            shape: BoxShape.circle,
            border: Border.all(
              color: ring,
              width: hovered || assistTarget || subTarget ? 3 : 2,
            ),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
          ),
          child: Text(
            '${p.jersey ?? ''}',
            style: TextStyle(
              color: color.computeLuminance() > 0.6 && !out
                  ? Colors.black
                  : Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(6),
          ),
          child: _nameLines(p, size: 11, center: true),
        ),
        Text(
          '$pts SAY · F$f',
          style: TextStyle(
            color: out ? const Color(0xFFFCA5A5) : Colors.white,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
          ),
        ),
      ],
    );
  }

  /// Maç saati: dokun = başlat / durdur, basılı tut ya da kalem = düzelt.
  Widget _clockPill() {
    final run = d.clockRunning;
    final color = run ? const Color(0xFF22C55E) : const Color(0xFFFBBF24);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _started ? '${d.rules.quarterLabel(_q)} ' : '',
          style: const TextStyle(
            color: Color(0xFFF87171),
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
        Material(
          color: color.withValues(alpha: 0.16),
          shape: StadiumBorder(side: BorderSide(color: color, width: 1.4)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _toggleClock,
            onLongPress: _editClock,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 10, 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    run ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: color,
                    size: 18,
                  ),
                  const SizedBox(width: 2),
                  BasketClockText(
                    data: d,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        InkWell(
          customBorder: const CircleBorder(),
          onTap: _editClock,
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Icon(Icons.edit_rounded, size: 15, color: Colors.white54),
          ),
        ),
      ],
    );
  }

  /// Mola şeridi: molayı bitirip saati başlatır (ya da yalnız kapatır).
  Widget _timeoutBanner() {
    final id = _timeoutTeam!;
    final t = _home(id) ? d.home : d.away;
    final color = _colorOf(id);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 10,
      child: Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: color, width: 1.5),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pause_circle_filled_rounded, color: color, size: 20),
              const SizedBox(width: 8),
              Text(
                'MOLA · ${t?.shortName ?? t?.name ?? ''}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: _busy || d.isFinished ? null : _toggleClock,
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text(
                  'MOLAYI BİTİR · SÜREYİ BAŞLAT',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                tooltip: 'Kapat',
                onPressed: () => setState(() => _timeoutTeam = null),
                icon: const Icon(Icons.close_rounded, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _banner() {
    final String text;
    switch (_mode) {
      case _Mode.assist:
        text = 'Asist yapan takım arkadaşına dokun';
      case _Mode.pickCourt:
        text = '${_subPick?.shortName ?? ''} kimin yerine? Sahadakine dokun';
      case _Mode.pickBench:
        text = '${_subPick?.shortName ?? ''} yerine girecek yedeğe dokun';
      case _Mode.none:
        text = '';
    }
    return Positioned(
      left: 0,
      right: 0,
      bottom: 10,
      child: Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: kAdminAccent),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Asistte belirgin dolu düğme: asist yoksa tek dokunuşla geç.
              if (_mode == _Mode.assist)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: kAdminAccent,
                    foregroundColor: kAdminOnAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: _clearMode,
                  icon: const Icon(Icons.block_rounded, size: 18),
                  label: const Text(
                    'ASİST YOK',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                )
              else
                TextButton(onPressed: _clearMode, child: const Text('VAZGEÇ')),
            ],
          ),
        ),
      ),
    );
  }

  /// Oyuncu düğme paneli.
  Widget _panel(BasketPlayer p) {
    final color = _colorOf(p.teamId);
    final out = _fouledOut(p.id);
    final (m2, a2) = d.shooting(2, playerId: p.id);
    final (m3, a3) = d.shooting(3, playerId: p.id);
    final (m1, a1) = d.shooting(1, playerId: p.id);
    // Sezonda tutulmayan istatistiğin düğmesi yok (kurallar: Tutulan
    // İstatistikler). Ribaund ayrımı kapalıysa tek RİBAUND (savunma olarak
    // yazılır; toplam ribaundda sayılır).
    final r = d.rules;
    const miss = Color(0xFF94A3B8);
    const reb = Color(0xFF38BDF8);
    final buttons = <(String, String?, Color)>[
      ('+2\nSAYI', BasketEventType.pt2, const Color(0xFF22C55E)),
      if (r.trackMisses) ('+2\nKAÇAN', BasketEventType.miss2, miss),
      ('+3\nSAYI', BasketEventType.pt3, const Color(0xFFF59E0B)),
      if (r.trackMisses) ('+3\nKAÇAN', BasketEventType.miss3, miss),
      ('+1\nSERBEST ATIŞ', BasketEventType.pt1, const Color(0xFF22C55E)),
      if (r.trackMisses) ('SERBEST\nKAÇAN', BasketEventType.miss1, miss),
      if (r.reboundSplit) ...[
        ('HÜCUM\nRİBAUNDU', BasketEventType.oreb, reb),
        ('SAVUNMA\nRİBAUNDU', BasketEventType.dreb, reb),
      ] else if (r.trackRebounds)
        ('RİBAUND', BasketEventType.dreb, reb),
      if (r.trackAssists)
        ('ASİST', BasketEventType.assist, const Color(0xFFA78BFA)),
      if (r.trackTurnovers)
        ('TOP\nKAYBI', BasketEventType.turnover, const Color(0xFFFB923C)),
      if (r.trackSteals)
        ('TOP\nÇALMA', BasketEventType.steal, const Color(0xFF2DD4BF)),
      if (r.trackBlocks)
        ('BLOK', BasketEventType.block, const Color(0xFFE879F9)),
      ('FAUL', BasketEventType.foul, const Color(0xFFF87171)),
      ('DEĞİŞTİR', null, Colors.white),
    ];
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _selected = null),
        child: Container(
          color: Colors.black54,
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: 560,
              constraints: const BoxConstraints(maxWidth: 640),
              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: color.withValues(alpha: 0.7)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: color,
                        child: Text(
                          '${p.jersey ?? ''}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          r.trackMisses
                              ? '${p.fullName}  ·  ${d.playerPoints(p.id)} SAYI  ·  '
                                    '2S $m2/$a2  3S $m3/$a3  SA $m1/$a1  ·  '
                                    'FAUL ${_fouls(p.id)}'
                              : '${p.fullName}  ·  ${d.playerPoints(p.id)} SAYI  ·  '
                                    'FAUL ${_fouls(p.id)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _selected = null),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                  if (out)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'Faul sınırına ulaştı: oyundan çıkmalı.',
                        style: TextStyle(color: Color(0xFFFCA5A5)),
                      ),
                    ),
                  const SizedBox(height: 6),
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 7,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.25,
                    children: [
                      for (final (label, type, c) in buttons)
                        Material(
                          color: c.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _busy
                                ? null
                                : type == null
                                ? () => setState(() {
                                    _selected = null;
                                    _mode = _Mode.pickBench;
                                    _subPick = p;
                                    _shooter = null;
                                  })
                                : () => _action(p, type),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: c,
                                      fontWeight: FontWeight.w900,
                                      fontSize: label.startsWith('+')
                                          ? 15
                                          : label.length <= 4
                                          ? 18
                                          : 12,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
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
    );
  }
}

/// Yatay tam saha: parke, orta çizgi + çember, iki boyalı alan, üçlük
/// çizgileri, potalar.
class _FullCourtPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFB7793F), Color(0xFFC98C4F), Color(0xFFB7793F)],
        ).createShader(Offset.zero & size),
    );
    final plank = Paint()
      ..color = Colors.black.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var y = 0.0; y < h; y += h / 10) {
      canvas.drawLine(Offset(0, y), Offset(w, y), plank);
    }
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final m = h * 0.04;
    canvas.drawRect(Rect.fromLTRB(m, m, w - m, h - m), line);
    canvas.drawLine(Offset(w / 2, m), Offset(w / 2, h - m), line);
    canvas.drawCircle(Offset(w / 2, h / 2), h * 0.14, line);
    for (final left in [true, false]) {
      final baseX = left ? m : w - m;
      final dir = left ? 1.0 : -1.0;
      final keyLen = w * 0.15;
      final keyH = h * 0.34;
      final keyRect = Rect.fromLTRB(
        left ? baseX : baseX - keyLen,
        (h - keyH) / 2,
        left ? baseX + keyLen : baseX,
        (h + keyH) / 2,
      );
      canvas.drawRect(
        keyRect,
        Paint()..color = kAdminAccent.withValues(alpha: 0.3),
      );
      canvas.drawRect(keyRect, line);
      canvas.drawCircle(Offset(baseX + dir * keyLen, h / 2), keyH / 2, line);
      // Üçlük: köşelerde düz, ortada yay.
      final hoop = Offset(baseX + dir * w * 0.045, h / 2);
      final r3 = h * 0.42;
      final top = h / 2 - r3;
      final bottom = h / 2 + r3;
      final cornerX = hoop.dx;
      canvas.drawLine(Offset(baseX, top), Offset(cornerX, top), line);
      canvas.drawLine(Offset(baseX, bottom), Offset(cornerX, bottom), line);
      canvas.drawArc(
        Rect.fromCircle(center: hoop, radius: r3),
        left ? -1.5708 : 1.5708,
        3.14159,
        false,
        line,
      );
      canvas.drawCircle(
        hoop,
        h * 0.025,
        Paint()
          ..color = const Color(0xFFEA580C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
