import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/admin_form.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_date_picker.dart';
import '../../auth/widgets/phone_input.dart';
import '../../identity/id_card_reader.dart';
import '../../identity/identity_access.dart';
import '../../identity/identity_service.dart';
import '../../identity/identity_verify_screen.dart';
import '../../identity/verified_badge.dart';
import '../../team/screens/team_squad_screen.dart' show BirthDateInputFormatter;
import '../services/provisional_players.dart';

const _red = Color(0xFFF87171);
const _muted = Color(0xFF94A3B8);

/// Geçici oyuncular (Yönetim Paneli ⚠): maç günü esameye kağıttan geçici
/// eklenen kişiler. Her biri için: Kimlik Okut (kalıcı kayıt + eşleme),
/// Mevcut Kişiyle Eşle, Bilgileri Tamamla, Sil (olayı yoksa).
class ProvisionalPlayersScreen extends StatefulWidget {
  const ProvisionalPlayersScreen({super.key, this.leagueId, this.regionId});

  final String? leagueId;

  /// Seçili bölge (Yönetim Paneli); null: tüm bölgeler.
  final String? regionId;

  static Future<void> open(
    BuildContext context, {
    String? leagueId,
    String? regionId,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'ProvisionalPlayersScreen'),
      builder: (_) =>
          ProvisionalPlayersScreen(leagueId: leagueId, regionId: regionId),
    ),
  );

  @override
  State<ProvisionalPlayersScreen> createState() =>
      _ProvisionalPlayersScreenState();
}

class _ProvisionalPlayersScreenState extends State<ProvisionalPlayersScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final region = widget.regionId;
      final rows = [
        for (final r in await ProvisionalPlayers.list(widget.leagueId))
          if (region == null ||
              r['region_id'] == null ||
              r['region_id'].toString() == region)
            r,
      ];
      if (mounted) {
        setState(() {
          _rows = rows;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ProvisionalPlayers.errorText(e));
    }
  }

  Future<void> _run(Future<void> Function() job, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      await showAdminInfoDialog(
        context: context,
        title: 'Yapılamadı',
        message: ProvisionalPlayers.errorText(e),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canScan =>
      IdCardReader.supported && IdentityAccess.visibleIn(context);

  Future<void> _actions(Map<String, dynamic> r) async {
    final events = (r['events'] as num?)?.toInt() ?? 0;
    final items = [
      if (_canScan) 'scan',
      'merge',
      'complete',
      if (events == 0) 'remove',
    ];
    final pick = await showAdminOptionPicker<String>(
      context: context,
      title: '${r['name']}',
      items: items,
      labelBuilder: (k) => switch (k) {
        'scan' => 'Kimlik Okut',
        'merge' => 'Mevcut Kişiyle Eşle',
        'complete' => 'Bilgileri Tamamla',
        _ => 'Sil (yanlışlıkla eklendi)',
      },
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'scan':
        await _scan(r);
      case 'merge':
        await _merge(r);
      case 'complete':
        await _complete(r);
      case 'remove':
        final ok = await showAdminConfirmDialog(
          context: context,
          title: 'Geçici oyuncu silinsin mi?',
          message:
              '${r['name']} esameden ve kadrodan çıkarılır. Maçta kaydı '
              'olmadığı için başka bir şey değişmez.',
        );
        if (ok) {
          await _run(
            () => ProvisionalPlayers.remove('${r['player_id']}'),
            'Geçici oyuncu silindi.',
          );
        }
    }
  }

  /// Kimlik okutulur: okunan kişi (yoksa yeni kayıt) takıma girer, geçici
  /// kayıt ona aktarılır.
  Future<void> _scan(Map<String, dynamic> r) async {
    final res = await IdentityVerifyScreen.addToRoster(
      context,
      RosterTarget(
        seasonId: '${r['season_id']}',
        teamId: '${r['team_id']}',
        teamName: '${r['team_name'] ?? ''}',
        jersey: r['jersey']?.toString(),
        readName: '${r['read_name'] ?? r['name']}',
      ),
    );
    if (res == null || !mounted) return;
    if (res.pending) {
      await showAdminInfoDialog(
        context: context,
        title: 'Onay bekliyor',
        message:
            '${res.name} için kadro talebi onaya gitti. Onaylanınca geçici '
            'kaydı "Mevcut Kişiyle Eşle" ile ona aktarın.',
      );
      return;
    }
    if (res.playerId != r['player_id']) {
      await _run(
        () => ProvisionalPlayers.merge('${r['player_id']}', res.playerId),
        'Kimlik okundu; maç kayıtları ${res.name} adına aktarıldı.',
      );
    }
    // Numara yoksa hemen sorulur (kayıt olunca bu numarayla eşleşir).
    if (mounted) await askIdentityPhone(context, res.playerId, res.name);
  }

  Future<void> _merge(Map<String, dynamic> r) async {
    final real = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _MergeSearchDialog(
        playerId: '${r['player_id']}',
        initial: '${r['read_name'] ?? r['name']}',
      ),
    );
    if (real == null || !mounted) return;
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Eşlensin mi?',
      message:
          'Geçici "${r['name']}" kaydının esame, gol, kart ve değişiklikleri '
          '${real['name']} adına aktarılır; geçici kayıt silinir.'
          '${real['team'] == null ? ' ${real['name']} ${r['team_name']} kadrosuna eklenir.' : ''}',
      confirmLabel: 'EŞLE',
      destructive: false,
      icon: Icons.link_rounded,
    );
    if (!ok) return;
    await _run(
      () => ProvisionalPlayers.merge('${r['player_id']}', '${real['id']}'),
      'Kayıtlar ${real['name']} adına aktarıldı.',
    );
  }

  Future<void> _complete(Map<String, dynamic> r) async {
    final saved = await showAdminPopup<bool>(
      context: context,
      builder: (_) => _CompleteDialog(row: r),
    );
    if (saved == true) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kayıt tamamlandı; artık geçici değil.')),
      );
      await _load();
    }
  }

  String _date(String? iso) {
    final d = DateTime.tryParse(iso ?? '');
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AdminPageScaffold(
      title: 'Geçici Oyuncular',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'Maç günü esameye kağıttan geçici eklenen oyuncular. '
                'Kimliğini okutun, lisans tablosundaki bir kişiyle eşleyin '
                'ya da bilgilerini tamamlayın.',
                style: TextStyle(color: _muted, fontSize: 12.5),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, style: const TextStyle(color: _red)),
              )
            else if (rows == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    'Bekleyen geçici oyuncu yok.',
                    style: TextStyle(color: _muted),
                  ),
                ),
              )
            else
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                _tile(rows[i]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> r) {
    final events = (r['events'] as num?)?.toInt() ?? 0;
    final match = (r['match_label'] ?? '').toString();
    final read = (r['read_name'] ?? '').toString();
    final sub = [
      '${r['team_name'] ?? ''}',
      if (match.isNotEmpty)
        '$match ${_date(r['match_date']?.toString())}'.trim(),
    ].join(' · ');
    return InkWell(
      onTap: _busy ? null : () => _actions(r),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _red.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: _red.withValues(alpha: 0.6)),
              ),
              child: Text(
                (r['jersey'] ?? '!').toString(),
                style: const TextStyle(
                  color: _red,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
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
                          '${r['name']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _red,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const ProvisionalTag(),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 12),
                  ),
                  Text(
                    [
                      if (read.isNotEmpty) 'Kağıtta: $read',
                      if (events > 0) '$events maç olayı',
                      if ((r['created_by'] ?? '').toString().isNotEmpty)
                        'Ekleyen: ${r['created_by']}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }
}

/// Kırmızı "GEÇİCİ" etiketi (esamede ve listede).
class ProvisionalTag extends StatelessWidget {
  const ProvisionalTag({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: _red.withValues(alpha: 0.6)),
      ),
      child: const Text(
        'GEÇİCİ',
        style: TextStyle(
          color: _red,
          fontSize: 9.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Lisans tablosunda kişi arama ve seçme.
class _MergeSearchDialog extends StatefulWidget {
  const _MergeSearchDialog({required this.playerId, required this.initial});

  final String playerId;
  final String initial;

  @override
  State<_MergeSearchDialog> createState() => _MergeSearchDialogState();
}

class _MergeSearchDialogState extends State<_MergeSearchDialog> {
  late final _ctl = TextEditingController(text: widget.initial);
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _ctl.text.trim();
    if (q.length < 2) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var rows = await ProvisionalPlayers.candidates(widget.playerId, q);
      // Ad + soyadla bulunamazsa soyadsız (ilk kelime) dene.
      if (rows.isEmpty && q.contains(' ')) {
        rows = await ProvisionalPlayers.candidates(
          widget.playerId,
          q.split(RegExp(r'\s+')).last,
        );
      }
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = ProvisionalPlayers.errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Mevcut Kişiyle Eşle',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white54),
                ),
              ],
            ),
            TextField(
              controller: _ctl,
              autofocus: false,
              style: const TextStyle(color: Colors.white),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Ad soyad ara',
                hintStyle: const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(Icons.search, color: Colors.white54),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward, color: Colors.white70),
                  onPressed: _search,
                ),
                filled: true,
                fillColor: const Color(0xFF1E293B),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Text(_error!, style: const TextStyle(color: _red))
            else if (_rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Kimse bulunamadı. Bilgileri Tamamla ile yeni kayıt yapın.',
                  style: TextStyle(color: _muted),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _rows.length,
                  itemBuilder: (_, i) {
                    final p = _rows[i];
                    final y = p['birth_year'];
                    final team = p['team'];
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        '${p['name']}${y == null ? '' : '  ($y)'}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        team == null ? 'Bu sezon kadroda değil' : '$team',
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                      trailing: p['verified'] == true
                          ? const Icon(
                              Icons.verified_rounded,
                              color: kVerifiedBlue,
                              size: 18,
                            )
                          : null,
                      onTap: () => Navigator.pop(context, p),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bilgileri Tamamla: ad, soyad, doğum tarihi (zorunlu), telefon (zorunlu).
/// Uygulamanın standart popup'ı (2026-12-26): Futbolcu Güncelle düzeni;
/// doğum tarihi ve telefon futbolcu formundaki (Profil) girişle aynı —
/// GG-AA-YYYY yazılır ya da takvimden seçilir, telefon 0 (5XX) maskeli.
class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.row});

  final Map<String, dynamic> row;

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  static final _fmt = DateFormat('dd-MM-yyyy');

  late final TextEditingController _name;
  late final TextEditingController _surname;
  final _birth = TextEditingController();
  final _phone = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final full = '${widget.row['name'] ?? ''}'.trim().split(RegExp(r'\s+'));
    _name = TextEditingController(
      text: full.length > 1
          ? full.sublist(0, full.length - 1).join(' ')
          : full.join(),
    );
    _surname = TextEditingController(text: full.length > 1 ? full.last : '');
  }

  @override
  void dispose() {
    _name.dispose();
    _surname.dispose();
    _birth.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// Yazılan tarih (GG-AA-YYYY); geçersiz ya da gelecekteyse null.
  DateTime? get _birthDate {
    final t = _birth.text.trim();
    if (t.length != 10) return null;
    try {
      final d = _fmt.parseStrict(t);
      if (d.year < 1930 || d.isAfter(DateTime.now())) return null;
      return d;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickDate() async {
    final y = (widget.row['birth_year'] as num?)?.toInt();
    final d = await showAppDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(y ?? 1980, 1, 1),
      firstYear: 1930,
      lastYear: DateTime.now().year,
      title: 'Doğum Tarihi',
    );
    if (d == null || d.isAfter(DateTime.now()) || !mounted) return;
    setState(() => _birth.text = _fmt.format(d));
  }

  Future<void> _save() async {
    final name = _name.text.trim(), surname = _surname.text.trim();
    final birth = _birthDate;
    if (name.isEmpty || surname.isEmpty || birth == null) {
      setState(
        () => _error = birth == null && _birth.text.trim().isNotEmpty
            ? 'Doğum tarihini GG-AA-YYYY biçiminde girin.'
            : 'Ad, soyad ve doğum tarihi gerekli.',
      );
      return;
    }
    // Telefon zorunlu: kişi sonra kayıt olunca profil bu numarayla eşleşir.
    // Uyarı pencerenin üstünde açılır (arkada kalmaz).
    final raw = normalizePhoneToRaw10(_phone.text);
    if (!RegExp(r'^5\d{9}$').hasMatch(raw)) {
      await showAdminInfoDialog(
        context: context,
        title: 'Telefon bilgisi giriniz',
        message: raw.isEmpty
            ? 'Bilgileri tamamlamak için futbolcunun cep telefonu numarası '
                  'gerekli.'
            : 'Geçerli bir cep telefonu numarası girin (5XX XXX XX XX).',
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ProvisionalPlayers.complete(
        playerId: '${widget.row['player_id']}',
        name: name,
        surname: surname,
        birth: birth,
        phone: raw,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = ProvisionalPlayers.errorText(e);
        });
      }
    }
  }

  Widget _row(
    IconData icon,
    String label,
    TextEditingController c, {
    String? hint,
    TextInputType? type,
    List<TextInputFormatter>? fmt,
    String? prefix,
    Widget? trailing,
    TextCapitalization caps = TextCapitalization.none,
  }) => AdminFieldRow(
    icon: icon,
    label: label,
    trailing: trailing,
    child: TextField(
      controller: c,
      enabled: !_saving,
      textInputAction: TextInputAction.next,
      keyboardType: type,
      inputFormatters: fmt,
      textCapitalization: caps,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      decoration: adminInlineInputDecoration(hint: hint, prefixText: prefix),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final team = '${widget.row['team_name'] ?? ''}'.trim();
    final read = '${widget.row['read_name'] ?? ''}'.trim();
    return AdminDialogCloseOverlay(
      onClose: _saving ? null : () => Navigator.pop(context, false),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: AdminDialogHeader(
              icon: Icons.how_to_reg_rounded,
              title: 'Bilgileri Tamamla',
              subtitle: [
                if (team.isNotEmpty) team,
                if (read.isNotEmpty) 'Kağıtta: $read',
              ].join(' · '),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: AdminFormSection(
                title: 'Kimlik',
                child: AdminFieldGroup(
                  children: [
                    _row(
                      Icons.person_outline_rounded,
                      'Ad *',
                      _name,
                      hint: 'Ad',
                      caps: TextCapitalization.words,
                    ),
                    _row(
                      Icons.person_outline_rounded,
                      'Soyad *',
                      _surname,
                      hint: 'Soyad',
                      caps: TextCapitalization.words,
                    ),
                    _row(
                      Icons.cake_outlined,
                      'Doğum Tarihi *',
                      _birth,
                      hint: 'GG-AA-YYYY',
                      type: TextInputType.number,
                      fmt: [BirthDateInputFormatter()],
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.calendar_month_outlined,
                          color: Colors.white54,
                        ),
                        tooltip: 'Takvimden seç',
                        onPressed: _saving ? null : _pickDate,
                      ),
                    ),
                    _row(
                      Icons.phone_outlined,
                      'Telefon *',
                      _phone,
                      hint: '(5XX) XXX XX XX',
                      type: TextInputType.phone,
                      fmt: [PhoneMaskFormatter()],
                      prefix: '0 ',
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _red),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: AdminPrimaryButton(
              label: 'KAYDET',
              busy: _saving,
              onPressed: _saving ? null : _save,
            ),
          ),
        ],
      ),
    );
  }
}
