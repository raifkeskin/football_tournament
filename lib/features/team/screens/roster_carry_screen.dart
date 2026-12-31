import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';

/// Kadro Taşı (faz 1): takımın önceki bir sezondaki kadrosundan seçilen
/// futbolcular bu sezonun kadrosuna alınır. Hepsi seçili gelir; gelmeyecek
/// olanların işareti kaldırılır.
///
/// Kurallar sunucuda (`roster_carry_preview` / `roster_carry`): boş kadroya
/// her zaman; dolu kadroya, takım maç oynadıysa yalnız transfer döneminde.
/// Takım sorumlusu turnuva ayarına göre: Kapalı → ekran açılmaz, Onaylı →
/// tek talep (bölge sorumlusu onayı), Onaysız → doğrudan.
class RosterCarryScreen extends StatefulWidget {
  const RosterCarryScreen({
    super.key,
    required this.seasonId,
    required this.teamId,
    required this.teamName,
  });

  final String seasonId;
  final String teamId;
  final String teamName;

  /// Taşıma yapıldıysa (ya da talep gönderildiyse) true döner.
  static Future<bool?> open(
    BuildContext context, {
    required String seasonId,
    required String teamId,
    required String teamName,
  }) => Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      settings: const RouteSettings(name: 'RosterCarryScreen'),
      builder: (_) => RosterCarryScreen(
        seasonId: seasonId,
        teamId: teamId,
        teamName: teamName,
      ),
    ),
  );

  @override
  State<RosterCarryScreen> createState() => _RosterCarryScreenState();
}

class _CarrySource {
  _CarrySource(Map m)
    : id = '${m['season_id']}',
      league = '${m['league_name'] ?? ''}',
      season = '${m['season_name'] ?? ''}',
      count = (m['count'] as num?)?.toInt() ?? 0;

  final String id;
  final String league;
  final String season;
  final int count;

  String get label => '$league · $season';
}

class _CarryRow {
  _CarryRow(Map m)
    : id = '${m['player_id']}',
      name = '${m['name'] ?? ''} ${m['surname'] ?? ''}'.trim(),
      position = (m['position'] as String?)?.trim(),
      jersey = (m['jersey'] as num?)?.toInt(),
      jerseyTaken = m['jersey_taken'] == true,
      captain = (m['captain'] as num?)?.toInt(),
      status = '${m['status'] ?? 'ok'}',
      note = (m['note'] as String?)?.trim();

  final String id;
  final String name;
  final String? position;
  final int? jersey;
  final bool jerseyTaken;
  final int? captain;
  final String status;
  final String? note;

  bool get ok => status == 'ok' || status == 'quota';

  /// Admin yaş kuralı / kimlik engelini aşabilir (veritabanıyla aynı).
  bool selectable(bool admin) =>
      ok || (admin && (status == 'age' || status == 'kimlik'));
}

class _RosterCarryScreenState extends State<RosterCarryScreen> {
  final _sb = Supabase.instance.client;

  static const _amber = Color(0xFFFBBF24);
  static const _muted = Color(0xFF94A3B8);
  static const _line = Color(0xFF1E293B);

  List<_CarrySource> _sources = const [];
  _CarrySource? _source;
  List<_CarryRow> _rows = const [];
  final Set<String> _sel = {};
  bool _keepNumbers = true;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool _admin = false;
  bool _direct = false;
  bool _allowed = true;
  bool _pending = false;
  String? _reason;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  Future<void> _loadSources() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _sb.rpc(
        'roster_carry_sources',
        params: {'p_season_id': widget.seasonId, 'p_team_id': widget.teamId},
      );
      final list = [
        for (final x in (r as List? ?? const []))
          if (x is Map) _CarrySource(x),
      ];
      if (!mounted) return;
      _sources = list;
      if (list.isEmpty) {
        await _loadPreview(null);
      } else {
        await _loadPreview(list.first);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(e);
      });
    }
  }

  Future<void> _loadPreview(_CarrySource? src) async {
    setState(() {
      _loading = true;
      _error = null;
      _source = src;
    });
    try {
      final r = await _sb.rpc(
        'roster_carry_preview',
        params: {
          'p_season_id': widget.seasonId,
          'p_team_id': widget.teamId,
          'p_source_id': src?.id,
        },
      );
      final m = r is Map ? r : const {};
      final rows = [
        for (final x in (m['rows'] as List? ?? const []))
          if (x is Map) _CarryRow(x),
      ];
      if (!mounted) return;
      setState(() {
        _admin = m['admin'] == true;
        _direct = m['direct'] == true;
        _allowed = m['allowed'] != false;
        _pending = m['pending'] == true;
        _reason = (m['reason'] as String?)?.trim();
        _rows = rows;
        _sel
          ..clear()
          ..addAll(rows.where((x) => x.ok).map((x) => x.id));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(e);
      });
    }
  }

  Future<void> _pickSource() async {
    if (_sources.length < 2) return;
    final picked = await showAdminPopup<_CarrySource>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(30, 4, 30, 12),
            child: Text(
              'Kaynak Kadro',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final s in _sources)
            InkWell(
              onTap: () => Navigator.pop(ctx, s),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Colors.white12)),
                ),
                child: Row(
                  children: [
                    Icon(
                      s.id == _source?.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: s.id == _source?.id
                          ? kAdminAccent
                          : Colors.white54,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${s.count} futbolcu',
                            style: const TextStyle(color: _muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked != null && picked.id != _source?.id) {
      await _loadPreview(picked);
    }
  }

  bool get _blocked => _pending || (!_allowed && !_admin);

  Future<void> _submit() async {
    final n = _sel.length;
    if (n == 0 || _busy || _blocked || _source == null) return;
    final skipped = _rows.where((r) => !r.selectable(_admin)).length;
    final numberless = _keepNumbers
        ? _rows.where((r) => _sel.contains(r.id) && r.jerseyTaken).length
        : 0;
    final lines = <String>[
      if (_keepNumbers)
        numberless > 0
            ? 'Forma numaraları korunur; numarası dolu olan $numberless kişi '
                  'numarasız eklenir.'
            : 'Forma numaraları korunur.'
      else
        'Futbolcular numarasız eklenir.',
      'Kaptan ve yardımcı kaptan, bu sezon o görevde kimse yoksa gelir.',
      'Sağlık beyanı yeni sezon için futbolculardan yeniden istenir.',
      if (skipped > 0) '$skipped kişi taşınamaz (listede sarı yazılı).',
      if (!_direct) 'Talep bölge sorumlusunun onayına gider.',
    ];
    final ok = await showAdminConfirmDialog(
      context: context,
      title: '$n futbolcu taşınsın mı?',
      message: lines.join('\n\n'),
      confirmLabel: _direct ? 'TAŞI' : 'TALEP GÖNDER',
      destructive: false,
      icon: Icons.drive_file_move_rounded,
      cancelLabel: 'VAZGEÇ',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await _sb.rpc(
        'roster_carry',
        params: {
          'p_season_id': widget.seasonId,
          'p_team_id': widget.teamId,
          'p_source_id': _source!.id,
          'p_player_ids': _sel.toList(),
          'p_keep_numbers': _keepNumbers,
        },
      );
      final m = r is Map ? r : const {};
      if (!mounted) return;
      if (m['status'] == 'pending') {
        await showAdminInfoDialog(
          context: context,
          title: 'Onaya gönderildi',
          message:
              '$n futbolcuyu taşıma talebiniz bölge sorumlusunun onayına '
              'gönderildi. Onaylanınca kadroya işlenecek.',
          icon: Icons.hourglass_top_rounded,
          iconColor: const Color(0xFFF59E0B),
        );
      } else {
        final added = (m['added'] as num?)?.toInt() ?? 0;
        final skippedNames = [
          for (final x in (m['skipped'] as List? ?? const [])) '$x',
        ];
        await showAdminInfoDialog(
          context: context,
          title: '$added futbolcu taşındı',
          message: skippedNames.isEmpty
              ? 'Kadro güncellendi.'
              : 'Taşınamayanlar:\n${skippedNames.join('\n')}',
          icon: Icons.check_circle_outline_rounded,
          iconColor: kAdminAccent,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await showAdminInfoDialog(
        context: context,
        title: 'Taşınamadı',
        message: friendlyErrorText(e),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _sel.length;
    return AdminPageScaffold(
      title: 'Kadro Taşı',
      body: _body(),
      bottomBar: _loading || _error != null || _rows.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF0B1222),
                  border: Border(top: BorderSide(color: _line)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$n / ${_rows.where((r) => r.selectable(_admin)).length} '
                      'seçili',
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    AdminPrimaryButton(
                      label: n == 0
                          ? 'Futbolcu Seç'
                          : _direct
                          ? '$n Futbolcuyu Taşı'
                          : '$n Futbolcu İçin Talep Gönder',
                      busy: _busy,
                      onPressed: n == 0 || _blocked ? null : _submit,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _message(_error!, retry: true);
    }
    if (_sources.isEmpty) {
      return _message(
        '${widget.teamName} takımının önceki sezonlarda kadrosu yok. '
        'Futbolcuları Futbolcu Ekle ile ekleyebilirsin.',
      );
    }
    final selectable = _rows.where((r) => r.selectable(_admin)).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'KAYNAK KADRO',
            style: TextStyle(
              color: _muted.withValues(alpha: 0.9),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
        ),
        InkWell(
          onTap: _sources.length > 1 ? _pickSource : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _source?.label ?? '',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.teamName} · ${_source?.count ?? 0} futbolcu',
                        style: const TextStyle(color: _muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (_sources.length > 1)
                  const Icon(Icons.unfold_more_rounded, color: Colors.white70),
              ],
            ),
          ),
        ),
        if (_pending)
          _warn(
            'Onay bekleyen bir kadro taşıma talebin var. Sonuçlanınca yeniden '
            'taşıyabilirsin.',
          )
        else if (!_allowed)
          _warn(
            (_reason ?? 'Bu kadroya taşıma yapılamaz.') +
                (_admin ? ' Admin olarak yine de taşıyabilirsin.' : ''),
          ),
        const Divider(height: 1, color: _line),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _sel
                        ..clear()
                        ..addAll(selectable.map((r) => r.id));
                    }),
                    child: Text(
                      'Tümünü Seç',
                      style: TextStyle(color: kAdminAccent),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(_sel.clear),
                    child: const Text(
                      'Seçimi Temizle',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Forma No',
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  Switch.adaptive(
                    value: _keepNumbers,
                    activeTrackColor: kAdminAccent,
                    onChanged: (v) => setState(() => _keepNumbers = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _line),
        for (final r in _rows) _row(r),
      ],
    );
  }

  Widget _row(_CarryRow r) {
    final can = r.selectable(_admin);
    final on = _sel.contains(r.id);
    final warn = r.status != 'ok';
    final sub = [
      if ((r.position ?? '').isNotEmpty) r.position!,
      if (r.captain == 1) 'Kaptan',
      if (r.captain == 2) 'Yardımcı kaptan',
    ].join(' · ');
    return Opacity(
      opacity: can ? 1 : 0.5,
      child: InkWell(
        onTap: can
            ? () => setState(() => on ? _sel.remove(r.id) : _sel.add(r.id))
            : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: on ? kAdminAccent.withValues(alpha: 0.07) : null,
            border: const Border(bottom: BorderSide(color: _line)),
          ),
          child: Row(
            children: [
              Icon(
                on
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                color: on ? kAdminAccent : Colors.white38,
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 28,
                child: Text(
                  _keepNumbers && r.jersey != null ? '${r.jersey}' : '–',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: r.jerseyTaken && _keepNumbers ? _amber : _muted,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (warn && (r.note ?? '').isNotEmpty)
                      Text(
                        r.note!,
                        style: const TextStyle(color: _amber, fontSize: 12.5),
                      )
                    else if (sub.isNotEmpty)
                      Text(
                        sub,
                        style: const TextStyle(color: _muted, fontSize: 12.5),
                      ),
                    if (r.jerseyTaken && _keepNumbers && can)
                      const Text(
                        'Numara bu sezon dolu; numarasız eklenir',
                        style: TextStyle(color: _amber, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _warn(String text) => Container(
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _amber.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _amber.withValues(alpha: 0.4)),
    ),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.35),
    ),
  );

  Widget _message(String text, {bool retry = false}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 15, height: 1.4),
          ),
          if (retry) ...[
            const SizedBox(height: 14),
            AdminSecondaryButton(label: 'TEKRAR DENE', onPressed: _loadSources),
          ],
        ],
      ),
    ),
  );
}
