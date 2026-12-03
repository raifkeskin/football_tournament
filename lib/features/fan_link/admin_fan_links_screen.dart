import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';

const _muted = Color(0xFF94A3B8);
const _soft = Color(0xFFE2E8F0);
const _warn = Color(0xFFF59E0B);

/// Admin "Taraftar Eşleşmeleri": taraftar hesaplarının futbolcu profiline
/// bağlanma talepleri (kimlik çipiyle; Bağla / Reddet) ve kayıtta ad soyadı
/// bir futbolcuyla eşleşen taraftarlar (olası çift kayıt; Farklı kişi).
/// Telegram'daki düğmelerle aynı işlemler (admin_fan_links, fan_link_decide,
/// fan_match_dismiss).
class AdminFanLinksScreen extends StatefulWidget {
  const AdminFanLinksScreen({super.key});

  @override
  State<AdminFanLinksScreen> createState() => _AdminFanLinksScreenState();
}

class _AdminFanLinksScreenState extends State<AdminFanLinksScreen> {
  static SupabaseClient get _sb => Supabase.instance.client;

  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async {
    final r = await _sb.rpc('admin_fan_links');
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  }

  Future<void> _refresh() async {
    final f = _load();
    setState(() => _future = f);
    await f;
  }

  static List<Map<String, dynamic>> _list(Object? v) => [
    for (final e in (v as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  static String _phone(Object? raw) {
    final s = (raw ?? '').toString();
    if (s.length != 10) return s;
    return '0${s.substring(0, 3)} ${s.substring(3, 6)} '
        '${s.substring(6, 8)} ${s.substring(8)}';
  }

  static String _day(Object? iso) {
    final d = DateTime.tryParse((iso ?? '').toString());
    if (d == null) return '-';
    return '${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}.${d.year}';
  }

  static String _when(Object? iso) {
    final d = DateTime.tryParse((iso ?? '').toString())?.toLocal();
    if (d == null) return '';
    return '${_day(iso)} ${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';
  }

  static const _reasons = {
    'not_found': 'eşleşen profil yok',
    'ambiguous': 'birden fazla profil tutuyor',
    'profile_has_account': 'profilin zaten hesabı var',
    'profile_other_id': 'profil başka kimlikle onaylı',
    'id_on_other_profile': 'kimlik başka profile onaylı',
    'phone_taken': 'numara başka profilde',
    'other_approved': 'başka talep onaylandı',
  };

  static const _matchedBy = {
    'tc': 'bu kimlikle onaylı profil',
    'tc_pending': 'Lisans Yönetimi\'ndeki TC',
    'name_birth': 'ad soyad + doğum tarihi',
  };

  Future<void> _decide(Map<String, dynamic> r, bool approve) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: approve ? 'Profili bağla' : 'Talebi reddet',
      message: approve
          ? '${r['fan_name']} taraftar hesabı, ${r['player_name']} futbolcu '
                'profiline bağlanacak. Profile taraftarın numarası yazılır ve '
                'kimlik onayı (mavi tik) verilir.'
          : '${r['fan_name']} kişisinin bağlama talebi reddedilecek. Kişiye '
                'bildirim gider; hesabı taraftar olarak kalır.',
      confirmLabel: approve ? 'BAĞLA' : 'REDDET',
      cancelLabel: 'VAZGEÇ',
      destructive: !approve,
      icon: approve ? Icons.link_rounded : Icons.link_off_rounded,
    );
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sb.rpc(
        'fan_link_decide',
        params: {'p_id': r['id'], 'p_approve': approve},
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(approve ? 'Profil bağlandı.' : 'Talep reddedildi.'),
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        await showAdminInfoDialog(
          context: context,
          title: 'Yapılamadı',
          message: e.message,
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Yapılamadı: $e')));
    }
    await _refresh();
  }

  /// Bildirim Gönder (not 40): önizleme (kime, başlık, metin) → GÖNDER.
  Future<void> _invite(Map<String, dynamic> m) async {
    Map<String, dynamic> text;
    try {
      final r = await _sb.rpc(
        'fan_match_invite',
        params: {'p_id': m['id'], 'p_send': false},
      );
      text = Map<String, dynamic>.from(r as Map);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Yapılamadı: $e')));
      }
      return;
    }
    if (!mounted) return;
    final h = DateTime.now().hour;
    final quiet = h >= 22 || h < 10;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Bildirim Gönder',
      message:
          'Kime: ${m['fan_name']} · ${_phone(m['fan_phone'])}\n\n'
          '${text['title']}\n${text['body']}'
          '${quiet ? '\n\nŞu an gece saatleri (22–10); bildirim hemen gider.' : ''}',
      confirmLabel: 'GÖNDER',
      cancelLabel: 'VAZGEÇ',
      destructive: false,
      icon: Icons.notifications_active_outlined,
    );
    if (!ok || !mounted) return;
    try {
      await _sb.rpc(
        'fan_match_invite',
        params: {'p_id': m['id'], 'p_send': true},
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Bildirim gönderildi.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gönderilemedi: $e')));
      }
    }
    await _refresh();
  }

  Future<void> _dismiss(Map<String, dynamic> m) async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Farklı kişi',
      message:
          '${m['fan_name']} taraftarı ile ${m['player_name']} futbolcusu '
          'farklı kişi olarak işaretlenecek ve listeden kalkacak. Hesaplara '
          'dokunulmaz.',
      confirmLabel: 'FARKLI KİŞİ',
      cancelLabel: 'VAZGEÇ',
      destructive: false,
      icon: Icons.people_outline_rounded,
    );
    if (!ok || !mounted) return;
    try {
      await _sb.rpc('fan_match_dismiss', params: {'p_id': m['id']});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Yapılamadı: $e')));
      }
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPageScaffold(
      title: 'Taraftar Eşleşmeleri',
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'Okunamadı: ${snap.error}',
                style: const TextStyle(color: kAdminDanger),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final requests = _list(snap.data!['requests']);
          final pending = [
            for (final r in requests)
              if (r['result'] == 'pending') r,
          ];
          final closed = [
            for (final r in requests)
              if (r['result'] != 'pending') r,
          ];
          final matches = _list(snap.data!['matches']);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.only(bottom: kAppListBottomPad),
              children: [
                _section('BAĞLAMA TALEPLERİ · ${pending.length}'),
                if (pending.isEmpty)
                  _empty('Bekleyen talep yok.')
                else
                  for (final r in pending) _requestCard(r),
                _section('OLASI ÇİFT KAYIT · ${matches.length}'),
                _hint(
                  'Taraftar kaydındaki ad soyad, hesabı olmayan bir '
                  'futbolcuyla eşleşti. Hesaplar bağlanmaz; kişi futbolcuysa '
                  'menüden kimliğini okutup talep açar.',
                ),
                if (matches.isEmpty)
                  _empty('Açık eşleşme yok.')
                else
                  for (final m in matches) _matchCard(m),
                if (closed.isNotEmpty) ...[
                  _section('SONUÇLANANLAR'),
                  for (final r in closed) _closedCard(r),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(kAppListSidePad, 16, kAppListSidePad, 6),
    child: Text(
      t,
      style: TextStyle(
        color: kAdminAccent,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    ),
  );

  Widget _hint(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(kAppListSidePad, 0, kAppListSidePad, 10),
    child: Text(t, style: const TextStyle(color: _muted, fontSize: 12.5)),
  );

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(kAppListSidePad, 0, kAppListSidePad, 8),
    child: Text(t, style: const TextStyle(color: _muted, fontSize: 14)),
  );

  Widget _box(List<Widget> children) => AppListBlock(
    padding: const EdgeInsets.fromLTRB(
      kAppListSidePad,
      14,
      kAppListSidePad,
      14,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _line(IconData icon, String label, String value, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color ?? _muted),
            const SizedBox(width: 8),
            SizedBox(
              width: 74,
              child: Text(
                label,
                style: const TextStyle(color: _muted, fontSize: 12.5),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  color: color ?? _soft,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _requestCard(Map<String, dynamic> r) {
    final profilePhone = (r['profile_phone'] ?? '').toString();
    final others = (r['other_pending'] as num?)?.toInt() ?? 0;
    return _box([
      _line(
        Icons.person_outline_rounded,
        'Taraftar',
        '${r['fan_name']} · ${_phone(r['fan_phone'])}',
      ),
      _line(
        Icons.badge_outlined,
        'Kimlik',
        '${r['chip_name']} · ${_day(r['chip_birth'])}',
      ),
      _line(
        Icons.sports_soccer_rounded,
        'Profil',
        '${r['player_name'] ?? '-'} · ${_day(r['player_birth'])}\n'
            '${r['team'] ?? ''}',
      ),
      _line(Icons.rule_rounded, 'Eşleşme', _matchedBy[r['matched_by']] ?? '-'),
      if (profilePhone.isNotEmpty)
        _line(
          Icons.warning_amber_rounded,
          'Uyarı',
          'Profilde farklı numara var: ${_phone(profilePhone)}. Onaylarsan '
              'taraftarın numarası yazılır.',
          color: _warn,
        ),
      if (others > 0)
        _line(
          Icons.warning_amber_rounded,
          'Uyarı',
          'Bu profil için $others başka bekleyen talep var.',
          color: _warn,
        ),
      _line(Icons.schedule_rounded, 'Tarih', _when(r['created_at'])),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: AdminSecondaryButton(
              label: 'REDDET',
              onPressed: () => _decide(r, false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AdminPrimaryButton(
              label: 'BAĞLA',
              icon: Icons.link_rounded,
              onPressed: () => _decide(r, true),
            ),
          ),
        ],
      ),
    ]);
  }

  Widget _matchCard(Map<String, dynamic> m) {
    final answer = switch (m['answer']) {
      'no' => '"Futbolcu değilim" dedi',
      'yes' => '"Futbolcuyum" dedi',
      _ =>
        m['source'] == 'backfill'
            ? 'Soru yoktu (özellikten önceki kayıt)'
            : 'Soru gösterilmedi (eski sürüm)',
    };
    return _box([
      _line(
        Icons.person_outline_rounded,
        'Taraftar',
        '${m['fan_name']} · ${_phone(m['fan_phone'])}',
      ),
      _line(
        Icons.sports_soccer_rounded,
        'Futbolcu',
        '${m['player_name']} · ${_day(m['player_birth'])}\n${m['team'] ?? ''}',
      ),
      _line(Icons.help_outline_rounded, 'Soru', answer),
      _line(Icons.schedule_rounded, 'Kayıt', _when(m['created_at'])),
      if (m['invited_at'] != null)
        _line(
          Icons.notifications_active_outlined,
          'Bildirim',
          [
            '${(m['invite_count'] ?? 1)}. kez · ${_when(m['invited_at'])}',
            switch (m['fan_reply']) {
              'yes' => 'Cevap: Evet, benim (kimlik bekleniyor)',
              'no' => 'Cevap: Ben değilim',
              _ => 'Cevap yok',
            },
          ].join('\n'),
        ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: AdminSecondaryButton(
              label: 'FARKLI KİŞİ',
              onPressed: () => _dismiss(m),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AdminPrimaryButton(
              label: m['invited_at'] == null
                  ? 'BİLDİRİM GÖNDER'
                  : 'TEKRAR GÖNDER',
              icon: Icons.notifications_active_outlined,
              onPressed: () => _invite(m),
            ),
          ),
        ],
      ),
    ]);
  }

  Widget _closedCard(Map<String, dynamic> r) {
    final (label, color) = switch (r['result']) {
      'approved' => ('Bağlandı', kAdminAccent),
      'rejected' => ('Reddedildi', kAdminDanger),
      _ => ('Bağlanamadı', _warn),
    };
    final reason = _reasons[r['reason']] ?? '';
    return _box([
      Row(
        children: [
          Expanded(
            child: Text(
              '${r['fan_name']} → ${r['player_name'] ?? 'profil yok'}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        [
          'Kimlik: ${r['chip_name']}',
          if (reason.isNotEmpty) reason,
          _when(r['decided_at'] ?? r['created_at']),
        ].join(' · '),
        style: const TextStyle(color: _muted, fontSize: 12.5),
      ),
    ]);
  }
}
