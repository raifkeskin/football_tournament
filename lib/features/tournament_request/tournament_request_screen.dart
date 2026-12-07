import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_constants.dart';
import '../../core/constants/turkey_districts.dart';
import '../../core/widgets/app_date_picker.dart';
import '../../core/services/error_reporter.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/services/app_session.dart';
import '../auth/widgets/phone_input.dart';
import '../billing/iap_gate.dart';
import '../billing/iap_service.dart';
import '../billing/payment_widgets.dart';
import '../packages/package_models.dart';
import 'offer_editor.dart' show formatTl;
import 'tournament_request.dart';

// "Turnuvanı Kur": tanıtım + talep formu. Uygulamada fiyat ve ödeme bilgisi
// yok (mağaza kuralı); teklif telefon / WhatsApp ile iletilir.

// 'master' anahtarı eski taleplerle uyum için korunur; adı Veteran.
const _kinds = <(String, String)>[
  ('master', 'Veteran'),
  ('halisaha', 'Halı saha'),
  ('okul', 'Okul'),
  ('sirket', 'Şirket'),
  ('dernek', 'Dernek'),
  ('diger', 'Diğer'),
];

/// Pakete zaten dahil olanlar (seçilmez, bilgi).
const _included = <(IconData, String)>[
  (
    Icons.upload_file_rounded,
    'Kurulum: takım ve oyuncu listelerini biz gireriz',
  ),
  (Icons.casino_outlined, 'Canlı kura'),
  (Icons.photo_camera_outlined, 'Instagram maç günü ve skor görselleri'),
];

/// Ayrı teklif istenebilen ek hizmetler: anahtar, ikon, ad, açıklama.
const _services = <(String, IconData, String, String)>[
  (
    'live',
    Icons.videocam_outlined,
    'Maç canlı yayını',
    'Kameraman + YouTube / Instagram yayını',
  ),
  (
    'photo',
    Icons.camera_alt_outlined,
    'Maç fotoğrafçısı',
    'Maç fotoğrafları uygulamaya yüklenir',
  ),
];

/// Tahmini maç sayısı (lig + eleme).
class MatchEstimate {
  const MatchEstimate(this.league, this.knockout);

  final int league;
  final int knockout;

  int get total => league + knockout;
}

/// Lig: gruplar tek / çift devre. Eleme: [koTeams] takımla tek maç ya da
/// rövanşlı (final tek maç); üçüncülük maçı isteğe bağlı.
MatchEstimate estimateMatches({
  required int teams,
  required int groups,
  required bool doubleRound,
  required int koTeams,
  required bool koDouble,
  required bool thirdPlace,
}) {
  final g = groups.clamp(1, teams);
  var league = 0;
  for (var i = 0; i < g; i++) {
    final size = teams ~/ g + (i < teams % g ? 1 : 0);
    league += size * (size - 1) ~/ 2;
  }
  if (doubleRound) league *= 2;
  var ko = 0;
  if (koTeams >= 2) {
    ko = koDouble ? (koTeams - 2) * 2 + 1 : koTeams - 1;
    if (thirdPlace && koTeams >= 4) ko += 1;
  }
  return MatchEstimate(league, ko);
}

class TournamentRequestIntroScreen extends StatelessWidget {
  const TournamentRequestIntroScreen({super.key, this.bandBack = true});

  final bool bandBack;

  static const _features = <(IconData, String, String)>[
    (
      Icons.account_tree_outlined,
      'Fikstür ve Kura',
      'Lig, sezon, grup, playoff ve takımlar; tek ya da çift devre',
    ),
    (
      Icons.bolt_rounded,
      'Canlı Skor',
      'Anlık maç detayı: gol, asist, kart ve canlı yayın takibi',
    ),
    (
      Icons.leaderboard_outlined,
      'Puan Durumu ve İstatistik',
      'Maç sırasında canlı puan durumu; gol krallığı, asist ve kart '
          'listeleri anında güncellenir',
    ),
    (
      Icons.badge_outlined,
      'Takım ve Oyuncu Profilleri',
      'Kadro ve forma numaraları; oyuncu bilgileri, geçmişi ve '
          'istatistikleri',
    ),
    (
      Icons.fact_check_outlined,
      'Esame ve Kart Cezaları',
      'Maç kadrosu telefondan girilir; cezalı oyuncu esamede işaretli',
    ),
    (
      Icons.document_scanner_outlined,
      'Kâğıttan Esame',
      'Kadroyu tek tek eklemeye uğraşma, esamenin fotoğrafını çek; kadro '
          'otomatik maç detayına eklensin',
    ),
    (
      Icons.live_tv_rounded,
      'Canlı Yayın',
      'Maçın canlı yayını uygulamadan izlenir; maç bitiminde gol '
          'kesitleri kısa sürede maç detayına eklenir',
    ),
    (
      Icons.notifications_active_outlined,
      'Bildirimler ve Haberler',
      'Maç saati, gol ve sonuç bildirimleri; maç günü ve sonuç haberleri',
    ),
    (
      Icons.campaign_outlined,
      'Sponsor Alanı ve Paylaşım Görselleri',
      'Sponsor şeridi, maç afişleri ve skor kartları',
    ),
    (
      Icons.groups_outlined,
      'Roller ve Yetkiler',
      'Turnuva, bölge ve takım sorumluları kendi işini kendisi yapar',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Turnuvanı Kur',
      bandBack: bandBack,
      bottomBar: AdminPrimaryButton(
        label: 'TALEP OLUŞTUR',
        icon: Icons.arrow_forward_rounded,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: 'TournamentRequestFormScreen'),
            builder: (_) => TournamentRequestFormScreen(bandBack: bandBack),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          const Icon(Icons.emoji_events_rounded, size: 44, color: kRequestGold),
          const SizedBox(height: 10),
          const Text(
            'Turnuvan artık çok profesyonel',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Canlı skor, puan durumu, oyuncu profilleri ve maç '
            'bildirimleriyle turnuvan bir lig gibi yönetilsin, herkes anında '
            'takip etsin.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 14),
          const Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(Icons.handshake_outlined, 'Kurulumu birlikte yapıyoruz'),
              _Pill(Icons.schedule_rounded, '24 saat içinde dönüş'),
            ],
          ),
          const SizedBox(height: 20),
          AdminFormSection(
            title: 'Turnuvanda neler var?',
            child: AdminFieldGroup(
              children: [
                for (final f in _features)
                  AdminFieldRow(
                    icon: f.$1,
                    label: f.$2,
                    child: Text(
                      f.$3,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const AdminFormSection(
            title: 'Nasıl işliyor?',
            child: AdminFieldGroup(
              children: [
                AdminFieldRow(
                  icon: Icons.edit_note_rounded,
                  label: '1 · Talep',
                  child: _RowText('Turnuvanı birkaç soruda anlat (~2 dk).'),
                ),
                AdminFieldRow(
                  icon: Icons.phone_in_talk_outlined,
                  label: '2 · Görüşme',
                  child: _RowText(
                    'Telefon ya da WhatsApp ile dönüp turnuvanın kurulumunu '
                    'birlikte planlarız.',
                  ),
                ),
                AdminFieldRow(
                  icon: Icons.rocket_launch_outlined,
                  label: '3 · Yayın',
                  child: _RowText(
                    'Turnuvanı kurarız; kurucu başkan olarak sen yönetirsin.',
                  ),
                ),
              ],
            ),
          ),
          const _Footnote([
            'Destek taleplerine çok hızlı dönüş sağlanır.',
            'Kurulumdan ilk maç gününe kadar adım adım yanındayız.',
            'Takım ve oyuncu listelerini istersen biz gireriz.',
          ]),
        ],
      ),
    );
  }
}

/// Sayfa sonundaki küçük notlar.
class _Footnote extends StatelessWidget {
  const _Footnote(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.check_circle_outline_rounded,
                    size: 14,
                    color: kAdminAccent,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: kAdminAccent),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _RowText extends StatelessWidget {
  const _RowText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// Seçenek düğmeleri (tek seçim).
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final o in options)
        _Chip(
          label: o.$2,
          selected: o.$1 == value,
          onTap: () => onChanged(o.$1),
        ),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? kAdminAccent.withValues(alpha: 0.18)
        : Colors.white.withValues(alpha: 0.05),
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? kAdminAccent
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
    ),
  );
}

class TournamentRequestFormScreen extends StatefulWidget {
  const TournamentRequestFormScreen({super.key, this.bandBack = true});

  final bool bandBack;

  @override
  State<TournamentRequestFormScreen> createState() =>
      _TournamentRequestFormScreenState();
}

class _TournamentRequestFormScreenState
    extends State<TournamentRequestFormScreen> {
  /// Fiyat açıksa (tournament_pricing): Paket + Teklif adımları ve uygulama
  /// içi ödeme; kapalıysa bugünkü talep formu.
  List<String> get _steps => _priced
      ? const ['Turnuva', 'Format', 'Paket', 'Ek hizmet', 'Teklif']
      : const ['Turnuva', 'Format', 'Ek hizmet', 'İletişim'];
  String get _stepName => _steps[_step];

  Map<String, dynamic>? _pricing;
  String? _packageId;

  /// Gönderilen talebin kodu (ödeme yeniden denenirse tekrar gönderilmez).
  String? _code;
  String? _payResult;
  StreamSubscription<IapEvent>? _iapSub;

  /// Kendin Oluştur kartının kimliği (paket değil, kalem seçimi).
  static const _customId = '_custom';

  /// Kendin Oluştur'da seçilen kalemler.
  final Set<String> _customFeatures = {};

  /// Hazır paketler (Paket Merkezi'nden, sürümsüz).
  List<Map<String, dynamic>> get _packages => [
    for (final p in (_pricing?['packages'] as List? ?? const []))
      if (p is Map) Map<String, dynamic>.from(p),
  ];

  /// Kendin Oluştur açıksa ayarı; değilse null.
  CustomPackageCfg? get _customCfg {
    final c = _pricing?['custom'];
    return c is Map && c['enabled'] == true
        ? CustomPackageCfg.fromMap(c)
        : null;
  }

  List<Map<String, dynamic>> get _customItems => [
    for (final i
        in ((_pricing?['custom'] as Map?)?['items'] as List? ?? const []))
      if (i is Map) Map<String, dynamic>.from(i),
  ];

  /// Kendin Oluştur fiyatı (sunucudaki custom_package_fee ile aynı kural).
  ({double raw, double discount, double fee})? get _customFee {
    final cfg = _customCfg;
    if (cfg == null) return null;
    return cfg.feeFor([
      for (final i in _customItems)
        if (_customFeatures.contains(i['key']) && i['soon'] != true)
          (i['price'] as num?)?.toDouble() ?? 0,
    ]);
  }

  Map<String, dynamic>? get _customPkg {
    final f = _customFee;
    if (f == null) return null;
    final chosen = [
      for (final i in _customItems)
        if (_customFeatures.contains(i['key']) && i['soon'] != true) i,
    ];
    return {
      'id': _customId,
      'name': 'Kendin Oluştur',
      'fee': f.fee,
      'features': [for (final i in chosen) i['key']],
      'items': chosen,
    };
  }

  /// Seçilebilen kartlar: hazır paketler + Kendin Oluştur.
  List<Map<String, dynamic>> get _cards => [..._packages, ?_customPkg];

  bool get _priced =>
      _pricing?['enabled'] == true && _cards.isNotEmpty && !_infoOnly;
  double get _discountPct =>
      (_pricing?['discount_pct'] as num?)?.toDouble() ?? 0;
  Map<String, dynamic>? get _pkg {
    for (final p in _cards) {
      if (p['id'] == _packageId) return p;
    }
    return null;
  }

  double _listFee(Map p) => (p['fee'] as num?)?.toDouble() ?? 0;
  double _feeOf(Map p) =>
      (_listFee(p) * (100 - _discountPct) / 100).roundToDouble();
  double get _total => _pkg == null ? 0 : _feeOf(_pkg!) * _est;
  PartPlan? get _plan => IapService.planFor(
    _total,
    max: (_pricing?['part_max'] as num?)?.toInt() ?? 11000,
    fineMax: (_pricing?['part_fine_max'] as num?)?.toInt() ?? 10000,
    coarse: (_pricing?['part_coarse_step'] as num?)?.toInt() ?? 500,
  );
  bool get _loggedIn => Supabase.instance.client.auth.currentUser != null;
  bool get _canPay => _priced && IapGate.supported && _loggedIn;

  int _step = 0;
  bool _busy = false;
  String? _error;

  bool _infoOnly = false;
  final _name = TextEditingController();
  String? _province;
  final _district = TextEditingController();
  final _start = TextEditingController();
  String? _kind;
  String? _live;

  int _teams = 8;
  int _groups = 1;
  bool _double = false;
  bool _knockout = false;
  int _koTeams = 4;
  int _koPerGroup = 2;
  bool _koDouble = false;
  bool _thirdPlace = false;
  String _format = '7+1';

  /// Ek hizmet → kapsam ('all' | 'knockout' | 'talk'); yoksa istenmedi.
  final Map<String, String> _servicesOn = {};

  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _org = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _iapSub = IapService.instance.events.listen(_onIap);
    _loadPricing();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppSession.of(context).value;
    IapService.instance.ensureStarted(s);
    // Girişli kullanıcı: ad ve telefon hesaptan.
    if (_contact.text.isEmpty && (s.displayName ?? '').isNotEmpty) {
      _contact.text = s.displayName!;
    }
    if (_phone.text.isEmpty && s.phone.length >= 10) {
      _phone.text = PhoneMaskFormatter.formatFromRaw(
        s.phone.substring(s.phone.length - 10),
      );
    }
  }

  Future<void> _loadPricing() async {
    try {
      final r = await Supabase.instance.client.rpc('tournament_pricing');
      if (!mounted || r is! Map) return;
      setState(() {
        _pricing = Map<String, dynamic>.from(r);
        final pk = _packages;
        if (_packageId == null && pk.isNotEmpty) {
          // Varsayılan: Önerilen rozetli paket; yoksa ortadaki.
          final badge = pk
              .where((p) => '${p['badge'] ?? ''}'.isNotEmpty)
              .firstOrNull;
          _packageId = (badge ?? pk[pk.length ~/ 2])['id'] as String?;
        } else if (_packageId == null && _customCfg != null) {
          _packageId = _customId;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _iapSub?.cancel();
    for (final c in [_name, _district, _start, _contact, _phone, _org, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Grup sayısına göre en küçük grubun takım sayısı.
  int get _minGroupSize => _teams ~/ _groups;

  /// Gruplu turnuvada "her gruptan" seçenekleri (1 / 2 / 4).
  List<int> get _perGroupOptions => [
    for (final p in const [1, 2, 4])
      if (p < _minGroupSize && _groups * p >= 2) p,
  ];

  /// Tek ligde elemeye kalan takım seçenekleri.
  List<int> get _koTeamOptions => [
    for (final n in const [2, 4, 8, 16])
      if (n < _teams) n,
  ];

  /// Elemeye kalan toplam takım (eleme yoksa 0).
  int get _koTotal {
    if (!_knockout) return 0;
    if (_groups > 1) {
      final opts = _perGroupOptions;
      final p = opts.contains(_koPerGroup)
          ? _koPerGroup
          : (opts.isEmpty ? 1 : opts.last);
      return _groups * p;
    }
    return _koTeamOptions.contains(_koTeams) ? _koTeams : 2;
  }

  MatchEstimate get _estimate => estimateMatches(
    teams: _teams,
    groups: _groups,
    doubleRound: _double,
    koTeams: _koTotal,
    koDouble: _koDouble,
    thirdPlace: _thirdPlace,
  );

  int get _est => _estimate.total;

  String? _validateStep() {
    if (_stepName == 'Turnuva' && _kind == null) return 'Turnuva türünü seçin.';
    if (_stepName == 'Paket' && _pkg == null) return 'Paket seçin.';
    if (_stepName == 'İletişim' || _stepName == 'Teklif') {
      if (_contact.text.trim().length < 3) return 'Ad soyad gerekli.';
      final raw = normalizePhoneToRaw10(_phone.text);
      if (!RegExp(r'^5\d{9}$').hasMatch(raw)) {
        return 'Geçerli bir cep telefonu girin.';
      }
    }
    return null;
  }

  void _next() {
    final e = _validateStep();
    setState(() => _error = e);
    if (e != null) return;
    if (_step < _steps.length - 1) {
      setState(() => _step++);
    } else if (_canPay) {
      _pay();
    } else {
      _submit();
    }
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {
        _step--;
        _error = null;
      });
    }
  }

  /// Talebi kaydeder, kodu döner (LM-0012).
  Future<String> _send() async {
    final code = await Supabase.instance.client.rpc(
      'submit_tournament_request',
      params: {
        'p_info_only': _infoOnly,
        'p_name': _infoOnly ? null : _name.text,
        'p_city': _infoOnly ? null : _province,
        'p_start_hint': _infoOnly ? null : _start.text,
        'p_kind': _kind,
        'p_team_count': _teams,
        'p_group_count': _groups,
        'p_double_round': _double,
        'p_knockout': _knockout,
        'p_players_format': _format,
        'p_est_matches': _est,
        'p_extras': const <String>[],
        'p_contact_name': _contact.text,
        'p_phone': normalizePhoneToRaw10(_phone.text),
        'p_organization': _org.text,
        'p_note': _note.text,
        'p_platform': ErrorReporter.platform,
        'p_app_version': ErrorReporter.version,
        'p_district': _infoOnly ? null : _district.text,
        'p_live_stream': _infoOnly ? null : _live,
        'p_ko_teams': _knockout ? _koTotal : null,
        'p_ko_per_group': _knockout && _groups > 1 ? _koTotal ~/ _groups : null,
        'p_ko_double': _knockout && _koTotal > 2 ? _koDouble : null,
        'p_third_place': _knockout && _koTotal >= 4 ? _thirdPlace : null,
        'p_services': _servicesOn.isEmpty ? null : _servicesOn,
      },
    );
    return '$code';
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = _code ?? await _send();
      _code = code;
      if (!mounted) return;
      await showAdminInfoDialog(
        context: context,
        icon: Icons.check_circle_rounded,
        iconColor: kAdminAccent,
        title: 'Talebin alındı',
        message:
            'Talep kodun: $code\n24 saat içinde telefon ya da WhatsApp '
            'ile sana dönüş yapacağız.',
      );
      if (!mounted) return;
      // Tanıtım ve form kapanır.
      Navigator.of(context)
        ..pop()
        ..maybePop();
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Gönderilemedi, bağlantını kontrol et.';
        });
      }
    }
  }

  /// Uygulama içi ödeme: talep kaydı → teklif (sunucu hesaplar) → mağaza
  /// (parça × adet, tek onay). Tutar tamamlanınca turnuva kendiliğinden kurulur.
  Future<void> _pay() async {
    setState(() {
      _busy = true;
      _error = null;
      _payResult = null;
    });
    try {
      _code ??= await _send();
      final res = await Supabase.instance.client.rpc(
        'tournament_request_checkout',
        params: _packageId == _customId
            ? {
                'p_code': _code,
                'p_package_id': null,
                'p_features': _pkg?['features'] ?? const [],
              }
            : {'p_code': _code, 'p_package_id': _packageId},
      );
      final m = Map<String, dynamic>.from(res as Map);
      if (m['converted'] == true) {
        await _done();
        return;
      }
      final plan = PartPlan.fromMap(m['parts']);
      if (plan == null) {
        throw const PostgrestException(message: 'Ödeme planı hazırlanamadı.');
      }
      final err = await IapService.instance.buyParts(
        plan,
        requestId: '${m['request_id']}',
      );
      if (err != null && mounted) {
        setState(() {
          _busy = false;
          _error = err;
          _payResult = err;
        });
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
          _payResult = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Ödeme başlatılamadı, bağlantını kontrol et.';
          _payResult = 'Ödeme başlatılamadı';
        });
      }
    }
  }

  void _onIap(IapEvent e) {
    if (!mounted || _code == null) return;
    switch (e.kind) {
      case 'pending':
        setState(() => _busy = true);
      case 'success':
        final r = e.result;
        if (r?['converted'] == true) {
          _done();
        } else {
          setState(() {
            _busy = false;
            final due = (r?['due'] as num?)?.toDouble() ?? 0;
            _payResult = 'Kısmi ödeme alındı, kalan ${formatTl(due)}';
            _error =
                '${formatTl((r?['paid'] as num?) ?? 0)} ödendi. Kalan '
                '${formatTl(due)} için tekrar öde.';
          });
        }
      case 'canceled':
        setState(() {
          _busy = false;
          _payResult = 'Vazgeçildi';
        });
      case 'premium':
        break;
      default:
        setState(() {
          _busy = false;
          _payResult = e.message ?? 'Ödeme tamamlanamadı';
          _error = e.message;
        });
    }
  }

  Future<void> _done() async {
    AppSession.of(context).refreshAccess();
    setState(() => _busy = false);
    await showAdminInfoDialog(
      context: context,
      icon: Icons.emoji_events_rounded,
      iconColor: kAdminAccent,
      title: 'Turnuvan hazır',
      message:
          'Ödemen alındı ($_code). Turnuvan kuruldu ve kurucusu sensin. '
          'Takımları ekleyerek başlayabilirsin.',
    );
    if (!mounted) return;
    Navigator.of(context)
      ..pop()
      ..maybePop();
  }

  String _helpInfo() => [
    if (_code != null) 'Talep: $_code',
    if (_name.text.trim().isNotEmpty) 'Turnuva: ${_name.text.trim()}',
    if (_pkg != null) 'Paket: ${_pkg!['name']}',
    'Tutar: ${formatTl(_total)}${(_plan?.qty ?? 1) > 1 ? ' · ${_plan!.qty} parça' : ''}',
    'Ödeme: ${paymentStoreName()}',
    if (_payResult != null) 'Sonuç: $_payResult',
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps.length - 1;
    final payLabel = _plan == null
        ? 'ÖDE'
        : '${formatTl(_plan!.payable)} Öde ve Turnuvanı Aç';
    return AdminPageScaffold(
      title: 'Turnuva Talebi',
      bandBack: widget.bandBack,
      bottomBar: Row(
        children: [
          Expanded(
            child: AdminSecondaryButton(
              label: _step == 0 ? 'VAZGEÇ' : 'GERİ',
              onPressed: _busy ? null : _back,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: AdminPrimaryButton(
              label: !last
                  ? 'İLERİ'
                  : _canPay
                  ? payLabel
                  : 'GÖNDER',
              icon: !last
                  ? Icons.arrow_forward_rounded
                  : _canPay
                  ? Icons.lock_rounded
                  : Icons.send_rounded,
              busy: _busy,
              onPressed: _next,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _stepper(),
          const SizedBox(height: 18),
          ...switch (_stepName) {
            'Turnuva' => _stepTournament(),
            'Format' => _stepFormat(),
            'Paket' => _stepPackage(),
            'Ek hizmet' => _stepExtras(),
            'Teklif' => _stepOffer(),
            _ => _stepContact(),
          },
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kAdminDanger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stepper() => Row(
    children: [
      for (var i = 0; i < _steps.length; i++)
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: i < _steps.length - 1 ? 6 : 0),
            child: Column(
              children: [
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= _step
                        ? kAdminAccent
                        : Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _steps[i],
                  style: TextStyle(
                    color: i == _step ? Colors.white : Colors.white54,
                    fontSize: 11.5,
                    fontWeight: i == _step ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _textRow({
    required IconData icon,
    required String label,
    required TextEditingController controller,
    String? hint,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    int maxLength = 120,
    int maxLines = 1,
  }) => AdminFieldRow(
    icon: icon,
    label: label,
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      inputFormatters: formatters,
      maxLength: maxLength,
      minLines: maxLines > 1 ? 3 : 1,
      maxLines: maxLines,
      textCapitalization: keyboard == null
          ? TextCapitalization.sentences
          : TextCapitalization.none,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      decoration: adminInlineInputDecoration(
        hint: hint,
      ).copyWith(counterText: ''),
    ),
  );

  List<Widget> _stepTournament() => [
    AdminFieldGroup(
      children: [
        SwitchListTile.adaptive(
          value: _infoOnly,
          onChanged: (v) => setState(() => _infoOnly = v),
          activeTrackColor: kAdminAccent,
          secondary: const Icon(
            Icons.info_outline_rounded,
            color: kRequestGold,
          ),
          title: const Text(
            'Bilgi almak istiyorum',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          subtitle: const Text(
            'Turnuvam henüz hazır değil.',
            style: TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
        ),
      ],
    ),
    const SizedBox(height: 18),
    if (!_infoOnly)
      AdminFormSection(
        title: 'Turnuva',
        child: AdminFieldGroup(
          children: [
            _textRow(
              icon: Icons.emoji_events_outlined,
              label: 'Turnuva adı · isteğe bağlı',
              controller: _name,
              hint: 'Örn. Kadıköy Masterlar Kupası',
            ),
            AdminSelectRow(
              icon: Icons.place_outlined,
              label: 'İl · isteğe bağlı',
              value: _province,
              placeholder: 'İl seçin',
              onTap: _pickProvince,
              onClear: () => setState(() {
                _province = null;
                _district.clear();
              }),
            ),
            AdminSelectRow(
              icon: Icons.signpost_outlined,
              label: 'İlçe · isteğe bağlı',
              value: _district.text,
              placeholder: _province == null ? 'Önce il seçin' : 'İlçe seçin',
              onTap: _province == null ? null : _pickDistrict,
              onClear: () => setState(_district.clear),
            ),
            AdminSelectRow(
              icon: Icons.event_outlined,
              label: 'Tahmini başlangıç · isteğe bağlı',
              value: _start.text,
              placeholder: 'Tarih seçin',
              onTap: _pickStart,
              onClear: () => setState(_start.clear),
            ),
          ],
        ),
      ),
    AdminFormSection(
      title: 'Turnuva türü',
      child: AdminFieldGroup(
        children: [
          AdminSelectRow(
            icon: Icons.category_outlined,
            label: 'Tür',
            value: _kindLabel(_kind),
            placeholder: 'Tür seçin',
            onTap: _pickKind,
          ),
        ],
      ),
    ),
    if (!_infoOnly)
      AdminFormSection(
        title: 'Turnuvanız canlı yayınlanıyor mu? · isteğe bağlı',
        child: _Choices<String>(
          options: const [
            ('yes', 'Evet'),
            ('planned', 'Planlıyoruz'),
            ('no', 'Hayır'),
          ],
          value: _live,
          onChanged: (v) => setState(() => _live = _live == v ? null : v),
        ),
      ),
  ];

  Future<void> _pickProvince() async {
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'İl Seçin',
      items: sortedProvinces(AppConstants.turkeyCities),
      labelBuilder: (c) => c,
      selected: _province,
    );
    if (picked != null && mounted) {
      setState(() {
        if (picked != _province) _district.clear();
        _province = picked;
      });
    }
  }

  Future<void> _pickDistrict() async {
    final list = kTurkeyDistricts[_province] ?? const <String>[];
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'İlçe Seçin',
      items: list,
      labelBuilder: (c) => c,
      selected: _district.text.isEmpty ? null : _district.text,
    );
    if (picked != null && mounted) setState(() => _district.text = picked);
  }

  DateTime? _startDate;

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _startDate ?? now,
      firstYear: now.year,
      lastYear: now.year + 2,
    );
    if (picked == null || !mounted || picked == kNoDatePicked) return;
    String two(int n) => n.toString().padLeft(2, '0');
    setState(() {
      _startDate = picked;
      _start.text = '${two(picked.day)}.${two(picked.month)}.${picked.year}';
    });
  }

  static String? _kindLabel(String? k) {
    for (final e in _kinds) {
      if (e.$1 == k) return e.$2;
    }
    return null;
  }

  Future<void> _pickKind() async {
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'Tür Seçin',
      items: [for (final e in _kinds) e.$1],
      labelBuilder: (k) => _kindLabel(k) ?? k,
      selected: _kind,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _kind = picked;
      _error = null;
      // Halı sahada en çok 7+1 (8 kişi) oynanır.
      if (picked == 'halisaha' && _format == '11') _format = '7+1';
    });
  }

  List<Widget> _stepFormat() => [
    AdminFormSection(
      title: 'Takım sayısı',
      child: _Choices<int>(
        options: [
          for (final n in const [8, 12, 16, 24, 32]) (n, '$n'),
        ],
        value: _teams,
        onChanged: (v) => setState(() {
          _teams = v;
          if (_groups > v ~/ 2) _groups = 1;
        }),
      ),
    ),
    AdminFormSection(
      title: 'Grup sayısı',
      child: _Choices<int>(
        options: [
          (1, 'Tek lig'),
          for (final g in const [2, 4, 8])
            if (g <= _teams ~/ 2) (g, '$g grup'),
        ],
        value: _groups,
        onChanged: (v) => setState(() => _groups = v),
      ),
    ),
    AdminFormSection(
      title: 'Devre',
      child: _Choices<bool>(
        options: const [(false, 'Tek devre'), (true, 'Çift devre')],
        value: _double,
        onChanged: (v) => setState(() => _double = v),
      ),
    ),
    AdminFormSection(
      title: 'Lig sonrası eleme maçları olacak mı?',
      child: _Choices<bool>(
        options: const [(false, 'Yok'), (true, 'Var')],
        value: _knockout,
        onChanged: (v) => setState(() => _knockout = v),
      ),
    ),
    if (_knockout && _groups > 1 && _perGroupOptions.isNotEmpty)
      AdminFormSection(
        title: 'Her gruptan kaç takım çıkar?',
        child: _Choices<int>(
          options: [
            for (final p in _perGroupOptions)
              (p, 'İlk $p · ${knockoutRoundsLabel(_groups * p)}'),
          ],
          value: _koTotal ~/ _groups,
          onChanged: (v) => setState(() => _koPerGroup = v),
        ),
      ),
    if (_knockout && _groups == 1)
      AdminFormSection(
        title: 'Elemeye kaç takım kalır?',
        child: _Choices<int>(
          options: [
            for (final n in _koTeamOptions)
              (n, '$n takım · ${knockoutRoundsLabel(n)}'),
          ],
          value: _koTotal,
          onChanged: (v) => setState(() => _koTeams = v),
        ),
      ),
    if (_knockout && _koTotal > 2)
      AdminFormSection(
        title: 'Eleme maçları',
        child: _Choices<bool>(
          options: const [
            (false, 'Tek maç'),
            (true, 'Rövanşlı (final tek maç)'),
          ],
          value: _koDouble,
          onChanged: (v) => setState(() => _koDouble = v),
        ),
      ),
    if (_knockout && _koTotal >= 4)
      AdminFormSection(
        title: 'Üçüncülük maçı',
        child: _Choices<bool>(
          options: const [(false, 'Yok'), (true, 'Var')],
          value: _thirdPlace,
          onChanged: (v) => setState(() => _thirdPlace = v),
        ),
      ),
    AdminFormSection(
      title: 'Kaç kişilik',
      child: _Choices<String>(
        options: [
          for (final f in kPlayersFormats)
            if (f != '11' || _kind != 'halisaha') (f, playersFormatLabel(f)),
        ],
        value: _format,
        onChanged: (v) => setState(() => _format = v),
      ),
    ),
    AdminFieldGroup(
      children: [
        AdminFieldRow(
          icon: Icons.calculate_outlined,
          label: _knockout
              ? 'Tahmini maç sayısı · lig ${_estimate.league} + eleme '
                    '${_estimate.knockout}'
              : 'Tahmini maç sayısı',
          child: Text(
            '$_est maç',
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
  ];

  List<Widget> _stepExtras() => [
    if (!_priced)
      AdminFormSection(
        title: 'Pakete dahil',
        child: AdminFieldGroup(
          children: [
            for (final e in _included)
              ListTile(
                leading: Icon(e.$1, color: kAdminAccent),
                trailing: const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF22C55E),
                ),
                title: Text(
                  e.$2,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    AdminFormSection(
      title: 'Ek hizmet teklifi iste · isteğe bağlı',
      child: AdminFieldGroup(
        children: [
          for (final e in _services) ...[
            CheckboxListTile(
              value: _servicesOn.containsKey(e.$1),
              onChanged: (v) => setState(
                () => v == true
                    ? _servicesOn[e.$1] = 'all'
                    : _servicesOn.remove(e.$1),
              ),
              activeColor: kAdminAccent,
              secondary: Icon(e.$2, color: kAdminAccent),
              title: Text(
                e.$3,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                e.$4,
                style: const TextStyle(color: Colors.white54, fontSize: 12.5),
              ),
            ),
            if (_servicesOn.containsKey(e.$1))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _Choices<String>(
                  options: [
                    ('all', 'Tüm maçlar'),
                    if (_knockout) ('knockout', 'Yalnız eleme maçları'),
                    ('talk', 'Görüşelim'),
                  ],
                  value: _servicesOn[e.$1],
                  onChanged: (v) => setState(() => _servicesOn[e.$1] = v),
                ),
              ),
          ],
        ],
      ),
    ),
    const Text(
      'Ek hizmetler için ayrı teklif gönderilir, ana teklifi etkilemez. '
      'Bu form yalnızca talep toplamak içindir, herhangi bir ödeme alınmaz.',
      textAlign: TextAlign.center,
      style: TextStyle(color: Colors.white54, fontSize: 12.5),
    ),
    const SizedBox(height: 14),
  ];

  List<Widget> _stepContact() => [
    AdminFormSection(
      title: 'İletişim',
      child: AdminFieldGroup(
        children: [
          _textRow(
            icon: Icons.person_outline_rounded,
            label: 'Ad soyad',
            controller: _contact,
            maxLength: 80,
          ),
          _textRow(
            icon: Icons.phone_outlined,
            label: 'Telefon (zorunlu)',
            controller: _phone,
            hint: '(5XX) XXX XX XX',
            keyboard: TextInputType.phone,
            formatters: [PhoneMaskFormatter()],
            maxLength: 20,
          ),
          _textRow(
            icon: Icons.apartment_outlined,
            label: 'Kurum / dernek · isteğe bağlı',
            controller: _org,
          ),
        ],
      ),
    ),
    AdminFormSection(
      title: 'Açıklama · isteğe bağlı',
      child: AdminFieldGroup(
        children: [
          _textRow(
            icon: Icons.edit_note_rounded,
            label: 'Turnuvanı kısaca anlat',
            controller: _note,
            hint:
                'Örn. Maçlar cumartesi akşamları, kart cezalarını '
                'uygulamadan takip etmek istiyoruz.',
            maxLength: 2000,
            maxLines: 6,
          ),
        ],
      ),
    ),
    if (!_priced)
      const Text(
        'Giriş yapmadan da gönderebilirsin; sana telefon ya da WhatsApp ile '
        'dönüş yaparız.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white54, fontSize: 12.5),
      ),
    const SizedBox(height: 14),
  ];

  // ───────────── Paket + Teklif (fiyat açıkken) ─────────────

  /// Paketin kalem adları (Paket Merkezi'nden; eski sunucuda anahtar).
  static List<String> _itemNames(Map p) {
    final items = p['items'];
    if (items is List && items.isNotEmpty) {
      return [
        for (final i in items)
          if (i is Map) '${i['name']}${i['soon'] == true ? ' (yakında)' : ''}',
      ];
    }
    return [for (final f in (p['features'] as List? ?? const [])) '$f'];
  }

  Widget _packageCard(Map<String, dynamic> p) {
    final on = p['id'] == _packageId;
    final list = _listFee(p);
    final fee = _feeOf(p);
    final custom = p['id'] == _customId;
    final feats = custom ? <String>[] : _itemNames(p);
    final badge = '${p['badge'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: on
            ? kAdminAccent.withValues(alpha: 0.10)
            : const Color(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _busy ? null : () => setState(() => _packageId = p['id']),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: on ? kAdminAccent : Colors.white12,
                width: on ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      on
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: on ? kAdminAccent : Colors.white38,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${p['name']}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (badge.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: kAdminAccent,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                badge,
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (fee < list)
                          Text(
                            formatTl(list),
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 12,
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        Text(
                          '${formatTl(fee)} / maç',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (custom)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(34, 6, 0, 0),
                    child: Text(
                      on
                          ? 'Aşağıdan istediğin kalemleri seç.'
                          : 'Turnuva yönetimi + istediğin kalemler.',
                      style: const TextStyle(
                        color: kAdminMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                if (feats.isNotEmpty || '${p['desc'] ?? ''}'.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(34, 8, 0, 0),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        for (final f in feats)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: Color(0xFF22C55E),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                f,
                                style: const TextStyle(
                                  color: Color(0xFFE2E8F0),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        if ('${p['desc'] ?? ''}'.isNotEmpty)
                          Text(
                            '${p['desc']}',
                            style: const TextStyle(
                              color: kAdminMuted,
                              fontSize: 12.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                const Divider(color: Colors.white12, height: 18),
                Padding(
                  padding: const EdgeInsets.only(left: 34),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          '$_est maç · takım başına maç başı '
                          '${formatTl(fee / 2)}',
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      Text(
                        formatTl(fee * _est),
                        style: TextStyle(
                          color: on ? kAdminAmber : Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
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

  /// Kendin Oluştur: kalemleri tek tek seç; fiyat anında hesaplanır.
  List<Widget> _customPicker() {
    final cfg = _customCfg;
    final f = _customFee;
    if (cfg == null || f == null) return const [];
    // Seçilenlerin hepsini içeren daha ucuz hazır paket varsa öner.
    final chosen = {
      for (final i in _customItems)
        if (_customFeatures.contains(i['key']) && i['soon'] != true)
          '${i['key']}',
    };
    Map<String, dynamic>? better;
    for (final p in _packages) {
      final keys = {for (final k in (p['features'] as List? ?? const [])) '$k'};
      if (keys.containsAll(chosen) && _listFee(p) < f.fee) {
        if (better == null || _listFee(p) < _listFee(better)) better = p;
      }
    }
    return [
      AdminFormSection(
        title: 'Kalemleri seç',
        child: AdminFieldGroup(
          children: [
            AdminFieldRow(
              icon: Icons.scoreboard_outlined,
              label: 'Turnuva yönetimi',
              trailing: const Icon(
                Icons.check_rounded,
                color: Color(0xFF22C55E),
              ),
              child: Text(
                '${formatTl(cfg.baseFee)} / maç · her turnuvada',
                style: const TextStyle(color: kAdminMuted, fontSize: 13),
              ),
            ),
            for (final i in _customItems)
              Opacity(
                opacity: i['soon'] == true ? 0.5 : 1,
                child: AdminFieldRow(
                  icon: packageItemIcon(i['icon']?.toString()),
                  label: '${i['name']}',
                  onTap: _busy || i['soon'] == true
                      ? null
                      : () => setState(() {
                          if (!_customFeatures.remove(i['key'])) {
                            _customFeatures.add('${i['key']}');
                          }
                        }),
                  trailing: Checkbox(
                    value:
                        _customFeatures.contains(i['key']) && i['soon'] != true,
                    activeColor: kAdminAccent,
                    onChanged: _busy || i['soon'] == true
                        ? null
                        : (v) => setState(() {
                            if (v == true) {
                              _customFeatures.add('${i['key']}');
                            } else {
                              _customFeatures.remove(i['key']);
                            }
                          }),
                  ),
                  child: Text(
                    i['soon'] == true
                        ? 'Yakında'
                        : '+${formatTl((i['price'] as num?) ?? 0)} / maç'
                              '${'${i['desc'] ?? ''}'.isEmpty ? '' : ' · ${i['desc']}'}',
                    style: const TextStyle(color: kAdminMuted, fontSize: 13),
                  ),
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
        child: Text(
          [
            'Maç başı ${formatTl(f.raw)}',
            if (f.discount > 0)
              '${cfg.bundleMin}+ kalem indirimi %${cfg.bundlePct.round()}: '
                  '−${formatTl(f.discount)} = ${formatTl(f.fee)}',
            if (f.discount == 0 && cfg.bundleMin > 0 && cfg.bundlePct > 0)
              '${cfg.bundleMin} kalem ve üstünde %${cfg.bundlePct.round()} '
                  'indirim',
          ].join(' · '),
          style: const TextStyle(
            color: kAdminAmber,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (better != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Material(
            color: kAdminAccent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _busy
                  ? null
                  : () => setState(() => _packageId = better!['id'] as String?),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.lightbulb_outline_rounded, color: kAdminAccent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${better['name']} seçtiklerinin hepsini içeriyor ve '
                        'maç başı ${formatTl(f.fee - _listFee(better))} daha '
                        'ucuz. Seçmek için dokun.',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> _stepPackage() => [
    AdminFieldGroup(
      children: [
        AdminFieldRow(
          icon: Icons.calculate_outlined,
          label: _knockout
              ? 'Turnuvan · lig ${_estimate.league} + eleme '
                    '${_estimate.knockout}'
              : 'Turnuvan · $_teams takım',
          child: Text(
            '$_est maç',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: 18),
    AdminFormSection(
      title: 'Paket seç',
      child: Column(children: [for (final p in _cards) _packageCard(p)]),
    ),
    if (_packageId == _customId) ..._customPicker(),
    if (_discountPct > 0)
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          'İlk turnuvana %${_discountPct.round()} indirim fiyatlara yansıdı.',
          style: const TextStyle(
            color: kAdminAmber,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    AdminFormSection(
      title: 'Her pakette var',
      child: AdminFieldGroup(
        children: [
          for (final e in [
            (
              Icons.scoreboard_outlined,
              'Fikstür, canlı skor, puan durumu, istatistik',
            ),
            ..._included,
          ])
            ListTile(
              leading: Icon(e.$1, color: kAdminAccent),
              trailing: const Icon(
                Icons.check_rounded,
                color: Color(0xFF22C55E),
              ),
              title: Text(
                e.$2,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    ),
  ];

  List<Widget> _stepOffer() {
    final p = _pkg;
    final fee = p == null ? 0.0 : _feeOf(p);
    final list = p == null ? 0.0 : _listFee(p);
    final plan = _plan;
    TextStyle v([Color c = Colors.white]) =>
        TextStyle(color: c, fontSize: 15, fontWeight: FontWeight.w800);
    Widget kv(String k, Widget val) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 14),
            ),
          ),
          val,
        ],
      ),
    );
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: kAdminAccent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kAdminAccent.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'TEKLİFİN',
                    style: TextStyle(
                      color: kAdminAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text('${p?['name'] ?? ''} paket', style: v()),
              ],
            ),
            const SizedBox(height: 6),
            kv(
              'Maç sayısı',
              Text(
                _knockout
                    ? '$_est (lig ${_estimate.league} + eleme '
                          '${_estimate.knockout})'
                    : '$_est',
                style: v(),
              ),
            ),
            kv(
              'Maç başı',
              Text.rich(
                TextSpan(
                  children: [
                    if (fee < list)
                      TextSpan(
                        text: '${formatTl(list)} ',
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 14,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    TextSpan(text: formatTl(fee), style: v()),
                  ],
                ),
              ),
            ),
            kv('Takım başına, maç başı', Text(formatTl(fee / 2), style: v())),
            if (_teams > 0)
              kv(
                'Takım başına sezon',
                Text(formatTl(_total / _teams), style: v()),
              ),
            const Divider(color: Colors.white12, height: 18),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Sezon toplamı',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  formatTl(_total),
                  style: const TextStyle(
                    color: kAdminAmber,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Turnuva ödemeyle açılır. Sonradan takım eklenip maç artarsa '
              'yalnız fark ödenir.',
              style: TextStyle(color: kAdminMuted, fontSize: 12.5),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      ..._stepContact(),
      if (_canPay && plan != null) ...[
        AdminFormSection(
          title: 'Ödeme',
          child: PartPayBox(plan: plan),
        ),
        PaymentHelpRow(contextInfo: _helpInfo),
        const SizedBox(height: 10),
        Center(
          child: TextButton(
            onPressed: _busy ? null : _submit,
            child: Text(
              'Ödemeden Talep Gönder',
              style: TextStyle(
                color: kAdminAccent,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ] else
        Text(
          !_loggedIn
              ? 'Ödemek için giriş yapman gerekir. Şimdilik talep olarak '
                    'gönderebilirsin; sana telefon ya da WhatsApp ile dönüş '
                    'yaparız.'
              : 'Ödeme iOS / Android uygulamasından alınır. Şimdilik talep '
                    'olarak gönderebilirsin.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white54, fontSize: 12.5),
        ),
      const SizedBox(height: 14),
    ];
  }
}
