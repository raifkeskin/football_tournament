import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/app_accent.dart';
import '../../core/utils/friendly_error.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import 'sub_teams.dart';

SupabaseClient get _sb => Supabase.instance.client;

/// Kulüp bağlantısı penceresi (takım sayfasındaki Alt takımlar şeridinden):
/// takımı bir kulübün (ana takımın) alt takımı yapar ya da bu takıma alt
/// takım ekler / çıkarır. Değişiklik olduysa true.
Future<bool> showClubLinkDialog(
  BuildContext context, {
  required String teamId,
  required String teamName,
  String? seasonId,
}) async {
  final changed = await showAdminPopup<bool>(
    context: context,
    builder: (ctx) =>
        _ClubLinkDialog(teamId: teamId, teamName: teamName, seasonId: seasonId),
  );
  return changed == true;
}

/// "Yeşilköy Spor U19" → ("Yeşilköy Spor", "U19").
(String, String?) _splitCategory(String name) {
  final m = RegExp(
    r'^(.*?)\s+(U\d{1,2})\s*$',
    caseSensitive: false,
  ).firstMatch(name.trim());
  if (m == null) return (name.trim(), null);
  return (m.group(1)!.trim(), m.group(2)!.toUpperCase());
}

class _ClubLinkDialog extends StatefulWidget {
  const _ClubLinkDialog({
    required this.teamId,
    required this.teamName,
    this.seasonId,
  });

  final String teamId;
  final String teamName;
  final String? seasonId;

  @override
  State<_ClubLinkDialog> createState() => _ClubLinkDialogState();
}

class _ClubLinkDialogState extends State<_ClubLinkDialog> {
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _seasonCategory;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await SubTeams.load([widget.teamId]);
    // Sezon alt başlığı "U19" ise varsayılan kategori o.
    final sid = widget.seasonId;
    if (sid != null && _seasonCategory == null) {
      try {
        final r = await _sb
            .from('seasons')
            .select('subtitle')
            .eq('id', sid)
            .maybeSingle();
        final sub = (r?['subtitle'] ?? '').toString().trim();
        final m = RegExp(r'^U\d{1,2}', caseSensitive: false).firstMatch(sub);
        _seasonCategory = m?.group(0)?.toUpperCase();
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _run(Future<void> Function() op, String ok) async {
    setState(() => _busy = true);
    try {
      await op();
      _changed = true;
      await SubTeams.load([widget.teamId]);
      final msg = _created ?? ok;
      _created = null;
      if (mounted && msg.isNotEmpty) _snack(msg);
    } catch (e) {
      if (mounted) _snack(friendlyErrorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<String?> _pickCategory(String? initial) =>
      showAdminOptionPicker<String>(
        context: context,
        title: 'Yaş kategorisi',
        items: [for (var a = 21; a >= 7; a--) 'U$a'],
        labelBuilder: (c) => c,
        selected: initial,
      );

  /// Bu takımı bir kulübün alt takımı yap.
  Future<void> _setParent() async {
    final (base, cat) = _splitCategory(widget.teamName);
    final parent = await _pickTeam(
      context,
      title: 'Kulübü (ana takım) seç',
      initialQuery: base,
      exclude: {widget.teamId},
    );
    if (parent == null || !mounted) return;
    final c = await _pickCategory(cat ?? _seasonCategory);
    if (c == null) return;
    await _run(
      () => _sb.rpc(
        'team_parent_set',
        params: {
          'p_team': widget.teamId,
          'p_parent': parent.id,
          'p_category': c,
        },
      ),
      '${parent.name} kulübüne $c olarak bağlandı.',
    );
  }

  /// Kulübün turnuvalarında bu kategorinin aktif sezonu ("2026 Sezonu
  /// U19"); yoksa null.
  Future<(String, String)?> _categorySeason(String cat) async {
    try {
      final st = await _sb
          .from('season_teams')
          .select('seasons!inner(league_id)')
          .eq('team_id', widget.teamId);
      final leagues = {
        for (final r in st)
          if (r['seasons'] is Map) '${(r['seasons'] as Map)['league_id']}',
      }.toList();
      if (leagues.isEmpty) return null;
      final rows = await _sb
          .from('seasons')
          .select('id, name')
          .inFilter('league_id', leagues)
          .ilike('subtitle', cat)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('start_date', ascending: false)
          .limit(1);
      if (rows.isEmpty) return null;
      return ('${rows.first['id']}', '${rows.first['name'] ?? ''}');
    } catch (_) {
      return null;
    }
  }

  /// Kulübün yeni alt takımını oluşturur.
  Future<void> _createChild() async {
    final kids = SubTeams.cachedChildren(widget.teamId) ?? const [];
    final taken = {for (final k in kids) k.category};
    final c = await _pickCategory(
      _seasonCategory != null && !taken.contains(_seasonCategory)
          ? _seasonCategory
          : null,
    );
    if (c == null || !mounted) return;
    if (taken.contains(c)) {
      _snack('Bu kulübün $c takımı zaten var.');
      return;
    }
    setState(() => _busy = true);
    final season = await _categorySeason(c);
    if (!mounted) return;
    await _run(() async {
      final res = await _sb.rpc(
        'team_sub_create',
        params: {
          'p_parent': widget.teamId,
          'p_category': c,
          'p_season': ?season?.$1,
        },
      );
      final added = res is Map && res['added'] == true;
      _created = added
          ? '${widget.teamName} $c oluşturuldu, ${season!.$2} '
                'sezonuna eklendi.'
          : '${widget.teamName} $c oluşturuldu.';
    }, '');
  }

  String? _created;

  /// Bu takıma alt takım ekle.
  Future<void> _addChild() async {
    final kids = SubTeams.cachedChildren(widget.teamId) ?? const [];
    final child = await _pickTeam(
      context,
      title: 'Alt takım seç',
      initialQuery: widget.teamName,
      exclude: {widget.teamId, for (final k in kids) k.id},
    );
    if (child == null || !mounted) return;
    final c = await _pickCategory(_splitCategory(child.name).$2);
    if (c == null) return;
    await _run(
      () => _sb.rpc(
        'team_parent_set',
        params: {
          'p_team': child.id,
          'p_parent': widget.teamId,
          'p_category': c,
        },
      ),
      '${child.name} alt takım ($c) olarak eklendi.',
    );
  }

  Future<void> _remove(String teamId, String msg) => _run(
    () => _sb.rpc('team_parent_remove', params: {'p_team': teamId}),
    msg,
  );

  Widget _linkRow(
    SubTeam t, {
    required String sub,
    required VoidCallback onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
                Text(
                  sub,
                  style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Bağlantıyı kaldır',
            onPressed: _busy ? null : onRemove,
            icon: const Icon(Icons.link_off_rounded, color: Color(0xFFF87171)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parent = SubTeams.cachedParent(widget.teamId);
    final kids = SubTeams.cachedChildren(widget.teamId) ?? const [];
    return AdminDialogCloseOverlay(
      onClose: () => Navigator.pop(context, _changed),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminDialogHeader(
              icon: Icons.account_tree_rounded,
              title: 'Kulüp Bağlantısı',
              subtitle: widget.teamName,
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (parent != null) ...[
              // Alt takım: kulübü ve kategorisi; tek kademe (kendi alt
              // takımı olamaz).
              _linkRow(
                parent,
                sub: 'Kulübü · bu takım ${parent.category}',
                onRemove: () =>
                    _remove(widget.teamId, 'Kulüp bağlantısı kaldırıldı.'),
              ),
            ] else ...[
              if (kids.isEmpty) ...[
                const Text(
                  'Bu takım bir kulübün alt yaş takımıysa kulübünü seç; '
                  'kulübün ana takımıysa alt takımlarını ekle.',
                  style: TextStyle(color: kAdminMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                AdminPrimaryButton(
                  icon: Icons.link_rounded,
                  label: 'KULÜBÜNÜ SEÇ',
                  busy: _busy,
                  onPressed: _setParent,
                ),
                const SizedBox(height: 10),
              ] else
                for (final k in kids)
                  _linkRow(
                    k,
                    sub: 'Alt takım · ${k.category}',
                    onRemove: () =>
                        _remove(k.id, '${k.name} alt takımlardan çıkarıldı.'),
                  ),
              // Kulübün yeni alt takımı (ad + kategori, logo ve renkler
              // kopyalanır; varsa kategori sezonuna da eklenir). Adı zaten
              // "… U19" olan takımda gösterilmez.
              if (_splitCategory(widget.teamName).$2 == null) ...[
                AdminPrimaryButton(
                  icon: Icons.add_rounded,
                  label: 'YENİ ALT TAKIM OLUŞTUR',
                  busy: _busy,
                  onPressed: _createChild,
                ),
                const SizedBox(height: 8),
              ],
              AdminSecondaryButton(
                label: 'VAR OLAN TAKIMI BAĞLA',
                onPressed: _busy ? null : _addChild,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TeamHit {
  const _TeamHit(this.id, this.name, this.logo);
  final String id;
  final String name;
  final String logo;
}

/// Takım arama penceresi (ada göre, en fazla 25).
Future<_TeamHit?> _pickTeam(
  BuildContext context, {
  required String title,
  required String initialQuery,
  required Set<String> exclude,
}) => showAdminPopup<_TeamHit>(
  context: context,
  builder: (ctx) =>
      _TeamSearch(title: title, initialQuery: initialQuery, exclude: exclude),
);

class _TeamSearch extends StatefulWidget {
  const _TeamSearch({
    required this.title,
    required this.initialQuery,
    required this.exclude,
  });

  final String title;
  final String initialQuery;
  final Set<String> exclude;

  @override
  State<_TeamSearch> createState() => _TeamSearchState();
}

class _TeamSearchState extends State<_TeamSearch> {
  late final _ctrl = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  List<_TeamHit> _hits = const [];
  bool _loading = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _search(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final query = q.trim();
    final seq = ++_seq;
    if (query.length < 2) {
      setState(() => _hits = const []);
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await _sb
          .from('teams')
          .select('id, name, logo_url')
          .ilike('name', '%${query.replaceAll('%', '')}%')
          .order('name')
          .limit(25);
      if (!mounted || seq != _seq) return;
      setState(() {
        _hits = [
          for (final r in rows)
            if (!widget.exclude.contains('${r['id']}'))
              _TeamHit(
                '${r['id']}',
                '${r['name'] ?? ''}',
                '${r['logo_url'] ?? ''}',
              ),
        ];
        _loading = false;
      });
    } catch (_) {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminDialogCloseOverlay(
      onClose: () => Navigator.pop(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminDialogHeader(icon: Icons.search_rounded, title: widget.title),
            TextField(
              controller: _ctrl,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: adminInputDecoration(
                hint: 'Takım adı',
                icon: Icons.search_rounded,
              ),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 300),
                  () => _search(v),
                );
              },
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.4,
              ),
              child: _loading && _hits.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _hits.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Takım bulunamadı.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kAdminMuted),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final h in _hits)
                          ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: SizedBox(
                                width: 32,
                                height: 32,
                                child: h.logo.isEmpty
                                    ? ColoredBox(
                                        color: const Color(0xFF1E293B),
                                        child: Icon(
                                          Icons.shield_outlined,
                                          size: 18,
                                          color: AppAccent.light,
                                        ),
                                      )
                                    : WebSafeImage(
                                        url: h.logo,
                                        fit: BoxFit.cover,
                                      ),
                              ),
                            ),
                            title: Text(
                              h.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            onTap: () => Navigator.pop(context, h),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
