import 'package:supabase_flutter/supabase_flutter.dart';

import 'fan_membership_terms.dart';

class FanRegistrationService {
  FanRegistrationService._();

  static const termsVersion = fanMembershipTermsVersion;

  static SupabaseClient get _client => Supabase.instance.client;

  /// [staff]: Sorumlu Kaydı — yalnız admin'in eklediği numara.
  static Future<String> sendCode({
    required String phone,
    required String fullName,
    bool staff = false,
  }) async {
    final result = await _client.rpc(
      staff ? 'staff_register_otp_send' : 'fan_register_otp_send',
      params: {'p_phone': phone, 'p_name': fullName},
    );
    return (result ?? '').toString();
  }

  static Future<String> verifyCode({
    required String phone,
    required String code,
  }) async {
    final result = await _client.rpc(
      'register_otp_check',
      params: {'p_phone': phone, 'p_code': code},
    );
    return (result ?? '').toString();
  }

  /// Ad soyad turnuvadaki bir futbolcu profiliyle eşleşiyor mu (kayıtta
  /// "Turnuvada futbolcu musunuz?" sorusu). Kapı kapalıysa false döner;
  /// hata kaydı durdurmaz.
  static Future<bool> matchesPlayer({
    required String phone,
    required String firstName,
    required String lastName,
  }) async {
    try {
      final result = await _client.rpc(
        'fan_signup_player_check',
        params: {'p_phone': phone, 'p_first': firstName, 'p_last': lastName},
      );
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// [playerAnswer]: kayıtta soru sorulduysa 'no' (Evet diyen futbolcu
  /// kaydına geçer); sorulmadıysa null.
  static Future<String> register({
    required String phone,
    required String code,
    required String password,
    required String firstName,
    required String lastName,
    required bool termsAccepted,
    String? playerAnswer,
    bool staff = false,
  }) async {
    if (staff) {
      final r = await _client.rpc(
        'register_staff',
        params: {
          'p_phone': phone,
          'p_code': code,
          'p_password': password,
          'p_first': firstName,
          'p_last': lastName,
          'p_terms_version': termsVersion,
          'p_terms_accepted': termsAccepted,
        },
      );
      return (r ?? '').toString();
    }
    final result = await _client.rpc(
      'register_fan',
      params: {
        'p_phone': phone,
        'p_code': code,
        'p_password': password,
        'p_first': firstName,
        'p_last': lastName,
        // İl/ilçe artık alınmıyor (2026-11-12); RPC imzası aynı kalır.
        'p_province_id': null,
        'p_district_id': null,
        'p_terms_version': termsVersion,
        'p_terms_accepted': termsAccepted,
        'p_player_answer': ?playerAnswer,
      },
    );
    return (result ?? '').toString();
  }

  static String message(String result) => switch (result) {
    'disabled' => 'Taraftar kaydı şu an kapalı. Lütfen daha sonra deneyin.',
    'invalid_phone' => 'Geçerli bir cep telefonu numarası girin.',
    'not_invited' =>
      'Bu numara bir turnuvaya sorumlu olarak eklenmemiş. Turnuva '
          'yöneticinizle iletişime geçin.',
    'invalid_name' => 'Adınızı ve soyadınızı kontrol edin.',
    'terms_required' => 'Üyelik sözleşmesini kabul etmeniz gerekiyor.',
    'has_account' =>
      'Bu numarayla zaten hesap var. Giriş yapın veya şifrenizi yenileyin.',
    'too_soon' => 'Yeni kod istemeden önce lütfen biraz bekleyin.',
    'too_many' =>
      'Bu numaraya çok fazla kod istendi. Lütfen daha sonra tekrar deneyin.',
    'not_configured' =>
      'Kod gönderimi şu an yapılandırılmamış. Lütfen daha sonra deneyin.',
    'expired' => 'Kodun süresi doldu. Yeni kod isteyin.',
    'too_many_attempts' => 'Çok fazla hatalı deneme yapıldı. Yeni kod isteyin.',
    'wrong_code' => 'Kod hatalı. Lütfen kontrol edin.',
    'weak_password' =>
      'Şifre 6-10 karakter olmalı ve en az bir rakam veya özel karakter içermeli.',
    _ => 'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
  };
}
