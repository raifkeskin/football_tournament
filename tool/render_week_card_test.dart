// Elle yenileme: hafta özeti haberinin kart görselini (1080 px) çizer.
// flutter test tool/render_week_card_test.dart --dart-define=OUT=<klasör>
//   --dart-define=NEWS=<id> --dart-define=LEAGUE=<id> --dart-define=SEASON=<id>
//   --dart-define=WEEK=<n>  (OUT/auto.json = news.auto_data)
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_tournament/core/config/app_config.dart';
import 'package:football_tournament/features/share/poster_background.dart';
import 'package:football_tournament/features/share/standings_poster_designs.dart';
import 'package:football_tournament/features/share/week_results_carousel.dart';
import 'package:football_tournament/features/tournament/models/league_extras.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _out = String.fromEnvironment('OUT');

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('kart görseli', (tester) async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      final fams = <String, List<String>>{};
      for (final f in Directory('assets/fonts').listSync()) {
        final name = f.uri.pathSegments.last;
        if (!name.endsWith('.ttf')) continue;
        (fams[name.split('-').first] ??= []).add(f.path);
      }
      for (final e in fams.entries) {
        await _font(e.key, e.value);
      }
      await initializeDateFormatting('tr_TR');
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabaseAnonKey,
        authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      );
    });
    final n = NewsItem(
      id: const String.fromEnvironment('NEWS'),
      tournamentId: const String.fromEnvironment('LEAGUE'),
      seasonId: const String.fromEnvironment('SEASON'),
      content: '',
      isPublished: true,
      createdAt: DateTime.now(),
      week: const int.fromEnvironment('WEEK'),
      autoKind: 'week_results',
      autoData: jsonDecode(File('$_out/auto.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    final host = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SizedBox(key: host))),
    );
    final ok = await tester.runAsync(() async {
      final r = await WeekResultsPages.warm(host.currentContext!, n);
      await GoogleFonts.pendingFonts().timeout(
        const Duration(seconds: 30),
        onTimeout: () => const [],
      );
      return r;
    });
    expect(ok, isTrue);
    final card = WeekResultsPages.card(n)!;
    const size = WeekResultsCardPoster.size;
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox.fromSize(
                size: size,
                child: PosterOptions(
                  style: const PosterStyle(format: PosterFormat.post),
                  child: card,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
    }
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1080 / size.width);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/kart.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}
