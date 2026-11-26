import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_navigator.dart';
import 'global_filter.dart';

/// Turnuvada aynı anda birden çok aktif sezon (yaş kategorisi: "2026
/// Sezonu +40", "2026 Sezonu +47"). Kural: turnuva + kategori başına tek
/// aktif sezon; kişinin seçtiği kategori tüm ekranlarda ortak (cihazda
/// saklanır). Tek aktif sezonu olan turnuvada hiçbir şey değişmez.
class SeasonCategory {
  SeasonCategory._();

  static const _kPref = 'season_category_v1';

  /// turnuva id → seçilen sezon id.
  static final chosen = ValueNotifier<Map<String, String>>({});

  /// Aktif sezon listesi ya da seçim değişti (bant yeniden çizilir).
  static final changes = ValueNotifier<int>(0);

  static final Map<String, List<CategorySeason>> _active = {};
  static final Map<String, DateTime> _activeAt = {};
  static bool _loaded = false;

  /// "2026 Sezonu +40" → "+40"; kategorisiz adda ad.
  static String labelOf(String seasonName) {
    final m = RegExp(r'(\+\d+|U\d+)\s*$').firstMatch(seasonName.trim());
    return m?.group(1) ?? seasonName.trim();
  }

  /// Ada kategori eki: "MASTERLAR LİGİ" + "2026 Sezonu +40" →
  /// "MASTERLAR LİGİ +40" (kategori yoksa ad aynen).
  static String withCategory(String leagueName, String seasonName) {
    final m = RegExp(r'(\+\d+|U\d+)\s*$').firstMatch(seasonName.trim());
    return m == null ? leagueName : '$leagueName ${m.group(1)}';
  }

  static Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kPref);
      if (raw != null) {
        final m = jsonDecode(raw);
        if (m is Map) {
          chosen.value = {for (final e in m.entries) '${e.key}': '${e.value}'};
        }
      }
    } catch (_) {}
  }

  /// Turnuvanın aktif sezonları (en yeni önce); 5 dk bellekte.
  static Future<List<CategorySeason>> activeOf(String leagueId) async {
    await _load();
    final at = _activeAt[leagueId];
    if (at != null && DateTime.now().difference(at).inMinutes < 5) {
      return _active[leagueId] ?? const [];
    }
    try {
      final rows = await Supabase.instance.client
          .from('seasons')
          .select('id, name, subtitle, start_date')
          .eq('league_id', leagueId)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('start_date', ascending: false)
          .order('name');
      final list = [
        for (final r in rows)
          CategorySeason(
            id: '${r['id']}',
            name: '${r['name'] ?? ''}',
            subtitle: '${r['subtitle'] ?? ''}'.trim(),
          ),
      ];
      _active[leagueId] = list;
      _activeAt[leagueId] = DateTime.now();
      changes.value++;
      // Kayıtlı seçim artık doğrulanabilir: dinleyenler yeniden çizsin.
      if (chosen.value.containsKey(leagueId)) {
        chosen.value = Map.of(chosen.value);
      }
      return list;
    } catch (_) {
      return _active[leagueId] ?? const [];
    }
  }

  /// Bellekteki aktif sezonlar (çizimde beklemeden).
  static List<CategorySeason> activeCached(String leagueId) =>
      _active[leagueId] ?? const [];

  /// Seçili sezon (aktif sezonlar arasındaysa); yoksa null.
  static String? of(String leagueId, [Iterable<String>? activeIds]) {
    final c = chosen.value[leagueId];
    if (c == null) return null;
    final ids = activeIds ?? activeCached(leagueId).map((s) => s.id);
    return ids.contains(c) ? c : null;
  }

  static Future<void> choose(String leagueId, String seasonId) async {
    if (chosen.value[leagueId] == seasonId) return;
    chosen.value = {...chosen.value, leagueId: seasonId};
    changes.value++;
    if (GlobalFilter.leagueId.value == leagueId) {
      GlobalFilter.setSeason(seasonId);
    }
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kPref, jsonEncode(chosen.value));
    } catch (_) {}
  }

  /// Seçim yoksa: futbolcunun oynadığı kategori (birinde oynuyorsa).
  static Future<void> ensureDefault(String leagueId, String? playerId) async {
    final list = await activeOf(leagueId);
    if (list.length < 2 || of(leagueId) != null) return;
    final pid = (playerId ?? '').trim();
    if (pid.isEmpty) return;
    try {
      final rows = await Supabase.instance.client
          .from('season_team_players')
          .select('season_id')
          .eq('player_id', pid)
          .eq('is_active', true)
          .inFilter('season_id', [for (final s in list) s.id]);
      final mine = {for (final r in rows) '${r['season_id']}'};
      // Tek kategoride oynuyorsa o; ikisinde de oynuyorsa ilk (seçince kalır).
      for (final s in list) {
        if (mine.contains(s.id)) {
          await choose(leagueId, s.id);
          return;
        }
      }
    } catch (_) {}
  }

  /// Sezon satırlarından (id, is_active) seçili kategoriyi, yoksa ilk aktifi,
  /// o da yoksa ilk satırı döner. Yönetim ekranları (Haftanın Seçimi vb.).
  static Map<String, dynamic> preferActive(
    String leagueId,
    List<Map<String, dynamic>> rows,
  ) {
    final active = [
      for (final r in rows)
        if (r['is_active'] == true) r,
    ];
    final c = of(leagueId, active.map((r) => '${r['id']}'));
    if (c != null) return active.firstWhere((r) => '${r['id']}' == c);
    return active.isNotEmpty ? active.first : rows.first;
  }
}

class CategorySeason {
  const CategorySeason({
    required this.id,
    required this.name,
    this.subtitle = '',
  });

  final String id;
  final String name;

  /// Sezonun alt başlığı ("+47", "+47 Yaz Ligi"); yıl yazılmaz.
  final String subtitle;

  String get label =>
      subtitle.isNotEmpty ? subtitle : SeasonCategory.labelOf(name);
}

/// Bantta turnuva adının altındaki kategori satırı ("+47 ▾"); dokununca
/// kategoriler açılır. Turnuvada tek aktif sezon varsa hiç çizilmez.
class SeasonCategoryBandLine extends StatelessWidget {
  const SeasonCategoryBandLine({super.key, required this.leagueId});

  final String leagueId;

  Future<void> _pick(
    BuildContext context,
    List<CategorySeason> list,
    String sel,
  ) async {
    // Bant gezginin (Navigator) üstünde çizilir: menü uygulamanın gezgini
    // üzerinden açılır, konum gezginin katmanına göre hesaplanır.
    final nav = appNavigatorKey.currentState;
    final box = context.findRenderObject() as RenderBox?;
    final overlay = nav?.overlay;
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (nav == null || overlay == null || box == null || overlayBox == null) {
      return;
    }
    final at =
        box.localToGlobal(Offset(0, box.size.height)) -
        overlayBox.localToGlobal(Offset.zero);
    final picked = await showMenu<String>(
      context: overlay.context,
      color: const Color(0xFF1E293B),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(at.dx, at.dy + 4, box.size.width, 0),
        Offset.zero & overlayBox.size,
      ),
      items: [
        for (final s in list)
          PopupMenuItem<String>(
            value: s.id,
            child: Row(
              children: [
                Icon(
                  s.id == sel
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 18,
                  color: s.id == sel ? Colors.white : Colors.white38,
                ),
                const SizedBox(width: 10),
                Text(
                  s.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (picked != null) await SeasonCategory.choose(leagueId, picked);
  }

  @override
  Widget build(BuildContext context) {
    final list = SeasonCategory.activeCached(leagueId);
    if (list.length < 2) return const SizedBox.shrink();
    final sel =
        SeasonCategory.of(leagueId, list.map((s) => s.id)) ?? list.first.id;
    final cur = list.firstWhere((s) => s.id == sel, orElse: () => list.first);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _pick(context, list, sel),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                cur.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
            const Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

/// Kategori çipleri (+40 | +47): turnuvanın birden çok aktif sezonu varsa
/// görünür; dokununca seçim tüm ekranlarda değişir.
class SeasonCategoryChips extends StatefulWidget {
  const SeasonCategoryChips({
    super.key,
    required this.leagueId,
    required this.accent,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 8),
    this.background,
  });

  final String leagueId;
  final Color accent;
  final EdgeInsets padding;
  final Color? background;

  @override
  State<SeasonCategoryChips> createState() => _SeasonCategoryChipsState();
}

class _SeasonCategoryChipsState extends State<SeasonCategoryChips> {
  List<CategorySeason> _list = const [];

  @override
  void initState() {
    super.initState();
    _list = SeasonCategory.activeCached(widget.leagueId);
    _fetch();
  }

  @override
  void didUpdateWidget(covariant SeasonCategoryChips old) {
    super.didUpdateWidget(old);
    if (old.leagueId != widget.leagueId) {
      _list = SeasonCategory.activeCached(widget.leagueId);
      _fetch();
    }
  }

  Future<void> _fetch() async {
    final l = await SeasonCategory.activeOf(widget.leagueId);
    if (mounted) setState(() => _list = l);
  }

  @override
  Widget build(BuildContext context) {
    if (_list.length < 2) return const SizedBox.shrink();
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: SeasonCategory.chosen,
      builder: (context, _, _) {
        final sel =
            SeasonCategory.of(widget.leagueId, _list.map((s) => s.id)) ??
            _list.first.id;
        return Container(
          color: widget.background,
          padding: widget.padding,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in _list) ...[
                  if (s != _list.first) const SizedBox(width: 6),
                  _chip(s, s.id == sel),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _chip(CategorySeason s, bool on) {
    return Material(
      color: on
          ? widget.accent.withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.04),
      shape: StadiumBorder(
        side: BorderSide(
          color: on ? widget.accent : Colors.white.withValues(alpha: 0.16),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => SeasonCategory.choose(widget.leagueId, s.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Text(
            s.label,
            style: TextStyle(
              color: on ? Colors.white : Colors.white70,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}
