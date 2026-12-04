/// Özel ada Türkçe ek (sunucudaki tr_ek ile aynı kural): ayrılma ('den') ya
/// da yönelme ('e'). "Galata City" → "'den" / "'ye", "Yeşil FK" → "'dan" /
/// "'ya", "Fenerbahçe 1907" → "'den" / "'ye", "U15" → "'ten" / "'e".
String trEk(String name, String kind) {
  var raw = name.trim().split(RegExp(r'\s+')).last;
  raw = raw.replaceAll(RegExp(r'[^0-9A-Za-zÇĞİIÖŞÜçğıiöşü]+$'), '');
  if (raw.isEmpty) return '';
  const vowels = 'aeıioöuü';
  const ones = ['bir', 'iki', 'üç', 'dört', 'beş', 'altı', 'yedi', 'sekiz', 'dokuz'];
  const tens = ['on', 'yirmi', 'otuz', 'kırk', 'elli', 'altmış', 'yetmiş', 'seksen', 'doksan'];
  const letters = {
    'a': 'a', 'b': 'be', 'c': 'ce', 'ç': 'çe', 'd': 'de', 'e': 'e', 'f': 'fe',
    'g': 'ge', 'ğ': 'ge', 'h': 'he', 'ı': 'ı', 'i': 'i', 'j': 'je', 'k': 'ka',
    'l': 'le', 'm': 'me', 'n': 'ne', 'o': 'o', 'ö': 'ö', 'p': 'pe', 'q': 'kü',
    'r': 're', 's': 'se', 'ş': 'şe', 't': 'te', 'u': 'u', 'ü': 'ü', 'v': 've',
    'w': 've', 'x': 'iks', 'y': 'ye', 'z': 'ze',
  };
  String lower(String s) {
    final b = StringBuffer();
    for (final c in s.split('')) {
      b.write(switch (c) {
        'İ' => 'i',
        'I' => 'ı',
        'Ç' => 'ç',
        'Ş' => 'ş',
        'Ğ' => 'ğ',
        'Ü' => 'ü',
        'Ö' => 'ö',
        _ => c.toLowerCase(),
      });
    }
    return b.toString();
  }

  final w = lower(raw);
  String s;
  final digits = RegExp(r'([0-9]+)$').firstMatch(raw);
  if (digits != null) {
    final n = int.tryParse(digits.group(1)!) ?? 0;
    s = n % 10 != 0
        ? ones[n % 10 - 1]
        : n % 100 != 0
        ? tens[(n % 100) ~/ 10 - 1]
        : n % 1000 != 0
        ? 'yüz'
        : 'bin';
  } else if (raw == raw.toUpperCase() && raw.length <= 5) {
    s = letters[w.substring(w.length - 1)] ?? w;
  } else if (RegExp(r'[^aeıioöuü]y$').hasMatch(w)) {
    s = '${w.substring(0, w.length - 1)}i';
  } else {
    s = w;
  }
  String? lastV;
  for (var i = s.length - 1; i >= 0; i--) {
    if (vowels.contains(s[i])) {
      lastV = s[i];
      break;
    }
  }
  final back = 'aıou'.contains(lastV ?? 'e');
  final end = s.substring(s.length - 1);
  final endsV = vowels.contains(end);
  final hard = 'fstkçşhp'.contains(end);
  if (kind == 'den') {
    return "'${hard ? 't' : 'd'}${back ? 'an' : 'en'}";
  }
  return "'${endsV ? 'y' : ''}${back ? 'a' : 'e'}";
}
