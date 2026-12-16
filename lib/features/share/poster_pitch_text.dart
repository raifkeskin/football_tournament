import 'package:flutter/material.dart';

import '../../core/utils/string_utils.dart';

/// Afişlerde saha (stadyum) adı. Tarihle aynı satırda durduğu için uzun
/// adlar tarihin üstüne binmesin: önce olduğu gibi denenir; sığmazsa sık
/// geçen kelimeler kısaltılır ("Stadı" → "St.", "Tesisleri" → "Tes.");
/// yine sığmazsa sonu "…" ile kesilir. Ad sığıyorsa hiç kısaltılmaz.
class PosterPitchText extends StatelessWidget {
  const PosterPitchText(
    this.text, {
    super.key,
    required this.style,
    this.textAlign = TextAlign.right,
    this.upper = true,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;

  /// true: büyük harfle yazılır (Türkçe kurallarıyla).
  final bool upper;

  // Uzundan kısaya: önce birden çok kelimelik kalıplar.
  static const _abbr = [
    ('SPOR KOMPLEKSİ', 'S.K.'),
    ('SPOR TESİSLERİ', 'SP. TES.'),
    ('SPOR TESİSİ', 'SP. TES.'),
    ('HALI SAHASI', 'H.S.'),
    ('STADYUMU', 'STD.'),
    ('STADYUM', 'STD.'),
    ('STADI', 'ST.'),
    ('TESİSLERİ', 'TES.'),
    ('TESİSİ', 'TES.'),
    ('KOMPLEKSİ', 'KOMP.'),
    ('SPOR', 'SP.'),
    ('SAHASI', 'SH.'),
  ];

  /// [name]'in kısaltılmış biçimi (büyük harf).
  static String abbreviate(String name) {
    var s = ' ${name.trUpper} ';
    for (final (long, short) in _abbr) {
      s = s.replaceAll(' $long ', ' $short ');
    }
    return s.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool _fits(String s, TextStyle style, double maxWidth, double scale) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    )..layout();
    return tp.width <= maxWidth;
  }

  /// [maxWidth] genişliğe sığıyorsa adın kendisi, sığmıyorsa kısaltılmışı
  /// (büyük harf; o da sığmazsa Text sonunu keser).
  static String fit(
    String name,
    TextStyle style,
    double maxWidth, {
    bool upper = true,
    double scale = 1,
  }) {
    final full = upper ? name.trim().trUpper : name.trim();
    if (!maxWidth.isFinite || _fits(full, style, maxWidth, scale)) return full;
    return abbreviate(name);
  }

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final shown = fit(
          text,
          style,
          box.maxWidth,
          upper: upper,
          scale: MediaQuery.textScalerOf(context).scale(1),
        );
        return Text(
          shown,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: style,
        );
      },
    );
  }
}
