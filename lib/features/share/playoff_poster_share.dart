import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/utils/string_utils.dart';
import 'poster_background.dart';
import 'poster_design_prefs.dart';
import 'poster_share.dart';
import 'standings_poster_designs.dart';

const _kPlayoffDesignPref = 'playoff_poster_design';
String _playoffPrefName(String k) => switch (k) {
  'classic' => 'Klasik',
  _ => k,
};

/// Play-Off ağacı afişi (kupa başına ayrı): turnuvanın afiş ailesindeki
/// Play-Off tasarımı; ailede yoksa Klasik.
Future<void> sharePlayoffPoster(
  BuildContext context, {
  required String leagueId,
  required String seasonId,
  required Map<String, dynamic> view,
}) async {
  final client = Supabase.instance.client;
  final (league, season, saved) = await (
    client
        .from('leagues')
        .select('name, logo_url')
        .eq('id', leagueId)
        .maybeSingle()
        .catchError((_) => null),
    client
        .from('seasons')
        .select('name')
        .eq('id', seasonId)
        .maybeSingle()
        .catchError((_) => null),
    PosterDesignTabs.saved(
      _kPlayoffDesignPref,
      const ['classic'],
      _playoffPrefName,
      'classic',
    ),
  ).wait;
  final opts = await PosterChoices.load(
    leagueId,
    PosterCategory.playoff,
    const ['classic'],
    saved: saved,
  );
  if (!context.mounted) return;
  final bracket = posterBracketFromView(view);
  final data = TemplateData(
    leagueName: (league?['name'] ?? '').toString(),
    leagueLogo: (league?['logo_url'] ?? '').toString(),
    title: bracket.cupName.trUpper,
    subtitle: [
      (season?['name'] ?? '').toString().trim(),
      'Play-Off',
    ].where((e) => e.isNotEmpty).join(' · '),
    bracket: bracket,
  );
  final pick = ValueNotifier(opts.initial);
  final tpl = opts.template;
  try {
    await showPosterPreview(
      context: context,
      leagueId: leagueId,
      seasonId: seasonId,
      fileName:
          'play_off_${bracket.cupName.toLowerCase().replaceAll(' ', '_')}',
      title: 'Play-Off Afişi',
      formats: const [PosterFormat.post, PosterFormat.story],
      imageUrls: [
        data.leagueLogo,
        for (final t in bracket.ties) ...[t.home.logo, t.away.logo],
      ].where((u) => u.trim().isNotEmpty).toSet().toList(),
      controls: opts.keys.length < 2
          ? null
          : PosterDesignTabs<String>(
              value: pick,
              values: opts.keys,
              label: (k) => opts.labelOf(k, _playoffPrefName),
              prefKey: _kPlayoffDesignPref,
              prefName: _playoffPrefName,
            ),
      poster: ValueListenableBuilder<String>(
        valueListenable: pick,
        builder: (_, k, _) => PlayoffPosterFrame(
          child: k == PosterChoices.tplKey && tpl != null
              ? TemplatePoster(template: tpl, layout: 'playoff', data: data)
              : PlayoffClassicPoster(data: data),
        ),
      ),
    );
  } finally {
    pick.dispose();
  }
}
