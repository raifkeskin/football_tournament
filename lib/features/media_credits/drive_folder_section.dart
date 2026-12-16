import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/app_list_row.dart';

/// Turnuvanın fotoğraf klasörü (Google Drive). Turnuva ya da fotoğrafçı kendi
/// Drive'ında bir "LigMasasi" klasörü açıp servis hesabına Düzenleyen
/// yetkisi verir, bağlantıyı buraya yapıştırır; uygulama hafta / maç
/// klasörlerini oraya açar, bırakılan fotoğraflar maça gelir.
/// Sunucu: drive-folder işlevi (yetki: admin ya da kurucu başkan).
class DriveFolderSection extends StatefulWidget {
  const DriveFolderSection({
    super.key,
    required this.leagueId,
    required this.isAdmin,
  });

  final String leagueId;
  final bool isAdmin;

  @override
  State<DriveFolderSection> createState() => _DriveFolderSectionState();
}

class _DriveFolderSectionState extends State<DriveFolderSection> {
  Map<String, dynamic>? _state;
  String? _loadError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DriveFolderSection old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      setState(() {
        _state = null;
        _loadError = null;
      });
      _load();
    }
  }

  Future<Map<String, dynamic>> _call(String action, [String? link]) async {
    final r = await Supabase.instance.client.functions.invoke(
      'drive-folder',
      body: {
        'league_id': widget.leagueId,
        'action': action,
        'link': ?link,
      },
    );
    return r.data is Map
        ? Map<String, dynamic>.from(r.data as Map)
        : <String, dynamic>{};
  }

  Future<void> _load() async {
    final id = widget.leagueId;
    try {
      final s = await _call('get');
      if (!mounted || id != widget.leagueId) return;
      setState(() => _state = s);
    } catch (e) {
      if (!mounted || id != widget.leagueId) return;
      setState(() => _loadError = _errorText(e));
    }
  }

  static String _errorText(Object e) {
    final code = e is FunctionException && e.details is Map
        ? (e.details as Map)['error']?.toString()
        : null;
    return switch (code) {
      'no_access' =>
        'Klasöre erişilemedi. Klasörü aşağıdaki adresle Düzenleyen olarak '
            'paylaşın.',
      'no_edit' =>
        'Klasör paylaşılmış ama yetki "Görüntüleyen". Düzenleyen olarak '
            'paylaşın.',
      'not_folder' => 'Bağlantı bir klasöre ait değil.',
      'trashed' => 'Klasör çöp kutusunda.',
      'bad_link' => 'Bağlantı tanınmadı. Drive klasörünün adresini yapıştırın.',
      'forbidden' => 'Bu turnuva için yetkiniz yok.',
      _ => 'İşlem tamamlanamadı. Biraz sonra tekrar deneyin.',
    };
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(String action, {String? link, String? done}) async {
    setState(() => _busy = true);
    try {
      final s = await _call(action, link);
      if (!mounted) return;
      setState(() => _state = s);
      if (done != null) _snack(done);
    } catch (e) {
      if (mounted) _snack(_errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enterLink() async {
    final link = await showAdminTextInputDialog(
      context: context,
      title: 'Drive Klasörü',
      icon: Icons.folder_shared_rounded,
      label: 'Klasör Bağlantısı',
      fieldIcon: Icons.link_rounded,
      hint: 'https://drive.google.com/drive/folders/…',
      subtitle:
          'Klasörü önce servis hesabına Düzenleyen olarak paylaşın, sonra '
          'bağlantısını yapıştırın.',
      keyboardType: TextInputType.url,
      confirmLabel: 'BAĞLA',
      validator: (v) =>
          v.trim().isEmpty ? 'Klasör bağlantısını yapıştırın.' : null,
    );
    if (link == null || !mounted) return;
    await _run(
      'set',
      link: link.trim(),
      done: 'Klasör bağlandı. Hafta ve maç klasörleri 15 dakika içinde açılır.',
    );
  }

  Future<void> _turnOff() async {
    final ok = await showAdminConfirmDialog(
      context: context,
      title: 'Klasörü Kapat',
      message:
          'Bu turnuva için Drive klasörü açılmayacak ve fotoğraf alınmayacak. '
          'Drive\'daki mevcut klasörler ve uygulamaya gelmiş fotoğraflar '
          'silinmez.',
      confirmLabel: 'KAPAT',
    );
    if (ok) await _run('remove', done: 'Drive klasörü kapatıldı.');
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    final mode = s?['mode']?.toString();
    final email = (s?['sa_email'] ?? '').toString();
    final folderName = s?['folder_name']?.toString();
    final problem = s?['problem'] != null;
    final String status;
    Color statusColor = Colors.white;
    switch (mode) {
      case 'own':
        status = problem
            ? 'Erişim yok, paylaşımı kontrol edin'
            : 'Bağlı: ${folderName ?? 'Drive klasörü'}';
        if (problem) statusColor = kAdminAmber;
      case 'shared':
        status = 'Ortak LigMasasi klasörü';
      default:
        status = 'Kapalı';
        statusColor = Colors.white54;
    }

    return AdminFormSection(
      flat: true,
      title: 'Fotoğraf Klasörü (Drive)',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kAppListSidePad),
        child: s == null
            ? Padding(
                padding: const EdgeInsets.all(18),
                child: Center(
                  child: _loadError == null
                      ? const CircularProgressIndicator()
                      : Text(
                          _loadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: kAdminMuted),
                        ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdminFieldGroup(
                    children: [
                      AdminFieldRow(
                        icon: Icons.folder_rounded,
                        label: 'Durum',
                        child: Text(
                          status,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (email.isNotEmpty)
                        AdminFieldRow(
                          icon: Icons.alternate_email_rounded,
                          label: 'Paylaşılacak Adres (Düzenleyen)',
                          trailing: IconButton(
                            tooltip: 'Kopyala',
                            icon: Icon(
                              Icons.copy_rounded,
                              color: kAdminAccent,
                              size: 20,
                            ),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: email),
                              );
                              if (mounted) _snack('Adres kopyalandı.');
                            },
                          ),
                          child: SelectableText(
                            email,
                            maxLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      AdminSelectRow(
                        icon: Icons.link_rounded,
                        label: 'Klasör Bağlantısı',
                        value: mode == 'own'
                            ? (folderName ?? 'Bağlı klasör')
                            : null,
                        placeholder: 'Bağlantı yapıştırın',
                        loading: _busy,
                        onTap: _busy ? null : _enterLink,
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 4),
                    child: Text(
                      'Drive\'da "LigMasasi" adlı bir klasör açın, yukarıdaki '
                      'adresle Düzenleyen olarak paylaşın ve bağlantısını '
                      'yapıştırın. Uygulama hafta ve maç klasörlerini oraya '
                      'açar; fotoğrafçının maç klasörüne bıraktığı fotoğraflar '
                      'maça kendiliğinden gelir. Takım fotoğrafları için '
                      'maçın içindeki "Takım Fotosu" klasörleri kullanılır.',
                      style: TextStyle(
                        color: kAdminMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      if (widget.isAdmin && mode != 'shared')
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  'shared',
                                  done: 'Ortak LigMasasi klasörü kullanılacak.',
                                ),
                          icon: const Icon(Icons.folder_copy_rounded, size: 18),
                          label: const Text('Ortak Klasörü Kullan'),
                          style: TextButton.styleFrom(
                            foregroundColor: kAdminAccent,
                          ),
                        ),
                      if (mode == 'own' || mode == 'shared')
                        TextButton.icon(
                          onPressed: _busy ? null : _turnOff,
                          icon: const Icon(Icons.link_off_rounded, size: 18),
                          label: const Text('Klasörü Kapat'),
                          style: TextButton.styleFrom(
                            foregroundColor: kAdminDanger,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
