import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'team_colors.dart';

/// Armadan çıkarılan takım renkleri ("#RRGGBB").
typedef CrestColors = ({String first, String second});

/// Arma resminden takım renkleri: küçültülmüş resimde saydam, çok açık,
/// çok koyu ve gri pikseller atlanır; kalanlar 20°'lik renk tonu kovalarına
/// ayrılır. En kalabalık kova ana renk; ondan en az 60° uzak, yeterince
/// kalabalık ikinci kova ikinci renk, yoksa armada beyaz çoksa beyaz, koyu
/// çoksa koyu lacivert, ikisi de değilse beyaz. Renkli piksel azsa null
/// (arma renk vermiyor).
CrestColors? crestColorsFromRgba(Uint8List px) {
  const n = 18;
  final count = List<int>.filled(n, 0);
  final sr = List<double>.filled(n, 0);
  final sg = List<double>.filled(n, 0);
  final sb = List<double>.filled(n, 0);
  var opaque = 0, lightPx = 0, darkPx = 0;
  for (var i = 0; i + 3 < px.length; i += 4) {
    if (px[i + 3] < 128) continue;
    opaque++;
    final c = Color.fromARGB(255, px[i], px[i + 1], px[i + 2]);
    final h = HSLColor.fromColor(c);
    if (h.lightness > 0.85) {
      lightPx++;
      continue;
    }
    if (h.lightness < 0.12) {
      darkPx++;
      continue;
    }
    if (h.saturation < 0.28) continue;
    final k = (h.hue ~/ 20).clamp(0, n - 1);
    count[k]++;
    sr[k] += px[i];
    sg[k] += px[i + 1];
    sb[k] += px[i + 2];
  }
  if (opaque == 0) return null;
  var top = 0;
  for (var k = 1; k < n; k++) {
    if (count[k] > count[top]) top = k;
  }
  if (count[top] < opaque * 0.04) return null;
  Color avg(int k) => Color.fromARGB(
    255,
    (sr[k] / count[k]).round(),
    (sg[k] / count[k]).round(),
    (sb[k] / count[k]).round(),
  );
  final first = avg(top);
  int? second;
  for (var k = 0; k < n; k++) {
    final d = (k - top).abs();
    final dist = d > n / 2 ? n - d : d;
    if (dist < 3 || count[k] < opaque * 0.06) continue;
    if (second == null || count[k] > count[second]) second = k;
  }
  final String secondHex;
  if (second != null) {
    secondHex = colorToHex(avg(second));
  } else if (lightPx >= opaque * 0.08 || darkPx < opaque * 0.08) {
    secondHex = '#FFFFFF';
  } else {
    secondHex = '#111827';
  }
  return (first: colorToHex(first), second: secondHex);
}

/// Resim dosyasının baytlarından ([crestColorsFromRgba]); çözülemezse null.
Future<CrestColors?> crestColorsFromBytes(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 48,
      targetHeight: 48,
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    frame.image.dispose();
    codec.dispose();
    if (data == null) return null;
    return crestColorsFromRgba(data.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

final _urlCache = <String, CrestColors?>{};

/// Arma adresinden renkler (uygulama açıkken bellekte saklanır).
Future<CrestColors?> crestColorsFromUrl(String url) async {
  final u = url.trim();
  if (u.isEmpty) return null;
  if (_urlCache.containsKey(u)) return _urlCache[u];
  try {
    final res = await http
        .get(Uri.parse(u))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    return _urlCache[u] = await crestColorsFromBytes(res.bodyBytes);
  } catch (_) {
    return null;
  }
}

/// Rengi hiç girilmemiş takımın renklerini logodan yazar (renk varsa
/// dokunmaz). Hata olursa sessizce geçer.
Future<void> fillTeamColorsFromLogo(String teamId, Uint8List bytes) async {
  if (teamId.trim().isEmpty) return;
  final c = await crestColorsFromBytes(bytes);
  if (c == null) return;
  try {
    await Supabase.instance.client
        .from('teams')
        .update({'first_color': c.first, 'second_color': c.second})
        .eq('id', teamId.trim())
        .isFilter('first_color', null)
        .isFilter('second_color', null);
  } catch (_) {
    // Yetki yoksa renk girilmeden kalır.
  }
}
