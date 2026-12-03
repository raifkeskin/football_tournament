import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/match.dart';
import '../../../core/services/app_session.dart';
import '../services/interfaces/i_match_service.dart';
import '../../team/services/interfaces/i_team_service.dart';
import '../../../core/services/service_locator.dart';
import '../../player/services/penalty_service.dart';
import 'package:football_tournament/core/utils/db_error_text.dart';

class AdminMatchLineupScreen extends StatefulWidget {
  const AdminMatchLineupScreen({
    super.key,
    required this.match,
    required this.isHome,
    this.initialTabIndex = 0,
  });

  final MatchModel match;
  final bool isHome;
  final int initialTabIndex;

  @override
  State<AdminMatchLineupScreen> createState() => _AdminMatchLineupScreenState();
}

class _LineupEntry {
  _LineupEntry({required this.playerId, required this.name, this.number});

  final String playerId;
  final String name;
  String? number;
}

class _AdminMatchLineupScreenState extends State<AdminMatchLineupScreen>
    with SingleTickerProviderStateMixin {
  final IMatchService _matchService = ServiceLocator.matchService;
  final ITeamService _teamService = ServiceLocator.teamService;
  final PenaltyService _penaltyService = PenaltyService();

  bool _saving = false;
  String? _activeNumberEditPlayerId;

  late final TabController _tabController;
  final List<_LineupEntry> _starting = [];
  final List<_LineupEntry> _subs = [];
  final Map<String, TextEditingController> _numberControllers = {};
  final Map<String, FocusNode> _numberFocusNodes = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final c in _numberControllers.values) {
      c.dispose();
    }
    for (final f in _numberFocusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerForPlayer(
    String playerId,
    String? initialNumber,
  ) {
    return _numberControllers.putIfAbsent(
      playerId,
      () => TextEditingController(text: (initialNumber ?? '').trim()),
    );
  }

  TextEditingController _syncControllerText(
    String playerId,
    String? initialNumber,
  ) {
    final text = (initialNumber ?? '').trim();
    final c = _controllerForPlayer(playerId, text);
    if (c.text != text) c.text = text;
    return c;
  }

  FocusNode _focusNodeFor(String playerId) {
    return _numberFocusNodes.putIfAbsent(playerId, () => FocusNode());
  }

  bool _isSelectedInStarting(String playerId) =>
      _starting.any((e) => e.playerId == playerId);
  bool _isSelectedInSubs(String playerId) =>
      _subs.any((e) => e.playerId == playerId);

  String _playerKey(PlayerModel p) => p.id.trim();

  void _removeFrom(List<_LineupEntry> list, String playerId) {
    setState(() {
      list.removeWhere((e) => e.playerId == playerId);
      if (_activeNumberEditPlayerId == playerId) {
        _activeNumberEditPlayerId = null;
      }
    });
  }

  void _addToStarting(PlayerModel p) {
    final pid = _playerKey(p);
    if (pid.isEmpty) return;
    if (_isSelectedInStarting(pid) || _isSelectedInSubs(pid)) return;
    if (_starting.length >= 11) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('İlk 11 en fazla 11 kişi olabilir.')),
      );
      return;
    }
    setState(
      () => _starting.add(
        _LineupEntry(playerId: pid, name: p.name, number: p.number),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = _syncControllerText(pid, p.number);
      setState(() => _activeNumberEditPlayerId = pid);
      _focusNodeFor(pid).requestFocus();
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    });
  }

  void _addToSubs(PlayerModel p) {
    final pid = _playerKey(p);
    if (pid.isEmpty) return;
    if (_isSelectedInSubs(pid) || _isSelectedInStarting(pid)) return;
    if (_subs.length >= 7) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Yedekler en fazla 7 kişi olabilir.')),
      );
      return;
    }
    setState(
      () => _subs.add(
        _LineupEntry(playerId: pid, name: p.name, number: p.number),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = _syncControllerText(pid, p.number);
      setState(() => _activeNumberEditPlayerId = pid);
      _focusNodeFor(pid).requestFocus();
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    });
  }

  Future<void> _save() async {
    if (_starting.length != 11) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('İlk 11 için tam 11 kişi seçmelisiniz.')),
      );
      return;
    }
    if (_subs.length > 7) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Yedekler en fazla 7 kişi olabilir.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      for (final e in [..._starting, ..._subs]) {
        final c = _numberControllers[e.playerId];
        if (c != null) e.number = c.text.trim().isEmpty ? null : c.text.trim();
      }

      final lineup = MatchLineup(
        starting: _starting
            .map(
              (e) => LineupPlayer(
                playerId: e.playerId,
                name: e.name,
                number: e.number,
              ),
            )
            .toList(),
        subs: _subs
            .map(
              (e) => LineupPlayer(
                playerId: e.playerId,
                name: e.name,
                number: e.number,
              ),
            )
            .toList(),
      );

      await _matchService.updateMatchLineup(
        matchId: widget.match.id,
        isHome: widget.isHome,
        lineup: lineup,
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Hata: ${dbErrorText(e)}')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _availableList(
    List<PlayerModel> players, {
    required Set<String> penalizedPlayerIds,
    required bool isStartingTab,
  }) {
    final otherSelectedIds = (isStartingTab ? _subs : _starting)
        .map((e) => e.playerId)
        .toSet();
    final selectedIds = (isStartingTab ? _starting : _subs)
        .map((e) => e.playerId)
        .toSet();
    final selectedNumberById = {
      for (final e in (isStartingTab ? _starting : _subs)) e.playerId: e.number,
    };

    final filtered = isStartingTab
        ? [...players]
        : players.where((p) => !_isSelectedInStarting(_playerKey(p))).toList();

    final sorted = [...filtered]
      ..sort((a, b) {
        final an = int.tryParse((a.number ?? '').trim()) ?? 9999;
        final bn = int.tryParse((b.number ?? '').trim()) ?? 9999;
        return an.compareTo(bn);
      });

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Oyuncu Listesi',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  'Seçilen: ${selectedIds.length}/${isStartingTab ? 11 : 7}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (sorted.isEmpty)
              const Text('Bu takımın oyuncu listesi boş.')
            else
              for (final p in sorted)
                Builder(
                  builder: (context) {
                    final pid = _playerKey(p);
                    final isSelected = selectedIds.contains(pid);
                    final isOtherSelected = otherSelectedIds.contains(pid);
                    final isPenalized = penalizedPlayerIds.contains(pid);
                    final selectedNumber =
                        (selectedNumberById[pid] ?? p.number ?? '').trim();
                    final numberController = isSelected
                        ? _syncControllerText(pid, selectedNumber)
                        : null;

                    return InkWell(
                      onTap: _saving
                          ? null
                          : () {
                              if (isOtherSelected) return;
                              if (isPenalized) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Bu oyuncu cezalıdır ve kadroya eklenemez.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              if (isSelected) {
                                _removeFrom(
                                  isStartingTab ? _starting : _subs,
                                  pid,
                                );
                                return;
                              }
                              if (isStartingTab) {
                                _addToStarting(p);
                              } else {
                                _addToSubs(p);
                              }
                            },
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isSelected && isStartingTab
                                ? Colors.green.shade900.withValues(alpha: 0.35)
                                : null,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              if (isSelected)
                                SizedBox(
                                  width: 56,
                                  child: TextField(
                                    controller: numberController,
                                    focusNode: _focusNodeFor(pid),
                                    enabled: !_saving,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      counterText: '',
                                      filled: true,
                                      fillColor: Colors.white.withValues(
                                        alpha: 0.08,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: Colors.white,
                                    ),
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(2),
                                    ],
                                    textAlign: TextAlign.center,
                                  ),
                                )
                              else
                                SizedBox(
                                  width: 56,
                                  child: Text(
                                    (p.number ?? '').trim(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: (isPenalized || isOtherSelected)
                                        ? Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant
                                        : (isSelected && isStartingTab
                                              ? Colors.white
                                              : null),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (isPenalized || isOtherSelected)
                                Icon(
                                  isPenalized
                                      ? Icons.lock
                                      : Icons.block_rounded,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                )
                              else if (isSelected)
                                Icon(
                                  Icons.check_circle_rounded,
                                  color: Colors.green.shade800,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = AppSession.of(context).value.isAdmin;
    if (!isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Kadro / İlk 11')),
        body: const Center(
          child: Text(
            'Bu sayfaya erişim yetkiniz yok.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final teamName = widget.isHome ? 'Ev Sahibi' : 'Deplasman';
    final teamId = widget.isHome
        ? widget.match.homeTeamId
        : widget.match.awayTeamId;

    return Scaffold(
      appBar: AppBar(
        title: Text(teamName),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          labelStyle: const TextStyle(
            fontFamily: 'Batangas',
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
          tabs: const [
            Tab(text: 'İlk 11'),
            Tab(text: 'Yedekler'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: _saving
                ? const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : IconButton(
                    tooltip: 'KAYDET',
                    onPressed: _save,
                    icon: const Icon(Icons.save_outlined),
                  ),
          ),
        ],
      ),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: StreamBuilder<List<PlayerModel>>(
        stream: _teamService.watchPlayers(
          teamId: teamId,
          tournamentId: widget.match.leagueId,
        ),
        builder: (context, snapshot) {
          final players = snapshot.data ?? const <PlayerModel>[];
          return StreamBuilder<Set<String>>(
            stream: _penaltyService.watchActivePenalizedPlayerIds(
              widget.match.leagueId,
            ),
            initialData: const <String>{},
            builder: (context, penSnap) {
              final penalizedIds = penSnap.data ?? const <String>{};
              return TabBarView(
                controller: _tabController,
                children: [
                  ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      _availableList(
                        players,
                        penalizedPlayerIds: penalizedIds,
                        isStartingTab: true,
                      ),
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      _availableList(
                        players,
                        penalizedPlayerIds: penalizedIds,
                        isStartingTab: false,
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
