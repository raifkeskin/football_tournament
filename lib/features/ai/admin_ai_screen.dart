import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/services/active_tournament.dart';
import '../../core/services/app_session.dart';
import '../../core/utils/db_error_text.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../match/utils/season_match_settings.dart';
import 'ai_packages_screen.dart';
import 'ai_usage_items.dart';
import '../packages/package_center_screen.dart';

/// Yapay Zekâ Yönetimi (yalnız admin):
///  * Turnuva + sezon (yalnız devam eden sezonlar; biten sezonda ücretli
///    işlemler kendiliğinden kapanır): üyelik paketi, ücretli işlemler için
///    Pakete göre / Açık / Kapalı, sezonun aylık sınırı. Paketler ayrı ekranda.
///  * Esame ve gol videosu için model (Flash / Pro); sunucu her işlemde
///    okur, uygulama güncellemesi gerekmez.
///  * Esame okuma düşünme seviyesi (kısa / uzun) ve maç başına takım okuma
///    sınırı (admin hariç).
///  * İşlemler sezon parametrelerine bağlı (sunucu kuralı): basketbolda yok,
///    sezonda Canlı Yayın kapalıysa gol kesiti / önemli an kapalı; ilgili
///    ayarlar soluk görünür.
///  * Kullanım: seçili turnuvanın işlemleri (TL, işlem anındaki TCMB kuruyla).
///  * Model, esame, spor editörü, tarama sınırı tüm turnuvalar için ortak.
class AdminAiScreen extends StatefulWidget {
  const AdminAiScreen({super.key});

  @override
  State<AdminAiScreen> createState() => _AdminAiScreenState();
}

typedef _Season = ({String id, String name, bool autoPublish, bool commentary});

/// Sezon parametresinden gelen kapanma (elle açılamaz).
const _blockedReasons = {'finished', 'sport', 'no_stream'};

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

class _AdminAiScreenState extends State<AdminAiScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  List<LeagueChoice>? _leagues;
  String? _leagueId;
  List<_Season>? _seasons;
  String? _seasonId;

  Map<String, dynamic>? _settings;

  /// Seçili sezonun paketi, işlem durumları ve harcaması (ai_season_state).
  Map<String, dynamic>? _state;
  List<Map<String, dynamic>>? _packages;

  /// İşler dönemi; null = tüm zamanlar.
  DateTime? _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<AiUsageRow>? _ops;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadLeagues();
    _loadSettings();
    _loadPackages();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _loadLeagues() async {
    try {
      final rows = await _sb.rpc('ai_admin_leagues') as List;
      final list = [
        for (final r in rows)
          LeagueChoice(
            id: r['id'].toString(),
            name: (r['name'] ?? '').toString(),
            logoUrl: (r['logo_url'] ?? '').toString(),
          ),
      ];
      if (!mounted) return;
      final current = ActiveTournament.currentLeagueId.value;
      setState(() {
        _leagues = list;
        _leagueId = list.any((l) => l.id == current)
            ? current
            : list.firstOrNull?.id;
      });
      _loadOps();
      await _loadSeasons();
    } catch (e) {
      if (mounted) {
        setState(() => _leagues = const []);
        _snack('Turnuvalar yüklenemedi: $e');
      }
    }
  }

  Future<void> _loadSeasons() async {
    final id = _leagueId;
    if (id == null) return;
    try {
      // Yalnız devam eden sezonlar (biten sezonda ücretli işlemler kapalı).
      final rows =
          await _sb.rpc('ai_admin_seasons', params: {'p_league_id': id})
              as List;
      final list = <_Season>[
        for (final r in rows)
          (
            id: r['id'].toString(),
            name: (r['name'] ?? '').toString(),
            autoPublish: r['auto_publish'] != false,
            commentary: r['commentary'] == true,
          ),
      ];
      final def = rows
          .where((r) => r['is_default'] == true)
          .firstOrNull?['id']
          ?.toString();
      if (!mounted || id != _leagueId) return;
      setState(() {
        _seasons = list;
        _seasonId = list.any((s) => s.id == def) ? def : list.firstOrNull?.id;
      });
      await _loadState();
    } catch (e) {
      if (mounted) _snack('Sezonlar yüklenemedi: ${dbErrorText(e)}');
    }
  }

  Future<void> _loadState() async {
    final sid = _seasonId;
    setState(() => _state = null);
    if (sid == null) return;
    try {
      final r = await _sb.rpc('ai_season_state', params: {'p_season_id': sid});
      if (mounted && sid == _seasonId) {
        setState(() => _state = Map<String, dynamic>.from(r as Map));
      }
    } catch (e) {
      if (mounted) _snack('Sezon ayarları okunamadı: ${dbErrorText(e)}');
    }
  }

  Future<void> _loadPackages() async {
    try {
      final rows = await _sb.rpc('ai_packages_list') as List;
      if (mounted) {
        setState(() {
          _packages = [for (final r in rows) Map<String, dynamic>.from(r)];
        });
      }
    } catch (e) {
      if (mounted) setState(() => _packages = const []);
    }
  }

  Future<void> _seasonCall(String fn, Map<String, dynamic> params) async {
    setState(() => _busy = true);
    try {
      await _sb.rpc(fn, params: params);
      final sid = _seasonId;
      if (sid != null) SeasonMatchSettings.invalidate(sid);
      await _loadState();
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: ${dbErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPackage() async {
    final sid = _seasonId;
    if (sid == null) return;
    final items = <Map<String, dynamic>?>[
      null,
      for (final p in _packages ?? const <Map<String, dynamic>>[])
        if ((p['audience'] ?? 'tournament') == 'tournament') p,
    ];
    final current = _state?['package_id']?.toString();
    final picked = await showAdminOptionPicker<Map<String, dynamic>?>(
      context: context,
      title: 'Üyelik paketi',
      items: items,
      labelBuilder: (p) =>
          p == null ? 'Paket yok · önemli anlar hariç açık' : '${p['name']}',
      selected: items
          .where((p) => (p?['id']?.toString()) == current)
          .firstOrNull,
    );
    if (!mounted) return;
    final id = picked?['id']?.toString();
    if (picked == null && current == null) return;
    if (id == current) return;
    await _seasonCall('ai_season_set_package', {
      'p_season_id': sid,
      'p_package_id': id,
    });
  }

  Future<void> _openPackages() async {
    await PackageCenterScreen.open(context);
    if (!mounted) return;
    await _loadPackages();
    await _loadState();
  }

  Future<void> _pickLimit() async {
    final sid = _seasonId;
    if (sid == null) return;
    final current = (_state?['monthly_usd'] as num?)?.toDouble();
    const items = <double?>[null, 1, 2, 3, 5, 10, 20];
    final picked = await showAdminOptionPicker<double?>(
      context: context,
      title: 'Sezonun aylık sınırı',
      items: items,
      labelBuilder: (v) => v == null ? 'Sınırsız' : _usd(v),
      selected: items.where((v) => v == current).firstOrNull,
    );
    if (!mounted || picked == current) return;
    await _seasonCall('ai_season_set_limit', {
      'p_season_id': sid,
      'p_usd': picked,
    });
  }

  /// Pakete göre / Açık / Kapalı.
  Widget _tri(String feature, String current, {bool enabled = true}) {
    Widget tab(String value, String label) {
      final on = value == current;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              color: on
                  ? kAdminAccent.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: on ? kAdminAccent : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _busy || on || !enabled || _seasonId == null
                  ? null
                  : () => _seasonCall('ai_season_set_override', {
                      'p_season_id': _seasonId,
                      'p_feature': feature,
                      'p_state': value,
                    }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    color: on ? Colors.white : Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Row(
        children: [
          tab('package', 'Pakete göre'),
          const SizedBox(width: 6),
          tab('on', 'Açık'),
          const SizedBox(width: 6),
          tab('off', 'Kapalı'),
        ],
      ),
    );
  }

  /// İşlemin sunucu kararı (season_ai_check).
  Map _check(String feature) {
    final list = (_state?['features'] as List?) ?? const [];
    final st = list.whereType<Map>().where((m) => m['key'] == feature);
    final c = st.firstOrNull?['check'];
    return c is Map ? c : const {};
  }

  /// Kapalıysa nedeni (ayar satırlarının altında gösterilir).
  String _offNote(String feature, String name) {
    final c = _check(feature);
    if (c['ok'] == true) return '';
    return c['reason'] == 'no_stream'
        ? 'Sezonda canlı yayın yok · Sezon Ayarları › Medya'
        : '$name kapalı';
  }

  Widget _featureRow((String, String, IconData) f, {bool paid = true}) {
    final list = (_state?['features'] as List?) ?? const [];
    final st = list.whereType<Map>().where((m) => m['key'] == f.$1).firstOrNull;
    final override = (st?['override'] ?? 'package').toString();
    final check = st?['check'] is Map ? st!['check'] as Map : const {};
    final ok = check['ok'] == true;
    final reason = (check['reason'] ?? '').toString();
    final spent = (st?['spent_usd'] as num?)?.toDouble() ?? 0;
    // Sezon parametresinden kapalı (biten sezon, basketbol, canlı yayın yok):
    // Açık seçilse de çalışmaz, seçim soluk.
    final blocked = !ok && _blockedReasons.contains(reason);
    final status = ok
        ? switch (reason) {
            'on' => 'AÇIK · elle verildi',
            'package' => 'AÇIK · pakette var',
            _ => 'AÇIK',
          }
        : [
            'KAPALI · ${check['message'] ?? ''}',
            if (reason == 'no_stream') 'Sezon Ayarları › Medya',
          ].join(' · ');
    return AdminFieldRow(
      icon: f.$3,
      label: f.$2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  st == null ? '…' : status,
                  style: TextStyle(
                    color: st == null
                        ? kAdminMuted
                        : ok
                        ? const Color(0xFF4ADE80)
                        : kAdminDanger,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (paid)
                Text(
                  'bu ay ${_usd(spent)}',
                  style: const TextStyle(color: kAdminMuted, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _tri(f.$1, override, enabled: !blocked),
        ],
      ),
    );
  }

  Future<void> _loadSettings() async {
    try {
      final r = await _sb.rpc('ai_admin_settings');
      if (mounted) setState(() => _settings = Map<String, dynamic>.from(r));
    } catch (e) {
      if (mounted) _snack('Ayarlar okunamadı: $e');
    }
  }

  Future<void> _loadOps() async {
    final from = _month;
    final league = _leagueId;
    setState(() => _ops = null);
    if (league == null) return;
    try {
      // Yalnız seçili turnuvanın ham kayıtları; gruplama İşler'de.
      final rows = await _sb.rpc(
        'ai_usage_raw',
        params: {
          'p_from': from?.toUtc().toIso8601String(),
          'p_to': from == null
              ? null
              : DateTime(from.year, from.month + 1).toUtc().toIso8601String(),
          'p_league_id': league,
        },
      );
      if (!mounted || from != _month || league != _leagueId) return;
      setState(
        () => _ops = [for (final r in rows as List) AiUsageRow(r as Map)],
      );
    } catch (e) {
      if (mounted) {
        setState(() => _ops = const []);
        _snack('Kullanım okunamadı: ${dbErrorText(e)}');
      }
    }
  }

  /// Güncel kur (TCMB) — $ yazan her yerde TL karşılığı için.
  double? get _rate => double.tryParse('${_settings?['usd_try'] ?? ''}');

  /// "0,50 $ · 25,45 TL" (bugünkü kurla); kur yoksa yalnız $.
  String _usd(double v) {
    final r = _rate;
    return r == null ? fmtUsd(v) : fmtUsdTl(v, v * r);
  }

  Future<void> _pickLeague() async {
    final leagues = _leagues ?? const <LeagueChoice>[];
    final picked = await showAdminOptionPicker<LeagueChoice>(
      context: context,
      title: 'Turnuva',
      items: leagues,
      labelBuilder: (l) => l.name,
      selected: leagues.where((l) => l.id == _leagueId).firstOrNull,
    );
    if (picked == null || picked.id == _leagueId) return;
    setState(() {
      _leagueId = picked.id;
      _seasons = null;
      _seasonId = null;
    });
    _loadOps();
    await _loadSeasons();
  }

  Future<void> _pickSeason() async {
    final seasons = _seasons ?? const <_Season>[];
    final picked = await showAdminOptionPicker<_Season>(
      context: context,
      title: 'Sezon',
      items: seasons,
      labelBuilder: (s) => s.name,
      selected: seasons.where((s) => s.id == _seasonId).firstOrNull,
    );
    if (picked == null || picked.id == _seasonId) return;
    setState(() => _seasonId = picked.id);
    await _loadState();
  }

  Future<void> _setFlag(
    _Season s, {
    bool? autoPublish,
    bool? commentary,
  }) async {
    setState(() => _busy = true);
    try {
      await _sb
          .from('seasons')
          .update({
            'ai_clips_auto_publish': ?autoPublish,
            'has_commentary': ?commentary,
          })
          .eq('id', s.id);
      SeasonMatchSettings.invalidate(s.id);
      if (!mounted) return;
      setState(() {
        _seasons = [
          for (final x in _seasons ?? const <_Season>[])
            x.id == s.id
                ? (
                    id: x.id,
                    name: x.name,
                    autoPublish: autoPublish ?? x.autoPublish,
                    commentary: commentary ?? x.commentary,
                  )
                : x,
        ];
      });
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickModel(String purpose) async {
    final current = '${_settings?['ai_model_$purpose'] ?? 'flash'}';
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: purpose == 'esame' ? 'Esame okuma modeli' : 'Gol videosu modeli',
      items: const ['flash', 'pro'],
      labelBuilder: (m) => m == 'pro'
          ? 'Pro · daha dikkatli, yaklaşık 4 kat pahalı'
          : 'Flash · hızlı ve ucuz (önerilen)',
      selected: current,
    );
    if (picked == null || picked == current) return;
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'ai_admin_set_model',
        params: {'p_purpose': purpose, 'p_model': picked},
      );
      await _loadSettings();
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Maç öncesi / sonrası haberi: kapalı, Flash ya da Pro.
  Future<void> _pickNewsMode(String key, String title) async {
    final current = '${_settings?[key] ?? 'off'}';
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: title,
      items: const ['off', 'flash', 'pro'],
      labelBuilder: (m) => switch (m) {
        'pro' => 'Pro · daha uzun ve akıcı, yaklaşık 4–5 kat pahalı',
        'flash' => 'Flash · uzun düşünür, ucuz (önerilen)',
        _ => 'Kapalı · haber kurallarla yazılır',
      },
      selected: current,
    );
    if (picked == null || picked == current) return;
    await _setOption(key, picked);
  }

  Widget _newsModeRow(String key, IconData icon, String label) {
    final m = '${_settings?[key] ?? 'off'}';
    return AdminSelectRow(
      icon: icon,
      label: label,
      value: switch (m) {
        'pro' => 'Gemini Pro',
        'flash' => 'Gemini Flash',
        _ => 'Kapalı',
      },
      placeholder: '',
      onTap: _busy || _settings == null
          ? null
          : () => _pickNewsMode(key, label),
    );
  }

  Future<void> _setOption(String key, String value) async {
    setState(() => _busy = true);
    try {
      await _sb.rpc(
        'ai_admin_set_option',
        params: {'p_key': key, 'p_value': value},
      );
      await _loadSettings();
    } catch (e) {
      if (mounted) _snack('Kaydedilemedi: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickThinking() async {
    final current = '${_settings?['ai_thinking_esame'] ?? 'low'}';
    final picked = await showAdminOptionPicker<String>(
      context: context,
      title: 'Esame düşünme süresi',
      items: const ['low', 'high'],
      labelBuilder: (t) => t == 'high'
          ? 'Uzun · zor el yazısında, yaklaşık 2 kat pahalı'
          : 'Kısa · hızlı ve ucuz (önerilen)',
      selected: current,
    );
    if (picked == null || picked == current) return;
    await _setOption('ai_thinking_esame', picked);
  }

  Future<void> _pickReadLimit() async {
    final current = int.tryParse('${_settings?['ai_esame_read_limit']}') ?? 3;
    final picked = await showAdminOptionPicker<int>(
      context: context,
      title: 'Esame okuma sınırı',
      items: const [1, 2, 3, 4, 5, 10],
      labelBuilder: (n) => 'Maç başına takım için $n okuma',
      selected: current,
    );
    if (picked == null || picked == current) return;
    await _setOption('ai_esame_read_limit', '$picked');
  }

  Future<void> _pickScanLimit() async {
    final current = int.tryParse('${_settings?['ai_clip_scan_limit']}') ?? 3;
    final picked = await showAdminOptionPicker<int>(
      context: context,
      title: 'Gol videosu tarama sınırı',
      items: const [1, 2, 3, 4, 5, 10],
      labelBuilder: (n) => 'Maç başına $n tarama',
      selected: current,
    );
    if (picked == null || picked == current) return;
    await _setOption('ai_clip_scan_limit', '$picked');
  }

  String _periodLabel(DateTime? d) =>
      d == null ? 'Tüm zamanlar' : '${_months[d.month - 1]} ${d.year}';

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    // İptal null döndüğü için dönemler sıra numarasıyla; -1 = tüm zamanlar.
    DateTime? at(int i) => i < 0 ? null : DateTime(now.year, now.month - i);
    final items = [for (var i = 0; i < 12; i++) i, -1];
    final picked = await showAdminOptionPicker<int>(
      context: context,
      title: 'Dönem',
      items: items,
      labelBuilder: (i) => _periodLabel(at(i)),
      selected: items.where((i) => at(i) == _month).firstOrNull,
    );
    if (!mounted || picked == null || at(picked) == _month) return;
    _month = at(picked);
    await _loadOps();
  }

  Widget _switchRow(
    IconData icon,
    String label,
    String hint,
    bool value,
    ValueChanged<bool> onChanged, {
    String offNote = '',
  }) {
    final enabled = offNote.isEmpty;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: AdminFieldRow(
        icon: icon,
        label: label,
        onTap: _busy || !enabled ? null : () => onChanged(!value),
        trailing: Switch(
          value: value,
          activeThumbColor: kAdminAccent,
          onChanged: _busy || !enabled ? null : onChanged,
        ),
        child: Text(
          enabled ? hint : offNote,
          style: TextStyle(
            color: enabled ? Colors.white : kAdminMuted,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  Widget _modelRow(String purpose, IconData icon, String label) {
    final m = '${_settings?['ai_model_$purpose'] ?? 'flash'}';
    return AdminSelectRow(
      icon: icon,
      label: label,
      value: m == 'pro' ? 'Gemini Pro' : 'Gemini Flash',
      placeholder: '',
      onTap: _busy || _settings == null ? null : () => _pickModel(purpose),
    );
  }

  void _openDetail(AiUsageItem? item, String scope) {
    final rows = _ops;
    if (rows == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AiUsageDetailScreen(rows: rows, scope: scope, item: item),
      ),
    );
  }

  Widget _itemRow(AiUsageItem it, List<AiUsageRow> ops, String scope) {
    var n = 0;
    final matches = <String>{};
    for (final o in ops) {
      if (o.purpose != it.key) continue;
      n++;
      if (o.matchId != null) matches.add(o.matchId!);
    }
    return Opacity(
      opacity: n == 0 ? 0.45 : 1,
      child: AdminFieldRow(
        icon: it.icon,
        label: it.name,
        onTap: n == 0 ? null : () => _openDetail(it, scope),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fmtCount(n),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  matches.isEmpty ? 'kullanım' : '${matches.length} maç',
                  style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
                ),
              ],
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              color: kAdminMuted,
              size: 20,
            ),
          ],
        ),
        child: Text(
          it.desc,
          style: const TextStyle(color: kAdminMuted, fontSize: 12.5),
        ),
      ),
    );
  }

  /// İşler: kalemler ve seçili turnuvadaki kullanım sayıları. Fiyat yalnız
  /// detayda (kaleme ya da Toplam'a dokununca).
  Widget _usage(String? leagueName) {
    final ops = _ops;
    final scope = [?leagueName, _periodLabel(_month)].join(' · ');
    final used = <String>{
      for (final o in ops ?? const <AiUsageRow>[]) o.purpose,
    };
    final main = [
      for (final i in kAiUsageItems)
        if (!i.backup) i,
      // Listede olmayan yeni bir işlem de görünsün.
      for (final k in used)
        if (!kAiUsageItems.any((i) => i.key == k)) aiUsageItemOf(k),
    ];
    final backup = [
      for (final i in kAiUsageItems)
        if (i.backup) i,
    ];
    final backupUsed = backup.any((i) => used.contains(i.key));
    return AdminFormSection(
      title: leagueName == null ? 'İşler' : 'İşler · $leagueName',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminFieldGroup(
            children: [
              AdminSelectRow(
                icon: Icons.calendar_month_rounded,
                label: 'Dönem',
                value: _periodLabel(_month),
                placeholder: '',
                onTap: _pickMonth,
              ),
              AdminFieldRow(
                icon: Icons.functions_rounded,
                label: 'Toplam',
                onTap: ops == null || ops.isEmpty
                    ? null
                    : () => _openDetail(null, scope),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: kAdminMuted,
                ),
                child: Text(
                  ops == null ? '…' : '${fmtCount(ops.length)} kullanım',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Text(
              'Tutarlar detayda: bir kaleme ya da Toplam\'a dokunun.',
              style: TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ),
          if (ops == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const _SubHeader('ANA İŞLER'),
            AdminFieldGroup(
              children: [for (final i in main) _itemRow(i, ops, scope)],
            ),
            const _SubHeader(
              'YEDEK YÖNTEM',
              note:
                  'Bilgisayar kapalıyken ya da YouTube indirmeyi '
                  'engellediğinde gol kesitleri sunucuda bu adımlarla '
                  'bulunur.',
            ),
            if (backupUsed)
              AdminFieldGroup(
                children: [for (final i in backup) _itemRow(i, ops, scope)],
              )
            else
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  'Bu dönemde yedek yöntem kullanılmadı.',
                  style: TextStyle(color: kAdminMuted, fontSize: 12.5),
                ),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const title = 'Yapay Zekâ Yönetimi';
    if (!AppSession.of(context).value.isAdmin) {
      return const AdminPageScaffold(
        title: title,
        body: Center(
          child: Text(
            'Bu ekrana yalnızca admin erişebilir.',
            style: TextStyle(color: kAdminMuted),
          ),
        ),
      );
    }
    final leagues = _leagues;
    final league = leagues?.where((l) => l.id == _leagueId).firstOrNull;
    final season = _seasons?.where((s) => s.id == _seasonId).firstOrNull;
    return AdminPageScaffold(
      title: title,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          AdminFormSection(
            title: 'Sezon',
            child: AdminFieldGroup(
              children: [
                AdminSelectRow(
                  icon: Icons.emoji_events_rounded,
                  label: 'Turnuva',
                  value: league?.name,
                  placeholder: leagues == null ? '…' : 'Turnuva yok',
                  onTap: (leagues?.length ?? 0) > 1 && !_busy
                      ? _pickLeague
                      : null,
                ),
                AdminSelectRow(
                  icon: Icons.event_note_rounded,
                  label: 'Sezon',
                  value: season?.name,
                  placeholder: _seasons == null ? '…' : 'Sezon yok',
                  onTap: (_seasons?.length ?? 0) > 1 && !_busy
                      ? _pickSeason
                      : null,
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              'Listede yalnız devam eden sezonlar var. Biten sezonda ücretli '
              'işlemler kendiliğinden kapanır.',
              style: TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ),
          if (season != null) ...[
            AdminFormSection(
              title: 'Üyelik paketi',
              child: AdminFieldGroup(
                children: [
                  AdminSelectRow(
                    icon: Icons.workspace_premium_outlined,
                    label: 'Paket',
                    value: _state == null
                        ? '…'
                        : [
                            _state!['package_name']?.toString() ??
                                'Paket yok · önemli anlar hariç açık',
                            if (_state!['package_stale'] == true) 'eski içerik',
                          ].join(' · '),
                    placeholder: '',
                    onTap: _busy || _state == null ? null : _pickPackage,
                  ),
                  AdminSelectRow(
                    icon: Icons.tune_rounded,
                    label: 'Paket Merkezi',
                    value: '${_packages?.length ?? 0} paket',
                    placeholder: '',
                    onTap: _busy ? null : _openPackages,
                  ),
                ],
              ),
            ),
            AdminFormSection(
              title: 'Ücretli işlemler · bu sezon',
              child: AdminFieldGroup(
                children: [for (final f in kAiFeatures) _featureRow(f)],
              ),
            ),
            // Yapay zekâ dışı turnuva kalemleri (paket ya da elle açılır).
            AdminFormSection(
              title: 'Turnuva özellikleri · bu sezon',
              child: AdminFieldGroup(
                children: [
                  _featureRow((
                    'stats',
                    'Maç istatistiği',
                    Icons.bar_chart_rounded,
                  ), paid: false),
                ],
              ),
            ),
            AdminFormSection(
              title: 'Kesit ayarları · bu sezon',
              child: AdminFieldGroup(
                children: [
                  _switchRow(
                    Icons.publish_rounded,
                    'Gol kesitleri otomatik yayınlansın',
                    season.autoPublish
                        ? 'Açık · maç bitince bulunan kesitler hemen '
                              'yayında; sorumlu ±5 sn düzeltebilir'
                        : 'Kapalı · sorumlu kontrol edip onaylayınca '
                              'yayınlanır',
                    season.autoPublish,
                    (v) => _setFlag(season, autoPublish: v),
                    offNote: _state == null
                        ? ''
                        : _offNote('clips', 'Gol kesitleri'),
                  ),
                  _switchRow(
                    Icons.mic_rounded,
                    'Yayında spiker var',
                    season.commentary
                        ? 'Spikerli · önemli anlar için önce maçın sesi '
                              'dinlenir, yalnız aday anlara görüntüyle '
                              'bakılır (~${_usd(0.20)} / maç)'
                        : 'Spikersiz · önemli anlar için tüm maç görüntü '
                              've sesle taranır (~${_usd(0.40)} / maç)',
                    season.commentary,
                    (v) => _setFlag(season, commentary: v),
                    offNote: _state == null
                        ? ''
                        : _offNote('moments', 'Önemli anlar'),
                  ),
                ],
              ),
            ),
            AdminFormSection(
              title: 'Sezonun aylık sınırı',
              child: AdminFieldGroup(
                children: [
                  AdminSelectRow(
                    icon: Icons.savings_outlined,
                    label: 'Aylık sınır',
                    value: _state == null
                        ? '…'
                        : [
                            _state!['monthly_usd'] == null
                                ? 'Sınırsız'
                                : _usd(
                                    (_state!['monthly_usd'] as num).toDouble(),
                                  ),
                            'bu ay ${_usd(((_state!['spent_usd'] as num?) ?? 0).toDouble())}',
                          ].join(' · '),
                    placeholder: '',
                    onTap: _busy || _state == null ? null : _pickLimit,
                  ),
                ],
              ),
            ),
          ],
          _usage(league?.name),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Text(
              'TÜM TURNUVALAR İÇİN · aşağıdaki ayarlar bütün turnuvalarda '
              'geçerlidir.',
              style: TextStyle(
                color: kAdminMuted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          AdminFormSection(
            title: 'Model',
            child: AdminFieldGroup(
              children: [
                _modelRow(
                  'esame',
                  Icons.document_scanner_outlined,
                  'Esame okuma',
                ),
                _modelRow(
                  'clips',
                  Icons.movie_filter_outlined,
                  'Gol kesitleri',
                ),
              ],
            ),
          ),
          AdminFormSection(
            title: 'Esame okuma',
            child: AdminFieldGroup(
              children: [
                AdminSelectRow(
                  icon: Icons.psychology_outlined,
                  label: 'Düşünme süresi',
                  value: '${_settings?['ai_thinking_esame'] ?? 'low'}' == 'high'
                      ? 'Uzun'
                      : 'Kısa',
                  placeholder: '',
                  onTap: _busy || _settings == null ? null : _pickThinking,
                ),
                AdminSelectRow(
                  icon: Icons.repeat_rounded,
                  label: 'Okuma sınırı (maç / takım)',
                  value: '${_settings?['ai_esame_read_limit'] ?? 3} okuma',
                  placeholder: '',
                  onTap: _busy || _settings == null ? null : _pickReadLimit,
                ),
              ],
            ),
          ),
          AdminFormSection(
            title: 'Spor editörü haberi',
            child: AdminFieldGroup(
              children: [
                _newsModeRow(
                  'ai_news_pre_mode',
                  Icons.event_note_outlined,
                  'Maç öncesi haberi',
                ),
                _newsModeRow(
                  'ai_news_post_mode',
                  Icons.sports_soccer_outlined,
                  'Maç sonrası haberi',
                ),
              ],
            ),
          ),
          AdminFormSection(
            title: 'Gol kesitleri',
            child: AdminFieldGroup(
              children: [
                AdminSelectRow(
                  icon: Icons.repeat_rounded,
                  label: 'Tarama sınırı (maç)',
                  value: '${_settings?['ai_clip_scan_limit'] ?? 3} tarama',
                  placeholder: '',
                  onTap: _busy || _settings == null ? null : _pickScanLimit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader(this.title, {this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: kAdminMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 3),
            Text(
              note!,
              style: const TextStyle(color: kAdminMuted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
