import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/services/app_session.dart';
import '../../../core/utils/string_utils.dart';
import '../../auth/screens/login_screen.dart';
import '../../../core/widgets/app_name_band.dart';
import 'kura_globe.dart';
import 'kura_live_band.dart' show kuraCountdownClock, kuraWhen;
import 'kura_models.dart';
import 'kura_service.dart';
import 'kura_sounds.dart';
import 'kura_voice.dart';
import 'kura_tree.dart';

/// Play-Off canlı kurası ekranı (web + mobil, aynı ekran).
///
/// Yetkili (admin / turnuva sahibi) düğmelerle kurayı ilerletir; izleyici
/// düğme görmez, her adım `kura:<id>` Broadcast konusundan anında gelir.
/// Her top: küre karışır → top boğazdan çıkar, ekranın ortasında ikiye
/// açılır (alkış) → takım ~2 sn ortada → kart belli olduysa maç kartı
/// gösterilip ağaca geçer, değilse arma ağaçtaki yerine uçar.
/// Kura linkinden kuranın kimliği (`yonetim.ligmasasi.com/kura/<id>`).
String? kuraIdFromLink(String link) {
  final u = Uri.tryParse(link);
  if (u == null || !u.host.endsWith('ligmasasi.com')) return null;
  final seg = u.pathSegments;
  if (seg.length < 2 || seg.first != 'kura') return null;
  return RegExp(r'^[0-9a-f-]{36}$').hasMatch(seg[1]) ? seg[1] : null;
}

class KuraScreen extends StatefulWidget {
  const KuraScreen({super.key, required this.kuraId, this.initial});

  final String kuraId;

  /// Başlatınca dönen durum (sunucuya yeniden sorulmaz).
  final Map<String, dynamic>? initial;

  static Future<void> open(
    BuildContext context,
    String id, {
    Map<String, dynamic>? initial,
    bool replace = false,
  }) {
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'KuraScreen'),
      builder: (_) => KuraScreen(kuraId: id, initial: initial),
    );
    return replace
        ? Navigator.of(context).pushReplacement(route)
        : Navigator.of(context).push(route);
  }

  /// Paylaşılan web adresi.
  static String link(String id) => 'https://yonetim.ligmasasi.com/kura/$id';

  @override
  State<KuraScreen> createState() => _KuraScreenState();
}

class _KuraScreenState extends State<KuraScreen> with TickerProviderStateMixin {
  static const _bg = kuraBg;

  final _sounds = KuraSounds.instance;

  /// Spiker (ağacın sesleri üretildiyse; yoksa sessiz).
  KuraVoice? _voice;

  /// Şu an izleyenler (uygulama / web).
  final _viewers = ValueNotifier(const KuraViewers());
  KuraState? _target;
  KuraState? _shownS;

  /// Ağaç penceresi gösterilen durumu buradan izler.
  final _shownVN = ValueNotifier<KuraState?>(null);
  KuraState? get _shown => _shownS;
  set _shown(KuraState? v) {
    _shownS = v;
    _shownVN.value = v;
  }

  String? _error;
  bool _loading = true;
  bool _pumping = false;
  bool _busy = false;
  bool _acting = false;
  bool _auto = false;
  int _gap = 3;
  bool? _controlsOpen;
  String? _note;
  StreamSubscription<Map<String, dynamic>?>? _sub;
  Timer? _poll;
  DateTime _lastMsg = DateTime.now();
  ModalRoute<dynamic>? _route;
  final _gapCtl = TextEditingController(text: '3');

  // Küreler.
  final Map<String, GlobeSim> _sims = {};
  final Map<String, GlobalKey> _globeKeys = {};

  // Kart Torbası (sıradaki torbanın kartları: P1, P2, ...).
  final _cardSim = GlobeSim(kuraCardBallColor);
  final _cardGlobeKey = GlobalKey();
  final _pillKey = GlobalKey();

  /// Planlı kurada geri sayım yenilemesi.
  Timer? _clock;

  /// Fikstür kurası: yönetim kimde (yalnız yetkililere; 5 sn'de bir).
  Map<String, dynamic>? _ctlState;
  Timer? _ctlPoll;
  bool _ctlBusy = false;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  // Torba listesi (doldurma).
  String? _introPool;
  final Set<int> _introMoved = {};
  final Map<int, GlobalKey> _introKeys = {};

  // Ağaç.
  final Map<String, GlobalKey> _boxKeys = {};
  final Map<String, GlobalKey> _slotKeys = {};
  final _treeScroll = ScrollController();
  final _pageScroll = ScrollController();
  String? _flash;
  final Set<String> _hidden = {};

  // Gösteri katmanı.
  final _fxKey = GlobalKey();
  bool _dim = false;
  final List<_Flyer> _flyers = [];
  _Scene? _scene;
  _Hand? _hand;
  final _cardKey = GlobalKey();
  final Map<String, GlobalKey> _cardSlotKeys = {};

  late final AnimationController _capFly = _ctl(1050);
  late final AnimationController _wobble = _ctl(600);
  late final AnimationController _split = _ctl(780);
  late final AnimationController _crestIn = _ctl(560);
  late final AnimationController _rays = _ctl(3400);
  late final AnimationController _texts = _ctl(900);
  late final AnimationController _roll = _ctl(1000);
  late final AnimationController _textOut = _ctl(300);
  late final AnimationController _cardIn = _ctl(420);
  late final AnimationController _crestToCard = _ctl(650);
  late final AnimationController _pulse = _ctl(900);
  late final AnimationController _cardFly = _ctl(800);
  late final AnimationController _crestFly = _ctl(820);
  late final AnimationController _handCtl = _ctl(1700);

  AnimationController _ctl(int ms) => AnimationController(
    vsync: this,
    duration: Duration(milliseconds: ms),
  );

  List<AnimationController> get _ctls => [
    _capFly,
    _wobble,
    _split,
    _crestIn,
    _rays,
    _texts,
    _roll,
    _textOut,
    _cardIn,
    _crestToCard,
    _pulse,
    _cardFly,
    _crestFly,
    _handCtl,
  ];

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    unawaited(_sounds.init());
    _sounds.on.addListener(_onSoundToggle);
    if (!kIsWeb) unawaited(WakelockPlus.enable().catchError((_) {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _route = ModalRoute.of(context);
      LeagueSwitchScope.setBandHidden(_route, true);
      LeagueSwitchScope.setWebWide(_route, true);
    });
    final init = widget.initial;
    if (init != null) {
      _apply(KuraState.fromMap(init, canControl: true));
      _loading = false;
    } else {
      unawaited(_load());
    }
    _sub =
        KuraService.watch(
          widget.kuraId,
          onViewers: (v) {
            if (mounted) _viewers.value = v;
          },
        ).listen((m) {
          _lastMsg = DateTime.now();
          if (m == null) {
            // (Yeniden) bağlandı: kaçırılan adımlar için durumu oku.
            unawaited(_load());
            return;
          }
          final cur = _target;
          if (cur == null) return;
          // Planlı kura başladı: görünüm (güncel sıralama) yeniden okunur.
          if (cur.isScheduled && m['status'] != 'scheduled') {
            unawaited(_load());
            return;
          }
          try {
            _receive(
              KuraState.fromMap(
                m,
                config: cur.config,
                canControl: cur.canControl,
              ),
            );
          } catch (_) {}
        });
    // Yayın kaçarsa: canlı kurada sessizlik uzarsa durum yeniden okunur
    // (otomatik kurada adımlar en çok ~16 sn arayla gelir).
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      final t = _target;
      if (t == null || !t.isLive || _busy) return;
      if (DateTime.now().difference(_lastMsg).inSeconds >= 20) {
        unawaited(_load());
      }
    });
    _ctlPoll = Timer.periodic(const Duration(seconds: 5), (_) => _loadCtl());
    // Planlı kura: saniye saniye geri sayım ve (yayın kaçarsa) saati
    // geçince 3 sn'de bir başlama kontrolü.
    _clock = Timer.periodic(const Duration(seconds: 1), (tm) {
      final t = _target;
      if (t == null || !t.isScheduled || !mounted) return;
      setState(() {});
      final at = t.scheduledAt;
      if (at != null && DateTime.now().isAfter(at) && tm.tick % 3 == 0) {
        unawaited(_load());
      }
    });
  }

  @override
  void dispose() {
    _auto = false;
    _ticker.dispose();
    _sub?.cancel();
    _poll?.cancel();
    _clock?.cancel();
    _ctlPoll?.cancel();
    _cardSim.dispose();
    _viewers.dispose();
    _shownVN.dispose();
    for (final c in _ctls) {
      c.dispose();
    }
    for (final f in _flyers) {
      f.ctl.dispose();
    }
    _gapCtl.dispose();
    _treeScroll.dispose();
    _pageScroll.dispose();
    _sounds.on.removeListener(_onSoundToggle);
    _voice?.dispose();
    unawaited(_sounds.stopAll());
    if (!kIsWeb) unawaited(WakelockPlus.disable().catchError((_) {}));
    LeagueSwitchScope.setBandHidden(_route, false);
    LeagueSwitchScope.setWebWide(_route, false);
    super.dispose();
  }

  void _onTick(Duration now) {
    final dt = math.min(0.034, (now - _lastTick).inMicroseconds / 1e6);
    _lastTick = now;
    if (dt <= 0) return;
    for (final s in _sims.values) {
      if (s.moving) s.tick(dt);
    }
    if (_cardSim.moving) _cardSim.tick(dt);
  }

  // ------------------------------------------------------------ durum

  Future<void> _load() async {
    try {
      final m = await KuraService.get(widget.kuraId);
      if (!mounted) return;
      if (m == null) {
        setState(() {
          _loading = false;
          _error = 'Kura bulunamadı ya da görme yetkiniz yok.';
        });
        return;
      }
      _lastMsg = DateTime.now();
      final s = KuraState.fromMap(m);
      if (_target == null) {
        _apply(s);
        setState(() => _loading = false);
      } else {
        _receive(s);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_target == null) _error = KuraService.message(e);
      });
    }
  }

  /// İlk durum / geride kalınca doğrudan atlama (animasyonsuz).
  void _apply(KuraState s) {
    _voice?.stop();
    _voiceFor(s);
    _target = s;
    _shown = s;
    _introPool = null;
    _hidden.clear();
    _scene = null;
    _hand = null;
    _dim = false;
    _syncSims(s);
    if (_ctlState == null) unawaited(_loadCtl());
    if (mounted) setState(() {});
  }

  /// Fikstür kurası yönetimi: kimde, devir isteği (yalnız yetkili ekranı).
  Future<void> _loadCtl() async {
    final t = _target;
    if (t == null || !t.isFixture || !t.canControl) return;
    if (!(t.isLive || t.isScheduled)) return;
    try {
      final m = await KuraService.controlState(t.id);
      if (mounted) setState(() => _ctlState = m);
    } catch (_) {}
  }

  bool get _ctlMine => _ctlState?['mine'] == true;

  Future<void> _ctlAct(String action) async {
    final t = _target;
    if (t == null || _ctlBusy) return;
    setState(() => _ctlBusy = true);
    try {
      final m = await KuraService.control(t.id, action);
      if (mounted) setState(() => _ctlState = m);
    } catch (e) {
      if (mounted) _snack(KuraService.message(e));
    } finally {
      if (mounted) setState(() => _ctlBusy = false);
    }
  }

  /// Spiker sesleri: kura sürüyorsa ve ses açıksa önceden indirilir.
  void _voiceFor(KuraState s) {
    if (_voice != null || s.isDone || s.isCancelled || s.isFixture) return;
    _voice = KuraVoice(s.bracketId);
    if (_sounds.on.value) unawaited(_voice!.load());
  }

  void _onSoundToggle() {
    final v = _voice;
    if (v == null) return;
    if (_sounds.on.value) {
      unawaited(v.load());
    } else {
      v.stop();
    }
  }

  void _syncSims(KuraState s) {
    for (final p in s.config.pools) {
      final sim = _sims.putIfAbsent(p.code, () => GlobeSim(p.color));
      sim.mixT = 0;
      sim.rest(s.left(p.code));
    }
    final cp = s.curPool;
    _cardSim.mixT = 0;
    _cardSim.rest(
      0,
      labels: cp == null || !cp.randomCard ? const [] : s.cardsLeft(cp.code),
    );
    _markActive(s);
  }

  void _markActive(KuraState s) {
    final cp = s.curPool;
    for (final e in _sims.entries) {
      e.value.active = e.key == cp?.code;
    }
    _cardSim.active = cp != null && cp.randomCard && s.ready;
  }

  void _receive(KuraState s) {
    final t = _target;
    if (t != null && s.seq <= t.seq) return;
    _target = s;
    unawaited(_pump());
  }

  bool _sameAs(KuraState a, KuraState b) =>
      a.step == b.step && setEquals(a.filled, b.filled) && a.status == b.status;

  /// Gösterilen durumu sunucudakine adım adım (animasyonla) yetiştirir.
  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (mounted) {
        final t = _target!, cur = _shown!;
        if (_sameAs(cur, t)) {
          if (cur.seq != t.seq) _shown = t;
          break;
        }
        // Çok geride (arka plandan dönüş, geç katılım) ya da kura kapandı:
        // animasyonsuz atla.
        if (t.step - cur.step > 2 || t.isCancelled || t.step < cur.step) {
          _apply(t);
          break;
        }
        // Torba, sırası gelince (gösterilen adımın torbası) doldurulur;
        // geride kalan izleyicide önce önceki toplar çekilir.
        final cp = cur.curPool?.code;
        final add = [
          if (cp != null && t.filled.contains(cp) && !cur.filled.contains(cp))
            cp,
        ];
        if (add.isNotEmpty) {
          // Sonrası da bekliyorsa (geride): kısa animasyonla yetiş.
          await _fillAnim(cur, add, fast: t.step > cur.step);
          _shown = t.at(
            step: cur.step,
            filled: {...cur.filled, ...add},
            status: 'live',
          );
          _markActive(_shown!);
          if (mounted) setState(() {});
          continue;
        }
        if (cur.step < t.step) {
          final r = t.revealed[cur.step];
          // Sonraki turun torbaları ayrıca (animasyonla) doldurulur.
          final next = t.at(
            step: cur.step + 1,
            filled: cur.filled,
            status: cur.step + 1 == t.step ? t.status : 'live',
          );
          // Bir adım daha bekliyorsa (geride kaldı): kısa animasyon; ekranlar
          // birbirinden kopmaz (çok gerideyse yukarıda animasyonsuz atlanır).
          await _drawAnim(cur, next, r, fast: t.step - cur.step >= 2);
          _shown = next;
          _markActive(next);
          if (mounted) setState(() {});
          if (next.isDone) unawaited(_sounds.play('finale'));
          continue;
        }
        _apply(t);
        break;
      }
    } catch (e, st) {
      debugPrint('kura anim: $e\n$st');
      final t = _target;
      if (t != null && mounted) _apply(t);
    } finally {
      _pumping = false;
      _busy = false;
      _note = null;
      if (mounted) setState(() {});
    }
  }

  // ------------------------------------------------------------ yetkili

  Future<void> _act(String action) async {
    final s = _target;
    if (s == null || _acting) return;
    setState(() => _acting = true);
    try {
      final m = await KuraService.act(s.id, action, s.seq);
      if (!mounted) return;
      _lastMsg = DateTime.now();
      _receive(
        KuraState.fromMap(m, config: s.config, canControl: s.canControl),
      );
    } catch (e) {
      if (!mounted) return;
      if (KuraService.isStale(e)) {
        await _load();
      } else {
        _auto = false;
        _snack(KuraService.message(e));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _onGo() async {
    // Web: ilk dokunuş ses kilidini açar (kullanıcı sesi kapattıysa açmaz).
    if (kIsWeb && !_sounds.on.value && !_sounds.chosen) {
      unawaited(_sounds.setOn(true, byUser: false));
    }
    final s = _target;
    if (s == null || _busy || _acting || _auto) return;
    final a = s.nextAct;
    if (a == 'done') return;
    await _act(a);
  }

  Future<void> _waitIdle() async {
    while (mounted && (_pumping || _busy || _acting)) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  Future<void> _toggleAuto() async {
    if (_auto) {
      setState(() => _auto = false);
      return;
    }
    if (kIsWeb && !_sounds.on.value && !_sounds.chosen) {
      unawaited(_sounds.setOn(true, byUser: false));
    }
    setState(() => _auto = true);
    var first = true;
    while (mounted && _auto) {
      await _waitIdle();
      if (!mounted || !_auto) break;
      final s = _target;
      if (s == null ||
          !(s.isLive || s.isScheduled) ||
          s.nextAct == 'done' ||
          (s.auto && s.isLive)) {
        break;
      }
      if (!first) {
        // Toplar arası bekleme (durdurulabilir); torbada son top kaldıysa
        // en çok 1,5 sn (çıkacak takım belli).
        final lastBall =
            s.nextAct == 'draw' &&
            (s.step + 1 >= s.config.steps.length ||
                s.config.steps[s.step + 1].pool != s.config.steps[s.step].pool);
        final ms = lastBall ? math.min(_gap * 1000, 1500) : _gap * 1000;
        final end = DateTime.now().add(Duration(milliseconds: ms));
        while (mounted && _auto && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (!mounted || !_auto) break;
      }
      first = false;
      await _act(_target!.nextAct);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (mounted) setState(() => _auto = false);
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kurayı Kapat'),
        content: const Text(
          'Kura burada biter; izleyenler "Kura kapatıldı" görür. '
          'Prova ise sonuç zaten kaydedilmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Kurayı Kapat'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _auto = false;
    await _act('cancel');
  }

  Future<void> _newProva() async {
    final s = _target;
    if (s == null) return;
    try {
      final m = s.isFixture
          ? await KuraService.fixtureProva(
              s.seasonId,
              doubleRound: s.config.fixtureDouble,
              auto: false,
            )
          : await KuraService.start(s.bracketId, 'prova');
      if (!mounted) return;
      await KuraScreen.open(context, '${m['id']}', initial: m, replace: true);
    } catch (e) {
      if (mounted) _snack(KuraService.message(e));
    }
  }

  // ------------------------------------------------------------ konumlar

  Rect? _rectOf(GlobalKey? k) {
    final box = k?.currentContext?.findRenderObject();
    final fx = _fxKey.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        fx is! RenderBox ||
        !box.attached ||
        !box.hasSize) {
      return null;
    }
    return box.localToGlobal(Offset.zero, ancestor: fx) & box.size;
  }

  Size get _fxSize {
    final fx = _fxKey.currentContext?.findRenderObject();
    return fx is RenderBox && fx.hasSize ? fx.size : MediaQuery.sizeOf(context);
  }

  Future<void> _frame() => WidgetsBinding.instance.endOfFrame;

  Future<void> _wait(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> _reveal(GlobalKey? k) async {
    final c = k?.currentContext;
    if (c == null) return;
    await Scrollable.ensureVisible(
      c,
      alignment: 0.5,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeInOut,
    );
  }

  // ------------------------------------------------------------ doldurma

  Future<void> _fillAnim(
    KuraState cur,
    List<String> pools, {
    bool fast = false,
  }) async {
    _busy = true;
    for (final code in pools) {
      final pool = cur.config.poolOf[code]!;
      final sim = _sims.putIfAbsent(code, () => GlobeSim(pool.color));
      await _reveal(_globeKeys[code]);
      for (final e in _sims.entries) {
        e.value.active = e.key == code;
      }
      _cardSim.active = pool.randomCard;
      sim.rest(0);
      _cardSim.rest(0);
      _introPool = code;
      _introMoved.clear();
      _note = (pool.label ?? '').isNotEmpty
          ? '${pool.label} torbası dolduruluyor'
          : '${pool.name} dolduruluyor';
      if (mounted) setState(() {});
      if (!fast) _voice?.say(['fill:$code']);
      await _wait(fast ? 500 : 1500);
      for (final m in pool.members) {
        if (!mounted) return;
        setState(() => _introMoved.add(m.idx));
        unawaited(_dropIn(cur, pool, m, sim));
        await _wait(fast ? 180 : 430);
      }
      await _wait(fast ? 300 : 700);
      if (pool.randomCard) {
        // Kart Torbası (eski kuralar): kartlar (P1, P2, ...) küreye atılır.
        _note = 'Kartlar Kart Torbası\'na atılıyor';
        if (mounted) setState(() {});
        final cards = cur.at(filled: {...cur.filled, code}).cardsLeft(code);
        for (final l in cards) {
          if (!mounted) return;
          _cardSim.drop(label: l);
          unawaited(_sounds.play('drop'));
          await _wait(320);
        }
        await _wait(600);
      }
    }
    _introPool = null;
    _note = 'Toplar karıştırılıyor';
    if (mounted) setState(() {});
    final mix = [
      for (final c in pools) _sims[c],
      if (pools.any((c) => cur.config.poolOf[c]?.randomCard == true)) _cardSim,
    ].whereType<GlobeSim>();
    for (final s in mix) {
      s.mixT = 1;
    }
    unawaited(_sounds.startMix());
    await _wait(fast ? 800 : 1800);
    for (final s in mix) {
      s.mixT = 0;
    }
    unawaited(_sounds.stopMix());
    await _wait(fast ? 200 : 450);
    _note = null;
  }

  Future<void> _dropIn(
    KuraState cur,
    KuraPool pool,
    KuraMember m,
    GlobeSim sim,
  ) async {
    final from = _rectOf(_introKeys[m.idx]);
    final g = _rectOf(_globeKeys[pool.code]);
    if (from == null || g == null) {
      sim.drop();
      return;
    }
    final team = cur.team(m.teamId);
    final ballD = 2 * GlobeSim.rb * g.width / 2;
    final to = Offset(
      g.center.dx,
      g.top + g.height / 2 - GlobeSim.lim * g.width / 2,
    );
    final f = _Flyer(
      ctl: _ctl(780),
      from: from.center,
      to: to,
      fromSize: from.width,
      toSize: ballD,
      color: pool.color,
      team: team,
    );
    setState(() => _flyers.add(f));
    unawaited(_sounds.play('fly', volume: 0.6));
    await f.ctl.forward();
    if (!mounted) return;
    setState(() => _flyers.remove(f));
    f.ctl.dispose();
    sim.drop();
    unawaited(_sounds.play('drop'));
  }

  // ------------------------------------------------------------ top çekme

  /// [fast]: ekran geride (sonraki adım da gelmiş) → karıştırma ve el yok,
  /// beklemeler kısa.
  Future<void> _drawAnim(
    KuraState cur,
    KuraState next,
    KuraReveal r, {
    bool fast = false,
  }) async {
    _busy = true;
    final cfg = cur.config;
    final pool = cfg.poolOf[r.pool]!;
    final tie = cfg.tieOf[r.tie]!;
    final member = pool.member(r.idx)!;
    final team =
        cur.team(member.teamId) ?? KuraTeam(id: member.teamId, name: 'Takım');
    final sim = _sims.putIfAbsent(pool.code, () => GlobeSim(pool.color));
    for (final e in _sims.entries) {
      e.value.active = e.key == pool.code;
    }
    _note = 'Top çekiliyor';
    if (mounted) setState(() {});
    final slotKey = '${tie.code}:${r.side}';

    // Küre görünsün (telefonda sayfa ağaca kaymış olabilir).
    await _reveal(_globeKeys[pool.code]);
    await _frame();
    // Görünmüyorsa (arka planda): yalnız durumu ilerlet.
    final g0 = _rectOf(_globeKeys[pool.code]);
    if (g0 == null) {
      sim.take();
      return;
    }

    // 1) Küre döner, toplar karışır; sonra durur. Kürede tek top kaldıysa
    // karıştırılmaz: el doğrudan alır. Geride kalan ekranda ikisi de yok.
    if (fast) {
      await _frame();
    } else if (sim.count > 1) {
      sim.mixT = 1;
      unawaited(_sounds.startMix());
      await _wait(1700);
      sim.mixT = 0;
      unawaited(_sounds.stopMix());
      // Spiker: "Birinci torbadan çıkan takım..." (el uzanırken).
      _voice?.say(['pool:${pool.code}']);
      await _wait(1000);
    } else {
      _voice?.say(['pool:${pool.code}']);
      await _wait(400);
    }
    if (!mounted) return;
    // 2) El küreye uzanır, en üstteki topu alıp boğazdan çıkarır.
    final g = _rectOf(_globeKeys[pool.code]) ?? g0;
    final gr = g.width / 2;
    final ballSize = 2 * GlobeSim.rb * gr;
    final neck = Offset(g.center.dx, g.top - 24);
    var ballFrom = neck;
    if (fast) {
      final bp = sim.take() ?? const Offset(0, -0.5);
      ballFrom = Offset(g.center.dx + bp.dx * gr, g.center.dy + bp.dy * gr);
    } else {
      final h = _Hand(
        from: Offset(g.center.dx, g.top - g.width * 0.55),
        // Seçilen top hâlâ yuvarlanıyor olabilir: el onu canlı izler.
        target: () {
          final b = sim.aim() ?? const Offset(0, 0.5);
          return Offset(g.center.dx + b.dx * gr, g.center.dy + b.dy * gr);
        },
        out: neck,
        ballSize: ballSize,
        size: g.width * 0.42,
        color: pool.color,
      );
      var taken = false;
      void onHand() {
        if (!taken && _handCtl.value >= _Hand.gripAt) {
          taken = true;
          h.grabbed = h.target();
          sim.take();
          setState(() => h.holding = true);
        }
      }

      _handCtl
        ..value = 0
        ..addListener(onHand);
      setState(() => _hand = h);
      await _handCtl.forward();
      _handCtl.removeListener(onHand);
      if (!taken) sim.take();
    }
    if (!mounted) return;
    unawaited(_sounds.play('whoosh'));

    final size = _fxSize;
    final wide = size.width >= 600;
    final cd = wide ? 136.0 : 104.0;
    final center = Offset(
      size.width / 2,
      math.max(cd / 2 + 70, math.min(size.height / 2 - 40, size.height - 260)),
    );
    _hidden.add(slotKey);
    _hand = null;
    _scene = _Scene(
      ballFrom: ballFrom,
      ballSize: ballSize,
      neck: neck,
      center: center,
      cd: cd,
      color: pool.color,
      team: team,
      seed: member.seed,
      pool: pool,
      tie: tie,
      side: r.side,
      target: kuraTarget(cfg, pool, tie, r.side),
      cardLabel: pool.cardLabel(cfg, r.tie, r.side),
      sparks: _Spark.make(pool.color),
    );
    for (final c in _ctls) {
      c.value = 0;
    }
    setState(() => _dim = true);

    // 3) Top dönerek ekranın ortasına gelir.
    await _capFly.forward();
    unawaited(_sounds.play('roll'));
    if (!fast) await _wobble.forward();
    // 4) Top ikiye açılır; alkış. Spiker takımı (ve kartı) söyler: alkış
    // kısılır.
    final teamLine = 'team:${team.id}';
    final voiced = !fast && (_voice?.has(teamLine) ?? false);
    unawaited(_sounds.play('reveal', volume: voiced ? 0.5 : 1));
    if (voiced) {
      _voice!.say([
        teamLine,
        if (!pool.randomCard) 'card:${tie.code}',
      ], delay: const Duration(milliseconds: 250));
    }
    unawaited(_split.forward());
    unawaited(_crestIn.forward());
    unawaited(_rays.forward());
    unawaited(_texts.forward());
    final sc = _scene!;
    if (!pool.randomCard) {
      // Kart sırayla: takım ve gideceği kart (P1, P2, ...) birlikte görünür.
      sc.cardLanded = true;
      await _wait(fast ? 1100 : 2400);
    } else {
      await _cardDraw(
        sc,
        size,
        center,
        cd,
        voice: voiced ? 'card:${tie.code}' : null,
      );
    }
    // 5) Yazılar söner.
    await _textOut.forward();

    final drawn = next.tieDrawn(tie.code);
    if (drawn) {
      // 6a) Maç kartı ortada, sonra ağaçtaki kutusuna. Spiker eşleşmeyi
      // söyler (takım + kart sözünün arkasından).
      setState(() => _scene!.card = next);
      if (voiced) {
        final h = next.teamAt(tie.code, 'h'), a = next.teamAt(tie.code, 'a');
        if (h != null && a != null) {
          _voice!.say(['pair:$h:$a'], within: const Duration(seconds: 3));
        }
      }
      await _frame();
      // Kart henüz %85 ölçekte: yuvanın tam boydaki yeri hesaplanır.
      final card0 = _rectOf(_cardKey);
      final slot0 = _rectOf(_cardSlotKeys[r.side]);
      if (card0 != null && slot0 != null) {
        const k = 0.85;
        final cc = card0.center;
        _scene!.cardSlot = Rect.fromCenter(
          center: cc + (slot0.center - cc) / k,
          width: slot0.width / k,
          height: slot0.height / k,
        );
      }
      unawaited(_cardIn.forward());
      unawaited(_sounds.play('fly'));
      await _crestToCard.forward();
      setState(() => _scene!.crestInCard = true);
      unawaited(_sounds.play('thud'));
      unawaited(_pulse.forward());
      await _wait(fast ? 700 : 1600);
      setState(() => _dim = false);
      await _reveal(_boxKeys[tie.code]);
      await _frame();
      _scene!.cardRect = _rectOf(_cardKey);
      _scene!.flyTo = _rectOf(_boxKeys[tie.code]);
      unawaited(_sounds.play('whoosh', volume: 0.8));
      await _cardFly.forward();
    } else {
      // 6b) Yalnız bu taraf belli: arma ağaçtaki yerine uçar.
      setState(() => _dim = false);
      await _reveal(_boxKeys[tie.code]);
      await _frame();
      _scene!.flyTo = _rectOf(_slotKeys[slotKey]);
      unawaited(_sounds.play('fly'));
      await _crestFly.forward();
      unawaited(_sounds.play('thud', volume: 0.7));
    }
    _hidden.remove(slotKey);
    _flash = slotKey;
    _scene = null;
    if (mounted) setState(() {});
  }

  /// Kart Torbası'ndan takımın kartı çekilir: top ortaya uçar, kart açılır.
  Future<void> _cardDraw(
    _Scene sc,
    Size size,
    Offset center,
    double cd, {
    String? voice,
  }) async {
    await _wait(1300);
    _cardSim.mixT = 1;
    unawaited(_sounds.startMix());
    await _wait(1000);
    final cg = _rectOf(_cardGlobeKey);
    final cp = _cardSim.take(label: sc.cardLabel) ?? const Offset(0, -0.5);
    _cardSim.mixT = 0;
    unawaited(_sounds.stopMix());
    unawaited(_sounds.play('whoosh'));
    await _frame();
    final pill = _rectOf(_pillKey);
    final cgr = (cg?.width ?? 100) / 2;
    sc.cardFrom = cg == null
        ? Offset(size.width - 40, center.dy)
        : Offset(cg.center.dx + cp.dx * cgr, cg.center.dy + cp.dy * cgr);
    sc.cardTo = pill?.center ?? center + Offset(0, cd / 2 + 96);
    sc.cardFromSize = 2 * GlobeSim.rb * cgr;
    if (mounted) setState(() {});
    unawaited(_rollTicks());
    await _roll.forward();
    if (!mounted) return;
    setState(() => sc.cardLanded = true);
    unawaited(_sounds.play('thud'));
    if (voice != null) _voice?.say([voice]);
    await _wait(1900);
  }

  Future<void> _rollTicks() async {
    for (var i = 0; i < 7 && mounted && _scene != null; i++) {
      unawaited(_sounds.play('tick', volume: 0.6));
      await _wait(90 + i * 14);
    }
  }

  // ------------------------------------------------------------ ekran

  @override
  Widget build(BuildContext context) {
    final s = _shown;
    return Scaffold(
      backgroundColor: _bg,
      // Ses düğmesi yok: telefonda ses açık; web'de tarayıcı ilk dokunuşu
      // bekler, ilk dokunuşta açılır.
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (kIsWeb && !_sounds.on.value && !_sounds.chosen) {
            unawaited(_sounds.setOn(true, byUser: false));
          }
        },
        child: SafeArea(
          // expand: gösteri katmanları boşken (SizedBox.shrink) yığın sıfır
          // boyuta düşmesin; düşerse açılan top, arma ve sayfa kırpılır.
          child: Stack(
            key: _fxKey,
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: _page(s)),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 400),
                    opacity: _dim ? 1 : 0,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          colors: [Color(0xED080E20), Color(0xF7020610)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              for (final f in _flyers) _flyer(f),
              if (_hand != null) _handLayer(_hand!),
              if (_scene != null) ..._sceneLayers(_scene!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(KuraState? s) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (s == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error ?? 'Kura açılamadı.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kuraMuted, fontSize: 15),
              ),
              const SizedBox(height: 16),
              // Web'de girişsiz açılan prova linki: yetkili girişi.
              if (kIsWeb &&
                  Supabase.instance.client.auth.currentSession == null)
                FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LoginScreen(gate: true),
                    ),
                  ),
                  child: const Text('Giriş Yap'),
                ),
              if (Navigator.of(context).canPop())
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Geri'),
                ),
            ],
          ),
        ),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final showCtl = s.canControl && (_controlsOpen ?? wide);
    final ctl = !s.canControl
        ? null
        : showCtl
        ? _controls(s)
        : _controlsToggle();
    // Bitince (ya da kapatılınca) ağaç sayfada. Sürerken telefonda "Ağaç"
    // düğmesinde, web'de (geniş) sayfanın altında hep görünür.
    final over = s.isDone || s.isCancelled;
    List<Widget> children;
    if (!wide) {
      const pad = EdgeInsets.symmetric(horizontal: 14);
      children = [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 14, 4),
          child: _header(s, false),
        ),
        _stage(s, false),
        if (ctl != null) Padding(padding: pad, child: ctl),
        if (over)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: s.isFixture ? _fixtureAll(s, false) : _inlineTree(s),
          )
        else ...[
          if (!s.isScheduled)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: _potStrip(s, false),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 20, 14, 0),
            child: _roundCards(s, false),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 20, 14, 0),
            child: _otherPots(s, false),
          ),
        ],
      ];
    } else {
      children = [
        _header(s, true),
        const SizedBox(height: 16),
        if (over) ...[
          _stage(s, true),
          if (ctl != null) ...[const SizedBox(height: 10), ctl],
          const SizedBox(height: 16),
          s.isFixture ? _fixtureAll(s, true) : _inlineTree(s),
        ] else if (width >= 1240)
          // Geniş web: solda torbalar alt alta (takım → gittiği kart),
          // ortada küre, sağda bu turun maç kartları.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 290, child: _potColumn(s)),
              const SizedBox(width: 20),
              SizedBox(
                width: 440,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _stage(s, true),
                    if (ctl != null) ...[const SizedBox(height: 10), ctl],
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(child: _roundCards(s, true)),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 420,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _stage(s, true),
                    if (ctl != null) ...[const SizedBox(height: 10), ctl],
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!s.isScheduled) ...[
                      _potStrip(s, true),
                      const SizedBox(height: 20),
                    ],
                    _roundCards(s, true),
                    const SizedBox(height: 20),
                    _otherPots(s, true),
                  ],
                ),
              ),
            ],
          ),
        if (!over && !s.isFixture) ...[
          const SizedBox(height: 22),
          _inlineTree(s),
        ],
      ];
    }
    return Column(
      children: [
        if (s.isProva)
          Container(
            width: double.infinity,
            color: kuraGold,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: const Text(
              'Prova · yalnız yetkililer görüyor',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kuraOnGold,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              // Web'de kenar boşluğu az: geniş ekranın tamamı kullanılır.
              constraints: const BoxConstraints(maxWidth: 2400),
              child: ListView(
                controller: _pageScroll,
                // Kısa sayfa: hepsi kurulu kalsın (uçuşlar konum ölçer).
                scrollCacheExtent: const ScrollCacheExtent.pixels(4000),
                padding: wide
                    ? const EdgeInsets.fromLTRB(20, 14, 20, 32)
                    : const EdgeInsets.only(bottom: 32),
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(KuraState s, bool wide) {
    final cfg = s.config;
    final chips = <Widget>[
      if (s.isLive) const _LiveBadge(),
      if (s.isScheduled)
        _badge('PLANLI', kuraGold.withValues(alpha: 0.16), kuraGold),
      if (s.isDone)
        _badge('BİTTİ', const Color(0x2922C55E), const Color(0xFF22C55E)),
      if (s.isCancelled)
        _badge('KAPATILDI', const Color(0x2964748B), const Color(0xFFCBD5E1)),
      ValueListenableBuilder<KuraViewers>(
        valueListenable: _viewers,
        builder: (context, v, _) => v.total == 0
            ? const SizedBox.shrink()
            : _viewerChip(v, s.canControl),
      ),
    ];
    final over = s.isDone || s.isCancelled;
    final top = Row(
      children: [
        if (Navigator.of(context).canPop())
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, color: kuraInk),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.08),
            ),
            tooltip: 'Geri',
          ),
        if (cfg.leagueLogo.isNotEmpty) ...[
          const SizedBox(width: 6),
          Container(
            height: wide ? 52 : 44,
            width: wide ? 52 : 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(wide ? 14 : 12),
            ),
            child: Image.network(
              cfg.leagueLogo,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                cfg.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kuraInk,
                  fontFamily: 'BarlowCondensed',
                  fontWeight: FontWeight.w800,
                  fontSize: wide ? 30 : 22,
                  height: 1.05,
                ),
              ),
              if (cfg.leagueName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    [
                      cfg.leagueName,
                      if (s.isFixture && cfg.season.isNotEmpty) cfg.season,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuraMuted,
                      fontWeight: FontWeight.w500,
                      fontSize: wide ? 14 : 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (wide)
          for (final c in chips) ...[const SizedBox(width: 8), c],
        if (!over && !wide && !s.isFixture) ...[
          const SizedBox(width: 10),
          _treeButton(wide),
        ],
      ],
    );
    if (wide) return top;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        top,
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 0, 0),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: chips,
          ),
        ),
      ],
    );
  }

  /// Ağacın o anki hali: telefonda alt pencere, web'de ortada pencere.
  /// Kura arkada sürer; gösteri pencerenin önüne çıkmaz.
  Widget _treeButton(bool wide) => OutlinedButton.icon(
    onPressed: _openTree,
    icon: const Icon(Icons.account_tree_outlined, size: 18),
    label: Text(wide ? 'Ağacı Gör' : 'Ağaç'),
    style: OutlinedButton.styleFrom(
      foregroundColor: kuraGold,
      backgroundColor: kuraGold.withValues(alpha: 0.08),
      side: BorderSide(color: kuraGold.withValues(alpha: 0.7), width: 1.5),
      shape: const StadiumBorder(),
      padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 12),
      minimumSize: Size(0, wide ? 44 : 40),
      textStyle: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: wide ? 15 : 14,
      ),
    ),
  );

  void _openTree() {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final sheet = _KuraTreeSheet(state: _shownVN, wide: wide);
    if (wide) {
      unawaited(
        showDialog<void>(
          context: context,
          barrierColor: const Color(0xC403060E),
          builder: (c) => Dialog(
            backgroundColor: const Color(0xFF0B1222),
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 28,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: kuraLine),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240, maxHeight: 820),
              child: sheet,
            ),
          ),
        ),
      );
      return;
    }
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: const Color(0xFF0B1222),
        barrierColor: const Color(0xBB03060E),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (c) => FractionallySizedBox(heightFactor: 0.94, child: sheet),
      ),
    );
  }

  /// İzleyici sayısı: yetkili "12 izliyor · 8 mobil · 4 web", diğerleri
  /// yalnız toplam.
  Widget _viewerChip(KuraViewers v, bool staff) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.visibility_outlined, size: 15, color: kuraInk),
        const SizedBox(width: 5),
        Text(
          '${v.total} izliyor',
          style: const TextStyle(
            color: kuraInk,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
        if (staff)
          Text(
            ' · ${v.app} mobil · ${v.web} web',
            style: const TextStyle(
              color: kuraMuted,
              fontWeight: FontWeight.w500,
              fontSize: 12.5,
            ),
          ),
      ],
    ),
  );

  Widget _badge(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: fg,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: 0.5,
      ),
    ),
  );

  // ---- sahne

  Widget _stage(KuraState s, bool wide) {
    final body = s.isCancelled
        ? _endNote(
            Icons.block_rounded,
            const Color(0xFF64748B),
            'Kura kapatıldı',
            'Bu kura yarıda bırakıldı.',
          )
        : s.isScheduled
        ? _waiting(s)
        : s.isDone
        ? _endNote(
            Icons.check_rounded,
            const Color(0xFF22C55E),
            'Kura tamamlandı',
            s.isProva
                ? 'Prova · sonuç kaydedilmedi'
                : s.isFixture
                ? 'Fikstür oluşturuldu · maçlar Fikstür sayfasında'
                : 'Eşleşmeler Play-Off ağacına işlendi',
          )
        : _live(s, wide);
    if (wide) {
      return Container(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const RadialGradient(
            center: Alignment(0, -1),
            radius: 1.2,
            colors: [Color(0xFF1C2F5C), Color(0xFF0C1328)],
          ),
          border: Border.all(color: const Color(0x12FFFFFF)),
        ),
        child: body,
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -1),
          radius: 1.15,
          colors: [Color(0xFF1C2F5C), Color(0x00070B16)],
        ),
      ),
      child: body,
    );
  }

  Widget _endNote(IconData icon, Color color, String title, String sub) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: 28,
              color: kuraInk,
            ),
          ),
          Text(
            sub,
            textAlign: TextAlign.center,
            style: const TextStyle(color: kuraMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _live(KuraState s, bool wide) {
    final cfg = s.config;
    final pool = s.curPool;
    if (pool == null) return const SizedBox.shrink();
    final sim = _sims.putIfAbsent(pool.code, () => GlobeSim(pool.color));
    final gKey = _globeKeys.putIfAbsent(pool.code, GlobalKey.new);
    final gs = wide ? 172.0 : 150.0;
    final Widget globe = pool.randomCard
        // Eski (Kart Torbalı) provalar: iki küre yan yana.
        ? FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KuraGlobe(
                  key: ValueKey('globe-${pool.code}'),
                  sim: sim,
                  size: 120,
                  title: pool.name,
                  sub: '',
                  globeKey: gKey,
                ),
                const SizedBox(width: 14),
                KuraGlobe(
                  sim: _cardSim,
                  size: 120,
                  title: 'Kart Torbası',
                  sub: _cardsSub(s, pool),
                  globeKey: _cardGlobeKey,
                  cards: true,
                ),
              ],
            ),
          )
        : KuraGlobe(
            key: ValueKey('globe-${pool.code}'),
            sim: sim,
            size: gs,
            title: pool.name,
            sub: '',
            labels: false,
            globeKey: gKey,
          );
    return Column(
      children: [
        Text(
          '${cfg.stageName(pool.stage)} Kurası',
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontWeight: FontWeight.w800,
            fontSize: wide ? 34 : 28,
            color: kuraInk,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KuraBall(color: pool.color, size: 12),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                _note == null
                    ? pool.name
                    : _note!.startsWith(pool.name)
                    ? _note!
                    : '${pool.name} · $_note',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kuraMuted2,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
        globe,
        const SizedBox(height: 12),
        _lastCard(s, wide),
      ],
    );
  }

  /// Son çekilen top: takım ve gittiği kart; kart tamamlandıysa iki takım.
  Widget _lastCard(KuraState s, bool wide) {
    final cfg = s.config;
    final r = s.step > 0 && s.step <= s.revealed.length
        ? s.revealed[s.step - 1]
        : null;
    final pool = r == null ? null : cfg.poolOf[r.pool];
    final tie = r == null ? null : cfg.tieOf[r.tie];
    final team = s.team(pool?.member(r!.idx)?.teamId);
    if (r == null || pool == null || tie == null || team == null) {
      final nx = s.ready ? _nextCard(s) : null;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: kuraLine),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            KuraRing(
              size: 34,
              color: kuraGold.withValues(alpha: 0.8),
              dot: kuraGold,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                nx == null ? 'İlk top birazdan çekilecek' : 'İlk top → $nx',
                style: const TextStyle(
                  color: kuraMuted2,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final deco = BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          kuraGold.withValues(alpha: 0.15),
          kuraGold.withValues(alpha: 0.04),
        ],
      ),
      border: Border.all(color: kuraGold.withValues(alpha: 0.5)),
    );
    final h = s.team(s.teamAt(tie.code, 'h'));
    final a = s.team(s.teamAt(tie.code, 'a'));
    if (h != null && a != null) {
      Widget side(KuraTeam x) => Expanded(
        child: Column(
          children: [
            KuraCrest(team: x, size: wide ? 84 : 66),
            const SizedBox(height: 8),
            Text(
              x.display,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: wide ? 26 : 21,
                height: 1.05,
                color: kuraInk,
              ),
            ),
          ],
        ),
      );
      return Container(
        width: double.infinity,
        padding: wide
            ? const EdgeInsets.fromLTRB(20, 16, 20, 20)
            : const EdgeInsets.fromLTRB(14, 12, 14, 16),
        decoration: deco,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    kuraTieTitle(cfg, tie),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kuraGold,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const KuraNewBadge(),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                side(h),
                Padding(
                  padding: EdgeInsets.fromLTRB(6, wide ? 24 : 18, 6, 0),
                  child: Text(
                    'VS',
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontStyle: FontStyle.italic,
                      color: kuraGold,
                      fontSize: wide ? 30 : 24,
                    ),
                  ),
                ),
                side(a),
              ],
            ),
          ],
        ),
      );
    }
    final crest = Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: kuraGold, width: 2.5),
      ),
      child: KuraCrest(team: team, size: wide ? 90 : 78),
    );
    final name = Text(
      team.display,
      textAlign: wide ? TextAlign.start : TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'BarlowCondensed',
        fontWeight: FontWeight.w800,
        fontSize: wide ? 40 : 32,
        height: 1.02,
        color: kuraInk,
      ),
    );
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: kuraGold,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.arrow_forward_rounded, size: 17, color: kuraOnGold),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              kuraTarget(cfg, pool, tie, r.side),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: kuraOnGold,
                fontWeight: FontWeight.w800,
                fontSize: wide ? 17 : 15,
              ),
            ),
          ),
        ],
      ),
    );
    if (wide) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: deco,
        child: Row(
          children: [
            crest,
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, const SizedBox(height: 10), pill],
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: deco,
      child: Column(
        children: [
          crest,
          const SizedBox(height: 10),
          name,
          const SizedBox(height: 10),
          pill,
        ],
      ),
    );
  }

  /// Kart Torbası'nın alt yazısı: "P1–P4 kartları".
  String _cardsSub(KuraState s, KuraPool pool) {
    final labels =
        [for (final sl in pool.slots) pool.cardLabel(s.config, sl.tie, sl.side)]
          ..sort((a, b) {
            final l = a.length.compareTo(b.length);
            return l != 0 ? l : a.compareTo(b);
          });
    if (labels.isEmpty) return '';
    if (labels.length <= 2) return '${labels.join(' · ')} kartları';
    return '${labels.first}–${labels.last} kartları';
  }

  /// Sıradaki takımın gideceği kart (kartlar sırayla doluyorsa).
  String? _nextCard(KuraState s) {
    final st = s.nextStep;
    final p = s.curPool;
    if (st == null || p == null || p.randomCard || st.tie == null) return null;
    final t = s.config.tieOf[st.tie];
    return t == null ? null : kuraTarget(s.config, p, t, st.side ?? 'h');
  }

  /// Çekilmekte olan torba: takımlar ve gittikleri kart. Torba dolarken
  /// armalar buradan küreye uçar.
  Widget _potStrip(KuraState s, bool wide) {
    final pool = s.curPool;
    if (pool == null) return const SizedBox.shrink();
    final cfg = s.config;
    final intro = _introPool == pool.code;
    final filled = s.filled.contains(pool.code);
    final drawn = {
      for (final r in s.shown)
        if (r.pool == pool.code) r.idx: r,
    };
    final last = s.step > 0 && s.step <= s.revealed.length
        ? s.revealed[s.step - 1]
        : null;
    final leftN = pool.members.length - drawn.length;
    final nx = filled && !intro && s.ready && leftN > 0 ? _nextCard(s) : null;
    final nextLine = nx == null ? null : _nextLine(nx);
    final right = intro
        ? 'Torbaya giriyor'
        : !filled
        ? '${pool.members.length} takım'
        : leftN == 0
        ? 'Torba boşaldı'
        : '$leftN takım kaldı';

    Widget item(KuraMember m, int i) {
      final team = s.team(m.teamId);
      final name = team?.display ?? 'Takım';
      final r = drawn[m.idx];
      final now = r != null && last != null && r.i == last.i;
      final moved = intro && _introMoved.contains(m.idx);
      String? tag;
      var tagBg = Colors.white.withValues(alpha: 0.08);
      var tagFg = kuraMuted;
      if (r != null) {
        tag = cfg.tieOf[r.tie]?.label ?? r.tie;
        tagBg = now ? kuraGold : kuraGold.withValues(alpha: 0.14);
        tagFg = now ? kuraOnGold : kuraGold;
      } else if (filled || moved) {
        tag = 'Torbada';
      }
      final crest = AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: moved ? 0.35 : 1,
        child: Container(
          key: _introKeys.putIfAbsent(m.idx, GlobalKey.new),
          padding: now ? const EdgeInsets.all(2.5) : EdgeInsets.zero,
          decoration: now
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: kuraGold, width: 2),
                )
              : null,
          child: KuraCrest(
            team: team,
            size: now ? (wide ? 39 : 41) : (wide ? 44 : 46),
          ),
        ),
      );
      final tagW = tag == null
          ? const SizedBox(height: 20)
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(
                color: tagBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tag,
                maxLines: 1,
                style: TextStyle(
                  color: tagFg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            );
      final nameW = Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: wide ? TextAlign.start : TextAlign.center,
        style: const TextStyle(
          color: kuraInk,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          height: 1.15,
        ),
      );
      Widget body = wide
          ? Row(
              children: [
                crest,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [nameW, const SizedBox(height: 4), tagW],
                  ),
                ),
              ],
            )
          : Column(
              children: [
                crest,
                const SizedBox(height: 6),
                SizedBox(height: 32, child: Center(child: nameW)),
                const SizedBox(height: 4),
                tagW,
              ],
            );
      body = Opacity(opacity: r != null && !now ? 0.6 : 1, child: body);
      if (!intro) return body;
      return TweenAnimationBuilder<double>(
        key: ValueKey('intro-${pool.code}-${m.idx}'),
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 450 + i * 120),
        curve: Interval(i * 120 / (450 + i * 120), 1, curve: Curves.easeOut),
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - v)),
            child: child,
          ),
        ),
        child: body,
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kuraLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              KuraBall(color: pool.color, size: 12),
              const SizedBox(width: 8),
              Text(
                pool.name,
                style: const TextStyle(
                  color: kuraInk,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              Text(
                right,
                style: const TextStyle(color: kuraMuted, fontSize: 13),
              ),
            ],
          ),
          if (wide && nextLine != null) ...[
            const SizedBox(height: 8),
            nextLine,
          ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, k) {
              final n = pool.members.length;
              final per = wide ? n.clamp(1, 4) : 4;
              final gap = wide ? 12.0 : 6.0;
              final w = (k.maxWidth - gap * (per - 1)) / per;
              return Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  for (final (i, m) in pool.members.indexed)
                    SizedBox(width: w, child: item(m, i)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// "Sıradaki top → P2": çekilecek topun gideceği kart.
  Widget _nextLine(String target) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: kuraGold.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: kuraGold.withValues(alpha: 0.35)),
    ),
    child: Row(
      children: [
        const Icon(Icons.arrow_forward_rounded, size: 16, color: kuraGold),
        const SizedBox(width: 6),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'Sıradaki top ',
                  style: TextStyle(color: kuraMuted2),
                ),
                TextSpan(
                  text: target,
                  style: const TextStyle(color: kuraGold),
                ),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
          ),
        ),
      ],
    ),
  );

  /// Geniş web: torbalar alt alta. Her takımın yanında gittiği kart; çekilen
  /// torbada sıradaki topun kartı. Torba dolarken armalar buradan küreye uçar.
  Widget _potColumn(KuraState s) {
    final cfg = s.config;
    final cur = s.isScheduled ? null : s.curPool;
    final last = s.step > 0 && s.step <= s.revealed.length
        ? s.revealed[s.step - 1]
        : null;
    final drawnBy = <String, Map<int, KuraReveal>>{};
    for (final r in s.shown) {
      (drawnBy[r.pool] ??= {})[r.idx] = r;
    }

    Widget box(KuraPool p) {
      final isCur = cur?.code == p.code;
      final intro = isCur && _introPool == p.code;
      final filled = s.filled.contains(p.code);
      final drawn = drawnBy[p.code] ?? const <int, KuraReveal>{};
      final fin = p.members.isNotEmpty && drawn.length >= p.members.length;
      final leftN = p.members.length - drawn.length;
      final target = _cardsSub(s, p).replaceAll(' kartları', '');
      final nx = isCur && filled && !intro && s.ready && leftN > 0
          ? _nextCard(s)
          : null;
      final Widget right;
      if (fin) {
        right = const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_rounded, size: 15, color: Color(0xFF8FD49A)),
            SizedBox(width: 3),
            Text(
              'Tamamlandı',
              style: TextStyle(
                color: Color(0xFF8FD49A),
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ],
        );
      } else {
        final txt = !isCur
            ? target
            : intro
            ? 'Torbaya giriyor'
            : filled
            ? '$leftN takım kaldı'
            : target;
        right = Text(
          txt,
          style: TextStyle(
            color: isCur ? kuraGold : kuraMuted,
            fontWeight: isCur ? FontWeight.w700 : FontWeight.w500,
            fontSize: 12.5,
          ),
        );
      }

      Widget row(KuraMember m, int i) {
        final team = s.team(m.teamId);
        final r = drawn[m.idx];
        final now = r != null && last != null && r.i == last.i;
        final moved = intro && _introMoved.contains(m.idx);
        final tie = r == null ? null : cfg.tieOf[r.tie];
        final tag = tie?.label;
        Widget crest = KuraCrest(team: team, size: 28);
        if (isCur) {
          crest = AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: moved ? 0.35 : 1,
            child: Container(
              key: _introKeys.putIfAbsent(m.idx, GlobalKey.new),
              padding: now ? const EdgeInsets.all(2) : EdgeInsets.zero,
              decoration: now
                  ? BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: kuraGold, width: 2),
                    )
                  : null,
              child: KuraCrest(team: team, size: now ? 24 : 28),
            ),
          );
        }
        Widget body = Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              crest,
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  team?.display ?? 'Takım',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: r != null && !now ? kuraMuted2 : kuraInk,
                    fontWeight: now ? FontWeight.w700 : FontWeight.w600,
                    fontSize: 14,
                    height: 1.15,
                  ),
                ),
              ),
              if (tag != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: now ? kuraGold : kuraGold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    tag,
                    maxLines: 1,
                    style: TextStyle(
                      color: now ? kuraOnGold : kuraGold,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
        if (!intro) return body;
        return TweenAnimationBuilder<double>(
          key: ValueKey('pcol-${p.code}-${m.idx}'),
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: 450 + i * 120),
          curve: Interval(i * 120 / (450 + i * 120), 1, curve: Curves.easeOut),
          builder: (context, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(-12 * (1 - v), 0),
              child: child,
            ),
          ),
          child: body,
        );
      }

      return Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 9),
        decoration: BoxDecoration(
          color: isCur
              ? kuraGold.withValues(alpha: 0.05)
              : Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isCur ? kuraGold.withValues(alpha: 0.55) : kuraLine,
            width: isCur ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                KuraBall(color: p.color, size: 11),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kuraInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                right,
              ],
            ),
            if (nx != null) ...[const SizedBox(height: 8), _nextLine(nx)],
            const SizedBox(height: 6),
            for (final (i, m) in p.members.indexed) row(m, i),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Torbalar',
          style: TextStyle(
            color: kuraInk,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 10),
        for (final (i, p) in cfg.pools.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          box(p),
        ],
      ],
    );
  }

  /// Bu turun maç kartları (P1, P2, ...): çekilen takım buraya oturur.
  Widget _roundCards(KuraState s, bool wide) {
    final cfg = s.config;
    final stage = s.phase ?? s.curPool?.stage;
    if (stage == null) return const SizedBox.shrink();
    int byLabel(KuraTie a, KuraTie b) {
      final l = a.label.length.compareTo(b.label.length);
      return l != 0 ? l : a.label.compareTo(b.label);
    }

    final ties = [
      for (final t in cfg.ties)
        if (t.stage == stage) t,
    ]..sort(byLabel);
    if (ties.isEmpty) return const SizedBox.shrink();
    final last = s.step > 0 && s.step <= s.revealed.length
        ? s.revealed[s.step - 1]
        : null;
    final nxt = s.isLive && s.ready ? s.nextStep : null;
    final gap = wide ? 12.0 : 10.0;
    Widget card(KuraTie t) => KeyedSubtree(
      key: _boxKeys.putIfAbsent(t.code, GlobalKey.new),
      child: KuraTieCard(
        state: s,
        tie: t,
        big: true,
        slotKeys: _slotKeys,
        hidden: _hidden,
        flash: _flash,
        isNew:
            last?.tie == t.code && !_hidden.contains('${t.code}:${last?.side}'),
        newSide: last?.side,
        nextSide: nxt?.tie == t.code ? nxt?.side : null,
      ),
    );
    Widget grid(int per) {
      final rows = <Widget>[];
      for (var i = 0; i < ties.length; i += per) {
        final chunk = ties.skip(i).take(per).toList();
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < per; j++) ...[
                  if (j > 0) SizedBox(width: gap),
                  Expanded(
                    child: j < chunk.length ? card(chunk[j]) : const SizedBox(),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) SizedBox(height: gap),
            r,
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          s.isFixture
              ? (cfg.stages > 1
                    ? '${cfg.stageName(stage)} · 1. Hafta Maçları'
                    : '1. Hafta Maçları')
              : 'Play-Off Eşleşmeleri - ${cfg.stageName(stage)}',
          style: const TextStyle(
            color: kuraInk,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 10),
        if (!wide)
          grid(2)
        else
          // Web: her eşleşme tek satır, iki takım yan yana (kartlar altta
          // ağaçta).
          for (final (i, t) in ties.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            KeyedSubtree(
              key: _boxKeys.putIfAbsent(t.code, GlobalKey.new),
              child: KuraTieLine(
                state: s,
                tie: t,
                slotKeys: _slotKeys,
                hidden: _hidden,
                flash: _flash,
                isNew:
                    last?.tie == t.code &&
                    !_hidden.contains('${t.code}:${last?.side}'),
                newSide: last?.side,
                nextSide: nxt?.tie == t.code ? nxt?.side : null,
              ),
            ),
          ],
      ],
    );
  }

  /// Diğer torbalar: bitenler armalarıyla, sıradakiler takım adlarıyla.
  Widget _otherPots(KuraState s, bool wide) {
    final cfg = s.config;
    final cur = s.isScheduled ? null : s.curPool?.code;
    final pools = [
      for (final p in cfg.pools)
        if (p.code != cur) p,
    ];
    if (pools.isEmpty) return const SizedBox.shrink();
    bool done(KuraPool p) =>
        p.members.isNotEmpty &&
        s.shown.where((r) => r.pool == p.code).length >= p.members.length;

    Widget box(KuraPool p) {
      final fin = done(p);
      final target = _cardsSub(s, p).replaceAll(' kartları', '');
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: kuraLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                KuraBall(color: p.color, size: 11),
                const SizedBox(width: 8),
                Text(
                  p.name,
                  style: const TextStyle(
                    color: kuraInk,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const Spacer(),
                if (fin) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: Color(0xFF8FD49A),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Tamamlandı',
                    style: TextStyle(
                      color: Color(0xFF8FD49A),
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ] else if (target.isNotEmpty)
                  Text(
                    target,
                    style: const TextStyle(color: kuraMuted, fontSize: 13),
                  ),
              ],
            ),
            SizedBox(height: fin ? 8 : 10),
            if (fin)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in p.members)
                    Opacity(
                      opacity: 0.85,
                      child: KuraCrest(team: s.team(m.teamId), size: 26),
                    ),
                ],
              )
            else
              LayoutBuilder(
                builder: (context, k) {
                  final per = wide ? 1 : 2;
                  final w = (k.maxWidth - 10 * (per - 1)) / per;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final m in p.members)
                        SizedBox(
                          width: w,
                          child: Row(
                            children: [
                              KuraCrest(team: s.team(m.teamId), size: 26),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.team(m.teamId)?.display ?? 'Takım',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kuraMuted2,
                                    fontSize: 14,
                                    height: 1.15,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      );
    }

    Widget grid;
    if (!wide) {
      grid = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, p) in pools.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            box(p),
          ],
        ],
      );
    } else {
      grid = LayoutBuilder(
        builder: (context, k) {
          final fit = ((k.maxWidth + 12) / (230 + 12)).floor();
          final per = math.max(1, math.min(pools.length, fit));
          final w = (k.maxWidth - 12 * (per - 1)) / per;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final p in pools) SizedBox(width: w, child: box(p)),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Torbalar',
          style: TextStyle(
            color: kuraInk,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 10),
        grid,
      ],
    );
  }

  /// Fikstür kurası bitince: bütün grupların 1. hafta maçları (ağaç yok).
  Widget _fixtureAll(KuraState s, bool wide) {
    final cfg = s.config;
    int byLabel(KuraTie a, KuraTie b) {
      final l = a.label.length.compareTo(b.label.length);
      return l != 0 ? l : a.label.compareTo(b.label);
    }

    final multi = cfg.stages > 1;
    Widget group(int stage) {
      final ties = [
        for (final t in cfg.ties)
          if (t.stage == stage) t,
      ]..sort(byLabel);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (multi)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                cfg.stageName(stage),
                style: const TextStyle(
                  color: kuraGold,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          for (final (i, t) in ties.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            KuraTieLine(state: s, tie: t),
          ],
        ],
      );
    }

    final groups = [for (var i = 1; i <= cfg.stages; i++) group(i)];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kuraLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '1. Hafta Maçları',
            style: TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: 22,
              color: kuraInk,
            ),
          ),
          const SizedBox(height: 10),
          if (wide && groups.length > 1)
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final g in groups) SizedBox(width: 420, child: g),
              ],
            )
          else
            for (final (i, g) in groups.indexed) ...[
              if (i > 0) const SizedBox(height: 16),
              g,
            ],
        ],
      ),
    );
  }

  /// Ağaç sayfada: kura bitince her yerde, sürerken web'de (geniş) altta.
  /// Uçan kart konunca görünür; son çekilen YENİ, sıradaki yuva işaretli.
  Widget _inlineTree(KuraState s) {
    final last = s.isLive && s.step > 0 && s.step <= s.revealed.length
        ? s.revealed[s.step - 1]
        : null;
    final landed =
        last != null && !_hidden.contains('${last.tie}:${last.side}');
    final nxt = s.isLive && s.ready ? s.nextStep : null;
    return Container(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kuraLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              'Kura ağacı',
              style: TextStyle(
                fontFamily: 'BarlowCondensed',
                fontWeight: FontWeight.w800,
                fontSize: 22,
                color: kuraInk,
              ),
            ),
          ),
          KuraTree(
            state: s,
            padding: 16,
            hidden: _hidden,
            newTie: landed ? last.tie : null,
            newSide: landed ? last.side : null,
            nextTie: nxt?.tie,
            nextSide: nxt?.side,
            currentStage: s.isLive ? s.phase : null,
          ),
        ],
      ),
    );
  }

  /// Planlı kura: saat ve geri sayım (başlayınca ekran kendiliğinden canlıya
  /// geçer).
  Widget _waiting(KuraState s) {
    final at = s.scheduledAt;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: kuraGold.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: kuraGold.withValues(alpha: 0.6)),
            ),
            child: const Icon(
              Icons.schedule_rounded,
              color: kuraGold,
              size: 32,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            at == null ? 'Canlı kura yakında' : 'Canlı kura ${kuraWhen(at)}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: 30,
              color: kuraInk,
              height: 1.1,
            ),
          ),
          if (at != null) ...[
            const SizedBox(height: 4),
            Text(
              kuraCountdownClock(at),
              style: const TextStyle(
                color: kuraGold,
                fontWeight: FontWeight.w800,
                fontSize: 17,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Kura başlayınca bu ekran kendiliğinden canlıya geçer.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kuraMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }

  /// Galip tarafı: iki aday "A / B", fazlası düz yazı.
  Widget _opponent(KuraState s, KuraTie t, String sd, {bool small = false}) {
    final cands = s.candidates(t.code, sd);
    final hint = s.hint(t.code, sd);
    if (cands != null) {
      // İki aday: üst üste binen iki arma, altında "A / B", en altta
      // "P1 GALİBİ" (sol taraftaki takım düzeniyle aynı).
      final pair = [s.team(cands[0]), s.team(cands[1])].whereType<KuraTeam>();
      final cs = small ? 30.0 : 48.0;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: cs * 1.6,
            height: cs,
            child: Stack(
              children: [
                for (final (i, x) in pair.indexed)
                  Positioned(
                    left: i * cs * 0.6,
                    child: Container(
                      decoration: BoxDecoration(
                        color: kuraCard,
                        shape: BoxShape.circle,
                        border: Border.all(color: kuraCard, width: 2),
                      ),
                      child: KuraCrest(team: x, size: cs - 4),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                for (final (i, x) in pair.indexed) ...[
                  if (i > 0)
                    const TextSpan(
                      text: ' / ',
                      style: TextStyle(color: kuraGold),
                    ),
                  TextSpan(text: x.display),
                ],
              ],
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'BarlowCondensed',
              fontWeight: FontWeight.w800,
              fontSize: small ? 15 : 19,
              color: kuraInk,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            hint.trUpper,
            style: const TextStyle(
              color: kuraMuted,
              fontWeight: FontWeight.w800,
              fontSize: 12,
              letterSpacing: 0.5,
            ),
          ),
        ],
      );
    }
    final from = s.config.tieOf[s.config.tieOf[t.code]?.src(sd).tie];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size.square(small ? 40 : 64),
          painter: _DashedCircle(),
          child: SizedBox(
            width: small ? 40 : 64,
            height: small ? 40 : 64,
            child: const Center(
              child: Text(
                '?',
                style: TextStyle(
                  color: kuraMuted,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          hint,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontWeight: FontWeight.w800,
            fontSize: small ? 16 : 19,
            color: kuraInk,
            height: 1.1,
          ),
        ),
        if (from != null && !small)
          Text(
            '${s.config.stageName(from.stage)}\n${from.label} maçının kazananı',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kuraMuted, fontSize: 13, height: 1.3),
          ),
      ],
    );
  }

  // ---- kumanda

  Widget _controlsToggle() => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      onPressed: () => setState(() => _controlsOpen = true),
      icon: const Icon(Icons.tune_rounded, size: 18, color: kuraMuted),
      label: const Text('Kumandayı Göster', style: TextStyle(color: kuraMuted)),
    ),
  );

  Widget _controls(KuraState s) {
    final t = _target ?? s;
    final act = t.nextAct;
    final live = t.isLive || t.isScheduled;
    final idle = !_busy && !_acting && !_pumping;
    // Fikstür kurası: yalnız yönetimi elinde tutan ilerletir; saatinden
    // önce başlatılamaz (admin hariç).
    final fx = t.isFixture;
    final admin = AppSession.of(context).value.isAdmin;
    final early =
        fx &&
        act == 'begin' &&
        !admin &&
        (t.scheduledAt?.isAfter(
              DateTime.now().add(const Duration(minutes: 1)),
            ) ??
            false);
    final blocked = fx && (!_ctlMine || early);
    // Sunucu yürütüyor (otomatik kura): ekrandan ilerletilmez; planlıysa
    // erken başlatılabilir.
    final server = t.auto && t.isLive;
    String label;
    if (_auto || server) {
      label = 'OTOMATİK OYNUYOR';
    } else if (act == 'begin') {
      label = early ? 'KURA SAATİ BEKLENİYOR' : 'KURAYI BAŞLAT';
    } else if (act == 'fill') {
      final p = t.curPool;
      label = t.step == 0 && !t.isScheduled && t.filled.isEmpty
          ? 'KURAYI BAŞLAT · ${p?.name.trUpper ?? ''}'
          : fx
          ? ((p?.label ?? '').isNotEmpty
                ? '${p!.label!.trUpper} TORBASINI DOLDUR'
                : 'TORBAYI DOLDUR')
          : '${p?.name.trUpper ?? 'TORBA'}YI DOLDUR';
    } else {
      final cur = t.curPool?.code;
      final nextPool = t.step + 1 < t.config.steps.length
          ? t.config.steps[t.step + 1].pool
          : null;
      label = nextPool != cur ? 'SON TOP' : 'SIRADAKİ TOP';
    }
    final canGo =
        live && idle && !_auto && !server && act != 'done' && !blocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fx && live) ...[_ctlBar(), const SizedBox(height: 10)],
        if (live)
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: canGo ? _onGo : null,
              style: FilledButton.styleFrom(
                backgroundColor: kuraGold,
                foregroundColor: const Color(0xFF111827),
                disabledBackgroundColor: kuraGold.withValues(alpha: 0.4),
                disabledForegroundColor: const Color(0xFF111827),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  letterSpacing: 1,
                ),
              ),
              child: Text(label),
            ),
          ),
        if (fx && live)
          _fixtureAutoRow(t, idle && _ctlMine)
        else if (live && t.auto)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, size: 16, color: kuraMuted),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Kura otomatik ilerliyor · toplar arası 3,5 sn',
                    style: TextStyle(
                      color: kuraMuted,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (live) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(color: kuraLine),
              borderRadius: BorderRadius.circular(12),
              color: Colors.white.withValues(alpha: 0.03),
            ),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                const Text(
                  'Otomatik oynat · toplar arası',
                  style: TextStyle(
                    color: kuraMuted,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _gapCtl,
                    enabled: !_auto,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    onChanged: (v) {
                      final n = int.tryParse(v);
                      if (n != null && n >= 1 && n <= 30) _gap = n;
                    },
                    style: const TextStyle(
                      color: kuraInk,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: kuraCard2,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: kuraLine),
                      ),
                    ),
                  ),
                ),
                const Text(
                  'sn',
                  style: TextStyle(
                    color: kuraMuted,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                OutlinedButton(
                  onPressed: (_auto || (idle && act != 'done'))
                      ? _toggleAuto
                      : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    backgroundColor: _auto ? kuraGold : null,
                    foregroundColor: _auto ? const Color(0xFF111827) : kuraGold,
                    side: const BorderSide(color: kuraGold, width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  child: Text(_auto ? 'Durdur' : 'Otomatik Başlat'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: KuraScreen.link(t.id)),
                );
                if (mounted) {
                  _snack(
                    t.isProva
                        ? 'Kura linki kopyalandı (prova: yalnız yetkililer açabilir).'
                        : 'Kura linki kopyalandı.',
                  );
                }
              },
              icon: const Icon(Icons.link_rounded, size: 18, color: kuraMuted),
              label: const Text(
                'Linki Kopyala',
                style: TextStyle(color: kuraMuted),
              ),
            ),
            if (live && !_auto && (!fx || _ctlMine))
              TextButton.icon(
                onPressed: idle ? _cancel : null,
                icon: const Icon(
                  Icons.stop_circle_outlined,
                  size: 18,
                  color: kuraMuted,
                ),
                label: Text(
                  t.isScheduled ? 'Kurayı İptal Et' : 'Kurayı Kapat',
                  style: const TextStyle(color: kuraMuted),
                ),
              ),
            if (!live && t.isProva || t.isCancelled)
              TextButton.icon(
                onPressed: _newProva,
                icon: const Icon(
                  Icons.replay_rounded,
                  size: 18,
                  color: kuraGold,
                ),
                label: const Text(
                  'Yeni Prova',
                  style: TextStyle(color: kuraGold),
                ),
              ),
            TextButton.icon(
              onPressed: () => setState(() => _controlsOpen = false),
              icon: const Icon(
                Icons.visibility_off_outlined,
                size: 18,
                color: kuraMuted,
              ),
              label: const Text(
                'Kumandayı Gizle',
                style: TextStyle(color: kuraMuted),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Fikstür kurası: otomatik (sunucu yürütür) / manuel (her top elle).
  Widget _fixtureAutoRow(KuraState t, bool can) {
    Widget chip(String text, bool on, bool value) => Expanded(
      child: OutlinedButton(
        onPressed: can && !on
            ? () => _act(value ? 'auto_on' : 'auto_off')
            : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          backgroundColor: on ? kuraGold : null,
          foregroundColor: on ? const Color(0xFF111827) : kuraGold,
          disabledForegroundColor: on ? const Color(0xFF111827) : kuraMuted,
          side: BorderSide(color: on ? kuraGold : kuraLine, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        child: Text(text),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              chip('Otomatik', t.auto, true),
              const SizedBox(width: 8),
              chip('Manuel', !t.auto, false),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            t.auto
                ? (t.isScheduled
                      ? 'Başlat\'a basınca toplar kendiliğinden çekilir.'
                      : 'Kura otomatik ilerliyor · toplar arası 3,5 sn')
                : 'Her topu siz çekersiniz.',
            style: const TextStyle(
              color: kuraMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// Fikstür kurası yönetim şeridi (yalnız yetkililer görür): kurayı kim
  /// yönetiyor, devir isteği / onayı.
  Widget _ctlBar() {
    final c = _ctlState;
    final mine = _ctlMine;
    final name = '${c?['controller_name'] ?? ''}'.trim();
    final reqName = '${c?['req_name'] ?? ''}'.trim();
    final reqLeft = c?['req_left'];
    final reqMine = c?['req_mine'] == true;
    final canForce = c?['can_force'] == true;
    final none = c != null && c['controller'] == null;
    String text;
    if (c == null) {
      text = 'Yönetim bilgisi alınıyor…';
    } else if (mine) {
      text = reqName.isNotEmpty
          ? '$reqName kurayı devralmak istiyor${reqLeft is num ? ' (${reqLeft.toInt()} sn)' : ''}'
          : 'Kurayı siz yönetiyorsunuz';
    } else if (none) {
      text = 'Kurayı şu an kimse yönetmiyor';
    } else {
      text = reqMine
          ? 'Devir isteğiniz $name kişisine iletildi${reqLeft is num ? ' (${reqLeft.toInt()} sn)' : ''}'
          : 'Kurayı $name yönetiyor${c['online'] == true ? '' : ' (çevrimdışı)'}';
    }
    final btnStyle = TextButton.styleFrom(
      foregroundColor: kuraGold,
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      minimumSize: const Size(0, 36),
    );
    final actions = <Widget>[
      if (c != null && mine && reqName.isNotEmpty) ...[
        TextButton(
          onPressed: _ctlBusy ? null : () => _ctlAct('deny'),
          style: btnStyle.copyWith(
            foregroundColor: const WidgetStatePropertyAll(kuraMuted),
          ),
          child: const Text('Reddet'),
        ),
        TextButton(
          onPressed: _ctlBusy ? null : () => _ctlAct('approve'),
          style: btnStyle,
          child: const Text('Devret'),
        ),
      ],
      if (c != null && !mine && (none || canForce))
        TextButton(
          onPressed: _ctlBusy ? null : () => _ctlAct('take'),
          style: btnStyle,
          child: const Text('Yönetimi Al'),
        )
      else if (c != null && !mine && !reqMine)
        TextButton(
          onPressed: _ctlBusy ? null : () => _ctlAct('request'),
          style: btnStyle,
          child: const Text('Devir İste'),
        ),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: (mine ? const Color(0xFF22C55E) : kuraGold).withValues(
          alpha: 0.1,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (mine ? const Color(0xFF22C55E) : kuraGold).withValues(
            alpha: 0.45,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            mine ? Icons.verified_user_rounded : Icons.admin_panel_settings,
            size: 18,
            color: mine ? const Color(0xFF4ADE80) : kuraGold,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: kuraInk,
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }

  // ------------------------------------------------------------ gösteri

  /// Topu çeken el: yukarıdan küreye iner, topu kavrar, boğazdan çıkarır.
  Widget _handLayer(_Hand h) => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: _handCtl,
        builder: (context, _) {
          final v = _handCtl.value;
          final p = h.at(v);
          // Belirir, sonda topu bırakıp söner.
          final op = v < 0.12
              ? v / 0.12
              : v > 0.82
              ? (1 - (v - 0.82) / 0.18)
              : 1.0;
          // Kavrarken hafif küçülür (parmaklar kapanır).
          final grip = v < _Hand.downEnd
              ? 1.0
              : v < _Hand.upStart
              ? 1 -
                    0.1 *
                        math.sin(
                          math.pi *
                              (v - _Hand.downEnd) /
                              (_Hand.upStart - _Hand.downEnd),
                        )
              : 0.95;
          final s = h.size;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (h.holding)
                Positioned(
                  left: p.dx - h.ballSize / 2,
                  top: p.dy - h.ballSize / 2,
                  child: KuraBall(color: h.color, size: h.ballSize),
                ),
              Positioned(
                left: p.dx - s / 2,
                top: p.dy - s * 0.86,
                width: s,
                height: s,
                child: Opacity(
                  opacity: op.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: grip,
                    alignment: Alignment.bottomCenter,
                    child: Transform.rotate(
                      angle: math.pi,
                      child: Icon(
                        Icons.front_hand_rounded,
                        size: s,
                        color: const Color(0xFFF4F6FB),
                        shadows: const [
                          Shadow(color: Color(0x99000000), blurRadius: 10),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _flyer(_Flyer f) {
    return AnimatedBuilder(
      animation: f.ctl,
      builder: (context, _) {
        final v = f.ctl.value;
        // 0..0.28: arma topa dönüşür; sonra yay çizerek küreye.
        final morph = (v / 0.28).clamp(0.0, 1.0);
        final t = Curves.easeInOut.transform(
          ((v - 0.28) / 0.72).clamp(0.0, 1.0),
        );
        final d = f.to - f.from;
        final mid = Offset(d.dx * 0.5, math.min(d.dy, 0) * 0.5 - 46);
        final p = _quad(Offset.zero, mid, d, t);
        final size = _lerp(f.fromSize, f.toSize, t);
        final c = f.from + p;
        return Positioned(
          left: c.dx - size / 2,
          top: c.dy - size / 2,
          width: size,
          height: size,
          child: IgnorePointer(
            child: Stack(
              children: [
                if (morph < 1 && f.team != null)
                  Opacity(
                    opacity: 1 - morph,
                    child: KuraCrest(team: f.team!, size: size),
                  ),
                Opacity(
                  opacity: morph,
                  child: KuraBall(color: f.color, size: size),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _sceneLayers(_Scene sc) {
    final merged = Listenable.merge(_ctls);
    return [
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: merged,
            builder: (context, _) => CustomPaint(
              painter: _ScenePainter(
                sc,
                cap: _capFly.value,
                wobble: _wobble.value,
                split: _split.value,
                rays: _rays.value,
                raysOut: _textOut.value,
              ),
            ),
          ),
        ),
      ),
      if (sc.card != null) _matchCard(sc),
      AnimatedBuilder(
        animation: merged,
        builder: (context, _) => _crestLayer(sc),
      ),
      AnimatedBuilder(
        animation: merged,
        builder: (context, _) => _textLayer(sc),
      ),
      AnimatedBuilder(
        animation: merged,
        builder: (context, _) => _cardBallLayer(sc),
      ),
    ];
  }

  /// Kart Torbası'ndan çıkan top: dönerek ortadaki yazıya uçar, açılır.
  Widget _cardBallLayer(_Scene sc) {
    final from = sc.cardFrom, to = sc.cardTo;
    final v = _roll.value;
    if (from == null || to == null || v == 0 || sc.cardLanded) {
      return const SizedBox.shrink();
    }
    final t = const Cubic(0.4, 0, 0.2, 1).transform(v);
    final d = to - from;
    final mid = Offset(d.dx * 0.5, math.min(d.dy, 0) * 0.5 - 70);
    final c = from + _quad(Offset.zero, mid, d, t);
    final size = _lerp(sc.cardFromSize, 58, t);
    return Positioned(
      left: c.dx - size / 2,
      top: c.dy - size / 2,
      width: size,
      height: size,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: (1 - t) * math.pi * 2,
          child: KuraCardBall(label: sc.cardLabel, size: size),
        ),
      ),
    );
  }

  Widget _crestLayer(_Scene sc) {
    if (sc.crestInCard) return const SizedBox.shrink();
    final inV = Curves.easeOut.transform(_crestIn.value);
    if (_split.value == 0 && inV == 0) return const SizedBox.shrink();
    double scale;
    if (_crestIn.value < 0.6) {
      scale = _lerp(0.3, 1.12, _crestIn.value / 0.6);
    } else {
      scale = _lerp(1.12, 1, (_crestIn.value - 0.6) / 0.4);
    }
    var c = sc.center;
    var size = sc.cd * scale;
    // Maç kartına ya da ağaca uçuş.
    if (_crestToCard.value > 0 && sc.cardSlot != null) {
      final t = const Cubic(0.5, 0, 0.2, 1).transform(_crestToCard.value);
      c = Offset.lerp(sc.center, sc.cardSlot!.center, t)!;
      size = _lerp(sc.cd, sc.cardSlot!.width, t);
    } else if (_crestFly.value > 0 && sc.flyTo != null) {
      final t = const Cubic(0.5, 0, 0.2, 1).transform(_crestFly.value);
      final d = sc.flyTo!.center - sc.center;
      final mid = Offset(d.dx * 0.45, d.dy * 0.45 - 34);
      c = sc.center + _quad(Offset.zero, mid, d, t);
      size = _lerp(sc.cd, sc.flyTo!.height, t);
    }
    return Positioned(
      left: c.dx - size / 2,
      top: c.dy - size / 2,
      width: size,
      height: size,
      child: IgnorePointer(
        child: Opacity(
          opacity: inV.clamp(0.0, 1.0),
          child: KuraCrest(team: sc.team, size: size),
        ),
      ),
    );
  }

  Widget _textLayer(_Scene sc) {
    if (_texts.value == 0) return const SizedBox.shrink();
    final out = 1 - _textOut.value;
    double fade(int i) {
      final start = (160 + i * 120) / 900;
      final end = math.min(1.0, start + 420 / 900);
      return Curves.easeOut.transform(
        ((_texts.value - start) / (end - start)).clamp(0.0, 1.0),
      );
    }

    Widget line(int i, Widget child) {
      final v = fade(i);
      return Opacity(
        opacity: (v * out).clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - v)),
          child: child,
        ),
      );
    }

    final size = _fxSize;
    final wide = size.width >= 600;
    final landed = sc.cardLanded;
    return Positioned(
      left: 0,
      right: 0,
      top: sc.center.dy + sc.cd / 2 + 8,
      child: IgnorePointer(
        child: Column(
          children: [
            line(
              0,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  sc.team.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: wide ? 44 : 30,
                    height: 1.04,
                    color: kuraInk,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            line(
              1,
              Text(
                sc.seed != null && _target?.config.ranked == true
                    ? 'Ligde ${sc.seed}. sıra · ${sc.pool.name}'
                    : sc.pool.name,
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(height: 6),
            line(
              2,
              AnimatedScale(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                scale: landed ? 1.14 : 1,
                child: Container(
                  key: _pillKey,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: kuraGold.withValues(alpha: landed ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: kuraGold.withValues(alpha: landed ? 0.6 : 0.2),
                    ),
                  ),
                  child: Text(
                    landed
                        ? '→ ${sc.target}'
                        : 'Kart Torbası\'ndan kartı çekiliyor…',
                    style: TextStyle(
                      color: landed ? kuraGold : kuraMuted,
                      fontWeight: FontWeight.w800,
                      fontSize: landed ? 17 : 14,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _matchCard(_Scene sc) {
    final s = sc.card!;
    final t = sc.tie;
    final cfg = s.config;
    final size = _fxSize;
    final w = math.min(size.width * 0.92, 440.0);
    Widget team(String sd) {
      final id = s.teamAt(t.code, sd);
      final x = s.team(id);
      if (x == null) {
        return _opponent(s, t, sd);
      }
      final mine = sd == sc.side;
      final seed = cfg.seedOf(x.id);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            key: mine ? _cardSlotKeys.putIfAbsent(sd, GlobalKey.new) : null,
            width: 64,
            height: 64,
            child: !mine || sc.crestInCard
                ? KuraCrest(team: x, size: 64)
                : null,
          ),
          const SizedBox(height: 6),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 320),
            opacity: !mine || sc.crestInCard ? 1 : 0,
            child: Column(
              children: [
                Text(
                  x.display,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    height: 1.1,
                    color: kuraInk,
                  ),
                ),
                if (seed != null && cfg.ranked)
                  Text(
                    'LİGDE $seed. SIRA',
                    style: const TextStyle(
                      color: kuraMuted,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      letterSpacing: 0.5,
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return AnimatedBuilder(
      animation: Listenable.merge([_cardIn, _pulse, _cardFly]),
      builder: (context, child) {
        final inV = const Cubic(0.2, 0.8, 0.3, 1).transform(_cardIn.value);
        var c = sc.center;
        var scale = _lerp(0.85, 1, inV);
        var opacity = inV;
        if (_cardFly.value > 0 && sc.flyTo != null && sc.cardRect != null) {
          final f = const Cubic(0.5, 0, 0.2, 1).transform(_cardFly.value);
          final d = sc.flyTo!.center - sc.cardRect!.center;
          final mid = Offset(d.dx * 0.5, d.dy * 0.5 - 30);
          c = sc.cardRect!.center + _quad(Offset.zero, mid, d, f);
          scale = _lerp(1, sc.flyTo!.width / sc.cardRect!.width, f);
          opacity = _lerp(1, 0.15, f);
        }
        return Positioned(
          left: c.dx - w / 2,
          top: c.dy,
          width: w,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: FractionalTranslation(
                translation: const Offset(0, -0.5),
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    key: _cardKey,
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF17253F), Color(0xFF0B1325)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: kuraGold.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                      boxShadow: [
                        const BoxShadow(
                          color: Color(0x99000000),
                          blurRadius: 60,
                          offset: Offset(0, 22),
                        ),
                        if (_pulse.value > 0 && _pulse.value < 1)
                          BoxShadow(
                            color: kuraGold.withValues(
                              alpha: 0.6 * (1 - _pulse.value),
                            ),
                            spreadRadius: 16 * _pulse.value,
                          ),
                      ],
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  kuraTieTitle(cfg, t),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: kuraGold,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: team('h')),
              const SizedBox(
                width: 40,
                child: Text(
                  'VS',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'BarlowCondensed',
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    color: kuraGold,
                    fontSize: 28,
                  ),
                ),
              ),
              Expanded(child: team('a')),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ yardımcılar

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// İkinci derece Bezier (0 → mid → end).
Offset _quad(Offset a, Offset m, Offset b, double t) {
  final u = 1 - t;
  return a * (u * u) + m * (2 * u * t) + b * (t * t);
}

/// Topu çeken el (ekran koordinatı): [from] → [target] (topu kavrar) → [out]
/// (boğazın üstü; top oradan ortaya uçar).
class _Hand {
  _Hand({
    required this.from,
    required this.target,
    required this.out,
    required this.ballSize,
    required this.size,
    required this.color,
  });

  final Offset from;

  /// Seçilen topun o anki yeri (yuvarlanırken de izlenir).
  final Offset Function() target;

  /// Kavrandığı yer.
  Offset? grabbed;
  final Offset out;
  final double ballSize;
  final double size;
  final Color color;
  bool holding = false;

  static const downEnd = 0.40;
  static const gripAt = 0.47;
  static const upStart = 0.55;

  /// Parmak uçlarının (topun) yeri.
  Offset at(double v) {
    final grab = grabbed ?? target();
    if (v < downEnd) {
      return Offset.lerp(
        from,
        grab,
        Curves.easeOutCubic.transform(v / downEnd),
      )!;
    }
    if (v < upStart) return grab;
    final k = Curves.easeInOutCubic.transform(
      ((v - upStart) / (0.88 - upStart)).clamp(0.0, 1.0),
    );
    return Offset.lerp(grab, out, k)!;
  }
}

class _Flyer {
  _Flyer({
    required this.ctl,
    required this.from,
    required this.to,
    required this.fromSize,
    required this.toSize,
    required this.color,
    this.team,
  });

  final AnimationController ctl;
  final Offset from;
  final Offset to;
  final double fromSize;
  final double toSize;
  final Color color;
  final KuraTeam? team;
}

class _Spark {
  const _Spark(this.dir, this.dist, this.color, this.rot);

  final Offset dir;
  final double dist;
  final Color color;
  final double rot;

  static List<_Spark> make(Color pool) {
    final r = math.Random();
    return [
      for (var i = 0; i < 16; i++)
        _Spark(
          Offset.fromDirection(r.nextDouble() * math.pi * 2),
          80 + r.nextDouble() * 120,
          [kuraGold, Colors.white, pool][i % 3],
          r.nextDouble() * math.pi,
        ),
    ];
  }
}

class _Scene {
  _Scene({
    required this.ballFrom,
    required this.ballSize,
    required this.neck,
    required this.center,
    required this.cd,
    required this.color,
    required this.team,
    required this.seed,
    required this.pool,
    required this.tie,
    required this.side,
    required this.target,
    required this.cardLabel,
    required this.sparks,
  });

  final Offset ballFrom;
  final double ballSize;
  final Offset neck;
  final Offset center;
  final double cd;
  final Color color;
  final KuraTeam team;
  final int? seed;
  final KuraPool pool;
  final KuraTie tie;
  final String side;
  final String target;

  /// Kart Torbası'ndan çekilen kart topu ("P3").
  final String cardLabel;
  final List<_Spark> sparks;

  /// Kart topunun uçuşu (Kart Torbası → ortadaki yazı) ve açılması.
  Offset? cardFrom;
  Offset? cardTo;
  double cardFromSize = 20;
  bool cardLanded = false;

  /// Maç kartı (eşleşme belli olunca) ve uçuş hedefleri.
  KuraState? card;
  bool crestInCard = false;
  Rect? cardSlot;
  Rect? cardRect;
  Rect? flyTo;
}

/// Kapsül top, açılma, parlama, kıvılcımlar ve ışınlar.
class _ScenePainter extends CustomPainter {
  _ScenePainter(
    this.sc, {
    required this.cap,
    required this.wobble,
    required this.split,
    required this.rays,
    required this.raysOut,
  });

  final _Scene sc;
  final double cap;
  final double wobble;
  final double split;
  final double rays;
  final double raysOut;

  @override
  void paint(Canvas canvas, Size size) {
    final r = sc.cd / 2;
    // Işınlar (açılınca).
    if (rays > 0 && raysOut < 1) {
      final op = (rays < 0.2 ? rays / 0.2 : 1.0) * (1 - raysOut);
      final rot = rays < 0.2
          ? _lerp(0, 30, rays / 0.2)
          : _lerp(30, 140, (rays - 0.2) / 0.8);
      final sc0 = rays < 0.2 ? _lerp(0.6, 1, rays / 0.2) : 1.0;
      final rr = sc.cd * 1.6 * sc0;
      canvas.save();
      canvas.translate(sc.center.dx, sc.center.dy);
      canvas.rotate(rot * math.pi / 180);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            kuraGold.withValues(alpha: 0.22 * op),
            kuraGold.withValues(alpha: 0.22 * op),
            kuraGold.withValues(alpha: 0),
          ],
          stops: const [0, 0.33, 1],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: rr));
      for (var a = 0; a < 360; a += 18) {
        final p = Path()
          ..moveTo(0, 0)
          ..arcTo(
            Rect.fromCircle(center: Offset.zero, radius: rr),
            a * math.pi / 180,
            6 * math.pi / 180,
            false,
          )
          ..close();
        canvas.drawPath(p, paint);
      }
      canvas.restore();
    }

    // Parlama + kıvılcımlar (açılma anı).
    if (split > 0 && split < 1) {
      final f = (split * 780 / 650).clamp(0.0, 1.0);
      final fr = r * _lerp(0.5, 2.4, f);
      canvas.drawCircle(
        sc.center,
        fr,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.95 * (1 - f)),
              kuraGold.withValues(alpha: 0.55 * (1 - f)),
              Colors.transparent,
            ],
            stops: const [0, 0.36, 0.68],
          ).createShader(Rect.fromCircle(center: sc.center, radius: fr)),
      );
      final e = Curves.easeOut.transform(split);
      for (final s in sc.sparks) {
        final p = sc.center + s.dir * (s.dist * e);
        canvas.save();
        canvas.translate(p.dx, p.dy);
        canvas.rotate(s.rot + split * 4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 9, height: 9),
            const Radius.circular(2),
          ),
          Paint()..color = s.color.withValues(alpha: 1 - split),
        );
        canvas.restore();
      }
    }

    // Kapsül top.
    if (split >= 1) return;
    final t = const Cubic(0.4, 0.05, 0.3, 1).transform(cap);
    final s0 = sc.ballSize / sc.cd;
    Offset pos;
    double scale;
    double rot;
    final mid = sc.center + (sc.neck - sc.center) * 0.35 - const Offset(0, 26);
    if (t < 0.3) {
      final k = t / 0.3;
      pos = Offset.lerp(sc.ballFrom, sc.neck, k)!;
      scale = _lerp(s0, s0 * 1.2, k);
      rot = _lerp(0, 60, k);
    } else if (t < 0.7) {
      final k = (t - 0.3) / 0.4;
      pos = Offset.lerp(sc.neck, mid, k)!;
      scale = _lerp(s0 * 1.2, 0.5 + s0 * 0.5, k);
      rot = _lerp(60, 250, k);
    } else {
      final k = (t - 0.7) / 0.3;
      pos = Offset.lerp(mid, sc.center, k)!;
      scale = _lerp(0.5 + s0 * 0.5, 1, k);
      rot = _lerp(250, 360, k);
    }
    // Sallanma (davul).
    if (wobble > 0 && wobble < 1) {
      const keys = [0.0, -10.0, 9.0, -6.0, 3.0, 0.0];
      final x = wobble * (keys.length - 1);
      final i = x.floor().clamp(0, keys.length - 2);
      rot += _lerp(keys[i], keys[i + 1], x - i);
    }
    final br = r * scale;
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(rot * math.pi / 180);
    // Işıltı.
    final glow = split > 0 ? (1 - (split * 780 / 450).clamp(0.0, 1.0)) : 1.0;
    if (glow > 0) {
      canvas.drawCircle(
        Offset.zero,
        br,
        Paint()
          ..color = sc.color.withValues(alpha: 0.9 * glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 23 * scale + 4),
      );
    }
    void half(int k) {
      // k = 1 üst yarı, -1 alt yarı.
      final e = const Cubic(0.2, 0.7, 0.3, 1).transform(split);
      double tx, ty, ro, op;
      if (e < 0.45) {
        final q = e / 0.45;
        tx = _lerp(0, -0.14 * k, q);
        ty = _lerp(0, -0.6 * k, q);
        ro = _lerp(0, -26.0 * k, q);
        op = 1;
      } else {
        final q = (e - 0.45) / 0.55;
        tx = _lerp(-0.14 * k, -0.28 * k, q);
        ty = _lerp(-0.6 * k, -1.05 * k, q);
        ro = _lerp(-26.0 * k, -40.0 * k, q);
        op = 1 - q;
      }
      canvas.save();
      canvas.translate(tx * 2 * br, ty * 2 * br);
      canvas.rotate(ro * math.pi / 180);
      canvas.clipRect(
        k == 1
            ? Rect.fromLTRB(-br - 2, -br - 2, br + 2, 0)
            : Rect.fromLTRB(-br - 2, 0, br + 2, br + 2),
      );
      canvas.saveLayer(
        Rect.fromCircle(center: Offset.zero, radius: br + 2),
        Paint()..color = Colors.white.withValues(alpha: op.clamp(0.0, 1.0)),
      );
      paintBall(canvas, Offset.zero, br, sc.color);
      canvas.restore();
      canvas.restore();
    }

    half(1);
    half(-1);
    if (split == 0) {
      canvas.drawRect(
        Rect.fromLTRB(-br, -2 * scale, br, 2 * scale),
        Paint()..color = Colors.white.withValues(alpha: 0.8),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => true;
}

class _DashedCircle extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 1;
    final c = size.center(Offset.zero);
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const n = 22;
    for (var i = 0; i < n; i++) {
      final a = i * 2 * math.pi / n;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        a,
        math.pi / n,
        false,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: kuraLive,
      borderRadius: BorderRadius.circular(7),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Blink(color: Colors.white, size: 7),
        SizedBox(width: 5),
        Text(
          'CANLI',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 12,
            letterSpacing: 0.5,
          ),
        ),
      ],
    ),
  );
}

class _Blink extends StatefulWidget {
  const _Blink({this.color = kuraLive, this.size = 8});

  final Color color;
  final double size;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Opacity(
      opacity: _c.value < 0.5 ? 1 : 0.55,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    ),
  );
}

/// Ağaç penceresi: kuranın o anki hali, kura sürerken canlı güncellenir.
/// Telefonda alt pencere (tur sekmeleri ile sağa-sola), web'de ortada.
class _KuraTreeSheet extends StatefulWidget {
  const _KuraTreeSheet({required this.state, required this.wide});

  final ValueListenable<KuraState?> state;
  final bool wide;

  @override
  State<_KuraTreeSheet> createState() => _KuraTreeSheetState();
}

class _KuraTreeSheetState extends State<_KuraTreeSheet> {
  final _h = ScrollController();
  bool _placed = false;

  @override
  void dispose() {
    _h.dispose();
    super.dispose();
  }

  void _goTo(int stage, double step, {bool animate = true}) {
    if (!_h.hasClients) return;
    final x = ((stage - 1) * step).clamp(0.0, _h.position.maxScrollExtent);
    if (animate) {
      unawaited(
        _h.animateTo(
          x,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOut,
        ),
      );
    } else {
      _h.jumpTo(x);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    final pad = wide ? 28.0 : 16.0;
    return ValueListenableBuilder<KuraState?>(
      valueListenable: widget.state,
      builder: (context, s, _) {
        if (s == null) return const SizedBox.shrink();
        final cfg = s.config;
        final live = s.isLive;
        final r = live && s.step > 0 && s.step <= s.revealed.length
            ? s.revealed[s.step - 1]
            : null;
        String? lastText;
        if (r != null) {
          final pool = cfg.poolOf[r.pool];
          final tie = cfg.tieOf[r.tie];
          final team = s.team(pool?.member(r.idx)?.teamId);
          if (pool != null && tie != null && team != null) {
            lastText =
                '${team.display} → ${kuraTarget(cfg, pool, tie, r.side)}';
          }
        }
        final nxt = live && s.ready ? s.nextStep : null;
        final sub = live
            ? 'kura devam ediyor'
            : s.isDone
            ? 'kura tamamlandı'
            : s.isScheduled
            ? 'kura başlamadı'
            : 'kura kapatıldı';
        final liveBar = lastText == null
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: kuraLive.withValues(alpha: 0.12),
                  border: Border.all(color: kuraLive.withValues(alpha: 0.35)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    const _Blink(),
                    const SizedBox(width: 8),
                    const Text(
                      'Son çekilen',
                      style: TextStyle(
                        color: kuraInk,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        lastText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kuraMuted2,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
              );
        final header = Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kura ağacı',
                    style: TextStyle(
                      fontFamily: 'BarlowCondensed',
                      fontWeight: FontWeight.w800,
                      fontSize: wide ? 28 : 22,
                      height: 1.1,
                      color: kuraInk,
                    ),
                  ),
                  Text(
                    '${cfg.name} · $sub',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: kuraMuted,
                      fontSize: wide ? 14 : 13,
                    ),
                  ),
                ],
              ),
            ),
            if (wide && liveBar != null) ...[
              Flexible(child: liveBar),
              const SizedBox(width: 12),
            ],
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.close_rounded, color: kuraInk),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
              tooltip: 'Kapat',
            ),
          ],
        );
        return LayoutBuilder(
          builder: (context, k) {
            final cols = math.max(1, cfg.stages);
            final colW = KuraTree.colWidth(k.maxWidth - pad * 2, cols);
            final step = colW + KuraTree.gap;
            if (!_placed) {
              _placed = true;
              final st = s.phase ?? 1;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _goTo(st, step, animate: false),
              );
            }
            final tabs = wide || cols < 2
                ? null
                : AnimatedBuilder(
                    animation: _h,
                    builder: (context, _) {
                      final at = _h.hasClients
                          ? (_h.offset / step).round() + 1
                          : (s.phase ?? 1);
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: pad),
                        child: Row(
                          children: [
                            for (var i = 1; i <= cols; i++) ...[
                              if (i > 1) const SizedBox(width: 6),
                              ChoiceChip(
                                label: Text(cfg.stageName(i)),
                                selected: i == at,
                                showCheckmark: false,
                                onSelected: (_) => _goTo(i, step),
                                labelStyle: TextStyle(
                                  color: i == at
                                      ? const Color(0xFF0B1222)
                                      : kuraMuted2,
                                  fontWeight: i == at
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  fontSize: 13,
                                ),
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.06,
                                ),
                                selectedColor: kuraInk,
                                side: BorderSide.none,
                                shape: const StadiumBorder(),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!wide)
                  Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      margin: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, wide ? 20 : 8, pad - 4, 0),
                  child: header,
                ),
                if (!wide && liveBar != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
                    child: liveBar,
                  ),
                if (tabs != null)
                  Padding(padding: const EdgeInsets.only(top: 12), child: tabs),
                const SizedBox(height: 10),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: KuraTree(
                            state: s,
                            newTie: r?.tie,
                            newSide: r?.side,
                            nextTie: nxt?.tie,
                            nextSide: nxt?.side,
                            currentStage: live ? s.phase : null,
                            scroll: _h,
                            padding: pad,
                          ),
                        ),
                      ),
                      // Sağda devamı varsa hafif solma.
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: 36,
                        child: IgnorePointer(
                          child: AnimatedBuilder(
                            animation: _h,
                            builder: (context, _) {
                              final more =
                                  _h.hasClients &&
                                  _h.position.hasContentDimensions &&
                                  _h.offset < _h.position.maxScrollExtent - 4;
                              return AnimatedOpacity(
                                duration: const Duration(milliseconds: 200),
                                opacity: more ? 1 : 0,
                                child: const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Color(0x000B1222),
                                        Color(0xFF0B1222),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
