import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import 'iap_gate.dart';
import 'iap_service.dart';
import 'premium_gate.dart';

/// Premium: aylık / yıllık otomatik yenilenen abonelik (App Store / Google
/// Play). Abonelik sunucuda doğrulanır (iap-verify); yenileme, iptal ve iade
/// mağaza bildirimiyle (iap-notify) güncellenir.
class PremiumScreen extends StatefulWidget {
  const PremiumScreen({super.key, this.feature});

  /// Ekranı açan kilitli özellik (üstte vurgulanır).
  final String? feature;

  static Future<void> open(BuildContext context, {String? feature}) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PremiumScreen(feature: feature)),
      );

  @override
  State<PremiumScreen> createState() => _PremiumScreenState();
}

/// Menüdeki Premium satırı. Satış menüden değil, kilitli özelliğe dokununca
/// açılan Premium ekranından yapılır; menüde üye "Premium Üyeliğim"i görür
/// (durum, bitiş, Aboneliği Yönet, Geri Yükle). Admin ve deneme listesi
/// (Apple inceleme hesabı kurucu olduğu için kilide takılmaz) ekranı
/// "Premium" adıyla her zaman görür.
class PremiumMenuEntry extends StatefulWidget {
  const PremiumMenuEntry({
    super.key,
    required this.session,
    required this.builder,
  });

  final AppSessionState session;

  /// Satırı menünün kendi görünümüyle çizer.
  final Widget Function(String label) builder;

  @override
  State<PremiumMenuEntry> createState() => _PremiumMenuEntryState();
}

class _PremiumMenuEntryState extends State<PremiumMenuEntry> {
  final _iap = IapService.instance;

  @override
  void initState() {
    super.initState();
    _iap.checkPremium(widget.session);
  }

  @override
  void didUpdateWidget(PremiumMenuEntry old) {
    super.didUpdateWidget(old);
    if (old.session.user?.id != widget.session.user?.id) {
      _iap.checkPremium(widget.session);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    if (s.user == null || !IapGate.premiumOn(s)) {
      return const SizedBox.shrink();
    }
    final tester = s.isAdmin || IapGate.preview(s);
    return ValueListenableBuilder(
      valueListenable: _iap.premium,
      builder: (context, _, _) {
        final member = _iap.premiumActive;
        if (!member && !tester) return const SizedBox.shrink();
        return widget.builder(member ? 'Premium Üyeliğim' : 'Premium');
      },
    );
  }
}

class _PremiumScreenState extends State<PremiumScreen> {
  final _iap = IapService.instance;
  StreamSubscription<IapEvent>? _sub;

  List<(ProductDetails, String)> _products = const [];
  String? _selected;
  bool _loading = true;
  bool _busy = false;
  bool _active = false;
  DateTime? _expiry;

  @override
  void initState() {
    super.initState();
    _sub = _iap.events.listen(_onEvent);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _iap.ensureStarted(AppSession.of(context).value);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final active = await _iap.hasPremium(force: true);
    DateTime? expiry;
    try {
      if (active) expiry = await _iap.premiumExpiry();
    } catch (_) {}
    var products = const <(ProductDetails, String)>[];
    if (IapGate.supported && !active) {
      try {
        products = await _iap.premiumProducts();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _active = active;
      _expiry = expiry;
      _products = products;
      _selected ??= products.isEmpty ? null : products.first.$1.id;
      _loading = false;
    });
  }

  void _onEvent(IapEvent e) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (e.kind) {
      case 'pending':
        setState(() => _busy = true);
      case 'premium':
        setState(() => _busy = false);
        messenger.showSnackBar(
          const SnackBar(content: Text('Premium üyeliğin açıldı.')),
        );
        _load();
      case 'canceled':
        setState(() => _busy = false);
      case 'success':
        break; // maç paketi (Sezon Ücreti ekranı)
      default:
        setState(() => _busy = false);
        if (e.message != null) {
          messenger.showSnackBar(SnackBar(content: Text(e.message!)));
        }
    }
  }

  Future<void> _buy() async {
    final p = _products.where((x) => x.$1.id == _selected).firstOrNull;
    if (p == null) return;
    setState(() => _busy = true);
    try {
      await _iap.buyPremium(p.$1);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ödeme penceresi açılamadı.')),
      );
    }
  }

  Future<void> _restore() async {
    setState(() => _busy = true);
    try {
      await _iap.restore();
    } catch (_) {}
    // Geri yüklenecek bir şey yoksa akıştan olay gelmeyebilir.
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!mounted) return;
    setState(() => _busy = false);
    _load();
  }

  Future<void> _manage() async {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final url = android
        ? 'https://play.google.com/store/account/subscriptions?package=com.ligmasasi.app'
        : 'https://apps.apple.com/account/subscriptions';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _openUrl(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.${d.year}';

  @override
  Widget build(BuildContext context) {
    final loggedIn = AppSession.of(context).value.user != null;
    final listed = AppSettings.iapPremiumFeatures.value;
    final features = [
      for (final e in PremiumFeature.labels.entries)
        if (listed.isEmpty || listed.contains(e.key)) e,
    ];

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          kAppListSidePad,
          18,
          kAppListSidePad,
          6,
        ),
        child: Text(
          _active ? 'Premium üyeliğin aktif' : 'Her şey senin için açık',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      if (_active && _expiry != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kAppListSidePad),
          child: Text(
            'Yenilenme / bitiş: ${_fmt(_expiry!)}',
            style: const TextStyle(color: kAppListMuted, fontSize: 13),
          ),
        ),
      const AppListSection('Premium ile'),
      for (final (i, e) in features.indexed)
        AppListRow(
          divider: i < features.length - 1,
          highlight: e.key == widget.feature
              ? kAdminAccent.withValues(alpha: 0.10)
              : null,
          leading: Icon(Icons.check_circle_rounded, color: kAdminAccent),
          title: Text(
            e.value,
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
        ),
    ];

    if (!_active) {
      if (!loggedIn) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(kAppListSidePad),
            child: Text(
              'Premium için giriş yapın.',
              style: TextStyle(color: kAppListMuted, fontSize: 13),
            ),
          ),
        );
      } else if (!IapGate.supported) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(kAppListSidePad),
            child: Text(
              'Premium iOS / Android uygulamasından alınır.',
              style: TextStyle(color: kAppListMuted, fontSize: 13),
            ),
          ),
        );
      } else if (_products.isEmpty && !_loading) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(kAppListSidePad),
            child: Text(
              'Premium şu an kullanılamıyor. Daha sonra tekrar deneyin.',
              style: TextStyle(color: kAppListMuted, fontSize: 13),
            ),
          ),
        );
      } else {
        children.add(const AppListSection('Üyelik'));
        for (final (i, p) in _products.indexed) {
          final yearly = p.$2 == 'year';
          children.add(
            AppListRow(
              divider: i < _products.length - 1,
              onTap: _busy ? null : () => setState(() => _selected = p.$1.id),
              highlight: _selected == p.$1.id
                  ? kAdminAccent.withValues(alpha: 0.10)
                  : null,
              leading: Icon(
                _selected == p.$1.id
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: kAdminAccent,
              ),
              title: Text(
                yearly ? 'Yıllık' : 'Aylık',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              trailing: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  '${p.$1.price} / ${yearly ? 'yıl' : 'ay'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          );
        }
        children.add(
          const Padding(
            padding: EdgeInsets.fromLTRB(
              kAppListSidePad,
              12,
              kAppListSidePad,
              0,
            ),
            child: Text(
              'Abonelik dönem sonunda otomatik yenilenir; yenilemeden en az '
              '24 saat önce App Store / Google Play hesap ayarlarından iptal '
              'edebilirsin. Ödeme mağaza hesabından alınır.',
              style: TextStyle(color: kAppListMuted, fontSize: 12, height: 1.5),
            ),
          ),
        );
      }
    }

    if (loggedIn && IapGate.supported) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (_active)
                TextButton(
                  onPressed: _manage,
                  child: const Text('Aboneliği Yönet'),
                ),
              TextButton(
                onPressed: _busy ? null : _restore,
                child: const Text('Satın Alımları Geri Yükle'),
              ),
              TextButton(
                onPressed: () => _openUrl('https://ligmasasi.com/kosullar'),
                child: const Text('Kullanım Koşulları'),
              ),
              TextButton(
                onPressed: () => _openUrl('https://ligmasasi.com/gizlilik'),
                child: const Text('Gizlilik'),
              ),
            ],
          ),
        ),
      );
    }

    final canBuy =
        loggedIn &&
        !_active &&
        IapGate.supported &&
        _selected != null &&
        !_busy &&
        !_loading;

    return AdminPageScaffold(
      title: 'Premium',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: kAppListBottomPad),
              children: children,
            ),
      bottomBar: _busy
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          : !canBuy
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: SizedBox(
                  height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    onPressed: _buy,
                    child: const Text(
                      'Premium\'a Geç',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
