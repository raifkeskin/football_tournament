import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/services/app_accent.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/mp4_clip_page.dart';
import '../../core/services/share_log.dart';
import 'user_clips_service.dart';

/// Kesitlerim: kullanıcının Maçtan Kesit Al ile aldığı kesitler. Hazır olan
/// izlenir, telefona indirilir, paylaşılır (WhatsApp kişi / Durum,
/// Instagram); hazırlanan "Hazırlanıyor…"; maçın yayını silinince Drive
/// arşivine taşınan "Arşivden İndir" ile 24 saatliğine geri gelir.
class MyClipsScreen extends StatefulWidget {
  const MyClipsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'MyClipsScreen'),
          builder: (_) => const MyClipsScreen(),
        ),
      );

  @override
  State<MyClipsScreen> createState() => _MyClipsScreenState();
}

class _MyClipsScreenState extends State<MyClipsScreen> {
  List<UserClip>? _list;
  String? _error;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
    UserClips.changed.addListener(_load);
  }

  @override
  void dispose() {
    UserClips.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await UserClips.mine();
      if (mounted) setState(() => _list = l);
    } catch (_) {
      if (mounted) setState(() => _error = 'Kesitler yüklenemedi.');
    }
  }

  Future<File> _file(UserClip c) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/lig-masasi-kesit-${c.id.substring(0, 8)}.mp4');
    if (await f.exists() && await f.length() > 0) return f;
    final r = await http.get(Uri.parse(c.url!));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    await f.writeAsBytes(r.bodyBytes, flush: true);
    return f;
  }

  Future<void> _run(UserClip c, Future<void> Function() job) async {
    if (_busy.contains(c.id)) return;
    setState(() => _busy.add(c.id));
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  Future<void> _save(UserClip c) => _run(c, () async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await Gal.hasAccess(toAlbum: false)) {
        await Gal.requestAccess(toAlbum: false);
      }
      ShareLog.about('user_clip');
      final f = await _file(c);
      await Gal.putVideo(f.path);
      messenger.showSnackBar(
        const SnackBar(content: Text('Kesit galeriye kaydedildi.')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Kesit indirilemedi. Tekrar deneyin.')),
      );
    }
  });

  Future<void> _share(UserClip c, BuildContext ctx) => _run(c, () async {
    final messenger = ScaffoldMessenger.of(context);
    final box = ctx.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    try {
      ShareLog.about('user_clip');
      final f = await _file(c);
      await ShareLog.sheet(
        ShareParams(
          files: [XFile(f.path, mimeType: 'video/mp4')],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Kesit paylaşılamadı. Tekrar deneyin.')),
      );
    }
  });

  Future<void> _restore(UserClip c) => _run(c, () async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await UserClips.restore(c.id);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Kesit arşivden getiriliyor. Hazır olunca bildirim göndereceğiz.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('İstek gönderilemedi. Tekrar deneyin.')),
      );
    }
  });

  void _watch(UserClip c) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Mp4ClipPage(url: c.url!, title: '${c.home} – ${c.away}'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return AdminPageScaffold(
      title: 'Kesitlerim',
      body: RefreshIndicator(
        onRefresh: _load,
        child: list == null
            ? ListView(
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                ],
              )
            : list.isEmpty
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Henüz kesitin yok. Maç bitince Sana Özel kartındaki '
                      '"Maçtan Kesit Al" ile istediğin anı kesebilirsin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    ),
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.only(bottom: 32),
                itemCount: list.length,
                separatorBuilder: (_, _) => Divider(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
                itemBuilder: (_, i) => _row(list[i]),
              ),
      ),
    );
  }

  static const _muted = Color(0xFF94A3B8);

  String _date(DateTime? d) {
    if (d == null) return '';
    const months = [
      'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
      'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }

  Widget _row(UserClip c) {
    final busy = _busy.contains(c.id);
    final green = AppAccent.light;
    final String note;
    if (c.working) {
      note = 'Hazırlanıyor…';
    } else if (c.status == 'restoring') {
      note = 'Arşivden getiriliyor…';
    } else if (c.status == 'archived') {
      note = 'Arşivde';
    } else if (c.restoreUntil != null) {
      final h = c.restoreUntil!.difference(DateTime.now()).inHours;
      note = h > 0 ? '$h saat içinde indir' : 'Az sonra arşive döner';
    } else {
      note = 'Hazır';
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${c.home} – ${c.away}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
              ),
              Text(
                _date(c.matchDate),
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Text(
                '${c.range} · ${c.seconds} sn',
                style: const TextStyle(fontSize: 13.5),
              ),
              const Spacer(),
              Text(
                note,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.ready ? green : _muted,
                ),
              ),
            ],
          ),
          if (c.ready || c.status == 'archived') const SizedBox(height: 10),
          if (c.ready)
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'İzle',
                  onPressed: () => _watch(c),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
                const SizedBox(width: 8),
                if (!kIsWeb) ...[
                  Expanded(
                    flex: 3,
                    child: FilledButton(
                      onPressed: busy ? null : () => _save(c),
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Telefona İndir'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: Builder(
                      builder: (ctx) => OutlinedButton(
                        onPressed: busy ? null : () => _share(c, ctx),
                        child: const Text('Paylaş'),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          if (c.status == 'archived')
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: busy ? null : () => _restore(c),
                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                label: const Text('Arşivden İndir'),
              ),
            ),
        ],
      ),
    );
  }
}
