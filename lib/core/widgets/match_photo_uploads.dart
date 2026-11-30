import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/match/models/match_media.dart';
import '../services/app_accent.dart';
import '../services/image_upload_service.dart';
import '../services/service_locator.dart';

/// Maç fotoğraflarının arka planda yüklenmesi (2026-11-30).
///
/// "Kaydet" denince fotoğraflar bu sıraya girer ve pencere hemen kapanır;
/// yükleme uygulama açık olduğu sürece hangi ekranda olunursa olsun sürer,
/// ilerleme altta küçük bir şeritte görünür ([MatchPhotoUploadStrip]).
/// Telefonda sıra cihazda saklanır: uygulama kapanırsa kalanlar bir sonraki
/// açılışta kaldığı yerden devam eder (seçicinin kopyası duruyorsa).
class MatchPhotoUploads {
  MatchPhotoUploads._();
  static final instance = MatchPhotoUploads._();

  static const _kPref = 'match_photo_upload_queue';

  final _queue = <_Job>[];
  bool _running = false;
  bool _resumed = false;

  /// Şeridin gösterdiği durum.
  final state = ValueNotifier<UploadState?>(null);
  Timer? _hide;

  /// Bu maç için sırada bekleyen fotoğraf sayısı (sınır hesabına katılır).
  int pendingFor(String matchId) =>
      _queue.where((j) => j.matchId == matchId).length;

  /// Fotoğrafları sıraya ekler ve yüklemeyi başlatır.
  void add(
    List<XFile> files, {
    required String matchId,
    required String mediaType,
    String? description,
    String? teamId,
  }) {
    for (final f in files) {
      _queue.add(
        _Job(
          path: f.path,
          name: f.name,
          matchId: matchId,
          mediaType: mediaType,
          description: description,
          teamId: teamId,
          file: f,
        ),
      );
    }
    final s = state.value;
    final carry = s != null && !s.finished && s.error == null;
    state.value = UploadState(
      total: (carry ? s.total : 0) + files.length,
      done: carry ? s.done : 0,
    );
    unawaited(_save());
    unawaited(_run());
  }

  /// Uygulama açılışında yarım kalan sırayı sürdürür (yalnız telefonda).
  Future<void> resume() async {
    if (_resumed || kIsWeb) return;
    _resumed = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPref);
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      final jobs = <_Job>[];
      for (final m in list) {
        final j = _Job.fromJson(m);
        try {
          // Seçicinin kopyası silindiyse atlanır.
          if (await XFile(j.path).length() > 0) jobs.add(j);
        } catch (_) {}
      }
      if (jobs.isEmpty) {
        await prefs.remove(_kPref);
        return;
      }
      _queue.addAll(jobs);
      state.value = UploadState(total: jobs.length, done: 0);
      unawaited(_save());
      unawaited(_run());
    } catch (_) {}
  }

  /// Hata sonrası "Tekrar Dene".
  void retry() {
    if (_queue.isEmpty) {
      state.value = null;
      return;
    }
    final s = state.value;
    state.value = UploadState(
      total: (s?.done ?? 0) + _queue.length,
      done: s?.done ?? 0,
    );
    unawaited(_run());
  }

  void dismiss() {
    _hide?.cancel();
    state.value = null;
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    _hide?.cancel();
    final uploader = SupabaseImageUploadService();
    try {
      while (_queue.isNotEmpty) {
        if (Supabase.instance.client.auth.currentSession == null) {
          _fail('Oturum kapalı; giriş yapınca devam eder.');
          return;
        }
        final j = _queue.first;
        String? url;
        Object? err;
        // Ağ kesintisinde bir kez daha denenir.
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            url = await uploader.uploadImage(
              j.file ?? XFile(j.path, name: j.name),
              folder: MediaFolder.matches,
            );
            if (url == null) throw Exception('Görsel yüklenemedi.');
            await ServiceLocator.matchService.addMatchMedia(
              MatchMediaModel(
                id: '',
                matchId: j.matchId,
                mediaType: j.mediaType,
                url: url,
                description: j.description,
                teamId: j.teamId,
                createdAt: DateTime.now(),
              ),
            );
            err = null;
            break;
          } catch (e) {
            // Kayıt reddedildiyse (ör. sınır doldu) dosya kalmasın.
            if (url != null) unawaited(uploader.deleteImageByUrl(url));
            url = null;
            err = e;
            if (e is PostgrestException) break;
            await Future<void>.delayed(const Duration(seconds: 3));
          }
        }
        if (err != null) {
          if (err is PostgrestException) {
            // Sunucu reddetti: bu maçın kalanları da eklenemez.
            _queue.removeWhere((x) => x.matchId == j.matchId);
            unawaited(_save());
            _fail(err.message);
          } else {
            _fail('Bağlantı sorunu; kalanlar bekliyor.');
          }
          return;
        }
        _queue.removeAt(0);
        unawaited(_save());
        final s = state.value;
        state.value = UploadState(
          total: s?.total ?? 1,
          done: (s?.done ?? 0) + 1,
        );
      }
      final s = state.value;
      state.value = UploadState(
        total: s?.total ?? 0,
        done: s?.done ?? 0,
        finished: true,
      );
      _hide = Timer(const Duration(seconds: 3), dismiss);
    } finally {
      _running = false;
    }
  }

  void _fail(String message) {
    final s = state.value;
    state.value = UploadState(
      total: s?.total ?? 0,
      done: s?.done ?? 0,
      error: message,
      canRetry: _queue.isNotEmpty,
    );
  }

  Future<void> _save() async {
    if (kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_queue.isEmpty) {
        await prefs.remove(_kPref);
      } else {
        await prefs.setString(
          _kPref,
          jsonEncode([for (final j in _queue) j.toJson()]),
        );
      }
    } catch (_) {}
  }
}

class UploadState {
  final int total;
  final int done;
  final bool finished;
  final String? error;
  final bool canRetry;
  const UploadState({
    required this.total,
    required this.done,
    this.finished = false,
    this.error,
    this.canRetry = false,
  });
}

class _Job {
  final String path;
  final String name;
  final String matchId;
  final String mediaType;
  final String? description;
  final String? teamId;

  /// Bu oturumda seçilen dosya (web'de yol yerine bu kullanılır).
  final XFile? file;

  _Job({
    required this.path,
    required this.name,
    required this.matchId,
    required this.mediaType,
    this.description,
    this.teamId,
    this.file,
  });

  Map<String, dynamic> toJson() => {
    'path': path,
    'name': name,
    'match': matchId,
    'type': mediaType,
    'desc': description,
    'team': teamId,
  };

  factory _Job.fromJson(Map<String, dynamic> m) => _Job(
    path: '${m['path']}',
    name: '${m['name'] ?? ''}',
    matchId: '${m['match']}',
    mediaType: '${m['type']}',
    description: m['desc'] as String?,
    teamId: m['team'] as String?,
  );
}

/// Altta, her ekranın üstünde duran yükleme şeridi.
class MatchPhotoUploadStrip extends StatefulWidget {
  const MatchPhotoUploadStrip({super.key});

  @override
  State<MatchPhotoUploadStrip> createState() => _MatchPhotoUploadStripState();
}

class _MatchPhotoUploadStripState extends State<MatchPhotoUploadStrip> {
  @override
  void initState() {
    super.initState();
    // Açılış ekranı ve oturum otursun diye biraz beklenir.
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (Supabase.instance.client.auth.currentSession != null) {
        MatchPhotoUploads.instance.resume();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final up = MatchPhotoUploads.instance;
    return ValueListenableBuilder<UploadState?>(
      valueListenable: up.state,
      builder: (context, s, _) {
        if (s == null) return const SizedBox.shrink();
        final accent = AppAccent.color.value;
        final Color bg;
        final Widget lead;
        final String text;
        if (s.error != null) {
          bg = const Color(0xFF7F1D1D);
          lead = const Icon(Icons.error_outline, size: 18, color: Colors.white);
          text = s.done > 0
              ? '${s.done} fotoğraf eklendi · ${s.error}'
              : s.error!;
        } else if (s.finished) {
          bg = const Color(0xFF14532D);
          lead = const Icon(Icons.check_circle, size: 18, color: Colors.white);
          text = s.done == 1 ? 'Fotoğraf eklendi' : '${s.done} fotoğraf eklendi';
        } else {
          bg = const Color(0xFF1E293B);
          lead = SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: accent,
              value: s.total > 0 ? s.done / s.total : null,
              backgroundColor: Colors.white24,
            ),
          );
          text = 'Fotoğraflar yükleniyor · ${s.done} / ${s.total}';
        }
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 84),
            child: Material(
              color: bg,
              elevation: 6,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    lead,
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (s.error != null && s.canRetry)
                      TextButton(
                        onPressed: up.retry,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Tekrar Dene'),
                      ),
                    if (s.error != null || s.finished)
                      IconButton(
                        onPressed: up.dismiss,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.close,
                          size: 18,
                          color: Colors.white70,
                        ),
                      )
                    else
                      const SizedBox(width: 8),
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
