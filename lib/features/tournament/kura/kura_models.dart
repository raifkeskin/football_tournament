import 'package:flutter/material.dart';

import '../../../core/utils/string_utils.dart';
import '../../../core/utils/team_name.dart';

/// Play-Off canlı kurası: sunucudaki `playoff_kura_get` / Broadcast durumu.
///
/// Görünüm (config) kura başında sabittir; durum (adım, dolu torbalar,
/// açılan toplar) her tıklamada değişir. Sonuçların yalnız açılanı gelir.

int _int(Object? v, [int d = 0]) =>
    v is num ? v.toInt() : int.tryParse('$v') ?? d;

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

List<Map<String, dynamic>> _maps(Object? v) => [
  for (final x in (v is List ? v : const []))
    if (x is Map) Map<String, dynamic>.from(x),
];

Color _hex(String? s, Color d) {
  final h = (s ?? '').replaceAll('#', '');
  final n = int.tryParse(h, radix: 16);
  if (n == null || h.length != 6) return d;
  return Color(0xFF000000 | n);
}

const _colorNames = {
  0xFF6BBF59: 'yeşil',
  0xFF9B87E0: 'mor',
  0xFF2EA8E0: 'mavi',
  0xFFE5393A: 'kırmızı',
  0xFFF59E0B: 'turuncu',
  0xFFEC4899: 'pembe',
  0xFF14B8A6: 'turkuaz',
  0xFF94A3B8: 'gri',
};

const _monthsShort = [
  'Oca',
  'Şub',
  'Mar',
  'Nis',
  'May',
  'Haz',
  'Tem',
  'Ağu',
  'Eyl',
  'Eki',
  'Kas',
  'Ara',
];
const _months = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
const _days = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String _two(int n) => n.toString().padLeft(2, '0');

class KuraTeam {
  const KuraTeam({required this.id, required this.name, this.short, this.logo});

  final String id;
  final String name;
  final String? short;
  final String? logo;

  /// Kartta / ağaçta: kısa ad, yoksa sadeleşmiş ad.
  String get display =>
      (short ?? '').trim().isNotEmpty ? short!.trim() : shortTeamName(name);

  String get logoUrl => logo ?? '';
}

class KuraMember {
  const KuraMember(this.idx, this.seed, this.teamId);

  final int idx;
  final int seed;
  final String teamId;
}

class KuraSlot {
  const KuraSlot(this.tie, this.side, this.pos);

  final String tie;
  final String side;
  final int pos;
}

class KuraPool {
  KuraPool.fromMap(Map<String, dynamic> m)
    : code = '${m['code']}',
      stage = _int(m['stage']),
      no = _int(m['no']),
      label = m['name']?.toString(),
      color = _hex(m['color']?.toString(), const Color(0xFF94A3B8)),
      lo = _int(m['lo']),
      hi = _int(m['hi']),
      randomCard = m['card'] == 'random',
      members = [
        for (final x in _maps(m['members']))
          KuraMember(_int(x['idx']), _int(x['seed']), '${x['team_id']}'),
      ],
      slots = [
        for (final x in _maps(m['slots']))
          KuraSlot('${x['tie']}', '${x['side']}', _int(x['pos'])),
      ];

  final String code;
  final int stage;
  final int no;

  /// Fikstür kurasında grup adı ("A Grubu"); yoksa "1. Torba".
  final String? label;
  final Color color;
  final int lo;
  final int hi;

  /// Kart da kurayla (Kart Torbası) belirlenir.
  final bool randomCard;
  final List<KuraMember> members;
  final List<KuraSlot> slots;

  String get name => (label ?? '').isNotEmpty ? label! : '$no. Torba';

  /// "7.–10. sıradaki takımlar" (sıralama yoksa "Kura").
  String range(bool ranked) {
    if (!ranked) return 'Kura';
    return lo == hi ? '$lo. sıradaki takım' : '$lo.–$hi. sıradaki takımlar';
  }

  /// Ağaç kartında kısa: "1. Torba" (sıra aralığı yazılmaz).
  String get hint => name;

  String get colorName => _colorNames[color.toARGB32()] ?? 'renkli';

  KuraMember? member(int idx) => members.where((m) => m.idx == idx).firstOrNull;

  /// Kart topunun yazısı: "P3"; aynı kartta iki yuva varsa "P3 E" / "P3 D".
  String cardLabel(KuraConfig c, String tie, String side) {
    final l = c.tieOf[tie]?.label ?? tie;
    final twice = slots.where((s) => s.tie == tie).length > 1;
    return twice ? '$l ${side == 'h' ? 'E' : 'D'}' : l;
  }
}

/// Bir tarafın kaynağı: sıradaki takım, havuzdan çekilen ya da galip.
class KuraSrc {
  KuraSrc.fromMap(Map<String, dynamic> m)
    : t = '${m['t']}',
      pool = m['pool']?.toString(),
      pos = m['pos'] == null ? null : _int(m['pos']),
      tie = m['tie']?.toString(),
      seed = m['seed'] == null ? null : _int(m['seed']);

  final String t;
  final String? pool;
  final int? pos;
  final String? tie;
  final int? seed;
}

class KuraTie {
  KuraTie.fromMap(Map<String, dynamic> m)
    : code = '${m['code']}',
      label = '${m['label'] ?? m['code']}',
      stage = _int(m['stage']),
      y = _num(m['y']),
      date = DateTime.tryParse('${m['date'] ?? ''}'),
      h = KuraSrc.fromMap(Map<String, dynamic>.from(m['h'] as Map? ?? {})),
      a = KuraSrc.fromMap(Map<String, dynamic>.from(m['a'] as Map? ?? {}));

  final String code;
  final String label;
  final int stage;
  final double y;
  final DateTime? date;
  final KuraSrc h;
  final KuraSrc a;

  KuraSrc src(String side) => side == 'h' ? h : a;

  /// "9 Oca 22:00"
  String? get dateShort {
    final d = date;
    if (d == null) return null;
    return '${d.day} ${_monthsShort[d.month - 1]} ${_two(d.hour)}:${_two(d.minute)}';
  }

  /// "9 Ocak Cumartesi · 22:00"
  String? get dateLong {
    final d = date;
    if (d == null) return null;
    return '${d.day} ${_months[d.month - 1]} ${_days[d.weekday - 1]} · '
        '${_two(d.hour)}:${_two(d.minute)}';
  }
}

class KuraStep {
  const KuraStep(this.pool, this.tie, this.side);

  final String pool;

  /// Kart sırayla doluyorsa önceden bilinir; kurayla belirleniyorsa null.
  final String? tie;
  final String? side;
}

class KuraConfig {
  KuraConfig.fromMap(Map<String, dynamic> m)
    : name = '${m['name'] ?? 'Play-Off'}',
      kind = '${m['kind'] ?? 'playoff'}',
      season = m['season']?.toString() ?? '',
      fixtureDouble = (m['fixture'] as Map?)?['double'] == true,
      leagueName = (m['league'] as Map?)?['name']?.toString() ?? '',
      leagueLogo = (m['league'] as Map?)?['logo']?.toString() ?? '',
      ranked = m['ranked'] != false,
      rows = _int(m['rows'], 1),
      stageNames = {
        for (final s in _maps(m['stages'])) _int(s['no']): '${s['name']}',
      },
      ties = [for (final t in _maps(m['ties'])) KuraTie.fromMap(t)],
      pools = [for (final p in _maps(m['pools'])) KuraPool.fromMap(p)],
      ranking = [
        for (final x
            in (m['ranking'] is List ? m['ranking'] as List : const []))
          '$x',
      ],
      teams = {
        for (final e
            in (m['teams'] is Map
                    ? Map<String, dynamic>.from(m['teams'] as Map)
                    : const <String, dynamic>{})
                .entries)
          e.key: KuraTeam(
            id: e.key,
            name: '${(e.value as Map)['name'] ?? ''}',
            short: (e.value as Map)['short']?.toString(),
            logo: (e.value as Map)['logo']?.toString(),
          ),
      },
      steps = [
        for (final s in _maps(m['steps']))
          KuraStep('${s['pool']}', s['tie']?.toString(), s['side']?.toString()),
      ];

  final String name;

  /// 'playoff' | 'fixture'
  final String kind;

  /// Fikstür kurasında sezon adı.
  final String season;

  /// Fikstür kurası çift devreli mi.
  final bool fixtureDouble;
  final String leagueName;
  final String leagueLogo;
  final bool ranked;
  final int rows;
  final Map<int, String> stageNames;
  final List<KuraTie> ties;
  final List<KuraPool> pools;
  final List<String> ranking;
  final Map<String, KuraTeam> teams;
  final List<KuraStep> steps;

  late final Map<String, KuraTie> tieOf = {for (final t in ties) t.code: t};
  late final Map<String, KuraPool> poolOf = {for (final p in pools) p.code: p};
  late final int stages = ties.fold(0, (a, t) => t.stage > a ? t.stage : a);

  String stageName(int no) => stageNames[no] ?? '$no. Tur';

  /// Turun kura başlığı: "PLAY-OFF KURASI".
  String phaseTitle(int stage) => '${stageName(stage).trUpper} KURASI';

  List<KuraPool> poolsOf(int stage) => [
    for (final p in pools)
      if (p.stage == stage) p,
  ];

  /// Ağaç çizgileri: (kaynak, hedef, taraf).
  late final List<(String, String, String)> edges = [
    for (final t in ties)
      for (final side in const ['h', 'a'])
        if (t.src(side).t == 'win' && t.src(side).tie != null)
          (t.src(side).tie!, t.code, side),
  ];

  String? seedTeam(int seed) =>
      seed >= 1 && seed <= ranking.length ? ranking[seed - 1] : null;

  int? seedOf(String teamId) {
    final i = ranking.indexOf(teamId);
    return i < 0 ? null : i + 1;
  }
}

class KuraReveal {
  KuraReveal.fromMap(Map<String, dynamic> m)
    : i = _int(m['i']),
      pool = '${m['pool']}',
      idx = _int(m['idx']),
      tie = '${m['tie']}',
      side = '${m['side']}';

  final int i;
  final String pool;
  final int idx;
  final String tie;
  final String side;
}

/// Kuranın bir anı. [step] kadar top açılmıştır.
class KuraState {
  KuraState({
    required this.id,
    required this.bracketId,
    required this.seasonId,
    required this.mode,
    required this.status,
    required this.seq,
    required this.step,
    required this.total,
    required this.filled,
    required this.revealed,
    required this.config,
    required this.canControl,
    this.scheduledAt,
    this.auto = false,
    this.kind = 'playoff',
  });

  factory KuraState.fromMap(
    Map<String, dynamic> m, {
    KuraConfig? config,
    bool? canControl,
  }) {
    final cfg = m['config'] is Map
        ? KuraConfig.fromMap(Map<String, dynamic>.from(m['config'] as Map))
        : config!;
    return KuraState(
      id: '${m['id']}',
      bracketId: '${m['bracket_id']}',
      seasonId: '${m['season_id']}',
      mode: '${m['mode']}',
      status: '${m['status']}',
      seq: _int(m['seq']),
      step: _int(m['step']),
      total: _int(m['total'], cfg.steps.length),
      filled: {
        for (final x in (m['filled'] is List ? m['filled'] as List : const []))
          '$x',
      },
      revealed: [for (final r in _maps(m['revealed'])) KuraReveal.fromMap(r)],
      config: cfg,
      canControl: m['can_control'] == true || (canControl ?? false),
      scheduledAt: DateTime.tryParse('${m['scheduled_at'] ?? ''}')?.toLocal(),
      auto: m['auto'] == true,
      kind: '${m['kind'] ?? cfg.kind}',
    );
  }

  final String id;
  final String bracketId;
  final String seasonId;
  final String mode;
  final String status;
  final int seq;
  final int step;
  final int total;
  final Set<String> filled;
  final List<KuraReveal> revealed;
  final KuraConfig config;
  final bool canControl;

  /// Planlı kuranın saati.
  final DateTime? scheduledAt;

  /// Sunucu otomatik yürütüyor (adımlar arası ~18 sn); ekrandan ilerletilmez.
  final bool auto;

  /// 'playoff' | 'fixture' (fikstür kurası: torba = grup, kart = 1. hafta maçı).
  final String kind;

  bool get isFixture => kind == 'fixture';

  bool get isProva => mode == 'prova';
  bool get isScheduled => status == 'scheduled';
  bool get isLive => status == 'live';
  bool get isDone => status == 'done';
  bool get isCancelled => status == 'cancelled';

  /// Aynı kuranın [step] / [filled] kadar ilerlemiş hali (animasyon adımları).
  KuraState at({int? step, Set<String>? filled, String? status}) => KuraState(
    id: id,
    bracketId: bracketId,
    seasonId: seasonId,
    mode: mode,
    status: status ?? this.status,
    seq: seq,
    step: step ?? this.step,
    total: total,
    filled: filled ?? this.filled,
    revealed: revealed,
    config: config,
    canControl: canControl,
    scheduledAt: scheduledAt,
    auto: auto,
    kind: kind,
  );

  /// Açılmış toplar (bu ana kadar).
  Iterable<KuraReveal> get shown => revealed.take(step);

  /// Sıradaki topun turu (bittiyse null).
  int? get phase {
    if (step >= config.steps.length) return null;
    return config.poolOf[config.steps[step].pool]?.stage;
  }

  /// Sıradaki topun torbası (bittiyse null). Torbalar tek tek çekilir.
  KuraPool? get curPool {
    if (step >= config.steps.length) return null;
    return config.poolOf[config.steps[step].pool];
  }

  /// Sıradaki topun torbası doldu mu.
  bool get ready {
    final p = curPool;
    return p == null || filled.contains(p.code);
  }

  /// 'begin' | 'fill' | 'draw' | 'done'
  String get nextAct => isScheduled
      ? 'begin'
      : step >= total
      ? 'done'
      : ready
      ? 'draw'
      : 'fill';

  /// Kart Torbası'nda kalan kartlar (torba doluysa), kart sırasıyla.
  List<String> cardsLeft(String pool) {
    final p = config.poolOf[pool];
    if (p == null || !filled.contains(pool)) return const [];
    final used = {
      for (final r in shown)
        if (r.pool == pool) '${r.tie}:${r.side}',
    };
    final out = [
      for (final sl in p.slots)
        if (!used.contains('${sl.tie}:${sl.side}'))
          p.cardLabel(config, sl.tie, sl.side),
    ];
    out.sort((a, b) {
      final l = a.length.compareTo(b.length);
      return l != 0 ? l : a.compareTo(b);
    });
    return out;
  }

  /// Torbada kalan top sayısı.
  int left(String pool) {
    final p = config.poolOf[pool];
    if (p == null) return 0;
    if (!filled.contains(pool)) return 0;
    return p.members.length - shown.where((r) => r.pool == pool).length;
  }

  /// Torbada kalan takımlar (sıralı).
  List<KuraMember> leftMembers(String pool) {
    final p = config.poolOf[pool];
    if (p == null) return const [];
    final used = {
      for (final r in shown)
        if (r.pool == pool) r.idx,
    };
    return [
      for (final m in p.members)
        if (!used.contains(m.idx)) m,
    ];
  }

  /// Kartın tarafındaki takım (belliyse).
  String? teamAt(String tie, String side) {
    final t = config.tieOf[tie];
    if (t == null) return null;
    final s = t.src(side);
    if (s.t == 'seed' && s.seed != null) return config.seedTeam(s.seed!);
    if (s.t == 'pool') {
      for (final r in shown) {
        if (r.tie == tie && r.side == side) {
          final m = config.poolOf[r.pool]?.member(r.idx);
          return m?.teamId;
        }
      }
    }
    return null;
  }

  /// Galip kaynağının adayları: kaynak kartın iki takımı da belliyse ikisi.
  /// İkiden fazla aday olacaksa null (düz yazı: "Ç1 galibi").
  List<String>? candidates(String tie, String side) {
    final t = config.tieOf[tie];
    if (t == null) return null;
    final s = t.src(side);
    if (s.t != 'win' || s.tie == null) return null;
    final from = config.tieOf[s.tie!];
    if (from == null) return null;
    if (from.h.t == 'win' || from.a.t == 'win') return null;
    final a = teamAt(from.code, 'h');
    final b = teamAt(from.code, 'a');
    if (a == null || b == null) return null;
    return [a, b];
  }

  /// Boş tarafın yazısı: "1. Torba", "P1 galibi".
  String hint(String tie, String side) {
    final t = config.tieOf[tie];
    if (t == null) return '';
    final s = t.src(side);
    if (s.t == 'pool') {
      return config.poolOf[s.pool]?.hint ?? 'Kura';
    }
    if (s.t == 'win') {
      final from = config.tieOf[s.tie];
      return '${from?.label ?? s.tie} galibi';
    }
    if (s.t == 'seed') return '${s.seed}. sıra';
    if (s.t == 'bye') return 'Bay';
    return '';
  }

  /// Bu taraf kurayla mı doluyor (havuz rengi için).
  KuraPool? poolAt(String tie, String side) {
    final s = config.tieOf[tie]?.src(side);
    if (s?.t != 'pool') return null;
    return config.poolOf[s!.pool];
  }

  /// Kartta kurayla dolacak taraf kalmadı mı (maç kartı gösterilir).
  bool tieDrawn(String tie) {
    final t = config.tieOf[tie];
    if (t == null) return false;
    for (final side in const ['h', 'a']) {
      if (t.src(side).t == 'pool' && teamAt(tie, side) == null) return false;
    }
    return true;
  }

  KuraTeam? team(String? id) => id == null ? null : config.teams[id];

  /// Sıradaki topun hedefi (kart sırayla doluyorsa).
  KuraStep? get nextStep =>
      step < config.steps.length ? config.steps[step] : null;
}

/// Kart başlığı: "PLAY-OFF · P3".
String kuraTieTitle(KuraConfig c, KuraTie t) =>
    '${c.stageName(t.stage)} - ${t.label}';

/// Çekilen takımın gideceği kart: "P3". Ev sahibi / deplasman yazılmaz
/// (eşleşmeler aynı sahalarda oynanır; böyle bir ayar yok).
String kuraTarget(KuraConfig c, KuraPool p, KuraTie t, String side) => t.label;

/// Kurayı o an izleyenler (Realtime Presence): uygulama ve web.
class KuraViewers {
  const KuraViewers({this.app = 0, this.web = 0});

  final int app;
  final int web;

  int get total => app + web;
}
