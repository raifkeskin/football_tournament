import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../auth/widgets/phone_input.dart';
import 'team_adoption.dart';

/// Telefon şeridinin rengi (kadro bandı, liste, ana sayfa kartı).
const kPhoneAmber = Color(0xFFFBBF24);

/// Kadronun telefon numaraları (takım sorumlusu ve üstü): numarası olmayan /
/// geçersiz olanlar üstte, "Rehberden" ile telefonun rehberinden kişi seçilip
/// numara eklenir. Uygulamaya kayıtlı futbolcunun numarası değiştirilemez
/// (sunucu `team_set_player_phone` da reddeder).
Future<void> showTeamPhonesDialog({
  required BuildContext context,
  required String seasonId,
  required String teamId,
  required String title,
  TeamAdoption? initial,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PhonesDialog(
      seasonId: seasonId,
      teamId: teamId,
      title: title,
      initial: initial ?? TeamAdoption.cached(seasonId, teamId),
    ),
  );
}

/// Sorumlunun kayıtsız futbolcuya numara eklemesi: mobilde önce rehber
/// açılır, seçilen numarayla onay penceresi gelir; web'de numara elle
/// yazılır. Kaydedilirse true (kadro bandı ve ana sayfa kartı yenilenir).
Future<bool> addTeamPlayerPhone(
  BuildContext context, {
  required String seasonId,
  required String teamId,
  required TeamAdoptionPlayer player,
}) async {
  String? number;
  String? contactName;
  if (!kIsWeb) {
    final picked = await _pickContact();
    if (picked == null) return false; // vazgeçti
    number = picked.$1;
    contactName = picked.$2;
  }
  if (!context.mounted) return false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _PhoneEditDialog(
      seasonId: seasonId,
      teamId: teamId,
      player: player,
      initialNumber: number,
      contactName: contactName,
    ),
  );
  if (saved == true) TeamAdoption.changes.value++;
  return saved == true;
}

class _PhonesDialog extends StatefulWidget {
  const _PhonesDialog({
    required this.seasonId,
    required this.teamId,
    required this.title,
    this.initial,
  });

  final String seasonId;
  final String teamId;
  final String title;
  final TeamAdoption? initial;

  @override
  State<_PhonesDialog> createState() => _PhonesDialogState();
}

class _PhonesDialogState extends State<_PhonesDialog> {
  TeamAdoption? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _data = widget.initial;
    _reload();
  }

  Future<void> _reload() async {
    final a = await TeamAdoption.load(widget.seasonId, widget.teamId);
    if (!mounted) return;
    setState(() {
      _data = a ?? _data;
      _loading = false;
    });
  }

  /// Mobilde önce rehber açılır; seçilen numarayla onay penceresi gelir.
  /// Web'de (rehber yok) numara elle yazılır.
  Future<void> _add(TeamAdoptionPlayer p) async {
    final saved = await addTeamPlayerPhone(
      context,
      seasonId: widget.seasonId,
      teamId: widget.teamId,
      player: p,
    );
    if (saved && mounted) await _reload();
  }

  Widget _group(String label, {Color color = kAdminMuted}) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _addButton(TeamAdoptionPlayer p) => SizedBox(
    height: 32,
    child: FilledButton.icon(
      onPressed: () => _add(p),
      style: FilledButton.styleFrom(
        backgroundColor: kPhoneAmber,
        foregroundColor: const Color(0xFF3A2A04),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
      ),
      icon: Icon(kIsWeb ? Icons.add_call : Icons.contacts_rounded, size: 16),
      label: Text(kIsWeb ? 'Ekle' : 'Rehberden'),
    ),
  );

  Widget _changeButton(TeamAdoptionPlayer p) => SizedBox(
    height: 32,
    child: TextButton(
      onPressed: () => _add(p),
      style: TextButton.styleFrom(
        foregroundColor: kPhoneAmber,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
      ),
      child: const Text('Değiştir'),
    ),
  );

  Widget _row(TeamAdoptionPlayer p, {required bool first}) {
    Widget? trailing;
    String? sub;
    Color subColor = kAdminMuted;
    if (!p.phoneOk) {
      if (p.phoneEditable) {
        trailing = _addButton(p);
        if (p.hasPhone) {
          sub = 'Numara geçersiz';
          subColor = kPhoneAmber;
        }
      } else {
        sub = 'Uygulamada · numarasını kendisi günceller';
      }
    } else if (p.phoneEditable && p.verified) {
      // Kimliği onaylı (mavi / turuncu tik): numara değişmez.
      sub = 'Kimliği onaylı · numara değişmez';
    } else if (p.phoneEditable) {
      trailing = _changeButton(p);
      sub = 'Uygulamada değil';
    } else {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Uygulamada',
            style: TextStyle(
              color: kAdminAccent,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.lock_outline_rounded, size: 15, color: kAdminMuted),
        ],
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        border: first
            ? null
            : Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
              ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  p.name.isEmpty ? 'Futbolcu' : p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (sub != null)
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: subColor, fontSize: 11.5),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  Widget _list(List<TeamAdoptionPlayer> people) => Container(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
    ),
    child: Column(
      children: [
        for (var i = 0; i < people.length; i++) _row(people[i], first: i == 0),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    int byName(TeamAdoptionPlayer a, TeamAdoptionPlayer b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    final missing =
        [
          for (final p in data?.players ?? const <TeamAdoptionPlayer>[])
            if (!p.phoneOk) p,
        ]..sort((a, b) {
          // Eklenebilenler üstte, kayıtlı (kendisi güncelleyecek) olanlar altta.
          if (a.phoneEditable != b.phoneEditable) {
            return a.phoneEditable ? -1 : 1;
          }
          return byName(a, b);
        });
    final ok =
        [
          for (final p in data?.players ?? const <TeamAdoptionPlayer>[])
            if (p.phoneOk) p,
        ]..sort((a, b) {
          if (a.phoneEditable != b.phoneEditable) {
            return a.phoneEditable ? -1 : 1;
          }
          return byName(a, b);
        });
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(context),
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: adminDialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.only(right: 40),
                child: Text(
                  'Telefon numaraları',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (widget.title.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 40),
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                ),
              if (data == null)
                SizedBox(
                  height: 140,
                  child: Center(
                    child: _loading
                        ? const CircularProgressIndicator()
                        : const Text(
                            'Liste okunamadı.',
                            style: TextStyle(color: kAdminMuted),
                          ),
                  ),
                )
              else ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '%${data.phonePercent}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AdoptionBar(
                        percent: data.phonePercent,
                        height: 8,
                        color: kPhoneAmber,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${data.phoneOk} / ${data.total}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    kIsWeb
                        ? 'Ekle ile futbolcunun cep numarasını yazarsın. '
                              'Numara yalnız yetkililere görünür; uygulamaya '
                              'kayıtlı futbolcunun numarası değiştirilemez.'
                        : 'Rehberden, telefonundaki rehberi açar; seçtiğin '
                              'kişinin numarası futbolcuya eklenir. Numara '
                              'yalnız yetkililere görünür; uygulamaya kayıtlı '
                              'futbolcunun numarası değiştirilemez.',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      if (missing.isNotEmpty) ...[
                        _group(
                          'TELEFONU YOK · ${missing.length}',
                          color: kPhoneAmber,
                        ),
                        _list(missing),
                      ],
                      if (ok.isNotEmpty) ...[
                        _group('TELEFONU KAYITLI · ${ok.length}'),
                        _list(ok),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Rehberden kişi seçer: (numara, kişinin adı); vazgeçilirse ya da açılamazsa
/// null. Birden çok numarası olan kişide telefon hangi numara olduğunu sorar.
Future<(String, String?)?> _pickContact() async {
  try {
    final c = await FlutterNativeContactPicker().selectPhoneNumber();
    final n = c?.selectedPhoneNumber ?? c?.phoneNumbers?.firstOrNull;
    if (n == null || n.trim().isEmpty) return null;
    final name = (c?.fullName ?? '').trim();
    return (n, name.isEmpty ? null : name);
  } catch (_) {
    // Rehber açılamadı (izin yok vb.): numara elle yazılsın.
    return ('', null);
  }
}

/// Numara ekle / değiştir onayı: rehberden gelen numara düzenlenebilir;
/// isteğe bağlı kaydedince WhatsApp daveti.
class _PhoneEditDialog extends StatefulWidget {
  const _PhoneEditDialog({
    required this.seasonId,
    required this.teamId,
    required this.player,
    this.initialNumber,
    this.contactName,
  });

  final String seasonId;
  final String teamId;
  final TeamAdoptionPlayer player;
  final String? initialNumber;
  final String? contactName;

  @override
  State<_PhoneEditDialog> createState() => _PhoneEditDialogState();
}

class _PhoneEditDialogState extends State<_PhoneEditDialog> {
  final _phone = TextEditingController();
  String? _contactName;
  bool _invite = true;
  bool _busy = false;
  String? _error;

  String get _raw10 => normalizePhoneToRaw10(_phone.text);
  bool get _valid => RegExp(r'^5\d{9}$').hasMatch(_raw10);

  @override
  void initState() {
    super.initState();
    _setNumber(widget.initialNumber);
    _contactName = widget.contactName;
  }

  void _setNumber(String? n) {
    final raw = normalizePhoneToRaw10(n ?? '');
    _phone.text = raw.isEmpty ? '' : PhoneMaskFormatter.formatFromRaw(raw);
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _repick() async {
    final picked = await _pickContact();
    if (picked == null || picked.$1.isEmpty || !mounted) return;
    setState(() {
      _setNumber(picked.$1);
      _contactName = picked.$2;
      _error = null;
    });
  }

  String _errorText(String code) => switch (code) {
    'registered' =>
      'Futbolcu uygulamaya kayıtlı; numarasını yalnız kendisi değiştirebilir.',
    'phone_taken' => 'Bu numara başka bir futbolcuya kayıtlı.',
    'verified' =>
      'Kimliği onaylı futbolcunun numarası değiştirilemez; turnuva '
          'sorumlusuyla görüşün.',
    'invalid' => 'Geçerli bir cep numarası yaz (5XX XXX XX XX).',
    'not_in_roster' => 'Futbolcu artık bu takımın kadrosunda değil.',
    'forbidden' => 'Bu takımın numaralarını değiştirme yetkin yok.',
    _ => 'Numara kaydedilemedi.',
  };

  Future<void> _save() async {
    if (!_valid || _busy) {
      if (!_valid) setState(() => _error = _errorText('invalid'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    try {
      final r = await Supabase.instance.client.rpc(
        'team_set_player_phone',
        params: {
          'p_season_id': widget.seasonId,
          'p_team_id': widget.teamId,
          'p_player_id': widget.player.id,
          'p_phone': _raw10,
        },
      );
      final m = r is Map ? r : const {};
      if (m['ok'] != true) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = _errorText((m['error'] ?? '').toString());
          });
        }
        return;
      }
      final linked = m['linked'] == true;
      if (mounted) nav.pop(true);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            linked
                ? '${widget.player.name}: numara kaydedildi; bu numarayla '
                      'açılmış hesap futbolcuya bağlandı.'
                : '${widget.player.name}: numara kaydedildi.',
          ),
        ),
      );
      // Hesap bağlandıysa zaten uygulamada: davet gerekmez.
      if (_invite && !linked) {
        try {
          await sendTeamPlayerInvite(
            seasonId: widget.seasonId,
            teamId: widget.teamId,
            playerId: widget.player.id,
            playerName: widget.player.name,
          );
        } catch (_) {
          // Davet açılamadı: numara kaydedildi, davet listeden yapılabilir.
        }
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final change = p.hasPhone;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: AdminDialogCloseOverlay(
        onClose: () => Navigator.pop(context),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: adminDialogDecoration(),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 40),
                  child: Text(
                    change ? 'Numarayı Değiştir' : 'Numara Ekle',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 40),
                  child: Text(
                    'Futbolcu: ${p.name.isEmpty ? 'Futbolcu' : p.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                  ),
                ),
                if (_contactName != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.contacts_rounded,
                          size: 18,
                          color: kAdminMuted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Rehberdeki kişi: $_contactName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [PhoneMaskFormatter()],
                        autofocus: _phone.text.isEmpty,
                        onChanged: (_) => setState(() {
                          _error = null;
                        }),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        cursorColor: kPhoneAmber,
                        decoration: adminInputDecoration(
                          hint: '(5XX) XXX XX XX',
                          icon: Icons.phone_rounded,
                        ).copyWith(prefixText: '0 '),
                      ),
                    ),
                    if (!kIsWeb) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _repick,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.contacts_rounded, size: 18),
                          label: const Text('Rehber'),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: _invite,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _invite = v ?? false),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: kAdminAccent,
                  title: const Text(
                    'Kaydedince WhatsApp ile uygulamaya davet et',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFF87171),
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: _busy || !_valid ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: kPhoneAmber,
                      foregroundColor: const Color(0xFF3A2A04),
                      disabledBackgroundColor: kPhoneAmber.withValues(
                        alpha: 0.35,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF3A2A04),
                            ),
                          )
                        : const Text('Numarayı Kaydet'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
