import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/standings_rules.dart';
import '../../../core/utils/db_error_text.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';

/// Ligden çekilme seçenekleri (veritabanı anahtarı, başlık, açıklama).
const _kModes = <(String, String, String)>[
  (
    'keep',
    'Oynanan Maçlar Kalsın',
    'Oynanmış maçların sonucu ve istatistiği geçerli kalır. Kalan maçlar '
        'rakiplere 3–0 hükmen yazılır. Takım puan durumunda en altta '
        '"Çekildi" olarak görünür.',
  ),
  (
    'annul',
    'Tüm Maçları İptal Et',
    'Takımın oynanmış ve kalan bütün maçları iptal edilir; puan ve '
        'istatistiğe sayılmaz. Takım puan durumundan çıkar.',
  ),
];

/// Takımı sezondan (ligden) çekme penceresi; admin, kurucu başkan ve
/// takımın bölge sorumlusu. Takım zaten
/// çekilmişse geri alma gösterilir. Bir şey değiştiyse true döner.
Future<bool> showTeamWithdrawDialog(
  BuildContext context, {
  required String seasonId,
  required String teamId,
  required String teamName,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _TeamWithdrawDialog(
      seasonId: seasonId,
      teamId: teamId,
      teamName: teamName,
    ),
  );
  if (ok == true) await WithdrawnTeams.load();
  return ok == true;
}

class _TeamWithdrawDialog extends StatefulWidget {
  const _TeamWithdrawDialog({
    required this.seasonId,
    required this.teamId,
    required this.teamName,
  });

  final String seasonId;
  final String teamId;
  final String teamName;

  @override
  State<_TeamWithdrawDialog> createState() => _TeamWithdrawDialogState();
}

class _TeamWithdrawDialogState extends State<_TeamWithdrawDialog> {
  final _note = TextEditingController();
  Map<String, dynamic>? _info;
  String _mode = 'keep';
  bool _busy = false;
  bool _confirm = false;
  String? _error;

  SupabaseClient get _db => Supabase.instance.client;
  Map<String, dynamic> get _params => {
    'p_season': widget.seasonId,
    'p_team': widget.teamId,
  };

  bool get _withdrawn => _info?['withdrawn_at'] != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _db.rpc('team_withdraw_preview', params: _params);
      if (!mounted) return;
      setState(() => _info = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorText(e));
    }
  }

  Future<void> _run({bool undo = false}) async {
    if (!undo && !_confirm) {
      setState(() => _error = 'Onay kutusunu işaretleyin.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (undo) {
        await _db.rpc('team_withdraw_undo', params: _params);
      } else {
        final note = _note.text.trim();
        await _db.rpc(
          'team_withdraw',
          params: {
            ..._params,
            'p_mode': _mode,
            'p_note': ?(note.isEmpty ? null : note),
          },
        );
      }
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

  int _n(String k) => (_info?[k] as num?)?.toInt() ?? 0;

  Widget _option((String, String, String) o) {
    final sel = _mode == o.$1;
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
          onTap: _busy ? null : () => setState(() => _mode = o.$1),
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

  static const _muted = TextStyle(
    color: kAdminMuted,
    fontSize: 12.5,
    height: 1.35,
  );

  List<Widget> _form() {
    final keep = _mode == 'keep';
    final summary = keep
        ? '${_n('remaining')} kalan maç rakiplere 3–0 hükmen yazılır; '
              '${_n('played')} oynanmış maç geçerli kalır.'
        : '${_n('remaining') + _n('played')} maç iptal edilir '
              '(${_n('played')} oynanmış, ${_n('remaining')} kalan).';
    return [
      for (final o in _kModes) _option(o),
      const SizedBox(height: 2),
      Text(
        '$summary ${_n('roster')} futbolcu kadrodan çıkar ve serbest kalır. '
        'Maç bildirimi gönderilmez.',
        style: _muted,
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _note,
        enabled: !_busy,
        maxLength: 200,
        maxLines: 2,
        minLines: 1,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          labelText: 'Not (isteğe bağlı)',
          hintText: 'Örn. Takım ligden çekildi',
          labelStyle: const TextStyle(color: kAdminMuted),
          hintStyle: const TextStyle(color: Colors.white38),
          counterStyle: const TextStyle(color: Colors.white38),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      CheckboxListTile(
        value: _confirm,
        onChanged: _busy ? null : (v) => setState(() => _confirm = v ?? false),
        activeColor: kAdminAccent,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          '${widget.teamName} ligden çekilsin',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final loading = _info == null && _error == null;
    final keepDone = _info?['mode'] == 'keep';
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
                  icon: Icons.logout_rounded,
                  title: 'Ligden Çekildi',
                  subtitle: widget.teamName,
                ),
                const SizedBox(height: 12),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_withdrawn)
                  Text(
                    keepDone
                        ? 'Takım ligden çekildi: oynanan maçlar geçerli, kalan '
                              'maçlar rakiplere 3–0 hükmen yazıldı.'
                        : 'Takım ligden çekildi: tüm maçları iptal edildi.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  )
                else if (_info != null)
                  ..._form(),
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
                if (!loading && _info != null) ...[
                  const SizedBox(height: 12),
                  if (_withdrawn) ...[
                    AdminPrimaryButton(
                      label: 'Çekilmeyi Geri Al',
                      busy: _busy,
                      onPressed: () => _run(undo: true),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Maçlar ve kadro çekilmeden önceki haline döner '
                      '(sonradan elle değiştirilen maçlara dokunulmaz).',
                      style: _muted,
                    ),
                  ] else
                    AdminPrimaryButton(
                      label: 'Ligden Çek',
                      busy: _busy,
                      onPressed: () => _run(),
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
