import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/utils/friendly_error.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/app_underline_tabs.dart';
import '../../../core/widgets/brand_icons.dart';
import '../../identity/identity_service.dart';
import '../../identity/identity_verify_screen.dart';
import 'team_adoption.dart';
import 'team_phones.dart';

/// Takım Durumu sekmeleri.
enum TeamStatusTab { phone, invite, identity }

const kInviteGreen = Color(0xFF4ADE80);
const kIdentityBlue = Color(0xFF38BDF8);

/// Takım sorumlusunun eksik listesi (ana sayfa Takım Özeti kartından):
/// Telefon (numarası olmayana rehberden ekle), Davet (numarası olup
/// uygulamada olmayana kişiye özel WhatsApp daveti), Kimlik (onaysıza
/// kimlik okut; yalnız telefon uygulamasında).
class TeamStatusScreen extends StatefulWidget {
  const TeamStatusScreen({
    super.key,
    required this.seasonId,
    required this.teamId,
    required this.title,
    required this.initialTab,
    required this.showId,
    this.initial,
  });

  final String seasonId;
  final String teamId;
  final String title;
  final TeamStatusTab initialTab;

  /// Kimlik sekmesi (kimlik doğrulama bu kullanıcıya açıksa).
  final bool showId;
  final TeamAdoption? initial;

  static Future<void> open(
    BuildContext context, {
    required String seasonId,
    required String teamId,
    required String title,
    required TeamStatusTab tab,
    required bool showId,
    TeamAdoption? initial,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'TeamStatusScreen'),
      builder: (_) => TeamStatusScreen(
        seasonId: seasonId,
        teamId: teamId,
        title: title,
        initialTab: tab,
        showId: showId,
        initial: initial,
      ),
    ),
  );

  @override
  State<TeamStatusScreen> createState() => _TeamStatusScreenState();
}

class _TeamStatusScreenState extends State<TeamStatusScreen> {
  TeamAdoption? _data;
  late final List<TeamStatusTab> _tabs = [
    TeamStatusTab.phone,
    TeamStatusTab.invite,
    if (widget.showId) TeamStatusTab.identity,
  ];
  late int _tab = _tabs.indexOf(widget.initialTab).clamp(0, _tabs.length - 1);

  /// Davet gönderilen (bu ekranda): sunucudaki tarih gelene kadar.
  final Map<String, DateTime> _sent = {};
  String? _busy;

  @override
  void initState() {
    super.initState();
    _data =
        widget.initial ?? TeamAdoption.cached(widget.seasonId, widget.teamId);
    TeamAdoption.changes.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    TeamAdoption.changes.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final a = await TeamAdoption.load(widget.seasonId, widget.teamId);
    if (!mounted || a == null) return;
    setState(() => _data = a);
  }

  List<TeamAdoptionPlayer> _people(TeamStatusTab t) {
    final all = _data?.players ?? const <TeamAdoptionPlayer>[];
    return switch (t) {
      TeamStatusTab.phone => [
        for (final p in all)
          if (!p.phoneOk && p.phoneEditable) p,
      ],
      TeamStatusTab.invite => [
        for (final p in all)
          if (!p.registered && p.phoneOk) p,
      ],
      TeamStatusTab.identity => [
        for (final p in all)
          if (!p.verified) p,
      ],
    };
  }

  String _label(TeamStatusTab t) {
    final n = _people(t).length;
    final name = switch (t) {
      TeamStatusTab.phone => 'Telefon',
      TeamStatusTab.invite => 'Davet',
      TeamStatusTab.identity => 'Kimlik',
    };
    return n == 0 ? '$name ✓' : '$name ($n)';
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _addPhone(TeamAdoptionPlayer p) async {
    final saved = await addTeamPlayerPhone(
      context,
      seasonId: widget.seasonId,
      teamId: widget.teamId,
      player: p,
    );
    if (saved && mounted) await _reload();
  }

  Future<void> _invite(TeamAdoptionPlayer p) async {
    setState(() => _busy = p.id);
    try {
      await sendTeamPlayerInvite(
        seasonId: widget.seasonId,
        teamId: widget.teamId,
        playerId: p.id,
        playerName: p.name,
      );
      if (mounted) setState(() => _sent[p.id] = DateTime.now());
    } catch (e) {
      if (mounted) _snack(friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  IdScanTarget _target(TeamAdoptionPlayer p) => IdScanTarget(
    playerId: p.id,
    name: p.name,
    seasonId: widget.seasonId,
    teamId: widget.teamId,
  );

  Future<void> _scan(List<TeamAdoptionPlayer> people) async {
    if (people.isEmpty) return;
    await IdentityVerifyScreen.scanRoster(context, [
      for (final p in people) _target(p),
    ]);
    if (!mounted) return;
    TeamAdoption.changes.value++;
  }

  String _day(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  Widget _avatar(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final ini = words.take(2).map((w) => w.characters.first).join();
    return CircleAvatar(
      radius: 17,
      backgroundColor: const Color(0xFF334155),
      child: Text(
        ini.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _button({
    required String label,
    required Color color,
    required VoidCallback? onPressed,
    Widget? icon,
    bool busy = false,
  }) => SizedBox(
    height: 34,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: color.withValues(alpha: 0.14),
        side: BorderSide(color: color.withValues(alpha: 0.5)),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
      ),
      icon: busy
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : (icon ?? const SizedBox.shrink()),
      label: Text(label),
    ),
  );

  Widget _row(TeamStatusTab t, TeamAdoptionPlayer p, {required bool last}) {
    String sub;
    Widget? trailing;
    switch (t) {
      case TeamStatusTab.phone:
        sub = p.hasPhone ? 'Numara geçersiz' : 'Telefon yok';
        trailing = _button(
          label: kIsWeb ? 'Ekle' : 'Rehberden Ekle',
          color: kPhoneAmber,
          icon: const Icon(Icons.contact_phone_rounded, size: 16),
          onPressed: _busy != null ? null : () => _addPhone(p),
        );
      case TeamStatusTab.invite:
        final at = _sent[p.id] ?? p.invitedAt;
        sub = [
          if (p.videos > 0) '${p.videos} gol videosu',
          at != null
              ? 'Davet edildi ${_day(at)}'
              : 'Telefonu kayıtlı · uygulamada değil',
        ].join(' · ');
        trailing = _button(
          label: at != null
              ? 'Tekrar Gönder'
              : p.videos > 0
              ? 'Golünü Gönder'
              : 'Davet Et',
          color: kInviteGreen,
          busy: _busy == p.id,
          icon: BrandIcon(BrandIcons.whatsapp, color: kInviteGreen, size: 15),
          onPressed: _busy != null ? null : () => _invite(p),
        );
      case TeamStatusTab.identity:
        sub = p.registered ? 'Uygulamada' : 'Uygulamada değil';
        trailing = kIsWeb
            ? null
            : _button(
                label: 'Kimlik Okut',
                color: kIdentityBlue,
                icon: const Icon(Icons.badge_rounded, size: 16),
                onPressed: _busy != null ? null : () => _scan([p]),
              );
    }
    return AppListRow(
      divider: !last,
      leading: _avatar(p.name),
      title: Text(
        p.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        sub,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: t == TeamStatusTab.invite && sub.startsWith('Davet edildi')
              ? kInviteGreen
              : kAppListMuted,
          fontSize: 12,
        ),
      ),
      trailing: trailing,
    );
  }

  String _note(TeamStatusTab t) => switch (t) {
    TeamStatusTab.phone =>
      kIsWeb
          ? 'Uygulamaya kayıtlı olmayan futbolcunun numarasını eklersin.'
          : 'Uygulamaya kayıtlı olmayan futbolcunun numarasını telefonunun '
                'rehberinden seçersin.',
    TeamStatusTab.invite =>
      'WhatsApp, kişiye özel bağlantılı hazır mesajla o kişinin sohbetinde '
          'açılır.',
    TeamStatusTab.identity =>
      kIsWeb
          ? 'Kimlik okutma yalnız telefon uygulamasında yapılır.'
          : 'Kimlik kartı telefonun arkasına tutulur; bilgiler profille '
                'karşılaştırılır.',
  };

  String _done(TeamStatusTab t) => switch (t) {
    TeamStatusTab.phone => 'Herkesin telefonu kayıtlı.',
    TeamStatusTab.invite => 'Telefonu kayıtlı herkes uygulamada.',
    TeamStatusTab.identity => 'Herkesin kimliği onaylı.',
  };

  @override
  Widget build(BuildContext context) {
    final t = _tabs[_tab];
    final people = _people(t);
    final loading = _data == null;
    return AdminPageScaffold(
      title: 'Takım Durumu',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppUnderlineTabs(
            labels: [for (final x in _tabs) _label(x)],
            selected: _tab,
            onSelect: (i) => setState(() => _tab = i),
            accent: kAdminAccent,
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          kAppListSidePad,
                          12,
                          kAppListSidePad,
                          6,
                        ),
                        child: Text(
                          '${widget.title} · ${_note(t)}',
                          style: const TextStyle(
                            color: kAppListMuted,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (people.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: kInviteGreen,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _done(t),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final (i, p) in people.indexed)
                          _row(t, p, last: i == people.length - 1),
                    ],
                  ),
          ),
        ],
      ),
      bottomBar: t == TeamStatusTab.identity && !kIsWeb && people.length > 1
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: kAdminAccent,
                      foregroundColor: kAdminOnAccent,
                    ),
                    onPressed: () => _scan(people),
                    icon: const Icon(Icons.badge_rounded),
                    label: Text(
                      'Sırayla Okut (${people.length})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
