import '../../core/utils/string_utils.dart';

/// Afişlerde hafta yerine Play-Off turu (2026-12-30).
///
/// Eleme maçında maçın kendi tur adı ("1. TUR", "YARI FİNAL", "FİNAL"), lig
/// maçında "N. HAFTA". Tek satırlık alt başlıkta sezon yerine kupa adı gelir:
/// "ŞAMPİYONLUK KUPASI · 1. TUR". Ayrı hafta satırı olan afişlerde tur o
/// satıra, kupa adı turnuva adının altına yazılır.
///
/// Uzunluk sınırları: kupa (Play-Off) adı [kCupNameMax], tur adı
/// [kCupRoundMax] karakter (sunucu da reddeder). Eski kayıtlar yine de uzun
/// gelirse afiş metni kısaltılır; yazılar üst üste binmez.
const kCupNameMax = 24;
const kCupRoundMax = 16;

String _cut(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';

bool posterIsCup(String? cupRound) => (cupRound ?? '').trim().isNotEmpty;

/// "1. Tur" / "10. Hafta" / ''.
String posterRoundTitle({int? week, String? cupRound}) {
  final r = (cupRound ?? '').trim();
  if (r.isNotEmpty) return _cut(r, kCupRoundMax);
  return week == null || week <= 0 ? '' : '$week. Hafta';
}

/// "1. TUR" / "10. HAFTA" / ''.
String posterRoundText({int? week, String? cupRound}) =>
    posterRoundTitle(week: week, cupRound: cupRound).trUpper;

/// Kupa adı ("Şampiyonluk Kupası"); lig maçında ''.
String posterCupTitle({String? cupName, String? cupRound}) {
  final c = (cupName ?? '').trim();
  return posterIsCup(cupRound) && c.isNotEmpty ? _cut(c, kCupNameMax) : '';
}

/// "ŞAMPİYONLUK KUPASI" / ''.
String posterCupText({String? cupName, String? cupRound}) =>
    posterCupTitle(cupName: cupName, cupRound: cupRound).trUpper;

/// Tek satırlık alt başlık: lig maçında "2026 Sezonu · B Grubu · 10. Hafta",
/// eleme maçında "Şampiyonluk Kupası · 1. Tur" (sezon ve grup yazılmaz).
String posterSubtitle({
  String season = '',
  String group = '',
  int? week,
  String? cupName,
  String? cupRound,
}) {
  final round = posterRoundTitle(week: week, cupRound: cupRound);
  final parts = posterIsCup(cupRound)
      ? [posterCupTitle(cupName: cupName, cupRound: cupRound), round]
      : [season, group, round];
  return parts.where((e) => e.trim().isNotEmpty).join(' · ');
}

/// Ayrı hafta satırı olan afişler için tek parça: "ŞAMPİYONLUK KUPASI · 1. TUR"
/// (eleme) ya da "10. HAFTA" (lig). Dar yerde FittedBox ile küçültülür.
String posterRoundLine({int? week, String? cupName, String? cupRound}) =>
    posterSubtitle(week: week, cupName: cupName, cupRound: cupRound).trUpper;
