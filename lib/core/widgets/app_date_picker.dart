import 'package:flutter/material.dart';
import 'admin_form.dart';
import 'admin_page.dart';

const _months = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
const _weekdays = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
Color get _accent => kAdminAccent;
const _dot = Color(0xFF38BDF8);

/// Uygulamanın standart tarih seçicisi (ortada açılan gradientli popup).
///
/// - Bir güne dokunmak tarihi seçer ve popup'ı kapatır.
/// - Popup dışına dokunmak hiçbir şey seçmeden kapatır (sonuç `null`).
/// - [markedDays] verilirse, döndürdüğü günlerin altına nokta konur
///   (ör. maç olan günler). Ay/yıl değiştikçe yeniden çağrılır.
/// [showAppDatePicker] `noDateLabel` düğmesine basılınca dönen değer
/// ("tarih belirlenmedi"). Karşılaştırma `identical` ile yapılır.
final DateTime kNoDatePicked = DateTime.utc(1);

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  DateTime? initialDate,
  int? firstYear,
  int? lastYear,
  // Artık gösterilmiyor (popup başlıksız); çağıranlar için tutuluyor.
  String title = 'Tarih Seçin',
  Future<Set<int>> Function(int year, int month)? markedDays,

  /// Verilirse takvimin altında bu yazıyla düğme çıkar; basılınca
  /// [kNoDatePicked] döner.
  String? noDateLabel,
}) {
  final now = DateTime.now();
  final init = initialDate ?? now;
  final fromYear = firstYear ?? now.year - 5;
  final toYear = lastYear ?? now.year + 5;
  var year = init.year.clamp(fromYear, toYear);
  var month = init.month;
  final selected = DateTime(init.year, init.month, init.day);

  var loadedKey = '';
  Future<Set<int>> marks = Future.value(const <int>{});

  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final key = '$year-$month';
        if (markedDays != null && key != loadedKey) {
          loadedKey = key;
          marks = markedDays(year, month);
        }
        final first = DateTime(year, month, 1);
        final daysInMonth = DateTime(year, month + 1, 0).day;
        final lead = first.weekday - 1; // Pazartesi başlangıçlı

        Widget dropdown<T>({
          required T value,
          required List<T> items,
          required String Function(T) label,
          required ValueChanged<T> onChanged,
        }) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white24),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isExpanded: true,
                dropdownColor: const Color(0xFF1E293B),
                menuMaxHeight: 320,
                icon: const Icon(
                  Icons.keyboard_arrow_down,
                  color: Colors.white70,
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                items: [
                  for (final i in items)
                    DropdownMenuItem<T>(value: i, child: Text(label(i))),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => onChanged(v));
                },
              ),
            ),
          );
        }

        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E293B), Color(0xFF064E3B)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black54,
                  blurRadius: 15,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                // Başlık yok: ay / yıl listeleri en üstte.
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: dropdown<int>(
                          value: month,
                          items: List.generate(12, (i) => i + 1),
                          label: (m) => _months[m - 1],
                          onChanged: (m) => month = m,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: dropdown<int>(
                          value: year,
                          items: [for (var y = toYear; y >= fromYear; y--) y],
                          label: (y) => '$y',
                          onChanged: (y) => year = y,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (final w in _weekdays)
                        Expanded(
                          child: Text(
                            w,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<Set<int>>(
                    future: marks,
                    builder: (context, snap) {
                      final marked = snap.data ?? const <int>{};
                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                            ),
                        itemCount: lead + daysInMonth,
                        itemBuilder: (context, index) {
                          if (index < lead) return const SizedBox.shrink();
                          final day = index - lead + 1;
                          final date = DateTime(year, month, day);
                          final isSelected = date == selected;
                          final isToday =
                              date == DateTime(now.year, now.month, now.day);
                          return InkWell(
                            // Güne dokunmak seçer ve kapatır.
                            onTap: () => Navigator.pop(ctx, date),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? _accent
                                    : Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(8),
                                border: isSelected
                                    ? Border.all(color: Colors.white)
                                    : (isToday
                                          ? Border.all(
                                              color: _accent.withValues(
                                                alpha: 0.7,
                                              ),
                                            )
                                          : null),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$day',
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : Colors.white70,
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: marked.contains(day)
                                          ? (isSelected ? Colors.white : _dot)
                                          : Colors.transparent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  if (noDateLabel != null) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(ctx, kNoDatePicked),
                        icon: const Icon(Icons.event_busy_rounded, size: 20),
                        label: Text(
                          noDateLabel,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Uygulamanın standart saat girişi: maç takvimindeki gibi "SS:DD" yazılır
/// (Material saat kadranı kullanılmaz). Vazgeçilirse null.
Future<TimeOfDay?> showAppTimeInput({
  required BuildContext context,
  TimeOfDay? initial,
  String title = 'Saat',
}) async {
  String two(int v) => v.toString().padLeft(2, '0');
  final t = await showAdminTextInputDialog(
    context: context,
    title: title,
    icon: Icons.schedule_rounded,
    label: 'Saat (SS:DD)',
    fieldIcon: Icons.schedule_rounded,
    initialValue: initial == null
        ? ''
        : '${two(initial.hour)}:${two(initial.minute)}',
    hint: '20:00',
    keyboardType: TextInputType.datetime,
    confirmLabel: 'TAMAM',
    validator: (v) =>
        parseAppTime(v) == null ? 'Saat formatı hatalı! (SS:DD)' : null,
  );
  return t == null ? null : parseAppTime(t);
}

/// "20:00", "9.30" → saat; geçersizse null.
TimeOfDay? parseAppTime(String v) {
  final m = RegExp(r'^(\d{1,2})[:.](\d{2})$').firstMatch(v.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return null;
  return TimeOfDay(hour: h, minute: mi);
}
