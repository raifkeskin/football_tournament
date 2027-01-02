part of 'formation_tab.dart';

/// Tam ekran yatay saha: canlı maçta gol, kart, değişiklik ve puan olayı
/// hızlı girişi (web Yönetim Masası akışı). Oyuncuya dokun → büyük
/// düğmeler; gol → asisti yapan takım arkadaşına dokun; değişiklik →
/// yedeğe dokun ya da yedeği sahadaki oyuncunun üstüne sürükle. Her
/// kayıttan sonra altta GERİ AL. Kurallar veritabanında (çıkan/atılan
/// oyuncuya olay girilmez; sezonda tekrar giriş kapalıysa çıkan oyuncu
/// yedeklerde kilitli).
Future<void> openLivePitch(
  BuildContext context, {
  required MatchModel match,
  required String homeName,
  required String awayName,
  Color? homeColor,
  Color? awayColor,
  void Function(BuildContext context)? onSummary,
  Future<void> Function(BuildContext context, String teamId, String playerId)?
  onMoments,
  Future<void> Function(BuildContext context, String action)? onPhase,
  VoidCallback? onOpenRoster,
  String homeLogo = '',
  String awayLogo = '',
  bool controlled = false,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    settings: const RouteSettings(name: 'LivePitchScreen'),
    builder: (_) => controlled
        ? _ControlledLivePitch(
            match: match,
            homeName: homeName,
            awayName: awayName,
            homeColor: homeColor ?? _accent,
            awayColor: awayColor ?? const Color(0xFF3B82F6),
            onMoments: onMoments,
            onSummary: onSummary,
            onPhase: onPhase,
            onOpenRoster: onOpenRoster,
            homeLogo: homeLogo,
            awayLogo: awayLogo,
          )
        : _LivePitchScreen(
            match: match,
            homeName: homeName,
            awayName: awayName,
            homeColor: homeColor ?? _accent,
            awayColor: awayColor ?? const Color(0xFF3B82F6),
            onMoments: onMoments,
            onSummary: onSummary,
            onPhase: onPhase,
            onOpenRoster: onOpenRoster,
            homeLogo: homeLogo,
            awayLogo: awayLogo,
          ),
  ),
);

/// Tam ekran saha, maç yönetimine bağlı ([controlled]): bantta masadaki gibi
/// "Yönetiyorsun · Bırak / Devral" düğmesi; olay girişi ve maç akışı yalnız
/// yönetim bendeyken açık. Yönetim başkasına geçerse giriş anında kapanır
/// (aynı maçı iki yetkili aynı anda değiştiremez).
class _ControlledLivePitch extends StatefulWidget {
  const _ControlledLivePitch({
    required this.match,
    required this.homeName,
    required this.awayName,
    required this.homeColor,
    required this.awayColor,
    this.onMoments,
    this.onSummary,
    this.onPhase,
    this.onOpenRoster,
    this.homeLogo = '',
    this.awayLogo = '',
  });

  final MatchModel match;
  final String homeName, awayName, homeLogo, awayLogo;
  final Color homeColor, awayColor;
  final Future<void> Function(BuildContext, String, String)? onMoments;
  final void Function(BuildContext context)? onSummary;
  final Future<void> Function(BuildContext context, String action)? onPhase;
  final VoidCallback? onOpenRoster;

  @override
  State<_ControlledLivePitch> createState() => _ControlledLivePitchState();
}

class _ControlledLivePitchState extends State<_ControlledLivePitch> {
  // Açılış yönetim bendeyken olur; ilk durum gelene kadar giriş kapalı
  // kalmasın diye açık başlar, 5 sn içinde sunucu durumu düzeltir.
  bool _mine = true;

  @override
  Widget build(BuildContext context) => _LivePitchScreen(
    match: widget.match,
    homeName: widget.homeName,
    awayName: widget.awayName,
    homeColor: widget.homeColor,
    awayColor: widget.awayColor,
    onMoments: widget.onMoments,
    onSummary: widget.onSummary,
    onPhase: _mine ? widget.onPhase : null,
    onOpenRoster: widget.onOpenRoster,
    homeLogo: widget.homeLogo,
    awayLogo: widget.awayLogo,
    editable: _mine,
    lockedHint: _mine
        ? null
        : 'Maçı başka bir yetkili yönetiyor · değişiklik için sağ üstten '
              'devral.',
    bandAction: (h) => MatchControlBar(
      key: ValueKey('full_ctl_${widget.match.id}'),
      match: widget.match,
      compact: true,
      height: h,
      onChanged: (v) {
        if (mounted && v != _mine) setState(() => _mine = v);
      },
    ),
  );
}

/// Maç Masası'nın klavye köprüsü: masa ekranı tuşları buraya iletir, gömülü
/// saha komut olarak işler (G gol, S sarı, K kırmızı, D değişiklik, O olay,
/// forma numarası, Enter; Tab takım, Esc vazgeç, Z geri al, F tam ekran).
class LivePitchKeyboard {
  bool Function(KeyEvent event)? _handler;

  KeyEventResult handle(KeyEvent event) => (_handler?.call(event) ?? false)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;
}

/// Maç Masası'nın orta bölmesi: tam ekran sahanın gömülü hali (bant, saha,
/// yedekler sahanın altında). Fareyle oyuncunun üstüne gelince hızlı olay
/// şeridi, sağ tık tüm olaylar, yedeği sürükleyip bırakınca değişiklik;
/// klavyeyle [keyboard] üzerinden komut. [editable] kapalıyken saha yalnız
/// gösterilir, dokunuşta [lockedHint] yazar.
class LivePitchPanel extends StatelessWidget {
  const LivePitchPanel({
    super.key,
    required this.match,
    required this.homeName,
    required this.awayName,
    required this.homeColor,
    required this.awayColor,
    this.homeLogo = '',
    this.awayLogo = '',
    this.onSummary,
    this.onMoments,
    this.onPhase,
    this.onOpenRoster,
    this.editable = true,
    this.lockedHint,
    this.toolbar,
    this.keyboard,
    this.onFullScreen,
    this.venue,
    this.onTeamTap,
    this.onDetails,
    this.homeBenchFooter,
    this.hideHomeBench = false,
    this.bandAction,
  });

  /// Masada skor bandının sağında, maç akışı düğmesinin altında (Maçı
  /// Yönet / Yönetiyorsun); [height] iki düğme alt alta sığacak boy.
  final Widget Function(double height)? bandAction;

  /// Masada ev sahibi yedeklerinin altında (Maçlar düğmesi). [open]: yedek
  /// sütunu açık mı (kapalıyken dar şerit genişliğinde çizilir).
  final Widget Function(bool open)? homeBenchFooter;

  /// Masada ev sahibi yedek sütunu çizilmez (yerinde maç listesi açık).
  final bool hideHomeBench;

  /// Sahanın altında ortada yazan saha / hakem bilgisi.
  final String? venue;

  /// Bantta takım adı ya da armasına dokununca (takım sayfası).
  final void Function(String teamId)? onTeamTap;

  /// Bantta sağdaki takımın yanında Maç Detayı simgesi.
  final VoidCallback? onDetails;

  final MatchModel match;
  final String homeName;
  final String awayName;
  final Color homeColor;
  final Color awayColor;
  final String homeLogo;
  final String awayLogo;
  final void Function(BuildContext context)? onSummary;
  final Future<void> Function(
    BuildContext context,
    String teamId,
    String playerId,
  )?
  onMoments;
  final Future<void> Function(BuildContext context, String action)? onPhase;
  final VoidCallback? onOpenRoster;
  final bool editable;
  final String? lockedHint;
  final Widget? toolbar;
  final LivePitchKeyboard? keyboard;
  final VoidCallback? onFullScreen;

  @override
  Widget build(BuildContext context) => _LivePitchScreen(
    match: match,
    homeName: homeName,
    awayName: awayName,
    homeColor: homeColor,
    awayColor: awayColor,
    homeLogo: homeLogo,
    awayLogo: awayLogo,
    onSummary: onSummary,
    onMoments: onMoments,
    onPhase: onPhase,
    onOpenRoster: onOpenRoster,
    embedded: true,
    editable: editable,
    lockedHint: lockedHint,
    toolbar: toolbar,
    keyboard: keyboard,
    onFullScreen: onFullScreen,
    venue: venue,
    onTeamTap: onTeamTap,
    onDetails: onDetails,
    homeBenchFooter: homeBenchFooter,
    hideHomeBench: hideHomeBench,
    bandAction: bandAction,
  );
}

class _LivePitchScreen extends StatefulWidget {
  const _LivePitchScreen({
    required this.match,
    required this.homeName,
    required this.awayName,
    required this.homeColor,
    required this.awayColor,
    this.onMoments,
    this.onSummary,
    this.onPhase,
    this.onOpenRoster,
    this.homeLogo = '',
    this.awayLogo = '',
    this.embedded = false,
    this.editable = true,
    this.lockedHint,
    this.toolbar,
    this.keyboard,
    this.onFullScreen,
    this.venue,
    this.onTeamTap,
    this.onDetails,
    this.homeBenchFooter,
    this.hideHomeBench = false,
    this.bandAction,
  });

  final String? venue;
  final void Function(String teamId)? onTeamTap;
  final VoidCallback? onDetails;
  final Widget Function(bool open)? homeBenchFooter;
  final bool hideHomeBench;
  final Widget Function(double height)? bandAction;

  /// Maç Masası'na gömülü (tam ekran sayfası değil): yön kilidi, bant
  /// gizleme ve kapat düğmesi yok; yedekler sahanın altında.
  final bool embedded;

  /// Olay girilebilir mi (masada: yönetim bende ve maç canlı).
  final bool editable;

  /// [editable] kapalıyken sahaya dokununca gösterilen açıklama.
  final String? lockedHint;

  /// Masada bandın altındaki şerit (yönetim, maç bilgisi, düğmeler).
  final Widget? toolbar;

  /// Masada klavye komutları.
  final LivePitchKeyboard? keyboard;

  /// Masada tam ekran sahaya geçiş (F tuşu, bant düğmesi).
  final VoidCallback? onFullScreen;

  /// Bantta takım armaları (yoksa baş harfli rozet).
  final String homeLogo;
  final String awayLogo;

  /// Maç akışı (İY / 2. yarı / maç sonu); verilmezse düğme yok.
  final Future<void> Function(BuildContext context, String action)? onPhase;

  /// "Esame Gir": tam ekran kapanır, Kadro sekmesi açılır.
  final VoidCallback? onOpenRoster;

  /// Maç özeti: Detay sekmesiyle aynı görünüm (verilmezse sade liste).
  final void Function(BuildContext context)? onSummary;

  final MatchModel match;
  final String homeName;
  final String awayName;
  final Color homeColor;
  final Color awayColor;
  final Future<void> Function(
    BuildContext context,
    String teamId,
    String playerId,
  )?
  onMoments;

  @override
  State<_LivePitchScreen> createState() => _LivePitchScreenState();
}

/// Ekrandaki seçim adımı.
enum _LiveStep { menu, assist, subIn, subOut }

class _LivePitchScreenState extends State<_LivePitchScreen> {
  late final Stream<MatchModel> _matchStream = ServiceLocator.matchService
      .watchMatch(widget.match.id);
  late final Stream<List<Map<String, dynamic>>> _events = ServiceLocator
      .matchService
      .watchInlineMatchEvents(widget.match.id);
  late MatchModel _m = widget.match;
  Route<dynamic>? _route;

  /// Son okunan olaylar (Maç özeti için).
  List<Map<String, dynamic>> _eventRows = const [];

  /// Ad boyu kademesi (A− / A+): -2..+3, cihazda saklanır. Telefonda
  /// varsayılan ad 10 punto; her kademe 1 punto.
  int _nameLevel = 0;
  static const _kNameLevel = 'live_pitch_name_level';
  static const _minLevel = -2, _maxLevel = 3;

  void _setNameLevel(int v) {
    final n = v.clamp(_minLevel, _maxLevel);
    if (n == _nameLevel) return;
    setState(() => _nameLevel = n);
    SharedPreferences.getInstance()
        .then((p) => p.setInt(_kNameLevel, n))
        .catchError((_) => true);
  }

  /// Akışlar bir kez açılır (her olayda yeniden abone olunmasın).
  late final Map<String, Stream<List<PlayerModel>>> _players = {
    for (final t in [widget.match.homeTeamId, widget.match.awayTeamId])
      t: ServiceLocator.teamService.watchPlayers(
        teamId: t,
        tournamentId: widget.match.seasonId,
        matchId: widget.match.id,
      ),
  };
  late final Map<String, Stream<List<MatchRosterModel>>> _rosters = {
    for (final t in [widget.match.homeTeamId, widget.match.awayTeamId])
      t: ServiceLocator.matchService.watchMatchRosters(widget.match.id, t),
  };
  Timer? _tick;
  bool _rolling = false;
  bool _tracksMinutes = true;

  /// "Dizilişi Düzenle": dokunuş olay yerine aynı takımda yer değiştirir.
  /// [_arrOrder] takımın ilk 11 saha sırası (kayıt arkada; akış gelene
  /// dek ekranda bu sıra). [_arrPick]: ilk dokunulan yer (takım, sıra).
  bool _arrange = false;
  ({String team, int k})? _arrPick;
  final Map<String, List<String>> _arrOrder = {};
  Future<void> _arrSaving = Future<void>.value();

  void _toggleArrange() {
    _clear();
    final on = !_arrange;
    setState(() {
      _arrange = on;
      _arrPick = null;
    });
    if (!on) {
      // Kayıtlar bitince akıştaki sıra esas olur.
      _arrSaving.whenComplete(() {
        if (mounted && !_arrange) setState(_arrOrder.clear);
      });
    }
  }

  void _arrTap(_LiveSide side, int k) {
    final first = _arrPick;
    final ids = side.layout?.ids;
    if (ids == null || k >= ids.length) return;
    if (first == null || first.team != side.teamId) {
      if (_isEmptySlotId(ids[k])) return;
      setState(() => _arrPick = (team: side.teamId, k: k));
      return;
    }
    setState(() => _arrPick = null);
    if (first.k == k) return;
    final next = [...ids];
    final a = next[first.k];
    next[first.k] = next[k];
    next[k] = a;
    setState(() => _arrOrder[side.teamId] = next);
    final team = side.teamId;
    _arrSaving = _arrSaving.then((_) => _arrPersist(team, next));
  }

  /// Saha sırası (match_rosters.pos_x); kadro sekmesindeki kayıtla aynı.
  Future<void> _arrPersist(String teamId, List<String> ids) async {
    try {
      final sb = Supabase.instance.client;
      for (var i = 0; i < ids.length; i++) {
        if (_isEmptySlotId(ids[i])) continue;
        final r = await sb
            .from('match_rosters')
            .update({'pos_x': i})
            .eq('match_id', widget.match.id)
            .eq('team_id', teamId)
            .eq('player_id', ids[i])
            .select('id');
        if (r.isEmpty) throw Exception('yetki');
      }
      SupabaseMatchService.notifyLocalChange(widget.match.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Diziliş kaydedilemedi. Tekrar deneyin.')),
      );
      setState(() => _arrOrder.remove(teamId));
    }
  }

  /// Seçili oyuncu (sahada ya da yedekte) ve adım.
  String? _team;
  String? _player;
  _LiveStep? _step;
  bool _saving = false;

  /// Elle yazılan dakika (yoksa maç saatinden).
  ({int minute, int? added})? _manualMinute;

  /// Son kayıt: GERİ AL için.
  ({String id, String label})? _last;
  Timer? _lastTimer;

  /// Fareyle üstüne gelinen oyuncu (hızlı olay şeridi) ve fare görüldü mü
  /// (masada klavye kısayolları şeridi fare / klavye kullananda görünür).
  ({String team, String id})? _hover;
  Timer? _hoverOff;
  bool _mouseSeen = false;

  /// Klavye komutu (masa): olay, girilen forma numaraları, yazılan numara.
  String? _cmd;
  final List<String> _cmdNums = [];
  String _cmdBuf = '';
  bool _cmdPen = false;
  String? _cmdError;
  String? _kbTeamId;
  bool _kbSeen = false;

  String get _kbTeam => _kbTeamId ?? _m.homeTeamId;

  /// Son çizimdeki maç olay özeti (klavyeyle değişiklikte giriş kuralı).
  MatchInsights? _lastIns;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance()
        .then((p) {
          final v = p.getInt(_kNameLevel);
          if (v != null && mounted) {
            setState(() => _nameLevel = v.clamp(_minLevel, _maxLevel));
          }
        })
        .catchError((_) {});
    widget.keyboard?._handler = _onKey;
    PhotoCutouts.ensureLoaded();
    PhotoCutouts.map.addListener(_onCutouts);
    _LivePitchStyle.load();
    _LivePitchStyle.notifier.addListener(_onCutouts);
    if (widget.embedded) {
      SharedPreferences.getInstance()
          .then((p) {
            if (!mounted) return;
            setState(() {
              _benchHomeOpen = p.getBool(_kBenchHome) ?? true;
              _benchAwayOpen = p.getBool(_kBenchAway) ?? true;
            });
          })
          .catchError((_) {});
    }
    // Turnuva bandı gizlenir: saha tüm ekranı kullanır.
    if (!widget.embedded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _route = ModalRoute.of(context);
          LeagueSwitchScope.setBandHidden(_route, true);
        }
      });
    }
    if (!kIsWeb && !widget.embedded) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && _m.status == MatchStatus.live) setState(() {});
    });
    SeasonMatchSettings.of(widget.match.seasonId).then((s) {
      if (mounted) {
        setState(() {
          _rolling = s.rollingSubs;
          _tracksMinutes = s.tracksGoalMinutes;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant _LivePitchScreen old) {
    super.didUpdateWidget(old);
    if (old.keyboard != widget.keyboard) {
      if (old.keyboard?._handler == _onKey) old.keyboard?._handler = null;
      widget.keyboard?._handler = _onKey;
    }
    // Yönetim elden çıktı / maç bitti: yarım kalan seçim ve komut silinir.
    if (old.editable && !widget.editable) {
      _team = null;
      _player = null;
      _step = null;
      _hover = null;
      _cmdClearFields();
    }
  }

  void _onCutouts() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    PhotoCutouts.map.removeListener(_onCutouts);
    _LivePitchStyle.notifier.removeListener(_onCutouts);
    if (widget.keyboard?._handler == _onKey) widget.keyboard?._handler = null;
    if (!widget.embedded) LeagueSwitchScope.setBandHidden(_route, false);
    _tick?.cancel();
    _lastTimer?.cancel();
    _hoverOff?.cancel();
    if (!kIsWeb && !widget.embedded) {
      // Dikeye döndür; telefonda dik kalır, tablette serbest.
      OrientationLock.backToPortrait();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  /// Masada olay girilemezken (yönetim başkasında, maç başlamadı…) dokunuş.
  void _lockedSnack() {
    final t = widget.lockedHint;
    if (t == null || t.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 3)),
      );
  }

  void _clear() => setState(() {
    _team = null;
    _player = null;
    _step = null;
  });

  ({int minute, int? added})? get _autoMinute {
    final live = MatchClock.liveMinuteParts(_m);
    if (live != null) return live;
    if (_m.status == MatchStatus.halftime) {
      return (minute: MatchClock.periodOf(_m.seasonId), added: null);
    }
    return null;
  }

  ({int minute, int? added})? get _minute => _manualMinute ?? _autoMinute;

  Future<void> _editMinute() async {
    final cur = _minute;
    final v = await showMinuteInputDialog(
      context,
      title: 'Olay dakikası',
      minute: cur?.minute,
      added: cur?.added,
    );
    if (v != null && mounted) setState(() => _manualMinute = v);
  }

  Future<void> _save({
    required String type,
    required String teamId,
    required _PitchPlayer player,
    String? assistId,
    String? subInId,
    bool own = false,
    bool pen = false,
    required String label,
  }) async {
    if (_saving) return;
    var minute = _minute;
    if (_tracksMinutes && minute == null) {
      minute = await showMinuteInputDialog(
        context,
        title: 'Olay dakikası',
        hint: 'Maç saati çalışmıyor; dakikayı yazın.',
      );
      if (minute == null || !mounted) return;
      setState(() => _manualMinute = minute);
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ServiceLocator.matchService.addMatchEvent(
        MatchEvent(
          id: '',
          matchId: _m.id,
          leagueId: _m.leagueId,
          teamId: teamId,
          eventType: type,
          minute: _tracksMinutes ? minute?.minute : null,
          addedMinute: _tracksMinutes ? minute?.added : null,
          eventName: player.name,
          playerId: player.id,
          assistPlayerId: assistId,
          subInPlayerId: subInId,
          isOwnGoal: own,
          isPenalty: pen,
        ),
      );
      final row = await Supabase.instance.client
          .from('match_events')
          .select('id')
          .eq('match_id', _m.id)
          .eq('player_id', player.id)
          .eq('event_type', type)
          .order('created_at', ascending: false)
          .limit(1);
      if (!mounted) return;
      _lastTimer?.cancel();
      setState(() {
        _saving = false;
        _team = null;
        _player = null;
        _step = null;
        _last = row.isEmpty
            ? null
            : (id: row.first['id'].toString(), label: label);
      });
      _lastTimer = Timer(const Duration(seconds: 8), () {
        if (mounted) setState(() => _last = null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is PostgrestException ? e.message : 'Kaydedilemedi: $e',
          ),
        ),
      );
    }
  }

  Future<void> _undo() async {
    final last = _last;
    if (last == null) return;
    _lastTimer?.cancel();
    setState(() => _last = null);
    try {
      await ServiceLocator.matchService.deleteMatchEvent(last.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Geri alınamadı: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = StreamBuilder<MatchModel>(
      stream: _matchStream,
      initialData: widget.match,
      builder: (context, ms) {
        _m = ms.data ?? _m;
        // Yazılan diziliş akışa gelince yerel kayıt bırakılır.
        _formOverride.removeWhere(
          (t, f) =>
              (t == _m.homeTeamId ? _m.homeFormation : _m.awayFormation)
                  ?.trim() ==
              f,
        );
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: _events,
          builder: (context, es) {
            _eventRows = es.data ?? const [];
            final ins = MatchInsights.build(
              match: _m,
              events: es.data ?? const [],
              moments: const [],
              rules: const RatingRules(enabled: false, values: {}),
              matchMinutes: 90,
            );
            _lastIns = ins;
            return _side(
              _m.homeTeamId,
              ins,
              (home) => _side(
                _m.awayTeamId,
                ins,
                (away) => LayoutBuilder(
                  builder: (context, c) {
                    final body = _body(ins, home, away);
                    // Masada bölme ne olursa olsun düz; tam ekranda web'de
                    // ya da yön kilitlenmediyse dikey ekranda döndürülür.
                    if (widget.embedded || c.maxWidth >= c.maxHeight) {
                      return body;
                    }
                    return RotatedBox(quarterTurns: 1, child: body);
                  },
                ),
              ),
            );
          },
        );
      },
    );
    if (widget.embedded) return content;
    return Scaffold(backgroundColor: const Color(0xFF0B1220), body: content);
  }

  /// Takımın sahadaki dizilişi (değişiklikler işlenmiş) ve esamesi.
  Widget _side(
    String teamId,
    MatchInsights ins,
    Widget Function(_LiveSide side) builder,
  ) {
    return StreamBuilder<List<PlayerModel>>(
      stream: _players[teamId],
      builder: (context, ps) => StreamBuilder<List<MatchRosterModel>>(
        stream: _rosters[teamId],
        builder: (context, rs) {
          final players = {
            for (final p in ps.data ?? const <PlayerModel>[]) p.id: p,
          };
          final rosters = rs.data ?? const <MatchRosterModel>[];
          final layout = _withSubs(
            _computeLayout(
              rosters.where((r) => r.isStarting).toList(),
              players,
              formation:
                  _formOverride[teamId] ??
                  (teamId == _m.homeTeamId
                      ? _m.homeFormation
                      : _m.awayFormation),
              order: _arrOrder[teamId],
            ),
            ins,
            rosters,
            players,
          );
          final onPitch = {
            for (final l in layout?.lines ?? const <List<_PitchPlayer>>[])
              for (final p in l) p.id,
          };
          final bench = <_PitchPlayer>[
            for (final r in rosters)
              if (!onPitch.contains(r.playerId))
                _PitchPlayer(
                  id: r.playerId,
                  name: (players[r.playerId]?.name ?? '').trim().isEmpty
                      ? '-'
                      : players[r.playerId]!.name,
                  number: (r.jerseyNumber ?? players[r.playerId]?.number ?? '')
                      .trim(),
                  line: positionLineOf(
                    players[r.playerId]?.mainPosition,
                    players[r.playerId]?.position,
                  ),
                  wide: false,
                  isCaptain: r.isCaptain,
                  photoUrl: players[r.playerId]?.photoUrl,
                ),
          ]..sort((a, b) => _jersey(a.number).compareTo(_jersey(b.number)));
          return builder(
            _LiveSide(
              teamId: teamId,
              layout: layout,
              bench: bench,
              noRoster: rs.hasData && rosters.isEmpty,
            ),
          );
        },
      ),
    );
  }

  /// Sahanın hemen üstünde ince düğmeler: (düzenlerken) ev sahibi
  /// dizilişi · "Dizilişi Düzenle" · deplasman dizilişi · gösterim seçimi
  /// (Forma / Yuvarlak / Dekupe; tam ekranda da aynı kalır).
  Widget _arrangeBar() => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 4),
    child: Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          if (widget.editable && _arrange && _sideHome != null)
            _formationChip(_sideHome!, widget.homeColor),
          if (widget.editable)
            ArrangeToggle(on: _arrange, onTap: _toggleArrange),
          if (widget.editable && _arrange && _sideAway != null)
            _formationChip(_sideAway!, widget.awayColor),
          ValueListenableBuilder<PitchTokenStyle?>(
            valueListenable: _LivePitchStyle.notifier,
            builder: (context, _, _) => _styleSwitch(),
          ),
        ],
      ),
    ),
  );

  /// Sahadaki gösterim: cihazda saklanır; seçilmemişse her zaman dekupe.
  PitchTokenStyle get _tokenStyle =>
      _LivePitchStyle.notifier.value ?? PitchTokenStyle.photo;

  Widget _styleSwitch() {
    final cur = _tokenStyle;
    Widget seg(PitchTokenStyle v, String label, bool first, bool last) {
      final on = cur == v;
      return InkWell(
        onTap: () => _LivePitchStyle.set(v),
        borderRadius: BorderRadius.horizontal(
          left: Radius.circular(first ? 99 : 0),
          right: Radius.circular(last ? 99 : 0),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(first ? 99 : 0),
              right: Radius.circular(last ? 99 : 0),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: on ? const Color(0xFF0B1120) : Colors.white70,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      shape: const StadiumBorder(side: BorderSide(color: Colors.white24)),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg(PitchTokenStyle.shirt, 'Forma', true, false),
          seg(PitchTokenStyle.circle, 'Yuvarlak', false, false),
          seg(PitchTokenStyle.photo, 'Dekupe', false, true),
        ],
      ),
    );
  }

  /// Düzenlerken takımın dizilişi (ör. 4-4-2 ▾): seçilince maça yazılır;
  /// oyuncular saha sırasını korur, hatlara yeni dizilişe göre dağılır.
  Widget _formationChip(_LiveSide side, Color color) {
    final layout = side.layout;
    if (layout == null) return const SizedBox.shrink();
    final home = side.teamId == _m.homeTeamId;
    final cur = (_formOverride[side.teamId] ?? layout.formation).trim();
    final options = _formationOptions(layout.outfieldCount);
    if (options.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: home ? 'Ev Sahibi Dizilişi' : 'Deplasman Dizilişi',
      color: const Color(0xFF1E2739),
      onSelected: (f) => _setFormation(side.teamId, f),
      itemBuilder: (_) => [
        for (final f in options)
          PopupMenuItem(
            value: f,
            height: 36,
            child: Text(
              f,
              style: TextStyle(
                color: f == cur ? const Color(0xFFFACC15) : Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: ShapeDecoration(
          color: color.withValues(alpha: 0.25),
          shape: StadiumBorder(side: BorderSide(color: color)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              cur.isEmpty ? 'Diziliş' : cur,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Icon(
              Icons.arrow_drop_down_rounded,
              color: Colors.white70,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  /// Yazılan ama akışta henüz görünmeyen diziliş (takım → diziliş).
  final Map<String, String> _formOverride = {};

  Future<void> _setFormation(String teamId, String formation) async {
    setState(() {
      _formOverride[teamId] = formation;
      _arrPick = null;
    });
    try {
      await Supabase.instance.client.rpc(
        'set_match_formation',
        params: {
          'p_match_id': widget.match.id,
          'p_team_id': teamId,
          'p_formation': formation,
        },
      );
      SupabaseMatchService.notifyLocalChange(widget.match.id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _formOverride.remove(teamId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Diziliş kaydedilemedi. Tekrar deneyin.')),
      );
    }
  }

  /// Düzenleme modunda yedekler soluk ve dokunulmaz (yanlışlıkla olay yok).
  Widget _arrDim(Widget child) => IgnorePointer(
    ignoring: _arrange,
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: _arrange ? 0.35 : 1,
      child: child,
    ),
  );

  bool _sentOff(PlayerMarks k) => k.reds.isNotEmpty || k.yellows.length >= 2;

  /// Yedek oyuna girebilir mi (atılmadı; çıktıysa sezonda tekrar giriş açık).
  bool _canEnter(MatchInsights ins, String id) {
    final k = ins.of(id);
    if (_sentOff(k)) return false;
    return _rolling || !k.subbedOut;
  }

  Widget _body(MatchInsights ins, _LiveSide home, _LiveSide away) {
    _sideHome = home;
    _sideAway = away;
    if (widget.embedded) {
      // Klavye komutu numaraları bu iki taraftan çözer.
      _sideHome = home;
      _sideAway = away;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(14), child: _topBar()),
          if (widget.toolbar != null) ...[
            const SizedBox(height: 8),
            widget.toolbar!,
          ],
          const SizedBox(height: 8),
          // Yedekler sahanın iki yanında, açılır kapanır sütunlar.
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _deskBench(ins, home, widget.homeColor, left: true),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _arrangeBar(),
                      Expanded(child: _pitchArea(ins, home, away)),
                      if ((_kbSeen || _mouseSeen) && !_arrange)
                        _commandBar(ins),
                      if ((widget.venue ?? '').trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 2),
                          child: Text(
                            widget.venue!.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _deskBench(ins, away, widget.awayColor, left: false),
              ],
            ),
          ),
        ],
      );
    }
    return SafeArea(
      child: Column(
        children: [
          _topBar(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _arrDim(_benchColumn(ins, home, widget.homeColor)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _arrangeBar(),
                      Expanded(child: _pitchArea(ins, home, away)),
                    ],
                  ),
                ),
                _arrDim(_benchColumn(ins, away, widget.awayColor)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Masada yedek sütunu açık mı (ev sahibi / deplasman); cihazda saklanır.
  bool _benchHomeOpen = true;
  bool _benchAwayOpen = true;
  static const _kBenchHome = 'desk_bench_home_open';
  static const _kBenchAway = 'desk_bench_away_open';

  void _toggleBench(bool left) {
    setState(
      () => left
          ? _benchHomeOpen = !_benchHomeOpen
          : _benchAwayOpen = !_benchAwayOpen,
    );
    final v = left ? _benchHomeOpen : _benchAwayOpen;
    SharedPreferences.getInstance()
        .then((p) => p.setBool(left ? _kBenchHome : _kBenchAway, v))
        .catchError((_) => true);
  }

  /// Masada bir takımın yedek sütunu + sahaya bakan kenarda boydan boya
  /// kapatma şeridi (altta ok).
  Widget _deskBench(
    MatchInsights ins,
    _LiveSide side,
    Color color, {
    required bool left,
  }) {
    if (left && widget.hideHomeBench) return const SizedBox.shrink();
    final open = left ? _benchHomeOpen : _benchAwayOpen;
    final strip = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: EdgeToggleStrip(
        open: open,
        left: left,
        label: 'YEDEKLER',
        tooltip: open ? 'Yedekleri Kapat' : 'Yedekleri Aç',
        onTap: () => _toggleBench(left),
      ),
    );
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!left) ...[const SizedBox(width: 6), strip],
        if (open) _arrDim(_benchColumn(ins, side, color, width: 158)),
        if (left) ...[strip, const SizedBox(width: 6)],
      ],
    );
    final footer = left ? widget.homeBenchFooter?.call(open) : null;
    if (footer == null) {
      return Padding(padding: const EdgeInsets.only(bottom: 6), child: row);
    }
    // Aynı sütunda: üstte yedekler, altta Maçlar düğmesi.
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SizedBox(
        width: (open ? 158.0 : 0.0) + 24 + 6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: row),
            const SizedBox(height: 6),
            Padding(padding: const EdgeInsets.only(right: 6), child: footer),
          ],
        ),
      ),
    );
  }

  /// Yedekte ad büyük ve kalın, soyad altında küçük; uzun olan satır
  /// sütuna sığacak kadar küçülür.
  Widget _benchName(String full) {
    final parts = _fullName(full).split(' ');
    final last = parts.length > 1 ? parts.removeLast() : '';
    final first = parts.join(' ');
    final size = 12.5 + _nameLevel;
    Widget line(String t, TextStyle st) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(t, maxLines: 1, style: st),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(
          first,
          TextStyle(
            color: Colors.white,
            fontSize: size,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        if (last.isNotEmpty)
          line(
            last,
            TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: size * 0.82,
              fontWeight: FontWeight.w500,
              height: 1.1,
            ),
          ),
      ],
    );
  }

  /// Takım rengi üstünde okunur yazı rengi.
  Color _onColor(Color c) =>
      c.computeLuminance() > 0.6 ? const Color(0xFF0B1220) : Colors.white;

  bool _phaseBusy = false;

  Future<void> _runPhase(String action) async {
    final run = widget.onPhase;
    if (run == null || _phaseBusy) return;
    setState(() => _phaseBusy = true);
    try {
      await run(context, action);
    } finally {
      if (mounted) setState(() => _phaseBusy = false);
    }
  }

  /// Skor altındaki devre / dakika yazısı.
  String _periodLabel() {
    final m = _m;
    if (m.status == MatchStatus.halftime) return 'Devre Arası';
    if (m.status != MatchStatus.live) {
      return m.status == MatchStatus.finished ? 'Maç Sonu' : 'Başlamadı';
    }
    if (m.shootout != null) return 'Penaltılar';
    if (m.extraTimeAt != null) return 'Uzatma';
    final half = m.secondHalfAt == null ? '1. Y' : '2. Y';
    if (!_tracksMinutes) return half;
    final mn = _minute;
    if (mn == null) return half;
    return "$half · ${mn.minute}${mn.added == null ? '' : '+${mn.added}'}'";
  }

  /// Oyuncu simgesinin (36 px kutu) dikey ortası; sahadaki yer bu noktaya
  /// denk gelir.
  static const double _tokenMid = 18;

  /// Tablette skorun üstündeki küçük devre yazısı.
  String _phaseTitle() {
    final m = _m;
    if (m.status == MatchStatus.halftime) return 'DEVRE ARASI';
    if (m.status == MatchStatus.finished) return 'MAÇ SONU';
    if (m.status != MatchStatus.live) return 'BAŞLAMADI';
    if (m.shootout != null) return 'PENALTILAR';
    if (m.extraTimeAt != null) return 'UZATMA';
    return m.secondHalfAt == null ? '1. YARI' : '2. YARI';
  }

  /// Tablette skorun altındaki dakika (canlıyken); dakikasız maçta CANLI.
  String _minuteText() {
    final mn = _tracksMinutes ? _minute : null;
    if (mn == null) return 'CANLI';
    return "${mn.minute}${mn.added == null ? '' : '+${mn.added}'}'";
  }

  /// Üst bant (B): skor tam ortada; solda kapat, maç özeti, yazı boyu ve ev
  /// sahibi; sağda deplasman ve sıradaki maç adımı. Yükseklik ekrana göre:
  /// küçük telefonda 40, tablette 60 — sahaya yer kalır.
  Widget _topBar() {
    final short = MediaQuery.sizeOf(context).shortestSide;
    final band = (short * 0.105).clamp(40.0, 60.0);
    final iconBox = math.max(32.0, band - 10);
    final live = _m.status == MatchStatus.live;
    final next = widget.onPhase == null ? null : nextMatchFlowStep(_m);

    Widget roundIcon({
      required Widget child,
      required String tip,
      VoidCallback? onTap,
      bool border = true,
    }) => Tooltip(
      message: tip,
      child: SizedBox(
        width: iconBox,
        height: iconBox,
        child: Material(
          color: Colors.transparent,
          shape: CircleBorder(
            side: border
                ? const BorderSide(color: Color(0xFF2C3446))
                : BorderSide.none,
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(child: child),
          ),
        ),
      ),
    );

    Widget team(String name, String logo, Color color, bool left) {
      final fg = _onColor(color);
      final crestSize = band * 0.68;
      // Masada arma beyaz zeminsiz (logo kendi biçimiyle).
      final Widget crest = widget.embedded
          ? TeamCrest(name: name, logoUrl: logo, size: crestSize)
          : Container(
              width: crestSize,
              height: crestSize,
              padding: EdgeInsets.all(crestSize * 0.08),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: ClipOval(
                child: TeamCrest(
                  name: name,
                  logoUrl: logo,
                  size: crestSize * 0.84,
                  circle: true,
                ),
              ),
            );
      final text = Flexible(
        child: Text(
          shortTeamName(name),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: left ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            color: fg,
            fontWeight: FontWeight.w800,
            fontSize: math.max(14.0, band * 0.34),
          ),
        ),
      );
      // Masada klavyeyle olay girilen takım: altında beyaz çizgi (Tab ile
      // değişir).
      final kbActive =
          widget.embedded &&
          widget.editable &&
          _kbSeen &&
          (left ? _m.homeTeamId : _m.awayTeamId) == _kbTeam;
      final teamId = left ? _m.homeTeamId : _m.awayTeamId;
      final onTeam = widget.onTeamTap;
      // Sağdaki takımın adının yanında Maç Detayı simgesi (masada).
      final details = !left && widget.onDetails != null
          ? [
              const SizedBox(width: 4),
              Tooltip(
                message: 'Maç Detayı',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onDetails,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      Icons.open_in_new_rounded,
                      color: fg,
                      size: math.max(16.0, band * 0.32),
                    ),
                  ),
                ),
              ),
            ]
          : const <Widget>[];
      Widget tappable(Widget child) => onTeam == null
          ? child
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTeam(teamId),
                child: child,
              ),
            );
      return ClipPath(
        clipper: _SlantClipper(left: left),
        child: Container(
          decoration: BoxDecoration(
            color: color,
            border: kbActive
                ? const Border(
                    bottom: BorderSide(color: Colors.white, width: 4),
                  )
                : null,
          ),
          padding: EdgeInsets.only(left: left ? 18 : 8, right: left ? 8 : 18),
          child: Row(
            mainAxisAlignment: left
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: left
                ? [
                    Flexible(
                      child: tappable(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [text, const SizedBox(width: 8), crest],
                        ),
                      ),
                    ),
                  ]
                : [
                    Flexible(
                      child: tappable(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [crest, const SizedBox(width: 8), text],
                        ),
                      ),
                    ),
                    ...details,
                  ],
          ),
        ),
      );
    }

    final scoreW = band * 2.7;
    // Tablette: devre skorun üstünde küçük; altta yalnız yanıp sönen kırmızı
    // nokta + dakika. Telefonda (dar bant) eski iki satır.
    final tall = band >= 50;
    final minuteColor = _manualMinute != null
        ? _accent
        : const Color(0xFFF5C518);
    final scoreCol = tall
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _phaseTitle(),
                style: TextStyle(
                  color: const Color(0xFF94A3B8),
                  fontWeight: FontWeight.w800,
                  fontSize: band * 0.17,
                  letterSpacing: 1,
                  height: 1.1,
                ),
              ),
              Text(
                '${_m.homeScore} – ${_m.awayScore}',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: band * 0.46,
                  height: 1.02,
                ),
              ),
              if (live)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PitchLiveDot(size: band * 0.13),
                    const SizedBox(width: 4),
                    Text(
                      _minuteText(),
                      style: TextStyle(
                        color: minuteColor,
                        fontWeight: FontWeight.w800,
                        fontSize: band * 0.21,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${_m.homeScore} – ${_m.awayScore}',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: band * 0.5,
                  height: 1.05,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (live && _tracksMinutes) ...[
                    Icon(
                      Icons.edit_rounded,
                      size: math.max(10.0, band * 0.22),
                      color: minuteColor,
                    ),
                    const SizedBox(width: 3),
                  ],
                  Text(
                    _periodLabel(),
                    style: TextStyle(
                      color: minuteColor,
                      fontWeight: FontWeight.w800,
                      fontSize: math.max(11.0, band * 0.25),
                    ),
                  ),
                ],
              ),
            ],
          );
    // Sağ uç: maç akışı düğmesi ve (masada) yönetim düğmesi alt alta.
    final action = widget.bandAction;
    final stacked = next != null && action != null;
    final btnH = stacked ? (band - 12) / 2 : iconBox;
    final phaseBtn = next == null
        ? null
        : SizedBox(
            height: btnH,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: next.color,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
                minimumSize: Size(0, btnH),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _phaseBusy ? null : () => _runPhase(next.action),
              icon: _phaseBusy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(next.icon, size: stacked ? 14 : 16),
              label: Text(
                next.label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: stacked
                      ? (btnH * 0.5).clamp(11.0, 13.0)
                      : math.max(12.0, band * 0.28),
                ),
              ),
            ),
          );
    final ctlH = stacked ? btnH : math.min(iconBox, 30.0);
    final right = phaseBtn == null && action == null
        ? const SizedBox(width: 8)
        : Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?phaseBtn,
                    if (stacked) const SizedBox(height: 4),
                    if (action != null) action(ctlH),
                  ],
                ),
              ),
            ),
          );
    return Container(
      height: band,
      color: const Color(0xFF0B1120),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: 4),
                if (!widget.embedded)
                  Center(
                    child: roundIcon(
                      tip: 'Tam ekranı kapat',
                      border: false,
                      onTap: () => Navigator.pop(context),
                      child: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  )
                else if (widget.onFullScreen != null)
                  Center(
                    child: roundIcon(
                      tip: 'Tam ekran saha (F)',
                      onTap: widget.onFullScreen,
                      child: const Icon(
                        Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Center(
                  child: roundIcon(
                    tip: 'Maç özeti',
                    onTap: () => widget.onSummary == null
                        ? _showSummary()
                        : widget.onSummary!(context),
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: Color(0xFFF87171),
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Center(child: _nameSizeMenu(iconBox)),
                const SizedBox(width: 6),
                Expanded(
                  child: team(
                    widget.homeName,
                    widget.homeLogo,
                    widget.homeColor,
                    true,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: scoreW,
            child: InkWell(
              onTap: _tracksMinutes && live ? _editMinute : null,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: scoreCol,
                ),
              ),
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: team(
                    widget.awayName,
                    widget.awayLogo,
                    widget.awayColor,
                    false,
                  ),
                ),
                right,
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Yazı boyu (Aa): küçült / büyüt; seçim cihazda kalır.
  Widget _nameSizeMenu(double box) {
    return PopupMenuButton<int>(
      tooltip: 'Yazı boyu',
      color: const Color(0xFF1E2739),
      onSelected: (d) => _setNameLevel(_nameLevel + d),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 1,
          enabled: _nameLevel < _maxLevel,
          child: const Text(
            'A+  Büyüt',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
        PopupMenuItem(
          value: -1,
          enabled: _nameLevel > _minLevel,
          child: const Text(
            'A−  Küçült',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ],
      child: Container(
        width: box,
        height: box,
        alignment: Alignment.center,
        decoration: const ShapeDecoration(
          shape: CircleBorder(side: BorderSide(color: Color(0xFF2C3446))),
        ),
        child: const Text(
          'Aa',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  Widget _benchColumn(
    MatchInsights ins,
    _LiveSide side,
    Color color, {
    double width = 96,
  }) {
    final pickingIn =
        _step == _LiveStep.subIn && _team == side.teamId && _player != null;
    final others = _step != null && !pickingIn;
    final ready = [
      for (final p in side.bench)
        if (_canEnter(ins, p.id)) p,
    ];
    final locked = [
      for (final p in side.bench)
        if (!_canEnter(ins, p.id)) p,
    ];
    return Container(
      width: width,
      margin: widget.embedded
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(6, 0, 6, 6),
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: pickingIn
            ? color.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: pickingIn ? color : Colors.white.withValues(alpha: 0.08),
          width: pickingIn ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'YEDEKLER',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final p in ready)
                  _benchChip(
                    ins,
                    side.teamId,
                    p,
                    color,
                    enabled: !others || _team == side.teamId,
                    highlight: pickingIn,
                  ),
                for (final p in locked)
                  _benchChip(ins, side.teamId, p, color, enabled: false),
                if (side.bench.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      side.noRoster ? 'Esame yok' : 'Yedek yok',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _benchChip(
    MatchInsights ins,
    String teamId,
    _PitchPlayer p,
    Color color, {
    required bool enabled,
    bool highlight = false,
  }) {
    final k = ins.of(p.id);
    final chosen = _player == p.id;
    // Klavye komutunda girecek oyuncu (D 2 15): yeşil çerçeve.
    final kbIn = _cmdMarks[p.id] == 2;
    final light = color.computeLuminance() > 0.5;
    final chip = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      decoration: BoxDecoration(
        color: chosen
            ? color.withValues(alpha: 0.35)
            : kbIn
            ? const Color(0x3322C55E)
            : highlight
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: chosen
              ? color
              : kbIn
              ? const Color(0xFF22C55E)
              : Colors.white.withValues(alpha: 0.10),
          width: kbIn ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Text(
              p.number.isEmpty ? '-' : p.number,
              style: TextStyle(
                color: light ? const Color(0xFF111827) : Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(child: _benchName(p.name)),
          if (k.subbedOut)
            const Icon(
              Icons.arrow_downward_rounded,
              size: 13,
              color: Color(0xFFEF4444),
            )
          else if (_sentOff(k))
            const CardIcon(red: true),
        ],
      ),
    );
    if (!enabled) {
      // Oyundan çıkan (tekrar giriş kapalı) ya da atılan: koyu, seçilemez.
      return Opacity(
        opacity: 0.3,
        child: ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Colors.grey,
            BlendMode.saturation,
          ),
          child: chip,
        ),
      );
    }
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(width: widget.embedded ? 136 : 86, child: chip),
    );
    if (!widget.editable) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _lockedSnack,
        child: chip,
      );
    }
    if (widget.embedded) {
      // Masada (fare / yatay şerit): basılı tutmadan sürüklenir; yatay
      // kaydırma şeridi kaydırır, yukarı çekiş sürüklemedir.
      return Draggable<(String, String)>(
        data: (teamId, p.id),
        affinity: Axis.vertical,
        feedback: feedback,
        childWhenDragging: Opacity(opacity: 0.35, child: chip),
        onDragStarted: () => setState(() {
          _hover = null;
          _cmdClearFields();
          _team = teamId;
          _player = p.id;
          _step = _LiveStep.subOut;
        }),
        onDraggableCanceled: (_, _) {
          if (_step == _LiveStep.subOut) _clear();
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _tapBench(ins, teamId, p),
            child: chip,
          ),
        ),
      );
    }
    return LongPressDraggable<(String, String)>(
      data: (teamId, p.id),
      delay: const Duration(milliseconds: 160),
      feedback: feedback,
      childWhenDragging: Opacity(opacity: 0.35, child: chip),
      onDragStarted: () => setState(() {
        _team = teamId;
        _player = p.id;
        _step = _LiveStep.subOut;
      }),
      onDraggableCanceled: (_, _) {
        if (_step == _LiveStep.subOut) _clear();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _tapBench(ins, teamId, p),
        child: chip,
      ),
    );
  }

  void _tapBench(MatchInsights ins, String teamId, _PitchPlayer p) {
    if (!widget.editable) return _lockedSnack();
    if (_saving) return;
    _cmdClearFields();
    // Sahadaki oyuncu seçiliyken yedeğe dokunma: değişiklik kaydı.
    if (_step == _LiveStep.subIn && _team == teamId && _player != null) {
      final out = _findOnPitch(teamId, _player!);
      if (out != null) {
        _save(
          type: 'substitution',
          teamId: teamId,
          player: out,
          subInId: p.id,
          label: '${_fullName(p.name)} ↔ ${_fullName(out.name)}',
        );
      }
      return;
    }
    if (_step == _LiveStep.subOut && _player == p.id) return _clear();
    // Önce yedek: çıkacak oyuncu sorulur.
    setState(() {
      _team = teamId;
      _player = p.id;
      _step = _LiveStep.subOut;
    });
  }

  _LiveSide? _sideHome;
  _LiveSide? _sideAway;

  _PitchPlayer? _findOnPitch(String teamId, String id) {
    final s = teamId == _m.homeTeamId ? _sideHome : _sideAway;
    for (final l in s?.layout?.lines ?? const <List<_PitchPlayer>>[]) {
      for (final p in l) {
        if (p.id == id) return p;
      }
    }
    return null;
  }

  _PitchPlayer? _findBench(String teamId, String id) {
    final s = teamId == _m.homeTeamId ? _sideHome : _sideAway;
    for (final p in s?.bench ?? const <_PitchPlayer>[]) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _tapPitch(MatchInsights ins, String teamId, _PitchPlayer p) {
    if (!widget.editable) return _lockedSnack();
    if (_saving) return;
    _hover = null;
    _cmdClearFields();
    final step = _step;
    final sel = _player;
    if (step == _LiveStep.assist && sel != null) {
      if (teamId != _team || p.id == sel) return;
      final scorer = _findOnPitch(teamId, sel);
      if (scorer == null) return;
      _save(
        type: 'goal',
        teamId: teamId,
        player: scorer,
        assistId: p.id,
        label:
            'Gol · ${_fullName(scorer.name)} '
            '(asist ${_fullName(p.name)})',
      );
      return;
    }
    if (step == _LiveStep.subOut && sel != null) {
      if (teamId != _team) return;
      final inn = _findBench(teamId, sel);
      if (inn == null) return;
      _save(
        type: 'substitution',
        teamId: teamId,
        player: p,
        subInId: inn.id,
        label: '${_fullName(inn.name)} ↔ ${_fullName(p.name)}',
      );
      return;
    }
    if (sel == p.id) return _clear();
    setState(() {
      _team = teamId;
      _player = p.id;
      _step = _LiveStep.menu;
    });
  }

  /// Esamesi girilmemiş takım: oyuncu yok; kart, asist ve değişiklik
  /// girilemez. Gol oyuncusuz kaydedilir (oyuncu sonradan düzenlenir).
  Widget _noRosterPanel(String teamId, String name, Color color) {
    return Container(
      color: Colors.black.withValues(alpha: 0.45),
      padding: const EdgeInsets.all(12),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${shortTeamName(name)} esamesi girilmedi',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 6),
            const SizedBox(
              width: 260,
              child: Text(
                'Kart ve değişiklik girilemez. Gol oyuncusuz kaydedilir; '
                'esame girilince golü düzenleyip oyuncu eklenebilir.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: _onColor(color),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _saving
                      ? null
                      : !widget.editable
                      ? _lockedSnack
                      : () => _rosterlessGoal(teamId),
                  icon: const Icon(Icons.sports_soccer_rounded, size: 18),
                  label: const Text(
                    'Oyuncusuz Gol',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (widget.onOpenRoster != null) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenRoster!();
                    },
                    child: const Text(
                      'Esame Gir',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rosterlessGoal(String teamId) async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await saveRosterlessGoal(
        context,
        _m,
        teamId: teamId,
        minute: _minute,
      );
      if (!mounted) return;
      _lastTimer?.cancel();
      final name = shortTeamName(
        teamId == _m.homeTeamId ? widget.homeName : widget.awayName,
      );
      setState(() {
        _saving = false;
        _last = id == null ? null : (id: id, label: 'Gol · $name (oyuncusuz)');
      });
      _lastTimer = Timer(const Duration(seconds: 8), () {
        if (mounted) setState(() => _last = null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is PostgrestException ? e.message : 'Kaydedilemedi: $e',
          ),
        ),
      );
    }
  }

  Widget _pitchArea(MatchInsights ins, _LiveSide home, _LiveSide away) {
    _sideHome = home;
    _sideAway = away;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth, h = c.maxHeight;
            // Telefonda dar, tablette büyük oyuncu.
            final scale = (h / 420).clamp(0.72, 1.35);
            // Ad boyu: telefonda (küçültülmüş sahada) görünen boy 10 + kademe
            // punto; tablette saha ile büyür. Oyuncu kutusu ad boyuna göre
            // genişler, uzun ad kutuya sığacak kadar küçülür (komşuya binmez).
            final shown = (10.0 + _nameLevel) * math.max(1.0, scale);
            final nameSize = shown / scale;
            final tokenW = math.max(78.0 * scale, shown * 5.6 / scale);
            final children = <Widget>[
              Positioned.fill(
                child: RotatedBox(
                  quarterTurns: 1,
                  child: CustomPaint(painter: _FullPitchPainter()),
                ),
              ),
            ];
            Offset? menuAt;
            Offset? hoverAt;
            _PitchPlayer? hoverP;
            final cmdMarks = _cmdMarks;
            final hov = _hover;
            // Kaleci formaları: düz, iki takımın renklerinden ayrı.
            final style = _tokenStyle;
            final showCutouts =
                style == PitchTokenStyle.photo && PhotoCutouts.visible(context);
            final cutouts = PhotoCutouts.map.value;
            final keepers = TeamKits.keepers(
              _m.homeTeamId,
              _m.awayTeamId,
              homeColor: widget.homeColor,
              awayColor: widget.awayColor,
            );
            for (final (side, left) in [(home, true), (away, false)]) {
              final layout = side.layout;
              if (layout == null) continue;
              final lines = layout.lines;
              final n = lines.length - 1;
              final color = left ? widget.homeColor : widget.awayColor;
              var flat = 0;
              for (var li = 0; li < lines.length; li++) {
                for (var i = 0; i < lines[li].length; i++) {
                  final p = lines[li][i];
                  final k0 = flat++;
                  final arrPicked =
                      _arrange &&
                      _arrPick?.team == side.teamId &&
                      _arrPick?.k == k0;
                  final o = pitchSlot(
                    li: li,
                    i: i,
                    n: lines[li].length,
                    outfieldLines: n,
                  );
                  // Yarım saha (dikey) → yatay: ev sahibi solda, kalesi
                  // solda; deplasman sağda.
                  // Masada kaleci kaleye daha yakın.
                  final x = li == 0 && widget.embedded
                      ? 0.012
                      : 0.03 + (1 - o.dy) * 0.45;
                  final pos = left
                      ? Offset(x * w, (1 - o.dx) * h)
                      : Offset((1 - x) * w, o.dx * h);
                  final k = ins.of(p.id);
                  final off = _sentOff(k);
                  // Klavye komutu: 1. numara seçili gibi, 2. numara yeşil.
                  final km = cmdMarks[p.id];
                  final chosen =
                      (_player == p.id && _team == side.teamId) || km == 1;
                  if (chosen && _step == _LiveStep.menu) menuAt = pos;
                  if (hov != null &&
                      hov.id == p.id &&
                      hov.team == side.teamId &&
                      !off) {
                    hoverAt = pos;
                    hoverP = p;
                  }
                  final dim = _arrange
                      ? (_arrPick != null && _arrPick!.team != side.teamId)
                      : switch (_step) {
                          null =>
                            off || (_cmd != null && side.teamId != _kbTeam),
                          _LiveStep.menu => !chosen,
                          _LiveStep.assist =>
                            side.teamId != _team || chosen || off,
                          _LiveStep.subOut => side.teamId != _team || off,
                          _LiveStep.subIn => !chosen,
                        };
                  // Masada dekupe, yoksa profil fotoğrafı, o da yoksa forma
                  // numaralı daire.
                  Widget token = _PlayerToken(
                    player: p,
                    color: li == 0
                        ? (left ? keepers.home : keepers.away)
                        : color,
                    marks: k,
                    compact: true,
                    nameSize: nameSize,
                    style: style,
                    teamId: side.teamId,
                    cutoutUrl: showCutouts
                        ? cutouts[(p.photoUrl ?? '').trim()]
                        : null,
                  );
                  if (chosen || km == 2 || hoverP == p) {
                    final ring = km == 2
                        ? const Color(0xFF22C55E)
                        : chosen
                        ? Colors.white
                        : Colors.white54;
                    token = DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ring, width: 2),
                        color: ring.withValues(alpha: 0.12),
                      ),
                      child: token,
                    );
                  }
                  if (arrPicked) {
                    token = DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFFACC15),
                          width: 2.5,
                        ),
                        color: const Color(0x33FACC15),
                      ),
                      child: token,
                    );
                  }
                  token = AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: dim ? 0.32 : 1,
                    child: token,
                  );
                  final target = DragTarget<(String, String)>(
                    onWillAcceptWithDetails: (d) =>
                        widget.editable &&
                        !_arrange &&
                        !off &&
                        d.data.$1 == side.teamId &&
                        _canEnter(ins, d.data.$2),
                    onAcceptWithDetails: (d) {
                      final inn = _findBench(side.teamId, d.data.$2);
                      if (inn == null) return;
                      _save(
                        type: 'substitution',
                        teamId: side.teamId,
                        player: p,
                        subInId: inn.id,
                        label:
                            '${_fullName(inn.name)} ↔ '
                            '${_fullName(p.name)}',
                      );
                    },
                    // Büyütme simgenin (daire / dekupe ayak hizası) ortasına
                    // göre: simge tam oyuncunun yerinde durur. (Kutunun
                    // ortasına göre büyüyünce tablette ad satırı yüzünden
                    // tüm oyuncular ~25 px yukarı kayıyordu.)
                    builder: (context, cand, _) => Transform.scale(
                      scale: cand.isNotEmpty ? scale * 1.15 : scale,
                      alignment: Alignment.topCenter,
                      origin: const Offset(0, _tokenMid),
                      child: token,
                    ),
                  );
                  children.add(
                    Positioned(
                      left: (pos.dx - tokenW / 2).clamp(
                        0.0,
                        math.max(0.0, w - tokenW),
                      ),
                      top: (pos.dy - _tokenMid).clamp(
                        math.max(0.0, _tokenMid * (scale - 1)),
                        math.max(0.0, h - _tokenMid - 46 * scale),
                      ),
                      width: tokenW,
                      child: MouseRegion(
                        cursor: off || !widget.editable
                            ? MouseCursor.defer
                            : SystemMouseCursors.click,
                        onEnter: off
                            ? null
                            : (_) => _hoverEnter(side.teamId, p.id),
                        onExit: off ? null : (_) => _hoverExit(),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _arrange
                              ? () => _arrTap(side, k0)
                              : off
                              ? null
                              : () => _tapPitch(ins, side.teamId, p),
                          // Sağ tık: tüm olaylar (dokunuşla aynı menü).
                          onSecondaryTap: off || _arrange
                              ? null
                              : () => _tapPitch(ins, side.teamId, p),
                          child: target,
                        ),
                      ),
                    ),
                  );
                }
              }
            }
            // Esamesiz takımın yarı sahası: oyuncusuz gol ve esame girişi.
            for (final (side, left) in [(home, true), (away, false)]) {
              if (!side.noRoster) continue;
              children.add(
                Positioned(
                  left: left ? 0 : w / 2,
                  width: w / 2,
                  top: 0,
                  bottom: 0,
                  child: _noRosterPanel(
                    side.teamId,
                    left ? widget.homeName : widget.awayName,
                    left ? widget.homeColor : widget.awayColor,
                  ),
                ),
              );
            }
            if (home.layout == null &&
                away.layout == null &&
                !home.noRoster &&
                !away.noRoster) {
              children.add(
                const Center(
                  child: Text(
                    'İlk 11 girilmemiş.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              );
            }
            final at = menuAt;
            if (at != null && _player != null && _team != null) {
              // Menü dışına dokunmak menüyü kapatır.
              children.add(
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _clear,
                  ),
                ),
              );
              children.add(_menu(at, w, h, scale));
            }
            final hp = hoverP;
            final ha = hoverAt;
            if (hp != null &&
                ha != null &&
                hov != null &&
                _step == null &&
                _cmd == null &&
                !_arrange &&
                widget.editable &&
                !_saving) {
              children.add(_quickBar(ha, w, h, scale, hov.team, hp));
            }
            final hint = _arrange ? null : _hintBar();
            if (_arrange) {
              children.add(
                Positioned(
                  left: 0,
                  right: 0,
                  top: 8,
                  child: Center(
                    child: _lockedPill(
                      _arrPick == null
                          ? 'Yer değiştirmek için oyuncuya dokunun'
                          : 'Şimdi yerine geçeceği oyuncuya dokunun',
                    ),
                  ),
                ),
              );
            } else if (hint != null) {
              children.add(Positioned(left: 8, right: 8, top: 8, child: hint));
            } else if (widget.embedded &&
                !widget.editable &&
                (widget.lockedHint ?? '').isNotEmpty) {
              children.add(
                Positioned(
                  left: 0,
                  right: 0,
                  top: 8,
                  child: Center(child: _lockedPill(widget.lockedHint!)),
                ),
              );
            }
            final last = _last;
            if (last != null) {
              children.add(
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 10,
                  child: _undoBar(last),
                ),
              );
            }
            if (_saving) {
              children.add(
                const Positioned(
                  right: 10,
                  bottom: 10,
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                ),
              );
            }
            return Stack(clipBehavior: Clip.none, children: children);
          },
        ),
      ),
    );
  }

  /// Seçili oyuncunun yanında büyük olay düğmeleri.
  Widget _menu(Offset at, double w, double h, double scale) {
    final teamId = _team!;
    final p = _findOnPitch(teamId, _player!);
    if (p == null) return const SizedBox.shrink();
    const bw = 252.0;
    final buttons = <(String, IconData?, Widget?, Color, VoidCallback)>[
      (
        'GOL',
        Icons.sports_soccer_rounded,
        null,
        _accent,
        () => setState(() => _step = _LiveStep.assist),
      ),
      (
        'SARI',
        null,
        const CardIcon(red: false),
        const Color(0xFFFACC15),
        () => _save(
          type: 'yellow_card',
          teamId: teamId,
          player: p,
          label: 'Sarı kart · ${_fullName(p.name)}',
        ),
      ),
      // Sol sütun gol, değişiklik, olay; sağda kartlar alt alta.
      (
        'DEĞİŞİKLİK',
        Icons.swap_horiz_rounded,
        null,
        const Color(0xFF38BDF8),
        () => setState(() => _step = _LiveStep.subIn),
      ),
      (
        'KIRMIZI',
        null,
        const CardIcon(red: true),
        const Color(0xFFEF4444),
        () => _save(
          type: 'red_card',
          teamId: teamId,
          player: p,
          label: 'Kırmızı kart · ${_fullName(p.name)}',
        ),
      ),
      if (widget.onMoments != null)
        (
          'OLAY',
          Icons.add_circle_outline_rounded,
          null,
          const Color(0xFFA78BFA),
          () async {
            _clear();
            await widget.onMoments!(context, teamId, p.id);
          },
        ),
    ];
    final menuH = 40.0 + (buttons.length / 2).ceil() * 50.0;
    final toRight = at.dx < w / 2;
    final left = toRight
        ? (at.dx + 40 * scale).clamp(6.0, math.max(6.0, w - bw - 6)).toDouble()
        : (at.dx - 40 * scale - bw)
              .clamp(6.0, math.max(6.0, w - bw - 6))
              .toDouble();
    final top = (at.dy - menuH / 2)
        .clamp(6.0, math.max(6.0, h - menuH - 6))
        .toDouble();
    return Positioned(
      left: left,
      top: top,
      width: bw,
      child: Material(
        color: const Color(0xF20F172A),
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                child: Text(
                  '${p.number.isEmpty ? '' : '${p.number} · '}'
                  '${_fullName(p.name)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
              // İki sütun: düğmeler ekrana sığsın (alttaki kesilmesin).
              GridView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisExtent: 46,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                children: [
                  for (final (label, icon, iconW, color, onTap) in buttons)
                    Material(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _saving ? null : onTap,
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 20,
                              child: Center(
                                child:
                                    iconW ?? Icon(icon, size: 20, color: color),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------ fare (masa / web)

  void _hoverEnter(String team, String id) {
    if (!widget.editable) return;
    _hoverOff?.cancel();
    final h = _hover;
    if (h != null && h.id == id && h.team == team && _mouseSeen) return;
    setState(() {
      _hover = (team: team, id: id);
      _mouseSeen = true;
    });
  }

  /// Oyuncudan çıkınca şerit hemen kapanmaz: imleç şeride geçebilsin.
  void _hoverExit() {
    _hoverOff?.cancel();
    _hoverOff = Timer(const Duration(milliseconds: 280), () {
      if (mounted && _hover != null) setState(() => _hover = null);
    });
  }

  /// Üstüne gelinen oyuncunun üstünde tek tıkla olay şeridi.
  Widget _quickBar(
    Offset at,
    double w,
    double h,
    double scale,
    String teamId,
    _PitchPlayer p,
  ) {
    const bw = 4 * 44.0 + 32 + 4 * 4 + 12;
    const bh = 56.0;
    final double left = (at.dx - bw / 2)
        .clamp(4.0, math.max(4.0, w - bw - 4))
        .toDouble();
    var top = at.dy - 30 * scale - bh - 2;
    if (top < 4) top = at.dy + 38 * scale;
    top = top.clamp(4.0, math.max(4.0, h - bh - 4)).toDouble();
    final name = _fullName(p.name);
    Widget b(String tip, Widget icon, Color bg, VoidCallback onTap) => Tooltip(
      message: tip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _saving ? null : onTap,
          child: SizedBox(width: 44, height: 44, child: Center(child: icon)),
        ),
      ),
    );
    void pick(_LiveStep step) => setState(() {
      _hover = null;
      _team = teamId;
      _player = p.id;
      _step = step;
    });
    return Positioned(
      left: left,
      top: top,
      child: MouseRegion(
        onEnter: (_) => _hoverOff?.cancel(),
        onExit: (_) => _hoverExit(),
        child: Material(
          color: const Color(0xF20F172A),
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                b(
                  'Gol · $name (G)',
                  const BallIcon(size: 20),
                  _accent.withValues(alpha: 0.38),
                  () => pick(_LiveStep.assist),
                ),
                const SizedBox(width: 4),
                b(
                  'Sarı kart (S)',
                  const CardIcon(red: false),
                  const Color(0x24FACC15),
                  () {
                    setState(() => _hover = null);
                    _save(
                      type: 'yellow_card',
                      teamId: teamId,
                      player: p,
                      label: 'Sarı kart · $name',
                    );
                  },
                ),
                const SizedBox(width: 4),
                b(
                  'Kırmızı kart (K)',
                  const CardIcon(red: true),
                  const Color(0x24EF4444),
                  () {
                    setState(() => _hover = null);
                    _save(
                      type: 'red_card',
                      teamId: teamId,
                      player: p,
                      label: 'Kırmızı kart · $name',
                    );
                  },
                ),
                const SizedBox(width: 4),
                b(
                  'Değişiklik (D)',
                  const Icon(
                    Icons.swap_horiz_rounded,
                    color: Color(0xFF38BDF8),
                    size: 22,
                  ),
                  const Color(0x2438BDF8),
                  () => pick(_LiveStep.subIn),
                ),
                Tooltip(
                  message: 'Tüm olaylar (sağ tık)',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _saving ? null : () => pick(_LiveStep.menu),
                    child: const SizedBox(
                      width: 32,
                      height: 44,
                      child: Icon(
                        Icons.more_horiz_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Masada olay girilemezken sahanın üstünde küçük açıklama.
  Widget _lockedPill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xE60F172A),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock_outline_rounded, color: Colors.white70, size: 16),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ],
    ),
  );

  // ------------------------------------------------ klavye (masa)

  static const _cmdKeys = {
    'g': 'goal',
    's': 'yellow_card',
    'k': 'red_card',
    'd': 'sub',
    'o': 'moment',
  };
  static const _cmdLabels = {
    'goal': 'Gol',
    'yellow_card': 'Sarı kart',
    'red_card': 'Kırmızı kart',
    'sub': 'Değişiklik',
    'moment': 'Olay',
  };

  static bool _sameNo(String a, String b) {
    final x = int.tryParse(a.trim()), y = int.tryParse(b.trim());
    if (x != null && y != null) return x == y;
    return a.trim().isNotEmpty && a.trim() == b.trim();
  }

  _PitchPlayer? _onPitchByNo(String teamId, String no) {
    final s = teamId == _m.homeTeamId ? _sideHome : _sideAway;
    for (final l in s?.layout?.lines ?? const <List<_PitchPlayer>>[]) {
      for (final p in l) {
        if (_sameNo(p.number, no)) return p;
      }
    }
    return null;
  }

  _PitchPlayer? _benchByNo(String teamId, String no) {
    final s = teamId == _m.homeTeamId ? _sideHome : _sideAway;
    for (final p in s?.bench ?? const <_PitchPlayer>[]) {
      if (_sameNo(p.number, no)) return p;
    }
    return null;
  }

  /// Komuttaki numaraların oyuncuları: 1 = olayın oyuncusu (çıkan), 2 = asist
  /// ya da giren.
  Map<String, int> get _cmdMarks {
    final cmd = _cmd;
    if (cmd == null) return const {};
    final all = [..._cmdNums, if (_cmdBuf.isNotEmpty) _cmdBuf];
    final out = <String, int>{};
    for (var i = 0; i < all.length && i < 2; i++) {
      final p = cmd == 'sub' && i == 1
          ? _benchByNo(_kbTeam, all[i])
          : _onPitchByNo(_kbTeam, all[i]);
      if (p != null) out[p.id] = i == 0 ? 1 : 2;
    }
    return out;
  }

  void _cmdClearFields() {
    _cmd = null;
    _cmdNums.clear();
    _cmdBuf = '';
    _cmdPen = false;
    _cmdError = null;
  }

  void _cmdReset() => setState(_cmdClearFields);

  /// Yazılan numara bitti (boşluk): sıradaki numaraya geçilir.
  void _cmdPush() {
    if (_cmdBuf.isNotEmpty && _cmdNums.length < 2) _cmdNums.add(_cmdBuf);
    _cmdBuf = '';
  }

  bool _onKey(KeyEvent e) {
    if (!mounted || e is KeyUpEvent) return false;
    final key = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed) {
      if (key == LogicalKeyboardKey.keyZ && widget.editable && _last != null) {
        _undo();
        return true;
      }
      return false;
    }
    if (hw.isAltPressed) return false;
    if (e is KeyRepeatEvent && key != LogicalKeyboardKey.backspace) {
      return false;
    }
    final ch = (e.character ?? '').toLowerCase();
    if (!_kbSeen) setState(() => _kbSeen = true);
    if (key == LogicalKeyboardKey.escape) {
      if (_cmd != null) {
        _cmdReset();
        return true;
      }
      if (_step != null) {
        _clear();
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.tab) {
      setState(() {
        _kbTeamId = _kbTeam == _m.homeTeamId ? _m.awayTeamId : _m.homeTeamId;
        _cmdNums.clear();
        _cmdBuf = '';
        _cmdError = null;
      });
      return true;
    }
    if (_cmd == null && ch == 'f' && widget.onFullScreen != null) {
      widget.onFullScreen!();
      return true;
    }
    final action = _cmdKeys[ch];
    if (!widget.editable) {
      if (action != null || ch == 'z') {
        _lockedSnack();
        return true;
      }
      return false;
    }
    if (_cmd == null && ch == 'z') {
      if (_last != null) _undo();
      return true;
    }
    if (action != null && !(action == 'moment' && widget.onMoments == null)) {
      setState(() {
        _hover = null;
        _team = null;
        _player = null;
        _step = null;
        _cmdClearFields();
        _cmd = action;
      });
      return true;
    }
    if (_cmd == null) return false;
    if (ch == 'p' && _cmd == 'goal') {
      setState(() => _cmdPen = !_cmdPen);
      return true;
    }
    if (ch.length == 1 && '0123456789'.contains(ch)) {
      if (_cmdBuf.length < 3) {
        setState(() {
          _cmdBuf += ch;
          _cmdError = null;
        });
      }
      return true;
    }
    if (key == LogicalKeyboardKey.space ||
        ch == '.' ||
        ch == ',' ||
        ch == '+') {
      setState(_cmdPush);
      return true;
    }
    if (key == LogicalKeyboardKey.backspace) {
      setState(() {
        _cmdError = null;
        if (_cmdBuf.isNotEmpty) {
          _cmdBuf = _cmdBuf.substring(0, _cmdBuf.length - 1);
        } else if (_cmdNums.isNotEmpty) {
          _cmdBuf = _cmdNums.removeLast();
        } else {
          _cmdClearFields();
        }
      });
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _cmdRun();
      return true;
    }
    // Komut yazılırken diğer tuşlar başka yere gitmesin.
    return true;
  }

  void _cmdRun() {
    setState(_cmdPush);
    final cmd = _cmd;
    if (cmd == null || _saving) return;
    final team = _kbTeam;
    final nums = List<String>.of(_cmdNums);
    final teamName = shortTeamName(
      team == _m.homeTeamId ? widget.homeName : widget.awayName,
    );
    final first = nums.isEmpty ? null : _onPitchByNo(team, nums.first);
    String? err;
    if (nums.isEmpty) {
      err = 'Forma numarasını yazın.';
    } else if (first == null) {
      err = '${nums.first} numara sahada yok ($teamName).';
    } else {
      final name = _fullName(first.name);
      switch (cmd) {
        case 'goal':
          _PitchPlayer? a;
          if (nums.length > 1 && !_cmdPen) {
            a = _onPitchByNo(team, nums[1]);
            if (a == null || a.id == first.id) {
              err = '${nums[1]} numara asist olamaz.';
              break;
            }
          }
          _save(
            type: 'goal',
            teamId: team,
            player: first,
            assistId: a?.id,
            pen: _cmdPen,
            label: _cmdPen
                ? 'Penaltı golü · $name'
                : a == null
                ? 'Gol · $name'
                : 'Gol · $name (asist ${_fullName(a.name)})',
          );
        case 'yellow_card':
        case 'red_card':
          _save(
            type: cmd,
            teamId: team,
            player: first,
            label: '${cmd == 'red_card' ? 'Kırmızı' : 'Sarı'} kart · $name',
          );
        case 'sub':
          final inn = nums.length > 1 ? _benchByNo(team, nums[1]) : null;
          final ins = _lastIns;
          if (inn == null) {
            err = nums.length > 1
                ? '${nums[1]} numara yedeklerde yok.'
                : 'Boşluk bırakıp girecek yedeğin numarasını yazın.';
            break;
          }
          if (ins != null && !_canEnter(ins, inn.id)) {
            err = '${_fullName(inn.name)} oyuna giremez.';
            break;
          }
          _save(
            type: 'substitution',
            teamId: team,
            player: first,
            subInId: inn.id,
            label: '${_fullName(inn.name)} ↔ $name',
          );
        case 'moment':
          final run = widget.onMoments;
          if (run != null) run(context, team, first.id);
      }
    }
    if (err != null) {
      setState(() => _cmdError = err);
    } else {
      _cmdReset();
    }
  }

  /// Masada sahanın altında: kısayollar ya da yazılan komutun önizlemesi.
  Widget _commandBar(MatchInsights ins) {
    if (!widget.editable) return const SizedBox.shrink();
    Widget cap(String t) => Container(
      constraints: const BoxConstraints(minWidth: 26),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFE8EDF5),
        borderRadius: BorderRadius.circular(7),
        boxShadow: const [
          BoxShadow(color: Color(0xFF8A96AB), offset: Offset(0, 2)),
        ],
      ),
      child: Text(
        t,
        style: const TextStyle(
          color: Color(0xFF0B1322),
          fontWeight: FontWeight.w900,
          fontSize: 12.5,
        ),
      ),
    );
    const muted = TextStyle(
      color: Color(0xFFA7B3C6),
      fontWeight: FontWeight.w600,
      fontSize: 12.5,
    );
    const strong = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w800,
      fontSize: 13.5,
    );
    Widget hint(String k, String label) => Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          cap(k),
          const SizedBox(width: 5),
          Text(label, style: muted.copyWith(color: const Color(0xFFC0C7D1))),
        ],
      ),
    );
    final teamName = shortTeamName(
      _kbTeam == _m.homeTeamId ? widget.homeName : widget.awayName,
    );
    final cmd = _cmd;
    Widget content;
    if (cmd == null) {
      content = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Icon(
              Icons.keyboard_rounded,
              color: Color(0xFFA9C1F0),
              size: 20,
            ),
            const SizedBox(width: 10),
            hint('G', 'Gol'),
            hint('S', 'Sarı'),
            hint('K', 'Kırmızı'),
            hint('D', 'Değişiklik'),
            if (widget.onMoments != null) hint('O', 'Olay'),
            hint('Tab', 'Takım: $teamName'),
            hint('Z', 'Geri al'),
            if (widget.onFullScreen != null) hint('F', 'Tam ekran'),
            const Text(
              'Önce olay harfi, sonra forma no · numaralar arasında boşluk',
              style: muted,
            ),
          ],
        ),
      );
    } else {
      final all = [..._cmdNums, if (_cmdBuf.isNotEmpty) _cmdBuf];
      final parts = <Widget>[
        cap(
          _cmdKeys.entries.firstWhere((e) => e.value == cmd).key.toUpperCase(),
        ),
        const SizedBox(width: 7),
        Text(
          '${_cmdLabels[cmd]}${_cmdPen ? ' (penaltı)' : ''} · $teamName',
          style: strong,
        ),
      ];
      for (var i = 0; i < all.length; i++) {
        final no = all[i];
        final sub = cmd == 'sub';
        final p = sub && i == 1
            ? _benchByNo(_kbTeam, no)
            : _onPitchByNo(_kbTeam, no);
        parts.addAll([
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('›', style: muted),
          ),
          cap(no),
          const SizedBox(width: 6),
          if (sub)
            Icon(
              i == 0
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              size: 15,
              color: i == 0 ? const Color(0xFFF87171) : const Color(0xFF4ADE80),
            ),
          Text(
            p == null ? 'bulunamadı' : _fullName(p.name),
            style: p == null
                ? strong.copyWith(color: const Color(0xFFF87171))
                : strong,
          ),
        ]);
      }
      final need = switch (cmd) {
        'goal' when all.isEmpty => 'golü atanın numarası',
        'goal' when all.length == 1 && !_cmdPen =>
          'boşluk + asist numarası ya da Enter · P penaltı',
        'sub' when all.isEmpty => 'çıkanın numarası',
        'sub' when all.length == 1 => 'boşluk + girenin numarası',
        _ when all.isEmpty => 'oyuncunun numarası',
        _ => null,
      };
      content = Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...parts,
                  if (need != null) ...[
                    const SizedBox(width: 10),
                    Text(need, style: muted),
                  ],
                ],
              ),
            ),
          ),
          if (_cmdError != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                _cmdError!,
                style: strong.copyWith(
                  color: const Color(0xFFF87171),
                  fontSize: 12.5,
                ),
              ),
            ),
          hint('Enter', 'Kaydet'),
          hint('Esc', 'Vazgeç'),
        ],
      );
    }
    return Container(
      height: 46,
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1322),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cmd != null ? _accent : Colors.white.withValues(alpha: 0.08),
          width: cmd != null ? 1.5 : 1,
        ),
      ),
      child: content,
    );
  }

  /// Gol / değişiklik adımında üstte yönerge ve kısayollar.
  Widget? _hintBar() {
    final step = _step;
    final teamId = _team;
    final sel = _player;
    if (step == null || step == _LiveStep.menu || teamId == null) return null;
    if (sel == null) return null;
    final p = step == _LiveStep.subOut
        ? _findBench(teamId, sel)
        : _findOnPitch(teamId, sel);
    if (p == null) return null;
    final name = _fullName(p.name);
    final text = switch (step) {
      _LiveStep.assist => 'Gol $name · asisti yapana dokunun',
      _LiveStep.subIn => '$name çıkıyor · girecek yedeğe dokunun',
      _LiveStep.subOut => '$name giriyor · çıkacak oyuncuya dokunun',
      _LiveStep.menu => '',
    };
    Widget btn(String label, VoidCallback onTap, {bool primary = false}) =>
        Padding(
          padding: const EdgeInsets.only(left: 6),
          child: SizedBox(
            height: 34,
            child: FilledButton(
              onPressed: _saving ? null : onTap,
              style: FilledButton.styleFrom(
                backgroundColor: primary
                    ? _accent
                    : Colors.white.withValues(alpha: 0.12),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
              child: Text(label),
            ),
          ),
        );
    return Material(
      color: const Color(0xF20F172A),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (step == _LiveStep.assist) ...[
              btn(
                'Asistsiz',
                () => _save(
                  type: 'goal',
                  teamId: teamId,
                  player: p,
                  label: 'Gol · $name',
                ),
                primary: true,
              ),
              btn(
                'Penaltı',
                () => _save(
                  type: 'goal',
                  teamId: teamId,
                  player: p,
                  pen: true,
                  label: 'Penaltı golü · $name',
                ),
              ),
              btn(
                'Kendi kalesine',
                () => _save(
                  type: 'goal',
                  teamId: teamId,
                  player: p,
                  own: true,
                  label: 'Kendi kalesine · $name',
                ),
              ),
            ],
            btn('İptal', _clear),
          ],
        ),
      ),
    );
  }

  /// Maç özeti: olaylar dakika sırasıyla; ev sahibi solda, deplasman sağda.
  void _showSummary() {
    String icon(Map<String, dynamic> e) => switch ('${e['event_type']}') {
      'goal' => e['is_own_goal'] == true ? '🔄' : '⚽',
      'penalty_missed' => '✖️',
      'yellow_card' => '🟨',
      'red_card' => '🟥',
      'substitution' => '🔁',
      'man_of_the_match' => '⭐',
      _ => '•',
    };
    String text(Map<String, dynamic> e) {
      final p = _fullName('${e['player_name'] ?? ''}');
      switch ('${e['event_type']}') {
        case 'goal':
          final a = '${e['assist_player_name'] ?? ''}'.trim();
          final tag = e['is_own_goal'] == true
              ? ' (k.k.)'
              : e['is_penalty'] == true
              ? ' (p)'
              : '';
          return a.isEmpty ? '$p$tag' : '$p$tag · ${_fullName(a)}';
        case 'substitution':
          return '${_fullName('${e['sub_in_player_name'] ?? ''}')}'
              ' ↔ $p';
        default:
          return p;
      }
    }

    final rows = [
      for (final e in _eventRows)
        if (const {
          'goal',
          'penalty_missed',
          'yellow_card',
          'red_card',
          'substitution',
          'man_of_the_match',
        }.contains('${e['event_type']}'))
          e,
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF111A2E),
        insetPadding: const EdgeInsets.symmetric(horizontal: 60, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${shortTeamName(widget.homeName)}  '
                        '${_m.homeScore} - ${_m.awayScore}  '
                        '${shortTeamName(widget.awayName)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Kapat',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 8),
                Flexible(
                  child: rows.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Henüz olay yok.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white54),
                          ),
                        )
                      : ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.only(right: 8),
                          children: [
                            for (final e in rows)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 44,
                                      child: Text(
                                        e['minute'] == null
                                            ? ''
                                            : "${e['minute']}"
                                                  "${e['added_minute'] == null ? '' : '+${e['added_minute']}'}'",
                                        style: const TextStyle(
                                          color: _midText,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: '${e['team_id']}' == _m.homeTeamId
                                          ? Text(
                                              '${icon(e)}  ${text(e)}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    Expanded(
                                      child: '${e['team_id']}' == _m.awayTeamId
                                          ? Text(
                                              '${text(e)}  ${icon(e)}',
                                              textAlign: TextAlign.right,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _undoBar(({String id, String label}) last) => Center(
    child: Material(
      color: const Color(0xFF1E293B),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded, color: _accent, size: 18),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                last.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: _undo,
              child: const Text(
                'GERİ AL',
                style: TextStyle(
                  color: Color(0xFFFBBF24),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Bir takımın canlı dizilişi ve kenardakileri.
class _LiveSide {
  const _LiveSide({
    required this.teamId,
    required this.layout,
    required this.bench,
    this.noRoster = false,
  });

  final String teamId;
  final _Layout? layout;
  final List<_PitchPlayer> bench;

  /// Esamesi girilmemiş: yalnız oyuncusuz gol.
  final bool noRoster;
}

/// Tam ekranda yer yeterli: oyuncu adları kısaltılmadan yazılır.
String _fullName(String n) => n.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Takım bloğunun dış ucu eğik: ev sahibinde sol, deplasmanda sağ.
class _SlantClipper extends CustomClipper<Path> {
  const _SlantClipper({required this.left});
  final bool left;

  @override
  Path getClip(Size size) {
    const d = 12.0;
    return left
        ? (Path()
            ..moveTo(d, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height)
            ..close())
        : (Path()
            ..moveTo(0, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width - d, size.height)
            ..lineTo(0, size.height)
            ..close());
  }

  @override
  bool shouldReclip(_SlantClipper old) => old.left != left;
}

/// Skor altında canlı dakikanın yanında yanıp sönen kırmızı nokta.
class _PitchLiveDot extends StatefulWidget {
  const _PitchLiveDot({required this.size});

  final double size;

  @override
  State<_PitchLiveDot> createState() => _PitchLiveDotState();
}

class _PitchLiveDotState extends State<_PitchLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: 0.2, end: 1).animate(_c),
    child: Container(
      width: widget.size,
      height: widget.size,
      decoration: const BoxDecoration(
        color: Color(0xFFEF4444),
        shape: BoxShape.circle,
      ),
    ),
  );
}

/// Canlı saha (masa + tam ekran) gösterimi: Forma / Yuvarlak / Dekupe;
/// cihazda saklanır, iki görünüm aynı seçimi kullanır. Diziliş sekmesi ve
/// afişin tercihinden ayrı.
class _LivePitchStyle {
  _LivePitchStyle._();

  static const _key = 'live_pitch_token_style';
  static final notifier = ValueNotifier<PitchTokenStyle?>(null);
  static bool _loaded = false;

  static void load() {
    if (_loaded) return;
    _loaded = true;
    SharedPreferences.getInstance()
        .then((p) {
          final v = p.getString(_key);
          final saved = PitchTokenStyle.values
              .where((e) => e.name == v)
              .firstOrNull;
          if (saved != null) notifier.value = saved;
        })
        .catchError((_) {});
  }

  static void set(PitchTokenStyle v) {
    notifier.value = v;
    SharedPreferences.getInstance()
        .then((p) => p.setString(_key, v.name))
        .catchError((_) => true);
  }
}
