import 'package:flutter/material.dart';

import '../../../core/services/app_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/admin_page.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/team_crest.dart';
import '../../news/screens/news_screens.dart' show openNewsDetail;
import '../widgets/squad_popups.dart';
import 'transfer_service.dart';

// Turnuva › Transferler (not 37): sezonun transferleri ve transfer döneminde
// kadrodan çıkanlar; haberi çıkan transferde haber açılır.

const _months = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos',
  'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

String _dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  final date = '${d.day} ${_months[d.month - 1]}';
  if (diff == 0) return 'BUGÜN · $date';
  if (diff == 1) return 'DÜN · $date';
  return '$date ${d.year}';
}

/// Haberler sekmesinin üstünde "Transferler · N ›" (transfer varsa).
class TransfersLink extends StatefulWidget {
  const TransfersLink({
    super.key,
    required this.seasonId,
    required this.leagueName,
  });

  final String seasonId;
  final String leagueName;

  @override
  State<TransfersLink> createState() => _TransfersLinkState();
}

class _TransfersLinkState extends State<TransfersLink> {
  late List<TransferEntry>? _list = TransferService.cached(widget.seasonId);

  @override
  void initState() {
    super.initState();
    TransferService.seasonTransfers(widget.seasonId).then((l) {
      if (mounted) setState(() => _list = l);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final n = _list?.where((e) => !e.isOut).length ?? 0;
    if (n == 0) return const SizedBox.shrink();
    return Material(
      color: const Color(0xFF162033),
      child: InkWell(
        onTap: () => TransfersScreen.open(
          context,
          seasonId: widget.seasonId,
          leagueName: widget.leagueName,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: kAdminAccent, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Transferler · $n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}

class TransfersScreen extends StatefulWidget {
  const TransfersScreen({
    super.key,
    required this.seasonId,
    required this.leagueName,
  });

  final String seasonId;
  final String leagueName;

  static Future<void> open(
    BuildContext context, {
    required String seasonId,
    required String leagueName,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'TransfersScreen'),
      builder: (_) =>
          TransfersScreen(seasonId: seasonId, leagueName: leagueName),
    ),
  );

  @override
  State<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends State<TransfersScreen> {
  late List<TransferEntry>? _list = TransferService.cached(widget.seasonId);
  bool _mine = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    try {
      final l = await TransferService.seasonTransfers(
        widget.seasonId,
        force: force || _list != null,
      );
      if (mounted) setState(() => _list = l);
    } catch (_) {
      if (mounted && _list == null) setState(() => _error = 'Yüklenemedi.');
    }
  }

  /// Bu sezon kullanıcının takımları (sorumlu olduğu ya da oynadığı).
  Set<String> _myTeams(AppSessionState s) => {
    for (final m in s.managedTeams)
      if (m.seasonId == widget.seasonId) m.teamId,
    if (s.teamId != null) s.teamId!,
  };

  Future<void> _openNews(String id) async {
    try {
      final item = await ServiceLocator.leagueService.getNewsById(id);
      if (item != null && mounted) await openNewsDetail(context, item);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final mine = _myTeams(AppSession.of(context).value);
    final list = (_list ?? const <TransferEntry>[])
        .where(
          (e) =>
              !_mine ||
              mine.contains(e.from?.id) ||
              mine.contains(e.to?.id),
        )
        .toList();
    final rows = <Widget>[];
    String? lastDay;
    for (final e in list) {
      final at = e.at;
      final day = at == null ? '' : _dayLabel(at);
      if (day != lastDay) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(kAppListSidePad, 16, 16, 6),
            child: Text(
              day,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
        );
        lastDay = day;
      }
      rows.add(_row(e));
    }
    return AdminPageScaffold(
      title: 'Transferler',
      body: _list == null
          ? Center(
              child: _error != null
                  ? Text(_error!, style: const TextStyle(color: Colors.white70))
                  : CircularProgressIndicator(color: kAdminAccent),
            )
          : RefreshIndicator(
              onRefresh: () => _load(force: true),
              child: ListView(
                padding: const EdgeInsets.only(bottom: kAppListBottomPad),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: Text('Tümü · ${_list!.length}'),
                          selected: !_mine,
                          onSelected: (_) => setState(() => _mine = false),
                        ),
                        if (mine.isNotEmpty)
                          ChoiceChip(
                            label: const Text('Takımım'),
                            selected: _mine,
                            onSelected: (_) => setState(() => _mine = true),
                          ),
                      ],
                    ),
                  ),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Bu sezonda henüz transfer yok.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54),
                      ),
                    )
                  else
                    ...rows,
                ],
              ),
            ),
    );
  }

  Widget _team(TransferTeam? t, {String empty = 'Serbest'}) {
    if (t == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          empty,
          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TeamCrest(name: t.name, logoUrl: t.logo, size: 16, circle: true),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            t.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5),
          ),
        ),
      ],
    );
  }

  Widget _row(TransferEntry e) {
    final news = e.newsId;
    return InkWell(
      onTap: news == null ? null : () => _openNews(news),
      child: AppListBlock(
        padding: const EdgeInsets.fromLTRB(kAppListSidePad, 10, 12, 10),
        child: Row(
          children: [
            SquadPlayerAvatar(name: e.playerName, photoUrl: e.photo, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.playerName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Flexible(child: _team(e.from)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: kAdminAccent,
                        ),
                      ),
                      Flexible(
                        child: _team(e.to, empty: 'Kadrodan çıktı'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (news != null)
              Icon(Icons.article_outlined, color: kAdminAccent, size: 20),
          ],
        ),
      ),
    );
  }
}
