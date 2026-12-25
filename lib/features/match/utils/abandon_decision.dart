import 'package:flutter/material.dart';

import '../../../core/services/service_locator.dart';
import '../../../core/utils/db_error_text.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_date_picker.dart';
import '../models/match.dart';

/// Yarıda kalan maçın kararları (veritabanı anahtarı, başlık, açıklama).
const _kDecisions = <(String, String, String)>[
  (
    'tescil',
    'Skor Tescil Edilir',
    'Maç bu skorla biter. Puan ve istatistik (goller, kartlar) sayılır.',
  ),
  (
    'hukmen',
    'Hükmen Galibiyet',
    'Bir takım 3–0 galip sayılır (sahadaki fark daha büyükse o skor).',
  ),
  (
    'cift_hukmen',
    'İki Takım da Hükmen Mağlup',
    'Kimse puan almaz; puan durumunda iki takıma da 0–3 mağlubiyet yazılır.',
  ),
  (
    'tekrar',
    'Maç Yeniden Oynanır',
    'Yeni tarihte 0–0 ile baştan oynanır. Bu maçın golleri sayılmaz.',
  ),
];

/// Oynanmamış maçta (başlamamış / ertelenmiş) yalnız hükmen kararları.
const _kUnplayedDecisions = <(String, String, String)>[
  (
    'hukmen',
    'Hükmen Galibiyet',
    'Maç oynanmadan bir takım 3–0 galip sayılır.',
  ),
  (
    'cift_hukmen',
    'İki Takım da Hükmen Mağlup',
    'Maç oynanmaz; kimse puan almaz, iki takıma da 0–3 mağlubiyet yazılır.',
  ),
];

/// Yarıda kalan ya da oynanmamış maç için karar penceresi (Yönetim Paneli
/// ve fikstür menüsü). Kaydedilirse true döner. Kırmızı kart ve cezalar her
/// kararda geçerlidir.
Future<bool> showAbandonDecisionDialog(
  BuildContext context, {
  required MatchModel match,
  required String homeName,
  required String awayName,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _AbandonDecisionDialog(
      match: match,
      homeName: homeName,
      awayName: awayName,
    ),
  );
  return ok == true;
}

class _AbandonDecisionDialog extends StatefulWidget {
  const _AbandonDecisionDialog({
    required this.match,
    required this.homeName,
    required this.awayName,
  });

  final MatchModel match;
  final String homeName;
  final String awayName;

  @override
  State<_AbandonDecisionDialog> createState() => _AbandonDecisionDialogState();
}

class _AbandonDecisionDialogState extends State<_AbandonDecisionDialog> {
  late String? _decision = widget.match.abandonDecision;
  late String? _winner = widget.match.abandonWinnerId;

  /// Hükmen / çift hükmende sahadaki goller istatistiğe sayılsın mı
  /// (yalnız oynanmış maçta; varsayılan evet: skor ve istatistik karışmasın).
  late bool _goalsValid = widget.match.abandonGoalsValid ?? true;

  /// Maç hiç oynanmadı (başlamamış / ertelenmiş ya da oynanmadan karar).
  bool get _unplayed => widget.match.abandonedMinute == null;
  DateTime? _date;
  TimeOfDay? _time;
  late final _note = TextEditingController(
    text: widget.match.abandonNote ?? '',
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String two(int v) => v.toString().padLeft(2, '0');

  Future<void> _pickDate() async {
    final d = await showAppDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now().add(const Duration(days: 7)),
    );
    if (!mounted || d == null || identical(d, kNoDatePicked)) return;
    setState(() => _date = d);
    final t = await showAppTimeInput(
      context: context,
      title: 'Maç Saati',
      initial: _time ?? const TimeOfDay(hour: 21, minute: 0),
    );
    if (mounted && t != null) setState(() => _time = t);
  }

  Future<void> _save({bool undo = false}) async {
    final decision = undo ? null : _decision;
    if (!undo) {
      if (decision == null) {
        setState(() => _error = 'Bir karar seçin.');
        return;
      }
      if (decision == 'hukmen' && _winner == null) {
        setState(() => _error = 'Hükmen galip takımı seçin.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ServiceLocator.matchService.decideAbandonedMatch(
        matchId: widget.match.id,
        decision: decision,
        winnerId: decision == 'hukmen' ? _winner : null,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        date: decision == 'tekrar' && _date != null
            ? '${_date!.year}-${two(_date!.month)}-${two(_date!.day)}'
            : null,
        time: decision == 'tekrar' && _time != null
            ? '${two(_time!.hour)}:${two(_time!.minute)}'
            : null,
        goalsValid:
            !_unplayed && (decision == 'hukmen' || decision == 'cift_hukmen')
            ? _goalsValid
            : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = dbErrorText(e);
        });
      }
    }
  }

  Widget _option((String, String, String) o) {
    final sel = _decision == o.$1;
    final accent = kAdminAccent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: sel
            ? accent.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _busy
              ? null
              : () => setState(() {
                  _decision = o.$1;
                  _error = null;
                }),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: sel ? accent : Colors.white.withValues(alpha: 0.10),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  sel
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 20,
                  color: sel ? accent : Colors.white38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        o.$2,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        o.$3,
                        style: const TextStyle(
                          color: kAdminMuted,
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _teamChip(String id, String name) {
    final sel = _winner == id;
    return Expanded(
      child: ChoiceChip(
        selected: sel,
        showCheckmark: false,
        label: SizedBox(
          width: double.infinity,
          child: Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        labelStyle: TextStyle(
          color: sel ? kAdminOnAccent : Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        selectedColor: kAdminAccent,
        backgroundColor: Colors.white.withValues(alpha: 0.06),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        onSelected: _busy ? null : (_) => setState(() => _winner = id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final decided = m.abandonDecision != null;
    final when = _date == null
        ? 'Tarih seç (isteğe bağlı)'
        : '${two(_date!.day)}.${two(_date!.month)}.${_date!.year}'
              '${_time == null ? '' : ' · ${two(_time!.hour)}:${two(_time!.minute)}'}';
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: Container(
        decoration: adminDialogDecoration(),
        child: AdminDialogCloseOverlay(
          onClose: () => Navigator.of(context).pop(false),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminDialogHeader(
                  icon: Icons.gavel_rounded,
                  title: _unplayed
                      ? 'Oynanmamış Maç · Hükmen Karar'
                      : 'Yarıda Kalan Maç · Karar',
                  subtitle: _unplayed
                      ? '${widget.homeName} – ${widget.awayName}'
                      : '${widget.homeName} ${m.abandonFieldHome ?? m.homeScore}'
                            ' – ${m.abandonFieldAway ?? m.awayScore} '
                            "${widget.awayName} · ${m.abandonedMinute}'"
                            '${(m.abandonReason ?? '').isEmpty ? '' : '\n${m.abandonReason}'}',
                ),
                const SizedBox(height: 12),
                for (final o in _unplayed ? _kUnplayedDecisions : _kDecisions) ...[
                  _option(o),
                  if (o.$1 == 'hukmen' && _decision == 'hukmen')
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: Row(
                        children: [
                          _teamChip(m.homeTeamId, widget.homeName),
                          const SizedBox(width: 8),
                          _teamChip(m.awayTeamId, widget.awayName),
                        ],
                      ),
                    ),
                  if (!_unplayed &&
                      (o.$1 == 'hukmen' || o.$1 == 'cift_hukmen') &&
                      _decision == o.$1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 0, 0, 10),
                      child: SwitchListTile.adaptive(
                        value: _goalsValid,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _goalsValid = v),
                        activeThumbColor: kAdminAccent,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        title: const Text(
                          'Goller Geçerli',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          _goalsValid
                              ? 'Sahadaki goller ve kartlar istatistiğe sayılır'
                                    '${o.$1 == 'cift_hukmen' ? '; skor sahadaki gibi görünür' : ''}.'
                              : 'Goller istatistiğe sayılmaz'
                                    '${o.$1 == 'cift_hukmen' ? '; skor 0–0 yazılır' : ''}.',
                          style: const TextStyle(
                            color: kAdminMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  if (o.$1 == 'tekrar' &&
                      _decision == 'tekrar' &&
                      m.abandonReplayId == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _pickDate,
                        icon: const Icon(Icons.event_rounded, size: 18),
                        label: Text(when),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          minimumSize: const Size.fromHeight(44),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 4),
                TextField(
                  controller: _note,
                  enabled: !_busy,
                  maxLength: 200,
                  maxLines: 2,
                  minLines: 1,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Karar Notu (isteğe bağlı)',
                    hintText: 'Örn. Disiplin kurulu kararı',
                    labelStyle: const TextStyle(color: kAdminMuted),
                    hintStyle: const TextStyle(color: Colors.white38),
                    counterStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const Text(
                  'Kırmızı kart ve cezalar her kararda geçerli kalır. Karar '
                  'iki takımın sorumlularına bildirilir.',
                  style: TextStyle(
                    color: kAdminMuted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFF87171),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                AdminPrimaryButton(
                  label: 'Kararı Kaydet',
                  busy: _busy,
                  onPressed: () => _save(),
                ),
                if (decided) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : () => _save(undo: true),
                    child: Text(
                      _unplayed
                          ? 'Kararı Geri Al (Maç Oynanacak)'
                          : 'Kararı Geri Al (Karar Bekliyor)',
                      style: const TextStyle(color: kAdminMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
