import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../identity/id_card.dart';
import '../identity/identity_verify_screen.dart';

/// Taraftar hesabının menüdeki "Futbolcu Profilimi Bağla" durumu
/// (`fan_link_status`).
class FanLinkStatus {
  const FanLinkStatus({
    required this.fan,
    required this.allowed,
    required this.linked,
    required this.pending,
  });

  final bool fan;
  final bool allowed;
  final bool linked;
  final bool pending;

  /// Menüde satır görünür mü.
  bool get showTile => fan && allowed && !linked;
}

/// Taraftar → futbolcu profili bağlama. Kimlik yalnız NFC çipten okunur;
/// sunucu talep açar, bağlama admin onayıyla olur (fan_link_decide).
class FanLinkService {
  FanLinkService._();

  static SupabaseClient get _sb => Supabase.instance.client;

  /// Talep açılınca menü satırı yenilenir.
  static final changes = ValueNotifier<int>(0);

  static Future<FanLinkStatus?> status() async {
    try {
      final r = await _sb.rpc('fan_link_status');
      if (r is! Map) return null;
      return FanLinkStatus(
        fan: r['fan'] == true,
        allowed: r['allowed'] == true,
        linked: r['linked'] == true,
        pending: r['pending'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Future<String> request(IdCardData card) async {
    final r = await _sb.rpc(
      'fan_link_request',
      params: {
        'p_first': card.firstName,
        'p_last': card.lastName,
        'p_birth': _date(card.birthDate),
        'p_tc': card.tc,
      },
    );
    return (r ?? '').toString();
  }

  static String message(String code) => switch (code) {
    'pending' =>
      'Talebin alındı. Yönetici onaylayınca futbolcu profilin bu hesaba '
          'bağlanır ve sana bildirim gelir.',
    'already_pending' =>
      'Açık bir bağlama talebin var. Yönetici onayından sonra bildirim '
          'gelecek.',
    'already_linked' => 'Hesabın zaten bir futbolcu profiline bağlı.',
    'not_found' =>
      'Kimlik bilgilerinle eşleşen bir futbolcu profili bulunamadı. Takım '
          'sorumlunla iletişime geç; kadroya eklendikten sonra tekrar '
          'deneyebilirsin.',
    'ambiguous' =>
      'Kimlik bilgilerin birden fazla profille eşleşti. Yönetici durumu '
          'inceleyecek; takım sorumlunla da iletişime geçebilirsin.',
    'profile_has_account' =>
      'Bu futbolcu profilinin zaten bir hesabı var. O hesabın şifresini '
          'unuttuysan giriş ekranındaki "Şifremi Unuttum"u kullan.',
    'profile_other_id' || 'id_on_other_profile' =>
      'Bu profil başka bir kimlikle doğrulanmış. Takım sorumlunla '
          'iletişime geç.',
    'phone_taken' =>
      'Telefon numaran başka bir futbolcu profilinde kayıtlı. Takım '
          'sorumlunla iletişime geç.',
    'too_many' => 'Çok fazla deneme yapıldı. Yarın tekrar deneyebilirsin.',
    'invalid_tc' ||
    'invalid_data' => 'Kimlik bilgileri okunamadı. Kartı tekrar okutmayı dene.',
    'disabled' => 'Bu özellik şu an kullanıma açık değil.',
    _ => 'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
  };

  /// Menüden: açıklama → kimlik (çip) → talep → sonuç popup'ı.
  static Future<void> start(BuildContext context) async {
    final st = await status();
    if (!context.mounted) return;
    if (st != null && st.pending) {
      await showAdminInfoDialog(
        context: context,
        title: 'Talebin inceleniyor',
        message: message('already_pending'),
        icon: Icons.hourglass_top_rounded,
        iconColor: kAdminAccent,
      );
      return;
    }
    final go = await showAdminDecisionDialog(
      context: context,
      title: 'Futbolcu profilini bağla',
      message:
          'Turnuvada oynuyorsan kimlik kartını telefonuna okutarak futbolcu '
          'profilini bu hesaba bağlayabilirsin. Kartın çipi okunur; bağlama '
          'yönetici onayından sonra tamamlanır.',
      confirmLabel: 'KİMLİĞİMİ OKUT',
      cancelLabel: 'VAZGEÇ',
      destructive: false,
      icon: Icons.verified_rounded,
    );
    if (go != true || !context.mounted) return;
    final card = await IdentityVerifyScreen.readForRegistration(
      context,
      allowChipless: false,
    );
    if (card == null || !context.mounted) return;
    if (card.chipless) {
      await showAdminInfoDialog(
        context: context,
        title: 'Çip okunamadı',
        message:
            'Profil bağlama için kartın çipinin okunması gerekiyor. Kartı '
            'telefonun arkasına yaklaştırıp tekrar dene.',
      );
      return;
    }
    String code;
    try {
      code = await request(card);
    } catch (_) {
      code = 'error';
    }
    changes.value++;
    if (!context.mounted) return;
    final ok = code == 'pending';
    await showAdminInfoDialog(
      context: context,
      title: ok ? 'Talebin alındı' : 'Bağlanamadı',
      message: message(code),
      icon: ok
          ? Icons.check_circle_outline_rounded
          : Icons.error_outline_rounded,
      iconColor: ok ? kAdminAccent : kAdminDanger,
    );
  }
}
