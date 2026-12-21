import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_session.dart';
import '../../core/services/poster_consent.dart';
import '../../core/widgets/photo_choice_popup.dart';
import 'player_season_poster.dart';

/// Afişlerde "Uygulamadan Seç": uygulamadaki fotoğraflardan biri seçilir.
/// İki sekme: Yıldızladıklarım (girişli futbolcunun "Bu benim" dediği maç
/// fotoğrafları) ve Maç Fotoğrafları (sezonun / turnuvanın maç ve takım
/// fotoğrafları; [teamIds] verilirse o takımların maçları önde değil,
/// yalnız onlar). Sosyal medya / tanıtım izni olmayanın fotoğrafı listelenmez
/// (PosterConsent). Açılamayan (dosyası silinmiş) fotoğraf hiç gösterilmez.
Future<String?> showAppPhotoPicker(
  BuildContext context, {
  String? seasonId,
  String? leagueId,
  List<String> teamIds = const [],
}) async {
  final s = AppSession.of(context).value;
  final me = (s.playerId ?? '').trim();
  final starsOn = me.isNotEmpty && playerPosterAllowed(s);
  Future<List<PhotoChoiceSource>> load() async {
    await PosterConsent.ensureLoaded();
    final (stars, match) = await (
      starsOn ? loadStarredPhotos(me) : Future.value(const <String>[]),
      _loadMatchPhotos(seasonId, leagueId, teamIds),
    ).wait;
    return [
      if (starsOn)
        PhotoChoiceSource(
          label: 'Yıldızladıklarım',
          urls: [
            for (final u in stars)
              if (PosterConsent.ok(u)) u,
          ],
          empty:
              'Yıldızladığın fotoğraf yok. Maç fotoğraflarında '
              '"Bu benim" yıldızına dokunarak ekleyebilirsin.',
        ),
      PhotoChoiceSource(
        label: 'Maç Fotoğrafları',
        urls: [
          for (final u in match)
            if (PosterConsent.ok(u)) u,
        ],
        empty: 'Bu turnuvada maç fotoğrafı yok.',
      ),
    ];
  }

  final r = await showPhotoChoicePopup(
    context,
    title: 'Uygulamadan Seç',
    loader: load(),
    phone: false,
  );
  return r?.url;
}

Future<List<String>> _loadMatchPhotos(
  String? seasonId,
  String? leagueId,
  List<String> teamIds,
) async {
  final season = (seasonId ?? '').trim();
  final league = (leagueId ?? '').trim();
  if (season.isEmpty && league.isEmpty) return const [];
  try {
    var q = Supabase.instance.client
        .from('match_media')
        .select(
          'url, team_id, matches!inner(season_id, league_id, '
          'home_team_id, away_team_id)',
        )
        .inFilter('media_type', ['Önemli An', 'Takım Fotosu']);
    q = season.isNotEmpty
        ? q.eq('matches.season_id', season)
        : q.eq('matches.league_id', league);
    final rows = await q.order('created_at', ascending: false).limit(400);
    final teams = teamIds.toSet();
    final seen = <String>{};
    final out = <String>[];
    for (final r in rows) {
      final url = (r['url'] ?? '').toString().trim();
      if (url.isEmpty || !seen.add(url)) continue;
      if (teams.isNotEmpty) {
        final m = r['matches'] is Map ? r['matches'] as Map : const {};
        final tid = (r['team_id'] ?? '').toString();
        final ok = tid.isNotEmpty
            ? teams.contains(tid)
            : teams.contains((m['home_team_id'] ?? '').toString()) ||
                  teams.contains((m['away_team_id'] ?? '').toString());
        if (!ok) continue;
      }
      out.add(url);
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// Liste / şerit içindeki küçük resim: açılamazsa ([Image.errorBuilder])
/// kendisi dahil hiç yer kaplamaz.
class HideIfBroken extends StatefulWidget {
  const HideIfBroken({super.key, required this.url, required this.builder});

  final String url;

  /// [image] fotoğrafın kendisi; çerçeve / dokunma onun etrafına kurulur.
  final Widget Function(Widget image) builder;

  @override
  State<HideIfBroken> createState() => _HideIfBrokenState();
}

class _HideIfBrokenState extends State<HideIfBroken> {
  bool _broken = false;

  @override
  Widget build(BuildContext context) {
    if (_broken) return const SizedBox.shrink();
    return widget.builder(
      Image.network(
        widget.url,
        fit: BoxFit.cover,
        cacheWidth: 150,
        errorBuilder: (_, _, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _broken = true);
          });
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
