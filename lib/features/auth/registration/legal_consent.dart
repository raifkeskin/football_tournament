import 'package:flutter/material.dart';

/// Hukuki metin penceresi: metin ve altta tek düğme. [actionLabel] verilirse
/// düğmeye basınca true döner (sözleşme kutusu kendiliğinden işaretlenir);
/// aydınlatma metninde düğme yalnız "Okudum" (kabul değil, bilgilendirme).
Future<bool> showLegalDocument(
  BuildContext context, {
  required String title,
  required String text,
  String actionLabel = 'Okudum',
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0F172A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.86,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white24, height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: SelectableText(
                  text.trim(),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    actionLabel,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

/// Kayıt formunun sonunda: zorunlu sözleşme kutusu + ayrı aydınlatma satırı.
/// Sözleşme penceresinde "Okudum, Kabul Ediyorum" kutuyu işaretler; kutuya
/// doğrudan dokunmak da işaretler. Aydınlatma kabul edilmez, yalnız
/// bilgilendirmedir (kutusu yok).
class LegalConsentBlock extends StatelessWidget {
  const LegalConsentBlock({
    super.key,
    required this.accepted,
    required this.onChanged,
    required this.termsTitle,
    required this.termsText,
    required this.privacyTitle,
    required this.privacyText,
    this.termsSuffix = '’ni',
    this.enabled = true,
  });

  /// Başlığa gelen ek: "Üyelik Sözleşmesi’ni", "Koşulları’nı".
  final String termsSuffix;

  final bool accepted;
  final ValueChanged<bool> onChanged;
  final String termsTitle;
  final String termsText;
  final String privacyTitle;
  final String privacyText;
  final bool enabled;

  static const _link = TextStyle(
    color: Color(0xFF60A5FA),
    fontWeight: FontWeight.w700,
    decoration: TextDecoration.underline,
    decorationColor: Color(0xFF60A5FA),
  );

  @override
  Widget build(BuildContext context) {
    Future<void> openTerms() async {
      final ok = await showLegalDocument(
        context,
        title: termsTitle,
        text: termsText,
        actionLabel: 'Okudum, Kabul Ediyorum',
      );
      if (ok) onChanged(true);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: accepted,
              activeColor: const Color(0xFF2563EB),
              onChanged: enabled ? (v) => onChanged(v ?? false) : null,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(color: Colors.white70, height: 1.45),
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          onTap: enabled ? openTerms : null,
                          child: Text(termsTitle, style: _link),
                        ),
                      ),
                      TextSpan(text: '$termsSuffix okudum, kabul ediyorum.'),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 4, 4),
          child: Text.rich(
            TextSpan(
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12.5,
                height: 1.45,
              ),
              children: [
                const TextSpan(text: 'Kişisel verilerin '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: GestureDetector(
                    onTap: () => showLegalDocument(
                      context,
                      title: privacyTitle,
                      text: privacyText,
                    ),
                    child: Text(
                      privacyTitle,
                      style: _link.copyWith(fontSize: 12.5),
                    ),
                  ),
                ),
                const TextSpan(text: ' kapsamında işlenir.'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
