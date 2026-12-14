import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/app_session.dart';
import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/brand_icons.dart';
import '../../../core/services/share_log.dart';

/// Kadrodaki bir futbolcunun uygulama durumu.
class TeamAdoptionPlayer {
  const TeamAdoptionPlayer({
    required this.id,
    required this.name,
    required this.registered,
    required this.hasPhone,
    this.phoneOk = false,
    this.verified = false,
    this.canInvite = false,
    this.canShare = false,
    this.videos = 0,
    this.invitedAt,
  });

  final String id;
  final String name;

  /// Profili bir uygulama hesabına bağlı.
  final bool registered;

  /// Telefon numarası sistemde kayıtlı (numaranın kendisi gelmez).
  final bool hasPhone;

  /// Kayıtlı numara geçerli bir cep numarası (5XX XXX XX XX).
  final bool phoneOk;

  /// Kimliği onaylı (player_verifications).
  final bool verified;

  /// Takım sorumlusu numarasını ekleyebilir / değiştirebilir: uygulamaya
  /// kayıtlı değil (kayıtlıysa numarayı yalnız kendisi değiştirir).
  bool get phoneEditable => !registered;

  /// Kayıtlı değil ve geçerli cep numarası var: WhatsApp o kişinin
  /// sohbetinde açılır.
  final bool canInvite;

  /// Kayıtlı değil: kişiye özel linkle davet edilir (numara yoksa WhatsApp'ta
  /// kişi seçilir).
  final bool canShare;

  /// Bu sezondaki onaylı gol videosu sayısı (davet golü öne çıkarır).
  final int videos;

  /// Son davetin zamanı (kim gönderdiyse).
  final DateTime? invitedAt;
}

/// Kadronun uygulamaya katılımı (takım sayfasında yetkililere): kaç
/// futbolcunun profili bir hesaba bağlı. Sunucu (`team_app_adoption`) yalnız
/// admine, `team_adoption_enabled` açıkken kurucu başkan, bölge sorumlusu ve
/// takım sorumlusuna da verir; diğerlerine null döner.
class TeamAdoption {
  const TeamAdoption({
    required this.total,
    required this.registered,
    required this.withPhone,
    required this.players,
    this.phoneOk = 0,
    this.verified = 0,
    this.teamName = '',
    this.logoUrl = '',
  });

  final int total;
  final int registered;
  final int withPhone;
  final List<TeamAdoptionPlayer> players;

  /// Geçerli cep numarası kayıtlı futbolcu sayısı.
  final int phoneOk;

  /// Kimliği onaylı futbolcu sayısı.
  final int verified;

  final String teamName;
  final String logoUrl;

  int get unregistered => total - registered;
  int get percent => total == 0 ? 0 : (registered * 100 / total).round();
  int get phonePercent => total == 0 ? 0 : (phoneOk * 100 / total).round();
  int get verifiedPercent => total == 0 ? 0 : (verified * 100 / total).round();

  /// Numarası eksik (yok ya da geçersiz) ve sorumlunun ekleyebileceği.
  int get missingPhones =>
      players.where((p) => !p.phoneOk && p.phoneEditable).length;

  /// Bir numara eklenince / değişince artar: kadro bandı ve ana sayfa kartı
  /// yeniden okur.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static TeamAdoption? parse(Object? r) {
    if (r is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return TeamAdoption(
      total: n(r['total']),
      registered: n(r['registered']),
      withPhone: n(r['with_phone']),
      phoneOk: n(r['phone_ok'] ?? r['with_phone']),
      verified: n(r['verified']),
      teamName: (r['team_name'] ?? '').toString().trim(),
      logoUrl: (r['logo_url'] ?? '').toString().trim(),
      players: [
        for (final p in (r['players'] as List? ?? const []))
          if (p is Map)
            TeamAdoptionPlayer(
              id: (p['id'] ?? '').toString(),
              name: (p['name'] ?? '').toString().trim(),
              registered: p['registered'] == true,
              hasPhone: p['has_phone'] == true,
              phoneOk: p['phone_ok'] == null
                  ? p['has_phone'] == true
                  : p['phone_ok'] == true,
              verified: p['verified'] == true,
              canInvite: p['can_invite'] == true,
              // Eski sunucu alanı yoksa: kayıtsız olan paylaşılabilir.
              canShare:
                  p['can_share'] == true ||
                  (p['can_share'] == null && p['registered'] != true),
              videos: n(p['videos']),
              invitedAt: DateTime.tryParse(
                (p['invited_at'] ?? '').toString(),
              )?.toLocal(),
            ),
      ],
    );
  }

  static final Map<String, TeamAdoption> _cache = {};

  /// Bu oturumda daha önce okunan değer: ekran açılır açılmaz şerit çizilir.
  static TeamAdoption? cached(String seasonId, String teamId) =>
      _cache['$seasonId|$teamId'];

  /// Bu rol bilgiyi görebilir mi (görmeyecek kişide istek hiç atılmaz).
  static bool mayView(AppSessionState s) =>
      s.isAdmin ||
      s.hasManagementPanel ||
      s.isManager ||
      s.managedTeams.isNotEmpty;

  /// Sunucudan okur; yetki yoksa ya da okunamazsa null.
  static Future<TeamAdoption?> load(String seasonId, String teamId) async {
    try {
      final r = await Supabase.instance.client.rpc(
        'team_app_adoption',
        params: {'p_season_id': seasonId, 'p_team_id': teamId},
      );
      final a = parse(r);
      final key = '$seasonId|$teamId';
      if (a == null) {
        _cache.remove(key);
      } else {
        _cache[key] = a;
      }
      return a;
    } catch (_) {
      return cached(seasonId, teamId);
    }
  }
}

/// Takım bandındaki ince şerit: "Uygulamada 7 / 18 ▬▬ %39 ›".
class TeamAdoptionStrip extends StatelessWidget {
  const TeamAdoptionStrip({super.key, required this.data, this.onTap});

  final TeamAdoption data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RatioStrip(
    icon: Icons.smartphone_rounded,
    label: 'Uygulamada ',
    done: data.registered,
    total: data.total,
    color: kAdminAccent,
    onTap: onTap,
  );
}

/// Takım kartındaki ince oran şeridi: simge, "etiket a / b", çubuk, yüzde.
class RatioStrip extends StatelessWidget {
  const RatioStrip({
    super.key,
    required this.icon,
    required this.label,
    required this.done,
    required this.total,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final int done;
  final int total;
  final Color color;
  final VoidCallback? onTap;

  int get percent => total == 0 ? 0 : (done * 100 / total).round();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0F172A).withValues(alpha: 0.38),
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: label,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 11.5,
                      ),
                    ),
                    TextSpan(
                      text: '$done / $total',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AdoptionBar(percent: percent, color: color),
              ),
              const SizedBox(width: 10),
              Text(
                '%$percent',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (onTap != null)
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: kAdminMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// İnce oran çubuğu (vurgu renginde dolgu).
class AdoptionBar extends StatelessWidget {
  const AdoptionBar({
    super.key,
    required this.percent,
    this.height = 6,
    this.color,
  });

  final int percent;
  final double height;

  /// Dolgu rengi (yoksa vurgu rengi).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.white.withValues(alpha: 0.14)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: (percent.clamp(0, 100)) / 100,
              child: ColoredBox(color: color ?? kAdminAccent),
            ),
          ],
        ),
      ),
    );
  }
}

/// Davet mesajı: golü varsa golün videosu, yoksa profil; sonunda kişiye
/// özel link (`ligmasasi.com/p/<kod>`).
String _inviteMessage(Map m, String playerName) {
  final name = (m['name'] ?? playerName).toString().trim();
  final first = name.split(RegExp(r'\s+')).first;
  final hello = first.isEmpty ? 'Merhaba' : 'Merhaba $first';
  final league = (m['league'] ?? '').toString().trim();
  final url = (m['url'] ?? '').toString().trim();
  final link = url.isEmpty ? 'https://ligmasasi.com/indir' : url;
  final goal = m['goal'];
  if (goal is Map) {
    int? asInt(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    final home = (goal['home'] ?? '').toString().trim();
    final away = (goal['away'] ?? '').toString().trim();
    final hs = asInt(goal['hs']);
    final as = asInt(goal['as']);
    final match = home.isEmpty || away.isEmpty
        ? ''
        : hs == null || as == null
        ? '$home - $away maçında '
        : '$home $hs-$as $away maçında ';
    final min = asInt(goal['minute']);
    final added = asInt(goal['added']) ?? 0;
    final minute = min == null
        ? ''
        : ' ($min${added > 0 ? '+$added' : ''}. dakika)';
    final videos = asInt(m['videos']) ?? 0;
    final more = videos > 1 ? ' Toplam $videos gol videon var.' : '';
    return '$hello, ${match}attığın golün videosu hazır$minute.$more '
        'İzle ve paylaş:\n$link';
  }
  final where = league.isEmpty ? 'Turnuva' : league;
  return '$hello, $where kadrosunda Lig Masası profilin hazır. Maç '
      'saatlerin, sonuçlar, gollerin ve istatistiklerin burada:\n$link';
}

/// Kayıtlı olmayan futbolcuya WhatsApp daveti: sunucu daveti kaydeder ve
/// numarayı / kişiye özel linki verir; WhatsApp hazır mesajla o kişinin
/// sohbetinde (numara yoksa kişi seçimiyle) açılır. Hata fırlatabilir.
Future<void> sendTeamPlayerInvite({
  required String seasonId,
  required String teamId,
  required String playerId,
  required String playerName,
}) async {
  final r = await Supabase.instance.client.rpc(
    'team_invite_player',
    params: {
      'p_season_id': seasonId,
      'p_team_id': teamId,
      'p_player_id': playerId,
    },
  );
  final m = r is Map ? r : const {};
  final phone = (m['phone'] ?? '').toString().trim();
  final text = _inviteMessage(m, playerName);
  final uri = Uri.parse(
    phone.isEmpty
        ? 'https://wa.me/?text=${Uri.encodeComponent(text)}'
        : 'https://wa.me/90$phone?text=${Uri.encodeComponent(text)}',
  );
  ShareLog.about('team_adoption');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (ok) {
    ShareLog.hit('whatsapp');
  } else {
    await ShareLog.sheet(ShareParams(text: text));
  }
}

/// Şeride dokununca: oran ve kayıtlı / kayıtlı değil listesi. Kayıtlı
/// olmayan ve geçerli numarası olan futbolcuya "Davet et" WhatsApp'ı hazır
/// mesajla o kişinin sohbetinde açar (listeyi gören herkes gönderebilir).
Future<void> showTeamAdoptionDialog({
  required BuildContext context,
  required TeamAdoption data,
  required String title,
  required String seasonId,
  required String teamId,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _AdoptionDialog(
      data: data,
      title: title,
      seasonId: seasonId,
      teamId: teamId,
    ),
  );
}

class _AdoptionDialog extends StatefulWidget {
  const _AdoptionDialog({
    required this.data,
    required this.title,
    required this.seasonId,
    required this.teamId,
  });

  final TeamAdoption data;
  final String title;
  final String seasonId;
  final String teamId;

  @override
  State<_AdoptionDialog> createState() => _AdoptionDialogState();
}

class _AdoptionDialogState extends State<_AdoptionDialog> {
  /// Bu pencerede gönderilen davetler (liste yeniden okunana dek).
  final Map<String, DateTime> _sent = {};
  String? _busy;
  String? _error;

  Future<void> _invite(TeamAdoptionPlayer p) async {
    setState(() {
      _busy = p.id;
      _error = null;
    });
    try {
      await sendTeamPlayerInvite(
        seasonId: widget.seasonId,
        teamId: widget.teamId,
        playerId: p.id,
        playerName: p.name,
      );
      if (mounted) setState(() => _sent[p.id] = DateTime.now());
    } on PostgrestException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Widget _group(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
    child: Text(
      label,
      style: const TextStyle(
        color: kAdminMuted,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  /// Numarası olmayan / geçersiz futbolcu: mesaj gönderilemez (düğme
  /// pasif görünür, dokununca neden yazar).
  void _noPhone(TeamAdoptionPlayer p) => setState(
    () => _error =
        '${p.name} için ${p.hasPhone ? 'geçerli' : 'kayıtlı'} telefon '
        'numarası yok; WhatsApp mesajı gönderilemez. Numarası eklenince '
        'gönderebilirsin.',
  );

  Widget _inviteButton(TeamAdoptionPlayer p, DateTime? at) {
    final busy = _busy == p.id;
    final off = !p.canInvite;
    return SizedBox(
      height: 32,
      child: FilledButton.icon(
        onPressed: _busy != null
            ? null
            : off
            ? () => _noPhone(p)
            : () => _invite(p),
        style: FilledButton.styleFrom(
          backgroundColor: off
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFF1FA855),
          foregroundColor: off ? Colors.white38 : Colors.white,
          disabledBackgroundColor: const Color(
            0xFF1FA855,
          ).withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        icon: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : BrandIcon(
                BrandIcons.whatsapp,
                color: off ? Colors.white38 : Colors.white,
                size: 15,
              ),
        label: Text(
          at != null
              ? 'Tekrar'
              : p.videos > 0
              ? 'Golünü Gönder'
              : 'Davet Et',
        ),
      ),
    );
  }

  String _day(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  Widget _row(TeamAdoptionPlayer p, {required bool first}) {
    final at = _sent[p.id] ?? p.invitedAt;
    Widget? trailing;
    Widget? sub;
    if (!p.registered) {
      if (p.canShare || p.canInvite) trailing = _inviteButton(p, at);
      // Alt satır: gol videosu, numara durumu (yoksa gönderilemez; düğme
      // pasif), son davet.
      final parts = [
        if (p.videos > 0) '${p.videos} gol videosu',
        if (!p.canInvite) p.hasPhone ? 'Numara geçersiz' : 'Numara yok',
        if (at != null) 'Davet edildi ${_day(at)}',
      ];
      if (parts.isNotEmpty) {
        sub = Text(
          parts.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: at != null ? kAdminAccent : kAdminMuted,
            fontSize: 11.5,
          ),
        );
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                ?sub,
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
    final data = widget.data;
    final waiting = [
      for (final p in data.players)
        if (!p.registered) p,
    ];
    final joined = [
      for (final p in data.players)
        if (p.registered) p,
    ];
    final invitable = waiting.where((p) => p.canShare || p.canInvite).length;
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
                  'Uygulama katılımı',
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
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '%${data.percent}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AdoptionBar(percent: data.percent, height: 8),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${data.registered} / ${data.total}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (invitable > 0)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'WhatsApp, kişiye özel linkli mesajla hazır açılır; '
                    'göndermek sende. Numarası olmayan futbolcuya mesaj '
                    'gönderilemez; düğmesi soluk görünür.',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFBBF24),
                      fontSize: 12.5,
                    ),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    if (waiting.isNotEmpty) ...[
                      _group('KAYITLI DEĞİL · ${waiting.length}'),
                      _list(waiting),
                    ],
                    if (joined.isNotEmpty) ...[
                      _group('KAYITLI · ${joined.length}'),
                      _list(joined),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
