import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/brand_icons.dart';
import '../auth/widgets/phone_input.dart';
import '../../core/services/share_log.dart';

/// Arkadaşını Davet Et: numara yazılır ya da telefonun kişi seçicisinden
/// seçilir; WhatsApp o numaranın sohbetinde hazır mesajla açılır (gönderen
/// kişinin kendisi). Numara hiçbir yerde saklanmaz.
/// Kapı invite_friend_enabled (kapalıyken yalnız admin).
class InviteFriend {
  InviteFriend._();

  static const _waGreen = Color(0xFF1FA855);
  static const _hideKey = 'invite_strip_hidden_until';

  /// Şerit kapatıldı: bir daha gösterilmez (menüde Arkadaşını Davet Et var).
  static const _closedKey = 'invite_strip_closed';

  static bool visible(AppSessionState session) =>
      session.isAdmin || AppSettings.inviteFriendEnabled.value;

  static const message =
      'Selam! Maçlarımızı, golleri ve puan durumunu Lig Masası\'nda takip '
      'ediyorum, sen de katıl: https://ligmasasi.com/indir';

  /// Davet penceresi.
  static Future<void> open(BuildContext context) => showAdminPopup<void>(
    context: context,
    builder: (_) => const _InviteSheet(),
  );
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet();

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _phone = TextEditingController();
  String? _name;
  bool _busy = false;

  String get _raw10 => normalizePhoneToRaw10(_phone.text);
  bool get _valid => RegExp(r'^5\d{9}$').hasMatch(_raw10);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final c = await FlutterNativeContactPicker().selectPhoneNumber();
      final n = c?.selectedPhoneNumber ?? c?.phoneNumbers?.firstOrNull;
      if (n == null || !mounted) return;
      setState(() {
        _phone.text = PhoneMaskFormatter.formatFromRaw(n);
        _name = (c?.fullName ?? '').trim().isEmpty ? null : c!.fullName;
      });
    } catch (_) {
      // Seçici açılamadı / iptal: numara elle yazılır.
    }
  }

  Future<void> _send() async {
    if (!_valid || _busy) return;
    setState(() => _busy = true);
    final first = (_name ?? '').trim().split(RegExp(r'\s+')).first;
    final text = first.isEmpty
        ? InviteFriend.message
        : InviteFriend.message.replaceFirst('Selam!', 'Selam $first!');
    final uri = Uri.parse(
      'https://wa.me/90$_raw10?text=${Uri.encodeComponent(text)}',
    );
    try {
      ShareLog.about('invite');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (ok) {
        ShareLog.hit('whatsapp');
      } else {
        await ShareLog.sheet(ShareParams(text: text));
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = kAdminAccent;
    // Popup kenar boşluğu vermez: yazılar çerçeveye dayanmasın.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Başlık + sağ üstte kapat (✕).
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Arkadaşını Davet Et',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: 'Kapat',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white70,
                  size: 22,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [PhoneMaskFormatter()],
                  onChanged: (_) => setState(() => _name = null),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: accent,
                  decoration: adminInputDecoration(
                    hint: '(5XX) XXX XX XX',
                    icon: Icons.phone_rounded,
                  ).copyWith(
                    prefixText: '0 ',
                    // Yazı Boyutu %120'de de numara sığsın: dar iç boşluk.
                    prefixIcon: Icon(
                      Icons.phone_rounded,
                      color: accent,
                      size: 20,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 48,
                    ),
                    contentPadding: const EdgeInsets.fromLTRB(0, 16, 10, 16),
                  ),
                ),
              ),
              if (!kIsWeb) ...[
                const SizedBox(width: 8),
                // Yalnız ikon: numara alanına yer kalsın.
                SizedBox(
                  width: 52,
                  height: 52,
                  child: Tooltip(
                    message: 'Rehberden Seç',
                    child: OutlinedButton(
                      onPressed: _pick,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.zero,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Icon(Icons.contacts_rounded, size: 22),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_name != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                _name!,
                style: TextStyle(color: accent, fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MESAJ',
                  style: TextStyle(
                    color: kAdminMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  InviteFriend.message,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _valid && !_busy ? _send : null,
              style: FilledButton.styleFrom(
                backgroundColor: InviteFriend._waGreen,
                foregroundColor: Colors.white,
                disabledBackgroundColor: InviteFriend._waGreen.withValues(
                  alpha: 0.35,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const BrandIcon(
                BrandIcons.whatsapp,
                color: Colors.white,
                size: 18,
              ),
              label: const Text('WhatsApp\'ta Gönder'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ana sayfadaki ince "Arkadaşını Davet Et" şeridi; ✕ ile 30 gün gizlenir
/// (menüden her zaman ulaşılır).
class InviteFriendStrip extends StatefulWidget {
  const InviteFriendStrip({super.key});

  @override
  State<InviteFriendStrip> createState() => _InviteFriendStripState();
}

class _InviteFriendStripState extends State<InviteFriendStrip> {
  static bool? _hiddenCache;
  bool _hidden = _hiddenCache ?? false;

  @override
  void initState() {
    super.initState();
    if (_hiddenCache == null) _read();
  }

  Future<void> _read() async {
    try {
      final p = await SharedPreferences.getInstance();
      final until = p.getInt(InviteFriend._hideKey) ?? 0;
      _hiddenCache =
          (p.getBool(InviteFriend._closedKey) ?? false) ||
          DateTime.now().millisecondsSinceEpoch < until;
      if (mounted && _hidden != _hiddenCache) {
        setState(() => _hidden = _hiddenCache!);
      }
    } catch (_) {}
  }

  Future<void> _hide() async {
    setState(() => _hidden = true);
    _hiddenCache = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(InviteFriend._closedKey, true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    const green = InviteFriend._waGreen;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => InviteFriend.open(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: green.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.person_add_alt_1_rounded,
                    color: green,
                    size: 16,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Arkadaşını Davet Et',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Maçları, golleri birlikte takip edin',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: kAdminMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 32,
                  child: FilledButton(
                    onPressed: () => InviteFriend.open(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: const Text('Davet Et'),
                  ),
                ),
                IconButton(
                  tooltip: 'Gizle',
                  visualDensity: VisualDensity.compact,
                  onPressed: _hide,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: kAdminMuted,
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
