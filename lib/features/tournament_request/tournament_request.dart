import 'package:flutter/material.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../auth/registration/register_fan_screen.dart';
import 'tournament_request_screen.dart';

/// "Turnuvanı Kur" girişlerinin ortak kuralları.
class TournamentRequestAccess {
  TournamentRequestAccess._();

  /// Admin her zaman görür; diğerleri admin panelindeki anahtar açıksa.
  /// Kurucu başkan görmez (zaten turnuvası var).
  static bool visible(AppSessionState s) {
    if (s.isAdmin) return true;
    if (!AppSettings.tournamentRequestsEnabled.value) return false;
    return !s.isLeagueOwner;
  }

  /// Kayıt Ol'daki "Turnuva / Takım Sorumlusu" seçeneği: talep açıksa
  /// talep formu, kapalıysa Sorumlu Kaydı (yalnız eklenmiş numara).
  static Future<void> openForSignup(BuildContext context) {
    if (AppSettings.tournamentRequestsEnabled.value) return open(context);
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'RegisterStaffScreen'),
        builder: (_) => const RegisterFanScreen(staff: true),
      ),
    );
  }

  /// [bandBack] false: giriş ekranından (üst bant yokken) açılır.
  static Future<void> open(BuildContext context, {bool bandBack = true}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'TournamentRequestIntroScreen'),
          builder: (_) => TournamentRequestIntroScreen(bandBack: bandBack),
        ),
      );
}

const kRequestGold = Color(0xFFFBBF24);

/// Ana sayfada selamlamanın altındaki ince şerit.
class TournamentRequestStrip extends StatelessWidget {
  const TournamentRequestStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.tournamentRequestsEnabled,
      builder: (context, _, _) {
        if (!TournamentRequestAccess.visible(session)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Material(
            color: kRequestGold.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => TournamentRequestAccess.open(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: kRequestGold.withValues(alpha: 0.35),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.emoji_events_rounded,
                      size: 18,
                      color: kRequestGold,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Turnuvanı Lig Masası\'nda kur',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      'Talep oluştur ›',
                      style: TextStyle(
                        color: kRequestGold,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Giriş ekranında formun altındaki çerçeveli kart.
class TournamentRequestLoginCard extends StatelessWidget {
  const TournamentRequestLoginCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.tournamentRequestsEnabled,
      builder: (context, on, _) {
        // Giriş ekranında oturum yok: yalnız anahtar açıksa.
        if (!on) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => TournamentRequestAccess.open(context),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kRequestGold.withValues(alpha: 0.4)),
                color: kRequestGold.withValues(alpha: 0.06),
              ),
              child: const Row(
                children: [
                  Icon(Icons.emoji_events_rounded, color: kRequestGold),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Turnuva mı düzenleyeceksin?',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Lig Masası\'nda kur.',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Talep oluştur ›',
                    style: TextStyle(
                      color: kRequestGold,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Talep formundaki "Kaç kişilik" seçenekleri (halı sahada 11 yok).
const kPlayersFormats = ['5+1', '6+1', '7+1', '11'];

/// "7+1" → "7+1 (8 kişi)", "11" → "11'e 11"; bilinmeyen değer aynen.
String playersFormatLabel(String? f) {
  final v = (f ?? '').trim();
  if (v == '11') return "11'e 11";
  final m = RegExp(r'^(\d+)\+1$').firstMatch(v);
  if (m != null) return '$v (${int.parse(m.group(1)!) + 1} kişi)';
  return v;
}

/// Talepteki canlı yayın cevabı.
String? liveStreamLabel(Object? v) => switch (v) {
  'yes' => 'Canlı yayınlanıyor',
  'planned' => 'Canlı yayın planlanıyor',
  'no' => 'Canlı yayın yok',
  _ => null,
};

const _trAlphabet = 'abcçdefgğhıijklmnoöprsştuüvyz';

/// Türkçe alfabe sırasıyla iller (AppConstants plaka sırasında değil).
List<String> sortedProvinces(List<String> cities) {
  String key(String s) {
    final lower = s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
    return lower.runes.map((r) {
      final i = _trAlphabet.indexOf(String.fromCharCode(r));
      return String.fromCharCode(i < 0 ? 200 + r : 100 + i);
    }).join();
  }

  return [...cities]..sort((a, b) => key(a).compareTo(key(b)));
}

/// "4 takım" → eleme turlarının adı.
String knockoutRoundsLabel(int koTeams) => switch (koTeams) {
  2 => 'Yalnız final',
  4 => 'Yarı final + final',
  8 => 'Çeyrek finalden',
  16 => "Son 16'dan",
  _ => '$koTeams takım',
};
