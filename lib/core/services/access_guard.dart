import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app_session.dart';
import 'error_reporter.dart';
import 'view_as.dart';

// Not 8: yetki kapısı.
//
// * [AccessGuard]: kök gezginin gözlemcisi. Yönetim ekranı, menüdeki
//   görünürlük kuralıyla aynı kurala uymayan birine açılırsa ekran kapanır,
//   "Bu ekrana erişim yetkiniz yok" yazar ve deneme hata kaydına (Telegram)
//   düşer. Oturum yüklenirken karar verilmez (yanlış engelleme olmasın).
// * [PermissionWatchClient]: sunucudan dönen yetki hatası (42501, depolama
//   RLS) uygulamanın neresinde yakalanırsa yakalansın hata kaydına düşer;
//   ekranlarda "Hata: …" diye gösterilip kaybolan yetki sorunları (ör. 13
//   Kasım'daki haber izni) ilk gün fark edilir.

/// Ekran adı (RouteSettings.name) → kim açabilir.
typedef _Rule = bool Function(AppSessionState s);

bool _admin(AppSessionState s) => s.isAdmin;
bool _adminOwnerOrRegion(AppSessionState s) =>
    s.isAdmin || s.isLeagueOwner || s.isRegionOwner;
bool _panel(AppSessionState s) => s.hasManagementPanel;
bool _staff(AppSessionState s) =>
    s.hasManagementPanel ||
    s.isManager ||
    s.managedTeams.isNotEmpty ||
    s.isReferee;

const _rules = <String, _Rule>{
  // Yalnız admin (panelde isAdmin bloğu).
  'AdminPitchManagementScreen': _admin,
  'AdminIdentityScreen': _admin,
  'AdminAiScreen': _admin,
  'AiPackagesScreen': _admin,
  'PackageCenterScreen': _admin,
  'PackageEditScreen': _admin,
  'PackageItemEditScreen': _admin,
  'AdminStatsScreen': _admin,
  'AdminCutoutPendingScreen': _admin,
  'AdminFanLinksScreen': _admin,
  'AdminTournamentRequestsScreen': _admin,
  'AdminTeamFixtureBuildScreen': _admin,
  'ProLeaguesAdminScreen': _admin,
  'ViewAsScreen': _admin,
  // Yalnız admin (2026-12-23: kurucu / bölge sorumlusu görmez).
  'AdminSponsorsScreen': _admin,
  'AdminMediaCreditsScreen': _admin,
  'AdminRefereesScreen': _admin,
  'AdminPosterBackgroundScreen': _admin,
  'AdminManageLeaguesScreen': _admin,
  // Admin + kurucu başkan.
  'DrawLauncherScreen': _adminOwnerOrRegion,
  // Yönetim Paneli sahipleri (admin, kurucu, bölge sorumlusu).
  'AdminManageTeamsScreen': _panel,
  // Elle maç girişi (kendi turnuvası / bölgesi; kura satırı yalnız admin).
  'AdminFixtureEntryScreen': _panel,
  'FootballerLicenseScreen': _panel,
  'AdminManageNewsScreen': _panel,
  'EngagementScreen': _panel,
  'ProvisionalPlayersScreen': _panel,
  'EngagementPersonScreen': _panel,
  'AdminLiveDrawsScreen': _panel,
  'LeaguePhotoStatusScreen': _panel,
  'TeamSummaryScreen': _panel,
  'TeamSummaryDetail': _panel,
  // Bildirimden de açılanlar: takım sorumlusu ve hakem de girebilir.
  'AdminPenaltyManagementScreen': _staff,
  'AdminPendingActionsScreen': _staff,
};

/// Yetkisiz ekran denemesi (hata kaydında ayrı iz).
class AccessDenied implements Exception {
  AccessDenied(this.screen, this.role);

  final String screen;
  final String role;

  @override
  String toString() => 'Yetkisiz ekran denemesi: $screen (rol: $role)';
}

class AccessGuard extends NavigatorObserver {
  AccessGuard(this._session);

  final ValueNotifier<AppSessionState> _session;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    final rule = name == null ? null : _rules[name];
    if (rule == null) return;
    final s = _session.value;
    if (s.isLoading || rule(s)) return;
    final role = ErrorReporter.roleProvider?.call() ?? 'misafir';
    ErrorReporter.report(
      AccessDenied(name!, role),
      StackTrace.current,
      context: 'yetkisiz ekran',
    );
    // Gezgin bu çağrıda kilitli; ekran bir kare sonra kapanır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = route.navigator;
      if (nav == null || !route.isActive) return;
      final messenger = ScaffoldMessenger.maybeOf(nav.context);
      nav.removeRoute(route);
      messenger?.showSnackBar(
        const SnackBar(content: Text('Bu ekrana erişim yetkiniz yok.')),
      );
    });
  }
}

/// Sunucunun yetki hatası (hata kaydında ayrı iz).
class PermissionDenied implements Exception {
  PermissionDenied(this.target, this.message);

  /// "POST news" / "rpc news_sponsor_pin" / "storage media".
  final String target;
  final String message;

  @override
  String toString() => 'Yetki hatası: $target · $message';
}

/// Supabase isteklerini izleyen istemci: 401/403 cevabında gövdeyi okuyup
/// yetki hatasını kaydeder, cevabı olduğu gibi geri verir.
class PermissionWatchClient extends http.BaseClient {
  PermissionWatchClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Kullanıcı Gözünden Gör: okumalara başlık eklenir, yazmalar sunucuya
    // gitmeden reddedilir.
    final viewing = ViewAs.isOn;
    if (viewing) {
      final blocked = ViewAs.prepare(request);
      if (blocked != null) return blocked;
    }
    final res = await _inner.send(request);
    final code = res.statusCode;
    final viewError = viewing && code >= 400;
    if (!viewError && code != 401 && code != 403 && code != 400) return res;
    final path = request.url.path;
    final rest = path.startsWith('/rest/v1/');
    final storage = path.startsWith('/storage/v1/object');
    if (!rest && !storage) return res;
    // Hata kaydının kendisi döngüye girmesin.
    if (path.endsWith('/rpc/log_client_error')) return res;
    var bytes = await res.stream.toBytes();
    if (viewError) {
      try {
        bytes = Uint8List.fromList(ViewAs.inspect(request, code, bytes));
      } catch (_) {}
    }
    try {
      _inspect(request, path, bytes, rest: rest);
    } catch (_) {}
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      code,
      contentLength: bytes.length,
      request: res.request,
      // Gözlemde gövde değişmiş olabilir: eski uzunluk bilgisi taşınmaz.
      headers: viewError
          ? ({...res.headers}..remove('content-length'))
          : res.headers,
      isRedirect: res.isRedirect,
      persistentConnection: res.persistentConnection,
      reasonPhrase: res.reasonPhrase,
    );
  }

  void _inspect(
    http.BaseRequest request,
    String path,
    List<int> bytes, {
    required bool rest,
  }) {
    final body = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    if (body is! Map) return;
    final message = (body['message'] ?? '').toString();
    if (rest) {
      if (body['code']?.toString() != '42501') return;
      final seg = path.substring('/rest/v1/'.length);
      final target = seg.startsWith('rpc/')
          ? 'rpc ${seg.substring(4)}'
          : '${request.method} $seg';
      ErrorReporter.report(
        PermissionDenied(target, message),
        null,
        context: 'yetki hatası',
      );
      return;
    }
    // Depolama: politika (RLS) reddi.
    if (!message.contains('row-level security')) return;
    final bucket = path.split('/').length > 4 ? path.split('/')[4] : '';
    ErrorReporter.report(
      PermissionDenied('storage $bucket', message),
      null,
      context: 'yetki hatası',
    );
  }

  @override
  void close() => _inner.close();
}
