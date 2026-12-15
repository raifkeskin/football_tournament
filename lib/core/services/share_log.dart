import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'active_tournament.dart';
import 'global_filter.dart';

/// Paylaşım kaydı (Etkileşimler ekranı): yalnız paylaşım gerçekten
/// yapıldığında sayılır. Paylaşım penceresinde vazgeçilirse sayılmaz;
/// platform sonucu bildiremiyorsa (web, eski Android) sayılır.
///
/// Kullanım: paylaşım akışının başında [about] ile ne paylaşıldığı
/// söylenir; paylaşım araçları ([sheet], InstagramShare, WhatsAppShare)
/// başarıda [hit] çağırır.
class ShareLog {
  ShareLog._();

  static String? _kind;
  static String? _ref;
  static String? _league;
  static DateTime? _at;

  /// Bu akışta paylaşılan şey: tür (news, goal_video, poster...), isteğe
  /// bağlı kimlik ve turnuva (yoksa seçili turnuva).
  static void about(String kind, {String? ref, String? leagueId}) {
    _kind = kind;
    _ref = ref;
    _league = leagueId;
    _at = DateTime.now();
  }

  /// Paylaşım penceresi; vazgeçilmezse kaydeder.
  static Future<ShareResult> sheet(ShareParams params) async {
    final r = await SharePlus.instance.share(params);
    if (r.status != ShareResultStatus.dismissed) {
      final raw = r.raw.trim();
      hit(raw.isEmpty || raw.length > 80 ? 'sheet' : raw);
    }
    return r;
  }

  /// Paylaşım yapıldı (kanal: sheet, instagram, whatsapp, ya da paylaşım
  /// penceresinin bildirdiği uygulama).
  static void hit(String channel) {
    final at = _at;
    final fresh =
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5);
    final kind = fresh ? _kind! : 'other';
    final ref = fresh ? _ref : null;
    final league =
        (fresh ? _league : null) ??
        ActiveTournament.currentLeagueId.value ??
        GlobalFilter.leagueId.value;
    _send(kind, ref, league, channel);
  }

  static Future<void> _send(
    String kind,
    String? ref,
    String? league,
    String channel,
  ) async {
    try {
      final sb = Supabase.instance.client;
      if (sb.auth.currentUser == null) return;
      await sb.rpc(
        'share_log_add',
        params: {
          'p_kind': kind,
          'p_ref': ref,
          'p_league_id': league,
          'p_channel': channel,
          'p_platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
        },
      );
    } catch (_) {
      // Kayıt düşerse paylaşım etkilenmez.
    }
  }
}
