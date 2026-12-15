import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/brand_icons.dart';
import '../../core/widgets/web_safe_image.dart';
import '../auth/registration/register_player_screen.dart';
import '../auth/signup_gate.dart';
import '../auth/widgets/phone_input.dart';
import '../team/screens/team_squad_screen.dart';
import '../../core/services/share_log.dart';
import '../../core/widgets/style_kit.dart';

/// Takım daveti (2026-12-04): takım sorumlusu uygulamada olmayan bir kişiyi
/// telefon numarasıyla kadrosuna davet eder; WhatsApp'ta hazır mesaj ve
/// `ligmasasi.com/davet/<kod>` linki gider. Kişi uygulamadan futbolcu olarak
/// bu numarayla kaydolunca kadroya katılır (sezon başladıysa turnuva
/// onayına düşer). Kurallar sunucuda (team_invites, create_team_invite,
/// accept_team_invites, cron process_team_invites).
class TeamInvites {
  TeamInvites._();

  static const _waGreen = Color(0xFF1FA855);
  static SupabaseClient get _sb => Supabase.instance.client;

  static String link(String code) => 'https://ligmasasi.com/davet/$code';

  /// Davet penceresi (takım sorumlusu, bölge sorumlusu, kurucu, admin).
  static Future<void> open(
    BuildContext context, {
    required String seasonId,
    required String teamId,
    required String teamName,
  }) => showAdminPopup<void>(
    context: context,
    builder: (_) =>
        _InviteSheet(seasonId: seasonId, teamId: teamId, teamName: teamName),
  );

  /// Davet bilgisi (sayfa ve kayıt ekranı bandı); yoksa null.
  static Future<TeamInviteInfo?> info(String code) async {
    try {
      final r = await _sb.rpc('team_invite_info', params: {'p_code': code});
      if (r is Map && (r['team_name'] ?? '').toString().isNotEmpty) {
        return TeamInviteInfo.fromMap(Map<String, dynamic>.from(r));
      }
    } catch (_) {}
    return null;
  }

  /// Giriş yapmış futbolcunun numarasına açık davetleri sonuçlandırır ve
  /// sonucu gösterir. [empty] verilirse sonuç yoksa o mesaj gösterilir.
  static Future<void> acceptAndShow(
    BuildContext context, {
    String? empty,
  }) async {
    List<Map<String, dynamic>> rows = const [];
    try {
      final r = await _sb.rpc('accept_team_invites');
      if (r is List) {
        rows = [for (final x in r) Map<String, dynamic>.from(x as Map)];
      }
    } catch (_) {}
    if (!context.mounted) return;
    if (rows.isEmpty) {
      if (empty != null) {
        await showAdminConfirmDialog(
          context: context,
          title: 'Takım Daveti',
          message: empty,
          confirmLabel: 'TAMAM',
          destructive: false,
          icon: Icons.info_outline_rounded,
        );
      }
      return;
    }
    await showAdminPopup<void>(
      context: context,
      builder: (_) => _ResultSheet(rows: rows),
    );
  }

  /// Davet bildirimine dokunuldu: davetin takımının kadro sayfası.
  static Future<void> openTeam(BuildContext context, String inviteId) async {
    Map<String, dynamic>? row;
    try {
      row = await _sb
          .from('team_invites')
          .select(
            'season_id, team_id, teams(name, logo_url, first_color, second_color)',
          )
          .eq('id', inviteId)
          .maybeSingle();
    } catch (_) {}
    if (row == null || !context.mounted) return;
    final team = row['teams'] is Map ? row['teams'] as Map : const {};
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'TeamSquadScreen'),
        builder: (_) => StyleScope(child: TeamSquadScreen(
          teamId: row!['team_id'].toString(),
          tournamentId: row['season_id'].toString(),
          teamName: (team['name'] ?? '').toString(),
          teamLogoUrl: (team['logo_url'] ?? '').toString(),
          initialFirstColor: team['first_color']?.toString(),
          initialSecondColor: team['second_color']?.toString(),
        )),
      ),
    );
  }

  /// `ligmasasi.com/davet/<kod>` ya da `ligmasasi://davet/<kod>` açıldı:
  /// girişliyse davet kabul edilir; misafirse futbolcu kaydı açılır.
  static Future<void> openLink(BuildContext context, String code) async {
    if (isGuest(context)) {
      final inv = await info(code);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'RegisterPlayerScreen'),
          builder: (_) => RegisterPlayerScreen(invite: inv),
        ),
      );
      return;
    }
    final inv = await info(code);
    if (!context.mounted) return;
    final String empty;
    switch (inv?.status) {
      case 'joined':
        empty = '${inv!.teamName} daveti kabul edilmiş; kadrodasın.';
      case 'awaiting':
        empty =
            '${inv!.teamName} daveti için kadro onayı bekleniyor. '
            'Onaylanınca bildirim gelecek.';
      case 'pending':
        empty =
            'Bu davet farklı bir telefon numarasına gönderilmiş. Daveti '
            'gönderen takım sorumlusuyla görüşebilirsin.';
      case null:
        empty = 'Bu davet bulunamadı.';
      default:
        empty =
            'Bu davet artık geçerli değil. Takım sorumlusundan yeni davet '
            'isteyebilirsin.';
    }
    await acceptAndShow(context, empty: empty);
  }
}

/// Davetin görünen bilgisi (numara yok).
@immutable
class TeamInviteInfo {
  const TeamInviteInfo({
    required this.teamName,
    required this.teamLogo,
    required this.leagueName,
    required this.seasonLabel,
    required this.status,
  });

  factory TeamInviteInfo.fromMap(Map<String, dynamic> m) {
    final name = (m['season_name'] ?? '').toString().trim();
    final sub = (m['season_subtitle'] ?? '').toString().trim();
    return TeamInviteInfo(
      teamName: (m['team_name'] ?? '').toString().trim(),
      teamLogo: (m['team_logo'] ?? '').toString().trim(),
      leagueName: (m['league_name'] ?? '').toString().trim(),
      seasonLabel: [
        if (name.isNotEmpty)
          sub.isNotEmpty && name.endsWith(sub)
              ? name.substring(0, name.length - sub.length).trim()
              : name,
        if (sub.isNotEmpty) sub,
      ].join(' · '),
      status: (m['status'] ?? '').toString(),
    );
  }

  final String teamName;
  final String teamLogo;
  final String leagueName;
  final String seasonLabel;

  /// pending | joined | awaiting | blocked | revoked | expired
  final String status;

  bool get valid => status == 'pending';
}

/// Kayıt ekranının üstünde davet bandı.
class TeamInviteBanner extends StatelessWidget {
  const TeamInviteBanner({super.key, required this.invite});

  final TeamInviteInfo invite;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kAdminAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kAdminAccent.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: invite.teamLogo.isEmpty
                ? const Icon(Icons.shield_outlined, color: Colors.white70)
                : WebSafeImage(url: invite.teamLogo, fit: BoxFit.contain),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${invite.teamName} daveti',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  invite.valid
                      ? 'Davetin geldiği numarayla kaydol; kadroya '
                            'otomatik eklenirsin.'
                      : 'Bu davet artık geçerli değil; kaydın yine '
                            'tamamlanır.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ davet penceresi

class _InviteRow {
  const _InviteRow({
    required this.id,
    required this.code,
    required this.phone,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    required this.playerName,
    required this.note,
  });

  factory _InviteRow.fromMap(Map<String, dynamic> m) => _InviteRow(
    id: m['id'].toString(),
    code: (m['code'] ?? '').toString(),
    phone: (m['phone'] ?? '').toString(),
    status: (m['status'] ?? '').toString(),
    createdAt: DateTime.tryParse('${m['created_at']}')?.toLocal(),
    expiresAt: DateTime.tryParse('${m['expires_at']}')?.toLocal(),
    playerName: (m['player_name'] ?? '').toString().trim(),
    note: (m['note'] ?? '').toString().trim(),
  );

  final String id;
  final String code;
  final String phone;
  final String status;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final String playerName;
  final String note;
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({
    required this.seasonId,
    required this.teamId,
    required this.teamName,
  });

  final String seasonId;
  final String teamId;
  final String teamName;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _phone = TextEditingController();
  String? _contact;
  bool _busy = false;
  String? _error;
  String? _info;
  List<_InviteRow>? _rows;

  String get _raw10 => normalizePhoneToRaw10(_phone.text);
  bool get _valid => RegExp(r'^5\d{9}$').hasMatch(_raw10);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await TeamInvites._sb.rpc(
        'team_invites_list',
        params: {'p_season_id': widget.seasonId, 'p_team_id': widget.teamId},
      );
      if (!mounted) return;
      setState(
        () => _rows = [
          for (final x in r as List)
            _InviteRow.fromMap(Map<String, dynamic>.from(x as Map)),
        ],
      );
    } catch (_) {
      if (mounted) setState(() => _rows = const []);
    }
  }

  Future<void> _pick() async {
    try {
      final c = await FlutterNativeContactPicker().selectPhoneNumber();
      final n = c?.selectedPhoneNumber ?? c?.phoneNumbers?.firstOrNull;
      if (n == null || !mounted) return;
      setState(() {
        _phone.text = PhoneMaskFormatter.formatFromRaw(n);
        _contact = (c?.fullName ?? '').trim().isEmpty ? null : c!.fullName;
        _error = null;
        _info = null;
      });
    } catch (_) {
      // Seçici açılamadı / iptal: numara elle yazılır.
    }
  }

  String _message(String code) {
    final first = (_contact ?? '').trim().split(RegExp(r'\s+')).first;
    return 'Merhaba${first.isEmpty ? '' : ' $first'}! ${widget.teamName} '
        'seni Lig Masası\'nda kadrosuna davet ediyor. Uygulamayı indirip bu '
        'numarayla futbolcu olarak kaydol, kadroya otomatik eklenirsin: '
        '${TeamInvites.link(code)}';
  }

  Future<void> _send() async {
    if (!_valid || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final r = await TeamInvites._sb.rpc(
        'create_team_invite',
        params: {
          'p_season_id': widget.seasonId,
          'p_team_id': widget.teamId,
          'p_phone': _raw10,
        },
      );
      final m = Map<String, dynamic>.from(r as Map);
      final status = (m['status'] ?? '').toString();
      final code = (m['code'] ?? '').toString();
      if (!mounted) return;
      if (status != 'pending') {
        // Numara uygulamada kayıtlı: davet hemen sonuçlandı.
        setState(() {
          _busy = false;
          _info = switch (status) {
            'joined' => 'Bu numara uygulamada kayıtlı; oyuncu kadroya eklendi.',
            'awaiting' =>
              'Bu numara uygulamada kayıtlı; lig başladığı için kadroya '
                  'ekleme turnuva onayına gönderildi.',
            _ =>
              (m['note'] ?? '').toString().trim().isNotEmpty
                  ? m['note'].toString()
                  : 'Davet tamamlanamadı.',
          };
          _phone.clear();
          _contact = null;
        });
        _load();
        return;
      }
      final text = _message(code);
      final uri = Uri.parse(
        'https://wa.me/90$_raw10?text=${Uri.encodeComponent(text)}',
      );
      ShareLog.about('team_invite');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (ok) {
        ShareLog.hit('whatsapp');
      } else {
        await ShareLog.sheet(ShareParams(text: text));
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _info =
            'Davet gönderildi. Kişi bu numarayla kaydolunca kadroya '
            'eklenir.';
        _phone.clear();
        _contact = null;
      });
      _load();
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Davet oluşturulamadı. Lütfen tekrar deneyin.';
        });
      }
    }
  }

  Future<void> _revoke(_InviteRow r) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Daveti Geri Çek',
      message:
          '${PhoneMaskFormatter.formatFromRaw(r.phone)} numarasına giden '
          'davet geçersiz olacak.',
      confirmLabel: 'GERİ ÇEK',
    );
    if (!ok || !mounted) return;
    try {
      await TeamInvites._sb.rpc('revoke_team_invite', params: {'p_id': r.id});
    } catch (_) {}
    _load();
  }

  Future<void> _resend(_InviteRow r) async {
    final text = _message(r.code);
    final uri = Uri.parse(
      'https://wa.me/90${r.phone}?text=${Uri.encodeComponent(text)}',
    );
    try {
      ShareLog.about('team_invite');
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (ok) {
        ShareLog.hit('whatsapp');
      } else {
        await ShareLog.sheet(ShareParams(text: text));
      }
    } catch (_) {}
  }

  Widget _status(_InviteRow r) {
    final (label, color) = switch (r.status) {
      'pending' => ('Bekliyor', const Color(0xFFF59E0B)),
      'joined' => ('Katıldı', kAdminAccent),
      'awaiting' => ('Onayda', const Color(0xFF60A5FA)),
      'blocked' => ('Olmadı', const Color(0xFFF87171)),
      'revoked' => ('Geri çekildi', Colors.white38),
      _ => ('Süresi doldu', Colors.white38),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _row(_InviteRow r) {
    final when = r.createdAt == null
        ? ''
        : DateFormat('d MMM', 'tr_TR').format(r.createdAt!);
    final sub = [
      if (r.playerName.isNotEmpty) PhoneMaskFormatter.formatFromRaw(r.phone),
      if (when.isNotEmpty) when,
      if (r.note.isNotEmpty) r.note,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.playerName.isNotEmpty
                      ? r.playerName
                      : PhoneMaskFormatter.formatFromRaw(r.phone),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (r.status == 'pending') ...[
            IconButton(
              tooltip: 'Tekrar gönder',
              visualDensity: VisualDensity.compact,
              onPressed: () => _resend(r),
              icon: const BrandIcon(
                BrandIcons.whatsapp,
                color: _InviteSheetState._wa,
                size: 18,
              ),
            ),
            IconButton(
              tooltip: 'Geri çek',
              visualDensity: VisualDensity.compact,
              onPressed: () => _revoke(r),
              icon: const Icon(
                Icons.close_rounded,
                color: Colors.white54,
                size: 20,
              ),
            ),
          ] else
            _status(r),
        ],
      ),
    );
  }

  static const _wa = TeamInvites._waGreen;

  @override
  Widget build(BuildContext context) {
    final accent = kAdminAccent;
    final rows = _rows;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Oyuncu Davet Et',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      widget.teamName,
                      style: const TextStyle(
                        color: kAdminMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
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
                  onChanged: (_) => setState(() {
                    _contact = null;
                    _error = null;
                    _info = null;
                  }),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  cursorColor: accent,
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
                    onPressed: _pick,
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
          if (_contact != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                _contact!,
                style: TextStyle(color: accent, fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 10),
          const Text(
            'Davet bu numaraya özeldir; kişi bu numarayla futbolcu olarak '
            'kaydolunca kadroya eklenir. Ad soyad kimlikten gelir. Tek '
            'kullanımlık, 7 gün geçerli.',
            style: TextStyle(color: kAdminMuted, fontSize: 12.5, height: 1.4),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: Color(0xFFF87171), fontSize: 13),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 10),
            Text(_info!, style: TextStyle(color: accent, fontSize: 13)),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _valid && !_busy ? _send : null,
              style: FilledButton.styleFrom(
                backgroundColor: _wa,
                foregroundColor: Colors.white,
                disabledBackgroundColor: _wa.withValues(alpha: 0.35),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const BrandIcon(
                      BrandIcons.whatsapp,
                      color: Colors.white,
                      size: 18,
                    ),
              label: const Text('WhatsApp ile Gönder'),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'DAVETLER',
            style: TextStyle(
              color: kAdminMuted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 4),
          if (rows == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'Henüz davet yok.',
                style: TextStyle(color: kAdminMuted, fontSize: 13),
              ),
            )
          else
            for (final (i, r) in rows.indexed) ...[
              if (i > 0)
                Divider(height: 1, color: Colors.white.withValues(alpha: 0.07)),
              _row(r),
            ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ sonuç

class _ResultSheet extends StatelessWidget {
  const _ResultSheet({required this.rows});

  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Takım Daveti',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          for (final r in rows) ...[
            _ResultRow(row: r),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              style: FilledButton.styleFrom(
                backgroundColor: kAdminAccent,
                foregroundColor: kAdminOnAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Tamam',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.row});

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final team = (row['team_name'] ?? '').toString();
    final logo = (row['team_logo'] ?? '').toString();
    final (icon, color, text) = switch ((row['result'] ?? '').toString()) {
      'joined' || 'already' => (
        Icons.check_circle_rounded,
        kAdminAccent,
        '$team kadrosuna eklendin.',
      ),
      'awaiting' => (
        Icons.hourglass_top_rounded,
        const Color(0xFFF59E0B),
        'Lig başladığı için $team kadrosuna ekleme turnuva onayına '
            'gönderildi. Onaylanınca bildirim gelecek.',
      ),
      _ => (
        Icons.error_outline_rounded,
        const Color(0xFFF87171),
        'Bu sezon başka bir takımda kayıtlı olduğun için $team kadrosuna '
            'eklenemedin.',
      ),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: logo.isEmpty
                ? Icon(icon, color: color)
                : WebSafeImage(url: logo, fit: BoxFit.contain),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Icon(icon, color: color, size: 22),
        ],
      ),
    );
  }
}
