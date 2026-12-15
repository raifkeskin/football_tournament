import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/push/notification_prefs.dart';
import '../../core/push/push_card.dart';
import '../../core/services/app_session.dart';
import '../../core/services/follows.dart';
import '../../core/widgets/admin_form.dart';
import '../../core/widgets/admin_page.dart';
import '../../core/widgets/web_safe_image.dart';
import '../follows/follow_list_screen.dart';
import '../../core/services/app_style.dart';
import '../../core/widgets/style_kit.dart';

/// Bildirimler: "Telefonuma ne gelsin?" Uygulama içindeki Bildirimler
/// listesine her şey düşer; burada yalnız telefona gelenler seçilir.
///
/// - Maçlar için kademe: Kapalı · Yalnız sonuç · Tüm detaylar (maç başladı,
///   goller, ilk yarı, sonuç). Futbolcu / sorumluda takımının maçları,
///   grubundaki diğer maçlar ve turnuvanın tüm maçları; herkeste takip
///   ettiği turnuva ve takımlar.
/// - Takip edilen oyuncu: tek anahtar (gol, asist, kart, maçın oyuncusu).
/// - Anketler ve Haberler: futbolcu / sorumluda açık, taraftarda kapalı
///   başlar.
/// - Kendiliğinden gelenler (ekranda satırı yok, ana anahtar açıksa): maç
///   saati değişti, katılım sorusu, golünün videosu, Haftanın Enleri'ne
///   seçildin, cezan, esame ve onaylar.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'NotificationSettingsScreen'),
      builder: (_) => StyleScope(child: const NotificationSettingsScreen()),
    ),
  );

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _Item {
  const _Item(this.kind, this.id, this.name, this.logo, {this.sub = ''});
  final FollowKind kind;
  final String id;
  final String name;
  final String logo;
  final String sub;
}

const _levels = ['Kapalı', 'Yalnız sonuç', 'Tüm detaylar'];
const _levelText = [
  'Telefona gelmez',
  'Maç bitince skor',
  'Maç başladı · goller · ilk yarı · sonuç',
];

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  SupabaseClient get _sb => Supabase.instance.client;

  NotificationPrefs? _prefs;
  List<_Item> _follows = const [];
  bool _followsLoaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (p, _) = await (
        NotificationPrefsService.load(),
        Follows.load(force: true),
      ).wait;
      if (!mounted) return;
      setState(() => _prefs = p);
    } catch (_) {
      if (mounted) setState(() => _prefs = const NotificationPrefs());
    }
    await _loadFollowNames();
  }

  /// Takip edilenlerin adları ve logoları (Takip Listem'deki gibi).
  Future<void> _loadFollowNames() async {
    final leagues = Follows.leagues.value.toList();
    final teams = Follows.teams.value.toList();
    final players = Follows.players.value.toList();
    String s(Object? v) => (v ?? '').toString().trim();
    try {
      final res = await Future.wait([
        leagues.isEmpty
            ? Future.value(const <Map<String, dynamic>>[])
            : _sb
                  .from('leagues')
                  .select('id, name, logo_url')
                  .inFilter('id', leagues),
        teams.isEmpty
            ? Future.value(const <Map<String, dynamic>>[])
            : _sb
                  .from('teams')
                  .select('id, name, logo_url')
                  .inFilter('id', teams),
        players.isEmpty
            ? Future.value(const <Map<String, dynamic>>[])
            : _sb
                  .from('players')
                  .select('id, name, surname, photo_url')
                  .inFilter('id', players),
      ]);
      if (!mounted) return;
      setState(() {
        _follows = [
          for (final r in res[0])
            _Item(
              FollowKind.league,
              s(r['id']),
              s(r['name']),
              s(r['logo_url']),
              sub: 'Turnuva · bütün maçlar',
            ),
          for (final r in res[1])
            _Item(
              FollowKind.team,
              s(r['id']),
              s(r['name']),
              s(r['logo_url']),
              sub: 'Takım',
            ),
          for (final r in res[2])
            _Item(
              FollowKind.player,
              s(r['id']),
              '${s(r['name'])} ${s(r['surname'])}'.trim(),
              s(r['photo_url']),
              sub: 'Futbolcu',
            ),
        ];
        _followsLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _followsLoaded = true);
    }
  }

  /// İyimser güncelleme: seçim hemen görünür, kayıt arkadan yapılır.
  Future<void> _update(NotificationPrefs next) async {
    final before = _prefs;
    setState(() => _prefs = next);
    try {
      await NotificationPrefsService.save(next);
    } catch (e) {
      if (!mounted) return;
      setState(() => _prefs = before);
      _snack('Kaydedilemedi. Tekrar deneyin.');
    }
  }

  Future<void> _setFollowLevel(_Item it, int level) async {
    final ok = await Follows.setLevel(it.kind, it.id, level);
    if (!ok && mounted) _snack('Kaydedilemedi. Tekrar deneyin.');
  }

  void _snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final session = AppSession.of(context).value;
    final p = _prefs;
    final member =
        session.user != null &&
        (session.playerId != null ||
            session.managedTeams.isNotEmpty ||
            session.hasManagementPanel);
    final staff = session.hasManagementPanel;
    return AdminPageScaffold(
      title: 'Bildirimler',
      body: p == null
          ? Center(child: CircularProgressIndicator(color: kAdminAccent))
          : ListenableBuilder(
              listenable: Follows.levels,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  const PushCard(showSettingsLink: false),
                  const SizedBox(height: 12),
                  _summary(p, member, staff),
                  const SizedBox(height: 16),
                  if (member) _myMatches(p, staff),
                  _followed(),
                  _tournament(p, member),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Seninle ilgili önemli bildirimler (maç saati değişikliği, '
                      'katılım sorusu, golünün videosu, Haftanın Enleri, ceza) '
                      'telefon bildirimin açıksa kendiliğinden gelir.\n'
                      'Maç dışı bildirimler 00:00–10:00 arası gelmez, sabah '
                      'gelir. Kapattıkların telefona gelmez; uygulama içindeki '
                      'Bildirimler listesinde 14 gün durur.',
                      style: TextStyle(
                        color: kAdminMuted,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  // ---- Özet ----------------------------------------------------------------

  Widget _summary(NotificationPrefs p, bool member, bool staff) {
    final items = <String>[];
    void lv(String name, int v) {
      if (v > 0) items.add('$name: ${_levels[v].toLowerCase()}');
    }

    if (member) {
      lv('Takımımın maçları', p.lvlMyTeam ?? 2);
      lv('Grubumdaki diğer maçlar', p.lvlGroup ?? 0);
      lv('Turnuvanın tüm maçları', p.lvlLeague ?? (staff ? 2 : 0));
    }
    for (final f in _follows) {
      final v = Follows.levelOf(f.kind, f.id);
      if (f.kind == FollowKind.player) {
        if (v > 0) items.add('${f.name}: gol, asist, kart');
      } else {
        lv(f.name, v);
      }
    }
    if (p.pollOn(member: member)) items.add('Anketler');
    if (p.newsOn(member: member)) items.add('Haberler');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppStyle.c(0xFF1E293B),
        borderRadius: AppStyle.r(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: items.isEmpty
          ? const Text(
              'Telefonuna şu an seçtiğin bir şey gelmeyecek. Aşağıdan '
              'istediklerini aç; hepsi uygulama içinde yine görünür.',
              style: TextStyle(color: kAdminMuted, fontSize: 13, height: 1.4),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Telefonuna şunlar gelecek',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                for (final t in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6, right: 8),
                          child: Icon(
                            Icons.circle,
                            size: 5,
                            color: kAdminAccent,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            t,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  // ---- Bölümler ------------------------------------------------------------

  Widget _myMatches(NotificationPrefs p, bool staff) {
    return AdminFormSection(
      title: 'Maçlarım',
      child: AdminFieldGroup(
        children: [
          _levelRow(
            icon: Icons.sports_soccer_rounded,
            label: 'Takımımın maçları',
            hint: 'Oynadığın ya da sorumlusu olduğun takım',
            value: p.lvlMyTeam ?? 2,
            onChanged: (v) => _update(p.withLevels(myTeam: v)),
          ),
          _levelRow(
            icon: Icons.grid_view_rounded,
            label: 'Grubumdaki diğer maçlar',
            hint: 'Takımının grubundaki öteki maçlar',
            value: p.lvlGroup ?? 0,
            onChanged: (v) => _update(p.withLevels(group: v)),
          ),
          _levelRow(
            icon: Icons.emoji_events_rounded,
            label: 'Turnuvanın tüm maçları',
            hint: 'Oynadığın turnuvadaki bütün maçlar',
            value: p.lvlLeague ?? (staff ? 2 : 0),
            onChanged: (v) => _update(p.withLevels(league: v)),
          ),
        ],
      ),
    );
  }

  Widget _followed() {
    return AdminFormSection(
      title: 'Takip ettiklerim',
      child: AdminFieldGroup(
        children: [
          if (!_followsLoaded)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Center(
                child: CircularProgressIndicator(color: kAdminAccent),
              ),
            )
          else if (_follows.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                'Henüz takip ettiğin yok. Turnuva, takım ya da futbolcu '
                'sayfasındaki yıldıza dokunarak takip edebilirsin.',
                style: TextStyle(color: kAdminMuted, fontSize: 13),
              ),
            ),
          for (final f in _follows)
            f.kind == FollowKind.player
                ? _playerRow(f)
                : _levelRow(
                    leading: _logo(f),
                    label: f.name,
                    hint: f.sub,
                    value: Follows.levelOf(f.kind, f.id),
                    onChanged: (v) => _setFollowLevel(f, v),
                  ),
          AdminFieldRow(
            icon: Icons.star_outline_rounded,
            label: 'Takip Listem',
            onTap: () async {
              await FollowListScreen.open(context);
              if (!mounted) return;
              await Follows.load(force: true);
              await _loadFollowNames();
            },
            trailing: const Icon(
              Icons.chevron_right_rounded,
              color: Colors.white54,
            ),
            child: Text(
              'Takip ettiklerini düzenle',
              style: TextStyle(
                color: kAdminAccent,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tournament(NotificationPrefs p, bool member) {
    return AdminFormSection(
      title: 'Turnuva',
      child: AdminFieldGroup(
        children: [
          _switchRow(
            icon: Icons.how_to_vote_rounded,
            label: 'Anketler',
            text: member
                ? 'Anket açıldı · sonuç açıklandı'
                : 'Takip ettiğin turnuvaların anketleri',
            value: p.pollOn(member: member),
            onChanged: (v) => _update(p.withLevels(poll: v)),
          ),
          _switchRow(
            icon: Icons.article_rounded,
            label: 'Haberler',
            text: member
                ? 'Turnuvanın haberleri'
                : 'Takip ettiğin turnuvaların haberleri',
            value: p.newsOn(member: member),
            onChanged: (v) => _update(p.withLevels(news: v ? 'region' : 'off')),
          ),
        ],
      ),
    );
  }

  // ---- Satırlar ------------------------------------------------------------

  Widget _logo(_Item f) => SizedBox(
    width: 36,
    height: 36,
    child: f.logo.isEmpty
        ? Icon(
            f.kind == FollowKind.league
                ? Icons.emoji_events_rounded
                : Icons.shield_rounded,
            color: kAdminMuted,
          )
        : WebSafeImage(url: f.logo, fit: BoxFit.contain),
  );

  Widget _levelRow({
    IconData? icon,
    Widget? leading,
    required String label,
    required String hint,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ??
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: kAdminAccent.withValues(alpha: 0.14),
                  borderRadius: AppStyle.r(11),
                ),
                child: Icon(icon, color: kAdminAccent, size: 19),
              ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (hint.isNotEmpty)
                  Text(
                    hint,
                    style: const TextStyle(color: kAdminMuted, fontSize: 12),
                  ),
                const SizedBox(height: 8),
                _LevelSegment(value: value, onChanged: onChanged),
                const SizedBox(height: 4),
                Text(
                  _levelText[value.clamp(0, 2)],
                  style: const TextStyle(color: kAdminMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playerRow(_Item f) {
    final on = Follows.levelOf(f.kind, f.id) > 0;
    return AdminFieldRow(
      icon: Icons.person_rounded,
      label: f.name,
      onTap: () => _setFollowLevel(f, on ? 0 : 2),
      trailing: Switch.adaptive(
        value: on,
        activeTrackColor: kAdminAccent,
        onChanged: (v) => _setFollowLevel(f, v ? 2 : 0),
      ),
      child: Text(
        on ? 'Maçta golü, asisti, kartı, maçın oyuncusu' : 'Telefona gelmez',
        style: TextStyle(
          color: on ? Colors.white : kAdminMuted,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String label,
    required String text,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return AdminFieldRow(
      icon: icon,
      label: label,
      onTap: () => onChanged(!value),
      trailing: Switch.adaptive(
        value: value,
        activeTrackColor: kAdminAccent,
        onChanged: onChanged,
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Kapalı · Yalnız sonuç · Tüm detaylar.
class _LevelSegment extends StatelessWidget {
  const _LevelSegment({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: AppStyle.r(10),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _levels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: value == i ? null : () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: value == i
                        ? (i == 0 ? const Color(0xFF3B4A63) : kAdminAccent)
                        : Colors.transparent,
                    borderRadius: AppStyle.r(8),
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _levels[i],
                      style: TextStyle(
                        color: value == i
                            ? (i == 0 ? Colors.white : kAdminOnAccent)
                            : kAdminMuted,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
