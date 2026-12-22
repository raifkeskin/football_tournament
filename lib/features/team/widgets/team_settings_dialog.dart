import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/instagram_handle.dart';
import '../../../core/utils/team_colors.dart';
import '../../../core/utils/team_kits.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../share/match_poster_designs.dart';

/// Takım ekranı İşlemler › Ayarlar: takım renkleri, forma tipi ve
/// Instagram adresi. [canEditName] (admin / kurucu başkan / bölge sorumlusu)
/// ise takım adı ve kısa ad da değişir; takım sorumlusunda bu alanlar
/// kilitli görünür. Kayıt sunucuda yetki denetimli: team_settings_save.
Future<bool> showTeamSettingsDialog(
  BuildContext context, {
  required String teamId,
  required bool canEditName,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  Map<String, dynamic> row;
  try {
    row = await Supabase.instance.client
        .from('teams')
        .select(
          'name, short_name, first_color, second_color, jersey_style, '
          'instagram_url',
        )
        .eq('id', teamId)
        .single();
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Takım bilgisi okunamadı.')),
    );
    return false;
  }
  if (!context.mounted) return false;
  final saved = await showAdminPopup<bool>(
    context: context,
    builder: (_) =>
        _TeamSettingsForm(teamId: teamId, row: row, canEditName: canEditName),
  );
  if (saved == true) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Takım ayarları kaydedildi.')),
    );
  }
  return saved == true;
}

class _TeamSettingsForm extends StatefulWidget {
  const _TeamSettingsForm({
    required this.teamId,
    required this.row,
    required this.canEditName,
  });

  final String teamId;
  final Map<String, dynamic> row;
  final bool canEditName;

  @override
  State<_TeamSettingsForm> createState() => _TeamSettingsFormState();
}

class _TeamSettingsFormState extends State<_TeamSettingsForm> {
  late final _name = TextEditingController(text: _s('name'));
  late final _short = TextEditingController(text: _s('short_name'));
  late final _insta = TextEditingController(
    text: () {
      final h = instagramHandle(_s('instagram_url'));
      return h == null ? '' : '@$h';
    }(),
  );
  late String? _first = _nz(_s('first_color'));
  late String? _second = _nz(_s('second_color'));
  late String? _style = _nz(_s('jersey_style'));
  bool _saving = false;
  String? _error;

  String _s(String k) => (widget.row[k] ?? '').toString().trim();
  static String? _nz(String s) => s.isEmpty ? null : s;

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    _insta.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final instaRaw = _insta.text.trim();
    final insta = instagramUrl(instaRaw);
    if (instaRaw.isNotEmpty && insta == null) {
      setState(() => _error = 'Instagram adresi geçersiz. Örn. @takimadi');
      return;
    }
    if (widget.canEditName && _name.text.trim().length < 2) {
      setState(() => _error = 'Takım adı en az 2 harf olmalı.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.rpc(
        'team_settings_save',
        params: {
          'p_team_id': widget.teamId,
          'p_first_color': _first ?? '',
          'p_second_color': _second ?? '',
          'p_jersey_style': _style ?? '',
          'p_instagram_url': insta ?? '',
          if (widget.canEditName) 'p_name': _name.text.trim(),
          if (widget.canEditName) 'p_short_name': _short.text.trim(),
        },
      );
      TeamKits.put(
        widget.teamId,
        first: _first,
        second: _second,
        style: _style,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      final t = e.toString();
      setState(() {
        _saving = false;
        _error = t.contains('forbidden')
            ? 'Bu takımın ayarlarını değiştirme yetkin yok.'
            : t.contains('bad_instagram')
            ? 'Instagram adresi geçersiz.'
            : 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.';
      });
    }
  }

  Widget _textRow({
    required IconData icon,
    required String label,
    required TextEditingController controller,
    required String hint,
    required int maxLength,
    bool enabled = true,
  }) {
    return AdminFieldRow(
      icon: icon,
      label: label,
      trailing: enabled
          ? null
          : const Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: kAdminMuted,
            ),
      child: TextField(
        controller: controller,
        enabled: enabled && !_saving,
        maxLength: maxLength,
        textCapitalization: TextCapitalization.words,
        style: TextStyle(
          color: enabled ? Colors.white : Colors.white60,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        cursorColor: kAdminAccent,
        decoration: adminInlineInputDecoration(
          hint: hint,
        ).copyWith(counterText: ''),
      ),
    );
  }

  Future<void> _pickColor(bool first) async {
    final c = await showAdminColorPicker(
      context: context,
      title: first ? 'Ana Renk' : 'İkinci Renk',
      initial: first ? _first : _second,
    );
    if (c != null) setState(() => first ? _first = c : _second = c);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Takım Ayarları',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              AdminDialogCloseButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminFormSection(
                  title: 'Takım',
                  child: AdminFieldGroup(
                    children: [
                      _textRow(
                        icon: Icons.shield_outlined,
                        label: 'Takım Adı',
                        controller: _name,
                        hint: 'Örn. Yeşil FK',
                        maxLength: 30,
                        enabled: widget.canEditName,
                      ),
                      _textRow(
                        icon: Icons.short_text_rounded,
                        label: 'Kısa Ad',
                        controller: _short,
                        hint: 'Dar ekranlar için',
                        maxLength: 16,
                        enabled: widget.canEditName,
                      ),
                    ],
                  ),
                ),
                if (!widget.canEditName)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      'Takım adı ve kısa adı turnuva yönetimi değiştirebilir.',
                      style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                    ),
                  ),
                AdminFormSection(
                  title: 'Renkler',
                  child: Row(
                    children: [
                      Expanded(
                        child: AdminColorTile(
                          label: 'Ana Renk',
                          hex: _first,
                          onTap: _saving ? null : () => _pickColor(true),
                          onClear: () => setState(() => _first = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AdminColorTile(
                          label: 'İkinci Renk',
                          hex: _second,
                          onTap: _saving ? null : () => _pickColor(false),
                          onClear: () => setState(() => _second = null),
                        ),
                      ),
                    ],
                  ),
                ),
                AdminFormSection(
                  title: 'Forma Tipi',
                  child: Row(
                    children: [
                      for (final js in JerseyStyle.values) ...[
                        if (js != JerseyStyle.values.first)
                          const SizedBox(width: 8),
                        Expanded(
                          child: _StyleTile(
                            style: js,
                            first: _first,
                            second: _second,
                            selected: JerseyStyle.of(_style) == js,
                            onTap: _saving
                                ? null
                                : () => setState(() => _style = js.key),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                AdminFormSection(
                  title: 'Instagram',
                  child: AdminFieldGroup(
                    children: [
                      AdminFieldRow(
                        icon: Icons.alternate_email_rounded,
                        label: 'Instagram Hesabı',
                        child: TextField(
                          controller: _insta,
                          enabled: !_saving,
                          keyboardType: TextInputType.url,
                          autocorrect: false,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                          cursorColor: kAdminAccent,
                          decoration: adminInlineInputDecoration(
                            hint: '@takimadi ya da profil linki',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: kAdminDanger,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: AdminPrimaryButton(
            label: 'KAYDET',
            busy: _saving,
            onPressed: _save,
          ),
        ),
      ],
    );
  }
}

class _StyleTile extends StatelessWidget {
  const _StyleTile({
    required this.style,
    required this.first,
    required this.second,
    required this.selected,
    required this.onTap,
  });

  final JerseyStyle style;
  final String? first;
  final String? second;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? kAdminAccent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? kAdminAccent : Colors.white.withValues(alpha: 0.14),
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            children: [
              JerseyArt(
                width: 56,
                first: parseHexColor(first) ?? const Color(0xFF10B981),
                second: parseHexColor(second) ?? Colors.white,
                style: style,
                label: '',
                number: '',
              ),
              const SizedBox(height: 6),
              Text(
                style.label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
