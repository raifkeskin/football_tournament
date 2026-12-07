import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/admin_page.dart';
import 'native_push.dart';
import 'push_service.dart';

/// Ne zaman soruldu: girişten sonra ana ekranda ya da ilk takım takibinde.
enum PushPromptReason { login, follow }

/// "Bildirimlere izin ver" sorusu (uygulama sürümü). Her neden için cihaz
/// başına bir kez sorulur; bildirim zaten açıksa ya da kullanıcı izni
/// engellemişse hiç çıkmaz (engelliyse profildeki kart yönlendirir).
class PushPrompt {
  PushPrompt._();

  static bool _showing = false;

  static Future<void> maybeShow(
    BuildContext context,
    PushPromptReason reason,
  ) async {
    if (!NativePush.supported || _showing) return;
    final user = Supabase.instance.client.auth.currentUser;
    if (reason == PushPromptReason.login &&
        (user == null || user.isAnonymous)) {
      return;
    }
    final key = 'push_prompt_${reason.name}';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) ?? false) return;
    await PushService.refresh();
    if (PushService.state() == PushState.denied) return;
    if (await PushService.isSubscribed()) return;
    await prefs.setBool(key, true);
    if (!context.mounted) return;
    _showing = true;
    try {
      await _sheet(context, reason);
    } finally {
      _showing = false;
    }
  }

  static Future<void> _sheet(
    BuildContext context,
    PushPromptReason reason,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    // Ekranın ortasında popup (alttaki pencerede düğmeler home çubuğuna
    // yaklaşıyordu). En çok ekranın %90'ı; sığmazsa içerik kayar.
    final allow = await showDialog<bool>(
      context: context,
      builder: (c) {
        final accent = kAdminAccent;
        Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        );
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(c).size.height * 0.9,
            ),
            child: Container(
              decoration: adminDialogDecoration(),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.notifications_active_rounded,
                          size: 36,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      reason == PushPromptReason.follow
                          ? 'Takımının maçlarını kaçırma'
                          : 'Maçlarından anında haberin olsun',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(color: Colors.white24, height: 1),
                    const SizedBox(height: 10),
                    line(
                      Icons.sports_soccer_rounded,
                      'Goller ve maç sonuçları',
                    ),
                    line(Icons.event_rounded, 'Maç saati ve değişiklikler'),
                    line(Icons.how_to_reg_rounded, 'Katılım sorgusu ve esame'),
                    line(Icons.article_rounded, 'Turnuva haberleri'),
                    const SizedBox(height: 12),
                    const Text(
                      'Hangi bildirimlerin geleceğini daha sonra Bildirim '
                      'Ayarları\'ndan seçebilirsin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Bildirimlere İzin Ver'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 48,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Şimdi Değil'),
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
    if (allow != true) return;
    try {
      await PushService.enable();
      messenger.showSnackBar(
        const SnackBar(content: Text('Telefon bildirimleri açıldı.')),
      );
    } catch (e) {
      final denied = e.toString().contains('permission-denied');
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? 'İzin verilmedi. Daha sonra profilinden açabilirsin.'
                : 'Bildirimler açılamadı. Profilinden tekrar deneyebilirsin.',
          ),
        ),
      );
    }
  }
}
