import 'dart:async';

import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:intl/intl.dart';

import '../../core/services/app_session.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import 'iap_gate.dart';
import 'iap_service.dart';

/// Sezon Ücreti: fikstürdeki maç × maç başı ücret, ödenen, kalan; kalan maç
/// paketleriyle (büyükten küçüğe) mağazadan ödenir. Sonradan maç eklenirse
/// yalnız fark görünür.
class SeasonFeeScreen extends StatefulWidget {
  const SeasonFeeScreen({
    super.key,
    required this.seasonId,
    required this.seasonName,
  });

  final String seasonId;
  final String seasonName;

  static Future<void> open(
    BuildContext context, {
    required String seasonId,
    required String seasonName,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          SeasonFeeScreen(seasonId: seasonId, seasonName: seasonName),
    ),
  );

  @override
  State<SeasonFeeScreen> createState() => _SeasonFeeScreenState();
}

class _SeasonFeeScreenState extends State<SeasonFeeScreen> {
  final _iap = IapService.instance;
  StreamSubscription<IapEvent>? _sub;

  SeasonBilling? _billing;
  List<(ProductDetails, int)> _packs = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  static final _tl = NumberFormat.decimalPattern('tr_TR');
  String _money(num v) => '${_tl.format(v)} TL';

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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final b = await _iap.billing(widget.seasonId);
      final packs = IapGate.supported
          ? await _iap.matchPacks()
          : const <(ProductDetails, int)>[];
      if (!mounted) return;
      setState(() {
        _billing = b;
        _packs = packs;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Ücret bilgisi alınamadı.';
      });
    }
  }

  void _onEvent(IapEvent e) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (e.kind) {
      case 'pending':
        setState(() => _busy = true);
      case 'success':
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(content: Text('Ödeme alındı.')));
        _load();
      case 'canceled':
        setState(() => _busy = false);
      default:
        setState(() => _busy = false);
        if (e.message != null) {
          messenger.showSnackBar(SnackBar(content: Text(e.message!)));
        }
    }
  }

  Future<void> _pay((ProductDetails, int) pack) async {
    setState(() => _busy = true);
    try {
      await _iap.buyMatchPack(pack.$1, widget.seasonId);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ödeme penceresi açılamadı.')),
      );
    }
  }

  Widget _row(String label, String value, {bool divider = true}) =>
      AppListRow(
        divider: divider,
        leadingWidth: 0,
        title: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        trailing: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final b = _billing;
    final plan = b == null ? const <(ProductDetails, int)>[] : IapService.plan(
      _packs,
      b.dueMatches,
    );
    final canPay =
        b != null &&
        b.dueMatches > 0 &&
        (b.feePerMatch ?? 0) > 0 &&
        plan.isNotEmpty &&
        !_busy;

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null || b == null) {
      body = Center(
        child: Text(
          _error ?? 'Ücret bilgisi yok.',
          style: const TextStyle(color: kAppListMuted),
        ),
      );
    } else {
      final fee = b.feePerMatch ?? 0;
      final extra = b.paidMatches > 0 && b.dueMatches > 0;
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: kAppListBottomPad),
          children: [
            if (extra)
              Container(
                color: const Color(0x33F59E0B),
                padding: const EdgeInsets.fromLTRB(
                  kAppListSidePad,
                  12,
                  kAppListSidePad,
                  12,
                ),
                child: Text(
                  'Sezona maç eklendi: ${b.dueMatches} maçın ücreti '
                  'ödenmedi.',
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            AppListSection(widget.seasonName),
            _row('Fikstürdeki maç', '${b.totalMatches}'),
            _row('Maç başı ücret', fee > 0 ? _money(fee) : 'Ücretsiz'),
            _row('Ödenen maç', '${b.paidMatches}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kAppListSidePad,
                18,
                kAppListSidePad,
                4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      b.dueMatches > 0 ? 'Ödenecek' : 'Durum',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    b.dueMatches > 0 ? _money(b.dueAmount) : 'Ödendi',
                    style: TextStyle(
                      color: kAdminAccent,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            if (b.dueMatches > 0 && fee > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  kAppListSidePad,
                  0,
                  kAppListSidePad,
                  8,
                ),
                child: Text(
                  '${b.dueMatches} maç × ${_money(fee)}',
                  style: const TextStyle(color: kAppListMuted, fontSize: 12),
                ),
              ),
            if (b.dueMatches > 0 && fee > 0) ...[
              const AppListSection('Ödeme'),
              if (!IapGate.supported)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: kAppListSidePad),
                  child: Text(
                    'Sezon ücreti iOS / Android uygulamasından ödenir.',
                    style: TextStyle(color: kAppListMuted, fontSize: 13),
                  ),
                )
              else if (plan.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: kAppListSidePad),
                  child: Text(
                    'Ödeme şu an kullanılamıyor. Daha sonra tekrar deneyin.',
                    style: TextStyle(color: kAppListMuted, fontSize: 13),
                  ),
                )
              else ...[
                for (final (i, p) in plan.indexed)
                  _row(
                    '${i + 1}. ${p.$2} Maçlık Paket',
                    p.$1.price,
                    divider: i < plan.length - 1,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    kAppListSidePad,
                    10,
                    kAppListSidePad,
                    0,
                  ),
                  child: Text(
                    plan.length > 1
                        ? 'Ödeme ${plan.length} adımda alınır. Ödeme '
                              'App Store / Google Play hesabından yapılır; '
                              'onaylanınca sezon kaydı güncellenir.'
                        : 'Ödeme App Store / Google Play hesabından yapılır; '
                              'onaylanınca sezon kaydı güncellenir.',
                    style: const TextStyle(
                      color: kAppListMuted,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      );
    }

    final next = plan.isNotEmpty ? plan.first : null;
    return AdminPageScaffold(
      title: 'Sezon Ücreti',
      body: body,
      bottomBar: !canPay || next == null
          ? (_busy
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : null)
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
                    onPressed: () => _pay(next),
                    child: Text(
                      plan.length > 1
                          ? '1/${plan.length} · ${next.$1.price} Öde'
                          : '${next.$1.price} Öde',
                      style: const TextStyle(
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
