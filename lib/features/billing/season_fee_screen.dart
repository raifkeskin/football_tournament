import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/app_session.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';
import '../tournament_request/offer_editor.dart' show formatTl;
import 'iap_gate.dart';
import 'iap_service.dart';
import 'payment_widgets.dart';

/// Sezon Ücreti: fikstürdeki maç × maç başı ücret, ödenen, fark. Ligin
/// tamamı peşin ödenir; sonradan maç eklenirse fark çıkar ve tek onayla
/// ödenir. Ödeme zorunlu sezonda fark ödenmeden eklenen maçlar gizlidir.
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
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _lastResult;

  static final _date = DateFormat('d MMMM', 'tr_TR');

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
      if (!mounted) return;
      setState(() {
        _billing = b;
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
        setState(() {
          _busy = false;
          _lastResult = 'Ödeme alındı';
        });
        messenger.showSnackBar(const SnackBar(content: Text('Ödeme alındı.')));
        _load();
      case 'canceled':
        setState(() {
          _busy = false;
          _lastResult = 'Vazgeçildi';
        });
      default:
        setState(() {
          _busy = false;
          _lastResult = e.message ?? 'Ödeme tamamlanamadı';
        });
        if (e.message != null) {
          messenger.showSnackBar(SnackBar(content: Text(e.message!)));
        }
    }
  }

  Future<void> _pay(PartPlan plan) async {
    setState(() => _busy = true);
    try {
      final err = await _iap.buyParts(plan, seasonId: widget.seasonId);
      if (err != null && mounted) {
        setState(() {
          _busy = false;
          _lastResult = err;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(err)));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lastResult = 'Ödeme penceresi açılamadı';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ödeme penceresi açılamadı.')),
      );
    }
  }

  String _helpInfo() {
    final b = _billing;
    return [
      'Sezon: ${widget.seasonName}',
      if (b != null) 'Fark: ${formatTl(b.dueAmount)}',
      if (b?.parts != null && b!.parts!.qty > 1)
        'Parça: ${b.parts!.qty} × ${formatTl(b.parts!.unit)}',
      'Ödeme: ${paymentStoreName()}',
      if (_lastResult != null) 'Sonuç: $_lastResult',
    ].join('\n');
  }

  Widget _row(
    String label,
    String value, {
    bool divider = true,
    Color color = Colors.white,
    bool bold = false,
  }) => AppListRow(
    divider: divider,
    leadingWidth: 0,
    title: Text(
      label,
      style: TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
      ),
    ),
    trailing: Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Text(
        value,
        style: TextStyle(
          color: color,
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final b = _billing;
    final plan = b?.parts;
    final due = b != null && b.dueAmount > 0 && (b.feePerMatch ?? 0) > 0;
    final canPay = due && plan != null && IapGate.supported && !_busy;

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
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: kAppListBottomPad),
          children: [
            if (due && b.paidAmount > 0)
              Container(
                color: const Color(0x33F59E0B),
                padding: const EdgeInsets.fromLTRB(
                  kAppListSidePad,
                  12,
                  kAppListSidePad,
                  12,
                ),
                child: Text(
                  b.heldMatches > 0
                      ? 'Fikstüre maç eklendi. Fark ödenince eklenen '
                            '${b.heldMatches} maç herkese görünür.'
                      : 'Fikstüre maç eklendi: fark ödenmedi.',
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            AppListSection(widget.seasonName),
            _row('Fikstürdeki maç', '${b.totalMatches}'),
            _row('Maç başı ücret', fee > 0 ? formatTl(fee) : 'Ücretsiz'),
            _row('Sezon toplamı', formatTl(b.totalAmount)),
            _row(
              'Ödenen',
              formatTl(b.paidAmount),
              color: const Color(0xFF4ADE80),
            ),
            _row(
              due ? 'Fark' : 'Durum',
              due ? formatTl(b.dueAmount) : 'Ödendi',
              divider: false,
              bold: true,
              color: due ? kAdminAmber : const Color(0xFF4ADE80),
            ),
            if (due) ...[
              const AppListSection('Ödeme'),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: kAppListSidePad,
                ),
                child: !IapGate.supported
                    ? const Text(
                        'Sezon ücreti iOS / Android uygulamasından ödenir.',
                        style: TextStyle(color: kAppListMuted, fontSize: 13),
                      )
                    : plan == null
                    ? const Text(
                        'Ödeme şu an kullanılamıyor. Daha sonra tekrar deneyin.',
                        style: TextStyle(color: kAppListMuted, fontSize: 13),
                      )
                    : PartPayBox(plan: plan, title: 'Fark ödemesi'),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kAppListSidePad,
                14,
                kAppListSidePad,
                0,
              ),
              child: PaymentHelpRow(contextInfo: _helpInfo),
            ),
            if (b.payments.isNotEmpty) ...[
              const AppListSection('Ödemeler'),
              for (final (i, p) in b.payments.indexed)
                _row(
                  [
                    if (p.$1 != null) _date.format(p.$1!),
                    switch (p.$2) {
                      'ios' => 'App Store',
                      'android' => 'Google Play',
                      _ => 'Elle',
                    },
                    if ((p.$4 ?? 1) > 1) '${p.$4} parça',
                  ].join(' · '),
                  formatTl(p.$3),
                  divider: i < b.payments.length - 1,
                ),
            ],
          ],
        ),
      );
    }

    return AdminPageScaffold(
      title: 'Sezon Ücreti',
      body: body,
      bottomBar: !canPay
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
                    onPressed: () => _pay(plan),
                    child: Text(
                      '${formatTl(plan.payable)} Farkı Öde',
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
