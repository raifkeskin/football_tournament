import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../home/widgets/feedback_dialog.dart';
import '../tournament_request/offer_editor.dart' show formatTl;
import 'iap_service.dart';

bool get _android => defaultTargetPlatform == TargetPlatform.android;

/// Ödeme kutusu: tek çekim tutarı; Android'de Google Play sınırı (₺11.000)
/// yüzünden tutar eşit parçalara bölünmüş görünür, ödeme yine tek onaydır
/// (Google Play penceresinde adet kullanıcı tarafından seçilir).
class PartPayBox extends StatelessWidget {
  const PartPayBox({super.key, required this.plan, this.title = 'Tek çekim'});

  final PartPlan plan;
  final String title;

  @override
  Widget build(BuildContext context) {
    final split = _android && plan.qty > 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                formatTl(plan.payable),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Banka kartı ya da kredi kartıyla. Taksit yok.',
            style: TextStyle(color: kAdminMuted, fontSize: 13),
          ),
          if (split) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0B1220).withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    "GOOGLE PLAY'DE ÖDEME",
                    style: TextStyle(
                      color: kAdminMuted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < plan.qty; i++)
                        Container(
                          width: 96,
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white30),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${i + 1}. parça',
                                style: const TextStyle(
                                  color: kAdminMuted,
                                  fontSize: 11.5,
                                ),
                              ),
                              Text(
                                formatTl(plan.unit),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                      children: [
                        const TextSpan(
                          text:
                              "Google Play'de tek ödeme en çok ₺11.000 olduğu "
                              'için tutar eşit parçalara bölünür. ',
                        ),
                        TextSpan(
                          text:
                              'Tek onayla ödenir: Google Play penceresinde '
                              'Adet: ${plan.qty} seçin.',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'Banka kartın internet alışverişine açık ve günlük limiti yeterli '
            'olmalı; banka uygulamasından açabilirsin.',
            style: TextStyle(color: kAdminMuted, fontSize: 12.5, height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// Ödeme adımındaki "Sorun Bildir": konu Ödeme, bilgiler mesaja eklenir.
class PaymentHelpRow extends StatelessWidget {
  const PaymentHelpRow({super.key, required this.contextInfo, this.role});

  /// Mesaja eklenecek satırlar (turnuva, tutar, ödeme yolu, sonuç).
  final String Function() contextInfo;
  final String? role;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1E293B).withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showFeedbackDialog(
          context,
          role: role,
          topic: 'Ödeme',
          contextInfo: contextInfo(),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kAdminAccent.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.support_agent_rounded, color: kAdminAccent),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ödemede sorun mu yaşıyorsun?',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Bize yaz, ödeme bilgilerin mesaja kendiliğinden eklenir.',
                      style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Sorun Bildir',
                style: TextStyle(
                  color: kAdminAccent,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ödeme yolu metni (Sorun Bildir bilgisi için).
String paymentStoreName() =>
    _android ? 'Google Play' : (kIsWeb ? 'Web' : 'App Store');
