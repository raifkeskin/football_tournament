/// Futbol sezonu: 1 Temmuz – 30 Haziran. Sezon yılı başlangıç tarihinden
/// hesaplanır (Temmuz ve sonrası o yıl, öncesi bir önceki yıl) ve
/// "2026/27" biçiminde yazılır. Veritabanındaki `seasons.season_year` ile
/// aynı kural.
library;

/// Başlangıç tarihinin futbol sezonu yılı (2027-01-04 → 2026).
int sportSeasonYear(DateTime start) =>
    start.month >= 7 ? start.year : start.year - 1;

/// "2026/27" (yıl bilinmiyorsa boş).
String seasonSpan(int year) => year > 0
    ? '$year/${((year + 1) % 100).toString().padLeft(2, '0')}'
    : '';

/// Metin olarak gelen yıl ("2026") → "2026/27"; sayı değilse olduğu gibi.
String seasonSpanOf(String year) {
  final y = int.tryParse(year.trim());
  return y == null ? year : seasonSpan(y);
}
