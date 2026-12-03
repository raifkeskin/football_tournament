import 'package:flutter/material.dart';

import '../../../core/widgets/admin_form.dart';

/// Erteleme nedenleri (not 38): veritabanı anahtarı → ad.
const kPostponeReasons = <(String, String)>[
  ('weather', 'Hava durumu'),
  ('pitch', 'Saha'),
  ('team_request', 'Takım talebi'),
  ('other', 'Diğer'),
];

/// "Hava durumu" … "Diğer"de açıklama (yoksa "Diğer"); neden yoksa null.
String? postponeReasonLabel(String? reason, String? note) {
  if (reason == null || reason.isEmpty) return null;
  if (reason == 'other') {
    final n = (note ?? '').trim();
    return n.isEmpty ? 'Diğer' : n;
  }
  for (final r in kPostponeReasons) {
    if (r.$1 == reason) return r.$2;
  }
  return null;
}

/// Seçilen erteleme nedeni (null: belirtilmedi).
class PostponeReason {
  const PostponeReason(this.reason, this.note);

  final String? reason;
  final String? note;
}

/// Neden çipleri + "Diğer"de kısa açıklama. Pencerelerin içinde kullanılır.
class PostponeReasonPicker extends StatefulWidget {
  const PostponeReasonPicker({super.key, required this.onChanged});

  final ValueChanged<PostponeReason> onChanged;

  @override
  State<PostponeReasonPicker> createState() => _PostponeReasonPickerState();
}

class _PostponeReasonPickerState extends State<PostponeReasonPicker> {
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged(
    PostponeReason(
      _reason,
      _reason == 'other' && _note.text.trim().isNotEmpty
          ? _note.text.trim()
          : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Neden · isteğe bağlı',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final r in kPostponeReasons)
              ChoiceChip(
                label: Text(r.$2),
                selected: _reason == r.$1,
                onSelected: (on) {
                  setState(() => _reason = on ? r.$1 : null);
                  _emit();
                },
              ),
          ],
        ),
        if (_reason == 'other') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLength: 60,
            onChanged: (_) => _emit(),
            style: const TextStyle(color: Colors.white),
            decoration: adminInlineInputDecoration(
              hint: 'Kısa açıklama (ör. Bayram tatili)',
            ).copyWith(counterText: ''),
          ),
        ],
      ],
    );
  }
}

/// Tek başına neden penceresi (fikstürde uzun basma). Vazgeçilirse null.
Future<PostponeReason?> showPostponeReasonDialog(BuildContext context) {
  var picked = const PostponeReason(null, null);
  return showDialog<PostponeReason>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF13203A),
      title: const Text(
        'Maçı Ertele',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
      ),
      content: PostponeReasonPicker(onChanged: (r) => picked = r),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('VAZGEÇ'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, picked),
          child: const Text('DEVAM'),
        ),
      ],
    ),
  );
}
