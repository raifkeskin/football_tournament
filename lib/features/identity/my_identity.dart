import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/app_settings.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../billing/iap_gate.dart';
import '../team/screens/team_squad_screen.dart' show BirthDateInputFormatter;
import 'identity_verify_screen.dart';
import 'verified_badge.dart';
import '../../core/services/view_as.dart';

/// Giriş yapan futbolcunun kimlik durumu (`my_identity_state`): telefonla
/// eşleşip kimliksiz giren kişi NFC ya da kimlik ibrazına yönlendirilir.
abstract final class MyIdentity {
  static final state = ValueNotifier<Map<String, dynamic>?>(null);
  static bool _prompted = false;

  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<void> load() async {
    if (Me.user == null) {
      state.value = null;
      return;
    }
    try {
      final r = await _sb.rpc('my_identity_state');
      state.value = r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (_) {}
  }

  static bool get isPlayer => state.value?['player'] == true;
  static String? get method => state.value?['verified'] as String?;
  static bool get pending => state.value?['pending'] == true;

  /// Hiç adım atmamış futbolcu (ne NFC ne ibraz).
  static bool get needsAction => isPlayer && method == null && !pending;

  static Map<String, dynamic>? get team =>
      (state.value?['team'] as Map?)?.cast<String, dynamic>();

  /// Kendi kaydı için kimlik ibrazı; sonuç kodu.
  static Future<String> selfIbraz(String tc, DateTime? birth) async {
    final r = await _sb.rpc(
      'identity_self_ibraz',
      params: {
        'p_tc': tc,
        'p_birth': birth == null
            ? null
            : DateFormat('yyyy-MM-dd').format(birth),
      },
    );
    await load();
    return '$r';
  }

  static String message(String code) => switch (code) {
    'invalid_tc' => 'TC kimlik numarası geçersiz. 11 haneyi kontrol et.',
    'tc_taken' =>
      'Bu TC başka bir onaylı profilde kayıtlı. Takım sorumlunla görüş.',
    'tc_pending' => 'Bu TC ile başka bir ibraz onay bekliyor.',
    'already_verified' => 'Kimliğin zaten doğrulanmış.',
    'closed' => 'Kimlik ibrazı şu an kapalı.',
    'no_player' => 'Hesabına bağlı futbolcu kaydı yok.',
    _ => 'İşlem tamamlanamadı. Lütfen tekrar dene.',
  };

  /// Yeni sürümde ilk açılışta (oturum başına bir kez) kimlik adımı.
  static Future<void> promptOnce(BuildContext context) async {
    if (_prompted || !AppSettings.identityMediaLockEnabled.value) return;
    _prompted = true;
    await load();
    if (!needsAction || !context.mounted) return;
    await IdentityPromptScreen.open(context);
  }
}

/// Gol videosu / önemli an / afiş: premium kapalıyken kimliği doğrulanmamış
/// futbolcu doğrulamaya yönlendirilir. Taraftar, kurucu, bölge sorumlusu ve
/// admin muaf; ibraz bekleyen kişi izler. Anahtar: identity_media_lock_enabled.
/// [clip] verilirse (gol videosu / önemli an) yalnız kişinin kendi kesiti
/// kilitlenir; başkasının golü serbest.
Future<bool> identityMediaGate(
  BuildContext context, {
  ({String videoId, int startSec})? clip,
}) async {
  if (!AppSettings.identityMediaLockEnabled.value) return false;
  final AppSessionState s;
  try {
    s = AppSession.of(context).value;
  } catch (_) {
    return false;
  }
  if (s.isAdmin || s.isLeagueOwner || s.isRegionOwner) return false;
  if (s.playerId == null) return false;
  // Premium açıkken kilidi premium belirler.
  if (IapGate.premiumOn(s)) return false;
  if (MyIdentity.state.value == null) await MyIdentity.load();
  if (!MyIdentity.needsAction || !context.mounted) return false;
  if (clip != null) {
    final owner = await _clipOwner(clip.videoId, clip.startSec);
    if (owner != s.playerId || !context.mounted) return false;
  }
  await showIdentitySheet(context);
  return true;
}

/// Kesitin sahibi futbolcu (gol kesiti, yoksa önemli an).
Future<String?> _clipOwner(String videoId, int startSec) async {
  final sb = Supabase.instance.client;
  for (final table in const ['match_highlights', 'key_moments']) {
    try {
      final rows = await sb
          .from(table)
          .select('player_id')
          .eq('video_id', videoId)
          .eq('start_sec', startSec)
          .not('player_id', 'is', null)
          .limit(1);
      if (rows.isNotEmpty) return rows.first['player_id']?.toString();
    } catch (_) {}
  }
  return null;
}

Widget _option({
  required BuildContext context,
  required IconData icon,
  required Color color,
  required String title,
  required String sub,
  required bool ibraz,
  required VoidCallback onTap,
}) => Material(
  color: const Color(0xFF1E293B).withValues(alpha: 0.94),
  borderRadius: BorderRadius.circular(16),
  child: InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    VerifiedBadge(size: 16, ibraz: ibraz),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: const TextStyle(
                    color: kAdminMuted,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: kAdminMuted),
        ],
      ),
    ),
  ),
);

List<Widget> _options(BuildContext context, {required VoidCallback close}) {
  final playerId = MyIdentity.state.value?['player_id'] as String?;
  return [
    _option(
      context: context,
      icon: Icons.contactless_rounded,
      color: kVerifiedBlue,
      title: 'Kimliğini Okut (NFC)',
      sub: 'Telefonu kimliğin arkasına tut · hemen mavi tik',
      ibraz: false,
      onTap: () async {
        close();
        await IdentityVerifyScreen.open(context, expectedPlayerId: playerId);
        await MyIdentity.load();
      },
    ),
    const SizedBox(height: 10),
    _option(
      context: context,
      icon: Icons.badge_outlined,
      color: kIbrazOrange,
      title: 'Kimlik İbrazı',
      sub:
          'TC no gir, kimliğini takım sorumluna göster · onaylayınca '
          'turuncu tik',
      ibraz: true,
      onTap: () {
        close();
        SelfIbrazScreen.open(context);
      },
    ),
  ];
}

/// Gol / afiş yönlendirme penceresi.
Future<void> showIdentitySheet(BuildContext context) {
  final nav = Navigator.of(context, rootNavigator: true);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF111A2B),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Gollerin ve afişlerin için kimliğini doğrula',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Gol videoları ve afişler, kimliği doğrulanmış futbolculara '
              'açık. Bir kez yapman yeter.',
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 14),
            ),
            const SizedBox(height: 14),
            ..._options(nav.context, close: () => Navigator.of(ctx).pop()),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Şimdi Değil',
                style: TextStyle(color: kAdminMuted),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Telefonla eşleşip giren futbolcunun kimlik adımı (kayıt adımıyla aynı).
class IdentityPromptScreen extends StatelessWidget {
  const IdentityPromptScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'IdentityPromptScreen'),
      builder: (_) => const IdentityPromptScreen(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = MyIdentity.team;
    return AdminPageScaffold(
      title: 'Kimliğini Doğrula',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          if (t != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFF4ADE80).withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SENİ KADRODA BULDUK',
                    style: TextStyle(
                      color: Color(0xFF4ADE80),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${t['team']}'
                    '${t['jersey'] != null ? ' · Forma ${t['jersey']}' : ''}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${t['league']} · ${t['season']}',
                    style: const TextStyle(color: kAdminMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          const Text(
            'Kaydını tamamlamak için kimliğini doğrula. Başkası senin '
            'kaydına bağlanamasın diye her futbolcudan istiyoruz.',
            style: TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          AdminFormSection(
            title: 'Kimliğini doğrula',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _options(
                context,
                close: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kimlik ibrazı: TC + doğum tarihi; ad soyad kayıttan.
class SelfIbrazScreen extends StatefulWidget {
  const SelfIbrazScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'SelfIbrazScreen'),
      builder: (_) => const SelfIbrazScreen(),
    ),
  );

  @override
  State<SelfIbrazScreen> createState() => _SelfIbrazScreenState();
}

class _SelfIbrazScreenState extends State<SelfIbrazScreen> {
  final _tc = TextEditingController();
  final _birth = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _tc.dispose();
    _birth.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final tc = _tc.text.trim();
    DateTime? birth;
    if (_birth.text.isNotEmpty) {
      try {
        birth = DateFormat('dd-MM-yyyy').parseStrict(_birth.text);
      } catch (_) {
        setState(() => _error = 'Doğum tarihini GG-AA-YYYY biçiminde yaz.');
        return;
      }
    }
    if (tc.length != 11) {
      setState(() => _error = MyIdentity.message('invalid_tc'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await MyIdentity.selfIbraz(tc, birth);
      if (!mounted) return;
      if (r != 'ok') {
        setState(() {
          _busy = false;
          _error = MyIdentity.message(r);
        });
        return;
      }
      await showAdminInfoDialog(
        context: context,
        icon: Icons.check_circle_rounded,
        iconColor: kIbrazOrange,
        title: 'Kimlik ibrazın alındı',
        message:
            'Kimliğini takım sorumluna ya da turnuva yetkilisine göster. '
            'Onaylayınca turuncu tik gelir.',
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Bağlantı hatası. Lütfen tekrar dene.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${MyIdentity.state.value?['name'] ?? ''}';
    return AdminPageScaffold(
      title: 'Kimlik İbrazı',
      bottomBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: AdminPrimaryButton(
            label: 'Gönder',
            busy: _busy,
            onPressed: _busy ? null : _send,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          const Text(
            'Bilgileri kimliğindeki gibi gir. Sonra kimliğini takım '
            'sorumluna ya da turnuva yetkilisine göster; onaylayınca turuncu '
            'tik gelir.',
            style: TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          AdminFieldGroup(
            children: [
              if (name.trim().isNotEmpty)
                AdminFieldRow(
                  icon: Icons.person_outline_rounded,
                  label: 'Ad soyad',
                  child: Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              AdminFieldRow(
                icon: Icons.badge_outlined,
                label: 'TC Kimlik No',
                child: TextField(
                  controller: _tc,
                  keyboardType: TextInputType.number,
                  maxLength: 11,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: adminInlineInputDecoration(
                    hint: '11 hane',
                  ).copyWith(counterText: ''),
                ),
              ),
              AdminFieldRow(
                icon: Icons.cake_outlined,
                label: 'Doğum tarihi',
                child: TextField(
                  controller: _birth,
                  keyboardType: TextInputType.number,
                  inputFormatters: [BirthDateInputFormatter()],
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                  decoration: adminInlineInputDecoration(hint: 'GG-AA-YYYY'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'TC numaran onaya kadar saklanır, onaydan sonra yalnız şifreli '
            'hâli tutulur; yöneticiler dahil kimse göremez.',
            style: TextStyle(color: kAdminMuted, fontSize: 12.5),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kAdminDanger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Ana sayfa kartı: kimliği doğrulanmamış futbolcu (hiç adım atmamış) ya da
/// ibrazı onay bekleyen kişi.
class HomeIdentityCard extends StatefulWidget {
  const HomeIdentityCard({super.key});

  @override
  State<HomeIdentityCard> createState() => _HomeIdentityCardState();
}

class _HomeIdentityCardState extends State<HomeIdentityCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) MyIdentity.promptOnce(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: MyIdentity.state,
      builder: (context, _, _) {
        // Kart (doğrula / ibraz onay bekliyor) sunucudan ayrıca kapatılabilir
        // (identity_home_card_enabled); kimlik adımı ve yönlendirme etkilenmez.
        if (!AppSettings.identityMediaLockEnabled.value ||
            !AppSettings.identityHomeCardEnabled.value) {
          return const SizedBox.shrink();
        }
        if (MyIdentity.needsAction) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    kVerifiedBlue.withValues(alpha: 0.22),
                    const Color(0xFF1E293B).withValues(alpha: 0.95),
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: kVerifiedBlue.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.badge_outlined, color: kVerifiedBlue),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kimliğini doğrula',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Gollerin, afişlerin ve maç kadron için gerekli',
                              style: TextStyle(
                                color: kAdminMuted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: kVerifiedBlue,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            await IdentityVerifyScreen.open(
                              context,
                              expectedPlayerId:
                                  MyIdentity.state.value?['player_id']
                                      as String?,
                            );
                            await MyIdentity.load();
                          },
                          child: const Text(
                            'Kimliğimi Okut',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white30),
                          ),
                          onPressed: () => SelfIbrazScreen.open(context),
                          child: const Text(
                            'Kimlik İbrazı',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }
        if (MyIdentity.isPlayer &&
            MyIdentity.method == null &&
            MyIdentity.pending) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: kIbrazOrange.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () async {
                  await IdentityVerifyScreen.open(
                    context,
                    expectedPlayerId:
                        MyIdentity.state.value?['player_id'] as String?,
                  );
                  await MyIdentity.load();
                },
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: kIbrazOrange.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    children: [
                      VerifiedBadge(size: 18, ibraz: true),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kimlik ibrazın onay bekliyor',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Takım sorumlun kimliğini görünce turuncu tik '
                              "gelir. NFC'li telefonun varsa hemen mavi tik al.",
                              style: TextStyle(
                                color: kAdminMuted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Okut',
                        style: TextStyle(
                          color: kVerifiedBlue,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}
